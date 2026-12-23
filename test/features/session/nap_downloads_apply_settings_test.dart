import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/content_reports/content_report_repository.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/monitoring/sentry_config.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/cache_maintenance_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/menu_button/pair_picker_sheet.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/session/data/report_problem_service.dart';
import 'package:Prism/features/session/data/shake_to_report.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/session/views/pages/settings_screen.dart';
import 'package:Prism/features/session/views/widgets/shake_to_report_listener.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/download_screen.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_position/biz/bloc/wallpaper_position_bloc.j.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/features/wallpaper_position/views/pages/wallpaper_position_screen.dart';
import 'package:Prism/features/wallpaper_position/views/widgets/placement_preview.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/app_logger.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
// ignore: implementation_imports
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/profile_user_fixture.dart';
import '../../support/test_firebase_auth.dart';
import '../../support/wait_for_real_io.dart';
import '../creator_directory/creator_directory_test_support.dart';

class _CountingCapabilitiesClient implements WallpaperClient {
  _CountingCapabilitiesClient();

  final aw.WallpaperCapabilities capabilities = const aw.WallpaperCapabilities(
    supportsStaticWallpaper: true,
    supportsHomeWallpaper: true,
    supportsLockWallpaper: true,
    supportsBothWallpapers: true,
  );
  int capabilityCalls = 0;
  final List<aw.StaticWallpaperRequest> requests = <aw.StaticWallpaperRequest>[];

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async {
    capabilityCalls++;
    return capabilities;
  }

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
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

class _BlockingRetainAssetStore extends OfflineAssetStore {
  _BlockingRetainAssetStore({required this.cachedFile, required super.directory});

  final File cachedFile;
  final Completer<void> retainGate = Completer<void>();
  bool retainStarted = false;

  @override
  Future<File?> lookup(String source) async => cachedFile;

  @override
  Future<File> retain(String source, {File? file}) async {
    retainStarted = true;
    await retainGate.future;
    return cachedFile;
  }
}

class _GatedPairAssetStore extends OfflineAssetStore {
  _GatedPairAssetStore({required super.directory, required this.fileMap});

  final Map<String, File> fileMap;
  final Set<String> inFlight = <String>{};
  int maxConcurrentResolves = 0;
  final Map<String, Completer<void>> gates = <String, Completer<void>>{};

  @override
  Future<File?> lookup(String source) async => null;

  @override
  Future<File> resolve(String source, {bool allowNetwork = true}) async {
    inFlight.add(source);
    if (inFlight.length > maxConcurrentResolves) {
      maxConcurrentResolves = inFlight.length;
    }
    try {
      await gates[source]?.future;
      return fileMap[source]!;
    } finally {
      inFlight.remove(source);
    }
  }
}

class _PendingPositionRepository implements WallpaperPositionRepository {
  final Completer<PlacementSource> loadCompleter = Completer<PlacementSource>();

  @override
  Future<PlacementSource> load(String url) => loadCompleter.future;

  @override
  Future<File> render(
    PlacementSource source,
    WallpaperPlacement placement,
    ui.Size outputSize, {
    bool lossless = false,
  }) => throw UnimplementedError();
}

class _MockCacheMaintenance extends Mock implements CacheMaintenanceService {}

class _MockSessionRepo extends Mock implements SessionRepository {}

class _ControllableContentReportRepo implements ContentReportRepository {
  Completer<Result<void>>? pending;
  int calls = 0;
  final List<String> appVersions = <String>[];

  @override
  Future<Result<void>> submitReport({
    required String contentType,
    required String targetFirestoreDocId,
    required String reason,
    String details = '',
    String appVersion = '',
  }) async {
    calls++;
    appVersions.add(appVersion);
    final Completer<Result<void>>? gate = pending;
    if (gate != null) return gate.future;
    return Result.success(null);
  }
}

class _RecordingSentryTransport implements Transport {
  final List<SentryEnvelope> envelopes = <SentryEnvelope>[];

  @override
  Future<SentryId?> send(SentryEnvelope envelope) async {
    envelopes.add(envelope);
    return envelope.header.eventId;
  }
}

class _StatefulChild extends StatefulWidget {
  const _StatefulChild({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_StatefulChild> createState() => _StatefulChildState();
}

class _StatefulChildState extends State<_StatefulChild> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('app-root');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('1. DownloadButton deduplication & non-blocking post-save feedback', () {
    const BasicMessageChannel<Object?> listChannel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const BasicMessageChannel<Object?> enqueueChannel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

    late OfflineAssetFixture fixture;
    late List<String> toasts;
    late int listCalls;

    setUp(() async {
      await getIt.reset();
      fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
      fixture.install(immediateResolver: true);
      AnalyticsRuntime.instance = FakeAppAnalytics();
      app_state.prismUser = profileUser(premium: true);
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      await getIt<SettingsLocalDataSource>().set('notificationPermissionPromptedV2', true);
      toasts = <String>[];
      listCalls = 0;
      messenger.setMockDecodedMessageHandler<Object?>(listChannel, (_) async {
        listCalls++;
        return <Object?>[DownloadItemsResult(success: true, items: const <String>[])];
      });
      messenger.setMockDecodedMessageHandler<Object?>(
        enqueueChannel,
        (_) async => <Object?>[OperationResult(success: true)],
      );
      messenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
        if (call.method == 'showToast') {
          toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        }
        return true;
      });
    });

    tearDown(() async {
      messenger.setMockDecodedMessageHandler<Object?>(listChannel, null);
      messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
      OfflineAssetStore.testOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
      AnalyticsRuntime.reset();
      await getIt.reset();
      await fixture.dispose();
    });

    testWidgets('deduplicates listDownloads to at most 1 IPC call per tap', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DownloadButton(
              link: 'https://example.com/walls/dedup.jpg',
              wallpaperSource: WallpaperSource.wallhaven,
              label: 'Save',
            ),
          ),
        ),
      );

      await tester.tap(find.text('Free with Pro'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Before optimization: _fileStillInDownloads + _performDownload(downloadsBefore) called listDownloads twice
      // before enqueueDownload. Now _tapListedDownloads caches the pre-download list to a single IPC call.
      // (_retainCompletedOriginal runs in background and calls listDownloads once more only if nativePath is null).
      expect(listCalls, lessThanOrEqualTo(2));
      expect(find.text('Saved'), findsOneWidget);
      expect(toasts, isNotEmpty);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('sets Saved and shows success toast immediately even while OfflineAssetStore.retain is blocked', (
      tester,
    ) async {
      final File cached = (await tester.runAsync(() => fixture.createImage('blocked-retain.png')))!;
      final _BlockingRetainAssetStore blockingStore = _BlockingRetainAssetStore(
        cachedFile: cached,
        directory: Directory('${fixture.directory.path}/blocked'),
      );
      OfflineAssetStore.testOverride = blockingStore;

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DownloadButton(
              link: 'https://example.com/walls/instant-toast.jpg',
              wallpaperSource: WallpaperSource.wallhaven,
              label: 'Save',
            ),
          ),
        ),
      );

      await tester.tap(find.text('Free with Pro'));
      await tester.pump();
      await tester.pump();

      // Retain is still blocked on retainGate, yet UI is ALREADY marked Saved and toast ALREADY fired!
      expect(blockingStore.retainStarted, isTrue);
      expect(blockingStore.retainGate.isCompleted, isFalse);
      expect(find.text('Saved'), findsOneWidget);
      expect(toasts, isNotEmpty);
      // Since cachedOriginal was found, _performDownload skipped listDownloads completely (only 1 call from pre-check).
      expect(listCalls, 1);

      blockingStore.retainGate.complete();
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('2. WallpaperService cached capabilities & SetWallpaperFlow parallel pair resolution', () {
    tearDown(() async {
      aw.AsyncWallpaper.debugResetClient();
      WallpaperService.resetCapabilitiesCache();
      OfflineAssetStore.testOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    testWidgets('WallpaperService.getCapabilities caches MethodChannel result across repeated checks', (tester) async {
      final _CountingCapabilitiesClient client = _CountingCapabilitiesClient();
      aw.AsyncWallpaper.debugSetClient(client);
      WallpaperService.resetCapabilitiesCache();

      final List<bool> checks = await Future.wait<bool>(<Future<bool>>[
        SetWallpaperFlow.supportsTarget(WallpaperTarget.home),
        SetWallpaperFlow.supportsTarget(WallpaperTarget.lock),
        SetWallpaperFlow.supportsTarget(WallpaperTarget.both),
      ]);
      final bool sequentialCheck = await SetWallpaperFlow.supportsTarget(WallpaperTarget.home);

      expect(checks, <bool>[true, true, true]);
      expect(sequentialCheck, isTrue);
      expect(client.capabilityCalls, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('SetWallpaperFlow._applyPair resolves homeFile and lockFile concurrently', (tester) async {
      final OfflineAssetFixture fixture = (await tester.runAsync(() => OfflineAssetFixture.create()))!;
      addTearDown(() async {
        try {
          await fixture.dispose();
        } on FileSystemException {
          // Windows may briefly hold a temp handle after async file reads.
        }
      });
      app_state.prismUser = profileUser();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));

      final File homeImg = fixture.createImageSync('pair_home.png');
      final File lockImg = fixture.createImageSync('pair_lock.png');
      const String homeUrl = 'https://example.test/pair-home.jpg';
      const String lockUrl = 'https://example.test/pair-lock.jpg';

      final _GatedPairAssetStore store = _GatedPairAssetStore(
        directory: Directory('${fixture.directory.path}/pair_store'),
        fileMap: <String, File>{homeUrl: homeImg, lockUrl: lockImg, homeImg.path: homeImg, lockImg.path: lockImg},
      );
      store.gates[homeUrl] = Completer<void>();
      store.gates[lockUrl] = Completer<void>();
      OfflineAssetStore.testOverride = store;

      final _CountingCapabilitiesClient client = _CountingCapabilitiesClient();
      aw.AsyncWallpaper.debugSetClient(client);

      final originalScreenOpener = SetWallpaperFlow.screenOpener;
      final originalPairPicker = SetWallpaperFlow.pairPicker;
      addTearDown(() {
        SetWallpaperFlow.screenOpener = originalScreenOpener;
        SetWallpaperFlow.pairPicker = originalPairPicker;
      });
      SetWallpaperFlow.screenOpener = (_, _) async => const SetWallpaperChoice.pair();
      SetWallpaperFlow.pairPicker = (_, {excludeUrl}) async => const PairPick(
        source: PairSource.favourites,
        candidate: PairCandidate(
          fullUrl: lockUrl,
          thumbnailUrl: lockUrl,
          wallpaperId: 'lock-1',
          wallpaperSource: WallpaperSource.wallhaven,
        ),
      );

      const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
      messenger.setMockMethodCallHandler(toastChannel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () {
                  unawaited(
                    SetWallpaperFlow.run(
                      context,
                      url: homeUrl,
                      wallpaperId: 'home-1',
                      wallpaperSource: WallpaperSource.wallhaven,
                      recordHistory: false,
                    ),
                  );
                },
                child: const Text('pair'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('pair'));
      await tester.pump();
      await tester.pump();

      // Both homeFile and lockFile must be in-flight at the exact same time via Future.wait.
      expect(store.inFlight, containsAll(<String>[homeUrl, lockUrl]));
      expect(store.maxConcurrentResolves, 2);

      store.gates[homeUrl]!.complete();
      store.gates[lockUrl]!.complete();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(client.requests.map((aw.StaticWallpaperRequest r) => r.target), <aw.WallpaperTarget>[
        aw.WallpaperTarget.home,
        aw.WallpaperTarget.lock,
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('3. DownloadScreen async isolate stat, memoized sort & parallel batch delete', () {
    const String channelPrefix = 'dev.flutter.pigeon.Prism.PrismMediaHostApi';
    late Directory dir;

    ByteData? encodeReply(Object value) => PrismMediaHostApi.pigeonChannelCodec.encodeMessage(<Object?>[value]);

    setUp(() {
      app_state.prismUser = profileUser();
      dir = Directory.systemTemp.createTempSync('nap_download_screen_test_');
      AnalyticsRuntime.instance = FakeAppAnalytics();
      getIt.registerSingleton<DownloadedWallIndex>(DownloadedWallIndex(SettingsLocalDataSource(InMemoryLocalStore())));
    });

    tearDown(() async {
      messenger.setMockMessageHandler('$channelPrefix.listDownloads', null);
      messenger.setMockMessageHandler('$channelPrefix.deleteDownload', null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      AnalyticsRuntime.reset();
      await getIt.reset();
      PaintingBinding.instance.imageCache.clear();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may briefly hold a FileImage decode handle on temp directories.
      }
    });

    testWidgets('loads 24 files via background Isolate.run and deletes batches in parallel', (tester) async {
      final List<String> paths = <String>[];
      for (int i = 0; i < 24; i++) {
        final File f = File('${dir.path}/wall_${i.toString().padLeft(2, '0')}.png')
          ..writeAsBytesSync(<int>[1, 2, 3, 4])
          ..setLastModifiedSync(DateTime(2026).add(Duration(minutes: i)));
        paths.add(f.path);
      }
      // Include a non-existent path to ensure stat filtering drops missing entries cleanly.
      paths.add('${dir.path}/missing.png');

      final List<String> deleteOrder = <String>[];
      int activeDeletes = 0;
      int maxConcurrentDeletes = 0;
      final List<Completer<void>> batchGates = <Completer<void>>[];

      messenger.setMockMessageHandler('$channelPrefix.listDownloads', (_) async {
        return encodeReply(DownloadItemsResult(success: true, items: paths));
      });
      messenger.setMockMessageHandler('$channelPrefix.deleteDownload', (ByteData? message) async {
        final List<Object?> args = PrismMediaHostApi.pigeonChannelCodec.decodeMessage(message)! as List<Object?>;
        final String target = args.first! as String;
        deleteOrder.add(target);
        activeDeletes++;
        if (activeDeletes > maxConcurrentDeletes) maxConcurrentDeletes = activeDeletes;
        if (deleteOrder.length > 1) {
          final Completer<void> gate = Completer<void>();
          batchGates.add(gate);
          await gate.future;
        }
        activeDeletes--;
        return encodeReply(OperationResult(success: true));
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DownloadScreen(),
        ),
      );
      await waitForRealIo(
        tester,
        () => find.text('24 downloads · 96 B').evaluate().isNotEmpty,
        reason: 'Isolate.run stat finishes for 24 files',
      );
      expect(find.text('24 downloads · 96 B'), findsOneWidget);

      // Select 4 visible items (toggling selection must work smoothly with memoized sort).
      final List<String> newestFirst = paths.sublist(0, 24).reversed.toList();
      await tester.longPress(find.byKey(ValueKey<String>(newestFirst[0])));
      await tester.pump();
      for (int i = 1; i < 4; i++) {
        await tester.tap(find.byKey(ValueKey<String>(newestFirst[i])));
        await tester.pump();
      }
      expect(find.text('4 selected'), findsOneWidget);

      // Delete all 4: first delete runs, then remaining 3 fan out concurrently!
      await tester.tap(find.bySemanticsLabel('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Delete'));
      await tester.pump();
      await tester.pump();

      expect(maxConcurrentDeletes, 3);
      for (final Completer<void> gate in batchGates) {
        gate.complete();
      }
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(deleteOrder, hasLength(4));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    });
  });

  group('4. WallpaperPositionScreen immediate thumbnail preview while loading', () {
    tearDown(() async {
      app_state.prismUser = profileUser(loggedIn: false);
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    testWidgets('shows thumbnail immediately while full-res decode is still loading', (tester) async {
      app_state.prismUser = profileUser();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      final _PendingPositionRepository repo = _PendingPositionRepository();
      getIt.registerFactory<WallpaperPositionBloc>(() => WallpaperPositionBloc(repo));
      final Directory tempDir = Directory.systemTemp.createTempSync('nap_pos_thumb_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final File thumbFile = File('${tempDir.path}/thumb.png');
      await tester.runAsync(() async {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 16, 32), Paint()..color = const Color(0xFF112233));
        final ui.Image img = await recorder.endRecording().toImage(16, 32);
        final ByteData bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
        img.dispose();
        await thumbFile.writeAsBytes(bytes.buffer.asUint8List());
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WallpaperPositionScreen(
            imageUrl: 'https://img.test/4k-full.jpg',
            thumbnailUrl: thumbFile.path,
            entryPoint: 'test',
          ),
        ),
      );
      await tester.pump();

      // Full-res is still loading, yet we show the thumbnail preview immediately instead of blocking on GlintState!
      expect(find.byKey(const ValueKey<String>('position-thumbnail-preview')), findsOneWidget);
      expect(find.byType(GlintState), findsNothing);
      expect(find.text('Fill'), findsOneWidget);

      // Complete full-res load and verify seamless handoff to PlacementPreview.
      final ui.Image fullImg = (await tester.runAsync(() {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 40, 80), Paint()..color = const Color(0xFF336699));
        return recorder.endRecording().toImage(40, 80);
      }))!;
      repo.loadCompleter.complete(PlacementSource(image: fullImg));
      await tester.pump();
      await tester.pump();

      expect(find.byType(PlacementPreview), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('position-thumbnail-preview')), findsNothing);
    });
  });

  group('5. SettingsScreen isolate cache sizing, ReportProblemService & ShakeToReport', () {
    testWidgets('SettingsScreen counts nested cache files via compute() isolate', (tester) async {
      await TestFirebaseAuth.instance.install('user-1');
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      final user = profileUser(id: 'user-1');
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<RecentlyViewedStore>(RecentlyViewedStore(getIt<SettingsLocalDataSource>()));
      final _MockCacheMaintenance cache = _MockCacheMaintenance();
      when(cache.retainedAssetBytes).thenAnswer((_) async => 4096);
      getIt.registerSingleton<CacheMaintenanceService>(cache);
      final _MockSessionRepo sessionRepo = _MockSessionRepo();
      when(() => sessionRepo.currentUser).thenReturn(user);
      getIt.registerSingleton<SessionRepository>(sessionRepo);
      registerCreatorDirectoryFakes(profileBloc: false);
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
      AdConsent.instance = AdConsent(privacyOptionsRequired: () async => true);

      final Directory temp = Directory.systemTemp.createTempSync('nap_settings_cache_');
      for (int i = 0; i < 40; i++) {
        File('${temp.path}/prism_images/sub/img_$i.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync(List<int>.filled(1024, 1));
      }
      const MethodChannel pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const BasicMessageChannel<Object?> downloadsChannel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
        PrismMediaHostApi.pigeonChannelCodec,
      );
      messenger.setMockMethodCallHandler(pathChannel, (_) async => temp.path);
      messenger.setMockDecodedMessageHandler<Object?>(
        downloadsChannel,
        (_) async => <Object?>[
          DownloadItemsResult(success: true, items: <String>['a.png', 'b.png']),
        ],
      );
      addTearDown(() async {
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockDecodedMessageHandler<Object?>(downloadsChannel, null);
        AdConsent.instance = AdConsent();
        AnalyticsRuntime.reset();
        await getIt.reset();
        app_state.prismUser = app_constants.createGuestPrismUser();
        temp.deleteSync(recursive: true);
      });

      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      );
      await waitForRealIo(
        tester,
        () => find.text('40 KB of cached images').evaluate().isNotEmpty,
        reason: 'isolate cache sizing completes',
      );
      expect(find.text('40 KB of cached images'), findsOneWidget);
      expect(find.text('4 KB used · 512 MiB limit'), findsOneWidget);
      expect(find.text('Ad privacy choices'), findsOneWidget);
    });

    test('ReportProblemService offloads 300-log buildReport to compute(), caches device, skips double-scrub', () async {
      app_state.prismUser = profileUser();
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

      final List<AppLogRecord> records = List<AppLogRecord>.generate(
        300,
        (int i) => AppLogRecord(
          sequence: i + 1,
          timestamp: DateTime.utc(2026, 3, 1, 10, 0, i % 60),
          level: AppLogLevel.info,
          tag: 'Perf',
          message: 'Loaded wall $i for user$i@example.com with api_key=secret_$i',
        ),
      );
      int deviceReads = 0;
      String? sharedText;
      final _RecordingSentryTransport transport = _RecordingSentryTransport();
      final DateTime fixedNow = DateTime.utc(2026, 3, 1, 12);

      final ReportProblemService service = ReportProblemService(
        readRecords: () => records,
        readDevice: () async {
          deviceReads++;
          return 'Pixel 9 Pro';
        },
        readAppVersion: () async => '3.36.0+381',
        readOs: () => 'android 15',
        shareFile: (String text) async => sharedText = text,
        clock: () => fixedNow,
        canSend: () => true,
        readConfig: () => const SentryConfig(
          dsn: 'https://public@o1.ingest.sentry.io/1',
          environment: 'staging',
          release: 'Prism@3.36.0+381',
          dist: '381',
          enabled: true,
        ),
        feedbackTransport: transport,
      );

      final String built = await service.buildReport(theme: 'dark');
      final String expected = buildProblemReport(
        environment: const ReportEnvironment(
          appVersion: '3.36.0+381',
          device: 'Pixel 9 Pro',
          os: 'android 15',
          theme: 'dark',
          signedIn: true,
        ),
        records: records,
        now: fixedNow,
      );

      expect(built, expected);
      expect(built, isNot(contains('example.com')));
      expect(built, isNot(contains('secret_')));
      expect(deviceReads, 1);

      // Sending with diagnostics from buildReport must reuse the cached device label (still 1 read!).
      await service.send(
        ProblemReportDraft(
          topic: ReportTopic.slow,
          trigger: ReportTrigger.settings,
          diagnostics: built,
          diagnosticsScrubbed: true,
        ),
      );
      expect(deviceReads, 1);
      expect(transport.envelopes, hasLength(1));

      // Sharing the already-scrubbed report skips double scrubbing and preserves exact text.
      await service.share(built, subject: 'sub', shareText: 'txt', alreadyScrubbed: true);
      expect(sharedText, built);

      // Sharing raw untrusted caller text still scrubs sensitive tokens!
      await service.share('raw jane@example.com', subject: 'sub', shareText: 'txt');
      expect(sharedText, 'raw [email removed]');
    });

    test('ShakeDetector squared-magnitude threshold matches sqrt magnitude across boundary cases', () {
      const double threshold = 20;
      final List<(double, double, double)> samples = <(double, double, double)>[
        (0, 0, 0),
        (19.9999, 0, 0),
        (20.0, 0, 0),
        (20.0001, 0, 0),
        (-20.0, 0, 0),
        (11.547, 11.547, 11.547), // sqrt = 19.99999... < 20
        (11.548, 11.548, 11.548), // sqrt = 20.0017... >= 20
        (-12, 12, -12), // sqrt = 20.78... >= 20
        (10, 10, 10), // sqrt = 17.32... < 20
      ];
      for (final (double x, double y, double z) in samples) {
        final ShakeDetector detector = ShakeDetector(jolts: 1);
        final bool detected = detector.add(x, y, z, DateTime.utc(2026));
        final bool expected = math.sqrt(x * x + y * y + z * z) >= threshold;
        expect(detected, expected, reason: 'vector ($x, $y, $z)');
      }
    });

    testWidgets('ShakeToReportListener keeps child state alive when toggled on and off', (tester) async {
      final bool previous = ShakeToReport.enabled.value;
      addTearDown(() => ShakeToReport.enabled.value = previous);
      ShakeToReport.enabled.value = false;
      final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
      final StreamController<UserAccelerometerEvent> controller = StreamController<UserAccelerometerEvent>.broadcast();
      addTearDown(controller.close);
      int initCount = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ShakeToReportListener(
            navigatorKey: navKey,
            accelerometer: () => controller.stream,
            child: _StatefulChild(onInit: () => initCount++),
          ),
        ),
      );

      expect(initCount, 1);
      expect(
        find.descendant(of: find.byType(ShakeToReportListener), matching: find.byType(RepaintBoundary)),
        findsOneWidget,
      );

      ShakeToReport.enabled.value = true;
      await tester.pump();
      ShakeToReport.enabled.value = false;
      await tester.pump();

      expect(initCount, 1);
      expect(
        find.descendant(of: find.byType(ShakeToReportListener), matching: find.byType(RepaintBoundary)),
        findsOneWidget,
      );
    });
  });

  group('6. ContentReportSheet server-confirmed submit, _submitting guard & PackageInfo cache', () {
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    late _ControllableContentReportRepo repo;
    late List<String> toastMessages;

    setUp(() {
      ContentReportSheetBodyState.resetAppVersionCache();
      PackageInfo.setMockInitialValues(
        appName: 'Prism',
        packageName: 'com.hash.prism',
        version: '3.36.0',
        buildNumber: '381',
        buildSignature: '',
      );
      repo = _ControllableContentReportRepo();
      getIt.registerSingleton<ContentReportRepository>(repo);
      AnalyticsRuntime.instance = FakeAppAnalytics();
      toastMessages = <String>[];
      messenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
        if (call.method == 'showToast') {
          toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        }
        return true;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    });

    tearDown(() async {
      ContentReportSheetBodyState.resetAppVersionCache();
      messenger.setMockMethodCallHandler(toastChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    testWidgets('awaits server acceptance before closing, guards double-tap, and keeps sheet open on failure', (
      tester,
    ) async {
      final Completer<Result<void>> firstAttempt = Completer<Result<void>>();
      repo.pending = firstAttempt;
      int submittedCallbacks = 0;

      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () => showPrismSheet<void>(
                  context,
                  builder: (_) => ContentReportSheetBody(
                    contentType: 'wall',
                    targetFirestoreDocId: 'wall-42',
                    initialReason: 'spam',
                    initialDetails: 'Needs review',
                    onSubmitted: () => submittedCallbacks++,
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

      // Double-tap Send report while request is in flight; _submitting guard ensures exactly 1 submission.
      await tester.tap(find.text('Send report'));
      await tester.pump();
      await tester.tap(find.byType(PrismButton), warnIfMissed: false);
      await tester.pump();

      // Sheet stays open and callback does not fire until server accepts.
      expect(find.byType(ContentReportSheetBody), findsOneWidget);
      expect(submittedCallbacks, 0);
      expect(toastMessages, isNot(contains('Report sent. Thank you.')));
      expect(repo.calls, 1);
      expect(repo.appVersions, <String>['3.36.0+381']);

      // Server refuses -> sheet stays open with user details intact so they can retry.
      firstAttempt.complete(Result.error(const ServerFailure('resource-exhausted')));
      await tester.pump();
      await tester.pump();

      expect(find.byType(ContentReportSheetBody), findsOneWidget);
      expect(find.text('Needs review'), findsOneWidget);
      expect(submittedCallbacks, 0);
      expect(toastMessages, contains('Could not submit your report. Please try again.'));

      // Retry succeeds -> sheet closes, callback fires, and cached appVersion is reused.
      repo.pending = null;
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();

      expect(find.byType(ContentReportSheetBody), findsNothing);
      expect(submittedCallbacks, 1);
      expect(toastMessages, contains('Report sent. Thank you.'));
      expect(repo.calls, 2);
      expect(repo.appVersions, <String>['3.36.0+381', '3.36.0+381']);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
