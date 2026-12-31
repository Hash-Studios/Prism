// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types

import 'dart:async';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_server_read.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_firestore_client.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

class _MockDocSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _NoopSink implements FirestoreTelemetrySink {
  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {}
}

typedef _Snapshot<T> = ({List<T> items, bool isFromCache});

class _MetadataClient extends FakeFirestoreClient {
  _MetadataClient(this.events);

  final Stream<_Snapshot<String>> Function() events;
  FirestoreQuerySpec? seenSpec;

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    seenSpec = spec;
    return events().map(
      (snapshot) => (
        items: snapshot.items.map((String id) => map(<String, dynamic>{}, id)).toList(growable: false),
        isFromCache: snapshot.isFromCache,
      ),
    );
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(const GetOptions());
  });

  test('ignores cached empty results and accepts a server empty result', () async {
    final StreamController<_Snapshot<String>> controller = StreamController<_Snapshot<String>>();
    final _MetadataClient client = _MetadataClient(() => controller.stream);
    final Future<List<String>> result = client.queryFromServer<String>(
      const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
      (_, id) => id,
      timeout: const Duration(seconds: 1),
    );
    bool completed = false;
    result.then((_) => completed = true);

    controller.add((items: <String>[], isFromCache: true));
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);
    controller.add((items: <String>[], isFromCache: false));

    expect(await result, isEmpty);
    await controller.close();
  });

  test('getFromServer filters by document id, limits to one, and maps server row', () async {
    final _MetadataClient client = _MetadataClient(
      () => Stream<_Snapshot<String>>.value((items: <String>['row'], isFromCache: false)),
    );

    expect(
      await client.getFromServer<String>('items', 'item-1', (_, id) => '$id-mapped', sourceTag: 'item.read'),
      'row-mapped',
    );
    expect(client.seenSpec?.filters.single.field, firestoreDocumentIdField);
    expect(client.seenSpec?.filters.single.value, 'item-1');
    expect(client.seenSpec?.filters.single.op, FirestoreFilterOp.isEqualTo);
    expect(client.seenSpec?.limit, 1);
  });

  test('accepts a synchronous server event before listen returns', () async {
    final _MetadataClient client = _MetadataClient(
      () => Stream<_Snapshot<String>>.multi((controller) {
        controller.addSync((items: <String>['sync'], isFromCache: false));
      }, isBroadcast: false),
    );

    expect(
      await client.queryFromServer<String>(
        const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
        (_, id) => id,
      ),
      <String>['sync'],
    );
  });

  test('times out and cancels the metadata subscription', () async {
    int cancellations = 0;
    final StreamController<({List<String> items, bool isFromCache})> controller =
        StreamController<({List<String> items, bool isFromCache})>(onCancel: () => cancellations++);
    final FakeFirestoreClient client = _StreamMetadataClient(controller.stream);

    await expectLater(
      client.queryFromServer<String>(
        const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
        (_, id) => id,
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(cancellations, 1);
    await controller.close();
  });

  test('timeout does not wait for a slow subscription cancellation', () async {
    final Completer<void> cancellation = Completer<void>();
    final StreamController<({List<String> items, bool isFromCache})> controller =
        StreamController<({List<String> items, bool isFromCache})>(onCancel: () => cancellation.future);
    final FakeFirestoreClient client = _StreamMetadataClient(controller.stream);

    await expectLater(
      client.queryFromServer<String>(
        const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
        (_, id) => id,
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(cancellation.isCompleted, isFalse);
    cancellation.complete();
    await controller.close();
  });

  test('does not leak a failed cancellation after a server result', () async {
    final StreamController<({List<String> items, bool isFromCache})> controller =
        StreamController<({List<String> items, bool isFromCache})>(
          onCancel: () => Future<void>.error(StateError('cancel failed')),
        );
    final FakeFirestoreClient client = _StreamMetadataClient(controller.stream);
    final Future<List<String>> result = client.queryFromServer<String>(
      const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
      (_, id) => id,
    );
    controller.add((items: <String>['server'], isFromCache: false));

    expect(await result, <String>['server']);
    await Future<void>.delayed(Duration.zero);
  });

  test('propagates stream errors and cancels', () async {
    int cancellations = 0;
    final StreamController<({List<String> items, bool isFromCache})> controller =
        StreamController<({List<String> items, bool isFromCache})>(onCancel: () => cancellations++);
    final FakeFirestoreClient client = _StreamMetadataClient(controller.stream);
    final Future<List<String>> result = client.queryFromServer<String>(
      const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
      (_, id) => id,
    );
    controller.addError(StateError('stream failed'));

    await expectLater(result, throwsA(isA<StateError>()));
    expect(cancellations, 1);
    await controller.close();
  });

  test('waits through stream completion without a server event until timeout', () async {
    final _MetadataClient client = _MetadataClient(() => Stream<_Snapshot<String>>.empty());

    await expectLater(
      client.queryFromServer<String>(
        const FirestoreQuerySpec(collection: 'items', sourceTag: 'items.read'),
        (_, id) => id,
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  group('unary Source.server reads on FirestoreTrackedClient', () {
    late _MockFirestore firestore;
    late _MockCollection collection;
    late _MockDoc doc;
    late FirestoreTrackedClient client;

    setUp(() {
      firestore = _MockFirestore();
      collection = _MockCollection();
      doc = _MockDoc();
      client = FirestoreTrackedClient(firestore, _NoopSink());
      when(() => firestore.collection('items')).thenReturn(collection);
      when(() => collection.doc('item-1')).thenReturn(doc);
    });

    test('getFromServer uses unary Source.server doc get without Watch streams and bypasses memory cache', () async {
      final cachedSnap = _MockDocSnapshot();
      when(() => cachedSnap.exists).thenReturn(true);
      when(() => cachedSnap.id).thenReturn('item-1');
      when(() => cachedSnap.data()).thenReturn(<String, dynamic>{'v': 'cached'});
      when(() => doc.get()).thenAnswer((_) async => cachedSnap);

      final serverSnap = _MockDocSnapshot();
      when(() => serverSnap.exists).thenReturn(true);
      when(() => serverSnap.id).thenReturn('item-1');
      when(() => serverSnap.data()).thenReturn(<String, dynamic>{'v': 'server'});
      when(() => doc.get(const GetOptions(source: Source.server))).thenAnswer((_) async => serverSnap);

      // Warm memory cache first via normal getById.
      expect(await client.getById<String>('items', 'item-1', (d, _) => d['v'] as String, sourceTag: 'warm'), 'cached');

      // getFromServer must bypass memory cache and issue a unary Source.server get (never snapshots).
      expect(
        await client.getFromServer<String>('items', 'item-1', (d, id) => '${d['v']}:$id', sourceTag: 'item.server'),
        'server:item-1',
      );
      verify(() => doc.get(const GetOptions(source: Source.server))).called(1);
      verifyNever(() => collection.snapshots(includeMetadataChanges: any(named: 'includeMetadataChanges')));
      verifyNever(() => collection.get(any()));
    });

    test(
      'queryFromServer uses unary Source.server query get without Watch streams and bypasses memory cache',
      () async {
        final cachedDoc = _MockQueryDoc();
        when(() => cachedDoc.id).thenReturn('a');
        when(() => cachedDoc.exists).thenReturn(true);
        when(() => cachedDoc.data()).thenReturn(<String, dynamic>{'v': 'cached'});
        final cachedSnap = _MockQuerySnapshot();
        when(() => cachedSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[cachedDoc]);
        when(() => collection.get()).thenAnswer((_) async => cachedSnap);

        final serverDoc = _MockQueryDoc();
        when(() => serverDoc.id).thenReturn('b');
        when(() => serverDoc.exists).thenReturn(true);
        when(() => serverDoc.data()).thenReturn(<String, dynamic>{'v': 'server'});
        final serverSnap = _MockQuerySnapshot();
        when(() => serverSnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[serverDoc]);
        when(() => collection.get(const GetOptions(source: Source.server))).thenAnswer((_) async => serverSnap);

        const spec = FirestoreQuerySpec(
          collection: 'items',
          sourceTag: 'items.server',
          cachePolicy: FirestoreCachePolicy.memoryFirst,
        );
        // Warm memory cache.
        expect(await client.query<String>(spec, (d, id) => '${d['v']}:$id'), <String>['cached:a']);

        // queryFromServer must bypass memory cache and issue unary Source.server query.get().
        expect(await client.queryFromServer<String>(spec, (d, id) => '${d['v']}:$id'), <String>['server:b']);
        verify(() => collection.get(const GetOptions(source: Source.server))).called(1);
        verifyNever(() => collection.snapshots(includeMetadataChanges: any(named: 'includeMetadataChanges')));
      },
    );

    test('a server document read that overlaps a write cannot restore stale memory data', () async {
      final oldSnap = _MockDocSnapshot();
      when(() => oldSnap.exists).thenReturn(true);
      when(() => oldSnap.id).thenReturn('item-1');
      when(() => oldSnap.data()).thenReturn(<String, Object?>{'v': 'old'});
      final newSnap = _MockDocSnapshot();
      when(() => newSnap.exists).thenReturn(true);
      when(() => newSnap.id).thenReturn('item-1');
      when(() => newSnap.data()).thenReturn(<String, Object?>{'v': 'new'});
      final server = Completer<DocumentSnapshot<Map<String, Object?>>>();
      when(() => doc.get(const GetOptions(source: Source.server))).thenAnswer((_) => server.future);
      when(() => doc.get()).thenAnswer((_) async => newSnap);
      const update = <String, Object?>{'v': 'new'};
      when(() => doc.update(update)).thenAnswer((_) async {});

      final pending = client.getFromServer<String>('items', 'item-1', (d, _) => d['v'] as String, sourceTag: 'server');
      await pumpEventQueue();
      await client.updateDoc('items', 'item-1', update, sourceTag: 'write');
      server.complete(oldSnap);
      expect(await pending, 'old');

      expect(
        await client.getById<String>(
          'items',
          'item-1',
          (d, _) => d['v'] as String,
          sourceTag: 'after.write',
          cacheWindow: const Duration(minutes: 1),
        ),
        'new',
      );
    });

    test('unary reads time out cleanly and do not leak late server errors', () async {
      final Completer<DocumentSnapshot<Map<String, dynamic>>> pending =
          Completer<DocumentSnapshot<Map<String, dynamic>>>();
      when(() => doc.get(const GetOptions(source: Source.server))).thenAnswer((_) => pending.future);

      await expectLater(
        client.getFromServer<String>(
          'items',
          'item-1',
          (_, id) => id,
          sourceTag: 'item.timeout',
          timeout: const Duration(milliseconds: 5),
        ),
        throwsA(isA<TimeoutException>()),
      );

      pending.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
      await pumpEventQueue();
    });

    test('unary reads propagate FirestoreError when offline', () async {
      when(
        () => doc.get(const GetOptions(source: Source.server)),
      ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

      await expectLater(
        client.getFromServer<String>('items', 'item-1', (_, id) => id, sourceTag: 'item.offline'),
        throwsA(isA<FirestoreError>().having((e) => e.code, 'code', 'unavailable')),
      );
    });
  });
}

class _StreamMetadataClient extends FakeFirestoreClient {
  _StreamMetadataClient(this.stream);

  final Stream<({List<String> items, bool isFromCache})> stream;

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) => stream.map(
    (snapshot) => (
      items: snapshot.items.map((String id) => map(<String, dynamic>{}, id)).toList(growable: false),
      isFromCache: snapshot.isFromCache,
    ),
  );
}
