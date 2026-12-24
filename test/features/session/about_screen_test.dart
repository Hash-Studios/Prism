import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/session/views/pages/about_screen.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github/github.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

const MethodChannel _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
final List<String> _launchedUrls = <String>[];
bool _urlLauncherOpens = true;

void _mockUrlLauncher({bool opens = true}) {
  _launchedUrls.clear();
  _urlLauncherOpens = opens;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_urlLauncherChannel, (
    MethodCall call,
  ) async {
    final Object? url = (call.arguments as Map<Object?, Object?>?)?['url'];
    if (call.method == 'launch' && url is String) _launchedUrls.add(url);
    return _urlLauncherOpens;
  });
}

void _mockInstaller(String? installerStore) {
  PackageInfo.setMockInitialValues(
    appName: 'Prism',
    packageName: 'com.hash.prism',
    version: '3.18.2',
    buildNumber: '359',
    buildSignature: '',
    installerStore: installerStore,
  );
}

Contributor _contributor(String? login, {int commits = 5}) =>
    Contributor(login: login, htmlUrl: login == null ? null : 'https://github.com/$login', contributions: commits);

final AppLocalizationsEn _en = AppLocalizationsEn();

void main() {
  test('the feedback link is a mailto with the version and platform prefilled', () {
    final link = buildFeedbackLink(version: '3.3.0', build: '339', platform: 'android 14', subject: 'Prism feedback');
    final uri = Uri.parse(link);

    expect(uri.scheme, 'mailto');
    expect(uri.path, 'hash.studios.inc@gmail.com');
    expect(uri.queryParameters['subject'], 'Prism feedback');
    expect(uri.queryParameters['body'], contains('Prism 3.3.0+339'));
    expect(uri.queryParameters['body'], contains('android 14'));
    expect(link, isNot(contains('+android')));
  });

  group('screen', () {
    final copied = <String?>[];

    setUp(() async {
      copied.clear();
      _mockUrlLauncher();
      _mockInstaller('com.android.vending');
      AnalyticsRuntime.instance = FakeAppAnalytics();
      await getIt.reset();
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String?);
          return null;
        },
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _urlLauncherChannel,
        null,
      );
      contributorsLoader = () =>
          GitHub().repositories.listContributors(RepositorySlug('Hash-Studios', 'Prism')).toList();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    Future<void> pumpAbout(WidgetTester tester, {ThemeData? theme}) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme,
          home: const AboutScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('the header shows a wallpaper cover mosaic with the Prism logo on its corner', (tester) async {
      await pumpAbout(tester);
      final CoverMosaic mosaic = tester.widget<CoverMosaic>(find.byType(CoverMosaic));
      expect(mosaic.seed, 'Prism Wallpapers');
      expect(
        find.descendant(
          of: find.byType(CoverMosaic),
          matching: find.byWidgetPredicate(
            (Widget w) =>
                w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/images/prism.webp',
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester.getBottomLeft(find.byType(CoverMosaic)).dy,
        lessThan(tester.getTopLeft(find.text('Prism Wallpapers')).dy),
      );
    });

    testWidgets('the contributor list loads once per session', (tester) async {
      var loads = 0;
      contributorsLoader = () async {
        loads += 1;
        return <Contributor>[_contributor('ada'), _contributor('grace'), _contributor('linus')];
      };

      await pumpAbout(tester);
      expect(find.text('ada'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpAbout(tester);

      expect(loads, 1);
      expect(find.text('ada'), findsOneWidget);
    });

    testWidgets('a failed load is not cached, and Try again loads again', (tester) async {
      var loads = 0;
      contributorsLoader = () async {
        loads += 1;
        if (loads == 1) throw StateError('rate limited');
        return <Contributor>[_contributor('ada')];
      };

      await pumpAbout(tester);
      expect(find.text("Couldn't load the team"), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();

      expect(loads, 2);
      expect(find.text('ada'), findsOneWidget);
    });

    testWidgets('a contributor with missing fields does not crash the screen', (tester) async {
      contributorsLoader = () async => <Contributor>[
        _contributor('a'),
        _contributor('b'),
        _contributor('c'),
        Contributor(contributions: 1),
        _contributor('dave', commits: 2),
      ];

      await pumpAbout(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('dave'), findsOneWidget);
      expect(find.text('Other Contributors'), findsOneWidget);
    });

    testWidgets('a link that cannot open shows its address with a Copy action', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      _mockUrlLauncher(opens: false);
      await pumpAbout(tester);

      await tester.tap(find.text(_en.accountSocialGithub));
      await tester.pump();
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text("Couldn't open https://www.github.com/Hash-Studios/Prism"), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(copied, <String?>['https://www.github.com/Hash-Studios/Prism']);
    });

    testWidgets('FEEDBACK opens the mail app, and falls back to Report a problem when none opens', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      _mockUrlLauncher(opens: false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'),
        (call) async => <String, Object?>{
          'appName': 'Prism',
          'packageName': 'com.hash.prism',
          'version': '3.4.0',
          'buildNumber': '340',
        },
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/package_info'),
          null,
        ),
      );
      await pumpAbout(tester);

      await tester.tap(find.text(_en.accountFeedback));
      // Glint loops, so pump a bounded time instead of settling.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(_launchedUrls.single, startsWith('mailto:hash.studios.inc@gmail.com'));
      expect(find.text('Report a problem'), findsOneWidget);
      expect(find.text('Send report'), findsOneWidget);
    });

    testWidgets("WHAT'S NEW reopens the changelog popup", (tester) async {
      contributorsLoader = () async => <Contributor>[];
      await pumpAbout(tester);

      await tester.tap(find.text(_en.accountWhatsNewAction).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('See the full changelog'), findsOneWidget);
    });

    testWidgets("keeps master's sections in master's order, built from Prism components", (tester) async {
      contributorsLoader = () async => <Contributor>[
        _contributor('ada', commits: 120),
        _contributor('grace', commits: 80),
        _contributor('linus', commits: 1),
        _contributor('extra', commits: 7),
      ];
      await pumpAbout(tester);

      expect(find.byType(PrismPage), findsOneWidget);
      expect(find.byType(ActionButton), findsNWidgets(9));
      expect(find.byType(PrismGroup), findsNWidgets(4)); // two link groups, other contributors, sources
      expect(find.byType(PrismAvatar), findsNWidgets(4));
      expect(find.byType(PrismSectionHeader), findsNWidgets(2));
      for (final String row in <String>[
        _en.accountSocialGithub,
        _en.accountRateApp,
        _en.accountFeedback,
        _en.accountWhatsNewAction,
        _en.accountPrivacyAction,
        _en.accountTermsAction,
        _en.accountSocialTwitter,
        _en.accountSocialInstagram,
        _en.accountSocialTelegram,
      ]) {
        expect(find.text(row), findsWidgets, reason: row);
      }

      double top(Finder finder) => tester.getTopLeft(finder.first).dy;
      final List<double> order = <double>[
        top(find.text('About')),
        top(find.byType(Image)),
        top(find.text('Prism Wallpapers')),
        top(find.textContaining('Version ')),
        top(find.text('A feature-rich wallpaper manager.')),
        top(find.text(_en.accountRateApp)),
        top(find.text('The Team')),
        top(find.text('ada')),
        top(find.text('Other Contributors')),
        top(find.text('extra')),
        top(find.text('Wallpaper sources')),
        top(find.text('Made with ❤ in India with Flutter!')),
      ];
      expect(order, orderedEquals(<double>[...order]..sort()), reason: "sections follow master's order");
      expect(find.text('1 commit'), findsOneWidget);
      expect(find.text('7 commits'), findsOneWidget);
    });

    testWidgets('the podium puts the top contributor in the middle, all one size', (tester) async {
      contributorsLoader = () async => <Contributor>[_contributor('ada'), _contributor('grace'), _contributor('linus')];
      await pumpAbout(tester);

      expect(tester.getCenter(find.text('grace')).dx, lessThan(tester.getCenter(find.text('ada')).dx));
      expect(tester.getCenter(find.text('ada')).dx, lessThan(tester.getCenter(find.text('linus')).dx));
      // The avatars sit in rank order 2, 1, 3 from left to right, all 72.
      final Size middle = tester.getSize(find.byType(PrismAvatar).at(1));
      expect(middle.width, tester.getSize(find.byType(PrismAvatar).at(0)).width);
      expect(middle.width, tester.getSize(find.byType(PrismAvatar).at(2)).width);
    });

    testWidgets('bot accounts are not listed as contributors', (tester) async {
      contributorsLoader = () async => <Contributor>[_contributor('ada'), _contributor('dependabot[bot]')];
      await pumpAbout(tester);

      expect(find.text('ada'), findsOneWidget);
      expect(find.text('dependabot[bot]'), findsNothing);
    });

    testWidgets('tapping a podium member opens the contributor sheet', (tester) async {
      contributorsLoader = () async => <Contributor>[_contributor('ada')];
      await pumpAbout(tester);

      await tester.tap(find.text('ada'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The test binding blocks the GitHub lookup, so the sheet shows its error state.
      expect(find.text('Could not load this profile'), findsOneWidget);
    });

    testWidgets('tapping an other contributor opens their profile link', (tester) async {
      contributorsLoader = () async => <Contributor>[
        _contributor('a'),
        _contributor('b'),
        _contributor('c'),
        _contributor('dave'),
      ];
      _mockUrlLauncher();
      await pumpAbout(tester);

      await tester.tap(find.text('dave'));
      await tester.pump();
      await tester.pump();

      expect(_launchedUrls, contains('https://github.com/dave'));
    });

    testWidgets('the header shows a hairline only once the page is scrolled', (tester) async {
      contributorsLoader = () async => <Contributor>[
        for (final String login in <String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) _contributor(login),
      ];
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AboutScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();

      double hairline() => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first).opacity;
      expect(hairline(), 0);

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(hairline(), 1);
    });

    testWidgets('the header has the Prism back button', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      await pumpAbout(tester);

      expect(find.byTooltip('Back'), findsOneWidget);
    });

    testWidgets('About sections stay reachable on a narrow screen at 2x text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final List<Contributor> contributors = <Contributor>[
        _contributor('a_very_long_contributor_login_for_a_narrow_screen', commits: 120),
        _contributor('another_long_contributor_login', commits: 80),
        _contributor('third_long_contributor_login', commits: 40),
        _contributor('other_contributor_login_for_the_list', commits: 7),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AboutScreen(loadContributors: () async => contributors),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      final Finder aboutListScrollable = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(find.text('The Team'), 100, scrollable: aboutListScrollable);
      await tester.pump();
      expect(find.text('The Team'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Other Contributors'), 100, scrollable: aboutListScrollable);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('other_contributor_login_for_the_list'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Wallpaper sources'), 100, scrollable: aboutListScrollable);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Wallpaper sources'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('WallHaven API'), findsOneWidget);
    });

    testWidgets('a sideloaded install shows DOWNLOAD APK and opens the APK page', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      _mockUrlLauncher();
      _mockInstaller(null);
      await pumpAbout(tester);

      expect(find.text(_en.accountDownloadApk), findsOneWidget);
      await tester.ensureVisible(find.text(_en.accountDownloadApk));
      await tester.tap(find.text(_en.accountDownloadApk));
      await tester.pump();
      await tester.pump();

      expect(_launchedUrls, <String>['https://prismwalls.com/download']);
      final List<Object?> shown = analytics.events
          .where((event) => event.eventName == 'apk_link_shown')
          .map((event) => event.toWireParameters()['source'])
          .toList();
      final List<Object?> tapped = analytics.events
          .where((event) => event.eventName == 'apk_link_tapped')
          .map((event) => event.toWireParameters()['source'])
          .toList();
      expect(shown, <Object?>['about']);
      expect(tapped, <Object?>['about']);
    });

    testWidgets('a Play install shows no APK row', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      _mockInstaller('com.android.vending');
      await pumpAbout(tester);

      expect(find.text(_en.accountDownloadApk), findsNothing);
      expect(analytics.events.where((event) => event.eventName == 'apk_link_shown'), isEmpty);
      expect(find.text(_en.accountRateApp), findsOneWidget);
    });

    testWidgets('tapping Rate opens the Play Store on Android', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      await pumpAbout(tester);

      await tester.tap(find.text(_en.accountRateApp));
      await tester.pump();
      await tester.pump();

      expect(_launchedUrls, <String>[playStoreUrl]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('tapping Rate opens the App Store and hides the APK row on iOS', (tester) async {
      contributorsLoader = () async => <Contributor>[];
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      _mockInstaller(null);
      await pumpAbout(tester);

      expect(find.text(_en.accountDownloadApk), findsNothing);
      expect(analytics.events.where((event) => event.eventName == 'apk_link_shown'), isEmpty);

      await tester.tap(find.text(_en.accountRateApp));
      await tester.pump();
      await tester.pump();

      expect(_launchedUrls, <String>[appStoreUrl]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
