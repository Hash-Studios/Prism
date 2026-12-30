import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/edit_button.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/profile_user_fixture.dart';

class _OnlineConnectivity extends Fake implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => true;
}

class _FakeWallpaperClient implements WallpaperClient {
  final List<aw.StaticWallpaperRequest> applied = <aw.StaticWallpaperRequest>[];

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async => const aw.WallpaperCapabilities();

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    applied.add(request);
    return aw.WallpaperOperationResult(status: aw.WallpaperOperationStatus.applied, requestedTarget: request.target);
  }

  @override
  Future<aw.LiveWallpaperScreens> getLiveWallpaperScreens() async => const aw.LiveWallpaperScreens();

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoinsTestBackend backend;
  late OfflineAssetFixture assets;
  late _FakeWallpaperClient client;
  late List<String> toasts;
  late List<String> enqueuedLinks;
  final savedScreenOpener = SetWallpaperFlow.screenOpener;
  final savedSignIn = signedInActionSignIn;

  const enqueueChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
    PrismMediaHostApi.pigeonChannelCodec,
  );
  const listChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
    PrismMediaHostApi.pigeonChannelCodec,
  );

  setUp(() async {
    backend = CoinsTestBackend();
    await backend.install();
    getIt.registerSingleton<ConnectivityService>(_OnlineConnectivity());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    assets = await OfflineAssetFixture.create();
    assets.install(immediateResolver: true);
    client = _FakeWallpaperClient();
    aw.AsyncWallpaper.debugSetClient(client);
    toasts = <String>[];
    enqueuedLinks = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('PonnamKarthik/fluttertoast'), (call) async {
      if (call.method == 'showToast') {
        toasts.add((call.arguments as Map<Object?, Object?>)['msg'] as String? ?? '');
      }
      return true;
    });
    messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, (Object? message) async {
      final DownloadRequest req = (message! as List<Object?>).single! as DownloadRequest;
      enqueuedLinks.add(req.link);
      return <Object?>[OperationResult(success: true, message: req.link)];
    });
    messenger.setMockDecodedMessageHandler<Object?>(listChannel, (_) async {
      return <Object?>[DownloadItemsResult(success: true, items: const <String>[])];
    });
  });

  tearDown(() async {
    SetWallpaperFlow.screenOpener = savedScreenOpener;
    signedInActionSignIn = savedSignIn;
    aw.AsyncWallpaper.debugResetClient();
    WallpaperService.resetCapabilitiesCache();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('PonnamKarthik/fluttertoast'), null);
    messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, null);
    messenger.setMockDecodedMessageHandler<Object?>(listChannel, null);
    await OriginalAccessService.instance.complete(
      owner: app_state.prismUser.id,
      wallpaperId: 'wall-a',
      action: OriginalAccessAction.set,
    );
    await OriginalAccessService.instance.complete(
      owner: app_state.prismUser.id,
      wallpaperId: 'wall-a',
      action: OriginalAccessAction.download,
    );
    await OriginalAccessService.instance.complete(
      owner: app_state.prismUser.id,
      wallpaperId: 'wall-a',
      action: OriginalAccessAction.edit,
    );
    await getIt.reset();
    await assets.dispose();
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  testWidgets('SetWallpaperButton aborts before charging when the wall switches to another variant mid-tap', (
    tester,
  ) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    final Completer<Map<String, dynamic>> quoteGate = Completer<Map<String, dynamic>>();
    final List<Map<String, dynamic>> resolveCalls = <Map<String, dynamic>>[];
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'resolveOriginalAccess') {
        resolveCalls.add(params);
        if (params['mode'] == 'quote') return quoteGate.future;
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${params['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 95,
          'chargedCoins': 5,
          'basis': 'coins',
        };
      }
      return CoinsTestBackend.claimPayload;
    };

    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => SetWallpaperButton(
              url: '',
              wallpaperId: id,
              wallpaperSource: WallpaperSource.prism,
              isPremiumContent: true,
              target: WallpaperTarget.home,
              label: 'Set',
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Set'));
    await tester.pump();
    expect(resolveCalls.where((c) => c['mode'] == 'quote' && c['assetId'] == 'wall-a'), hasLength(1));

    // The user switches to another colour variant while wall-a's quote is still in flight.
    wallId.value = 'wall-b';
    await tester.pump();
    quoteGate.complete(<String, dynamic>{
      'status': 'quoted',
      'assetId': 'wall-a',
      'action': 'set',
      'requiredCoins': 5,
      'currentBalance': 100,
      'basis': 'coins',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Wall-a must not show a coin prompt, must not charge, and must not apply.
    expect(resolveCalls.where((c) => c['mode'] != 'quote'), isEmpty);
    expect(client.applied, isEmpty);
    expect(find.textContaining('· 5'), findsNothing);
  });

  testWidgets('a set that is already paid for finishes when the wall under the button changes', (tester) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    assets.mapSource('https://signed.test/wall-a', assets.createImageSync('paid.png'));
    final Completer<Map<String, dynamic>> grantGate = Completer<Map<String, dynamic>>();
    int charges = 0;
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name != 'resolveOriginalAccess') return CoinsTestBackend.claimPayload;
      if (params['mode'] == 'quote') {
        return <String, dynamic>{
          'status': 'quoted',
          'assetId': 'wall-a',
          'action': 'set',
          'requiredCoins': 5,
          'currentBalance': 100,
          'basis': 'coins',
        };
      }
      charges++;
      return grantGate.future;
    };
    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => SetWallpaperButton(
              url: '',
              wallpaperId: id,
              wallpaperSource: WallpaperSource.prism,
              isPremiumContent: true,
              target: WallpaperTarget.home,
              label: 'Set',
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Set'));
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.tap(find.text('Set as wallpaper').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(charges, 1);

    wallId.value = 'wall-b';
    await tester.pump();
    grantGate.complete(<String, dynamic>{
      'status': 'granted',
      'url': 'https://signed.test/wall-a',
      'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      'currentBalance': 95,
      'chargedCoins': 5,
      'basis': 'coins',
    });
    for (int i = 0; i < 20 && client.applied.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(client.applied, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a set that is already paid for finishes when a refresh replaces the button', (tester) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    assets.mapSource('https://signed.test/wall-a', assets.createImageSync('paid.png'));
    final Completer<Map<String, dynamic>> grantGate = Completer<Map<String, dynamic>>();
    int charges = 0;
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name != 'resolveOriginalAccess') return CoinsTestBackend.claimPayload;
      if (params['mode'] == 'quote') {
        return <String, dynamic>{
          'status': 'quoted',
          'assetId': 'wall-a',
          'action': 'set',
          'requiredCoins': 5,
          'currentBalance': 100,
          'basis': 'coins',
        };
      }
      charges++;
      return grantGate.future;
    };
    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => id == 'wall-b'
                ? const SizedBox()
                : SetWallpaperButton(
                    url: '',
                    wallpaperId: id,
                    wallpaperSource: WallpaperSource.prism,
                    isPremiumContent: true,
                    target: WallpaperTarget.home,
                    label: 'Set',
                  ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Set'));
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.tap(find.text('Set as wallpaper').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(charges, 1);

    wallId.value = 'wall-b';
    await tester.pump();
    expect(find.byType(SetWallpaperButton), findsNothing);
    grantGate.complete(<String, dynamic>{
      'status': 'granted',
      'url': 'https://signed.test/wall-a',
      'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      'currentBalance': 95,
      'chargedCoins': 5,
      'basis': 'coins',
    });
    for (int i = 0; i < 20 && client.applied.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(client.applied, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('SetWallpaperButton blocks a second tap while sign-in is pending', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final Completer<bool> signInCompleter = Completer<bool>();
    int signInCalls = 0;
    signedInActionSignIn = (_) {
      signInCalls++;
      return signInCompleter.future;
    };
    int openScreenCalls = 0;
    SetWallpaperFlow.screenOpener = (_, _) async {
      openScreenCalls++;
      return null;
    };

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SetWallpaperButton(
            url: 'https://example.com/wall.jpg',
            wallpaperId: 'wall-a',
            wallpaperSource: WallpaperSource.wallhaven,
            label: 'Set',
          ),
        ),
      ),
    );

    await tester.tap(find.text('Set'));
    await tester.pump();
    await tester.tap(find.text('Set'));
    await tester.pump();

    app_state.prismUser = profileUser(id: backend.userId);
    signInCompleter.complete(true);
    await tester.pumpAndSettle();

    expect(signInCalls, 1);
    expect(openScreenCalls, 1);
  });

  testWidgets('DownloadButton aborts before charging when the wall switches to another variant mid-tap', (
    tester,
  ) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    final Completer<Map<String, dynamic>> quoteGate = Completer<Map<String, dynamic>>();
    final List<Map<String, dynamic>> resolveCalls = <Map<String, dynamic>>[];
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'resolveOriginalAccess') {
        resolveCalls.add(params);
        if (params['mode'] == 'quote') return quoteGate.future;
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${params['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 95,
          'chargedCoins': 5,
          'basis': 'coins',
        };
      }
      return CoinsTestBackend.claimPayload;
    };

    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => DownloadButton(
              link: '',
              contentId: id,
              wallpaperSource: WallpaperSource.prism,
              isPremiumContent: true,
              label: 'Save',
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(resolveCalls.where((c) => c['mode'] == 'quote' && c['assetId'] == 'wall-a'), hasLength(1));

    // Switch to another colour variant before the quote answers.
    wallId.value = 'wall-b';
    await tester.pump();
    quoteGate.complete(<String, dynamic>{
      'status': 'quoted',
      'assetId': 'wall-a',
      'action': 'download',
      'requiredCoins': 5,
      'currentBalance': 100,
      'basis': 'coins',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(resolveCalls.where((c) => c['mode'] != 'quote'), isEmpty);
    expect(enqueuedLinks, isEmpty);
    expect(find.textContaining('· 5'), findsNothing);
  });

  testWidgets('DownloadButton aborts after sign-in when the wall changed while signing in', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final Completer<bool> signInCompleter = Completer<bool>();
    signedInActionSignIn = (_) => signInCompleter.future;
    final List<Map<String, dynamic>> resolveCalls = <Map<String, dynamic>>[];
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'resolveOriginalAccess') resolveCalls.add(params);
      return CoinsTestBackend.claimPayload;
    };

    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => DownloadButton(
              link: '',
              contentId: id,
              wallpaperSource: WallpaperSource.prism,
              isPremiumContent: true,
              label: 'Save',
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Save'));
    await tester.pump();
    wallId.value = 'wall-b';
    await tester.pump();
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    signInCompleter.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(resolveCalls, isEmpty);
  });

  testWidgets('EditButton aborts before charging when the wall switches mid-tap', (tester) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    final Completer<Map<String, dynamic>> quoteGate = Completer<Map<String, dynamic>>();
    final List<Map<String, dynamic>> resolveCalls = <Map<String, dynamic>>[];
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'resolveOriginalAccess') {
        resolveCalls.add(params);
        if (params['mode'] == 'quote') return quoteGate.future;
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${params['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 95,
          'chargedCoins': 5,
          'basis': 'coins',
        };
      }
      return CoinsTestBackend.claimPayload;
    };

    final ValueNotifier<String> wallId = ValueNotifier<String>('wall-a');
    addTearDown(wallId.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: wallId,
            builder: (_, String id, _) => EditButton(url: '', wallpaperId: id, wallpaperSource: WallpaperSource.prism),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(EditButton));
    await tester.pump();
    expect(resolveCalls.where((c) => c['mode'] == 'quote' && c['assetId'] == 'wall-a'), hasLength(1));

    wallId.value = 'wall-b';
    await tester.pump();
    quoteGate.complete(<String, dynamic>{
      'status': 'quoted',
      'assetId': 'wall-a',
      'action': 'edit',
      'requiredCoins': 5,
      'currentBalance': 100,
      'basis': 'coins',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(resolveCalls.where((c) => c['mode'] != 'quote'), isEmpty);
    expect(find.textContaining('· 5'), findsNothing);
  });

  testWidgets('EditButton blocks a second tap while sign-in is pending', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final Completer<bool> signInCompleter = Completer<bool>();
    int signInCalls = 0;
    signedInActionSignIn = (_) {
      signInCalls++;
      return signInCompleter.future;
    };

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: EditButton(url: '', wallpaperId: 'wall-a', wallpaperSource: WallpaperSource.prism),
        ),
      ),
    );

    await tester.tap(find.byType(EditButton));
    await tester.pump();
    await tester.tap(find.byType(EditButton));
    await tester.pump();

    signInCompleter.complete(false);
    await tester.pumpAndSettle();

    expect(signInCalls, 1);
  });

  testWidgets('stale free feed data never charges coins when server says wall became creator-priced or premium', (
    tester,
  ) async {
    app_state.prismUser = profileUser(id: backend.userId)..coins = 100;
    CoinsService.instance.applyServerBalance(100, ownerId: backend.userId);
    // Give the user a grace free save so expectsFreeOriginal is true for stale non-premium wall.
    CoinsService.instance.graceDownloadsUsedNotifier.value = 0;
    EconomyConfig.current = EconomyConfig.defaults;
    final List<Map<String, dynamic>> resolveCalls = <Map<String, dynamic>>[];
    String serverBehavior = 'creator_locked';
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'resolveOriginalAccess') {
        resolveCalls.add(params);
        if (serverBehavior == 'creator_locked') {
          return <String, dynamic>{
            'status': 'creator_locked',
            'assetId': params['assetId'],
            'wallId': 'doc-a',
            'requiredCoins': 40,
            'currentBalance': 100,
          };
        }
        if (params['maxCoins'] == 0) {
          return <String, dynamic>{'status': 'price_changed', 'requiredCoins': 20, 'currentBalance': 100};
        }
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${params['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 80,
          'chargedCoins': 20,
          'basis': 'coins',
        };
      }
      return CoinsTestBackend.claimPayload;
    };

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SetWallpaperButton(
            url: '',
            wallpaperId: 'wall-a',
            wallpaperSource: WallpaperSource.prism,
            target: WallpaperTarget.home,
            label: 'Set',
          ),
        ),
      ),
    );

    // 1. Wall became creator-priced on server: zero coins charged, nothing applied.
    await tester.tap(find.text('Set'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.applied, isEmpty);
    expect(resolveCalls.single['maxCoins'], 0);

    // 2. Wall became premium on server (cost 20): maxCoins 0 rejects, prompts user for 20 coins first.
    resolveCalls.clear();
    serverBehavior = 'premium';
    await tester.tap(find.text('Set'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Set as wallpaper · 20'), findsOneWidget);
    expect(resolveCalls, hasLength(1));
    expect(resolveCalls.single['maxCoins'], 0);
    expect(client.applied, isEmpty);
    Navigator.of(tester.element(find.text('Set as wallpaper · 20'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });
}
