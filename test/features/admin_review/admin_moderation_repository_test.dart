import 'dart:async';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show FieldValue;
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import 'fake_review_callables.dart';

class _RecordingFirestoreClient extends FakeFirestoreClient implements FirestoreQueryCacheInvalidator {
  final List<FirestoreQuerySpec> watchedQueries = <FirestoreQuerySpec>[];
  final List<String?> invalidatedCollections = <String?>[];
  final List<({String collection, String id})> getByIdCalls = <({String collection, String id})>[];
  List<({String id, Map<String, dynamic> data})> watchedDocs = const <({String id, Map<String, dynamic> data})>[];
  void Function()? afterGetById;
  _RecordingTransaction? transaction;
  String? transactionSourceTag;
  String? transactionCollection;
  String? transactionDocId;

  @override
  void clearQueryCache({String? collection}) {
    invalidatedCollections.add(collection);
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
  }) async {
    getByIdCalls.add((collection: collection, id: id));
    final result = await super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
    afterGetById?.call();
    return result;
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    watchedQueries.add(spec);
    return Stream<List<T>>.multi(
      (controller) => controller.add(
        watchedDocs
            .map((({String id, Map<String, dynamic> data}) row) => map(row.data, row.id))
            .toList(growable: false),
      ),
    );
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) {
    transactionSourceTag = sourceTag;
    transactionCollection = collection;
    transactionDocId = docId;
    final _RecordingTransaction recorder = _RecordingTransaction(this);
    transaction = recorder;
    return action(recorder);
  }
}

class _RecordingTransaction implements FirestoreTransaction {
  _RecordingTransaction(this.client);

  final _RecordingFirestoreClient client;
  final List<({String op, String collection, String id, Map<String, dynamic>? data})> writes =
      <({String op, String collection, String id, Map<String, dynamic>? data})>[];

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => client.docs[collection]?[id];

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {
    writes.add((op: 'set', collection: collection, id: id, data: Map<String, dynamic>.of(data)));
    client.docs.putIfAbsent(collection, () => <String, Map<String, dynamic>>{})[id] = Map<String, dynamic>.of(data);
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    writes.add((op: 'update', collection: collection, id: id, data: Map<String, dynamic>.of(data)));
    client.writes.add((op: 'update', collection: collection, id: id, data: Map<String, dynamic>.of(data)));
  }

  @override
  void deleteDoc(String collection, String id) {
    writes.add((op: 'delete', collection: collection, id: id, data: null));
    client.docs[collection]?.remove(id);
  }
}

void main() {
  late _RecordingFirestoreClient client;
  late AdminModerationRepository repository;
  late FakeReviewCallables callables;

  setUp(() {
    client = _RecordingFirestoreClient();
    callables = FakeReviewCallables(client.docs);
    repository = AdminModerationRepository.withCaller(client, callables.call);
  });

  Future<List<FirestoreDocument>> holdPendingWatch() {
    final first = Completer<List<FirestoreDocument>>();
    final sub = repository.watchPendingWalls().listen((walls) {
      if (!first.isCompleted) first.complete(walls);
    });
    addTearDown(sub.cancel);
    return first.future;
  }

  test('pending wall stream queries only unreviewed walls by newest first', () async {
    await expectLater(repository.watchPendingWalls(), emits(isEmpty));

    final FirestoreQuerySpec query = client.watchedQueries.single;
    expect(query.collection, FirebaseCollections.walls);
    expect(query.sourceTag, 'admin_review.pending_walls');
    expect(query.isStream, isTrue);
    expect(query.filters, hasLength(1));
    expect(query.filters.single.field, 'review');
    expect(query.filters.single.op, FirestoreFilterOp.isEqualTo);
    expect(query.filters.single.value, isFalse);
    expect(query.orderBy, hasLength(1));
    expect(query.orderBy.single.field, 'createdAt');
    expect(query.orderBy.single.descending, isTrue);
    expect(query.limit, 100);
  });

  test('reject moves the wall to rejectedWalls and notifies its creator', () async {
    const FirestoreDocument wall = FirestoreDocument('wall-1', <String, dynamic>{
      'email': 'creator@example.com',
      'wallpaper_thumb': 'https://example.com/wall.jpg',
      'review': false,
    });
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
    await repository.rejectWall(wall, reason: 'Wrong aspect ratio');

    final request = callables.requests.last;
    expect(request.name, 'rejectWallForReview');
    expect(request.data.keys.toSet(), {
      'wallDocId',
      'expectedWallRevision',
      'expectedReview',
      'rejectionOperationId',
      'reason',
    });
    expect(request.data['expectedReview'], isFalse);
    expect(request.data['reason'], 'Wrong aspect ratio');
    expect(client.transaction, isNull);
    final Map<String, dynamic> rejected = client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!;
    expect(rejected['review'], isFalse);
    expect(rejected['rejectionReason'], 'Wrong aspect ratio');
    expect(rejected['rejectedAt'], isA<DateTime>());
    expect(client.writes.single.op, 'add');
    expect(client.writes.single.collection, FirebaseCollections.notifications);
    expect((client.writes.single.data!['notification'] as Map<String, dynamic>)['body'], 'Wrong aspect ratio');
  });

  test('report rejection uses the current creator even when the replacement has the same review flag', () async {
    final preview = {'review': true, 'email': 'previous@example.com'};
    client.docs[FirebaseCollections.walls] = {'reported': preview};
    await repository.prewarmReviewContexts(['reported']);
    client.afterGetById = () {
      client.afterGetById = null;
      client.docs[FirebaseCollections.walls]!['reported'] = {'review': true, 'email': 'current@example.com'};
    };
    expect(await repository.rejectWallByFirestoreDocumentId('reported', reason: 'Violation'), isTrue);
    expect(client.docs[FirebaseCollections.notifications]!.values.single['modifier'], 'current@example.com');
    expect(client.docs[FirebaseCollections.rejectedWalls]!['reported']!['email'], 'current@example.com');
  });

  test('report removal confirms a missing wall even when review context is unavailable', () async {
    final error = FirebaseFunctionsException(code: 'unavailable', message: 'context unavailable');
    final unavailable = AdminModerationRepository.withCaller(client, (_, _) async => throw error);

    expect(await unavailable.rejectWallByFirestoreDocumentId('reported', reason: 'Violation'), isFalse);
    expect(client.getByIdCalls.single, (collection: FirebaseCollections.walls, id: 'reported'));

    client.docs[FirebaseCollections.walls] = {
      'reported': {'review': true, 'email': 'current@example.com'},
    };
    await expectLater(
      unavailable.rejectWallByFirestoreDocumentId('reported', reason: 'Violation'),
      throwsA(same(error)),
    );
    client.afterGetById = () => throw StateError('read unavailable');
    await expectLater(
      unavailable.rejectWallByFirestoreDocumentId('reported', reason: 'Violation'),
      throwsA(same(error)),
    );
    expect(client.writes, isEmpty);
  });

  test('reject archives current metadata rather than the stale review card', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{
      'review': false,
      'email': 'creator@example.com',
      'title': 'Old title',
      'desc': '',
    });
    client.docs[FirebaseCollections.walls] = {
      'wall-1': {
        ...wall.payload,
        'title': 'Saved just now',
        'desc': 'Fresh description',
        'tags': ['new tag'],
        'category': 'Nature',
      },
    };
    await repository.rejectWall(wall, reason: 'Wrong crop');
    final archive = client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!;
    expect(archive['title'], 'Saved just now');
    expect(archive['desc'], 'Fresh description');
    expect(archive['tags'], ['new tag']);
    expect(archive['category'], 'Nature');
  });

  test('reject refuses an approval race or disappeared wall with no writes', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {
      'wall-1': {'review': true},
    };
    await expectLater(repository.rejectWall(wall, reason: 'no'), throwsA(isA<Exception>()));
    expect(client.transaction, isNull);
    client.docs[FirebaseCollections.walls]!.clear();
    await expectLater(repository.rejectWall(wall, reason: 'no'), throwsStateError);
    expect(client.transaction, isNull);
    expect(client.writes, isEmpty);
  });

  test('undo rejection restores the fresh archived metadata and removes rejection-only fields', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false, 'title': 'Old'});
    client.docs[FirebaseCollections.walls] = {
      'wall-1': {...wall.payload, 'title': 'New'},
    };
    await repository.rejectWall(wall, reason: 'no');
    await repository.undoRejectWall(wall);
    expect(client.docs[FirebaseCollections.walls]!['wall-1'], {'review': false, 'title': 'New'});
    expect(client.docs[FirebaseCollections.rejectedWalls], isNot(contains('wall-1')));
  });

  test('undo never overwrites a live wall or a replacement rejection archive', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
    await repository.rejectWall(wall, reason: 'no');
    client.docs[FirebaseCollections.walls]!['wall-1'] = {'review': false, 'title': 'New incarnation'};
    await expectLater(repository.undoRejectWall(wall), throwsStateError);
    expect(client.transaction, isNull);
    client.docs[FirebaseCollections.walls]!.clear();
    client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!['rejectionOperationId'] = 'another-rejection';
    await expectLater(repository.undoRejectWall(wall), throwsStateError);
    expect(client.transaction, isNull);
  });

  test('undo refuses a verified child admission without calling the undo endpoint', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
    await repository.rejectWall(wall, reason: 'no');
    callables.admittedParents.add('wall-1');
    await expectLater(repository.undoRejectWall(wall), throwsStateError);
    expect(callables.requests.where((r) => r.name == 'undoWallRejection'), isEmpty);
    expect(client.docs[FirebaseCollections.rejectedWalls], contains('wall-1'));
  });

  test('lost rejection response replays the same operation before reading now-deleted live wall', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
    callables.loseNextRejectResponse = true;
    await expectLater(repository.rejectWall(wall, reason: 'no'), throwsA(isA<Exception>()));
    await repository.rejectWall(wall, reason: 'no');
    final rejects = callables.requests.where((r) => r.name == 'rejectWallForReview').toList();
    expect(rejects, hasLength(2));
    expect(rejects.first.data, rejects.last.data);
    expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(1));
  });

  group('Undo confirms the wall is still in review', () {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});

    test('with no rejection in doubt, an unchanged pending wall is a quiet no-op', () async {
      client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
      expect(await repository.reconcileFailedRejection(wall), isFalse);
    });

    for (final ({String name, Map<String, dynamic> live}) moved in <({String name, Map<String, dynamic> live})>[
      (name: 'claimed by a Drop', live: <String, dynamic>{'review': false, 'dropWeek': '2026-W50'}),
      (name: 'approved', live: <String, dynamic>{'review': true}),
    ]) {
      test('with no rejection in doubt, a wall another admin ${moved.name} is a conflict', () async {
        client.docs[FirebaseCollections.walls] = {'wall-1': moved.live};
        await expectLater(repository.reconcileFailedRejection(wall), throwsStateError);
      });
    }

    test('an uncertain rejection on a wall the Drop planner claimed is a conflict', () async {
      client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
      callables.loseNextRejectResponse = true;
      await expectLater(repository.rejectWall(wall, reason: 'no'), throwsA(isA<Exception>()));
      // Model a rejection that never committed: the live wall is back, now claimed by the Drop planner.
      client.docs[FirebaseCollections.walls] = {
        'wall-1': {'review': false, 'dropWeek': '2026-W50'},
      };
      await expectLater(repository.reconcileFailedRejection(wall), throwsStateError);
    });

    test('a retried Undo whose replayed success is stale reports a conflict', () async {
      client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
      await repository.rejectWall(wall, reason: 'no');
      callables.loseNextUndoResponse = true;
      await expectLater(repository.undoRejectWall(wall), throwsA(isA<Exception>()));
      // The first Undo restored the wall; another admin approves it before the retry.
      client.docs[FirebaseCollections.walls]!['wall-1'] = {'review': true};
      client.invalidatedCollections.clear();
      await expectLater(repository.undoRejectWall(wall), throwsStateError);
      final undos = callables.requests.where((r) => r.name == 'undoWallRejection').toList();
      expect(undos, hasLength(2));
      expect(undos.first.data['operationId'], undos.last.data['operationId']);
      // The restore committed, so cached wall queries are stale even though Undo reports a conflict.
      expect(client.invalidatedCollections, contains(FirebaseCollections.walls));
    });

    test('a retried Undo whose check read fails stays retryable with the same operation', () async {
      client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
      await repository.rejectWall(wall, reason: 'no');
      callables.loseNextUndoResponse = true;
      await expectLater(repository.undoRejectWall(wall), throwsA(isA<Exception>()));
      client.afterGetById = () => throw StateError('server read unavailable');
      await expectLater(repository.undoRejectWall(wall), throwsStateError);
      client.afterGetById = null;
      await repository.undoRejectWall(wall);
      final undos = callables.requests.where((r) => r.name == 'undoWallRejection').toList();
      expect(undos, hasLength(3));
      expect(undos.map((r) => r.data['operationId']).toSet(), hasLength(1));
    });

    test('a retried Undo on a wall still in review succeeds', () async {
      client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
      await repository.rejectWall(wall, reason: 'no');
      callables.loseNextUndoResponse = true;
      await expectLater(repository.undoRejectWall(wall), throwsA(isA<Exception>()));
      await repository.undoRejectWall(wall);
      expect(client.docs[FirebaseCollections.walls]!['wall-1']!['review'], false);
    });
  });

  test('a confirmed rejection cannot replay its old operation against a recreated wall', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};
    await repository.rejectWall(wall, reason: 'no');
    client.docs[FirebaseCollections.rejectedWalls]!.clear();
    client.docs[FirebaseCollections.walls]!['wall-1'] = {...wall.payload, 'title': 'Restored'};
    await repository.rejectWall(wall, reason: 'no');
    final rejects = callables.requests.where((r) => r.name == 'rejectWallForReview').toList();
    expect(rejects.last.data['rejectionOperationId'], isNot(rejects.first.data['rejectionOperationId']));
    expect(client.docs[FirebaseCollections.walls], isNot(contains('wall-1')));
    expect(client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!['title'], 'Restored');
  });

  test('approval updates the wall and leaves the inbox entry to onWallApproved', () async {
    const wall = FirestoreDocument('wall-1', <String, dynamic>{'email': 'creator@example.com', 'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-1': wall.payload};

    await repository.approveWall(wall);

    final write = client.writes.single;
    expect((write.op, write.collection, write.id), ('update', FirebaseCollections.walls, 'wall-1'));
    expect(write.data!['review'], isTrue);
    expect(write.data!['collections'], <String>['community']);
  });

  test('approval of a wall reserved for the Drop removes the reserve, so the feeds show it', () async {
    const wall = FirestoreDocument('wall-3', <String, dynamic>{
      'origin': 'studio',
      'review': false,
      'dropReserved': true,
    });
    client.docs[FirebaseCollections.walls] = {'wall-3': wall.payload};

    await repository.approveWall(wall);

    expect(client.writes.single.data!['dropReserved'], isA<FieldValue>());
  });

  test('approval refuses a wall the planner has already claimed for a Drop', () async {
    const FirestoreDocument staleWall = FirestoreDocument('wall-drop', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {
      'wall-drop': <String, dynamic>{'review': false, 'dropWeek': '2026-W46'},
    };

    await expectLater(repository.approveWall(staleWall), throwsA(isA<StateError>()));

    expect(client.writes, isEmpty);
  });

  test('retrying approval of an already approved wall does not reset its timestamps', () async {
    const FirestoreDocument staleWall = FirestoreDocument('wall-approved', <String, dynamic>{'review': false});
    client.docs[FirebaseCollections.walls] = {
      'wall-approved': <String, dynamic>{'review': true, 'createdAt': 'existing'},
    };

    await repository.approveWall(staleWall);

    expect(client.writes, isEmpty);
  });

  test('a stale reserve action cannot reserve a wall that has already been approved', () async {
    const FirestoreDocument staleWall = FirestoreDocument('wall-reserve', <String, dynamic>{
      'review': false,
      'origin': 'studio',
    });
    client.docs[FirebaseCollections.walls] = {
      'wall-reserve': <String, dynamic>{'review': true, 'origin': 'studio'},
    };

    await expectLater(repository.reserveWallForDrop(staleWall), throwsA(isA<StateError>()));

    expect(client.writes, isEmpty);
  });

  test('approval replaces creator-written collections and removes the streak fields', () async {
    const wall = FirestoreDocument('wall-2', <String, dynamic>{
      'email': 'creator@example.com',
      'review': false,
      'collections': <String>['streak', 'wall_of_the_day'],
      'is_streak_exclusive': true,
      'streak_shop_coin_cost': 1,
    });
    client.docs[FirebaseCollections.walls] = {'wall-2': wall.payload};

    await repository.approveWall(wall);

    final data = client.writes.single.data!;
    expect(data['collections'], <String>['community']);
    expect(data['is_streak_exclusive'], isA<FieldValue>());
    expect(data['streak_shop_coin_cost'], isA<FieldValue>());
  });

  test('approval keeps values the admin sets on purpose', () async {
    const wall = FirestoreDocument('wall-3', <String, dynamic>{'email': 'creator@example.com', 'review': false});
    client.docs[FirebaseCollections.walls] = {'wall-3': wall.payload};

    await repository.approveWall(
      wall,
      collections: <String>['community', 'minimal'],
      streakExclusive: true,
      streakShopCoinCost: 50,
    );

    final data = client.writes.single.data!;
    expect(data['collections'], <String>['community', 'minimal']);
    expect(data['is_streak_exclusive'], isTrue);
    expect(data['streak_shop_coin_cost'], 50);
  });

  test('undoing an approval puts the original streak values back', () async {
    const wall = FirestoreDocument('wall-4', <String, dynamic>{
      'review': false,
      'dropReserved': true,
      'collections': <String>['community'],
      'is_streak_exclusive': true,
      'streak_shop_coin_cost': 20,
    });

    await repository.undoApproveWall(wall);

    final data = client.writes.single.data!;
    expect(data['review'], isFalse);
    expect(data['dropReserved'], isTrue);
    expect(data['is_streak_exclusive'], isTrue);
    expect(data['streak_shop_coin_cost'], 20);
  });

  group('depth override', () {
    test('changes only the tier and the author when the detector already wrote a depth map', () async {
      const wall = FirestoreDocument('wall-5', <String, dynamic>{
        'review': false,
        'depth': <String, dynamic>{'tier': 'none', 'kind': 'sky', 'top': 0.4, 'v': 1, 'by': 'detector'},
      });
      client.docs[FirebaseCollections.walls] = {wall.id: Map.of(wall.payload)};

      await repository.setDepthTier(wall, WallDepthTier.menu);

      final write = client.writes.single;
      expect((write.op, write.collection, write.id), ('update', FirebaseCollections.walls, 'wall-5'));
      expect(write.data, <String, dynamic>{'depth.tier': 'menu', 'depth.by': 'admin'});
    });

    test('writes a whole depth map for a wall that was never checked', () async {
      const wall = FirestoreDocument('wall-6', <String, dynamic>{'review': false});
      client.docs[FirebaseCollections.walls] = {wall.id: Map.of(wall.payload)};

      await repository.setDepthTier(wall, WallDepthTier.auto);

      expect(client.writes.single.data, <String, dynamic>{
        'depth': <String, dynamic>{'tier': 'auto', 'by': 'admin', 'v': 1, 'kind': null, 'top': null},
      });
    });

    test('decides from the stored wall, not the stale card, and refuses a missing wall', () async {
      const stale = FirestoreDocument('wall-7', <String, dynamic>{'review': false});
      client.docs[FirebaseCollections.walls] = {
        stale.id: <String, dynamic>{
          'review': false,
          'depth': <String, dynamic>{'tier': 'auto', 'kind': 'sky', 'top': 0.4, 'v': 1, 'by': 'detector'},
        },
      };

      final saved = await repository.setDepthTier(stale, WallDepthTier.none);

      expect(client.writes.single.data, <String, dynamic>{'depth.tier': 'none', 'depth.by': 'admin'});
      expect(saved.payload['depth'], <String, dynamic>{
        'tier': 'none',
        'kind': 'sky',
        'top': 0.4,
        'v': 1,
        'by': 'admin',
      });

      client.docs[FirebaseCollections.walls]!.remove(stale.id);
      await expectLater(repository.setDepthTier(stale, WallDepthTier.menu), throwsStateError);
      expect(client.writes, hasLength(1));
    });
  });

  test('requestText reads the text of the linked request and refuses bad ids', () async {
    final FakeFirestoreClient client = FakeFirestoreClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        'wallRequests': <String, Map<String, dynamic>>{
          'r1': <String, dynamic>{'text': 'lofi capybara astronaut', 'requesterUid': 'u1'},
        },
      },
    );
    final AdminModerationRepository repository = AdminModerationRepository(client);
    expect(await repository.requestText('r1'), 'lofi capybara astronaut');
    expect(await repository.requestText('missing'), isNull);
    expect(await repository.requestText(''), isNull);
    expect(await repository.requestText('a/b'), isNull);
  });

  group('optimistic fast paths & review context cache', () {
    test('metadataActions.contexts caches wallRevision so rejectWall skips getWallResubmissionContext', () async {
      const FirestoreDocument wall = FirestoreDocument('wall-1', <String, dynamic>{
        'email': 'creator@example.com',
        'review': false,
      });
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{'wall-1': wall.payload};

      await repository.metadataActions.contexts(<String>['wall-1']);
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(1));

      await repository.rejectWall(wall, reason: 'Low quality');

      // No extra context fetch during rejectWall.
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(1));
      expect(callables.requests.where((r) => r.name == 'rejectWallForReview'), hasLength(1));
      expect(client.invalidatedCollections, <String?>[FirebaseCollections.walls]);
    });

    test('prewarmReviewContexts chunks by 50, dedupes in-flight, and ignores errors best-effort', () async {
      final List<String> ids = <String>[for (int i = 0; i < 120; i++) 'wall-$i'];
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        for (final String id in ids) id: <String, dynamic>{'review': false},
      };

      final Completer<void> gate = Completer<void>();
      final List<List<String>> requestedBatches = <List<String>>[];
      final AdminModerationRepository gatedRepo = AdminModerationRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) async {
        if (name == 'getWallResubmissionContext') {
          final List<String> batch = (data['wallDocIds']! as List).cast<String>();
          requestedBatches.add(batch);
          await gate.future;
        }
        return callables.call(name, data);
      });

      final Future<void> f1 = gatedRepo.prewarmReviewContexts(ids.take(60));
      final Future<void> f2 = gatedRepo.prewarmReviewContexts(<String>[...ids.skip(30).take(90), 'wall-0', '']);
      gate.complete();
      await Future.wait<void>(<Future<void>>[f1, f2]);

      expect(requestedBatches.map((List<String> b) => b.length), <int>[50, 10, 50, 10]);
      final List<String> allFetched = requestedBatches.expand((List<String> b) => b).toList();
      expect(allFetched.toSet(), ids.toSet());
      expect(allFetched.length, ids.length);

      // Re-prewarming already-cached IDs issues zero RPCs.
      requestedBatches.clear();
      await gatedRepo.prewarmReviewContexts(ids.take(10));
      expect(requestedBatches, isEmpty);

      // Failing prewarm swallows error cleanly.
      final AdminModerationRepository failingRepo = AdminModerationRepository.withCaller(
        client,
        (String _, Map<String, Object?> _) async =>
            throw FirebaseFunctionsException(code: 'unavailable', message: 'offline'),
      );
      await expectLater(failingRepo.prewarmReviewContexts(<String>['wall-x']), completes);
    });

    test('rejectWall retries once with fresh context when cached wallRevision is stale', () async {
      const FirestoreDocument wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false, 'title': 'v1'});
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'wall-1': <String, dynamic>{'review': false, 'title': 'v1'},
      };

      await repository.prewarmReviewContexts(<String>['wall-1']);
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(1));

      // Mutate the wall on the server so the cached wallRevision becomes stale.
      client.docs[FirebaseCollections.walls]!['wall-1'] = <String, dynamic>{'review': false, 'title': 'v2'};

      await repository.rejectWall(wall, reason: 'Edited too late');

      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(2));
      expect(callables.requests.where((r) => r.name == 'rejectWallForReview'), hasLength(2));
      expect(client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!['title'], 'v2');
    });

    test('review context cache expires after TTL and evicts oldest beyond 500 entries', () async {
      DateTime now = DateTime.utc(2026, 1, 1, 12);
      final AdminModerationRepository timedRepo = AdminModerationRepository.withCaller(
        client,
        callables.call,
        clock: () => now,
      );
      const FirestoreDocument wall = FirestoreDocument('wall-0', <String, dynamic>{'review': false});
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        for (int i = 0; i <= 505; i++) 'wall-$i': <String, dynamic>{'review': false},
      };

      // Cache 505 walls (exceeds 500 LRU cap -> wall-0 is evicted).
      await timedRepo.prewarmReviewContexts(<String>[for (int i = 0; i <= 505; i++) 'wall-$i']);
      final int contextCallsAfterBulk = callables.requests.where((r) => r.name == 'getWallResubmissionContext').length;

      // wall-0 was evicted so rejectWall fetches fresh context.
      await timedRepo.rejectWall(wall, reason: 'evicted');
      expect(
        callables.requests.where((r) => r.name == 'getWallResubmissionContext'),
        hasLength(contextCallsAfterBulk + 1),
      );

      // Advance past 5-minute TTL so wall-505 expires too.
      now = now.add(const Duration(minutes: 6));
      await timedRepo.rejectWall(
        const FirestoreDocument('wall-505', <String, dynamic>{'review': false}),
        reason: 'ttl',
      );
      expect(
        callables.requests.where((r) => r.name == 'getWallResubmissionContext'),
        hasLength(contextCallsAfterBulk + 2),
      );
    });

    test('rejectWallByDocIdWithKnownData skips getById when knownWallData is supplied', () async {
      final Map<String, dynamic> wallData = <String, dynamic>{
        'review': true,
        'email': 'creator@example.com',
        'wallpaper_thumb': 'https://example.com/t.jpg',
      };
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{'wall-report': wallData};

      final bool removed = await repository.rejectWallByDocIdWithKnownData(
        'wall-report',
        reason: 'Copyright',
        knownWallData: wallData,
      );

      expect(removed, isTrue);
      expect(client.getByIdCalls, isEmpty);
      expect(client.docs[FirebaseCollections.rejectedWalls], contains('wall-report'));

      // Without knownWallData, falls back to getById and returns false if missing.
      final bool missing = await repository.rejectWallByDocIdWithKnownData('wall-missing', reason: 'Gone');
      expect(missing, isFalse);
      expect(client.getByIdCalls, hasLength(1));
    });

    test('watchPendingWalls updates cachedPendingWalls and confirmed approve/reject prunes it', () async {
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'w1': <String, dynamic>{'review': false},
        'w2': <String, dynamic>{'review': false},
      };
      client.watchedDocs = <({String id, Map<String, dynamic> data})>[
        (id: 'w1', data: <String, dynamic>{'review': false}),
        (id: 'w2', data: <String, dynamic>{'review': false}),
        (id: 'w-drop', data: <String, dynamic>{'review': false, 'dropWeek': '2026-W50'}),
      ];

      expect(repository.cachedPendingWalls, isEmpty);
      final List<FirestoreDocument> emitted = await holdPendingWatch();
      expect(emitted.map((FirestoreDocument w) => w.id), <String>['w1', 'w2']);
      expect(repository.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['w1', 'w2']);

      await repository.approveWall(emitted.first);
      expect(repository.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['w2']);

      await repository.rejectWall(emitted.last, reason: 'Duplicate');
      expect(repository.cachedPendingWalls, isEmpty);
    });

    test('undoRejectWall uses cached rejectionRevision when prewarmed and retries once on stale revision', () async {
      const FirestoreDocument wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false, 'title': 'A'});
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'wall-1': <String, dynamic>{'review': false, 'title': 'A'},
      };

      await repository.rejectWall(wall, reason: 'oops');
      await repository.prewarmReviewContexts(<String>['wall-1']);
      final int contextCallsBeforeUndo = callables.requests.where((r) => r.name == 'getWallResubmissionContext').length;

      // Fast path: uses cached rejectionRevision with zero extra context calls.
      await repository.undoRejectWall(wall);
      expect(
        callables.requests.where((r) => r.name == 'getWallResubmissionContext'),
        hasLength(contextCallsBeforeUndo),
      );
      expect(client.docs[FirebaseCollections.walls], contains('wall-1'));

      // Stale cached rejectionRevision path: mutating archive forces one retry with fresh context.
      await repository.rejectWall(wall, reason: 'oops again');
      await repository.prewarmReviewContexts(<String>['wall-1']);
      final int beforeStaleUndo = callables.requests.where((r) => r.name == 'getWallResubmissionContext').length;
      client.docs[FirebaseCollections.rejectedWalls]!['wall-1']!['extraNote'] = 'updated';

      await repository.undoRejectWall(wall);
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(beforeStaleUndo + 1));
      expect(client.docs[FirebaseCollections.walls], contains('wall-1'));
    });

    test('rejectWallByDocIdWithKnownData falls back once to getById when wall was deleted externally', () async {
      // Wall no longer exists in Firestore, but caller holds stale knownWallData from card mount.
      final bool removed = await repository.rejectWallByDocIdWithKnownData(
        'wall-deleted',
        reason: 'Copyright',
        knownWallData: const <String, dynamic>{'review': false, 'email': 'creator@example.com'},
      );

      expect(removed, isFalse);
      expect(client.getByIdCalls, hasLength(1));
      expect(client.getByIdCalls.single.id, 'wall-deleted');
    });

    test('rejectWallByDocIdWithKnownData falls back once to getById when wall review state changed', () async {
      // Card mounted when review was false, but wall was approved before admin tapped Remove.
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'wall-approved': <String, dynamic>{
          'review': true,
          'email': 'creator@example.com',
          'wallpaper_thumb': 'https://example.com/t.jpg',
        },
      };

      final bool removed = await repository.rejectWallByDocIdWithKnownData(
        'wall-approved',
        reason: 'Policy violation',
        knownWallData: const <String, dynamic>{'review': false, 'email': 'creator@example.com'},
      );

      expect(removed, isTrue);
      expect(client.getByIdCalls, hasLength(1));
      expect(client.docs[FirebaseCollections.rejectedWalls], contains('wall-approved'));
    });

    test('rejectWall and undoRejectWall do not retry on failed-precondition while clearing cached state', () async {
      const FirestoreDocument wall = FirestoreDocument('wall-1', <String, dynamic>{'review': false});
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'wall-1': <String, dynamic>{'review': false},
      };

      bool throwPrecondition = false;
      final AdminModerationRepository repo = AdminModerationRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) {
        if (throwPrecondition && (name == 'rejectWallForReview' || name == 'undoWallRejection')) {
          callables.requests.add((name: name, data: data));
          return Future<Object?>.error(
            FirebaseFunctionsException(code: 'failed-precondition', message: 'not-eligible'),
          );
        }
        return callables.call(name, data);
      });

      await repo.prewarmReviewContexts(<String>['wall-1']);
      throwPrecondition = true;

      await expectLater(
        repo.rejectWall(wall, reason: 'Bad'),
        throwsA(
          isA<FirebaseFunctionsException>().having(
            (FirebaseFunctionsException e) => e.code,
            'code',
            'failed-precondition',
          ),
        ),
      );
      // Only 1 rejectWallForReview call and no extra getWallResubmissionContext retry.
      expect(callables.requests.where((r) => r.name == 'rejectWallForReview'), hasLength(1));
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(1));

      // Cache was cleared, so a subsequent reject fetches fresh context and succeeds.
      throwPrecondition = false;
      await repo.rejectWall(wall, reason: 'Bad');
      expect(callables.requests.where((r) => r.name == 'getWallResubmissionContext'), hasLength(2));

      // Same for undoRejectWall on failed-precondition.
      await repo.prewarmReviewContexts(<String>['wall-1']);
      final int contextCallsBeforeUndo = callables.requests.where((r) => r.name == 'getWallResubmissionContext').length;
      throwPrecondition = true;
      await expectLater(
        repo.undoRejectWall(wall),
        throwsA(
          isA<FirebaseFunctionsException>().having(
            (FirebaseFunctionsException e) => e.code,
            'code',
            'failed-precondition',
          ),
        ),
      );
      expect(callables.requests.where((r) => r.name == 'undoWallRejection'), hasLength(1));
      expect(
        callables.requests.where((r) => r.name == 'getWallResubmissionContext'),
        hasLength(contextCallsBeforeUndo),
      );
    });

    test('cachedPendingWalls applies active optimistic overlay and patches confirmed scheduled approval', () async {
      final DateTime futureRelease = DateTime.now().toUtc().add(const Duration(days: 2));
      client.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
        'w1': <String, dynamic>{'review': false},
        'w-sched': <String, dynamic>{'review': false, 'releaseAt': futureRelease, 'dropReserved': true},
      };
      client.watchedDocs = <({String id, Map<String, dynamic> data})>[
        (id: 'w1', data: <String, dynamic>{'review': false}),
        (id: 'w-sched', data: <String, dynamic>{'review': false, 'releaseAt': futureRelease, 'dropReserved': true}),
      ];

      final List<FirestoreDocument> emitted = await holdPendingWatch();
      expect(repository.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['w1', 'w-sched']);

      // Optimistic overlay hides w1 immediately before server confirmation.
      final void Function() detach = repository.attachPendingWallsOverlay(
        (List<FirestoreDocument> docs) => docs.where((FirestoreDocument d) => d.id != 'w1').toList(growable: false),
      );
      expect(repository.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['w-sched']);

      // Clearing overlay restores raw snapshot.
      detach();
      expect(repository.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['w1', 'w-sched']);

      // Scheduled approval patches cachedPendingWalls directly with releaseApprovedAt and removes dropReserved.
      final bool scheduled = await repository.approveWall(emitted.last);
      expect(scheduled, isTrue);
      final FirestoreDocument cachedSched = repository.cachedPendingWalls.firstWhere(
        (FirestoreDocument w) => w.id == 'w-sched',
      );
      expect(cachedSched.payload['releaseApprovedAt'], isA<DateTime>());
      expect(cachedSched.payload.containsKey('dropReserved'), isFalse);
    });

    test('the warm seed stays available only while there is a pending wall listener', () async {
      client.watchedDocs = [
        (id: 'w1', data: {'review': false}),
      ];
      await holdPendingWatch();
      final other = repository.watchPendingWalls().listen((_) {});
      await other.cancel();
      expect(repository.cachedPendingWalls.map((wall) => wall.id), ['w1']);
      final freshRepo = AdminModerationRepository.withCaller(client, callables.call);
      expect((await freshRepo.watchPendingWalls().first).single.id, 'w1');
      expect(freshRepo.cachedPendingWalls, isEmpty);
    });

    for (final reject in [false, true]) {
      test('confirmed ${reject ? 'rejection' : 'approval'} undo invalidates an incomplete warm seed', () async {
        client.docs[FirebaseCollections.walls] = {
          'w1': {'review': false},
          'w2': {'review': false},
        };
        client.watchedDocs = [
          (id: 'w1', data: {'review': false}),
          (id: 'w2', data: {'review': false}),
        ];
        final walls = await holdPendingWatch();
        if (reject) {
          await repository.rejectWall(walls.first, reason: 'Violation');
          expect(repository.cachedPendingWalls.map((wall) => wall.id), ['w2']);
          await repository.undoRejectWall(walls.first);
        } else {
          await repository.approveWall(walls.first);
          expect(repository.cachedPendingWalls.map((wall) => wall.id), ['w2']);
          await repository.undoApproveWall(walls.first);
        }
        expect(repository.cachedPendingWalls, isEmpty);
      });
    }
  });
}
