import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wall_desktop.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/core/widgets/menu_button/primary_action_pill.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/views/widgets/coin_gate_sheet.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/ritual_probe.dart';
import '../../support/wait_for_real_io.dart';

class _MockWallpaperDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState>
    implements WallpaperDetailBloc {}

FeedItemEntity _desktopFeedItem(String id, {bool hasDesktop = true}) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/$id.jpg',
      thumbnailUrl: 'https://example.com/$id-thumb.jpg',
    ),
    desktop: hasDesktop
        ? WallDesktopVariant(
            version: id == 'desktop-a' ? 'aaaaaaaaaaaaaaaa' : 'bbbbbbbbbbbbbbbb',
            thumbnailUrl: 'https://example.com/$id-desktop-thumb.jpg',
            width: 2560,
            height: 1600,
          )
        : null,
  ),
);

class _OrderedAnalytics extends FakeAppAnalytics {
  _OrderedAnalytics(this.onTrack);

  final void Function(AnalyticsEvent event) onTrack;

  @override
  Future<void> track(AnalyticsEvent event) {
    onTrack(event);
    return super.track(event);
  }
}

class _RecordingStats extends Fake implements ViewStatsRepository {
  _RecordingStats({this.receipt = const WallpaperActionReceipt()});
  final WallpaperActionReceipt receipt;
  final List<(String, WallpaperAction)> actions = <(String, WallpaperAction)>[];

  @override
  Future<Result<WallpaperActionReceipt>> recordWallpaperAction(String wallId, WallpaperAction action) async {
    actions.add((wallId, action));
    return Result.success(receipt);
  }
}

const String _link = 'https://example.com/walls/sunset.jpg';
const String _encodedLink = 'https://example.com/walls/wall%231.jpg';
const String _ledgerKey = 'pendingDownloads_v2';
const String _legacyMarkerKey = 'pendingDownloadMarker';

const Map<String, Object> _spent = <String, Object>{
  'success': true,
  'changed': true,
  'previousBalance': 100,
  'currentBalance': 95,
  'delta': -5,
  'transactionId': 'spend_tx',
};

class _FailingRetainAssetStore extends OfflineAssetStore {
  _FailingRetainAssetStore({required this.cachedFile, required super.directory});

  final File cachedFile;
  bool retainAttempted = false;

  @override
  Future<File?> lookup(String source) async => cachedFile;

  @override
  Future<File> retain(String source, {File? file}) async {
    retainAttempted = true;
    throw FileSystemException('Could not persist the offline original.');
  }
}

class _CacheMissOfflineAssetStore extends OfflineAssetStore {
  _CacheMissOfflineAssetStore({required super.directory});

  @override
  Future<File?> lookup(String source) async => null;
}

class _SwitchingAccountAssetStore extends OfflineAssetStore {
  _SwitchingAccountAssetStore({required this.onLookup, required super.directory});

  final void Function() onLookup;

  @override
  Future<File?> lookup(String source) async {
    onLookup();
    return null;
  }
}

class _Connectivity extends Fake implements ConnectivityService {
  _Connectivity(this.online);

  final bool Function() online;

  @override
  Future<bool> hasConnection() async => online();

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

class _AsyncConnectivity extends Fake implements ConnectivityService {
  _AsyncConnectivity(this.probe);

  final Future<bool> Function() probe;

  @override
  Future<bool> hasConnection() => probe();

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpFavouriteCounts();
  setUpAll(() => registerFallbackValue(const OnPanelOpened()));
  final backend = CoinsTestBackend();
  late FakeAppAnalytics fakeAnalytics;
  late List<Map<String, dynamic>> spendCalls;
  late List<Object?> enqueued;
  late List<SaveMediaRequest> saved;
  late List<Object?> toastMessages;
  late bool enqueueSucceeds;
  late void Function() onEnqueue;
  late List<String> downloadsOnDisk;
  late Directory tempDir;
  late OfflineAssetFixture offlineFixture;
  late String tinted;

  const enqueueChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
    PrismMediaHostApi.pigeonChannelCodec,
  );
  const saveChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.saveMedia',
    PrismMediaHostApi.pigeonChannelCodec,
  );
  const listChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
    PrismMediaHostApi.pigeonChannelCodec,
  );
  const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

  /// Tells the service the server has [left] welcome saves and no daily one, as a spend reply does.
  Future<void> useGraceDownloads(int left) async {
    final prior = backend.onCall;
    backend.onCall = (name, parameters) async => <String, Object>{
      'success': true,
      'changed': false,
      'bypassed': true,
      'currentBalance': 100,
      'graceDownloadsLeft': left,
      'dailyFreeSaveDay': economyDayKey(DateTime.now()),
      'reason': 'grace_download',
    };
    await CoinsService.instance.spend(CoinSpendAction.wallpaperDownload);
    backend.onCall = prior;
  }

  setUp(() async {
    await backend.install();
    offlineFixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
    offlineFixture.install(immediateResolver: true);
    tinted = offlineFixture.createImageSync('tinted.png').path;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    fakeAnalytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = fakeAnalytics;
    spendCalls = <Map<String, dynamic>>[];
    enqueued = <Object?>[];
    saved = <SaveMediaRequest>[];
    toastMessages = <Object?>[];
    enqueueSucceeds = true;
    onEnqueue = () {};
    downloadsOnDisk = <String>[];
    tempDir = Directory.systemTemp.createTempSync('prism_dl_test');
    backend.onCall = (name, parameters) async {
      if (name == 'spendCoins') spendCalls.add(parameters);
      return _spent;
    };
    messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, (message) async {
      enqueued.add((message! as List<Object?>).single);
      onEnqueue();
      return <Object?>[OperationResult(success: enqueueSucceeds, message: enqueueSucceeds ? null : 'no space')];
    });
    messenger.setMockDecodedMessageHandler<Object?>(saveChannel, (message) async {
      saved.add((message! as List<Object?>).single! as SaveMediaRequest);
      return <Object?>[OperationResult(success: true)];
    });
    messenger.setMockDecodedMessageHandler<Object?>(
      listChannel,
      (_) async => <Object?>[DownloadItemsResult(success: true, items: downloadsOnDisk)],
    );
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']);
      return true;
    });
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
    );
    CoinsService.instance.isLinkDownloaded = (_) => false;
    app_state.prismUser.coins = 100;
    CoinsService.instance.balanceNotifier.value = 100;
    await useGraceDownloads(0);
    await getIt<SettingsLocalDataSource>().set('notificationPermissionPromptedV2', true);
  });

  tearDown(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, null);
    messenger.setMockDecodedMessageHandler<Object?>(saveChannel, null);
    messenger.setMockDecodedMessageHandler<Object?>(listChannel, null);
    messenger.setMockMethodCallHandler(toastChannel, null);
    AnalyticsRuntime.reset();
    AdConsent.instance = AdConsent();
    tempDir.deleteSync(recursive: true);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt<SettingsLocalDataSource>().delete(_ledgerKey);
    await getIt<SettingsLocalDataSource>().delete(_legacyMarkerKey);
    await getIt<SettingsLocalDataSource>().delete('pendingAiRefunds');
    CoinsService.instance.startPendingRetryWatch();
    await getIt<SettingsLocalDataSource>().delete('notificationPermissionPromptedV2');
    CoinsService.instance.abandonedDownloadAfter = const Duration(minutes: 2);
    CoinsService.instance.pendingRetryInterval = const Duration(seconds: 30);
    await offlineFixture.dispose();
  });

  Future<void> pump(
    WidgetTester tester, {
    bool premiumContent = false,
    String? title,
    String? creator,
    String contentId = 'wall-1',
    String sourceContext = 'detail',
    String? requestId,
    VoidCallback? onOpen,
    VoidCallback? onDownloaded,
    DownloadVariant? variant,
    WallDesktopVariant? desktop,
    DownloadSet? set,
    String link = _link,
    WallpaperSource source = WallpaperSource.wallhaven,
    bool owned = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(
            link: link,
            label: 'Save',
            isPremiumContent: premiumContent,
            contentId: contentId,
            wallpaperSource: source,
            sourceContext: sourceContext,
            requestId: requestId,
            wallpaperTitle: title,
            creatorName: creator,
            onOpenDownloads: onOpen,
            variant: variant,
            desktop: desktop,
            set: set,
            owned: owned,
            onDownloaded: onDownloaded,
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() => Future<void>.sync(CoinsService.instance.startPendingRetryWatch));
  }

  Future<void> pumpUntil(WidgetTester tester, bool Function() condition) async {
    final Stopwatch elapsed = Stopwatch()..start();
    while (!condition()) {
      if (elapsed.elapsed >= const Duration(seconds: 5)) {
        throw TimeoutException('Download action did not complete.');
      }
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(find.byType(PrimaryActionPill));
    await settle(tester);
  }

  Future<File> fixtureImage(WidgetTester tester, String name) async =>
      (await tester.runAsync(() => offlineFixture.createImage(name)))!;

  String semanticsLabel(WidgetTester tester) => tester.getSemantics(find.byType(PrimaryActionPill)).label;

  Iterable<DownloadResultEvent> results() => fakeAnalytics.events.whereType<DownloadResultEvent>();

  List<Map<String, dynamic>> ledger() {
    final String raw = getIt<SettingsLocalDataSource>().get<String>(_ledgerKey, defaultValue: '');
    return raw.isEmpty ? <Map<String, dynamic>>[] : (jsonDecode(raw) as List<Object?>).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> restart(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      final List<Map<String, dynamic>> refunds = <Map<String, dynamic>>[];
      backend.onCall = (name, parameters) async {
        refunds.add(parameters);
        return const <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 95,
          'currentBalance': 100,
          'delta': 5,
        };
      };
      CoinsService.instance.abandonedDownloadAfter = Duration.zero;
      await CoinsService.instance.refundAbandonedDownload();
      return refunds;
    }))!;
  }

  Future<dynamic> Function(String name, Map<String, dynamic> parameters) offlineRefunds() => (name, parameters) async {
    if (name == 'spendCoins') {
      spendCalls.add(parameters);
      return <String, Object>{..._spent, 'transactionId': 'spend_${backend.userId}_${parameters['requestId']}'};
    }
    throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
  };

  String txIdOf(int spendIndex) => 'spend_${backend.userId}_${spendCalls[spendIndex]['requestId']}';

  Iterable<Object?> refundedIds(List<Map<String, dynamic>> refunds) =>
      refunds.map((Map<String, dynamic> refund) => refund['transactionId']);

  void signOut() => app_state.prismUser = app_constants.createGuestPrismUser();

  void signInAgain() => app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = backend.userId
    ..loggedIn = true
    ..coins = 100;

  Completer<bool> holdSaves() {
    final Completer<bool> result = Completer<bool>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      enqueueChannel,
      (message) async {
        enqueued.add((message! as List<Object?>).single);
        onEnqueue();
        return <Object?>[OperationResult(success: await result.future)];
      },
    );
    return result;
  }

  group('price under the round icon', () {
    Future<void> pumpIcon(
      WidgetTester tester, {
      bool premiumContent = false,
      String link = _link,
      String contentId = 'wall-1',
      WallpaperSource source = WallpaperSource.wallhaven,
      DownloadVariant? variant,
    }) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: FlatMenuButtons(
              child: DownloadButton(
                link: link,
                isPremiumContent: premiumContent,
                contentId: contentId,
                wallpaperSource: source,
                variant: variant,
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('shows the coins the download costs', (tester) async {
      await pumpIcon(tester);
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);
      expect(find.bySemanticsLabel('Download. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
      expect(tester.getSize(find.byType(CircularMenuButton)), const Size.square(54));
    });

    testWidgets('counts the free downloads for screen readers and shows no coins', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      await pumpIcon(tester);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(find.bySemanticsLabel('Download. Free, 2 free downloads left'), findsOneWidget);
    });

    testWidgets('a premium wall costs coins even with free downloads left', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      await pumpIcon(tester, premiumContent: true);
      expect(find.text('${CoinPolicy.premiumWallpaperDownload}'), findsOneWidget);
    });

    testWidgets('Pro shows no price', (tester) async {
      app_state.prismUser.premium = true;
      await pumpIcon(tester);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(find.bySemanticsLabel('Download'), findsOneWidget);
    });

    testWidgets('a bundled starter wall shows no price on icon or pill', (tester) async {
      await pumpIcon(tester, link: '/starter-sunset.jpg', contentId: 'starter-sunset', source: WallpaperSource.prism);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(find.bySemanticsLabel('Download'), findsOneWidget);

      await pump(tester, link: '/starter-sunset.jpg', contentId: 'starter-sunset', source: WallpaperSource.prism);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(find.text('Save · Free'), findsOneWidget);
    });

    testWidgets('a colour variation of an already-saved Prism wall shows no price', (tester) async {
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        if (getIt.isRegistered<DownloadedWallIndex>()) await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(link: 'wall-1.jpg', id: 'wall-1', source: WallpaperSource.prism);
      final DownloadVariant tint = DownloadVariant(key: 'tint-ff0000', prepare: () async => '/tmp/tinted.jpg');
      await pumpIcon(tester, link: '', source: WallpaperSource.prism, variant: tint);
      expect(find.byType(PrismCoinIcon), findsNothing);
      expect(find.bySemanticsLabel('Download'), findsOneWidget);
    });

    testWidgets('switching accounts after a save shows the coin price for the new account on the icon', (tester) async {
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        if (getIt.isRegistered<DownloadedWallIndex>()) await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(
        link: _link,
        id: 'wall-1',
        source: WallpaperSource.wallhaven,
        ownerId: app_state.prismUser.id,
      );
      await pumpIcon(tester);
      expect(find.byType(PrismCoinIcon), findsNothing);

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'other-user'
        ..coins = 0;
      CoinsService.instance.resetSession();
      await tester.runAsync(() => useGraceDownloads(0));
      await tester.pump();
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);
    });
  });

  testWidgets('a save that opens the iOS guide asks for no notifications and no rating', (tester) async {
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    await settings.delete('notificationPermissionPromptedV2');
    await settings.set(RatePromptService.actionsKey, 5);
    await settings.set(AppSessionTracker.firstLaunchKey, '2026-01-01T00:00:00Z');
    int notificationChecks = 0;
    const MethodChannel messaging = MethodChannel('plugins.flutter.io/firebase_messaging');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(messaging, (call) async {
      if (call.method == 'Messaging#getNotificationSettings') notificationChecks++;
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(messaging, null);
      IosWallpaperGuideSession.shown = false;
      await settings.delete(RatePromptService.actionsKey);
    });

    IosWallpaperGuideSession.shown = false;
    await pump(tester);
    await tapSave(tester);
    expect(find.text('Open Photos'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    expect(notificationChecks, 0);
    expect(settings.get<int>(RatePromptService.actionsKey, defaultValue: 0), 6);

    await pump(tester, contentId: 'wall-2', link: 'https://example.com/second.jpg');
    await tapSave(tester);
    expect(find.text('Open Photos'), findsNothing);
    expect(notificationChecks, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the first save after onboarding opens the paywall, and nothing else', (tester) async {
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    await settings.delete('notificationPermissionPromptedV2');
    await FirstWallpaperPaywall.arm(settings);
    final List<String> shown = <String>[];
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      shown.add(source);
      return PaywallResultValue.cancelled;
    };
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
    });

    await pump(tester);
    await tapSave(tester);
    expect(shown, <String>['first_wallpaper_save']);
    expect(notificationChecks, 0);

    await pump(tester, contentId: 'wall-2', link: 'https://example.com/second.jpg');
    await tapSave(tester);
    expect(shown, hasLength(1));
    expect(notificationChecks, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (String name, Duration installAge, bool starts) in <(String, Duration, bool)>[
    (
      'the first save on a new install starts the 48 hour ritual, and the paywall waits for the next save',
      Duration.zero,
      true,
    ),
    ('a save on an old install opens the paywall and no ritual', const Duration(days: 30), false),
  ]) {
    testWidgets(name, (tester) async {
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      // The settings store outlives a test, so the case before this one can leave its ritual there.
      await First48hRitualStore(settings).clear();
      final ritual = registerRitualProbe(settings, installAge: installAge);
      expect(ritual.state.firstSaveAtUtc, isNull);
      await settings.set(OnboardingV2Keys.selectedInterests, 'nature,space');
      await FirstWallpaperPaywall.arm(settings);
      final List<String> shown = <String>[];
      FirstWallpaperPaywall.presentOverride = (_, source) async {
        shown.add(source);
        return PaywallResultValue.cancelled;
      };
      addTearDown(() => FirstWallpaperPaywall.presentOverride = null);

      await pump(tester);
      await tapSave(tester);
      expect(find.byType(RitualSetupCard), starts ? findsOneWidget : findsNothing);
      expect(shown, starts ? isEmpty : hasLength(1));
      if (!starts) return;

      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(find.byType(RitualSetupCard), findsNothing);
      expect(ritual.state.firstSavedWallpaperId, isNotEmpty);
      expect(ritual.state.tasteTags, <String>['nature', 'space']);
      expect(shown, isEmpty);

      await pump(tester, contentId: 'wall-2', link: 'https://example.com/second.jpg');
      await tapSave(tester);
      expect(find.byType(RitualSetupCard), findsNothing);
      expect(shown, <String>['first_wallpaper_save']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('DownloadButton stops loading before the first-wallpaper paywall finishes loading', (tester) async {
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    await FirstWallpaperPaywall.arm(settings);
    final Completer<void> paywallStarted = Completer<void>();
    final Completer<PaywallResultValue> paywall = Completer<PaywallResultValue>();
    FirstWallpaperPaywall.presentOverride = (_, _) {
      if (!paywallStarted.isCompleted) paywallStarted.complete();
      return paywall.future;
    };
    addTearDown(() async {
      FirstWallpaperPaywall.presentOverride = null;
      if (!paywall.isCompleted) paywall.complete(PaywallResultValue.cancelled);
      await settings.delete(FirstWallpaperPaywall.dueKey);
    });

    await pump(tester);
    await tester.tap(find.byType(PrimaryActionPill));
    await pumpUntil(tester, () => paywallStarted.isCompleted);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.widget<PrimaryActionPill>(find.byType(PrimaryActionPill)).isLoading, isFalse);

    paywall.complete(PaywallResultValue.cancelled);
    await settle(tester);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('a protected Prism wall the server does not give', () {
    late bool online;
    Future<void> failWith(WidgetTester tester, String code, {String mode = 'quote'}) async {
      getIt.registerSingleton<ConnectivityService>(_Connectivity(() => online));
      addTearDown(() => getIt.unregister<ConnectivityService>());
      backend.onCall = (name, parameters) async {
        if (parameters['mode'] == 'quote' && mode != 'quote') {
          return <String, dynamic>{'status': 'quoted', 'requiredCoins': 0, 'currentBalance': 100};
        }
        throw FirebaseFunctionsException(code: code, message: 'raw');
      };
      await pump(tester, source: WallpaperSource.prism, contentId: 'qa-wall', link: '');
      await tapSave(tester);
    }

    // iOS reports a lost connection as `unknown`, Android as `unavailable`.
    for (final (String code, String mode) in <(String, String)>[
      ('unknown', 'quote'),
      ('unavailable', 'quote'),
      ('unknown', 'acquire'),
    ]) {
      testWidgets('offline ($code, $mode) says there is no connection', (tester) async {
        online = false;
        await failWith(tester, code, mode: mode);

        expect(toastMessages, <String>['You are offline. Check your connection and try again.']);
        expect(results().single.reason, 'offline');
        expect(enqueued, isEmpty);
      });
    }

    testWidgets('offline, a Wallhaven save says there is no connection and charges nothing', (tester) async {
      getIt.registerSingleton<ConnectivityService>(_Connectivity(() => false));
      addTearDown(() => getIt.unregister<ConnectivityService>());
      backend.onCall = (name, parameters) async => throw FirebaseFunctionsException(code: 'unknown', message: 'raw');
      await pump(tester);
      await tapSave(tester);

      expect(toastMessages, <String>['You are offline. Check your connection and try again.']);
      expect(results().single.reason, 'offline');
      expect(enqueued, isEmpty);
      expect(CoinsService.instance.balanceNotifier.value, 100);
    });

    testWidgets('a server fault with a connection keeps the retry message', (tester) async {
      online = true;
      await failWith(tester, 'unavailable');

      expect(toastMessages, <String>[AppLocalizationsEn().economyAiDownloadFailed]);
      expect(results().single.reason, 'preparation_failed');
    });

    testWidgets('a refusal does not ask for a retry', (tester) async {
      online = true;
      await failWith(tester, 'permission-denied');

      expect(toastMessages, <String>['This wallpaper is not available yet.']);
      expect(results().single.reason, 'not_available');
    });

    testWidgets('switching accounts during an offline probe suppresses the stale error toast', (tester) async {
      final Completer<bool> probe = Completer<bool>();
      getIt.registerSingleton<ConnectivityService>(_AsyncConnectivity(() => probe.future));
      addTearDown(() => getIt.unregister<ConnectivityService>());
      backend.onCall = (name, parameters) async =>
          throw FirebaseFunctionsException(code: 'unavailable', message: 'raw');
      await pump(tester, source: WallpaperSource.prism, contentId: 'qa-wall', link: '');
      await tester.tap(find.byType(PrimaryActionPill));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'other-user';
      probe.complete(false);
      await settle(tester);

      expect(toastMessages, isEmpty);
    });

    testWidgets('a restricted Photos permission error while offline does not report offline', (tester) async {
      getIt.registerSingleton<ConnectivityService>(_Connectivity(() => false));
      addTearDown(() => getIt.unregister<ConnectivityService>());
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, (message) async {
        enqueued.add((message! as List<Object?>).single);
        return <Object?>[OperationResult(success: false, errorCode: 'PHOTO_PERMISSION_RESTRICTED')];
      });
      await pump(tester);
      await tapSave(tester);

      expect(toastMessages, isNot(contains(AppLocalizationsEn().economyAdOffline)));
      expect(results().single.reason, isNot('offline'));
    });

    testWidgets('a paid save that fails native enqueue offline still refunds coins', (tester) async {
      getIt.registerSingleton<ConnectivityService>(_Connectivity(() => false));
      addTearDown(() => getIt.unregister<ConnectivityService>());
      bool refunded = false;
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          return _spent;
        }
        if (parameters['action'] == 'refund') {
          refunded = true;
          return <String, Object>{
            'success': true,
            'changed': true,
            'previousBalance': 95,
            'currentBalance': 100,
            'delta': 5,
          };
        }
        return _spent;
      };
      enqueueSucceeds = false;
      await pump(tester);
      await tapSave(tester);

      expect(refunded, isTrue);
      expect(toastMessages, contains(AppLocalizationsEn().economyAdOffline));
    });
  });

  group('price on the pill', () {
    testWidgets('an owned creator wall reads Free with no free downloads left', (tester) async {
      await pump(tester, owned: true);

      expect(find.text('Save · Free'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Free, you own this wallpaper');
    });

    testWidgets('an owned creator wall does not count down free downloads', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      await pump(tester, owned: true);

      expect(find.text('Save · Free'), findsOneWidget);
    });

    testWidgets('a signed-in user sees the coin price', (tester) async {
      await pump(tester);

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Costs ${CoinPolicy.wallpaperDownload} coins');
      // The price is a coin and a number after the label, not a "Save · 10" string.
      expect(find.text('Save'), findsOneWidget);
      expect(find.byType(PrismCoinIcon), findsOneWidget);
      expect(find.text('${CoinPolicy.wallpaperDownload}'), findsOneWidget);
    });

    testWidgets('a Pro wallpaper shows its higher price', (tester) async {
      await pump(tester, premiumContent: true);

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.premiumWallpaperDownload} coins'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Costs ${CoinPolicy.premiumWallpaperDownload} coins');
    });

    testWidgets('free downloads left show on a standard wallpaper', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      await pump(tester);

      expect(find.text('Save'), findsOneWidget);
      expect(find.text('2 free left'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Free, 2 free downloads left');
    });

    testWidgets('free downloads do not apply to a Pro wallpaper', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      await pump(tester, premiumContent: true);

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.premiumWallpaperDownload} coins'), findsOneWidget);
    });

    testWidgets('an active premium pass makes a Pro wallpaper free', (tester) async {
      CoinsService.instance.setPassesForTest(Passes(premiumPassUntil: DateTime.now().add(const Duration(hours: 3))));
      addTearDown(() => CoinsService.instance.passesNotifier.value = Passes.empty);
      await pump(tester, premiumContent: true);

      expect(find.text('Save · Free'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Free with your pass');
    });

    testWidgets('a free download with an empty balance goes to the server, not to the low balance sheet', (
      tester,
    ) async {
      await tester.runAsync(() => useGraceDownloads(1));
      app_state.prismUser.coins = 0;
      CoinsService.instance.balanceNotifier.value = 0;
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsNothing);
      expect(spendCalls, hasLength(1));
      expect(enqueued, hasLength(1));
    });

    testWidgets('a Pro user sees that saving is free', (tester) async {
      app_state.prismUser.premium = true;
      await pump(tester);

      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Free with Pro'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Free with Pro');
    });

    testWidgets('a guest sees the plain label', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      await pump(tester);

      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('a wallpaper already in Downloads reads Saved', (tester) async {
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester);

      expect(find.text('Saved'), findsOneWidget);
      expect(semanticsLabel(tester), 'Saved. Already in Downloads');
    });

    testWidgets('a legacy basename/link hit without exact acquisition metadata does not claim Saved', (tester) async {
      CoinsService.instance.isLinkDownloaded = (_) => true;
      await pump(tester, contentId: '', link: 'https://other.example/walls/sunset.jpg');

      expect(find.text('Saved'), findsNothing);
      expect(semanticsLabel(tester), 'Save. Costs 10 coins');
    });

    testWidgets('a legacy row opens the Saved prompt only when its identified native file exists', (tester) async {
      signInAgain();
      await tester.runAsync(
        () => getIt<SettingsLocalDataSource>().set(
          'downloaded_walls_v1',
          jsonEncode(<String, Object>{
            'sunset': <String, String>{'id': 'wall-1', 'source': 'prism'},
          }),
        ),
      );
      final File legacyFile = await fixtureImage(tester, 'sunset.jpg');
      downloadsOnDisk.add(legacyFile.path);

      await pump(tester);
      await tapSave(tester);

      expect(find.text('Already in Downloads'), findsOneWidget);
      expect(spendCalls, isEmpty);
    });

    testWidgets('the pill reads Saved after a download finishes', (tester) async {
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Saved'), findsOneWidget);
    });
  });

  group('an unlocked Drop wall', () {
    setUp(() {
      CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
        'wall-1': DropUnlock(wallId: 'wall-1', weekKey: '2026-W43', url: _link),
      });
      addTearDown(() => CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{});
    });

    testWidgets('reads free because the unlock already paid for it', (tester) async {
      await pump(tester, source: WallpaperSource.prism);

      expect(find.text('Save · Free'), findsOneWidget);
      expect(semanticsLabel(tester), 'Save. Free, you own this wallpaper');
    });

    testWidgets('saves the unlock url without a coin spend or an original grant', (tester) async {
      final List<String> calls = <String>[];
      backend.onCall = (name, parameters) async {
        calls.add(name);
        return _spent;
      };
      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);

      expect(calls, isNot(contains('spendCoins')));
      expect(calls, isNot(contains('resolveOriginalAccess')));
      expect(enqueued, hasLength(1));
      expect((enqueued.single! as DownloadRequest).link, _link);
      expect(results().single.result, 'success');
    });

    testWidgets('another url for the same wall id keeps the normal price', (tester) async {
      await pump(tester, source: WallpaperSource.prism, link: 'https://example.com/walls/other.jpg');

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
    });

    testWidgets('a wallpaper from another source keeps its normal price', (tester) async {
      await pump(tester);

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
    });
  });

  group('saving with enough coins', () {
    testWidgets('a bundled starter saves its local original without coins or server download stats', (tester) async {
      const String original = '/starter-sunset.jpg';
      final File starter = (await tester.runAsync<File?>(
        () => BundledWallpapers.localFileForStarter('starter-sunset', WallpaperSource.prism),
      ))!;
      final OfflineAssetStore assets = OfflineAssetStore.instance;
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      final _RecordingStats stats = _RecordingStats();
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      addTearDown(() => getIt.unregister<RecordWallpaperActionUseCase>());
      await pump(
        tester,
        contentId: 'starter-sunset',
        link: original,
        requestId: 'browse-request',
        source: WallpaperSource.prism,
      );

      await tester.tap(find.byType(PrimaryActionPill));
      await waitForRealIo(tester, () => results().isNotEmpty, reason: 'bundled original save and durable retention');
      await settle(tester);

      expect(spendCalls, isEmpty);
      expect(enqueued, hasLength(1));
      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.isLocalFile, isTrue);
      expect(request.link, starter.path);
      expect(request.filenameWithoutExtension, 'starter-sunset');
      final DownloadAttemptEvent attempt = fakeAnalytics.events.whereType<DownloadAttemptEvent>().single;
      final DownloadResultEvent result = results().single;
      expect(result.result, 'success');
      final DownloadWallpaperEvent saved = fakeAnalytics.events.whereType<DownloadWallpaperEvent>().single;
      expect(attempt.operationId, isNotEmpty);
      expect(result.operationId, attempt.operationId);
      expect(saved.operationId, attempt.operationId);
      expect(attempt.requestId, 'browse-request');
      expect(result.requestId, attempt.requestId);
      expect(saved.requestId, attempt.requestId);
      expect(result.itemId, 'starter-sunset');
      expect(result.provider, WallpaperSource.prism.name);
      expect(fakeAnalytics.events.indexOf(attempt), lessThan(fakeAnalytics.events.indexOf(saved)));
      expect(stats.actions, isEmpty);
      expect(ledger(), isEmpty);
      await waitForRealIo(
        tester,
        () => offlineFixture.directory.listSync(recursive: true).any((e) => e is File && e.path.endsWith('.json')),
        reason: 'background original retention manifest write',
      );
      for (int i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      final Map<String, String> retained = (await tester.runAsync(assets.localPaths))!;
      expect(retained, contains(original));
      expect(
        await tester.runAsync(() => File(retained[original]!).readAsBytes()),
        await tester.runAsync(starter.readAsBytes),
      );
      expect(index.hasAcquired(link: original, id: 'starter-sunset', source: WallpaperSource.prism), isFalse);
    });

    testWidgets('a bundled starter variant saves the prepared file under its variant identity without coins', (
      tester,
    ) async {
      const String original = '/starter-sunset.jpg';
      await pump(
        tester,
        contentId: 'starter-sunset',
        source: WallpaperSource.prism,
        link: original,
        variant: DownloadVariant(key: 'tint-ff8800', prepare: () async => tinted),
      );

      await tapSave(tester);

      expect(spendCalls, isEmpty);
      expect(enqueued, hasLength(1));
      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.link, tinted);
      expect(request.link, isNot(original));
      expect(request.isLocalFile, isTrue);
      expect(request.filenameWithoutExtension, 'starter-sunset_tint-ff8800');
      expect(ledger(), isEmpty);
    });

    testWidgets('failed variant preparation closes the attempt once without saving', (tester) async {
      await pump(
        tester,
        variant: DownloadVariant(key: 'failed', prepare: () async => throw StateError('prepare failed')),
      );
      await tapSave(tester);
      final DownloadAttemptEvent attempt = fakeAnalytics.events.whereType<DownloadAttemptEvent>().single;
      expect(results(), hasLength(1));
      expect(results().single.result, 'failed');
      expect(results().single.operationId, attempt.operationId);
      expect(enqueued, isEmpty);
      expect(spendCalls, isEmpty);
    });

    testWidgets('spends without a sheet, names the ledger row and leaves no download entry behind', (tester) async {
      await pump(tester, title: 'Sunset over the bay');
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsNothing);
      expect(enqueued, hasLength(1));
      expect(spendCalls.single['label'], 'Sunset over the bay');
      expect(ledger(), isEmpty);
      expect(results().single.result, 'success');
      expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>().single.source, 'detail');
    });

    testWidgets('a finished save counts one download for the wallpaper', (tester) async {
      final stats = _RecordingStats();
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      addTearDown(() => getIt.unregister<RecordWallpaperActionUseCase>());
      await pump(tester);
      await tapSave(tester);

      expect(stats.actions, <(String, WallpaperAction)>[('wall-1', WallpaperAction.download)]);
    });

    testWidgets('a finished save shows its actual confirmed award inline', (tester) async {
      final stats = _RecordingStats(
        receipt: const WallpaperActionReceipt(counted: true, coins: 23, receiptId: 'download_receipt_1234'),
      );
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      addTearDown(() => getIt.unregister<RecordWallpaperActionUseCase>());
      await pump(tester);
      await tapSave(tester);
      await tester.pump();
      expect(find.text('+23 coins'), findsOneWidget);
    });

    testWidgets('the ledger row falls back to the creator name', (tester) async {
      await pump(tester, creator: 'Ana');
      await tapSave(tester);

      expect(spendCalls.single['label'], 'Wallpaper by Ana');
    });

    testWidgets('changing wallpaper while spend is pending keeps the tap snapshot for its save and follow-ups', (
      tester,
    ) async {
      const String nextLink = 'https://example.com/walls/mountain.jpg';
      final Completer<void> spendReply = Completer<void>();
      final List<String> callbacks = <String>[];
      final _RecordingStats stats = _RecordingStats();
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      addTearDown(() => getIt.unregister<RecordWallpaperActionUseCase>());
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          await spendReply.future;
          return _spent;
        }
        return const <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 95,
          'currentBalance': 100,
          'delta': 5,
        };
      };

      await pump(
        tester,
        title: 'Sunset over the bay',
        contentId: 'wall-old',
        sourceContext: 'old-detail',
        onDownloaded: () => callbacks.add('old'),
      );
      await tester.tap(find.byType(PrimaryActionPill));
      await tester.pump();
      expect(spendCalls, hasLength(1));
      expect(ledger().single['link'], _link);

      await pump(
        tester,
        link: nextLink,
        premiumContent: true,
        title: 'Mountain lake',
        creator: 'New Creator',
        contentId: 'wall-new',
        sourceContext: 'new-detail',
        onDownloaded: () => callbacks.add('new'),
      );
      spendReply.complete();
      await settle(tester);

      final DownloadRequest request = enqueued.single! as DownloadRequest;
      final DownloadWallpaperEvent downloadEvent = fakeAnalytics.events.whereType<DownloadWallpaperEvent>().single;
      expect(spendCalls.single['action'], CoinSpendAction.wallpaperDownload.name);
      expect(spendCalls.single['label'], 'Sunset over the bay');
      expect(spendCalls.single['reason'], 'content_wall-old');
      expect(ledger(), isEmpty);
      expect(request.link, _link);
      expect(request.filenameWithoutExtension, 'sunset');
      expect(downloadEvent.link, _link);
      expect(downloadEvent.sourceContext, 'old-detail');
      expect(downloadEvent.premiumContent, isFalse);
      expect(stats.actions, <(String, WallpaperAction)>[('wall-old', WallpaperAction.download)]);
      expect(callbacks, <String>['old']);
    });

    testWidgets('a download that fails after the charge is refunded and reported', (tester) async {
      enqueueSucceeds = false;
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') return _spent;
        return const <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 95,
          'currentBalance': 100,
          'delta': 5,
        };
      };
      await pump(tester);
      await tapSave(tester);

      final result = results().single;
      expect(result.result, 'failed');
      expect(result.reason, 'enqueue_failed');
      expect(result.stage, 'download');
      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
      expect(ledger(), isEmpty);
    });
  });

  group('saving without enough coins', () {
    testWidgets('names the missing coins and offers an ad with the ads left today', (tester) async {
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      backend.onCall = (name, parameters) => Future<dynamic>.error(StateError('no call expected'));
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(
        find.textContaining('You need ${CoinPolicy.wallpaperDownload - 2} more coins to save this wallpaper.'),
        findsOneWidget,
      );
      expect(find.textContaining('Your next free save is tomorrow.'), findsOneWidget);
      expect(find.text(watchAdOptionLabel(AppLocalizationsEn())), findsOneWidget);
      expect(find.text('Upgrade to Pro'), findsOneWidget);
      expect(enqueued, isEmpty);
    });

    testWidgets('hides the ad option and says why when ad consent was refused', (tester) async {
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => false,
      );
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      await pump(tester);
      await tapSave(tester);

      expect(find.textContaining('Watch a video'), findsNothing);
      expect(find.textContaining('Ads are off. Change this in Settings > Privacy.'), findsOneWidget);
      expect(find.text('Upgrade to Pro'), findsOneWidget);
    });

    testWidgets('a Pro wallpaper that needs more than one ad says so', (tester) async {
      app_state.prismUser.coins = 0;
      CoinsService.instance.balanceNotifier.value = 0;
      await pump(tester, premiumContent: true);
      await tapSave(tester);

      expect(find.textContaining('You need ${CoinPolicy.premiumWallpaperDownload} more coins'), findsOneWidget);
      expect(find.textContaining('Each ad adds ${CoinsService.instance.adsRewardNow}.'), findsOneWidget);
      expect(find.textContaining('Your next free save is tomorrow.'), findsNothing);
    });

    testWidgets('a wall the server prices as premium never says next free save is tomorrow', (tester) async {
      app_state.prismUser.coins = 5;
      CoinsService.instance.balanceNotifier.value = 5;
      backend.onCall = (name, parameters) async => <String, Object>{
        'status': 'quoted',
        'assetId': 'wall-premium-server',
        'action': 'download',
        'requiredCoins': CoinPolicy.premiumWallpaperDownload,
        'currentBalance': 5,
        'basis': 'coins',
      };
      await pump(tester, link: '', contentId: 'wall-premium-server', source: WallpaperSource.prism);
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(
        find.textContaining('You need ${CoinPolicy.premiumWallpaperDownload - 5} more coins to save this wallpaper.'),
        findsOneWidget,
      );
      expect(find.textContaining('Your next free save is tomorrow.'), findsNothing);
    });

    testWidgets('leaving the sheet reports a cancelled save', (tester) async {
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      await pump(tester);
      await tapSave(tester);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      expect(results().single.result, 'cancelled');
      expect(results().single.stage, 'gate');
    });
  });

  group('already downloaded', () {
    Future<String> fileOnDisk() async {
      final file = File('${tempDir.path}/sunset.jpg')..writeAsStringSync('x');
      return file.path;
    }

    testWidgets('offers Open and a paid download again, and does not charge', (tester) async {
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      var opened = 0;
      await pump(tester, onOpen: () => opened++);
      await tester.runAsync(() async {});
      await tapSave(tester);

      expect(find.text('Already in Downloads'), findsOneWidget);
      expect(find.text('Download again (-${CoinPolicy.wallpaperDownload} coins)'), findsOneWidget);
      expect(spendCalls, isEmpty);

      await tester.tap(find.text('Open'));
      await settle(tester);

      expect(opened, 1);
      expect(spendCalls, isEmpty);
      expect(enqueued, isEmpty);
    });

    testWidgets('Download again charges and downloads', (tester) async {
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester);
      await tapSave(tester);

      await tester.tap(find.text('Download again (-${CoinPolicy.wallpaperDownload} coins)'));
      await settle(tester);

      expect(spendCalls, hasLength(1));
      expect(enqueued, hasLength(1));
    });

    testWidgets('a Pro user sees no price on Download again', (tester) async {
      app_state.prismUser.premium = true;
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Download again'), findsOneWidget);
    });

    testWidgets('a standard wallpaper repeat shows free while grace downloads remain', (tester) async {
      await tester.runAsync(() => useGraceDownloads(2));
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Download again'), findsOneWidget);
      expect(find.text('Download again (-${CoinPolicy.wallpaperDownload} coins)'), findsNothing);
    });

    testWidgets('an owned creator wall repeat shows free', (tester) async {
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester, owned: true);
      await tapSave(tester);

      expect(find.text('Download again'), findsOneWidget);
    });

    testWidgets('an unlocked Drop wall repeat shows free', (tester) async {
      CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
        'wall-1': DropUnlock(wallId: 'wall-1', weekKey: '2026-W43', url: _link),
      });
      addTearDown(() => CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{});
      downloadsOnDisk = <String>[await fileOnDisk()];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);

      expect(find.text('Download again'), findsOneWidget);
      expect(find.text('Download again (-${CoinPolicy.wallpaperDownload} coins)'), findsNothing);
    });

    testWidgets('an index entry whose file is gone does not block the save', (tester) async {
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;
      await pump(tester);
      await tapSave(tester);

      expect(find.text('Already in Downloads'), findsNothing);
      expect(enqueued, hasLength(1));
    });
  });

  group('with a variant', () {
    DownloadVariant variant({String key = 'tint-ff8800', Future<String> Function()? prepare}) =>
        DownloadVariant(key: key, prepare: prepare ?? () async => tinted);

    testWidgets('charges the usual price, saves the prepared file into Downloads under the variant name', (
      tester,
    ) async {
      final index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      int prepared = 0;
      await pump(
        tester,
        variant: variant(
          prepare: () async {
            prepared++;
            return tinted;
          },
        ),
      );
      await tapSave(tester);

      expect(prepared, 1);
      expect(spendCalls.single['action'], 'wallpaperDownload');
      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.link, tinted);
      expect(request.isLocalFile, isTrue);
      expect(request.filenameWithoutExtension, 'sunset_tint-ff8800');
      expect(saved, isEmpty);
      expect(results().single.result, 'success');
      final variantFile = File('${tempDir.path}/sunset_tint-ff8800.png')
        ..writeAsBytesSync(File(tinted).readAsBytesSync());
      downloadsOnDisk = [variantFile.path];
      expect(
        index.hasAcquired(link: 'sunset_tint-ff8800.png', id: 'wall-1', source: WallpaperSource.wallhaven),
        isTrue,
      );
      expect((await index.localFileForLink('sunset_tint-ff8800.png'))?.path, variantFile.path);
      expect(await index.localFileForIdentity(id: 'wall-1', source: WallpaperSource.wallhaven), isNull);
    });

    testWidgets('a plain download still sends the URL as a remote file named after it', (tester) async {
      await pump(tester);
      await tapSave(tester);

      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.link, _link);
      expect(request.isLocalFile, isFalse);
      expect(request.filenameWithoutExtension, 'sunset');
    });

    testWidgets('a stale local original is promoted after the normal coin gate and retained only on save success', (
      tester,
    ) async {
      signInAgain();
      final Directory offlineDirectory = Directory('${tempDir.path}/offline');
      final OfflineAssetStore assets = (await tester.runAsync(
        () async => OfflineAssetStore(directory: offlineDirectory),
      ))!;
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final File cached = await fixtureImage(tester, 'cached-stale.png');
      final File retained = (await tester.runAsync(() => assets.retain(_link, file: cached)))!;
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());

      final Completer<void> completed = Completer<void>();
      await pump(tester, onDownloaded: completed.complete);
      await tapSave(tester);
      await pumpUntil(tester, () => completed.isCompleted);
      await completed.future;
      await tester.pump(const Duration(seconds: 1));

      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(spendCalls, hasLength(1));
      expect(request.isLocalFile, isTrue);
      expect(request.link, retained.path);
      expect(await tester.runAsync(() => assets.lookup(_link)), isNotNull);
      expect(index.hasAcquired(link: _link, id: 'wall-1', source: WallpaperSource.wallhaven), isTrue);
    });

    testWidgets('a successful native save is not reported as saved offline when durable retention fails', (
      tester,
    ) async {
      final File cached = await fixtureImage(tester, 'cached-retain-failure.png');
      final _FailingRetainAssetStore assets = _FailingRetainAssetStore(
        cachedFile: cached,
        directory: Directory('${tempDir.path}/offline'),
      );
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());

      await pump(tester);
      await tapSave(tester);

      expect(enqueued, hasLength(1));
      expect(assets.retainAttempted, isTrue);
      expect(find.text('Saved'), findsOneWidget);
      expect(semanticsLabel(tester), 'Saved. Already in Downloads');
      expect(toastMessages.join(' ').toLowerCase(), isNot(contains('offline')));
      expect(index.hasAcquired(link: _link, id: 'wall-1', source: WallpaperSource.wallhaven), isTrue);
      expect(spendCalls, hasLength(1));
    });

    testWidgets('an exact same-owner acquisition restores its retained original without another coin spend', (
      tester,
    ) async {
      signInAgain();
      final OfflineAssetStore assets = (await tester.runAsync(
        () async => OfflineAssetStore(directory: Directory('${tempDir.path}/offline')),
      ))!;
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final File cached = await fixtureImage(tester, 'cached-acquired.png');
      final File retained = (await tester.runAsync(() => assets.retain(_link, file: cached)))!;
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        await index.clearOwner(app_state.prismUser.id);
        await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(
        link: _link,
        id: 'wall-1',
        source: WallpaperSource.wallhaven,
        ownerId: app_state.prismUser.id,
      );

      final Completer<void> completed = Completer<void>();
      await pump(tester, onDownloaded: completed.complete);
      await tapSave(tester);
      await pumpUntil(tester, () => completed.isCompleted);
      await completed.future;
      await tester.pump(const Duration(seconds: 1));

      expect(spendCalls, isEmpty);
      expect(enqueued, hasLength(1));
      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.isLocalFile, isTrue);
      expect(request.link, retained.path);
    });

    testWidgets('restoring a local original from the Saved sheet is recorded as free', (tester) async {
      signInAgain();
      // An earlier row for the same file name would make the saved file ambiguous.
      await getIt<SettingsLocalDataSource>().delete('downloaded_walls_v1');
      final OfflineAssetStore assets = (await tester.runAsync(
        () async => OfflineAssetStore(directory: Directory('${tempDir.path}/offline')),
      ))!;
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final File cached = await fixtureImage(tester, 'cached-restore.png');
      await tester.runAsync(() => assets.retain(_link, file: cached));
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        await index.clearOwner(app_state.prismUser.id);
        await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(
        link: _link,
        id: 'wall-1',
        source: WallpaperSource.wallhaven,
        ownerId: app_state.prismUser.id,
      );
      downloadsOnDisk = <String>[(File('${tempDir.path}/sunset.jpg')..writeAsStringSync('x')).path];
      CoinsService.instance.isLinkDownloaded = (link) => link == _link;

      await pump(tester);
      await tapSave(tester);
      await pumpUntil(tester, () => find.text('Save local copy').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Save local copy'));
      await settle(tester);

      expect(fakeAnalytics.events.whereType<RedownloadSheetChoiceEvent>().single.isFree, isTrue);
      expect(spendCalls, isEmpty);
    });

    testWidgets('a same-basename URL is charged despite another URL acquired by this owner', (tester) async {
      signInAgain();
      const String otherUrl = 'https://other.example/walls/sunset.jpg';
      final OfflineAssetStore assets = (await tester.runAsync(
        () async => OfflineAssetStore(directory: Directory('${tempDir.path}/offline')),
      ))!;
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final File cached = await fixtureImage(tester, 'cached-other.png');
      final File retained = (await tester.runAsync(() => assets.retain(otherUrl, file: cached)))!;
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        await index.clearOwner(app_state.prismUser.id);
        await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(
        link: _link,
        id: 'wall-1',
        source: WallpaperSource.wallhaven,
        ownerId: app_state.prismUser.id,
      );

      final Completer<void> completed = Completer<void>();
      await pump(tester, link: otherUrl, onDownloaded: completed.complete);
      await tapSave(tester);
      await pumpUntil(tester, () => completed.isCompleted);
      await completed.future;
      await tester.pump(const Duration(seconds: 1));

      expect(spendCalls, hasLength(1));
      expect((enqueued.single! as DownloadRequest).link, retained.path);
    });

    testWidgets('a download finishing after an account switch records acquisition only for the initiating user', (
      tester,
    ) async {
      signInAgain();
      final stats = _RecordingStats();
      getIt.registerSingleton<RecordWallpaperActionUseCase>(RecordWallpaperActionUseCase(stats));
      addTearDown(() => getIt.unregister<RecordWallpaperActionUseCase>());

      final String ownerA = app_state.prismUser.id;
      final OfflineAssetStore assets = (await tester.runAsync(
        () async => _CacheMissOfflineAssetStore(directory: Directory('${tempDir.path}/offline')),
      ))!;
      OfflineAssetStore.testOverride = assets;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      final Completer<void> requestStarted = Completer<void>();
      final Completer<void> completed = Completer<void>();
      final Completer<bool> nativeSave = holdSaves();
      onEnqueue = requestStarted.complete;

      await pump(tester, onDownloaded: completed.complete);
      await tester.tap(find.byType(PrimaryActionPill));
      await tester.pump();
      await pumpUntil(tester, () => requestStarted.isCompleted);
      await requestStarted.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'account-b'
        ..loggedIn = true;
      await pump(tester, onDownloaded: completed.complete);
      nativeSave.complete(true);
      await pumpUntil(tester, () => completed.isCompleted);
      await completed.future;
      await tester.pump(const Duration(seconds: 2));

      expect(stats.actions, isEmpty);
      expect(index.hasAcquired(link: _link, id: 'wall-1', source: WallpaperSource.wallhaven), isFalse);
      expect(find.text(AppLocalizationsEn().economyDownloadSaved), findsNothing);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = ownerA
        ..loggedIn = true;
      expect(index.hasAcquired(link: _link, id: 'wall-1', source: WallpaperSource.wallhaven), isTrue);
    });

    testWidgets('an account switch before the coin gate cancels instead of charging the new account', (tester) async {
      signInAgain();
      final String ownerA = app_state.prismUser.id;
      final DownloadedWallIndex index = DownloadedWallIndex(SettingsLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        await index.clearOwner(ownerA);
        await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(link: _link, id: 'wall-1', source: WallpaperSource.wallhaven, ownerId: ownerA);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        listChannel,
        (_) async {
          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'account-b'
            ..loggedIn = true
            ..coins = 100;
          return <Object?>[DownloadItemsResult(success: true, items: const <String>[])];
        },
      );

      await pump(tester);
      await tapSave(tester);

      expect(app_state.prismUser.id, 'account-b');
      expect(spendCalls, isEmpty);
      expect(enqueued, isEmpty);
    });

    testWidgets('an account switch during variant preparation cancels instead of reporting preparation failure', (
      tester,
    ) async {
      signInAgain();
      await pump(
        tester,
        variant: DownloadVariant(
          key: 'switch',
          prepare: () {
            app_state.prismUser = app_constants.createGuestPrismUser()
              ..id = 'account-b'
              ..loggedIn = true;
            return Future<String>.error(StateError('account changed while preparing'));
          },
        ),
      );

      await tapSave(tester);

      expect(enqueued, isEmpty);
      expect(results(), hasLength(1));
      expect(results().single.result, 'cancelled');
      expect(results().single.reason, 'account_changed');
    });

    testWidgets('an account switch while listing downloads cancels instead of reporting a save failure', (
      tester,
    ) async {
      signInAgain();
      final String payer = app_state.prismUser.id;
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      int listCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        listChannel,
        (_) async {
          listCalls++;
          if (listCalls == 1) {
            app_state.prismUser = app_constants.createGuestPrismUser()
              ..id = 'account-b'
              ..loggedIn = true;
          }
          return <Object?>[DownloadItemsResult(success: true, items: const <String>[])];
        },
      );
      await pump(tester);

      await tapSave(tester);

      expect(enqueued, isEmpty);
      expect(results(), hasLength(1));
      expect(results().single.result, 'cancelled');
      expect(results().single.reason, 'account_changed');
      expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>(), hasLength(1));
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      expect(settings.get<String>('pendingAiRefunds', defaultValue: ''), contains('"userId":"$payer"'));

      signInAgain();
      await tester.runAsync(CoinsService.instance.retryPendingRefunds);

      expect(settings.get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
    });

    testWidgets('an account switch while finding a server-granted original reports the switch, not a failure', (
      tester,
    ) async {
      signInAgain();
      final String ownerA = app_state.prismUser.id;
      final DownloadedWallIndex index = DownloadedWallIndex(SettingsLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() async {
        await index.clearOwner(ownerA);
        await getIt.unregister<DownloadedWallIndex>();
      });
      await index.remember(link: _link, id: 'wall-1', source: WallpaperSource.prism, ownerId: ownerA);
      OfflineAssetStore.testOverride = _SwitchingAccountAssetStore(
        directory: Directory('${tempDir.path}/switching'),
        onLookup: () => app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = 'account-b'
          ..loggedIn = true
          ..coins = 100,
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final List<String> calls = <String>[];
      backend.onCall = (name, parameters) async {
        calls.add(name);
        return _spent;
      };

      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);

      expect(app_state.prismUser.id, 'account-b');
      expect(calls, isEmpty);
      expect(enqueued, isEmpty);
      final DownloadResultEvent result = results().single;
      expect(result.result, 'cancelled');
      expect(result.reason, 'account_changed');
      expect(toastMessages, contains('Account changed. Please try saving again.'));
    });

    testWidgets('the ledger entry names the variation, not the original link', (tester) async {
      String? ledgerDuringSpend;
      backend.onCall = (name, parameters) async {
        ledgerDuringSpend = getIt<SettingsLocalDataSource>().get<String>(_ledgerKey, defaultValue: '');
        return _spent;
      };
      await pump(tester, variant: variant());
      await tapSave(tester);

      expect(
        (jsonDecode(ledgerDuringSpend!) as List<Object?>).cast<Map<String, dynamic>>().single['link'],
        'sunset_tint-ff8800.png',
      );
    });

    testWidgets('the original in Downloads does not stop a variant save, which is still charged', (tester) async {
      final File original = File('${tempDir.path}/sunset.jpg')..writeAsStringSync('x');
      downloadsOnDisk = <String>[original.path];
      CoinsService.instance.isLinkDownloaded = (identity) => identity == _link;
      await pump(tester, variant: variant());

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
      await tester.runAsync(() async {});
      await tapSave(tester);

      expect(find.text('Already in Downloads'), findsNothing);
      expect(spendCalls, hasLength(1));
      expect((enqueued.single! as DownloadRequest).link, tinted);
    });

    testWidgets('a variant already in Downloads asks first, and only Download again prepares and charges', (
      tester,
    ) async {
      final File onDisk = File('${tempDir.path}/sunset_tint-ff8800.png')..writeAsStringSync('x');
      downloadsOnDisk = <String>[onDisk.path];
      CoinsService.instance.isLinkDownloaded = (identity) => identity == 'sunset_tint-ff8800.png';
      int prepared = 0;
      await pump(
        tester,
        variant: variant(
          prepare: () async {
            prepared++;
            return tinted;
          },
        ),
      );

      expect(find.text('Saved'), findsOneWidget);
      await tester.runAsync(() async {});
      await tapSave(tester);

      expect(find.text('Already in Downloads'), findsOneWidget);
      expect(prepared, 0);
      expect(spendCalls, isEmpty);

      await tester.tap(find.text('Download again (-${CoinPolicy.wallpaperDownload} coins)'));
      await settle(tester);

      expect(prepared, 1);
      expect(spendCalls, hasLength(1));
      expect(enqueued, hasLength(1));
    });

    testWidgets('prepares before the coin sheet and a low balance saves nothing', (tester) async {
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      int prepared = 0;
      await pump(
        tester,
        variant: variant(
          prepare: () async {
            prepared++;
            return tinted;
          },
        ),
      );
      await tapSave(tester);

      expect(prepared, 1);
      expect(find.text('Not enough coins'), findsOneWidget);
      expect(spendCalls, isEmpty);
      expect(enqueued, isEmpty);
      expect(saved, isEmpty);
    });

    testWidgets('a failed prepare tells the user, charges nothing and can be tried again', (tester) async {
      bool fail = true;
      await pump(
        tester,
        variant: variant(
          prepare: () async {
            if (fail) throw StateError('render failed');
            return tinted;
          },
        ),
      );
      await tapSave(tester);

      expect(toastMessages, contains("Couldn't apply the colour. Try again."));
      expect(spendCalls, isEmpty);
      expect(saved, isEmpty);
      expect(enqueued, isEmpty);
      final DownloadAttemptEvent failedAttempt = fakeAnalytics.events.whereType<DownloadAttemptEvent>().single;
      expect(results(), hasLength(1));
      expect(results().single.operationId, failedAttempt.operationId);
      expect(results().single.result, 'failed');
      expect(results().single.reason, 'preparation_failed');
      expect(results().single.stage, 'prepare');

      fail = false;
      await tapSave(tester);

      expect(spendCalls, hasLength(1));
      expect((enqueued.single! as DownloadRequest).link, tinted);
      final List<DownloadAttemptEvent> attempts = fakeAnalytics.events.whereType<DownloadAttemptEvent>().toList();
      expect(attempts, hasLength(2));
      expect(attempts.last.operationId, isNot(failedAttempt.operationId));
      expect(results(), hasLength(2));
      expect(results().last.operationId, attempts.last.operationId);
      expect(results().last.result, 'success');
    });

    testWidgets('a variant save reads Saved for that variation only', (tester) async {
      await pump(tester, variant: variant());
      await tapSave(tester);

      expect(enqueued, hasLength(1));
      expect(find.text('Saved'), findsOneWidget);

      await pump(tester, variant: variant(key: 'tint-00ff00'));

      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
    });

    testWidgets('a colour picked while the first one renders changes neither what is saved nor what is remembered', (
      tester,
    ) async {
      final Completer<String> rendered = Completer<String>();
      final List<String> remembered = <String>[];
      await pump(
        tester,
        variant: variant(prepare: () => rendered.future),
        onDownloaded: () => remembered.add('a'),
      );
      await tester.tap(find.byType(PrimaryActionPill));
      await tester.pump();

      await pump(
        tester,
        variant: variant(key: 'tint-00ff00'),
        onDownloaded: () => remembered.add('b'),
      );
      rendered.complete(tinted);
      await settle(tester);

      expect((enqueued.single! as DownloadRequest).filenameWithoutExtension, 'sunset_tint-ff8800');
      expect(remembered, <String>['a']);
      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
    });

    testWidgets('a variant save counts the download for the wallpaper, not for the variation link', (tester) async {
      await pump(tester, variant: variant());
      await tapSave(tester);

      expect(fakeAnalytics.events.whereType<DownloadWallpaperEvent>().single.link, _link);
    });
  });

  group('a prepared copy', () {
    late List<String> discarded;
    late int renders;

    setUp(() {
      discarded = <String>[];
      renders = 0;
    });

    DownloadVariant rendered() => DownloadVariant(
      key: 'tint-ff8800',
      prepare: () async {
        final Directory folder = Directory('${tempDir.path}/position_${renders++}')..createSync();
        return File(tinted).copySync('${folder.path}/placement.png').path;
      },
      discard: (String path) async {
        discarded.add(path);
        await File(path).parent.delete(recursive: true);
      },
    );

    String preparedPath(int render) => '${tempDir.path}/position_$render/placement.png';

    DownloadVariant authorizedRendered(List<String> sources) {
      final DownloadVariant copy = rendered();
      return DownloadVariant(
        key: copy.key,
        prepare: () => throw StateError('Protected originals must be authorized before rendering.'),
        prepareAuthorized: (String source) {
          sources.add(source);
          return copy.prepare();
        },
        discard: copy.discard,
      );
    }

    testWidgets('a successful Save deletes its copy once, after the save read it', (tester) async {
      bool readable = false;
      onEnqueue = () => readable = File((enqueued.last! as DownloadRequest).link).existsSync();
      await pump(tester, variant: rendered());
      await tapSave(tester);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(results().single.result, 'success');
      expect((enqueued.single! as DownloadRequest).link, preparedPath(0));
      expect(readable, isTrue);
      expect(Directory('${tempDir.path}/position_0').existsSync(), isFalse);
      expect(discarded, <String>[preparedPath(0)]);
    });

    testWidgets('a failed Save deletes its copy once', (tester) async {
      enqueueSucceeds = false;
      await pump(tester, variant: rendered());
      await tapSave(tester);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(results().single.reason, 'enqueue_failed');
      expect(discarded, <String>[preparedPath(0)]);
    });

    testWidgets('a platform exception deletes its copy once', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        enqueueChannel,
        (message) async {
          enqueued.add((message! as List<Object?>).single);
          return <Object?>['DOWNLOAD_FAILED', 'native failure', null];
        },
      );
      await pump(tester, variant: rendered());
      await tapSave(tester);
      await pumpUntil(tester, () => discarded.isNotEmpty);
      await settle(tester);

      expect(results().single.reason, 'platform_error');
      expect(discarded, <String>[preparedPath(0)]);
      expect(File(preparedPath(0)).existsSync(), isFalse);
    });

    testWidgets('an account switch during preparation discards without enqueueing', (tester) async {
      final DownloadVariant copy = rendered();
      await pump(
        tester,
        variant: DownloadVariant(
          key: copy.key,
          prepare: () async {
            final String path = await copy.prepare();
            signOut();
            return path;
          },
          discard: copy.discard,
        ),
      );
      await tapSave(tester);
      await pumpUntil(tester, () => discarded.isNotEmpty);
      await settle(tester);

      expect(results().single.reason, 'account_changed');
      expect(enqueued, isEmpty);
      expect(discarded, <String>[preparedPath(0)]);
      expect(File(preparedPath(0)).existsSync(), isFalse);
    });

    testWidgets('backgrounding a Save keeps its copy until native completion', (tester) async {
      final Completer<bool> save = holdSaves();
      await pump(tester, variant: rendered());
      await tapSave(tester);
      expect(enqueued, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await settle(tester);
      expect(File(preparedPath(0)).existsSync(), isTrue);
      expect(discarded, isEmpty);

      save.complete(true);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(discarded, <String>[preparedPath(0)]);
      expect(File(preparedPath(0)).existsSync(), isFalse);
    });

    testWidgets('an account switch during native Save keeps its copy readable until the reply', (tester) async {
      final Completer<bool> save = holdSaves();
      await pump(tester, variant: rendered());
      await tapSave(tester);
      expect(enqueued, hasLength(1));

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'account-b'
        ..loggedIn = true;
      await settle(tester);

      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.link, preparedPath(0));
      expect(File(request.link).readAsBytesSync(), File(tinted).readAsBytesSync());
      expect(discarded, isEmpty);

      save.complete(true);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(discarded, <String>[preparedPath(0)]);
      expect(enqueued, hasLength(1));
    });

    testWidgets('a protected Save reads its authorized copy before the reply and discards before the iOS guide', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      backend.originalPro = true;
      final List<String> authorizedSources = <String>[];
      final Completer<bool> save = holdSaves();
      List<int>? nativeBytes;
      onEnqueue = () => nativeBytes = File((enqueued.last! as DownloadRequest).link).readAsBytesSync();
      IosWallpaperGuideSession.shown = false;
      await pump(tester, source: WallpaperSource.prism, variant: authorizedRendered(authorizedSources));
      await tapSave(tester);

      expect(authorizedSources, <String>['https://signed.test/wall-1']);
      expect(renders, 1);
      expect((enqueued.single! as DownloadRequest).link, preparedPath(0));
      expect(nativeBytes, File(tinted).readAsBytesSync());
      expect(discarded, isEmpty);
      expect(find.text('Open Photos'), findsNothing);

      save.complete(true);
      await pumpUntil(tester, () => find.text('Open Photos').evaluate().isNotEmpty);
      await settle(tester);
      expect(File(preparedPath(0)).existsSync(), isFalse);
      expect(discarded, <String>[preparedPath(0)]);

      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(results().single.result, 'success');
      expect(discarded, <String>[preparedPath(0)]);
      expect(spendCalls, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a failed protected Save retries its receipt with a fresh copy, never the discarded path', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      final List<String> authorizedSources = <String>[];
      final List<bool> readable = <bool>[];
      onEnqueue = () => readable.add(File((enqueued.last! as DownloadRequest).link).readAsBytesSync().isNotEmpty);
      enqueueSucceeds = false;
      await pump(tester, source: WallpaperSource.prism, variant: authorizedRendered(authorizedSources));
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await pumpUntil(tester, () => renders == 1 && !File(preparedPath(0)).existsSync());
      await settle(tester);
      expect(results().single.reason, 'enqueue_failed');
      expect(discarded, <String>[preparedPath(0)]);
      expect(backend.originalDebits, 1);

      enqueueSucceeds = true;
      await tapSave(tester);
      await pumpUntil(tester, () => !File(preparedPath(1)).existsSync());
      await settle(tester);

      expect(renders, 2);
      expect(authorizedSources, <String>['https://signed.test/wall-1', 'https://signed.test/wall-1']);
      expect(enqueued.map((Object? request) => (request! as DownloadRequest).link), <String>[
        preparedPath(0),
        preparedPath(1),
      ]);
      expect(readable, <bool>[true, true]);
      expect(discarded, <String>[preparedPath(0), preparedPath(1)]);
      expect(results().last.result, 'success');
      final acquisitions = backend.originalCalls.where((call) => call['mode'] != 'quote').toList();
      expect(acquisitions, hasLength(2));
      expect(acquisitions.first['requestId'], acquisitions.last['requestId']);
      expect(backend.originalDebits, 1);
      expect(backend.originalBalance, 80);
      expect(spendCalls, isEmpty);
    });

    testWidgets('a refused spend never prepares again and discards once after cancellation', (tester) async {
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') spendCalls.add(parameters);
        return <String, Object>{
          'success': false,
          'changed': false,
          'currentBalance': 2,
          'previousBalance': 100,
          'delta': 0,
          'insufficientBalance': true,
        };
      };
      await pump(tester, variant: rendered());
      await tapSave(tester);
      expect(find.text('Not enough coins'), findsOneWidget);
      expect(renders, 1);
      expect(discarded, isEmpty);

      await tester.tapAt(const Offset(10, 10));
      await pumpUntil(tester, () => discarded.isNotEmpty);
      await settle(tester);

      expect(spendCalls, hasLength(1));
      expect(renders, 1);
      expect(enqueued, isEmpty);
      expect(discarded, <String>[preparedPath(0)]);
    });

    testWidgets('a cancelled Save keeps its copy while the sheet is open and deletes it after', (tester) async {
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      await pump(tester, variant: rendered());
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(File(preparedPath(0)).existsSync(), isTrue);
      expect(discarded, isEmpty);

      await tester.tapAt(const Offset(10, 10));
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(results().single.result, 'cancelled');
      expect(enqueued, isEmpty);
      expect(discarded, <String>[preparedPath(0)]);
    });

    testWidgets('a Save keeps its copy while the save runs, also after its page closes', (tester) async {
      final Completer<bool> save = holdSaves();
      await pump(tester, variant: rendered());
      await tapSave(tester);

      expect(enqueued, hasLength(1));
      expect(File(preparedPath(0)).existsSync(), isTrue);
      expect(discarded, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      expect(File(preparedPath(0)).existsSync(), isTrue);

      save.complete(true);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(discarded, <String>[preparedPath(0)]);
    });

    testWidgets('a saved copy is deleted before the iOS guide opens, and only once', (tester) async {
      IosWallpaperGuideSession.shown = false;
      await pump(tester, variant: rendered());
      await tapSave(tester);

      expect(find.text('Open Photos'), findsOneWidget);
      expect(Directory('${tempDir.path}/position_0').existsSync(), isFalse);
      expect(discarded, <String>[preparedPath(0)]);

      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      expect(find.text('Open Photos'), findsNothing);
      expect(results().single.result, 'success');
      expect(discarded, <String>[preparedPath(0)]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('two Saves that overlap each delete only their own copy', (tester) async {
      final Completer<bool> first = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        enqueueChannel,
        (message) async {
          enqueued.add((message! as List<Object?>).single);
          return <Object?>[OperationResult(success: enqueued.length > 1 || await first.future)];
        },
      );
      final DownloadVariant variant = rendered();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: <Widget>[
                for (final String id in <String>['wall-1', 'wall-2'])
                  DownloadButton(
                    link: _link,
                    label: 'Save',
                    contentId: id,
                    wallpaperSource: WallpaperSource.wallhaven,
                    sourceContext: 'detail',
                    variant: variant,
                  ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byType(PrimaryActionPill).first);
      await settle(tester);
      await tester.tap(find.byType(PrimaryActionPill).last);
      await pumpUntil(tester, () => !File(preparedPath(1)).existsSync());
      await settle(tester);

      expect(enqueued.map((Object? request) => (request! as DownloadRequest).link), <String>[
        preparedPath(0),
        preparedPath(1),
      ]);
      expect(File(preparedPath(0)).existsSync(), isTrue);
      expect(discarded, <String>[preparedPath(1)]);

      first.complete(true);
      await pumpUntil(tester, () => !File(preparedPath(0)).existsSync());
      await settle(tester);

      expect(discarded, <String>[preparedPath(1), preparedPath(0)]);
    });
  });

  group('recovery of a paid variation', () {
    final DownloadVariant tintA = DownloadVariant(key: 'tint-ff8800', prepare: () async => tinted);
    final DownloadVariant tintB = DownloadVariant(key: 'tint-0088ff', prepare: () async => tinted);

    for (final String link in <String>[_link, _encodedLink]) {
      testWidgets('a failed save of tint B is refunded after a restart although tint A was saved ($link)', (
        tester,
      ) async {
        await pump(tester, variant: tintA, link: link);
        await tapSave(tester);
        expect(enqueued, hasLength(1));
        expect(ledger(), isEmpty);

        enqueueSucceeds = false;
        backend.onCall = (name, parameters) async {
          if (name == 'spendCoins') return _spent;
          throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
        };
        await pump(tester, variant: tintB, link: link);
        await tapSave(tester);

        expect(results().last.reason, 'enqueue_failed');
        final Map<String, dynamic> entry = ledger().single;
        expect(entry['link'], tintB.identityOf(link));
        expect(entry['saved'], isFalse);

        final List<Map<String, dynamic>> refunds = await restart(tester);
        await settle(tester);

        expect(refunds.single['action'], 'refund');
        expect(refunds.single['transactionId'], entry['txId']);
        expect(ledger(), isEmpty);
      });
    }

    testWidgets('a paid save of tint A that finished but left its entry is not refunded', (tester) async {
      final CoinMutationResult paid = (await tester.runAsync(
        () => CoinsService.instance.spend(
          CoinSpendAction.wallpaperDownload,
          pendingDownloadLink: tintA.identityOf(_link),
        ),
      ))!;
      await tester.runAsync(() => CoinsService.instance.markPendingDownloadSaved(paid.pendingDownloadTxId));

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refunds, isEmpty);
      expect(ledger(), isEmpty);
    });
  });

  group('download ledger', () {
    testWidgets('marks the entry saved right after the native save, before analytics and follow-ups', (tester) async {
      final List<String> order = <String>[];
      String savedFlags() => ledger().map((Map<String, dynamic> e) => '${e['saved']}').join(',');
      onEnqueue = () => order.add('save:${savedFlags()}');
      AnalyticsRuntime.instance = _OrderedAnalytics((AnalyticsEvent event) {
        if (event is DownloadWallpaperEvent) order.add('analytics:${savedFlags()}');
      });
      await pump(tester, onDownloaded: () => order.add('follow-up:${savedFlags()}'));
      await tapSave(tester);

      expect(order.first, 'save:false');
      expect(order.skip(1), unorderedEquals(<String>['analytics:true', 'follow-up:true']));
      expect(ledger(), isEmpty);
    });

    testWidgets('an unconfirmed refund survives a later prompt that the user dismissed for the same link', (
      tester,
    ) async {
      enqueueSucceeds = false;
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          return _spent;
        }
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      };
      await pump(tester);
      await tapSave(tester);
      final String txId = 'spend_${app_state.prismUser.id}_${spendCalls.single['requestId']}';

      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      await tapSave(tester);
      expect(find.text('Not enough coins'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(results().last.result, 'cancelled');

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refunds.map((Map<String, dynamic> refund) => refund['transactionId']), <Object?>[txId]);
      expect(ledger(), isEmpty);
    });

    testWidgets('a save the server did not charge leaves the earlier unconfirmed refund to be refunded', (
      tester,
    ) async {
      enqueueSucceeds = false;
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          return _spent;
        }
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      };
      await pump(tester);
      await tapSave(tester);
      final String failedTxId = 'spend_${app_state.prismUser.id}_${spendCalls.single['requestId']}';

      enqueueSucceeds = true;
      backend.onCall = (name, parameters) async => const <String, Object>{
        'success': true,
        'changed': false,
        'bypassed': true,
        'previousBalance': 100,
        'currentBalance': 100,
        'delta': 0,
      };
      await tapSave(tester);
      expect(enqueued, hasLength(2));

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refunds.map((Map<String, dynamic> refund) => refund['transactionId']), <Object?>[failedTxId]);
      expect(ledger(), isEmpty);
    });

    testWidgets('a retry of the same link that saves leaves the earlier failed attempt to be refunded', (tester) async {
      enqueueSucceeds = false;
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          return _spent;
        }
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      };
      await pump(tester);
      await tapSave(tester);
      final String failedTxId = 'spend_${app_state.prismUser.id}_${spendCalls.single['requestId']}';

      enqueueSucceeds = true;
      await tapSave(tester);
      expect(enqueued, hasLength(2));
      expect(spendCalls, hasLength(2));

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refunds.map((Map<String, dynamic> refund) => refund['transactionId']), <Object?>[failedTxId]);
      expect(ledger(), isEmpty);
    });
  });

  group('each paid save is settled by its own transaction', () {
    setUp(() => CoinsService.instance.pendingRetryInterval = const Duration(milliseconds: 50));

    testWidgets('a retry that saves while recovery runs does not clear the failed attempt of the same link', (
      tester,
    ) async {
      IosWallpaperGuideSession.shown = false;
      CoinsService.instance.abandonedDownloadAfter = Duration.zero;
      enqueueSucceeds = false;
      backend.onCall = offlineRefunds();
      await pump(tester);
      await tapSave(tester);
      final String failedTxId = txIdOf(0);
      expect(ledger().map((Map<String, dynamic> e) => e['txId']), <Object?>[failedTxId]);

      enqueueSucceeds = true;
      await tapSave(tester);
      expect(find.text('Open Photos'), findsOneWidget);
      await tester.runAsync(CoinsService.instance.refundAbandonedDownload);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(find.text('Open Photos'), findsNothing);

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refundedIds(refunds), <Object?>[failedTxId]);
      expect(ledger(), isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('two buttons on one wallpaper: the one that saved is not refunded, the one that failed is', (
      tester,
    ) async {
      final List<Completer<bool>> saves = <Completer<bool>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        enqueueChannel,
        (message) async {
          enqueued.add((message! as List<Object?>).single);
          final Completer<bool> done = Completer<bool>();
          saves.add(done);
          return <Object?>[OperationResult(success: await done.future)];
        },
      );
      backend.onCall = offlineRefunds();
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: Column(
              children: <Widget>[
                DownloadButton(
                  key: ValueKey<String>('a'),
                  link: _link,
                  label: 'Save',
                  wallpaperSource: WallpaperSource.wallhaven,
                ),
                DownloadButton(
                  key: ValueKey<String>('b'),
                  link: _link,
                  label: 'Save',
                  wallpaperSource: WallpaperSource.wallhaven,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(PrimaryActionPill).at(0));
      await settle(tester);
      await tester.tap(find.byType(PrimaryActionPill).at(1));
      await settle(tester);
      expect(saves, hasLength(2));

      saves[0].complete(true);
      await settle(tester);
      saves[1].complete(false);
      await settle(tester);

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refundedIds(refunds), <Object?>[txIdOf(1)]);
      expect(ledger(), isEmpty);
    });

    testWidgets('leaving the page while the charge is in flight releases the entry when the refund fails', (
      tester,
    ) async {
      final Completer<void> reply = Completer<void>();
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          await reply.future;
          return _spent;
        }
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      };
      await pump(tester);
      await tester.tap(find.byType(PrimaryActionPill));
      await settle(tester);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SizedBox(),
        ),
      );
      reply.complete();
      await settle(tester);

      expect(enqueued, isEmpty);
      expect(ledger().map((Map<String, dynamic> e) => e['txId']), <Object?>[txIdOf(0)]);

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refundedIds(refunds), <Object?>[txIdOf(0)]);
      expect(ledger(), isEmpty);
    });

    testWidgets('a payer who signs out during the save keeps no entry when the save succeeds', (tester) async {
      final Completer<bool> save = holdSaves();
      backend.onCall = offlineRefunds();
      await pump(tester);
      await tester.tap(find.byType(PrimaryActionPill));
      await settle(tester);
      expect(enqueued, hasLength(1));

      signOut();
      save.complete(true);
      await settle(tester);

      expect(ledger(), isEmpty);
      signInAgain();
      final List<Map<String, dynamic>> refunds = await restart(tester);
      expect(refunds, isEmpty);
    });

    testWidgets('a payer who signs out during a failing save is refunded after signing in again', (tester) async {
      final Completer<bool> save = holdSaves();
      backend.onCall = offlineRefunds();
      await pump(tester);
      await tester.tap(find.byType(PrimaryActionPill));
      await settle(tester);
      expect(enqueued, hasLength(1));

      signOut();
      save.complete(false);
      await settle(tester);

      expect(ledger().map((Map<String, dynamic> e) => e['txId']), <Object?>[txIdOf(0)]);
      signInAgain();
      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refundedIds(refunds), <Object?>[txIdOf(0)]);
      expect(ledger(), isEmpty);
    });
  });

  group('download that outlasts the grace period', () {
    testWidgets('a save held open by a system dialog is not refunded, and finishes as a normal save', (tester) async {
      final Completer<void> dialog = Completer<void>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        enqueueChannel,
        (message) async {
          enqueued.add((message! as List<Object?>).single);
          await dialog.future;
          return <Object?>[OperationResult(success: true)];
        },
      );
      await pump(tester);
      await tapSave(tester);
      expect(enqueued, hasLength(1));
      expect(ledger(), hasLength(1));

      final List<Map<String, dynamic>> refunds = await restart(tester);
      expect(refunds, isEmpty);
      expect(ledger(), hasLength(1));

      dialog.complete();
      await settle(tester);
      await tester.runAsync(CoinsService.instance.refundAbandonedDownload);

      expect(refunds, isEmpty);
      expect(ledger(), isEmpty);
      expect(results().single.result, 'success');
    });

    testWidgets('a paid save that ends with an unconfirmed refund is refunded as soon as the tap ends', (tester) async {
      CoinsService.instance.abandonedDownloadAfter = Duration.zero;
      enqueueSucceeds = false;
      int refundCalls = 0;
      final List<Map<String, dynamic>> recovered = <Map<String, dynamic>>[];
      backend.onCall = (name, parameters) async {
        if (name == 'spendCoins') {
          spendCalls.add(parameters);
          return _spent;
        }
        if (++refundCalls == 1) throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
        recovered.add(parameters);
        return const <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 95,
          'currentBalance': 100,
          'delta': 5,
        };
      };
      await pump(tester);
      await tapSave(tester);

      expect(results().single.result, 'failed');
      expect(recovered.single['transactionId'], 'spend_${app_state.prismUser.id}_${spendCalls.single['requestId']}');
      expect(ledger(), isEmpty);
    });

    testWidgets('a tap that paid nothing leaves a running download of the same link alone', (tester) async {
      await tester.runAsync(
        () => CoinsService.instance.spend(CoinSpendAction.wallpaperDownload, pendingDownloadLink: _link),
      );
      app_state.prismUser.coins = 2;
      CoinsService.instance.balanceNotifier.value = 2;
      await pump(tester);
      await tapSave(tester);
      expect(find.text('Not enough coins'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(results().last.result, 'cancelled');

      final List<Map<String, dynamic>> refunds = await restart(tester);
      await settle(tester);

      expect(refunds, isEmpty);
      expect(ledger(), hasLength(1));
    });
  });

  group('protected Prism originals', () {
    testWidgets('verified acquired native original is reused by canonical identity without remote access', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      backend.originalAuthenticated = false;
      final index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      final file = await fixtureImage(tester, 'acquired.jpg');
      downloadsOnDisk = [file.path];
      await index.remember(link: 'https://old.example/acquired.jpg', id: 'wall-1', source: WallpaperSource.prism);
      expect(
        await OriginalAccessService.instance.resolve(
          url: file.path,
          wallpaperId: 'wall-1',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.edit,
        ),
        file.path,
      );
      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);
      expect(enqueued, hasLength(1));
      final request = enqueued.single! as DownloadRequest;
      expect(request.link, file.path);
      expect(request.isLocalFile, isTrue);
      expect(backend.originalCalls, isEmpty);
      expect(backend.originalDebits, 0);
    });

    testWidgets('insufficient server balance offers recovery without acquiring or transforming', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      backend.originalBalance = 2;
      var transformed = false;
      await pump(
        tester,
        source: WallpaperSource.prism,
        variant: DownloadVariant(
          key: 'tint-ff8800',
          prepare: () async {
            transformed = true;
            return tinted;
          },
          prepareAuthorized: (_) async {
            transformed = true;
            return tinted;
          },
        ),
      );
      await tapSave(tester);
      expect(find.text('Not enough coins'), findsOneWidget);
      expect(find.text('Upgrade to Pro'), findsOneWidget);
      expect(find.text(watchAdOptionLabel(AppLocalizationsEn())), findsOneWidget);
      expect(transformed, isFalse);
      expect(enqueued, isEmpty);
      expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), isEmpty);
      expect(backend.originalDebits, 0);
    });

    testWidgets('server premium metadata and price override a stale free client snapshot', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      await pump(tester, source: WallpaperSource.prism, premiumContent: false, link: '');
      await tapSave(tester);
      expect(enqueued, isEmpty);
      expect(find.textContaining('20'), findsWidgets);
      expect(backend.originalCalls.every((call) => call['mode'] == 'quote'), isTrue);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      expect(enqueued, hasLength(1));
      expect((enqueued.single! as DownloadRequest).link, 'https://signed.test/wall-1');
      expect((enqueued.single! as DownloadRequest).filenameWithoutExtension, 'wall-1');
      expect(backend.originalDebits, 1);
      expect(backend.originalBalance, 80);
      expect(CoinsService.instance.balanceNotifier.value, 80);
      expect(app_state.prismUser.coins, 80);
      expect(spendCalls, isEmpty);
    });

    for (final entitlement in ['pro', 'pass']) {
      testWidgets('server $entitlement grants premium access without a client-side spend', (tester) async {
        backend.originalAssets['wall-1'] = (premium: true, coins: 20);
        backend.originalPro = entitlement == 'pro';
        backend.originalPass = entitlement == 'pass';
        await pump(tester, source: WallpaperSource.prism, premiumContent: true);
        await tapSave(tester);
        expect(enqueued, hasLength(1));
        expect(backend.originalDebits, 0);
        expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), hasLength(1));
        expect(spendCalls, isEmpty);
      });
    }

    testWidgets('authentication denial never transforms or saves an arbitrary cached Prism original', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      backend.originalAuthenticated = false;
      final cached = await fixtureImage(tester, 'unacquired.jpg');
      offlineFixture.mapSource(_link, cached);
      var transformed = false;
      await pump(
        tester,
        source: WallpaperSource.prism,
        variant: DownloadVariant(
          key: 'tint-ff8800',
          prepare: () async {
            transformed = true;
            return tinted;
          },
          prepareAuthorized: (_) async {
            transformed = true;
            return tinted;
          },
        ),
      );
      await tapSave(tester);
      expect(transformed, isFalse);
      expect(enqueued, isEmpty);
      expect(backend.originalDebits, 0);
      expect(spendCalls, isEmpty);
    });

    testWidgets('account switch after quote never acquires or saves for the next account', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'other-user'
        ..loggedIn = true;
      await tester.tap(find.text('Download').last);
      await settle(tester);
      expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), isEmpty);
      expect(backend.originalDebits, 0);
      expect(enqueued, isEmpty);
    });

    testWidgets('a failed native save retries its original receipt without a second debit', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 20);
      enqueueSucceeds = false;
      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      expect(backend.originalDebits, 1);
      enqueueSucceeds = true;
      await tapSave(tester);
      expect(enqueued, hasLength(2));
      expect(backend.originalDebits, 1);
      final acquisitions = backend.originalCalls.where((call) => call['mode'] != 'quote').toList();
      expect(CoinsService.instance.balanceNotifier.value, 80);
      expect(app_state.prismUser.coins, 80);
      expect(acquisitions[0]['requestId'], acquisitions[1]['requestId']);
      expect(spendCalls, isEmpty);
    });
  });

  group('guest', () {
    for (final scenario in <({String name, String link, String id, WallpaperSource source})>[
      (name: 'Prism', link: '', id: 'wall-1', source: WallpaperSource.prism),
      (name: 'Wallhaven', link: _link, id: 'wall-1', source: WallpaperSource.wallhaven),
      (name: 'Pexels', link: _link, id: 'wall-1', source: WallpaperSource.pexels),
      (name: 'local file', link: '/local.jpg', id: 'wall-1', source: WallpaperSource.downloaded),
      (name: 'bundled starter', link: '/starter-sunset.jpg', id: 'starter-sunset', source: WallpaperSource.prism),
      (name: 'unlocked Drop', link: _link, id: 'wall-1', source: WallpaperSource.prism),
    ]) {
      testWidgets('cancelled sign-in blocks ${scenario.name} before preparation, spending or save despite local Pro', (
        tester,
      ) async {
        app_state.prismUser = app_constants.createGuestPrismUser()..premium = true;
        if (scenario.name == 'unlocked Drop') {
          CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
            'wall-1': DropUnlock(wallId: 'wall-1', weekKey: '2026-W43', url: _link),
          });
          addTearDown(() => CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{});
        }
        final originalSignIn = signedInActionSignIn;
        addTearDown(() => signedInActionSignIn = originalSignIn);
        var signIns = 0;
        var preparations = 0;
        signedInActionSignIn = (_) async {
          signIns++;
          return false;
        };
        await pump(
          tester,
          source: scenario.source,
          link: scenario.link,
          contentId: scenario.id,
          variant: DownloadVariant(
            key: 'variant',
            prepare: () async {
              preparations++;
              return tinted;
            },
          ),
        );

        await tapSave(tester);

        expect(signIns, 1);
        expect(preparations, 0);
        expect(backend.originalCalls, isEmpty);
        expect(spendCalls, isEmpty);
        expect(enqueued, isEmpty);
        expect(saved, isEmpty);
        expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>(), isEmpty);
      });
    }

    testWidgets('a protected Prism original offers sign in without calling original access', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      backend.originalAuthenticated = false;
      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);
      expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
      expect(backend.originalCalls, isEmpty);
      expect(enqueued, isEmpty);
      Navigator.of(tester.element(find.text('Sign in to save this wallpaper'))).pop();
      await settle(tester);
      expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>(), isEmpty);
    });

    testWidgets('a guest with Pro is asked to sign in without calling original access', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser()..premium = true;
      backend.originalAuthenticated = false;
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final signIn = signedInActionSignIn;
      addTearDown(() => signedInActionSignIn = signIn);
      var signIns = 0;
      signedInActionSignIn = (_) async {
        signIns++;
        return false;
      };
      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);

      expect(signIns, 1);
      expect(backend.originalCalls, isEmpty);
      expect(enqueued, isEmpty);
      expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>(), isEmpty);
    });

    testWidgets('a Pro wallpaper requires sign-in before coins, Pro or an ad', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      await pump(tester, premiumContent: true);
      await tapSave(tester);

      expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
      expect(find.text('Pro wallpaper'), findsNothing);
      expect(find.text('Get Pro'), findsNothing);
      expect(find.textContaining('Watch a video'), findsNothing);
      expect(enqueued, isEmpty);
      expect(fakeAnalytics.events.whereType<DownloadAttemptEvent>(), isEmpty);
    });
  });

  group('desktop version', () {
    const WallDesktopVariant desktop = WallDesktopVariant(
      version: 'a1b2c3d4e5f60718',
      thumbnailUrl: 'https://img.prismwalls.com/previews/desktop-x.jpg',
      width: 2560,
      height: 1600,
    );

    testWidgets('saves the desktop file under its own name', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      await pump(tester, source: WallpaperSource.prism, desktop: desktop);
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);

      expect(backend.originalCalls, isNotEmpty);
      expect(backend.originalCalls.every((call) => call['variant'] == 'desktop'), isTrue);
      final DownloadRequest request = enqueued.single! as DownloadRequest;
      expect(request.link, 'https://signed.test/wall-1');
      expect(request.filenameWithoutExtension, 'sunset_desktop-a1b2c3d4e5f60718');
      final String pendingKey =
          'originalAccess.${app_state.prismUser.id}.${OriginalAccessService.grantKey('wall-1', desktop: true, desktopVersion: desktop.version)}.download';
      expect(getIt<SettingsLocalDataSource>().get<String?>(pendingKey, hasDefault: true), isNull);
      expect(getIt<SettingsLocalDataSource>().get<int?>('$pendingKey.until', hasDefault: true), isNull);
      final Map<String, dynamic> acquisitions =
          jsonDecode(getIt<SettingsLocalDataSource>().get<String>('downloaded_walls_v1', defaultValue: '{}'))
              as Map<String, dynamic>;
      final String desktopIdentity = DownloadVariant.identityFor(_link, 'desktop-${desktop.version}');
      final Iterable<Map<String, dynamic>> desktopAcquisitions = acquisitions.values
          .whereType<Map>()
          .map((Map value) => Map<String, dynamic>.from(value))
          .where(
            (Map<String, dynamic> value) =>
                value['owner'] == app_state.prismUser.id &&
                value['id'] == 'wall-1' &&
                value['source'] == 'prism' &&
                value['link'] == desktopIdentity,
          );
      expect(desktopAcquisitions, hasLength(1));
      expect(desktopAcquisitions.single['original'], isFalse);
    });

    testWidgets('the phone download sends no variant', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);

      expect(backend.originalCalls, isNotEmpty);
      expect(backend.originalCalls.every((call) => !call.containsKey('variant')), isTrue);
    });

    testWidgets('a phone copy in Downloads does not stand in for the desktop file', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      final File phone = File('${tempDir.path}/sunset.jpg')..writeAsStringSync('x');
      downloadsOnDisk = <String>[phone.path];
      await index.remember(link: _link, id: 'wall-1', source: WallpaperSource.prism);
      await pump(tester, source: WallpaperSource.prism, desktop: desktop);
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);

      final List<Map<String, dynamic>> acquisitions = backend.originalCalls
          .where((call) => call['mode'] != 'quote')
          .toList();
      expect(acquisitions, hasLength(1));
      expect(acquisitions.single['variant'], 'desktop');
      expect((enqueued.single! as DownloadRequest).link, 'https://signed.test/wall-1');
    });

    testWidgets('the desktop setting survives wrapped feed pages and swipes', (tester) async {
      final List<FeedItemEntity> blocItems = <FeedItemEntity>[
        _desktopFeedItem('desktop-a'),
        _desktopFeedItem('desktop-b'),
        _desktopFeedItem('desktop-c', hasDesktop: false),
      ];
      getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore())));
      getIt.registerLazySingleton<RecentlyViewedStore>(
        () => RecentlyViewedStore(SettingsLocalDataSource(InMemoryLocalStore())),
      );
      addTearDown(() => getIt.unregister<FavoritesLocalDataSource>());
      addTearDown(() => getIt.unregister<TasteSignalStore>());
      addTearDown(() => getIt.unregister<RecentlyViewedStore>());
      getIt.registerFactory<WallpaperDetailBloc>(() {
        final _MockWallpaperDetailBloc bloc = _MockWallpaperDetailBloc();
        whenListen(
          bloc,
          const Stream<WallpaperDetailState>.empty(),
          initialState: WallpaperDetailLoaded(
            entity: blocItems.removeAt(0),
            recommendations: const RecommendationState.exhausted(),
          ),
        );
        return bloc;
      });
      addTearDown(() => getIt.unregister<WallpaperDetailBloc>());

      final List<FeedItemEntity> feedItems = <FeedItemEntity>[
        _desktopFeedItem('desktop-a'),
        _desktopFeedItem('desktop-b'),
        _desktopFeedItem('desktop-c', hasDesktop: false),
      ];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (BuildContext context) {
              final WallpaperFeed feed = WallpaperFeed(
                grid: context,
                tiles: <WallpaperFeedTile>[
                  for (final (int index, FeedItemEntity item) in feedItems.indexed)
                    (item: item, index: index, heroTag: 'desktop-$index'),
                ],
              );
              return WallpaperDetailScreen(
                entity: feedItems.first,
                feed: feed,
                desktopDownload: true,
              ).wrappedRoute(context);
            },
          ),
        ),
      );

      expect(find.byType(WallpaperDetailScreen), findsOneWidget);
      expect(
        tester
            .widgetList<WallpaperDetailScreen>(find.byType(WallpaperDetailScreen))
            .every((WallpaperDetailScreen page) => page.desktopDownload),
        isTrue,
      );
      expect(tester.widget<DownloadButton>(find.byType(DownloadButton)).desktop?.version, 'aaaaaaaaaaaaaaaa');
      await tester.fling(find.byType(WallpaperQuickActionRegion).first, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<WallpaperDetailScreen>(find.byType(WallpaperDetailScreen))
            .every((WallpaperDetailScreen page) => page.desktopDownload),
        isTrue,
      );
      expect(find.byType(WallpaperDetailScreen), findsOneWidget);
      expect(tester.widget<DownloadButton>(find.byType(DownloadButton)).desktop?.version, 'bbbbbbbbbbbbbbbb');
      await tester.fling(find.byType(WallpaperQuickActionRegion).first, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.byType(WallpaperDetailScreen), findsOneWidget);
      expect(tester.widget<WallpaperDetailScreen>(find.byType(WallpaperDetailScreen)).desktopDownload, isTrue);
      expect(tester.widget<DownloadButton>(find.byType(DownloadButton)).desktop, isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('watch set', () {
    const WallDesktopVariant desktop = WallDesktopVariant(
      version: 'a1b2c3d4e5f60718',
      thumbnailUrl: 'https://img.prismwalls.com/previews/desktop-x.jpg',
      width: 2560,
      height: 1600,
    );
    late List<String> prepared;
    late List<bool> savedDesktop;
    late String watchFile;

    setUp(() {
      prepared = <String>[];
      savedDesktop = <bool>[];
      watchFile = offlineFixture.createImageSync('watch.png').path;
    });

    DownloadSet watchSet({WallDesktopVariant? desktop, bool fails = false}) => DownloadSet(
      key: 'watch-apple_46',
      desktop: desktop,
      prepare: (String source) async {
        prepared.add(source);
        if (fails) throw StateError('render failed');
        return <String, String>{'watch-apple_46': watchFile};
      },
      onSaved: ({required bool desktopSaved, required Map<String, String> files}) => savedDesktop.add(desktopSaved),
    );

    // The app deletes the watch image with real file IO, which a fixed number of pumps can miss on a busy machine.
    Future<void> settleCleanup(WidgetTester tester) async {
      await waitForRealIo(tester, () => !File(watchFile).existsSync(), reason: 'set cleanup');
      await settle(tester);
    }

    List<String> savedNames() => enqueued.map((Object? r) => (r! as DownloadRequest).filenameWithoutExtension).toList();

    testWidgets('a set checks the total again before granting either file', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);
      backend.originalBalance = 30;
      CoinsService.instance.applyServerBalance(30, ownerId: app_state.prismUser.id);
      await tester.tap(find.text('Download').last);
      await settle(tester);

      expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), isEmpty);
      expect(backend.originalBalance, 30);
      expect(enqueued, isEmpty);
      expect(results().single.reason, 'insufficient_balance');
    });

    testWidgets('a free set still saves while a refund debt is open', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 0);
      backend.originalBalance = 0;
      getIt.registerSingleton<FirestoreClient>(ServerBalanceFirestore(-20));
      CoinsService.instance.applyServerBalance(-20, ownerId: app_state.prismUser.id);
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);
      await pumpUntil(tester, () => enqueued.isNotEmpty);

      expect(find.text(AppLocalizationsEn().economyNotEnoughCoins), findsNothing);
      expect(CoinsService.instance.balanceNotifier.value, -20);
      await settle(tester);
      await settleCleanup(tester);
    });

    testWidgets('a set keeps the sheet busy through preparation, save and cleanup', (tester) async {
      final List<bool> busy = <bool>[];
      final Completer<Map<String, String>> preparedFiles = Completer<Map<String, String>>();
      await pump(
        tester,
        set: DownloadSet(
          key: 'watch-apple_46',
          prepare: (_) => preparedFiles.future,
          onBusyChanged: (bool value) {
            if (!value) expect(File(watchFile).existsSync(), isFalse);
            busy.add(value);
          },
          onSaved: ({required bool desktopSaved, required Map<String, String> files}) {
            expect(busy, <bool>[true]);
            expect(File(files['watch-apple_46']!).existsSync(), isTrue);
          },
        ),
      );
      await tapSave(tester);
      expect(busy, <bool>[true]);
      preparedFiles.complete(<String, String>{'watch-apple_46': watchFile});
      await settle(tester);
      await settleCleanup(tester);

      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(busy, <bool>[true, false]);
      expect(File(watchFile).existsSync(), isFalse);
    });

    testWidgets('a set closed during preparation still saves every file and cleans up', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final Completer<Map<String, String>> preparedFiles = Completer<Map<String, String>>();
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: DownloadSet(
          key: 'watch-apple_46',
          prepare: (String source) {
            prepared.add(source);
            return preparedFiles.future;
          },
        ),
      );
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await pumpUntil(tester, () => prepared.isNotEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      preparedFiles.complete(<String, String>{'watch-apple_46': watchFile});
      await waitForRealIo(tester, () => !File(watchFile).existsSync(), reason: 'closed set cleanup');
      await settle(tester);

      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(File(watchFile).existsSync(), isFalse);
    });

    testWidgets('a repeat set advertises both paid items rather than one download', (tester) async {
      final File local = File('${tempDir.path}/sunset_watch-apple_46.png')..writeAsStringSync('x');
      downloadsOnDisk = <String>[local.path];
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);

      expect(
        find.text(AppLocalizationsEn().economyDownloadAgainCost(CoinPolicy.wallpaperDownload * 2)),
        findsOneWidget,
      );
      expect(find.text('Already in Downloads'), findsOneWidget);
      expect(enqueued, isEmpty);
    });

    testWidgets('one remaining grace download saves phone and watch but cannot authorize a paid desktop quote', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalGrace = 1;
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);

      final List<Map<String, dynamic>> grants = backend.originalCalls.where((call) => call['mode'] != 'quote').toList();
      expect(grants.map((call) => call['maxCoins']), <int>[0, 0]);
      expect(backend.originalDebits, 0);
      expect(backend.originalGrace, 0);
      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(savedDesktop, <bool>[false]);
    });

    testWidgets('an account switch during the phone save stops the remaining set without refunding the phone', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final String owner = app_state.prismUser.id;
      onEnqueue = () {
        if (enqueued.length == 1) {
          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'account-b'
            ..loggedIn = true;
        }
      };
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      await settleCleanup(tester);

      expect(savedNames(), <String>['sunset']);
      expect(savedDesktop, isEmpty);
      expect(File(watchFile).existsSync(), isFalse);
      expect(results().single.reason, 'account_changed');
      final settings = getIt<SettingsLocalDataSource>();
      expect(settings.get<String?>('originalAccess.$owner.wall-1.download', hasDefault: true), isNull);
      expect(spendCalls, isEmpty);
    });

    testWidgets('an account switch during the cache lookup after preparation saves nothing', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      OfflineAssetStore.testOverride = _SwitchingAccountAssetStore(
        directory: Directory('${tempDir.path}/prepared-switch'),
        onLookup: () {
          if (prepared.isEmpty) return;
          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'account-b'
            ..loggedIn = true;
        },
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      await pump(tester, source: WallpaperSource.prism, set: watchSet());
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      await settleCleanup(tester);

      expect(prepared, hasLength(1));
      expect(app_state.prismUser.id, 'account-b');
      expect(savedNames(), isEmpty);
    });

    testWidgets('an account switch during the desktop cache lookup does not save the desktop file', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      OfflineAssetStore.testOverride = _SwitchingAccountAssetStore(
        directory: Directory('${tempDir.path}/desktop-switch'),
        onLookup: () {
          // The phone and watch files are saved, so this is the lookup for the desktop file.
          if (enqueued.length < 2) return;
          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'account-b'
            ..loggedIn = true;
        },
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      await settleCleanup(tester);

      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(app_state.prismUser.id, 'account-b');
    });

    for (final (String code, String reason) in <(String, String)>[
      ('PHOTO_PERMISSION_DENIED', 'permission_denied'),
      ('PHOTO_PERMISSION_RESTRICTED', 'permission_restricted'),
      ('PHOTO_PERMISSION_UNKNOWN', 'permission_unknown'),
      ('STORAGE_PERMISSION_REQUIRED', 'storage_permission_required'),
    ]) {
      testWidgets('a first-save $code stops the set and cleans its image', (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
          enqueueChannel,
          (message) async {
            enqueued.add((message! as List<Object?>).single);
            return <Object?>[OperationResult(success: false, errorCode: code)];
          },
        );
        await pump(tester, set: watchSet());
        await tapSave(tester);
        await settleCleanup(tester);

        expect(savedNames(), <String>['sunset']);
        expect(savedDesktop, isEmpty);
        expect(File(watchFile).existsSync(), isFalse);
        expect(results().single.reason, reason);
        expect(find.text('Saved'), findsNothing);
      });
    }

    testWidgets('one gate run saves the phone, watch and desktop files and charges two downloads', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
      getIt.registerSingleton<DownloadedWallIndex>(index);
      addTearDown(() => getIt.unregister<DownloadedWallIndex>());
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload * 2} coins'), findsOneWidget);
      await tapSave(tester);
      expect(find.text('Download · 40'), findsOneWidget);
      await tester.tap(find.text('Download').last);
      await settle(tester);
      await settleCleanup(tester);

      final Iterable<Map<String, dynamic>> quotes = backend.originalCalls.where((call) => call['mode'] == 'quote');
      final Iterable<Map<String, dynamic>> grants = backend.originalCalls.where((call) => call['mode'] != 'quote');
      expect(quotes.map((call) => call['variant']), unorderedEquals(<Object?>[null, 'desktop']));
      expect(grants.map((call) => call['variant']), <Object?>[null, 'desktop']);
      expect(grants.map((call) => call['maxCoins']), <Object?>[20, 20]);
      expect(backend.originalDebits, 2);
      expect(backend.originalBalance, 60);
      expect(spendCalls, isEmpty);
      expect(prepared, <String>['https://signed.test/wall-1']);
      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46', 'sunset_desktop-a1b2c3d4e5f60718']);
      expect((enqueued[1]! as DownloadRequest).isLocalFile, isTrue);
      expect((enqueued[2]! as DownloadRequest).isLocalFile, isFalse);
      expect(savedDesktop, <bool>[true]);
      expect(File(watchFile).existsSync(), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      for (final String identity in <String>[
        _link,
        'sunset_watch-apple_46.png',
        'sunset_desktop-a1b2c3d4e5f60718.png',
      ]) {
        expect(index.hasAcquired(link: identity, id: 'wall-1', source: WallpaperSource.prism), isTrue);
      }
      final Map<String, dynamic> records =
          jsonDecode(getIt<SettingsLocalDataSource>().get<String>('downloaded_walls_v1')) as Map<String, dynamic>;
      expect(
        records.values
            .whereType<Map<String, dynamic>>()
            .where((Map<String, dynamic> record) => record['owner'] == app_state.prismUser.id)
            .map((Map<String, dynamic> record) => (record['link'], record['original']))
            .toSet(),
        <(String, bool)>{
          (_link, true),
          ('sunset_watch-apple_46.png', false),
          ('sunset_desktop-a1b2c3d4e5f60718.png', false),
        },
      );
    });

    testWidgets('a set without a desktop version spends one download', (tester) async {
      await pump(tester, set: watchSet());
      expect(find.bySemanticsLabel('Save. Costs ${CoinPolicy.wallpaperDownload} coins'), findsOneWidget);
      await tapSave(tester);
      await settleCleanup(tester);

      expect(spendCalls, hasLength(1));
      expect(spendCalls.single['action'], CoinSpendAction.wallpaperDownload.name);
      expect(prepared, hasLength(1));
      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(savedDesktop, <bool>[false]);
      expect(File(watchFile).existsSync(), isFalse);
    });

    testWidgets('saving the same set twice prepares fresh files and settles each tap', (tester) async {
      await pump(tester, set: watchSet());
      await tapSave(tester);
      await settleCleanup(tester);
      expect(File(watchFile).existsSync(), isFalse);

      File(watchFile).writeAsBytesSync(File(tinted).readAsBytesSync());
      await tapSave(tester);
      await settleCleanup(tester);

      expect(spendCalls, hasLength(2));
      expect(prepared, hasLength(2));
      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46', 'sunset', 'sunset_watch-apple_46']);
      expect(savedDesktop, <bool>[false, false]);
      expect(File(watchFile).existsSync(), isFalse);
      expect(ledger(), isEmpty);
    });

    testWidgets('a balance below the set total grants nothing and makes no watch image', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalBalance = 30;
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), isEmpty);
      expect(backend.originalDebits, 0);
      expect(prepared, isEmpty);
      expect(enqueued, isEmpty);
    });

    testWidgets('a Pro wall with a pass saves the whole set free', (tester) async {
      backend.originalAssets['wall-1'] = (premium: true, coins: 15);
      backend.originalPass = true;
      await pump(
        tester,
        source: WallpaperSource.prism,
        premiumContent: true,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);

      expect(backend.originalDebits, 0);
      expect(backend.originalCalls.where((call) => call['mode'] != 'quote'), hasLength(2));
      expect(savedNames(), hasLength(3));
      expect(savedDesktop, <bool>[true]);
    });

    testWidgets('a failed desktop save keeps the phone and watch files and leaves its grant open', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      onEnqueue = () => enqueueSucceeds = enqueued.length < 3;
      await pump(
        tester,
        source: WallpaperSource.prism,
        set: watchSet(desktop: desktop),
      );
      await tapSave(tester);
      await tester.tap(find.text('Download').last);
      await settle(tester);

      expect(savedNames(), hasLength(3));
      expect(savedDesktop, <bool>[false]);
      final String desktopGrant =
          'originalAccess.${app_state.prismUser.id}.${OriginalAccessService.grantKey('wall-1', desktop: true, desktopVersion: desktop.version)}.download';
      final String phoneGrant = 'originalAccess.${app_state.prismUser.id}.wall-1.download';
      expect(getIt<SettingsLocalDataSource>().get<String?>(desktopGrant, hasDefault: true), isNotNull);
      expect(getIt<SettingsLocalDataSource>().get<String?>(phoneGrant, hasDefault: true), isNull);
    });

    testWidgets('a watch image that does not render saves nothing and refunds the spend', (tester) async {
      await pump(tester, set: watchSet(fails: true));
      await tapSave(tester);

      expect(spendCalls, hasLength(1));
      expect(enqueued, isEmpty);
      expect(savedDesktop, isEmpty);
      expect(fakeAnalytics.events.whereType<DownloadResultEvent>().single.reason, 'set_prepare_failed');
    });

    testWidgets('a watch file that fails after the phone saved keeps the spend and is not marked saved', (
      tester,
    ) async {
      final List<String> calls = <String>[];
      backend.onCall = (String name, Map<String, dynamic> parameters) async {
        calls.add(name);
        if (name == 'spendCoins') spendCalls.add(parameters);
        return _spent;
      };
      final List<Map<String, String>> savedFiles = <Map<String, String>>[];
      onEnqueue = () => enqueueSucceeds = enqueued.length < 2;
      await pump(
        tester,
        set: DownloadSet(
          key: 'watch-apple_46',
          prepare: (_) async => <String, String>{'watch-apple_46': watchFile},
          onSaved: ({required bool desktopSaved, required Map<String, String> files}) => savedFiles.add(files),
        ),
      );
      await tapSave(tester);
      await settleCleanup(tester);

      expect(savedNames(), <String>['sunset', 'sunset_watch-apple_46']);
      expect(spendCalls, hasLength(1));
      expect(calls.where((String name) => name != 'spendCoins'), isEmpty);
      expect(ledger(), isEmpty);
      expect(savedFiles, <Map<String, String>>[<String, String>{}]);
      expect(find.text('Saved'), findsNothing);
      final DownloadResultEvent result = fakeAnalytics.events.whereType<DownloadResultEvent>().single;
      expect((result.result, result.reason, result.stage), ('failed', 'set_save_failed', 'download'));
      expect(File(watchFile).existsSync(), isFalse);
    });
  });

  group('one-call free wall download', () {
    const WallDesktopVariant desktop = WallDesktopVariant(
      version: 'a1b2c3d4e5f60718',
      thumbnailUrl: 'https://img.prismwalls.com/previews/desktop-x.jpg',
      width: 2560,
      height: 1600,
    );

    tearDown(() {
      CoinsService.instance.passesNotifier.value = Passes.empty;
    });

    for (final ({String name, bool pro, bool pass, bool premiumWall, bool owned, int grace}) scenario in const [
      (name: 'Pro', pro: true, pass: false, premiumWall: false, owned: false, grace: 0),
      (name: 'active pass on a premium wall', pro: false, pass: true, premiumWall: true, owned: false, grace: 0),
      (name: 'owned creator wall', pro: false, pass: false, premiumWall: false, owned: true, grace: 0),
      (name: 'free save left', pro: false, pass: false, premiumWall: false, owned: false, grace: 2),
    ]) {
      testWidgets('${scenario.name} downloads with one resolve call using maxCoins 0 and no quote', (tester) async {
        backend.originalAssets['wall-1'] = (premium: scenario.premiumWall, coins: scenario.owned ? 0 : 20);
        backend.originalPro = scenario.pro;
        backend.originalPass = scenario.pass;
        backend.originalGrace = scenario.grace;
        app_state.prismUser.premium = scenario.pro;
        if (scenario.pass) {
          CoinsService.instance.setPassesForTest(
            Passes(premiumPassUntil: DateTime.now().add(const Duration(hours: 2))),
          );
        }
        if (scenario.grace > 0) await tester.runAsync(() => useGraceDownloads(scenario.grace));

        await pump(tester, source: WallpaperSource.prism, premiumContent: scenario.premiumWall, owned: scenario.owned);
        await tapSave(tester);

        expect(enqueued, hasLength(1));
        expect(backend.originalDebits, 0);
        expect(backend.originalCalls, hasLength(1));
        expect(backend.originalCalls.single['mode'], isNull);
        expect(backend.originalCalls.single['maxCoins'], 0);
        expect(spendCalls, isEmpty);
      });
    }

    testWidgets('wrong free guess opens consent once with the right numbers, analytics, and charges only after tap', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalGrace = 0;
      backend.originalBalance = 80;
      await tester.runAsync(() => useGraceDownloads(2));

      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);

      expect(enqueued, isEmpty);
      expect(backend.originalDebits, 0);
      expect(backend.originalCalls, hasLength(1));
      expect(backend.originalCalls.single['mode'], isNull);
      expect(backend.originalCalls.single['maxCoins'], 0);
      expect(find.text('Download · 20'), findsOneWidget);
      final shown = fakeAnalytics.events.whereType<CoinGateShownEvent>().single;
      expect(shown.phase, 'nudge');
      expect(shown.cost, 20);
      expect(shown.balance, 80);

      await tester.tap(find.text('Download').last);
      await settle(tester);

      expect(enqueued, hasLength(1));
      expect(backend.originalDebits, 1);
      expect(backend.originalBalance, 60);
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
      expect(backend.originalCalls.map((c) => c['maxCoins']), <Object?>[0, 20]);
      final choice = fakeAnalytics.events.whereType<CoinGateChoiceEvent>().single;
      expect(choice.phase, 'nudge');
      expect(choice.choice, CoinGateChoiceValue.spend);
      expect(choice.cost, 20);
      expect(choice.balance, 80);
    });

    testWidgets('wrong free guess with insufficient balance shows low-balance sheet with same phase and no debit', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalGrace = 0;
      backend.originalBalance = 5;
      await tester.runAsync(() => useGraceDownloads(2));

      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(enqueued, isEmpty);
      expect(backend.originalDebits, 0);
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
      final shown = fakeAnalytics.events.whereType<CoinGateShownEvent>().single;
      expect(shown.phase, 'nudge');
      expect(shown.cost, 20);
      expect(shown.balance, 5);
    });

    testWidgets('phone plus desktop set with free saves left still quotes both first', (tester) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalGrace = 1;
      await tester.runAsync(() => useGraceDownloads(1));
      final DownloadSet set = DownloadSet(
        key: 'watch-apple_46',
        prepare: (_) async => <String, String>{},
        desktop: desktop,
      );

      await pump(tester, source: WallpaperSource.prism, set: set);
      await tapSave(tester);

      final List<Map<String, dynamic>> firstTwo = backend.originalCalls.take(2).toList();
      expect(firstTwo, hasLength(2));
      expect(firstTwo.every((c) => c['mode'] == 'quote'), isTrue);
      expect(firstTwo.map((c) => c['variant']), unorderedEquals(<Object?>[null, 'desktop']));
    });

    testWidgets('leaving the page before a fast-path refusal arrives opens no sheet and leaves balance unchanged', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      backend.onCall = (name, parameters) async {
        if (name == 'resolveOriginalAccess') {
          backend.originalCalls.add(parameters);
          await gate.future;
          return <String, dynamic>{'status': 'price_changed', 'requiredCoins': 20, 'currentBalance': 50};
        }
        return <String, Object>{
          'success': true,
          'changed': false,
          'bypassed': true,
          'currentBalance': 100,
          'graceDownloadsLeft': 2,
          'reason': 'grace_download',
        };
      };
      await tester.runAsync(() => useGraceDownloads(2));
      CoinsService.instance.balanceNotifier.value = 99;
      await pump(tester, source: WallpaperSource.prism, link: '');
      await tester.tap(find.byType(PrimaryActionPill));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      gate.complete();
      await settle(tester);

      expect(backend.originalCalls, hasLength(1));
      expect(backend.originalCalls.single['maxCoins'], 0);
      expect(CoinsService.instance.balanceNotifier.value, 99);
      expect(find.text('Download · 20'), findsNothing);
    });

    testWidgets('an attempt left over from more than five minutes ago does not fail an expected-free download', (
      tester,
    ) async {
      backend.originalAssets['wall-1'] = (premium: false, coins: 20);
      backend.originalPro = true;
      app_state.prismUser.premium = true;
      final String key = 'originalAccess.${app_state.prismUser.id}.wall-1.download';
      await tester.runAsync(() async {
        await getIt<SettingsLocalDataSource>().set(key, 'stale-request-1');
        await getIt<SettingsLocalDataSource>().set('$key.until', 1);
      });

      await pump(tester, source: WallpaperSource.prism);
      await tapSave(tester);

      expect(enqueued, hasLength(1));
      expect(backend.originalDebits, 0);
      expect(backend.originalCalls.map((c) => c['requestId']), isNot(contains('stale-request-1')));
      expect(backend.originalCalls.last['maxCoins'], 0);
    });

    testWidgets('timeout then retry on a free save reuses requestId and spends one free save', (tester) async {
      int serverGrace = 2;
      bool timeoutOnce = true;
      final Map<String, Map<String, dynamic>> receipts = <String, Map<String, dynamic>>{};
      backend.onCall = (name, parameters) async {
        if (name != 'resolveOriginalAccess') {
          return <String, Object>{
            'success': true,
            'changed': false,
            'bypassed': true,
            'currentBalance': 100,
            'graceDownloadsLeft': serverGrace,
            'dailyFreeSaveDay': economyDayKey(DateTime.now()),
            'reason': 'grace_download',
          };
        }
        backend.originalCalls.add(parameters);
        final String key = '${parameters['assetId']}:${parameters['requestId']}';
        final Map<String, dynamic>? previous = receipts[key];
        if (previous != null) return previous;
        serverGrace--;
        final grant = <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/wall-1',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'transactionId': 'tx:$key',
          'currentBalance': 100,
          'chargedCoins': 0,
          'basis': 'grace',
        };
        receipts[key] = grant;
        if (timeoutOnce) {
          timeoutOnce = false;
          throw FirebaseFunctionsException(code: 'deadline-exceeded', message: 'timeout');
        }
        return grant;
      };
      await tester.runAsync(() => useGraceDownloads(2));

      await pump(tester, source: WallpaperSource.prism, link: '');
      await tapSave(tester);
      expect(enqueued, isEmpty);
      expect(serverGrace, 1);

      await tapSave(tester);
      expect(enqueued, hasLength(1));
      expect(serverGrace, 1);
      expect(backend.originalCalls, hasLength(2));
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
      expect(backend.originalCalls[0]['requestId'], backend.originalCalls[1]['requestId']);
    });
  });
}
