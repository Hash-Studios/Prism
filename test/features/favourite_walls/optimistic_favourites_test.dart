import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/animated/favourite_icon.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/fav_wallpaper_button.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/favourite_counts_cubit.dart';
import 'package:Prism/features/favourite_walls/data/repositories/favourite_walls_repository_impl.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_counts_repository.dart';
import 'package:Prism/features/favourite_walls/domain/usecases/favourite_walls_usecases.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/features/favourite_walls/views/widgets/fav_grid.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_tile_image.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import 'support/canonical_fixture.dart';
import 'support/fav_fixtures.dart';
import 'support/guest_store_fixture.dart';
import 'package:prism_design/prism_design.dart';

class _CountingDurableStore extends DurableJsonStore {
  _CountingDurableStore(super.name);

  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};
  int readAllCalls = 0;
  int readCalls = 0;
  int maxConcurrentReads = 0;
  int _activeReads = 0;
  Duration? readDelay;

  @override
  Future<Map<String, Object?>?> read(String key) async {
    readCalls++;
    _activeReads++;
    if (_activeReads > maxConcurrentReads) maxConcurrentReads = _activeReads;
    try {
      if (readDelay != null) await Future<void>.delayed(readDelay!);
      return records[key];
    } finally {
      _activeReads--;
    }
  }

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async {
    readAllCalls++;
    return Map<String, Map<String, Object?>>.of(records);
  }

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    records[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    records.remove(key);
  }
}

class _CountingLocalStore extends InMemoryLocalStore {
  int getCalls = 0;
  bool failNextSet = false;

  @override
  Object? get(String key) {
    getCalls++;
    return super.get(key);
  }

  @override
  Future<void> set(String key, Object? value) async {
    if (failNextSet) {
      failNextSet = false;
      throw StateError('disk write failed');
    }
    await super.set(key, value);
  }
}

class _BatchOpRecorder implements FirestoreBatch {
  final List<String> sets = <String>[];
  final List<String> deletes = <String>[];

  @override
  void addDoc(String collection, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) => sets.add('$collection/$id');

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void deleteDoc(String collection, String id) => deletes.add('$collection/$id');
}

class _ParallelLookupFirestore extends FakeFirestoreClient {
  int activeGetById = 0;
  int maxConcurrentGetById = 0;
  final List<List<String>> setBatches = <List<String>>[];
  final List<List<String>> deleteBatches = <List<String>>[];
  Object? batchError;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    activeGetById++;
    if (activeGetById > maxConcurrentGetById) maxConcurrentGetById = activeGetById;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return null;
    } finally {
      activeGetById--;
    }
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) async {
    final _BatchOpRecorder recorder = _BatchOpRecorder();
    await action(recorder);
    if (batchError != null) throw batchError!;
    if (recorder.sets.isNotEmpty) setBatches.add(recorder.sets);
    if (recorder.deletes.isNotEmpty) deleteBatches.add(recorder.deletes);
  }
}

class _MockFetch extends Mock implements FetchFavouriteWallsUseCase {}

class _MockToggle extends Mock implements ToggleFavouriteWallUseCase {}

class _MockClear extends Mock implements ClearFavouriteWallsUseCase {}

class _MockSetPin extends Mock implements SetFavouritePinUseCase {}

class _MockRestore extends Mock implements RestoreFavouriteWallsUseCase {}

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _FakeCountsRepo implements FavouriteCountsRepository {
  Map<String, PrismWallpaperStats> values = <String, PrismWallpaperStats>{
    'W1': const PrismWallpaperStats(favourites: 10, views: 500, comments: 3),
  };

  @override
  Future<Map<String, PrismWallpaperStats>> fetch(Set<String> ids, {bool forceRefresh = false}) async =>
      <String, PrismWallpaperStats>{
        for (final String id in ids) id: values[id] ?? const PrismWallpaperStats(favourites: 0),
      };
}

FeedItemEntity _feedItem(String id) => PrismFeedItem(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
  ),
);

void main() {
  setUpAll(() {
    CachedNetworkImageProvider.defaultCacheManager = _MockCacheManager();
    registerFallbackValue(const FetchFavouriteWallsParams(userId: 'u'));
    registerFallbackValue(ToggleFavouriteWallParams(userId: 'u', wall: prismFav('x'), currentlyFavourited: false));
    registerFallbackValue(const ClearFavouriteWallsParams(userId: 'u', wallIds: <String>[]));
    registerFallbackValue(SetFavouritePinParams(userId: 'u', wall: prismFav('x')));
    registerFallbackValue(const RestoreFavouriteWallsParams(userId: 'u', walls: <FavouriteWallEntity>[]));
  });

  group('FavoritesLocalDataSource caching and scan elimination', () {
    test('caches wall set in memory and keeps it synchronized across all mutations', () async {
      final _CountingLocalStore store = _CountingLocalStore();
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        store,
        durableStore: _CountingDurableStore('snap'),
        opsStore: _CountingDurableStore('ops'),
      );

      expect(local.isWallFavourite('u1', 'w1'), isFalse);
      expect(store.getCalls, 1);

      // Repeated lookups hit memory cache with zero LocalStore.get calls.
      for (int i = 0; i < 100; i++) {
        expect(local.isWallFavourite('u1', 'w1'), isFalse);
      }
      expect(store.getCalls, 1);

      await local.setWallFavourite('u1', 'w1', true);
      expect(local.isWallFavourite('u1', 'w1'), isTrue);
      expect(store.getCalls, 1);

      await local.setWallFavourites('u1', <String, bool>{'w1': false, 'w2': true, 'w3': true});
      expect(local.isWallFavourite('u1', 'w1'), isFalse);
      expect(local.isWallFavourite('u1', 'w2'), isTrue);
      expect(local.isWallFavourite('u1', 'w3'), isTrue);

      // Failed store write reverts the in-memory cache cleanly.
      store.failNextSet = true;
      await expectLater(local.setWallFavourite('u1', 'w4', true), throwsStateError);
      expect(local.isWallFavourite('u1', 'w4'), isFalse);

      await local.replaceWallFavourites('u1', <String>['w9']);
      expect(local.isWallFavourite('u1', 'w2'), isFalse);
      expect(local.isWallFavourite('u1', 'w9'), isTrue);

      await local.mergeServerWallSnapshot('u1', <FavouriteWallEntity>[prismFav('srv1')]);
      expect(local.isWallFavourite('u1', 'w9'), isFalse);
      expect(local.isWallFavourite('u1', 'srv1'), isTrue);

      await local.clearUser('u1');
      expect(local.isWallFavourite('u1', 'srv1'), isFalse);
      expect(store.getCalls, 1);
    });

    test('eliminates durableStore.readAll scans on snapshot write, op reads, and clearUser', () async {
      final _CountingDurableStore snapStore = _CountingDurableStore('snap');
      final _CountingDurableStore opsStore = _CountingDurableStore('ops');
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: snapStore,
        opsStore: opsStore,
        snapshotChunker: (docs) async => docs.isEmpty
            ? <List<Map<String, Object?>>>[]
            : <List<Map<String, Object?>>>[
                for (final Map<String, Object?> doc in docs) <Map<String, Object?>>[doc],
              ],
      );

      // One-time legacy-ops migration check runs at most once per user scope.
      await local.readFavouriteOperations('u1');
      final int afterInitialMigration = snapStore.readAllCalls;
      expect(afterInitialMigration, lessThanOrEqualTo(1));

      // Write 3 shards -> 0 snapStore.readAll() calls.
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('a'), prismFav('b'), prismFav('c')]);
      expect(snapStore.readAllCalls, afterInitialMigration);
      expect(snapStore.records.keys.where((k) => k.startsWith('u1::snapshot:')), hasLength(3));

      // Overwrite with 1 shard -> old 3 shards deleted directly without readAll().
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('d')]);
      expect(snapStore.readAllCalls, afterInitialMigration);
      expect(snapStore.records.keys.where((k) => k.startsWith('u1::snapshot:')), hasLength(1));

      // Create & read ops -> 0 snapStore.readAll() calls.
      await local.createFavouriteOperation('u1', 'd', desired: true, wall: <String, Object?>{'id': 'd'});
      for (int i = 0; i < 10; i++) {
        final ops = await local.readFavouriteOperations('u1');
        expect(ops.keys, contains('d'));
      }
      expect(snapStore.readAllCalls, afterInitialMigration);

      // clearUser deletes exact snapshot & shards without scanning snapStore.
      await local.clearUser('u1');
      expect(snapStore.readAllCalls, afterInitialMigration);
      expect(snapStore.records, isEmpty);
      expect(opsStore.records, isEmpty);
    });

    test('reads multi-shard snapshots in parallel via Future.wait', () async {
      final _CountingDurableStore snapStore = _CountingDurableStore('snap');
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: snapStore,
        opsStore: _CountingDurableStore('ops'),
        snapshotChunker: (docs) async => <List<Map<String, Object?>>>[
          for (final Map<String, Object?> doc in docs) <Map<String, Object?>>[doc],
        ],
      );
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('a'), prismFav('b'), prismFav('c')]);

      snapStore.readDelay = const Duration(milliseconds: 5);
      snapStore.maxConcurrentReads = 0;
      final List<FavouriteWallEntity> walls = await local.readWallSnapshot('u1');

      expect(walls, hasLength(3));
      expect(snapStore.maxConcurrentReads, greaterThanOrEqualTo(3));
    });

    test('migrates legacy ops from durableStore to dedicated opsStore once', () async {
      final _CountingDurableStore snapStore = _CountingDurableStore('snap');
      final _CountingDurableStore opsStore = _CountingDurableStore('ops');
      snapStore.records['u1::op:legacy_wall'] = <String, Object?>{
        'owner': 'u1',
        'revision': 1,
        'operationId': 'u1:legacy_wall:1',
        'desired': true,
        'status': 'pending',
        'wall': <String, Object?>{'id': 'legacy_wall', 'provider': 'prism'},
      };
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: snapStore,
        opsStore: opsStore,
      );

      final ops = await local.readFavouriteOperations('u1');
      expect(ops.keys, <String>['legacy_wall']);
      expect(snapStore.records.containsKey('u1::op:legacy_wall'), isFalse);
      expect(opsStore.records.containsKey('u1::op:legacy_wall'), isTrue);
    });
  });

  group('FavouriteWallsRepositoryImpl batching and parallelism', () {
    test('restoreMany writes in 400-doc batches and rolls back on permission-denied', () async {
      final _ParallelLookupFirestore firestore = _ParallelLookupFirestore();
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: _CountingDurableStore('snap'),
        opsStore: _CountingDurableStore('ops'),
      );
      final FavouriteWallsRepositoryImpl repo = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final List<FavouriteWallEntity> walls = List<FavouriteWallEntity>.generate(450, (i) => prismFav('w$i'));
      final Result<bool> ok = await repo.restoreMany(userId: 'u1', walls: walls);

      expect(ok.isSuccess, isTrue);
      expect(firestore.setBatches.map((b) => b.length), <int>[400, 50]);
      expect(local.isWallFavourite('u1', 'w0'), isTrue);
      expect(local.isWallFavourite('u1', 'w449'), isTrue);

      // Permission-denied rolls back local cache and snapshot.
      firestore.batchError = FirestoreError(code: 'permission-denied', message: 'denied');
      final Result<bool> denied = await repo.restoreMany(userId: 'u1', walls: <FavouriteWallEntity>[prismFav('bad')]);
      expect(denied.isFailure, isTrue);
      expect(local.isWallFavourite('u1', 'bad'), isFalse);
      expect((await local.readFavouriteOperation('u1', 'bad'))?['status'], 'rejected');
    });

    test('clearAll parallelizes legacy doc-id lookups instead of sequential loop', () async {
      final _ParallelLookupFirestore firestore = _ParallelLookupFirestore();
      final FavoritesLocalDataSource local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: _CountingDurableStore('snap'),
        opsStore: _CountingDurableStore('ops'),
      );
      final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[for (int i = 0; i < 6; i++) pexelsFav('p$i')];
      await local.updateWallSnapshot('u1', (_) => walls);
      final FavouriteWallsRepositoryImpl repo = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<bool> result = await repo.clearAll(
        userId: 'u1',
        wallIds: walls.map((w) => w.key).toList(growable: false),
      );
      expect(result.isSuccess, isTrue);
      expect(firestore.maxConcurrentGetById, greaterThan(1));
      expect(firestore.deleteBatches.single.length, 6);
    });
  });

  group('FavouriteWallsBloc 0ms optimistic mutations, coalescing, and rollback', () {
    late _MockFetch fetch;
    late _MockToggle toggle;
    late _MockClear clear;
    late _MockSetPin setPin;
    late _MockRestore restore;

    setUp(() {
      fetch = _MockFetch();
      toggle = _MockToggle();
      clear = _MockClear();
      setPin = _MockSetPin();
      restore = _MockRestore();
      when(() => fetch(any())).thenAnswer((_) async => Result.success(<FavouriteWallEntity>[prismFav('a')]));
      when(() => toggle(any())).thenAnswer((_) async => Result.success(true));
      when(() => clear(any())).thenAnswer((_) async => Result.success(true));
      when(() => setPin(any())).thenAnswer((_) async => Result.success(null));
      when(() => restore(any())).thenAnswer((_) async => Result.success(true));
    });

    Future<FavouriteWallsBloc> startedBloc() async {
      final FavouriteWallsBloc bloc = FavouriteWallsBloc(
        fetch,
        toggle,
        clear,
        setPin,
        restoreFavouriteWallsUseCase: restore,
      );
      addTearDown(bloc.close);
      bloc.add(const FavouriteWallsEvent.started(userId: 'u'));
      await bloc.stream.firstWhere((s) => s.status == LoadStatus.success);
      return bloc;
    }

    test('toggle emits at 0ms without ActionStatus.inProgress and rolls back on failure', () async {
      final Completer<Result<bool>> write = Completer<Result<bool>>();
      when(() => toggle(any())).thenAnswer((_) => write.future);
      final FavouriteWallsBloc bloc = await startedBloc();
      final List<FavouriteWallsState> emitted = <FavouriteWallsState>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('b'), desired: true, operationId: 1));
      await bloc.stream.firstWhere((s) => s.containsKey('b'));

      // Optimistic UI landed BEFORE write completed, with zero ActionStatus.inProgress emissions.
      expect(bloc.state.containsKey('b'), isTrue);
      expect(emitted.any((s) => s.actionStatus == ActionStatus.inProgress), isFalse);

      write.complete(Result.error(const ServerFailure('permission-denied')));
      await bloc.stream.firstWhere((s) => s.completedOperationId == 1);

      expect(bloc.state.containsKey('b'), isFalse);
      expect(bloc.state.actionStatus, ActionStatus.failure);
    });

    test('rapid triple-tap flips immediately on every tap and coalesces superseded middle write', () async {
      final Completer<Result<bool>> firstWrite = Completer<Result<bool>>();
      final Completer<Result<bool>> lastWrite = Completer<Result<bool>>();
      int calls = 0;
      when(() => toggle(any())).thenAnswer((invocation) {
        calls++;
        if (calls == 1) return firstWrite.future;
        return lastWrite.future;
      });
      final FavouriteWallsBloc bloc = await startedBloc();

      // Tap 1: add 'b' -> 0ms optimistic.
      bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('b'), desired: true, operationId: 1));
      await bloc.stream.firstWhere((s) => s.containsKey('b'));
      expect(bloc.state.containsKey('b'), isTrue);

      // Tap 2: remove 'b' while write 1 is still pending -> 0ms optimistic.
      bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('b'), desired: false, operationId: 2));
      await bloc.stream.firstWhere((s) => !s.containsKey('b'));
      expect(bloc.state.containsKey('b'), isFalse);

      // Tap 3: add 'b' again while write 1 is STILL pending -> 0ms optimistic.
      bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('b'), desired: true, operationId: 3));
      await bloc.stream.firstWhere((s) => s.containsKey('b'));
      expect(bloc.state.containsKey('b'), isTrue);

      // First write fails permanently -> MUST NOT roll back Tap 3's newer intent!
      firstWrite.complete(Result.error(const ServerFailure('stale error')));
      await bloc.stream.firstWhere((s) => s.completedOperationId == 1);
      expect(bloc.state.containsKey('b'), isTrue);

      // Tap 2 coalesces (skipped!), Tap 3 executes.
      lastWrite.complete(Result.success(true));
      await bloc.stream.firstWhere((s) => s.completedOperationId == 3);

      expect(calls, 2, reason: 'middle tap 2 was coalesced without hitting storage');
      expect(bloc.state.containsKey('b'), isTrue);
      expect(bloc.state.actionStatus, ActionStatus.success);
    });

    test('pin emits at 0ms without inProgress and rolls back pinnedAt on failure', () async {
      final Completer<Result<void>> pinWrite = Completer<Result<void>>();
      when(() => setPin(any())).thenAnswer((_) => pinWrite.future);
      final FavouriteWallsBloc bloc = await startedBloc();
      final List<FavouriteWallsState> emitted = <FavouriteWallsState>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      bloc.add(const FavouriteWallsEvent.pinRequested(wallId: 'a', pinned: true, operationId: 1));
      await bloc.stream.firstWhere((s) => s.items.single.pinned);
      expect(bloc.state.items.single.pinned, isTrue);
      expect(emitted.any((s) => s.actionStatus == ActionStatus.inProgress), isFalse);

      pinWrite.complete(Result.error(const ServerFailure('denied')));
      await bloc.stream.firstWhere((s) => s.completedOperationId == 1);

      expect(bloc.state.items.single.pinned, isFalse);
      expect(bloc.state.actionStatus, ActionStatus.failure);
    });

    test('restore uses batched RestoreFavouriteWallsUseCase at 0ms and rolls back on failure', () async {
      final Completer<Result<bool>> restoreWrite = Completer<Result<bool>>();
      when(() => restore(any())).thenAnswer((_) => restoreWrite.future);
      final FavouriteWallsBloc bloc = await startedBloc();

      bloc.add(
        FavouriteWallsEvent.restoreRequested(
          walls: <FavouriteWallEntity>[prismFav('r1'), prismFav('r2')],
          operationId: 1,
        ),
      );
      await bloc.stream.firstWhere((s) => s.containsKey('r1') && s.containsKey('r2'));
      expect(bloc.state.items, hasLength(3));
      verifyNever(() => toggle(any()));
      verify(() => restore(any())).called(1);

      restoreWrite.complete(Result.error(const ServerFailure('denied')));
      await bloc.stream.firstWhere((s) => s.completedOperationId == 1);

      expect(bloc.state.items.map((w) => w.id), <String>['a']);
      expect(bloc.state.actionStatus, ActionStatus.failure);
    });
  });

  group('FavouriteCountsCubit optimistic deltas', () {
    test('applies optimistic favourite & comment deltas at 0ms, clamps at 0, and reconciles on refresh', () async {
      final _FakeCountsRepo repo = _FakeCountsRepo();
      final FavouriteCountsCubit cubit = FavouriteCountsCubit(repo);
      addTearDown(cubit.close);

      // Unknown entry stays unknown.
      cubit.applyOptimisticFavouriteDelta('W1', 1);
      expect(cubit.state['W1'], isNull);

      cubit.request('W1');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state['W1']?.favourites, 10);
      expect(cubit.state['W1']?.comments, 3);

      // 0ms optimistic increments/decrements.
      cubit.applyOptimisticFavouriteDelta('w1', 1);
      expect(cubit.state['W1']?.favourites, 11);
      cubit.applyOptimisticFavouriteDelta('w1', -50);
      expect(cubit.state['W1']?.favourites, 0);
      cubit.applyOptimisticCommentDelta('w1', 1);
      expect(cubit.state['W1']?.comments, 4);
      cubit.applyOptimisticCommentDelta('w1', -10);
      expect(cubit.state['W1']?.comments, 0);

      // Authoritative refresh overwrites cleanly.
      repo.values['W1'] = const PrismWallpaperStats(favourites: 11, views: 501, comments: 4);
      cubit.request('W1', force: true);
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state['W1'], const PrismWallpaperStats(favourites: 11, views: 501, comments: 4));
    });
  });

  group('Widget optimistic UI & O(1) rebuild isolation', () {
    late _MockFetch fetch;
    late _MockToggle toggle;
    late _MockClear clear;
    late _MockSetPin setPin;
    late FavouriteCountsCubit countsCubit;
    late FavoritesLocalDataSource local;

    setUp(() {
      AnalyticsRuntime.instance = FakeAppAnalytics();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (_) async => true,
      );
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'u'
        ..loggedIn = true;
      fetch = _MockFetch();
      toggle = _MockToggle();
      clear = _MockClear();
      setPin = _MockSetPin();
      when(() => fetch(any())).thenAnswer((_) async => Result.success(const <FavouriteWallEntity>[]));
      when(() => toggle(any())).thenAnswer((_) async => Result.success(true));
      when(() => clear(any())).thenAnswer((_) async => Result.success(true));
      countsCubit = FavouriteCountsCubit(_FakeCountsRepo());
      local = FavoritesLocalDataSource(InMemoryLocalStore());
      getIt
        ..registerSingleton<FavouriteCountsCubit>(countsCubit)
        ..registerSingleton<FavoritesLocalDataSource>(local)
        ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    });

    tearDown(() async {
      AnalyticsRuntime.reset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
      await countsCubit.close();
      await getIt.reset();
      app_state.prismUser = app_constants.createGuestPrismUser();
    });

    testWidgets('FavouriteWallpaperButton flips at 0ms with no spinner and rolls back heart & count on failure', (
      tester,
    ) async {
      final Completer<Result<bool>> pendingToggle = Completer<Result<bool>>();
      when(() => toggle(any())).thenAnswer((_) => pendingToggle.future);
      countsCubit.request('W1');
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(countsCubit.state['W1']?.favourites, 10);

      final FavouriteWallsBloc bloc = FavouriteWallsBloc(fetch, toggle, clear, setPin);
      addTearDown(bloc.close);
      bloc.add(const FavouriteWallsEvent.started(userId: 'u'));
      await tester.pump();
      await tester.pump();
      expect(bloc.state.status, LoadStatus.success);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<FavouriteWallsBloc>.value(
            value: bloc,
            child: Scaffold(body: FavouriteWallpaperButton(wall: prismFav('W1'), trash: false)),
          ),
        ),
      );
      expect(tester.widget<FavoriteIcon>(find.byType(FavoriteIcon)).isFavorite, isFalse);

      await tester.tap(find.byType(FavoriteIcon));
      await tester.pump();
      await tester.pump();

      // 0ms: heart is ALREADY filled, count is ALREADY 11, and NO loading spinner!
      expect(tester.widget<CircularMenuButton>(find.byType(CircularMenuButton)).isLoading, isFalse);
      expect(tester.widget<FavoriteIcon>(find.byType(FavoriteIcon)).isFavorite, isTrue);
      expect(countsCubit.state['W1']?.favourites, 11);

      // Permanent failure rolls back BOTH heart and count.
      pendingToggle.complete(Result.error(const ServerFailure('denied')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.widget<FavoriteIcon>(find.byType(FavoriteIcon)).isFavorite, isFalse);
      expect(countsCubit.state['W1']?.favourites, 10);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('toggling 1 heart in a 40-tile grid rebuilds only 1 FavouriteWallpaperFooter', (tester) async {
      final FavouriteWallsBloc bloc = FavouriteWallsBloc(fetch, toggle, clear, setPin);
      addTearDown(bloc.close);
      bloc.add(const FavouriteWallsEvent.started(userId: 'u'));
      await tester.pump();
      await tester.pump();
      expect(bloc.state.status, LoadStatus.success);

      final Map<String, int> footerRowBuilds = <String, int>{};

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<FavouriteWallsBloc>.value(
            value: bloc,
            child: Scaffold(
              body: SingleChildScrollView(
                child: Wrap(
                  children: <Widget>[
                    for (int i = 0; i < 40; i++)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: _CountingTileFooter(
                          key: ValueKey<String>('tile-$i'),
                          item: _feedItem('wall_$i'),
                          onBuild: () => footerRowBuilds['wall_$i'] = (footerRowBuilds['wall_$i'] ?? 0) + 1,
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
      footerRowBuilds.clear();

      // Toggle ONLY wall_7.
      final FavouriteWallsAdapter adapter = tester
          .element(find.byKey(const ValueKey<String>('tile-7')))
          .favouriteWallsAdapter(listen: false);
      final Future<bool> done = adapter.favCheck(prismFav('wall_7'), desired: true);
      await tester.pump();
      await tester.pump();
      expect(await done, isTrue);

      expect(footerRowBuilds.keys, <String>['wall_7']);
      expect(footerRowBuilds['wall_7'], 1);
      // Drain scheduled FavouriteCountsCubit refresh timers (2s + 6s).
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('FavouriteGrid uses bounded memCacheHeight, viewport cache extent, and isolated tile selection', (
      tester,
    ) async {
      final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[
        for (int i = 0; i < 4; i++) prismFav('g$i', author: 'Author $i', createdAt: DateTime.utc(2025, 1, 10 - i)),
      ];
      when(() => fetch(any())).thenAnswer((_) async => Result.success(walls));
      final FavouriteWallsBloc bloc = FavouriteWallsBloc(fetch, toggle, clear, setPin);
      addTearDown(bloc.close);

      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<FavouriteWallsBloc>.value(
            value: bloc,
            child: const Scaffold(body: FavouriteGrid()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final GridView grid = tester.widget<GridView>(find.byType(GridView));
      expect(grid.scrollCacheExtent, const ScrollCacheExtent.viewport(1.5));

      final FavouriteTileImage tileImage = tester.widget<FavouriteTileImage>(find.byType(FavouriteTileImage).first);
      expect(tileImage.memCacheHeight, isNotNull);
      expect(tileImage.memCacheHeight, greaterThan(0));
      final CachedNetworkImage cachedImage = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage).first);
      expect(cachedImage.memCacheHeight, tileImage.memCacheHeight);
    });
  });
}

class _CountingTileFooter extends StatelessWidget {
  const _CountingTileFooter({super.key, required this.item, required this.onBuild});

  final FeedItemEntity item;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    final String favKey = favouriteKey(item.source, item.id);
    return BlocSelector<FavouriteWallsBloc, FavouriteWallsState, bool>(
      selector: (state) {
        final bool loaded = state.userId == app_state.prismUser.id && state.status == LoadStatus.success;
        return loaded
            ? state.containsKey(favKey)
            : getIt<FavoritesLocalDataSource>().isWallFavourite(app_state.prismUser.id, favKey);
      },
      builder: (context, saved) {
        onBuild();
        return Icon(saved ? PrismIcons.favoriteFilled : PrismIcons.favorite);
      },
    );
  }
}
