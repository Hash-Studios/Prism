import 'dart:async';

import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/features/admin_review/biz/optimistic_admin_queue.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';

FirestoreDocument _wall(String id, [Map<String, dynamic> extra = const <String, dynamic>{}]) =>
    FirestoreDocument(id, <String, dynamic>{'review': false, 'title': 'Wall $id', ...extra});

void main() {
  group('OptimisticAdminQueue', () {
    test('runOptimisticHide updates hiddenIds and notifies synchronously before commit completes', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      int notifications = 0;
      queue.addListener(() => notifications++);

      final Completer<void> commitCompleter = Completer<void>();
      final Stopwatch sw = Stopwatch()..start();
      final Future<void> op = queue.runOptimisticHide(id: 'w1', commit: () => commitCompleter.future);
      sw.stop();

      expect(queue.isHidden('w1'), isTrue);
      expect(queue.hiddenIds, <String>{'w1'});
      expect(notifications, 1);
      expect(queue.inFlightCount, 1);
      expect(sw.elapsedMilliseconds, lessThan(10));

      commitCompleter.complete();
      await op;
      expect(queue.inFlightCount, 0);
      expect(queue.isHidden('w1'), isTrue);
    });

    test('applyToWalls filters hidden docs and merges patches into copies without mutating originals', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final FirestoreDocument w1 = _wall('w1', <String, dynamic>{'dropReserved': false});
      final FirestoreDocument w2 = _wall('w2', <String, dynamic>{'dropReserved': true, 'releaseApprovedAt': 'old'});
      final FirestoreDocument w3 = _wall('w3');

      final Completer<void> c1 = Completer<void>();
      final Completer<void> c2 = Completer<void>();
      unawaited(queue.runOptimisticHide(id: 'w1', commit: () => c1.future));
      unawaited(
        queue.runOptimisticPatch(
          id: 'w2',
          patch: <String, Object?>{'dropReserved': false, 'releaseApprovedAt': null, 'category': 'Nature'},
          commit: () => c2.future,
        ),
      );

      final List<FirestoreDocument> applied = queue.applyToWalls(<FirestoreDocument>[w1, w2, w3]);

      expect(applied.map((FirestoreDocument d) => d.id), <String>['w2', 'w3']);
      expect(applied.first.payload['dropReserved'], isFalse);
      expect(applied.first.payload.containsKey('releaseApprovedAt'), isFalse);
      expect(applied.first.payload['category'], 'Nature');
      // Original document payload must remain completely unmutated.
      expect(w2.payload['dropReserved'], isTrue);
      expect(w2.payload['releaseApprovedAt'], 'old');
      expect(w2.payload.containsKey('category'), isFalse);
      // Unpatched doc passes through cleanly.
      expect(identical(applied.last, w3), isTrue);

      c1.complete();
      c2.complete();
      await queue.drainForTest();
    });

    test('filterHidden removes hidden entries for arbitrary item types', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      unawaited(queue.runOptimisticHide(id: 'r2', commit: () async {}));

      final List<({String id, String label})> items = <({String id, String label})>[
        (id: 'r1', label: 'first'),
        (id: 'r2', label: 'second'),
        (id: 'r3', label: 'third'),
      ];

      final List<({String id, String label})> visible = queue.filterHidden(items, (item) => item.id);
      expect(visible.map((item) => item.id), <String>['r1', 'r3']);

      await queue.drainForTest();
    });

    test('serializes operations for the same ID strictly in FIFO order', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final List<String> log = <String>[];
      final Completer<void> first = Completer<void>();
      final Completer<void> second = Completer<void>();

      final Future<void> op1 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': true},
        commit: () async {
          log.add('reserve:start');
          await first.future;
          log.add('reserve:end');
        },
      );
      final Future<void> op2 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': false},
        commit: () async {
          log.add('unreserve:start');
          await second.future;
          log.add('unreserve:end');
        },
      );
      final Future<void> op3 = queue.runOptimisticHide(
        id: 'w1',
        commit: () async {
          log.add('approve:start');
          log.add('approve:end');
        },
      );

      expect(queue.inFlightCount, 3);
      expect(queue.isHidden('w1'), isTrue);
      expect(queue.patchFor('w1'), <String, Object?>{'dropReserved': false});

      await Future<void>.delayed(Duration.zero);
      expect(log, <String>['reserve:start']);

      first.complete();
      await Future<void>.delayed(Duration.zero);
      expect(log, <String>['reserve:start', 'reserve:end', 'unreserve:start']);

      second.complete();
      await Future.wait<void>(<Future<void>>[op1, op2, op3]);
      expect(log, <String>[
        'reserve:start',
        'reserve:end',
        'unreserve:start',
        'unreserve:end',
        'approve:start',
        'approve:end',
      ]);
      expect(queue.inFlightCount, 0);
    });

    test('a failed Unreserve exposes the latest live value after Reserve was acknowledged', () async {
      final queue = OptimisticAdminQueue();
      addTearDown(queue.dispose);
      final reserve = Completer<void>();
      final unreserve = Completer<void>();
      final first = queue.runOptimisticPatch(id: 'w1', patch: {'dropReserved': true}, commit: () => reserve.future);
      final second = queue.runOptimisticPatch(id: 'w1', patch: {'dropReserved': false}, commit: () => unreserve.future);

      reserve.complete();
      await first;
      queue.reconcileWalls([
        _wall('w1', {'dropReserved': true}),
      ]);
      final live = [
        _wall('w1', {'dropReserved': false}),
      ];
      queue.reconcileWalls(live);
      expect(queue.patchFor('w1'), {'dropReserved': false});
      unreserve.completeError(StateError('offline'));
      await second;

      expect(queue.applyToWalls(live).single.payload['dropReserved'], isFalse);
      expect(queue.patchFor('w1'), isNull);
    });

    test('runs operations for different IDs concurrently', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> c1 = Completer<void>();
      final Completer<void> c2 = Completer<void>();
      int active = 0;
      int maxActive = 0;

      unawaited(
        queue.runOptimisticHide(
          id: 'w1',
          commit: () async {
            active++;
            if (active > maxActive) maxActive = active;
            await c1.future;
            active--;
          },
        ),
      );
      unawaited(
        queue.runOptimisticHide(
          id: 'w2',
          commit: () async {
            active++;
            if (active > maxActive) maxActive = active;
            await c2.future;
            active--;
          },
        ),
      );

      await Future<void>.delayed(Duration.zero);
      expect(maxActive, 2);

      c1.complete();
      c2.complete();
      await queue.drainForTest();
      expect(queue.inFlightCount, 0);
    });

    test('rolls back hide on commit error, notifies listeners, and invokes onError', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      int notifications = 0;
      queue.addListener(() => notifications++);

      Object? capturedError;
      final Completer<void> commit = Completer<void>();
      final Future<void> op = queue.runOptimisticHide(
        id: 'w1',
        commit: () => commit.future,
        onError: (Object error, StackTrace _) => capturedError = error,
      );

      expect(queue.isHidden('w1'), isTrue);
      expect(notifications, 1);

      commit.completeError(StateError('boom'));
      await op;

      expect(queue.isHidden('w1'), isFalse);
      expect(notifications, 2);
      expect(capturedError, isA<StateError>());
    });

    test('rolls back only touched keys on patch error while preserving prior optimistic keys', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();

      await queue.runOptimisticPatch(id: 'w1', patch: <String, Object?>{'dropReserved': true}, commit: () async {});
      expect(queue.patchFor('w1'), <String, Object?>{'dropReserved': true});

      Object? capturedError;
      await queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{
          'dropReserved': false,
          'depth': <String, Object?>{'tier': 'menu'},
        },
        commit: () async => throw StateError('write-failed'),
        onError: (Object error, StackTrace _) => capturedError = error,
      );

      expect(capturedError, isA<StateError>());
      expect(queue.patchFor('w1'), <String, Object?>{'dropReserved': true});
    });

    test('does not roll back or call onError when a newer op for the same ID superseded the failing op', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> reserveFail = Completer<void>();
      bool staleErrorCalled = false;

      unawaited(
        queue.runOptimisticPatch(
          id: 'w1',
          patch: <String, Object?>{'dropReserved': true},
          commit: () => reserveFail.future,
          onError: (Object _, StackTrace _) => staleErrorCalled = true,
        ),
      );
      unawaited(
        queue.runOptimisticPatch(id: 'w1', patch: <String, Object?>{'dropReserved': false}, commit: () async {}),
      );

      reserveFail.completeError(StateError('reserve-failed'));
      await queue.drainForTest();

      expect(staleErrorCalled, isFalse);
      expect(queue.patchFor('w1'), <String, Object?>{'dropReserved': false});
    });

    test('runOptimisticUnhide immediately unhides and rolls back to hidden on error', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      await queue.runOptimisticHide(id: 'w1', commit: () async {});
      expect(queue.isHidden('w1'), isTrue);

      Object? capturedError;
      final Completer<void> undoCommit = Completer<void>();
      final Future<void> undoOp = queue.runOptimisticUnhide(
        id: 'w1',
        commit: () => undoCommit.future,
        onError: (Object error, StackTrace _) => capturedError = error,
      );

      expect(queue.isHidden('w1'), isFalse);

      undoCommit.completeError(StateError('undo-failed'));
      await undoOp;

      expect(queue.isHidden('w1'), isTrue);
      expect(capturedError, isA<StateError>());
    });

    test('reconcileWalls preserves entries while in-flight and prunes once committed live stream matches', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> hideCommit = Completer<void>();
      final Completer<void> patchCommit = Completer<void>();
      final Completer<void> releaseCommit = Completer<void>();

      unawaited(queue.runOptimisticHide(id: 'w1', commit: () => hideCommit.future));
      unawaited(
        queue.runOptimisticPatch(
          id: 'w2',
          patch: <String, Object?>{
            'dropReserved': true,
            'depth': <String, Object?>{'tier': 'auto'},
          },
          commit: () => patchCommit.future,
        ),
      );
      unawaited(
        queue.runOptimisticPatch(
          id: 'w3',
          patch: <String, Object?>{'releaseApprovedAt': DateTime.utc(2026, 1, 1, 12)},
          commit: () => releaseCommit.future,
        ),
      );

      // While writes are still in-flight, reconcileWalls must NOT prune anything.
      queue.reconcileWalls(<FirestoreDocument>[
        _wall('w2', <String, dynamic>{
          'dropReserved': true,
          'depth': <String, dynamic>{'tier': 'auto'},
        }),
        _wall('w3', <String, dynamic>{'releaseApprovedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1, 12, 0, 2))}),
      ]);
      expect(queue.isHidden('w1'), isTrue);
      expect(queue.patchFor('w2'), isNotNull);
      expect(queue.patchFor('w3'), isNotNull);

      // The latest snapshot still has old values when the writes settle.
      queue.reconcileWalls(<FirestoreDocument>[
        _wall('w1'),
        _wall('w2', <String, dynamic>{'dropReserved': false}),
        _wall('w3'),
      ]);
      hideCommit.complete();
      patchCommit.complete();
      releaseCommit.complete();
      await queue.drainForTest();
      expect(queue.isHidden('w1'), isTrue);
      expect(queue.patchFor('w2'), <String, Object?>{
        'dropReserved': true,
        'depth': <String, Object?>{'tier': 'auto'},
      });
      expect(queue.patchFor('w3'), isNotNull);

      // Stream reflects committed removal, matching deep patch, and server Timestamp for releaseApprovedAt.
      queue.reconcileWalls(<FirestoreDocument>[
        _wall('w2', <String, dynamic>{
          'dropReserved': true,
          'depth': <String, dynamic>{'tier': 'auto'},
        }),
        _wall('w3', <String, dynamic>{'releaseApprovedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1, 12, 0, 2))}),
      ]);
      expect(queue.isHidden('w1'), isFalse);
      expect(queue.patchFor('w2'), isNull);
      expect(queue.patchFor('w3'), isNull);
      expect(queue.hiddenIds, isEmpty);
      expect(queue.patches, isEmpty);
    });

    test('a reserve match received before settlement does not mask a later unreserve', () async {
      final queue = OptimisticAdminQueue();
      final gate = Completer<void>();
      final write = queue.runOptimisticPatch(id: 'w1', patch: {'dropReserved': true}, commit: () => gate.future);
      queue.reconcileWalls([
        _wall('w1', {'dropReserved': true}),
      ]);
      expect(queue.patchFor('w1'), {'dropReserved': true});
      gate.complete();
      await write;
      final live = [
        _wall('w1', {'dropReserved': false}),
      ];
      queue.reconcileWalls(live);
      expect(queue.applyToWalls(live).single.payload['dropReserved'], isFalse);
      expect(queue.patchFor('w1'), isNull);
    });

    test('a failed field disappears even while a different patch on the same wall is pending', () async {
      final queue = OptimisticAdminQueue();
      final first = Completer<void>();
      final second = Completer<void>();
      final firstStarted = Completer<void>();
      final secondStarted = Completer<void>();
      final a = queue.runOptimisticPatch(
        id: 'w1',
        patch: {'a': 1},
        commit: () {
          firstStarted.complete();
          return first.future;
        },
      );
      final b = queue.runOptimisticPatch(
        id: 'w1',
        patch: {'b': 1},
        commit: () {
          secondStarted.complete();
          return second.future;
        },
      );
      await firstStarted.future;
      first.completeError(StateError('failed A'));
      await secondStarted.future;
      expect(queue.patchFor('w1'), {'b': 1});
      second.complete();
      await Future.wait([a, b]);
      queue.reconcileWalls([
        _wall('w1', {'a': 0, 'b': 1}),
      ]);
      expect(queue.patchFor('w1'), isNull);
    });

    test('reconcileIds prunes hidden and patched IDs that left the live set once settled', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      await queue.runOptimisticHide(id: 'r1', commit: () async {});
      await queue.runOptimisticPatch(id: 'r2', patch: <String, Object?>{'status': 'reviewed'}, commit: () async {});

      queue.reconcileIds(<String>{'r1', 'r2'});
      expect(queue.isHidden('r1'), isTrue);
      expect(queue.patchFor('r2'), isNotNull);

      queue.reconcileIds(<String>{'r3'});
      expect(queue.isHidden('r1'), isFalse);
      expect(queue.patchFor('r2'), isNull);
    });

    test('enqueue propagates errors to caller without stalling subsequent tasks for the same ID', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final List<String> ran = <String>[];

      final Future<void> first = queue.enqueue('w1', () {
        ran.add('first');
        return Future<void>.error(StateError('first-failed'));
      });
      final Future<void> second = queue.enqueue('w1', () async {
        ran.add('second');
      });

      await expectLater(first, throwsStateError);
      await second;
      expect(ran, <String>['first', 'second']);
      expect(queue.inFlightCount, 0);
    });

    test('dispose while ops are in-flight does not throw on rollback notification', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> commit = Completer<void>();
      Object? capturedError;

      final Future<void> op = queue.runOptimisticHide(
        id: 'w1',
        commit: () => commit.future,
        onError: (Object error, StackTrace _) => capturedError = error,
      );
      queue.dispose();

      commit.completeError(StateError('after-dispose'));
      await op;
      expect(capturedError, isA<StateError>());
    });

    test('runOptimisticHide short-circuits duplicate taps while hidden and rolls back on failure', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> firstCommit = Completer<void>();
      int commitCalls = 0;
      int errorCalls = 0;

      final Future<void> first = queue.runOptimisticHide(
        id: 'r1',
        commit: () {
          commitCalls++;
          return firstCommit.future;
        },
        onError: (Object _, StackTrace _) => errorCalls++,
      );
      final Future<void> duplicate = queue.runOptimisticHide(
        id: 'r1',
        commit: () async {
          commitCalls++;
        },
        onError: (Object _, StackTrace _) => errorCalls++,
      );

      expect(queue.isHidden('r1'), isTrue);
      expect(queue.inFlightCount, 1);

      firstCommit.completeError(StateError('offline'));
      await Future.wait<void>(<Future<void>>[first, duplicate]);

      expect(commitCalls, 1);
      expect(errorCalls, 1);
      expect(queue.isHidden('r1'), isFalse);
      expect(queue.inFlightCount, 0);
    });

    test('chained failing patches roll back to confirmed baseline instead of unconfirmed patch', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> reserveCommit = Completer<void>();
      final Completer<void> unreserveCommit = Completer<void>();
      final reserveStarted = Completer<void>();
      final unreserveStarted = Completer<void>();
      int errors = 0;

      final Future<void> op1 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': true},
        commit: () {
          reserveStarted.complete();
          return reserveCommit.future;
        },
        onError: (Object _, StackTrace _) => errors++,
      );
      final Future<void> op2 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': false},
        commit: () {
          unreserveStarted.complete();
          return unreserveCommit.future;
        },
        onError: (Object _, StackTrace _) => errors++,
      );

      await reserveStarted.future;
      expect(unreserveStarted.isCompleted, isFalse);
      reserveCommit.completeError(StateError('offline-1'));
      await unreserveStarted.future;
      unreserveCommit.completeError(StateError('offline-2'));
      await Future.wait<void>(<Future<void>>[op1, op2]);

      expect(errors, 1);
      expect(queue.patchFor('w1'), isNull);
      expect(queue.inFlightCount, 0);
    });

    test('failing patch followed by failing hide restores both hidden state and confirmed patch', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> reserveCommit = Completer<void>();
      final Completer<void> approveCommit = Completer<void>();
      final reserveStarted = Completer<void>();
      final approveStarted = Completer<void>();

      final Future<void> op1 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': true},
        commit: () {
          reserveStarted.complete();
          return reserveCommit.future;
        },
      );
      final Future<void> op2 = queue.runOptimisticHide(
        id: 'w1',
        commit: () {
          approveStarted.complete();
          return approveCommit.future;
        },
      );

      await reserveStarted.future;
      expect(approveStarted.isCompleted, isFalse);
      reserveCommit.completeError(StateError('reserve-failed'));
      await approveStarted.future;
      approveCommit.completeError(StateError('approve-failed'));
      await Future.wait<void>(<Future<void>>[op1, op2]);

      expect(queue.isHidden('w1'), isFalse);
      expect(queue.patchFor('w1'), isNull);
    });

    test('succeeding patch followed by failing hide preserves confirmed patch while unhiding', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final Completer<void> reserveCommit = Completer<void>();
      final Completer<void> approveCommit = Completer<void>();
      final approveStarted = Completer<void>();

      final Future<void> op1 = queue.runOptimisticPatch(
        id: 'w1',
        patch: <String, Object?>{'dropReserved': true},
        commit: () => reserveCommit.future,
      );
      final Future<void> op2 = queue.runOptimisticHide(
        id: 'w1',
        commit: () {
          approveStarted.complete();
          return approveCommit.future;
        },
      );

      reserveCommit.complete();
      await approveStarted.future;
      approveCommit.completeError(StateError('approve-failed'));
      await Future.wait<void>(<Future<void>>[op1, op2]);

      expect(queue.isHidden('w1'), isFalse);
      expect(queue.patchFor('w1'), <String, Object?>{'dropReserved': true});
    });

    test('promoteHiddenToPatch unhides, applies patch, and keeps confirmed state accurate', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final DateTime approvedAt = DateTime.utc(2026, 5, 1, 10);

      await queue.runOptimisticHide(
        id: 'w1',
        commit: () async {
          queue.promoteHiddenToPatch('w1', <String, Object?>{'releaseApprovedAt': approvedAt, 'dropReserved': null});
        },
      );

      expect(queue.isHidden('w1'), isFalse);
      expect(queue.patchFor('w1'), <String, Object?>{'releaseApprovedAt': approvedAt, 'dropReserved': null});

      // Live stream confirms scheduled approval -> reconcileWalls prunes the patch cleanly.
      queue.reconcileWalls(<FirestoreDocument>[
        _wall('w1', <String, dynamic>{'releaseApprovedAt': Timestamp.fromDate(approvedAt)}),
      ]);
      expect(queue.patchFor('w1'), isNull);
    });
  });
}
