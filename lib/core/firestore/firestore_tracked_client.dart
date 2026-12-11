import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _transientFirestoreCodes = {'unavailable', 'deadline-exceeded', 'internal', 'resource-exhausted'};

/// Document-id filters and orders use [FieldPath.documentId]. The string `__name__` is not that field.
Object firestoreQueryField(String field) => field == firestoreDocumentIdField ? FieldPath.documentId : field;

bool _isTransientFirestoreError(FirestoreError e) => e.code != null && _transientFirestoreCodes.contains(e.code);

class _RawQueryDoc {
  const _RawQueryDoc(this.id, this.data);

  final String id;
  final Map<String, dynamic> data;
}

class _QueryCacheEntry {
  const _QueryCacheEntry(this.docs, this.cachedAt);

  final List<_RawQueryDoc> docs;
  final DateTime cachedAt;
}

class _DocCacheEntry {
  const _DocCacheEntry(this.data, this.cachedAt);

  final Map<String, dynamic>? data;
  final DateTime cachedAt;
}

class _FirestoreTransactionBridge implements FirestoreTransaction {
  _FirestoreTransactionBridge(this._firestore, this._transaction);

  final FirebaseFirestore _firestore;
  final Transaction _transaction;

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
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    _transaction.update(ref, data);
  }

  @override
  void deleteDoc(String collection, String id) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
    _transaction.delete(ref);
  }
}

class _FirestoreBatchBridge implements FirestoreBatch {
  _FirestoreBatchBridge(this._batch, this._firestore);

  final WriteBatch _batch;
  final FirebaseFirestore _firestore;

  @override
  void addDoc(String collection, Map<String, dynamic> data) {
    _batch.set(_firestore.collection(collection).doc(), data, SetOptions(merge: false));
  }

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) {
    _batch.set(_firestore.collection(collection).doc(id), data, SetOptions(merge: false));
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    _batch.update(_firestore.collection(collection).doc(id), data);
  }

  @override
  void deleteDoc(String collection, String id) {
    _batch.delete(_firestore.collection(collection).doc(id));
  }
}

class FirestoreTrackedClient implements FirestoreClient, FirestoreQueryCacheInvalidator {
  FirestoreTrackedClient(FirebaseFirestore firestore, this._telemetry)
    : _telemetryIsNoop = _telemetry.isNoop,
      _firestoreFactory = (() => firestore),
      _waitUntilReady = null,
      _waitUntilStreamReady = null,
      _ready = true;

  /// One-shot operations use the bounded startup wait and fail as `unavailable` if Firebase is still not ready. Streams
  /// wait for eventual initialization so a slow startup does not permanently close their subscriptions.
  FirestoreTrackedClient.deferred(this._firestoreFactory, this._telemetry, {Future<bool> Function()? waitUntilReady})
    : _telemetryIsNoop = _telemetry.isNoop,
      _waitUntilReady = waitUntilReady ?? _waitForFirebaseInit,
      _waitUntilStreamReady = waitUntilReady ?? _waitForFirebaseStreamInit,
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

  final Future<bool> Function()? _waitUntilReady;
  final Future<bool> Function()? _waitUntilStreamReady;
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
  final bool _telemetryIsNoop;
  final Map<String, Future<_QueryCacheEntry>> _inflightQueries = <String, Future<_QueryCacheEntry>>{};
  final Map<String, _QueryCacheEntry> _queryCache = <String, _QueryCacheEntry>{};
  int _queryCacheGeneration = 0;

  final Map<String, Future<_DocCacheEntry>> _inflightDocGets = <String, Future<_DocCacheEntry>>{};
  final Map<String, _DocCacheEntry> _docCache = <String, _DocCacheEntry>{};
  int _docCacheGeneration = 0;

  @override
  void clearQueryCache() {
    _queryCacheGeneration++;
    _queryCache.clear();
    _cursorDocCache.clear();
    _inflightQueries.clear();
    _clearDocCache();
  }

  void _clearDocCache() {
    _docCacheGeneration++;
    _docCache.clear();
    _inflightDocGets.clear();
  }

  void _invalidateDoc(String collection, String docId) {
    _docCacheGeneration++;
    final String key = _docKey(collection, docId);
    _docCache.remove(key);
    _inflightDocGets.remove(key);
    _cursorDocCache.remove(_cursorDocKey(collection, docId));
  }

  final Map<String, DocumentSnapshot<Map<String, dynamic>>> _cursorDocCache =
      <String, DocumentSnapshot<Map<String, dynamic>>>{};

  static const int _defaultCacheWindowMs = 30000;
  static const int _defaultDocCacheWindowMs = 30000;
  static const int _maxQueryCacheEntries = 200;
  static const int _maxDocCacheEntries = 300;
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

  String _docKey(String collection, String docId) => '$collection/$docId';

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
    return DateTime.now().difference(entry.cachedAt).inMilliseconds <= ttlMs;
  }

  void _saveQueryCache(String key, _QueryCacheEntry entry) {
    _queryCache.remove(key);
    _queryCache[key] = entry;
    while (_queryCache.length > _maxQueryCacheEntries) {
      _queryCache.remove(_queryCache.keys.first);
    }
  }

  _DocCacheEntry? _getCachedDoc(String key, int ttlMs) {
    final _DocCacheEntry? entry = _docCache[key];
    if (entry == null) {
      return null;
    }
    if (DateTime.now().difference(entry.cachedAt).inMilliseconds > ttlMs) {
      return null;
    }
    _docCache.remove(key);
    _docCache[key] = entry;
    return entry;
  }

  void _saveDocCache(String key, _DocCacheEntry entry) {
    _docCache.remove(key);
    _docCache[key] = entry;
    while (_docCache.length > _maxDocCacheEntries) {
      _docCache.remove(_docCache.keys.first);
    }
  }

  T? _mapDocEntry<T>(_DocCacheEntry entry, String id, T Function(Map<String, dynamic> data, String docId) map) {
    final Map<String, dynamic>? data = entry.data;
    if (data == null) {
      return null;
    }
    return map(Map<String, dynamic>.from(data), id);
  }

  DocumentSnapshot<Map<String, dynamic>>? _getCachedCursorDoc(String key) {
    final DocumentSnapshot<Map<String, dynamic>>? doc = _cursorDocCache.remove(key);
    if (doc != null) {
      _cursorDocCache[key] = doc;
    }
    return doc;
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

  Future<Query<Map<String, dynamic>>> _applyCursorIfRequired(
    Query<Map<String, dynamic>> query,
    FirestoreQuerySpec spec,
  ) async {
    final String? startAfterDocId = spec.startAfterDocId;
    if (startAfterDocId == null || startAfterDocId.isEmpty) {
      return query;
    }
    final String key = _cursorDocKey(spec.collection, startAfterDocId);
    final DocumentSnapshot<Map<String, dynamic>>? cachedDoc = _getCachedCursorDoc(key);
    if (cachedDoc != null) {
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
    required String Function() filtersHash,
    required Future<T> Function() body,
    List<String>? Function()? orderBy,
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
    final Stopwatch sw = Stopwatch()..start();
    try {
      if (!ready) throw FirestoreNotReadyError();
      final T result = await body();
      unawaited(
        _telemetry.emit(
          FirestoreTelemetryEvent(
            timestamp: DateTime.now(),
            sourceTag: sourceTag,
            operation: operation,
            collection: collection,
            filtersHash: filtersHash(),
            orderBy: orderBy?.call(),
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
            timestamp: DateTime.now(),
            sourceTag: sourceTag,
            operation: operation,
            collection: collection,
            filtersHash: filtersHash(),
            orderBy: orderBy?.call(),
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

  Future<_QueryCacheEntry> _executeNetworkQuery(FirestoreQuerySpec spec, {required String cacheKey}) {
    final int cacheGeneration = _queryCacheGeneration;
    return _tracked<_QueryCacheEntry>(
      sourceTag: spec.sourceTag,
      operation: FirestoreOperation.queryGet,
      collection: spec.collection,
      filtersHash: () => spec.filtersHash,
      orderBy: () => _orderByList(spec),
      limit: spec.limit,
      resultCount: (cached) => cached.docs.length,
      body: () async {
        Query<Map<String, dynamic>> query = _applySpec(spec);
        query = await _applyCursorIfRequired(query, spec);
        final QuerySnapshot<Map<String, dynamic>> result = spec.cachePolicy == FirestoreCachePolicy.serverOnly
            ? await query.get(const GetOptions(source: Source.server))
            : await query.get();
        for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in result.docs) {
          if (cacheGeneration == _queryCacheGeneration) _cacheCursorDoc(doc, spec.collection);
        }
        final _QueryCacheEntry cached = _QueryCacheEntry(
          result.docs.map((doc) => _RawQueryDoc(doc.id, Map<String, dynamic>.from(doc.data()))).toList(growable: false),
          DateTime.now(),
        );
        if (_canUseCache(spec) && cacheGeneration == _queryCacheGeneration) {
          _saveQueryCache(cacheKey, cached);
        }
        return cached;
      },
    );
  }

  void _refreshInBackground(FirestoreQuerySpec spec, {required String cacheKey}) {
    if (_inflightQueries.containsKey(cacheKey)) {
      return;
    }
    final Future<_QueryCacheEntry> refresh = _executeNetworkQuery(spec, cacheKey: cacheKey);
    _inflightQueries[cacheKey] = refresh;
    unawaited(
      refresh
          .whenComplete(() {
            if (identical(_inflightQueries[cacheKey], refresh)) {
              _inflightQueries.remove(cacheKey);
            }
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  /// Reads the SDK disk cache. Returns null when the cache has no usable answer (miss, error, or a cursor doc that is
  /// not cached), so the caller falls back to the network.
  Future<_QueryCacheEntry?> _readDiskCache(FirestoreQuerySpec spec) async {
    if (!await _ensureReady()) return null;
    final Stopwatch? sw = _telemetryIsNoop ? null : (Stopwatch()..start());
    try {
      Query<Map<String, dynamic>> query = _applySpec(spec);
      final String? startAfterDocId = spec.startAfterDocId;
      if (startAfterDocId != null && startAfterDocId.isNotEmpty) {
        DocumentSnapshot<Map<String, dynamic>>? cursor = _getCachedCursorDoc(
          _cursorDocKey(spec.collection, startAfterDocId),
        );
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
      if (result.docs.isEmpty || (limit != null && result.docs.length < limit)) {
        return null;
      }
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in result.docs) {
        _cacheCursorDoc(doc, spec.collection);
      }
      if (!_telemetryIsNoop) {
        unawaited(
          _telemetry.emit(
            FirestoreTelemetryEvent(
              timestamp: DateTime.now(),
              sourceTag: spec.sourceTag,
              operation: FirestoreOperation.queryGet,
              collection: spec.collection,
              filtersHash: spec.filtersHash,
              orderBy: _orderByList(spec),
              limit: spec.limit,
              durationMs: sw!.elapsedMilliseconds,
              resultCount: result.docs.length,
              success: true,
            ),
          ),
        );
      }
      return _QueryCacheEntry(
        result.docs.map((doc) => _RawQueryDoc(doc.id, Map<String, dynamic>.from(doc.data()))).toList(growable: false),
        DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final String key = _queryKey(spec);
    if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      final _QueryCacheEntry resolved = await _executeNetworkQuery(spec, cacheKey: key);
      return _mapCachedDocs(resolved, map);
    }
    final _QueryCacheEntry? cached = _queryCache[key];
    if (_canUseCache(spec) && cached != null && _isCacheFresh(cached, spec)) {
      _queryCache.remove(key);
      _queryCache[key] = cached;
      if (spec.cachePolicy == FirestoreCachePolicy.staleWhileRevalidate) {
        _refreshInBackground(spec, cacheKey: key);
      }
      return _mapCachedDocs(cached, map);
    }
    final Future<_QueryCacheEntry>? inflightBeforeDisk = _inflightQueries[key];
    if (inflightBeforeDisk != null) {
      final int cacheGeneration = _queryCacheGeneration;
      final _QueryCacheEntry shared = await inflightBeforeDisk;
      if (_canUseCache(spec) && cacheGeneration == _queryCacheGeneration && !_queryCache.containsKey(key)) {
        _saveQueryCache(key, shared);
      }
      return _mapCachedDocs(shared, map);
    }
    if (spec.cachePolicy == FirestoreCachePolicy.diskFirst) {
      final _QueryCacheEntry? fromDisk = await _readDiskCache(spec);
      final _QueryCacheEntry? refreshed = _queryCache[key];
      if (refreshed != null && _isCacheFresh(refreshed, spec)) {
        _queryCache.remove(key);
        _queryCache[key] = refreshed;
        return _mapCachedDocs(refreshed, map);
      }
      if (fromDisk != null) {
        _saveQueryCache(key, fromDisk);
        _refreshInBackground(spec, cacheKey: key);
        return _mapCachedDocs(fromDisk, map);
      }
    }
    final Future<_QueryCacheEntry>? inflight = _inflightQueries[key];
    if (inflight != null) {
      final int cacheGeneration = _queryCacheGeneration;
      final _QueryCacheEntry shared = await inflight;
      if (_canUseCache(spec) && cacheGeneration == _queryCacheGeneration && !_queryCache.containsKey(key)) {
        _saveQueryCache(key, shared);
      }
      return _mapCachedDocs(shared, map);
    }
    final Future<_QueryCacheEntry> request = _executeNetworkQuery(spec, cacheKey: key);
    _inflightQueries[key] = request;
    try {
      final _QueryCacheEntry resolved = await request;
      return _mapCachedDocs(resolved, map);
    } finally {
      if (identical(_inflightQueries[key], request)) {
        _inflightQueries.remove(key);
      }
    }
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    int dedupeWindowMs = 0,
  }) async {
    final String key = _docKey(collection, id);
    final int ttlMs = dedupeWindowMs > 0 ? dedupeWindowMs : (preferCacheFirst ? _defaultDocCacheWindowMs : 0);
    if (ttlMs > 0) {
      final _DocCacheEntry? cached = _getCachedDoc(key, ttlMs);
      if (cached != null) {
        return _mapDocEntry(cached, id, map);
      }
    }

    if (preferCacheFirst && await _ensureReady()) {
      final int docGeneration = _docCacheGeneration;
      try {
        final DocumentReference<Map<String, dynamic>> ref = _firestore.collection(collection).doc(id);
        final Stopwatch? swCache = _telemetryIsNoop ? null : (Stopwatch()..start());
        final DocumentSnapshot<Map<String, dynamic>> cached = await ref.get(const GetOptions(source: Source.cache));
        if (cached.exists && cached.data() != null) {
          final Map<String, dynamic> rawData = Map<String, dynamic>.from(cached.data()!);
          final _DocCacheEntry entry = _DocCacheEntry(rawData, DateTime.now());
          if (docGeneration == _docCacheGeneration) {
            _saveDocCache(key, entry);
          }
          if (!_telemetryIsNoop) {
            unawaited(
              _telemetry.emit(
                FirestoreTelemetryEvent(
                  timestamp: DateTime.now(),
                  sourceTag: sourceTag,
                  operation: FirestoreOperation.docGet,
                  collection: collection,
                  filtersHash: '$collection:$id',
                  durationMs: swCache!.elapsedMilliseconds,
                  resultCount: 1,
                  docId: id,
                  success: true,
                ),
              ),
            );
          }
          return _mapDocEntry(entry, id, map);
        }
      } catch (_) {
        // Cache miss or persistence unavailable — fall through to default get.
      }
    }

    final Future<_DocCacheEntry>? inflight = _inflightDocGets[key];
    if (inflight != null) {
      final _DocCacheEntry shared = await inflight;
      return _mapDocEntry(shared, id, map);
    }

    final int docGeneration = _docCacheGeneration;
    final Future<_DocCacheEntry> request = _tracked<_DocCacheEntry>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.docGet,
      collection: collection,
      filtersHash: () => '$collection:$id',
      docId: id,
      resultCount: (entry) => entry.data != null ? 1 : 0,
      body: () async {
        final DocumentSnapshot<Map<String, dynamic>> doc = await _firestore.collection(collection).doc(id).get();
        final Map<String, dynamic>? rawData = (!doc.exists || doc.data() == null)
            ? null
            : Map<String, dynamic>.from(doc.data()!);
        final _DocCacheEntry entry = _DocCacheEntry(rawData, DateTime.now());
        if (docGeneration == _docCacheGeneration) {
          _saveDocCache(key, entry);
        }
        return entry;
      },
    );
    _inflightDocGets[key] = request;
    try {
      final _DocCacheEntry resolved = await request;
      return _mapDocEntry(resolved, id, map);
    } finally {
      if (identical(_inflightDocGets[key], request)) {
        _inflightDocGets.remove(key);
      }
    }
  }

  @override
  Future<String> addDoc(String collection, Map<String, dynamic> data, {required String sourceTag}) {
    return _tracked<String>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.add,
      collection: collection,
      filtersHash: () => collection,
      docIdOf: (id) => id,
      body: () async => (await _firestore.collection(collection).add(data)).id,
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
    _invalidateDoc(collection, id);
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.set,
      collection: collection,
      filtersHash: () => '$collection:$id',
      docId: id,
      body: () async {
        try {
          await _firestore.collection(collection).doc(id).set(data, SetOptions(merge: merge));
        } finally {
          _invalidateDoc(collection, id);
        }
      },
    );
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) {
    _invalidateDoc(collection, id);
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.update,
      collection: collection,
      filtersHash: () => '$collection:$id',
      docId: id,
      body: () async {
        try {
          await _firestore.collection(collection).doc(id).update(data);
        } finally {
          _invalidateDoc(collection, id);
        }
      },
    );
  }

  @override
  Future<void> deleteDoc(String collection, String id, {required String sourceTag}) {
    _invalidateDoc(collection, id);
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.delete,
      collection: collection,
      filtersHash: () => '$collection:$id',
      docId: id,
      body: () async {
        try {
          await _firestore.collection(collection).doc(id).delete();
        } finally {
          _invalidateDoc(collection, id);
        }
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
    _clearDocCache();
    return _tracked<T>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.transaction,
      collection: collection,
      filtersHash: () => docId == null ? collection : '$collection:$docId',
      docId: docId,
      body: () async {
        try {
          int attempt = 0;
          while (true) {
            try {
              return await _firestore.runTransaction<T>(
                (Transaction transaction) => action(_FirestoreTransactionBridge(_firestore, transaction)),
              );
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
        } finally {
          _clearDocCache();
        }
      },
    );
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) {
    _clearDocCache();
    return _tracked<void>(
      sourceTag: sourceTag,
      operation: FirestoreOperation.update,
      collection: '',
      filtersHash: () => 'batch',
      body: () async {
        try {
          final WriteBatch batch = _firestore.batch();
          await action(_FirestoreBatchBridge(batch, _firestore));
          await batch.commit();
        } finally {
          _clearDocCache();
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
