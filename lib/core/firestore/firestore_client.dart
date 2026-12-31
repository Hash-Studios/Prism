import 'package:Prism/core/firestore/firestore_query_specs.dart';

abstract interface class FirestoreQueryCacheInvalidator {
  void clearQueryCache({String? collection});
}

extension FirestoreClientCache on FirestoreClient {
  void invalidateQueryCache({String? collection}) {
    if (this case final FirestoreQueryCacheInvalidator client) {
      client.clearQueryCache(collection: collection);
    }
  }
}

/// Optional unary `Source.server` fast path implemented by [FirestoreTrackedClient] so server-confirmed
/// reads avoid Watch-stream framing overhead while keeping legacy [FirestoreClient] test doubles working.
abstract interface class FirestoreUnaryServerReader {
  Future<List<T>> queryUnaryServer<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map);

  Future<T?> getByIdUnaryServer<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
  });
}

abstract class FirestoreTransaction {
  Future<Map<String, dynamic>?> getDoc(String collection, String id);

  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false});

  void updateDoc(String collection, String id, Map<String, dynamic> data);

  void deleteDoc(String collection, String id);
}

/// Write-only batch for grouping multiple writes into one round-trip.
abstract class FirestoreBatch {
  void addDoc(String collection, Map<String, dynamic> data);
  void setDoc(String collection, String id, Map<String, dynamic> data);
  void updateDoc(String collection, String id, Map<String, dynamic> data);
  void deleteDoc(String collection, String id);
}

abstract class FirestoreClient {
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map);

  /// Runs a server-side `COUNT(*)` aggregation query without downloading matching document payloads.
  Future<int> count(FirestoreQuerySpec spec);

  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  });

  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  });

  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag});

  Future<void> deleteDoc(String collection, String id, {required String sourceTag});

  Future<String> addDoc(String collection, Map<String, dynamic> data, {required String sourceTag});

  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map);

  /// Like [watchQuery], and also reports whether each snapshot came from the local cache.
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  );

  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  });

  /// Runs multiple writes as a single batch (one round-trip).
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag});
}
