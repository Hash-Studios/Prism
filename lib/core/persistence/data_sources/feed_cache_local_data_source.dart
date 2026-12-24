import 'dart:collection';
import 'dart:convert';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/persistence/store_adapters/lazy_file_cache.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:injectable/injectable.dart';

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

  final DurableJsonStore _store;
  final LazyFileCache _legacyCache;
  final Map<String, _FeedCacheRecord> _records = <String, _FeedCacheRecord>{};
  final LinkedHashMap<String, FeedSnapshot> _memoryCache = LinkedHashMap<String, FeedSnapshot>();
  int _totalRecordBytes = 0;
  bool _evictionIndexLoaded = false;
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
        if (record.fileBytes > maxSnapshotBytes && _snapshotBytes(record.value) > maxSnapshotBytes) {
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
            await _store.write(key, migrated);
            _putRecord(key, _FeedCacheRecord(cachedAtUtc: snapshot.cachedAtUtc, bytes: bytes));
            _cachePut(key, snapshot);
            await _evictOverBudget();
            return _cloneSnapshot(snapshot);
          }
        }
      }
      return null;
    });
  }

  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) => _serialize(() async {
    final String key = PersistenceKeys.cacheFeed(source, scope);
    final DateTime cachedAtUtc = _nextCachedAtUtc();
    final Object? safePayload = toJsonSafe(payload);
    final Map<String, Object?> value = <String, Object?>{
      'cachedAtUtc': cachedAtUtc.toIso8601String(),
      'ttlHours': ttlHours,
      'payload': safePayload,
    };
    final int bytes = _snapshotBytes(value);
    if (bytes > maxSnapshotBytes) {
      throw const DurableJsonStoreLimitException('The feed snapshot is larger than the feed cache budget.');
    }
    await _ensureEvictionIndexLoaded();
    await _store.write(key, value);
    _putRecord(key, _FeedCacheRecord(cachedAtUtc: cachedAtUtc, bytes: bytes));
    _cachePut(key, FeedSnapshot(payload: _cloneJsonValue(safePayload), cachedAtUtc: cachedAtUtc, ttlHours: ttlHours));
    await _evictOverBudget();
  });

  Future<void> clearAllFeedCaches() => _serialize(() async {
    _memoryCache.clear();
    _records.clear();
    _totalRecordBytes = 0;
    _evictionIndexLoaded = true;
    _loading = null;
    await Future.wait(<Future<void>>[_store.clear(), _legacyCache.clearPrefix(PersistenceKeys.cacheFeedPrefix)]);
  });

  Future<T> _serialize<T>(Future<T> Function() action) {
    _inFlightMutations++;
    final Future<T> result = _mutationTail.then((_) => action());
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
    final Map<String, DurableJsonRecord> stored = await _store.readAllWithMeta();
    for (final MapEntry<String, DurableJsonRecord> entry in stored.entries) {
      if (!entry.key.startsWith(PersistenceKeys.cacheFeedPrefix)) continue;
      final DurableJsonRecord record = entry.value;
      if (record.fileBytes > maxSnapshotBytes && _snapshotBytes(record.value) > maxSnapshotBytes) continue;
      final DateTime? cachedAt = _extractCachedAtUtc(record.value);
      if (cachedAt == null) continue;
      _putRecord(entry.key, _FeedCacheRecord(cachedAtUtc: cachedAt, bytes: record.valueBytes));
      final DateTime? last = _lastCachedAtUtc;
      if (last == null || cachedAt.isAfter(last)) {
        _lastCachedAtUtc = cachedAt;
      }
    }
    _evictionIndexLoaded = true;
    await _evictOverBudget();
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
  const _FeedCacheRecord({required this.cachedAtUtc, required this.bytes});

  final DateTime cachedAtUtc;
  final int bytes;
}
