import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/features/admin_review/biz/drop_reserve.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
class ReviewBatchRepository {
  static const int defaultBatchSize = 20;

  final FirestoreClient _firestoreClient;
  final Future<Object?> Function(String name, Map<String, Object?> data) _call;

  ReviewBatchRepository(this._firestoreClient) : _call = _callable;

  ReviewBatchRepository.withCaller(this._firestoreClient, this._call);

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: HttpsCallableOptions(timeout: const Duration(seconds: 30)))
              .call<Object?>(data))
          .data;

  /// Reads raw pages of this size until the batch holds [limit] walls outside a Drop, or the query runs out.
  static const int _pageSize = 20;

  Future<List<FirestoreDocument>> fetchPendingWallsBatch({
    int limit = defaultBatchSize,
    String? startAfterDocId,
  }) async {
    final List<FirestoreDocument> eligible = <FirestoreDocument>[];
    String? cursor = startAfterDocId;
    while (eligible.length < limit) {
      final querySpec = FirestoreQuerySpec(
        collection: FirebaseCollections.walls,
        sourceTag: 'review_batch.pending_walls',
        filters: <FirestoreFilter>[
          const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: false),
        ],
        orderBy: <FirestoreOrderBy>[const FirestoreOrderBy(field: 'createdAt', descending: true)],
        limit: _pageSize,
        startAfterDocId: cursor,
      );
      final walls = await _firestoreClient.query(querySpec, (data, docId) => FirestoreDocument(docId, data));
      eligible.addAll(walls.where((wall) => !isInDrop(wall) && !AdminModerationRepository.awaitsRelease(wall)));
      if (walls.length < _pageSize) break;
      cursor = walls.last.id;
    }
    return eligible.take(limit).toList(growable: false);
  }

  Future<void> categorizeWalls(
    List<FirestoreDocument> walls, {
    void Function(String wallId, String category)? onCategorized,
    bool Function()? isCancelled,
    int maxConcurrency = 4,
  }) async {
    if (isCancelled?.call() == true) return;
    final List<FirestoreDocument> pending = <FirestoreDocument>[
      for (final FirestoreDocument wall in walls)
        if (_needsCategorization(wall)) wall,
    ];
    if (pending.isEmpty) return;

    final int workerCount = maxConcurrency < 1
        ? 1
        : (maxConcurrency > pending.length ? pending.length : maxConcurrency);
    int nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() == true) break;
        final int index = nextIndex++;
        if (index >= pending.length) return;
        final FirestoreDocument wall = pending[index];
        try {
          final Object? data = await _call('categorizeWallpaper', <String, Object?>{'wallId': wall.id});
          if (isCancelled?.call() == true) break;
          if (onCategorized != null && data is Map) {
            final Object? rawCategory = data['category'];
            if (rawCategory is String && rawCategory.isNotEmpty) {
              onCategorized(wall.id, rawCategory);
            }
          }
        } catch (e, st) {
          logger.w('categorizeWallpaper failed', tag: 'ReviewBatch', error: e, stackTrace: st);
        }
      }
    }

    await Future.wait<void>(List<Future<void>>.generate(workerCount, (_) => worker(), growable: false));
  }

  static bool _needsCategorization(FirestoreDocument wall) {
    final String category = wall.data()['category']?.toString() ?? '';
    return category.isEmpty || category == 'General';
  }

  Future<int> getPendingWallsCount() async {
    const querySpec = FirestoreQuerySpec(
      collection: FirebaseCollections.walls,
      sourceTag: 'review_batch.pending_count',
      filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: false)],
    );
    final walls = await _firestoreClient.query(querySpec, (data, docId) => FirestoreDocument(docId, data));
    return walls.where((wall) => !isInDrop(wall) && !AdminModerationRepository.awaitsRelease(wall)).length;
  }
}
