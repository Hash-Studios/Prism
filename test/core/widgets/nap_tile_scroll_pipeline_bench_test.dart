import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/widgets/animated/press_scale.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_hold_region.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

/// Simulates the legacy per-tile async mount lookup path:
/// `File(source).exists()` + `OfflineAssetStore.lookup(source)` + `fullCache.getFileFromCache(full)`.
Future<File?> _legacyAsyncTileLookup(
  String primaryUrl,
  String fullUrl,
  OfflineAssetStore store,
  BaseCacheManager fullCache,
) async {
  try {
    final File localFile = File(primaryUrl);
    if (await localFile.exists()) return localFile;
    final File? retained = await store.lookup(primaryUrl);
    if (retained != null) return retained;
  } catch (_) {}
  return (await fullCache.getFileFromCache(fullUrl))?.file;
}

void main() {
  const int tileCount = 60;
  late Directory tempDir;
  late _MockCacheManager thumbCache;
  late _MockCacheManager fullDelegate;
  late FakeAppAnalytics fakeAnalytics;
  late StreamController<FileResponse> pendingThumbStream;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('nap-tile-scroll-bench-');
    thumbCache = _MockCacheManager();
    fullDelegate = _MockCacheManager();
    fakeAnalytics = FakeAppAnalytics();
    pendingThumbStream = StreamController<FileResponse>.broadcast();
    AnalyticsRuntime.instance = fakeAnalytics;
    PrismImageCache.testOverride = thumbCache;
    when(() => thumbCache.getFileStream(any(), withProgress: true)).thenAnswer((_) => pendingThumbStream.stream);
    when(() => fullDelegate.getFileFromCache(any())).thenAnswer((_) async => null);
  });

  tearDown(() async {
    await pendingThumbStream.close();
    AnalyticsRuntime.reset();
    PrismImageCache.testOverride = null;
    PrismFullImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('benchmark: sync O(1) tile lookup vs legacy async I/O path across 60 tiles', () async {
    final OfflineAssetStore store = OfflineAssetStore(directory: tempDir, cacheManager: fullDelegate);
    // Warm index once (one-time startup cost, amortized across thousands of tiles).
    await store.localPaths();
    final IndexedFullImageCacheManager indexedFull = IndexedFullImageCacheManager(() => fullDelegate);
    PrismFullImageCache.testOverride = indexedFull;

    final List<String> thumbs = List<String>.generate(tileCount, (int i) => 'https://cdn.example.test/thumb-$i.jpg');
    final List<String> fulls = List<String>.generate(tileCount, (int i) => 'https://cdn.example.test/full-$i.jpg');

    const int rounds = 10;

    // Warmup JIT.
    for (int i = 0; i < 5; i++) {
      await _legacyAsyncTileLookup(fulls[i], fulls[i], store, fullDelegate);
      store.lookupSync(fulls[i]);
      PrismFullImageCache.getCachedFileSync(fulls[i]);
    }

    final Stopwatch beforeWatch = Stopwatch()..start();
    for (int r = 0; r < rounds; r++) {
      for (int i = 0; i < tileCount; i++) {
        final File? found = await _legacyAsyncTileLookup(fulls[i], fulls[i], store, fullDelegate);
        expect(found, isNull);
      }
    }
    beforeWatch.stop();

    // Run 100x more rounds for the sync path so Stopwatch has high precision, then normalize per-tile.
    const int syncRounds = rounds * 100;
    int syncMisses = 0;
    final Stopwatch afterWatch = Stopwatch()..start();
    for (int r = 0; r < syncRounds; r++) {
      for (int i = 0; i < tileCount; i++) {
        final File? retained = store.lookupSync(fulls[i]);
        final File? cachedFull = PrismFullImageCache.getCachedFileSync(fulls[i]);
        if (retained == null && cachedFull == null && !store.mayHaveEntry(fulls[i])) {
          syncMisses++;
        }
      }
    }
    afterWatch.stop();

    expect(syncMisses, syncRounds * tileCount);
    expect(thumbs.length, tileCount);

    final double beforeUsPerTile = beforeWatch.elapsedMicroseconds / (rounds * tileCount);
    final double afterUsPerTile = afterWatch.elapsedMicroseconds / (syncRounds * tileCount);
    final double speedup = beforeUsPerTile / (afterUsPerTile > 0 ? afterUsPerTile : 0.001);

    // ignore: avoid_print
    print(
      'NAP-03 BENCH [lookup 60 tiles]: '
      'before=${beforeUsPerTile.toStringAsFixed(2)} us/tile (${(beforeUsPerTile * tileCount / 1000).toStringAsFixed(2)} ms/60 tiles), '
      'after=${afterUsPerTile.toStringAsFixed(4)} us/tile (${(afterUsPerTile * tileCount / 1000).toStringAsFixed(4)} ms/60 tiles), '
      'speedup=${speedup.toStringAsFixed(1)}x',
    );
  });

  testWidgets(
    'benchmark: 60-tile grid mount has 0 FutureBuilders, 0 LayoutBuilders, 0 dwell tickers, 0 idle controllers',
    (WidgetTester tester) async {
      // Tall viewport so all 60 tiles are mounted and >= 50% visible simultaneously.
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      int fullDelegateCreations = 0;
      final IndexedFullImageCacheManager indexedFull = IndexedFullImageCacheManager(() {
        fullDelegateCreations++;
        return fullDelegate;
      });
      PrismFullImageCache.testOverride = indexedFull;

      final OfflineAssetStore store = OfflineAssetStore(directory: tempDir, cacheManager: fullDelegate);
      await tester.runAsync(() => store.localPaths());
      OfflineAssetStore.testOverride = store;

      final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'bench-60');

      final Stopwatch mountWatch = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 6, childAspectRatio: 0.75),
              itemCount: tileCount,
              itemBuilder: (BuildContext context, int index) {
                final String thumb = 'https://cdn.example.test/grid-thumb-$index.jpg';
                final String full = 'https://cdn.example.test/grid-full-$index.jpg';
                return WallpaperImpression(
                  itemId: 'wall-$index',
                  provider: 'prism',
                  surface: AnalyticsSurfaceValue.homeWallpaperGrid,
                  source: 'bench',
                  index: index,
                  session: session,
                  child: PressScale(
                    child: WallpaperHoldRegion(
                      identity: 'wall-$index',
                      favouriteLabel: 'Favourite',
                      shareLabel: 'Share',
                      onAction: (_) {},
                      preview: const ColoredBox(color: Colors.black),
                      child: PrismImageTile(
                        url: thumb,
                        fallbackUrl: full,
                        cachedFullUrl: full,
                        memCacheHeight: 360,
                        placeholderColor: Colors.blueGrey,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      mountWatch.stop();

      // 1. Tile mount pipeline: zero FutureBuilder, zero LayoutBuilder, zero SQLite delegate creation.
      final int futureBuilders = find.byType(FutureBuilder<File?>).evaluate().length;
      final int tileLayoutBuilders = find
          .descendant(of: find.byType(PrismImageTile), matching: find.byType(LayoutBuilder))
          .evaluate()
          .length;
      final int cachedNetworkImages = find.byType(CachedNetworkImage).evaluate().length;

      expect(futureBuilders, 0);
      expect(tileLayoutBuilders, 0);
      expect(cachedNetworkImages, tileCount);
      expect(fullDelegateCreations, 0);

      // 2. Idle AnimationControllers & extra wrappers on 60 tiles: 120 -> 0.
      final int pressAnimatedBuilders = find
          .descendant(of: find.byType(PressScale), matching: find.byType(AnimatedBuilder))
          .evaluate()
          .length;
      final int pressTransforms = find
          .descendant(of: find.byType(PressScale), matching: find.byType(Transform))
          .evaluate()
          .length;
      final int holdRings = find.byKey(const ValueKey<String>('wallpaper-hold-ring')).evaluate().length;
      final int holdOpacities = find
          .descendant(of: find.byType(WallpaperHoldRegion), matching: find.byType(Opacity))
          .evaluate()
          .length;

      expect(pressAnimatedBuilders, 0);
      expect(pressTransforms, 0);
      expect(holdRings, 0);
      expect(holdOpacities, 0);

      // 3. Active vsync tickers during 1000ms dwell on 60 visible tiles: 60 -> 0!
      // Flush any single initial GridView mount post-frame (elapsed = 0ms).
      await tester.pump();
      final int tickersAt0ms = tester.binding.transientCallbackCount;
      expect(tickersAt0ms, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pump(const Duration(milliseconds: 250));
      final int tickersAt250ms = tester.binding.transientCallbackCount;
      expect(tickersAt250ms, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(fakeAnalytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);

      await tester.pump(const Duration(milliseconds: 749));
      expect(tester.binding.transientCallbackCount, 0);
      expect(fakeAnalytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);

      await tester.pump(const Duration(milliseconds: 1));
      final int recordedImpressions = fakeAnalytics.events.whereType<WallpaperImpressionEvent>().length;
      // All 60 tiles finish their dwell together; the session sends events only up to its per-surface cap.
      expect(recordedImpressions, WallpaperImpressionSession.defaultMaxTrackedPerSurface);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // ignore: avoid_print
      print(
        'NAP-03 BENCH [60-tile grid]: '
        'mount=${mountWatch.elapsedMilliseconds}ms, '
        'futureBuilders=$futureBuilders (was 60), '
        'layoutBuilders=$tileLayoutBuilders (was 60), '
        'fullCacheSQLiteQueries=$fullDelegateCreations (was 60), '
        'activeDwellTickers=$tickersAt250ms (was 60), '
        'idlePressControllers=$pressAnimatedBuilders (was 60), '
        'idleHoldRingControllers=$holdRings (was 60), '
        'impressionsAt1000ms=$recordedImpressions (capped)',
      );
    },
  );
}
