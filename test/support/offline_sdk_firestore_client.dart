import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';

import 'fake_firestore_client.dart';

/// An offline device. A default read gives the rows in the SDK cache ([onQuery]) without an error, as the SDK does.
/// Only a server read fails.
class OfflineSdkFirestoreClient extends FakeFirestoreClient implements FirestoreUnaryServerReader {
  OfflineSdkFirestoreClient({super.docs, super.onQuery});

  bool online = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (!online && spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw _offline();
    return super.query(spec, map);
  }

  @override
  Future<List<T>> queryUnaryServer<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) async => online ? super.query(spec, map) : throw _offline();

  @override
  Future<T?> getByIdUnaryServer<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
  }) async => online ? getById(collection, id, map, sourceTag: sourceTag) : throw _offline();

  static FirestoreError _offline() => FirestoreError(code: 'unavailable', message: 'offline');
}
