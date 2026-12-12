import 'dart:async';
import 'dart:collection';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_sentinels.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/biz/drop_reserve.dart';
import 'package:Prism/features/wallpaper_upload/biz/wall_release.dart';
import 'package:Prism/features/wallpaper_upload/data/repositories/wall_metadata_repository.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_metadata.dart';
import 'package:Prism/features/wallpaper_upload/domain/usecases/wall_metadata_actions.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:injectable/injectable.dart';

typedef _CachedReviewContext = ({
  String? wallRevision,
  String? rejectionRevision,
  String? rejectionOperationId,
  bool hasAdmittedChild,
  DateTime cachedAt,
});

typedef _RejectionRequest = ({String operationId, String revision, String reason, bool? expectedReview});

@lazySingleton
class AdminModerationRepository {
  AdminModerationRepository(this._client) : _call = _callable, _now = DateTime.now;

  AdminModerationRepository.withCaller(this._client, this._call, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  static const Duration _reviewContextTtl = Duration(minutes: 5);
  static const int _maxCachedReviewContexts = 500;
  static const int _prewarmBatchSize = 50;

  final FirestoreClient _client;
  final WallMetadataCaller _call;
  final DateTime Function() _now;
  final Map<String, String> _rejectionOperations = <String, String>{};
  final Map<String, _RejectionRequest> _rejectionRequests = {};
  final Map<String, ({String operationId, String revision})> _undoRequests = {};
  final LinkedHashMap<String, _CachedReviewContext> _reviewContextCache = LinkedHashMap<String, _CachedReviewContext>();
  final Map<String, Future<void>> _inFlightPrewarms = <String, Future<void>>{};
  List<FirestoreDocument>? _latestPendingWalls;
  int _pendingWallWatchCount = 0;
  List<FirestoreDocument> Function(List<FirestoreDocument>)? _pendingWallsOverlay;

  /// Most recent pending walls snapshot emitted by [watchPendingWalls] with any active optimistic
  /// review overlay applied, or empty if none yet.
  List<FirestoreDocument> get cachedPendingWalls {
    final List<FirestoreDocument>? latest = _latestPendingWalls;
    if (latest == null) return const <FirestoreDocument>[];
    final List<FirestoreDocument> Function(List<FirestoreDocument>)? overlay = _pendingWallsOverlay;
    return overlay == null ? latest : List<FirestoreDocument>.unmodifiable(overlay(latest));
  }

  /// Registers the active optimistic pending-walls overlay from the admin review screen
  /// so downstream consumers like Swipe Review never re-expose walls dismissed or patched in flight.
  /// Returns a callback that detaches this overlay on dispose.
  void Function() attachPendingWallsOverlay(List<FirestoreDocument> Function(List<FirestoreDocument>) overlay) {
    _pendingWallsOverlay = overlay;
    return () {
      if (identical(_pendingWallsOverlay, overlay)) {
        _pendingWallsOverlay = null;
      }
    };
  }

  late final WallMetadataActions metadataActions = WallMetadataActions(
    WallMetadataRepositoryImpl(
      _client,
      owner: () => (uid: '', email: ''),
      caller: _call,
      onResubmissionContext: _cacheRawReviewContext,
    ),
  );

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 30)))
              .call<Object?>(data))
          .data;

  void _cacheRawReviewContext(String wallDocId, Map<String, dynamic> rawContext) {
    if (wallDocId.isEmpty) return;
    final Object? wallRevision = rawContext['wallRevision'];
    final Object? rejectionRevision = rawContext['rejectionRevision'];
    final Object? rejectionOperationId = rawContext['rejectionOperationId'];
    _reviewContextCache.remove(wallDocId);
    _reviewContextCache[wallDocId] = (
      wallRevision: wallRevision is String && wallRevision.isNotEmpty ? wallRevision : null,
      rejectionRevision: rejectionRevision is String && rejectionRevision.isNotEmpty ? rejectionRevision : null,
      rejectionOperationId: rejectionOperationId is String && rejectionOperationId.isNotEmpty
          ? rejectionOperationId
          : null,
      hasAdmittedChild: rawContext['hasAdmittedChild'] == true,
      cachedAt: _now(),
    );
    while (_reviewContextCache.length > _maxCachedReviewContexts) {
      _reviewContextCache.remove(_reviewContextCache.keys.first);
    }
  }

  _CachedReviewContext? _cachedReviewContext(String wallDocId) {
    final _CachedReviewContext? entry = _reviewContextCache[wallDocId];
    if (entry == null) return null;
    if (_now().difference(entry.cachedAt) > _reviewContextTtl) {
      _reviewContextCache.remove(wallDocId);
      return null;
    }
    _reviewContextCache.remove(wallDocId);
    _reviewContextCache[wallDocId] = entry;
    return entry;
  }

  /// Best-effort prewarm of review contexts (wallRevision / rejectionRevision) in batches of 50.
  /// Deduplicates in-flight requests per wall ID and swallows errors so callers stay non-blocking.
  Future<void> prewarmReviewContexts(Iterable<String> wallDocIds) async {
    final List<Future<void>> pendingFutures = <Future<void>>[];
    final List<String> toFetch = <String>[];
    final Set<String> seen = <String>{};

    for (final String id in wallDocIds) {
      if (id.isEmpty || !seen.add(id)) continue;
      if (_cachedReviewContext(id) != null) continue;
      final Future<void>? inFlight = _inFlightPrewarms[id];
      if (inFlight != null) {
        pendingFutures.add(inFlight);
        continue;
      }
      toFetch.add(id);
    }

    for (int start = 0; start < toFetch.length; start += _prewarmBatchSize) {
      final List<String> chunk = toFetch.skip(start).take(_prewarmBatchSize).toList(growable: false);
      late final Future<void> chunkFuture;
      chunkFuture = _fetchAndCacheContextsBestEffort(chunk, (id) => identical(_inFlightPrewarms[id], chunkFuture));
      for (final String id in chunk) {
        _inFlightPrewarms[id] = chunkFuture;
      }
      pendingFutures.add(
        chunkFuture.whenComplete(() {
          for (final String id in chunk) {
            if (identical(_inFlightPrewarms[id], chunkFuture)) {
              _inFlightPrewarms.remove(id);
            }
          }
        }),
      );
    }

    if (pendingFutures.isNotEmpty) {
      await Future.wait<void>(pendingFutures);
    }
  }

  void invalidateReviewContext(String wallId) {
    _reviewContextCache.remove(wallId);
    _inFlightPrewarms.remove(wallId);
  }

  Future<void> _fetchAndCacheContextsBestEffort(List<String> ids, bool Function(String) stillWarming) async {
    try {
      final Object? raw = await _call('getWallResubmissionContext', <String, Object?>{'wallDocIds': ids});
      if (raw is! Map || raw['contexts'] is! Map) return;
      final Map<Object?, Object?> contexts = raw['contexts'] as Map<Object?, Object?>;
      for (final String id in ids) {
        final Object? entry = contexts[id];
        if (entry is Map && stillWarming(id)) {
          _cacheRawReviewContext(id, Map<String, dynamic>.from(entry));
        }
      }
    } catch (error, stackTrace) {
      logger.w('Prewarm review contexts failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
    }
  }

  Future<Map<String, dynamic>> _reviewContext(String id) async {
    final Object? raw = await _call('getWallResubmissionContext', <String, Object?>{
      'wallDocIds': <String>[id],
    });
    if (raw is! Map || raw['contexts'] is! Map || (raw['contexts'] as Map)[id] is! Map) {
      throw StateError('wall-review-context-unavailable');
    }
    final Map<String, dynamic> context = Map<String, dynamic>.from((raw['contexts'] as Map)[id] as Map);
    _cacheRawReviewContext(id, context);
    return context;
  }

  static const int _reviewQueueLimit = 100;

  static FirestoreDocument _toDocument(Map<String, dynamic> data, String id) => FirestoreDocument(id, data);

  Stream<List<FirestoreDocument>> watchPendingWalls() {
    final stream = _client
        .watchQuery<FirestoreDocument>(
          const FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'admin_review.pending_walls',
            filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: false)],
            orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: _reviewQueueLimit,
            isStream: true,
          ),
          _toDocument,
        )
        .map((List<FirestoreDocument> walls) {
          final List<FirestoreDocument> filtered = List<FirestoreDocument>.unmodifiable(
            walls.where((FirestoreDocument wall) => !isInDrop(wall)),
          );
          return filtered;
        });
    return Stream<List<FirestoreDocument>>.multi((controller) {
      _pendingWallWatchCount++;
      bool listening = true;
      void stop() {
        if (!listening) return;
        listening = false;
        if (--_pendingWallWatchCount == 0) _latestPendingWalls = null;
      }

      final subscription = stream.listen(
        (walls) {
          _latestPendingWalls = walls;
          controller.addSync(walls);
        },
        onError: controller.addErrorSync,
        onDone: () {
          stop();
          controller.closeSync();
        },
      );
      controller.onCancel = () {
        stop();
        return subscription.cancel();
      };
      controller.onPause = subscription.pause;
      controller.onResume = subscription.resume;
    }, isBroadcast: stream.isBroadcast);
  }

  /// Approved walls that wait for their release time. They stay in the `review == false` queue until they go live.
  static bool awaitsRelease(FirestoreDocument wall) => WallRelease.of(wall).state == WallReleaseState.scheduled;

  /// Whether [wall] still belongs in Swipe Review: unreviewed, not claimed by a Drop, and not scheduled.
  /// Matches the filter the review batch query applies.
  static bool isReviewEligible(FirestoreDocument wall) =>
      wall.payload['review'] == false && !isInDrop(wall) && !awaitsRelease(wall);

  Stream<List<FirestoreDocument>> watchOpenContentReports() {
    return _client.watchQuery<FirestoreDocument>(
      const FirestoreQuerySpec(
        collection: FirebaseCollections.contentReports,
        sourceTag: 'admin_review.content_reports_open',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'status', op: FirestoreFilterOp.isEqualTo, value: 'open')],
        orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
        limit: _reviewQueueLimit,
        isStream: true,
      ),
      _toDocument,
    );
  }

  Future<void> markContentReportReviewed(String reportDocId, {String? resolution}) async {
    await _client.updateDoc(FirebaseCollections.contentReports, reportDocId, <String, dynamic>{
      'status': 'reviewed',
      'reviewedAt': DateTime.now().toUtc(),
      if (resolution != null && resolution.isNotEmpty) 'resolution': resolution,
    }, sourceTag: 'admin_review.mark_content_report_reviewed');
  }

  /// Returns true if the wall existed and was rejected; false if it was already missing.
  Future<bool> rejectWallByFirestoreDocumentId(String wallDocId, {required String reason}) async {
    const sourceTag = 'admin_review.reject_wall_by_doc_id';
    for (int attempt = 0; ; attempt++) {
      final String? cachedRevision = attempt == 0 ? _cachedReviewContext(wallDocId)?.wallRevision : null;
      final Object? revision;
      try {
        revision = cachedRevision ?? (await _reviewContext(wallDocId))['wallRevision'];
      } catch (error, stackTrace) {
        try {
          if (await _readWallFromServer(wallDocId, sourceTag: sourceTag) == null) return false;
        } catch (_) {
          // This read only proves absence; an unavailable read cannot replace the context failure.
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
      final FirestoreDocument? wall = await _readWallFromServer(wallDocId, sourceTag: sourceTag);
      if (wall == null) return false;
      if (revision is! String) {
        if (attempt == 0) continue;
        throw StateError('wall-review-conflict');
      }
      try {
        // Read the recipient after obtaining the revision, then let the callable validate that revision.
        await _rejectWall(wall, reason: reason, boundRevision: revision);
        return true;
      } on cf.FirebaseFunctionsException catch (error) {
        if (error.code != 'aborted' || attempt != 0) rethrow;
      }
    }
  }

  Future<FirestoreDocument?> _readWallFromServer(String id, {required String sourceTag}) => switch (_client) {
    final FirestoreUnaryServerReader server => server.getByIdUnaryServer(
      FirebaseCollections.walls,
      id,
      _toDocument,
      sourceTag: sourceTag,
    ),
    _ => _client.getById(FirebaseCollections.walls, id, _toDocument, sourceTag: sourceTag),
  };

  /// Fast path for callers that already loaded the current wall document,
  /// avoiding an extra `getById` round-trip. Falls back once to [rejectWallByFirestoreDocumentId]
  /// when [knownWallData] is null or stale (e.g. wall was deleted or approved after card mount).
  Future<bool> rejectWallByDocIdWithKnownData(
    String wallDocId, {
    required String reason,
    Map<String, dynamic>? knownWallData,
  }) async {
    if (knownWallData == null) {
      return rejectWallByFirestoreDocumentId(wallDocId, reason: reason);
    }
    try {
      await rejectWall(FirestoreDocument(wallDocId, knownWallData), reason: reason);
      return true;
      // rejectWall signals a missing/conflicting live wall via StateError('wall-review-conflict').
      // ignore: avoid_catching_errors
    } on StateError catch (error) {
      if (error.message != 'wall-review-conflict') rethrow;
      return rejectWallByFirestoreDocumentId(wallDocId, reason: reason);
    } on cf.FirebaseFunctionsException catch (error) {
      if (error.code != 'aborted' && error.code != 'failed-precondition') rethrow;
      return rejectWallByFirestoreDocumentId(wallDocId, reason: reason);
    }
  }

  /// The text of the request a pending wall says it fills, so the admin can check the match before approving.
  /// The creator writes `requestId` on the wall, so the text comes from the request itself.
  Future<String?> requestText(String requestId) async {
    if (requestId.isEmpty || requestId.contains('/')) return null;
    return _client.getById<String?>(
      FirebaseCollections.wallRequests,
      requestId,
      (Map<String, dynamic> data, String _) => data['text'] is String ? data['text'] as String : null,
      sourceTag: 'admin_review.request_text',
    );
  }

  /// onWallApproved writes the artist's inbox entry and push, so approval adds none here.
  /// A wall with a future `releaseAt` stays hidden: approval writes `releaseApprovedAt`, and the server release job
  /// makes it public at that time. The rules refuse `review: true` before `releaseAt`. Returns true for that case.
  /// A creator can write any `collections` or streak value on a pending wall. Approval therefore files the wall under
  /// `community` and removes the streak fields, unless the admin passes values. Approval also removes a Drop reserve,
  /// because the planner never takes an approved wall and the feeds hide a reserved one.
  Future<bool> approveWall(
    FirestoreDocument wall, {
    List<String>? collections,
    bool? streakExclusive,
    int? streakShopCoinCost,
  }) async {
    final bool scheduled = await _client.runTransaction<bool>(
      (FirestoreTransaction transaction) async {
        final Map<String, dynamic>? current = await transaction.getDoc(FirebaseCollections.walls, wall.id);
        if (current == null) throw StateError('wall-review-conflict');
        if (current['dropWeek'] != null) throw StateError('wall-in-drop');
        if (current['review'] != false) {
          if (current['dropReserved'] == true) {
            transaction.updateDoc(FirebaseCollections.walls, wall.id, <String, dynamic>{
              'dropReserved': FirestoreSentinels.delete(),
            });
          }
          return WallRelease.of(FirestoreDocument(wall.id, current)).state == WallReleaseState.scheduled;
        }
        final DateTime? releaseAt = WallRelease.of(FirestoreDocument(wall.id, current)).releaseAt;
        final bool scheduled = releaseAt != null && releaseAt.isAfter(DateTime.now());
        transaction.updateDoc(FirebaseCollections.walls, wall.id, <String, dynamic>{
          if (scheduled) 'releaseApprovedAt': FirestoreSentinels.serverTimestamp() else 'review': true,
          'collections': collections == null || collections.isEmpty ? <String>['community'] : collections,
          'is_streak_exclusive': streakExclusive ?? FirestoreSentinels.delete(),
          'streak_shop_coin_cost': streakShopCoinCost ?? FirestoreSentinels.delete(),
          'dropReserved': FirestoreSentinels.delete(),
          'reviewedAt': DateTime.now().toUtc(),
          if (!scheduled) 'createdAt': DateTime.now().toUtc(),
        });
        return scheduled;
      },
      sourceTag: 'admin_review.approve_wall',
      collection: FirebaseCollections.walls,
      docId: wall.id,
    );
    _reviewContextCache.remove(wall.id);
    if (_latestPendingWalls != null) {
      if (scheduled) {
        final DateTime approvedAt = _now().toUtc();
        _latestPendingWalls = List<FirestoreDocument>.unmodifiable(
          _latestPendingWalls!.map((FirestoreDocument candidate) {
            if (candidate.id != wall.id) return candidate;
            final Map<String, dynamic> updated = Map<String, dynamic>.of(candidate.payload)
              ..['releaseApprovedAt'] = approvedAt
              ..remove('dropReserved');
            return FirestoreDocument(candidate.id, updated);
          }),
        );
      } else {
        _latestPendingWalls = List<FirestoreDocument>.unmodifiable(
          _latestPendingWalls!.where((FirestoreDocument candidate) => candidate.id != wall.id),
        );
      }
    }
    final Object? requestId = wall.data()['requestId'];
    if (requestId is String && requestId.isNotEmpty) {
      analytics.track(
        WallRequestFilledEvent(
          filledBy: wall.data()['origin'] == 'studio' ? WallRequestFillerValue.studio : WallRequestFillerValue.creator,
        ),
      );
    }
    return scheduled;
  }

  Future<void> rejectWall(FirestoreDocument wall, {required String reason}) => _rejectWall(wall, reason: reason);

  Future<void> _sendRejection(String id, _RejectionRequest request) async {
    await _call('rejectWallForReview', <String, Object?>{
      'wallDocId': id,
      'expectedWallRevision': request.revision,
      'expectedReview': request.expectedReview,
      'rejectionOperationId': request.operationId,
      'reason': request.reason,
    });
  }

  static bool _isDefiniteRejectionFailure(cf.FirebaseFunctionsException error) => switch (error.code) {
    'aborted' ||
    'failed-precondition' ||
    'invalid-argument' ||
    'permission-denied' ||
    'unauthenticated' ||
    'already-exists' ||
    'not-found' => true,
    _ => false,
  };

  /// Checks an uncertain rejection before Undo without submitting another rejection.
  Future<bool> reconcileFailedRejection(FirestoreDocument wall) async {
    final request = _rejectionRequests[wall.id];
    if (request == null) {
      // No rejection is in doubt, so there is no inverse to send. A successful read that shows another
      // admin moved the wall out of review is still a conflict, not a silent Undo success.
      FirestoreDocument? current;
      try {
        current = await _readWallFromServer(wall.id, sourceTag: 'admin_review.check_rejection_before_undo');
      } catch (_) {
        return false;
      }
      if (current == null || !isReviewEligible(current)) throw StateError('wall-rejection-outcome-unknown');
      return false;
    }
    final FirestoreDocument? live;
    try {
      live = await _readWallFromServer(wall.id, sourceTag: 'admin_review.check_rejection_before_undo');
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(StateError('wall-rejection-outcome-unknown: $error'), stackTrace);
    }
    if (live != null) {
      // Client snapshots expose the review state, not the server's revision token.
      if (live.payload['review'] != request.expectedReview || awaitsRelease(live) || isInDrop(live)) {
        throw StateError('wall-rejection-outcome-unknown');
      }
      _rejectionRequests.remove(wall.id);
      invalidateReviewContext(wall.id);
      return false;
    }
    // The callable deletes the live wall and archives it atomically. Undo must still validate
    // that the archive belongs to this operation before it can restore anything.
    _recordRejection(wall.id, request);
    return true;
  }

  Future<void> _rejectWall(FirestoreDocument wall, {required String reason, String? boundRevision}) async {
    var request = _rejectionRequests[wall.id];
    bool usedCachedRevision = false;
    if (request == null || request.reason != reason || (boundRevision != null && request.revision != boundRevision)) {
      final _CachedReviewContext? cached = _cachedReviewContext(wall.id);
      final String? cachedRevision = cached?.wallRevision;
      final String revision;
      if (boundRevision != null) {
        revision = boundRevision;
      } else if (cachedRevision != null) {
        revision = cachedRevision;
        usedCachedRevision = true;
      } else {
        final Map<String, dynamic> context = await _reviewContext(wall.id);
        final Object? rawRevision = context['wallRevision'];
        if (rawRevision is! String) throw StateError('wall-review-conflict');
        revision = rawRevision;
      }
      request = (
        operationId: newWallMetadataOperationId(),
        revision: revision,
        reason: reason,
        expectedReview: wall.review,
      );
      _rejectionRequests[wall.id] = request;
    }
    // Only the server can capture Firestore createTime. It rereads current metadata and archives/deletes atomically.
    try {
      await _sendRejection(wall.id, request);
    } on cf.FirebaseFunctionsException catch (error) {
      final bool isConflict = error.code == 'aborted' || error.code == 'failed-precondition';
      if (_isDefiniteRejectionFailure(error)) _rejectionRequests.remove(wall.id);
      if (isConflict) invalidateReviewContext(wall.id);
      if (error.code == 'aborted' && usedCachedRevision) {
        final Map<String, dynamic> freshContext = await _reviewContext(wall.id);
        final Object? freshRevision = freshContext['wallRevision'];
        if (freshRevision is! String) throw StateError('wall-review-conflict');
        final _RejectionRequest retryRequest = (
          operationId: newWallMetadataOperationId(),
          revision: freshRevision,
          reason: reason,
          expectedReview: wall.review,
        );
        _rejectionRequests[wall.id] = retryRequest;
        try {
          await _sendRejection(wall.id, retryRequest);
        } on cf.FirebaseFunctionsException catch (retryError) {
          if (_isDefiniteRejectionFailure(retryError)) _rejectionRequests.remove(wall.id);
          if (retryError.code == 'aborted' || retryError.code == 'failed-precondition') {
            invalidateReviewContext(wall.id);
          }
          rethrow;
        }
        request = retryRequest;
      } else {
        rethrow;
      }
    }
    await _confirmRejection(wall, request);
  }

  void _recordRejection(String wallId, _RejectionRequest request) {
    _rejectionOperations[wallId] = request.operationId;
    _rejectionRequests.remove(wallId);
    _undoRequests.remove(wallId);
    invalidateReviewContext(wallId);
    if (_latestPendingWalls != null) {
      _latestPendingWalls = List<FirestoreDocument>.unmodifiable(
        _latestPendingWalls!.where((FirestoreDocument candidate) => candidate.id != wallId),
      );
    }
    _client.invalidateQueryCache(collection: FirebaseCollections.walls);
  }

  Future<void> _confirmRejection(FirestoreDocument wall, _RejectionRequest request) async {
    _recordRejection(wall.id, request);
    final Map<String, dynamic>? notification = _notification(
      email: wall.email,
      title: 'Wallpaper Rejected',
      body: request.reason,
      imageUrl: wall.wallpaperThumb,
    );
    if (notification == null) {
      return;
    }
    try {
      await _client.addDoc(
        FirebaseCollections.notifications,
        notification,
        sourceTag: 'admin_review.reject_wall.notify',
      );
    } catch (error, stackTrace) {
      logger.w('Rejection notification failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
    }
  }

  /// Restores the committed rejection, never the stale queue card, and never overwrites a live wall.
  Future<void> undoRejectWall(FirestoreDocument wall) async {
    var request = _undoRequests[wall.id];
    // A retry reuses the operation ID, and the callable replays its earlier success without checking the live wall.
    final bool isRetry = request != null;
    bool usedCachedRevision = false;
    if (request == null) {
      final String? rejectedOperation = _rejectionOperations[wall.id];
      if (rejectedOperation == null) throw StateError('wall-undo-conflict');
      final _CachedReviewContext? cached = _cachedReviewContext(wall.id);
      final String? cachedRevision = cached?.rejectionRevision;
      if (cached != null &&
          cachedRevision != null &&
          cached.wallRevision == null &&
          !cached.hasAdmittedChild &&
          cached.rejectionOperationId == rejectedOperation) {
        request = (operationId: newWallMetadataOperationId(), revision: cachedRevision);
        usedCachedRevision = true;
      } else {
        final Map<String, dynamic> context = await _reviewContext(wall.id);
        final Object? revision = context['rejectionRevision'];
        if (revision is! String ||
            context['wallRevision'] != null ||
            context['hasAdmittedChild'] == true ||
            context['rejectionOperationId'] != rejectedOperation) {
          throw StateError('wall-undo-conflict');
        }
        request = (operationId: newWallMetadataOperationId(), revision: revision);
      }
      _undoRequests[wall.id] = request;
    }
    try {
      await _call('undoWallRejection', <String, Object?>{
        'wallDocId': wall.id,
        'expectedRejectionRevision': request.revision,
        'operationId': request.operationId,
      });
    } on cf.FirebaseFunctionsException catch (error) {
      final bool isConflict = error.code == 'aborted' || error.code == 'failed-precondition';
      if (isConflict) {
        _undoRequests.remove(wall.id);
        _reviewContextCache.remove(wall.id);
      }
      if (error.code == 'aborted' && usedCachedRevision) {
        final String? rejectedOperation = _rejectionOperations[wall.id];
        if (rejectedOperation == null) throw StateError('wall-undo-conflict');
        final Map<String, dynamic> freshContext = await _reviewContext(wall.id);
        final Object? freshRevision = freshContext['rejectionRevision'];
        if (freshRevision is! String ||
            freshContext['wallRevision'] != null ||
            freshContext['hasAdmittedChild'] == true ||
            freshContext['rejectionOperationId'] != rejectedOperation) {
          throw StateError('wall-undo-conflict');
        }
        final ({String operationId, String revision}) retryRequest = (
          operationId: newWallMetadataOperationId(),
          revision: freshRevision,
        );
        _undoRequests[wall.id] = retryRequest;
        try {
          await _call('undoWallRejection', <String, Object?>{
            'wallDocId': wall.id,
            'expectedRejectionRevision': retryRequest.revision,
            'operationId': retryRequest.operationId,
          });
        } on cf.FirebaseFunctionsException catch (retryError) {
          if (retryError.code == 'aborted' || retryError.code == 'failed-precondition') {
            _undoRequests.remove(wall.id);
            _reviewContextCache.remove(wall.id);
          }
          rethrow;
        }
      } else {
        rethrow;
      }
    }
    // The restore has committed, so cached walls are stale whatever the check below finds.
    _latestPendingWalls = null;
    _client.invalidateQueryCache(collection: FirebaseCollections.walls);
    bool stillInReview = true;
    if (isRetry) {
      // The replayed success may be stale: another admin can have approved, scheduled or claimed the wall since.
      // A failed read throws before the cleanup, so the next Undo replays the same operation and checks again.
      final FirestoreDocument? live = await _readWallFromServer(wall.id, sourceTag: 'admin_review.check_undo_retry');
      stillInReview = live != null && isReviewEligible(live);
    }
    _rejectionRequests.remove(wall.id);
    _undoRequests.remove(wall.id);
    _reviewContextCache.remove(wall.id);
    if (!stillInReview) throw StateError('wall-undo-conflict');
  }

  /// Sets a Studio wall aside for the next weekly Drop. The planner picks it up on Monday.
  Future<void> reserveWallForDrop(FirestoreDocument wall) async {
    await _client.runTransaction<void>(
      (FirestoreTransaction transaction) async {
        final Map<String, dynamic>? current = await transaction.getDoc(FirebaseCollections.walls, wall.id);
        if (current == null ||
            current['review'] != false ||
            current['origin'] != 'studio' ||
            current['dropWeek'] != null) {
          throw StateError('wall-drop-reservation-conflict');
        }
        if (current['dropReserved'] != true) {
          transaction.updateDoc(FirebaseCollections.walls, wall.id, <String, dynamic>{'dropReserved': true});
        }
      },
      sourceTag: 'admin_review.reserve_wall_for_drop',
      collection: FirebaseCollections.walls,
      docId: wall.id,
    );
    _reviewContextCache.remove(wall.id);
  }

  Future<void> undoReserveWallForDrop(FirestoreDocument wall) async {
    await _client.updateDoc(FirebaseCollections.walls, wall.id, <String, dynamic>{
      'dropReserved': false,
    }, sourceTag: 'admin_review.undo_reserve_wall_for_drop');
    _reviewContextCache.remove(wall.id);
  }

  /// Overrides the Depth Effect tier the detector chose. Only admins and the server write `walls.depth`.
  Future<FirestoreDocument> setDepthTier(FirestoreDocument wall, WallDepthTier tier) async {
    final FirestoreDocument updated = await _client.runTransaction<FirestoreDocument>(
      (FirestoreTransaction transaction) async {
        final Map<String, dynamic>? current = await transaction.getDoc(FirebaseCollections.walls, wall.id);
        if (current == null) throw StateError('wall-review-conflict');
        final FirestoreDocument stored = FirestoreDocument(wall.id, current);
        transaction.updateDoc(FirebaseCollections.walls, wall.id, depthOverrideUpdate(stored, tier));
        return withDepthOverride(stored, tier);
      },
      sourceTag: 'admin_review.set_depth_tier',
      collection: FirebaseCollections.walls,
      docId: wall.id,
    );
    _reviewContextCache.remove(wall.id);
    return updated;
  }

  /// Takes a public folder out of the discover lists, or puts it back. The folder stays public by link.
  Future<void> setFolderDiscoveryHidden(String folderId, {required bool hidden}) async {
    await _call('setFolderDiscoveryHidden', <String, Object?>{'folderId': folderId, 'hidden': hidden});
  }

  /// Sends an approved wall back to review with the values it had before approval.
  Future<void> undoApproveWall(FirestoreDocument wall) async {
    await _client.updateDoc(FirebaseCollections.walls, wall.id, <String, dynamic>{
      'review': false,
      'releaseApprovedAt': FirestoreSentinels.delete(),
      'collections': wall.collections,
      if (wall.payload.containsKey('dropReserved')) 'dropReserved': wall.payload['dropReserved'],
      if (wall.payload.containsKey('is_streak_exclusive')) 'is_streak_exclusive': wall.payload['is_streak_exclusive'],
      if (wall.payload.containsKey('streak_shop_coin_cost'))
        'streak_shop_coin_cost': wall.payload['streak_shop_coin_cost'],
      if (wall.payload['createdAt'] != null) 'createdAt': wall.payload['createdAt'],
    }, sourceTag: 'admin_review.undo_approve_wall');
    _reviewContextCache.remove(wall.id);
    _latestPendingWalls = null;
    _client.invalidateQueryCache(collection: FirebaseCollections.walls);
  }

  static Map<String, dynamic>? _notification({
    required String email,
    required String title,
    required String body,
    required String imageUrl,
  }) {
    if (email.isEmpty) {
      return null;
    }
    return <String, dynamic>{
      'modifier': email,
      'notification': <String, dynamic>{'title': title, 'body': body},
      'data': <String, dynamic>{
        'pageName': '',
        'arguments': const <Object?>[],
        'url': '',
        'imageUrl': imageUrl,
        'route': 'announcement',
        'push_kind': 'rejection',
      },
      'createdAt': DateTime.now().toUtc(),
    };
  }
}
