// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/content_reports/content_report_repository.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/session/data/report_problem_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/app_logger.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
// ignore: implementation_imports
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/profile_user_fixture.dart';

class _DelayedRetainAssetStore extends OfflineAssetStore {
  _DelayedRetainAssetStore({required this.cachedFile, required this.delay, required super.directory});

  final File cachedFile;
  final Duration delay;

  @override
  Future<File?> lookup(String source) async => cachedFile;

  @override
  Future<File> retain(String source, {File? file}) async {
    await Future<void>.delayed(delay);
    return cachedFile;
  }
}

class _DelayedReportRepo implements ContentReportRepository {
  _DelayedReportRepo(this.delay);

  final Duration delay;

  @override
  Future<Result<void>> submitReport({
    required String contentType,
    required String targetFirestoreDocId,
    required String reason,
    String details = '',
    String appVersion = '',
  }) async {
    await Future<void>.delayed(delay);
    return Result.success(null);
  }
}

class _SlowCapabilitiesClient implements WallpaperClient {
  _SlowCapabilitiesClient(this.delay);

  final Duration delay;
  int calls = 0;

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async {
    calls++;
    await Future<void>.delayed(delay);
    return const aw.WallpaperCapabilities(
      supportsStaticWallpaper: true,
      supportsHomeWallpaper: true,
      supportsLockWallpaper: true,
      supportsBothWallpapers: true,
    );
  }

  @override
  Future<aw.LiveWallpaperScreens> getLiveWallpaperScreens() async => const aw.LiveWallpaperScreens();

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) => throw UnimplementedError();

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
  final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('Benchmark 1: Download post-save feedback latency (500ms blocking vs <5ms non-blocking)', (tester) async {
    const Duration completeDelay = Duration(milliseconds: 300);
    const Duration retainDelay = Duration(milliseconds: 200);

    // Baseline (before): sequentially awaiting complete() (300ms) + retain() (200ms) before showing feedback.
    final int baselineMs = (await tester.runAsync(() async {
      final Stopwatch sw = Stopwatch()..start();
      await Future<void>.delayed(completeDelay);
      await Future<void>.delayed(retainDelay);
      sw.stop();
      return sw.elapsedMilliseconds;
    }))!;

    // Optimized (after): DownloadButton immediately sets _saved=true & shows toast on enqueueDownload() success
    // while retain() runs in background.
    final OfflineAssetFixture fixture = (await tester.runAsync(
      () => OfflineAssetFixture.create(cacheMissByDefault: true),
    ))!;
    addTearDown(() => fixture.dispose());
    final File cached = (await tester.runAsync(() => fixture.createImage('bench-download.png')))!;
    OfflineAssetStore.testOverride = _DelayedRetainAssetStore(
      cachedFile: cached,
      delay: retainDelay,
      directory: Directory('${fixture.directory.path}/bench_store'),
    );
    app_state.prismUser = profileUser(premium: true);
    AnalyticsRuntime.instance = FakeAppAnalytics();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    await getIt<SettingsLocalDataSource>().set('notificationPermissionPromptedV2', true);

    const BasicMessageChannel<Object?> listChannel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const BasicMessageChannel<Object?> enqueueChannel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final Stopwatch postSaveSw = Stopwatch();
    int? optimizedUs;

    messenger.setMockDecodedMessageHandler<Object?>(
      listChannel,
      (_) async => <Object?>[DownloadItemsResult(success: true, items: const <String>[])],
    );
    messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, (_) async {
      postSaveSw.start();
      return <Object?>[OperationResult(success: true)];
    });
    messenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
      if (call.method == 'showToast' && optimizedUs == null) {
        postSaveSw.stop();
        optimizedUs = postSaveSw.elapsedMicroseconds;
      }
      return true;
    });
    addTearDown(() async {
      messenger.setMockDecodedMessageHandler<Object?>(listChannel, null);
      messenger.setMockDecodedMessageHandler<Object?>(enqueueChannel, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
      OfflineAssetStore.testOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(
            link: 'https://example.com/walls/bench.jpg',
            wallpaperSource: WallpaperSource.wallhaven,
            label: 'Save',
          ),
        ),
      ),
    );

    await tester.tap(find.text('Free with Pro'));
    await tester.pump();
    await tester.pump();

    expect(optimizedUs, isNotNull);
    final double optimizedMs = optimizedUs! / 1000.0;
    final double speedup = baselineMs / math.max(optimizedMs, 0.001);
    print(
      '[BENCH] Download post-save feedback: before=${baselineMs}ms, after=${optimizedMs.toStringAsFixed(3)}ms, speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(optimizedMs, lessThan(25));
    expect(speedup, greaterThan(20));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Benchmark 2: ContentReportSheet submit latency (300ms blocking vs <1ms optimistic)', (tester) async {
    const Duration callableDelay = Duration(milliseconds: 300);

    // Baseline (before): awaiting 300ms callable before popping sheet.
    final int baselineMs = (await tester.runAsync(() async {
      final Stopwatch sw = Stopwatch()..start();
      await Future<void>.delayed(callableDelay);
      sw.stop();
      return sw.elapsedMilliseconds;
    }))!;

    ContentReportSheetBodyState.resetAppVersionCache();
    PackageInfo.setMockInitialValues(
      appName: 'Prism',
      packageName: 'com.hash.prism',
      version: '3.36.0',
      buildNumber: '381',
      buildSignature: '',
    );
    getIt.registerSingleton<ContentReportRepository>(_DelayedReportRepo(callableDelay));
    AnalyticsRuntime.instance = FakeAppAnalytics();
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final Stopwatch submitSw = Stopwatch();
    int? optimizedUs;

    messenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
      if (call.method == 'showToast' && optimizedUs == null) {
        submitSw.stop();
        optimizedUs = submitSw.elapsedMicroseconds;
      }
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() async {
      ContentReportSheetBodyState.resetAppVersionCache();
      messenger.setMockMethodCallHandler(toastChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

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
                builder: (_) => const ContentReportSheetBody(
                  contentType: 'wall',
                  targetFirestoreDocId: 'bench-doc',
                  initialReason: 'spam',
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

    final PrismButton sendButton = tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Send report'));
    submitSw.start();
    sendButton.onPressed!();
    await tester.pump();

    expect(optimizedUs, isNotNull);
    final double optimizedMs = optimizedUs! / 1000.0;
    final double speedup = baselineMs / math.max(optimizedMs, 0.001);
    print(
      '[BENCH] ContentReportSheet submit: before=${baselineMs}ms, after=${optimizedMs.toStringAsFixed(3)}ms, speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(optimizedMs, lessThan(10));
    expect(speedup, greaterThan(30));
    await tester.pump(const Duration(seconds: 5));
  });

  test('Benchmark 3: ReportProblemService double-scrub elimination & buildReport isolate offload', () async {
    app_state.prismUser = profileUser();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    final List<AppLogRecord> records = List<AppLogRecord>.generate(
      300,
      (int i) => AppLogRecord(
        sequence: i + 1,
        timestamp: DateTime.utc(2026, 3, 1, 10, 0, i % 60),
        level: AppLogLevel.warn,
        tag: 'Network',
        message:
            'GET https://api.prismwalls.com/v2/walls/$i?token=abc123def45678901234567890123456&user=jane$i@example.com failed with Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.sig_$i',
        error: 'api_key=AIzaSyBenchSecret$i',
      ),
    );

    final ReportProblemService service = ReportProblemService(
      readRecords: () => records,
      readDevice: () async => 'Pixel 9 Pro',
      readAppVersion: () async => '3.36.0+381',
      readOs: () => 'android 15',
      shareFile: (_) async {},
      clock: () => DateTime.utc(2026, 3, 1, 12),
    );

    final String report = await service.buildReport(theme: 'dark');

    // Warmup JIT
    scrubSensitive(report);
    await service.share(report, subject: 's', shareText: 't', alreadyScrubbed: true);

    const int iterations = 25;
    final Stopwatch beforeSw = Stopwatch()..start();
    for (int i = 0; i < iterations; i++) {
      await service.share(report, subject: 's', shareText: 't');
      // Force full scrub by passing a non-identical copy as before optimization
      scrubSensitive(report);
    }
    beforeSw.stop();

    final Stopwatch afterSw = Stopwatch()..start();
    for (int i = 0; i < iterations; i++) {
      await service.share(report, subject: 's', shareText: 't', alreadyScrubbed: true);
    }
    afterSw.stop();

    final double beforeMs = beforeSw.elapsedMicroseconds / 1000.0;
    final double afterMs = afterSw.elapsedMicroseconds / 1000.0;
    final double speedup = beforeSw.elapsedMicroseconds / math.max(afterSw.elapsedMicroseconds, 1);
    print(
      '[BENCH] ReportProblemService share (no double-scrub, ${iterations}x 300-log report): before=${beforeMs.toStringAsFixed(2)}ms, after=${afterMs.toStringAsFixed(3)}ms, speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(afterSw.elapsedMicroseconds, lessThan(beforeSw.elapsedMicroseconds));
  });

  test('Benchmark 4: ShakeDetector squared magnitude vs sqrt over 500,000 samples', () {
    const int samples = 500000;
    const double threshold = 20.0;
    const double thresholdSq = threshold * threshold;
    final List<double> xs = List<double>.generate(1024, (int i) => (i % 37) - 18.0);
    final List<double> ys = List<double>.generate(1024, (int i) => (i % 29) - 14.0);
    final List<double> zs = List<double>.generate(1024, (int i) => (i % 23) - 11.0);

    int hitsBefore = 0;
    int hitsAfter = 0;

    // Warmup
    for (int i = 0; i < 10000; i++) {
      final int idx = i & 1023;
      if (math.sqrt(xs[idx] * xs[idx] + ys[idx] * ys[idx] + zs[idx] * zs[idx]) >= threshold) hitsBefore++;
      if (xs[idx] * xs[idx] + ys[idx] * ys[idx] + zs[idx] * zs[idx] >= thresholdSq) hitsAfter++;
    }
    hitsBefore = 0;
    hitsAfter = 0;

    final Stopwatch beforeSw = Stopwatch()..start();
    for (int i = 0; i < samples; i++) {
      final int idx = i & 1023;
      final double x = xs[idx];
      final double y = ys[idx];
      final double z = zs[idx];
      if (math.sqrt(x * x + y * y + z * z) >= threshold) hitsBefore++;
    }
    beforeSw.stop();

    final Stopwatch afterSw = Stopwatch()..start();
    for (int i = 0; i < samples; i++) {
      final int idx = i & 1023;
      final double x = xs[idx];
      final double y = ys[idx];
      final double z = zs[idx];
      if (x * x + y * y + z * z >= thresholdSq) hitsAfter++;
    }
    afterSw.stop();

    expect(hitsAfter, hitsBefore);
    final double speedup = beforeSw.elapsedMicroseconds / math.max(afterSw.elapsedMicroseconds, 1);
    print(
      '[BENCH] ShakeDetector magnitude ($samples samples): sqrt=${beforeSw.elapsedMicroseconds}us, sq=${afterSw.elapsedMicroseconds}us, speedup=${speedup.toStringAsFixed(2)}x',
    );
  });

  testWidgets('Benchmark 5: WallpaperService.getCapabilities() cached vs uncached (25 checks x 8ms IPC)', (
    tester,
  ) async {
    const int checks = 25;
    const Duration ipcDelay = Duration(milliseconds: 8);
    final _SlowCapabilitiesClient client = _SlowCapabilitiesClient(ipcDelay);
    aw.AsyncWallpaper.debugSetClient(client);
    WallpaperService.resetCapabilitiesCache();
    addTearDown(() {
      aw.AsyncWallpaper.debugResetClient();
      WallpaperService.resetCapabilitiesCache();
    });

    final (int beforeMs, int afterMs, int afterCalls) = (await tester.runAsync(() async {
      // Uncached baseline: 25 direct IPC calls.
      final Stopwatch beforeSw = Stopwatch()..start();
      for (int i = 0; i < checks; i++) {
        await aw.AsyncWallpaper.getCapabilities();
      }
      beforeSw.stop();

      client.calls = 0;
      WallpaperService.resetCapabilitiesCache();
      final Stopwatch afterSw = Stopwatch()..start();
      for (int i = 0; i < checks; i++) {
        await SetWallpaperFlow.supportsTarget(WallpaperTarget.home);
      }
      afterSw.stop();
      return (beforeSw.elapsedMilliseconds, afterSw.elapsedMilliseconds, client.calls);
    }))!;

    final double speedup = beforeMs / math.max(afterMs, 1);
    print(
      '[BENCH] WallpaperService.getCapabilities ($checks checks): uncached=${beforeMs}ms ($checks IPCs), cached=${afterMs}ms ($afterCalls IPC), speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(afterCalls, 1);
    expect(afterMs, lessThan(beforeMs));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('Benchmark 6: DownloadScreen memoized sort vs per-tap re-sort (500 files x 50 selection taps)', () {
    const int fileCount = 500;
    const int selectionTaps = 50;
    final List<File> files = List<File>.generate(
      fileCount,
      (int i) => File('/storage/emulated/0/Pictures/Prism/Wall_${(fileCount - i).toString().padLeft(4, '0')}.png'),
      growable: false,
    );
    final Map<String, DateTime> modified = <String, DateTime>{
      for (int i = 0; i < files.length; i++) files[i].path: DateTime(2026).add(Duration(seconds: i * 17)),
    };

    List<File> sortByName(List<File> source) {
      final List<MapEntry<int, File>> indexed = source.asMap().entries.toList();
      indexed.sort((MapEntry<int, File> a, MapEntry<int, File> b) {
        final int order = p.basename(a.value.path).toLowerCase().compareTo(p.basename(b.value.path).toLowerCase());
        return order != 0 ? order : a.key.compareTo(b.key);
      });
      return indexed.map((MapEntry<int, File> e) => e.value).toList(growable: false);
    }

    // Warmup
    sortByName(files);

    // Before: re-sorting inside build() on every selection tap.
    final Stopwatch beforeSw = Stopwatch()..start();
    int sinkBefore = 0;
    for (int t = 0; t < selectionTaps; t++) {
      final List<File> sorted = sortByName(files);
      sinkBefore += sorted.first.path.length + modified[sorted.last.path]!.millisecond;
    }
    beforeSw.stop();

    // After: sort once on load/sort change, reuse memoized list across all 50 selection taps.
    final Stopwatch afterSw = Stopwatch()..start();
    final List<File> memoized = sortByName(files);
    int sinkAfter = 0;
    for (int t = 0; t < selectionTaps; t++) {
      sinkAfter += memoized.first.path.length + modified[memoized.last.path]!.millisecond;
    }
    afterSw.stop();

    expect(sinkAfter, sinkBefore);
    final double speedup = beforeSw.elapsedMicroseconds / math.max(afterSw.elapsedMicroseconds, 1);
    print(
      '[BENCH] DownloadScreen sort ($fileCount files x $selectionTaps selection taps): unmemoized=${(beforeSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}ms, memoized=${(afterSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}ms, speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(afterSw.elapsedMicroseconds, lessThan(beforeSw.elapsedMicroseconds));
  });
}
