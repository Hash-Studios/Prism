import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/share/open_on_computer.dart';
import 'package:Prism/core/share/share_card.dart';
import 'package:Prism/core/share/share_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/biz/favourite_counts_cubit.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_counts_repository.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/palette_repository_impl.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/variant_group.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/palette_entity.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/repositories/palette_repository.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_views_usecase.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';

class _MockPrismRepository extends Mock implements PrismWallpaperRepository {}

class _MockWallhavenRepository extends Mock implements WallhavenWallpaperRepository {}

class _MockPexelsRepository extends Mock implements PexelsWallpaperRepository {}

class _MockRecordViews extends Mock implements RecordPrismWallpaperViewsUsecase {}

class _MockPaletteRepository extends Mock implements PaletteRepository {}

class _MockSetCount extends Mock implements GetWallpaperCountsUseCase {}

class _MockDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState> implements WallpaperDetailBloc {}

class _FakeFavouriteCountsRepository implements FavouriteCountsRepository {
  @override
  Future<Map<String, PrismWallpaperStats>> fetch(Set<String> ids, {bool forceRefresh = false}) async =>
      const <String, PrismWallpaperStats>{};
}

class _FakeFavouriteCountsCubit extends FavouriteCountsCubit {
  _FakeFavouriteCountsCubit() : super(_FakeFavouriteCountsRepository());

  final List<String> requestedIds = <String>[];

  @override
  void request(String rawId, {bool force = false}) {
    requestedIds.add(rawId);
  }
}

class _TransitionTestRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo('Home', builder: (_) => const Scaffold(body: Text('Home'))),
    ),
    CustomRoute<void>(
      path: '/detail',
      page: PageInfo('Detail', builder: (_) => const Scaffold(body: Text('Detail'))),
      customRouteBuilder: wallpaperDetailRouteBuilder,
    ),
  ];
}

PrismWallpaper _prismWallpaper(String id, {String? title, String? firestoreDocumentId, bool hasOriginal = false}) {
  final String thumb = 'https://example.com/$id-thumb.jpg';
  return PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: hasOriginal ? 'https://example.com/$id-original.jpg' : thumb,
      thumbnailUrl: thumb,
      category: 'Abstract',
      createdAt: DateTime.utc(2026, 6),
    ),
    firestoreDocumentId: firestoreDocumentId ?? 'doc-$id',
    title: title ?? 'Title $id',
    collections: const <String>['featured'],
  );
}

FeedItemEntity _prismWall(String id, {String? title, String? firestoreDocumentId, bool hasOriginal = false}) =>
    FeedItemEntity.prism(
      id: id,
      wallpaper: _prismWallpaper(id, title: title, firestoreDocumentId: firestoreDocumentId, hasOriginal: hasOriginal),
    );

// Reference Lab conversion using original `int.parse` + `math.pow` formula for exact equivalence testing.
({double l, double a, double b}) _refLabFromRgb(int r8, int g8, int b8) {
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

double _refDistance(({double l, double a, double b}) p, ({double l, double a, double b}) q) {
  final double dl = p.l - q.l;
  final double da = p.a - q.a;
  final double db = p.b - q.b;
  return math.sqrt(dl * dl + da * da + db * db);
}

// Reference readability calculation using exact math.pow per channel.
Map<ReadabilityZone, ReadabilityResult> _refAnalyzeReadability(
  ReadabilityFrame frame, {
  required TargetPlatform platform,
}) {
  double lin(int ch) {
    final double v = ch / 255.0;
    return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  final int width = frame.width;
  final int height = frame.height;
  final int pixelCount = width * height;
  final Float32List luma = Float32List(pixelCount);
  final Float32List linear = Float32List(pixelCount);
  for (int i = 0, offset = 0; i < pixelCount; i++, offset += 4) {
    final int r = frame.rgba[offset];
    final int g = frame.rgba[offset + 1];
    final int b = frame.rgba[offset + 2];
    luma[i] = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
    linear[i] = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  }
  const double textLuminance = 1.0;
  return <ReadabilityZone, ReadabilityResult>{
    for (final ReadabilityZone zone in ReadabilityZone.values)
      zone: () {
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
        return ReadabilityResult(
          zone: zone,
          lowContrastShare: lowShare,
          edgeShare: edgeShare,
          fix: lowShare > maxLowContrastShare
              ? ReadabilityFixKind.dim
              : edgeShare > maxEdgeShare
              ? ReadabilityFixKind.blur
              : null,
        );
      }(),
  };
}

void main() {
  setUpAll(() {
    registerFallbackValue(WallpaperSource.prism);
    registerFallbackValue(const OnPanelOpened());
  });

  group('1. WallpaperDetailBloc stale-while-revalidate & direct documentId lookup', () {
    late _MockPrismRepository prismRepo;
    late _MockPaletteRepository paletteRepo;
    late _MockRecordViews recordViews;
    late _MockSetCount setCount;
    late FakeAppAnalytics fakeAnalytics;
    late Directory catalogDir;
    late WallpaperDetailBloc bloc;

    setUp(() async {
      catalogDir = await Directory.systemTemp.createTemp('nap-bloc-catalog-');
      prismRepo = _MockPrismRepository();
      paletteRepo = _MockPaletteRepository();
      recordViews = _MockRecordViews();
      setCount = _MockSetCount();
      fakeAnalytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = fakeAnalytics;

      when(
        () => prismRepo.fetchCanonicalByDocumentId(any()),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(null));
      when(() => paletteRepo.generatePalette(any())).thenAnswer(
        (invocation) async => Result.success(
          PaletteEntity(
            imageUrl: invocation.positionalArguments.first as String,
            dominantColorValue: 0xFF336699,
            paletteColorValues: const <int>[0xFF336699, 0xFF112233],
          ),
        ),
      );
      when(() => recordViews(any())).thenAnswer((_) async => Result.success('42'));
      when(() => setCount(any())).thenAnswer((_) async => Result.success<WallpaperCounts?>(null));

      bloc = WallpaperDetailBloc(
        prismRepo,
        _MockWallhavenRepository(),
        _MockPexelsRepository(),
        recordViews,
        paletteRepo,
        setCount,
        OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: catalogDir)),
      );
    });

    tearDown(() async {
      await bloc.close();
      AnalyticsRuntime.reset();
      if (catalogDir.existsSync()) {
        try {
          catalogDir.deleteSync(recursive: true);
        } on FileSystemException {
          // Ignore transient Windows file lock on temp dir cleanup.
        }
      }
    });

    test('LoadFromEntity emits WallpaperDetailLoaded immediately before canonical completes, then updates', () async {
      final FeedItemEntity feedEntity = _prismWall('w1', title: 'Initial');
      final PrismWallpaper canonicalWallpaper = _prismWallpaper('w1', title: 'Canonical Enriched', hasOriginal: true);
      final Completer<Result<PrismWallpaper?>> canonicalGate = Completer<Result<PrismWallpaper?>>();

      when(() => prismRepo.fetchCanonicalById('w1')).thenAnswer((_) => canonicalGate.future);

      final List<WallpaperDetailState> states = <WallpaperDetailState>[];
      final StreamSubscription<WallpaperDetailState> sub = bloc.stream.listen(states.add);
      addTearDown(sub.cancel);

      bloc.add(LoadFromEntity(entity: feedEntity));
      await pumpEventQueue();

      // Frame 0: already WallpaperDetailLoaded (never blocked behind WallpaperDetailLoading) with canonicalRefreshing.
      expect(states.whereType<WallpaperDetailLoading>(), isEmpty);
      expect(states.first, isA<WallpaperDetailLoaded>());
      final WallpaperDetailLoaded initial = states.first as WallpaperDetailLoaded;
      expect(initial.entity.id, 'w1');
      expect(initial.canonicalRefreshing, isTrue);

      // Complete canonical refresh in background -> seamlessly updates entity & clears canonicalRefreshing.
      canonicalGate.complete(Result.success<PrismWallpaper?>(canonicalWallpaper));
      await pumpEventQueue();

      final WallpaperDetailLoaded finalState = bloc.state as WallpaperDetailLoaded;
      expect(finalState.canonicalRefreshing, isFalse);
      expect((finalState.entity as PrismFeedItem).wallpaper.title, 'Canonical Enriched');
    });

    test('LoadFromEntity keeps Loaded on NetworkFailure and transitions to Error on not-found', () async {
      final FeedItemEntity feedEntity = _prismWall('transient-wall');
      final Completer<Result<PrismWallpaper?>> netGate = Completer<Result<PrismWallpaper?>>();
      when(() => prismRepo.fetchCanonicalById('transient-wall')).thenAnswer((_) => netGate.future);

      bloc.add(LoadFromEntity(entity: feedEntity));
      await pumpEventQueue();
      expect(bloc.state, isA<WallpaperDetailLoaded>());

      // A network failure looks in the offline catalog first, which is real file IO that a fixed number of pumps can miss.
      final Future<WallpaperDetailState> settled = bloc.stream.first.timeout(const Duration(seconds: 10));
      netGate.complete(Result.error(const NetworkFailure('offline')));

      expect(await settled, isA<WallpaperDetailLoaded>());
      expect((bloc.state as WallpaperDetailLoaded).canonicalRefreshing, isFalse);
      expect(fakeAnalytics.events.whereType<WallOpenFailedEvent>(), hasLength(1));

      // Non-network failure (e.g. deleted / unreviewed / not found) transitions to error.
      final FeedItemEntity deletedEntity = _prismWall('deleted-wall');
      when(
        () => prismRepo.fetchCanonicalById('deleted-wall'),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(null));
      when(
        () => prismRepo.fetchCanonicalByDocumentId('deleted-wall'),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(null));

      bloc.add(LoadFromEntity(entity: deletedEntity));
      await pumpEventQueue();

      expect(bloc.state, isA<WallpaperDetailError>());
    });

    test('rapid LoadFromEntity discards stale canonical completion via generation guard', () async {
      final FeedItemEntity wall1 = _prismWall('w1', title: 'Wall 1');
      final FeedItemEntity wall2 = _prismWall('w2', title: 'Wall 2');
      final Completer<Result<PrismWallpaper?>> gate1 = Completer<Result<PrismWallpaper?>>();
      final Completer<Result<PrismWallpaper?>> gate2 = Completer<Result<PrismWallpaper?>>();

      when(() => prismRepo.fetchCanonicalById('w1')).thenAnswer((_) => gate1.future);
      when(() => prismRepo.fetchCanonicalById('w2')).thenAnswer((_) => gate2.future);

      bloc.add(LoadFromEntity(entity: wall1));
      await pumpEventQueue();
      bloc.add(LoadFromEntity(entity: wall2));
      await pumpEventQueue();

      // Wall 1's canonical fails late — MUST NOT overwrite active wall 2!
      gate1.complete(Result.error(const NetworkFailure('stale failure')));
      await pumpEventQueue();

      expect(bloc.state, isA<WallpaperDetailLoaded>());
      expect((bloc.state as WallpaperDetailLoaded).entity.id, 'w2');

      gate2.complete(Result.success<PrismWallpaper?>(_prismWallpaper('w2', title: 'Wall 2 Canonical')));
      await pumpEventQueue();
      expect((bloc.state as WallpaperDetailLoaded).canonicalRefreshing, isFalse);
      expect((bloc.state as WallpaperDetailLoaded).entity.id, 'w2');
    });

    test('documentId entity tries fetchCanonicalById first and falls back to fetchCanonicalByDocumentId', () async {
      final FeedItemEntity docIdWall = _prismWall('doc-abc', firestoreDocumentId: 'doc-abc');
      final PrismWallpaper canonical = _prismWallpaper('real-id', firestoreDocumentId: 'doc-abc', title: 'Loaded');
      when(
        () => prismRepo.fetchCanonicalById('doc-abc'),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(null));
      when(
        () => prismRepo.fetchCanonicalByDocumentId('doc-abc'),
      ).thenAnswer((_) async => Result.success<PrismWallpaper?>(canonical));

      bloc.add(LoadFromEntity(entity: docIdWall));
      await pumpEventQueue();

      expect(bloc.state, isA<WallpaperDetailLoaded>());
      expect((bloc.state as WallpaperDetailLoaded).canonicalRefreshing, isFalse);
      verify(() => prismRepo.fetchCanonicalById('doc-abc')).called(1);
      verify(() => prismRepo.fetchCanonicalByDocumentId('doc-abc')).called(1);
    });

    test('late canonical reply does not overwrite a colour variant selected by the user', () async {
      final PrismWallpaper baseWall = _prismWallpaper('w-base', title: 'Base');
      final PrismWallpaper variantWall = _prismWallpaper('w-var', title: 'Variant');
      final FeedItemEntity base = PrismFeedItem(id: 'w-base', wallpaper: baseWall);
      final FeedItemEntity variant = PrismFeedItem(id: 'w-var', wallpaper: variantWall);
      final VariantGroup group = VariantGroup(id: 'grp-1', walls: <PrismWallpaper>[baseWall, variantWall]);
      final Completer<Result<PrismWallpaper?>> canonicalGate = Completer<Result<PrismWallpaper?>>();
      when(() => prismRepo.fetchCanonicalById('w-base')).thenAnswer((_) => canonicalGate.future);

      bloc.add(LoadFromEntity(entity: base));
      await pumpEventQueue();
      expect((bloc.state as WallpaperDetailLoaded).entity.id, 'w-base');

      // User picks a colour variant before canonical refresh finishes.
      // ignore: invalid_use_of_visible_for_testing_member
      bloc.emit(WallpaperDetailLoaded(entity: variant, variants: group, canonicalRefreshing: true));

      canonicalGate.complete(Result.success<PrismWallpaper?>(_prismWallpaper('w-base', title: 'Base Canonical')));
      await pumpEventQueue();

      final WallpaperDetailLoaded after = bloc.state as WallpaperDetailLoaded;
      expect(after.entity.id, 'w-var');
      expect(after.canonicalRefreshing, isFalse);
    });
  });

  group('3. PaletteRepositoryImpl LRU cache, in-flight dedupe, and PrismImageCache fast path', () {
    test('caches palette in LRU, refreshes recency on hit, evicts least recently used', () async {
      int extractCalls = 0;
      final PaletteRepositoryImpl repo = PaletteRepositoryImpl(
        maxCacheEntries: 2,
        cachedThumbnailFile: (url) async => File('/fake/${Uri.parse(url).pathSegments.last}'),
        resolveFile: (_) async => throw StateError('resolveFile should not be called when cache hits'),
        extractColors: (file) async {
          extractCalls++;
          return <Color>[Color(0xFF000000 + extractCalls)];
        },
      );

      final Result<PaletteEntity> a1 = await repo.generatePalette('https://example.com/a.jpg');
      final Result<PaletteEntity> b1 = await repo.generatePalette('https://example.com/b.jpg');
      expect(a1.isSuccess, isTrue);
      expect(b1.isSuccess, isTrue);
      expect(extractCalls, 2);

      // Re-access A -> cache hit & refreshes A as MRU (B is now LRU).
      final Result<PaletteEntity> a2 = await repo.generatePalette('https://example.com/a.jpg');
      expect(a2.data, equals(a1.data));
      expect(extractCalls, 2);

      // Insert C -> evicts B (LRU), keeps A and C.
      await repo.generatePalette('https://example.com/c.jpg');
      expect(extractCalls, 3);

      // A is still cached (0 extra decodes).
      await repo.generatePalette('https://example.com/a.jpg');
      expect(extractCalls, 3);

      // B was evicted -> triggers fresh decode.
      await repo.generatePalette('https://example.com/b.jpg');
      expect(extractCalls, 4);
    });

    test('deduplicates concurrent in-flight requests and does not cache failures', () async {
      int extractCalls = 0;
      bool shouldFail = true;
      final Completer<List<Color>> gate = Completer<List<Color>>();

      final PaletteRepositoryImpl repo = PaletteRepositoryImpl(
        cachedThumbnailFile: (_) async => File('/fake/concurrent.jpg'),
        resolveFile: (_) async => throw StateError('unexpected fallback'),
        extractColors: (_) {
          extractCalls++;
          if (shouldFail) return Future<List<Color>>.error(StateError('decode error'));
          return gate.future;
        },
      );

      // Failure is not cached.
      final Result<PaletteEntity> failed = await repo.generatePalette('https://example.com/x.jpg');
      expect(failed.isFailure, isTrue);
      expect(extractCalls, 1);

      // Next 5 concurrent calls share a single in-flight decode.
      shouldFail = false;
      final List<Future<Result<PaletteEntity>>> futures = List<Future<Result<PaletteEntity>>>.generate(
        5,
        (_) => repo.generatePalette('https://example.com/x.jpg'),
      );
      gate.complete(const <Color>[Color(0xFF123456), Color(0xFF654321)]);
      final List<Result<PaletteEntity>> results = await Future.wait(futures);

      expect(extractCalls, 2);
      for (final Result<PaletteEntity> r in results) {
        expect(r.isSuccess, isTrue);
        expect(r.data!.dominantColorValue, 0xFF123456);
      }
    });

    test('falls back to resolveFile only when PrismImageCache misses', () async {
      int cacheChecks = 0;
      int resolveCalls = 0;
      final PaletteRepositoryImpl repo = PaletteRepositoryImpl(
        cachedThumbnailFile: (url) async {
          cacheChecks++;
          return url.contains('hit') ? File('/fake/hit.jpg') : null;
        },
        resolveFile: (_) async {
          resolveCalls++;
          return File('/fake/miss.jpg');
        },
        extractColors: (_) async => const <Color>[Color(0xFFABCDEF)],
      );

      await repo.generatePalette('https://example.com/hit.jpg');
      expect(cacheChecks, 1);
      expect(resolveCalls, 0);

      await repo.generatePalette('https://example.com/miss.jpg');
      expect(cacheChecks, 2);
      expect(resolveCalls, 1);
    });
  });

  group('4. DownloadedWallIndex memory cache & invalidation', () {
    test(
      'caches parsed map in memory, updates on remember/forget/clear/clearOwner, reloads on external edit',
      () async {
        final InMemoryLocalStore store = InMemoryLocalStore();
        final SettingsLocalDataSource settings = SettingsLocalDataSource(store);
        String currentOwner = 'user-1';
        final DownloadedWallIndex index = DownloadedWallIndex(settings, ownerId: () => currentOwner);

        await index.remember(link: 'https://cdn.test/wall-a.jpg', id: 'a', source: WallpaperSource.prism);
        await index.remember(link: 'https://cdn.test/wall-b.jpg', id: 'b', source: WallpaperSource.wallhaven);

        expect(index.has('https://cdn.test/wall-a.jpg'), isTrue);
        expect(index.hasAcquired(link: 'https://cdn.test/wall-a.jpg', id: 'a', source: WallpaperSource.prism), isTrue);
        expect(index.has('https://cdn.test/wall-c.jpg'), isFalse);

        // External write directly to underlying store invalidates cache automatically.
        final Map<String, Object?> raw = Map<String, Object?>.from(
          json.decode(settings.get<String>('downloaded_walls_v1', defaultValue: '{}')) as Map,
        );
        raw['acquired::user-1::prism::c::https://cdn.test/wall-c.jpg'] = <String, Object?>{
          'owner': 'user-1',
          'link': 'https://cdn.test/wall-c.jpg',
          'id': 'c',
          'source': WallpaperSource.pexels.wireValue,
          'acquired': true,
          'original': true,
        };
        await settings.set('downloaded_walls_v1', json.encode(raw));
        expect(index.has('https://cdn.test/wall-c.jpg'), isTrue);

        // forget removes deleted file entry.
        await index.forget(const <String>['/downloads/wall-a.jpg'], remainingPaths: const <String>[]);
        expect(index.has('https://cdn.test/wall-a.jpg'), isFalse);
        expect(index.has('https://cdn.test/wall-b.jpg'), isTrue);

        // clearOwner clears only requested owner.
        currentOwner = 'user-2';
        await index.remember(link: 'https://cdn.test/wall-u2.jpg', id: 'u2', source: WallpaperSource.prism);
        await index.clearOwner('user-1');
        expect(index.has('https://cdn.test/wall-u2.jpg'), isTrue);
        currentOwner = 'user-1';
        expect(index.has('https://cdn.test/wall-b.jpg'), isFalse);

        // clear wipes everything.
        await index.clear();
        currentOwner = 'user-2';
        expect(index.has('https://cdn.test/wall-u2.jpg'), isFalse);
      },
    );
  });

  group('8. Readability LUT & PrismPalette precomputed Lab exact numerical equivalence', () {
    test('analyzeReadability matches reference math.pow implementation across synthetic frames', () {
      const int w = 64;
      const int h = 128;

      final Uint8List gradient = Uint8List(w * h * 4);
      final Uint8List checkerboard = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int i = (y * w + x) * 4;
          gradient[i] = (x * 4) & 0xFF;
          gradient[i + 1] = (y * 2) & 0xFF;
          gradient[i + 2] = ((x + y) * 3) & 0xFF;
          gradient[i + 3] = 255;

          final int v = ((x + y) & 1) == 0 ? 18 : 238;
          checkerboard[i] = v;
          checkerboard[i + 1] = v;
          checkerboard[i + 2] = v;
          checkerboard[i + 3] = 255;
        }
      }

      for (final Uint8List pixels in <Uint8List>[gradient, checkerboard]) {
        final ReadabilityFrame frame = ReadabilityFrame(rgba: pixels, width: w, height: h);
        for (final TargetPlatform platform in const <TargetPlatform>[TargetPlatform.iOS, TargetPlatform.android]) {
          final Map<ReadabilityZone, ReadabilityResult> actual = analyzeReadability(frame, platform: platform);
          final Map<ReadabilityZone, ReadabilityResult> expected = _refAnalyzeReadability(frame, platform: platform);
          for (final ReadabilityZone zone in ReadabilityZone.values) {
            expect(actual[zone]!.fix, expected[zone]!.fix);
            expect(actual[zone]!.lowContrastShare, closeTo(expected[zone]!.lowContrastShare, 1e-6));
            expect(actual[zone]!.edgeShare, closeTo(expected[zone]!.edgeShare, 1e-6));
          }
        }
      }
    });

    test(
      'prism_palette nearestPaletteColor, paletteDistance, and color match reference Lab across 4,096 RGB colors',
      () {
        for (final PrismPaletteColor entry in prismPalette) {
          final String clean = entry.hex.startsWith('#') ? entry.hex.substring(1) : entry.hex;
          expect(entry.color, Color(int.parse('FF$clean', radix: 16)));
          expect(paletteColorById(entry.id), same(entry));
        }
        expect(paletteColorById('does-not-exist'), isNull);

        final Map<String, ({double l, double a, double b})> refLabs = <String, ({double l, double a, double b})>{
          for (final PrismPaletteColor entry in prismPalette)
            entry.id: () {
              final String clean = entry.hex.startsWith('#') ? entry.hex.substring(1) : entry.hex;
              return _refLabFromRgb(
                int.parse(clean.substring(0, 2), radix: 16),
                int.parse(clean.substring(2, 4), radix: 16),
                int.parse(clean.substring(4, 6), radix: 16),
              );
            }(),
        };

        for (int r = 0; r < 256; r += 17) {
          for (int g = 0; g < 256; g += 17) {
            for (int b = 0; b < 256; b += 17) {
              final Color color = Color.fromARGB(255, r, g, b);
              final PrismPaletteColor actual = nearestPaletteColor(color);
              final ({double l, double a, double b}) target = _refLabFromRgb(r, g, b);

              PrismPaletteColor expected = prismPalette.first;
              double best = double.infinity;
              for (final PrismPaletteColor entry in prismPalette) {
                final double d = _refDistance(target, refLabs[entry.id]!);
                if (d < best) {
                  best = d;
                  expected = entry;
                }
              }
              expect(actual.id, expected.id, reason: 'Mismatch for RGB($r, $g, $b)');
            }
          }
        }

        final PrismPaletteColor first = prismPalette.first;
        final PrismPaletteColor last = prismPalette.last;
        expect(paletteDistance(first, last), closeTo(_refDistance(refLabs[first.id]!, refLabs[last.id]!), 1e-9));
      },
    );
  });

  group('7. ShareSheet decoupled web catalogue, live ShareCard.preview, and QrTile memoization', () {
    testWidgets('ShareSheet renders live preview and allows Copy Link while computerLinkReady never completes', (
      tester,
    ) async {
      final Completer<Uri?> stuckCatalogue = Completer<Uri?>();
      int renderCalls = 0;
      final List<String> copied = <String>[];

      final ShareSheetServices services = ShareSheetServices(
        render: (format, content) async {
          renderCalls++;
          return File('/fake/${format.name}.png');
        },
        instagramAvailable: () async => false,
        shareToInstagram: (_) async => false,
        saveImage: (_) async => OperationResult(success: true),
        shareFile: ({required text, required file, required context}) async =>
            const ShareResult('', ShareResultStatus.success),
        shareText: ({required text, required context}) async => const ShareResult('', ShareResultStatus.success),
        copyText: (text) async => copied.add(text),
        thumbnail: (_) => null,
      );

      final ShareCardContent content = ShareCardContent(
        imageUrl: 'https://example.com/wall.jpg',
        link: 'https://prismwalls.com/share?id=w1',
        brandName: 'Prism',
        computerLinkReady: stuckCatalogue.future,
      );

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'user'
        ..loggedIn = true;
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 900);
      addTearDown(tester.view.reset);

      final TestDefaultBinaryMessenger messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('PonnamKarthik/fluttertoast'), (_) async => true);
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(() {
        messenger.setMockMethodCallHandler(const MethodChannel('PonnamKarthik/fluttertoast'), null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: prismDarkThemes.first.theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showShareSheet(context, content, 'test', services: services),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Live ShareCard.preview is mounted inside FittedBox with ZERO offscreen PNG renders!
      expect(find.byType(ShareCard), findsWidgets);
      expect(find.byType(FittedBox), findsWidgets);
      expect(renderCalls, 0);

      // Copy Link works immediately EVEN WHILE computerLinkReady never completes!
      expect(find.byKey(const ValueKey<ShareTargetValue>(ShareTargetValue.openOnComputer)), findsNothing);
      await tester.tap(find.byKey(const ValueKey<ShareTargetValue>(ShareTargetValue.copyLink)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(copied, <String>['https://prismwalls.com/share?id=w1']);
      expect(renderCalls, 0);
    });

    testWidgets('QrTile memoizes QrImage across rebuilds with same data and updates when data changes', (tester) async {
      String qrData = 'https://prismwalls.com/l/abc1234?d=1';
      late StateSetter rebuildParent;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuildParent = setState;
                return SizedBox(width: 200, height: 200, child: QrTile(data: qrData));
              },
            ),
          ),
        ),
      );

      final CustomPainter painter1 = tester
          .widget<CustomPaint>(find.descendant(of: find.byType(QrTile), matching: find.byType(CustomPaint)))
          .painter!;

      rebuildParent(() {});
      await tester.pump();

      final CustomPainter painter2 = tester
          .widget<CustomPaint>(find.descendant(of: find.byType(QrTile), matching: find.byType(CustomPaint)))
          .painter!;
      expect(painter2.shouldRepaint(painter1), isFalse);

      rebuildParent(() => qrData = 'https://prismwalls.com/l/xyz9876?d=1');
      await tester.pump();

      final CustomPainter painter3 = tester
          .widget<CustomPaint>(find.descendant(of: find.byType(QrTile), matching: find.byType(CustomPaint)))
          .painter!;
      expect(painter3.shouldRepaint(painter2), isTrue);
    });
  });

  group('2 & 6. _FeedBrowser prefetch + 3-page keep-alive window & settled transition', () {
    late OfflineAssetFixture offlineAssets;
    late _MockPaletteRepository paletteRepo;
    late _FakeFavouriteCountsCubit countsCubit;

    setUp(() async {
      offlineAssets = await OfflineAssetFixture.create();
      offlineAssets.install();
      paletteRepo = _MockPaletteRepository();
      countsCubit = _FakeFavouriteCountsCubit();

      when(() => paletteRepo.generatePalette(any())).thenAnswer(
        (invocation) async => Result.success(
          PaletteEntity(
            imageUrl: invocation.positionalArguments.first as String,
            dominantColorValue: 0xFF334455,
            paletteColorValues: const <int>[0xFF334455],
          ),
        ),
      );

      getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore())));
      getIt.registerSingleton<PaletteRepository>(paletteRepo);
      getIt.registerSingleton<FavouriteCountsCubit>(countsCubit);
      getIt.registerFactory<WallpaperDetailBloc>(() {
        final _MockDetailBloc bloc = _MockDetailBloc();
        final StreamController<WallpaperDetailState> states = StreamController<WallpaperDetailState>.broadcast();
        addTearDown(states.close);
        whenListen(bloc, states.stream, initialState: const WallpaperDetailInitial());
        when(() => bloc.add(any())).thenAnswer((invocation) {
          final Object? event = invocation.positionalArguments.single;
          if (event is LoadFromEntity) {
            final WallpaperDetailLoaded loaded = WallpaperDetailLoaded(
              entity: event.entity,
              paletteLoading: false,
              recommendations: const RecommendationState.exhausted(),
            );
            when(() => bloc.state).thenReturn(loaded);
            states.add(loaded);
          }
        });
        return bloc;
      });
    });

    tearDown(() async {
      await countsCubit.close();
      try {
        await offlineAssets.dispose();
      } on FileSystemException {
        // Windows may briefly hold an open image cache file handle during tearDown.
      } finally {
        await getIt.reset();
      }
    });

    testWidgets('_FeedBrowser prefetches [target-1, target+1, target+2] without mounting offstage blocs', (
      tester,
    ) async {
      final List<FeedItemEntity> walls = List<FeedItemEntity>.generate(5, (i) => _prismWall('w$i'));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              final WallpaperFeed feed = WallpaperFeed(
                grid: context,
                tiles: List<WallpaperFeedTile>.generate(
                  walls.length,
                  (i) => (item: walls[i], index: i, heroTag: 'tile-$i'),
                ),
              );
              return WallpaperDetailScreen(entity: walls[1], feed: feed, heroTag: 'tile-1').wrappedRoute(context);
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Prefetched neighbours for target=1 are [0, 2, 3].
      expect(countsCubit.requestedIds, containsAll(<String>['w0', 'w2', 'w3']));
      expect(countsCubit.requestedIds, isNot(contains('w4')));

      verify(() => paletteRepo.generatePalette('https://example.com/w0-thumb.jpg')).called(1);
      verify(() => paletteRepo.generatePalette('https://example.com/w2-thumb.jpg')).called(1);
      verify(() => paletteRepo.generatePalette('https://example.com/w3-thumb.jpg')).called(1);

      // Only the active page is mounted at rest (no hidden offstage neighbours firing extra blocs/views).
      final List<TickerMode> tickers = tester
          .widgetList<TickerMode>(find.byType(TickerMode, skipOffstage: false))
          .where((t) => t.child is HeroMode)
          .toList();
      expect(tickers, hasLength(1));
      expect(tickers.single.enabled, isTrue);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('_FeedBrowser skips neighbour prefetching when LowDataMode is enabled', (tester) async {
      LowDataMode.enabled.value = true;
      addTearDown(() => LowDataMode.enabled.value = false);
      final List<FeedItemEntity> walls = List<FeedItemEntity>.generate(5, (i) => _prismWall('w$i'));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              final WallpaperFeed feed = WallpaperFeed(
                grid: context,
                tiles: List<WallpaperFeedTile>.generate(
                  walls.length,
                  (i) => (item: walls[i], index: i, heroTag: 'tile-$i'),
                ),
              );
              return WallpaperDetailScreen(entity: walls[1], feed: feed, heroTag: 'tile-1').wrappedRoute(context);
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(countsCubit.requestedIds, isNot(contains('w0')));
      expect(countsCubit.requestedIds, isNot(contains('w2')));
      expect(countsCubit.requestedIds, isNot(contains('w3')));
      verifyNever(() => paletteRepo.generatePalette(any()));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('wallpaperDetailRouteBuilder settled transition avoids LayoutBuilder and Opacity', (tester) async {
      final _TransitionTestRouter router = _TransitionTestRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(router.pushPath('/detail'));
      await tester.pumpAndSettle();

      final Finder textFinder = find.text('Detail');
      expect(textFinder, findsOneWidget);
      expect(find.ancestor(of: textFinder, matching: find.byType(Opacity)), findsNothing);
      expect(find.ancestor(of: textFinder, matching: find.byType(LayoutBuilder)), findsNothing);
      final ClipRRect clip = tester.widget<ClipRRect>(
        find.ancestor(of: textFinder, matching: find.byType(ClipRRect)).first,
      );
      expect(clip.clipBehavior, Clip.none);
      expect(clip.clipper, isNull);
    });
  });
}
