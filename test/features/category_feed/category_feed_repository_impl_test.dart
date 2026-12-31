import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/categories/category_catalog.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/data/repositories/category_feed_repository_impl.dart';
import 'package:Prism/features/category_feed/domain/entities/category_entity.dart';
import 'package:Prism/features/category_feed/domain/entities/category_feed_page.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';

class _MockPrism extends Mock implements PrismWallpaperRepository {}

class _MockWallhaven extends Mock implements WallhavenWallpaperRepository {}

class _MockPexels extends Mock implements PexelsWallpaperRepository {}

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

class _ThrowingFeedCache extends FakeFeedCacheLocalDataSource {
  @override
  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) => Future<void>.error(StateError('cache unavailable'));
}

class _DelayedReadCache extends FakeFeedCacheLocalDataSource {
  bool hold = false;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async {
    final snapshot = await super.read(source: source, scope: scope);
    if (hold) {
      hold = false;
      started.complete();
      await release.future;
    }
    return snapshot;
  }
}

const CategoryEntity _cyberpunk = CategoryEntity(
  name: 'Cyberpunk',
  source: WallpaperSource.wallhaven,
  searchType: CategorySearchType.search,
  image: '',
  image2: '',
);

WallhavenWallpaper _wall(String id, {String? email}) => WallhavenWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.wallhaven,
    fullUrl: 'https://w/$id.jpg',
    thumbnailUrl: 't',
    authorEmail: email,
  ),
);

class _DelayedUserBlockRepository extends FakeUserBlockRepository {
  _DelayedUserBlockRepository() : super.pending();

  final Completer<BlockedCreators> snapshot = Completer<BlockedCreators>();
  final Completer<void> initialLoadRequested = Completer<void>();

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    if (!initialLoadRequested.isCompleted) initialLoadRequested.complete();
    return snapshot.future;
  }
}

void main() {
  late _MockWallhaven wallhaven;
  late FakeFeedCacheLocalDataSource cache;
  late InMemoryLocalStore store;
  late CategoryFeedRepositoryImpl repository;
  bool offline = false;

  setUp(() {
    wallhaven = _MockWallhaven();
    cache = FakeFeedCacheLocalDataSource();
    store = InMemoryLocalStore();
    offline = false;
    when(() => wallhaven.hasMoreForCategory(any(), paginationKey: any(named: 'paginationKey'))).thenReturn(true);
    when(
      () => wallhaven.fetchFeed(
        categoryName: any(named: 'categoryName'),
        refresh: any(named: 'refresh'),
        categories: any(named: 'categories'),
        purity: any(named: 'purity'),
      ),
    ).thenAnswer(
      (_) async => offline
          ? Result.error<List<WallhavenWallpaper>>(const ServerFailure('503'))
          : Result.success(<WallhavenWallpaper>[_wall('a')]),
    );
    repository = CategoryFeedRepositoryImpl(
      SettingsLocalDataSource(store),
      cache,
      _MockPrism(),
      wallhaven,
      _MockPexels(),
    );
  });

  test('each successful page extends the snapshot while a refresh replaces it', () async {
    var page = 0;
    when(
      () => wallhaven.fetchFeed(
        categoryName: any(named: 'categoryName'),
        refresh: any(named: 'refresh'),
        categories: any(named: 'categories'),
        purity: any(named: 'purity'),
      ),
    ).thenAnswer((_) async => Result.success(<WallhavenWallpaper>[_wall('wall-${++page}')]));

    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: false);
    final FeedSnapshot firstPage = cache.snapshots.values.single;
    expect(((firstPage.payload! as Map)['items'] as List), hasLength(1));

    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: false);
    final FeedSnapshot secondPage = cache.snapshots.values.single;
    expect(secondPage, isNot(same(firstPage)));
    expect(((secondPage.payload! as Map)['items'] as List), hasLength(2));

    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    expect(cache.snapshots, hasLength(1));
    expect(((cache.snapshots.values.single.payload! as Map)['items'] as List), hasLength(1));
  });

  test('an old category append cannot overwrite refresh after its cache read', () async {
    final delayedCache = _DelayedReadCache();
    final repo = CategoryFeedRepositoryImpl(
      SettingsLocalDataSource(store),
      delayedCache,
      _MockPrism(),
      wallhaven,
      _MockPexels(),
    );
    int calls = 0;
    when(
      () => wallhaven.fetchFeed(
        categoryName: any(named: 'categoryName'),
        refresh: any(named: 'refresh'),
        categories: any(named: 'categories'),
        purity: any(named: 'purity'),
      ),
    ).thenAnswer((_) async => Result.success(<WallhavenWallpaper>[_wall('wall-${++calls}')]));
    await repo.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    delayedCache.hold = true;
    final old = repo.fetchCategoryFeed(category: _cyberpunk, refresh: false);
    await delayedCache.started.future;
    await repo.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    delayedCache.release.complete();
    await old;
    final items = (delayedCache.snapshots.values.single.payload! as Map)['items'] as List;
    expect(items.map((item) => decodeFeedItem(Map<String, dynamic>.from(item as Map))!.id), <String>['wall-3']);
  });

  test('a successful provider page is returned when local cache persistence fails', () async {
    final repositoryWithBrokenCache = CategoryFeedRepositoryImpl(
      SettingsLocalDataSource(store),
      _ThrowingFeedCache(),
      _MockPrism(),
      wallhaven,
      _MockPexels(),
    );

    final result = await repositoryWithBrokenCache.fetchCategoryFeed(category: _cyberpunk, refresh: true);

    expect(result.data?.items.single.id, 'a');
  });

  test('a failed fetch-more is an error even when a snapshot exists', () async {
    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    offline = true;

    final more = await repository.fetchCategoryFeed(category: _cyberpunk, refresh: false);
    final refreshed = await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);

    expect(more.isFailure, isTrue);
    expect(refreshed.data!.items.map((item) => item.id), <String>['a']);
  });

  test('a cached category snapshot waits for the current block list and filters blocked creators', () async {
    final _DelayedUserBlockRepository blocks = _DelayedUserBlockRepository();
    getIt.registerSingleton<UserBlockRepository>(blocks);
    addTearDown(getIt.reset);
    cache.snapshots['category/wallhaven.search.cyberpunk.100.100.portrait'] = FeedSnapshot(
      payload: <String, Object?>{
        'items': <Map<String, Object?>>[
          encodeFeedItem(
            PrismFeedItem(
              id: 'blocked',
              wallpaper: PrismWallpaper(
                core: WallpaperCore(
                  id: 'blocked',
                  source: WallpaperSource.prism,
                  fullUrl: 'https://prism.test/blocked.jpg',
                  thumbnailUrl: 'https://prism.test/blocked-thumb.jpg',
                  authorUid: 'blocked-uid',
                ),
              ),
            ),
          ),
        ],
        'hasMore': false,
      },
      cachedAtUtc: DateTime.now().toUtc(),
      ttlHours: 6,
    );
    offline = true;

    final Future<Result<CategoryFeedPage>> pending = repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    var completed = false;
    pending.then((_) => completed = true);
    await blocks.initialLoadRequested.future;
    expect(completed, isFalse);
    blocks.snapshot.complete(KnownBlockedCreators(<String>{'blocked-uid'}));

    expect((await pending).isFailure, isTrue);
  });

  test('an unknown block list drops cached Prism creators and keeps cached Wallhaven items', () async {
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    getIt.registerSingleton<UserBlockRepository>(blocks);
    addTearDown(getIt.reset);
    cache.snapshots['category/wallhaven.search.cyberpunk.100.100.portrait'] = FeedSnapshot(
      payload: <String, Object?>{
        'items': <Map<String, Object?>>[
          encodeFeedItem(
            PrismFeedItem(
              id: 'blocked',
              wallpaper: PrismWallpaper(
                core: WallpaperCore(
                  id: 'blocked',
                  source: WallpaperSource.prism,
                  fullUrl: 'https://prism.test/blocked.jpg',
                  thumbnailUrl: 'https://prism.test/blocked-thumb.jpg',
                  authorUid: 'blocked-uid',
                ),
              ),
            ),
          ),
          encodeFeedItem(WallhavenFeedItem(id: 'wh', wallpaper: _wall('wh'))),
        ],
        'hasMore': false,
      },
      cachedAtUtc: DateTime.now().toUtc(),
      ttlHours: 6,
    );
    offline = true;

    final Result<CategoryFeedPage> result = await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);

    expect(result.data!.items.map((item) => item.id), <String>['wh']);
  });

  test('the snapshot scope changes with the Wallhaven categories and purity filters', () async {
    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    await SettingsLocalDataSource(store).set('WHcategories', 110);
    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
    await SettingsLocalDataSource(store).set('WHpurity', 110);
    await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);

    expect(cache.snapshots.keys, hasLength(3));
    offline = true;
    await SettingsLocalDataSource(store).set('WHcategories', 111);
    expect(
      (await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true)).isFailure,
      isTrue,
      reason: 'a snapshot saved under other filters must not be served',
    );
  });

  group('Prism-first categories', () {
    late _MockPrism prism;
    const CategoryEntity nature = CategoryEntity(
      name: 'Nature',
      source: WallpaperSource.wallhaven,
      searchType: CategorySearchType.search,
      image: '',
      image2: '',
      hasPrismWalls: true,
    );

    PrismWallpaper prismWall(String id, {String? url, List<String>? tags, bool ai = false}) => PrismWallpaper(
      core: WallpaperCore(
        id: id,
        source: WallpaperSource.prism,
        fullUrl: url ?? 'https://prism.test/$id.jpg',
        thumbnailUrl: 't',
      ),
      tags: tags,
      isAiGenerated: ai,
    );

    setUp(() {
      prism = _MockPrism();
      repository = CategoryFeedRepositoryImpl(SettingsLocalDataSource(store), cache, prism, wallhaven, _MockPexels());
    });

    test('the first page starts with Prism walls, then the provider walls', () async {
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1'), prismWall('p2')]));

      final result = await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(result.data!.items.map((item) => item.id), <String>['p1', 'p2', 'a']);
      expect(result.data!.items.take(2).every((item) => item is PrismFeedItem), isTrue);
      expect(result.data!.hasMore, isTrue);
    });

    test('an unknown block list does not overwrite the saved category page', () async {
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      addTearDown(getIt.reset);
      final FeedSnapshot saved = FeedSnapshot(
        payload: <String, Object?>{
          'items': <Map<String, Object?>>[encodeFeedItem(WallhavenFeedItem(id: 'saved', wallpaper: _wall('saved')))],
        },
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 6,
      );
      cache.snapshots['category/wallhaven.search.nature.100.100.portrait'] = saved;
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1')]));

      await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(cache.snapshots['category/wallhaven.search.nature.100.100.portrait'], same(saved));
    });

    test('a page started while blocks are unknown cannot overwrite the cache after recovery', () async {
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      addTearDown(getIt.reset);
      final FeedSnapshot saved = FeedSnapshot(
        payload: <String, Object?>{
          'items': <Map<String, Object?>>[encodeFeedItem(WallhavenFeedItem(id: 'saved', wallpaper: _wall('saved')))],
        },
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 6,
      );
      cache.snapshots['category/wallhaven.search.nature.100.100.portrait'] = saved;
      final Completer<Result<List<PrismWallpaper>>> pendingPrism = Completer<Result<List<PrismWallpaper>>>();
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) => pendingPrism.future);

      final Future<Result<CategoryFeedPage>> result = repository.fetchCategoryFeed(category: nature, refresh: true);
      await Future<void>.delayed(Duration.zero);
      blocks.completeInitial(<String>{});
      pendingPrism.complete(Result.success(<PrismWallpaper>[prismWall('p1')]));
      await result;

      expect(cache.snapshots['category/wallhaven.search.nature.100.100.portrait'], same(saved));
    });

    test('load-more waits for a background page one, which resets the provider cursor', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) async => Result.success(<PrismWallpaper>[]));
      await repository.fetchCategoryFeed(category: nature, refresh: true);
      final String key = cache.snapshots.keys.single;
      final FeedSnapshot initial = cache.snapshots[key]!;
      cache.snapshots[key] = FeedSnapshot(
        payload: initial.payload,
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        ttlHours: initial.ttlHours,
      );
      final pageOne = Completer<Result<List<WallhavenWallpaper>>>();
      final List<String> order = <String>[];
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: true, categories: 100, purity: 100),
      ).thenAnswer((_) => pageOne.future.whenComplete(() => order.add('page-1')));
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: false, categories: 100, purity: 100),
      ).thenAnswer((_) async {
        order.add('page-2');
        return Result.success(<WallhavenWallpaper>[_wall('page-2')]);
      });

      await repository.fetchCategoryFeed(category: nature, refresh: true, preferCache: true);
      final more = repository.fetchCategoryFeed(category: nature, refresh: false);
      await pumpEventQueue();
      expect(order, isEmpty);
      pageOne.complete(Result.success(<WallhavenWallpaper>[_wall('a')]));
      expect((await more).data?.items.single.id, 'page-2');
      expect(order, <String>['page-1', 'page-2']);
    });

    test('a refresh that starts while load-more waits for page one cancels the load-more', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) async => Result.success(<PrismWallpaper>[]));
      await repository.fetchCategoryFeed(category: nature, refresh: true);
      final String key = cache.snapshots.keys.single;
      final FeedSnapshot initial = cache.snapshots[key]!;
      cache.snapshots[key] = FeedSnapshot(
        payload: initial.payload,
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        ttlHours: initial.ttlHours,
      );
      final background = Completer<Result<List<WallhavenWallpaper>>>();
      final refreshed = Completer<Result<List<WallhavenWallpaper>>>();
      final pageOnes = <Completer<Result<List<WallhavenWallpaper>>>>[background, refreshed];
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: true, categories: 100, purity: 100),
      ).thenAnswer((_) => pageOnes.removeAt(0).future);

      await repository.fetchCategoryFeed(category: nature, refresh: true, preferCache: true);
      final more = repository.fetchCategoryFeed(category: nature, refresh: false);
      await pumpEventQueue();
      final refresh = repository.fetchCategoryFeed(category: nature, refresh: true);
      background.complete(Result.success(<WallhavenWallpaper>[_wall('a')]));

      expect((await more).isFailure, isTrue);
      verifyNever(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: false, categories: 100, purity: 100),
      );
      refreshed.complete(Result.success(<WallhavenWallpaper>[_wall('b')]));
      expect((await refresh).data?.items.single.id, 'b');
    });

    test('the saved age of page one counts toward the snapshot size limit', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) async => Result.success(<PrismWallpaper>[]));
      int bytes(Object? value) => utf8.encode(jsonEncode(value)).length;
      int itemBytes(String id) => bytes(encodeFeedItem(WallhavenFeedItem(id: id, wallpaper: _wall(id))));
      final int envelope = bytes(<String, Object?>{
        'cachedAtUtc': DateTime.utc(2026, 1, 1, 0, 0, 0, 1, 1).toIso8601String(),
        'ttlHours': 6,
        'payload': <String, Object?>{'items': const <Object?>[], 'hasMore': true},
      });
      // Page one and page two fill the limit, less than the size of the page one time.
      final String longId = 'a' * 1000;
      final int perChar = itemBytes('${longId}a') - itemBytes(longId);
      final int free = FeedCacheLocalDataSource.maxSnapshotBytes - envelope - 1 - itemBytes('page-2') - 20;
      final String pageOneId = 'a' * (1000 + (free - itemBytes(longId)) ~/ perChar);
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: true, categories: 100, purity: 100),
      ).thenAnswer((_) async => Result.success(<WallhavenWallpaper>[_wall(pageOneId)]));
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: false, categories: 100, purity: 100),
      ).thenAnswer((_) async => Result.success(<WallhavenWallpaper>[_wall('page-2')]));

      await repository.fetchCategoryFeed(category: nature, refresh: true);
      await repository.fetchCategoryFeed(category: nature, refresh: false);

      final FeedSnapshot saved = cache.snapshots.values.single;
      expect(
        bytes(<String, Object?>{
          'cachedAtUtc': saved.cachedAtUtc.toIso8601String(),
          'ttlHours': saved.ttlHours,
          'payload': saved.payload,
        }),
        lessThanOrEqualTo(FeedCacheLocalDataSource.maxSnapshotBytes),
      );
    });

    test('background revalidation does not discard a saved page from load-more', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) async => Result.success(<PrismWallpaper>[]));
      await repository.fetchCategoryFeed(category: nature, refresh: true);
      final String key = cache.snapshots.keys.single;
      final FeedSnapshot initial = cache.snapshots[key]!;
      cache.snapshots[key] = FeedSnapshot(
        payload: initial.payload,
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        ttlHours: initial.ttlHours,
      );
      final pendingPrism = Completer<Result<List<PrismWallpaper>>>();
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) => pendingPrism.future);
      when(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: false, categories: 100, purity: 100),
      ).thenAnswer((_) async => Result.success(<WallhavenWallpaper>[_wall('page-2')]));
      clearInteractions(wallhaven);

      final opened = await repository.fetchCategoryFeed(category: nature, refresh: true, preferCache: true);
      expect(opened.data?.isStale, isTrue);
      await pumpEventQueue();
      verify(
        () => wallhaven.fetchFeed(categoryName: nature.searchQuery, refresh: true, categories: 100, purity: 100),
      ).called(1);
      final next = await repository.fetchCategoryFeed(category: nature, refresh: false);
      expect(next.data?.items.single.id, 'page-2');

      pendingPrism.complete(Result.success(<PrismWallpaper>[prismWall('revalidated')]));
      await pumpEventQueue();

      final reopened = await repository.fetchCategoryFeed(category: nature, refresh: true, preferCache: true);
      expect(reopened.data?.items.map((item) => item.id), <String>['a', 'page-2']);
      expect(reopened.data?.isStale, isTrue, reason: 'page two must not make the old first page look new');
    });

    test('a wall that is in both lists shows once, in its Prism place', () async {
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1', url: 'https://w/A.jpg')]));

      final result = await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(result.data!.items.map((item) => item.id), <String>['p1']);
    });

    test('page 2 and later come from the provider only', () async {
      final result = await repository.fetchCategoryFeed(category: nature, refresh: false);

      expect(result.data!.items.map((item) => item.id), <String>['a']);
      verifyNever(
        () => prism.fetchByCategory(
          any(),
          startAfterDocId: any(named: 'startAfterDocId'),
          limit: any(named: 'limit'),
        ),
      );
    });

    test('a category without Prism walls never asks Prism', () async {
      await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);

      verifyNever(
        () => prism.fetchByCategory(
          any(),
          startAfterDocId: any(named: 'startAfterDocId'),
          limit: any(named: 'limit'),
        ),
      );
    });

    test('a Prism failure never fails the feed', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer((_) async => Result.error(const ServerFailure('x')));

      final result = await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(result.data!.items.map((item) => item.id), <String>['a']);
    });

    test('the snapshot keeps the Prism walls, so an offline start shows them first', () async {
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1')]));
      await repository.fetchCategoryFeed(category: nature, refresh: true);
      offline = true;

      final cached = await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(cached.data!.items.map((item) => item.id), <String>['p1', 'a']);
    });

    test('anime Prism walls stay out while the anime setting is off', () async {
      when(() => prism.fetchByCategory('Nature')).thenAnswer(
        (_) async => Result.success(<PrismWallpaper>[
          prismWall('p1', tags: <String>['Anime']),
          prismWall('p2', tags: <String>['Nature']),
        ]),
      );

      final hidden = await repository.fetchCategoryFeed(category: nature, refresh: true);
      expect(hidden.data!.items.map((item) => item.id), <String>['p2', 'a']);

      await SettingsLocalDataSource(store).set('WHcategories', 110);
      final shown = await repository.fetchCategoryFeed(category: nature, refresh: true);
      expect(shown.data!.items.map((item) => item.id), <String>['p1', 'p2', 'a']);
    });

    test('a snapshot saved while anime was on drops anime walls once it is off', () async {
      const CategoryEntity community = CategoryEntity(
        name: 'Community',
        source: WallpaperSource.prism,
        searchType: CategorySearchType.search,
        image: '',
        image2: '',
      );
      bool prismOffline = false;
      when(() => prism.hasMore).thenReturn(false);
      when(() => prism.fetchFeed(refresh: any(named: 'refresh'))).thenAnswer(
        (_) async => prismOffline
            ? Result.error<List<PrismWallpaper>>(const ServerFailure('503'))
            : Result.success(<PrismWallpaper>[
                prismWall('p1', tags: <String>['anime']),
                prismWall('p2'),
              ]),
      );
      await SettingsLocalDataSource(store).set('WHcategories', 110);
      await repository.fetchCategoryFeed(category: community, refresh: true);

      await SettingsLocalDataSource(store).set('WHcategories', 100);
      prismOffline = true;
      final cached = await repository.fetchCategoryFeed(category: community, refresh: true);

      expect(cached.data!.items.map((item) => item.id), <String>['p2']);
    });

    test('AI Prism walls stay out while the AI setting is off', () async {
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1', ai: true), prismWall('p2')]));

      final shown = await repository.fetchCategoryFeed(category: nature, refresh: true);
      expect(shown.data!.items.map((item) => item.id), <String>['p1', 'p2', 'a']);

      await AiContentFilter.setShowsAi(SettingsLocalDataSource(store), false);
      final hidden = await repository.fetchCategoryFeed(category: nature, refresh: true);
      expect(hidden.data!.items.map((item) => item.id), <String>['p2', 'a']);
    });

    test('a hidden AI Prism wall does not swallow the provider wall that shares its image URL', () async {
      when(
        () => prism.fetchByCategory('Nature'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[prismWall('p1', url: 'https://w/a.jpg', ai: true)]));
      await AiContentFilter.setShowsAi(SettingsLocalDataSource(store), false);

      final result = await repository.fetchCategoryFeed(category: nature, refresh: true);

      expect(result.data!.items.map((item) => item.id), <String>['a']);
    });

    test('a snapshot saved while AI was on drops AI walls once it is off', () async {
      const CategoryEntity community = CategoryEntity(
        name: 'Community',
        source: WallpaperSource.prism,
        searchType: CategorySearchType.search,
        image: '',
        image2: '',
      );
      bool prismOffline = false;
      when(() => prism.hasMore).thenReturn(false);
      when(() => prism.fetchFeed(refresh: any(named: 'refresh'))).thenAnswer(
        (_) async => prismOffline
            ? Result.error<List<PrismWallpaper>>(const ServerFailure('503'))
            : Result.success(<PrismWallpaper>[prismWall('p1', ai: true), prismWall('p2')]),
      );
      await repository.fetchCategoryFeed(category: community, refresh: true);
      prismOffline = true;

      final shown = await repository.fetchCategoryFeed(category: community, refresh: true);
      expect(shown.data!.items.map((item) => item.id), <String>['p1', 'p2']);

      await AiContentFilter.setShowsAi(SettingsLocalDataSource(store), false);
      final hidden = await repository.fetchCategoryFeed(category: community, refresh: true);
      expect(hidden.data!.items.map((item) => item.id), <String>['p2']);
    });

    test('getCategories marks the classifier names and adds an AMOLED tile', () async {
      final categories = (await repository.getCategories()).data!;

      expect(categories.firstWhere((category) => category.name == 'Nature').hasPrismWalls, isTrue);
      expect(categories.firstWhere((category) => category.name == 'Forest').hasPrismWalls, isFalse);
      expect(categories.where((category) => category.hasPrismWalls), hasLength(20));
      final amoled = categories.singleWhere((category) => category.name == 'AMOLED');
      expect(amoled.source, WallpaperSource.wallhaven);
      expect(amoled.image, startsWith('https://images.pexels.com/photos/'));
    });

    test('getCategories serves the Remote Config list', () async {
      final remoteConfig = _MockRemoteConfig();
      when(() => remoteConfig.getString(categoriesRemoteConfigKey)).thenReturn(
        '[{"name":"Diwali","source":"pexels","imageUrl":"https://img/d.jpg"},'
        '{"name":"Nature","source":"wallhaven","imageUrl":"https://img/n.jpg"}]',
      );
      CategoryCatalog.resolve(remoteConfig);
      addTearDown(CategoryCatalog.debugReset);

      final categories = (await repository.getCategories()).data!;

      expect(categories.map((category) => category.name), <String>['Diwali', 'Nature']);
      expect(categories.first.source, WallpaperSource.pexels);
      expect(categories.first.image2, 'https://img/d.jpg');
      expect(categories.first.hasPrismWalls, isFalse);
      expect(categories.last.hasPrismWalls, isTrue);
    });
  });

  group('Desktop category and provider queries', () {
    late _MockPrism prism;
    late _MockPexels pexels;

    const CategoryEntity desktop = CategoryEntity(
      name: 'Desktop',
      source: WallpaperSource.prism,
      searchType: CategorySearchType.desktop,
      image: '',
      image2: '',
    );

    PrismWallpaper desktopWall(int n, {bool ai = false, bool anime = false}) => PrismWallpaper(
      core: WallpaperCore(
        id: 'd$n',
        source: WallpaperSource.prism,
        fullUrl: 'https://prism.test/d$n.jpg',
        thumbnailUrl: 'https://prism.test/d$n-thumb.jpg',
      ),
      firestoreDocumentId: 'doc-d$n',
      isAiGenerated: ai,
      tags: anime ? <String>['anime'] : null,
    );

    setUp(() {
      prism = _MockPrism();
      pexels = _MockPexels();
      repository = CategoryFeedRepositoryImpl(SettingsLocalDataSource(store), cache, prism, wallhaven, pexels);
    });

    Future<bool> showsDesktop() async =>
        (await repository.getCategories()).data!.any((category) => category.searchType == CategorySearchType.desktop);

    void restartApp() =>
        repository = CategoryFeedRepositoryImpl(SettingsLocalDataSource(store), cache, prism, wallhaven, pexels);

    test('getCategories never waits for the desktop check', () async {
      when(() => prism.fetchDesktopCompanions()).thenAnswer((_) => Completer<Result<List<PrismWallpaper>>>().future);

      expect(await showsDesktop().timeout(const Duration(seconds: 1)), isTrue);
      expect(await showsDesktop(), isTrue);
      verify(() => prism.fetchDesktopCompanions()).called(1);
    });

    test('a check that finds 6 walls hides Desktop from then on, also after a restart', () async {
      when(
        () => prism.fetchDesktopCompanions(),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[for (int n = 1; n <= 6; n++) desktopWall(n)]));
      await showsDesktop();
      await pumpEventQueue();
      expect(await showsDesktop(), isFalse);

      restartApp();
      expect(await showsDesktop(), isFalse);

      when(
        () => prism.fetchDesktopCompanions(),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[for (int n = 1; n <= 12; n++) desktopWall(n)]));
      restartApp();
      await showsDesktop();
      await pumpEventQueue();
      expect(await showsDesktop(), isTrue);
    });

    test('a failed check keeps the last answer and runs again', () async {
      when(
        () => prism.fetchDesktopCompanions(),
      ).thenAnswer((_) async => Result.error<List<PrismWallpaper>>(const ServerFailure('x')));
      expect(await showsDesktop(), isTrue);
      await pumpEventQueue();
      when(() => prism.fetchDesktopCompanions()).thenThrow(StateError('x'));
      expect(await showsDesktop(), isTrue);
      await pumpEventQueue();
      expect(await showsDesktop(), isTrue);
      verify(() => prism.fetchDesktopCompanions()).called(3);
    });

    test('Desktop counts only walls visible under the AI and anime settings', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(store);
      for (final bool hideAi in <bool>[true, false]) {
        await AiContentFilter.setShowsAi(settings, !hideAi);
        await settings.set('WHcategories', hideAi ? 110 : 100);
        when(() => prism.fetchDesktopCompanions()).thenAnswer(
          (_) async => Result.success(<PrismWallpaper>[
            for (int n = 1; n <= 11; n++) desktopWall(n),
            for (int n = 12; n <= 24; n++) desktopWall(n, ai: hideAi, anime: !hideAi),
          ]),
        );
        expect(await showsDesktop(), !hideAi);
        await pumpEventQueue();
        expect(await showsDesktop(), isFalse);
      }
    });

    test('a Pexels category searches its query, not its name', () async {
      const CategoryEntity pastel = CategoryEntity(
        name: 'Pastel',
        source: WallpaperSource.pexels,
        searchType: CategorySearchType.search,
        image: '',
        image2: '',
        query: 'pastel aesthetic',
      );
      when(
        () => pexels.fetchFeed(
          categoryName: any(named: 'categoryName'),
          refresh: any(named: 'refresh'),
        ),
      ).thenAnswer((_) async => Result.success(<PexelsWallpaper>[]));
      when(() => pexels.hasMoreForCategory(any(), paginationKey: any(named: 'paginationKey'))).thenReturn(false);

      await repository.fetchCategoryFeed(category: pastel, refresh: true);

      verify(() => pexels.fetchFeed(categoryName: 'pastel aesthetic', refresh: true)).called(1);
      verify(() => pexels.hasMoreForCategory('pastel aesthetic')).called(1);
    });

    test('the Desktop feed refreshes from the first page, then passes the last wall doc id to load more', () async {
      final List<PrismWallpaper> firstPage = <PrismWallpaper>[for (int n = 1; n <= 24; n++) desktopWall(n)];
      when(() => prism.fetchDesktopCompanions()).thenAnswer((_) async => Result.success(firstPage));
      when(
        () => prism.fetchDesktopCompanions(startAfterDocId: 'doc-d24'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[desktopWall(25)]));

      final Result<CategoryFeedPage> refreshed = await repository.fetchCategoryFeed(category: desktop, refresh: true);
      final Result<CategoryFeedPage> more = await repository.fetchCategoryFeed(category: desktop, refresh: false);

      expect(refreshed.data!.items, hasLength(24));
      expect(refreshed.data!.items.first.id, 'd1');
      expect(refreshed.data!.hasMore, isTrue);
      expect(more.data!.items.map((item) => item.id), <String>['d25']);
      expect(more.data!.hasMore, isFalse);
      verify(() => prism.fetchDesktopCompanions(startAfterDocId: 'doc-d24')).called(1);
    });

    test('a late Desktop refresh cannot rewind pagination after a newer refresh and page', () async {
      final Completer<Result<List<PrismWallpaper>>> oldRefresh = Completer<Result<List<PrismWallpaper>>>();
      var firstPageRequest = 0;
      when(() => prism.fetchDesktopCompanions()).thenAnswer((_) {
        firstPageRequest++;
        return firstPageRequest == 1
            ? oldRefresh.future
            : Future<Result<List<PrismWallpaper>>>.value(
                Result.success(<PrismWallpaper>[for (int n = 1; n <= 24; n++) desktopWall(n)]),
              );
      });
      when(
        () => prism.fetchDesktopCompanions(startAfterDocId: 'doc-d24'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[for (int n = 25; n <= 48; n++) desktopWall(n)]));
      when(
        () => prism.fetchDesktopCompanions(startAfterDocId: 'doc-d48'),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[desktopWall(49)]));

      final Future<Result<CategoryFeedPage>> stale = repository.fetchCategoryFeed(category: desktop, refresh: true);
      await repository.fetchCategoryFeed(category: desktop, refresh: true);
      await repository.fetchCategoryFeed(category: desktop, refresh: false);
      oldRefresh.complete(Result.success(<PrismWallpaper>[desktopWall(999)]));
      await stale;

      final Result<CategoryFeedPage> next = await repository.fetchCategoryFeed(category: desktop, refresh: false);

      expect(next.data!.items.map((item) => item.id), <String>['d49']);
      verify(() => prism.fetchDesktopCompanions(startAfterDocId: 'doc-d48')).called(1);
    });

    test('preferCache serves a fresh category snapshot without calling the provider and coalesces misses', () async {
      final Completer<Result<List<WallhavenWallpaper>>> pending = Completer<Result<List<WallhavenWallpaper>>>();
      int providerCalls = 0;
      when(
        () => wallhaven.fetchFeed(
          categoryName: any(named: 'categoryName'),
          refresh: any(named: 'refresh'),
          categories: any(named: 'categories'),
          purity: any(named: 'purity'),
          preferFreshCache: any(named: 'preferFreshCache'),
        ),
      ).thenAnswer((_) {
        providerCalls++;
        return providerCalls == 1
            ? pending.future
            : Future<Result<List<WallhavenWallpaper>>>.value(Result.success(<WallhavenWallpaper>[_wall('fresh-2')]));
      });

      final Future<Result<CategoryFeedPage>> a = repository.fetchCategoryFeed(
        category: _cyberpunk,
        refresh: true,
        preferCache: true,
      );
      final Future<Result<CategoryFeedPage>> b = repository.fetchCategoryFeed(
        category: _cyberpunk,
        refresh: true,
        preferCache: true,
      );
      pending.complete(Result.success(<WallhavenWallpaper>[_wall('fresh-1')]));
      final List<Result<CategoryFeedPage>> results = await Future.wait(<Future<Result<CategoryFeedPage>>>[a, b]);
      expect(results[0].data!.items.single.id, 'fresh-1');
      expect(results[1].data!.items.single.id, 'fresh-1');
      expect(providerCalls, 1);

      // Re-opening the same category hits fresh cache with 0 provider calls.
      final Result<CategoryFeedPage> cached = await repository.fetchCategoryFeed(
        category: _cyberpunk,
        refresh: true,
        preferCache: true,
      );
      expect(cached.data!.items.single.id, 'fresh-1');
      expect(providerCalls, 1);

      // Explicit refresh (preferCache: false) bypasses fresh cache.
      final Result<CategoryFeedPage> refreshed = await repository.fetchCategoryFeed(
        category: _cyberpunk,
        refresh: true,
      );
      expect(refreshed.data!.items.single.id, 'fresh-2');
      expect(providerCalls, 2);
    });

    test('propagates fromCache and isStale from provider stale fallbacks through merged pages', () async {
      when(
        () => wallhaven.fetchFeed(
          categoryName: any(named: 'categoryName'),
          refresh: any(named: 'refresh'),
          categories: any(named: 'categories'),
          purity: any(named: 'purity'),
          preferFreshCache: any(named: 'preferFreshCache'),
        ),
      ).thenAnswer(
        (_) async => Result.success(<WallhavenWallpaper>[_wall('stale-wh')], fromCache: true, isStale: true),
      );

      final Result<CategoryFeedPage> whResult = await repository.fetchCategoryFeed(category: _cyberpunk, refresh: true);
      expect(whResult.isSuccess, isTrue);
      expect(whResult.data!.fromCache, isTrue);
      expect(whResult.data!.isStale, isTrue);
      expect(whResult.data!.items.single.id, 'stale-wh');

      const CategoryEntity pastel = CategoryEntity(
        name: 'Pastel',
        source: WallpaperSource.pexels,
        searchType: CategorySearchType.search,
        image: '',
        image2: '',
        query: 'pastel',
      );
      when(() => pexels.hasMoreForCategory(any(), paginationKey: any(named: 'paginationKey'))).thenReturn(true);
      when(
        () => pexels.fetchFeed(
          categoryName: any(named: 'categoryName'),
          refresh: any(named: 'refresh'),
          preferFreshCache: any(named: 'preferFreshCache'),
        ),
      ).thenAnswer(
        (_) async => Result.success(
          <PexelsWallpaper>[
            const PexelsWallpaper(
              core: WallpaperCore(
                id: 'stale-px',
                source: WallpaperSource.pexels,
                fullUrl: 'https://p/1.jpg',
                thumbnailUrl: 't',
              ),
            ),
          ],
          fromCache: true,
          isStale: true,
        ),
      );

      final Result<CategoryFeedPage> pxResult = await repository.fetchCategoryFeed(category: pastel, refresh: true);
      expect(pxResult.isSuccess, isTrue);
      expect(pxResult.data!.fromCache, isTrue);
      expect(pxResult.data!.isStale, isTrue);

      const CategoryEntity community = CategoryEntity(
        name: 'Community',
        source: WallpaperSource.prism,
        searchType: CategorySearchType.search,
        image: '',
        image2: '',
      );
      when(() => prism.hasMore).thenReturn(true);
      when(
        () => prism.fetchFeed(refresh: any(named: 'refresh')),
      ).thenAnswer((_) async => Result.success(<PrismWallpaper>[desktopWall(1)], fromCache: true, isStale: true));

      final Result<CategoryFeedPage> prismResult = await repository.fetchCategoryFeed(
        category: community,
        refresh: true,
      );
      expect(prismResult.isSuccess, isTrue);
      expect(prismResult.data!.fromCache, isTrue);
      expect(prismResult.data!.isStale, isTrue);
    });
  });
}
