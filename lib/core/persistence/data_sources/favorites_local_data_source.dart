import 'dart:convert';
import 'dart:math' as math;

import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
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
  static int _snapshotGeneration = 0;
  static int _operationNonce = 0;
  static final math.Random _random = math.Random.secure();
  static const int _snapshotChunkBytes = 512 * 1024;
  static const int _cleanupBatchSize = 16;

  static const String defaultUserScope = '__global';

  String _scope(String userId) {
    if (userId.isEmpty) return defaultUserScope;
    final String trimmed = userId.trim();
    return trimmed.isEmpty ? defaultUserScope : trimmed;
  }

  Set<String> _wallSet(String scope) {
    final Set<String>? cached = _wallSetCache[scope];
    if (cached != null) return cached;
    final Object? raw = _store.get(PersistenceKeys.favoritesWallSet(scope));
    Set<String> loaded;
    try {
      loaded = Set<String>.from((raw! as Iterable<Object?>).whereType<String>());
    } catch (_) {
      loaded = <String>{};
    }
    _wallSetCache[scope] = loaded;
    return loaded;
  }

  Future<void> _saveWallSet(String scope, Set<String> ids) async {
    final Set<String> current = _wallSet(scope);
    if (current.length == ids.length && current.containsAll(ids)) return;
    final Set<String> previous = Set<String>.of(current);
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

  Future<({List<Map<String, Object?>> docs, bool isComplete})?> _readRawWallSnapshot(String scope) async {
    final Map<String, Object?>? record = await _durable.read('$scope::snapshot');
    if (record == null) return null;
    final String? generation = record['generation'] as String?;
    final int shardCount = record['shardCount'] as int? ?? 0;
    final List<Map<String, Object?>> docs = <Map<String, Object?>>[];
    if (generation != null) {
      if (shardCount < 0) return (docs: docs, isComplete: false);
      if (shardCount == 0) return (docs: docs, isComplete: true);
      bool isComplete = true;
      final List<Map<String, Object?>?> shards = await Future.wait<Map<String, Object?>?>(
        <Future<Map<String, Object?>?>>[
          for (int index = 0; index < shardCount; index++) _durable.read('$scope::snapshot:$generation:$index'),
        ],
      );
      for (final Map<String, Object?>? shard in shards) {
        final Object? walls = shard?['walls'];
        if (shard == null || walls is! List) {
          isComplete = false;
          continue;
        }
        for (final Object? raw in walls) {
          if (raw is! Map) {
            isComplete = false;
            continue;
          }
          docs.add(Map<String, Object?>.from(raw));
        }
      }
      return (docs: docs, isComplete: isComplete);
    }
    final Object? legacyWalls = record['walls'];
    if (legacyWalls is List) {
      for (final Object? raw in legacyWalls) {
        if (raw is! Map) continue;
        docs.add(Map<String, Object?>.from(raw));
      }
    }
    return (docs: docs, isComplete: false);
  }

  Future<List<FavouriteWallEntity>> _readWallSnapshot(String scope) async {
    final ({List<Map<String, Object?>> docs, bool isComplete})? stored = await _readRawWallSnapshot(scope);
    if (stored == null) return <FavouriteWallEntity>[];
    final walls = <FavouriteWallEntity>[];
    for (final Map<String, Object?> data in stored.docs) {
      final dto = FavouriteWallDocDto.fromJson(Map<String, dynamic>.from(data));
      walls.add(mapFavouriteWallDoc(dto, dto.id));
    }
    final operations = await _readFavouriteOperations(scope, serialized: true);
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
      await _writeWallSnapshot(scope, update(current));
    });
  }

  Future<List<FavouriteWallEntity>> mergeServerWallSnapshot(String userId, Iterable<FavouriteWallEntity> serverWalls) {
    final String scope = _scope(userId);
    return _serialize(scope, () async {
      final Map<String, FavouriteWallEntity> desired = <String, FavouriteWallEntity>{
        for (final wall in serverWalls) wall.key: wall,
      };
      final operations = await _readFavouriteOperations(scope, serialized: true);
      for (final entry in operations.entries) {
        final operation = entry.value;
        final status = operation['status'];
        if (status != 'pending' && status != 'rejected') continue;
        final Object? payload = operation['wall'];
        final FavouriteWallEntity? opWall = payload is Map && payload.isNotEmpty
            ? mapFavouriteWallDoc(FavouriteWallDocDto.fromJson(Map<String, dynamic>.from(payload)), entry.key)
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
          final wall = opWall;
          desired[key] = wall.withSyncStatus(
            status == 'pending' ? FavouriteSyncStatus.pending : FavouriteSyncStatus.rejected,
          );
        }
      }
      final List<FavouriteWallEntity> merged = desired.values.toList()..sort(compareByCreatedAtDesc);
      await _saveWallSet(scope, merged.map((wall) => wall.key).toSet());
      final List<Map<String, Object?>> docs = _snapshotDocs(merged);
      final ({List<Map<String, Object?>> docs, bool isComplete})? stored = await _readRawWallSnapshot(scope);
      if (stored != null && stored.isComplete && _jsonDocsEqual(stored.docs, docs)) {
        return merged;
      }
      await _writeWallSnapshotDocs(scope, docs);
      return merged;
    });
  }

  List<Map<String, Object?>> _snapshotDocs(Iterable<FavouriteWallEntity> walls) {
    final docs = <Map<String, Object?>>[];
    final Set<String> seen = <String>{};
    for (final wall in walls) {
      if (wall.id.isEmpty || !seen.add(wall.key)) continue;
      docs.add(_jsonFavouriteDoc(wall));
    }
    return docs;
  }

  Future<void> _writeWallSnapshot(String scope, Iterable<FavouriteWallEntity> walls) =>
      _writeWallSnapshotDocs(scope, _snapshotDocs(walls));

  Future<void> _writeWallSnapshotDocs(String scope, List<Map<String, Object?>> docs) async {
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
    if (previousGeneration != null && previousGeneration != generation) {
      for (int index = 0; index < previousShardCount; index++) {
        await _durable.delete('$scope::snapshot:$previousGeneration:$index');
      }
    }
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

  Future<Map<String, Map<String, Object?>>> readFavouriteOperations(String userId) {
    return _readFavouriteOperations(_scope(userId), serialized: false);
  }

  Future<Map<String, Map<String, Object?>>> _readFavouriteOperations(String scope, {required bool serialized}) async {
    await _ensureLegacyOpsMigrated(scope);
    final records = await _opsDurable.readAll();
    final prefix = '$scope::op:';
    final Map<String, Map<String, Object?>> active = <String, Map<String, Object?>>{};
    final List<({String key, Object? operationId, Object? revision})> staleSynced =
        <({String key, Object? operationId, Object? revision})>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final Map<String, Object?> value = entry.value;
      if (value['status'] == 'synced') {
        staleSynced.add((key: entry.key, operationId: value['operationId'], revision: value['revision']));
        continue;
      }
      active[entry.key.substring(prefix.length)] = value;
    }
    if (staleSynced.isNotEmpty) {
      if (serialized) {
        await _deleteStaleSyncedOperations(scope, staleSynced);
      } else {
        await _serialize(scope, () => _deleteStaleSyncedOperations(scope, staleSynced));
      }
    }
    return active;
  }

  Future<void> _deleteStaleSyncedOperations(
    String scope,
    List<({String key, Object? operationId, Object? revision})> candidates,
  ) async {
    final List<String> confirmed = <String>[];
    for (int offset = 0; offset < candidates.length; offset += _cleanupBatchSize) {
      final int end = math.min(offset + _cleanupBatchSize, candidates.length);
      final List<String?> matched = await Future.wait<String?>(
        candidates.sublist(offset, end).map((candidate) async {
          try {
            final Map<String, Object?>? current = await _opsDurable.read(candidate.key);
            if (current == null || current['status'] != 'synced') return null;
            if (current['operationId'] != candidate.operationId) return null;
            if (current['revision'] != candidate.revision) return null;
            final Object? owner = current['owner'];
            if (owner != null && owner != scope) return null;
            return candidate.key;
          } catch (_) {
            return null;
          }
        }),
      );
      for (final String? key in matched) {
        if (key != null) confirmed.add(key);
      }
    }
    if (confirmed.isEmpty) return;
    if (_opsDurable.runtimeType == DurableJsonStore) {
      try {
        await _opsDurable.deleteBatch(confirmed);
      } catch (_) {}
      return;
    }
    for (final String key in confirmed) {
      try {
        await _opsDurable.delete(key);
      } catch (_) {}
    }
  }

  Future<bool> runFavouriteOperationsIfCurrent(
    String userId,
    Map<String, String> operationIds,
    Future<void> Function() send,
  ) {
    final String scope = _scope(userId);
    return _serializeSend<bool>(scope, () async {
      final bool isCurrent = await _serialize(scope, () async {
        await _ensureLegacyOpsMigrated(scope);
        for (final entry in operationIds.entries) {
          final current = await _opsDurable.read('$scope::op:${entry.key}');
          if (current?['operationId'] != entry.value || current?['owner'] != scope) return false;
        }
        return true;
      });
      if (!isCurrent) return false;
      await send();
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
        'operationId': _newOperationId(scope, wallId, revision),
        'desired': desired,
        'status': 'pending',
        'wall': _jsonDateValues(wall),
        'attempts': 0,
      };
      await _opsDurable.write('$scope::op:$wallId', operation);
    });
    return operation;
  }

  Map<String, Object?> _jsonFavouriteDoc(FavouriteWallEntity wall) =>
      _jsonDateValues(Map<String, Object?>.from(favouriteWallToDoc(wall)));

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
      _migratedOpsScopes.remove(scope);
      await _saveWallSet(scope, <String>{});
    });
  }

  static String _newOperationId(String scope, String wallId, int revision) {
    final int micros = DateTime.now().microsecondsSinceEpoch;
    final int hi = _random.nextInt(0x10000);
    final int lo = _random.nextInt(0x10000);
    final String salt = '${hi.toRadixString(16).padLeft(4, '0')}${lo.toRadixString(16).padLeft(4, '0')}';
    return '$scope:$wallId:$revision:$micros-${_operationNonce++}-$salt';
  }

  static bool _jsonDocsEqual(List<Map<String, Object?>> left, List<Map<String, Object?>> right) {
    if (left.length != right.length) return false;
    for (int i = 0; i < left.length; i++) {
      if (!_jsonValuesEqual(left[i], right[i])) return false;
    }
    return true;
  }

  static bool _jsonValuesEqual(Object? left, Object? right) {
    if (identical(left, right)) return true;
    if (left is num && right is num) {
      if ((left is int) != (right is int)) return false;
      return left == right;
    }
    if (left is List && right is List) {
      if (left.length != right.length) return false;
      for (int i = 0; i < left.length; i++) {
        if (!_jsonValuesEqual(left[i], right[i])) return false;
      }
      return true;
    }
    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      for (final MapEntry<Object?, Object?> entry in left.entries) {
        if (!right.containsKey(entry.key) || !_jsonValuesEqual(entry.value, right[entry.key])) return false;
      }
      return true;
    }
    return left == right;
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
