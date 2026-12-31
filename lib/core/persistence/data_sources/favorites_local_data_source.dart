import 'dart:convert';

import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
class FavoritesLocalDataSource {
  FavoritesLocalDataSource(
    this._store, {
    @ignoreParam DurableJsonStore? durableStore,
    @ignoreParam DurableJsonStore? opsStore,
    @ignoreParam Future<List<List<Map<String, Object?>>>> Function(List<Map<String, Object?>> docs)? snapshotChunker,
  }) : _durable = durableStore ?? DurableJsonStore('favourites'),
       _opsDurable = opsStore ?? durableStore ?? DurableJsonStore('favourites_ops'),
       _snapshotChunker = snapshotChunker;

  final LocalStore _store;
  final DurableJsonStore _durable;
  final DurableJsonStore _opsDurable;
  final Future<List<List<Map<String, Object?>>>> Function(List<Map<String, Object?>> docs)? _snapshotChunker;
  final Map<String, Set<String>> _wallSetCache = <String, Set<String>>{};
  final Set<String> _migratedOpsScopes = <String>{};
  final Map<String, Future<void>> _opsMigrationInFlight = <String, Future<void>>{};
  final Map<String, Future<void>> _writeTails = <String, Future<void>>{};
  final Map<String, Future<void>> _sendTails = <String, Future<void>>{};

  /// Record key to the ID of its last confirmed operation. The record is gone by then, and a caller that still waits to
  /// send the same operation must not take it for a replaced one.
  final Map<String, String> _confirmedOperationIds = <String, String>{};
  final Map<String, Map<String, DateTime>> _hydratedAtByScope = <String, Map<String, DateTime>>{};
  // A membership or wallpaper replacement invalidates pending lookups for that row, not for the whole snapshot.
  final Map<String, Map<String, Object>> _wallVersionsByScope = <String, Map<String, Object>>{};
  final Expando<Map<String, Object>> _mergedWallVersions = Expando<Map<String, Object>>();
  // Lookups of one row can finish out of order. The one that started from the latest merge wins.
  final Expando<int> _mergeOrder = Expando<int>();
  final Map<String, Map<String, int>> _hydratedOrderByScope = <String, Map<String, int>>{};
  int _mergeSequence = 0;

  @visibleForTesting
  int get hydratedOrderCount => _hydratedOrderByScope.values.fold(0, (int count, orders) => count + orders.length);

  static const DeepCollectionEquality _payloadEquality = DeepCollectionEquality();
  static int _snapshotGeneration = 0;
  static int _operationSequence = 0;
  static const int _snapshotChunkBytes = 512 * 1024;
  static const Duration canonicalHydrationTtl = Duration(hours: 24);

  static const String defaultUserScope = '__global';

  String _scope(String userId) {
    if (userId.isEmpty) return defaultUserScope;
    final String trimmed = userId.trim();
    return trimmed.isEmpty ? defaultUserScope : trimmed;
  }

  Set<String> _wallSet(String scope) => _wallSetCache[scope] ??= _storedWallSet(scope);

  Set<String> _storedWallSet(String scope) {
    final Object? raw = _store.get(PersistenceKeys.favoritesWallSet(scope));
    return raw is Iterable<Object?> ? raw.whereType<String>().toSet() : <String>{};
  }

  Future<void> _saveWallSet(String scope, Set<String> ids) async {
    final Set<String> previous = Set<String>.of(_wallSet(scope));
    // A failed write can leave another value in the store than in the cache.
    if (setEquals(previous, ids) && setEquals(_storedWallSet(scope), ids)) return;
    final Set<String> normalized = Set<String>.of(ids);
    _wallSetCache[scope] = normalized;
    try {
      await _store.set(PersistenceKeys.favoritesWallSet(scope), normalized.toList(growable: false));
    } catch (_) {
      _wallSetCache[scope] = previous;
      rethrow;
    }
  }

  /// [key] is the favourite key, `favouriteKey(source, id)`. Operations below are keyed the same way.
  bool isWallFavourite(String userId, String key) {
    final String scope = _scope(userId);
    final Set<String>? cached = _wallSetCache[scope];
    if (cached != null) return cached.contains(key);
    return _wallSet(scope).contains(key);
  }

  Future<void> setWallFavourite(String userId, String itemId, bool value) {
    final scope = _scope(userId);
    return _serialize(scope, () async {
      final Set<String> ids = Set<String>.of(_wallSet(scope));
      if (value) {
        ids.add(itemId);
      } else {
        ids.remove(itemId);
      }
      await _saveWallSet(scope, ids);
    });
  }

  Future<void> setWallFavourites(String userId, Map<String, bool> updates) {
    if (updates.isEmpty) return Future<void>.value();
    final scope = _scope(userId);
    return _serialize(scope, () async {
      final Set<String> ids = Set<String>.of(_wallSet(scope));
      for (final MapEntry<String, bool> entry in updates.entries) {
        if (entry.value) {
          if (entry.key.isNotEmpty) ids.add(entry.key);
        } else {
          ids.remove(entry.key);
        }
      }
      await _saveWallSet(scope, ids);
    });
  }

  Future<void> replaceWallFavourites(String userId, Iterable<String> itemIds) {
    final scope = _scope(userId);
    return _serialize(scope, () => _saveWallSet(scope, itemIds.where((id) => id.isNotEmpty).toSet()));
  }

  Future<List<FavouriteWallEntity>> readWallSnapshot(String userId) {
    final scope = _scope(userId);
    return _serialize(scope, () => _readWallSnapshot(scope));
  }

  static bool _hasCanonicalPrismFields(PrismFavouriteWall wall) {
    final PrismWallpaper w = wall.wallpaper;
    final String? docId = w.firestoreDocumentId;
    return w.review == true && w.thumbnailUrl.isNotEmpty && docId != null && docId.isNotEmpty && docId != wall.id;
  }

  FavouriteWallEntity _decodeSnapshotWall(String scope, Map<String, dynamic> data) {
    final dto = FavouriteWallDocDto.fromJson(data);
    final FavouriteWallEntity mapped = mapFavouriteWallDoc(dto, dto.id);
    if (mapped is! PrismFavouriteWall) return mapped;
    final DateTime? hydratedAt = DateTime.tryParse(data['hydratedAtUtc']?.toString() ?? '')?.toUtc();
    if (hydratedAt == null || DateTime.now().toUtc().difference(hydratedAt) > canonicalHydrationTtl) return mapped;
    final FeedItemEntity? saved = decodeFeedItem(toJsonMap(data['canonical']));
    if (saved is! PrismFeedItem || saved.wallpaper.id != mapped.id) return mapped;
    final hydrated = PrismFavouriteWall(
      id: mapped.id,
      favouritedAt: mapped.favouritedAt,
      pinnedAt: mapped.pinnedAt,
      syncStatus: mapped.syncStatus,
      wallpaper: saved.wallpaper,
    );
    if (!_hasCanonicalPrismFields(hydrated)) return mapped;
    (_hydratedAtByScope[scope] ??= <String, DateTime>{})[mapped.key] = hydratedAt;
    return hydrated;
  }

  Future<List<FavouriteWallEntity>> _readRawWallSnapshot(String scope) async {
    final record = await _durable.read('$scope::snapshot');
    if (record == null) return <FavouriteWallEntity>[];
    final walls = <FavouriteWallEntity>[];
    final String? generation = record['generation'] as String?;
    final int shardCount = record['shardCount'] as int? ?? 0;
    final List<Object?> rawWalls = <Object?>[];
    if (generation != null && shardCount > 0) {
      final List<Map<String, Object?>?> shards = await Future.wait<Map<String, Object?>?>(
        <Future<Map<String, Object?>?>>[
          for (int index = 0; index < shardCount; index++) _durable.read('$scope::snapshot:$generation:$index'),
        ],
      );
      for (final Map<String, Object?>? shard in shards) {
        if (shard != null) rawWalls.addAll(shard['walls'] as List? ?? const <Object?>[]);
      }
    } else if (generation == null) {
      rawWalls.addAll(record['walls'] as List? ?? const <Object?>[]);
    }
    for (final raw in rawWalls) {
      final data = Map<String, dynamic>.from(raw! as Map);
      walls.add(_decodeSnapshotWall(scope, data));
    }
    return walls;
  }

  Future<List<FavouriteWallEntity>> _readWallSnapshot(String scope) async {
    final List<FavouriteWallEntity> walls = await _readRawWallSnapshot(scope);
    if (walls.isEmpty) return <FavouriteWallEntity>[];
    final operations = await _takeFavouriteOperations(scope);
    final withStatus = walls.map((wall) {
      final Map<String, Object?>? operation = _matchingOperation(operations[wall.key] ?? operations[wall.id], wall);
      final FavouriteSyncStatus status = switch (operation?['status']) {
        'pending' => FavouriteSyncStatus.pending,
        'rejected' => FavouriteSyncStatus.rejected,
        _ => FavouriteSyncStatus.synced,
      };
      return wall.withSyncStatus(status);
    }).toList();
    return withStatus..sort(compareByCreatedAtDesc);
  }

  Map<String, Object?>? _matchingOperation(Map<String, Object?>? operation, FavouriteWallEntity wall) {
    if (operation == null) return null;
    final Object? payload = operation['wall'];
    if (payload is! Map || payload.isEmpty) return null;
    final FavouriteWallEntity operationWall = mapFavouriteWallDoc(
      FavouriteWallDocDto.fromJson(Map<String, dynamic>.from(payload)),
      wall.id,
    );
    return operationWall.key == wall.key ? operation : null;
  }

  Future<void> updateWallSnapshot(
    String userId,
    Iterable<FavouriteWallEntity> Function(List<FavouriteWallEntity> current) update,
  ) {
    final scope = _scope(userId);
    return _serialize(scope, () async {
      final current = await _readWallSnapshot(scope);
      await _writeWallSnapshot(scope, update(current), previousWalls: current);
    });
  }

  Future<List<FavouriteWallEntity>> mergeServerWallSnapshot(String userId, Iterable<FavouriteWallEntity> serverWalls) {
    final String scope = _scope(userId);
    return _serialize(scope, () async {
      final List<FavouriteWallEntity> previousLocal = await _readRawWallSnapshot(scope);
      final Map<String, PrismFavouriteWall> hydratedLocalByKey = <String, PrismFavouriteWall>{
        for (final FavouriteWallEntity wall in previousLocal)
          if (wall is PrismFavouriteWall && _hasCanonicalPrismFields(wall)) wall.key: wall,
      };
      FavouriteWallEntity preserveCanonical(FavouriteWallEntity wall) {
        final PrismFavouriteWall? preserved = hydratedLocalByKey[wall.key];
        if (wall is! PrismFavouriteWall || _hasCanonicalPrismFields(wall) || preserved == null) return wall;
        return PrismFavouriteWall(
          id: wall.id,
          wallpaper: preserved.wallpaper,
          favouritedAt: wall.favouritedAt,
          pinnedAt: wall.pinnedAt,
          syncStatus: wall.syncStatus,
        );
      }

      final Map<String, FavouriteWallEntity> desired = <String, FavouriteWallEntity>{
        for (final FavouriteWallEntity wall in serverWalls) wall.key: preserveCanonical(wall),
      };
      final operations = await _takeFavouriteOperations(scope);
      for (final entry in operations.entries) {
        final operation = entry.value;
        final status = operation['status'];
        if (status != 'pending' && status != 'rejected') continue;
        final Object? payload = operation['wall'];
        final FavouriteWallEntity? opWall = payload is Map && payload.isNotEmpty
            ? mapFavouriteWallDoc(FavouriteWallDocDto.fromJson(Map<String, Object?>.from(payload)), entry.key)
            : null;
        // Operations queued by an older build use the raw wall ID; the wall payload gives the key.
        final String key = opWall?.key ?? entry.key;
        if (operation['desired'] == false) {
          if (status == 'pending') {
            desired.remove(key);
          } else if (desired[key] != null) {
            final wall = desired[key]!;
            desired[key] = wall.withSyncStatus(FavouriteSyncStatus.rejected);
          }
        } else if (opWall != null) {
          desired[key] = preserveCanonical(
            opWall,
          ).withSyncStatus(status == 'pending' ? FavouriteSyncStatus.pending : FavouriteSyncStatus.rejected);
        }
      }
      final List<FavouriteWallEntity> merged = desired.values.toList()..sort(compareByCreatedAtDesc);
      await _saveWallSet(scope, merged.map((wall) => wall.key).toSet());
      await _writeWallSnapshot(scope, merged, previousWalls: previousLocal);
      _mergedWallVersions[merged] = Map<String, Object>.of(_wallVersionsByScope[scope]!);
      _mergeOrder[merged] = ++_mergeSequence;
      return merged;
    });
  }

  /// Persists canonical Prism fields hydrated during this session into the local snapshot so future cold starts only
  /// hydrate new or expired deltas within [canonicalHydrationTtl].
  Future<void> persistHydratedWalls(
    String userId,
    Iterable<FavouriteWallEntity> hydratedWalls, {
    required List<FavouriteWallEntity> basedOn,
  }) {
    final String scope = _scope(userId);
    final Map<String, Object>? expectedVersions = _mergedWallVersions[basedOn];
    final int? order = _mergeOrder[basedOn];
    if (expectedVersions == null || expectedVersions.isEmpty || order == null) return Future<void>.value();
    final Map<String, PrismFavouriteWall> byKey = <String, PrismFavouriteWall>{
      for (final FavouriteWallEntity wall in hydratedWalls)
        if (wall is PrismFavouriteWall && _hasCanonicalPrismFields(wall)) wall.key: wall,
    };
    if (byKey.isEmpty) return Future<void>.value();
    return _serialize(scope, () async {
      final List<FavouriteWallEntity> current = await _readRawWallSnapshot(scope);
      if (current.isEmpty) return;
      final DateTime nowUtc = DateTime.now().toUtc();
      final Map<String, DateTime> hydratedAtMap = _hydratedAtByScope[scope] ??= <String, DateTime>{};
      final Map<String, int> hydratedOrder = _hydratedOrderByScope[scope] ??= <String, int>{};
      final Set<String> accepted = <String>{};
      bool changed = false;
      final List<FavouriteWallEntity> updated = <FavouriteWallEntity>[];
      for (final FavouriteWallEntity wall in current) {
        final PrismFavouriteWall? canonical = byKey[wall.key];
        final Object? expectedVersion = expectedVersions[wall.key];
        final bool isCurrent =
            canonical != null &&
            expectedVersion != null &&
            identical(expectedVersion, _wallVersionsByScope[scope]?[wall.key]) &&
            order >= (hydratedOrder[wall.key] ?? 0);
        if (isCurrent) accepted.add(wall.key);
        if (wall is PrismFavouriteWall &&
            isCurrent &&
            !_payloadEquality.equals(_canonicalPayload(wall), _canonicalPayload(canonical))) {
          hydratedAtMap[wall.key] = nowUtc;
          changed = true;
          updated.add(
            PrismFavouriteWall(
              id: wall.id,
              wallpaper: canonical.wallpaper,
              favouritedAt: wall.favouritedAt,
              pinnedAt: wall.pinnedAt,
              syncStatus: wall.syncStatus,
            ),
          );
        } else {
          updated.add(wall);
        }
      }
      if (changed) {
        await _writeWallSnapshot(scope, updated);
      }
      for (final String key in accepted) {
        hydratedOrder[key] = order;
      }
    });
  }

  Future<void> _writeWallSnapshot(
    String scope,
    Iterable<FavouriteWallEntity> walls, {
    List<FavouriteWallEntity>? previousWalls,
  }) async {
    final Map<String, FavouriteWallEntity> byKey = <String, FavouriteWallEntity>{};
    for (final FavouriteWallEntity wall in walls) {
      if (wall.id.isNotEmpty) byKey.putIfAbsent(wall.key, () => wall);
    }
    final docs = <Map<String, Object?>>[for (final wall in byKey.values) _jsonFavouriteDoc(scope, wall)];
    final chunks = await _chunkDocs(docs);

    final Map<String, Object?>? previousRecord = await _durable.read('$scope::snapshot');
    final String? previousGeneration = previousRecord?['generation'] as String?;
    final int previousShardCount = previousRecord?['shardCount'] as int? ?? 0;

    final String generation = '${DateTime.now().microsecondsSinceEpoch}-${_snapshotGeneration++}';
    int writtenShards = 0;
    try {
      for (int index = 0; index < chunks.length; index++) {
        await _durable.write('$scope::snapshot:$generation:$index', <String, Object?>{'walls': chunks[index]});
        writtenShards = index + 1;
      }
      await _durable.write('$scope::snapshot', <String, Object?>{
        'generation': generation,
        'shardCount': chunks.length,
      });
    } catch (_) {
      for (int index = 0; index < writtenShards; index++) {
        try {
          await _durable.delete('$scope::snapshot:$generation:$index');
        } catch (_) {}
      }
      rethrow;
    }
    _hydratedAtByScope[scope]?.removeWhere((key, _) => !byKey.containsKey(key));
    _hydratedOrderByScope[scope]?.removeWhere((key, _) => !byKey.containsKey(key));
    if (previousWalls != null) {
      final Map<String, Object> versions = _wallVersionsByScope[scope] ??= <String, Object>{};
      final Map<String, PrismFavouriteWall> previousByKey = <String, PrismFavouriteWall>{
        for (final FavouriteWallEntity wall in previousWalls)
          if (wall is PrismFavouriteWall) wall.key: wall,
      };
      versions.removeWhere((key, _) => byKey[key] is! PrismFavouriteWall);
      for (final PrismFavouriteWall wall in byKey.values.whereType<PrismFavouriteWall>()) {
        final PrismFavouriteWall? previous = previousByKey[wall.key];
        if (previous == null || !_sameWallVersion(previous, wall)) {
          versions[wall.key] = Object();
        } else {
          versions.putIfAbsent(wall.key, Object.new);
        }
      }
    }
    if (previousGeneration != null && previousGeneration != generation) {
      for (int index = 0; index < previousShardCount; index++) {
        await _durable.delete('$scope::snapshot:$previousGeneration:$index');
      }
    }
  }

  static Object? _canonicalPayload(PrismFavouriteWall wall) =>
      toJsonSafe(encodeFeedItem(PrismFeedItem(id: wall.id, wallpaper: wall.wallpaper)));

  static bool _sameWallVersion(PrismFavouriteWall previous, PrismFavouriteWall next) {
    if (next.favouritedAt != null && next.favouritedAt != previous.favouritedAt) return false;
    if (identical(previous.wallpaper, next.wallpaper)) return true;
    if (_hasCanonicalPrismFields(previous) || _hasCanonicalPrismFields(next)) {
      return _payloadEquality.equals(_canonicalPayload(previous), _canonicalPayload(next));
    }
    // Lean docs can omit dates; snapshot writes supply those defaults. Pins and sync status do not change the wall.
    Map<String, Object?> leanPayload(PrismFavouriteWall wall) => favouriteWallToDoc(wall)
      ..remove('favouritedAt')
      ..remove('pinnedAt')
      ..removeWhere((key, _) => key == 'createdAt' && next.createdAt == null);
    return _payloadEquality.equals(leanPayload(previous), leanPayload(next));
  }

  Future<List<List<Map<String, Object?>>>> _chunkDocs(List<Map<String, Object?>> docs) {
    if (_snapshotChunker != null) {
      return _snapshotChunker(docs);
    }
    if (_durable.runtimeType != DurableJsonStore) {
      return Future<List<List<Map<String, Object?>>>>.value(_chunkWallSnapshot(docs));
    }
    return compute(_chunkWallSnapshot, docs, debugLabel: 'favourites.snapshot');
  }

  static List<List<Map<String, Object?>>> _chunkWallSnapshot(List<Map<String, Object?>> docs) {
    final chunks = <List<Map<String, Object?>>>[];
    var chunk = <Map<String, Object?>>[];
    var chunkBytes = 2;
    for (final doc in docs) {
      final docBytes = utf8.encode(jsonEncode(doc)).length;
      final separatorBytes = chunk.isEmpty ? 0 : 1;
      if (chunk.isNotEmpty && chunkBytes + separatorBytes + docBytes > _snapshotChunkBytes) {
        chunks.add(chunk);
        chunk = <Map<String, Object?>>[];
        chunkBytes = 2;
      }
      chunkBytes += (chunk.isEmpty ? 0 : 1) + docBytes;
      chunk.add(doc);
    }
    if (chunk.isNotEmpty) chunks.add(chunk);
    return chunks;
  }

  Future<void> _ensureLegacyOpsMigrated(String scope) {
    if (identical(_opsDurable, _durable) || _migratedOpsScopes.contains(scope)) {
      return Future<void>.value();
    }
    final Future<void>? inFlight = _opsMigrationInFlight[scope];
    if (inFlight != null) return inFlight;
    final Future<void> work = _migrateLegacyOpsOnce(scope).whenComplete(() {
      _opsMigrationInFlight.remove(scope);
    });
    _opsMigrationInFlight[scope] = work;
    return work;
  }

  Future<void> _migrateLegacyOpsOnce(String scope) async {
    final String markerKey = '$scope::ops_migrated';
    if (await _opsDurable.read(markerKey) != null) {
      _migratedOpsScopes.add(scope);
      return;
    }
    final Map<String, Map<String, Object?>> legacyRecords = await _durable.readAll();
    final String prefix = '$scope::op:';
    for (final MapEntry<String, Map<String, Object?>> entry in legacyRecords.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      if (await _opsDurable.read(entry.key) == null) {
        await _opsDurable.write(entry.key, entry.value);
      }
      await _durable.delete(entry.key);
    }
    await _opsDurable.write(markerKey, const <String, Object?>{'migrated': true});
    _migratedOpsScopes.add(scope);
  }

  Future<Map<String, Object?>?> readFavouriteOperation(String userId, String wallId) async {
    final String scope = _scope(userId);
    await _ensureLegacyOpsMigrated(scope);
    return _opsDurable.read('$scope::op:$wallId');
  }

  /// The operations that the server has not confirmed yet.
  Future<Map<String, Map<String, Object?>>> readFavouriteOperations(String userId) async =>
      (await _readOperations(_scope(userId))).open;

  Future<({Map<String, Map<String, Object?>> open, List<String> syncedKeys})> _readOperations(String scope) async {
    await _ensureLegacyOpsMigrated(scope);
    final records = await _opsDurable.readAll();
    final prefix = '$scope::op:';
    final open = <String, Map<String, Object?>>{};
    final syncedKeys = <String>[];
    for (final entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      if (entry.value['status'] == 'synced') {
        syncedKeys.add(entry.key);
      } else {
        open[entry.key.substring(prefix.length)] = entry.value;
      }
    }
    return (open: open, syncedKeys: syncedKeys);
  }

  /// Reads the open operations and deletes the confirmed ones that older app versions kept. Call it only inside
  /// [_serialize], so no new operation for the same wall can start between the read and the delete.
  Future<Map<String, Map<String, Object?>>> _takeFavouriteOperations(String scope) async {
    final (:open, :syncedKeys) = await _readOperations(scope);
    try {
      await _opsDurable.deleteBatch(syncedKeys);
    } catch (error, stackTrace) {
      logger.w(
        'Old favourite operations could not be deleted.',
        tag: 'Favourites',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return open;
  }

  /// Runs [send] unless a newer operation replaced one of [operationIds]. Returns true without a send when the server
  /// confirmed all of them while this call waited.
  Future<bool> runFavouriteOperationsIfCurrent(
    String userId,
    Map<String, String> operationIds,
    Future<void> Function() send,
  ) {
    final String scope = _scope(userId);
    return _serializeSend<bool>(scope, () async {
      var needsSend = operationIds.isEmpty;
      final bool isCurrent = await _serialize(scope, () async {
        await _ensureLegacyOpsMigrated(scope);
        for (final entry in operationIds.entries) {
          final key = '$scope::op:${entry.key}';
          final current = await _opsDurable.read(key);
          if (current == null && _confirmedOperationIds[key] == entry.value) continue;
          if (current?['operationId'] != entry.value || current?['owner'] != scope) return false;
          needsSend = true;
        }
        return true;
      });
      if (!isCurrent) return false;
      if (needsSend) await send();
      return true;
    });
  }

  Future<Map<String, Object?>> createFavouriteOperation(
    String userId,
    String wallId, {
    required bool desired,
    required Map<String, Object?> wall,
  }) async {
    final scope = _scope(userId);
    late Map<String, Object?> operation;
    await _serialize(scope, () async {
      await _ensureLegacyOpsMigrated(scope);
      final previous = await _opsDurable.read('$scope::op:$wallId');
      final revision = (previous?['revision'] as int? ?? 0) + 1;
      operation = <String, Object?>{
        'owner': scope,
        'revision': revision,
        // The revision starts again after a confirmed operation is deleted, so it cannot tell two operations apart.
        'operationId': '$scope:$wallId:${DateTime.now().microsecondsSinceEpoch}-${_operationSequence++}',
        'desired': desired,
        'status': 'pending',
        'wall': _jsonDateValues(wall),
        'attempts': 0,
      };
      await _opsDurable.write('$scope::op:$wallId', operation);
    });
    return operation;
  }

  Map<String, Object?> _jsonFavouriteDoc(String scope, FavouriteWallEntity wall) {
    final Map<String, Object?> base = _jsonDateValues(Map<String, Object?>.from(favouriteWallToDoc(wall)));
    if (wall is PrismFavouriteWall && _hasCanonicalPrismFields(wall)) {
      final DateTime hydratedAt = (_hydratedAtByScope[scope] ??= <String, DateTime>{}).putIfAbsent(
        wall.key,
        () => DateTime.now().toUtc(),
      );
      base['hydratedAtUtc'] = hydratedAt.toIso8601String();
      base['canonical'] = _canonicalPayload(wall);
    }
    return base;
  }

  Map<String, Object?> _jsonDateValues(Map<String, Object?> values) => <String, Object?>{
    for (final entry in values.entries)
      entry.key: entry.value is DateTime ? (entry.value! as DateTime).toIso8601String() : entry.value,
  };

  Future<bool> updateFavouriteOperationStatus(
    String userId,
    String wallId,
    String operationId, {
    required String status,
    String? error,
  }) async {
    final scope = _scope(userId);
    var changed = false;
    await _serialize(scope, () async {
      await _ensureLegacyOpsMigrated(scope);
      final current = await _opsDurable.read('$scope::op:$wallId');
      if (current?['operationId'] != operationId) return;
      if (status == 'synced') {
        await _opsDurable.delete('$scope::op:$wallId');
        _confirmedOperationIds['$scope::op:$wallId'] = operationId;
      } else {
        await _opsDurable.write('$scope::op:$wallId', <String, Object?>{
          ...current!,
          'status': status,
          if (status == 'pending') 'attempts': (current['attempts'] as int? ?? 0) + 1,
          if (error != null) 'error': error,
        });
      }
      changed = true;
    });
    return changed;
  }

  Future<void> clearUser(String userId) async {
    final scope = _scope(userId);
    await _serialize(scope, () async {
      final Map<String, Object?>? snapshot = await _durable.read('$scope::snapshot');
      if (snapshot != null) {
        final String? generation = snapshot['generation'] as String?;
        final int shardCount = snapshot['shardCount'] as int? ?? 0;
        await _durable.delete('$scope::snapshot');
        if (generation != null) {
          for (int index = 0; index < shardCount; index++) {
            await _durable.delete('$scope::snapshot:$generation:$index');
          }
        }
      }
      final Map<String, Map<String, Object?>> opRecords = await _opsDurable.readAll();
      final String opPrefix = '$scope::op:';
      for (final String key in opRecords.keys) {
        if (key.startsWith(opPrefix) || key == '$scope::ops_migrated') {
          await _opsDurable.delete(key);
        }
      }
      _confirmedOperationIds.removeWhere((key, _) => key.startsWith(opPrefix));
      _hydratedAtByScope.remove(scope);
      _wallVersionsByScope.remove(scope);
      _hydratedOrderByScope.remove(scope);
      _migratedOpsScopes.remove(scope);
      await _saveWallSet(scope, <String>{});
    });
  }

  Future<T> _serialize<T>(String scope, Future<T> Function() action) {
    final previous = _writeTails[scope] ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => action());
    final Future<void> tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writeTails[scope] = tail;
    return next.whenComplete(() {
      if (identical(_writeTails[scope], tail)) _writeTails.remove(scope);
    });
  }

  Future<T> _serializeSend<T>(String scope, Future<T> Function() action) {
    final Future<void> previous = _sendTails[scope] ?? Future<void>.value();
    final Future<T> next = previous.catchError((Object _) {}).then((_) => action());
    final Future<void> tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _sendTails[scope] = tail;
    return next.whenComplete(() {
      if (identical(_sendTails[scope], tail)) _sendTails.remove(scope);
    });
  }
}
