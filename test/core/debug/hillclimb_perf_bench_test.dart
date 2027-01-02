// ignore_for_file: depend_on_referenced_packages, avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/cache/legacy_thumbnail_file_service.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/image_colors.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/feed_cache/paged_feed_cache.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/personalized_feed/data/personalized_feed_repository_impl.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/features/pexels_feed/data/repositories/pexels_wallpaper_repository_impl.dart';
import 'package:Prism/features/wallhaven_feed/data/repositories/wallhaven_wallpaper_repository_impl.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';

class _BenchPathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _BenchPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

class _SlowConnectivity implements ConnectivityService {
  _SlowConnectivity({this.delay = const Duration(milliseconds: 120)});

  final Duration delay;
  int probeCalls = 0;

  @override
  Future<bool> hasConnection() async {
    probeCalls++;
    await Future<void>.delayed(delay);
    return true;
  }

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

class _MockFetchUseCase extends Mock implements FetchPersonalizedFeedUseCase {}

class _MockPersonalizedRepo extends Mock implements PersonalizedFeedRepository {}

class _MockDropsRepo extends Mock implements DropsRepository {}

class _MockFavouriteWallsRepo extends Mock implements FavouriteWallsRepository {}

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

class _PassThroughHttpOverrides extends HttpOverrides {}

class _CountingCacheManager extends Fake implements BaseCacheManager {
  int getFileFromCacheCalls = 0;

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) async {
    getFileFromCacheCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    return null;
  }
}

FeedItemEntity _samplePrismItem(int i) => PrismFeedItem(
  id: 'prism-$i',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'prism-$i',
      source: WallpaperSource.prism,
      fullUrl: 'https://cdn.prismwalls.com/full/prism-$i.jpg',
      thumbnailUrl: 'https://cdn.prismwalls.com/thumb/prism-$i.jpg',
      authorName: 'Creator $i',
      authorUid: 'creator-$i',
      category: 'Nature',
      resolution: '1440x3200',
      width: 1440,
      height: 3200,
    ),
    title: 'Aurora Peak #$i',
    collections: const <String>['Featured', 'Nature'],
    tags: <String>['aurora', 'mountains', 'dark', 'amoled', 'tag-$i'],
    colors: const <String>['blue', 'black'],
  ),
);

Map<String, Object?> _sampleFeedSnapshotPayload(int seed, {int itemCount = 24}) => <String, Object?>{
  'filters': '100.100',
  'items': <Map<String, Object?>>[
    for (int i = 0; i < itemCount; i++)
      <String, Object?>{
        'type': 'prism',
        'id': 'w_${seed}_$i',
        'wallpaper': <String, Object?>{
          'core': <String, Object?>{
            'id': 'w_${seed}_$i',
            'source': 'prism',
            'fullUrl': 'https://cdn.prismwalls.com/full/w_${seed}_$i.jpg',
            'thumbnailUrl': 'https://cdn.prismwalls.com/thumb/w_${seed}_$i.jpg',
            'authorName': 'Creator $i',
            'authorUid': 'uid-$i',
            'category': 'Abstract',
            'resolution': '1440x3200',
            'width': 1440,
            'height': 3200,
          },
          'title': 'Neon Vista #$seed-$i',
          'description': 'Atmospheric high resolution wallpaper metadata description #$i',
          'collections': const <String>['Featured', 'AMOLED'],
          'tags': <String>['neon', 'amoled', 'minimal', 'dark', '4k', 't_$i'],
          'review': true,
          'isStreakExclusive': false,
        },
      },
  ],
};

/// Measures synchronous main-isolate blocking stalls during an async operation by sampling timer jitter.
Future<({T result, int wallUs, int maxStallUs})> _measureWithMainStall<T>(Future<T> Function() action) async {
  int maxStallUs = 0;
  final Stopwatch tickSw = Stopwatch()..start();
  int lastUs = 0;
  final Timer probe = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final int nowUs = tickSw.elapsedMicroseconds;
    final int deltaUs = nowUs - lastUs;
    if (deltaUs > maxStallUs) maxStallUs = deltaUs;
    lastUs = nowUs;
  });
  final Stopwatch sw = Stopwatch()..start();
  try {
    final T result = await action();
    sw.stop();
    // The probe may not have run since the last blocking stretch.
    final int lastGapUs = tickSw.elapsedMicroseconds - lastUs;
    if (lastGapUs > maxStallUs) maxStallUs = lastGapUs;
    return (result: result, wallUs: sw.elapsedMicroseconds, maxStallUs: maxStallUs);
  } finally {
    probe.cancel();
  }
}

/// Generates a minimal valid JPEG header + padding bytes so OfflineAssetStore._verifiedFile passes.
Uint8List _fakeJpegBytes(int size) {
  final Uint8List bytes = Uint8List(size);
  bytes[0] = 0xff;
  bytes[1] = 0xd8;
  bytes[2] = 0xff;
  bytes[3] = 0xe0;
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
  });

  group('Hillclimb Performance Benchmark Suite', () {
    test('M1: DurableJsonStore readAllWithMeta (80 compressed snapshots) wall latency & main-isolate stall', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m1_durable_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final DurableJsonStore seed = DurableJsonStore('bench_m1', directory: dir);
      final Map<String, Map<String, Object?>> entries = <String, Map<String, Object?>>{
        for (int i = 0; i < 80; i++)
          PersistenceKeys.cacheFeed('prism', 'cat_$i'): <String, Object?>{
            'cachedAtUtc': DateTime.utc(2026, 12, 1, 0, i).toIso8601String(),
            'ttlHours': 6,
            'payload': _sampleFeedSnapshotPayload(i),
          },
      };
      await seed.writeBatch(entries);

      final DurableJsonStore reader = DurableJsonStore('bench_m1', directory: dir);
      final measured = await _measureWithMainStall(() => reader.readAllWithMeta());
      expect(measured.result, hasLength(80));
      print(
        '[HILLCLIMB M1] durable_read_all_80: '
        'wall_ms=${(measured.wallUs / 1000).toStringAsFixed(2)} '
        'max_main_stall_ms=${(measured.maxStallUs / 1000).toStringAsFixed(2)}',
      );
    });

    test('M2: FeedCacheLocalDataSource cold first write (50 existing snapshots) & steady write', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m2_feed_cache_');
      addTearDown(() => dir.deleteSync(recursive: true));
      PathProviderPlatform.instance = _BenchPathProvider(dir.path);

      final Directory durableDir = Directory(path.join(dir.path, 'feed_cache'));
      final DurableJsonStore seedStore = DurableJsonStore('feed_cache', directory: durableDir);
      final Map<String, Map<String, Object?>> seedEntries = <String, Map<String, Object?>>{
        for (int i = 0; i < 50; i++)
          PersistenceKeys.cacheFeed('prism', 'scope_$i'): <String, Object?>{
            'cachedAtUtc': DateTime.utc(2026, 12, 1, 0, i).toIso8601String(),
            'ttlHours': 6,
            'payload': _sampleFeedSnapshotPayload(i),
          },
      };
      await seedStore.writeBatch(seedEntries);

      final FeedCacheLocalDataSource coldCache = FeedCacheLocalDataSource(
        store: DurableJsonStore('feed_cache', directory: durableDir),
      );
      final Map<String, Object?> payload = _sampleFeedSnapshotPayload(999);
      final coldWrite = await _measureWithMainStall(
        () => coldCache.write(source: 'prism', scope: 'home_new', payload: payload, ttlHours: 6),
      );

      final Stopwatch steadySw = Stopwatch()..start();
      const int steadyRounds = 10;
      for (int r = 0; r < steadyRounds; r++) {
        await coldCache.write(source: 'prism', scope: 'steady_$r', payload: payload, ttlHours: 6);
      }
      steadySw.stop();

      print(
        '[HILLCLIMB M2] feed_cache_write: '
        'cold_first_write_ms=${(coldWrite.wallUs / 1000).toStringAsFixed(2)} '
        'cold_main_stall_ms=${(coldWrite.maxStallUs / 1000).toStringAsFixed(2)} '
        'steady_write_ms=${(steadySw.elapsedMicroseconds / 1000 / steadyRounds).toStringAsFixed(2)}',
      );
    });

    test('M3: PagedFeedCache write page 1 + append pages 2..5', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m3_paged_');
      addTearDown(() => dir.deleteSync(recursive: true));
      PathProviderPlatform.instance = _BenchPathProvider(dir.path);

      final FeedCacheLocalDataSource local = FeedCacheLocalDataSource(
        store: DurableJsonStore('feed_cache', directory: Directory(path.join(dir.path, 'fc'))),
      );
      final PagedFeedCache paged = PagedFeedCache(local, source: 'wallhaven');
      final Stopwatch sw = Stopwatch()..start();
      for (int p = 1; p <= 5; p++) {
        await paged.write(
          'nature',
          scope: 'nature.100.100.portrait',
          payload: Map<String, dynamic>.from(_sampleFeedSnapshotPayload(p)),
          nextPage: p + 1,
          hasMore: true,
          append: p > 1,
        );
      }
      sw.stop();
      print('[HILLCLIMB M3] paged_feed_cache_5_pages: wall_ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)}');
    });

    test('M4: OfflineWallpaperCatalog cold load (200 items) & search', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m4_catalog_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final OfflineWallpaperCatalog seeder = OfflineWallpaperCatalog(
        store: DurableJsonStore('wallpaper_catalog', directory: dir),
        blockedUids: () => KnownBlockedCreators(const <String>{}),
      );
      await seeder.remember(<FeedItemEntity>[for (int i = 0; i < 200; i++) _samplePrismItem(i)]);

      final OfflineWallpaperCatalog cold = OfflineWallpaperCatalog(
        store: DurableJsonStore('wallpaper_catalog', directory: dir),
        blockedUids: () => KnownBlockedCreators(const <String>{}),
      );
      final measured = await _measureWithMainStall(() => cold.search('aurora', limit: 50));
      expect(measured.result, hasLength(50));
      print(
        '[HILLCLIMB M4] offline_catalog_cold_200: '
        'wall_ms=${(measured.wallUs / 1000).toStringAsFixed(2)} '
        'max_main_stall_ms=${(measured.maxStallUs / 1000).toStringAsFixed(2)}',
      );
    });

    test('M5: OfflineAssetStore cold sweep (100 retained files)', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m5_assets_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final Directory assetsDir = Directory(path.join(dir.path, 'assets'))..createSync(recursive: true);
      final DurableJsonStore manifest = DurableJsonStore('asset_manifest', directory: dir);
      final Uint8List jpeg = _fakeJpegBytes(1024);
      final Map<String, Map<String, Object?>> manifestEntries = <String, Map<String, Object?>>{};
      for (int i = 0; i < 100; i++) {
        final String name = 'asset_$i.asset';
        File(path.join(assetsDir.path, name)).writeAsBytesSync(jpeg);
        manifestEntries['prism:u1:wall_$i'] = <String, Object?>{
          'file': path.join('assets', name),
          'bytes': jpeg.length,
          'accessedAt': 1000000 + i,
        };
      }
      await manifest.writeBatch(manifestEntries);

      final OfflineAssetStore coldStore = OfflineAssetStore(directory: dir);
      final measured = await _measureWithMainStall(() => coldStore.storedBytes);
      expect(measured.result, 100 * jpeg.length);
      print(
        '[HILLCLIMB M5] offline_asset_sweep_100: '
        'wall_ms=${(measured.wallUs / 1000).toStringAsFixed(2)} '
        'max_main_stall_ms=${(measured.maxStallUs / 1000).toStringAsFixed(2)}',
      );
    });

    test('M6: Hot micro-paths (toJsonMap, FirestoreQuerySpec.cacheKey/filtersHash, isValidNetworkUrl)', () {
      final Map<String, dynamic> decoded =
          jsonDecode(jsonEncode(_sampleFeedSnapshotPayload(1))) as Map<String, dynamic>;
      const FirestoreQuerySpec spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'home.feed',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
          FirestoreFilter(field: 'category', op: FirestoreFilterOp.isEqualTo, value: 'Nature'),
        ],
        orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
        limit: 24,
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );
      const List<String> urls = <String>[
        'https://img.prismwalls.com/previews/wall_1.webp',
        'https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?auto=compress&w=800',
        'https://th.wallhaven.cc/orig/ab/ab1234.jpg',
        '/local/file/path.jpg',
      ];

      // Warmup.
      for (int i = 0; i < 200; i++) {
        toJsonMap(decoded);
        spec.cacheKey;
        spec.filtersHash;
        isValidNetworkUrl(urls[i & 3]);
      }

      final Stopwatch jsonSw = Stopwatch()..start();
      int sink = 0;
      for (int i = 0; i < 500; i++) {
        sink += toJsonMap(decoded).length;
      }
      jsonSw.stop();

      final Stopwatch specSw = Stopwatch()..start();
      for (int i = 0; i < 10000; i++) {
        sink += spec.cacheKey.length + spec.filtersHash.length;
      }
      specSw.stop();

      final Stopwatch urlSw = Stopwatch()..start();
      for (int i = 0; i < 20000; i++) {
        if (isValidNetworkUrl(urls[i & 3])) sink++;
      }
      urlSw.stop();

      expect(sink, greaterThan(0));
      print(
        '[HILLCLIMB M6] hot_micro_paths: '
        'toJsonMap_500_ms=${(jsonSw.elapsedMicroseconds / 1000).toStringAsFixed(2)} '
        'spec_hash_10k_ms=${(specSw.elapsedMicroseconds / 1000).toStringAsFixed(2)} '
        'valid_url_20k_ms=${(urlSw.elapsedMicroseconds / 1000).toStringAsFixed(2)}',
      );
    });

    test('M7: Startup PersonalizedFeedBloc fresh cache hit latency & startup HEAD probes', () async {
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      EconomyConfig.current = EconomyConfig.defaults;
      final _SlowConnectivity connectivity = _SlowConnectivity(delay: const Duration(milliseconds: 120));
      getIt.registerSingleton<ConnectivityService>(connectivity);
      addTearDown(() async {
        AnalyticsRuntime.reset();
        await getIt.reset();
      });

      final _MockFetchUseCase fetchUseCase = _MockFetchUseCase();
      final _MockPersonalizedRepo repo = _MockPersonalizedRepo();
      final _MockDropsRepo dropsRepo = _MockDropsRepo();
      when(() => dropsRepo.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(null));
      when(() => repo.readCached()).thenAnswer(
        (_) async => PersonalizedFeedPage(
          items: <FeedItemEntity>[_samplePrismItem(1), _samplePrismItem(2)],
          hasMore: true,
          usedKeys: const <String>['prism:prism-1', 'prism:prism-2'],
          isStale: false,
          fromCache: true,
        ),
      );
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final PersonalizedFeedBloc bloc = PersonalizedFeedBloc(fetchUseCase, repo, blocks, dropsRepo);
      addTearDown(bloc.close);

      final Stopwatch sw = Stopwatch()..start();
      final Future<PersonalizedFeedState> emitted = bloc.stream.firstWhere((s) => s.items.isNotEmpty);
      bloc.add(const PersonalizedFeedEvent.started());
      await emitted;
      sw.stop();

      print(
        '[HILLCLIMB M7] startup_fresh_cache: '
        'time_to_emit_ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)} '
        'head_probes=${connectivity.probeCalls}',
      );
    });

    test('M8: Detail open wallpaperOfflineCopy + full cache lookup cost on uncached Prism wall', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m8_detail_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final _CountingCacheManager cacheMgr = _CountingCacheManager();
      final OfflineAssetStore assetStore = OfflineAssetStore(directory: dir, cacheManager: cacheMgr);
      OfflineAssetStore.testOverride = assetStore;
      PrismFullImageCache.testOverride = cacheMgr;
      addTearDown(() {
        OfflineAssetStore.testOverride = null;
        PrismFullImageCache.testOverride = null;
      });

      const WallpaperDisplaySource display = WallpaperDisplaySource(
        thumbnail: 'https://img.prismwalls.com/thumb/p1.jpg',
        full: 'https://us-central1-prism-wallpapers.cloudfunctions.net/wallpaperPreview?id=p1&thumb=t&fmt=webp&w=1170',
        id: 'p1',
        source: WallpaperSource.prism,
      );

      final Stopwatch sw = Stopwatch()..start();
      final File? copy = await wallpaperOfflineCopy(display);
      sw.stop();
      expect(copy, isNull);
      print(
        '[HILLCLIMB M8] detail_offline_copy_miss: '
        'wall_ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)} '
        'cache_manager_lookups=${cacheMgr.getFileFromCacheCalls}',
      );
    });

    test('M9: Palette color extraction (64x64 imageColors)', () async {
      final Uint8List pixels = Uint8List(64 * 64 * 4);
      for (int i = 0; i < 64 * 64; i++) {
        pixels[i * 4] = (i * 13) & 0xff;
        pixels[i * 4 + 1] = (i * 29) & 0xff;
        pixels[i * 4 + 2] = (i * 47) & 0xff;
        pixels[i * 4 + 3] = 255;
      }
      final Completer<ui.Image> imgCompleter = Completer<ui.Image>();
      ui.decodeImageFromPixels(pixels, 64, 64, ui.PixelFormat.rgba8888, imgCompleter.complete);
      final ui.Image image = await imgCompleter.future;
      addTearDown(image.dispose);

      // Warmup.
      await imageColors(image);

      final Stopwatch sw = Stopwatch()..start();
      const int rounds = 10;
      for (int r = 0; r < rounds; r++) {
        final List<Color> colors = await imageColors(image);
        expect(colors, isNotEmpty);
      }
      sw.stop();
      print(
        '[HILLCLIMB M9] palette_extract_64x64: '
        'avg_ms=${(sw.elapsedMicroseconds / 1000 / rounds).toStringAsFixed(2)}',
      );
    });

    test('M10: PersonalizedFeedRepositoryImpl fetch page 1 HTTP requests & wire bytes', () async {
      final Directory dir = await Directory.systemTemp.createTemp('hc_m10_feed_');
      addTearDown(() => dir.deleteSync(recursive: true));
      PathProviderPlatform.instance = _BenchPathProvider(dir.path);

      final List<Uri> requestedUris = <Uri>[];
      int totalResponseBytes = 0;

      final http.Client mockHttp = MockClient((http.Request request) async {
        requestedUris.add(request.url);
        await Future<void>.delayed(const Duration(milliseconds: 15));
        if (request.url.host == 'wallhaven.cc') {
          final String body = jsonEncode(<String, Object?>{
            'data': <Map<String, Object?>>[
              for (int i = 0; i < 24; i++)
                <String, Object?>{
                  'id': 'wh_${requestedUris.length}_$i',
                  'path': 'https://w.wallhaven.cc/full/ab/wallhaven-ab$i.jpg',
                  'resolution': '1440x3200',
                  'dimension_x': 1440,
                  'dimension_y': 3200,
                  'file_size': 1500000,
                  'category': 'general',
                  'views': 1000,
                  'favorites': 100,
                  'colors': const <String>['#123456', '#abcdef'],
                  'thumbs': <String, Object?>{
                    'original': 'https://th.wallhaven.cc/orig/ab/ab$i.jpg',
                    'large': 'https://th.wallhaven.cc/lg/ab/ab$i.jpg',
                    'small': 'https://th.wallhaven.cc/small/ab/ab$i.jpg',
                  },
                },
            ],
            'meta': const <String, Object?>{'current_page': 1, 'last_page': 5},
          });
          totalResponseBytes += utf8.encode(body).length;
          return http.Response(body, 200);
        }
        final int perPage = int.tryParse(request.url.queryParameters['per_page'] ?? '24') ?? 24;
        final String body = jsonEncode(<String, Object?>{
          'page': 1,
          'per_page': perPage,
          'total_results': 200,
          'photos': <Map<String, Object?>>[
            for (int i = 0; i < perPage; i++)
              <String, Object?>{
                'id': 1000 * requestedUris.length + i,
                'width': 3000,
                'height': 4500,
                'url': 'https://www.pexels.com/photo/$i/',
                'photographer': 'Photo $i',
                'src': <String, Object?>{
                  'original': 'https://images.pexels.com/photos/$i/pexels-photo-$i.jpeg',
                  'portrait':
                      'https://images.pexels.com/photos/$i/pexels-photo-$i.jpeg?auto=compress&cs=tinysrgb&fit=crop&h=1200&w=800',
                  'large':
                      'https://images.pexels.com/photos/$i/pexels-photo-$i.jpeg?auto=compress&cs=tinysrgb&h=650&w=940',
                },
              },
          ],
        });
        totalResponseBytes += utf8.encode(body).length;
        return http.Response(body, 200);
      });

      PrismHttpClient.clientForTesting = mockHttp;
      addTearDown(PrismHttpClient.resetForTesting);

      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final FeedCacheLocalDataSource feedCache = FeedCacheLocalDataSource(
        store: DurableJsonStore('feed_cache', directory: Directory(path.join(dir.path, 'fc'))),
      );
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final _MockFavouriteWallsRepo favRepo = _MockFavouriteWallsRepo();
      when(
        () => favRepo.fetchFavourites(userId: any(named: 'userId')),
      ).thenAnswer((_) async => Result.success(const <FavouriteWallEntity>[]));

      final PersonalizedFeedRepositoryImpl repo = PersonalizedFeedRepositoryImpl(
        firestore,
        feedCache,
        settings,
        WallhavenWallpaperRepositoryImpl(feedCache),
        PexelsWallpaperRepositoryImpl(feedCache),
        blocks,
        favRepo,
        TasteSignalStore(settings),
        FeedImpressionStore(settings),
        offlineCatalog: OfflineWallpaperCatalog(
          store: DurableJsonStore('cat', directory: Directory(path.join(dir.path, 'cat'))),
          blockedUids: () => KnownBlockedCreators(const <String>{}),
        ),
      );

      final Stopwatch sw = Stopwatch()..start();
      final Result<PersonalizedFeedPage> page = await repo.fetch(
        const FetchPersonalizedFeedRequest(
          page: 1,
          refresh: true,
          seenKeys: <String>[],
          existingItems: <FeedItemEntity>[],
        ),
      );
      sw.stop();
      expect(page.isSuccess, isTrue);
      expect(page.data!.items, hasLength(24));

      final int pexelsPerPageTotal = requestedUris
          .where((u) => u.host == 'api.pexels.com')
          .fold<int>(0, (sum, u) => sum + (int.tryParse(u.queryParameters['per_page'] ?? '0') ?? 0));
      print(
        '[HILLCLIMB M10] personalized_feed_p1: '
        'http_requests=${requestedUris.length} '
        'pexels_photos_requested=$pexelsPerPageTotal '
        'api_rx_bytes=$totalResponseBytes '
        'wall_ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)}',
      );
    });

    test('M11: Thumbnail HTTP connection pooling (20 concurrent fetches)', () async {
      final HttpOverrides? previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);
      await HttpOverrides.runWithHttpOverrides(() async {
        final Set<int> distinctClientPorts = <int>{};
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final Uint8List body = Uint8List(4096);
        server.listen((HttpRequest req) async {
          distinctClientPorts.add(req.connectionInfo!.remotePort);
          await Future<void>.delayed(const Duration(milliseconds: 5));
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentLength = body.length
            ..add(body);
          await req.response.close();
        });

        final http.Client client = PrismImageFileService.createHttpClient();
        addTearDown(client.close);
        final LegacyThumbnailFileService svc = LegacyThumbnailFileService(httpClient: client);

        final Stopwatch sw = Stopwatch()..start();
        await Future.wait(
          List<Future<void>>.generate(20, (int i) async {
            final resp = await svc.get('http://127.0.0.1:${server.port}/thumb_$i.jpg');
            await resp.content.drain<void>();
          }),
        );
        sw.stop();

        print(
          '[HILLCLIMB M11] thumb_pool_20_concurrent: '
          'tcp_connections_opened=${distinctClientPorts.length} '
          'wall_ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)}',
        );
      }, _PassThroughHttpOverrides());
    });

    testWidgets('M12: 3-column grid scroll frame build time (30 tiles x 25 scroll frames)', (tester) async {
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final FavoritesLocalDataSource favs = FavoritesLocalDataSource(InMemoryLocalStore());
      getIt
        ..registerSingleton<SettingsLocalDataSource>(settings)
        ..registerSingleton<FavoritesLocalDataSource>(favs);
      addTearDown(() async {
        AnalyticsRuntime.reset();
        await getIt.reset();
      });

      final _MockFavouriteWallsBloc favBloc = _MockFavouriteWallsBloc();
      whenListen(favBloc, const Stream<FavouriteWallsState>.empty(), initialState: FavouriteWallsState.initial());
      addTearDown(favBloc.close);

      final List<FeedItemEntity> items = <FeedItemEntity>[for (int i = 0; i < 60; i++) _samplePrismItem(i)];
      final ScrollController scroll = ScrollController();
      addTearDown(scroll.dispose);
      final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'bench-scroll');

      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<FavouriteWallsBloc>.value(
            value: favBloc,
            child: Scaffold(
              body: WallpaperImpressionScope(
                session: session,
                child: CustomScrollView(
                  controller: scroll,
                  slivers: <Widget>[
                    SliverGrid(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        childAspectRatio: 0.5,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => FeedWallTile(
                          item: items[index],
                          index: index,
                          crossAxisCount: 3,
                          memCacheHeight: 780,
                          feed: items,
                        ),
                        childCount: items.length,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final List<int> frameUs = <int>[];
      const int scrollFrames = 25;
      for (int f = 1; f <= scrollFrames; f++) {
        final Stopwatch sw = Stopwatch()..start();
        scroll.jumpTo(f * 60.0);
        await tester.pump(const Duration(milliseconds: 16));
        sw.stop();
        frameUs.add(sw.elapsedMicroseconds);
      }
      final List<int> sorted = List<int>.of(frameUs)..sort();
      final int p50 = sorted[sorted.length ~/ 2];
      final int p90 = sorted[((sorted.length - 1) * 0.9).round()];
      final int totalUs = frameUs.fold<int>(0, (a, b) => a + b);

      // Tear down widget cleanly before timers expire.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      print(
        '[HILLCLIMB M12] grid_scroll_25_frames: '
        'total_ms=${(totalUs / 1000).toStringAsFixed(2)} '
        'p50_us=$p50 '
        'p90_us=$p90',
      );
    });
  });
}
