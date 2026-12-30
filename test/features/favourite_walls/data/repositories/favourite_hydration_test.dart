import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/data/hydrate_prism_favourites.dart';
import 'package:Prism/features/favourite_walls/data/repositories/favourite_walls_repository_impl.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_detail_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_feed_cache_local_data_source.dart';
import '../../../../support/fake_firestore_client.dart';
import '../../../../support/fake_user_block_repository.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../support/fav_fixtures.dart';
import '../../support/guest_store_fixture.dart';

class _MemoryStore extends DurableJsonStore {
  _MemoryStore() : super('hydration');
  final records = <String, Map<String, Object?>>{};

  @override
  Future<Map<String, Object?>?> read(String key) async => records[key];
  @override
  Future<void> write(String key, Map<String, Object?> value) async => records[key] = value;
  @override
  Future<Map<String, Map<String, Object?>>> readAll() async => Map.of(records);
  @override
  Future<void> delete(String key) async => records.remove(key);
}

class _Firestore extends FakeFirestoreClient {
  List<FavouriteWallEntity> walls = <FavouriteWallEntity>[];
  bool offline = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    querySpecs.add(spec);
    if (offline) throw StateError('offline');
    return walls.map((wall) => map(favouriteWallToDoc(wall), wall.id)).toList();
  }
}

class _Canonical extends Fake implements PrismWallpaperRepository {
  final calls = <String>[];
  Future<Result<PrismWallpaper?>> Function(String) lookup = (_) async => Result.success(null);

  @override
  Future<Result<PrismWallpaper?>> fetchCanonicalById(String id) {
    calls.add(id);
    return lookup(id);
  }
}

PrismWallpaper _current(String id, String collection) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    fullUrl: 'https://example.com/current.jpg',
    thumbnailUrl: 'https://example.com/current-thumb.jpg',
    authorName: 'Current creator',
    category: 'Current category',
  ),
  collections: <String>[collection],
  firestoreDocumentId: 'canonical-doc',
);

void main() {
  late _Firestore firestore;
  late _Canonical canonical;
  late FavoritesLocalDataSource local;

  setUp(() {
    firestore = _Firestore();
    canonical = _Canonical();
    local = FavoritesLocalDataSource(InMemoryLocalStore(), durableStore: _MemoryStore());
  });

  test('first fetch hydrates canonical metadata and reuses session cache on repeat fetches', () async {
    final savedAt = DateTime.utc(2025, 3, 4);
    final DateTime pinnedAt = DateTime.utc(2025, 4, 5);
    firestore.walls = <FavouriteWallEntity>[prismFav('remote', favouritedAt: savedAt).withPinnedAt(pinnedAt)];
    var collection = 'premium';
    canonical.lookup = (id) async => Result.success(_current(id, collection));
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);

    final first = (await repository.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;
    expect(first.id, 'remote');
    expect(first.favouritedAt, savedAt);
    expect(first.pinnedAt, pinnedAt);
    expect(first.syncStatus, FavouriteSyncStatus.synced);
    expect(first.wallpaper.collections, <String>['premium']);
    expect(first.wallpaper.firestoreDocumentId, 'canonical-doc');
    expect(first.authorName, 'Current creator');
    expect(first.category, 'Current category');

    collection = 'free';
    final second = (await repository.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;
    expect(second.wallpaper.collections, <String>['premium']);
    expect(canonical.calls, <String>['remote']);

    // A fresh session re-hydrates and picks up updated canonical metadata.
    final nextSession = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final refreshed = (await nextSession.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;
    expect(refreshed.wallpaper.collections, <String>['free']);
    expect(canonical.calls, <String>['remote', 'remote']);
    expect(firestore.writes, isEmpty);
  });

  test('missing, failed and throwing canonical reads keep saved membership and thumbnail', () async {
    firestore.walls = <FavouriteWallEntity>[prismFav('missing'), prismFav('failure'), prismFav('throws')];
    canonical.lookup = (id) async {
      if (id == 'throws') throw StateError('offline');
      if (id == 'failure') return Result.error(const ServerFailure('offline'));
      return Result.success(null);
    };
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final result = await repository.fetchFavourites(userId: 'user');
    expect(result.data!.map((wall) => wall.id), unorderedEquals(<String>['missing', 'failure', 'throws']));
    for (final wall in result.data!) {
      expect(wall.thumbnailUrl, 'https://example.com/${wall.id}-thumb.jpg');
    }
    expect(await local.readWallSnapshot('user'), hasLength(3));
    expect(firestore.writes, isEmpty);
  });

  test('an existing collection becoming premium changes classification after config refresh', () async {
    firestore.walls = <FavouriteWallEntity>[prismFav('remote')];
    canonical.lookup = (id) async => Result.success(_current(id, 'collection'));
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final favourite = (await repository.fetchFavourites(userId: 'user')).data!.single;

    expect(isPremiumFeedItem(favourite.toFeedItem(), <String>[]), isFalse);
    expect(isPremiumFeedItem(favourite.toFeedItem(), <String>['collection']), isTrue);
  });

  test('a protected canonical wall without a public original remains a favourite preview', () async {
    firestore.walls = <FavouriteWallEntity>[prismFav('remote')];
    canonical.lookup = (id) async => Result.success(
      PrismWallpaper(
        core: WallpaperCore(
          id: id,
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/protected-thumb.jpg',
        ),
        collections: <String>['premium'],
      ),
    );
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final wall = (await repository.fetchFavourites(userId: 'user')).data!.single;

    expect(wall.id, 'remote');
    expect(wall.fullUrl, isEmpty);
    expect(wall.thumbnailUrl, 'https://example.com/protected-thumb.jpg');
    expect(isPremiumFeedItem(wall.toFeedItem(), <String>['premium']), isTrue);
  });

  test('guest Prism favourites hydrate but starters and external sources do not', () async {
    final guest = memoryGuestStore();
    for (final wall in <FavouriteWallEntity>[
      prismFav('remote'),
      prismFav('starter-sunset'),
      wallhavenFav('external'),
      pexelsFav('pexels'),
    ]) {
      await guest.put(wall.id, favouriteWallToDoc(wall));
    }
    canonical.lookup = (id) async => Result.success(_current(id, 'premium'));
    final repository = FavouriteWallsRepositoryImpl(firestore, local, guest, canonical);
    final result = await repository.fetchFavourites(userId: '');
    expect(result.data, hasLength(4));
    expect(canonical.calls, <String>['remote']);
    expect(
      result.data!.whereType<PrismFavouriteWall>().firstWhere((wall) => wall.id == 'remote').wallpaper.collections,
      <String>['premium'],
    );
    expect(firestore.writes, isEmpty);
  });

  test('pending additions hydrate after optimistic merge and preserve sync state', () async {
    final wall = prismFav('pending', favouritedAt: DateTime.utc(2025));
    await local.createFavouriteOperation('user', wall.id, desired: true, wall: favouriteWallToDoc(wall));
    canonical.lookup = (id) async => Result.success(_current(id, 'premium'));
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final result = (await repository.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;
    expect(result.syncStatus, FavouriteSyncStatus.pending);
    expect(result.favouritedAt, wall.favouritedAt);
    expect(result.wallpaper.collections, <String>['premium']);
  });

  test('offline fallback returns saved membership immediately without waiting on remote hydration', () async {
    await local.updateWallSnapshot('user', (_) => <FavouriteWallEntity>[prismFav('cached')]);
    firestore.offline = true;
    canonical.lookup = (id) => Completer<Result<PrismWallpaper?>>().future;
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final result = (await repository.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;
    expect(result.id, 'cached');
    expect(canonical.calls, isEmpty, reason: 'offline catch path must pass fetchMissing: false to avoid 8s hang');
  });

  test('the saved copy of a hydrated wall keeps its price, streak lock and AI mark', () async {
    firestore.walls = <FavouriteWallEntity>[prismFav('paid')];
    canonical.lookup = (id) async => Result.success(
      PrismWallpaper(
        core: _current(id, 'premium').core,
        collections: const <String>['premium'],
        title: 'Dunes',
        review: true,
        firestoreDocumentId: 'canonical-doc',
        isStreakExclusive: true,
        requiredStreakDays: 7,
        streakShopCoinCost: 50,
        creatorPrice: 40,
        isAiGenerated: true,
        variantGroupId: 'group',
      ),
    );
    await FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical).fetchFavourites(userId: 'user');
    await pumpEventQueue();

    final restarted = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final wall = (await restarted.fetchFavourites(userId: 'user')).data!.single as PrismFavouriteWall;

    expect(canonical.calls, <String>['paid'], reason: 'the saved copy answers the second open');
    expect(wall.wallpaper.creatorPrice, 40);
    expect(wall.wallpaper.isStreakExclusive, isTrue);
    expect(wall.wallpaper.requiredStreakDays, 7);
    expect(wall.wallpaper.streakShopCoinCost, 50);
    expect(wall.wallpaper.isAiGenerated, isTrue);
    expect(wall.wallpaper.title, 'Dunes');
    expect(wall.wallpaper.variantGroupId, 'group');
  });

  test('persisted canonical hydration skips already-hydrated walls on cold start and hydrates only deltas', () async {
    final saved = PrismWallpaper(
      core: const WallpaperCore(
        id: 'existing',
        source: WallpaperSource.prism,
        fullUrl: 'https://example.com/existing.jpg',
        thumbnailUrl: 'https://example.com/existing-canonical-thumb.jpg',
        authorUid: 'creator-1',
      ),
      collections: const <String>['premium'],
      review: true,
      firestoreDocumentId: 'canonical-doc-existing',
    );
    final delta = PrismWallpaper(
      core: const WallpaperCore(
        id: 'delta',
        source: WallpaperSource.prism,
        fullUrl: 'https://example.com/delta.jpg',
        thumbnailUrl: 'https://example.com/delta-canonical-thumb.jpg',
        authorUid: 'creator-2',
      ),
      collections: const <String>['free'],
      review: true,
      firestoreDocumentId: 'canonical-doc-delta',
    );
    firestore.walls = <FavouriteWallEntity>[prismFav('existing')];
    canonical.lookup = (id) async => Result.success(id == 'existing' ? saved : delta);

    final firstSession = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final firstResult = await firstSession.fetchFavourites(userId: 'user');
    expect(firstResult.isSuccess, isTrue);
    await pumpEventQueue();
    expect(canonical.calls, <String>['existing']);

    // Cold restart with a new favourite added: only 'delta' should be hydrated.
    firestore.walls = <FavouriteWallEntity>[prismFav('existing'), prismFav('delta')];
    final coldStartSession = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    final secondResult = await coldStartSession.fetchFavourites(userId: 'user');
    expect(secondResult.isSuccess, isTrue);
    expect(canonical.calls, <String>['existing', 'delta']);
    final PrismFavouriteWall existingAfterRestart = secondResult.data!.whereType<PrismFavouriteWall>().firstWhere(
      (w) => w.id == 'existing',
    );
    expect(existingAfterRestart.wallpaper.firestoreDocumentId, 'canonical-doc-existing');
    expect(existingAfterRestart.wallpaper.review, isTrue);
    expect(existingAfterRestart.thumbnailUrl, 'https://example.com/existing-canonical-thumb.jpg');
  });

  test('a pending removal is not restored by canonical hydration', () async {
    final wall = prismFav('removed');
    firestore.walls = <FavouriteWallEntity>[wall];
    await local.createFavouriteOperation('user', wall.id, desired: false, wall: favouriteWallToDoc(wall));
    canonical.lookup = (id) async => Result.success(_current(id, 'premium'));
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    expect((await repository.fetchFavourites(userId: 'user')).data, isEmpty);
    expect(canonical.calls, isEmpty);
  });

  testWidgets('offline hydration bounds concurrency and total wait for a large library', (tester) async {
    firestore.walls = List.generate(40, (index) => prismFav('wall-$index'));
    canonical.lookup = (_) => Completer<Result<PrismWallpaper?>>().future;
    final repository = FavouriteWallsRepositoryImpl(firestore, local, unusedGuestStore(), canonical);
    List<FavouriteWallEntity>? result;
    repository.fetchFavourites(userId: 'user').then((value) => result = value.data);
    await tester.pump();
    expect(canonical.calls, hasLength(4));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 8));
    expect(result, hasLength(40));
    expect(canonical.calls, hasLength(4));
  });

  test('hydrating 65 Prism favourites performs at most 3 batched whereIn(30) queries', () async {
    final wallsById = <String, Map<String, dynamic>>{
      for (int i = 1; i <= 65; i++)
        'wall-$i': <String, dynamic>{
          'id': 'wall-$i',
          'wallpaper_url': '',
          'originalProtected': true,
          'wallpaper_thumb': 'https://example.com/canonical-thumb-$i.jpg',
          'review': true,
          'collections': <String>['premium'],
          'by': 'Creator $i',
        },
    };
    final batchFirestore = FakeFirestoreClient(
      onQuery: (spec) {
        if (spec.collection != FirebaseCollections.walls) return const <FakeDocRow>[];
        final idFilter = spec.filters.singleWhere((f) => f.field == 'id');
        final List<Object?> ids = idFilter.value! as List<Object?>;
        return <FakeDocRow>[
          for (final Object? id in ids)
            if (wallsById[id] case final Map<String, dynamic> data) (id: 'doc-$id', data: data),
        ];
      },
    );
    final prismRepo = PrismWallpaperRepositoryImpl(
      batchFirestore,
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final cache = PrismFavouriteHydrationCache();
    final favourites = List<FavouriteWallEntity>.generate(65, (int i) => prismFav('wall-${i + 1}'));

    final hydrated = await hydratePrismFavourites(favourites, prismRepo, cache: cache);

    expect(hydrated, hasLength(65));
    for (int i = 0; i < 65; i++) {
      final wall = hydrated[i] as PrismFavouriteWall;
      expect(wall.wallpaper.collections, <String>['premium']);
      expect(wall.wallpaper.firestoreDocumentId, 'doc-wall-${i + 1}');
      expect(wall.thumbnailUrl, 'https://example.com/canonical-thumb-${i + 1}.jpg');
    }
    expect(batchFirestore.querySpecs, hasLength(3));
    for (final spec in batchFirestore.querySpecs) {
      expect(spec.cachePolicy, FirestoreCachePolicy.serverOnly);
      final idFilter = spec.filters.singleWhere((f) => f.field == 'id');
      expect(idFilter.op, FirestoreFilterOp.whereIn);
      expect((idFilter.value! as List<Object?>).length, lessThanOrEqualTo(30));
    }

    // Re-hydrating the same 65 walls hits the session cache with 0 Firestore queries.
    final secondPass = await hydratePrismFavourites(favourites, prismRepo, cache: cache);
    expect(secondPass, hasLength(65));
    expect((secondPass.first as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect(batchFirestore.querySpecs, hasLength(3));
  });

  test('already-canonical Prism favourites skip network hydration and seed the cache', () async {
    final batchFirestore = FakeFirestoreClient();
    final prismRepo = PrismWallpaperRepositoryImpl(
      batchFirestore,
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final cache = PrismFavouriteHydrationCache();
    const alreadyCanonical = PrismFavouriteWall(
      id: 'wall-1',
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: 'wall-1',
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/canonical-thumb.jpg',
        ),
        review: true,
        collections: <String>['premium'],
        firestoreDocumentId: 'walls-doc-1',
      ),
    );

    final hydrated = await hydratePrismFavourites(<FavouriteWallEntity>[alreadyCanonical], prismRepo, cache: cache);

    expect(hydrated.single.id, 'wall-1');
    expect(batchFirestore.querySpecs, isEmpty);
    expect(cache.contains('wall-1'), isTrue);
  });

  test('confirmed misses are cached while transient lookup errors retry on the next pass', () async {
    var offline = true;
    final batchFirestore = FakeFirestoreClient(
      onQuery: (spec) {
        if (offline) throw StateError('offline');
        return <FakeDocRow>[
          (
            id: 'doc-found',
            data: <String, dynamic>{
              'id': 'found',
              'wallpaper_url': '',
              'originalProtected': true,
              'wallpaper_thumb': 'https://example.com/found-thumb.jpg',
              'review': true,
              'collections': <String>['premium'],
            },
          ),
        ];
      },
    );
    final prismRepo = PrismWallpaperRepositoryImpl(
      batchFirestore,
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final cache = PrismFavouriteHydrationCache();
    final favourites = <FavouriteWallEntity>[prismFav('found'), prismFav('deleted')];

    // Offline attempt fails: neither ID is cached.
    final offlineResult = await hydratePrismFavourites(favourites, prismRepo, cache: cache);
    expect(offlineResult, hasLength(2));
    expect(cache.contains('found'), isFalse);
    expect(cache.contains('deleted'), isFalse);

    // Online retry succeeds: found is hydrated, deleted is cached as confirmed miss.
    offline = false;
    final onlineResult = await hydratePrismFavourites(favourites, prismRepo, cache: cache);
    expect((onlineResult[0] as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect(onlineResult[1].thumbnailUrl, 'https://example.com/deleted-thumb.jpg');
    expect(cache.contains('found'), isTrue);
    expect(cache.contains('deleted'), isTrue);
    final queriesAfterOnline = batchFirestore.querySpecs.length;

    // Subsequent pass performs 0 queries for both found and confirmed-missing IDs.
    await hydratePrismFavourites(favourites, prismRepo, cache: cache);
    expect(batchFirestore.querySpecs.length, queriesAfterOnline);
  });

  test('an offline SDK cache read is never cached as a permanent miss', () async {
    // Offline: the SDK cache answers non-server reads with nothing, while server reads fail.
    final batchFirestore = FakeFirestoreClient(
      onQuery: (spec) {
        if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw StateError('offline');
        return const <FakeDocRow>[];
      },
    );
    final prismRepo = PrismWallpaperRepositoryImpl(
      batchFirestore,
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final cache = PrismFavouriteHydrationCache();

    final hydrated = await hydratePrismFavourites(<FavouriteWallEntity>[prismFav('wall-1')], prismRepo, cache: cache);

    expect(hydrated.single.id, 'wall-1');
    expect(cache.contains('wall-1'), isFalse);
  });

  test('hydration cache entries expire after 30 minutes', () {
    DateTime now = DateTime.utc(2026, 12, 11, 12);
    final cache = PrismFavouriteHydrationCache(clock: () => now);
    cache.putIfAbsent('missing', null);

    now = now.add(const Duration(minutes: 29));
    expect(cache.contains('missing'), isTrue);

    now = now.add(const Duration(minutes: 2));
    expect(cache.contains('missing'), isFalse);
    expect(cache['missing'], isNull);
  });
}
