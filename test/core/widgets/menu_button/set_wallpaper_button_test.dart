import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/coins/economy_state.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/pair_picker_sheet.dart';
import 'package:Prism/core/widgets/menu_button/primary_action_pill.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/offline_asset_fixture.dart';
import '../../../support/paywall_probe.dart';
import '../../../support/profile_user_fixture.dart';
import '../../../support/ritual_probe.dart';

final AppLocalizationsEn l10n = AppLocalizationsEn();

/// The Set screen that [SetWallpaperFlow] opens over the page.
Finder get setScreen => find.byType(ClockOverlay);

class _MockStackRouter extends Mock implements StackRouter {}

class _DownloadedWallIndex extends Mock implements DownloadedWallIndex {
  @override
  bool hasOriginal({required String id, required WallpaperSource source}) => true;
}

/// Lets real file IO finish inside an Undo. Each step of the undo chain waits on the real event loop, so one pump is not
/// enough.
Future<void> settleUndoIo(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

class _Client implements WallpaperClient {
  @override
  Future<aw.LiveWallpaperScreens> getLiveWallpaperScreens() async => const aw.LiveWallpaperScreens();

  _Client({this.capabilities = const aw.WallpaperCapabilities(), this.status = aw.WallpaperOperationStatus.applied});

  final aw.WallpaperCapabilities capabilities;
  aw.WallpaperOperationStatus status;

  /// Per target overrides, for a half that fails.
  Object? capabilitiesError;
  Future<aw.WallpaperCapabilities> Function()? capabilitiesProbe;
  final Map<aw.WallpaperTarget, aw.WallpaperOperationStatus> statusFor =
      <aw.WallpaperTarget, aw.WallpaperOperationStatus>{};
  String? errorCode;
  final List<aw.StaticWallpaperRequest> requests = <aw.StaticWallpaperRequest>[];
  final List<aw.WallpaperOperationResult> scriptedResults = <aw.WallpaperOperationResult>[];

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async {
    final Future<aw.WallpaperCapabilities> Function()? probe = capabilitiesProbe;
    if (probe != null) return probe();
    final Object? error = capabilitiesError;
    if (error != null) throw error;
    return capabilities;
  }

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    if (scriptedResults.isNotEmpty) return scriptedResults.removeAt(0);
    final aw.WallpaperOperationStatus result = statusFor[request.target] ?? status;
    return aw.WallpaperOperationResult(
      status: result,
      requestedTarget: request.target,
      errorCode: result == aw.WallpaperOperationStatus.applied ? null : errorCode,
    );
  }

  @override
  Future<aw.WallpaperOperationResult> prepareVideoWallpaper(aw.VideoWallpaperRequest request) =>
      throw UnimplementedError();

  @override
  Future<aw.WallpaperOperationResult> openLiveWallpaperPreview(aw.VideoWallpaperRequest request) =>
      throw UnimplementedError();

  @override
  Future<aw.WallpaperOperationResult> applyOpenGlWallpaper(aw.OpenGlLiveWallpaperRequest request) =>
      throw UnimplementedError();
}

/// Holds every set until [gate] completes.
class _GatedClient extends _Client {
  _GatedClient(this.gate);

  final Future<void> gate;

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    await gate;
    return aw.WallpaperOperationResult(status: aw.WallpaperOperationStatus.applied, requestedTarget: request.target);
  }
}

/// Records what a render starts from. The file it gives comes from [file].
class _PlacementRepository extends Fake implements WallpaperPositionRepository {
  _PlacementRepository(this.loaded, this.file);

  final List<String> loaded;
  final String Function() file;

  @override
  Future<PlacementSource> load(String url) async {
    loaded.add(url);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    return PlacementSource(image: recorder.endRecording().toImageSync(1, 1), dominantColor: const Color(0xFF000000));
  }

  @override
  Future<File> render(PlacementSource source, WallpaperPlacement placement, Size size, {bool lossless = false}) async =>
      File(file());
}

class _Connectivity extends Fake implements ConnectivityService {
  _Connectivity(this.online);

  final bool online;

  @override
  Future<bool> hasConnection() async => online;
}

class _AsyncConnectivity extends Fake implements ConnectivityService {
  _AsyncConnectivity(this.probe);

  final Future<bool> Function() probe;

  @override
  Future<bool> hasConnection() => probe();
}

void main() {
  late FakeAppAnalytics analytics;
  late SettingsLocalDataSource settings;
  late OfflineAssetFixture assets;
  late String wallFilePath;
  late String lockFilePath;
  late String thumbnailFilePath;
  final studioOpener = SetWallpaperFlow.studioOpener;
  final pairPicker = SetWallpaperFlow.pairPicker;
  final screenOpener = SetWallpaperFlow.screenOpener;
  final signIn = signedInActionSignIn;

  setUp(() async {
    app_state.prismUser = profileUser();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    assets = await OfflineAssetFixture.create();
    assets.install(immediateResolver: true);
    wallFilePath = assets.createImageSync('wall.png').path;
    lockFilePath = assets.createImageSync('lock.png').path;
    thumbnailFilePath = assets.createImageSync('thumbnail.png').path;
    assets.mapSource('/tmp/wall.png', File(wallFilePath));
    assets.mapSource('/tmp/lock.png', File(lockFilePath));
  });

  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    SetWallpaperFlow.studioOpener = studioOpener;
    SetWallpaperFlow.pairPicker = pairPicker;
    SetWallpaperFlow.screenOpener = screenOpener;
    signedInActionSignIn = signIn;
    await getIt.reset();
    AnalyticsRuntime.reset();
    aw.AsyncWallpaper.debugResetClient();
    WallpaperService.resetCapabilitiesCache();
    await assets.dispose();
  });

  Future<void> pumpButton(
    WidgetTester tester, {
    VoidCallback? onSet,
    String? label,
    String? thumbnailUrl,
    String? entryPoint,
    List<String> notes = const <String>[],
    VoidCallback? onMatchAccent,
    Future<String> Function()? prepareSource,
    Future<String> Function(String)? prepareAuthorized,
    bool primary = false,
    WallpaperSource? source,
    String? wallpaperId,
    WallpaperTarget? target,
    String url = '/tmp/wall.png',
    bool promptNotificationPermissionOnSuccess = false,
    ValueNotifier<bool>? selecting,
  }) async {
    final Widget button = SetWallpaperButton(
      url: url,
      wallpaperSource: source,
      wallpaperId: wallpaperId,
      thumbnailUrl: thumbnailUrl,
      promptNotificationPermissionOnSuccess: promptNotificationPermissionOnSuccess,
      onSet: onSet,
      label: label,
      entryPoint: entryPoint,
      notes: notes,
      onMatchAccent: onMatchAccent,
      prepareSource: prepareSource,
      prepareAuthorized: prepareAuthorized,
      primary: primary,
      target: target,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: Center(
            child: selecting == null
                ? button
                : ValueListenableBuilder<bool>(
                    valueListenable: selecting,
                    builder: (_, bool show, _) => show ? button : const SizedBox(),
                  ),
          ),
        ),
      ),
    );
  }

  /// Taps Set on the button, which opens the Set screen.
  Future<void> openSetScreen(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^${l10n.coreSetWallpaper}')));
    await tester.pumpAndSettle();
  }

  /// On the open Set screen, picks [target] (Home is the default) and taps Set.
  Future<void> setOn(WidgetTester tester, WallpaperTarget target) async {
    if (target != WallpaperTarget.home) {
      final String label = switch (target) {
        WallpaperTarget.lock => l10n.setScreenTargetLock,
        WallpaperTarget.both => l10n.setScreenTargetBoth,
        WallpaperTarget.home => l10n.setScreenTargetHome,
      };
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-set')));
    await tester.pumpAndSettle(const Duration(seconds: 2));
  }

  /// A PNG in a folder of its own, as the studio hands it back. The flow deletes that folder after a set.
  String placedWallFile() {
    final Directory dir = Directory.systemTemp.createTempSync('set-screen-placed');
    // The flow discards the folder without waiting, so it can vanish between a check and the delete.
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } on PathNotFoundException {
        return;
      }
    });
    final File file = File('${dir.path}/placed.png')..writeAsBytesSync(File(wallFilePath).readAsBytesSync());
    assets.mapSource(file.path, file);
    return file.path;
  }

  testWidgets('closing the Set screen never quotes, grants, charges, or applies a protected original', (tester) async {
    final backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    var callableCount = 0;
    backend.onCall = (_, _) async {
      callableCount++;
      throw StateError('No acquire expected');
    };
    final client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');
    await openSetScreen(tester);
    expect(setScreen, findsOneWidget);
    expect(find.byType(PrismSpinner), findsNothing);
    await tester.tap(find.byTooltip(l10n.setScreenClose));
    await tester.pumpAndSettle();
    expect(callableCount, 0);
    expect(client.requests, isEmpty);
  });

  group('price before the tap', () {
    Future<void> pumpPriced(
      WidgetTester tester, {
      int freeUsed = 0,
      bool premium = false,
      bool owned = false,
      bool dailyLeft = false,
      WallpaperSource source = WallpaperSource.prism,
    }) async {
      CoinsService.instance.setPassesForTest(Passes.empty);
      CoinsService.instance.dailyFreeSaveDayNotifier.value = dailyLeft ? '' : economyDayKey(DateTime.now());
      CoinsService.instance.graceDownloadsUsedNotifier.value = freeUsed;
      addTearDown(CoinsService.instance.resetSession);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SetWallpaperButton(
                url: '',
                label: 'Set',
                wallpaperId: 'priced-wall',
                wallpaperSource: source,
                isPremiumContent: premium,
                owned: owned,
              ),
            ),
          ),
        ),
      );
    }

    String semantics(WidgetTester tester) => tester.getSemantics(find.byType(PrimaryActionPill)).label;

    testWidgets('shows the free saves left, then the coin price once they are used', (tester) async {
      await pumpPriced(tester, freeUsed: CoinPolicy.graceDownloads - 1);
      expect(find.text(l10n.economyFreeSavesLeft(1)), findsOneWidget);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(semantics(tester), l10n.economyDownloadFreeDownloadsLeftSemantics(l10n.coreSetWallpaper, 1));

      CoinsService.instance.graceDownloadsUsedNotifier.value = CoinPolicy.graceDownloads;
      await tester.pump();
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);
      expect(find.byType(PrismCoinIcon), findsOneWidget);
      expect(semantics(tester), l10n.economyDownloadCostSemantics(l10n.coreSetWallpaper, CoinPolicy.wallpaperDownload));
    });

    testWidgets("today's free save shows after the welcome ones, then the coin price", (tester) async {
      await pumpPriced(tester, freeUsed: CoinPolicy.graceDownloads, dailyLeft: true);
      expect(find.text(l10n.economyDailySaveLeft), findsOneWidget);
      expect(find.byType(PrismCoinIcon), findsNothing);

      CoinsService.instance.dailyFreeSaveDayNotifier.value = economyDayKey(DateTime.now());
      await tester.pump();
      expect(find.text(l10n.economyDailySaveLeft), findsNothing);
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);
    });

    testWidgets('crossing UTC midnight while the app is open brings back today free save on resume', (tester) async {
      DateTime fakeNow = DateTime.utc(2026, 12, 28, 23, 59);
      CoinsService.instance.clock = () => fakeNow;
      addTearDown(() => CoinsService.instance.clock = DateTime.now);
      CoinsService.instance.refreshDayBoundary();

      await pumpPriced(tester, freeUsed: CoinPolicy.graceDownloads);
      CoinsService.instance.dailyFreeSaveDayNotifier.value = economyDayKey(fakeNow);
      await tester.pump();
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);

      fakeNow = DateTime.utc(2026, 12, 29, 0, 1);
      CoinsService.instance.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(l10n.economyDailySaveLeft), findsOneWidget);
      expect(find.byType(PrismCoinIcon), findsNothing);
    });

    testWidgets('an open page shows the new free save at UTC midnight with no resume', (tester) async {
      DateTime fakeNow = DateTime.utc(2026, 12, 28, 23, 59);
      CoinsService.instance.clock = () => fakeNow;
      addTearDown(() => CoinsService.instance.clock = DateTime.now);
      CoinsService.instance.refreshDayBoundary();

      await pumpPriced(tester, freeUsed: CoinPolicy.graceDownloads);
      CoinsService.instance.dailyFreeSaveDayNotifier.value = economyDayKey(fakeNow);
      CoinsService.instance.startDayBoundaryWatch();
      await tester.pump();
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);

      fakeNow = DateTime.utc(2026, 12, 29, 0, 0, 1);
      await tester.pump(const Duration(seconds: 61));
      await tester.pump();
      expect(find.text(l10n.economyDailySaveLeft), findsOneWidget);
      CoinsService.instance.stopDayBoundaryWatch();
    });

    testWidgets('a premium wall costs coins even while free saves remain', (tester) async {
      await pumpPriced(tester, premium: true, dailyLeft: true);
      expect(find.text('${CoinPolicy.premiumWallpaperDownload}'), findsOneWidget);
    });

    testWidgets('a paid Set repeats the price on the Set screen, and a free one does not', (tester) async {
      final List<List<String>> notes = <List<String>>[];
      SetWallpaperFlow.screenOpener = (_, request) async {
        notes.add(request.notes);
        return null;
      };
      await pumpPriced(tester, freeUsed: CoinPolicy.graceDownloads);
      await tester.tap(find.byType(SetWallpaperButton));
      await tester.pumpAndSettle();
      await pumpPriced(tester);
      await tester.tap(find.byType(SetWallpaperButton));
      await tester.pumpAndSettle();
      expect(notes, <List<String>>[
        <String>[l10n.economyCostsCoins(CoinPolicy.wallpaperDownload)],
        <String>[],
      ]);
    });

    for (final (String name, bool owned, bool pro, WallpaperSource source) in <(String, bool, bool, WallpaperSource)>[
      ('an owned creator wall', true, false, WallpaperSource.prism),
      ('a Pro user', false, true, WallpaperSource.prism),
      ('a Wallhaven wall', false, false, WallpaperSource.wallhaven),
    ]) {
      testWidgets('$name shows no price', (tester) async {
        app_state.prismUser.premium = pro;
        await pumpPriced(tester, owned: owned, source: source);
        expect(find.byType(PrismCoinIcon), findsNothing);
        expect(semantics(tester), l10n.coreSetWallpaper);
      });
    }
  });

  group('signed-out user', () {
    late CoinsTestBackend backend;
    late List<Map<String, dynamic>> calls;
    late int signIns;

    Future<CoinsTestBackend> asGuest(WidgetTester tester, {required bool signsIn}) async {
      backend = CoinsTestBackend();
      await backend.install();
      final signedInUser = app_state.prismUser;
      app_state.prismUser = app_constants.createGuestPrismUser();
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => '${assets.directory.path}/scratch',
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        ),
      );
      calls = <Map<String, dynamic>>[];
      backend.onCall = (name, input) async {
        expect(name, 'resolveOriginalAccess');
        if (!app_state.prismUser.loggedIn) {
          throw FirebaseFunctionsException(code: 'unauthenticated', message: 'Sign in to access originals.');
        }
        calls.add(input);
        if (input['mode'] == 'quote') {
          return <String, dynamic>{'status': 'quoted', 'requiredCoins': 0, 'currentBalance': 100};
        }
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${input['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 100,
        };
      };
      signIns = 0;
      signedInActionSignIn = (_) async {
        signIns++;
        if (signsIn) app_state.prismUser = signedInUser;
        return signsIn;
      };
      return backend;
    }

    testWidgets('Set on a protected wall asks a guest to sign in and calls nothing when they leave', (tester) async {
      await asGuest(tester, signsIn: false);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();

      expect(signIns, 1);
      expect(setScreen, findsNothing);
      expect(calls, isEmpty);
      expect(client.requests, isEmpty);
    });

    testWidgets('opening the Set screen requires sign-in first', (tester) async {
      await asGuest(tester, signsIn: false);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');

      await openSetScreen(tester);
      expect(signIns, 1);
      expect(setScreen, findsNothing);
      expect(calls, isEmpty);
      expect(client.requests, isEmpty);
    });

    testWidgets('a cancelled sign-in never opens Adjust or prepares the image', (tester) async {
      await asGuest(tester, signsIn: false);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      var preparations = 0;
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'protected-wall',
        url: '',
        prepareSource: () async {
          preparations++;
          return wallFilePath;
        },
      );

      await openSetScreen(tester);
      expect(signIns, 1);
      expect(setScreen, findsNothing);
      expect(preparations, 0);
      expect(calls, isEmpty);
      expect(client.requests, isEmpty);
    });

    testWidgets('after a guest signs in, Set goes on and sets the original', (tester) async {
      await asGuest(tester, signsIn: true);
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(signIns, 1);
      expect(calls.map((call) => (call['assetId'], call['action'], call['mode'])), [('protected-wall', 'set', null)]);
      expect(calls.single['maxCoins'], 0);
      expect(client.requests.map((r) => (r.target, r.source.filePath)), [(aw.WallpaperTarget.home, wallFilePath)]);
    });

    testWidgets('Set stops if the owner changes while original access is being quoted', (tester) async {
      final backend = await asGuest(tester, signsIn: true);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      var quotes = 0;
      backend.onCall = (name, input) async {
        quotes++;
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = 'different-owner'
          ..loggedIn = true;
        return <String, dynamic>{'status': 'quoted', 'requiredCoins': 0, 'currentBalance': 100};
      };
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');

      await openSetScreen(tester);
      await setOn(tester, WallpaperTarget.home);

      expect(signIns, 1);
      expect(quotes, 1);
      expect(client.requests, isEmpty);
    });

    testWidgets('a fixed target prepares the consented original and retries on that target', (tester) async {
      await asGuest(tester, signsIn: true);
      await settings.set(PersistenceKeys.defaultApplyTarget, 'lock');
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      final String preparedPath = assets.createImageSync('tinted-protected-wall.png').path;
      final client = _Client()..statusFor[aw.WallpaperTarget.home] = aw.WallpaperOperationStatus.failed;
      aw.AsyncWallpaper.debugSetClient(client);
      final List<String> preparedSources = <String>[];
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'protected-wall',
        url: '',
        target: WallpaperTarget.home,
        prepareAuthorized: (source) async {
          preparedSources.add(source);
          return preparedPath;
        },
      );

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle();

      expect(preparedSources, <String>['https://signed.test/protected-wall']);
      final int initialRequestCount = client.requests.length;
      expect(initialRequestCount, greaterThanOrEqualTo(2));
      expect(client.requests, everyElement(isA<aw.StaticWallpaperRequest>()));
      expect(client.requests.map((request) => request.target), everyElement(aw.WallpaperTarget.home));
      expect(client.requests.map((request) => request.source.filePath), everyElement(preparedPath));
      expect(find.text(l10n.coreTryAgain), findsOneWidget);

      client.statusFor[aw.WallpaperTarget.home] = aw.WallpaperOperationStatus.applied;
      await tester.tap(find.text(l10n.coreTryAgain));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests, hasLength(initialRequestCount + 1));
      expect(client.requests.last.target, aw.WallpaperTarget.home);
      expect(client.requests.last.source.filePath, preparedPath);
      expect(preparedSources, hasLength(1));
      expect(settings.get<String>(PersistenceKeys.defaultApplyTarget), 'lock');
      expect(calls.map((call) => (call['assetId'], call['action'], call['mode'])), [('protected-wall', 'set', null)]);
      expect(calls.single['maxCoins'], 0);
    });

    testWidgets('Set on a local wall still requires sign-in', (tester) async {
      await asGuest(tester, signsIn: false);
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester);

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(signIns, 1);
      expect(client.requests, isEmpty);
    });

    testWidgets('a prepared Wallhaven Set keeps its canonical history URL and can be undone', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => assets.directory.path,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        ),
      );
      final String previousPath = assets.createImageSync('prepared-previous.png').path;
      final String preparedPath = '${assets.directory.path}/scratch/prepared-tint.png';
      const String sourceUrl = 'https://wallhaven.cc/w/prepared-history';
      assets.mapSource(sourceUrl, File(wallFilePath));
      File(preparedPath)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(File(wallFilePath).readAsBytesSync());
      assets.mapSource(preparedPath, File(preparedPath));
      final store = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(store);
      await store.record(
        AppliedWallpaper(
          id: 'previous-prepared-wall',
          source: 'local',
          thumbnailUrl: previousPath,
          fullUrl: previousPath,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2025),
        ),
      );
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(
        tester,
        source: WallpaperSource.wallhaven,
        url: sourceUrl,
        prepareAuthorized: (_) async => preparedPath,
      );

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests.single.source.filePath, preparedPath);
      final AppliedWallpaper set = store.items().singleWhere((item) => item.id != 'previous-prepared-wall');
      expect(set.fullUrl, sourceUrl);
      expect(set.source, 'wallhaven');
      expect(set.originalIdentity, isNull);
      expect(find.text(l10n.coreUndo), findsOneWidget);
      await tester.tap(find.text(l10n.coreUndo));
      await settleUndoIo(tester);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests.last.source.filePath, previousPath);
      expect(store.items().map((item) => item.id), <String>['previous-prepared-wall']);
    });

    testWidgets('a prepared protected Prism Set keeps its original identity and can be undone', (tester) async {
      await asGuest(tester, signsIn: true);
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      const String sourceUrl = 'https://signed.test/prepared-protected';
      assets.mapSource(sourceUrl, File(wallFilePath));
      final String previousPath = assets.createImageSync('protected-prepared-previous.png').path;
      final String preparedPath = '${assets.directory.path}/scratch/prepared-protected.png';
      File(preparedPath)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(File(wallFilePath).readAsBytesSync());
      assets.mapSource(preparedPath, File(preparedPath));
      final store = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(store);
      await store.record(
        AppliedWallpaper(
          id: 'previous-protected-prepared',
          source: 'local',
          thumbnailUrl: previousPath,
          fullUrl: previousPath,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2025),
        ),
      );
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'prepared-protected',
        url: '',
        prepareAuthorized: (_) async => preparedPath,
      );

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(signIns, 1);
      expect(calls.map((call) => (call['assetId'], call['mode'])), <(Object?, Object?)>[('prepared-protected', null)]);
      expect(calls.single['maxCoins'], 0);
      expect(client.requests.single.source.filePath, preparedPath);
      final AppliedWallpaper set = store.items().singleWhere((item) => item.id != 'previous-protected-prepared');
      expect(set.fullUrl, wallFilePath);
      expect(set.originalIdentity, 'prism:prepared-protected');
      expect(File(set.fullUrl).readAsBytesSync(), File(wallFilePath).readAsBytesSync());
      expect(find.text(l10n.coreUndo), findsOneWidget);
      await tester.tap(find.text(l10n.coreUndo));
      await settleUndoIo(tester);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests.last.source.filePath, previousPath);
      expect(store.items().map((item) => item.id), <String>['previous-protected-prepared']);
    });

    testWidgets('Adjust then Set on a protected wall asks for consent once and sets the placed file', (tester) async {
      await asGuest(tester, signsIn: true);
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      final String placedPath = placedWallFile();
      final String previousWallPath = assets.createImageSync('previous-wallpaper.png').path;
      final store = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(store);
      await store.record(
        AppliedWallpaper(
          id: 'previous-wallpaper',
          source: 'local',
          thumbnailUrl: previousWallPath,
          fullUrl: previousWallPath,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2025),
        ),
      );
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final List<String> studioUrls = <String>[];
      SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async {
        studioUrls.add(url);
        return PlacedWallpaper(path: placedPath, placement: const WallpaperPlacement());
      };
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'protected-wall',
        url: '',
        thumbnailUrl: thumbnailFilePath,
      );

      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await setOn(tester, WallpaperTarget.home);

      expect(signIns, 1);
      expect(studioUrls, <String>['https://signed.test/protected-wall']);
      expect(calls.map((call) => (call['assetId'], call['action'], call['mode'])), [('protected-wall', 'set', null)]);
      expect(calls.single['maxCoins'], 0);
      expect(client.requests.first.source.filePath, placedPath);
      final AppliedWallpaper placedHistory = store.items().singleWhere((item) => item.id != 'previous-wallpaper');
      expect(placedHistory.wallpaperId, 'protected-wall');
      expect(placedHistory.source, 'prism');
      expect(placedHistory.originalIdentity, 'prism:protected-wall');
      expect(placedHistory.fullUrl, isNot(startsWith('https:')));
      expect(placedHistory.fullUrl, wallFilePath);
      expect(File(placedHistory.fullUrl).readAsBytesSync(), File(wallFilePath).readAsBytesSync());
      expect(find.text(l10n.coreUndo), findsOneWidget);
      await tester.tap(find.text(l10n.coreUndo));
      await settleUndoIo(tester);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(client.requests.map((request) => request.source.filePath), <String>[placedPath, previousWallPath]);
      expect(store.items().map((item) => item.id), <String>['previous-wallpaper']);
    });

    testWidgets('with the composer a declined price is asked again on the next Set', (tester) async {
      LockScreenComposerFlag.debugOverride = true;
      addTearDown(() => LockScreenComposerFlag.debugOverride = null);
      final user = app_state.prismUser;
      final backend = await asGuest(tester, signsIn: true);
      app_state.prismUser = user;
      final grant = backend.onCall;
      backend.onCall = (name, input) async {
        if (input['mode'] == 'quote') {
          return <String, dynamic>{'status': 'quoted', 'requiredCoins': 10, 'currentBalance': 100};
        }
        if (input['maxCoins'] == 0) {
          return <String, dynamic>{'status': 'insufficient_balance', 'requiredCoins': 10, 'currentBalance': 100};
        }
        return grant(name, input);
      };
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      final List<String> rendered = <String>[];
      getIt.registerSingleton<WallpaperPositionRepository>(_PlacementRepository(rendered, placedWallFile));
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'protected-wall',
        url: '',
        thumbnailUrl: thumbnailFilePath,
      );
      await openSetScreen(tester);
      final Finder screen = find.byType(ClockOverlay);
      final Finder sheet = find.byType(PrismSheetBody);
      Future<PlacedWallpaper?> compose() => tester.widget<ClockOverlay>(screen).request!.onApplyFixes!(
        tester.element(screen),
        const WallpaperPlacement(topScrimStrength: 0.28),
      );

      // Glint never stops moving, so the sheet cannot settle.
      Future<void> settle() async {
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      final Future<PlacedWallpaper?> declined = compose();
      await settle();
      expect(sheet, findsOneWidget);
      Navigator.of(tester.element(sheet)).pop();
      await settle();
      expect(await declined, isNull);
      expect(calls, isEmpty);

      unawaited(compose());
      await settle();
      expect(sheet, findsOneWidget);
      Navigator.of(tester.element(sheet)).pop();
      await settle();
      expect(rendered, isEmpty);
    });

    PairPick protectedPick() => PairPick(
      source: PairSource.favourites,
      candidate: PairCandidate(
        fullUrl: '',
        thumbnailUrl: lockFilePath,
        wallpaperId: 'protected-lock',
        wallpaperSource: WallpaperSource.prism,
      ),
    );

    Future<void> openPair(WidgetTester tester) async {
      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.setScreenPairLock));
      await tester.pumpAndSettle(const Duration(seconds: 2));
    }

    testWidgets('Adjust then Pair reuses the home original grant and charges only for the lock pick', (tester) async {
      await asGuest(tester, signsIn: true);
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      assets.mapSource('https://signed.test/protected-lock', File(lockFilePath));
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      var prepares = 0;
      SetWallpaperFlow.studioOpener = (_, {required url, thumbnailUrl, entryPoint}) async => null;
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => protectedPick();
      await pumpButton(
        tester,
        source: WallpaperSource.prism,
        wallpaperId: 'protected-wall',
        url: '',
        prepareAuthorized: (_) async {
          prepares++;
          return wallFilePath;
        },
      );

      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.setScreenPairLock));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(prepares, 1);
      expect(calls.map((call) => call['assetId']), <String>['protected-wall', 'protected-lock', 'protected-lock']);
      expect(
        client.requests.map((request) => (request.target, request.source.filePath)),
        <(aw.WallpaperTarget, String)>[
          (aw.WallpaperTarget.home, wallFilePath),
          (aw.WallpaperTarget.lock, lockFilePath),
        ],
      );
    });

    testWidgets('Adjust then Pair keeps the paid home original when the button goes away under the picker', (
      tester,
    ) async {
      await asGuest(tester, signsIn: true);
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      assets.mapSource('https://signed.test/protected-lock', File(lockFilePath));
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
      addTearDown(shown.dispose);
      final Completer<PairPick?> picked = Completer<PairPick?>();
      SetWallpaperFlow.studioOpener = (_, {required url, thumbnailUrl, entryPoint}) async => null;
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) => picked.future;
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '', selecting: shown);

      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(calls.map((call) => call['assetId']), <String>['protected-wall']);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.setScreenPairLock));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      shown.value = false;
      await tester.pump();
      expect(find.byType(SetWallpaperButton), findsNothing);
      picked.complete(protectedPick());
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(
        client.requests.map((request) => (request.target, request.source.filePath)),
        <(aw.WallpaperTarget, String)>[
          (aw.WallpaperTarget.home, wallFilePath),
          (aw.WallpaperTarget.lock, lockFilePath),
        ],
      );
    });

    testWidgets('a pair stops before the charge when its button goes away after consent', (tester) async {
      await asGuest(tester, signsIn: true);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.screenOpener = (_, _) async => const SetWallpaperChoice.pair();
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => protectedPick();
      // The flow turns busy right after its last own check, so the wall changes while the charge gets ready.
      for (final (WallpaperSource source, String url) in <(WallpaperSource, String)>[
        (WallpaperSource.prism, ''),
        (WallpaperSource.wallhaven, wallFilePath),
      ]) {
        bool active = true;
        WallpaperSetResult? result;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => result = await SetWallpaperFlow.run(
                    context,
                    url: url,
                    wallpaperId: 'protected-wall',
                    wallpaperSource: source,
                    isActive: () => active,
                    onBusy: (_) => active = false,
                  ),
                  child: const Text('run'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('run'));
        await tester.pumpAndSettle(const Duration(seconds: 2));

        expect(result?.status, WallpaperSetStatus.cancelled);
        expect(calls, isNotEmpty);
        expect(calls.where((call) => call['mode'] != 'quote'), isEmpty, reason: '$source');
        calls.clear();
        expect(client.requests, isEmpty);
      }
    });

    testWidgets('a protected lock screen pick asks a guest to sign in and sets nothing when they leave', (
      tester,
    ) async {
      await asGuest(tester, signsIn: false);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => protectedPick();
      await pumpButton(tester);

      await openSetScreen(tester);

      expect(signIns, 1);
      expect(setScreen, findsNothing);
      expect(calls, isEmpty);
      expect(client.requests, isEmpty);
    });

    testWidgets('after a guest signs in, a protected lock screen pick goes on and sets both screens', (tester) async {
      await asGuest(tester, signsIn: true);
      assets.mapSource('https://signed.test/protected-lock', File(lockFilePath));
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => protectedPick();
      await pumpButton(tester);

      await openPair(tester);

      expect(signIns, 1);
      expect(calls.map((call) => (call['assetId'], call['action'], call['mode'])), [
        ('protected-lock', 'set', 'quote'),
        ('protected-lock', 'set', null),
      ]);
      expect(client.requests.map((r) => (r.target, r.source.filePath)), [
        (aw.WallpaperTarget.home, wallFilePath),
        (aw.WallpaperTarget.lock, lockFilePath),
      ]);
    });
  });

  testWidgets('catalogue Set deduplicates a retained original and a later downloaded copy', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'history-original-owner'
      ..loggedIn = true;
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '${assets.directory.path}/scratch',
    );
    final client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    final store = WallpaperHistoryStore(settings);
    getIt.registerSingleton<WallpaperHistoryStore>(store);
    const url = 'https://example.com/original.jpg';
    assets.mapSource(url, File(wallFilePath));
    await WallpaperService.setWallpaper(
      url,
      WallpaperTarget.home,
      wallpaperId: 'same-original',
      wallpaperSource: WallpaperSource.prism,
    );
    expect(store.items().single.originalIdentity, 'prism:same-original');
    final downloaded = assets.createImageSync('downloaded-original.png');
    final index = _DownloadedWallIndex();
    when(
      () => index.localFileForIdentity(id: 'same-original', source: WallpaperSource.prism),
    ).thenAnswer((_) async => downloaded);
    when(
      () => index.localFileFor(link: downloaded.path, id: 'same-original', source: WallpaperSource.prism),
    ).thenAnswer((_) async => null);
    getIt.registerSingleton<DownloadedWallIndex>(index);
    await pumpButton(tester, url: url, source: WallpaperSource.prism, wallpaperId: 'same-original');
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests.last.source.filePath, downloaded.path);
    expect(store.items(), hasLength(1));
    expect(store.items().single.fullUrl, downloaded.path);
    expect(store.items().single.originalIdentity, 'prism:same-original');
  });

  testWidgets('with the default ask, tapping Set opens the Set screen and applies the chosen target', (tester) async {
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await openSetScreen(tester);
    expect(setScreen, findsOneWidget);
    expect(client.requests, isEmpty);

    await setOn(tester, WallpaperTarget.lock);
    expect(client.requests.single.target, aw.WallpaperTarget.lock);
    expect(client.requests.single.scaleMode, aw.WallpaperScaleMode.centerCrop);
    expect(analytics.events.whereType<SetWallEvent>().single.result, BinaryResultValue.success);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('opening the Set screen prepares the picture, except when Set will use a rendered copy', (tester) async {
    final List<String?> prepared = <String?>[];
    aw.AsyncWallpaper.debugSetClient(_Client());
    aw.AsyncWallpaper.debugSetPrewarmHandler((request) async {
      prepared.add(request.source.filePath);
      return true;
    });
    await pumpButton(tester);
    await openSetScreen(tester);
    expect(prepared, <String>[wallFilePath]);
    await setOn(tester, WallpaperTarget.home);
    expect(prepared, hasLength(1));

    prepared.clear();
    await pumpButton(tester, prepareAuthorized: (source) async => source);
    await openSetScreen(tester);
    expect(setScreen, findsOneWidget);
    expect(prepared, isEmpty);
  });

  testWidgets('a set without the Set screen does not prepare the picture first', (tester) async {
    final List<aw.StaticWallpaperRequest> prepared = <aw.StaticWallpaperRequest>[];
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    aw.AsyncWallpaper.debugSetPrewarmHandler((request) async {
      prepared.add(request);
      return true;
    });
    await pumpButton(tester, target: WallpaperTarget.lock);
    await tester.tap(find.bySemanticsLabel(RegExp('^${l10n.coreSetWallpaper}')));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(client.requests, hasLength(1));
    expect(prepared, isEmpty);
  });

  testWidgets('Set tapped before prewarm finishes still applies without waiting on prewarm', (tester) async {
    final Completer<bool> prewarmGate = Completer<bool>();
    final List<String?> prepared = <String?>[];
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    aw.AsyncWallpaper.debugSetPrewarmHandler((request) {
      prepared.add(request.source.filePath);
      return prewarmGate.future;
    });
    await pumpButton(tester);
    await openSetScreen(tester);
    expect(prepared, <String>[wallFilePath]);

    await setOn(tester, WallpaperTarget.home);
    expect(client.requests.single.source.filePath, wallFilePath);
    expect(client.requests.single.target, aw.WallpaperTarget.home);

    prewarmGate.complete(true);
    await tester.pumpAndSettle();
  });

  testWidgets('account change while checking saved default support stops before prewarm and Set screen', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'lock');
    final List<String?> prepared = <String?>[];
    final Completer<aw.WallpaperCapabilities> capGate = Completer<aw.WallpaperCapabilities>();
    final _Client client = _Client()..capabilitiesProbe = () => capGate.future;
    aw.AsyncWallpaper.debugSetClient(client);
    aw.AsyncWallpaper.debugSetPrewarmHandler((request) async {
      prepared.add(request.source.filePath);
      return true;
    });
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pump();
    app_state.prismUser = profileUser(id: 'other-user');
    capGate.complete(const aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true));
    await tester.pumpAndSettle();

    expect(setScreen, findsNothing);
    expect(prepared, isEmpty);
    expect(client.requests, isEmpty);
  });

  const List<(WallpaperTarget, aw.WallpaperTarget)> targetCases = <(WallpaperTarget, aw.WallpaperTarget)>[
    (WallpaperTarget.home, aw.WallpaperTarget.home),
    (WallpaperTarget.lock, aw.WallpaperTarget.lock),
    (WallpaperTarget.both, aw.WallpaperTarget.both),
  ];
  for (final (WallpaperTarget target, aw.WallpaperTarget requested) in targetCases) {
    testWidgets('Set on the Set screen for ${target.name} applies exactly one ${requested.name} request', (
      tester,
    ) async {
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester);

      await openSetScreen(tester);
      await setOn(tester, target);

      expect(client.requests.map((r) => r.target), <aw.WallpaperTarget>[requested]);
      expect(setScreen, findsNothing);
    });
  }

  testWidgets('tapping the label beside the circle triggers the same action', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    int onSetCalls = 0;
    await pumpButton(tester, onSet: () => onSetCalls++, label: 'Set');

    await tester.tap(find.text(l10n.coreSet));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests.single.target, aw.WallpaperTarget.home);
    expect(onSetCalls, 1);
  });

  testWidgets('the first Set after onboarding opens the paywall once', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'new-user';
    final List<String> shown = <String>[];
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      shown.add(source);
      return PaywallResultValue.cancelled;
    };
    addTearDown(() {
      FirstWallpaperPaywall.presentOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, label: 'Set');

    for (int i = 0; i < 2; i++) {
      await tester.tap(find.text(l10n.coreSet));
      await tester.pumpAndSettle(const Duration(seconds: 2));
    }
    expect(shown, <String>['first_wallpaper_set']);
    expect(settings.get<int>(RatePromptService.actionsKey, defaultValue: 0), 2);
  });

  testWidgets('the first Set on a new install starts the 48 hour ritual instead of the paywall', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final List<String> shown = await armPaywallProbe();
    final ritual = registerRitualProbe(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'new-user';
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, label: 'Set');

    await tester.tap(find.text(l10n.coreSet));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(RitualSetupCard), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(ritual.state.firstSaveAtUtc, isNotNull);
    expect(analytics.events.whereType<RitualFirstSaveCompletedEvent>().single.applyTarget, 'home');
    expect(shown, isEmpty);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(shown, <String>['first_wallpaper_set']);
  });

  testWidgets('Set stops loading while the first-wallpaper paywall loads and skips notification on another route', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    await settings.delete('notificationPermissionPromptedV2');
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'new-user';
    final Completer<PaywallResultValue> paywall = Completer<PaywallResultValue>();
    FirstWallpaperPaywall.presentOverride = (_, _) => paywall.future;
    int notificationChecks = 0;
    const MethodChannel messaging = MethodChannel('plugins.flutter.io/firebase_messaging');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(messaging, (call) async {
      if (call.method == 'Messaging#getNotificationSettings') notificationChecks++;
      return null;
    });
    addTearDown(() {
      FirstWallpaperPaywall.presentOverride = null;
      messenger.setMockMethodCallHandler(messaging, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      if (!paywall.isCompleted) paywall.complete(PaywallResultValue.notPresented);
    });
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, label: 'Set', promptNotificationPermissionOnSuccess: true);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.widget<PrimaryActionPill>(find.byType(PrimaryActionPill)).isLoading, isFalse);

    // Push another route while plans are loading, then abort the paywall load.
    Navigator.of(
      tester.element(find.byType(SetWallpaperButton)),
    ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('other'))));
    await tester.pumpAndSettle();
    paywall.complete(PaywallResultValue.notPresented);
    await tester.pumpAndSettle();

    expect(notificationChecks, 0);
    expect(
      settings.get<int>(RatePromptService.actionsKey, defaultValue: 0),
      1,
      reason: 'the set worked, so it counts although another page covers the button',
    );
  });

  testWidgets('a Set that works on the second try opens the first-wallpaper paywall', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'retry-user';
    final List<String> shown = <String>[];
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      shown.add(source);
      return PaywallResultValue.cancelled;
    };
    addTearDown(() {
      FirstWallpaperPaywall.presentOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    int setCalls = 0;
    await pumpButton(tester, label: 'Set', onSet: () => setCalls++);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pumpAndSettle();
    expect(shown, isEmpty);
    // A second failure must not count, and the paywall must open once.
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle();
    expect(shown, isEmpty);
    client.status = aw.WallpaperOperationStatus.applied;
    expect(setCalls, 0);
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(shown, <String>['first_wallpaper_set']);
    expect(settings.get<int>(RatePromptService.actionsKey, defaultValue: 0), 1);
    expect(setCalls, 1, reason: 'the set worked, so its stats and coins count too');
  });

  testWidgets('a page that sets without the button opens the paywall with its own source, also by a retry', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    app_state.prismUser
      ..loggedIn = true
      ..id = 'flow-user';
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    final List<String> opened = await armPaywallProbe();
    String? source;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => SetWallpaperFlow.run(
                context,
                url: wallFilePath,
                wallpaperSource: WallpaperSource.downloaded,
                paywallSource: source,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    source = 'first_ai_set';
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty, reason: 'a failed set is not a wallpaper');
    client.status = aw.WallpaperOperationStatus.applied;
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(opened, <String>['first_ai_set']);
  });

  testWidgets('a first Set from a page without the button starts the ritual, and the next one the paywall', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final List<String> opened = await armPaywallProbe();
    registerRitualProbe(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'new-user';
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    aw.AsyncWallpaper.debugSetClient(_Client());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => SetWallpaperFlow.run(
                context,
                url: wallFilePath,
                wallpaperSource: WallpaperSource.downloaded,
                paywallSource: 'first_history_set',
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RitualSetupCard), findsOneWidget);
    expect(opened, isEmpty);
    expect(analytics.events.whereType<RitualFirstSaveCompletedEvent>().single.applyTarget, 'home');

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(opened, <String>['first_history_set']);
  });

  testWidgets('a Set in a selection bar still opens the first-wallpaper paywall when the bar goes away', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'selection-user';
    final Completer<void> plansLoaded = Completer<void>();
    final List<bool> pageIsThere = <bool>[];
    FirstWallpaperPaywall.presentOverride = (context, _) async {
      await plansLoaded.future;
      pageIsThere.add(context.mounted);
      return context.mounted ? PaywallResultValue.cancelled : PaywallResultValue.notPresented;
    };
    final ValueNotifier<bool> selecting = ValueNotifier<bool>(true);
    addTearDown(() {
      FirstWallpaperPaywall.presentOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
      selecting.dispose();
    });
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, label: 'Set', onSet: () => selecting.value = false, selecting: selecting);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pumpAndSettle();
    expect(find.byType(SetWallpaperButton), findsNothing);
    plansLoaded.complete();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(pageIsThere, <bool>[true]);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: true), isFalse);
    expect(settings.get<int>(RatePromptService.actionsKey, defaultValue: 0), 1);
  });

  testWidgets('a set that finishes after its button went away still tells the page', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
    addTearDown(shown.dispose);
    final Completer<void> applying = Completer<void>();
    final _GatedClient client = _GatedClient(applying.future);
    aw.AsyncWallpaper.debugSetClient(client);
    int sets = 0;
    await pumpButton(tester, label: 'Set', onSet: () => sets++, selecting: shown);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(client.requests, hasLength(1));
    shown.value = false;
    await tester.pump();
    expect(find.byType(SetWallpaperButton), findsNothing);
    applying.complete();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(sets, 1);
    expect(settings.get<int>(RatePromptService.actionsKey, defaultValue: 0), 1);
  });

  testWidgets('a set that finishes after the account changed does not tell the page', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final Completer<void> applying = Completer<void>();
    final _GatedClient client = _GatedClient(applying.future);
    aw.AsyncWallpaper.debugSetClient(client);
    int sets = 0;
    await pumpButton(tester, label: 'Set', onSet: () => sets++);

    await tester.tap(find.text(l10n.coreSet));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(client.requests, hasLength(1));
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'another-user';
    applying.complete();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(sets, 0);
  });

  testWidgets('with a saved default target, tapping Set applies straight away', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    int onSetCalls = 0;
    await pumpButton(tester, onSet: () => onSetCalls++);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(setScreen, findsNothing);
    expect(client.requests.single.target, aw.WallpaperTarget.home);
    expect(onSetCalls, 1);
  });

  testWidgets('a fixed target applies that screen without the Set screen, even with another saved default', (
    tester,
  ) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    const String wallpaperUrl = 'https://example.test/fixed-target-wallpaper.jpg';
    assets.mapSource(wallpaperUrl, File(wallFilePath));
    final WallpaperHistoryStore history = WallpaperHistoryStore(settings);
    getIt.registerSingleton<WallpaperHistoryStore>(history);
    await history.record(
      AppliedWallpaper(
        id: 'before-lock',
        source: 'local',
        thumbnailUrl: lockFilePath,
        fullUrl: lockFilePath,
        target: 'lock',
        appliedAt: DateTime(2026),
      ),
    );
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(
      tester,
      url: wallpaperUrl,
      source: WallpaperSource.pexels,
      target: WallpaperTarget.lock,
      primary: true,
      label: 'Set on lock',
    );

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(setScreen, findsNothing);
    expect(client.requests.single.target, aw.WallpaperTarget.lock);
    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget), 'home');
    expect(history.items().first.target, 'lock');
    expect(history.items(), hasLength(2));
    expect(analytics.events.whereType<SetWallEvent>().single.toWireParameters(), containsPair('used_default', 0));

    expect(find.byType(SnackBarAction), findsOneWidget);
    await tester.tap(find.byType(SnackBarAction));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    expect(client.requests, hasLength(2));
    expect(client.requests.last.target, aw.WallpaperTarget.lock);
    expect(client.requests.last.source.filePath, lockFilePath);
    expect(history.items().map((item) => item.id), <String>['before-lock']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the Set button names the saved target before the tap', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    await pumpButton(tester, label: 'Set');
    expect(find.text('Home'), findsOneWidget);

    await settings.set(PersistenceKeys.defaultApplyTarget, 'ask');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpButton(tester, label: 'Set');
    expect(find.text('Home'), findsNothing);
  });

  testWidgets('a fixed target shows no tune badge', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, target: WallpaperTarget.lock, label: 'Set');

    expect(find.byKey(const ValueKey<String>('set-tune-badge')), findsNothing);
  });

  testWidgets('long press on a fixed target still opens the Set screen', (tester) async {
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester, target: WallpaperTarget.lock);

    await tester.longPress(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle();

    expect(setScreen, findsOneWidget);
    expect(client.requests, isEmpty);
  });

  testWidgets('a fixed target the device cannot set falls back to the Set screen', (tester) async {
    final _Client client = _Client(
      capabilities: const aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true),
    );
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester, target: WallpaperTarget.lock);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle();

    expect(setScreen, findsOneWidget);
    expect(client.requests, isEmpty);
  });

  testWidgets('long press opens the Set screen even with a saved default', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'both');
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.longPress(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreBothScreens)));
    await tester.pumpAndSettle();

    expect(setScreen, findsOneWidget);
    expect(client.requests, isEmpty);
  });

  testWidgets('the primary button plays one tap haptic for pointer and semantics activation', (tester) async {
    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, null));

    await pumpButton(tester, primary: true);
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();
    expect(played, <Object?>['tap'], reason: 'the PrismButton owns the pointer tap haptic');
    expect(setScreen, findsOneWidget, reason: 'pointer activation still opens the set flow');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpButton(tester, primary: true);
    played.clear();
    final SemanticsHandle semantics = tester.ensureSemantics();
    final SemanticsNode button = tester.getSemantics(find.bySemanticsLabel(l10n.coreSetWallpaper));
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(type: SemanticsAction.tap, viewId: tester.view.viewId, nodeId: button.id),
    );
    await tester.pumpAndSettle();
    expect(played, <Object?>['tap'], reason: 'the outer semantic action bypasses PrismButton.onPressed');
    expect(setScreen, findsOneWidget, reason: 'semantics activation still opens the set flow');
    semantics.dispose();

    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('long-pressing the primary button plays one tap haptic', (tester) async {
    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, null));

    await pumpButton(tester, primary: true);
    await tester.longPress(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();

    expect(played, <Object?>['tap']);
    expect(setScreen, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the circular button plays one tap haptic', (tester) async {
    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(haptics, null));

    await pumpButton(tester);
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();

    expect(played, <Object?>['tap']);
    expect(setScreen, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a saved default the device cannot set falls back to the Set screen', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'lock');
    final _Client client = _Client(
      capabilities: const aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true),
    );
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle();

    expect(setScreen, findsOneWidget);
    expect(client.requests, isEmpty);
  });

  testWidgets('Both is absent when the device cannot set both screens', (tester) async {
    aw.AsyncWallpaper.debugSetClient(
      _Client(
        capabilities: const aw.WallpaperCapabilities(
          supportsStaticWallpaper: true,
          supportsHomeWallpaper: true,
          supportsLockWallpaper: true,
        ),
      ),
    );
    await pumpButton(tester);

    await openSetScreen(tester);

    expect(find.text(l10n.setScreenTargetHome), findsOneWidget);
    expect(find.text(l10n.setScreenTargetLock), findsOneWidget);
    expect(find.text(l10n.setScreenTargetBoth), findsNothing);
  });

  testWidgets('Lock and Both are absent when the device cannot set the lock screen', (tester) async {
    aw.AsyncWallpaper.debugSetClient(
      _Client(capabilities: const aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true)),
    );
    await pumpButton(tester);

    await openSetScreen(tester);

    expect(find.text(l10n.setScreenTargetHome), findsNothing);
    expect(find.text(l10n.setScreenTargetLock), findsNothing);
    expect(find.text(l10n.setScreenTargetBoth), findsNothing);
    expect(find.bySemanticsLabel(l10n.setScreenTargetGroup), findsNothing);
  });

  testWidgets('Adjust then the system editor sets one wall through the system cropper', (tester) async {
    final _Client client = _Client(status: aw.WallpaperOperationStatus.awaitingUserConfirmation);
    aw.AsyncWallpaper.debugSetClient(client);
    SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async =>
        const SystemEditorRequested();
    // The system cropper reads a content URI, which MainActivity makes through this channel.
    const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      cropChannel,
      (MethodCall call) async => 'content://com.hash.prism.wallpaper_crop/wallpaper_crop/wallpaper.jpg',
    );
    addTearDown(
      () =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, null),
    );
    await pumpButton(tester);

    await openSetScreen(tester);
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(setScreen, findsNothing);
    expect(client.requests, hasLength(1));
    expect(client.requests.single.strategy, aw.WallpaperApplyStrategy.systemCropper);
    expect(client.requests.single.target, aw.WallpaperTarget.home);
    expect(client.requests.single.source.contentUri, startsWith('content://'));
  });

  testWidgets('a failed set shows Try again and tracks a failure', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle();

    expect(find.text(l10n.coreTryAgain), findsOneWidget);
    expect(analytics.events.whereType<SetWallEvent>().single.result, BinaryResultValue.failure);
    final int before = client.requests.length;
    client.status = aw.WallpaperOperationStatus.applied;
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(client.requests.length, greaterThan(before));
  });

  testWidgets('a lock screen the phone refuses opens the phone own wallpaper screen (#545)', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'lock');
    final _Client client = _Client()..statusFor[aw.WallpaperTarget.lock] = aw.WallpaperOperationStatus.failed;
    aw.AsyncWallpaper.debugSetClient(client);
    const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      cropChannel,
      (MethodCall call) async => 'content://com.hash.prism.wallpaper_crop/wallpaper_crop/wallpaper.jpg',
    );
    addTearDown(
      () =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, null),
    );
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle();

    expect(find.text(l10n.coreWallpaperLockFailedUsePhone), findsOneWidget);
    final int before = client.requests.length;
    client.statusFor[aw.WallpaperTarget.lock] = aw.WallpaperOperationStatus.awaitingUserConfirmation;
    await tester.tap(find.text(l10n.coreWallpaperSetWithPhone));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests, hasLength(before + 1));
    expect(client.requests.last.strategy, aw.WallpaperApplyStrategy.systemCropper);
    expect(client.requests.last.target, aw.WallpaperTarget.lock);
    expect(client.requests.last.source.contentUri, startsWith('content://'));
  });

  testWidgets('a cancelled set stays silent', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    aw.AsyncWallpaper.debugSetClient(_Client(status: aw.WallpaperOperationStatus.cancelled));
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(analytics.events.whereType<SetWallEvent>(), isEmpty);
  });

  testWidgets('the Set screen shows the low resolution note and the landscape note as chips', (tester) async {
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(
      tester,
      thumbnailUrl: thumbnailFilePath,
      notes: const <String>['Low resolution for your screen', 'Landscape wallpaper: the sides will be cropped'],
    );

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();

    expect(find.text('Low resolution for your screen'), findsOneWidget);
    expect(find.text('Landscape wallpaper: the sides will be cropped'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('without Remember the default stays on ask', (tester) async {
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester);

    await openSetScreen(tester);
    await setOn(tester, WallpaperTarget.lock);

    expect(SetWallpaperFlow.defaultTarget(), isNull);
    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget, defaultValue: 'ask'), 'ask');
  });

  testWidgets('Remember this choice saves Lock as the default, and the next Set applies it without the Set screen', (
    tester,
  ) async {
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await openSetScreen(tester);
    await tester.tap(find.text(l10n.setScreenRemember));
    await tester.pump();
    await setOn(tester, WallpaperTarget.lock);

    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget), 'lock');
    expect(client.requests.map((r) => r.target), <aw.WallpaperTarget>[aw.WallpaperTarget.lock]);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreLockScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(setScreen, findsNothing);
    expect(client.requests.map((r) => r.target), <aw.WallpaperTarget>[
      aw.WallpaperTarget.lock,
      aw.WallpaperTarget.lock,
    ]);
  });

  testWidgets('a saved default Both opens the Set screen on long press with Both and Remember checked', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'both');
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.longPress(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreBothScreens)));
    await tester.pumpAndSettle();

    expect(setScreen, findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel(l10n.setScreenTargetBoth)), isSemantics(isSelected: true));
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

    await tester.tap(find.text(l10n.setScreenRemember));
    await tester.pump();
    await tester.tap(find.text(l10n.setScreenTargetHome));
    await tester.pump();
    await setOn(tester, WallpaperTarget.home);

    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget), 'ask');
    expect(client.requests.map((r) => r.target), <aw.WallpaperTarget>[aw.WallpaperTarget.home]);
  });

  testWidgets('closing the Set screen saves nothing and applies nothing', (tester) async {
    final _Client client = _Client();
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await openSetScreen(tester);
    await tester.tap(find.text(l10n.setScreenRemember));
    await tester.pump();
    await tester.tap(find.text(l10n.setScreenTargetLock));
    await tester.pump();
    await tester.tap(find.byTooltip(l10n.setScreenClose));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(setScreen, findsNothing);
    expect(SetWallpaperFlow.defaultTarget(), isNull);
    expect(client.requests, isEmpty);
    expect(analytics.events.whereType<SetWallEvent>(), isEmpty);
  });

  testWidgets(
    'set_wall says the default was used and the target did not change when a saved default skips the screen',
    (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      aw.AsyncWallpaper.debugSetClient(_Client());
      await pumpButton(tester, entryPoint: 'favourites');

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      final SetWallEvent event = analytics.events.whereType<SetWallEvent>().single;
      expect(event.entryPoint, 'favourites');
      expect(event.usedDefault, isTrue);
      expect(event.targetChanged, isNull);
    },
  );

  testWidgets('set_wall records target_changed true when the user moves from Home to Lock on the Set screen', (
    tester,
  ) async {
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, entryPoint: 'wallpaper_detail');

    await openSetScreen(tester);
    await setOn(tester, WallpaperTarget.lock);

    final SetWallEvent event = analytics.events.whereType<SetWallEvent>().single;
    expect(event.entryPoint, 'wallpaper_detail');
    expect(event.usedDefault, isFalse);
    expect(event.targetChanged, isTrue);
  });

  testWidgets('set_wall records target_changed false when the user sets the initial Home target on the Set screen', (
    tester,
  ) async {
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, entryPoint: 'wallpaper_detail');

    await openSetScreen(tester);
    await setOn(tester, WallpaperTarget.home);

    final SetWallEvent event = analytics.events.whereType<SetWallEvent>().single;
    expect(event.entryPoint, 'wallpaper_detail');
    expect(event.usedDefault, isFalse);
    expect(event.targetChanged, isFalse);
  });

  testWidgets('the set_wall event records the fit, the entry point and that the default was used', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    aw.AsyncWallpaper.debugSetClient(_Client());
    await pumpButton(tester, entryPoint: 'wallpaper_detail');

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    final Map<String, Object?> wire = analytics.events.whereType<SetWallEvent>().single.toWireParameters();
    expect(wire, containsPair('entry_point', 'wallpaper_detail'));
    expect(wire, containsPair('fit', 'fill'));
    expect(wire, containsPair('used_default', 1));
  });

  testWidgets('a permanent error shows its message and no retry', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed)..errorCode = 'image-too-large';
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(client.requests, hasLength(1));
    expect(
      analytics.events.whereType<SetWallEvent>().single.toWireParameters(),
      containsPair('error_code', 'image-too-large'),
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Try again still works after the user leaves the screen', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: Center(child: SetWallpaperButton(url: '/tmp/wall.png')),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle();
    expect(find.text(l10n.coreTryAgain), findsOneWidget);

    Navigator.of(tester.element(find.byType(SetWallpaperButton))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(SetWallpaperButton), findsNothing);
    expect(find.text(l10n.coreTryAgain), findsOneWidget);

    final int before = client.requests.length;
    client.status = aw.WallpaperOperationStatus.applied;
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests.length, greaterThan(before));
    expect(tester.takeException(), isNull);
    expect(analytics.events.whereType<SetWallEvent>().last.result, BinaryResultValue.success);
  });

  testWidgets('a placed wall can retry after its detail screen is gone', (tester) async {
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    final String placedPath = placedWallFile();
    const String sourceUrl = 'https://wallhaven.cc/w/placed-retry';
    assets.mapSource(sourceUrl, File(wallFilePath));
    SetWallpaperFlow.screenOpener = (_, _) async => SetWallpaperChoice(
      WallpaperTarget.home,
      placed: PlacedWallpaper(path: placedPath, placement: const WallpaperPlacement()),
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: Center(
                      child: SetWallpaperButton(url: sourceUrl, wallpaperSource: WallpaperSource.wallhaven),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();
    expect(find.text(l10n.coreTryAgain), findsOneWidget);

    Navigator.of(tester.element(find.byType(SetWallpaperButton))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(SetWallpaperButton), findsNothing);
    final int attemptsBeforeRetry = client.requests.length;
    client.status = aw.WallpaperOperationStatus.applied;
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests.length, attemptsBeforeRetry + 1);
    expect(client.requests.map((request) => request.source.filePath), everyElement(placedPath));
    await tester.runAsync(() async {
      for (int attempt = 0; attempt < 20 && await File(placedPath).exists(); attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await File(placedPath).exists(), isFalse);
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a set that finishes after the user left still shows its result', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client(status: aw.WallpaperOperationStatus.failed);
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SizedBox()),
      ),
    );
    await tester.pumpAndSettle();

    expect(analytics.events.whereType<SetWallEvent>().single.result, BinaryResultValue.failure);
  });

  group('tune badge', () {
    testWidgets('has a 48 by 48 hit area', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      aw.AsyncWallpaper.debugSetClient(_Client());
      await pumpButton(tester, label: 'Set');

      expect(tester.getSize(find.byKey(const ValueKey<String>('set-tune-badge'))), const Size(48, 48));
    });

    testWidgets('opens the Set screen and does not apply', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, label: 'Set');

      await tester.tap(find.byKey(const ValueKey<String>('set-tune-badge')));
      await tester.pumpAndSettle();

      expect(setScreen, findsOneWidget);
      expect(client.requests, isEmpty);
    });

    testWidgets('does not steal the tap from the pill', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, label: 'Set');

      await tester.tap(find.text(l10n.coreSet));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(setScreen, findsNothing);
      expect(client.requests.single.target, aw.WallpaperTarget.home);
    });

    testWidgets('is absent while the default is ask', (tester) async {
      aw.AsyncWallpaper.debugSetClient(_Client());
      await pumpButton(tester, label: 'Set');

      expect(find.byKey(const ValueKey<String>('set-tune-badge')), findsNothing);
    });
  });

  group('position studio entry', () {
    testWidgets('keeps the original source identity while the position studio opens', (tester) async {
      final Completer<StudioResult?> studio = Completer<StudioResult?>();
      final List<String> opened = <String>[];
      SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) {
        opened.add(url);
        return studio.future;
      };
      await pumpButton(tester, thumbnailUrl: thumbnailFilePath);

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pump();

      expect(find.byType(PrismLoader), findsOneWidget);
      expect(opened, <String>['/tmp/wall.png']);
      studio.complete(null);
      await tester.pumpAndSettle();

      expect(opened, <String>['/tmp/wall.png']);
      expect(find.byType(PrismLoader), findsNothing);
    });

    testWidgets('Adjust opens the studio with the wall and its entry point', (tester) async {
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final List<(String, String?, String?)> opened = <(String, String?, String?)>[];
      SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async {
        opened.add((url, thumbnailUrl, entryPoint));
        return null;
      };
      await pumpButton(tester, thumbnailUrl: thumbnailFilePath, entryPoint: 'wallpaper_detail');

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle();

      expect(opened, [('/tmp/wall.png', thumbnailFilePath, 'wallpaper_detail')]);
      expect(client.requests, isEmpty);
    });

    testWidgets('by default the studio opens as the WallpaperPositionRoute with the wall, thumbnail and entry point', (
      tester,
    ) async {
      registerFallbackValue(WallpaperPositionRoute(imageUrl: 'unused'));
      final _MockStackRouter router = _MockStackRouter();
      PageRouteInfo<dynamic>? pushed;
      when(() => router.push<StudioResult>(any())).thenAnswer((invocation) async {
        pushed = invocation.positionalArguments.first as PageRouteInfo<dynamic>;
        return null;
      });
      aw.AsyncWallpaper.debugSetClient(_Client());
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          builder: (context, child) => StackRouterScope(controller: router, stateHash: 0, child: child!),
          home: Scaffold(
            body: SetWallpaperButton(
              url: '/tmp/wall.png',
              thumbnailUrl: thumbnailFilePath,
              entryPoint: 'download_screen',
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle();

      expect(pushed?.routeName, WallpaperPositionRoute.name);
      final WallpaperPositionRouteArgs args = pushed!.args! as WallpaperPositionRouteArgs;
      expect(
        (args.imageUrl, args.thumbnailUrl, args.entryPoint),
        ('/tmp/wall.png', thumbnailFilePath, 'download_screen'),
      );
    });

    testWidgets('Adjust places the wall, and Set applies the placed file with the studio fit and entry point', (
      tester,
    ) async {
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final String placedPath = placedWallFile();
      final List<(String, String?)> opened = <(String, String?)>[];
      SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async {
        opened.add((url, entryPoint));
        return PlacedWallpaper(
          path: placedPath,
          placement: const WallpaperPlacement(fit: PlacementFit.fitBlur),
        );
      };
      await pumpButton(tester, thumbnailUrl: thumbnailFilePath, entryPoint: 'wallpaper_detail');

      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle();
      expect(opened, <(String, String?)>[('/tmp/wall.png', 'wallpaper_detail')]);
      expect(client.requests, isEmpty);

      await setOn(tester, WallpaperTarget.home);

      expect(client.requests.map((r) => (r.target, r.source.filePath)), <(aw.WallpaperTarget, String)>[
        (aw.WallpaperTarget.home, placedPath),
      ]);
      final Map<String, Object?> wire = analytics.events.whereType<SetWallEvent>().single.toWireParameters();
      expect(wire, containsPair('fit', 'studio_fitBlur'));
      expect(wire, containsPair('entry_point', 'wallpaper_detail'));
    });
  });

  group('different wallpaper for lock screen', () {
    PairPick pick() => PairPick(
      source: PairSource.favourites,
      candidate: PairCandidate(fullUrl: '/tmp/lock.png', thumbnailUrl: lockFilePath),
    );

    Future<void> openPair(WidgetTester tester) async {
      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.setScreenPairLock));
      await tester.pumpAndSettle(const Duration(seconds: 2));
    }

    testWidgets('sets this wall on the home screen and the pick on the lock screen', (tester) async {
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      String? excluded;
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async {
        excluded = excludeUrl;
        return pick();
      };
      await pumpButton(tester, entryPoint: 'wallpaper_detail');

      await openPair(tester);

      expect(excluded, '/tmp/wall.png');
      expect(client.requests.map((r) => (r.target, r.source.filePath)), [
        (aw.WallpaperTarget.home, wallFilePath),
        (aw.WallpaperTarget.lock, lockFilePath),
      ]);
      final SetWallPairEvent event = analytics.events.whereType<SetWallPairEvent>().single;
      expect(event.toWireParameters(), {
        'home_source': 'wallpaper_detail',
        'lock_source': 'favourites',
        'result': 'success',
      });
      expect(analytics.events.whereType<SetWallEvent>(), isEmpty);
    });

    testWidgets('a rendered pair keeps the acquired original in history', (tester) async {
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final store = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(store);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => '${assets.directory.path}/scratch',
      );
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => pick();
      final renderedPath = assets.createImageSync('pair-rendered.png').path;
      await pumpButton(tester, prepareAuthorized: (_) async => renderedPath);
      await openPair(tester);
      expect(client.requests.first.source.filePath, renderedPath);
      expect(store.items().where((item) => item.target == 'home').single.fullUrl, wallFilePath);
      expect(store.items().where((item) => item.target == 'lock').single.fullUrl, '/tmp/lock.png');
    });

    testWidgets('More is hidden when the device cannot set the lock screen', (tester) async {
      aw.AsyncWallpaper.debugSetClient(
        _Client(
          capabilities: const aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true),
        ),
      );
      await pumpButton(tester);

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('set-screen-more')), findsNothing);
    });

    testWidgets('closing the picker sets nothing', (tester) async {
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => null;
      await pumpButton(tester);

      await openPair(tester);

      expect(client.requests, isEmpty);
    });

    testWidgets('a lock screen failure says the home screen was set and retries only the lock screen', (tester) async {
      final _Client client = _Client()
        ..statusFor[aw.WallpaperTarget.lock] = aw.WallpaperOperationStatus.failed
        ..errorCode = 'timeout';
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => pick();
      await pumpButton(tester);

      await openPair(tester);

      expect(find.text('Home screen set. Lock screen failed.'), findsOneWidget);
      expect(analytics.events.whereType<SetWallPairEvent>().single.result, 'partial');
      final int before = client.requests.length;
      client.statusFor.clear();
      await tester.tap(find.text('Retry lock screen'));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests.skip(before).map((r) => (r.target, r.source.filePath)), [
        (aw.WallpaperTarget.lock, lockFilePath),
      ]);
      expect(analytics.events.whereType<SetWallPairEvent>().last.result, 'success');
    });

    testWidgets('a home screen failure sets nothing on the lock screen and retries the whole pair', (tester) async {
      final _Client client = _Client()
        ..statusFor[aw.WallpaperTarget.home] = aw.WallpaperOperationStatus.failed
        ..errorCode = 'timeout';
      aw.AsyncWallpaper.debugSetClient(client);
      SetWallpaperFlow.pairPicker = (context, {excludeUrl}) async => pick();
      var prepares = 0;
      await pumpButton(
        tester,
        prepareAuthorized: (_) async {
          prepares++;
          return wallFilePath;
        },
      );

      await openPair(tester);

      expect(prepares, 1);
      expect(client.requests.where((r) => r.target == aw.WallpaperTarget.lock), isEmpty);
      expect(analytics.events.whereType<SetWallPairEvent>().single.result, 'failure');
      client.statusFor.clear();
      await tester.tap(find.text(l10n.coreTryAgain));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(prepares, 1);
      expect(client.requests.last.target, aw.WallpaperTarget.lock);
    });
  });

  for (final bool placed in <bool>[false, true]) {
    testWidgets(
      'setting the lock screen with the phone after a partial Both set keeps both restore entries for Undo (placed: $placed)',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '${assets.directory.path}/scratch',
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          ),
        );
        final store = WallpaperHistoryStore(settings);
        getIt.registerSingleton<WallpaperHistoryStore>(store);
        await store.record(
          AppliedWallpaper(
            id: 'previous-home',
            source: 'local',
            thumbnailUrl: wallFilePath,
            fullUrl: wallFilePath,
            target: WallpaperTarget.home.name,
            appliedAt: DateTime(2025),
          ),
        );
        await store.record(
          AppliedWallpaper(
            id: 'previous-lock',
            source: 'local',
            thumbnailUrl: lockFilePath,
            fullUrl: lockFilePath,
            target: WallpaperTarget.lock.name,
            appliedAt: DateTime(2025, 1, 2),
          ),
        );
        final String sourcePath = assets.createImageSync('partial-both-source-$placed.png').path;
        final String? placedPath = placed ? placedWallFile() : null;
        final client = _Client()
          ..scriptedResults.addAll(<aw.WallpaperOperationResult>[
            const aw.WallpaperOperationResult(
              status: aw.WallpaperOperationStatus.failed,
              requestedTarget: aw.WallpaperTarget.both,
              errorCode: 'partial-apply',
              home: aw.WallpaperTargetResult(status: aw.WallpaperTargetStatus.applied),
              lock: aw.WallpaperTargetResult(status: aw.WallpaperTargetStatus.failed),
            ),
          ]);
        aw.AsyncWallpaper.debugSetClient(client);
        const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          cropChannel,
          (MethodCall call) async => 'content://com.hash.prism.wallpaper_crop/wallpaper_crop/wallpaper.jpg',
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, null));
        if (placedPath != null) {
          SetWallpaperFlow.screenOpener = (_, _) async => SetWallpaperChoice(
            WallpaperTarget.both,
            placed: PlacedWallpaper(path: placedPath, placement: const WallpaperPlacement()),
          );
        }
        await pumpButton(tester, target: placed ? null : WallpaperTarget.both, url: sourcePath);

        await tester.tap(
          find.bySemanticsLabel(placed ? l10n.coreSetWallpaper : l10n.coreSetWallpaperOn(l10n.coreBothScreens)),
        );
        await tester.pumpAndSettle(const Duration(seconds: 2));
        await tester.tap(find.text(l10n.coreWallpaperSetWithPhone));
        await tester.pumpAndSettle(const Duration(seconds: 2));
        if (placedPath != null) {
          await tester.runAsync(() async {
            for (int attempt = 0; attempt < 20 && await File(placedPath).exists(); attempt++) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
            expect(await File(placedPath).exists(), isFalse);
          });
        }
        expect(find.text(l10n.coreUndo), findsOneWidget);
        await tester.tap(find.text(l10n.coreUndo));
        await settleUndoIo(tester);
        await tester.pumpAndSettle(const Duration(seconds: 2));

        expect(client.requests.skip(2).map((request) => request.target), <aw.WallpaperTarget>[
          aw.WallpaperTarget.home,
          aw.WallpaperTarget.lock,
        ]);
        expect(client.requests.skip(2).map((request) => request.source.filePath), <String>[wallFilePath, lockFilePath]);
        expect(store.items().map((item) => item.id).toSet(), <String>{'previous-home', 'previous-lock'});
      },
    );
  }

  for (final bool fromStudio in <bool>[true, false]) {
    testWidgets('a placed wall ${fromStudio ? 'from the studio' : 'from a readability fix only'} tracks its own fit', (
      tester,
    ) async {
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester);
      unawaited(
        SetWallpaperFlow.apply(
          tester.element(find.byType(SetWallpaperButton)),
          url: wallFilePath,
          choice: SetWallpaperChoice(
            WallpaperTarget.home,
            placed: PlacedWallpaper(
              path: placedWallFile(),
              placement: const WallpaperPlacement(
                fixes: <ReadabilityFix>[ReadabilityFix(ReadabilityZone.clock, ReadabilityFixKind.dim)],
              ),
              fromStudio: fromStudio,
            ),
          ),
          recordHistory: false,
        ),
      );
      await settleUndoIo(tester);
      await tester.pumpAndSettle();

      expect(
        analytics.events.whereType<SetWallEvent>().single.toWireParameters(),
        containsPair('fit', fromStudio ? 'studio_fill' : 'readability_fix'),
      );
      expect(analytics.events.whereType<WallpaperPlacementAppliedEvent>(), hasLength(fromStudio ? 1 : 0));
    });
  }

  testWidgets('a placed Both retry keeps the original for a later phone retry', (tester) async {
    final placedPath = placedWallFile();
    final client = _Client()
      ..scriptedResults.addAll(const <aw.WallpaperOperationResult>[
        aw.WallpaperOperationResult(
          status: aw.WallpaperOperationStatus.failed,
          requestedTarget: aw.WallpaperTarget.both,
        ),
        aw.WallpaperOperationResult(
          status: aw.WallpaperOperationStatus.failed,
          requestedTarget: aw.WallpaperTarget.both,
        ),
        aw.WallpaperOperationResult(
          status: aw.WallpaperOperationStatus.failed,
          requestedTarget: aw.WallpaperTarget.both,
          errorCode: 'partial-apply',
          home: aw.WallpaperTargetResult(status: aw.WallpaperTargetStatus.applied),
          lock: aw.WallpaperTargetResult(status: aw.WallpaperTargetStatus.failed),
        ),
      ]);
    aw.AsyncWallpaper.debugSetClient(client);
    String? cropSource;
    const cropChannel = MethodChannel('prism/wallpaper_crop');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, (call) async {
      cropSource = call.arguments as String;
      return 'content://prism/original';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, null));
    SetWallpaperFlow.screenOpener = (_, _) async => SetWallpaperChoice(
      WallpaperTarget.both,
      placed: PlacedWallpaper(path: placedPath, placement: const WallpaperPlacement()),
    );
    await pumpButton(tester, url: wallFilePath);
    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.coreWallpaperSetWithPhone));
    await tester.pumpAndSettle();

    expect(cropSource, wallFilePath);
    expect(client.requests.last.strategy, aw.WallpaperApplyStrategy.systemCropper);
    expect(analytics.events.whereType<SetWallEvent>().map((event) => event.result), <BinaryResultValue>[
      BinaryResultValue.failure,
      BinaryResultValue.failure,
      BinaryResultValue.success,
    ]);
  });

  testWidgets('Match accent shows on the success snackbar when the screen offers it', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    aw.AsyncWallpaper.debugSetClient(_Client());
    int matched = 0;
    await pumpButton(tester, onMatchAccent: () => matched++);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Match accent'));
    await tester.pump();

    expect(matched, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a plugin error while reading capabilities does not stop a saved default from applying', (tester) async {
    await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
    final _Client client = _Client()..capabilitiesError = StateError('channel down');
    aw.AsyncWallpaper.debugSetClient(client);
    await pumpButton(tester);

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(client.requests.single.target, aw.WallpaperTarget.home);
  });

  testWidgets('an unexpected error while opening Adjust tells the user instead of failing silently', (tester) async {
    aw.AsyncWallpaper.debugSetClient(_Client());
    SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async =>
        throw StateError('router gone');
    final List<MethodCall> toasts = <MethodCall>[];
    await pumpButton(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('PonnamKarthik/fluttertoast'), (
      call,
    ) async {
      toasts.add(call);
      return true;
    });

    await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
    await tester.pumpAndSettle();

    expect(
      toasts.any(
        (call) =>
            call.method == 'showToast' && (call.arguments as Map)['msg'] == "Couldn't set the wallpaper. Try again.",
      ),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  group('prepareSource', () {
    final List<MethodCall> toasts = <MethodCall>[];

    Future<void> pumpPrepared(WidgetTester tester, Future<String> Function() prepareSource) async {
      await pumpButton(tester, prepareSource: prepareSource);
      toasts.clear();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (call) async {
          toasts.add(call);
          return true;
        },
      );
    }

    bool toasted(String message) =>
        toasts.any((call) => call.method == 'showToast' && (call.arguments as Map)['msg'] == message);

    testWidgets('changing variants while a prepared image loads cancels the old tap', (tester) async {
      final Completer<String> prepared = Completer<String>();
      var preparations = 0;
      Widget button({required String id, required String url}) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SetWallpaperButton(
            key: const ValueKey<String>('set-variant'),
            url: url,
            wallpaperId: id,
            wallpaperSource: WallpaperSource.prism,
            prepareSource: () {
              preparations++;
              return prepared.future;
            },
          ),
        ),
      );

      await tester.pumpWidget(button(id: 'wall-a', url: '/tmp/wall-a.png'));
      await tester.tap(find.bySemanticsLabel(RegExp('^${l10n.coreSetWallpaper}')));
      await tester.pump();
      expect(preparations, 1);

      await tester.pumpWidget(button(id: 'wall-b', url: '/tmp/wall-b.png'));
      prepared.complete('/tmp/prepared-a.png');
      await tester.pumpAndSettle();

      expect(find.byType(ClockOverlay), findsNothing);
    });

    testWidgets('authorized rendering stays busy and reports edit errors without applying', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final ready = Completer<String>();
      var preparations = 0;
      await pumpButton(
        tester,
        prepareAuthorized: (source) {
          preparations++;
          return ready.future;
        },
      );
      toasts.clear();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (call) async {
          toasts.add(call);
          return true;
        },
      );
      final button = find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen));
      await tester.tap(button);
      await tester.pump();
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isTrue);
      await tester.tap(button);
      await tester.pump();
      expect(preparations, 1);
      ready.completeError(StateError('render failed'));
      await tester.pumpAndSettle();
      expect(client.requests, isEmpty);
      expect(toasted(l10n.coreWallpaperEditApplyColorFailed), isTrue);
      expect(toasted(l10n.coreWallpaperSaveFailed), isFalse);
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a saved default target sets the prepared file, not the url', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final String preparedPath = assets.createImageSync('tinted.png').path;
      int prepared = 0;
      await pumpPrepared(tester, () async {
        prepared++;
        return preparedPath;
      });

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(prepared, 1);
      expect(client.requests.single.source.filePath, preparedPath);
    });

    testWidgets('prepares before the Set screen opens and opens the studio on the prepared file', (tester) async {
      aw.AsyncWallpaper.debugSetClient(_Client());
      String? studioUrl;
      final String preparedPath = assets.createImageSync('tinted.png').path;
      SetWallpaperFlow.studioOpener = (context, {required url, thumbnailUrl, entryPoint}) async {
        studioUrl = url;
        return null;
      };
      int prepared = 0;
      await pumpPrepared(tester, () async {
        prepared++;
        return preparedPath;
      });

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaper));
      await tester.pumpAndSettle();
      expect(prepared, 1);
      expect(setScreen, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await tester.pumpAndSettle();

      expect(studioUrl, preparedPath);
    });

    testWidgets('shows the busy state while preparing and ignores a second tap', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      final String preparedPath = assets.createImageSync('tinted.png').path;
      final Completer<String> ready = Completer<String>();
      int prepared = 0;
      await pumpPrepared(tester, () {
        prepared++;
        return ready.future;
      });

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pump();
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isTrue);
      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pump();
      expect(prepared, 1);

      ready.complete(preparedPath);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(client.requests.single.source.filePath, preparedPath);
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isFalse);
    });

    testWidgets('a failed prepare tells the user, sets nothing and can be tried again', (tester) async {
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      final _Client client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      int prepared = 0;
      await pumpPrepared(tester, () {
        prepared++;
        return Future<String>.error(StateError('render failed'));
      });

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle();

      expect(toasted("Couldn't apply the colour. Try again."), isTrue);
      expect(client.requests, isEmpty);
      expect(setScreen, findsNothing);
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isFalse);

      await tester.tap(find.bySemanticsLabel(l10n.coreSetWallpaperOn(l10n.coreHomeScreen)));
      await tester.pumpAndSettle();
      expect(prepared, 2);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  for (final status in <aw.WallpaperOperationStatus>[
    aw.WallpaperOperationStatus.cancelled,
    aw.WallpaperOperationStatus.unsupported,
  ]) {
    testWidgets('a placed wall releases its temporary file after ${status.name}', (tester) async {
      final client = _Client(status: status);
      aw.AsyncWallpaper.debugSetClient(client);
      final path = placedWallFile();
      SetWallpaperFlow.screenOpener = (_, _) async => SetWallpaperChoice(
        WallpaperTarget.home,
        placed: PlacedWallpaper(path: path, placement: const WallpaperPlacement()),
      );
      await pumpButton(tester);

      await openSetScreen(tester);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(await File(path).exists(), isFalse);
      });
      expect(client.requests, hasLength(1));
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('a placed wall stays available while the system wallpaper preview is pending', (tester) async {
    final client = _Client(status: aw.WallpaperOperationStatus.previewOpened);
    aw.AsyncWallpaper.debugSetClient(client);
    final path = placedWallFile();
    SetWallpaperFlow.screenOpener = (_, _) async => SetWallpaperChoice(
      WallpaperTarget.home,
      placed: PlacedWallpaper(path: path, placement: const WallpaperPlacement()),
    );
    await pumpButton(tester);

    await openSetScreen(tester);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await File(path).exists(), isTrue);
      await File(path).parent.delete(recursive: true);
    });
  });

  testWidgets('Adjust then pair reuses the prepared source even when the home screen is retried', (tester) async {
    final client = _Client()..statusFor[aw.WallpaperTarget.home] = aw.WallpaperOperationStatus.failed;
    aw.AsyncWallpaper.debugSetClient(client);
    final preparedPath = assets.createImageSync('prepared-once.png').path;
    var prepares = 0;
    SetWallpaperFlow.studioOpener = (_, {required url, thumbnailUrl, entryPoint}) async => null;
    SetWallpaperFlow.pairPicker = (_, {excludeUrl}) async => PairPick(
      source: PairSource.favourites,
      candidate: PairCandidate(fullUrl: '/tmp/lock.png', thumbnailUrl: lockFilePath),
    );
    await pumpButton(
      tester,
      prepareAuthorized: (_) async {
        prepares++;
        return preparedPath;
      },
    );
    await openSetScreen(tester);
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
    await tester.pumpAndSettle();
    expect(prepares, 1);
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.setScreenPairLock));
    await tester.pumpAndSettle();
    expect(prepares, 1);
    expect(client.requests.first.source.filePath, preparedPath);

    client.statusFor.clear();
    await tester.tap(find.text(l10n.coreTryAgain));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(prepares, 1);
    expect(client.requests.last.target, aw.WallpaperTarget.lock);
  });

  group('a failure while getting a wall ready', () {
    late List<String> toastMessages;

    void recordToasts(WidgetTester tester) {
      toastMessages = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (call) async {
          if (call.method == 'showToast') toastMessages.add((call.arguments as Map)['msg'] as String);
          return true;
        },
      );
    }

    bool userSaw(String message) => toastMessages.contains(message) || find.text(message).evaluate().isNotEmpty;

    Future<void> installAccess(
      WidgetTester tester, {
      required bool Function() fail,
      String code = 'unavailable',
    }) async {
      final backend = CoinsTestBackend();
      await backend.install();
      // A granted original is checked against the scratch folders before history keeps it.
      const MethodChannel pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        (_) async => '${assets.directory.path}/scratch',
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(pathProvider, null));
      backend.onCall = (name, input) async {
        if (fail()) throw FirebaseFunctionsException(code: code, message: 'Server unavailable');
        if (input['mode'] == 'quote') {
          return <String, dynamic>{'status': 'quoted', 'requiredCoins': 0, 'currentBalance': 100};
        }
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${input['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 100,
        };
      };
    }

    testWidgets('a pair whose lock wall cannot be read tells the user and does not throw', (tester) async {
      aw.AsyncWallpaper.debugSetClient(_Client());
      SetWallpaperFlow.screenOpener = (_, _) async => const SetWallpaperChoice.pair();
      SetWallpaperFlow.pairPicker = (_, {excludeUrl}) async => PairPick(
        source: PairSource.favourites,
        candidate: PairCandidate(fullUrl: '/tmp/missing-lock.png', thumbnailUrl: lockFilePath),
      );
      await pumpButton(tester);
      recordToasts(tester);
      Object? error;
      var finished = false;

      unawaited(
        SetWallpaperFlow.run(
          tester.element(find.byType(SetWallpaperButton)),
          url: '/tmp/wall.png',
        ).then<void>((_) {}, onError: (Object e) => error = e).whenComplete(() => finished = true),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(finished, isTrue);
      expect(error, isNull);
      expect(userSaw(l10n.coreWallpaperOfflineUnavailable), isTrue);
    });

    for (final signOut in <bool>[false, true]) {
      testWidgets('a lock retry access failure preserves home or cancels after sign-out ($signOut)', (tester) async {
        var failAccess = false;
        await installAccess(
          tester,
          fail: () {
            if (failAccess && signOut) app_state.prismUser = app_constants.createGuestPrismUser();
            return failAccess;
          },
        );
        assets.mapSource('https://signed.test/protected-lock', File(lockFilePath));
        final client = _Client()
          ..statusFor[aw.WallpaperTarget.lock] = aw.WallpaperOperationStatus.failed
          ..errorCode = 'timeout';
        aw.AsyncWallpaper.debugSetClient(client);
        SetWallpaperFlow.pairPicker = (_, {excludeUrl}) async => PairPick(
          source: PairSource.favourites,
          candidate: PairCandidate(
            fullUrl: '',
            thumbnailUrl: lockFilePath,
            wallpaperId: 'protected-lock',
            wallpaperSource: WallpaperSource.prism,
          ),
        );
        await pumpButton(tester);
        recordToasts(tester);
        await openSetScreen(tester);
        await tester.tap(find.byKey(const ValueKey<String>('set-screen-more')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.setScreenPairLock));
        await settleUndoIo(tester);
        await tester.pumpAndSettle();
        expect(find.text(l10n.coreWallpaperHomeSetLockFailed), findsOneWidget);
        final int before = client.requests.length;

        toastMessages.clear();
        failAccess = true;
        client.statusFor.clear();
        await tester.tap(find.text(l10n.coreRetryOnScreen(l10n.coreLockScreen)));
        await tester.pumpAndSettle(const Duration(seconds: 2));

        expect(tester.takeException(), isNull);
        expect(client.requests.skip(before), isEmpty);
        expect(userSaw(l10n.coreWallpaperHomeSetLockFailed), !signOut);
        if (signOut) expect(toastMessages, isEmpty);
      });
    }

    for (final (String code, bool online, String message) in <(String, bool, String)>[
      ('unknown', false, l10n.coreWallpaperOfflineUnavailable),
      ('unavailable', true, l10n.coreWallpaperErrorGeneric),
      ('permission-denied', true, l10n.economyCollectionRequirementsUnmet),
    ]) {
      testWidgets('Set on a protected wall that fails with $code says why', (tester) async {
        await installAccess(tester, fail: () => true, code: code);
        getIt.registerSingleton<ConnectivityService>(_Connectivity(online));
        await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
        aw.AsyncWallpaper.debugSetClient(_Client());
        await pumpButton(tester, url: '', wallpaperId: 'qa-wall', source: WallpaperSource.prism, label: 'Set');
        recordToasts(tester);
        await tester.tap(find.text('Set'));
        await settleUndoIo(tester);
        await tester.pumpAndSettle(const Duration(seconds: 2));

        expect(toastMessages, <String>[message]);
      });
    }

    testWidgets('switching accounts during an offline probe suppresses the Set failure toast', (tester) async {
      await installAccess(tester, fail: () => true);
      final Completer<bool> probe = Completer<bool>();
      getIt.registerSingleton<ConnectivityService>(_AsyncConnectivity(() => probe.future));
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      aw.AsyncWallpaper.debugSetClient(_Client());
      await pumpButton(tester, url: '', wallpaperId: 'qa-wall', source: WallpaperSource.prism, label: 'Set');
      recordToasts(tester);
      await tester.tap(find.text('Set'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      app_state.prismUser = profileUser(id: 'other-user');
      probe.complete(false);
      await settleUndoIo(tester);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(toastMessages, isEmpty);
    });

    test('not_available is not retryable', () {
      const WallpaperSetResult result = WallpaperSetResult(
        WallpaperSetStatus.failed,
        WallpaperService.failedMessage,
        errorCode: 'not_available',
      );
      expect(result.canRetry, isFalse);
    });

    testWidgets('Try again on a protected wall tells the user when access fails', (tester) async {
      var failAccess = false;
      await installAccess(tester, fail: () => failAccess);
      await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
      assets.mapSource('https://signed.test/retry-wall', File(wallFilePath));
      final client = _Client(status: aw.WallpaperOperationStatus.failed)..errorCode = 'timeout';
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'retry-wall', url: '');
      recordToasts(tester);
      unawaited(
        SetWallpaperFlow.apply(
          tester.element(find.byType(SetWallpaperButton)),
          url: 'https://signed.test/retry-wall',
          choice: const SetWallpaperChoice(WallpaperTarget.home),
          wallpaperSource: WallpaperSource.prism,
          wallpaperId: 'retry-wall',
          recordHistory: false,
        ),
      );
      await settleUndoIo(tester);
      await tester.pumpAndSettle();
      expect(find.text(l10n.coreTryAgain), findsOneWidget);
      final int before = client.requests.length;

      failAccess = true;
      toastMessages.clear();
      await tester.tap(find.text(l10n.coreTryAgain));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(tester.takeException(), isNull);
      expect(client.requests, hasLength(before));
      expect(userSaw(l10n.coreWallpaperErrorGeneric), isTrue);
    });

    testWidgets('Set on a protected wall that cannot get access tells the user and returns a failure', (tester) async {
      await installAccess(tester, fail: () => true);
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');
      recordToasts(tester);
      final List<bool> busy = <bool>[];
      WallpaperSetResult? result;
      Object? error;

      unawaited(
        SetWallpaperFlow.run(
          tester.element(find.byType(SetWallpaperButton)),
          url: '',
          wallpaperId: 'protected-wall',
          wallpaperSource: WallpaperSource.prism,
          target: WallpaperTarget.home,
          onBusy: busy.add,
        ).then<void>((value) => result = value, onError: (Object e) => error = e),
      );
      await settleUndoIo(tester);
      await tester.pumpAndSettle();

      expect(error, isNull);
      expect(result?.isFailure, isTrue);
      expect(busy, <bool>[true, false]);
      expect(client.requests, isEmpty);
      expect(userSaw(l10n.coreWallpaperErrorGeneric), isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an access failure after signing out cancels without showing an error', (tester) async {
      await installAccess(
        tester,
        fail: () {
          app_state.prismUser = app_constants.createGuestPrismUser();
          return true;
        },
      );
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');
      recordToasts(tester);
      final List<bool> busy = <bool>[];
      WallpaperSetResult? result;
      Object? error;

      unawaited(
        SetWallpaperFlow.run(
          tester.element(find.byType(SetWallpaperButton)),
          url: '',
          wallpaperId: 'protected-wall',
          wallpaperSource: WallpaperSource.prism,
          target: WallpaperTarget.home,
          onBusy: busy.add,
        ).then<void>((value) => result = value, onError: (Object e) => error = e),
      );
      await settleUndoIo(tester);
      await tester.pumpAndSettle();

      expect(error, isNull);
      expect(result, isNull);
      expect(busy, <bool>[true, false]);
      expect(client.requests, isEmpty);
      expect(toastMessages, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an Adjust that cannot get access tells the user, and Set on the same screen asks again', (
      tester,
    ) async {
      var failAccess = true;
      await installAccess(tester, fail: () => failAccess);
      assets.mapSource('https://signed.test/protected-wall', File(wallFilePath));
      final client = _Client();
      aw.AsyncWallpaper.debugSetClient(client);
      var studioOpened = 0;
      SetWallpaperFlow.studioOpener = (_, {required url, thumbnailUrl, entryPoint}) async {
        studioOpened++;
        return null;
      };
      await pumpButton(tester, source: WallpaperSource.prism, wallpaperId: 'protected-wall', url: '');
      recordToasts(tester);
      await openSetScreen(tester);
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-adjust')));
      await settleUndoIo(tester);
      await tester.pumpAndSettle();

      expect(studioOpened, 0);
      expect(userSaw(l10n.coreWallpaperErrorGeneric), isTrue);
      expect(
        tester.widget<CircularMenuButton>(find.byType(CircularMenuButton, skipOffstage: false)).isLoading,
        isFalse,
      );

      failAccess = false;
      await tester.tap(find.byKey(const ValueKey<String>('set-screen-set')));
      await settleUndoIo(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(client.requests.map((request) => request.target), <aw.WallpaperTarget>[aw.WallpaperTarget.home]);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  test('defaultTarget reads the saved value and treats ask or junk as ask', () async {
    expect(SetWallpaperFlow.defaultTarget(), isNull);
    await settings.set(PersistenceKeys.defaultApplyTarget, 'lock');
    expect(SetWallpaperFlow.defaultTarget(), WallpaperTarget.lock);
    await settings.set(PersistenceKeys.defaultApplyTarget, 'ask');
    expect(SetWallpaperFlow.defaultTarget(), isNull);
    await settings.set(PersistenceKeys.defaultApplyTarget, 'sideways');
    expect(SetWallpaperFlow.defaultTarget(), isNull);
  });
}
