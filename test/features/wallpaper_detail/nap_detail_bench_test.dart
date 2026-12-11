import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/palette_repository_impl.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/palette_entity.dart';
import 'package:Prism/features/wallpaper_detail/domain/repositories/palette_repository.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_views_usecase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

class _MockPrismRepository extends Mock implements PrismWallpaperRepository {}

class _MockWallhavenRepository extends Mock implements WallhavenWallpaperRepository {}

class _MockPexelsRepository extends Mock implements PexelsWallpaperRepository {}

class _MockRecordViews extends Mock implements RecordPrismWallpaperViewsUsecase {}

class _MockPaletteRepository extends Mock implements PaletteRepository {}

class _MockSetCount extends Mock implements GetWallpaperCountsUseCase {}

PrismWallpaper _benchPrismWallpaper(String id) {
  final String thumb = 'https://example.com/$id-thumb.jpg';
  return PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/$id-full.jpg',
      thumbnailUrl: thumb,
      category: 'Abstract',
      createdAt: DateTime.utc(2026, 6),
    ),
    firestoreDocumentId: 'doc-$id',
    title: 'Bench Wall $id',
    collections: const <String>['featured'],
  );
}

// Baseline (BEFORE) readability analysis: exact same algorithm as readability.dart,
// using math.pow((channel + 0.055) / 1.055, 2.4) per channel instead of the 256-entry LUT.
Map<ReadabilityZone, ReadabilityResult> _baselineAnalyzeReadability(
  ReadabilityFrame frame, {
  required TargetPlatform platform,
}) {
  double lin(int ch) {
    final double channel = ch / 255.0;
    return channel <= 0.04045 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final int width = frame.width;
  final int height = frame.height;
  final Uint8List rgba = frame.rgba;
  final int pixelCount = width * height;
  final Float32List luma = Float32List(pixelCount);
  final Float32List linear = Float32List(pixelCount);
  for (int i = 0, offset = 0; i < pixelCount; i++, offset += 4) {
    final int r = rgba[offset];
    final int g = rgba[offset + 1];
    final int b = rgba[offset + 2];
    luma[i] = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
    linear[i] = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  }
  const double textLuminance = 1.0;
  final Map<ReadabilityZone, ReadabilityResult> results = <ReadabilityZone, ReadabilityResult>{};
  for (final ReadabilityZone zone in ReadabilityZone.values) {
    int pixels = 0;
    int lowContrast = 0;
    int edges = 0;
    for (final Rect rect in readabilityZoneRects(zone, platform)) {
      final int left = (rect.left * width).floor().clamp(0, width - 2);
      final int right = (rect.right * width).ceil().clamp(left + 1, width - 1);
      final int top = (rect.top * height).floor().clamp(0, height - 2);
      final int bottom = (rect.bottom * height).ceil().clamp(top + 1, height - 1);
      for (int y = top; y < bottom; y++) {
        for (int x = left; x < right; x++) {
          final int i = y * width + x;
          pixels++;
          final double lum = linear[i];
          final double lighter = math.max(lum, textLuminance);
          final double darker = math.min(lum, textLuminance);
          if ((lighter + 0.05) / (darker + 0.05) < minContrast) lowContrast++;
          final double step = (luma[i + 1] - luma[i]).abs() + (luma[i + width] - luma[i]).abs();
          if (step > edgeStep) edges++;
        }
      }
    }
    final double lowShare = pixels == 0 ? 0 : lowContrast / pixels;
    final double edgeShare = pixels == 0 ? 0 : edges / pixels;
    results[zone] = ReadabilityResult(
      zone: zone,
      lowContrastShare: lowShare,
      edgeShare: edgeShare,
      fix: lowShare > maxLowContrastShare
          ? ReadabilityFixKind.dim
          : edgeShare > maxEdgeShare
          ? ReadabilityFixKind.blur
          : null,
    );
  }
  return results;
}

// Baseline (BEFORE) nearestPaletteColor calling int.parse + 72x math.pow per call.
PrismPaletteColor _baselineNearestPaletteColor(Color color) {
  ({double l, double a, double b}) toLab(int r8, int g8, int b8) {
    double lin(int ch) {
      final double v = ch / 255.0;
      return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    final double r = lin(r8);
    final double g = lin(g8);
    final double b = lin(b8);
    final double x = (r * 0.4124564 + g * 0.3575761 + b * 0.1804375) / 0.95047;
    final double y = r * 0.2126729 + g * 0.7151522 + b * 0.0721750;
    final double z = (r * 0.0193339 + g * 0.1191920 + b * 0.9503041) / 1.08883;
    double f(double t) => t > 0.008856 ? math.pow(t, 1.0 / 3.0).toDouble() : (7.787 * t) + (16.0 / 116.0);
    final double fx = f(x);
    final double fy = f(y);
    final double fz = f(z);
    return (l: 116.0 * fy - 16.0, a: 500.0 * (fx - fy), b: 200.0 * (fy - fz));
  }

  final ({double l, double a, double b}) target = toLab(
    (color.r * 255).round(),
    (color.g * 255).round(),
    (color.b * 255).round(),
  );
  PrismPaletteColor best = prismPalette.first;
  double bestDist = double.infinity;
  for (final PrismPaletteColor entry in prismPalette) {
    final String clean = entry.hex.startsWith('#') ? entry.hex.substring(1) : entry.hex;
    final int r = int.parse(clean.substring(0, 2), radix: 16);
    final int g = int.parse(clean.substring(2, 4), radix: 16);
    final int b = int.parse(clean.substring(4, 6), radix: 16);
    final ({double l, double a, double b}) lab = toLab(r, g, b);
    final double dl = target.l - lab.l;
    final double da = target.a - lab.a;
    final double db = target.b - lab.b;
    final double d = math.sqrt(dl * dl + da * da + db * db);
    if (d < bestDist) {
      bestDist = d;
      best = entry;
    }
  }
  return best;
}

// Baseline (BEFORE) DownloadedWallIndex lookup decoding the entire JSON map on every call.
bool _baselineDownloadedHas(SettingsLocalDataSource settings, String owner, String link) {
  final String raw = settings.get<String>('downloaded_walls_v1', defaultValue: '{}');
  final Object? decoded = json.decode(raw);
  if (decoded is! Map) return false;
  int matches = 0;
  for (final Object? value in decoded.values) {
    if (value is Map && value['owner'] == owner && value['link'] == link && value['acquired'] == true) {
      matches++;
    }
  }
  return matches == 1;
}

Future<File> _writeRealGradientPng(Directory dir) async {
  const int side = 64;
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  final Paint paint = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      const Offset(64, 64),
      const <Color>[Color(0xFF1A237E), Color(0xFFE91E63), Color(0xFFFFC107)],
      const <double>[0.0, 0.5, 1.0],
    );
  canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), paint);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(side, side);
  final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final File file = File('${dir.path}/bench_thumb.png');
  await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NAP-05 Reproducible Performance Benchmarks', () {
    test('Benchmark 1: WallpaperDetailBloc LoadFromEntity TTI with 300ms canonical RTT', () async {
      final Directory catalogDir = await Directory.systemTemp.createTemp('nap-bench-catalog-');
      addTearDown(() {
        if (catalogDir.existsSync()) {
          try {
            catalogDir.deleteSync(recursive: true);
          } on FileSystemException {
            // Ignore transient Windows file lock.
          }
        }
      });

      final _MockPrismRepository prismRepo = _MockPrismRepository();
      final _MockPaletteRepository paletteRepo = _MockPaletteRepository();
      final _MockRecordViews recordViews = _MockRecordViews();
      final _MockSetCount setCount = _MockSetCount();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      addTearDown(AnalyticsRuntime.reset);

      final PrismWallpaper warmupWall = _benchPrismWallpaper('warmup');
      final PrismWallpaper wallpaper = _benchPrismWallpaper('bench-1');
      final FeedItemEntity entity = FeedItemEntity.prism(id: 'bench-1', wallpaper: wallpaper);
      const Duration simulatedRtt = Duration(milliseconds: 300);

      bool canonicalCompleted = false;
      when(
        () => prismRepo.fetchCanonicalByDocumentId(any()),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(null));
      when(
        () => prismRepo.fetchCanonicalById('warmup'),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(warmupWall));
      when(() => prismRepo.fetchCanonicalById('bench-1')).thenAnswer((_) async {
        await Future<void>.delayed(simulatedRtt);
        canonicalCompleted = true;
        return Result.success<PrismWallpaper?>(wallpaper);
      });
      when(() => paletteRepo.generatePalette(any())).thenAnswer(
        (_) async => Result.success(
          const PaletteEntity(
            imageUrl: 'https://example.com/bench-1-thumb.jpg',
            dominantColorValue: 0xFF1A237E,
            paletteColorValues: <int>[0xFF1A237E],
          ),
        ),
      );
      when(() => recordViews(any())).thenAnswer((_) async => Result.success('42'));
      when(() => setCount(any())).thenAnswer((_) async => Result.success<WallpaperCounts?>(null));

      final WallpaperDetailBloc bloc = WallpaperDetailBloc(
        prismRepo,
        _MockWallhavenRepository(),
        _MockPexelsRepository(),
        recordViews,
        paletteRepo,
        setCount,
        OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: catalogDir)),
      );
      addTearDown(bloc.close);

      // Warm up JIT with one instant LoadFromEntity.
      bloc.add(
        LoadFromEntity(
          entity: FeedItemEntity.prism(id: 'warmup', wallpaper: warmupWall),
        ),
      );
      await bloc.stream.firstWhere((s) => s is WallpaperDetailLoaded && !s.canonicalRefreshing);

      // Baseline (BEFORE): awaited fetchCanonicalById (300ms RTT) before emitting WallpaperDetailLoaded.
      final Stopwatch beforeSw = Stopwatch()..start();
      await prismRepo.fetchCanonicalById('bench-1');
      beforeSw.stop();

      // After (stale-while-revalidate): WallpaperDetailLoaded emitted immediately on frame 0 before canonical finishes.
      canonicalCompleted = false;
      bool canonicalCompletedAtEmit = true;
      final Completer<int> ttiMicros = Completer<int>();
      final Stopwatch afterSw = Stopwatch()..start();
      final StreamSubscription<WallpaperDetailState> sub = bloc.stream.listen((state) {
        if (state is WallpaperDetailLoaded && state.entity.id == 'bench-1' && !ttiMicros.isCompleted) {
          afterSw.stop();
          canonicalCompletedAtEmit = canonicalCompleted;
          ttiMicros.complete(afterSw.elapsedMicroseconds);
        }
      });
      addTearDown(sub.cancel);

      bloc.add(LoadFromEntity(entity: entity));
      final int afterUs = await ttiMicros.future;
      final int beforeUs = beforeSw.elapsedMicroseconds;
      final double speedup = beforeUs / math.max(1, afterUs);

      // Deterministic proof: loaded state arrived before canonical completed in the background.
      expect(canonicalCompletedAtEmit, isFalse);

      // Wait for background canonical revalidation to finish cleanly.
      await bloc.stream.firstWhere(
        (s) => s is WallpaperDetailLoaded && s.entity.id == 'bench-1' && !s.canonicalRefreshing,
      );
      expect(canonicalCompleted, isTrue);

      // ignore: avoid_print
      print(
        '[BENCH 1] WallpaperDetailBloc LoadFromEntity TTI (300ms RTT): '
        'before=${(beforeUs / 1000).toStringAsFixed(2)}ms, '
        'after=${(afterUs / 1000).toStringAsFixed(3)}ms, '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(afterUs, lessThan(50000));
      expect(speedup, greaterThan(10.0));
    });

    test('Benchmark 2: PaletteRepositoryImpl warm LRU cache hit vs real cold PNG decode', () async {
      final Directory tempDir = await Directory.systemTemp.createTemp('nap_palette_bench_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          try {
            tempDir.deleteSync(recursive: true);
          } on FileSystemException {
            // Ignore transient Windows file lock.
          }
        }
      });
      final File pngFile = await _writeRealGradientPng(tempDir);

      final PaletteRepositoryImpl repo = PaletteRepositoryImpl(
        cachedThumbnailFile: (_) async => pngFile,
        resolveFile: (_) async => pngFile,
      );

      // Measure real cold PNG decode + k-means palette extraction (3 distinct URLs averaged).
      final Stopwatch coldSw = Stopwatch()..start();
      for (int i = 0; i < 3; i++) {
        final Result<PaletteEntity> res = await repo.generatePalette('https://example.com/cold-$i.jpg');
        expect(res.isSuccess, isTrue);
      }
      coldSw.stop();
      final double coldAvgUs = coldSw.elapsedMicroseconds / 3.0;

      // Warm up & measure 1,000 LRU cache hits.
      await repo.generatePalette('https://example.com/cold-0.jpg');
      const int hitIters = 1000;
      final Stopwatch warmSw = Stopwatch()..start();
      for (int i = 0; i < hitIters; i++) {
        final Result<PaletteEntity> res = await repo.generatePalette('https://example.com/cold-0.jpg');
        if (!res.isSuccess) fail('expected cached hit');
      }
      warmSw.stop();
      final double warmAvgUs = warmSw.elapsedMicroseconds / hitIters;
      final double speedup = coldAvgUs / math.max(0.001, warmAvgUs);

      // ignore: avoid_print
      print(
        '[BENCH 2] PaletteRepositoryImpl cold PNG decode vs LRU hit: '
        'before=${(coldAvgUs / 1000).toStringAsFixed(2)}ms/call, '
        'after=${warmAvgUs.toStringAsFixed(3)}us/call, '
        'speedup=${speedup.toStringAsFixed(0)}x',
      );
      expect(speedup, greaterThan(100.0));
    });

    test('Benchmark 3: DownloadedWallIndex lookup with 200 entries (1,000 lookups)', () async {
      final InMemoryLocalStore store = InMemoryLocalStore();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(store);
      final DownloadedWallIndex index = DownloadedWallIndex(settings, ownerId: () => 'bench-owner');

      const int entryCount = 200;
      for (int i = 0; i < entryCount; i++) {
        await index.remember(
          link: 'https://cdn.prismwalls.com/wall-$i.jpg',
          id: 'wall-$i',
          source: WallpaperSource.prism,
        );
      }

      // Warm JIT for both paths.
      for (int i = 0; i < 20; i++) {
        _baselineDownloadedHas(settings, 'bench-owner', 'https://cdn.prismwalls.com/wall-${i % entryCount}.jpg');
        index.has('https://cdn.prismwalls.com/wall-${i % entryCount}.jpg');
      }

      const int lookups = 1000;
      int beforeHits = 0;
      final Stopwatch beforeSw = Stopwatch()..start();
      for (int i = 0; i < lookups; i++) {
        if (_baselineDownloadedHas(settings, 'bench-owner', 'https://cdn.prismwalls.com/wall-${i % entryCount}.jpg')) {
          beforeHits++;
        }
      }
      beforeSw.stop();

      int afterHits = 0;
      final Stopwatch afterSw = Stopwatch()..start();
      for (int i = 0; i < lookups; i++) {
        if (index.has('https://cdn.prismwalls.com/wall-${i % entryCount}.jpg')) {
          afterHits++;
        }
      }
      afterSw.stop();

      expect(beforeHits, lookups);
      expect(afterHits, lookups);
      final double speedup = beforeSw.elapsedMicroseconds / math.max(1, afterSw.elapsedMicroseconds);

      // ignore: avoid_print
      print(
        '[BENCH 3] DownloadedWallIndex ($entryCount entries x $lookups lookups): '
        'before=${(beforeSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
        'after=${(afterSw.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms, '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(speedup, greaterThan(50.0));
    });

    test('Benchmark 4: analyzeReadability 256-entry LUT vs math.pow (108x234 frame x 100 runs)', () {
      const int w = 108;
      const int h = 234;
      final Uint8List rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int i = (y * w + x) * 4;
          rgba[i] = (x * 5 + y * 3) & 0xFF;
          rgba[i + 1] = (x * 2 + y * 7) & 0xFF;
          rgba[i + 2] = (x * 9 + y) & 0xFF;
          rgba[i + 3] = 255;
        }
      }
      final ReadabilityFrame frame = ReadabilityFrame(rgba: rgba, width: w, height: h);

      // Warm JIT.
      for (int i = 0; i < 10; i++) {
        _baselineAnalyzeReadability(frame, platform: TargetPlatform.iOS);
        analyzeReadability(frame, platform: TargetPlatform.iOS);
      }

      const int runs = 100;
      final Stopwatch beforeSw = Stopwatch()..start();
      Map<ReadabilityZone, ReadabilityResult> beforeOut = const <ReadabilityZone, ReadabilityResult>{};
      for (int i = 0; i < runs; i++) {
        beforeOut = _baselineAnalyzeReadability(frame, platform: TargetPlatform.iOS);
      }
      beforeSw.stop();

      final Stopwatch afterSw = Stopwatch()..start();
      Map<ReadabilityZone, ReadabilityResult> afterOut = const <ReadabilityZone, ReadabilityResult>{};
      for (int i = 0; i < runs; i++) {
        afterOut = analyzeReadability(frame, platform: TargetPlatform.iOS);
      }
      afterSw.stop();

      expect(afterOut.length, beforeOut.length);
      for (final ReadabilityZone zone in ReadabilityZone.values) {
        expect(afterOut[zone]!.fix, beforeOut[zone]!.fix);
        expect(afterOut[zone]!.lowContrastShare, closeTo(beforeOut[zone]!.lowContrastShare, 1e-6));
        expect(afterOut[zone]!.edgeShare, closeTo(beforeOut[zone]!.edgeShare, 1e-6));
      }

      final double speedup = beforeSw.elapsedMicroseconds / math.max(1, afterSw.elapsedMicroseconds);
      // ignore: avoid_print
      print(
        '[BENCH 4] analyzeReadability ($w x $h x $runs frames): '
        'before=${(beforeSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
        'after=${(afterSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
        'speedup=${speedup.toStringAsFixed(2)}x',
      );
      expect(speedup, greaterThan(1.5));
    });

    test('Benchmark 5: nearestPaletteColor precomputed Lab vs int.parse + 72x math.pow (20,000 calls)', () {
      final List<Color> samples = List<Color>.generate(
        256,
        (i) => Color.fromARGB(255, (i * 37) & 0xFF, (i * 73) & 0xFF, (i * 151) & 0xFF),
      );

      // Warm JIT.
      for (int i = 0; i < 500; i++) {
        _baselineNearestPaletteColor(samples[i & 255]);
        nearestPaletteColor(samples[i & 255]);
      }

      const int calls = 20000;
      int beforeCheck = 0;
      final Stopwatch beforeSw = Stopwatch()..start();
      for (int i = 0; i < calls; i++) {
        beforeCheck ^= _baselineNearestPaletteColor(samples[i & 255]).id.hashCode;
      }
      beforeSw.stop();

      int afterCheck = 0;
      final Stopwatch afterSw = Stopwatch()..start();
      for (int i = 0; i < calls; i++) {
        afterCheck ^= nearestPaletteColor(samples[i & 255]).id.hashCode;
      }
      afterSw.stop();

      expect(afterCheck, beforeCheck);
      final double speedup = beforeSw.elapsedMicroseconds / math.max(1, afterSw.elapsedMicroseconds);
      // ignore: avoid_print
      print(
        '[BENCH 5] nearestPaletteColor ($calls calls): '
        'before=${(beforeSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
        'after=${(afterSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(speedup, greaterThan(5.0));
    });
  });
}
