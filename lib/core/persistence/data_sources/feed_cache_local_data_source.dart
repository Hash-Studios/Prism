import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/persistence/store_adapters/lazy_file_cache.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as path;

class FeedSnapshot {
  const FeedSnapshot({required this.payload, required this.cachedAtUtc, required this.ttlHours});

  final Object? payload;
  final DateTime cachedAtUtc;
  final int ttlHours;

  bool get isStale => DateTime.now().toUtc().difference(cachedAtUtc) > Duration(hours: ttlHours);
}

@lazySingleton
class FeedCacheLocalDataSource {
  FeedCacheLocalDataSource({@ignoreParam DurableJsonStore? store, @ignoreParam LazyFileCache? legacyCache})
    : _store = store ?? DurableJsonStore('feed_cache'),
      _legacyCache = legacyCache ?? LazyFileCache('feed_cache');

  static const int maxSnapshots = 100;
  static const int maxSnapshotBytes = 512 * 1024;
  static const int maxTotalBytes = 4 * 1024 * 1024;
  static const int _maxMemoryCacheEntries = 8;
  static const String _evictionIndexFileName = '.feed_eviction.idx';
  static const int _evictionIndexVersion = 2;

  final DurableJsonStore _store;
  final LazyFileCache _legacyCache;
  final Map<String, _FeedCacheRecord> _records = <String, _FeedCacheRecord>{};

  /// Files in the store that hold no usable record. The index names them too, or each start would rescan because of them.
  final Map<String, (int fileBytes, int modified)> _otherFiles = <String, (int, int)>{};
  final LinkedHashMap<String, FeedSnapshot> _memoryCache = LinkedHashMap<String, FeedSnapshot>();
  int _totalRecordBytes = 0;
  bool _evictionIndexLoaded = false;
  bool _evictionIndexDirty = false;
  DateTime? _lastCachedAtUtc;
  Future<void>? _loading;
  Future<void> _mutationTail = Future<void>.value();
  int _inFlightMutations = 0;

  Future<FeedSnapshot?> read({required String source, required String scope}) {
    final String key = PersistenceKeys.cacheFeed(source, scope);
    if (_inFlightMutations == 0) {
      final FeedSnapshot? hit = _cacheGet(key);
      if (hit != null) {
        return Future<FeedSnapshot?>.value(_cloneSnapshot(hit));
      }
    }
    return _serialize(() async {
      final FeedSnapshot? hit = _cacheGet(key);
      if (hit != null) {
        return _cloneSnapshot(hit);
      }
      final DurableJsonRecord? record = await _store.readWithMeta(key);
      if (record != null) {
        if (record.valueBytes > maxSnapshotBytes) {
          return null;
        }
        final FeedSnapshot? snapshot = _decodeTrusted(record.value);
        if (snapshot == null) return null;
        _cachePut(key, snapshot);
        if (_evictionIndexLoaded && !_records.containsKey(key)) {
          _putRecord(key, _FeedCacheRecord(cachedAtUtc: snapshot.cachedAtUtc, bytes: record.valueBytes));
        }
        return _cloneSnapshot(snapshot);
      }
      final Object? legacy = await _legacyCache.get(key);
      if (legacy is Map) {
        final Map<String, Object?> migrated = toJsonMap(legacy).cast<String, Object?>();
        final int bytes = _snapshotBytes(migrated);
        if (bytes <= maxSnapshotBytes) {
          final FeedSnapshot? snapshot = _decodeTrusted(migrated);
          if (snapshot != null) {
            await _ensureEvictionIndexLoaded();
            await _store.writeWithBudget(key, migrated, maxValueBytes: maxSnapshotBytes, cloneValue: false);
            await _recordWrite(key, snapshot.cachedAtUtc, bytes);
            _cachePut(key, snapshot);
            await _evictOverBudget();
            return _cloneSnapshot(snapshot);
          }
        }
      }
      return null;
    });
  }

  Future<void> write({required String source, required String scope, required Object? payload, required int ttlHours}) {
    // Capture a detached, JSON-safe snapshot synchronously so post-call mutations cannot race with queued writes.
    final Object? safePayload = toJsonSafe(payload);
    return _serialize(() async {
      final String key = PersistenceKeys.cacheFeed(source, scope);
      final DateTime cachedAtUtc = _nextCachedAtUtc();
      final Map<String, Object?> value = <String, Object?>{
        'cachedAtUtc': cachedAtUtc.toIso8601String(),
        'ttlHours': ttlHours,
        'payload': safePayload,
      };
      await _ensureEvictionIndexLoaded();
      final int bytes = await _store.writeWithBudget(key, value, maxValueBytes: maxSnapshotBytes, cloneValue: false);
      await _recordWrite(key, cachedAtUtc, bytes);
      _cachePut(key, FeedSnapshot(payload: safePayload, cachedAtUtc: cachedAtUtc, ttlHours: ttlHours));
      await _evictOverBudget();
    });
  }

  Future<void> clearAllFeedCaches() => _serialize(() async {
    _memoryCache.clear();
    _records.clear();
    _otherFiles.clear();
    _totalRecordBytes = 0;
    _evictionIndexLoaded = true;
    _evictionIndexDirty = false;
    _loading = null;
    await Future.wait(<Future<void>>[_store.clear(), _legacyCache.clearPrefix(PersistenceKeys.cacheFeedPrefix)]);
  });

  Future<T> _serialize<T>(Future<T> Function() action) {
    _inFlightMutations++;
    final Future<T> result = _mutationTail.then((_) async {
      try {
        return await action();
      } finally {
        // The last queued action saves the index, inside the queue, so no write outlives its caller or overlaps another.
        if (_evictionIndexDirty && _inFlightMutations == 1) {
          _evictionIndexDirty = false;
          await _persistEvictionIndex();
        }
      }
    });
    _mutationTail = result.then<void>(
      (_) {
        _inFlightMutations--;
      },
      onError: (Object _, StackTrace _) {
        _inFlightMutations--;
      },
    );
    return result;
  }

  Future<void> _ensureEvictionIndexLoaded() async {
    if (_evictionIndexLoaded) return;
    final Future<void> loading = _loading ??= _loadEvictionIndex();
    try {
      await loading;
    } catch (_) {
      if (identical(_loading, loading)) _loading = null;
      rethrow;
    }
  }

  Future<void> _loadEvictionIndex() async {
    if (await _tryLoadPersistedEvictionIndex()) {
      _evictionIndexLoaded = true;
      await _evictOverBudget();
      return;
    }
    _useEvictionMeta(
      await _store.readFeedEvictionMetadata(
        keyPrefix: PersistenceKeys.cacheFeedPrefix,
        maxValueBytes: maxSnapshotBytes,
      ),
    );
    _evictionIndexLoaded = true;
    _evictionIndexDirty = true;
    await _evictOverBudget();
  }

  void _useEvictionMeta(FeedEvictionScan stored) {
    _otherFiles
      ..clear()
      ..addAll(stored.others);
    for (final MapEntry<String, FeedEvictionMeta> entry in stored.records.entries) {
      final FeedEvictionMeta meta = entry.value;
      final DateTime cachedAt = DateTime.fromMicrosecondsSinceEpoch(meta.cachedAt, isUtc: true);
      _putRecord(
        entry.key,
        _FeedCacheRecord(cachedAtUtc: cachedAt, bytes: meta.valueBytes, file: (meta.fileBytes, meta.modified)),
      );
      final DateTime? last = _lastCachedAtUtc;
      if (last == null || cachedAt.isAfter(last)) _lastCachedAtUtc = cachedAt;
    }
  }

  Future<bool> _tryLoadPersistedEvictionIndex() async {
    try {
      final Directory dir = await _store.resolveDirectory();
      final FeedEvictionScan? saved = await compute(
        _readMatchingEvictionIndex,
        dir.path,
        debugLabel: 'feedCache.readIndex',
      );
      if (saved == null) return false;
      _useEvictionMeta(saved);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Reads the saved index in a worker isolate. Returns null unless it names every `.json` file on disk, each with the
  /// size and modified time it has now.
  static FeedEvictionScan? _readMatchingEvictionIndex(String directoryPath) {
    final File indexFile = File(path.join(directoryPath, _evictionIndexFileName));
    if (!indexFile.existsSync()) return null;
    final Object? decoded = jsonDecode(indexFile.readAsStringSync());
    if (decoded is! Map<String, dynamic> || decoded['v'] != _evictionIndexVersion) return null;
    final Object? rawEntries = decoded['e'];
    final Object? rawOthers = decoded['o'];
    if (rawEntries is! Map<String, dynamic> || rawOthers is! Map<String, dynamic>) return null;
    final Map<String, FeedEvictionMeta> entries = <String, FeedEvictionMeta>{};
    final Map<String, (int, int)> others = <String, (int, int)>{};
    for (final MapEntry<String, dynamic> entry in rawOthers.entries) {
      if (entry.value case [final int fileBytes, final int modified]) {
        others[entry.key] = (fileBytes, modified);
      } else {
        return null;
      }
    }
    final Map<String, (int, int)> expectedFiles = <String, (int, int)>{...others};
    for (final MapEntry<String, dynamic> entry in rawEntries.entries) {
      if (!entry.key.startsWith(PersistenceKeys.cacheFeedPrefix)) return null;
      if (entry.value case [
        final int cachedAt,
        final int valueBytes,
        final int fileBytes,
        final int modified,
      ] when valueBytes >= 0 && valueBytes <= maxSnapshotBytes) {
        entries[entry.key] = (cachedAt: cachedAt, valueBytes: valueBytes, fileBytes: fileBytes, modified: modified);
        expectedFiles[DurableJsonStore.recordIdOf(entry.key)] = (fileBytes, modified);
      } else {
        return null;
      }
    }
    for (final FileSystemEntity entity in Directory(directoryPath).listSync(followLinks: false)) {
      if (entity is! File || path.extension(entity.path) != '.json') continue;
      final FileStat stat = entity.statSync();
      final (int, int)? expected = expectedFiles.remove(path.basenameWithoutExtension(entity.path));
      if (expected != (stat.size, stat.modified.microsecondsSinceEpoch)) return null;
    }
    return expectedFiles.isEmpty ? (records: entries, others: others) : null;
  }

  Future<void> _persistEvictionIndex() async {
    try {
      final Directory dir = await _store.resolveDirectory();
      // A record without file details is left out. The next start then finds a file the index does not name and rescans.
      final Map<String, Object?> entries = <String, Object?>{
        for (final MapEntry<String, _FeedCacheRecord> entry in _records.entries)
          if (entry.value.file case (final int fileBytes, final int modified))
            entry.key: <int>[entry.value.cachedAtUtc.microsecondsSinceEpoch, entry.value.bytes, fileBytes, modified],
      };
      final Map<String, Object?> others = <String, Object?>{
        for (final MapEntry<String, (int, int)> entry in _otherFiles.entries)
          entry.key: <int>[entry.value.$1, entry.value.$2],
      };
      final String encoded = jsonEncode(<String, Object?>{'v': _evictionIndexVersion, 'e': entries, 'o': others});
      await File(path.join(dir.path, _evictionIndexFileName)).writeAsString(encoded);
    } catch (_) {
      // Best effort: the next start rebuilds the index from the records.
    }
  }

  Future<void> _recordWrite(String key, DateTime cachedAtUtc, int bytes) async {
    (int, int)? file;
    try {
      file = await _store.statRecord(key);
    } on FileSystemException {
      // The snapshot is saved. Only the index goes without this record.
    }
    _putRecord(key, _FeedCacheRecord(cachedAtUtc: cachedAtUtc, bytes: bytes, file: file));
    _otherFiles.remove(DurableJsonStore.recordIdOf(key));
    _evictionIndexDirty = true;
  }

  void _putRecord(String key, _FeedCacheRecord record) {
    final _FeedCacheRecord? previous = _records[key];
    if (previous != null) {
      _totalRecordBytes -= previous.bytes;
    }
    _records[key] = record;
    _totalRecordBytes += record.bytes;
  }

  Future<void> _evictOverBudget() async {
    if (_records.length <= maxSnapshots && _totalRecordBytes <= maxTotalBytes) {
      return;
    }
    final List<MapEntry<String, _FeedCacheRecord>> oldestFirst = _records.entries.toList(growable: false)
      ..sort((a, b) => a.value.cachedAtUtc.compareTo(b.value.cachedAtUtc));
    var bytes = _totalRecordBytes;
    var count = _records.length;
    final List<String> keysToDelete = <String>[];
    for (final MapEntry<String, _FeedCacheRecord> entry in oldestFirst) {
      if (count <= maxSnapshots && bytes <= maxTotalBytes) break;
      if (count <= 1) break;
      keysToDelete.add(entry.key);
      count--;
      bytes -= entry.value.bytes;
    }
    if (keysToDelete.isEmpty) return;
    Set<String> deletedKeys;
    Object? deleteError;
    StackTrace? deleteStack;
    try {
      deletedKeys = await _store.deleteBatch(keysToDelete);
    } on DurableJsonBatchDeleteException catch (error, stackTrace) {
      deletedKeys = error.deletedKeys;
      deleteError = error;
      deleteStack = stackTrace;
    }
    for (final String key in deletedKeys) {
      final _FeedCacheRecord? removed = _records.remove(key);
      if (removed != null) {
        _totalRecordBytes -= removed.bytes;
      }
      _memoryCache.remove(key);
    }
    _evictionIndexDirty = true;
    if (deleteError != null) {
      Error.throwWithStackTrace(deleteError, deleteStack!);
    }
  }

  FeedSnapshot? _cacheGet(String key) {
    final FeedSnapshot? hit = _memoryCache.remove(key);
    if (hit != null) {
      _memoryCache[key] = hit;
    }
    return hit;
  }

  void _cachePut(String key, FeedSnapshot snapshot) {
    _memoryCache.remove(key);
    _memoryCache[key] = snapshot;
    while (_memoryCache.length > _maxMemoryCacheEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  DateTime _nextCachedAtUtc() {
    final DateTime now = DateTime.now().toUtc();
    final DateTime? last = _lastCachedAtUtc;
    final DateTime next = (last != null && !now.isAfter(last)) ? last.add(const Duration(microseconds: 1)) : now;
    _lastCachedAtUtc = next;
    return next;
  }

  DateTime? _extractCachedAtUtc(Map<String, Object?> raw) {
    final Object? ttlHours = raw['ttlHours'];
    if (ttlHours != null && ttlHours is! num) return null;
    return DateTime.tryParse(raw['cachedAtUtc']?.toString() ?? '')?.toUtc();
  }

  FeedSnapshot? _decodeTrusted(Map<String, Object?> raw) {
    final DateTime? cachedAt = _extractCachedAtUtc(raw);
    if (cachedAt == null) return null;
    final Object? ttlHours = raw['ttlHours'];
    return FeedSnapshot(payload: raw['payload'], cachedAtUtc: cachedAt, ttlHours: (ttlHours as num?)?.toInt() ?? 1);
  }

  static FeedSnapshot _cloneSnapshot(FeedSnapshot snapshot) => FeedSnapshot(
    payload: _cloneJsonValue(snapshot.payload),
    cachedAtUtc: snapshot.cachedAtUtc,
    ttlHours: snapshot.ttlHours,
  );

  static Object? _cloneJsonValue(Object? value) {
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is List) {
      return List<Object?>.generate(value.length, (int i) => _cloneJsonValue(value[i]));
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): _cloneJsonValue(entry.value),
      };
    }
    return value;
  }

  int _snapshotBytes(Map<String, Object?> value) => utf8.encode(jsonEncode(value)).length;
}

class _FeedCacheRecord {
  const _FeedCacheRecord({required this.cachedAtUtc, required this.bytes, this.file});

  final DateTime cachedAtUtc;
  final int bytes;

  /// The size and modified time of the saved file, or null when unknown.
  final (int fileBytes, int modifiedMicros)? file;
}
