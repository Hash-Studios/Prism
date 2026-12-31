// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types

import 'dart:async';
import 'dart:io';

import 'package:Prism/core/di/injection_module.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

class _MockSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _MockSnapshotMetadata extends Mock implements SnapshotMetadata {}

class _MockAggregateQuery extends Mock implements AggregateQuery {}

class _MockAggregateQuerySnapshot extends Mock implements AggregateQuerySnapshot {}

class _MockTransaction extends Mock implements Transaction {}

class _TestAppModule extends AppModule {}

class _RecordingSink implements FirestoreTelemetrySink {
  final List<FirestoreTelemetryEvent> events = <FirestoreTelemetryEvent>[];

  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {
    events.add(event);
  }
}

/// Opt-in memory window for tests that exercise the doc cache.
const Duration _docWindow = Duration(seconds: 20);

FirebaseException _permissionDenied() => FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');

void main() {
  test('a document id filter uses FieldPath.documentId', () {
    expect(firestoreQueryField(firestoreDocumentIdField), FieldPath.documentId);
    expect(firestoreQueryField('createdAt'), 'createdAt');
  });

  late _MockFirestore firestore;
  late _MockCollection collection;
  late _MockDoc doc;
  late _RecordingSink sink;
  late FirestoreTrackedClient client;

  setUpAll(() {
    registerFallbackValue(SetOptions(merge: false));
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(const Settings());
    registerFallbackValue((Transaction _) => Future<void>.value());
  });

  setUp(() {
    firestore = _MockFirestore();
    collection = _MockCollection();
    doc = _MockDoc();
    sink = _RecordingSink();
    client = FirestoreTrackedClient(firestore, sink);
    when(() => firestore.collection('walls')).thenReturn(collection);
    when(() => collection.doc('a')).thenReturn(doc);
  });

  test('reviewed wall queries require fully redacted original provenance', () async {
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    when(() => collection.where('review', isEqualTo: true)).thenReturn(query);
    when(() => query.where('originalProtected', isEqualTo: true)).thenReturn(query);
    const redactedFields = <String>['wallpaper_url', 'wallpaper_path', 'wallpaper_sha', 'thumb_path', 'thumb_sha'];
    for (final field in redactedFields) {
      when(() => query.where(field, isEqualTo: '')).thenReturn(query);
    }
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);

    await client.query<String>(
      const FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'test.public_redaction',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true)],
      ),
      (data, id) => id,
    );

    verify(() => query.where('originalProtected', isEqualTo: true)).called(1);
    for (final field in redactedFields) {
      verify(() => query.where(field, isEqualTo: '')).called(1);
    }
  });

  test('serverOnly uses Source.server and never reuses an earlier result', () async {
    final snapshot = _MockQuerySnapshot();
    when(() => snapshot.docs).thenReturn([]);
    when(() => collection.get(const GetOptions(source: Source.server))).thenAnswer((_) async => snapshot);
    const spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.canonical',
      cachePolicy: FirestoreCachePolicy.serverOnly,
      dedupeWindowMs: 10000,
    );
    expect(await client.query<String>(spec, (_, id) => id), isEmpty);
    expect(await client.query<String>(spec, (_, id) => id), isEmpty);
    verify(() => collection.get(const GetOptions(source: Source.server))).called(2);
    verifyNever(() => collection.get());
  });

  test('deferred Firestore access does not happen while constructing the client', () async {
    var factoryCalls = 0;
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        throw StateError('Firestore setup failed');
      },
      sink,
      waitUntilReady: () async => true,
    );

    expect(factoryCalls, 0);
    await expectLater(
      deferredClient.query<String>(
        const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.offline'),
        (data, id) => id,
      ),
      throwsA(isA<FirestoreError>()),
    );
    expect(factoryCalls, 1);
    expect(sink.events.single.sourceTag, 'test.offline');
    expect(sink.events.single.success, isFalse);
  });

  test('the DI Firestore client can be constructed without a Firebase app', () async {
    final client = _TestAppModule().firestoreClient(sink);

    await expectLater(
      client.query<String>(
        const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.no_firebase_app'),
        (data, id) => id,
      ),
      throwsA(isA<FirestoreError>()),
    );
    expect(sink.events.single.sourceTag, 'test.no_firebase_app');
    expect(sink.events.single.success, isFalse);
  });

  test('watchQueryWithMetadata defers Firestore setup and reports setup failures through the stream', () async {
    var factoryCalls = 0;
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        throw StateError('Firestore setup failed');
      },
      sink,
      waitUntilReady: () async => true,
    );

    final Stream<({List<String> items, bool isFromCache})> stream = deferredClient.watchQueryWithMetadata<String>(
      const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.watch_offline', isStream: true),
      (data, id) => id,
    );

    expect(factoryCalls, 0);
    await expectLater(stream, emitsError(isA<FirestoreError>()));

    expect(factoryCalls, 1);
    expect(sink.events, hasLength(1));
    expect(sink.events.single.operation, FirestoreOperation.streamSubscribe);
    expect(sink.events.single.sourceTag, 'test.watch_offline');
    expect(sink.events.single.success, isFalse);
  });

  test('watchQueryWithMetadata includes metadata changes and preserves cancellation', () async {
    var cancelled = false;
    final StreamController<QuerySnapshot<Map<String, dynamic>>> snapshots =
        StreamController<QuerySnapshot<Map<String, dynamic>>>(onCancel: () => cancelled = true);
    when(() => collection.snapshots(includeMetadataChanges: true)).thenAnswer((_) => snapshots.stream);

    final cacheSnapshot = _MockQuerySnapshot();
    final cacheMetadata = _MockSnapshotMetadata();
    when(() => cacheSnapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    when(() => cacheSnapshot.metadata).thenReturn(cacheMetadata);
    when(() => cacheMetadata.isFromCache).thenReturn(true);

    final serverSnapshot = _MockQuerySnapshot();
    final serverMetadata = _MockSnapshotMetadata();
    when(() => serverSnapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    when(() => serverSnapshot.metadata).thenReturn(serverMetadata);
    when(() => serverMetadata.isFromCache).thenReturn(false);

    final Stream<({List<String> items, bool isFromCache})> stream = client.watchQueryWithMetadata<String>(
      const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.watch_metadata', isStream: true),
      (data, id) => id,
    );

    final Future<void> expectation = expectLater(
      stream,
      emitsInOrder(<Matcher>[
        isA<({List<String> items, bool isFromCache})>()
            .having((record) => record.items, 'items', isEmpty)
            .having((record) => record.isFromCache, 'isFromCache', isTrue),
        isA<({List<String> items, bool isFromCache})>()
            .having((record) => record.items, 'items', isEmpty)
            .having((record) => record.isFromCache, 'isFromCache', isFalse),
      ]),
    );
    snapshots
      ..add(cacheSnapshot)
      ..add(serverSnapshot);
    await expectation;
    verify(() => collection.snapshots(includeMetadataChanges: true)).called(1);
    expect(cancelled, isTrue);
  });

  test('query maps document id range filters and order without treating __name__ as a data field', () async {
    final _MockQuery query = _MockQuery();
    final _MockQuerySnapshot snapshot = _MockQuerySnapshot();
    final DateTime rangeStart = DateTime.utc(2026);
    when(() => collection.where(FieldPath.documentId, isGreaterThanOrEqualTo: 'a')).thenReturn(query);
    when(() => query.where(FieldPath.documentId, isLessThanOrEqualTo: 'z')).thenReturn(query);
    when(() => query.where('createdAt', isGreaterThan: rangeStart)).thenReturn(query);
    when(() => query.orderBy(FieldPath.documentId, descending: true)).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);

    await client.query<String>(
      FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'test.document-id-range',
        filters: <FirestoreFilter>[
          const FirestoreFilter(
            field: firestoreDocumentIdField,
            op: FirestoreFilterOp.isGreaterThanOrEqualTo,
            value: 'a',
          ),
          const FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.isLessThanOrEqualTo, value: 'z'),
          FirestoreFilter(field: 'createdAt', op: FirestoreFilterOp.isGreaterThan, value: rangeStart),
        ],
        orderBy: <FirestoreOrderBy>[const FirestoreOrderBy(field: firestoreDocumentIdField, descending: true)],
      ),
      (data, id) => id,
    );

    verify(() => collection.where(FieldPath.documentId, isGreaterThanOrEqualTo: 'a')).called(1);
    verify(() => query.where(FieldPath.documentId, isLessThanOrEqualTo: 'z')).called(1);
    verify(() => query.where('createdAt', isGreaterThan: rangeStart)).called(1);
    verify(() => query.orderBy(FieldPath.documentId, descending: true)).called(1);
    verifyNever(() => collection.where('__name__', isGreaterThanOrEqualTo: 'a'));
    verifyNever(() => query.where('__name__', isLessThanOrEqualTo: 'z'));
    verifyNever(() => query.orderBy('__name__', descending: true));
  });

  test('watchQuery surfaces a stream failure as FirestoreError and records it', () async {
    when(
      () => collection.snapshots(includeMetadataChanges: false),
    ).thenAnswer((_) => Stream<QuerySnapshot<Map<String, dynamic>>>.error(_permissionDenied()));

    final Stream<List<String>> stream = client.watchQuery<String>(
      const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.watch', isStream: true),
      (data, id) => id,
    );

    await expectLater(stream, emitsError(isA<FirestoreError>().having((e) => e.code, 'code', 'permission-denied')));
    final FirestoreTelemetryEvent failure = sink.events.last;
    expect(failure.operation, FirestoreOperation.streamSubscribe);
    expect(failure.success, isFalse);
    expect(failure.errorCode, 'permission-denied');
    verify(() => collection.snapshots(includeMetadataChanges: false)).called(1);
  });

  test('a failed stale-while-revalidate refresh is recorded and does not escape as an unhandled error', () async {
    DateTime now = DateTime.utc(2026, 6, 1, 12);
    final timedClient = FirestoreTrackedClient(firestore, sink, clock: () => now);
    final snapshot = _MockQuerySnapshot();
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    var calls = 0;
    when(() => collection.get()).thenAnswer((_) async {
      if (++calls == 1) return snapshot;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });
    const spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.swr',
      cachePolicy: FirestoreCachePolicy.staleWhileRevalidate,
    );

    await timedClient.query<String>(spec, (data, id) => id);
    // Fresh hit within 30s TTL must NOT trigger a background refresh.
    now = now.add(const Duration(seconds: 10));
    expect(await timedClient.query<String>(spec, (data, id) => id), isEmpty);
    await pumpEventQueue();
    expect(calls, 1);

    // Past 30s TTL (stale): serves cached result immediately and triggers a background refresh.
    now = now.add(const Duration(seconds: 25));
    expect(await timedClient.query<String>(spec, (data, id) => id), isEmpty);
    await pumpEventQueue();

    expect(calls, 2);
    expect(sink.events.last.success, isFalse);
    expect(sink.events.last.errorCode, 'unavailable');
  });

  test('setDoc emits success telemetry with the doc id', () async {
    when(() => doc.set(any(), any())).thenAnswer((_) async {});

    await client.setDoc('walls', 'a', <String, dynamic>{'x': 1}, sourceTag: 'test.set');

    final FirestoreTelemetryEvent event = sink.events.single;
    expect(event.operation, FirestoreOperation.set);
    expect(event.sourceTag, 'test.set');
    expect(event.docId, 'a');
    expect(event.success, isTrue);
  });

  test('permission-denied names the operation, collection and source tag without document ids', () async {
    when(() => firestore.collection('usersv2/user-1/history')).thenReturn(collection);
    when(() => collection.doc('secret-doc')).thenReturn(doc);
    when(() => doc.get()).thenThrow(_permissionDenied());

    await expectLater(
      client.getById<String>('usersv2/user-1/history', 'secret-doc', (data, id) => id, sourceTag: 'history.read'),
      throwsA(
        isA<FirestoreError>()
            .having((error) => error.code, 'code', 'permission-denied')
            .having((error) => error.operation, 'operation', 'docGet')
            .having((error) => error.collection, 'collection', 'usersv2/{id}/history')
            .having((error) => error.sourceTag, 'sourceTag', 'history.read')
            .having((error) => error.toString(), 'message', contains('operation: docGet'))
            .having((error) => error.toString(), 'message', contains('collection: usersv2/{id}/history'))
            .having((error) => error.toString(), 'message', contains('sourceTag: history.read'))
            .having((error) => error.toString(), 'message', isNot(contains('user-1')))
            .having((error) => error.toString(), 'message', isNot(contains('secret-doc'))),
      ),
    );
  });

  test('metadata invalidation does not let an older in-flight query restore stale memory data', () async {
    final oldSnapshot = _MockQuerySnapshot();
    final newSnapshot = _MockQuerySnapshot();
    final oldDoc = _MockQueryDoc();
    final newDoc = _MockQueryDoc();
    when(() => oldDoc.id).thenReturn('a');
    when(() => newDoc.id).thenReturn('a');
    when(() => oldDoc.exists).thenReturn(true);
    when(() => newDoc.exists).thenReturn(true);
    when(() => oldDoc.data()).thenReturn({'title': 'Old title'});
    when(() => newDoc.data()).thenReturn({'title': 'New title'});
    when(() => oldSnapshot.docs).thenReturn([oldDoc]);
    when(() => newSnapshot.docs).thenReturn([newDoc]);
    final oldRequest = Completer<QuerySnapshot<Map<String, dynamic>>>();
    var calls = 0;
    when(() => collection.get()).thenAnswer((_) async => ++calls == 1 ? await oldRequest.future : newSnapshot);
    const spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.metadata.invalidate',
      cachePolicy: FirestoreCachePolicy.memoryFirst,
    );
    final oldRead = client.query<String>(spec, (data, _) => data['title'] as String);
    await pumpEventQueue();
    client.invalidateQueryCache();
    expect(await client.query<String>(spec, (data, _) => data['title'] as String), ['New title']);
    oldRequest.complete(oldSnapshot);
    expect(await oldRead, ['Old title']);
    expect(await client.query<String>(spec, (data, _) => data['title'] as String), ['New title']);
    expect(calls, 2);
  });

  test('updateDoc maps a failure to FirestoreError and emits failure telemetry', () async {
    when(() => doc.update(any())).thenThrow(_permissionDenied());

    await expectLater(
      client.updateDoc('walls', 'a', <String, dynamic>{'x': 1}, sourceTag: 'test.update'),
      throwsA(isA<FirestoreError>().having((e) => e.code, 'code', 'permission-denied')),
    );

    final FirestoreTelemetryEvent event = sink.events.single;
    expect(event.operation, FirestoreOperation.update);
    expect(event.success, isFalse);
    expect(event.errorCode, 'permission-denied');
  });

  test('getById reports a hit count and returns null for a missing doc', () async {
    final _MockSnapshot snapshot = _MockSnapshot();
    when(() => snapshot.exists).thenReturn(false);
    when(() => doc.get()).thenAnswer((_) async => snapshot);

    final String? result = await client.getById<String>('walls', 'a', (data, id) => id, sourceTag: 'test.get');

    expect(result, isNull);
    expect(sink.events.single.operation, FirestoreOperation.docGet);
    expect(sink.events.single.resultCount, 0);
  });

  test('getById returns a cache-first hit without making a network read', () async {
    final _MockSnapshot snapshot = _MockSnapshot();
    when(() => snapshot.exists).thenReturn(true);
    when(() => snapshot.data()).thenReturn(<String, dynamic>{'name': 'cached'});
    when(() => snapshot.id).thenReturn('a');
    when(() => doc.get(const GetOptions(source: Source.cache))).thenAnswer((_) async => snapshot);

    final String? name = await client.getById<String>(
      'walls',
      'a',
      (data, id) => '${data['name']}:$id',
      sourceTag: 'test.cache-hit',
      preferCacheFirst: true,
    );

    expect(name, 'cached:a');
    expect(sink.events.single.success, isTrue);
    verify(() => doc.get(const GetOptions(source: Source.cache))).called(1);
    verifyNever(() => doc.get());
  });

  test('getById falls back to the network when the local cache is unavailable', () async {
    final _MockSnapshot snapshot = _MockSnapshot();
    when(() => doc.get(const GetOptions(source: Source.cache))).thenThrow(StateError('cache unavailable'));
    when(() => snapshot.exists).thenReturn(true);
    when(() => snapshot.data()).thenReturn(<String, dynamic>{'name': 'server'});
    when(() => snapshot.id).thenReturn('a');
    when(() => doc.get()).thenAnswer((_) async => snapshot);

    final String? name = await client.getById<String>(
      'walls',
      'a',
      (data, id) => '${data['name']}:$id',
      sourceTag: 'test.cache-fallback',
      preferCacheFirst: true,
    );

    expect(name, 'server:a');
    expect(sink.events.single.success, isTrue);
    verify(() => doc.get()).called(1);
  });

  test('query adapts document-ID filters to FieldPath.documentId', () async {
    final _MockQuery query = _MockQuery();
    final _MockQuerySnapshot snapshot = _MockQuerySnapshot();
    when(() => firestore.collection('drawTickets')).thenReturn(collection);
    when(() => collection.where(FieldPath.documentId, isEqualTo: '2026-W42_u1')).thenReturn(query);
    when(() => query.where('uid', isEqualTo: 'u1')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);

    await client.query<String>(
      const FirestoreQuerySpec(
        collection: 'drawTickets',
        sourceTag: 'test.document_id_filter',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.isEqualTo, value: '2026-W42_u1'),
          FirestoreFilter(field: 'uid', op: FirestoreFilterOp.isEqualTo, value: 'u1'),
        ],
      ),
      (data, id) => id,
    );

    verify(() => collection.where(FieldPath.documentId, isEqualTo: '2026-W42_u1')).called(1);
    verify(() => query.where('uid', isEqualTo: 'u1')).called(1);
  });

  test('runBatch failure is mapped and recorded under an empty collection', () async {
    final WriteBatch batch = _MockBatch();
    when(() => firestore.batch()).thenReturn(batch);
    when(() => batch.commit()).thenThrow(_permissionDenied());

    await expectLater(client.runBatch((b) async {}, sourceTag: 'test.batch'), throwsA(isA<FirestoreError>()));

    expect(sink.events.single.collection, '');
    expect(sink.events.single.success, isFalse);
  });

  test('deferred client waits for Firebase readiness before the first read', () async {
    final Completer<bool> ready = Completer<bool>();
    var factoryCalls = 0;
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        return firestore;
      },
      sink,
      waitUntilReady: () => ready.future,
    );
    final snapshot = _MockSnapshot();
    when(() => snapshot.exists).thenReturn(true);
    when(() => snapshot.id).thenReturn('a');
    when(() => snapshot.data()).thenReturn(<String, dynamic>{'name': 'x'});
    when(() => doc.get()).thenAnswer((_) async => snapshot);

    final Future<String?> result = deferredClient.getById<String>(
      'walls',
      'a',
      (data, id) => '${data['name']}:$id',
      sourceTag: 'test.ready',
    );
    await Future<void>.delayed(Duration.zero);
    expect(factoryCalls, 0);

    ready.complete(true);

    expect(await result, 'x:a');
    expect(sink.events.single.success, isTrue);
  });

  test('deferred client watchQuery subscribes only after Firebase is ready', () async {
    final Completer<bool> ready = Completer<bool>();
    var factoryCalls = 0;
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        return firestore;
      },
      sink,
      waitUntilReady: () => ready.future,
    );
    final snapshots = StreamController<QuerySnapshot<Map<String, dynamic>>>();
    final emptySnapshot = _MockQuerySnapshot();
    final metadata = _MockSnapshotMetadata();
    when(() => emptySnapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
    when(() => emptySnapshot.metadata).thenReturn(metadata);
    when(() => metadata.isFromCache).thenReturn(false);
    when(() => collection.snapshots(includeMetadataChanges: false)).thenAnswer((_) => snapshots.stream);

    final Future<List<String>> first = deferredClient
        .watchQuery<String>(
          const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.watch_ready', isStream: true),
          (data, id) => id,
        )
        .first;
    await Future<void>.delayed(Duration.zero);
    expect(factoryCalls, 0);

    ready.complete(true);
    await Future<void>.delayed(Duration.zero);
    snapshots.add(emptySnapshot);

    expect(await first, isEmpty);
    await snapshots.close();
  });

  test('telemetry durationMs excludes the readiness wait', () async {
    final Completer<bool> ready = Completer<bool>();
    final deferredClient = FirestoreTrackedClient.deferred(() => firestore, sink, waitUntilReady: () => ready.future);
    final snapshot = _MockSnapshot();
    when(() => snapshot.exists).thenReturn(false);
    when(() => doc.get()).thenAnswer((_) async => snapshot);

    final Future<String?> result = deferredClient.getById<String>(
      'walls',
      'a',
      (data, id) => id,
      sourceTag: 'test.duration',
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    ready.complete(true);
    await result;

    expect(sink.events.single.durationMs, lessThan(100));
  });

  test('failed initialization closes a stream with an error without accessing Firestore', () async {
    var factoryCalls = 0;
    when(() => collection.snapshots(includeMetadataChanges: false)).thenAnswer((_) => const Stream.empty());
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        return firestore;
      },
      sink,
      waitUntilReady: () async => false,
    );

    await expectLater(
      deferredClient.watchQuery<String>(
        const FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.init_failed', isStream: true),
        (_, id) => id,
      ),
      emitsInOrder(<Object>[
        emitsError(isA<FirestoreError>().having((error) => error.code, 'code', 'unavailable')),
        emitsDone,
      ]),
    );
    expect(factoryCalls, 0);
    expect(sink.events.map((event) => (event.success, event.errorCode)), <(bool, String?)>[(false, 'unavailable')]);
  });

  test('failed initialization fails a one-shot read as unavailable without accessing Firestore', () async {
    var factoryCalls = 0;
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        throw FirebaseException(plugin: 'core', code: 'no-app');
      },
      sink,
      waitUntilReady: () async => false,
    );

    for (final bool preferCacheFirst in <bool>[false, true]) {
      await expectLater(
        deferredClient.getById<String>(
          'usersv2',
          'u1',
          (_, id) => id,
          sourceTag: 'test.init_failed_read',
          preferCacheFirst: preferCacheFirst,
        ),
        throwsA(
          isA<FirestoreError>()
              .having((error) => error.code, 'code', 'unavailable')
              .having(isNetworkNoise, 'isNetworkNoise', isTrue),
        ),
      );
    }
    expect(factoryCalls, 0);
    expect(sink.events.map((event) => (event.success, event.errorCode)), <(bool, String?)>[
      (false, 'unavailable'),
      (false, 'unavailable'),
    ]);
  });

  test('cancelling before initialization completes promptly and does not attach a listener later', () async {
    final ready = Completer<bool>();
    var factoryCalls = 0;
    final snapshots = StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast();
    final snapshot = _MockQuerySnapshot();
    final document = _MockQueryDoc();
    final metadata = _MockSnapshotMetadata();
    when(() => document.id).thenReturn('kept-creator');
    when(() => document.data()).thenReturn(<String, dynamic>{});
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[document]);
    when(() => snapshot.metadata).thenReturn(metadata);
    when(() => metadata.isFromCache).thenReturn(false);
    when(() => collection.snapshots(includeMetadataChanges: false)).thenAnswer((_) => snapshots.stream);
    final deferredClient = FirestoreTrackedClient.deferred(
      () {
        factoryCalls++;
        return firestore;
      },
      sink,
      waitUntilReady: () => ready.future,
    );
    const spec = FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.cancel_pending', isStream: true);
    final watch = deferredClient
        .watchQuery<String>(spec, (_, id) => id)
        .listen(
          (_) => fail('A cancelled watch must not receive data.'),
          onError: (Object error) => fail('A cancelled watch must not receive errors: $error'),
        );
    await Future<void>.delayed(Duration.zero);
    await watch.cancel().timeout(const Duration(seconds: 1));
    expect(ready.isCompleted, isFalse);
    ready.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(factoryCalls, 0);
    expect(snapshots.hasListener, isFalse);
    expect(sink.events, isEmpty);

    final next = deferredClient.watchQuery<String>(spec, (_, id) => id).first;
    await Future<void>.delayed(Duration.zero);
    snapshots.add(snapshot);
    expect(await next, <String>['kept-creator']);
    expect(factoryCalls, 1);
    expect(sink.events.map((event) => event.success), <bool>[true]);
    expect(snapshots.hasListener, isFalse);
    await snapshots.close();
  });

  testWidgets('production readiness keeps streams alive beyond the bounded read wait and cancels pending watches', (
    tester,
  ) async {
    final ready = Completer<bool>();
    FirebaseInit.setFuture(ready.future);
    var factoryCalls = 0;
    var cancelledFactoryCalls = 0;
    var readFactoryCalls = 0;
    var initialized = false;
    final snapshots = StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast();
    final snapshot = _MockQuerySnapshot();
    final document = _MockQueryDoc();
    final metadata = _MockSnapshotMetadata();
    when(() => document.id).thenReturn('blocked-creator');
    when(() => document.data()).thenReturn(<String, dynamic>{'name': 'Ada'});
    when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[document]);
    when(() => snapshot.metadata).thenReturn(metadata);
    when(() => metadata.isFromCache).thenReturn(false);
    when(() => collection.snapshots(includeMetadataChanges: false)).thenAnswer((_) => snapshots.stream);
    when(() => collection.snapshots(includeMetadataChanges: true)).thenAnswer((_) => snapshots.stream);

    final deferredClient = FirestoreTrackedClient.deferred(() {
      factoryCalls++;
      if (!initialized) throw FirebaseException(plugin: 'core', code: 'no-app');
      return firestore;
    }, sink);
    final cancelledClient = FirestoreTrackedClient.deferred(() {
      cancelledFactoryCalls++;
      return firestore;
    }, sink);
    final boundedClient = FirestoreTrackedClient.deferred(() {
      readFactoryCalls++;
      throw FirebaseException(plugin: 'core', code: 'no-app');
    }, _RecordingSink());
    const spec = FirestoreQuerySpec(collection: 'walls', sourceTag: 'test.delayed_init', isStream: true);
    final values = <List<String>>[];
    final metadataValues = <({List<String> items, bool isFromCache})>[];
    final errors = <Object>[];
    final watch = deferredClient
        .watchQuery<String>(spec, (data, id) => '${data['name']}:$id')
        .listen(values.add, onError: errors.add);
    final metadataWatch = deferredClient
        .watchQueryWithMetadata<String>(spec, (_, id) => id)
        .listen(metadataValues.add, onError: errors.add);
    final cancelledWatch = cancelledClient
        .watchQuery<String>(spec, (_, id) => id)
        .listen((_) => fail('A cancelled watch must not receive snapshots.'), onError: errors.add);
    FirestoreError? readError;
    unawaited(
      boundedClient
          .query<String>(spec, (_, id) => id)
          .then<void>(
            (_) => fail('The bounded read must fail before Firebase becomes ready.'),
            onError: (Object error) {
              readError = error as FirestoreError;
            },
          ),
    );
    await tester.pump();
    unawaited(cancelledWatch.cancel());
    await tester.pump();

    await tester.pump(const Duration(seconds: 4));
    expect(factoryCalls, 0);
    expect(cancelledFactoryCalls, 0);
    expect(snapshots.hasListener, isFalse);
    expect(errors, isEmpty);
    expect(readError?.code, 'unavailable');
    expect(readFactoryCalls, 0);

    initialized = true;
    ready.complete(true);
    await tester.pump();
    snapshots.add(snapshot);
    await tester.pump();
    expect(values, <List<String>>[
      <String>['Ada:blocked-creator'],
    ]);
    expect(metadataValues.single.items, <String>['blocked-creator']);
    expect(metadataValues.single.isFromCache, isFalse);
    expect(errors, isEmpty);
    expect(factoryCalls, 2);
    expect(cancelledFactoryCalls, 0);
    expect(sink.events.map((event) => event.success), <bool>[true, true]);

    unawaited(watch.cancel());
    unawaited(metadataWatch.cancel());
    unawaited(snapshots.close());
    await tester.pump();
    expect(snapshots.hasListener, isFalse);
  });

  group('FirestoreOperation', () {
    test('splits into reads and writes', () {
      expect(FirestoreOperation.values.where((op) => op.isRead), <FirestoreOperation>[
        FirestoreOperation.queryGet,
        FirestoreOperation.docGet,
        FirestoreOperation.streamSubscribe,
      ]);
      expect(FirestoreOperation.set.isWrite, isTrue);
      expect(FirestoreOperation.transaction.isWrite, isTrue);
    });
  });

  group('trimTelemetryFile', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('telemetry_trim'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps the newer half of the lines once past the cap', () async {
      final File file = File('${dir.path}/t.ndjson')
        ..writeAsStringSync('${List.generate(10, (i) => 'l$i').join('\n')}\n');

      await trimTelemetryFile(file, maxBytes: 5);

      expect(file.readAsLinesSync(), <String>['l5', 'l6', 'l7', 'l8', 'l9']);
    });

    test('leaves a small file untouched', () async {
      final File file = File('${dir.path}/t.ndjson')..writeAsStringSync('a\nb\n');

      await trimTelemetryFile(file, maxBytes: 1024);

      expect(file.readAsStringSync(), 'a\nb\n');
    });
  });

  group('cacheKey coalescing and cross-sourceTag sharing', () {
    test('cacheKey ignores sourceTag, cachePolicy, dedupeWindowMs, and isStream while filtersHash preserves them', () {
      const a = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'feature.a',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'cat', op: FirestoreFilterOp.isEqualTo, value: 'amoled')],
        limit: 20,
        cachePolicy: FirestoreCachePolicy.memoryFirst,
        dedupeWindowMs: 5000,
      );
      const b = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'feature.b',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'cat', op: FirestoreFilterOp.isEqualTo, value: 'amoled')],
        limit: 20,
        cachePolicy: FirestoreCachePolicy.staleWhileRevalidate,
        dedupeWindowMs: 30000,
        isStream: true,
      );
      const differentFilter = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'feature.a',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'cat', op: FirestoreFilterOp.isEqualTo, value: 'minimal')],
        limit: 20,
      );

      expect(a.cacheKey, b.cacheKey);
      expect(a.filtersHash, isNot(b.filtersHash));
      expect(a.cacheKey, isNot(differentFilter.cacheKey));
    });

    test('concurrent and sequential identical queries from different sourceTags coalesce and share cache', () async {
      final Completer<QuerySnapshot<Map<String, dynamic>>> pending = Completer<QuerySnapshot<Map<String, dynamic>>>();
      final docSnap = _MockQueryDoc();
      when(() => docSnap.id).thenReturn('w1');
      when(() => docSnap.exists).thenReturn(true);
      when(() => docSnap.data()).thenReturn(<String, dynamic>{'title': 'Neon'});
      final snapshot = _MockQuerySnapshot();
      when(() => snapshot.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[docSnap]);
      when(() => collection.get()).thenAnswer((_) => pending.future);

      const specA = FirestoreQuerySpec(collection: 'walls', sourceTag: 'home.feed');
      const specB = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'explore.feed',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );

      final Future<List<String>> first = client.query<String>(specA, (d, id) => '${d['title']}:$id');
      final Future<List<String>> second = client.query<String>(specB, (d, id) => id);
      pending.complete(snapshot);

      expect(await first, <String>['Neon:w1']);
      expect(await second, <String>['w1']);
      // Subsequent memoryFirst read with a third sourceTag hits the shared cache without hitting Firestore.
      const specC = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'detail.related',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );
      expect(await client.query<String>(specC, (d, id) => '${d['title']}:$id'), <String>['Neon:w1']);
      verify(() => collection.get()).called(1);
    });

    test('serverOnly never coalesces onto an in-flight non-serverOnly query', () async {
      final Completer<QuerySnapshot<Map<String, dynamic>>> nonServer = Completer<QuerySnapshot<Map<String, dynamic>>>();
      final serverDoc = _MockQueryDoc();
      when(() => serverDoc.id).thenReturn('srv');
      when(() => serverDoc.exists).thenReturn(true);
      when(() => serverDoc.data()).thenReturn(<String, dynamic>{});
      final serverSnap = _MockQuerySnapshot();
      when(() => serverSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[serverDoc]);

      when(() => collection.get()).thenAnswer((_) => nonServer.future);
      when(() => collection.get(const GetOptions(source: Source.server))).thenAnswer((_) async => serverSnap);

      final Future<List<String>> normalRead = client.query<String>(
        const FirestoreQuerySpec(collection: 'walls', sourceTag: 'feed', cachePolicy: FirestoreCachePolicy.memoryFirst),
        (_, id) => id,
      );
      final List<String> serverResult = await client.query<String>(
        const FirestoreQuerySpec(
          collection: 'walls',
          sourceTag: 'canonical',
          cachePolicy: FirestoreCachePolicy.serverOnly,
        ),
        (_, id) => id,
      );

      expect(serverResult, <String>['srv']);
      verify(() => collection.get(const GetOptions(source: Source.server))).called(1);

      final emptySnap = _MockQuerySnapshot();
      when(() => emptySnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      nonServer.complete(emptySnap);
      expect(await normalRead, isEmpty);
    });
  });

  group('getById deduplication, TTL LRU cache, and write-through invalidation', () {
    _MockSnapshot docSnap(String id, Map<String, dynamic> data) {
      final snap = _MockSnapshot();
      when(() => snap.exists).thenReturn(true);
      when(() => snap.id).thenReturn(id);
      when(() => snap.data()).thenReturn(data);
      return snap;
    }

    test('coalesces concurrent getById calls by default but never serves a completed read from memory', () async {
      final Completer<DocumentSnapshot<Map<String, dynamic>>> pending =
          Completer<DocumentSnapshot<Map<String, dynamic>>>();
      var calls = 0;
      when(() => doc.get()).thenAnswer((_) {
        calls++;
        return calls == 1
            ? pending.future
            : Future<DocumentSnapshot<Map<String, dynamic>>>.value(docSnap('a', <String, dynamic>{'v': 2}));
      });

      final Future<Map<String, dynamic>?> r1 = client.getById<Map<String, dynamic>>(
        'walls',
        'a',
        (data, _) => data,
        sourceTag: 'reader.one',
      );
      final Future<int?> r2 = client.getById<int>('walls', 'a', (data, _) => data['v'] as int, sourceTag: 'reader.two');
      pending.complete(docSnap('a', <String, dynamic>{'v': 1}));

      expect((await r1)?['v'], 1);
      expect(await r2, 1);
      expect(calls, 1);

      // Server-owned docs (balances, unlocks) must be re-read once the shared read completes.
      expect(await client.getById<int>('walls', 'a', (data, _) => data['v'] as int, sourceTag: 'reader.three'), 2);
      expect(calls, 2);
    });

    test('an explicit cacheWindow serves completed reads from memory until it expires or a write lands', () async {
      DateTime now = DateTime.utc(2026, 6, 1, 12);
      final timedClient = FirestoreTrackedClient(firestore, sink, clock: () => now);
      var calls = 0;
      when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': ++calls}));
      when(() => doc.update(any())).thenAnswer((_) async {});
      Future<int?> read() => timedClient.getById<int>(
        'walls',
        'a',
        (data, _) => data['v'] as int,
        sourceTag: 'r',
        cacheWindow: _docWindow,
      );

      final Map<String, dynamic>? firstMap = await timedClient.getById<Map<String, dynamic>>(
        'walls',
        'a',
        (data, _) => data,
        sourceTag: 'r',
        cacheWindow: _docWindow,
      );
      expect(firstMap?['v'], 1);
      // Mutating caller map must not corrupt cached doc.
      firstMap!['v'] = 999;

      now = now.add(const Duration(seconds: 15));
      expect(await read(), 1);
      expect(calls, 1);

      now = now.add(const Duration(seconds: 6));
      expect(await read(), 2);
      expect(calls, 2);

      await timedClient.updateDoc('walls', 'a', <String, dynamic>{'v': 0}, sourceTag: 'w');
      expect(await read(), 3);
      expect(calls, 3);
    });

    test('FirestoreClient interface exposes cacheWindow and forwards it to FirestoreTrackedClient', () async {
      DateTime now = DateTime.utc(2026, 6, 1, 12);
      final FirestoreClient iface = FirestoreTrackedClient(firestore, sink, clock: () => now);
      var calls = 0;
      when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': ++calls}));

      expect(
        await iface.getById<int>(
          'walls',
          'a',
          (data, _) => data['v'] as int,
          sourceTag: 'iface',
          cacheWindow: const Duration(seconds: 60),
        ),
        1,
      );
      now = now.add(const Duration(seconds: 30));
      expect(
        await iface.getById<int>(
          'walls',
          'a',
          (data, _) => data['v'] as int,
          sourceTag: 'iface',
          cacheWindow: const Duration(seconds: 60),
        ),
        1,
      );
      expect(calls, 1);
    });

    test('narrow write invalidation keeps unrelated filtered queries cached on single-doc updateDoc', () async {
      final filteredQuery = _MockQuery();
      final docSnapB = _MockQueryDoc();
      when(() => docSnapB.id).thenReturn('b');
      when(() => docSnapB.exists).thenReturn(true);
      when(() => docSnapB.data()).thenReturn(<String, dynamic>{'category': 'Nature'});
      final filteredSnap = _MockQuerySnapshot();
      when(() => filteredSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[docSnapB]);
      when(() => collection.where('category', isEqualTo: 'Nature')).thenReturn(filteredQuery);
      var filteredReads = 0;
      when(() => filteredQuery.get()).thenAnswer((_) async {
        filteredReads++;
        return filteredSnap;
      });
      when(() => doc.update(any())).thenAnswer((_) async {});

      const spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'walls.nature',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: 'category', op: FirestoreFilterOp.isEqualTo, value: 'Nature'),
        ],
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );

      expect(await client.query<String>(spec, (_, id) => id), <String>['b']);
      expect(filteredReads, 1);

      // Updating unrelated field on non-matching doc 'a' keeps filtered query cached.
      await client.updateDoc('walls', 'a', <String, dynamic>{'views': 42}, sourceTag: 'w.views');
      expect(await client.query<String>(spec, (_, id) => id), <String>['b']);
      expect(filteredReads, 1);

      // Updating the filtered field ('category') DOES invalidate the query.
      await client.updateDoc('walls', 'a', <String, dynamic>{'category': 'Nature'}, sourceTag: 'w.cat');
      expect(await client.query<String>(spec, (_, id) => id), <String>['b']);
      expect(filteredReads, 2);
    });

    test('cache-first disk hits are never stored in memory or shared with network readers', () async {
      var serverReads = 0;
      when(
        () => doc.get(const GetOptions(source: Source.cache)),
      ).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': 'disk'}));
      when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': 'server${++serverReads}'}));
      String v(Map<String, dynamic> d, String _) => d['v'] as String;

      final Future<String?> diskRead = client.getById<String>(
        'walls',
        'a',
        v,
        sourceTag: 'disk',
        preferCacheFirst: true,
        cacheWindow: _docWindow,
      );
      final Future<String?> networkRead = client.getById<String>('walls', 'a', v, sourceTag: 'net');
      expect(await diskRead, 'disk');
      expect(await networkRead, 'server1');

      // The memory entry is the network answer, never the disk answer.
      expect(await client.getById<String>('walls', 'a', v, sourceTag: 'net2', cacheWindow: _docWindow), 'server1');
      expect(serverReads, 1);
    });

    test('forceServer bypasses memory cache and uses Source.server', () async {
      when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': 'old'}));
      when(
        () => doc.get(const GetOptions(source: Source.server)),
      ).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': 'fresh'}));

      expect(
        await client.getById<String>(
          'walls',
          'a',
          (d, _) => d['v'] as String,
          sourceTag: 'warm',
          cacheWindow: _docWindow,
        ),
        'old',
      );
      expect(
        await client.getById<String>('walls', 'a', (d, _) => d['v'] as String, sourceTag: 'srv', forceServer: true),
        'fresh',
      );
      // Fresh server read also updates memory cache for subsequent normal readers.
      expect(
        await client.getById<String>(
          'walls',
          'a',
          (d, _) => d['v'] as String,
          sourceTag: 'after',
          cacheWindow: _docWindow,
        ),
        'fresh',
      );
      verify(() => doc.get()).called(1);
      verify(() => doc.get(const GetOptions(source: Source.server))).called(1);
    });

    test('LRU evicts oldest unused doc while keeping recently touched hot doc cached', () async {
      final Map<String, _MockDoc> docsById = <String, _MockDoc>{};
      final Map<String, int> getCalls = <String, int>{};
      when(() => collection.doc(any())).thenAnswer((invocation) {
        final String id = invocation.positionalArguments.first as String;
        return docsById.putIfAbsent(id, () {
          final d = _MockDoc();
          when(() => d.get()).thenAnswer((_) async {
            getCalls[id] = (getCalls[id] ?? 0) + 1;
            return docSnap(id, <String, dynamic>{'id': id});
          });
          return d;
        });
      });

      // Populate doc-0 (hot) and doc-1 (cold).
      await client.getById<String>('walls', 'doc-0', (_, id) => id, sourceTag: 'lru', cacheWindow: _docWindow);
      await client.getById<String>('walls', 'doc-1', (_, id) => id, sourceTag: 'lru', cacheWindow: _docWindow);

      // Populate 198 more docs (total 200), touching doc-0 midway so doc-1 becomes LRU.
      for (int i = 2; i < 200; i++) {
        await client.getById<String>('walls', 'doc-$i', (_, id) => id, sourceTag: 'lru', cacheWindow: _docWindow);
        if (i == 100) {
          await client.getById<String>(
            'walls',
            'doc-0',
            (_, id) => id,
            sourceTag: 'lru.touch',
            cacheWindow: _docWindow,
          );
        }
      }
      // Insert 201st doc -> evicts doc-1, NOT doc-0.
      await client.getById<String>('walls', 'doc-200', (_, id) => id, sourceTag: 'lru', cacheWindow: _docWindow);

      await client.getById<String>('walls', 'doc-0', (_, id) => id, sourceTag: 'lru.check', cacheWindow: _docWindow);
      await client.getById<String>('walls', 'doc-1', (_, id) => id, sourceTag: 'lru.check', cacheWindow: _docWindow);

      expect(getCalls['doc-0'], 1, reason: 'recently touched hot doc must stay cached');
      expect(getCalls['doc-1'], 2, reason: 'least recently used doc must be evicted past 200 entries');
    });

    test(
      'setDoc, updateDoc, and deleteDoc invalidate target doc and collection queries but keep sibling docs',
      () async {
        final docB = _MockDoc();
        when(() => collection.doc('b')).thenReturn(docB);
        var aReads = 0;
        var bReads = 0;
        var queryReads = 0;
        when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': ++aReads}));
        when(() => docB.get()).thenAnswer((_) async => docSnap('b', <String, dynamic>{'v': ++bReads}));
        final qSnap = _MockQuerySnapshot();
        when(() => qSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
        when(() => collection.get()).thenAnswer((_) async {
          queryReads++;
          return qSnap;
        });
        when(() => doc.set(any(), any())).thenAnswer((_) async {});
        when(() => doc.update(any())).thenAnswer((_) async {});
        when(() => doc.delete()).thenAnswer((_) async {});

        const querySpec = FirestoreQuerySpec(
          collection: 'walls',
          sourceTag: 'walls.list',
          cachePolicy: FirestoreCachePolicy.memoryFirst,
        );

        expect(
          await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          1,
        );
        expect(
          await client.getById<int>('walls', 'b', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          1,
        );
        await client.query<String>(querySpec, (_, id) => id);
        expect(queryReads, 1);

        await client.setDoc('walls', 'a', <String, dynamic>{'v': 2}, sourceTag: 'w.set');
        expect(
          await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          2,
        );
        expect(
          await client.getById<int>('walls', 'b', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          1,
        );
        await client.query<String>(querySpec, (_, id) => id);
        expect(queryReads, 2);

        await client.updateDoc('walls', 'a', <String, dynamic>{'v': 3}, sourceTag: 'w.upd');
        expect(
          await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          3,
        );
        expect(
          await client.getById<int>('walls', 'b', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          1,
        );

        await client.deleteDoc('walls', 'a', sourceTag: 'w.del');
        expect(
          await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
          4,
        );
        expect(bReads, 1, reason: 'writes to walls/a must not evict sibling walls/b');
      },
    );

    test('runTransaction and runBatch invalidate written docs and collections', () async {
      final usersCol = _MockCollection();
      final userDoc = _MockDoc();
      when(() => firestore.collection('usersv2')).thenReturn(usersCol);
      when(() => usersCol.doc('u1')).thenReturn(userDoc);
      var wallReads = 0;
      var userReads = 0;
      when(() => doc.get()).thenAnswer((_) async => docSnap('a', <String, dynamic>{'v': ++wallReads}));
      when(() => userDoc.get()).thenAnswer((_) async => docSnap('u1', <String, dynamic>{'v': ++userReads}));

      expect(
        await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        1,
      );
      expect(
        await client.getById<int>('usersv2', 'u1', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        1,
      );

      // Transaction updates walls/a only.
      final tx = _MockTransaction();
      when(() => tx.update(doc, any())).thenReturn(tx);
      when(() => firestore.runTransaction<void>(any())).thenAnswer((invocation) async {
        final handler = invocation.positionalArguments.first as Future<void> Function(Transaction);
        await handler(tx);
      });
      await client.runTransaction<void>(
        (t) async => t.updateDoc('walls', 'a', <String, dynamic>{'v': 2}),
        sourceTag: 'tx',
        collection: 'walls',
        docId: 'a',
      );
      expect(
        await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        2,
      );
      expect(
        await client.getById<int>('usersv2', 'u1', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        1,
      );

      // Batch updates usersv2/u1 only.
      final batch = _MockBatch();
      when(() => firestore.batch()).thenReturn(batch);
      when(() => batch.update(userDoc, any())).thenReturn(null);
      when(() => batch.commit()).thenAnswer((_) async {});
      await client.runBatch((b) async => b.updateDoc('usersv2', 'u1', <String, dynamic>{'v': 2}), sourceTag: 'batch');
      expect(
        await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        2,
      );
      expect(
        await client.getById<int>('usersv2', 'u1', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        2,
      );
    });

    test('concurrent updateDoc prevents an older in-flight getById from caching stale data', () async {
      final oldReadCompleter = Completer<DocumentSnapshot<Map<String, dynamic>>>();
      var reads = 0;
      when(() => doc.get()).thenAnswer((_) {
        reads++;
        return reads == 1
            ? oldReadCompleter.future
            : Future<DocumentSnapshot<Map<String, dynamic>>>.value(docSnap('a', <String, dynamic>{'v': 'new'}));
      });
      when(() => doc.update(any())).thenAnswer((_) async {});

      final Future<String?> oldRead = client.getById<String>('walls', 'a', (d, _) => d['v'] as String, sourceTag: 'r1');
      await pumpEventQueue();
      await client.updateDoc('walls', 'a', <String, dynamic>{'v': 'new'}, sourceTag: 'w1');
      oldReadCompleter.complete(docSnap('a', <String, dynamic>{'v': 'old'}));

      expect(await oldRead, 'old');
      expect(
        await client.getById<String>(
          'walls',
          'a',
          (d, _) => d['v'] as String,
          sourceTag: 'r2',
          cacheWindow: _docWindow,
        ),
        'new',
      );
      expect(reads, 2);
    });
  });

  group('write invalidation before the write resolves', () {
    test('a pending (offline) updateDoc already hides the pre-write cached doc and query', () async {
      var reads = 0;
      final snap = _MockSnapshot();
      when(() => snap.exists).thenReturn(true);
      when(() => snap.id).thenReturn('a');
      when(() => snap.data()).thenAnswer((_) => <String, dynamic>{'v': ++reads});
      when(() => doc.get()).thenAnswer((_) async => snap);
      final qSnap = _MockQuerySnapshot();
      when(() => qSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      when(() => collection.get()).thenAnswer((_) async => qSnap);
      final Completer<void> offlineWrite = Completer<void>();
      when(() => doc.update(any())).thenAnswer((_) => offlineWrite.future);
      const querySpec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'walls.list',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );

      await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow);
      await client.query<String>(querySpec, (_, id) => id);

      final Future<void> write = client.updateDoc('walls', 'a', <String, dynamic>{'v': 9}, sourceTag: 'w');
      await pumpEventQueue();
      expect(
        await client.getById<int>('walls', 'a', (d, _) => d['v'] as int, sourceTag: 'r', cacheWindow: _docWindow),
        2,
      );
      await client.query<String>(querySpec, (_, id) => id);
      verify(() => collection.get()).called(2);

      offlineWrite.complete();
      await write;
    });
  });

  group('stale-while-revalidate ceiling and networkOnly dedupe', () {
    test('SWR does not serve an entry older than 10 TTLs', () async {
      DateTime now = DateTime.utc(2026, 6, 1, 12);
      final timedClient = FirestoreTrackedClient(firestore, sink, clock: () => now);
      final Completer<QuerySnapshot<Map<String, dynamic>>> refetch = Completer<QuerySnapshot<Map<String, dynamic>>>();
      final emptySnap = _MockQuerySnapshot();
      when(() => emptySnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      var calls = 0;
      when(
        () => collection.get(),
      ).thenAnswer((_) => ++calls == 1 ? Future<QuerySnapshot<Map<String, dynamic>>>.value(emptySnap) : refetch.future);
      const spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'swr.ceiling',
        cachePolicy: FirestoreCachePolicy.staleWhileRevalidate,
      );

      await timedClient.query<String>(spec, (_, id) => id);
      now = now.add(const Duration(minutes: 6));
      var resolved = false;
      final Future<List<String>> pendingRead = timedClient.query<String>(spec, (_, id) => id).whenComplete(() {
        resolved = true;
      });
      await pumpEventQueue();
      expect(resolved, isFalse, reason: 'an entry past 10x TTL must wait for the network');
      refetch.complete(emptySnap);
      expect(await pendingRead, isEmpty);
      expect(calls, 2);
    });

    test('a read that networkOnly displaced cannot fill the cache after a write', () async {
      final Completer<QuerySnapshot<Map<String, dynamic>>> first = Completer<QuerySnapshot<Map<String, dynamic>>>();
      final emptySnap = _MockQuerySnapshot();
      when(() => emptySnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      final oldDoc = _MockQueryDoc();
      when(() => oldDoc.id).thenReturn('old');
      when(() => oldDoc.exists).thenReturn(true);
      when(() => oldDoc.data()).thenReturn(<String, dynamic>{});
      final oldSnap = _MockQuerySnapshot();
      when(() => oldSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[oldDoc]);
      var calls = 0;
      when(
        () => collection.get(),
      ).thenAnswer((_) => ++calls == 1 ? first.future : Future<QuerySnapshot<Map<String, dynamic>>>.value(emptySnap));
      final docRef = _MockDoc();
      when(() => collection.doc('old')).thenReturn(docRef);
      when(() => docRef.delete()).thenAnswer((_) async {});
      const memory = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'mem',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
        dedupeWindowMs: 30000,
      );

      final Future<List<String>> displaced = client.query<String>(memory, (_, id) => id);
      await pumpEventQueue();
      await client.query<String>(const FirestoreQuerySpec(collection: 'walls', sourceTag: 'net'), (_, id) => id);
      await client.deleteDoc('walls', 'old', sourceTag: 'write');
      first.complete(oldSnap);
      expect(await displaced, <String>['old']);

      expect(await client.query<String>(memory, (_, id) => id), isEmpty);
    });

    test('a count that networkOnly displaced cannot fill the cache after a write', () async {
      final aggQuery = _MockAggregateQuery();
      final oldCount = _MockAggregateQuerySnapshot();
      final newCount = _MockAggregateQuerySnapshot();
      when(() => oldCount.count).thenReturn(1);
      when(() => newCount.count).thenReturn(0);
      final Completer<AggregateQuerySnapshot> first = Completer<AggregateQuerySnapshot>();
      var calls = 0;
      when(() => collection.count()).thenReturn(aggQuery);
      when(
        () => aggQuery.get(),
      ).thenAnswer((_) => ++calls == 1 ? first.future : Future<AggregateQuerySnapshot>.value(newCount));
      final docRef = _MockDoc();
      when(() => collection.doc('old')).thenReturn(docRef);
      when(() => docRef.delete()).thenAnswer((_) async {});
      const memory = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'mem',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
        dedupeWindowMs: 30000,
      );

      final Future<int> displaced = client.count(memory);
      await pumpEventQueue();
      await client.count(const FirestoreQuerySpec(collection: 'walls', sourceTag: 'net'));
      await client.deleteDoc('walls', 'old', sourceTag: 'write');
      first.complete(oldCount);
      expect(await displaced, 1);

      expect(await client.count(memory), 0);
    });

    test('networkOnly never joins an in-flight memoryFirst read', () async {
      final Completer<QuerySnapshot<Map<String, dynamic>>> first = Completer<QuerySnapshot<Map<String, dynamic>>>();
      final emptySnap = _MockQuerySnapshot();
      when(() => emptySnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      var calls = 0;
      when(
        () => collection.get(),
      ).thenAnswer((_) => ++calls == 1 ? first.future : Future<QuerySnapshot<Map<String, dynamic>>>.value(emptySnap));

      final Future<List<String>> memoryRead = client.query<String>(
        const FirestoreQuerySpec(collection: 'walls', sourceTag: 'mem', cachePolicy: FirestoreCachePolicy.memoryFirst),
        (_, id) => id,
      );
      await pumpEventQueue();
      expect(
        await client.query<String>(const FirestoreQuerySpec(collection: 'walls', sourceTag: 'net'), (_, id) => id),
        isEmpty,
      );
      expect(calls, 2);
      first.complete(emptySnap);
      await memoryRead;
    });
  });

  group('scoped cache invalidation', () {
    test('invalidateQueryCache(collection: walls) preserves other collections caches and cursor docs', () async {
      final usersCol = _MockCollection();
      final userCursorDoc = _MockQueryDoc();
      when(() => userCursorDoc.id).thenReturn('u-cursor');
      when(() => userCursorDoc.exists).thenReturn(true);
      when(() => userCursorDoc.data()).thenReturn(<String, dynamic>{'name': 'Ana'});
      final usersSnap = _MockQuerySnapshot();
      when(() => usersSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[userCursorDoc]);
      final usersPagedQuery = _MockQuery();
      final usersPagedSnap = _MockQuerySnapshot();
      when(() => usersPagedSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);

      when(() => firestore.collection('usersv2')).thenReturn(usersCol);
      when(() => usersCol.get()).thenAnswer((_) async => usersSnap);
      when(() => usersCol.startAfterDocument(userCursorDoc)).thenReturn(usersPagedQuery);
      when(() => usersPagedQuery.get()).thenAnswer((_) async => usersPagedSnap);

      final wallsSnap = _MockQuerySnapshot();
      when(() => wallsSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      when(() => collection.get()).thenAnswer((_) async => wallsSnap);

      const wallsSpec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'walls.feed',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );
      const usersSpec = FirestoreQuerySpec(
        collection: 'usersv2',
        sourceTag: 'users.list',
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );

      await client.query<String>(wallsSpec, (_, id) => id);
      await client.query<String>(usersSpec, (_, id) => id);

      // Scoped invalidation for walls only.
      client.invalidateQueryCache(collection: 'walls');

      await client.query<String>(wallsSpec, (_, id) => id);
      await client.query<String>(usersSpec, (_, id) => id);

      // Pagination on usersv2 must reuse cached cursor doc without fetching usersv2/u-cursor from Firestore.
      await client.query<String>(
        const FirestoreQuerySpec(collection: 'usersv2', sourceTag: 'users.page2', startAfterDocId: 'u-cursor'),
        (_, id) => id,
      );

      verify(() => collection.get()).called(2);
      verify(() => usersCol.get()).called(1);
      verify(() => usersCol.startAfterDocument(userCursorDoc)).called(1);
      verifyNever(() => usersCol.doc('u-cursor'));
    });
  });

  group('count() aggregation query', () {
    test('executes query.count().get() with filters and walls redaction, coalesces, caches, and invalidates', () async {
      final query = _MockQuery();
      final aggQuery = _MockAggregateQuery();
      final aggSnap = _MockAggregateQuerySnapshot();
      when(() => collection.where('review', isEqualTo: true)).thenReturn(query);
      when(() => query.where('originalProtected', isEqualTo: true)).thenReturn(query);
      for (final field in const <String>[
        'wallpaper_url',
        'wallpaper_path',
        'wallpaper_sha',
        'thumb_path',
        'thumb_sha',
      ]) {
        when(() => query.where(field, isEqualTo: '')).thenReturn(query);
      }
      when(() => query.count()).thenReturn(aggQuery);
      var countValue = 42;
      when(() => aggQuery.get()).thenAnswer((_) async {
        when(() => aggSnap.count).thenReturn(countValue);
        return aggSnap;
      });
      when(() => doc.delete()).thenAnswer((_) async {});

      const spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'walls.count',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true)],
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );

      expect(await client.count(spec), 42);
      // Cached hit within TTL.
      expect(await client.count(spec), 42);
      verify(() => aggQuery.get()).called(1);
      verifyNever(() => query.get());
      expect(sink.events.single.resultCount, 42);
      expect(sink.events.single.success, isTrue);

      // Write to walls invalidates count cache.
      countValue = 41;
      await client.deleteDoc('walls', 'a', sourceTag: 'walls.delete');
      expect(await client.count(spec), 41);
      verify(() => aggQuery.get()).called(1);
    });

    test('serverOnly count always hits server and never reuses cached count', () async {
      final aggQuery = _MockAggregateQuery();
      final aggSnap = _MockAggregateQuerySnapshot();
      when(() => collection.count()).thenReturn(aggQuery);
      when(() => aggSnap.count).thenReturn(7);
      when(() => aggQuery.get()).thenAnswer((_) async => aggSnap);

      const spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'walls.count.server',
        cachePolicy: FirestoreCachePolicy.serverOnly,
      );

      expect(await client.count(spec), 7);
      expect(await client.count(spec), 7);
      verify(() => aggQuery.get()).called(2);
    });
  });

  group('configureFirestoreInstance', () {
    test('configures 100 MB persistent cache once when defaults are active', () {
      final fs = _MockFirestore();
      when(() => fs.settings).thenReturn(const Settings());

      configureFirestoreInstance(fs);
      configureFirestoreInstance(fs);

      verify(
        () => fs.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: firestoreDiskCacheSizeBytes),
      ).called(1);
    });

    test('does not override explicit persistenceEnabled: false or emulator host', () {
      final disabledFs = _MockFirestore();
      when(() => disabledFs.settings).thenReturn(const Settings(persistenceEnabled: false));
      configureFirestoreInstance(disabledFs);
      verifyNever(() => disabledFs.settings = any());

      final emulatorFs = _MockFirestore();
      when(() => emulatorFs.settings).thenReturn(const Settings(host: '127.0.0.1:8080', sslEnabled: false));
      configureFirestoreInstance(emulatorFs);
      verifyNever(() => emulatorFs.settings = any());
    });

    test('swallows errors when Firestore settings are locked', () {
      final lockedFs = _MockFirestore();
      when(() => lockedFs.settings).thenReturn(const Settings());
      when(() => lockedFs.settings = any()).thenThrow(StateError('settings locked'));

      expect(() => configureFirestoreInstance(lockedFs), returnsNormally);
    });
  });

  test('FirestoreQuerySpec recalculates cacheKey and filtersHash when mutable inputs change', () {
    final List<String> whereInIds = <String>['a', 'b'];
    final List<FirestoreFilter> filters = <FirestoreFilter>[
      FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: whereInIds),
    ];
    final List<Object?> cursor = <Object?>[10];
    final spec = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.mutable',
      filters: filters,
      startAfterFieldValues: cursor,
    );

    final String initialKey = spec.cacheKey;
    final String initialHash = spec.filtersHash;

    whereInIds.add('c');
    expect(spec.cacheKey, isNot(initialKey));
    expect(spec.filtersHash, isNot(initialHash));

    final String afterWhereInKey = spec.cacheKey;
    cursor[0] = 20;
    expect(spec.cacheKey, isNot(afterWhereInKey));

    final String afterCursorKey = spec.cacheKey;
    filters.add(const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true));
    expect(spec.cacheKey, isNot(afterCursorKey));
  });
}

class _MockBatch extends Mock implements WriteBatch {}
