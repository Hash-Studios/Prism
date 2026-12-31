import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/share/share_card.dart';
import 'package:Prism/core/share/share_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/report_wall_share.dart';
import 'package:Prism/core/widgets/menu_button/share_button.dart';
import 'package:Prism/features/pexels_feed/data/dtos/pexels_dtos.dart';
import 'package:Prism/features/pexels_feed/data/mappers/pexels_dto_mapper.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/wallhaven_feed/data/dtos/wallhaven_dtos.dart';
import 'package:Prism/features/wallhaven_feed/data/mappers/wallhaven_dto_mapper.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
// ignore: depend_on_referenced_packages
import 'package:file/local.dart' as local_fs;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_design/prism_design.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/wait_for_real_io.dart';

const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

class _ShareStats extends Fake implements ViewStatsRepository {
  final List<(String, WallpaperAction)> calls = <(String, WallpaperAction)>[];
  int coins = 2;
  Object? throwError;
  Failure? failure;
  Completer<void>? gate;

  @override
  Future<Result<WallpaperActionReceipt>> recordWallpaperAction(String wallId, WallpaperAction action) async {
    calls.add((wallId, action));
    if (gate != null) await gate!.future;
    if (throwError != null) throw throwError!;
    if (failure != null) return Result.error(failure!);
    return Result.success(WallpaperActionReceipt(counted: true, coins: coins, xp: 25, receiptId: 'receipt'));
  }
}

Future<ShareCardContent> _shareContent(
  WidgetTester tester, {
  String? creator,
  List<Color> palette = const <Color>[],
}) async {
  ShareCardContent? shared;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,

      home: Scaffold(
        body: ShareButton(
          webCatalogueCheck: (_) async => false,
          id: 'wall-1',
          source: WallpaperSource.prism,
          url: 'https://img.test/full.jpg',
          thumbUrl: 'https://img.test/thumb.jpg',
          creator: creator,
          palette: palette,
          createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/share?id=$id',
          openSheet: _resolved((context, content, sourceContext) {
            shared = content;
          }),
        ),
      ),
    ),
  );
  await tester.tap(find.bySemanticsLabel('Share'));
  await tester.pumpAndSettle();
  return shared!;
}

void main() {
  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });
  setUp(() {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user'
      ..loggedIn = true;
  });
  tearDown(() {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  group('the share quest', () {
    late _ShareStats stats;
    late List<String> toasts;
    setUp(() {
      stats = _ShareStats();
      toasts = <String>[];
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, (
        call,
      ) async {
        if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        return true;
      });
    });
    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
      await getIt.reset();
    });
    final AppLocalizationsEn l10n = AppLocalizationsEn();

    testWidgets('a finished share from the real sheet is counted', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ShareButton(
              webCatalogueCheck: (_) async => false,
              id: 'wall-1',
              source: WallpaperSource.prism,
              url: '',
              thumbUrl: '',
              createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/share?id=$id',
            ),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel('Share'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(stats.calls, isEmpty, reason: 'opening the sheet is not a share');
      await tester.tap(find.byKey(const ValueKey<ShareTargetValue>(ShareTargetValue.copyLink)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(stats.calls, <(String, WallpaperAction)>[('wall-1', WallpaperAction.share)]);
      expect(toasts.last, l10n.economyQuestDoneMessage(2, 25));
      await tester.pump(const Duration(seconds: 3));
    });

    test('only a signed-in share of a Prism wall counts, and only a paid quest shows a message', () async {
      stats.coins = 0;
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: currentShareStarter());
      expect(stats.calls, hasLength(1));
      expect(toasts, isEmpty);
      await reportWallShare('wh-1', WallpaperSource.wallhaven, l10n, starter: currentShareStarter());
      app_state.prismUser = app_constants.createGuestPrismUser();
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: currentShareStarter());
      expect(stats.calls, hasLength(1));
    });

    testWidgets('a share finished by another account is not counted', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ShareButton(
              webCatalogueCheck: (_) async => false,
              id: 'wall-1',
              source: WallpaperSource.prism,
              url: '',
              thumbUrl: '',
              createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/share?id=$id',
            ),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel('Share'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'other-user'
        ..loggedIn = true;
      await tester.tap(find.byKey(const ValueKey<ShareTargetValue>(ShareTargetValue.copyLink)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(stats.calls, isEmpty);
      await tester.pump(const Duration(seconds: 3));
    });

    test('failures stay silent and never surface as uncaught errors', () async {
      stats.throwError = StateError('network failed');
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: currentShareStarter());
      expect(toasts, isEmpty);

      stats.throwError = null;
      stats.failure = const ServerFailure('boom');
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: currentShareStarter());
      expect(toasts, isEmpty);

      await getIt.reset();
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: currentShareStarter());
      expect(toasts, isEmpty);
    });

    test('signing out while a share report is in flight suppresses the toast', () async {
      stats.gate = Completer<void>();
      final Future<void> pending = reportWallShare(
        'wall-1',
        WallpaperSource.prism,
        l10n,
        starter: currentShareStarter(),
      );
      app_state.prismUser = app_constants.createGuestPrismUser();
      stats.gate!.complete();
      await pending;
      expect(toasts, isEmpty);
    });

    test('a new session for the same account does not credit a share started before sign-out', () async {
      final ShareStarter before = currentShareStarter();
      CoinsService.instance.resetSession();
      await reportWallShare('wall-1', WallpaperSource.prism, l10n, starter: before);
      expect(stats.calls, isEmpty);
      expect(toasts, isEmpty);

      stats.gate = Completer<void>();
      final Future<void> pending = reportWallShare(
        'wall-1',
        WallpaperSource.prism,
        l10n,
        starter: currentShareStarter(),
      );
      CoinsService.instance.resetSession();
      stats.gate!.complete();
      await pending;
      expect(toasts, isEmpty);
    });
  });

  testWidgets('tapping share runs onShareTapped once', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/share?id=$id',
            onShareTapped: () => taps++,
            openSheet: _resolved((context, content, sourceContext) {}),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pumpAndSettle();

    expect(taps, 1);
  });

  testWidgets('Prism shares pass the display derivative, never an original', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    const String thumb = 'https://legacy.test/thumb.jpg';
    const String preview =
        'https://us-central1-123.cloudfunctions.net/wallpaperPreview?id=wall-1&thumb=https%3A%2F%2Flegacy.test%2Fthumb.jpg&fmt=webp&w=2560';
    ShareCardContent? shared;
    String? linkThumbnail;
    String? sourceContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://private.test/original.jpg?token=secret',
            thumbUrl: thumb,
            createLink: (id, source, url, thumbUrl) async {
              linkThumbnail = thumbUrl;
              return 'https://prismwalls.com/share?id=wall-1';
            },
            openSheet: _resolved((context, content, source) {
              shared = content;
              sourceContext = source;
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pumpAndSettle();
    expect(shared?.imageUrl, preview);
    expect(linkThumbnail, ''); // The untrusted legacy URL is still excluded from public links.
    expect(sourceContext, 'wallpaper_screen');
  });

  testWidgets('Prism mapper original fallback is excluded from preview and public link', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    const String original = 'https://private.test/original.jpg?token=secret';
    final wallpaper = const PrismWallDocDto(wallpaperUrl: original).toDomain(docId: 'wall-1');
    ShareCardContent? shared;
    String? linkThumbnail;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: wallpaper.core.id,
            source: wallpaper.core.source,
            url: wallpaper.core.fullUrl,
            thumbUrl: wallpaper.core.thumbnailUrl,
            createLink: (id, source, url, thumbUrl) async {
              linkThumbnail = thumbUrl;
              return 'https://prismwalls.com/share?id=$id';
            },
            openSheet: _resolved((context, content, sourceContext) => shared = content),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pumpAndSettle();

    expect(shared?.imageUrl, isEmpty);
    expect(linkThumbnail, isEmpty);
    expect(shared?.link, isNot(contains(original)));
    expect(shared?.link, isNot(contains('secret')));
  });

  for (final (String label, String sourceName, String original, String thumbnail) in <(String, String, String, String)>[
    (
      'Pexels original-only mapper fallback',
      'pexels',
      'https://pexels.test/original.jpg',
      const PexelsPhotoDto(
        id: 101,
        src: PexelsSrcDto(original: 'https://pexels.test/original.jpg'),
      ).toDomain().thumbnailUrl,
    ),
    (
      'Wallhaven missing-thumbnails mapper fallback',
      'wallhaven',
      'https://wallhaven.test/original.jpg',
      const WallhavenWallpaperDto(id: 'wh-101', path: 'https://wallhaven.test/original.jpg').toDomain().thumbnailUrl,
    ),
  ]) {
    testWidgets('$label is excluded from share card and public link', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final WallpaperSource source = sourceName == 'pexels' ? WallpaperSource.pexels : WallpaperSource.wallhaven;
      ShareCardContent? shared;
      String? linkThumbnail;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ShareButton(
              webCatalogueCheck: (_) async => false,
              id: 'provider-101',
              source: source,
              url: original,
              thumbUrl: thumbnail,
              createLink: (id, source, url, thumbUrl) async {
                linkThumbnail = thumbUrl;
                return 'https://prismwalls.com/share?id=$id';
              },
              openSheet: _resolved((context, content, sourceContext) => shared = content),
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Share'));
      await tester.pumpAndSettle();

      expect(shared?.imageUrl, isEmpty);
      expect(linkThumbnail, isEmpty);
    });
  }

  testWidgets('provider originals compare after trimming while safe derivatives remain shareable', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final List<String?> imageUrls = <String?>[];
    final List<String?> linkThumbnails = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: <Widget>[
              ShareButton(
                webCatalogueCheck: (_) async => false,
                id: 'wh-whitespace',
                source: WallpaperSource.wallhaven,
                url: ' https://wallhaven.test/original.jpg ',
                thumbUrl: '  https://wallhaven.test/original.jpg  ',
                createLink: (id, source, url, thumbUrl) async {
                  linkThumbnails.add(thumbUrl);
                  return 'https://prismwalls.com/share?id=$id';
                },
                openSheet: _resolved((context, content, sourceContext) => imageUrls.add(content.imageUrl)),
              ),
              ShareButton(
                webCatalogueCheck: (_) async => false,
                id: 'pexels-derivative',
                source: WallpaperSource.pexels,
                url: 'https://pexels.test/original.jpg',
                thumbUrl: 'https://images.pexels.test/thumbnail.jpg',
                createLink: (id, source, url, thumbUrl) async {
                  linkThumbnails.add(thumbUrl);
                  return 'https://prismwalls.com/share?id=$id';
                },
                openSheet: _resolved((context, content, sourceContext) => imageUrls.add(content.imageUrl)),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share').first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Share').last);
    await tester.pumpAndSettle();

    expect(imageUrls, <String?>['', 'https://images.pexels.test/thumbnail.jpg']);
    expect(linkThumbnails, <String?>['', 'https://images.pexels.test/thumbnail.jpg']);
  });

  testWidgets('share uses the Prism display derivative and context line', (tester) async {
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;

    ShareCardContent? shared;
    String? sourceContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            contextLine: 'by Akshay',
            createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/share?id=$id',
            openSheet: _resolved((BuildContext context, ShareCardContent content, String source) {
              shared = content;
              sourceContext = source;
            }),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pumpAndSettle();

    expect(
      shared?.imageUrl,
      'https://us-central1-123.cloudfunctions.net/wallpaperPreview?id=wall-1&thumb=https%3A%2F%2Fimg.test%2Fthumb.jpg&fmt=webp&w=2560',
    );
    expect(shared?.contextLine, 'by Akshay');
    expect(sourceContext, 'wallpaper_screen');
  });

  testWidgets('a second tap does not start another share while the first is pending', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final Completer<String> link = Completer<String>();
    var linkCalls = 0;
    var shareCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            createLink: (id, source, url, thumbUrl) {
              linkCalls++;
              return link.future;
            },
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              shareCalls++;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();

    expect(linkCalls, 1);
    link.complete('https://prismwalls.com/share?id=wall-1');
    await tester.pump();
    await tester.pump();
    expect(shareCalls, 1);
  });

  testWidgets('a pending share uses the wallpaper values captured when tapped', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final Completer<String> link = Completer<String>();
    final Completer<bool> catalogueGate = Completer<bool>();
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final List<String?> firstShare = <String?>[];
    final List<String?> secondShare = <String?>[];
    final List<bool> firstDuoReveal = <bool>[];
    final List<String> checkedWallIds = <String>[];
    final List<ShareCardContent> opened = <ShareCardContent>[];
    final Key buttonKey = UniqueKey();
    var id = 'wall-1';
    var image = 'https://img.test/one.jpg';
    var contextLine = 'by One';
    var duoReveal = false;
    var calls = firstShare;
    late void Function(void Function()) update;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            final List<String?> currentCalls = calls;
            return Scaffold(
              body: ShareButton(
                webCatalogueCheck: (checkedId) {
                  checkedWallIds.add(checkedId);
                  return catalogueGate.future;
                },
                key: buttonKey,
                id: id,
                source: WallpaperSource.prism,
                url: image,
                thumbUrl: '$image-thumb',
                contextLine: contextLine,
                duoReveal: duoReveal,
                createLink: (id, source, url, thumbUrl) => link.future,
                openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
                  currentCalls.addAll(<String?>[content.imageUrl, content.link, content.contextLine]);
                  firstDuoReveal.add(content.duoReveal);
                  opened.add(content);
                  return Future<void>.value();
                }),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();

    update(() {
      id = 'wall-2';
      image = 'https://img.test/two.jpg';
      contextLine = 'by Two';
      duoReveal = true;
      calls = secondShare;
    });
    await tester.pump();
    link.complete('https://prismwalls.com/share?id=wall-1');
    catalogueGate.complete(true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();

    expect(secondShare, isEmpty);
    expect(checkedWallIds, <String>['wall-1']);
    expect(firstDuoReveal, <bool>[false]);
    expect(opened.single.contentId, 'wall-1');
    expect(await opened.single.computerLinkReady, Uri.parse('https://prismwalls.com/wallpaper/wall-1?view=desktop'));
    expect(firstShare, <String?>[
      'https://us-central1-123.cloudfunctions.net/wallpaperPreview?id=wall-1&thumb=https%3A%2F%2Fimg.test%2Fone.jpg-thumb&fmt=webp&w=2560',
      'https://prismwalls.com/share?id=wall-1',
      'by One',
    ]);
    expect(analytics.events.whereType<InviteShareResultEvent>(), isEmpty);
  });

  testWidgets('a missing thumbnail never falls back to the original', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final Completer<String> link = Completer<String>()..complete('https://prismwalls.com/share?id=wall-1');
    String? sharedImageUrl;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://private.test/premium-original.jpg',
            thumbUrl: '',
            createLink: (id, source, url, thumbUrl) => link.future,
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              sharedImageUrl = content.imageUrl;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();
    await tester.pump();

    expect(sharedImageUrl, isEmpty);
  });

  testWidgets('a failed short link shares the canonical wallpaper URL', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    String? sharedLink;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            createLink: (id, source, url, thumbUrl) async => null,
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              sharedLink = content.link;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pumpAndSettle();

    expect(sharedLink, startsWith('https://prismwalls.com/share?'));
    expect(sharedLink, contains('id=wall-1'));
    expect(analytics.events.whereType<InviteShareResultEvent>(), isEmpty);
  });

  testWidgets('a short link that takes longer than 750 ms is used for sharing', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final Completer<String?> link = Completer<String?>();
    String? sharedLink;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'EY3F',
            source: WallpaperSource.prism,
            url: null,
            thumbUrl: '',
            createLink: (id, source, url, thumbUrl) => link.future,
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              sharedLink = content.link;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    link.complete('https://prismwalls.com/l/short123');
    await tester.pumpAndSettle();

    expect(sharedLink, 'https://prismwalls.com/l/short123');
  });

  testWidgets('a stalled short-link request falls back after the six-second request budget', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final Completer<String?> link = Completer<String?>();
    String? sharedLink;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            createLink: (id, source, url, thumbUrl) => link.future,
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              sharedLink = content.link;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));

    expect(sharedLink, isNull);
    await tester.pump(const Duration(seconds: 1));

    expect(sharedLink, startsWith('https://prismwalls.com/share?'));
    link.completeError(StateError('request may fail later'));
  });

  testWidgets('a bundled starter shares its local image without inventing a public wallpaper link', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    var createLinkCalls = 0;
    String? sharedImageUrl;
    String? sharedLink;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'starter-sunset',
            source: WallpaperSource.prism,
            url: '/tmp/untrusted-starter-path.jpg',
            thumbUrl: '/tmp/untrusted-starter-path.jpg',
            createLink: (id, source, url, thumbUrl) {
              createLinkCalls++;
              return Future<String?>.value('https://prismwalls.com/share?id=$id');
            },
            openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
              sharedImageUrl = content.imageUrl;
              sharedLink = content.link;
              return Future<void>.value();
            }),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await waitForRealIo(tester, () => sharedLink != null, reason: 'bundled wallpaper share');

    expect(createLinkCalls, 0);
    expect(sharedImageUrl, isNot('/tmp/untrusted-starter-path.jpg'));
    expect(sharedLink, contains('available in the Prism app'));
    expect(sharedLink, isNot(contains('prismwalls.com/share')));
  });

  testWidgets('the share card credits a one-word creator as a handle', (tester) async {
    final ShareCardContent content = await _shareContent(tester, creator: 'maya');

    expect(content.creator, '@maya');
    expect(content.creatorLine, 'by @maya');
  });

  testWidgets('an email address is never shown as the creator', (tester) async {
    final ShareCardContent content = await _shareContent(tester, creator: 'a@b.com');

    expect(content.creator, isNull);
    expect(content.creatorLine, isNull);
  });

  testWidgets('the stored wall colours pass through unchanged as the palette', (tester) async {
    const List<Color> palette = <Color>[Color(0xFF0066CC), Color(0xFFEA4C88)];
    final ShareCardContent content = await _shareContent(tester, palette: palette);

    expect(content.palette, palette);
  });

  testWidgets('a Prism wall on the web catalogue gets the desktop computer link', (tester) async {
    final List<String> calls = <String>[];
    final List<ShareCardContent> opened = await _pumpShare(
      tester,
      id: 'wall-1',
      source: WallpaperSource.prism,
      createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/l/Ab3dEf7h',
      webCatalogueCheck: (id) async {
        calls.add(id);
        return true;
      },
    );

    expect(opened, hasLength(1));
    expect((await opened.single.computerLinkReady).toString(), 'https://prismwalls.com/l/Ab3dEf7h?d=1');
    expect(calls, <String>['wall-1']);
  });

  testWidgets('a Prism wall that is not on the web catalogue has no computer link', (tester) async {
    final List<String> calls = <String>[];
    final List<ShareCardContent> opened = await _pumpShare(
      tester,
      id: 'wall-1',
      source: WallpaperSource.prism,
      createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/l/Ab3dEf7h',
      webCatalogueCheck: (id) async {
        calls.add(id);
        return false;
      },
    );

    expect(opened, hasLength(1));
    expect(opened.single.computerLink, isNull);
    expect(calls, <String>['wall-1']);
  });

  testWidgets('a failing web catalogue check hides the computer link and the sheet still opens', (tester) async {
    final List<ShareCardContent> opened = await _pumpShare(
      tester,
      id: 'wall-1',
      source: WallpaperSource.prism,
      createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/l/Ab3dEf7h',
      webCatalogueCheck: (id) => Future<bool>.error(StateError('catalogue unavailable')),
    );

    expect(opened, hasLength(1));
    expect(opened.single.computerLink, isNull);
  });

  for (final (WallpaperSource source, String id) in <(WallpaperSource, String)>[
    (WallpaperSource.wallhaven, 'wh-101'),
    (WallpaperSource.pexels, 'px-101'),
  ]) {
    testWidgets('${source.name} walls never check the web catalogue or get a computer link', (tester) async {
      final List<String> calls = <String>[];
      final List<ShareCardContent> opened = await _pumpShare(
        tester,
        id: id,
        source: source,
        createLink: (id, source, url, thumbUrl) async => 'https://prismwalls.com/l/Ab3dEf7h',
        webCatalogueCheck: (id) async {
          calls.add(id);
          return true;
        },
      );

      expect(opened, hasLength(1));
      expect(opened.single.computerLink, isNull);
      expect(calls, isEmpty);
    });
  }

  testWidgets('a failed short link still gives the desktop wall page as the computer link', (tester) async {
    final List<ShareCardContent> opened = await _pumpShare(
      tester,
      id: 'wall-1',
      source: WallpaperSource.prism,
      createLink: (id, source, url, thumbUrl) async => null,
      webCatalogueCheck: (id) async => true,
    );

    expect(opened, hasLength(1));
    expect((await opened.single.computerLinkReady).toString(), 'https://prismwalls.com/wallpaper/wall-1?view=desktop');
  });

  testWidgets('two taps while sign-in checks settle open only one sheet', (tester) async {
    final Completer<String?> link = Completer<String?>();
    int opens = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            createLink: (id, source, url, thumbUrl) => link.future,
            openSheet: (context, draft, ready, sourceContext) async {
              opens++;
            },
          ),
        ),
      ),
    );

    final VoidCallback onTap = tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).onTap!;
    onTap();
    onTap();
    await tester.pump();
    expect(opens, 1);

    link.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('the sheet opens on the tap, before the short link arrives', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    const List<Color> palette = <Color>[Color(0xFF0066CC)];
    final Completer<String?> link = Completer<String?>();
    ShareCardContent? draft;
    Future<ShareCardContent?>? ready;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            webCatalogueCheck: (_) async => false,
            id: 'wall-1',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            palette: palette,
            createLink: (id, source, url, thumbUrl) => link.future,
            openSheet: (context, opened, pending, sourceContext) async {
              draft = opened;
              ready = pending;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await tester.pump();

    expect(draft, isNotNull, reason: 'the sheet must not wait for the short link');
    expect(draft!.link, startsWith('https://prismwalls.com/share?'));
    expect(draft!.palette, palette);
    expect(find.byType(PrismSpinner), findsNothing);

    link.complete('https://prismwalls.com/l/short123');
    await tester.pump();
    expect((await ready)?.link, 'https://prismwalls.com/l/short123');
  });

  testWidgets('skips 6s createDynamicLink wait when offline and falls back to cached grid thumbnail', (tester) async {
    final Directory tempDir = Directory.systemTemp.createTempSync('prism-share-offline-');
    final File cachedThumb = File('${tempDir.path}/thumb.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final _MockThumbCache thumbCache = _MockThumbCache();
    when(() => thumbCache.getFileFromCache('https://img.test/thumb.jpg')).thenAnswer(
      (_) async => FileInfo(
        const local_fs.LocalFileSystem().file(cachedThumb.path),
        FileSource.Cache,
        DateTime.now().add(const Duration(days: 1)),
        'https://img.test/thumb.jpg',
      ),
    );
    PrismImageCache.testOverride = thumbCache;
    OfflineAssetStore.testOverride = OfflineAssetStore(
      directory: Directory('${tempDir.path}/assets'),
      cacheManager: thumbCache,
    );
    when(
      () => thumbCache.getFileFromCache(any(that: isNot('https://img.test/thumb.jpg'))),
    ).thenAnswer((_) async => null);

    final InternetConnectivityService connectivity = InternetConnectivityService.forTesting(
      observeLifecycle: false,
      httpClient: MockClient((_) async => throw const SocketException('offline')),
    );
    connectivity.reportOffline();
    getIt.registerSingleton<ConnectivityService>(connectivity);
    addTearDown(() async {
      PrismImageCache.testOverride = null;
      OfflineAssetStore.testOverride = null;
      connectivity.dispose();
      NetworkQualityMonitor.instance.reset();
      await getIt.reset();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    int linkCalls = 0;
    int catalogueCalls = 0;
    ShareCardContent? resolvedContent;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ShareButton(
            id: 'wall-offline',
            source: WallpaperSource.prism,
            url: 'https://img.test/full.jpg',
            thumbUrl: 'https://img.test/thumb.jpg',
            webCatalogueCheck: (_) async {
              catalogueCalls++;
              return true;
            },
            createLink: (_, _, _, _) {
              linkCalls++;
              return Completer<String?>().future;
            },
            openSheet: (context, draft, ready, sourceContext) async {
              resolvedContent = await ready;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Share'));
    await waitForRealIo(tester, () => resolvedContent != null, reason: 'offline share content resolves');
    await tester.pump();

    expect(linkCalls, 0);
    expect(catalogueCalls, 0);
    expect(resolvedContent, isNotNull);
    expect(resolvedContent!.link, startsWith('https://prismwalls.com/share?'));
    expect(resolvedContent!.imageUrl, cachedThumb.path);
  });
}

class _MockThumbCache extends Mock implements BaseCacheManager {}

/// Taps Share once and returns every ShareCardContent the fake sheet received.
Future<List<ShareCardContent>> _pumpShare(
  WidgetTester tester, {
  required String id,
  required WallpaperSource source,
  required Future<String?> Function(String id, WallpaperSource source, String? url, String thumbUrl) createLink,
  required Future<bool> Function(String id) webCatalogueCheck,
}) async {
  final List<ShareCardContent> opened = <ShareCardContent>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ShareButton(
          webCatalogueCheck: webCatalogueCheck,
          id: id,
          source: source,
          url: 'https://img.test/full.jpg',
          thumbUrl: 'https://img.test/thumb.jpg',
          createLink: createLink,
          openSheet: _resolved((BuildContext context, ShareCardContent content, String sourceContext) {
            opened.add(content);
          }),
        ),
      ),
    ),
  );
  await tester.tap(find.bySemanticsLabel('Share'));
  await tester.pumpAndSettle();
  return opened;
}

/// Hands a fake sheet the final content once the pending share resolves, as the real sheet shows it.
PendingShareSheetOpen _resolved(
  FutureOr<void> Function(BuildContext context, ShareCardContent content, String sourceContext) open,
) => (BuildContext context, ShareCardContent draft, Future<ShareCardContent?> ready, String sourceContext) async {
  final ShareCardContent? content = await ready;
  if (content != null && context.mounted) await open(context, content, sourceContext);
};
