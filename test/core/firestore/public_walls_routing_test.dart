// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types

import 'dart:async';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

class _MockSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _MockBatch extends Mock implements WriteBatch {}

const FirestoreFilter _reviewed = FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true);
const FirestoreQuerySpec _publicList = FirestoreQuerySpec(
  collection: 'walls',
  sourceTag: 'test.public',
  filters: <FirestoreFilter>[_reviewed],
);
const FirestoreQuerySpec _pendingList = FirestoreQuerySpec(
  collection: 'walls',
  sourceTag: 'test.pending',
  filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: false)],
);

/// A Firestore whose every read answers with [name], so a result tells which instance served it.
class _Side {
  _Side(String name) {
    final _MockQueryDoc row = _MockQueryDoc();
    when(() => row.id).thenReturn(name);
    when(() => row.exists).thenReturn(true);
    when(row.data).thenReturn(<String, dynamic>{});
    when(() => rows.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[row]);
    final _MockMetadata metadata = _MockMetadata();
    when(() => metadata.isFromCache).thenReturn(false);
    when(() => rows.metadata).thenReturn(metadata);
    final _MockSnapshot one = _MockSnapshot();
    when(() => one.id).thenReturn(name);
    when(() => one.exists).thenReturn(true);
    when(one.data).thenReturn(<String, dynamic>{});

    when(() => firestore.collection(any())).thenReturn(collection);
    when(() => collection.where(any(), isEqualTo: any(named: 'isEqualTo'))).thenReturn(collection);
    when(() => collection.startAfterDocument(any())).thenReturn(collection);
    when(() => collection.get(any())).thenAnswer((_) async => rows);
    when(collection.get).thenAnswer((_) async => rows);
    when(() => collection.snapshots()).thenAnswer((_) => Stream.value(rows));
    when(() => collection.doc(any())).thenReturn(doc);
    when(() => doc.get(any())).thenAnswer((_) async => one);
    when(doc.get).thenAnswer((_) async => one);
    when(() => doc.update(any())).thenAnswer((_) async {});
    when(firestore.batch).thenReturn(batch);
    when(batch.commit).thenAnswer((_) async {});
  }

  final _MockFirestore firestore = _MockFirestore();
  final _MockCollection collection = _MockCollection();
  final _MockQuerySnapshot rows = _MockQuerySnapshot();
  final _MockDoc doc = _MockDoc();
  final _MockBatch batch = _MockBatch();
}

void main() {
  late _Side account;
  late _Side public;
  late FirestoreTrackedClient client;

  FirestoreTrackedClient build(Future<FirebaseFirestore?> Function()? publicWalls) =>
      FirestoreTrackedClient(account.firestore, const NoopFirestoreTelemetrySink(), publicWalls: publicWalls);

  Future<List<String>> ids(FirestoreQuerySpec spec) => client.query<String>(spec, (_, id) => id);

  setUpAll(() {
    registerFallbackValue(const GetOptions());
    registerFallbackValue(_MockSnapshot());
  });

  setUp(() {
    account = _Side('account');
    public = _Side('public');
    client = build(() async => public.firestore);
  });

  test('a list of public walls reads the instance with no disk copy, from the server', () async {
    expect(await ids(_publicList), <String>['public']);

    final GetOptions options = verify(() => public.collection.get(captureAny())).captured.single as GetOptions;
    expect(options.source, Source.server);
    verifyNever(() => account.firestore.collection(any()));
  });

  test('every other read and write stays on the signed-in instance', () async {
    expect(await ids(_pendingList), <String>['account']);
    expect(await ids(const FirestoreQuerySpec(collection: 'walls', sourceTag: 't')), <String>['account']);
    expect(
      await ids(
        const FirestoreQuerySpec(collection: 'rejectedWalls', sourceTag: 't', filters: <FirestoreFilter>[_reviewed]),
      ),
      <String>['account'],
    );
    expect(await client.getById<String>('walls', 'w', (_, id) => id, sourceTag: 't'), 'account');
    expect(await client.watchQuery<String>(_publicList, (_, id) => id).first, <String>['account']);
    await client.updateDoc('walls', 'w', <String, dynamic>{'title': 'x'}, sourceTag: 't');
    verify(() => account.doc.update(any())).called(1);

    verifyNever(() => public.firestore.collection(any()));
  });

  test('a list that the app saves nowhere else stays on the instance with a disk copy', () async {
    const FirestoreQuerySpec spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.kept',
      filters: <FirestoreFilter>[_reviewed],
      keepOnDevice: true,
    );
    expect(await ids(spec), <String>['account']);
    verify(() => account.collection.get()).called(1);
    verifyNever(() => public.firestore.collection(any()));
  });

  test('without the second app, a list of public walls works as before', () async {
    for (final Future<FirebaseFirestore?> Function()? missing in <Future<FirebaseFirestore?> Function()?>[
      null,
      () async => null,
    ]) {
      client = build(missing);
      expect(await ids(_publicList), <String>['account']);
    }
    verify(() => account.collection.get()).called(2);
  });

  test('offline is an error, not an empty list', () async {
    final _MockQuerySnapshot nothing = _MockQuerySnapshot();
    when(() => nothing.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    // What the SDK does offline without a disk copy: a plain get answers from the empty cache, a server get fails.
    when(public.collection.get).thenAnswer((_) async => nothing);
    when(
      () => public.collection.get(any(that: isA<GetOptions>())),
    ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    await expectLater(
      ids(_publicList),
      throwsA(isA<FirestoreError>().having((error) => error.code, 'code', 'unavailable')),
    );
  });

  group('when the second instance does not answer', () {
    late Completer<QuerySnapshot<Map<String, dynamic>>> slow;
    setUp(() {
      slow = Completer<QuerySnapshot<Map<String, dynamic>>>();
      when(() => public.collection.get(any())).thenAnswer((_) => slow.future);
    });

    test('offline, the default instance ends the wait after three seconds', () {
      when(
        () => account.collection.get(any()),
      ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
      fakeAsync((async) {
        Object? error;
        ids(_publicList).then<void>((_) {}, onError: (Object e) => error = e);
        async.elapse(const Duration(milliseconds: 2900));
        expect(error, isNull);
        verifyNever(() => account.firestore.collection(any()));
        async.elapse(const Duration(milliseconds: 200));
        expect(error, isA<FirestoreError>().having((e) => e.code, 'code', 'unavailable'));
      });
      final GetOptions options = verify(() => account.collection.get(captureAny())).captured.single as GetOptions;
      expect(options.source, Source.server, reason: 'a plain get would answer an empty list');
    });

    test('on a slow network, the first answer wins', () {
      fakeAsync((async) {
        List<String>? result;
        ids(_publicList).then((value) => result = value);
        async.elapse(const Duration(seconds: 4));
        expect(result, <String>['account']);
      });
    });

    test('a fast non-unavailable error from the default instance does not cancel a slow public read', () {
      when(
        () => account.collection.get(any()),
      ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'internal'));
      fakeAsync((async) {
        final Completer<QuerySnapshot<Map<String, dynamic>>> slowPublic =
            Completer<QuerySnapshot<Map<String, dynamic>>>();
        when(() => public.collection.get(any())).thenAnswer((_) => slowPublic.future);
        List<String>? result;
        Object? error;
        ids(_publicList).then<void>((value) => result = value, onError: (Object e) => error = e);
        async.elapse(const Duration(seconds: 3));
        expect(error, isNull);
        expect(result, isNull);
        slowPublic.complete(public.rows);
        async.flushMicrotasks();
        expect(error, isNull);
        expect(result, <String>['public']);
      });
    });

    test('a late error from the public instance does not cancel a slow default read', () {
      fakeAsync((async) {
        final Completer<QuerySnapshot<Map<String, dynamic>>> slowPublic =
            Completer<QuerySnapshot<Map<String, dynamic>>>();
        final Completer<QuerySnapshot<Map<String, dynamic>>> slowAccount =
            Completer<QuerySnapshot<Map<String, dynamic>>>();
        when(() => public.collection.get(any())).thenAnswer((_) => slowPublic.future);
        when(() => account.collection.get(any())).thenAnswer((_) => slowAccount.future);
        List<String>? result;
        Object? error;
        ids(_publicList).then<void>((value) => result = value, onError: (Object e) => error = e);
        async.elapse(const Duration(seconds: 3));
        slowPublic.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
        async.flushMicrotasks();
        expect(error, isNull);
        expect(result, isNull);
        slowAccount.complete(account.rows);
        async.flushMicrotasks();
        expect(error, isNull);
        expect(result, <String>['account']);
      });
    });

    test('both sides failing after three seconds reports an error with no unhandled async error', () {
      when(
        () => account.collection.get(any()),
      ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'internal'));
      final List<Object> unhandled = <Object>[];
      Object? error;
      runZonedGuarded(() {
        fakeAsync((async) {
          final Completer<QuerySnapshot<Map<String, dynamic>>> zonedSlow =
              Completer<QuerySnapshot<Map<String, dynamic>>>();
          when(() => public.collection.get(any())).thenAnswer((_) => zonedSlow.future);
          ids(_publicList).then<void>((_) {}, onError: (Object e) => error = e);
          async.elapse(const Duration(seconds: 3));
          expect(error, isNull);
          zonedSlow.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'deadline-exceeded'));
          async.flushMicrotasks();
        });
      }, (Object e, StackTrace _) => unhandled.add(e));
      expect(unhandled, isEmpty);
      expect(error, isA<FirestoreError>().having((e) => e.code, 'code', 'internal'));
    });

    test('a late error from the losing public read does not become an unhandled async error', () {
      final List<Object> unhandled = <Object>[];
      List<String>? result;
      runZonedGuarded(() {
        fakeAsync((async) {
          final Completer<QuerySnapshot<Map<String, dynamic>>> zonedSlow =
              Completer<QuerySnapshot<Map<String, dynamic>>>();
          when(() => public.collection.get(any())).thenAnswer((_) => zonedSlow.future);
          ids(_publicList).then((value) => result = value);
          async.elapse(const Duration(seconds: 4));
          zonedSlow.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
          async.flushMicrotasks();
        });
      }, (Object e, StackTrace _) => unhandled.add(e));
      expect(unhandled, isEmpty);
      expect(result, <String>['account']);
    });
  });

  test('an error from the public instance before three seconds fails without asking the default', () async {
    when(
      () => public.collection.get(any()),
    ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    await expectLater(ids(_publicList), throwsA(isA<FirestoreError>().having((e) => e.code, 'code', 'unavailable')));
    verifyNever(() => account.firestore.collection(any()));
  });

  test('keepOnDevice does not reuse a cached read from the public instance', () async {
    const FirestoreQuerySpec publicSpec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.public.cached',
      filters: <FirestoreFilter>[_reviewed],
      cachePolicy: FirestoreCachePolicy.memoryFirst,
    );
    const FirestoreQuerySpec keptSpec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.kept.cached',
      filters: <FirestoreFilter>[_reviewed],
      cachePolicy: FirestoreCachePolicy.memoryFirst,
      keepOnDevice: true,
    );
    expect(await ids(publicSpec), <String>['public']);
    expect(await ids(keptSpec), <String>['account']);
    verify(() => account.collection.get()).called(1);
  });

  test('queryUnaryServer preserves keepOnDevice', () async {
    const FirestoreQuerySpec keptSpec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.kept.server',
      filters: <FirestoreFilter>[_reviewed],
      keepOnDevice: true,
    );
    expect(await client.queryUnaryServer<String>(keptSpec, (_, id) => id), <String>['account']);
    verifyNever(() => public.firestore.collection(any()));
  });

  test('a failed read is not kept, so the next one works when the network is back', () async {
    const FirestoreQuerySpec spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.recover',
      filters: <FirestoreFilter>[_reviewed],
      cachePolicy: FirestoreCachePolicy.memoryFirst,
    );
    final Future<QuerySnapshot<Map<String, dynamic>>> online = public.collection.get(const GetOptions());
    when(
      () => public.collection.get(any()),
    ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    await expectLater(ids(spec), throwsA(isA<FirestoreError>()));

    when(() => public.collection.get(any())).thenAnswer((_) => online);
    expect(await ids(spec), <String>['public']);
  });

  group('with Firebase', () {
    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupFirebaseCoreMocks();
    });

    test('the second app does not open before the default app, and does not throw', () async {
      expect(await openPublicWallsFirestore(), isNull);
    });

    test('the second app has the same project and keeps no disk copy', () async {
      await Firebase.initializeApp();
      final FirebaseFirestore? firestore = await openPublicWallsFirestore();

      expect(firestore!.app.name, 'publicWalls');
      expect(firestore.app.options.projectId, Firebase.app().options.projectId);
      expect(firestore.settings.persistenceEnabled, isFalse);
      expect(FirebaseFirestore.instance.settings.persistenceEnabled, isNot(isFalse));

      final FirebaseFirestore? reopened = await openPublicWallsFirestore();
      expect(reopened!.app.name, 'publicWalls');
      expect(reopened.settings.persistenceEnabled, isFalse);
    });

    test('a cursor document of one instance gives the same page on the other', () async {
      await Firebase.initializeApp();
      final FirebaseFirestore other = (await openPublicWallsFirestore())!;
      final _MockSnapshot cursor = _MockSnapshot();
      when(() => cursor.exists).thenReturn(true);
      when(() => cursor.id).thenReturn('wall-24');
      when(() => cursor.get(any())).thenReturn(Timestamp.fromMillisecondsSinceEpoch(24));

      Map<String, dynamic> page(FirebaseFirestore firestore) =>
          firestore.collection('walls').orderBy('createdAt', descending: true).startAfterDocument(cursor).parameters;

      expect(page(other)['startAfter'], page(FirebaseFirestore.instance)['startAfter']);
      expect(page(other)['startAfter'], <Object>[Timestamp.fromMillisecondsSinceEpoch(24), 'wall-24']);
    });
  });
}
