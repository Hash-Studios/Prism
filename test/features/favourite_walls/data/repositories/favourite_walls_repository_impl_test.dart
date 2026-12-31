// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/data/favourites_sync_service.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_merger.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_store.dart';
import 'package:Prism/features/favourite_walls/data/repositories/favourite_walls_repository_impl.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_firestore_client.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../support/canonical_fixture.dart';
import '../../support/fav_fixtures.dart';
import '../../support/guest_store_fixture.dart';

class _BatchRecorder implements FirestoreBatch {
  final List<String> deleted = <String>[];

  @override
  void addDoc(String collection, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void deleteDoc(String collection, String id) => deleted.add('$collection/$id');
}

class _MetadataFirestore extends FakeFirestoreClient {
  _MetadataFirestore({super.onQuery});

  int watchCalls = 0;

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    watchCalls++;
    return super.watchQueryWithMetadata(spec, map);
  }
}

class _HangingQueryFirestore extends _MetadataFirestore {
  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    querySpecs.add(spec);
    return Completer<List<T>>().future;
  }
}

class _LiveSyncFirestore extends FakeFirestoreClient {
  int watchCalls = 0;
  late void Function(Map<String, Map<String, dynamic>> docs, {bool fromCache}) _emitter;

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    watchCalls++;
    final controller = StreamController<({List<T> items, bool isFromCache})>(sync: true);
    _emitter = (docs, {bool fromCache = false}) {
      controller.add((items: docs.entries.map((e) => map(e.value, e.key)).toList(), isFromCache: fromCache));
    };
    return controller.stream;
  }

  void emit(Map<String, Map<String, dynamic>> docs, {bool fromCache = false}) => _emitter(docs, fromCache: fromCache);
}

class _CountingCanonicalRepository extends EmptyCanonicalWallpaperRepository {
  final List<String> calls = <String>[];
  PrismWallpaper? Function(String id)? builder;

  @override
  Future<Result<PrismWallpaper?>> fetchCanonicalById(String id) async {
    calls.add(id);
    return Result.success(builder?.call(id));
  }
}

class _HangingLegacyLookupFirestore extends _MetadataFirestore {
  _HangingLegacyLookupFirestore({required this.hangingId}) : super();

  final String hangingId;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    if (id == hangingId) return Completer<T?>().future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _MemoryDurableStore extends DurableJsonStore {
  _MemoryDurableStore() : super('favourites');

  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};

  @override
  Future<Map<String, Object?>?> read(String key) async {
    return records[key];
  }

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async {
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

FavoritesLocalDataSource _local() =>
    FavoritesLocalDataSource(InMemoryLocalStore(), durableStore: _MemoryDurableStore());

class _BatchingFirestore extends _MetadataFirestore {
  final List<List<String>> batches = <List<String>>[];
  Object? batchError;

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) async {
    final recorder = _BatchRecorder();
    await action(recorder);
    final Object? error = batchError;
    if (error != null) throw error;
    batches.add(recorder.deleted);
  }
}

/// A Firestore whose writes never finish, like a write made with no network.
class _AlwaysOfflineConnectivity implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => false;

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

class _OfflineWriteFirestore extends _MetadataFirestore {
  Object? writeError;

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) {
    writes.add((op: 'set', collection: collection, id: id, data: data));
    final Object? error = writeError;
    return error == null ? Completer<void>().future : Future<void>.error(error);
  }

  @override
  Future<void> deleteDoc(String collection, String id, {required String sourceTag}) {
    writes.add((op: 'delete', collection: collection, id: id, data: null));
    final Object? error = writeError;
    return error == null ? Completer<void>().future : Future<void>.error(error);
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) {
    final Object? error = writeError;
    return error == null ? Completer<void>().future : Future<void>.error(error);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => Directory.systemTemp.path,
  );
  test('successful fetch replaces stale IDs only in the fetched account cache', () async {
    final local = _local();
    await local.setWallFavourite('user_a', 'stale_a', true);
    await local.setWallFavourite('user_b', 'stale_b', true);
    final firestore = _MetadataFirestore(
      onQuery: (_) => <FakeDocRow>[
        (id: 'doc_1', data: <String, dynamic>{'id': 'wall_b1', 'provider': 'prism'}),
        (id: 'doc_2', data: <String, dynamic>{'id': 'wall_b2', 'provider': 'pexels'}),
      ],
    );
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final Result<List<FavouriteWallEntity>> result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(firestore.querySpecs.single.limit, isNull);
    expect(local.isWallFavourite('user_a', 'stale_a'), isTrue);
    expect(local.isWallFavourite('user_b', 'stale_b'), isFalse);
    expect(local.isWallFavourite('user_b', 'wall_b1'), isTrue);
    expect(local.isWallFavourite('user_b', 'pexels_wall_b2'), isTrue);
  });

  test('failed fetch preserves the account local cache', () async {
    final local = _local();
    await local.setWallFavourite('user_b', 'cached_b', true);
    final firestore = _MetadataFirestore()..queryError = StateError('offline');
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final Result<List<FavouriteWallEntity>> result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isFailure, isTrue);
    expect(local.isWallFavourite('user_b', 'cached_b'), isTrue);
  });

  test('fetchFavourites uses a unary serverOnly query without opening watchQueryWithMetadata', () async {
    final local = _local();
    final firestore = _MetadataFirestore(
      onQuery: (_) => <FakeDocRow>[
        (id: 'w1', data: <String, dynamic>{'id': 'w1', 'provider': 'prism'}),
      ],
    );
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue);
    expect(result.data!.single.id, 'w1');
    expect(firestore.watchCalls, 0);
    expect(firestore.querySpecs.single.isStream, isFalse);
    expect(firestore.querySpecs.single.cachePolicy, FirestoreCachePolicy.serverOnly);
  });

  test('an offline cold read keeps the saved local snapshot instead of an empty SDK cache answer', () async {
    final local = _local();
    await local.updateWallSnapshot('user_b', (_) => <FavouriteWallEntity>[prismFav('saved_wall')]);
    // Offline: the SDK cache is empty for non-server reads and server reads fail.
    final firestore = _MetadataFirestore(
      onQuery: (spec) {
        if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw StateError('offline');
        return const <FakeDocRow>[];
      },
    );
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final Result<List<FavouriteWallEntity>> result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(result.data!.single.id, 'saved_wall');
    expect((await local.readWallSnapshot('user_b')).single.id, 'saved_wall');
  });

  test('a hanging unary query times out after 8 seconds and falls back to the saved local snapshot', () {
    fakeAsync((async) {
      final local = _local();
      local.updateWallSnapshot('user_b', (_) => <FavouriteWallEntity>[prismFav('saved_wall')]);
      async.flushMicrotasks();
      final firestore = _HangingQueryFirestore();
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );
      Result<List<FavouriteWallEntity>>? result;

      unawaited(repository.fetchFavourites(userId: 'user_b').then((value) => result = value));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 7999));
      async.flushMicrotasks();
      expect(result, isNull);

      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();

      expect(result?.isSuccess, isTrue, reason: result?.failure?.message);
      expect(result?.data?.single.id, 'saved_wall');
      expect(firestore.watchCalls, 0);
    });
  });

  test('fetchFavourites reuses FavouritesSyncService live snapshot without a second watch or query', () async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user_b'
      ..loggedIn = true;
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    final local = _local();
    final guests = tempGuestStore();
    final firestore = _LiveSyncFirestore();
    final canonical = _CountingCanonicalRepository()
      ..builder = (id) => PrismWallpaper(
        core: WallpaperCore(
          id: id,
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/canonical-$id.jpg',
        ),
        collections: const <String>['premium'],
        review: true,
        firestoreDocumentId: 'doc-$id',
      );
    final syncService = FavouritesSyncService(
      firestore,
      local,
      GuestFavouritesMerger(firestore, guests, local),
      canonical,
    );
    addTearDown(syncService.stop);

    final firstUpdate = Completer<FavouritesSyncUpdate>();
    final sub = syncService.listen((update) {
      if (!firstUpdate.isCompleted) firstUpdate.complete(update);
    });
    addTearDown(sub.cancel);

    await syncService.start('user_b');
    firestore.emit(<String, Map<String, dynamic>>{
      'wall-1': <String, dynamic>{
        'id': 'wall-1',
        'provider': 'prism',
        'url': 'https://example.com/saved.jpg',
        'thumb': 'https://example.com/saved-thumb.jpg',
        'collections': <String>['free'],
      },
    });
    await firstUpdate.future;
    expect(firestore.watchCalls, 1);
    expect(canonical.calls, <String>['wall-1']);

    final repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical, syncService: syncService);
    final result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    final wall = result.data!.single as PrismFavouriteWall;
    expect(wall.id, 'wall-1');
    expect(wall.wallpaper.collections, <String>['premium']);
    expect(firestore.watchCalls, 1);
    expect(firestore.querySpecs, isEmpty);
    expect(canonical.calls, <String>['wall-1']);
  });

  test('fetchFavourites reusing FavouritesSyncService overlays local starters and pending ops with 0 reads', () async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user_b'
      ..loggedIn = true;
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    final local = _local();
    final guests = tempGuestStore();
    final firestore = _LiveSyncFirestore();
    final canonical = _CountingCanonicalRepository();
    final syncService = FavouritesSyncService(
      firestore,
      local,
      GuestFavouritesMerger(firestore, guests, local),
      canonical,
    );
    addTearDown(syncService.stop);

    final firstUpdate = Completer<FavouritesSyncUpdate>();
    final sub = syncService.listen((update) {
      if (!firstUpdate.isCompleted) firstUpdate.complete(update);
    });
    addTearDown(sub.cancel);

    await syncService.start('user_b');
    firestore.emit(<String, Map<String, dynamic>>{
      'remote-1': <String, dynamic>{'id': 'remote-1', 'provider': 'pexels'},
    });
    await firstUpdate.future;

    final repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical, syncService: syncService);
    await repository.toggleFavourite(userId: 'user_b', wall: prismFav('starter-sunset'), currentlyFavourited: false);
    final pendingWall = pexelsFav('pending-2');
    await local.createFavouriteOperation(
      'user_b',
      pendingWall.key,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(pendingWall)),
    );

    final result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue);
    expect(result.data!.map((w) => w.id), unorderedEquals(<String>['remote-1', 'starter-sunset', 'pending-2']));
    expect(firestore.watchCalls, 1);
    expect(firestore.querySpecs, isEmpty);
  });

  test('toggleFavourite seeds shared hydration cache for canonical feed walls so sync performs 0 reads', () async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user_b'
      ..loggedIn = true;
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    final local = _local();
    final guests = tempGuestStore();
    final firestore = _LiveSyncFirestore();
    final canonical = _CountingCanonicalRepository();
    final syncService = FavouritesSyncService(
      firestore,
      local,
      GuestFavouritesMerger(firestore, guests, local),
      canonical,
    );
    addTearDown(syncService.stop);

    final updateDone = Completer<FavouritesSyncUpdate>();
    final sub = syncService.listen((update) {
      if (!updateDone.isCompleted) updateDone.complete(update);
    });
    addTearDown(sub.cancel);

    await syncService.start('user_b');
    final repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical, syncService: syncService);
    const feedWall = PrismFavouriteWall(
      id: 'feed-wall-1',
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: 'feed-wall-1',
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/feed-thumb.jpg',
        ),
        review: true,
        collections: <String>['premium'],
        firestoreDocumentId: 'doc-feed-wall-1',
      ),
    );

    await repository.toggleFavourite(userId: 'user_b', wall: feedWall, currentlyFavourited: false);
    firestore.emit(<String, Map<String, dynamic>>{'feed-wall-1': favouriteWallToDoc(feedWall)});
    final synced = await updateDone.future;

    expect((synced.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect((synced.items.single as PrismFavouriteWall).wallpaper.firestoreDocumentId, 'doc-feed-wall-1');
    expect(canonical.calls, isEmpty);
  });

  test('server-confirmed empty favourites clear the stale local snapshot', () async {
    final local = _local();
    await local.updateWallSnapshot('user_b', (_) => <FavouriteWallEntity>[prismFav('removed_elsewhere')]);
    final repository = FavouriteWallsRepositoryImpl(
      _MetadataFirestore(),
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final result = await repository.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue);
    expect(result.data, isEmpty);
    expect(await local.readWallSnapshot('user_b'), isEmpty);
  });

  test('failed refresh returns the full favourite snapshot saved before restart', () async {
    final directory = await Directory.systemTemp.createTemp('prism-favourites-test-');
    final store = tempGuestStore();
    final local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favourites', directory: directory),
    );
    final online = FavouriteWallsRepositoryImpl(
      _MetadataFirestore(),
      local,
      store,
      EmptyCanonicalWallpaperRepository(),
    );
    await online.toggleFavourite(userId: 'user_b', wall: prismFav('saved_wall'), currentlyFavourited: false);

    final restarted = FavouriteWallsRepositoryImpl(
      _MetadataFirestore()..queryError = StateError('offline'),
      FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: DurableJsonStore('favourites', directory: directory),
      ),
      store,
      EmptyCanonicalWallpaperRepository(),
    );

    final Result<List<FavouriteWallEntity>> result = await restarted.fetchFavourites(userId: 'user_b');

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(result.data!.single.id, 'saved_wall');
    expect(result.data!.single.fullUrl, prismFav('saved_wall').fullUrl);
    await directory.delete(recursive: true);
  });

  test('an old acknowledgement cannot replace a newer desired revision or another account', () async {
    final directory = await Directory.systemTemp.createTemp('prism-favourite-outbox-');
    final local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favourites', directory: directory),
    );
    final first = await local.createFavouriteOperation('account_a', 'wall', desired: true, wall: <String, Object?>{});
    final latest = await local.createFavouriteOperation('account_a', 'wall', desired: false, wall: <String, Object?>{});
    await local.createFavouriteOperation('account_b', 'wall', desired: true, wall: <String, Object?>{});

    expect(
      await local.updateFavouriteOperationStatus(
        'account_a',
        'wall',
        first['operationId']! as String,
        status: 'synced',
      ),
      isFalse,
    );
    expect((await local.readFavouriteOperation('account_a', 'wall'))!['operationId'], latest['operationId']);
    expect((await local.readFavouriteOperation('account_a', 'wall'))!['status'], 'pending');
    expect((await local.readFavouriteOperation('account_b', 'wall'))!['status'], 'pending');
    await directory.delete(recursive: true);
  });

  test('a delayed retry skips an operation superseded by a newer desired revision', () async {
    final local = _local();
    final first = await local.createFavouriteOperation('owner', 'wall', desired: true, wall: <String, Object?>{});
    final Completer<void> delayedSend = Completer<void>();
    final Completer<void> sendStarted = Completer<void>();
    final send = local.runFavouriteOperationsIfCurrent(
      'owner',
      <String, String>{'wall': first['operationId']! as String},
      () {
        sendStarted.complete();
        return delayedSend.future;
      },
    );
    await sendStarted.future;
    final newerIntent = local.createFavouriteOperation('owner', 'wall', desired: false, wall: <String, Object?>{});
    delayedSend.complete();
    expect(await send, isTrue);
    final latest = await newerIntent;
    var staleSendCount = 0;

    final bool staleWasSent = await local.runFavouriteOperationsIfCurrent('owner', <String, String>{
      'wall': first['operationId']! as String,
    }, () async => staleSendCount++);

    expect(staleWasSent, isFalse);
    expect(staleSendCount, 0);
    expect((await local.readFavouriteOperation('owner', 'wall'))!['operationId'], latest['operationId']);
    expect((await local.readFavouriteOperation('owner', 'wall'))!['desired'], isFalse);
    expect((await local.readFavouriteOperation('owner', 'wall'))!['status'], 'pending');
  });

  test('large favourite snapshots are sharded and remain readable as one snapshot', () async {
    final durable = _MemoryDurableStore();
    final local = FavoritesLocalDataSource(InMemoryLocalStore(), durableStore: durable);
    final metadata = List<FavouriteWallEntity>.generate(
      1200,
      (index) => prismFav('large-$index', category: 'metadata' * 80),
    );

    await local.updateWallSnapshot('large-owner', (_) => metadata);

    expect(await local.readWallSnapshot('large-owner'), hasLength(1200));
    expect(durable.records.keys.where((key) => key.startsWith('large-owner::snapshot:')), hasLength(greaterThan(1)));
  });

  test('clearAll deletes in batches, skips blank ids and updates the local cache', () async {
    final local = _local();
    final ids = List<String>.generate(450, (i) => 'w$i');
    for (final id in ids) {
      await local.setWallFavourite('u', id, true);
    }
    final firestore = _BatchingFirestore();
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final result = await repository.clearAll(userId: 'u', wallIds: <String>[...ids, ' ', 'w0']);

    expect(result.isSuccess, isTrue);
    expect(firestore.batches.map((batch) => batch.length), <int>[400, 50]);
    expect(firestore.batches.first.first, 'usersv2/u/images/w0');
    expect(firestore.writes, isEmpty);
    expect(local.isWallFavourite('u', 'w0'), isFalse);
    expect(local.isWallFavourite('u', 'w449'), isFalse);
  });

  test('clearAll failure keeps the local cache and reports an error', () async {
    final local = _local();
    await local.setWallFavourite('u', 'w1', true);
    final firestore = _BatchingFirestore()..batchError = FirestoreError(message: 'denied', code: 'permission-denied');
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    final result = await repository.clearAll(userId: 'u', wallIds: <String>['w1']);

    expect(result.isFailure, isTrue);
    expect(local.isWallFavourite('u', 'w1'), isTrue);
    expect((await local.readFavouriteOperation('u', 'w1'))!['status'], 'rejected');
  });

  group('offline writes', () {
    test('offline toggleFavourite returns immediately without waiting for 8s write timeout', () {
      fakeAsync((async) {
        final local = _local();
        final repository = FavouriteWallsRepositoryImpl(
          _OfflineWriteFirestore(),
          local,
          unusedGuestStore(),
          EmptyCanonicalWallpaperRepository(),
          connectivity: _AlwaysOfflineConnectivity(),
        );
        Result<bool>? result;

        repository
            .toggleFavourite(userId: 'u', wall: prismFav('w-fast'), currentlyFavourited: false)
            .then((value) => result = value);
        async.flushMicrotasks();

        expect(result?.isSuccess, isTrue, reason: 'known offline toggle must not block for 8s _writeTimeout');
        expect(result?.data, isTrue);
        expect(local.isWallFavourite('u', 'w-fast'), isTrue);
        Map<String, Object?>? op;
        unawaited(local.readFavouriteOperation('u', 'w-fast').then((value) => op = value));
        async.flushMicrotasks();
        expect(op?['status'], 'pending');
      });
    });

    test('a heart tap with no network finishes after 8 seconds, keeps the local heart and reports success', () {
      fakeAsync((async) {
        final local = _local();
        final repository = FavouriteWallsRepositoryImpl(
          _OfflineWriteFirestore(),
          local,
          unusedGuestStore(),
          EmptyCanonicalWallpaperRepository(),
        );
        Result<bool>? result;

        repository
            .toggleFavourite(userId: 'u', wall: prismFav('w1'), currentlyFavourited: false)
            .then((value) => result = value);
        async.elapse(const Duration(seconds: 7));
        expect(result, isNull);
        expect(local.isWallFavourite('u', 'w1'), isTrue, reason: 'the local heart flips before the server answers');

        async.elapse(const Duration(seconds: 2));

        expect(result?.isSuccess, isTrue);
        expect(result?.data, isTrue);
        expect(local.isWallFavourite('u', 'w1'), isTrue);
        Map<String, Object?>? operation;
        unawaited(local.readFavouriteOperation('u', 'w1').then((value) => operation = value));
        async.flushMicrotasks();
        expect(operation?['status'], 'pending');
      });
    });

    test('an offline removal also clears the local heart at once and succeeds after the timeout', () {
      fakeAsync((async) {
        final local = _local();
        local.setWallFavourite('u', 'w1', true);
        async.flushMicrotasks();
        final repository = FavouriteWallsRepositoryImpl(
          _OfflineWriteFirestore(),
          local,
          unusedGuestStore(),
          EmptyCanonicalWallpaperRepository(),
        );
        Result<bool>? result;

        repository
            .toggleFavourite(userId: 'u', wall: prismFav('w1'), currentlyFavourited: true)
            .then((value) => result = value);
        async.elapse(const Duration(seconds: 9));

        expect(result?.data, isFalse);
        expect(local.isWallFavourite('u', 'w1'), isFalse);
      });
    });

    test('permission-denied rolls the local heart back and reports a failure', () async {
      final local = _local();
      final firestore = _OfflineWriteFirestore()..writeError = FirestoreError(message: 'no', code: 'permission-denied');
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final result = await repository.toggleFavourite(userId: 'u', wall: prismFav('w1'), currentlyFavourited: false);

      expect(result.isFailure, isTrue);
      expect(local.isWallFavourite('u', 'w1'), isFalse);
      expect((await local.readFavouriteOperation('u', 'w1'))!['status'], 'rejected');
    });

    test('an immediate unavailable error keeps the durable favourite intent pending', () async {
      final local = _local();
      final firestore = _OfflineWriteFirestore()..writeError = FirestoreError(message: 'offline', code: 'unavailable');
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final result = await repository.toggleFavourite(userId: 'u', wall: prismFav('w1'), currentlyFavourited: false);

      expect(result.isSuccess, isTrue);
      expect(local.isWallFavourite('u', 'w1'), isTrue);
      expect((await local.readFavouriteOperation('u', 'w1'))!['status'], 'pending');
    });

    test('an immediate unavailable clear keeps removals pending without restoring local hearts', () async {
      final local = _local();
      await local.setWallFavourite('u', 'w1', true);
      final firestore = _OfflineWriteFirestore()..writeError = FirestoreError(message: 'offline', code: 'unavailable');
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final result = await repository.clearAll(userId: 'u', wallIds: <String>['w1']);

      expect(result.isSuccess, isTrue);
      expect(local.isWallFavourite('u', 'w1'), isFalse);
      expect((await local.readFavouriteOperation('u', 'w1'))!['status'], 'pending');
    });

    test('clearAll with no network finishes after the timeout and keeps the hearts cleared', () {
      fakeAsync((async) {
        final local = _local();
        local.setWallFavourite('u', 'w1', true);
        async.flushMicrotasks();
        final repository = FavouriteWallsRepositoryImpl(
          _OfflineWriteFirestore(),
          local,
          unusedGuestStore(),
          EmptyCanonicalWallpaperRepository(),
        );
        Result<bool>? result;

        repository.clearAll(userId: 'u', wallIds: <String>['w1']).then((value) => result = value);
        async.elapse(const Duration(seconds: 9));

        expect(result?.isSuccess, isTrue);
        expect(local.isWallFavourite('u', 'w1'), isFalse);
      });
    });
  });

  group('favouritedAt', () {
    test('every source writes favouritedAt and keeps the one the entity already has', () async {
      final firestore = _MetadataFirestore();
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        _local(),
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );
      final DateTime stamped = DateTime.utc(2026, 5);

      for (final FavouriteWallEntity wall in <FavouriteWallEntity>[
        prismFav('p'),
        wallhavenFav('h'),
        pexelsFav('x'),
        legacyFav('l'),
      ]) {
        await repository.toggleFavourite(userId: 'u', wall: wall, currentlyFavourited: false);
      }
      await repository.toggleFavourite(
        userId: 'u',
        wall: pexelsFav('stamped').withFavouritedAt(stamped),
        currentlyFavourited: false,
      );

      for (final write in firestore.writes) {
        expect(write.data!['favouritedAt'], isA<DateTime>(), reason: '${write.id} has favouritedAt');
      }
      expect(firestore.writes.last.data!['favouritedAt'], stamped);
    });

    test('a fetched list is ordered by favouritedAt, falling back to createdAt for older docs', () async {
      final firestore = _MetadataFirestore(
        onQuery: (_) => <FakeDocRow>[
          (
            id: 'old_upload',
            data: <String, dynamic>{'id': 'old_upload', 'provider': 'prism', 'createdAt': '2026-01-10T00:00:00Z'},
          ),
          (
            id: 'new_save',
            data: <String, dynamic>{
              'id': 'new_save',
              'provider': 'pexels',
              'createdAt': '2026-01-01T00:00:00Z',
              'favouritedAt': '2026-03-01T00:00:00Z',
            },
          ),
          (
            id: 'mid_save',
            data: <String, dynamic>{
              'id': 'mid_save',
              'provider': 'prism',
              'createdAt': '2025-01-01T00:00:00Z',
              'favouritedAt': '2026-02-01T00:00:00Z',
            },
          ),
        ],
      );
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        _local(),
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final result = await repository.fetchFavourites(userId: 'u');

      expect(result.data!.map((wall) => wall.id), <String>['new_save', 'mid_save', 'old_upload']);
      expect(result.data!.first.favouritedAt, DateTime.utc(2026, 3));
    });
  });

  group('guest favourites', () {
    test('a guest cannot add or pin a favourite', () async {
      final firestore = _MetadataFirestore();
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(firestore, local, store, EmptyCanonicalWallpaperRepository());
      final wall = pexelsFav('g1');
      await store.put(wall.id, favouriteWallToDoc(wall));
      final before = await store.readAll();

      final add = await repository.toggleFavourite(userId: '', wall: prismFav('g2'), currentlyFavourited: false);
      final pin = await repository.setPinned(userId: '', wall: wall, pinnedAt: DateTime.utc(2026));

      expect(add.isSuccess, isFalse);
      expect(pin.isSuccess, isFalse);
      expect(firestore.writes, isEmpty);
      expect(local.isWallFavourite('', 'g2'), isFalse);
      expect(await store.readAll(), before);
    });

    test('a guest removes, clears and restores the favourites on this device', () async {
      final firestore = _MetadataFirestore();
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(firestore, local, store, EmptyCanonicalWallpaperRepository());
      final walls = <FavouriteWallEntity>[pexelsFav('g1'), prismFav('g2'), prismFav('g3')];
      for (final wall in walls) {
        await store.put(wall.id, favouriteWallToDoc(wall));
      }
      Future<List<String>> ids() async =>
          (await repository.fetchFavourites(userId: '')).data!.map((wall) => wall.id).toList();
      expect(await ids(), unorderedEquals(<String>['g1', 'g2', 'g3']));

      final toggled = await repository.toggleFavourite(userId: '', wall: walls[2], currentlyFavourited: true);
      expect(toggled.data, isFalse);
      expect(local.isWallFavourite('', walls[2].key), isFalse);
      expect(await ids(), unorderedEquals(<String>['g1', 'g2']));

      // The store holds a Pexels wall under its raw ID, and the grid sends its key.
      expect((await repository.clearAll(userId: '', wallIds: <String>[walls[0].key])).isSuccess, isTrue);
      expect(local.isWallFavourite('', walls[0].key), isFalse);
      expect(await ids(), <String>['g2']);

      expect((await repository.restoreMany(userId: '', walls: <FavouriteWallEntity>[walls[0]])).isSuccess, isTrue);
      expect(local.isWallFavourite('', walls[0].key), isTrue);
      expect(await ids(), unorderedEquals(<String>['g1', 'g2']));
      expect(firestore.writes, isEmpty);
    });

    test('putting a favourite back into a full guest list clears the heart of the wall that dropped out', () async {
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(
        _MetadataFirestore(),
        local,
        store,
        EmptyCanonicalWallpaperRepository(),
      );
      await seedGuestFavouritesSnapshot(<String, Map<String, Object?>>{
        for (int i = 0; i < GuestFavouritesStore.maxItems; i++)
          'w$i': <String, Object?>{'id': 'w$i', 'provider': 'Prism'},
      });
      expect((await repository.fetchFavourites(userId: '')).data, hasLength(GuestFavouritesStore.maxItems));
      expect(local.isWallFavourite('', 'w0'), isTrue);

      final restored = await repository.restoreMany(userId: '', walls: <FavouriteWallEntity>[prismFav('back')]);

      expect(restored.isSuccess, isTrue);
      expect((await store.readAll()).containsKey('w0'), isFalse);
      expect(local.isWallFavourite('', 'w0'), isFalse);
      expect(local.isWallFavourite('', 'w1'), isTrue);
      expect(local.isWallFavourite('', 'back'), isTrue);
      expect((await local.readWallSnapshot('')).map((wall) => wall.key), isNot(contains('w0')));
    });

    test('existing guest favourites remain readable', () async {
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(
        _MetadataFirestore(),
        local,
        store,
        EmptyCanonicalWallpaperRepository(),
      );
      await store.put('g1', favouriteWallToDoc(pexelsFav('g1')));
      await store.put('g2', favouriteWallToDoc(prismFav('g2')));

      final fetched = await repository.fetchFavourites(userId: '');
      expect(fetched.data!.map((wall) => wall.id), unorderedEquals(<String>['g1', 'g2']));
      expect((await store.readAll()).keys, unorderedEquals(<String>['g1', 'g2']));
    });

    test('restoring guest favourites keeps two sources with the same raw ID separate', () async {
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(
        _MetadataFirestore(),
        local,
        store,
        EmptyCanonicalWallpaperRepository(),
      );
      final FavouriteWallEntity prismWall = prismFav('123', createdAt: DateTime.utc(2026, 2, 2));
      final FavouriteWallEntity pexelsWall = pexelsFav('123', createdAt: DateTime.utc(2026, 2));

      final Result<bool> restored = await repository.restoreMany(
        userId: '',
        walls: <FavouriteWallEntity>[prismWall, pexelsWall],
      );

      expect(restored.isSuccess, isTrue);
      final List<FavouriteWallEntity> fetched = (await repository.fetchFavourites(userId: '')).data!;
      expect(fetched.map((wall) => wall.key), unorderedEquals(<String>['123', 'pexels_123']));
      expect(local.isWallFavourite('', '123'), isTrue);
      expect(local.isWallFavourite('', 'pexels_123'), isTrue);

      // Removing only the Pexels wall leaves the Prism wall with the same raw ID intact.
      expect((await repository.clearAll(userId: '', wallIds: <String>['pexels_123'])).isSuccess, isTrue);
      final List<FavouriteWallEntity> afterRemove = (await repository.fetchFavourites(userId: '')).data!;
      expect(afterRemove.map((wall) => wall.key), <String>['123']);
    });

    test('restoring guest favourites writes oldest first so capacity eviction keeps the newest', () async {
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(
        _MetadataFirestore(),
        local,
        store,
        EmptyCanonicalWallpaperRepository(),
      );
      // Ordered newest first, matching FavouriteWallsBloc state.items.
      final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[
        for (int i = 205; i >= 1; i--) prismFav('w$i', createdAt: DateTime.utc(2026).add(Duration(minutes: i))),
      ];

      final Result<bool> restored = await repository.restoreMany(userId: '', walls: walls);

      expect(restored.isSuccess, isTrue);
      final List<FavouriteWallEntity> fetched = (await repository.fetchFavourites(userId: '')).data!;
      expect(fetched, hasLength(200));
      expect(fetched.first.id, 'w205');
      expect(fetched.last.id, 'w6');
    });

    test('a guest can remove and restore a bundled starter wall without writing to Firestore', () async {
      final firestore = _MetadataFirestore();
      final local = _local();
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(firestore, local, store, EmptyCanonicalWallpaperRepository());
      final FavouriteWallEntity starter = prismFav('starter-sunset');
      await store.put(starter.id, favouriteWallToDoc(starter));

      expect((await repository.clearAll(userId: '', wallIds: <String>[starter.key])).isSuccess, isTrue);
      expect((await repository.fetchFavourites(userId: '')).data, isEmpty);
      expect(local.isWallFavourite('', starter.key), isFalse);

      expect((await repository.restoreMany(userId: '', walls: <FavouriteWallEntity>[starter])).isSuccess, isTrue);
      expect((await repository.fetchFavourites(userId: '')).data!.map((wall) => wall.key), <String>['starter-sunset']);
      expect(local.isWallFavourite('', starter.key), isTrue);
      expect(firestore.writes, isEmpty);
    });
  });

  test('signed-in bundled starter favourites are stored locally without outbox or Firestore writes', () async {
    final local = _local();
    final firestore = _MetadataFirestore();
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );
    final starter = prismFav('starter-sunset');

    final result = await repository.toggleFavourite(userId: 'account', wall: starter, currentlyFavourited: false);

    expect(result.isSuccess, isTrue);
    expect(firestore.writes, isEmpty);
    expect((await local.readFavouriteOperation('account', 'starter-sunset')), isNull);
    expect((await local.readWallSnapshot('account')).single.id, 'starter-sunset');

    final fetched = await repository.fetchFavourites(userId: 'account');
    expect(fetched.data!.single.id, 'starter-sunset');
    expect(firestore.querySpecs, hasLength(1));
    expect(firestore.writes, isEmpty);
  });

  test('clearing a signed-in bundled starter does not enqueue a Firestore delete', () async {
    final local = _local();
    final firestore = _MetadataFirestore();
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );
    final starter = prismFav('starter-sunset');
    await local.updateWallSnapshot('account', (_) => <FavouriteWallEntity>[starter]);
    await local.setWallFavourite('account', starter.id, true);

    final result = await repository.clearAll(userId: 'account', wallIds: <String>[starter.id]);

    expect(result.isSuccess, isTrue);
    expect(firestore.writes, isEmpty);
    expect((await local.readFavouriteOperation('account', starter.id)), isNull);
    expect(local.isWallFavourite('account', starter.id), isFalse);
    expect(await local.readWallSnapshot('account'), isEmpty);
  });

  group('favourites from two sources with one id (#524)', () {
    const String images = 'usersv2/u/images';
    late _MetadataFirestore firestore;
    late FavouriteWallsRepositoryImpl repository;

    setUp(() {
      firestore = _MetadataFirestore();
      firestore.onQuery = (_) => <FakeDocRow>[
        for (final MapEntry<String, Map<String, dynamic>> doc in (firestore.docs[images] ?? const {}).entries)
          (id: doc.key, data: doc.value),
      ];
      repository = FavouriteWallsRepositoryImpl(
        firestore,
        _local(),
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );
    });

    test('a Wallhaven and a Pexels favourite with the same id are both kept', () async {
      await repository.toggleFavourite(userId: 'u', wall: wallhavenFav('123456'), currentlyFavourited: false);
      await repository.toggleFavourite(userId: 'u', wall: pexelsFav('123456'), currentlyFavourited: false);

      expect(firestore.docs[images]!.keys, unorderedEquals(<String>['wallhaven_123456', 'pexels_123456']));
      final fetched = await repository.fetchFavourites(userId: 'u');
      expect(
        fetched.data!.map((wall) => wall.source),
        unorderedEquals(<WallpaperSource>[WallpaperSource.wallhaven, WallpaperSource.pexels]),
      );

      await repository.toggleFavourite(userId: 'u', wall: pexelsFav('123456'), currentlyFavourited: true);

      expect(firestore.docs[images]!.keys, <String>['wallhaven_123456']);
      final after = await repository.fetchFavourites(userId: 'u');
      expect(after.data!.single.source, WallpaperSource.wallhaven);
    });

    test('a Prism favourite keeps its raw id, which the server counts', () async {
      await repository.toggleFavourite(userId: 'u', wall: prismFav('AB1CDEFGHI'), currentlyFavourited: false);

      expect(firestore.docs[images]!.keys, <String>['AB1CDEFGHI']);
    });

    test('removing a favourite an older build saved under the raw id deletes that doc, not another source', () async {
      firestore.docs[images] = <String, Map<String, dynamic>>{
        'abc123': <String, dynamic>{'id': 'abc123', 'provider': 'wallhaven'},
        '777': <String, dynamic>{'id': '777', 'provider': 'pexels'},
      };

      await repository.toggleFavourite(userId: 'u', wall: wallhavenFav('abc123'), currentlyFavourited: true);
      await repository.toggleFavourite(userId: 'u', wall: wallhavenFav('777'), currentlyFavourited: true);

      expect(firestore.docs[images]!.keys, <String>['777']);
    });

    test('pinning a favourite an older build saved under the raw id pins that doc', () async {
      firestore.docs[images] = <String, Map<String, dynamic>>{
        '777': <String, dynamic>{'id': '777', 'provider': 'pexels'},
      };
      await repository.fetchFavourites(userId: 'u');
      final DateTime pinnedAt = DateTime.utc(2026, 11, 8);

      final result = await repository.setPinned(userId: 'u', wall: pexelsFav('777'), pinnedAt: pinnedAt);

      expect(result.isSuccess, isTrue);
      expect(firestore.docs[images]!['777']!['pinnedAt'], pinnedAt);
      expect(firestore.docs[images]!.containsKey('pexels_777'), isFalse);
    });

    test('a raw-id doc and a qualified doc for one wall show once', () async {
      firestore.docs[images] = <String, Map<String, dynamic>>{
        'abc123': <String, dynamic>{'id': 'abc123', 'provider': 'wallhaven'},
        'wallhaven_abc123': <String, dynamic>{'id': 'abc123', 'provider': 'wallhaven'},
      };

      final fetched = await repository.fetchFavourites(userId: 'u');

      expect(fetched.data, hasLength(1));
      await repository.toggleFavourite(userId: 'u', wall: wallhavenFav('abc123'), currentlyFavourited: true);
      expect(firestore.docs[images], isEmpty);
    });

    test('an offline legacy lookup keeps the delete pending and does not delete a colliding source doc', () async {
      final _HangingLegacyLookupFirestore offline = _HangingLegacyLookupFirestore(hangingId: '777');
      offline.docs[images] = <String, Map<String, dynamic>>{
        '777': <String, dynamic>{'id': '777', 'provider': 'pexels'},
      };
      final local = _local();
      final repo = FavouriteWallsRepositoryImpl(
        offline,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final result = await repo.toggleFavourite(userId: 'u', wall: wallhavenFav('777'), currentlyFavourited: true);

      expect(result.isSuccess, isTrue);
      expect(offline.docs[images]!.containsKey('777'), isTrue);
      final operations = await local.readFavouriteOperations('u');
      expect(operations['wallhaven_777']?['status'], 'pending');
    });
  });

  test('toggleFavourite writes favouritedAt and fetch maps it back', () async {
    final local = _local();
    final firestore = _MetadataFirestore();
    final repository = FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    await repository.toggleFavourite(userId: 'u', wall: prismFav('p1'), currentlyFavourited: false);

    expect(firestore.writes.single.data!['favouritedAt'], isA<DateTime>());

    final stamp = DateTime.utc(2026, 3, 4);
    final reader = _MetadataFirestore(
      onQuery: (_) => <FakeDocRow>[
        (id: 'd1', data: <String, dynamic>{'id': 'p1', 'provider': 'prism', 'favouritedAt': stamp}),
      ],
    );
    final result = await FavouriteWallsRepositoryImpl(
      reader,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    ).fetchFavourites(userId: 'u');

    expect(result.data!.single.favouritedAt, stamp);
  });

  test('older favourite docs keep a null favourite time and can use createdAt', () async {
    final createdAt = DateTime.utc(2022, 5, 6);
    final local = _local();
    final firestore = _MetadataFirestore(
      onQuery: (_) => <FakeDocRow>[
        (id: 'old', data: <String, dynamic>{'id': 'old', 'provider': 'prism', 'createdAt': createdAt}),
      ],
    );

    final result = await FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    ).fetchFavourites(userId: 'u');

    expect(result.data!.single.favouritedAt, isNull);
    expect(result.data!.single.addedAt, createdAt);
  });

  test('restoring a removed favourite preserves its original favourite time', () async {
    final stamp = DateTime.utc(2026, 3, 4);
    final local = _local();
    final firestore = _MetadataFirestore();

    await FavouriteWallsRepositoryImpl(
      firestore,
      local,
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    ).toggleFavourite(
      userId: 'u',
      wall: prismFav('p1', favouritedAt: stamp),
      currentlyFavourited: false,
    );

    expect(firestore.writes.single.data!['favouritedAt'], stamp);
  });

  test('restoring a removed pinned favourite does not restore its old pin', () async {
    final FavouriteWallEntity wall = prismFav('p1').withPinnedAt(DateTime.utc(2026, 3, 4));
    final _MetadataFirestore firestore = _MetadataFirestore();
    final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(
      firestore,
      _local(),
      unusedGuestStore(),
      EmptyCanonicalWallpaperRepository(),
    );

    await repository.toggleFavourite(userId: 'u', wall: wall, currentlyFavourited: false);

    expect(firestore.writes.single.data!.containsKey('pinnedAt'), isFalse);
  });

  group('setPinned', () {
    test('signed-in pin writes pinnedAt to the account doc and the local snapshot', () async {
      final stamp = DateTime.utc(2026, 10, 29, 9);
      final local = _local();
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('p1')]);
      final firestore = _PinWriteFirestore();
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: prismFav('p1'), pinnedAt: stamp);

      expect(result.isSuccess, isTrue, reason: result.failure?.message);
      expect(firestore.writes.single.op, 'update');
      expect(firestore.writes.single.collection, 'usersv2/u1/images');
      expect(firestore.writes.single.id, 'p1');
      expect(firestore.writes.single.data, <String, dynamic>{'pinnedAt': stamp});
      expect(firestore.sourceTags, <String>['favourite_walls.pin']);
      final List<FavouriteWallEntity> snapshot = await local.readWallSnapshot('u1');
      expect(snapshot.single.id, 'p1');
      expect(snapshot.single.pinnedAt, stamp);
    });

    test('signed-in unpin writes the delete sentinel and clears the local snapshot', () async {
      final local = _local();
      await local.updateWallSnapshot(
        'u1',
        (_) => <FavouriteWallEntity>[prismFav('p1').withPinnedAt(DateTime.utc(2026))],
      );
      final firestore = _PinWriteFirestore();
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: prismFav('p1'));

      expect(result.isSuccess, isTrue, reason: result.failure?.message);
      expect(firestore.writes.single.op, 'update');
      expect(firestore.writes.single.collection, 'usersv2/u1/images');
      expect(firestore.writes.single.id, 'p1');
      expect(firestore.writes.single.data!.keys, <String>['pinnedAt']);
      expect(firestore.writes.single.data!['pinnedAt'], isA<FieldValue>());
      expect(firestore.sourceTags, <String>['favourite_walls.pin']);
      final List<FavouriteWallEntity> snapshot = await local.readWallSnapshot('u1');
      expect(snapshot.single.pinnedAt, isNull);
    });

    test('a permission error returns an error and rolls the local snapshot back to the old pin', () async {
      final oldPin = DateTime.utc(2026, 4);
      final local = _local();
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('p1').withPinnedAt(oldPin)]);
      final firestore = _PinWriteFirestore()
        ..updateError = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
      final repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: prismFav('p1').withPinnedAt(oldPin));

      expect(result.isFailure, isTrue);
      expect(result.failure, isA<ServerFailure>());
      final List<FavouriteWallEntity> snapshot = await local.readWallSnapshot('u1');
      expect(snapshot.single.pinnedAt, oldPin);
      expect(snapshot.single.syncStatus, FavouriteSyncStatus.synced);
      expect(await local.readFavouriteOperation('u1', 'p1'), isNull);
    });

    test('a timed out pin keeps the optimistic pin without a favourite-add journal entry', () async {
      final DateTime pin = DateTime.utc(2026, 5, 6);
      final FavoritesLocalDataSource local = _local();
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('p1')]);
      final _PinWriteFirestore firestore = _PinWriteFirestore()..updateError = TimeoutException('offline');
      final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: prismFav('p1'), pinnedAt: pin);

      expect(result.isSuccess, isTrue);
      expect((await local.readWallSnapshot('u1')).single.pinnedAt, pin);
      expect(await local.readFavouriteOperation('u1', 'p1'), isNull);
    });

    test('pinning a rejected addition keeps its rejected status and updated wall data', () async {
      final DateTime pin = DateTime.utc(2026, 5, 6);
      final FavoritesLocalDataSource local = _local();
      final FavouriteWallEntity wall = prismFav('p1');
      await local.updateWallSnapshot(
        'u1',
        (_) => <FavouriteWallEntity>[wall.withSyncStatus(FavouriteSyncStatus.rejected)],
      );
      final Map<String, Object?> operation = await local.createFavouriteOperation(
        'u1',
        wall.id,
        desired: true,
        wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
      );
      await local.updateFavouriteOperationStatus(
        'u1',
        wall.id,
        operation['operationId']! as String,
        status: 'rejected',
      );
      final _PinWriteFirestore firestore = _PinWriteFirestore();
      final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: wall, pinnedAt: pin);

      final Map<String, Object?> updatedOperation = (await local.readFavouriteOperation('u1', 'p1'))!;
      expect(result.isSuccess, isTrue);
      expect(updatedOperation['status'], 'rejected');
      expect(Map<String, Object?>.from(updatedOperation['wall']! as Map)['pinnedAt'], pin.toIso8601String());
      expect(firestore.writes, isEmpty);
      expect((await local.readWallSnapshot('u1')).single.pinnedAt, pin);
    });

    test('pinning a favourite with a pending removal does not replace the removal', () async {
      final FavoritesLocalDataSource local = _local();
      final FavouriteWallEntity wall = prismFav('p1');
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[wall]);
      final Map<String, Object?> operation = await local.createFavouriteOperation(
        'u1',
        wall.id,
        desired: false,
        wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
      );
      final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(
        _PinWriteFirestore(),
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(
        userId: 'u1',
        wall: wall,
        pinnedAt: DateTime.utc(2026, 5, 6),
      );

      expect(result.isFailure, isTrue);
      expect(await local.readFavouriteOperation('u1', wall.id), operation);
      expect((await local.readWallSnapshot('u1')).single.pinnedAt, isNull);
    });

    test('a missing server favourite rolls back and is never queued as an add', () async {
      final DateTime pin = DateTime.utc(2026, 5, 6);
      final FavoritesLocalDataSource local = _local();
      await local.updateWallSnapshot('u1', (_) => <FavouriteWallEntity>[prismFav('p1')]);
      final _PinWriteFirestore firestore = _PinWriteFirestore()
        ..updateError = FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
      final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(
        firestore,
        local,
        unusedGuestStore(),
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(userId: 'u1', wall: prismFav('p1'), pinnedAt: pin);

      expect(result.isFailure, isTrue);
      expect((await local.readWallSnapshot('u1')).single.pinnedAt, isNull);
      expect(await local.readFavouriteOperation('u1', 'p1'), isNull);
      expect(firestore.writes, isEmpty);
    });

    test('a guest pin leaves the stored document unchanged', () async {
      final stamp = DateTime.utc(2026, 10, 29, 9);
      final firestore = _PinWriteFirestore();
      final store = tempGuestStore();
      await store.put('g1', <String, dynamic>{
        'id': 'g1',
        'provider': 'Pexels',
        'url': 'https://example.com/stored.jpg',
        'thumb': 'https://example.com/stored-thumb.jpg',
      });
      final repository = FavouriteWallsRepositoryImpl(firestore, _local(), store, EmptyCanonicalWallpaperRepository());
      final before = await store.readAll();

      final Result<void> pinned = await repository.setPinned(userId: '', wall: pexelsFav('g1'), pinnedAt: stamp);

      expect(pinned.isSuccess, isFalse);
      expect(firestore.writes, isEmpty);
      expect(firestore.sourceTags, isEmpty);
      expect(await store.readAll(), before);
    });

    test('a guest pin of a wall missing from the guest store fails and writes nothing', () async {
      final store = tempGuestStore();
      final repository = FavouriteWallsRepositoryImpl(
        _PinWriteFirestore(),
        _local(),
        store,
        EmptyCanonicalWallpaperRepository(),
      );

      final Result<void> result = await repository.setPinned(
        userId: '',
        wall: pexelsFav('gone'),
        pinnedAt: DateTime.utc(2026),
      );

      expect(result.isSuccess, isFalse);
      expect(await store.readAll(), isEmpty);
    });
  });
}

/// Records the sourceTag of each update and can fail updates, for the pin writes.
class _PinWriteFirestore extends _MetadataFirestore {
  final List<String> sourceTags = <String>[];
  Object? updateError;

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) {
    sourceTags.add(sourceTag);
    final Object? error = updateError;
    if (error != null) return Future<void>.error(error);
    return super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }
}
