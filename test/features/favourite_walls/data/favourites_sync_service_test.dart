import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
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
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_feed_cache_local_data_source.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';
import '../support/canonical_fixture.dart';
import '../support/fav_fixtures.dart';
import '../support/guest_store_fixture.dart';
import '../support/merge_firestore.dart';

class _CanonicalRepository extends EmptyCanonicalWallpaperRepository {
  Future<Result<PrismWallpaper?>> Function(String)? lookup;
  final List<String> reads = <String>[];

  @override
  Future<Result<PrismWallpaper?>> fetchCanonicalById(String id) async {
    reads.add(id);
    return lookup == null ? Result.success(null) : await lookup!(id);
  }
}

PrismWallpaper _canonical({List<String> collections = const <String>['premium']}) => PrismWallpaper(
  core: const WallpaperCore(
    id: 'a',
    source: WallpaperSource.prism,
    fullUrl: '',
    thumbnailUrl: 'https://example.com/current-thumb.jpg',
  ),
  collections: collections,
);

class _WatchFirestore extends MergeFirestore {
  Object? writeError;
  Object? updateError;
  Future<void> Function()? beforeWrite;

  @override
  Future<void> setDoc(
    String collection,
    String docId,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) async {
    await beforeWrite?.call();
    if (writeError != null) throw writeError!;
    await super.setDoc(collection, docId, data, merge: merge, sourceTag: sourceTag);
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    if (updateError != null) throw updateError!;
    await super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }

  final List<FirestoreQuerySpec> watched = <FirestoreQuerySpec>[];
  final List<void Function(Map<String, Map<String, dynamic>> docs, bool fromCache)> emitters = [];
  Completer<void> _cancelledSignal = Completer<void>();
  int cancelled = 0;

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    watched.add(spec);
    final StreamController<({List<T> items, bool isFromCache})> controller =
        StreamController<({List<T> items, bool isFromCache})>(
          onCancel: () {
            cancelled++;
            if (!_cancelledSignal.isCompleted) _cancelledSignal.complete();
          },
          sync: true,
        );
    emitters.add((docs, fromCache) {
      controller.add((items: docs.entries.map((e) => map(e.value, e.key)).toList(), isFromCache: fromCache));
    });
    return controller.stream;
  }

  void emit(Map<String, Map<String, dynamic>> docs, {bool fromCache = false}) => emitters.last(docs, fromCache);

  Future<void> waitForCancellation(int count) async {
    while (cancelled < count) {
      final signal = _cancelledSignal.future;
      await signal;
      _cancelledSignal = Completer<void>();
    }
  }
}

class _RecordingFavoritesLocalDataSource extends FavoritesLocalDataSource {
  _RecordingFavoritesLocalDataSource(super.store, {super.durableStore, super.opsStore});

  Future<void> Function()? afterNextSnapshotRead;

  @override
  Future<List<FavouriteWallEntity>> readWallSnapshot(String userId) async {
    final afterRead = afterNextSnapshotRead;
    afterNextSnapshotRead = null;
    final snapshot = await super.readWallSnapshot(userId);
    await afterRead?.call();
    return snapshot;
  }

  final List<({String wallId, String status, bool changed})> statusUpdates =
      <({String wallId, String status, bool changed})>[];
  Completer<void> _statusSignal = Completer<void>();
  int activeOperationReads = 0;
  Completer<void> _operationReadsDrained = Completer<void>()..complete();

  @override
  Future<Map<String, Map<String, Object?>>> readFavouriteOperations(String userId) async {
    activeOperationReads++;
    if (activeOperationReads == 1) _operationReadsDrained = Completer<void>();
    try {
      return await super.readFavouriteOperations(userId);
    } finally {
      activeOperationReads--;
      if (activeOperationReads == 0 && !_operationReadsDrained.isCompleted) _operationReadsDrained.complete();
    }
  }

  Future<void> waitForOperationReadsToDrain() async {
    while (activeOperationReads > 0) {
      await _operationReadsDrained.future;
    }
  }

  @override
  Future<bool> updateFavouriteOperationStatus(
    String userId,
    String wallId,
    String operationId, {
    required String status,
    String? error,
  }) async {
    final bool changed = await super.updateFavouriteOperationStatus(
      userId,
      wallId,
      operationId,
      status: status,
      error: error,
    );
    statusUpdates.add((wallId: wallId, status: status, changed: changed));
    if (!_statusSignal.isCompleted) _statusSignal.complete();
    return changed;
  }

  Future<void> waitForStatus(String wallId, String status) async {
    while (!statusUpdates.any((update) => update.wallId == wallId && update.status == status && update.changed)) {
      final signal = _statusSignal.future;
      await signal;
      _statusSignal = Completer<void>();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => Directory.systemTemp.path,
  );
  late _WatchFirestore firestore;
  late _RecordingFavoritesLocalDataSource local;
  late GuestFavouritesStore guests;
  late FavouritesSyncService service;
  late _CanonicalRepository canonical;
  late List<FavouritesSyncUpdate> updates;
  Completer<void> updateSignal = Completer<void>();

  setUp(() {
    updateSignal = Completer<void>();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u'
      ..loggedIn = true;
    firestore = _WatchFirestore();
    local = _RecordingFavoritesLocalDataSource(InMemoryLocalStore());
    guests = tempGuestStore();
    canonical = _CanonicalRepository();
    service = FavouritesSyncService(firestore, local, GuestFavouritesMerger(firestore, guests, local), canonical);
    addTearDown(() async {
      await service.stop();
      await local.waitForOperationReadsToDrain();
    });
    updates = <FavouritesSyncUpdate>[];
    service.listen((update) {
      updates.add(update);
      if (!updateSignal.isCompleted) updateSignal.complete();
    });
  });

  tearDown(() async {
    await service.stop();
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  Future<void> waitForUpdateCount(int count) async {
    while (updates.length < count) {
      final signal = updateSignal.future;
      await signal;
      updateSignal = Completer<void>();
    }
  }

  test('watches the signed-in user images with the sync source tag', () async {
    await service.start('u');

    expect(firestore.watched.single.collection, 'usersv2/u/images');
    expect(firestore.watched.single.sourceTag, 'favourite_walls.watch');
    expect(firestore.watched.single.isStream, isTrue);
  });

  test('live and cached snapshots reuse session canonical cache and refresh on new session', () async {
    canonical.lookup = (_) async => Result.success(_canonical());
    await service.start('u');
    final saved = <String, Map<String, dynamic>>{
      'a': <String, dynamic>{
        'id': 'a',
        'provider': 'prism',
        'collections': <String>['free'],
        'url': 'https://example.com/saved.jpg',
        'thumb': 'https://example.com/saved-thumb.jpg',
      },
    };
    firestore.emit(saved);
    await waitForUpdateCount(1);
    expect((updates.last.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect(updates.last.items.single.fullUrl, '');
    expect(canonical.reads, <String>['a']);

    // Subsequent cache and server snapshots reuse cached canonical metadata with 0 redundant reads.
    firestore.emit(saved, fromCache: true);
    await waitForUpdateCount(2);
    expect((updates.last.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect(canonical.reads, <String>['a']);

    canonical.lookup = (_) async => Result.success(_canonical(collections: <String>['free']));
    firestore.emit(saved);
    await waitForUpdateCount(3);
    expect((updates.last.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
    expect(canonical.reads, <String>['a']);

    // Stopping and starting a new session clears the cache and hydrates fresh canonical metadata.
    await service.stop();
    await service.start('u');
    firestore.emit(saved);
    await waitForUpdateCount(4);
    expect((updates.last.items.single as PrismFavouriteWall).wallpaper.collections, <String>['free']);
    expect(canonical.reads, <String>['a', 'a']);
    expect((await local.readWallSnapshot('u')).single.fullUrl, 'https://example.com/saved.jpg');
  });

  test(
    'cache snapshot skips network hydration, server snapshot batches 65 walls in 3 queries, and toggles read 0 redundant ids',
    () async {
      final wallsById = <String, Map<String, dynamic>>{
        for (int i = 1; i <= 66; i++)
          'wall-$i': <String, dynamic>{
            'id': 'wall-$i',
            'wallpaper_url': '',
            'originalProtected': true,
            'wallpaper_thumb': 'https://example.com/canonical-$i.jpg',
            'review': true,
            'collections': <String>['premium'],
          },
      };
      final batchFirestore = _WatchFirestore()
        ..onQuery = (spec) {
          if (spec.collection != FirebaseCollections.walls) return const <FakeDocRow>[];
          final idFilter = spec.filters.singleWhere((f) => f.field == 'id');
          final List<Object?> ids = idFilter.value! as List<Object?>;
          return <FakeDocRow>[
            for (final Object? id in ids)
              if (wallsById[id] case final Map<String, dynamic> data) (id: 'doc-$id', data: data),
          ];
        };
      final prismRepo = PrismWallpaperRepositoryImpl(
        batchFirestore,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      final batchedService = FavouritesSyncService(
        batchFirestore,
        local,
        GuestFavouritesMerger(batchFirestore, guests, local),
        prismRepo,
      );
      addTearDown(batchedService.stop);

      final batchedUpdates = <FavouritesSyncUpdate>[];
      var signal = Completer<void>();
      final sub = batchedService.listen((update) {
        batchedUpdates.add(update);
        if (!signal.isCompleted) signal.complete();
      });
      addTearDown(sub.cancel);

      Future<void> waitForBatched(int count) async {
        while (batchedUpdates.length < count) {
          final f = signal.future;
          await f;
          signal = Completer<void>();
        }
      }

      await batchedService.start('u');
      final initialDocs = <String, Map<String, dynamic>>{
        for (int i = 1; i <= 65; i++)
          'wall-$i': <String, dynamic>{
            'id': 'wall-$i',
            'provider': 'prism',
            'url': 'https://example.com/saved-$i.jpg',
            'thumb': 'https://example.com/saved-thumb-$i.jpg',
            'collections': <String>['free'],
          },
      };

      // 1. Initial cache snapshot publishes immediately with 0 walls queries.
      batchFirestore.emit(initialDocs, fromCache: true);
      await waitForBatched(1);
      expect(batchedUpdates.last.items, hasLength(65));
      expect(batchFirestore.querySpecs.where((s) => s.collection == FirebaseCollections.walls), isEmpty);

      // 2. Server snapshot hydrates all 65 Prism walls in 3 batched whereIn(30) serverOnly queries.
      batchFirestore.emit(initialDocs);
      await waitForBatched(2);
      final serverWallQueries = batchFirestore.querySpecs
          .where((s) => s.collection == FirebaseCollections.walls)
          .toList();
      expect(serverWallQueries, hasLength(3));
      for (final spec in serverWallQueries) {
        expect(spec.cachePolicy, FirestoreCachePolicy.serverOnly);
        final idFilter = spec.filters.singleWhere((f) => f.field == 'id');
        expect(idFilter.op, FirestoreFilterOp.whereIn);
      }
      expect((batchedUpdates.last.items.first as PrismFavouriteWall).wallpaper.collections, <String>['premium']);

      // 3. Re-emitting the same snapshot performs 0 redundant reads.
      batchFirestore.emit(initialDocs);
      await waitForBatched(3);
      expect(batchFirestore.querySpecs.where((s) => s.collection == FirebaseCollections.walls), hasLength(3));

      // 4. Adding 1 unhydrated wall hydrates ONLY that 1 wall (0 redundant reads for the 65 already-hydrated IDs).
      final withAdded = <String, Map<String, dynamic>>{
        ...initialDocs,
        'wall-66': <String, dynamic>{
          'id': 'wall-66',
          'provider': 'prism',
          'url': 'https://example.com/saved-66.jpg',
          'thumb': 'https://example.com/saved-thumb-66.jpg',
        },
      };
      batchFirestore.emit(withAdded);
      await waitForBatched(4);
      final afterAddQueries = batchFirestore.querySpecs
          .where((s) => s.collection == FirebaseCollections.walls)
          .toList();
      expect(afterAddQueries, hasLength(4));
      expect(afterAddQueries.last.filters.singleWhere((f) => f.field == 'id').value, <String>['wall-66']);
      expect(
        (batchedUpdates.last.items.singleWhere((w) => w.id == 'wall-66') as PrismFavouriteWall).wallpaper.collections,
        <String>['premium'],
      );

      // 5. Removing 1 wall performs 0 walls queries.
      batchFirestore.emit(initialDocs);
      await waitForBatched(5);
      expect(batchFirestore.querySpecs.where((s) => s.collection == FirebaseCollections.walls), hasLength(4));
    },
  );

  for (final outcome in <String>['missing', 'offline', 'throws']) {
    test('$outcome canonical lookup preserves saved reference and metadata', () async {
      canonical.lookup = (_) async {
        if (outcome == 'throws') throw StateError('unavailable');
        return outcome == 'offline' ? Result.error(const NetworkFailure('offline')) : Result.success(null);
      };
      await service.start('u');
      firestore.emit(<String, Map<String, dynamic>>{
        'a': <String, dynamic>{
          'id': 'a',
          'provider': 'prism',
          'collections': <String>['free'],
          'url': 'https://example.com/saved.jpg',
          'thumb': 'https://example.com/saved-thumb.jpg',
          'favouritedAt': DateTime.utc(2026, 1, 2),
        },
      });
      await waitForUpdateCount(1);
      final wall = updates.single.items.single as PrismFavouriteWall;
      expect(wall.id, 'a');
      expect(wall.fullUrl, 'https://example.com/saved.jpg');
      expect(wall.thumbnailUrl, 'https://example.com/saved-thumb.jpg');
      expect(wall.wallpaper.collections, <String>['free']);
      expect(wall.favouritedAt, DateTime.utc(2026, 1, 2));
      expect(wall.syncStatus, FavouriteSyncStatus.synced);
    });
  }

  test('bundled starters and external favourites publish without canonical reads', () async {
    await service.start('u');
    firestore.emit(<String, Map<String, dynamic>>{
      'starter-sunset': <String, dynamic>{'id': 'starter-sunset', 'provider': 'prism'},
      'external': <String, dynamic>{'id': 'external', 'provider': 'pexels', 'url': 'https://example.com/external.jpg'},
    });
    await waitForUpdateCount(1);
    expect(updates.single.items.map((wall) => wall.id), <String>['starter-sunset', 'external']);
    expect(canonical.reads, isEmpty);
  });

  for (final change in <String>['stop', 'switch', 'restart']) {
    test('canonical lookup completed after $change cannot publish or replace latest', () async {
      final started = Completer<void>();
      final pending = Completer<Result<PrismWallpaper?>>();
      canonical.lookup = (_) {
        started.complete();
        return pending.future;
      };
      await service.start('u');
      firestore.emit(<String, Map<String, dynamic>>{
        'a': <String, dynamic>{
          'id': 'a',
          'provider': 'prism',
          'collections': <String>['free'],
        },
      });
      await started.future;
      await service.stop();
      if (change != 'stop') {
        if (change == 'switch') app_state.prismUser.id = 'v';
        await service.start(change == 'switch' ? 'v' : 'u');
        firestore.emit(<String, Map<String, dynamic>>{
          'current': <String, dynamic>{'id': 'current', 'provider': 'pexels'},
        });
        await waitForUpdateCount(1);
      }
      pending.complete(Result.success(_canonical()));
      await Future<void>.delayed(Duration.zero);
      expect(
        updates.map((update) => update.items.map((wall) => wall.id).toList()).toList(),
        change == 'stop'
            ? <List<String>>[]
            : <List<String>>[
                <String>['current'],
              ],
      );
      final late = <FavouritesSyncUpdate>[];
      final sub = service.listen(late.add);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(
        late.map((update) => update.items.map((wall) => wall.id).toList()).toList(),
        change == 'stop'
            ? <List<String>>[]
            : <List<String>>[
                <String>['current'],
              ],
      );
    });
  }

  test('rejected operation publishes canonical collections and retains rejected status', () async {
    canonical.lookup = (_) async => Result.success(_canonical());
    firestore.writeError = FirestoreError(code: 'permission-denied', message: 'denied');
    await local.createFavouriteOperation(
      'u',
      'a',
      desired: true,
      wall: <String, Object?>{
        'id': 'a',
        'provider': 'prism',
        'collections': <String>['free'],
        'url': 'https://example.com/saved.jpg',
        'thumb': 'https://example.com/saved-thumb.jpg',
      },
    );
    await service.start('u');
    await waitForUpdateCount(1);
    final wall = updates.single.items.single as PrismFavouriteWall;
    expect(wall.wallpaper.collections, <String>['premium']);
    expect(wall.fullUrl, '');
    expect(wall.syncStatus, FavouriteSyncStatus.rejected);
    expect((await local.readFavouriteOperation('u', 'a'))!['status'], 'rejected');
  });

  test('rejection racing server preparation preserves remote additions and deletions', () async {
    await local.mergeServerWallSnapshot('u', const <FavouriteWallEntity>[
      PexelsFavouriteWall(
        id: 'c',
        wallpaper: PexelsWallpaper(
          core: WallpaperCore(id: 'c', source: WallpaperSource.pexels, fullUrl: '', thumbnailUrl: ''),
        ),
      ),
    ]);
    final writeStarted = Completer<void>();
    final writeGate = Completer<void>();
    firestore.beforeWrite = () {
      writeStarted.complete();
      return writeGate.future;
    };
    firestore.writeError = FirestoreError(code: 'permission-denied', message: 'denied');
    await local.createFavouriteOperation(
      'u',
      'a',
      desired: true,
      wall: <String, Object?>{'id': 'a', 'provider': 'pexels'},
    );
    await service.start('u');
    await writeStarted.future;
    final readStarted = Completer<void>();
    final readGate = Completer<void>();
    local.afterNextSnapshotRead = () {
      readStarted.complete();
      return readGate.future;
    };
    firestore.emit(<String, Map<String, dynamic>>{
      'b': <String, dynamic>{'id': 'b', 'provider': 'pexels'},
    });
    await readStarted.future;
    writeGate.complete();
    await local.waitForStatus('a', 'rejected');
    await Future<void>.delayed(Duration.zero);
    readGate.complete();
    await waitForUpdateCount(1);
    expect(updates.last.items.map((wall) => wall.id), unorderedEquals(<String>['a', 'b']));
    expect((await local.readWallSnapshot('u')).map((wall) => wall.id), unorderedEquals(<String>['a', 'b']));
    expect(local.isWallFavourite('u', 'pexels_b'), isTrue);
    expect(local.isWallFavourite('u', 'pexels_c'), isFalse);
    expect(updates.last.items.singleWhere((wall) => wall.id == 'a').syncStatus, FavouriteSyncStatus.rejected);
  });

  for (final olderPublication in <String>['snapshot', 'status']) {
    test('older $olderPublication hydration cannot replace newer rejected canonical update', () async {
      final writeGate = Completer<void>();
      final lookupStarted = Completer<void>();
      final olderLookup = Completer<Result<PrismWallpaper?>>();
      firestore.beforeWrite = () => writeGate.future;
      firestore.writeError = FirestoreError(code: 'permission-denied', message: 'denied');
      var reads = 0;
      canonical.lookup = (_) {
        if (++reads == 1) {
          lookupStarted.complete();
          return olderLookup.future;
        }
        return Future.value(Result.success(_canonical()));
      };
      final saved = <String, dynamic>{
        'id': 'a',
        'provider': 'prism',
        'collections': <String>['free'],
        'url': 'https://example.com/saved.jpg',
        'thumb': 'https://example.com/saved-thumb.jpg',
      };
      await local.createFavouriteOperation('u', 'a', desired: true, wall: saved);
      await service.start('u');
      if (olderPublication == 'snapshot') {
        firestore.emit(<String, Map<String, dynamic>>{'a': saved});
        await lookupStarted.future;
        writeGate.complete();
      } else {
        writeGate.complete();
        await lookupStarted.future;
        firestore.emit(<String, Map<String, dynamic>>{'a': saved});
      }
      await waitForUpdateCount(1);
      expect((updates.single.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
      expect(updates.single.items.single.syncStatus, FavouriteSyncStatus.rejected);
      olderLookup.complete(Result.success(_canonical(collections: <String>['free'])));
      await Future<void>.delayed(Duration.zero);
      expect(updates, hasLength(1));
      final latest = Completer<FavouritesSyncUpdate>();
      final subscription = service.listen(latest.complete);
      final replay = await latest.future;
      await subscription.cancel();
      expect((replay.items.single as PrismFavouriteWall).wallpaper.collections, <String>['premium']);
      expect(replay.items.single.syncStatus, FavouriteSyncStatus.rejected);
    });
  }

  test('a server snapshot replaces the heart set and publishes the walls', () async {
    await local.setWallFavourite('u', 'stale', true);
    await service.start('u');

    firestore.emit(<String, Map<String, dynamic>>{
      'a': <String, dynamic>{'id': 'a', 'provider': 'prism'},
      'b': <String, dynamic>{'id': 'b', 'provider': 'pexels'},
    });
    await waitForUpdateCount(1);

    expect(updates.single.userId, 'u');
    expect(updates.single.items.map((wall) => wall.id), <String>['a', 'b']);
    expect(local.isWallFavourite('u', 'stale'), isFalse);
    expect(local.isWallFavourite('u', 'a'), isTrue);
  });

  test('an empty snapshot from the cache is ignored, an empty one from the server is trusted', () async {
    await local.setWallFavourite('u', 'a', true);
    await service.start('u');

    firestore.emit(const <String, Map<String, dynamic>>{}, fromCache: true);
    expect(updates, isEmpty);
    expect(local.isWallFavourite('u', 'a'), isTrue, reason: 'a cold cache must not wipe the hearts');

    firestore.emit(const <String, Map<String, dynamic>>{});
    await waitForUpdateCount(1);

    expect(updates.single.items, isEmpty);
    expect(local.isWallFavourite('u', 'a'), isFalse);
  });

  test('a non-empty snapshot from the cache is applied', () async {
    await service.start('u');

    firestore.emit(<String, Map<String, dynamic>>{
      'a': <String, dynamic>{'id': 'a', 'provider': 'prism'},
    }, fromCache: true);
    await waitForUpdateCount(1);

    expect(updates.single.items.single.id, 'a');
  });

  test('a late listener gets the latest update at once', () async {
    await service.start('u');
    firestore.emit(<String, Map<String, dynamic>>{
      'a': <String, dynamic>{'id': 'a', 'provider': 'prism'},
    });
    await waitForUpdateCount(1);
    final List<FavouritesSyncUpdate> late = <FavouritesSyncUpdate>[];
    final Completer<void> lateUpdate = Completer<void>();

    final sub = service.listen((update) {
      late.add(update);
      if (!lateUpdate.isCompleted) lateUpdate.complete();
    });
    await lateUpdate.future;
    await sub.cancel();

    expect(late.single.items.single.id, 'a');
  });

  test('starting again for the same user keeps one listener', () async {
    await service.start('u');
    await service.start('u');

    expect(firestore.watched, hasLength(1));
  });

  test('stop cancels the listener and forgets the last update', () async {
    await service.start('u');
    firestore.emit(<String, Map<String, dynamic>>{
      'a': <String, dynamic>{'id': 'a', 'provider': 'prism'},
    });
    await waitForUpdateCount(1);

    await service.stop();
    final List<FavouritesSyncUpdate> late = <FavouritesSyncUpdate>[];
    final sub = service.listen(late.add);
    await sub.cancel();

    expect(firestore.cancelled, 1);
    expect(late, isEmpty);
  });

  test('a snapshot that arrives after the user changed stops the listener and changes nothing', () async {
    await service.start('u');
    app_state.prismUser = app_constants.createGuestPrismUser();

    firestore.emit(<String, Map<String, dynamic>>{
      'a': <String, dynamic>{'id': 'a', 'provider': 'prism'},
    });
    await firestore.waitForCancellation(1);

    expect(updates, isEmpty);
    expect(local.isWallFavourite('u', 'a'), isFalse);
    expect(firestore.cancelled, 1);
  });

  test('starting with a blank user id stops the sync', () async {
    await service.start('u');

    await service.start(' ');

    expect(firestore.cancelled, 1);
  });

  test('starting for an account also merges the guest favourites', () async {
    await guests.put('g1', <String, dynamic>{'id': 'g1', 'provider': 'pexels'});

    await service.start('u');

    expect(firestore.batches.single.sets.single.id, 'pexels_g1');
    expect(await guests.readAll(), isEmpty);
  });

  test('replayed favourite operations restore known date fields before Firestore writes', () async {
    final operation = await local.createFavouriteOperation(
      'u',
      'replayed',
      desired: true,
      wall: <String, Object?>{
        'id': 'replayed',
        'provider': 'Prism',
        'url': 'https://img.test/full.jpg',
        'thumb': 'https://img.test/thumb.jpg',
        'createdAt': '2026-01-02T03:04:05.000Z',
        'favouritedAt': '2026-02-03T04:05:06.000Z',
      },
    );

    await service.start('u');
    await local.waitForStatus('replayed', 'synced');

    expect(firestore.writes.single.data!['createdAt'], DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(firestore.writes.single.data!['favouritedAt'], DateTime.utc(2026, 2, 3, 4, 5, 6));
    expect(firestore.writes.single.data!.containsKey('pinnedAt'), isFalse);
    expect(await local.readFavouriteOperation('u', 'replayed'), isNull);
    expect(operation['status'], 'pending');
  });

  test('an old raw-key queued add writes at the source-qualified key', () async {
    final wall = wallhavenFav('777');
    await local.createFavouriteOperation(
      'u',
      wall.id,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
    );

    await service.start('u');
    await local.waitForStatus(wall.id, 'synced');

    expect(firestore.writes.single.id, 'wallhaven_777');
  });

  test('an old raw-key queued delete does not delete a different source with the same id', () async {
    final wall = wallhavenFav('777');
    await local.createFavouriteOperation(
      'u',
      wall.id,
      desired: false,
      wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
    );
    firestore.docs['usersv2/u/images'] = <String, Map<String, dynamic>>{
      '777': <String, dynamic>{'id': '777', 'provider': 'pexels'},
    };

    await service.start('u');
    await local.waitForStatus(wall.id, 'synced');

    expect(firestore.docs['usersv2/u/images']!.containsKey('777'), isTrue);
    expect(firestore.writes.where((write) => write.op == 'delete').map((write) => write.id), <String>['wallhaven_777']);
  });

  for (final DateTime? nextPin in <DateTime?>[DateTime.utc(2026, 5, 6), null]) {
    final String action = nextPin == null ? 'unpin' : 'pin';
    test('a pending favourite retry preserves a later $action', () async {
      final DateTime oldPin = DateTime.utc(2026, 1, 2);
      final FavouriteWallEntity savedWall = prismFav('replayed').withPinnedAt(nextPin == null ? oldPin : null);
      await local.updateWallSnapshot('u', (_) => <FavouriteWallEntity>[savedWall]);
      await local.createFavouriteOperation(
        'u',
        savedWall.id,
        desired: true,
        wall: Map<String, Object?>.from(favouriteWallToDoc(savedWall)),
      );
      final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical);
      firestore.updateError = TimeoutException('offline');

      await repository.setPinned(userId: 'u', wall: savedWall, pinnedAt: nextPin);
      firestore.updateError = null;
      await service.start('u');
      await local.waitForStatus(savedWall.id, 'synced');

      final Map<String, dynamic> replayed = firestore.writes.singleWhere((write) => write.op == 'set').data!;
      if (nextPin == null) {
        expect(replayed.containsKey('pinnedAt'), isFalse);
      } else {
        expect(replayed['pinnedAt'], nextPin);
      }
    });
  }

  test('a pending pin wins over a stale server snapshot', () async {
    final DateTime oldPin = DateTime.utc(2026, 1, 2);
    final DateTime newPin = DateTime.utc(2026, 5, 6);
    final FavouriteWallEntity wall = prismFav('replayed').withPinnedAt(oldPin);
    await local.updateWallSnapshot('u', (_) => <FavouriteWallEntity>[wall]);
    await local.createFavouriteOperation(
      'u',
      wall.id,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
    );
    final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical);
    firestore.updateError = TimeoutException('offline');
    await repository.setPinned(userId: 'u', wall: wall, pinnedAt: newPin);
    firestore.updateError = null;
    firestore.writeError = TimeoutException('offline');

    await service.start('u');
    await local.waitForStatus(wall.id, 'pending');
    firestore.emit(<String, Map<String, dynamic>>{
      wall.id: <String, dynamic>{'id': wall.id, 'provider': 'prism', 'pinnedAt': oldPin},
    });
    await waitForUpdateCount(1);

    expect(updates.single.items.single.pinnedAt, newPin);
  });

  test('a previously queued bundled starter is never replayed to Firestore', () async {
    await local.createFavouriteOperation(
      'u',
      'starter-sunset',
      desired: true,
      wall: <String, Object?>{
        'id': 'starter-sunset',
        'provider': 'Prism',
        'url': '/tmp/untrusted-starter-path.jpg',
        'thumb': '/tmp/untrusted-starter-path.jpg',
      },
    );

    await service.start('u');
    await local.waitForStatus('starter-sunset', 'synced');

    expect(firestore.writes, isEmpty);
    expect(await local.readFavouriteOperation('u', 'starter-sunset'), isNull);
  });

  test('a failed guest merge does not stop the sync and keeps the guest list', () async {
    await guests.put('g1', <String, dynamic>{'id': 'g1', 'provider': 'pexels'});
    firestore.batchError = StateError('offline');

    await service.start('u');

    expect(firestore.watched, hasLength(1));
    expect((await guests.readAll()).keys, <String>['g1']);
  });

  test('app kill between server write and delete replays on restart and deletes the op', () async {
    final Directory dir = await Directory.systemTemp.createTemp('prism-fav-kill-test-');
    addTearDown(() => dir.delete(recursive: true));
    final Directory snapDir = Directory('${dir.path}/snap');
    final Directory opsDir = Directory('${dir.path}/ops');
    final FavoritesLocalDataSource diskLocal = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favourites', directory: snapDir),
      opsStore: DurableJsonStore('favourites_ops', directory: opsDir),
    );
    final FavouriteWallEntity wall = prismFav('killed-mid-ack');
    final Map<String, Object?> op = await diskLocal.createFavouriteOperation(
      'u',
      wall.key,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
    );
    // Simulate server write succeeding, followed by process kill before delete runs.
    await firestore.setDoc('usersv2/u/images', wall.key, favouriteWallToDoc(wall), sourceTag: 'test');
    expect((await diskLocal.readFavouriteOperation('u', wall.key))?['operationId'], op['operationId']);

    final _RecordingFavoritesLocalDataSource restartedLocal = _RecordingFavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favourites', directory: snapDir),
      opsStore: DurableJsonStore('favourites_ops', directory: opsDir),
    );
    final FavouritesSyncService restartedService = FavouritesSyncService(
      firestore,
      restartedLocal,
      GuestFavouritesMerger(firestore, guests, restartedLocal),
      canonical,
    );
    addTearDown(restartedService.stop);

    await restartedService.start('u');
    await restartedLocal.waitForStatus(wall.key, 'synced');

    expect(await restartedLocal.readFavouriteOperation('u', wall.key), isNull);
    expect(await restartedLocal.readFavouriteOperations('u'), isEmpty);
    expect(firestore.writes.where((write) => write.id == wall.key && write.op == 'set'), hasLength(2));
  });

  test('offline toggle stays pending then sync deletes the record once online', () async {
    final FavouriteWallEntity wall = prismFav('offline-then-online');
    final FavouriteWallsRepositoryImpl repository = FavouriteWallsRepositoryImpl(firestore, local, guests, canonical);
    firestore.writeError = FirestoreError(message: 'offline', code: 'unavailable');

    final Result<bool> result = await repository.toggleFavourite(userId: 'u', wall: wall, currentlyFavourited: false);
    expect(result.isSuccess, isTrue);
    expect((await local.readFavouriteOperation('u', wall.key))?['status'], 'pending');

    firestore.writeError = null;
    await service.start('u');
    await local.waitForStatus(wall.key, 'synced');

    expect(await local.readFavouriteOperation('u', wall.key), isNull);
  });

  test('two users on one phone keep their synced deletions and pending ops isolated', () async {
    final FavouriteWallEntity sharedWall = prismFav('shared-wall');
    final Map<String, Object?> opA = await local.createFavouriteOperation(
      'user-a',
      sharedWall.key,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(sharedWall)),
    );
    final Map<String, Object?> opB = await local.createFavouriteOperation(
      'user-b',
      sharedWall.key,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(sharedWall)),
    );

    expect(
      await local.updateFavouriteOperationStatus(
        'user-a',
        sharedWall.key,
        opA['operationId']! as String,
        status: 'synced',
      ),
      isTrue,
    );
    expect(await local.readFavouriteOperation('user-a', sharedWall.key), isNull);
    final Map<String, Object?>? remainingB = await local.readFavouriteOperation('user-b', sharedWall.key);
    expect(remainingB?['operationId'], opB['operationId']);
    expect(remainingB?['status'], 'pending');
  });
}
