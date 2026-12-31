// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/personalized_feed/data/personalized_feed_repository_impl.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_user_block_repository.dart';
import '../../../../support/in_memory_local_store.dart';

class _MemoryFeedCache extends FeedCacheLocalDataSource {
  _MemoryFeedCache(this.snapshot);

  FeedSnapshot? snapshot;
  final Map<String, FeedSnapshot> scoped = <String, FeedSnapshot>{};
  int writeCalls = 0;

  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async => scoped[scope] ?? snapshot;

  @override
  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) async {
    writeCalls++;
    final FeedSnapshot next = FeedSnapshot(payload: payload, cachedAtUtc: DateTime.now().toUtc(), ttlHours: ttlHours);
    snapshot = next;
    scoped[scope] = next;
  }
}

class _SequencedFirestore extends Fake implements FirestoreClient {
  int freshCalls = 0;
  bool offline = false;
  Completer<void>? firstFreshGate;
  Completer<void>? firstFreshStarted;
  List<String>? customIds;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (offline) throw const SocketException('offline');
    if (spec.sourceTag != 'personalized.fresh') return <T>[];
    final int call = ++freshCalls;
    if (call == 1 && firstFreshGate != null) {
      firstFreshStarted?.complete();
      await firstFreshGate!.future;
    }
    final List<String> ids =
        customIds ?? <String>[if (call == 1 && firstFreshGate != null) 'older-result' else 'primed-result'];
    return <T>[
      for (final String id in ids)
        map(<String, dynamic>{
          'wallpaper_url': 'https://example.com/$id.jpg',
          'wallpaper_thumb': 'https://example.com/$id-thumb.jpg',
          'wallpaper_provider': 'prism',
          'review': true,
          'email': '$id@example.com',
          'creatorUid': '$id-creator',
          'createdAt': '2026-09-01T00:00:00Z',
        }, id),
    ];
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async => null;
}

class _EmptyWallhaven extends Fake implements WallhavenWallpaperRepository {
  _EmptyWallhaven({this.isOffline});

  final bool Function()? isOffline;

  @override
  Future<Result<List<WallhavenWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int categories = 100,
    int purity = 100,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? minResolution,
    String? sorting,
    String? colors,
    bool preferFreshCache = false,
  }) async => isOffline?.call() == true
      ? Result.error(const NetworkFailure('offline'))
      : Result.success(<WallhavenWallpaper>[]);
}

class _EmptyPexels extends Fake implements PexelsWallpaperRepository {
  _EmptyPexels({this.isOffline});

  final bool Function()? isOffline;

  @override
  Future<Result<List<PexelsWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? color,
    bool preferFreshCache = false,
  }) async =>
      isOffline?.call() == true ? Result.error(const NetworkFailure('offline')) : Result.success(<PexelsWallpaper>[]);
}

class _EmptyFavourites extends Fake implements FavouriteWallsRepository {
  @override
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId}) async =>
      Result.success(<FavouriteWallEntity>[]);
}

class _EmptyBlocks extends Fake implements UserBlockRepository {
  @override
  BlockedCreators get blockedCreators => KnownBlockedCreators(const <String>{});

  @override
  Future<BlockedCreators> loadBlockedCreators() async => KnownBlockedCreators(const <String>{});
}

class _NoopOfflineCatalog extends OfflineWallpaperCatalog {
  @override
  Future<void> remember(Iterable<FeedItemEntity> items) async {}
}

class _EmptyDrops extends Fake implements DropsRepository {
  @override
  Future<Result<DropEntity?>> fetchLive(DateTime now) async => Result.success<DropEntity?>(null);
}

FeedItemEntity _item(String id) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/$id.jpg',
      thumbnailUrl: 'https://example.com/$id-thumb.jpg',
      authorUid: '$id-creator',
    ),
  ),
);

class _GatedScrolledPastImpressions extends FeedImpressionStore {
  _GatedScrolledPastImpressions(super.settings);

  final Completer<void> started = Completer<void>();
  final Completer<void> resume = Completer<void>();

  @override
  Future<void> recordScrolledPast(
    Iterable<String> keys,
    DateTime now, {
    required int expectedRevision,
    bool Function()? isCurrent,
  }) async {
    if (!started.isCompleted) started.complete();
    await resume.future;
    return super.recordScrolledPast(keys, now, expectedRevision: expectedRevision, isCurrent: isCurrent);
  }
}

class _GatedHideImpressions extends FeedImpressionStore {
  _GatedHideImpressions(super.settings);

  final Completer<void> started = Completer<void>();
  final Completer<void> resume = Completer<void>();

  @override
  Future<void> hide(String key, DateTime now) async {
    if (!started.isCompleted) started.complete();
    await resume.future;
    return super.hide(key, now);
  }
}

({
  PersonalizedFeedRepositoryImpl repository,
  SettingsLocalDataSource settings,
  FeedImpressionStore impressions,
  _MemoryFeedCache cache,
})
_buildRepository({
  required _SequencedFirestore firestore,
  FeedSnapshot? cached,
  FeedImpressionStore Function(SettingsLocalDataSource)? buildImpressions,
}) {
  final settings = SettingsLocalDataSource(InMemoryLocalStore());
  final impressions = buildImpressions != null ? buildImpressions(settings) : FeedImpressionStore(settings);
  final cache = _MemoryFeedCache(cached);
  return (
    repository: PersonalizedFeedRepositoryImpl(
      firestore,
      cache,
      settings,
      _EmptyWallhaven(isOffline: () => firestore.offline),
      _EmptyPexels(isOffline: () => firestore.offline),
      _EmptyBlocks(),
      _EmptyFavourites(),
      TasteSignalStore(settings),
      impressions,
      offlineCatalog: _NoopOfflineCatalog(),
    ),
    settings: settings,
    impressions: impressions,
    cache: cache,
  );
}

FeedSnapshot _snapshot(List<FeedItemEntity> items) => FeedSnapshot(
  payload: <String, Object?>{'items': items.map(encodeFeedItem).toList(growable: false)},
  cachedAtUtc: DateTime.now().toUtc(),
  ttlHours: 2,
);

void main() {
  setUp(() => app_state.prismUser = createGuestPrismUser());
  tearDown(() {
    app_state.prismUser = createGuestPrismUser();
    AnalyticsRuntime.reset();
    EconomyConfig.current = EconomyConfig.defaults;
  });

  test('started paints the primed page before replacing the warm cache page', () async {
    final env = _buildRepository(
      firestore: _SequencedFirestore(),
      cached: _snapshot(<FeedItemEntity>[_item('old-cache')]),
    );
    env.repository.warmCache();
    final PersonalizedFeedPage? primed = await env.repository.primeFirstPage();
    final bloc = PersonalizedFeedBloc(
      FetchPersonalizedFeedUseCase(env.repository),
      env.repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _EmptyDrops(),
    );
    addTearDown(bloc.close);

    final List<List<String>> visiblePages = <List<String>>[];
    final subscription = bloc.stream.listen((state) {
      if (state.items.isNotEmpty) visiblePages.add(state.items.map((item) => item.id).toList());
    });
    addTearDown(subscription.cancel);

    bloc.add(const PersonalizedFeedEvent.started());
    await bloc.stream.firstWhere((state) => state.status == LoadStatus.success && !state.isRefreshing);

    expect(primed?.items.map((item) => item.id), <String>['primed-result']);
    expect(visiblePages.first, <String>['primed-result']);
    expect(bloc.state.items.map((item) => item.id), <String>['primed-result']);
  });

  test('settings handoff beats a pending refresh and records only the visible prime impressions', () async {
    final firestore = _SequencedFirestore()
      ..firstFreshGate = Completer<void>()
      ..firstFreshStarted = Completer<void>();
    final env = _buildRepository(firestore: firestore);
    final bloc = PersonalizedFeedBloc(
      FetchPersonalizedFeedUseCase(env.repository),
      env.repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _EmptyDrops(),
    );
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await firestore.firstFreshStarted!.future;
    await env.settings.set(personalizedFeedMixLocalKey, 'adventurous');
    await TasteSignalStore(
      env.settings,
    ).record(TasteSignal(action: TasteAction.open, at: DateTime.now().toUtc(), terms: const <String>['nature']));
    final PersonalizedFeedPage? primed = await env.repository.primeFirstPage();
    expect(primed?.items.map((item) => item.id), <String>['primed-result']);

    bloc.add(const PersonalizedFeedEvent.settingsChanged());
    await bloc.stream.firstWhere((state) => state.status == LoadStatus.success && !state.isRefreshing);
    firestore.firstFreshGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(bloc.state.items.map((item) => item.id), <String>['primed-result']);
    final keys = primed!.items.map((item) => item.canonicalKey).toList(growable: false);
    bloc.add(PersonalizedFeedEvent.tilesSeen(keys));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(env.impressions.recentShows(DateTime.now().toUtc()), <String, int>{for (final key in keys) key: 1});
    expect(firestore.freshCalls, 2);
  });

  for (final bool built in <bool>[false, true]) {
    test('the saved walls do not cancel the fresh page, and stay when they are on screen: $built', () {
      fakeAsync((async) {
        final firestore = _SequencedFirestore()
          ..firstFreshGate = Completer<void>()
          ..firstFreshStarted = Completer<void>();
        final env = _buildRepository(
          firestore: firestore,
          cached: FeedSnapshot(
            cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
            ttlHours: 2,
            payload: <String, Object?>{
              'filters': '100.100',
              'items': <FeedItemEntity>[
                _item('saved-1'),
                _item('saved-2'),
                _item('saved-3'),
              ].map(encodeFeedItem).toList(),
            },
          ),
        );
        final bloc =
            PersonalizedFeedBloc(
                FetchPersonalizedFeedUseCase(env.repository),
                env.repository,
                FakeUserBlockRepository.pending()..completeInitial(<String>{}),
                _EmptyDrops(),
              )
              ..onScreenKeys = () =>
                  built ? <String>{_item('saved-1').canonicalKey, _item('saved-2').canonicalKey} : const <String>{};

        bloc.add(const PersonalizedFeedEvent.started());
        async.flushMicrotasks();
        expect(firestore.firstFreshStarted!.isCompleted, isTrue);
        final List<FeedItemEntity> saved = bloc.state.items;
        expect(saved.map((item) => item.id), <String>['saved-1', 'saved-2', 'saved-3']);
        bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[saved[0].canonicalKey, saved[1].canonicalKey]));
        async.elapse(const Duration(seconds: 1));
        expect(env.impressions.recentShows(DateTime.now().toUtc()), hasLength(2));
        firestore.firstFreshGate!.complete();
        async.flushMicrotasks();

        expect(bloc.state.status, LoadStatus.success);
        expect(bloc.state.isRefreshing, isFalse);
        expect(bloc.state.refreshFailed, isFalse);
        expect(bloc.state.items.map((item) => item.id), <String>[
          if (built) ...<String>['saved-1', 'saved-2'],
          'older-result',
        ]);
        unawaited(bloc.close());
        async.flushMicrotasks();
      });
    });
  }

  test('hiding a wall while the fresh page loads still cancels that page', () async {
    final firestore = _SequencedFirestore()
      ..firstFreshGate = Completer<void>()
      ..firstFreshStarted = Completer<void>();
    final env = _buildRepository(firestore: firestore);
    final Future<Result<PersonalizedFeedPage>> page = env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await firestore.firstFreshStarted!.future;
    await env.impressions.hide('hidden', DateTime.now().toUtc());
    firestore.firstFreshGate!.complete();

    expect((await page).isFailure, isTrue);
  });

  test(
    'a fresh page that ends while a hide is still being saved leaves that wall out, also on the next start',
    () async {
      final firestore = _SequencedFirestore()
        ..firstFreshGate = Completer<void>()
        ..firstFreshStarted = Completer<void>()
        ..customIds = <String>['hidden', 'fresh'];
      late final _GatedHideImpressions impressions;
      final env = _buildRepository(
        firestore: firestore,
        buildImpressions: (settings) => impressions = _GatedHideImpressions(settings),
      );
      final bloc = PersonalizedFeedBloc(
        FetchPersonalizedFeedUseCase(env.repository),
        env.repository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        _EmptyDrops(),
      );
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await firestore.firstFreshStarted!.future;
      bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(_item('hidden')));
      await impressions.started.future;
      final Future<PersonalizedFeedState> loaded = bloc.stream.firstWhere((s) => s.status != LoadStatus.loading);
      firestore.firstFreshGate!.complete();

      expect((await loaded).items.map((item) => item.id), <String>['fresh']);
      impressions.resume.complete();
      await pumpEventQueue();
      expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['fresh']);
    },
  );

  test('a refresh that starts and ends while hides are saved or queued does not bring those walls back', () async {
    final firestore = _SequencedFirestore()..customIds = <String>['hidden-1', 'hidden-2', 'fresh'];
    late final _GatedHideImpressions impressions;
    final env = _buildRepository(
      firestore: firestore,
      buildImpressions: (settings) => impressions = _GatedHideImpressions(settings),
    );
    final bloc = PersonalizedFeedBloc(
      FetchPersonalizedFeedUseCase(env.repository),
      env.repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _EmptyDrops(),
    );
    addTearDown(bloc.close);

    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(_item('hidden-1')));
    await impressions.started.future;
    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(_item('hidden-2')));
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await bloc.stream.firstWhere((state) => state.status == LoadStatus.success);

    expect(bloc.state.items.map((item) => item.id), <String>['fresh']);
    impressions.resume.complete();
    await pumpEventQueue();
    expect(
      impressions.recentShows(DateTime.now().toUtc()).keys,
      containsAll(<String>[_item('hidden-1').canonicalKey, _item('hidden-2').canonicalKey]),
    );
  });

  test('primeFirstPage joining an in-flight refresh keeps the strict prime key while the refresh survives', () async {
    final firestore = _SequencedFirestore()
      ..firstFreshGate = Completer<void>()
      ..firstFreshStarted = Completer<void>();
    final env = _buildRepository(firestore: firestore);
    final Future<Result<PersonalizedFeedPage>> refresh = env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await firestore.firstFreshStarted!.future;

    final Future<PersonalizedFeedPage?> primed = env.repository.primeFirstPage();
    await env.impressions.recordShown(<String>['https://example.com/seen.jpg'], DateTime.now().toUtc());
    firestore.firstFreshGate!.complete();

    final Result<PersonalizedFeedPage> refreshResult = await refresh;
    expect(refreshResult.isSuccess, isTrue);
    expect(refreshResult.data!.items.map((item) => item.id), <String>['older-result']);
    expect(await primed, isNull);
    expect(firestore.freshCalls, 1);
  });

  test('a refresh that joined an in-flight prime keeps it when the screen reports saved walls as shown', () async {
    final firestore = _SequencedFirestore()
      ..firstFreshGate = Completer<void>()
      ..firstFreshStarted = Completer<void>();
    final env = _buildRepository(firestore: firestore);
    unawaited(env.repository.primeFirstPage());
    await firestore.firstFreshStarted!.future;

    final Future<Result<PersonalizedFeedPage>> refresh = env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await env.impressions.recordShown(<String>['https://example.com/seen.jpg'], DateTime.now().toUtc());
    firestore.firstFreshGate!.complete();

    final Result<PersonalizedFeedPage> refreshResult = await refresh;
    expect(refreshResult.isSuccess, isTrue);
    expect(refreshResult.data!.items.map((item) => item.id), <String>['older-result']);
    expect(firestore.freshCalls, 1);
  });

  test('hiding a wall during scrolled-past learning still cancels a prime', () async {
    final firestore = _SequencedFirestore();
    late _GatedScrolledPastImpressions impressions;
    final env = _buildRepository(
      firestore: firestore,
      buildImpressions: (settings) => impressions = _GatedScrolledPastImpressions(settings),
    );
    await impressions.recordShown(<String>['https://example.com/primed-result.jpg'], DateTime.now().toUtc());

    final Future<PersonalizedFeedPage?> primed = env.repository.primeFirstPage();
    await impressions.started.future;
    await impressions.hide('https://example.com/primed-result.jpg', DateTime.now().toUtc());
    impressions.resume.complete();

    expect(await primed, isNull);
  });

  test('the next start opens with fresh walls, not with the saved walls that stayed on top', () async {
    final env = _buildRepository(
      firestore: _SequencedFirestore(),
      cached: _snapshot(<FeedItemEntity>[_item('saved-1'), _item('saved-2')]),
    );
    final List<FeedItemEntity> saved = (await env.repository.readCached())!.items;

    await env.repository.fetch(
      FetchPersonalizedFeedRequest(
        page: 2,
        refresh: false,
        seenKeys: const <String>[],
        existingItems: <FeedItemEntity>[...saved, _item('fresh-1')],
      ),
    );
    await pumpEventQueue();

    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>[
      'fresh-1',
      'primed-result',
      'saved-1',
      'saved-2',
    ]);
  });

  test('opened-with cache reordering does not leak across an account switch or sign-out', () async {
    app_state.prismUser = createGuestPrismUser()
      ..id = 'user-a'
      ..loggedIn = true;
    final firestore = _SequencedFirestore()..customIds = <String>['shared-wall'];
    final env = _buildRepository(
      firestore: firestore,
      cached: _snapshot(<FeedItemEntity>[_item('shared-wall'), _item('user-a-only')]),
    );
    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['shared-wall', 'user-a-only']);

    // Switch to another account: user-a's opened-with walls must not be demoted in user-b's cache.
    app_state.prismUser = createGuestPrismUser()
      ..id = 'user-b'
      ..loggedIn = true;
    await env.repository.fetch(
      FetchPersonalizedFeedRequest(
        page: 2,
        refresh: false,
        seenKeys: const <String>[],
        existingItems: <FeedItemEntity>[_item('shared-wall'), _item('user-b-second')],
      ),
    );
    await pumpEventQueue();
    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['shared-wall', 'user-b-second']);

    // Sign out (clearing impressions) and sign back in as the same account: stale opened-with is cleared.
    app_state.prismUser = createGuestPrismUser()
      ..id = 'user-a'
      ..loggedIn = true;
    await env.repository.readCached();
    await env.impressions.clear();
    await env.repository.fetch(
      FetchPersonalizedFeedRequest(
        page: 2,
        refresh: false,
        seenKeys: const <String>[],
        existingItems: <FeedItemEntity>[_item('shared-wall'), _item('after-sign-in')],
      ),
    );
    await pumpEventQueue();
    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['shared-wall', 'after-sign-in']);
  });

  test('readCached returning a primed page clears stale opened-with walls', () async {
    final env = _buildRepository(
      firestore: _SequencedFirestore(),
      cached: _snapshot(<FeedItemEntity>[_item('saved-1')]),
    );
    await env.repository.readCached();
    await env.repository.primeFirstPage();
    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['primed-result']);

    await env.repository.fetch(
      FetchPersonalizedFeedRequest(
        page: 2,
        refresh: false,
        seenKeys: const <String>[],
        existingItems: <FeedItemEntity>[_item('saved-1'), _item('second')],
      ),
    );
    await pumpEventQueue();

    final List<Object?> savedPayload =
        (env.cache.snapshot!.payload! as Map<String, Object?>)['items']! as List<Object?>;
    expect(savedPayload.map((raw) => decodeFeedItem(Map<String, dynamic>.from(raw! as Map))!.id).toList(), <String>[
      'saved-1',
      'second',
      'primed-result',
    ]);
  });

  test('offline start does not rewrite the saved cache', () async {
    final firestore = _SequencedFirestore()..offline = true;
    final env = _buildRepository(
      firestore: firestore,
      cached: _snapshot(<FeedItemEntity>[_item('saved-1'), _item('saved-2')]),
    );
    expect((await env.repository.readCached())!.items.map((item) => item.id), <String>['saved-1', 'saved-2']);

    final Result<PersonalizedFeedPage> result = await env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await pumpEventQueue();

    expect(result.isSuccess, isTrue);
    expect(result.data!.fromCache, isTrue);
    expect(env.cache.writeCalls, 0);
  });

  test('hiding a wall while the next page loads does not cancel that page', () async {
    late _GatedScrolledPastImpressions impressions;
    final env = _buildRepository(
      firestore: _SequencedFirestore(),
      buildImpressions: (settings) => impressions = _GatedScrolledPastImpressions(settings),
    );
    await impressions.recordShown(<String>['https://example.com/primed-result.jpg'], DateTime.now().toUtc());

    final Future<Result<PersonalizedFeedPage>> next = env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 2,
        refresh: false,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await impressions.started.future;
    await impressions.hide('https://example.com/other.jpg', DateTime.now().toUtc());
    impressions.resume.complete();

    expect((await next).isSuccess, isTrue);
  });

  test('walls shown while the refresh loads are fatigued below unseen walls in ranking', () async {
    final firestore = _SequencedFirestore()
      ..firstFreshGate = Completer<void>()
      ..firstFreshStarted = Completer<void>()
      ..customIds = <String>['shown-wall', 'unseen-wall'];
    final env = _buildRepository(firestore: firestore);
    final Future<Result<PersonalizedFeedPage>> page = env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    await firestore.firstFreshStarted!.future;
    await env.repository.recordShown(<String>['https://example.com/shown-wall.jpg']);
    firestore.firstFreshGate!.complete();

    final Result<PersonalizedFeedPage> result = await page;
    expect(result.isSuccess, isTrue);
    expect(result.data!.items.map((item) => item.id), <String>['unseen-wall', 'shown-wall']);
  });
}
