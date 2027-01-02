import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _transientFirestoreCodes = {'unavailable', 'deadline-exceeded', 'internal', 'resource-exhausted'};

/// Firestore SDK offline persistence cache cap (100 MB vs. 40 MB SDK default) so hot collections stay cached on disk.
const int firestoreDiskCacheSizeBytes = 100 * 1024 * 1024;

final Expando<bool> _configuredFirestoreInstances = Expando<bool>('prism_firestore_settings');

/// Configures offline persistence and a 100 MB disk cache once on a production [FirebaseFirestore] instance.
/// Skips local QA / emulator modes and instances that already explicitly disabled persistence or set a custom host.
FirebaseFirestore configureFirestoreInstance(FirebaseFirestore instance) {
  if (_configuredFirestoreInstances[instance] == true) {
    return instance;
  }
  _configuredFirestoreInstances[instance] = true;
  if (Env.localQa || Env.creatorStatsEmulator) {
    return instance;
  }
  try {
    final Settings current = instance.settings;
    if (current.persistenceEnabled == false || current.host != null) {
      return instance;
    }
    if (current.cacheSizeBytes != firestoreDiskCacheSizeBytes) {
      instance.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: firestoreDiskCacheSizeBytes);
    }
  } catch (_) {
    // Firestore may already be started or settings may be locked in tests; keep existing settings.
  }
  return instance;
}

/// Document-id filters and orders use [FieldPath.documentId]. The string `__name__` is not that field.
Object firestoreQueryField(String field) => field == firestoreDocumentIdField ? FieldPath.documentId : field;

bool _isTransientFirestoreError(FirestoreError e) => e.code != null && _transientFirestoreCodes.contains(e.code);

class _RawQueryDoc {
  const _RawQueryDoc(this.id, this.data);

  final String id;
  final Map<String, dynamic> data;
}

class _QueryCacheEntry {
  const _QueryCacheEntry(this.spec, this.docs, this.cachedAt);

  final FirestoreQuerySpec spec;
  final List<_RawQueryDoc> docs;
  final DateTime cachedAt;

  String get collection => spec.collection;
}

class _InflightQuery {
  _InflightQuery(this.spec, this.future);

  final FirestoreQuerySpec spec;
  final Future<_QueryCacheEntry> future;
  bool invalidated = false;

  String get collection => spec.collection;
}

class _DocCacheEntry {
  const _DocCacheEntry({required this.collection, required this.id, required this.data, required this.cachedAt});

  final String collection;
  final String id;
  final Map<String, dynamic>? data;
  final DateTime cachedAt;
}

class _InflightDoc {
  _InflightDoc(this.collection, this.id, this.future);

  final String collection;
  final String id;
  final Future<_DocCacheEntry> future;
  bool invalidated = false;
}

class _CountCacheEntry {
  const _CountCacheEntry(this.spec, this.count, this.cachedAt);

  final FirestoreQuerySpec spec;
  final int count;
  final DateTime cachedAt;

  String get collection => spec.collection;
}

class _InflightCount {
  _InflightCount(this.spec, this.future);

  final FirestoreQuerySpec spec;
  final Future<_CountCacheEntry> future;
  bool invalidated = false;

  String get collection => spec.collection;
}

class _FirestoreTransactionBridge implements FirestoreTransaction {
  _FirestoreTransactionBridge(this._firestore, this._transaction);

  final FirebaseFirestore _firestore;
  final Transaction _transaction;
  final List<({String collection, String id})> writtenDocs = <({String collection, String id})>[];

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    final DocumentSnapshot<Map<String, dynamic>> snapshot = await _transaction.get(ref);
    return snapshot.data();
  }

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    _transaction.set(ref, data, SetOptions(merge: merge));
    writtenDocs.add((collection: collection, id: id));
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    _transaction.update(ref, data);
    writtenDocs.add((collection: collection, id: id));
  }

  @override
  void deleteDoc(String collection, String id) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    _transaction.delete(ref);
    writtenDocs.add((collection: collection, id: id));
  }
}

class _FirestoreBatchBridge implements FirestoreBatch {
  _FirestoreBatchBridge(this._batch, this._firestore);

  final WriteBatch _batch;
  final FirebaseFirestore _firestore;
  final List<({String collection, String? id})> writtenDocs = <({String collection, String? id})>[];

  @override
  void addDoc(String collection, Map<String, dynamic> data) {
    _batch.set(_firestore.collection(collection).doc(), data, SetOptions(merge: false));
    writtenDocs.add((collection: collection, id: null));
  }

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) {
    _batch.set(_firestore.collection(collection).doc(id), data, SetOptions(merge: false));
    writtenDocs.add((collection: collection, id: id));
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    _batch.update(_firestore.collection(collection).doc(id), data);
    writtenDocs.add((collection: collection, id: id));
  }

  @override
  void deleteDoc(String collection, String id) {
    _batch.delete(_firestore.collection(collection).doc(id));
    writtenDocs.add((collection: collection, id: id));
  }
}

class FirestoreTrackedClient implements FirestoreClient, FirestoreQueryCacheInvalidator, FirestoreUnaryServerReader {
  FirestoreTrackedClient(FirebaseFirestore firestore, this._telemetry, {DateTime Function()? clock})
    : _telemetryIsNoop = _telemetry.isNoop,
      _firestoreFactory = (() => firestore),
      _waitUntilReady = null,
      _waitUntilStreamReady = null,
      _now = clock ?? DateTime.now,
      _ready = true;

  /// One-shot operations use the bounded startup wait and fail as `unavailable` if Firebase is still not ready. Streams
  /// wait for eventual initialization so a slow startup does not permanently close their subscriptions.
  FirestoreTrackedClient.deferred(
    this._firestoreFactory,
    this._telemetry, {
    Future<bool> Function()? waitUntilReady,
    DateTime Function()? clock,
  }) : _telemetryIsNoop = _telemetry.isNoop,
       _waitUntilReady = waitUntilReady ?? _waitForFirebaseInit,
       _waitUntilStreamReady = waitUntilReady ?? _waitForFirebaseStreamInit,
       _now = clock ?? DateTime.now,
       _ready = false;

  static Future<bool> _waitForFirebaseInit() async {
    try {
      return await FirebaseInit.waitUntilReady();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _waitForFirebaseStreamInit() async {
    try {
      return await FirebaseInit.readyFuture;
    } catch (_) {
      return false;
    }
  }

  final bool _telemetryIsNoop;
  final Future<bool> Function()? _waitUntilReady;
  final Future<bool> Function()? _waitUntilStreamReady;
  final DateTime Function() _now;
  bool _ready;

  final FirebaseFirestore Function() _firestoreFactory;
  FirebaseFirestore get _firestore => _firestoreFactory();

  Future<bool> _ensureReady() async {
    if (!_ready) _ready = await _waitUntilReady!();
    return _ready;
  }

  Future<void> _ensureStreamReady() async {
    if (_ready) return;
    if (!await _waitUntilStreamReady!()) {
      throw FirestoreNotReadyError();
    }
    _ready = true;
  }

  final FirestoreTelemetrySink _telemetry;
  final Map<String, _InflightQuery> _inflightQueries = <String, _InflightQuery>{};
  final Map<String, _QueryCacheEntry> _queryCache = <String, _QueryCacheEntry>{};
  final Map<String, _InflightDoc> _inflightDocs = <String, _InflightDoc>{};
  final Map<String, _DocCacheEntry> _docCache = <String, _DocCacheEntry>{};
  final Map<String, _InflightCount> _inflightCounts = <String, _InflightCount>{};
  final Map<String, _CountCacheEntry> _countCache = <String, _CountCacheEntry>{};
  int _globalCacheGeneration = 0;
  final Map<String, int> _collectionCacheGenerations = <String, int>{};

  int _cacheGenerationFor(String collection) => _globalCacheGeneration + (_collectionCacheGenerations[collection] ?? 0);

  // Untokened reads cannot participate in selective write invalidation.
  final Map<String, int> _collectionWriteGenerations = <String, int>{};

  int _untrackedReadGenerationFor(String collection) =>
      _cacheGenerationFor(collection) + (_collectionWriteGenerations[collection] ?? 0);

  void _bumpCollectionGeneration(String collection) {
    _collectionCacheGenerations[collection] = (_collectionCacheGenerations[collection] ?? 0) + 1;
  }

  @override
  void clearQueryCache({String? collection}) {
    if (collection == null || collection.isEmpty) {
      _globalCacheGeneration++;
      for (final _InflightQuery inflight in _inflightQueries.values) {
        inflight.invalidated = true;
      }
      for (final _InflightDoc inflight in _inflightDocs.values) {
        inflight.invalidated = true;
      }
      for (final _InflightCount inflight in _inflightCounts.values) {
        inflight.invalidated = true;
      }
      _queryCache.clear();
      _inflightQueries.clear();
      _docCache.clear();
      _inflightDocs.clear();
      _countCache.clear();
      _inflightCounts.clear();
      _cursorDocCache.clear();
      return;
    }

    _bumpCollectionGeneration(collection);
    _queryCache.removeWhere((_, entry) => entry.collection == collection);
    _inflightQueries.removeWhere((_, inflight) {
      if (inflight.collection == collection) {
        inflight.invalidated = true;
        return true;
      }
      return false;
    });
    _docCache.removeWhere((_, entry) => entry.collection == collection);
    _inflightDocs.removeWhere((_, inflight) {
      if (inflight.collection == collection) {
        inflight.invalidated = true;
        return true;
      }
      return false;
    });
    _countCache.removeWhere((_, entry) => entry.collection == collection);
    _inflightCounts.removeWhere((_, inflight) {
      if (inflight.collection == collection) {
        inflight.invalidated = true;
        return true;
      }
      return false;
    });
    final String prefix = '$collection::';
    _cursorDocCache.removeWhere((key, _) => key.startsWith(prefix));
  }

  static String _rootField(String field) {
    final int dot = field.indexOf('.');
    return dot == -1 ? field : field.substring(0, dot);
  }

  static bool _specExcludesDocId(FirestoreQuerySpec spec, String docId) {
    for (final FirestoreFilter filter in spec.filters) {
      if (filter.field != firestoreDocumentIdField) continue;
      if (filter.op == FirestoreFilterOp.isEqualTo && filter.value is String && filter.value != docId) {
        return true;
      }
      if (filter.op == FirestoreFilterOp.whereIn && filter.value is List) {
        final List<Object?> values = filter.value! as List<Object?>;
        if (values.every((v) => v is String) && !values.contains(docId)) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _fieldsOverlapSpec(FirestoreQuerySpec spec, Set<String> updatedFields, {required bool includeOrderBy}) {
    final Set<String> updatedRoots = <String>{for (final String f in updatedFields) _rootField(f)};
    bool matchesField(String specField) {
      if (specField == firestoreDocumentIdField) return false;
      if (updatedFields.contains(specField)) return true;
      final String root = _rootField(specField);
      return updatedRoots.contains(root);
    }

    for (final FirestoreFilter filter in spec.filters) {
      if (matchesField(filter.field)) return true;
    }
    if (includeOrderBy) {
      for (final FirestoreOrderBy order in spec.orderBy) {
        if (matchesField(order.field)) return true;
      }
    }
    return false;
  }

  bool _shouldInvalidateQueryEntry(
    _QueryCacheEntry entry, {
    required String collection,
    String? docId,
    Set<String>? updatedFields,
    bool isUpdateOnly = false,
  }) {
    if (entry.collection != collection) return false;
    if (docId == null || docId.isEmpty) return true;
    if (_specExcludesDocId(entry.spec, docId)) return false;
    if (!isUpdateOnly || updatedFields == null) return true;
    if (entry.spec.filters.isEmpty) return true;
    if (entry.docs.any((doc) => doc.id == docId)) return true;
    return _fieldsOverlapSpec(entry.spec, updatedFields, includeOrderBy: true);
  }

  bool _shouldInvalidateInflightQuery(
    FirestoreQuerySpec spec, {
    required String collection,
    String? docId,
    Set<String>? updatedFields,
    bool isUpdateOnly = false,
  }) {
    if (spec.collection != collection) return false;
    if (docId == null || docId.isEmpty) return true;
    if (_specExcludesDocId(spec, docId)) return false;
    if (!isUpdateOnly || updatedFields == null) return true;
    if (spec.filters.isEmpty) return true;
    return _fieldsOverlapSpec(spec, updatedFields, includeOrderBy: true);
  }

  bool _shouldInvalidateCountSpec(
    FirestoreQuerySpec spec, {
    required String collection,
    String? docId,
    Set<String>? updatedFields,
    bool isUpdateOnly = false,
  }) {
    if (spec.collection != collection) return false;
    if (docId == null || docId.isEmpty) return true;
    if (_specExcludesDocId(spec, docId)) return false;
    if (!isUpdateOnly || updatedFields == null) return true;
    return _fieldsOverlapSpec(spec, updatedFields, includeOrderBy: false);
  }

  void _invalidateAfterWrite({
    required String collection,
    String? docId,
    Set<String>? updatedFields,
    bool isUpdateOnly = false,
  }) {
    if (collection.isEmpty) return;
    if (docId == null || docId.isEmpty) {
      _bumpCollectionGeneration(collection);
    } else {
      _collectionWriteGenerations.update(collection, (generation) => generation + 1, ifAbsent: () => 1);
    }
    _queryCache.removeWhere(
      (_, entry) => _shouldInvalidateQueryEntry(
        entry,
        collection: collection,
        docId: docId,
        updatedFields: updatedFields,
        isUpdateOnly: isUpdateOnly,
      ),
    );
    _inflightQueries.removeWhere((_, inflight) {
      if (_shouldInvalidateInflightQuery(
        inflight.spec,
        collection: collection,
        docId: docId,
        updatedFields: updatedFields,
        isUpdateOnly: isUpdateOnly,
      )) {
        inflight.invalidated = true;
        return true;
      }
      return false;
    });
    _countCache.removeWhere(
      (_, entry) => _shouldInvalidateCountSpec(
        entry.spec,
        collection: collection,
        docId: docId,
        updatedFields: updatedFields,
        isUpdateOnly: isUpdateOnly,
      ),
    );
    _inflightCounts.removeWhere((_, inflight) {
      if (_shouldInvalidateCountSpec(
        inflight.spec,
        collection: collection,
        docId: docId,
        updatedFields: updatedFields,
        isUpdateOnly: isUpdateOnly,
      )) {
        inflight.invalidated = true;
        return true;
      }
      return false;
    });
    if (docId != null && docId.isNotEmpty) {
      final String docKey = _docCacheKey(collection, docId);
      _docCache.remove(docKey);
      for (final bool cacheFirst in const <bool>[false, true]) {
        _inflightDocs.remove(_inflightDocKey(docKey, preferCacheFirst: cacheFirst))?.invalidated = true;
      }
      _cursorDocCache.remove(docKey);
    }
  }

  final Map<String, DocumentSnapshot<Map<String, dynamic>>> _cursorDocCache =
      <String, DocumentSnapshot<Map<String, dynamic>>>{};

  static const int _defaultCacheWindowMs = 30000;

  /// Stale-while-revalidate serves an expired entry only up to this many TTLs old; older entries refetch.
  static const int _maxStaleTtlMultiplier = 10;
  static const int _maxQueryCacheEntries = 200;
  static const int _maxDocCacheEntries = 200;
  static const int _maxCountCacheEntries = 200;
  static const int _maxCursorDocCacheEntries = 600;
  static const int _transactionMaxRetries = 2;

  Query<Map<String, dynamic>> _applySpec(FirestoreQuerySpec spec) {
    Query<Map<String, dynamic>> query = _firestore.collection(spec.collection);
    for (final FirestoreFilter filter in spec.filters) {
      final Object field = firestoreQueryField(filter.field);
      switch (filter.op) {
        case FirestoreFilterOp.isEqualTo:
          query = query.where(field, isEqualTo: filter.value);
        case FirestoreFilterOp.isNotEqualTo:
          query = query.where(field, isNotEqualTo: filter.value);
        case FirestoreFilterOp.isLessThan:
          query = query.where(field, isLessThan: filter.value);
        case FirestoreFilterOp.isLessThanOrEqualTo:
          query = query.where(field, isLessThanOrEqualTo: filter.value);
        case FirestoreFilterOp.isGreaterThan:
          query = query.where(field, isGreaterThan: filter.value);
        case FirestoreFilterOp.isGreaterThanOrEqualTo:
          query = query.where(field, isGreaterThanOrEqualTo: filter.value);
        case FirestoreFilterOp.arrayContains:
          query = query.where(field, arrayContains: filter.value);
        case FirestoreFilterOp.arrayContainsAny:
          query = query.where(field, arrayContainsAny: filter.value as List<Object?>?);
        case FirestoreFilterOp.whereIn:
          query = query.where(field, whereIn: filter.value as List<Object?>?);
        case FirestoreFilterOp.whereNotIn:
          query = query.where(field, whereNotIn: filter.value as List<Object?>?);
        case FirestoreFilterOp.isNull:
          query = query.where(field, isNull: filter.value as bool? ?? true);
      }
    }
    if (spec.collection == 'walls' &&
        spec.filters.any(
          (filter) => filter.field == 'review' && filter.op == FirestoreFilterOp.isEqualTo && filter.value == true,
        )) {
      query = query
          .where('originalProtected', isEqualTo: true)
          .where('wallpaper_url', isEqualTo: '')
          .where('wallpaper_path', isEqualTo: '')
          .where('wallpaper_sha', isEqualTo: '')
          .where('thumb_path', isEqualTo: '')
          .where('thumb_sha', isEqualTo: '');
    }
    for (final FirestoreOrderBy order in spec.orderBy) {
      query = order.field == firestoreDocumentIdField
          ? query.orderBy(FieldPath.documentId, descending: order.descending)
          : query.orderBy(order.field, descending: order.descending);
    }
    if (spec.startAfterFieldValues != null && spec.startAfterFieldValues!.isNotEmpty) {
      query = query.startAfter(spec.startAfterFieldValues!);
    }
    if (spec.limit != null) {
      query = query.limit(spec.limit!);
    }
    return query;
  }

  List<String> _orderByList(FirestoreQuerySpec spec) =>
      spec.orderBy.map((e) => '${e.field}:${e.descending ? 'desc' : 'asc'}').toList(growable: false);

  String _queryKey(FirestoreQuerySpec spec) => spec.cacheKey;

  String _docCacheKey(String collection, String docId) => '$collection::$docId';

  /// Cache-first and network reads never share an in-flight future, so a network caller never gets a disk-cache answer.
  String _inflightDocKey(String docKey, {required bool preferCacheFirst}) =>
      preferCacheFirst ? '$docKey::cacheFirst' : docKey;

  String _cursorDocKey(String collection, String docId) => '$collection::$docId';

  int _cacheWindowMs(FirestoreQuerySpec spec) {
    if (spec.dedupeWindowMs > 0) {
      return spec.dedupeWindowMs;
    }
    switch (spec.cachePolicy) {
      case FirestoreCachePolicy.networkOnly:
      case FirestoreCachePolicy.serverOnly:
        return 0;
      case FirestoreCachePolicy.staleWhileRevalidate:
      case FirestoreCachePolicy.memoryFirst:
      case FirestoreCachePolicy.diskFirst:
        return _defaultCacheWindowMs;
    }
  }

  bool _canUseCache(FirestoreQuerySpec spec) {
    if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) return false;
    return spec.cachePolicy != FirestoreCachePolicy.networkOnly || spec.dedupeWindowMs > 0;
  }

  bool _isCacheFresh(_QueryCacheEntry entry, FirestoreQuerySpec spec) {
    final int ttlMs = _cacheWindowMs(spec);
    if (ttlMs <= 0) {
      return false;
    }
    return _now().difference(entry.cachedAt).inMilliseconds <= ttlMs;
  }

  bool _isDocCacheFresh(_DocCacheEntry entry, Duration window) => _now().difference(entry.cachedAt) <= window;

  bool _isStaleUsable(DateTime cachedAt, FirestoreQuerySpec spec) =>
      _now().difference(cachedAt).inMilliseconds <= _cacheWindowMs(spec) * _maxStaleTtlMultiplier;

  bool _isCountCacheFresh(_CountCacheEntry entry, FirestoreQuerySpec spec) {
    final int ttlMs = _cacheWindowMs(spec);
    if (ttlMs <= 0) {
      return false;
    }
    return _now().difference(entry.cachedAt).inMilliseconds <= ttlMs;
  }

  _QueryCacheEntry? _touchQueryCache(String key) {
    final _QueryCacheEntry? entry = _queryCache.remove(key);
    if (entry != null) {
      _queryCache[key] = entry;
    }
    return entry;
  }

  void _saveQueryCache(String key, _QueryCacheEntry entry) {
    _queryCache.remove(key);
    _queryCache[key] = entry;
    while (_queryCache.length > _maxQueryCacheEntries) {
      _queryCache.remove(_queryCache.keys.first);
    }
  }

  _DocCacheEntry? _touchDocCache(String key) {
    final _DocCacheEntry? entry = _docCache.remove(key);
    if (entry != null) {
      _docCache[key] = entry;
    }
    return entry;
  }

  void _saveDocCache(String key, _DocCacheEntry entry) {
    _docCache.remove(key);
    _docCache[key] = entry;
    while (_docCache.length > _maxDocCacheEntries) {
      _docCache.remove(_docCache.keys.first);
    }
  }

  _CountCacheEntry? _touchCountCache(String key) {
    final _CountCacheEntry? entry = _countCache.remove(key);
    if (entry != null) {
      _countCache[key] = entry;
    }
    return entry;
  }

  void _saveCountCache(String key, _CountCacheEntry entry) {
    _countCache.remove(key);
    _countCache[key] = entry;
    while (_countCache.length > _maxCountCacheEntries) {
      _countCache.remove(_countCache.keys.first);
    }
  }

  void _cacheCursorDoc(DocumentSnapshot<Map<String, dynamic>> doc, String collection) {
    if (!doc.exists) {
      return;
    }
    final String key = _cursorDocKey(collection, doc.id);
    _cursorDocCache.remove(key);
    _cursorDocCache[key] = doc;
    while (_cursorDocCache.length > _maxCursorDocCacheEntries) {
      _cursorDocCache.remove(_cursorDocCache.keys.first);
    }
  }

  List<T> _mapCachedDocs<T>(_QueryCacheEntry cached, T Function(Map<String, dynamic> data, String docId) map) {
    return cached.docs.map((doc) => map(Map<String, dynamic>.from(doc.data), doc.id)).toList(growable: false);
  }

  T? _mapCachedDoc<T>(_DocCacheEntry entry, T Function(Map<String, dynamic> data, String docId) map) {
    final Map<String, dynamic>? data = entry.data;
    if (data == null) {
      return null;
    }
    return map(Map<String, dynamic>.from(data), entry.id);
  }

  Future<Query<Map<String, dynamic>>> _applyCursorIfRequired(
    Query<Map<String, dynamic>> query,
    FirestoreQuerySpec spec,
  ) async {
    final String? startAfterDocId = spec.startAfterDocId;
    if (startAfterDocId == null || startAfterDocId.isEmpty) {
      return query;
    }
    final String key = _cursorDocKey(spec.collection, startAfterDocId);
    final DocumentSnapshot<Map<String, dynamic>>? cachedDoc = _cursorDocCache.remove(key);
    if (cachedDoc != null) {
      _cursorDocCache[key] = cachedDoc;
      return query.startAfterDocument(cachedDoc);
    }
    final DocumentSnapshot<Map<String, dynamic>> doc = await _firestore
        .collection(spec.collection)
        .doc(startAfterDocId)
        .get();
    if (doc.exists) {
      _cacheCursorDoc(doc, spec.collection);
      return query.startAfterDocument(doc);
    }
    return query;
  }

  Future<T> _tracked<T>({
    required String sourceTag,
    required FirestoreOperation operation,
    required String collection,
    String? filtersHash,
    String Function()? filtersHashBuilder,
    required Future<T> Function() body,
    List<String>? orderBy,
    List<String> Function()? orderByBuilder,
    int? limit,
    String? docId,
    int? Function(T result)? resultCount,
    String? Function(T result)? docIdOf,
  }) async {
    final bool ready = await _ensureReady();
    if (_telemetryIsNoop) {
      try {
        if (!ready) throw FirestoreNotReadyError();
        return await body();
      } catch (error) {
        throw _reportedError(error, operation: operation, collection: collection, sourceTag: sourceTag);
      }
    }
    final String resolvedHash = filtersHash ?? filtersHashBuilder!();
    final List<String>? resolvedOrderBy = orderBy ?? orderByBuilder?.call();
    final Stopwatch sw = Stopwatch()..start();
    try {
      if (!ready) throw FirestoreNotReadyError();
      final T result = await body();
      unawaited(
        _telemetry.emit(
          FirestoreTelemetryEvent(
            timestamp: _now(),
            sourceTag: sourceTag,
            operation: operation,
            collection: collection,
            filtersHash: resolvedHash,
            orderBy: resolvedOrderBy,
            limit: limit,
            durationMs: sw.elapsedMilliseconds,
            resultCount: resultCount?.call(result),
            docId: docIdOf?.call(result) ?? docId,
            success: true,
          ),
        ),
      );
      return result;
    } catch (error) {
      final FirestoreError mapped = _reportedError(
        error,
        operation: operation,
        collection: collection,
        sourceTag: sourceTag,
      );
      unawaited(
        _telemetry.emit(
          FirestoreTelemetryEvent(
            timestamp: _now(),
            sourceTag: sourceTag,
            operation: operation,
            collection: collection,
            filtersHash: resolvedHash,
            orderBy: resolvedOrderBy,
            limit: limit,
            durationMs: sw.elapsedMilliseconds,
            docId: docId,
            success: false,
            errorCode: mapped.code,
          ),
        ),
      );
      throw mapped;
    }
  }

  Future<_QueryCacheEntry> _executeNetworkQuery(FirestoreQuerySpec spec, {required bool Function() isValid}) {
    final bool serverOnly = spec.cachePolicy == FirestoreCachePolicy.serverOnly;
    int generation() =>
        serverOnly ? _untrackedReadGenerationFor(spec.collection) : _cacheGenerationFor(spec.collection);
    final int cacheGeneration = generation();
    return _tracked<_QueryCacheEntry>(
      sourceTag: spec.sourceTag,
      operation: FirestoreOperation.queryGet,
      collection: spec.collection,
      filtersHashBuilder: () => spec.filtersHash,
      orderByBuilder: () => _orderByList(spec),
      limit: spec.limit,
      resultCount: (cached) => cached.docs.length,
      body: () async {
        Query<Map<String, dynamic>> query = _applySpec(spec);
        query = await _applyCursorIfRequired(query, spec);
        final result = serverOnly ? await query.get(const GetOptions(source: Source.server)) : await query.get();
        final bool stillValid = isValid() && cacheGeneration == generation();
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in result.docs) {
          if (stillValid) _cacheCursorDoc(doc, spec.collection);
        }
        final _QueryCacheEntry cached = _QueryCacheEntry(
          spec,
          result.docs.map((doc) => _RawQueryDoc(doc.id, Map<String, dynamic>.from(doc.data()))).toList(growable: false),
          _now(),
        );
        if (!serverOnly && stillValid) {
          _saveQueryCache(_queryKey(spec), cached);
        }
        return cached;
      },
    );
  }

  void _refreshInBackground(FirestoreQuerySpec spec) {
    final String key = _queryKey(spec);
    if (_inflightQueries.containsKey(key)) {
      return;
    }
    late final _InflightQuery token;
    token = _InflightQuery(spec, _executeNetworkQuery(spec, isValid: () => !token.invalidated));
    _inflightQueries[key] = token;
    unawaited(
      token.future
          .whenComplete(() {
            if (identical(_inflightQueries[key], token)) {
              _inflightQueries.remove(key);
            }
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  /// Reads the SDK disk cache. Returns null when the cache has no usable answer (miss, error, or a cursor doc that is
  /// not cached), so the caller falls back to the network.
  Future<_QueryCacheEntry?> _readDiskCache(FirestoreQuerySpec spec, {bool allowPartial = false}) async {
    final int cacheGeneration = _untrackedReadGenerationFor(spec.collection);
    if (!await _ensureReady()) return null;
    final Stopwatch sw = Stopwatch()..start();
    try {
      Query<Map<String, dynamic>> query = _applySpec(spec);
      final String? startAfterDocId = spec.startAfterDocId;
      if (startAfterDocId != null && startAfterDocId.isNotEmpty) {
        DocumentSnapshot<Map<String, dynamic>>? cursor =
            _cursorDocCache[_cursorDocKey(spec.collection, startAfterDocId)];
        cursor ??= await _firestore
            .collection(spec.collection)
            .doc(startAfterDocId)
            .get(const GetOptions(source: Source.cache));
        if (!cursor.exists) {
          return null;
        }
        query = query.startAfterDocument(cursor);
      }
      final QuerySnapshot<Map<String, dynamic>> result = await query.get(const GetOptions(source: Source.cache));
      final int? limit = spec.limit;
      final bool acceptPartial = allowPartial || spec.allowPartialDiskPage;
      // A partial disk page may be a truncated cache, not the end of the data; let the server answer unless allowed.
      if (result.docs.isEmpty || (!acceptPartial && limit != null && result.docs.length < limit)) {
        return null;
      }
      if (cacheGeneration == _untrackedReadGenerationFor(spec.collection)) {
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in result.docs) {
          _cacheCursorDoc(doc, spec.collection);
        }
      }
      if (!_telemetryIsNoop) {
        unawaited(
          _telemetry.emit(
            FirestoreTelemetryEvent(
              timestamp: _now(),
              sourceTag: spec.sourceTag,
              operation: FirestoreOperation.queryGet,
              collection: spec.collection,
              filtersHash: spec.filtersHash,
              orderBy: _orderByList(spec),
              limit: spec.limit,
              durationMs: sw.elapsedMilliseconds,
              resultCount: result.docs.length,
              success: true,
            ),
          ),
        );
      }
      return _QueryCacheEntry(
        spec,
        result.docs.map((doc) => _RawQueryDoc(doc.id, Map<String, dynamic>.from(doc.data()))).toList(growable: false),
        _now(),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      final _QueryCacheEntry resolved = await _executeNetworkQuery(spec, isValid: () => true);
      return _mapCachedDocs(resolved, map);
    }
    final String key = _queryKey(spec);
    final _QueryCacheEntry? cached = _queryCache[key];
    if (_canUseCache(spec) && cached != null) {
      if (_isCacheFresh(cached, spec)) {
        _touchQueryCache(key);
        return _mapCachedDocs(cached, map);
      }
      if ((spec.cachePolicy == FirestoreCachePolicy.staleWhileRevalidate ||
              spec.cachePolicy == FirestoreCachePolicy.diskFirst) &&
          _isStaleUsable(cached.cachedAt, spec)) {
        _touchQueryCache(key);
        _refreshInBackground(spec);
        return _mapCachedDocs(cached, map);
      }
    }
    if (spec.cachePolicy == FirestoreCachePolicy.diskFirst) {
      final int diskGeneration = _untrackedReadGenerationFor(spec.collection);
      final _QueryCacheEntry? fromDisk = await _readDiskCache(spec);
      final _QueryCacheEntry? refreshed = _queryCache[key];
      if (refreshed != null && _isCacheFresh(refreshed, spec)) {
        _touchQueryCache(key);
        return _mapCachedDocs(refreshed, map);
      }
      if (fromDisk != null) {
        if (diskGeneration == _untrackedReadGenerationFor(spec.collection)) {
          final int? limit = spec.limit;
          if (limit == null || fromDisk.docs.length >= limit) {
            _saveQueryCache(key, fromDisk);
          }
          _refreshInBackground(spec);
        }
        return _mapCachedDocs(fromDisk, map);
      }
    }
    // A plain networkOnly read must not join an in-flight memoryFirst/SWR read that may predate its call.
    final _InflightQuery? inflight = _canUseCache(spec) ? _inflightQueries[key] : null;
    late final _InflightQuery token;
    if (inflight == null) {
      // A displaced read leaves the map, so a write can no longer reach it. It must not fill the cache.
      _inflightQueries[key]?.invalidated = true;
      token = _InflightQuery(spec, _executeNetworkQuery(spec, isValid: () => !token.invalidated));
      _inflightQueries[key] = token;
    } else {
      token = inflight;
    }
    final _QueryCacheEntry resolved;
    try {
      resolved = await token.future;
    } on FirestoreError catch (error) {
      if (_isTransientFirestoreError(error) &&
          (spec.cachePolicy == FirestoreCachePolicy.diskFirst ||
              spec.cachePolicy == FirestoreCachePolicy.staleWhileRevalidate)) {
        final _QueryCacheEntry? fallback = await _readDiskCache(spec, allowPartial: true);
        if (fallback != null) {
          return _mapCachedDocs(fallback, map);
        }
      }
      rethrow;
    } finally {
      if (inflight == null && identical(_inflightQueries[key], token)) {
        _inflightQueries.remove(key);
      }
    }
    return _mapCachedDocs(resolved, map);
  }

  Future<_CountCacheEntry> _executeCountQuery(FirestoreQuerySpec spec, {required bool Function() isValid}) {
    final int cacheGeneration = _cacheGenerationFor(spec.collection);
    return _tracked<_CountCacheEntry>(
      sourceTag: spec.sourceTag,
      operation: FirestoreOperation.queryGet,
      collection: spec.collection,
      filtersHashBuilder: () => spec.filtersHash,
      orderByBuilder: () => _orderByList(spec),
      limit: spec.limit,
      resultCount: (entry) => entry.count,
      body: () async {
        Query<Map<String, dynamic>> query = _applySpec(spec);
        query = await _applyCursorIfRequired(query, spec);
        final AggregateQuerySnapshot snapshot = await query.count().get();
        final _CountCacheEntry entry = _CountCacheEntry(spec, snapshot.count ?? 0, _now());
        final bool stillValid = isValid() && cacheGeneration == _cacheGenerationFor(spec.collection);
        if (spec.cachePolicy != FirestoreCachePolicy.serverOnly && stillValid) {
          _saveCountCache(_queryKey(spec), entry);
        }
        return entry;
      },
    );
  }

  void _refreshCountInBackground(FirestoreQuerySpec spec) {
    final String key = _queryKey(spec);
    if (_inflightCounts.containsKey(key)) {
      return;
    }
    late final _InflightCount token;
    token = _InflightCount(spec, _executeCountQuery(spec, isValid: () => !token.invalidated));
    _inflightCounts[key] = token;
    unawaited(
      token.future
          .whenComplete(() {
            if (identical(_inflightCounts[key], token)) {
              _inflightCounts.remove(key);
            }
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  @override
  Future<int> count(FirestoreQuerySpec spec) async {
    if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      final _CountCacheEntry resolved = await _executeCountQuery(spec, isValid: () => false);
      return resolved.count;
    }
    final String key = _queryKey(spec);
    final _CountCacheEntry? cached = _countCache[key];
    if (_canUseCache(spec) && cached != null) {
      if (_isCountCacheFresh(cached, spec)) {
        _touchCountCache(key);
        return cached.count;
      }
      if ((spec.cachePolicy == FirestoreCachePolicy.staleWhileRevalidate ||
              spec.cachePolicy == FirestoreCachePolicy.diskFirst) &&
          _isStaleUsable(cached.cachedAt, spec)) {
        _touchCountCache(key);
        _refreshCountInBackground(spec);
        return cached.count;
      }
    }
    final _InflightCount? inflight = _canUseCache(spec) ? _inflightCounts[key] : null;
    if (inflight != null) {
      return (await inflight.future).count;
    }
    _inflightCounts[key]?.invalidated = true;
    late final _InflightCount token;
    token = _InflightCount(spec, _executeCountQuery(spec, isValid: () => !token.invalidated));
    _inflightCounts[key] = token;
    try {
      return (await token.future).count;
    } finally {
      if (identical(_inflightCounts[key], token)) {
        _inflightCounts.remove(key);
      }
    }
  }

  Future<_DocCacheEntry> _executeDocGet(
    String collection,
    String id, {
    required String sourceTag,
    required bool preferCacheFirst,
    required bool forceServer,
    required bool Function() isValid,
  }) async {
    int generation() => forceServer ? _untrackedReadGenerationFor(collection) : _cacheGenerationFor(collection);
    final int cacheGeneration = generation();
    final String key = _docCacheKey(collection, id);
    if (preferCacheFirst && !forceServer && await _ensureReady()) {
      try {
        final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
        final Stopwatch swCache = Stopwatch()..start();
        final DocumentSnapshot<Map<String, dynamic>> cached = await ref.get(const GetOptions(source: Source.cache));
        if (cached.exists && cached.data() != null) {
          if (!_telemetryIsNoop) {
            unawaited(
              _telemetry.emit(
                FirestoreTelemetryEvent(
                  timestamp: _now(),
                  sourceTag: sourceTag,
                  operation: FirestoreOperation.docGet,
                  collection: collection,
                  filtersHash: '$collection:$id',
                  durationMs: swCache.elapsedMilliseconds,
                  resultCount: 1,
                  docId: id,
                  success: true,
                ),
              ),
            );
          }
          // Disk hits are not stored in memory: they may be arbitrarily old and must not look freshly fetched.
          return _DocCacheEntry(
            collection: collection,
            id: cached.id,
            data: Map<String, dynamic>.from(cached.data()!),
            cachedAt: _now(),
          );
        }
      } catch (_) {
        // Cache miss or persistence unavailable — fall through to default get.
      }
    }

    final DocumentSnapshot<Map<String, dynamic>> doc = await _tracked<DocumentSnapshot<Map<String, dynamic>>>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.docGet,
      collection: collection,
      filtersHash: '$collection:$id',
      docId: id,
      resultCount: (doc) => doc.exists ? 1 : 0,
      body: () => forceServer
          ? _firestore.collection(collection).doc(id).get(const GetOptions(source: Source.server))
          : _firestore.collection(collection).doc(id).get(),
    );
    final Map<String, dynamic>? rawData = doc.exists ? doc.data() : null;
    final _DocCacheEntry entry = _DocCacheEntry(
      collection: collection,
      id: doc.exists ? doc.id : id,
      data: rawData == null ? null : Map<String, dynamic>.from(rawData),
      cachedAt: _now(),
    );
    if (isValid() && cacheGeneration == generation()) {
      _saveDocCache(key, entry);
    }
    return entry;
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    bool forceServer = false,
    Duration? cacheWindow,
  }) async {
    final String key = _docCacheKey(collection, id);
    if (forceServer) {
      final _DocCacheEntry resolved = await _executeDocGet(
        collection,
        id,
        sourceTag: sourceTag,
        preferCacheFirst: false,
        forceServer: true,
        isValid: () => true,
      );
      return _mapCachedDoc(resolved, map);
    }

    // Memory reuse after completion is opt-in: server-owned docs (balances, unlocks) must not be served stale.
    if (cacheWindow != null) {
      final _DocCacheEntry? cached = _docCache[key];
      if (cached != null && _isDocCacheFresh(cached, cacheWindow)) {
        _touchDocCache(key);
        return _mapCachedDoc(cached, map);
      }
    }

    final String inflightKey = _inflightDocKey(key, preferCacheFirst: preferCacheFirst);
    final _InflightDoc? inflight = _inflightDocs[inflightKey];
    if (inflight != null) {
      final _DocCacheEntry shared = await inflight.future;
      return _mapCachedDoc(shared, map);
    }

    late final _InflightDoc token;
    token = _InflightDoc(
      collection,
      id,
      _executeDocGet(
        collection,
        id,
        sourceTag: sourceTag,
        preferCacheFirst: preferCacheFirst,
        forceServer: false,
        isValid: () => !token.invalidated,
      ),
    );
    _inflightDocs[inflightKey] = token;
    try {
      final _DocCacheEntry resolved = await token.future;
      return _mapCachedDoc(resolved, map);
    } finally {
      if (identical(_inflightDocs[inflightKey], token)) {
        _inflightDocs.remove(inflightKey);
      }
    }
  }

  @override
  Future<List<T>> queryUnaryServer<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    final FirestoreQuerySpec serverSpec = FirestoreQuerySpec(
      collection: spec.collection,
      sourceTag: spec.sourceTag,
      filters: spec.filters,
      orderBy: spec.orderBy,
      limit: spec.limit,
      startAfterDocId: spec.startAfterDocId,
      startAfterFieldValues: spec.startAfterFieldValues,
      cachePolicy: FirestoreCachePolicy.serverOnly,
    );
    return query<T>(serverSpec, map);
  }

  @override
  Future<T?> getByIdUnaryServer<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
  }) => getById<T>(collection, id, map, sourceTag: sourceTag, forceServer: true);

  @override
  Future<String> addDoc(String collection, Map<String, dynamic> data, {required String sourceTag}) {
    return _tracked<String>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.add,
      collection: collection,
      filtersHash: collection,
      docIdOf: (id) => id,
      body: () async {
        _invalidateAfterWrite(collection: collection);
        final String id = (await _firestore.collection(collection).add(data)).id;
        _invalidateAfterWrite(collection: collection, docId: id);
        return id;
      },
    );
  }

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) {
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.set,
      collection: collection,
      filtersHash: '$collection:$id',
      docId: id,
      body: () async {
        // Also invalidate before awaiting: offline writes may not resolve until reconnect.
        _invalidateAfterWrite(collection: collection, docId: id);
        await _firestore.collection(collection).doc(id).set(data, SetOptions(merge: merge));
        _invalidateAfterWrite(collection: collection, docId: id);
      },
    );
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) {
    final Set<String> updatedFields = data.keys.toSet();
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.update,
      collection: collection,
      filtersHash: '$collection:$id',
      docId: id,
      body: () async {
        // Also invalidate before awaiting: offline writes may not resolve until reconnect.
        _invalidateAfterWrite(collection: collection, docId: id, updatedFields: updatedFields, isUpdateOnly: true);
        await _firestore.collection(collection).doc(id).update(data);
        _invalidateAfterWrite(collection: collection, docId: id, updatedFields: updatedFields, isUpdateOnly: true);
      },
    );
  }

  @override
  Future<void> deleteDoc(String collection, String id, {required String sourceTag}) {
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.delete,
      collection: collection,
      filtersHash: '$collection:$id',
      docId: id,
      body: () async {
        // Also invalidate before awaiting: offline writes may not resolve until reconnect.
        _invalidateAfterWrite(collection: collection, docId: id);
        await _firestore.collection(collection).doc(id).delete();
        _invalidateAfterWrite(collection: collection, docId: id);
      },
    );
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) {
    return _tracked<T>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.transaction,
      collection: collection,
      filtersHash: docId == null ? collection : '$collection:$docId',
      docId: docId,
      body: () async {
        _invalidateAfterWrite(collection: collection, docId: docId);
        int attempt = 0;
        while (true) {
          _FirestoreTransactionBridge? lastBridge;
          try {
            final T result = await _firestore.runTransaction<T>((Transaction transaction) {
              final _FirestoreTransactionBridge bridge = _FirestoreTransactionBridge(_firestore, transaction);
              lastBridge = bridge;
              return action(bridge);
            });
            if (lastBridge != null) {
              for (final ({String collection, String id}) write in lastBridge!.writtenDocs) {
                _invalidateAfterWrite(collection: write.collection, docId: write.id);
              }
            }
            if (collection.isNotEmpty) {
              _invalidateAfterWrite(collection: collection, docId: docId);
            }
            return result;
          } catch (error) {
            final FirestoreError mapped = mapFirestoreError(error);
            if (!_isTransientFirestoreError(mapped) || attempt >= _transactionMaxRetries) {
              rethrow;
            }
            attempt++;
            final int delayMs = (500 * math.pow(2, attempt - 1)).round();
            logger.w(
              '[Firestore] transient error (${mapped.code}) on transaction, retrying ($attempt/$_transactionMaxRetries) after ${delayMs}ms, sourceTag: $sourceTag',
            );
            await Future<void>.delayed(Duration(milliseconds: delayMs));
          }
        }
      },
    );
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) {
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.update,
      collection: '',
      filtersHash: 'batch',
      body: () async {
        final WriteBatch batch = _firestore.batch();
        final _FirestoreBatchBridge bridge = _FirestoreBatchBridge(batch, _firestore);
        await action(bridge);
        for (final ({String collection, String? id}) write in bridge.writtenDocs) {
          _invalidateAfterWrite(collection: write.collection, docId: write.id);
        }
        await batch.commit();
        for (final ({String collection, String? id}) write in bridge.writtenDocs) {
          _invalidateAfterWrite(collection: write.collection, docId: write.id);
        }
      },
    );
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    return _watchQuery<T>(spec, map, includeMetadataChanges: false).map((snapshot) => snapshot.items);
  }

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) => _watchQuery<T>(spec, map, includeMetadataChanges: true);

  Stream<({List<T> items, bool isFromCache})> _watchQuery<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map, {
    required bool includeMetadataChanges,
  }) {
    return Stream<({List<T> items, bool isFromCache})>.multi((controller) async {
      StreamSubscription<({List<T> items, bool isFromCache})>? subscription;
      var cancelled = false;
      controller.onCancel = () {
        cancelled = true;
        return subscription?.cancel();
      };
      var start = DateTime.now();
      try {
        await _ensureStreamReady();
        if (cancelled) return;
        start = DateTime.now();
        final Query<Map<String, dynamic>> query = _applySpec(spec);
        final Stream<({List<T> items, bool isFromCache})> snapshots = query
            .snapshots(includeMetadataChanges: includeMetadataChanges)
            .map(
              (snapshot) => (
                items: snapshot.docs.map((doc) => map(doc.data(), doc.id)).toList(growable: false),
                isFromCache: snapshot.metadata.isFromCache,
              ),
            )
            .transform(
              StreamTransformer<({List<T> items, bool isFromCache}), ({List<T> items, bool isFromCache})>.fromHandlers(
                handleError:
                    (Object error, StackTrace stackTrace, EventSink<({List<T> items, bool isFromCache})> sink) {
                      final FirestoreError mapped = _reportedError(
                        error,
                        operation: FirestoreOperation.streamSubscribe,
                        collection: spec.collection,
                        sourceTag: spec.sourceTag,
                      );
                      if (!_telemetryIsNoop) {
                        unawaited(
                          _telemetry.emit(
                            FirestoreTelemetryEvent(
                              timestamp: DateTime.now(),
                              sourceTag: spec.sourceTag,
                              operation: FirestoreOperation.streamSubscribe,
                              collection: spec.collection,
                              filtersHash: spec.filtersHash,
                              orderBy: _orderByList(spec),
                              limit: spec.limit,
                              durationMs: DateTime.now().difference(start).inMilliseconds,
                              success: false,
                              errorCode: mapped.code,
                            ),
                          ),
                        );
                      }
                      sink.addError(mapped, stackTrace);
                    },
              ),
            );
        if (!_telemetryIsNoop) {
          unawaited(
            _telemetry.emit(
              FirestoreTelemetryEvent(
                timestamp: start,
                sourceTag: spec.sourceTag,
                operation: FirestoreOperation.streamSubscribe,
                collection: spec.collection,
                filtersHash: spec.filtersHash,
                orderBy: _orderByList(spec),
                limit: spec.limit,
                durationMs: 0,
                success: true,
              ),
            ),
          );
        }
        subscription = snapshots.listen(controller.add, onError: controller.addError, onDone: controller.close);
        controller.onPause = subscription.pause;
        controller.onResume = subscription.resume;
      } catch (error, stackTrace) {
        if (cancelled) return;
        final FirestoreError mapped = _reportedError(
          error,
          operation: FirestoreOperation.streamSubscribe,
          collection: spec.collection,
          sourceTag: spec.sourceTag,
        );
        if (!_telemetryIsNoop) {
          unawaited(
            _telemetry.emit(
              FirestoreTelemetryEvent(
                timestamp: DateTime.now(),
                sourceTag: spec.sourceTag,
                operation: FirestoreOperation.streamSubscribe,
                collection: spec.collection,
                filtersHash: spec.filtersHash,
                orderBy: _orderByList(spec),
                limit: spec.limit,
                durationMs: DateTime.now().difference(start).inMilliseconds,
                success: false,
                errorCode: mapped.code,
              ),
            ),
          );
        }
        controller.addError(mapped, stackTrace);
        controller.close();
      }
    });
  }
}

FirestoreError _reportedError(
  Object error, {
  required FirestoreOperation operation,
  required String collection,
  required String sourceTag,
}) {
  final FirestoreError mapped = mapFirestoreError(
    error,
  ).withCall(operation: operation.name, collection: _redactFirestoreCollectionPath(collection), sourceTag: sourceTag);
  if (mapped.code == 'permission-denied') {
    logger.w(
      '[Firestore] permission-denied on ${mapped.operation}, collection: ${mapped.collection}, sourceTag: ${mapped.sourceTag}',
      error: mapped,
    );
  }
  return mapped;
}

/// Keeps collection names and drops document ids, which can be user ids.
String _redactFirestoreCollectionPath(String collection) {
  final List<String> parts = collection.split('/');
  return <String>[
    for (var index = 0; index < parts.length; index++)
      if (parts[index].isEmpty || index.isEven) parts[index] else '{id}',
  ].join('/');
}
