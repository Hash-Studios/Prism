import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('persistHydratedWalls saves price changes with the same document ID and thumbnail', () async {
    final lean = prismFav('prism', favouritedAt: DateTime.utc(2026));
    final first = await source.mergeServerWallSnapshot('owner', [lean]);
    final second = await source.mergeServerWallSnapshot('owner', [lean]);

    await source.persistHydratedWalls('owner', [_canonical(creatorPrice: 10)], basedOn: first);
    expect(((await source.readWallSnapshot('owner')).single as PrismFavouriteWall).wallpaper.creatorPrice, 10);
    final pinnedAt = DateTime.utc(2026, 1, 2);
    await source.updateWallSnapshot('owner', (current) => [current.single.withPinnedAt(pinnedAt)]);
    await source.persistHydratedWalls('owner', [_canonical(creatorPrice: 20)], basedOn: second);

    final restarted = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favorites-lock-test', directory: directory),
    );
    final wall = (await restarted.readWallSnapshot('owner')).single as PrismFavouriteWall;
    expect(wall.wallpaper.creatorPrice, 20);
    expect(wall.pinnedAt, pinnedAt);
  });

  test('an older lookup that finishes last does not replace a newer price', () async {
    final lean = prismFav('prism', favouritedAt: DateTime.utc(2026));
    final older = await source.mergeServerWallSnapshot('owner', [lean]);
    final newer = await source.mergeServerWallSnapshot('owner', [lean]);

    await source.persistHydratedWalls('owner', [_canonical(creatorPrice: 20)], basedOn: newer);
    await source.persistHydratedWalls('owner', [_canonical(creatorPrice: 10)], basedOn: older);

    expect(((await source.readWallSnapshot('owner')).single as PrismFavouriteWall).wallpaper.creatorPrice, 20);
  });

  test('the hydration order of a removed wall is forgotten', () async {
    final merged = await source.mergeServerWallSnapshot('owner', [prismFav('prism', favouritedAt: DateTime.utc(2026))]);
    await source.persistHydratedWalls('owner', [_canonical(creatorPrice: 10)], basedOn: merged);
    expect(source.hydratedOrderCount, 1);

    await source.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[]);

    expect(source.hydratedOrderCount, 0);
  });

  test('a restarted merge retains canonical data on a pending add and uses operation metadata', () async {
    final canonical = _canonical(creatorPrice: 10);
    final operationTime = DateTime.utc(2026, 1, 2);
    final pinTime = DateTime.utc(2026, 1, 3);
    await source.updateWallSnapshot('owner', (_) => [canonical]);
    await source.createFavouriteOperation(
      'owner',
      canonical.key,
      desired: true,
      wall: Map<String, Object?>.from(favouriteWallToDoc(canonical))
        ..['favouritedAt'] = operationTime
        ..['pinnedAt'] = pinTime,
    );
    final restarted = FavoritesLocalDataSource(
      InMemoryLocalStore(),
      durableStore: DurableJsonStore('favorites-lock-test', directory: directory),
    );
    final merged = await restarted.mergeServerWallSnapshot('owner', [prismFav('prism')]);
    final wall = merged.single as PrismFavouriteWall;
    expect(wall.wallpaper.creatorPrice, 10);
    expect(wall.wallpaper.isStreakExclusive, isTrue);
    expect(wall.wallpaper.isAiGenerated, isTrue);
    expect(wall.favouritedAt, operationTime);
    expect(wall.pinnedAt, pinTime);
    expect(wall.syncStatus, FavouriteSyncStatus.pending);
    final restored = (await restarted.readWallSnapshot('owner')).single as PrismFavouriteWall;
    expect(restored.wallpaper.creatorPrice, 10);
  });

  test('re-adding a canonical favourite starts a new hydration TTL after removal', () async {
    final store = DurableJsonStore('favorites-lock-test', directory: directory);
    await source.updateWallSnapshot('owner', (_) => [_canonical(creatorPrice: 10)]);
    final manifest = (await store.read('owner::snapshot'))!;
    final shardKey = 'owner::snapshot:${manifest['generation']}:0';
    final shard = (await store.read(shardKey))!;
    final docs = (shard['walls']! as List<Object?>).cast<Map<String, Object?>>();
    final timestamp = DateTime.now().toUtc().subtract(const Duration(hours: 23));
    docs.single['hydratedAtUtc'] = timestamp.toIso8601String();
    await store.write(shardKey, shard);

    Future<DateTime> persistedTimestamp() async {
      final current = (await store.read('owner::snapshot'))!;
      final record = (await store.read('owner::snapshot:${current['generation']}:0'))!;
      final wall = (record['walls']! as List<Object?>).single! as Map<String, Object?>;
      return DateTime.parse(wall['hydratedAtUtc']! as String);
    }

    await source.updateWallSnapshot('owner', (current) => current);
    expect(await persistedTimestamp(), timestamp, reason: 'Snapshot rewrites must not extend the TTL.');
    await source.updateWallSnapshot('owner', (_) => []);
    await source.updateWallSnapshot('owner', (_) => [_canonical(creatorPrice: 20)]);
    expect(await persistedTimestamp(), isNot(timestamp));

    final restored = (await source.readWallSnapshot('owner')).single as PrismFavouriteWall;
    expect(restored.wallpaper.creatorPrice, 20);
  });

  test('a pending lookup cannot overwrite a removed and re-added favourite with the same timestamp', () async {
    final lookup = Completer<PrismFavouriteWall>();
    final initial = await source.mergeServerWallSnapshot('owner', [
      prismFav('prism', favouritedAt: DateTime.utc(2026)),
    ]);
    final persist = lookup.future.then((wall) => source.persistHydratedWalls('owner', [wall], basedOn: initial));
    await source.updateWallSnapshot('owner', (_) => []);
    final readded = _canonical(creatorPrice: 20, thumbnail: 'https://example.com/new-thumb.jpg');
    await source.updateWallSnapshot('owner', (_) => [readded]);

    lookup.complete(_canonical(creatorPrice: 10));
    await persist;

    final restored = (await source.readWallSnapshot('owner')).single as PrismFavouriteWall;
    expect(restored.wallpaper.thumbnailUrl, readded.thumbnailUrl);
    expect(restored.wallpaper.creatorPrice, 20);
    expect(restored.favouritedAt, readded.favouritedAt);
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

  test('a confirmed operation is deleted and a rejected one is kept', () async {
    final confirmed = await _createAdd(source, 'wall-1');
    final rejected = await _createAdd(source, 'wall-2');

    expect(await source.updateFavouriteOperationStatus('owner', 'wall-1', confirmed, status: 'synced'), isTrue);
    expect(
      await source.updateFavouriteOperationStatus(
        'owner',
        'wall-2',
        rejected,
        status: 'rejected',
        error: 'permission-denied',
      ),
      isTrue,
    );

    expect(await source.readFavouriteOperation('owner', 'wall-1'), isNull);
    final operations = await source.readFavouriteOperations('owner');
    expect(operations.keys, <String>['wall-2']);
    expect(operations['wall-2']?['status'], 'rejected');
    expect(operations['wall-2']?['error'], 'permission-denied');
  });

  test('a late callback of a confirmed operation cannot confirm the next one', () async {
    final first = await _createAdd(source, 'wall-1');
    await source.updateFavouriteOperationStatus('owner', 'wall-1', first, status: 'synced');
    final second = await _createAdd(source, 'wall-1');

    expect(second, isNot(first));
    expect(await source.updateFavouriteOperationStatus('owner', 'wall-1', first, status: 'synced'), isFalse);
    expect((await source.readFavouriteOperation('owner', 'wall-1'))?['operationId'], second);
  });

  test('a caller whose operation was already confirmed succeeds without a second send', () async {
    final first = await _createAdd(source, 'wall-1');
    final second = await _createAdd(source, 'wall-2');
    var sends = 0;
    Future<bool> run(Map<String, String> ids) =>
        source.runFavouriteOperationsIfCurrent('owner', ids, () async => sends++);

    await source.updateFavouriteOperationStatus('owner', 'wall-1', first, status: 'synced');
    expect(await run(<String, String>{'wall-1': first}), isTrue);
    expect(sends, 0);
    expect(await run(<String, String>{'wall-1': first, 'wall-2': second}), isTrue);
    expect(sends, 1);

    final newer = await _createAdd(source, 'wall-1');
    expect(await run(<String, String>{'wall-1': first}), isFalse);
    await source.updateFavouriteOperationStatus('owner', 'wall-1', newer, status: 'synced');
    expect(await run(<String, String>{'wall-1': first}), isFalse);

    await source.clearUser('owner');
    expect(await run(<String, String>{'wall-1': newer}), isFalse);
    expect(sends, 1);
  });

  group('confirmed operations of an older version', () {
    late DurableJsonStore ops;
    late FavoritesLocalDataSource local;
    Future<void> Function(File)? beforeDelete;

    setUp(() async {
      beforeDelete = null;
      ops = DurableJsonStore(
        'ops',
        directory: Directory('${directory.path}/ops'),
        beforeDelete: (file) async => beforeDelete?.call(file),
      );
      local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: DurableJsonStore('snapshots', directory: Directory('${directory.path}/snapshots')),
        opsStore: ops,
      );
      await ops.write('owner::op:done', _oldOperation('owner', 'done', 'synced'));
      await ops.write('owner::op:open', _oldOperation('owner', 'open', 'pending'));
      await ops.write('other::op:done', _oldOperation('other', 'done', 'synced'));
    });

    for (final (String name, Future<Object?> Function() read) in <(String, Future<Object?> Function())>[
      (
        'a snapshot read',
        () async {
          await local.updateWallSnapshot('owner', (_) => <FavouriteWallEntity>[prismFav('done')]);
          return local.readWallSnapshot('owner');
        },
      ),
      ('a server merge', () => local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[prismFav('done')])),
    ]) {
      test('$name deletes them for that user only and keeps open ones', () async {
        final walls = (await read())! as List<FavouriteWallEntity>;

        expect(walls.firstWhere((wall) => wall.id == 'done').syncStatus, FavouriteSyncStatus.synced);
        expect(await ops.read('owner::op:done'), isNull);
        expect((await ops.read('owner::op:open'))?['status'], 'pending');
        expect(await ops.read('other::op:done'), isNotNull);
      });
    }

    test('the clean-up cannot delete an operation that starts between its read and its delete', () async {
      final gated = _GatedReadAllStore(Directory('${directory.path}/ops'));
      local = FavoritesLocalDataSource(
        InMemoryLocalStore(),
        durableStore: DurableJsonStore('snapshots', directory: Directory('${directory.path}/snapshots')),
        opsStore: gated,
      );
      final merge = local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[prismFav('done')]);
      await gated.readDone.future;
      final create = _createAdd(local, 'done');
      await Future.any<void>(<Future<void>>[create, Future<void>.delayed(const Duration(milliseconds: 300))]);
      gated.release.complete();
      await merge;
      final created = await create;

      expect((await local.readFavouriteOperation('owner', 'done'))?['operationId'], created);
    });

    test('records from the first favourites store are moved, then cleaned up', () async {
      final legacy = DurableJsonStore('snapshots', directory: Directory('${directory.path}/snapshots'));
      await legacy.write('owner::op:moved-done', _oldOperation('owner', 'moved-done', 'synced'));
      await legacy.write('owner::op:moved-open', _oldOperation('owner', 'moved-open', 'pending'));

      final walls = await local.mergeServerWallSnapshot('owner', const <FavouriteWallEntity>[]);

      expect(walls.map((wall) => wall.id), unorderedEquals(<String>['open', 'moved-open']));
      expect((await local.readFavouriteOperations('owner')).keys, unorderedEquals(<String>['open', 'moved-open']));
      expect(await ops.read('owner::op:moved-done'), isNull);
    });

    test('a failed clean-up does not fail the merge', () async {
      beforeDelete = (_) async => throw const FileSystemException('read only');

      final walls = await local.mergeServerWallSnapshot('owner', <FavouriteWallEntity>[prismFav('done')]);

      expect(walls.map((wall) => wall.id), unorderedEquals(<String>['done', 'open']));
      expect(await ops.read('owner::op:done'), isNotNull);
    });
  });

  test('an unchanged heart set is not written again unless the store holds another value', () async {
    final prefs = _CountingLocalStore();
    final local = FavoritesLocalDataSource(
      prefs,
      durableStore: DurableJsonStore('favorites-lock-test', directory: directory),
    );
    await local.replaceWallFavourites('owner', <String>['a', 'b']);
    await local.replaceWallFavourites('owner', <String>['b', 'a']);
    expect(prefs.writes, 1);

    prefs.failAfterWrite = true;
    await expectLater(local.setWallFavourite('owner', 'c', true), throwsStateError);
    prefs.failAfterWrite = false;
    expect(local.isWallFavourite('owner', 'c'), isFalse);

    await local.replaceWallFavourites('owner', <String>['a', 'b']);

    expect(FavoritesLocalDataSource(prefs).isWallFavourite('owner', 'c'), isFalse);
  });
}

Future<String> _createAdd(FavoritesLocalDataSource source, String id) async {
  final operation = await source.createFavouriteOperation(
    'owner',
    id,
    desired: true,
    wall: Map<String, Object?>.from(favouriteWallToDoc(prismFav(id))),
  );
  return operation['operationId']! as String;
}

Map<String, Object?> _oldOperation(String owner, String id, String status) => <String, Object?>{
  'owner': owner,
  'revision': 1,
  'operationId': '$owner:$id:1',
  'desired': true,
  'status': status,
  'wall': <String, Object?>{'id': id, 'provider': 'prism'},
  'attempts': 0,
};

class _GatedReadAllStore extends DurableJsonStore {
  _GatedReadAllStore(Directory directory) : super('ops', directory: directory);

  final Completer<void> readDone = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async {
    final records = await super.readAll();
    if (!readDone.isCompleted) readDone.complete();
    await release.future;
    return records;
  }
}

class _CountingLocalStore extends InMemoryLocalStore {
  int writes = 0;
  bool failAfterWrite = false;

  @override
  Future<void> set(String key, Object? value) async {
    writes++;
    await super.set(key, value);
    if (failAfterWrite) throw StateError('The device did not save the local data.');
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

PrismFavouriteWall _canonical({
  required int creatorPrice,
  String thumbnail = 'https://example.com/current-thumb.jpg',
}) => PrismFavouriteWall(
  id: 'prism',
  favouritedAt: DateTime.utc(2026),
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'prism',
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/wall.jpg',
      thumbnailUrl: thumbnail,
    ),
    firestoreDocumentId: 'published-prism',
    review: true,
    creatorPrice: creatorPrice,
    isStreakExclusive: true,
    isAiGenerated: true,
  ),
);
