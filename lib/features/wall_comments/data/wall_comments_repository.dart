import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/wall_comments/domain/wall_comment.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

typedef CommentCaller = Future<Object?> Function(String name, Map<String, Object?> data);

/// A refusal from the add call, or a failed call.
final class CommentRefusedException implements Exception {
  const CommentRefusedException(this.refusal);

  final CommentRefusal refusal;
}

/// Reads visible comments from Firestore. Every write goes through the comment callables.
@lazySingleton
class WallCommentsRepository {
  WallCommentsRepository(this._client, {@ignoreParam DurableJsonStore? store})
    : _call = _callable,
      _store = store ?? DurableJsonStore('wall_comments_snapshots');

  @visibleForTesting
  WallCommentsRepository.withCaller(this._client, this._call, {DurableJsonStore? store}) : _store = store;

  static const int pageSize = 20;

  final FirestoreClient _client;
  final CommentCaller _call;
  final DurableJsonStore? _store;
  final Map<String, int> _generations = <String, int>{};

  int _generation(String wallId) => _generations[wallId] ?? 0;

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 20)))
              .call<Object?>(data))
          .data;

  Future<({List<WallComment> items, bool hasMore})?> readCachedFirstPage(String wallId) async {
    final DurableJsonStore? store = _store;
    if (store == null || wallId.trim().isEmpty) return null;
    final int generation = _generation(wallId);
    try {
      final Map<String, Object?>? saved = await store.read('wall:$wallId');
      if (generation != _generation(wallId)) return null;
      final Object? raw = saved?['items'];
      if (raw is! List) return null;
      final List<WallComment> items = <WallComment>[
        for (final Object? entry in raw)
          if (entry is Map<String, Object?>) _decodeComment(entry),
      ];
      return (items: items, hasMore: saved?['hasMore'] == true);
    } on Object {
      return null;
    }
  }

  static WallComment _decodeComment(Map<String, Object?> data) {
    final Object? id = data['id'];
    return WallComment.fromMap(data, id is String ? id : '');
  }

  /// Newest first. [after] is the last comment of the previous page.
  Future<({List<WallComment> items, bool hasMore})> fetchPage(String wallId, {WallComment? after}) async {
    final int generation = _generation(wallId);
    try {
      final FirestoreQuerySpec spec = FirestoreQuerySpec(
        collection: FirebaseCollections.wallComments(wallId),
        sourceTag: 'wall_comments.page',
        filters: const <FirestoreFilter>[
          FirestoreFilter(field: 'state', op: FirestoreFilterOp.isEqualTo, value: 'visible'),
        ],
        orderBy: const <FirestoreOrderBy>[
          FirestoreOrderBy(field: 'createdAt', descending: true),
          FirestoreOrderBy(field: firestoreDocumentIdField, descending: true),
        ],
        limit: pageSize,
        startAfterFieldValues: after == null ? null : <Object?>[after.createdAt, after.id],
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );
      final List<WallComment> items = await switch (_client) {
        // Offline, an incomplete SDK disk cache would replace the saved page.
        final FirestoreUnaryServerReader server => server.queryUnaryServer<WallComment>(spec, WallComment.fromMap),
        _ => _client.query<WallComment>(spec, WallComment.fromMap),
      };
      final ({List<WallComment> items, bool hasMore}) page = (items: items, hasMore: items.length == pageSize);
      if (after == null && generation == _generation(wallId)) {
        unawaited(_saveFirstPage(wallId, page));
      }
      return page;
    } catch (error) {
      if (mapFirestoreError(error).code == 'permission-denied') {
        _invalidateWallCache(wallId);
      } else if (after == null && isTransientReadError(error)) {
        final ({List<WallComment> items, bool hasMore})? cached = await readCachedFirstPage(wallId);
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  /// Posts a comment. Throws [CommentRefusedException] when the server refuses it or the call fails.
  Future<WallComment> add({required String wallId, required String text, required String requestId}) async {
    final Object? raw;
    try {
      raw = await _call('addComment', <String, Object?>{'wallId': wallId, 'text': text, 'requestId': requestId});
    } on cf.FirebaseFunctionsException catch (e) {
      throw CommentRefusedException(e.code == 'unauthenticated' ? CommentRefusal.guest : CommentRefusal.failed);
    } catch (_) {
      throw const CommentRefusedException(CommentRefusal.failed);
    }
    if (raw is! Map<Object?, Object?>) throw const CommentRefusedException(CommentRefusal.failed);
    final Object? comment = raw['comment'];
    if (raw['ok'] == true && comment is Map<Object?, Object?>) {
      final Map<String, Object?> data = Map<String, Object?>.from(comment);
      _invalidateWallCache(wallId);
      return _decodeComment(data);
    }
    throw CommentRefusedException(CommentRefusal.fromWire(raw['reason']));
  }

  /// Deletes a comment as its author, the wall's creator or an admin. Throws when the server refuses.
  Future<void> delete({required String wallId, required String commentId}) async {
    await _call('deleteComment', <String, Object?>{'wallId': wallId, 'commentId': commentId});
    _invalidateWallCache(wallId);
  }

  /// Admin only: shows a comment that reports hid, or hides one.
  Future<void> setHidden({required String wallId, required String commentId, required bool hidden}) async {
    await _call('setCommentHidden', <String, Object?>{'wallId': wallId, 'commentId': commentId, 'hidden': hidden});
    _invalidateWallCache(wallId);
  }

  void _invalidateWallCache(String wallId) {
    _generations[wallId] = _generation(wallId) + 1;
    _client.invalidateQueryCache();
    final DurableJsonStore? store = _store;
    if (store != null && wallId.trim().isNotEmpty) {
      unawaited(store.delete('wall:$wallId').catchError((Object _) {}));
    }
  }

  Future<void> _saveFirstPage(String wallId, ({List<WallComment> items, bool hasMore}) page) async {
    final DurableJsonStore? store = _store;
    if (store == null || wallId.trim().isEmpty) return;
    try {
      await store.write('wall:$wallId', <String, Object?>{
        'hasMore': page.hasMore,
        'items': page.items
            .map(
              (WallComment c) => <String, Object?>{
                'id': c.id,
                'authorUid': c.authorUid,
                'authorName': c.authorName,
                'authorPhoto': c.authorPhoto,
                'text': c.text,
                'createdAt': c.createdAt.toUtc().toIso8601String(),
              },
            )
            .toList(growable: false),
      });
    } on Object {}
  }

  static bool isTransientReadError(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'internal',
        'resource-exhausted',
      }.contains(mapFirestoreError(error).code);
}
