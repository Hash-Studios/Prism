import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../features/favourite_walls/support/fav_fixtures.dart';

import '../../support/in_memory_local_store.dart';

void main() {
  late Directory directory;
  late FavoritesLocalDataSource source;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('prism-favorites-lock-test-');
    source = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favorites-lock-test', directory: directory),
    );
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('snapshot encoding runs outside the calling isolate and survives restart', () async {
    final wall = LegacyFavouriteWall(
      id: 'legacy',
      source: WallpaperSource.unknown,
      legacyPayload: <String, Object?>{
        'url': 'https://example.com/legacy.jpg',
        'probe': _BackgroundOnlyJson(Isolate.current.controlPort),
      },
    );
    await source.updateWallSnapshot('owner', (_) => [prismFav('first'), wall, wall, prismFav('')]);

    final restarted = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favorites-lock-test', directory: directory),
    );
    final walls = await restarted.readWallSnapshot('owner');
    expect(walls.map((wall) => wall.id), unorderedEquals(['first', 'legacy']));
    expect(walls.firstWhere((wall) => wall.id == 'legacy').fullUrl, 'https://example.com/legacy.jpg');
  });

  test('concurrent snapshot updates preserve every change and clear waits for writes', () async {
    await Future.wait([
      for (var index = 0; index < 8; index++)
        source.updateWallSnapshot('owner', (current) => [...current, prismFav('wall-$index')]),
    ]);
    expect(
      (await source.readWallSnapshot('owner')).map((wall) => wall.id),
      unorderedEquals([for (var index = 0; index < 8; index++) 'wall-$index']),
    );
    final write = source.updateWallSnapshot('owner', (current) => [...current, prismFav('last')]);
    final clear = source.clearUser('owner');
    await Future.wait([write, clear]);
    expect(await source.readWallSnapshot('owner'), isEmpty);
    expect(await DurableJsonStore('favorites-lock-test', directory: directory).readAll(), isEmpty);
  });

  test('a queued legacy raw-ID add overlays the qualified wall once', () async {
    final wall = wallhavenFav('same-id');
    await source.createFavouriteOperation(
      'owner',
      wall.id,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
    );

    final walls = await source.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[wall]);

    expect(walls.map((item) => item.key), <String>['wallhaven_same-id']);
    expect(walls.single.syncStatus, FavouriteSyncStatus.pending);
    expect(source.isWallFavourite('owner', 'wallhaven_same-id'), isTrue);
    expect(source.isWallFavourite('owner', 'same-id'), isFalse);
  });

  test('a legacy raw-ID operation status does not leak to another source', () async {
    await source.updateWallSnapshot('owner', (_) => <FavouriteWallEntity>[wallhavenFav('same-id')]);
    await source.createFavouriteOperation(
      'owner',
      'same-id',
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(pexelsFav('same-id'))),
    );

    final walls = await source.readWallSnapshot('owner');

    expect(walls.single.key, 'wallhaven_same-id');
    expect(walls.single.syncStatus, FavouriteSyncStatus.synced);
  });

  test('a legacy raw-ID operation status does not leak to Prism with the same key', () async {
    await source.updateWallSnapshot('owner', (_) => <FavouriteWallEntity>[prismFav('shared-id')]);
    await source.createFavouriteOperation(
      'owner',
      'shared-id',
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(pexelsFav('shared-id'))),
    );

    final walls = await source.readWallSnapshot('owner');

    expect(walls.single.source, WallpaperSource.prism);
    expect(walls.single.syncStatus, FavouriteSyncStatus.synced);
  });

  test('multi-shard snapshots retain unicode, dates and pins, then remove old shards', () async {
    final saved = DateTime.utc(2026, 1, 2);
    final pinned = DateTime.utc(2026, 1, 3);
    final author = '雪' * 90000;
    await source.updateWallSnapshot(
      'owner',
      (_) => [
        prismFav('first', author: author, favouritedAt: saved).withPinnedAt(pinned),
        prismFav('second', author: author, favouritedAt: saved),
      ],
    );
    final store = DurableJsonStore('favorites-lock-test', directory: directory);
    expect((await store.read('owner::snapshot'))?['shardCount'], 2);
    final walls = await source.readWallSnapshot('owner');
    expect(walls, hasLength(2));
    expect(walls.first.authorName, author);
    expect(walls.first.favouritedAt, saved);
    expect(walls.first.pinnedAt, pinned);

    await source.updateWallSnapshot('owner', (_) => []);
    expect(await source.readWallSnapshot('owner'), isEmpty);
    expect((await store.readAll()).keys, ['owner::snapshot']);
  });

  test('failed snapshot keeps the previous generation and permits a later write', () async {
    await source.updateWallSnapshot('owner', (_) => [prismFav('saved')]);
    await expectLater(
      source.updateWallSnapshot(
        'owner',
        (_) => [
          prismFav('partial', author: 'x' * 300000),
          prismFav('too-large', author: 'x' * DurableJsonStore.maxRecordBytes),
        ],
      ),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );
    expect((await source.readWallSnapshot('owner')).single.id, 'saved');
    await source.updateWallSnapshot('owner', (current) => [...current, prismFav('next')]);
    expect((await source.readWallSnapshot('owner')).map((wall) => wall.id), unorderedEquals(['saved', 'next']));
  });

  test('custom snapshot chunker is used when provided', () async {
    var chunkerCalled = false;
    final customSource = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favorites-chunker-test', directory: directory),
      snapshotChunker: (docs) async {
        chunkerCalled = true;
        return [docs];
      },
    );
    await customSource.updateWallSnapshot('owner', (_) => [prismFav('w1')]);
    expect(chunkerCalled, isTrue);
  });

  test('a stalled send does not block local reads or newer intent writes', () async {
    const String owner = 'favorites-lock-owner';
    final Map<String, Object?> oldOperation = await source.createFavouriteOperation(
      owner,
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final Completer<void> sendStarted = Completer<void>();
    final Completer<void> releaseSend = Completer<void>();
    final Future<bool> oldSend = source.runFavouriteOperationsIfCurrent(
      owner,
      <String, String>{'wall-1': oldOperation['operationId']! as String},
      () async {
        sendStarted.complete();
        await releaseSend.future;
      },
    );
    Map<String, Object?>? currentBeforeRelease;
    Map<String, Object?>? newOperation;
    try {
      await sendStarted.future.timeout(const Duration(seconds: 10));
      currentBeforeRelease = await source.readFavouriteOperation(owner, 'wall-1').timeout(const Duration(seconds: 10));
      newOperation = await source
          .createFavouriteOperation(owner, 'wall-1', desired: false, wall: <String, Object?>{'id': 'wall-1'})
          .timeout(const Duration(seconds: 10));
    } finally {
      releaseSend.complete();
      await oldSend;
    }

    expect(currentBeforeRelease?['operationId'], oldOperation['operationId']);
    expect(newOperation['revision'], 2);
    expect(await oldSend, isTrue);
    expect(
      await source.updateFavouriteOperationStatus(
        owner,
        'wall-1',
        oldOperation['operationId']! as String,
        status: 'synced',
      ),
      isFalse,
    );
    expect((await source.readFavouriteOperation(owner, 'wall-1'))?['status'], 'pending');
    expect((await source.readFavouriteOperation(owner, 'wall-1'))?['desired'], false);
  });

  test('synced status deletes the record and returns true while rejected keeps it', () async {
    final Map<String, Object?> op = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final String opId = op['operationId']! as String;

    expect(await source.updateFavouriteOperationStatus('owner', 'wall-1', opId, status: 'synced'), isTrue);
    expect(await source.readFavouriteOperation('owner', 'wall-1'), isNull);
    expect(await source.readFavouriteOperations('owner'), isEmpty);

    final Map<String, Object?> rejectedOp = await source.createFavouriteOperation(
      'owner',
      'wall-2',
      desired: true,
      wall: <String, Object?>{'id': 'wall-2'},
    );
    expect(
      await source.updateFavouriteOperationStatus(
        'owner',
        'wall-2',
        rejectedOp['operationId']! as String,
        status: 'rejected',
        error: 'permission-denied',
      ),
      isTrue,
    );
    final Map<String, Map<String, Object?>> remaining = await source.readFavouriteOperations('owner');
    expect(remaining.keys, <String>['wall-2']);
    expect(remaining['wall-2']?['status'], 'rejected');
    expect(remaining['wall-2']?['error'], 'permission-denied');
  });

  test('operationId stays unique across delete so a late callback cannot delete a new op', () async {
    final Map<String, Object?> first = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final String firstId = first['operationId']! as String;
    expect(await source.updateFavouriteOperationStatus('owner', 'wall-1', firstId, status: 'synced'), isTrue);
    expect(await source.readFavouriteOperation('owner', 'wall-1'), isNull);

    final Map<String, Object?> second = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: false,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final String secondId = second['operationId']! as String;
    expect(second['revision'], 1);
    expect(secondId, isNot(firstId));
    expect(await source.updateFavouriteOperationStatus('owner', 'wall-1', firstId, status: 'synced'), isFalse);
    final Map<String, Object?>? current = await source.readFavouriteOperation('owner', 'wall-1');
    expect(current?['operationId'], secondId);
    expect(current?['desired'], isFalse);
    expect(current?['status'], 'pending');
  });

  test('quick un-favourite then favourite while first send is in flight keeps the newest op', () async {
    final Map<String, Object?> firstAdd = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final Completer<void> sendStarted = Completer<void>();
    final Completer<void> releaseSend = Completer<void>();
    final Future<bool> firstSend = source.runFavouriteOperationsIfCurrent(
      'owner',
      <String, String>{'wall-1': firstAdd['operationId']! as String},
      () async {
        sendStarted.complete();
        await releaseSend.future;
      },
    );
    await sendStarted.future;
    final Map<String, Object?> remove = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: false,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final Map<String, Object?> reAdd = await source.createFavouriteOperation(
      'owner',
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    releaseSend.complete();
    expect(await firstSend, isTrue);

    expect(
      await source.updateFavouriteOperationStatus(
        'owner',
        'wall-1',
        firstAdd['operationId']! as String,
        status: 'synced',
      ),
      isFalse,
    );
    expect(remove['operationId'], isNot(reAdd['operationId']));
    final Map<String, Object?>? latest = await source.readFavouriteOperation('owner', 'wall-1');
    expect(latest?['operationId'], reAdd['operationId']);
    expect(latest?['desired'], isTrue);
    expect(latest?['status'], 'pending');
  });

  test('legacy synced leftovers are excluded, deleted without deadlock, and isolated per user', () async {
    final DurableJsonStore snapStore = DurableJsonStore(
      'legacy-snap',
      directory: Directory(p.join(directory.path, 's')),
    );
    final DurableJsonStore opsStore = DurableJsonStore('legacy-ops', directory: Directory(p.join(directory.path, 'o')));
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: snapStore,
      opsStore: opsStore,
    );
    await opsStore.write('user-a::op:old-synced', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:old-synced:1',
      'desired': true,
      'status': 'synced',
      'wall': favouriteWallToDoc(
        prismFav('old-synced'),
      ).map((String k, dynamic v) => MapEntry<String, Object?>(k, v is DateTime ? v.toIso8601String() : v)),
    });
    await opsStore.write('user-a::op:still-pending', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:still-pending:1',
      'desired': true,
      'status': 'pending',
      'wall': <String, Object?>{'id': 'still-pending', 'provider': 'prism'},
    });
    await opsStore.write('user-b::op:old-synced', <String, Object?>{
      'owner': 'user-b',
      'revision': 1,
      'operationId': 'user-b:old-synced:1',
      'desired': true,
      'status': 'synced',
      'wall': <String, Object?>{'id': 'old-synced', 'provider': 'prism'},
    });
    await local.updateWallSnapshot('user-a', (_) => <FavouriteWallEntity>[prismFav('old-synced')]);

    // readWallSnapshot and mergeServerWallSnapshot run inside _serialize; must not deadlock.
    await local.readWallSnapshot('user-a').timeout(const Duration(seconds: 5));
    await local
        .mergeServerWallSnapshot('user-a', <FavouriteWallEntity>[prismFav('old-synced')])
        .timeout(const Duration(seconds: 5));

    final Map<String, Map<String, Object?>> aOps = await local.readFavouriteOperations('user-a');
    expect(aOps.keys, <String>['still-pending']);
    expect(await opsStore.read('user-a::op:old-synced'), isNull);
    expect(await opsStore.read('user-a::op:still-pending'), isNotNull);
    expect(await opsStore.read('user-b::op:old-synced'), isNotNull);

    final Map<String, Map<String, Object?>> bOps = await local.readFavouriteOperations('user-b');
    expect(bOps, isEmpty);
    expect(await opsStore.read('user-b::op:old-synced'), isNull);
  });

  test('concurrent createFavouriteOperation wins over stale synced cleanup', () async {
    final Completer<void> deleteReached = Completer<void>();
    final Completer<void> allowDelete = Completer<void>();
    final _HookedOpsStore opsStore = _HookedOpsStore(
      onDelete: (String key) async {
        if (!deleteReached.isCompleted) deleteReached.complete();
        await allowDelete.future;
      },
    );
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: _CountingDurableStore(),
      opsStore: opsStore,
    );
    await opsStore.write('user-a::op:wall-1', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:wall-1:1',
      'desired': true,
      'status': 'synced',
      'wall': <String, Object?>{'id': 'wall-1'},
    });

    final Future<Map<String, Map<String, Object?>>> readFuture = local.readFavouriteOperations('user-a');
    await deleteReached.future;
    final Future<Map<String, Object?>> createFuture = local.createFavouriteOperation(
      'user-a',
      'wall-1',
      desired: false,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    allowDelete.complete();
    final Map<String, Map<String, Object?>> ops = await readFuture;
    final Map<String, Object?> created = await createFuture;

    expect(ops, isEmpty);
    final Map<String, Object?>? stored = await local.readFavouriteOperation('user-a', 'wall-1');
    expect(stored?['operationId'], created['operationId']);
    expect(stored?['status'], 'pending');
    expect(stored?['desired'], isFalse);
  });

  test('stale synced cleanup ignores a record replaced before the serialized delete runs', () async {
    final Completer<void> readAllReturned = Completer<void>();
    final Completer<void> allowCleanup = Completer<void>();
    final _HookedOpsStore opsStore = _HookedOpsStore(
      afterReadAll: () async {
        if (!readAllReturned.isCompleted) readAllReturned.complete();
        await allowCleanup.future;
      },
    );
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: _CountingDurableStore(),
      opsStore: opsStore,
    );
    await opsStore.write('user-a::op:wall-1', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:wall-1:1',
      'desired': true,
      'status': 'synced',
      'wall': <String, Object?>{'id': 'wall-1'},
    });

    final Future<Map<String, Map<String, Object?>>> readFuture = local.readFavouriteOperations('user-a');
    await readAllReturned.future;
    // Simulate another isolate/instance replacing the record before cleanup acquires _serialize.
    await opsStore.write('user-a::op:wall-1', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:wall-1:1:new',
      'desired': false,
      'status': 'pending',
      'wall': <String, Object?>{'id': 'wall-1'},
    });
    allowCleanup.complete();
    final Map<String, Map<String, Object?>> ops = await readFuture;

    expect(ops, isEmpty);
    final Map<String, Object?>? stored = await local.readFavouriteOperation('user-a', 'wall-1');
    expect(stored?['operationId'], 'user-a:wall-1:1:new');
    expect(stored?['status'], 'pending');
    expect(opsStore.deleteCalls, 0);
  });

  test('failed stale synced delete does not fail readFavouriteOperations or readWallSnapshot', () async {
    final _HookedOpsStore opsStore = _HookedOpsStore(
      onDelete: (String key) async => throw const FileSystemException('readonly'),
    );
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: _CountingDurableStore(),
      opsStore: opsStore,
    );
    await opsStore.write('user-a::op:old', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:old:1',
      'desired': true,
      'status': 'synced',
      'wall': <String, Object?>{'id': 'old'},
    });
    await opsStore.write('user-a::op:pending', <String, Object?>{
      'owner': 'user-a',
      'revision': 1,
      'operationId': 'user-a:pending:1',
      'desired': true,
      'status': 'pending',
      'wall': <String, Object?>{'id': 'pending'},
    });

    final Map<String, Map<String, Object?>> ops = await local.readFavouriteOperations('user-a');
    expect(ops.keys, <String>['pending']);
    expect(await local.readWallSnapshot('user-a'), isEmpty);
    expect(opsStore.deleteCalls, greaterThanOrEqualTo(1));
  });

  test('mergeServerWallSnapshot skips unchanged snapshot and prefs writes but rewrites on diff or damage', () async {
    final _CountingLocalStore prefs = _CountingLocalStore();
    final _CountingDurableStore snapStore = _CountingDurableStore();
    final _HookedOpsStore opsStore = _HookedOpsStore();
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(prefs, durableStore: snapStore, opsStore: opsStore);
    final DateTime t1 = DateTime.utc(2026);
    final DateTime t2 = DateTime.utc(2026, 1, 2);
    final FavouriteWallEntity w1 = prismFav('w1', createdAt: t1, favouritedAt: t1);
    final FavouriteWallEntity w2 = prismFav('w2', createdAt: t2, favouritedAt: t2);

    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[w1, w2]);
    final int writesAfterSeed = snapStore.writeCalls;
    final int prefsAfterSeed = prefs.setCalls;

    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[w2, w1]);
    expect(snapStore.writeCalls, writesAfterSeed);
    expect(prefs.setCalls, prefsAfterSeed);

    // Same wall IDs and entity fields, but a JSON doc field differs.
    final LegacyFavouriteWall l1 = LegacyFavouriteWall(
      id: 'leg-1',
      source: WallpaperSource.unknown,
      favouritedAt: t1,
      legacyPayload: <String, Object?>{'url': 'https://example.com/a.jpg', 'createdAt': t1, 'extra': 'one'},
    );
    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[l1]);
    final int writesAfterLeg = snapStore.writeCalls;
    final int prefsAfterLeg = prefs.setCalls;

    final LegacyFavouriteWall l1Changed = LegacyFavouriteWall(
      id: 'leg-1',
      source: WallpaperSource.unknown,
      favouritedAt: t1,
      legacyPayload: <String, Object?>{'url': 'https://example.com/a.jpg', 'createdAt': t1, 'extra': 'two'},
    );
    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[l1Changed]);
    expect(snapStore.writeCalls, greaterThan(writesAfterLeg));
    expect(prefs.setCalls, prefsAfterLeg);

    // Missing shard must trigger rewrite.
    final Map<String, Object?> manifest = snapStore.records['owner::snapshot']!;
    final String generation = manifest['generation']! as String;
    final int writesBeforeMissing = snapStore.writeCalls;
    snapStore.records.remove('owner::snapshot:$generation:0');
    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[l1Changed]);
    expect(snapStore.writeCalls, greaterThan(writesBeforeMissing));

    // Damaged shard (invalid walls list) must trigger rewrite.
    final Map<String, Object?> manifest2 = snapStore.records['owner::snapshot']!;
    final String generation2 = manifest2['generation']! as String;
    final int writesBeforeDamaged = snapStore.writeCalls;
    snapStore.records['owner::snapshot:$generation2:0'] = <String, Object?>{'walls': 'corrupt'};
    await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[l1Changed]);
    expect(snapStore.writeCalls, greaterThan(writesBeforeDamaged));
  });

  test('missing real shard file on disk triggers rewrite on mergeServerWallSnapshot', () async {
    final DateTime t1 = DateTime.utc(2026);
    final FavouriteWallEntity w1 = prismFav('w1', createdAt: t1, favouritedAt: t1);
    await source.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[w1]);
    final DurableJsonStore store = DurableJsonStore('favorites-lock-test', directory: directory);
    final Map<String, Object?> manifest = (await store.read('owner::snapshot'))!;
    final String generation = manifest['generation']! as String;
    final String shardKey = 'owner::snapshot:$generation:0';
    final String hash = sha256.convert(utf8.encode(shardKey)).toString();
    final File shardFile = File(p.join(directory.path, '$hash.json'));
    expect(await shardFile.exists(), isTrue);
    await shardFile.writeAsString('{broken json');

    await source.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[w1]);

    final Map<String, Object?> newManifest = (await store.read('owner::snapshot'))!;
    expect(newManifest['generation'], isNot(generation));
    expect((await source.readWallSnapshot('owner')).single.id, 'w1');
  });
}

class _CountingLocalStore implements LocalStore {
  final Map<String, Object?> _values = <String, Object?>{};
  int setCalls = 0;

  @override
  Future<void> init() async {}

  @override
  bool get isReady => true;

  @override
  Object? get(String key) => _values[key];

  @override
  Future<void> set(String key, Object? value) async {
    setCalls++;
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }

  @override
  Future<List<String>> keys() async => _values.keys.toList(growable: false);

  @override
  Future<void> clearPrefix(String prefix) async {
    _values.removeWhere((String k, Object? _) => k.startsWith(prefix));
  }

  @override
  Future<void> clearAll() async {
    _values.clear();
  }
}

class _CountingDurableStore extends DurableJsonStore {
  _CountingDurableStore() : super('counting-snap');

  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};
  int writeCalls = 0;

  @override
  Future<Map<String, Object?>?> read(String key) async => records[key];

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async => Map<String, Map<String, Object?>>.of(records);

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    writeCalls++;
    records[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    records.remove(key);
  }
}

class _HookedOpsStore extends DurableJsonStore {
  _HookedOpsStore({this.afterReadAll, this.onDelete}) : super('hooked-ops');

  final Future<void> Function()? afterReadAll;
  final Future<void> Function(String key)? onDelete;
  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};
  int deleteCalls = 0;

  @override
  Future<Map<String, Object?>?> read(String key) async => records[key];

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async {
    final Map<String, Map<String, Object?>> copy = Map<String, Map<String, Object?>>.of(records);
    await afterReadAll?.call();
    return copy;
  }

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    records[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    deleteCalls++;
    await onDelete?.call(key);
    records.remove(key);
  }
}

class _BackgroundOnlyJson {
  _BackgroundOnlyJson(this.caller);

  final SendPort caller;

  String toJson() {
    if (Isolate.current.controlPort == caller) {
      throw StateError('Snapshot JSON encoded on the calling isolate');
    }
    return 'background';
  }
}
