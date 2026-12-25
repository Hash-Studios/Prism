import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_dispatcher.dart';
import 'package:Prism/core/router/deep_link_navigation.dart';
import 'package:Prism/core/router/install_referrer_link.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

class _FakeDispatcher extends Fake implements DeepLinkDispatcher {
  final List<(Uri, DeepLinkSourceValue)> opened = <(Uri, DeepLinkSourceValue)>[];
  DeepLinkDispatchResult result = DeepLinkDispatchResult.navigated;

  @override
  Future<DeepLinkDispatchResult> openUri(Uri uri, {required DeepLinkSourceValue source}) async {
    opened.add((uri, source));
    return result;
  }
}

class _FullDiskStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async => throw StateError('The device did not save the local data.');
}

class _InviteRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(
        DashboardRoute.name,
        builder: (_) => const AutoTabsRouter(routes: <PageRouteInfo>[HomeTabRoute(), RewardsTabRoute()]),
      ),
      children: <AutoRoute>[
        AutoRoute(path: 'home', page: _page(HomeTabRoute.name)),
        AutoRoute(path: 'rewards', page: _page(RewardsTabRoute.name)),
      ],
    ),
    AutoRoute(path: '/downloads', page: _page(DownloadRoute.name)),
    AutoRoute(path: '/not-found', page: _page(NotFoundRoute.name)),
  ];

  static PageInfo _page(String name) => PageInfo(name, builder: (_) => Text(name));
}

String _referrer(String path) => 'prism_path=${Uri.encodeComponent(path)}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('linkFromInstallReferrer', () {
    for (final String path in <String>[
      '/wallpaper/C2SV',
      '/refer/uid1',
      '/refer?userID=uid1',
      '/folder/abc123?invite=ABCDEFGHJK',
      '/l/abcdefg',
      '/user/ana_w',
    ]) {
      test('keeps $path with its query', () {
        expect(linkFromInstallReferrer(_referrer(path)).toString(), 'https://prismwalls.com$path');
      });
    }

    test('finds the path next to campaign tags', () {
      expect(
        linkFromInstallReferrer('utm_source=share&${_referrer('/wallpaper/C2SV')}'),
        Uri.parse('https://prismwalls.com/wallpaper/C2SV'),
      );
    });

    for (final (String name, String referrer) in <(String, String)>[
      ('the default Play referrer', 'utm_source=google-play&utm_medium=organic'),
      ('an empty referrer', ''),
      ('a bare root path', _referrer('/')),
      ('a root path with campaign query', _referrer('/?utm_source=share')),
      ('a protocol-relative path', _referrer('//wallpaper/C2SV')),
      ('a protocol-relative host', _referrer('//evil.test/wallpaper/C2SV')),
      ('a path that Prism does not know', _referrer('/nope/x')),
      ('another site', _referrer('https://evil.test/wallpaper/C2SV')),
      ('a host that continues the domain', _referrer('.evil.test/wallpaper/C2SV')),
      ('a user-info trick', _referrer('@evil.test/wallpaper/C2SV')),
      ('broken percent encoding', 'prism_path=%FF'),
      ('a cut-off percent code', 'prism_path=%2'),
      ('a referrer over 512 bytes', _referrer('/refer/${'a' * 512}')),
    ]) {
      test('ignores $name', () => expect(linkFromInstallReferrer(referrer), isNull));
    }
  });

  group('openInstallReferrerLink', () {
    const MethodChannel channel = MethodChannel('prism/install_referrer');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late SettingsLocalDataSource settings;
    late _FakeDispatcher dispatcher;
    late int reads;
    late Future<Object?> Function() answer;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      dispatcher = _FakeDispatcher();
      reads = 0;
      answer = () async => _referrer('/wallpaper/C2SV');
      messenger.setMockMethodCallHandler(channel, (_) {
        reads++;
        return answer();
      });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<void> start({bool hasLaunchLink = false}) =>
        openInstallReferrerLink(settings: settings, dispatcher: dispatcher, hasLaunchLink: () => hasLaunchLink);

    test('opens the link once across starts', () async {
      await start();
      await start();
      expect(dispatcher.opened, <(Uri, DeepLinkSourceValue)>[
        (Uri.parse('https://prismwalls.com/wallpaper/C2SV'), DeepLinkSourceValue.installReferrer),
      ]);
      expect(reads, 1);
    });

    test('a start that ends during onboarding tries again next time', () async {
      dispatcher.result = DeepLinkDispatchResult.cancelled;
      await start();
      dispatcher.result = DeepLinkDispatchResult.navigated;
      await start();
      await start();
      expect(dispatcher.opened, hasLength(2));
    });

    test('a short link that waits for the service opens on the next start', () async {
      dispatcher.result = DeepLinkDispatchResult.deferred;
      await start();
      dispatcher.result = DeepLinkDispatchResult.navigated;
      await start();
      await start();
      expect(dispatcher.opened, hasLength(2));
    });

    for (final (DeepLinkDispatchResult retry, DeepLinkSourceValue source, int opens)
        in <(DeepLinkDispatchResult, DeepLinkSourceValue, int)>[
          (DeepLinkDispatchResult.navigated, DeepLinkSourceValue.installReferrer, 1),
          (DeepLinkDispatchResult.blocked, DeepLinkSourceValue.installReferrer, 1),
          (DeepLinkDispatchResult.failure, DeepLinkSourceValue.installReferrer, 2),
          (DeepLinkDispatchResult.cancelled, DeepLinkSourceValue.installReferrer, 2),
          (DeepLinkDispatchResult.navigated, DeepLinkSourceValue.appLinks, 2),
        ]) {
      test('a deferred link whose ${source.name} retry ends as ${retry.name} opens $opens times', () async {
        dispatcher.result = DeepLinkDispatchResult.deferred;
        await start();
        await recordInstallReferrerRetry(settings: settings, source: source, result: retry);
        await start();
        expect(dispatcher.opened, hasLength(opens));
      });
    }

    for (final (String path, int opens) in <(String, int)>[('/refer/uid1', 2), ('/wallpaper/C2SV', 1)]) {
      test('$path that failed opens $opens times across starts', () async {
        answer = () async => _referrer(path);
        dispatcher.result = DeepLinkDispatchResult.failure;
        await start();
        dispatcher.result = DeepLinkDispatchResult.navigated;
        await start();
        await start();
        expect(dispatcher.opened, hasLength(opens));
      });
    }

    testWidgets('an invite that was not saved is saved on the next start, then never opens again', (tester) async {
      final router = _InviteRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router.config()));
      await tester.pumpAndSettle();
      int tries = 0;
      final real = DeepLinkDispatcher(
        router: router,
        whenReady: () async => true,
        navigation: DeepLinkNavigation(
          onReferral: (_) async {
            if (++tries == 1) throw StateError('The device did not save the local data.');
          },
        ),
        track: (_) async {},
      );
      answer = () async => _referrer('/refer/uid1');
      for (final (int saves, String page) in <(int, String)>[
        (1, NotFoundRoute.name),
        (2, RewardsTabRoute.name),
        (2, DownloadRoute.name),
      ]) {
        // Rewards is a tab, so a page on top of the dashboard must not turn a saved invite into a failure.
        router.push(const DownloadRoute()).ignore();
        await tester.pumpAndSettle();
        final opened = openInstallReferrerLink(settings: settings, dispatcher: real, hasLaunchLink: () => false);
        await tester.pumpAndSettle();
        await opened;
        expect((tries, router.topRoute.name), (saves, page));
      }
      real.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    test('a retry that the device cannot save does not throw', () async {
      await expectLater(
        recordInstallReferrerRetry(
          settings: SettingsLocalDataSource(_FullDiskStore()),
          source: DeepLinkSourceValue.installReferrer,
          result: DeepLinkDispatchResult.navigated,
        ),
        completes,
      );
    });

    test('a tapped link that the device cannot save does not throw', () async {
      settings = SettingsLocalDataSource(_FullDiskStore());
      await expectLater(start(hasLaunchLink: true), completes);
      expect(dispatcher.opened, isEmpty);
    });

    test('Play that does not answer is asked again next time', () async {
      answer = () async => throw PlatformException(code: 'REFERRER_UNAVAILABLE');
      await start();
      answer = () async => _referrer('/wallpaper/C2SV');
      await start();
      expect(dispatcher.opened, hasLength(1));
    });

    test('a link the person tapped wins without asking Play, and the referrer never opens later', () async {
      answer = () async => throw PlatformException(code: 'REFERRER_UNAVAILABLE');
      await start(hasLaunchLink: true);
      answer = () async => _referrer('/wallpaper/C2SV');
      await start();
      expect(dispatcher.opened, isEmpty);
      expect(reads, 0);
    });

    test('a link that arrives while Play is answering wins and marks the referrer handled', () async {
      bool tapped = false;
      answer = () async {
        tapped = true;
        return _referrer('/wallpaper/C2SV');
      };
      await openInstallReferrerLink(settings: settings, dispatcher: dispatcher, hasLaunchLink: () => tapped);
      tapped = false;
      await start();
      expect(dispatcher.opened, isEmpty);
      expect(reads, 1);
    });

    test('an iPhone has no referrer', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await start();
      expect(reads, 0);
    });
  });
}
