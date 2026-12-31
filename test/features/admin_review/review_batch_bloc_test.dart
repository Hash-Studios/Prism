import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/features/admin_review/biz/bloc/review_batch_bloc.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/data/review_batch_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import 'fake_review_callables.dart';

class _BatchFirestoreClient extends FakeFirestoreClient {
  _BatchFirestoreClient({super.docs});

  Object? docReadError;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    if (docReadError case final Object error) return Future<T?>.error(error);
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  final StreamController<List<FakeDocRow>> pendingWallUpdates = StreamController<List<FakeDocRow>>.broadcast(
    sync: true,
  );

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    if (spec.sourceTag != 'admin_review.pending_walls') return Stream<List<T>>.empty();
    return pendingWallUpdates.stream.map(
      (List<FakeDocRow> rows) => rows.map((row) => map(row.data, row.id)).toList(growable: false),
    );
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) {
    return action(_DocsBatch(this));
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) async {
    final _RecordingTransaction transaction = _RecordingTransaction(this);
    final T result = await action(transaction);
    for (final ({String collection, String id, Map<String, dynamic> data}) write in transaction.writes) {
      await updateDoc(write.collection, write.id, write.data, sourceTag: sourceTag);
    }
    return result;
  }
}

class _RejectingUpdateClient extends _BatchFirestoreClient {
  _RejectingUpdateClient({super.docs});

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) =>
      Future<void>.error(StateError('permission-denied'));
}

/// Lets a test hold a write open (or fail it) by call number and inspect write order and tags.
class _ControlledUpdateClient extends _BatchFirestoreClient {
  _ControlledUpdateClient({super.docs, this.beforeWrite});

  final Future<void> Function(int call, String id, String sourceTag)? beforeWrite;
  final List<String> started = <String>[];
  final List<({String id, String sourceTag})> startedEvents = <({String id, String sourceTag})>[];
  final List<({String id, String sourceTag})> completedEvents = <({String id, String sourceTag})>[];

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    final int call = started.length;
    started.add(id);
    startedEvents.add((id: id, sourceTag: sourceTag));
    await beforeWrite?.call(call, id, sourceTag);
    await super.updateDoc(collection, id, data, sourceTag: sourceTag);
    completedEvents.add((id: id, sourceTag: sourceTag));
  }
}

class _RecordingTransaction extends _DocsBatch {
  _RecordingTransaction(super.client);

  final List<({String collection, String id, Map<String, dynamic> data})> writes = [];

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    writes.add((collection: collection, id: id, data: Map<String, dynamic>.of(data)));
  }
}

class _DocsBatch implements FirestoreBatch, FirestoreTransaction {
  _DocsBatch(this._client);

  final _BatchFirestoreClient _client;

  Map<String, Map<String, dynamic>> _col(String collection) =>
      _client.docs.putIfAbsent(collection, () => <String, Map<String, dynamic>>{});

  @override
  void addDoc(String collection, Map<String, dynamic> data) {
    _col(collection)['auto_${_col(collection).length}'] = Map<String, dynamic>.of(data);
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    final Map<String, dynamic>? existing = _col(collection)[id];
    if (existing == null) {
      throw StateError('NOT_FOUND: $collection/$id');
    }
    existing.addAll(data);
  }

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {
    _col(collection)[id] = Map<String, dynamic>.of(data);
  }

  @override
  void deleteDoc(String collection, String id) => _col(collection).remove(id);

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => _col(collection)[id];
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final createdAt = DateTime.utc(2026, 1, 2);
  final original = <String, dynamic>{
    'review': false,
    'email': 'uploader@example.com',
    'title': 'Sunset',
    'category': 'Nature',
    'collections': <String>['nature'],
    'wallpaper_thumb': 'https://example.com/t.jpg',
    'createdAt': createdAt,
  };

  late _BatchFirestoreClient client;
  late ReviewBatchBloc bloc;

  setUp(() {
    client = _BatchFirestoreClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
      },
    );
    client.onQuery = (spec) => <FakeDocRow>[
      for (final MapEntry<String, Map<String, dynamic>> e
          in (client.docs[FirebaseCollections.walls] ?? const <String, Map<String, dynamic>>{}).entries)
        if (e.value['review'] == false) (id: e.key, data: Map<String, dynamic>.of(e.value)),
    ];
    bloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(client, FakeReviewCallables(client.docs).call),
    );
  });

  tearDown(() async {
    await bloc.close();
    await client.pendingWallUpdates.close();
  });

  Future<void> loaded() async {
    bloc.add(const ReviewBatchLoadRequested());
    await bloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
  }

  Future<void> settle(ReviewBatchBloc batch) async {
    await pumpEventQueue();
    await batch.drainPendingOperations();
    await pumpEventQueue();
  }

  test('Undo reverses a committed rejection with a lost response without replaying it', () async {
    final callables = FakeReviewCallables(client.docs)..loseNextRejectResponse = true;
    final gate = Completer<void>();
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        if (name == 'rejectWallForReview') await gate.future;
        return callables.call(name, data);
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected(reason: 'Blurry'));
    reviewing.add(const ReviewBatchUndoRequested());
    await pumpEventQueue();
    expect(reviewing.state.currentWall?.id, 'w1');
    gate.complete();
    await settle(reviewing);
    final rejects = callables.requests.where((r) => r.name == 'rejectWallForReview').toList();
    expect(rejects, hasLength(1));
    expect(callables.requests.where((r) => r.name == 'undoWallRejection'), hasLength(1));
    expect(client.docs[FirebaseCollections.walls], contains('w1'));
    expect(client.docs[FirebaseCollections.rejectedWalls], isEmpty);
    expect(client.docs[FirebaseCollections.notifications] ?? const {}, isEmpty);
  });

  for (final otherAdmin in ['rejected', 'approved', 'scheduled']) {
    test('Undo of an unsent rejection does not restore or reject a wall another admin $otherAdmin', () async {
      final callables = FakeReviewCallables(client.docs);
      final gate = Completer<void>();
      final reviewing = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(client, (_, _) async => {}),
        AdminModerationRepository.withCaller(client, (name, data) async {
          if (name == 'rejectWallForReview') {
            await gate.future;
            throw FirebaseFunctionsException(code: 'unavailable', message: 'request not sent');
          }
          return callables.call(name, data);
        }),
      );
      addTearDown(reviewing.close);
      reviewing.add(const ReviewBatchLoadRequested());
      await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
      reviewing.add(const ReviewBatchSwipeRejected());
      reviewing.add(const ReviewBatchUndoRequested());
      await pumpEventQueue();
      final walls = client.docs[FirebaseCollections.walls]!;
      if (otherAdmin == 'rejected') {
        client.docs.putIfAbsent(FirebaseCollections.rejectedWalls, () => {})['w1'] = {
          ...walls.remove('w1')!,
          'rejectionOperationId': 'other-admin-op',
        };
      } else if (otherAdmin == 'approved') {
        walls['w1'] = {...walls['w1']!, 'review': true};
      } else {
        walls['w1'] = {
          ...walls['w1']!,
          'releaseAt': createdAt.add(const Duration(days: 1)),
          'releaseApprovedAt': createdAt,
        };
      }
      gate.complete();
      await settle(reviewing);

      expect(callables.requests.where((r) => r.name == 'undoWallRejection'), isEmpty);
      if (otherAdmin == 'rejected') {
        expect(client.docs[FirebaseCollections.walls], isNot(contains('w1')));
        expect(client.docs[FirebaseCollections.rejectedWalls]!['w1']!['rejectionOperationId'], 'other-admin-op');
      } else {
        expect(walls['w1']!['review'], otherAdmin == 'approved');
        expect(reviewing.state.errorMessage, contains('wall-rejection-outcome-unknown'));
      }
      expect(reviewing.state.status, ReviewBatchStatus.error);
      expect(reviewing.state.currentWall, isNull);
      expect(reviewing.state.undoCount, 0);
      expect(reviewing.state.canUndo, isTrue);
    });
  }

  for (final readFails in [false, true]) {
    test(
      'Undo of an unsent rejection ${readFails ? 'reports uncertainty if the read fails' : 'is a read-only no-op'}',
      () async {
        final callables = FakeReviewCallables(client.docs);
        final gate = Completer<void>();
        int rejectAttempts = 0;
        final reviewing = ReviewBatchBloc(
          ReviewBatchRepository.withCaller(client, (_, _) async => {}),
          AdminModerationRepository.withCaller(client, (name, data) async {
            if (name == 'rejectWallForReview' && ++rejectAttempts == 1) {
              await gate.future;
              throw FirebaseFunctionsException(code: 'unavailable', message: 'request not sent');
            }
            return callables.call(name, data);
          }),
        );
        addTearDown(reviewing.close);
        reviewing.add(const ReviewBatchLoadRequested());
        await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
        reviewing.add(const ReviewBatchSwipeRejected());
        reviewing.add(const ReviewBatchUndoRequested());
        await pumpEventQueue();
        if (readFails) client.docReadError = StateError('server read unavailable');
        gate.complete();
        await settle(reviewing);

        expect(rejectAttempts, 1);
        expect(callables.requests.where((r) => r.name == 'undoWallRejection'), isEmpty);
        expect(client.docs[FirebaseCollections.walls], contains('w1'));
        if (readFails) {
          expect(reviewing.state.status, ReviewBatchStatus.error);
          expect(reviewing.state.errorMessage, contains('wall-rejection-outcome-unknown'));
          expect(reviewing.state.undoCount, 0);
        } else {
          expect(reviewing.state.currentWall?.id, 'w1');
          expect(reviewing.state.undoCount, 1);
        }
      },
    );
  }

  test('an Undo with a lost inverse response remains retryable with the same operation ID', () async {
    final callables = FakeReviewCallables(client.docs);
    bool loseResponse = true;
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        final result = await callables.call(name, data);
        if (name == 'undoWallRejection' && loseResponse) {
          loseResponse = false;
          throw FirebaseFunctionsException(code: 'unavailable', message: 'response lost');
        }
        return result;
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected());
    await settle(reviewing);
    final entry = reviewing.state.undoStack.single;

    reviewing.add(const ReviewBatchUndoRequested());
    await settle(reviewing);
    expect(reviewing.state.status, ReviewBatchStatus.error);
    expect(reviewing.state.currentWall, isNull);
    expect(reviewing.state.canUndo, isTrue);
    expect(reviewing.state.undoStack.single, same(entry));

    reviewing.add(const ReviewBatchUndoRequested());
    await settle(reviewing);
    final undos = callables.requests.where((r) => r.name == 'undoWallRejection').toList();
    expect(undos, hasLength(2));
    expect(undos.last.data, undos.first.data);
    expect(reviewing.state.currentWall?.id, 'w1');
    expect(reviewing.state.undoStack, isEmpty);
    expect(reviewing.state.undoCount, 1);
  });

  test('swiping other walls does not evict an Undo that is still in flight', () async {
    for (int i = 2; i <= 7; i++) {
      client.docs[FirebaseCollections.walls]!['w$i'] = Map.of(original);
    }
    final callables = FakeReviewCallables(client.docs);
    final inverse = Completer<void>();
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        if (name == 'undoWallRejection') await inverse.future;
        return callables.call(name, data);
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected(wallId: 'w1'));
    await settle(reviewing);
    final entry = reviewing.state.undoStack.single;

    reviewing.add(const ReviewBatchUndoRequested());
    reviewing.add(const ReviewBatchSwipeSkipped(wallId: 'w1'));
    for (int i = 2; i <= 6; i++) {
      reviewing.add(ReviewBatchSwipeRejected(wallId: 'w$i'));
    }
    await pumpEventQueue();
    inverse.completeError(StateError('offline'));
    await settle(reviewing);

    expect(reviewing.state.currentWall?.id, 'w7');
    expect(reviewing.state.undoStack, hasLength(5));
    expect(reviewing.state.undoStack, contains(same(entry)));
  });

  test('a failed next page preserves reconciliation for a rejection Undo retry', () async {
    final callables = FakeReviewCallables(client.docs)..loseNextRejectResponse = true;
    final rejectGate = Completer<void>();
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        if (name == 'rejectWallForReview') await rejectGate.future;
        return callables.call(name, data);
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected());
    reviewing.add(const ReviewBatchUndoRequested());
    await pumpEventQueue();
    client.docReadError = StateError('server read unavailable');
    rejectGate.complete();
    await settle(reviewing);
    expect(reviewing.state.errorMessage, contains('wall-rejection-outcome-unknown'));
    final entry = reviewing.state.undoStack.single;

    client.queryError = StateError('next page unavailable');
    reviewing.add(const ReviewBatchNextBatchRequested());
    await reviewing.stream.firstWhere((s) => s.errorMessage?.contains('next page unavailable') ?? false);
    expect(reviewing.state.undoStack.single, same(entry));

    client.docReadError = null;
    client.queryError = null;
    reviewing.add(const ReviewBatchUndoRequested());
    await settle(reviewing);

    expect(callables.requests.where((r) => r.name == 'rejectWallForReview'), hasLength(1));
    expect(callables.requests.where((r) => r.name == 'undoWallRejection'), hasLength(1));
    expect(client.docs[FirebaseCollections.walls], contains('w1'));
    expect(reviewing.state.currentWall?.id, 'w1');
    expect(reviewing.state.undoCount, 1);
  });

  for (final undoFails in [false, true]) {
    test(
      'approval failure restores only a wall whose preceding Undo ${undoFails ? 'failed (hidden)' : 'succeeded'}',
      () async {
        final controlled = _ControlledUpdateClient(
          docs: client.docs,
          beforeWrite: (_, _, _) => Future<void>.error(StateError('approval offline')),
        )..onQuery = client.onQuery;
        controlled.docs[FirebaseCollections.walls]!['w2'] = Map.of(original);
        final gate = Completer<void>();
        final callables = FakeReviewCallables(controlled.docs);
        bool failNextUndo = undoFails;
        final reviewing = ReviewBatchBloc(
          ReviewBatchRepository.withCaller(controlled, (_, _) async => {}),
          AdminModerationRepository.withCaller(controlled, (name, data) async {
            if (name == 'undoWallRejection') {
              await gate.future;
              if (failNextUndo) {
                failNextUndo = false;
                throw StateError('undo offline');
              }
            }
            return callables.call(name, data);
          }),
        );
        addTearDown(reviewing.close);
        reviewing.add(const ReviewBatchLoadRequested());
        await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
        reviewing.add(const ReviewBatchSwipeRejected());
        await settle(reviewing);
        final originalEntry = reviewing.state.undoStack.single;
        expect(reviewing.state.currentWall?.id, 'w2');
        reviewing.add(const ReviewBatchUndoRequested());
        reviewing.add(const ReviewBatchSwipeApproved());
        await pumpEventQueue();
        expect(reviewing.state.currentWall?.id, 'w2');
        gate.complete();
        await settle(reviewing);
        expect(reviewing.state.currentWall?.id, undoFails ? 'w2' : 'w1');
        expect(reviewing.state.totalPending, undoFails ? 1 : 2);
        expect(reviewing.state.errorMessage, contains('Failed to approve'));

        if (undoFails) {
          expect(reviewing.state.undoStack, [same(originalEntry)]);
          reviewing.add(const ReviewBatchUndoRequested());
          await settle(reviewing);
          expect(reviewing.state.currentWall?.id, 'w1');
          expect(client.docs[FirebaseCollections.walls], contains('w1'));
          expect(reviewing.state.undoCount, 1);
        }
      },
    );
  }

  test('a newer swipe discards the failed Undo retry only after it succeeds', () async {
    final undoGate = Completer<void>();
    final approveGate = Completer<void>();
    final controlled = _ControlledUpdateClient(docs: client.docs, beforeWrite: (_, _, _) => approveGate.future)
      ..onQuery = client.onQuery;
    final callables = FakeReviewCallables(controlled.docs);
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (_, _) async => {}),
      AdminModerationRepository.withCaller(controlled, (name, data) async {
        if (name != 'undoWallRejection') return callables.call(name, data);
        await undoGate.future;
        await callables.call(name, data);
        throw FirebaseFunctionsException(code: 'unavailable', message: 'response lost');
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected());
    await settle(reviewing);
    final originalEntry = reviewing.state.undoStack.single;
    reviewing.add(const ReviewBatchUndoRequested());
    reviewing.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();
    undoGate.complete();
    await reviewing.stream.firstWhere((s) => s.errorMessage?.contains('response lost') ?? false);
    expect(reviewing.state.undoStack, contains(same(originalEntry)));

    approveGate.complete();
    await settle(reviewing);
    expect(reviewing.state.undoStack.single.action, ReviewAction.approve);
  });

  test('undoing a failed newer swipe keeps the unresolved rejection retry', () async {
    final callables = FakeReviewCallables(client.docs)..loseNextRejectResponse = true;
    final rejectGate = Completer<void>();
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        if (name == 'rejectWallForReview') await rejectGate.future;
        return callables.call(name, data);
      }),
    );
    addTearDown(reviewing.close);
    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    reviewing.add(const ReviewBatchSwipeRejected());
    reviewing.add(const ReviewBatchUndoRequested());
    reviewing.add(const ReviewBatchSwipeApproved());
    reviewing.add(const ReviewBatchUndoRequested());
    await pumpEventQueue();
    final rejection = reviewing.state.undoStack.first;
    expect(rejection.action, ReviewAction.reject);
    client.docReadError = StateError('server read unavailable');
    rejectGate.complete();
    await settle(reviewing);

    expect(client.docs[FirebaseCollections.walls], isNot(contains('w1')));
    expect(reviewing.state.currentWall, isNull);
    expect(reviewing.state.undoStack, [same(rejection)]);
    expect(reviewing.state.canUndo, isTrue);
    expect(reviewing.state.undoCount, 0);

    client.docReadError = null;
    reviewing.add(const ReviewBatchUndoRequested());
    await settle(reviewing);
    expect(client.docs[FirebaseCollections.walls], contains('w1'));
    expect(reviewing.state.currentWall?.id, 'w1');
    expect(reviewing.state.undoCount, 1);
  });

  for (final fails in [true, false]) {
    test(
      'next batch waits for the last swipe and ${fails ? 'restores its failed card' : 'continues after success'}',
      () async {
        final gate = Completer<void>();
        int nextPageAttempts = 0;
        final controlled = _ControlledUpdateClient(docs: client.docs, beforeWrite: (_, _, _) => gate.future)
          ..onQuery = (spec) {
            if (spec.startAfterDocId == 'w1') {
              nextPageAttempts++;
              if (fails) throw StateError('next page unavailable');
              return [(id: 'w2', data: Map<String, dynamic>.of(original))];
            }
            return [(id: 'w1', data: Map<String, dynamic>.of(original))];
          };
        final reviewing = ReviewBatchBloc(
          ReviewBatchRepository.withCaller(controlled, (_, _) async => {}),
          AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
        );
        addTearDown(reviewing.close);
        reviewing.add(const ReviewBatchLoadRequested());
        await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
        reviewing.add(const ReviewBatchSwipeApproved());
        reviewing.add(const ReviewBatchNextBatchRequested());
        await pumpEventQueue();
        expect(reviewing.state.currentWall, isNull);
        expect(nextPageAttempts, 0);
        if (fails) {
          gate.completeError(StateError('approval offline'));
        } else {
          gate.complete();
        }
        await settle(reviewing);
        expect(nextPageAttempts, fails ? 0 : 1);
        expect(reviewing.state.currentWall?.id, fails ? 'w1' : 'w2');
        if (fails) expect(reviewing.state.errorMessage, contains('approval offline'));
      },
    );
  }

  for (final prewarmFinishesFirst in [true, false]) {
    test('categorization evicts ${prewarmFinishesFirst ? 'cached' : 'in-flight'} wall revisions', () async {
      client.docs[FirebaseCollections.walls]!['w1']!['category'] = 'General';
      final callables = FakeReviewCallables(client.docs);
      final categorizeGate = Completer<void>();
      final prewarmGate = Completer<void>();
      final reviewing = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(client, (_, _) async {
          await categorizeGate.future;
          client.docs[FirebaseCollections.walls]!['w1']!['category'] = 'Nature';
          return {'category': 'Nature'};
        }),
        AdminModerationRepository.withCaller(client, (name, data) async {
          final result = await callables.call(name, data);
          if (name == 'getWallResubmissionContext') await prewarmGate.future;
          return result;
        }),
      );
      addTearDown(reviewing.close);
      reviewing.add(const ReviewBatchLoadRequested());
      await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
      await pumpEventQueue();
      if (prewarmFinishesFirst) {
        prewarmGate.complete();
        await pumpEventQueue();
      }
      categorizeGate.complete();
      await pumpEventQueue();
      if (!prewarmFinishesFirst) prewarmGate.complete();
      await pumpEventQueue();
      reviewing.add(const ReviewBatchSwipeRejected());
      await settle(reviewing);
      expect(callables.requests.where((r) => r.name == 'rejectWallForReview'), hasLength(1));
      expect(client.docs[FirebaseCollections.rejectedWalls]!['w1']!['category'], 'Nature');
    });
  }

  test('the last unprocessed wall is not skipped and an exhausted batch loads the next page', () async {
    await loaded();
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.currentWall?.id, 'w1');
    bloc.add(const ReviewBatchSwipeApproved());
    await bloc.drainPendingOperations();
    await pumpEventQueue();
    client.docs[FirebaseCollections.walls]!['w2'] = Map<String, dynamic>.of(original);
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.currentWall?.id, 'w2');
    expect(bloc.state.currentIndex, 0);
    expect(bloc.state.undoStack, isEmpty);
    bloc.add(const ReviewBatchSwipeApproved());
    await bloc.drainPendingOperations();
    await pumpEventQueue();
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.walls, isEmpty);
    expect(bloc.state.totalPending, 0);
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.status, ReviewBatchStatus.loaded);
  });

  test(
    'warm seed opens immediately from cachedPendingWalls, filters ineligible walls, and enriches in background',
    () async {
      final List<String> callableLog = <String>[];
      final Completer<void> countGate = Completer<void>();
      final Completer<void> categorizeGate = Completer<void>();

      final Map<String, dynamic> uncategorized = <String, dynamic>{...original, 'category': 'General'};
      final Map<String, dynamic> inDrop = <String, dynamic>{...original, 'dropWeek': '2026-W10'};
      final Map<String, dynamic> scheduled = <String, dynamic>{
        ...original,
        'releaseAt': DateTime.now().toUtc().add(const Duration(days: 2)),
        'releaseApprovedAt': DateTime.now().toUtc(),
      };
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'w1': Map<String, dynamic>.of(uncategorized),
        'w2': Map<String, dynamic>.of(original),
        'w_drop': inDrop,
        'w_sched': scheduled,
      };

      final FakeReviewCallables fakeCallables = FakeReviewCallables(client.docs);
      final AdminModerationRepository moderation = AdminModerationRepository.withCaller(client, (name, data) {
        callableLog.add(name);
        return fakeCallables.call(name, data);
      });

      // Populate cachedPendingWalls via watchPendingWalls().
      final StreamSubscription<List<FirestoreDocument>> sub = moderation.watchPendingWalls().listen((_) {});
      addTearDown(sub.cancel);
      client.pendingWallUpdates.add(<FakeDocRow>[
        (id: 'w1', data: Map<String, dynamic>.of(uncategorized)),
        (id: 'w2', data: Map<String, dynamic>.of(original)),
        (id: 'w_drop', data: inDrop),
        (id: 'w_sched', data: scheduled),
      ]);
      await pumpEventQueue();

      // Hold pending count RPC open so we can verify seed-adjusted count after an optimistic swipe.
      final _AsyncCountClient asyncCountClient = _AsyncCountClient(
        docs: client.docs,
        countFuture: () async {
          await countGate.future;
          return <FakeDocRow>[for (int i = 0; i < 10; i++) (id: 'p$i', data: Map<String, dynamic>.of(original))];
        },
      );
      final ReviewBatchRepository delayedCountRepo = ReviewBatchRepository.withCaller(asyncCountClient, (
        name,
        data,
      ) async {
        callableLog.add('$name:${data['wallId']}');
        await categorizeGate.future;
        return <String, Object?>{'category': 'Abstract'};
      });

      final ReviewBatchBloc warmBloc = ReviewBatchBloc(delayedCountRepo, moderation);
      addTearDown(warmBloc.close);

      warmBloc.add(const ReviewBatchLoadRequested());
      final ReviewBatchState seededState = await warmBloc.stream.first;

      // Warm seed emitted loaded immediately without any loading state or pending_walls query!
      expect(seededState.status, ReviewBatchStatus.loaded);
      expect(seededState.isBusy, isFalse);
      expect(seededState.walls.map((w) => w.id), <String>['w1', 'w2']);
      expect(seededState.totalPending, 2);
      expect(asyncCountClient.querySpecs.where((s) => s.sourceTag == 'review_batch.pending_walls'), isEmpty);

      // Swipe approve w1 BEFORE the background count finishes.
      warmBloc.add(const ReviewBatchSwipeApproved());
      await pumpEventQueue();
      expect(warmBloc.state.currentIndex, 1);
      expect(warmBloc.state.totalPending, 1);

      // Authoritative count returns 10 -> adjusted for the 1 swipe already taken => 9.
      countGate.complete();
      await pumpEventQueue();
      expect(warmBloc.state.totalPending, 9);

      // Background categorization patches w1's category in-place without refetching.
      categorizeGate.complete();
      await pumpEventQueue();
      expect(warmBloc.state.walls.first.payload['category'], 'Abstract');
      expect(callableLog, contains('getWallResubmissionContext'));
      expect(callableLog, contains('categorizeWallpaper:w1'));

      // Rejecting w2 uses prewarmed review context without a second getWallResubmissionContext RPC!
      final int contextCallsBeforeReject = callableLog.where((c) => c == 'getWallResubmissionContext').length;
      warmBloc.add(const ReviewBatchSwipeRejected(reason: 'blurry'));
      await warmBloc.drainPendingOperations();
      await pumpEventQueue();
      expect(callableLog.where((c) => c == 'getWallResubmissionContext').length, contextCallsBeforeReject);
      expect(client.docs[FirebaseCollections.rejectedWalls], contains('w2'));
    },
  );

  test('cold load emits loaded immediately without awaiting categorizeWalls or double-fetching', () async {
    final Completer<void> categorizeGate = Completer<void>();
    client.docs[FirebaseCollections.walls]!['w1'] = <String, dynamic>{...original, 'category': 'General'};

    final ReviewBatchBloc coldBloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (name, data) async {
        await categorizeGate.future;
        return <String, Object?>{'category': 'Minimal'};
      }),
      AdminModerationRepository.withCaller(client, FakeReviewCallables(client.docs).call),
    );
    addTearDown(coldBloc.close);

    coldBloc.add(const ReviewBatchLoadRequested());
    final ReviewBatchState firstLoaded = await coldBloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    expect(firstLoaded.currentWall?.id, 'w1');
    expect(firstLoaded.currentWall?.payload['category'], 'General');
    expect(firstLoaded.isBusy, isFalse);
    expect(client.querySpecs.where((spec) => spec.sourceTag == 'review_batch.pending_walls'), hasLength(1));

    categorizeGate.complete();
    final ReviewBatchState categorized = await coldBloc.stream.firstWhere(
      (s) => s.currentWall?.payload['category'] == 'Minimal',
    );
    expect(categorized.currentWall?.payload['category'], 'Minimal');
    expect(client.querySpecs.where((spec) => spec.sourceTag == 'review_batch.pending_walls'), hasLength(1));
  });

  test('seamless background prefetch appends next batch when <= 5 walls remain', () async {
    client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      for (int i = 0; i < 25; i++) 'w$i': Map<String, dynamic>.of(original),
    };
    client.onQuery = (spec) {
      final rows = <FakeDocRow>[
        for (final entry in client.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];
      if (spec.sourceTag == 'review_batch.pending_count') return rows;
      final int start = spec.startAfterDocId == null ? 0 : rows.indexWhere((row) => row.id == spec.startAfterDocId) + 1;
      return rows.skip(start).take(spec.limit ?? rows.length).toList();
    };

    await loaded();
    expect(bloc.state.walls.length, 20);

    // Skip 14 walls -> 6 remaining (above threshold), no prefetch yet.
    for (int i = 0; i < 14; i++) {
      bloc.add(const ReviewBatchSwipeSkipped());
    }
    await pumpEventQueue();
    expect(bloc.state.walls.length, 20);

    // Skip 15th wall -> 5 remaining -> background prefetch appends w20..w24 seamlessly!
    bloc.add(const ReviewBatchSwipeSkipped());
    await pumpEventQueue();
    expect(bloc.state.walls.length, 25);
    expect(bloc.state.walls.last.id, 'w24');

    // Can swipe continuously through the remaining 10 walls without ever hitting Batch Complete early.
    for (int i = 15; i < 25; i++) {
      expect(bloc.state.currentWall?.id, 'w$i');
      bloc.add(const ReviewBatchSwipeSkipped());
      await pumpEventQueue();
    }
    expect(bloc.state.hasMoreWalls, isFalse);
  });

  test('live verification updates the fetched swipe snapshot without reloading the batch', () async {
    Map<String, dynamic> liveRecord(FirestoreDocument? wall) {
      final Object? rawLive = wall?.data()['live'];
      return rawLive is Map<String, dynamic> ? rawLive : <String, dynamic>{};
    }

    final Map<String, dynamic> unverifiedLive = <String, dynamic>{
      'review': false,
      'kind': 'live',
      'live': <String, dynamic>{'video': 'https://example.com/video.mp4'},
      'email': 'uploader@example.com',
      'title': 'Sunset',
      'category': 'Nature',
      'collections': <String>['nature'],
      'wallpaper_thumb': 'https://example.com/t.jpg',
      'createdAt': DateTime.utc(2026, 1, 2),
    };
    client.docs[FirebaseCollections.walls]!['w1'] = Map<String, dynamic>.of(unverifiedLive);

    await loaded();
    expect(liveRecord(bloc.state.currentWall)['verified'], isNull);

    bloc.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();
    expect(bloc.state.currentIndex, 0);
    expect(client.docs[FirebaseCollections.walls]!['w1']!['review'], isFalse);

    client.pendingWallUpdates.add(<FakeDocRow>[
      (
        id: 'w1',
        data: <String, dynamic>{
          ...unverifiedLive,
          'live': <String, dynamic>{
            'video': 'https://example.com/video.mp4',
            'verified': true,
            'durationMs': 1000,
            'width': 100,
            'height': 100,
          },
        },
      ),
    ]);
    final state = await bloc.stream.firstWhere((s) => liveRecord(s.currentWall)['verified'] == true);

    expect(liveRecord(state.currentWall)['verified'], isTrue);
    expect(state.currentIndex, 0);
    expect(client.querySpecs.where((spec) => spec.sourceTag == 'review_batch.pending_walls'), hasLength(1));

    bloc.add(const ReviewBatchSwipeApproved());
    await bloc.stream.firstWhere((s) => s.currentIndex == 1);
    await bloc.drainPendingOperations();
    expect(client.docs[FirebaseCollections.walls]!['w1']!['review'], isTrue);
  });

  test('distinct walls approve optimistically and commit concurrently without blocking rapid swipes', () async {
    final Completer<void> w1Gate = Completer<void>();
    final Completer<void> w2Gate = Completer<void>();
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{
          'w1': Map<String, dynamic>.of(original),
          'w2': Map<String, dynamic>.of(original),
          'w3': Map<String, dynamic>.of(original),
        },
      },
      beforeWrite: (_, id, _) => id == 'w1' ? w1Gate.future : (id == 'w2' ? w2Gate.future : Future<void>.value()),
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    // Swipe w1 and w2 back-to-back while both network commits stay pending.
    reviewing.add(const ReviewBatchSwipeApproved());
    reviewing.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();

    expect(reviewing.state.isBusy, isFalse);
    expect(reviewing.state.currentIndex, 2);
    expect(reviewing.state.currentWall?.id, 'w3');
    expect(reviewing.state.totalPending, 1);
    expect(reviewing.state.undoStack.map((a) => a.wall.id), <String>['w1', 'w2']);
    expect(controlled.started, <String>['w1', 'w2']);

    w2Gate.complete();
    w1Gate.complete();
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(controlled.docs[FirebaseCollections.walls]!['w1']!['review'], isTrue);
    expect(controlled.docs[FirebaseCollections.walls]!['w2']!['review'], isTrue);
    expect(controlled.docs[FirebaseCollections.walls]!['w3']!['review'], isFalse);
  });

  test('failed background approve rolls back the just-swiped wall and keeps queue usable', () async {
    final Completer<void> gate = Completer<void>();
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{
          'w1': Map<String, dynamic>.of(original),
          'w2': Map<String, dynamic>.of(original),
        },
      },
      beforeWrite: (_, _, _) => gate.future,
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    reviewing.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();
    expect(reviewing.state.currentIndex, 1);
    expect(reviewing.state.totalPending, 1);

    gate.completeError(StateError('offline'));
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(reviewing.state.status, ReviewBatchStatus.error);
    expect(reviewing.state.errorMessage, contains('Failed to approve'));
    expect(reviewing.state.isBusy, isFalse);
    expect(reviewing.state.currentIndex, 0);
    expect(reviewing.state.currentWall?.id, 'w1');
    expect(reviewing.state.undoStack, isEmpty);
    expect(reviewing.state.totalPending, 2);

    // Queue remains immediately usable after rollback.
    reviewing.add(const ReviewBatchSwipeSkipped());
    await pumpEventQueue();
    expect(reviewing.state.currentIndex, 1);
    expect(reviewing.state.currentWall?.id, 'w2');
  });

  test('failed earlier approve re-inserts the wall at currentIndex when admin already swiped ahead', () async {
    final Completer<void> w1Gate = Completer<void>();
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{
          'w1': Map<String, dynamic>.of(original),
          'w2': Map<String, dynamic>.of(original),
          'w3': Map<String, dynamic>.of(original),
        },
      },
      beforeWrite: (_, id, _) => id == 'w1' ? w1Gate.future : Future<void>.value(),
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    reviewing.add(const ReviewBatchSwipeApproved()); // w1 (held)
    reviewing.add(const ReviewBatchSwipeApproved()); // w2 (succeeds)
    await pumpEventQueue();
    expect(reviewing.state.currentWall?.id, 'w3');
    expect(reviewing.state.totalPending, 1);

    w1Gate.completeError(StateError('network-timeout'));
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(reviewing.state.status, ReviewBatchStatus.error);
    expect(reviewing.state.currentWall?.id, 'w1');
    expect(reviewing.state.walls.map((w) => w.id), <String>['w2', 'w1', 'w3']);
    expect(reviewing.state.undoStack.map((a) => a.wall.id), <String>['w2']);
    expect(reviewing.state.totalPending, 2);
  });

  test('optimistic undo while forward approve is in-flight chains server undo after forward succeeds', () async {
    final Completer<void> approveGate = Completer<void>();
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
      },
      beforeWrite: (_, _, sourceTag) =>
          sourceTag == 'admin_review.approve_wall' ? approveGate.future : Future<void>.value(),
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    reviewing.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();
    expect(reviewing.state.currentIndex, 1);

    // Undo immediately while approve is still in-flight!
    reviewing.add(const ReviewBatchUndoRequested());
    await pumpEventQueue();
    expect(reviewing.state.currentIndex, 0);
    expect(reviewing.state.undoCount, 0);
    expect(reviewing.state.totalPending, 1);
    expect(controlled.startedEvents.map((e) => e.sourceTag), <String>['admin_review.approve_wall']);

    approveGate.complete();
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(controlled.completedEvents.map((e) => e.sourceTag), <String>[
      'admin_review.approve_wall',
      'admin_review.undo_approve_wall',
    ]);
    expect(controlled.docs[FirebaseCollections.walls]!['w1']!['review'], isFalse);
    expect(reviewing.state.undoCount, 1);
    expect(reviewing.state.status, ReviewBatchStatus.loaded);
  });

  test('optimistic undo skips server undo cleanly when the in-flight forward approve fails', () async {
    final Completer<void> approveGate = Completer<void>();
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
      },
      beforeWrite: (_, _, sourceTag) =>
          sourceTag == 'admin_review.approve_wall' ? approveGate.future : Future<void>.value(),
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    reviewing.add(const ReviewBatchSwipeApproved());
    await pumpEventQueue();
    reviewing.add(const ReviewBatchUndoRequested());
    await pumpEventQueue();
    expect(reviewing.state.currentIndex, 0);

    // Forward approve fails -> chained undo must NOT hit the server and must NOT emit an error.
    approveGate.completeError(StateError('offline'));
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(controlled.startedEvents.map((e) => e.sourceTag), <String>['admin_review.approve_wall']);
    expect(reviewing.state.status, ReviewBatchStatus.loaded);
    expect(reviewing.state.errorMessage, isNull);
    expect(reviewing.state.currentIndex, 0);
    expect(reviewing.state.totalPending, 1);
  });

  test('chained server undo failure reports error state to the admin', () async {
    final controlled = _ControlledUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
      },
      beforeWrite: (_, _, sourceTag) => sourceTag == 'admin_review.undo_approve_wall'
          ? Future<void>.error(StateError('undo-denied'))
          : Future<void>.value(),
    );
    controlled.onQuery = (spec) => <FakeDocRow>[
      for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
        if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
    ];
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
    );
    addTearDown(reviewing.close);

    reviewing.add(const ReviewBatchLoadRequested());
    await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    reviewing.add(const ReviewBatchSwipeApproved());
    reviewing.add(const ReviewBatchUndoRequested());
    await reviewing.drainPendingOperations();
    await pumpEventQueue();

    expect(reviewing.state.status, ReviewBatchStatus.error);
    expect(reviewing.state.errorMessage, contains('Failed to undo'));
  });

  test(
    'depth override followed by approve, undo, and reject on the same wall execute strictly in FIFO order',
    () async {
      final Completer<void> depthGate = Completer<void>();
      final List<String> order = <String>[];
      final controlled = _ControlledUpdateClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
        },
        beforeWrite: (_, _, sourceTag) async {
          order.add(sourceTag);
          if (sourceTag == 'admin_review.set_depth_tier') {
            await depthGate.future;
          }
        },
      );
      controlled.onQuery = (spec) => <FakeDocRow>[
        for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];
      final FakeReviewCallables fakeCallables = FakeReviewCallables(controlled.docs);
      final reviewing = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
        AdminModerationRepository.withCaller(controlled, (name, data) {
          if (name == 'rejectWallForReview') order.add('rejectWallForReview');
          return fakeCallables.call(name, data);
        }),
      );
      addTearDown(reviewing.close);

      reviewing.add(const ReviewBatchLoadRequested());
      await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

      reviewing.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      reviewing.add(const ReviewBatchSwipeApproved());
      reviewing.add(const ReviewBatchUndoRequested());
      reviewing.add(const ReviewBatchSwipeRejected(reason: 'duplicate'));
      await pumpEventQueue();

      // Only the first op in the per-wall FIFO chain has started while depthGate is held.
      expect(order, <String>['admin_review.set_depth_tier']);
      expect(reviewing.state.currentIndex, 1);

      depthGate.complete();
      await reviewing.drainPendingOperations();
      await pumpEventQueue();

      expect(order, <String>[
        'admin_review.set_depth_tier',
        'admin_review.approve_wall',
        'admin_review.undo_approve_wall',
        'rejectWallForReview',
      ]);
      expect(controlled.docs[FirebaseCollections.walls], isNot(contains('w1')));
      expect(controlled.docs[FirebaseCollections.rejectedWalls], contains('w1'));
    },
  );

  for (final undo in [false, true]) {
    test('closing the bloc reports a late ${undo ? 'undo' : 'swipe'} failure globally', () async {
      final Completer<void> gate = Completer<void>();
      const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
      final toasts = <Object?>[];
      final messenger = binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(toastChannel, (call) async {
        if (call.method == 'showToast') toasts.add((call.arguments as Map)['msg']);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));
      InMemoryLogSink.instance.clear();
      final controlled = _ControlledUpdateClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
        },
        beforeWrite: (_, _, source) =>
            !undo || source == 'admin_review.undo_approve_wall' ? gate.future : Future<void>.value(),
      );
      controlled.onQuery = (spec) => <FakeDocRow>[
        for (final entry in controlled.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];
      final reviewing = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
        AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
      );

      reviewing.add(const ReviewBatchLoadRequested());
      await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
      reviewing.add(const ReviewBatchSwipeApproved());
      await pumpEventQueue();
      if (undo) {
        await settle(reviewing);
        reviewing.add(const ReviewBatchUndoRequested());
        await pumpEventQueue();
      }

      await reviewing.close();
      gate.completeError(StateError('late-failure'));
      await settle(reviewing);
      expect(toasts, ['Could not complete this review action. Try again.']);
      expect(InMemoryLogSink.instance.records.map((record) => record.message), contains(contains('late-failure')));
    });
  }

  test('a full skipped batch continues after its cursor, including an empty final page', () async {
    client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      for (int i = 0; i < 21; i++) 'w$i': Map<String, dynamic>.of(original),
    };
    client.onQuery = (spec) {
      final rows = <FakeDocRow>[
        for (final entry in client.docs[FirebaseCollections.walls]!.entries)
          (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];
      final int start = spec.startAfterDocId == null ? 0 : rows.indexWhere((row) => row.id == spec.startAfterDocId) + 1;
      return rows.skip(start).take(spec.limit ?? rows.length).toList();
    };
    await loaded();
    expect(bloc.state.walls.length, 20);
    for (int i = 0; i < 20; i++) {
      bloc.add(const ReviewBatchSwipeSkipped());
      await pumpEventQueue();
    }
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.currentWall?.id, 'w20');
    expect(
      client.querySpecs.where((spec) => spec.sourceTag == 'review_batch.pending_walls').last.startAfterDocId,
      'w19',
    );
    expect(bloc.state.totalPending, 21);
    bloc.add(const ReviewBatchSwipeSkipped());
    await pumpEventQueue();
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.walls, isEmpty);
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(
      client.querySpecs.where((spec) => spec.sourceTag == 'review_batch.pending_walls').last.startAfterDocId,
      'w20',
    );
    expect(bloc.state.walls, isEmpty);
  });

  test('a failed next-page batch fetch cannot advance past an unseen page', () async {
    await loaded();
    bloc.add(const ReviewBatchSwipeSkipped());
    await pumpEventQueue();
    bool failBatch = true;
    client.onQuery = (spec) {
      if (spec.sourceTag == 'review_batch.pending_walls' && failBatch) {
        failBatch = false;
        throw StateError('batch unavailable');
      }
      return <FakeDocRow>[(id: spec.startAfterDocId == 'w2' ? 'w3' : 'w2', data: Map<String, dynamic>.of(original))];
    };
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.status, ReviewBatchStatus.error);
    bloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(bloc.state.currentWall?.id, 'w2');
  });

  test('next batch emits loaded in parallel without blocking on slow or failing pending count', () async {
    final Completer<void> countGate = Completer<void>();
    bool failNextCount = false;
    final _AsyncCountClient asyncClient = _AsyncCountClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{
          'w1': Map<String, dynamic>.of(original),
          'w2': Map<String, dynamic>.of(original),
          'w3': Map<String, dynamic>.of(original),
        },
      },
      countFuture: () async {
        await countGate.future;
        if (failNextCount) throw StateError('count unavailable');
        return <FakeDocRow>[for (int i = 0; i < 12; i++) (id: 'p$i', data: Map<String, dynamic>.of(original))];
      },
    );
    asyncClient.onQuery = (spec) {
      if (spec.startAfterDocId == null) {
        return <FakeDocRow>[(id: 'w1', data: Map<String, dynamic>.of(original))];
      }
      return <FakeDocRow>[
        (id: 'w2', data: Map<String, dynamic>.of(original)),
        (id: 'w3', data: Map<String, dynamic>.of(original)),
      ];
    };

    final ReviewBatchBloc parallelBloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(asyncClient, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(asyncClient, FakeReviewCallables(asyncClient.docs).call),
    );
    addTearDown(parallelBloc.close);

    parallelBloc.add(const ReviewBatchLoadRequested());
    await parallelBloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    parallelBloc.add(const ReviewBatchSwipeSkipped());
    await pumpEventQueue();
    expect(parallelBloc.state.hasMoreWalls, isFalse);

    // Next batch resolves immediately while countGate is still pending.
    parallelBloc.add(const ReviewBatchNextBatchRequested());
    final ReviewBatchState nextLoaded = await parallelBloc.stream.firstWhere(
      (s) => s.status == ReviewBatchStatus.loaded && s.currentWall?.id == 'w2',
    );
    expect(nextLoaded.isBusy, isFalse);
    expect(nextLoaded.walls.map((w) => w.id), <String>['w2', 'w3']);
    expect(nextLoaded.totalPending, 2);

    // Swipe w2 before the background count returns; late count 12 adjusts to 11.
    parallelBloc.add(const ReviewBatchSwipeApproved(wallId: 'w2'));
    await pumpEventQueue();
    expect(parallelBloc.state.totalPending, 1);

    countGate.complete();
    await parallelBloc.drainPendingOperations();
    await pumpEventQueue();
    expect(parallelBloc.state.totalPending, 11);

    // A failing count on a subsequent next-batch still emits loaded cleanly.
    failNextCount = true;
    parallelBloc.add(const ReviewBatchSwipeSkipped(wallId: 'w3'));
    await pumpEventQueue();
    parallelBloc.add(const ReviewBatchNextBatchRequested());
    await pumpEventQueue();
    expect(parallelBloc.state.status, ReviewBatchStatus.loaded);
    expect(parallelBloc.state.currentWall?.id, 'w2');
  });

  test('swipe, reserve, and skip events with a stale wallId are ignored without acting on the wrong wall', () async {
    final Map<String, dynamic> studioWall = <String, dynamic>{...original, 'origin': 'studio'};
    client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      'w1': Map<String, dynamic>.of(studioWall),
      'w2': Map<String, dynamic>.of(studioWall),
    };
    await loaded();
    expect(bloc.state.currentWall?.id, 'w1');

    // Mismatched wallIds are ignored for all four action events.
    bloc.add(const ReviewBatchSwipeApproved(wallId: 'w2'));
    bloc.add(const ReviewBatchSwipeRejected(reason: 'wrong', wallId: 'w2'));
    bloc.add(const ReviewBatchSwipeReserved(wallId: 'w2'));
    bloc.add(const ReviewBatchSwipeSkipped(wallId: 'w2'));
    await pumpEventQueue();
    expect(bloc.state.currentIndex, 0);
    expect(bloc.state.currentWall?.id, 'w1');
    expect(bloc.state.undoStack, isEmpty);

    // Duplicate same-frame events targeting w1 only act on w1 once and never touch w2.
    bloc.add(const ReviewBatchSwipeApproved(wallId: 'w1'));
    bloc.add(const ReviewBatchSwipeApproved(wallId: 'w1'));
    await bloc.drainPendingOperations();
    await pumpEventQueue();

    expect(bloc.state.currentIndex, 1);
    expect(bloc.state.currentWall?.id, 'w2');
    expect(client.docs[FirebaseCollections.walls]!['w1']!['review'], isTrue);
    expect(client.docs[FirebaseCollections.walls]!['w2']!['review'], isFalse);
  });

  test('failed optimistic undo rolls back zombie card, re-advances queue, and restores pending count', () async {
    final Completer<void> countGate = Completer<void>();
    final _AsyncCountClient asyncClient = _AsyncCountClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{
          'w1': Map<String, dynamic>.of(original),
          'w2': Map<String, dynamic>.of(original),
        },
      },
      countFuture: () async {
        await countGate.future;
        return <FakeDocRow>[for (int i = 0; i < 10; i++) (id: 'p$i', data: Map<String, dynamic>.of(original))];
      },
    );
    asyncClient.onQuery = (spec) => <FakeDocRow>[
      for (final MapEntry<String, Map<String, dynamic>> e in asyncClient.docs[FirebaseCollections.walls]!.entries)
        if (e.value['review'] == false) (id: e.key, data: Map<String, dynamic>.of(e.value)),
    ];
    final FakeReviewCallables fakeCallables = FakeReviewCallables(asyncClient.docs);
    final ReviewBatchBloc undoBloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(asyncClient, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(asyncClient, (String name, Map<String, Object?> data) {
        if (name == 'undoWallRejection') {
          return Future<Object?>.error(StateError('wall-undo-conflict'));
        }
        return fakeCallables.call(name, data);
      }),
    );
    addTearDown(undoBloc.close);

    undoBloc.add(const ReviewBatchLoadRequested());
    await undoBloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    expect(undoBloc.state.currentWall?.id, 'w1');
    expect(undoBloc.state.totalPending, 2);

    // Reject w1 (deletes walls/w1 on server), advance to w2.
    undoBloc.add(const ReviewBatchSwipeRejected(reason: 'blurry', wallId: 'w1'));
    await undoBloc.drainPendingOperations();
    await pumpEventQueue();
    expect(undoBloc.state.currentIndex, 1);
    expect(undoBloc.state.currentWall?.id, 'w2');
    expect(undoBloc.state.totalPending, 1);
    expect(asyncClient.docs[FirebaseCollections.walls], isNot(contains('w1')));

    // Undo w1 -> optimistically returns to w1, then undoWallRejection fails.
    undoBloc.add(const ReviewBatchUndoRequested());
    await undoBloc.drainPendingOperations();
    await pumpEventQueue();

    // Deleted w1 must NOT stay on screen as a zombie card; queue advances back to w2.
    expect(undoBloc.state.status, ReviewBatchStatus.error);
    expect(undoBloc.state.errorMessage, contains('Failed to undo'));
    expect(undoBloc.state.currentIndex, 1);
    expect(undoBloc.state.currentWall?.id, 'w2');
    expect(undoBloc.state.totalPending, 1);

    // Late authoritative count of 10 adjusts by -1 (w1 is still rejected on server) -> 9.
    countGate.complete();
    await pumpEventQueue();
    expect(undoBloc.state.totalPending, 9);
  });

  test('closing bloc cancels queued background categorization RPCs', () async {
    final Map<String, Completer<Object?>> gates = <String, Completer<Object?>>{};
    final List<String> categorizedIds = <String>[];
    client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      for (int i = 0; i < 8; i++) 'w$i': <String, dynamic>{...original, 'category': 'General'},
    };

    final ReviewBatchBloc closingBloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (String name, Map<String, Object?> data) {
        final String id = data['wallId']! as String;
        categorizedIds.add(id);
        return gates.putIfAbsent(id, Completer<Object?>.new).future;
      }),
      AdminModerationRepository.withCaller(client, FakeReviewCallables(client.docs).call),
    );

    closingBloc.add(const ReviewBatchLoadRequested());
    await closingBloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    await pumpEventQueue();

    // Max concurrency 4 starts only the first 4 walls.
    expect(categorizedIds, hasLength(4));

    // Close the bloc while the first 4 are still in-flight, then resolve them.
    await closingBloc.close();
    for (final Completer<Object?> gate in gates.values) {
      gate.complete(<String, Object?>{'category': 'Abstract'});
    }
    await pumpEventQueue();

    // The remaining 4 walls must never fire categorizeWallpaper after close.
    expect(categorizedIds, hasLength(4));
  });

  test('prefetch deduplicates prewarmReviewContexts so already-prewarmed walls are not re-fetched', () async {
    final List<List<String>> prewarmedBatches = <List<String>>[];
    client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      for (int i = 0; i < 22; i++) 'w$i': Map<String, dynamic>.of(original),
    };
    client.onQuery = (spec) {
      final List<FakeDocRow> rows = <FakeDocRow>[
        for (final MapEntry<String, Map<String, dynamic>> entry in client.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];
      if (spec.sourceTag == 'review_batch.pending_count') return rows;
      final int start = spec.startAfterDocId == null ? 0 : rows.indexWhere((row) => row.id == spec.startAfterDocId) + 1;
      return rows.skip(start).take(spec.limit ?? rows.length).toList();
    };
    final FakeReviewCallables fakeCallables = FakeReviewCallables(client.docs);
    final ReviewBatchBloc dedupeBloc = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(client, (String name, Map<String, Object?> data) {
        if (name == 'getWallResubmissionContext') {
          final Object? ids = data['wallDocIds'];
          if (ids is List) {
            prewarmedBatches.add(ids.map((Object? e) => e.toString()).toList(growable: false));
          }
        }
        return fakeCallables.call(name, data);
      }),
    );
    addTearDown(dedupeBloc.close);

    dedupeBloc.add(const ReviewBatchLoadRequested());
    await dedupeBloc.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
    await pumpEventQueue();
    expect(prewarmedBatches, hasLength(1));
    expect(prewarmedBatches.first, hasLength(20));

    // Skip down to 5 remaining to trigger prefetch of w20..w21.
    for (int i = 0; i < 15; i++) {
      dedupeBloc.add(const ReviewBatchSwipeSkipped());
    }
    await pumpEventQueue();
    expect(prewarmedBatches, hasLength(2));
    expect(prewarmedBatches.last, <String>['w20', 'w21']);
  });

  test('undo of a reject restores the wall and drops the rejection record', () async {
    await loaded();
    bloc.add(const ReviewBatchSwipeRejected(reason: 'no'));
    await bloc.stream.firstWhere((s) => s.currentIndex == 1);
    await bloc.drainPendingOperations();

    expect(client.docs[FirebaseCollections.walls], isNot(contains('w1')));
    expect(client.docs[FirebaseCollections.rejectedWalls], contains('w1'));
    final int notificationsAfterReject = client.docs[FirebaseCollections.notifications]?.length ?? 0;

    bloc.add(const ReviewBatchUndoRequested());
    final state = await bloc.stream.firstWhere((s) => s.undoCount == 1);
    await bloc.drainPendingOperations();

    expect(state.currentIndex, 0);
    expect(client.docs[FirebaseCollections.walls]!['w1'], original);
    expect(client.docs[FirebaseCollections.rejectedWalls], isNot(contains('w1')));
    expect(client.docs[FirebaseCollections.notifications]?.length ?? 0, notificationsAfterReject);
  });

  test('undo of an approve returns the wall to review without a rejection', () async {
    await loaded();
    bloc.add(const ReviewBatchSwipeApproved());
    await bloc.stream.firstWhere((s) => s.currentIndex == 1);
    await bloc.drainPendingOperations();
    expect(client.docs[FirebaseCollections.walls]!['w1']!['review'], isTrue);
    final int notificationsAfterApprove = client.docs[FirebaseCollections.notifications]?.length ?? 0;

    bloc.add(const ReviewBatchUndoRequested());
    final state = await bloc.stream.firstWhere((s) => s.undoCount == 1);
    await bloc.drainPendingOperations();

    expect(state.currentIndex, 0);
    expect(client.docs[FirebaseCollections.walls]!['w1']!['review'], isFalse);
    expect(client.docs[FirebaseCollections.walls]!['w1']!['createdAt'], createdAt);
    expect(client.docs[FirebaseCollections.rejectedWalls] ?? const <String, Object?>{}, isEmpty);
    expect(client.docs[FirebaseCollections.notifications]?.length ?? 0, notificationsAfterApprove);
  });

  test('an admin depth pick shows on the card at once and is written to the wall', () async {
    await loaded();

    bloc.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
    final state = await bloc.stream.firstWhere((s) => s.currentWall?.payload['depth'] != null);

    expect(state.currentWall!.payload['depth'], <String, dynamic>{
      'tier': 'menu',
      'by': 'admin',
      'v': 1,
      'kind': null,
      'top': null,
    });
    expect(state.currentIndex, 0);
    await bloc.drainPendingOperations();
    await pumpEventQueue();
    final write = client.writes.singleWhere((w) => w.op == 'update');
    expect((write.collection, write.id), (FirebaseCollections.walls, 'w1'));
    expect(write.data, <String, dynamic>{
      'depth': <String, dynamic>{'tier': 'menu', 'by': 'admin', 'v': 1, 'kind': null, 'top': null},
    });
  });

  test('a failed depth write puts the card back and reports the error', () async {
    final rejecting = _RejectingUpdateClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.walls: <String, Map<String, dynamic>>{'w1': Map<String, dynamic>.of(original)},
      },
    );
    rejecting.onQuery = client.onQuery;
    final failing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(rejecting, (name, data) async => <String, Object?>{}),
      AdminModerationRepository.withCaller(rejecting, FakeReviewCallables(rejecting.docs).call),
    );
    addTearDown(failing.close);
    failing.add(const ReviewBatchLoadRequested());
    await failing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);

    failing.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
    final state = await failing.stream.firstWhere((s) => s.status == ReviewBatchStatus.error);

    expect(state.errorMessage, 'Failed to set Depth Effect: Bad state: permission-denied');
    expect(state.currentWall!.payload.containsKey('depth'), isFalse);
  });

  group('depth picks', () {
    Map<String, Map<String, Map<String, dynamic>>> twoWalls() => <String, Map<String, Map<String, dynamic>>>{
      FirebaseCollections.walls: <String, Map<String, dynamic>>{
        'w1': Map<String, dynamic>.of(original),
        'w2': Map<String, dynamic>.of(original),
      },
    };

    Future<ReviewBatchBloc> blocFor(_ControlledUpdateClient controlled) async {
      controlled.onQuery = (spec) => <FakeDocRow>[
        for (final MapEntry<String, Map<String, dynamic>> e
            in (controlled.docs[FirebaseCollections.walls] ?? const <String, Map<String, dynamic>>{}).entries)
          if (e.value['review'] == false) (id: e.key, data: Map<String, dynamic>.of(e.value)),
      ];
      final picking = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(controlled, (name, data) async => <String, Object?>{}),
        AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
      );
      addTearDown(picking.close);
      picking.add(const ReviewBatchLoadRequested());
      await picking.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
      return picking;
    }

    test('two quick picks on one wall reach the repository in order and the second one stays', () async {
      final Completer<void> firstWrite = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (call, _, _) => call == 0 ? firstWrite.future : Future<void>.value(),
      );
      final picking = await blocFor(controlled);

      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
      await pumpEventQueue();
      expect(controlled.started, <String>['w1']);

      firstWrite.complete();
      await picking.drainPendingOperations();
      await pumpEventQueue();

      expect(controlled.started, <String>['w1', 'w1']);
      expect(controlled.writes.map((w) => w.data), <Map<String, dynamic>>[
        <String, dynamic>{
          'depth': <String, dynamic>{'tier': 'menu', 'by': 'admin', 'v': 1, 'kind': null, 'top': null},
        },
        <String, dynamic>{'depth.tier': 'none', 'depth.by': 'admin'},
      ]);
      expect(wallDepthTier(picking.state.walls.first), WallDepthTier.none);
    });

    test('queued picks stay bound to wall A while skip advances immediately to wall B', () async {
      final Completer<void> firstWrite = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (call, _, _) => call == 0 ? firstWrite.future : Future<void>.value(),
      );
      final picking = await blocFor(controlled);

      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.auto));
      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
      picking.add(const ReviewBatchSwipeSkipped());
      await pumpEventQueue();
      expect(picking.state.currentWall!.id, 'w2');
      expect(picking.state.isBusy, isFalse);

      firstWrite.complete();
      await picking.drainPendingOperations();
      await pumpEventQueue();

      expect(controlled.started, <String>['w1', 'w1']);
      expect(wallDepthTier(picking.state.walls[0]), WallDepthTier.none);
      expect(picking.state.walls[1].payload.containsKey('depth'), isFalse);
      expect(picking.state.currentIndex, 1);
    });

    test(
      'a delayed depth write never locks isBusy and serializes before a subsequent approve on the same wall',
      () async {
        final gate = Completer<void>();
        final controlled = _ControlledUpdateClient(
          docs: twoWalls(),
          beforeWrite: (_, _, sourceTag) =>
              sourceTag == 'admin_review.set_depth_tier' ? gate.future : Future<void>.value(),
        );
        final picking = await blocFor(controlled);

        picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
        picking.add(const ReviewBatchSwipeApproved());
        await pumpEventQueue();

        expect(picking.state.isBusy, isFalse);
        expect(picking.state.currentIndex, 1);
        expect(picking.state.currentWall?.id, 'w2');
        expect(controlled.startedEvents.map((e) => e.sourceTag), <String>['admin_review.set_depth_tier']);

        gate.complete();
        await picking.drainPendingOperations();
        await pumpEventQueue();

        expect(controlled.completedEvents.map((e) => e.sourceTag), <String>[
          'admin_review.set_depth_tier',
          'admin_review.approve_wall',
        ]);
        expect(controlled.docs[FirebaseCollections.walls]!['w1']!['review'], isTrue);
      },
    );

    test('a superseded depth failure does not clobber a newer depth pick on the same wall', () async {
      final Completer<void> firstGate = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (call, _, _) => call == 0 ? firstGate.future : Future<void>.value(),
      );
      final picking = await blocFor(controlled);
      final errors = <String?>[];
      final sub = picking.stream.where((state) => state.status == ReviewBatchStatus.error).listen((state) {
        errors.add(state.errorMessage);
      });
      addTearDown(sub.cancel);

      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
      await pumpEventQueue();

      firstGate.completeError(StateError('transient'));
      await picking.drainPendingOperations();
      await pumpEventQueue();

      expect(wallDepthTier(picking.state.walls.first), WallDepthTier.none);
      expect(picking.state.status, ReviewBatchStatus.loaded);
      expect(picking.state.errorMessage, isNull);
      expect(errors, isEmpty);
      expect(controlled.writes.single.data, <String, dynamic>{
        'depth': <String, dynamic>{'tier': 'none', 'by': 'admin', 'v': 1, 'kind': null, 'top': null},
      });
    });

    test('a queued depth pick preserves detector depth written after the previous pick started', () async {
      final firstGate = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (call, _, _) => call == 0 ? firstGate.future : Future<void>.value(),
      );
      final picking = await blocFor(controlled);

      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
      await pumpEventQueue();
      expect(controlled.started, ['w1']);
      expect(wallDepthTier(picking.state.currentWall!), WallDepthTier.none);

      controlled.docs[FirebaseCollections.walls]!['w1']!['depth'] = {
        'tier': 'auto',
        'by': 'detector',
        'kind': 'sky',
        'top': 0.4,
        'v': 1,
      };
      firstGate.completeError(StateError('first depth write unavailable'));
      await settle(picking);

      expect(controlled.writes.single.data, {'depth.tier': 'none', 'depth.by': 'admin'});
    });

    test('depth success does not clear an approval error on another wall', () async {
      final gate = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (_, _, source) async {
          if (source == 'admin_review.set_depth_tier') await gate.future;
          if (source == 'admin_review.approve_wall') throw StateError('approval offline');
        },
      );
      final picking = await blocFor(controlled);
      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      picking.add(const ReviewBatchSwipeSkipped());
      picking.add(const ReviewBatchSwipeApproved());
      await pumpEventQueue();
      expect(picking.state.errorMessage, contains('approval offline'));
      gate.complete();
      await settle(picking);
      expect(picking.state.status, ReviewBatchStatus.error);
      expect(picking.state.errorMessage, contains('approval offline'));
    });

    test('a pick for a wall that left the batch writes nothing', () async {
      final controlled = _ControlledUpdateClient(docs: twoWalls());
      final picking = await blocFor(controlled);

      picking.add(const ReviewBatchDepthChanged('gone', WallDepthTier.menu));
      await picking.drainPendingOperations();
      await pumpEventQueue();

      expect(controlled.started, isEmpty);
    });

    test(
      'two consecutive failed depth picks revert to the confirmed baseline instead of an unconfirmed tier',
      () async {
        final Completer<void> firstGate = Completer<void>();
        final Completer<void> secondGate = Completer<void>();
        final controlled = _ControlledUpdateClient(
          docs: twoWalls(),
          beforeWrite: (call, _, _) => call == 0 ? firstGate.future : secondGate.future,
        );
        final picking = await blocFor(controlled);

        expect(picking.state.walls.first.payload.containsKey('depth'), isFalse);

        picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
        picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
        await pumpEventQueue();
        expect(wallDepthTier(picking.state.walls.first), WallDepthTier.none);

        firstGate.completeError(StateError('offline-1'));
        await pumpEventQueue();
        secondGate.completeError(StateError('offline-2'));
        await picking.drainPendingOperations();
        await pumpEventQueue();

        expect(picking.state.status, ReviewBatchStatus.error);
        expect(picking.state.walls.first.payload.containsKey('depth'), isFalse);
        expect(wallDepthTier(picking.state.walls.first), isNull);
      },
    );

    test(
      'when the first depth pick succeeds and a rapid second pick fails, UI reverts to the confirmed first tier',
      () async {
        final Completer<void> firstGate = Completer<void>();
        final Completer<void> secondGate = Completer<void>();
        final controlled = _ControlledUpdateClient(
          docs: twoWalls(),
          beforeWrite: (call, _, _) => call == 0 ? firstGate.future : secondGate.future,
        );
        final picking = await blocFor(controlled);

        picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
        picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.none));
        await pumpEventQueue();

        firstGate.complete();
        await pumpEventQueue();
        secondGate.completeError(StateError('offline-2'));
        await picking.drainPendingOperations();
        await pumpEventQueue();

        expect(picking.state.status, ReviewBatchStatus.error);
        expect(wallDepthTier(picking.state.walls.first), WallDepthTier.menu);
      },
    );

    test('a pick that works after a failed one returns the status to loaded and clears the message', () async {
      final controlled = _ControlledUpdateClient(
        docs: twoWalls(),
        beforeWrite: (call, _, _) => call == 0 ? Future<void>.error(StateError('offline')) : Future<void>.value(),
      );
      final picking = await blocFor(controlled);

      picking.add(const ReviewBatchDepthChanged('w1', WallDepthTier.menu));
      await picking.drainPendingOperations();
      await pumpEventQueue();
      expect(picking.state.status, ReviewBatchStatus.error);
      expect(picking.state.errorMessage, 'Failed to set Depth Effect: Bad state: offline');
      expect(picking.state.walls[1].payload.containsKey('depth'), isFalse);

      picking.add(const ReviewBatchDepthChanged('w2', WallDepthTier.auto));
      await picking.drainPendingOperations();
      await pumpEventQueue();

      expect(picking.state.status, ReviewBatchStatus.loaded);
      expect(picking.state.errorMessage, isNull);
      expect(wallDepthTier(picking.state.walls[0]), isNull);
      expect(wallDepthTier(picking.state.walls[1]), WallDepthTier.auto);
    });
  });

  test('states that differ only in the error message are not equal', () {
    const a = ReviewBatchState(errorMessage: 'one');
    const b = ReviewBatchState(errorMessage: 'two');
    expect(a, isNot(b));
  });

  for (final bool fails in <bool>[true, false]) {
    test('a swipe approval that ${fails ? 'fails is not tracked' : 'commits is tracked once'}', () async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      // Drops what earlier tests tracked before a recorder was attached.
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final Completer<void> gate = Completer<void>();
      final controlled = _ControlledUpdateClient(
        docs: client.docs,
        beforeWrite: (_, _, _) async {
          await gate.future;
          if (fails) throw StateError('permission-denied');
        },
      )..onQuery = client.onQuery;
      final reviewing = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(controlled, (_, _) async => {}),
        AdminModerationRepository.withCaller(controlled, FakeReviewCallables(controlled.docs).call),
      );
      addTearDown(reviewing.close);
      reviewing.add(const ReviewBatchLoadRequested());
      await reviewing.stream.firstWhere((s) => s.status == ReviewBatchStatus.loaded);
      reviewing.add(const ReviewBatchSwipeApproved());
      await pumpEventQueue();
      expect(analytics.events, isEmpty);
      gate.complete();
      await settle(reviewing);

      expect(
        analytics.events.map((e) => e.toWireParameters()),
        fails
            ? isEmpty
            : <Map<String, Object?>>[
                <String, Object?>{'action': 'wall_approved', 'mode': 'swipe'},
              ],
      );
    });
  }
}

class _AsyncCountClient extends _BatchFirestoreClient {
  _AsyncCountClient({super.docs, required this.countFuture});

  final Future<List<FakeDocRow>> Function() countFuture;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    querySpecs.add(spec);
    if (spec.sourceTag == 'review_batch.pending_count') {
      final List<FakeDocRow> rows = await countFuture();
      return rows.map((row) => map(row.data, row.id)).toList(growable: false);
    }
    return super.query(spec, map);
  }
}
