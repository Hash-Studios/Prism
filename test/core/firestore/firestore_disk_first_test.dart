// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types

import 'dart:async';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class _MockLimitedQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _RecordingSink implements FirestoreTelemetrySink {
  final List<FirestoreTelemetryEvent> events = <FirestoreTelemetryEvent>[];

  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {
    events.add(event);
  }
}

QuerySnapshot<Map<String, dynamic>> _snapshot(List<String> ids) {
  final snapshot = _MockQuerySnapshot();
  final docs = ids.map((id) {
    final d = _MockQueryDoc();
    when(() => d.id).thenReturn(id);
    when(() => d.exists).thenReturn(true);
    when(() => d.data()).thenReturn(<String, dynamic>{'id': id});
    return d;
  }).toList();
  when(() => snapshot.docs).thenReturn(docs);
  return snapshot;
}

bool _isCache(GetOptions? o) => o?.source == Source.cache;

final snapA = _snapshot(['a']);
final snapB = _snapshot(['b']);
final snapNet = _snapshot(['net']);
final empty = _snapshot([]);

void main() {
  const spec = FirestoreQuerySpec(
    collection: 'walls',
    sourceTag: 'test.disk_first',
    cachePolicy: FirestoreCachePolicy.diskFirst,
  );

  late _MockCollection collection;
  late _RecordingSink sink;
  late FirestoreTrackedClient client;

  setUpAll(() => registerFallbackValue(const GetOptions()));

  setUp(() {
    final firestore = _MockFirestore();
    collection = _MockCollection();
    sink = _RecordingSink();
    client = FirestoreTrackedClient(firestore, sink);
    when(() => firestore.collection('walls')).thenReturn(collection);
  });

  test('diskFirst returns cached docs without waiting on the server and refreshes in the background', () async {
    final Completer<QuerySnapshot<Map<String, dynamic>>> server = Completer<QuerySnapshot<Map<String, dynamic>>>();
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => collection.get()).thenAnswer((_) => server.future);

    final List<String> result = await client.query<String>(spec, (data, id) => id);

    expect(result, <String>['a']);
    await Future<void>.delayed(Duration.zero);
    verify(() => collection.get()).called(1);
    expect(sink.events.single.success, isTrue);
    expect(sink.events.single.resultCount, 1);

    server.complete(snapB);
    await Future<void>.delayed(Duration.zero);
    expect(await client.query<String>(spec, (data, id) => id), <String>['b']);
  });

  test('diskFirst falls through to the network when the cache is empty', () async {
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => empty);
    when(() => collection.get()).thenAnswer((_) async => snapNet);

    expect(await client.query<String>(spec, (data, id) => id), <String>['net']);
  });

  test('diskFirst reuses cached docs while the background refresh is pending', () async {
    final server = Completer<QuerySnapshot<Map<String, dynamic>>>();
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => collection.get()).thenAnswer((_) => server.future);

    expect(await client.query<String>(spec, (data, id) => id), <String>['a']);
    final second = client.query<String>(spec, (data, id) => id);
    var completed = false;
    unawaited(second.then((_) => completed = true));
    await Future<void>.delayed(Duration.zero);

    expect(completed, isTrue, reason: 'A cache hit must not wait for the background server request.');
    expect(await second, <String>['a']);
    server.complete(snapB);
    await Future<void>.delayed(Duration.zero);
  });

  test('concurrent disk cache misses share one network request', () async {
    final disk = Completer<QuerySnapshot<Map<String, dynamic>>>();
    final server = Completer<QuerySnapshot<Map<String, dynamic>>>();
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) => disk.future);
    when(() => collection.get()).thenAnswer((_) => server.future);

    final first = client.query<String>(spec, (data, id) => id);
    final second = client.query<String>(spec, (data, id) => id);
    disk.complete(empty);
    await Future<void>.delayed(Duration.zero);

    verify(() => collection.get()).called(1);
    server.complete(snapNet);
    expect(await first, <String>['net']);
    expect(await second, <String>['net']);
  });

  test('a slow concurrent disk read does not overwrite a completed server refresh', () async {
    final firstDisk = Completer<QuerySnapshot<Map<String, dynamic>>>();
    final secondDisk = Completer<QuerySnapshot<Map<String, dynamic>>>();
    final server = Completer<QuerySnapshot<Map<String, dynamic>>>();
    var diskReads = 0;
    when(
      () => collection.get(any(that: predicate<GetOptions?>(_isCache))),
    ).thenAnswer((_) => diskReads++ == 0 ? firstDisk.future : secondDisk.future);
    when(() => collection.get()).thenAnswer((_) => server.future);

    final first = client.query<String>(spec, (data, id) => id);
    final second = client.query<String>(spec, (data, id) => id);
    firstDisk.complete(snapA);
    expect(await first, <String>['a']);
    server.complete(snapB);
    await Future<void>.delayed(Duration.zero);
    secondDisk.complete(snapA);

    expect(await second, <String>['b']);
    verify(() => collection.get()).called(1);
  });

  test('diskFirst falls through to the network when the cache read throws', () async {
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenThrow(StateError('no persistence'));
    when(() => collection.get()).thenAnswer((_) async => snapNet);

    expect(await client.query<String>(spec, (data, id) => id), <String>['net']);
  });

  test('a failed background refresh is swallowed', () async {
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => collection.get()).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    expect(await client.query<String>(spec, (data, id) => id), <String>['a']);
    await Future<void>.delayed(Duration.zero);
  });

  test('diskFirst goes to the network when the cache holds fewer docs than the limit', () async {
    const limited = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.disk_first_limit',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 3,
    );
    final limitedQuery = _MockLimitedQuery();
    when(() => collection.limit(3)).thenReturn(limitedQuery);
    when(
      () => limitedQuery.get(any(that: predicate<GetOptions?>(_isCache))),
    ).thenAnswer((_) async => _snapshot(['a', 'b']));
    when(() => limitedQuery.get()).thenAnswer((_) async => _snapshot(['x', 'y', 'z']));

    expect(await client.query<String>(limited, (data, id) => id), <String>['x', 'y', 'z']);
  });

  test('joined diskFirst reads fall back offline without changing the memoryFirst policy', () async {
    const diskFirst = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.join_disk',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 3,
    );
    const memoryFirst = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.join_memory',
      cachePolicy: FirestoreCachePolicy.memoryFirst,
      limit: 3,
    );
    final limited = _MockLimitedQuery();
    final server = Completer<QuerySnapshot<Map<String, Object?>>>();
    when(() => collection.limit(3)).thenReturn(limited);
    when(() => limited.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => limited.get()).thenAnswer((_) => server.future);

    final first = expectLater(client.query<String>(diskFirst, (_, id) => id), completion(['a']));
    final joined = expectLater(client.query<String>(diskFirst, (_, id) => id), completion(['a']));
    await pumpEventQueue();
    final memory = expectLater(client.query<String>(memoryFirst, (_, id) => id), throwsA(isA<FirestoreError>()));
    await pumpEventQueue();
    verify(() => limited.get()).called(1);
    server.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    await Future.wait([first, joined, memory]);
  });

  test('an allowed short disk page does not answer callers waiting for a complete page', () async {
    const partial = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.partial',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 2,
      allowPartialDiskPage: true,
    );
    const complete = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.complete',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 2,
    );
    final limited = _MockLimitedQuery();
    final server = Completer<QuerySnapshot<Map<String, Object?>>>();
    when(() => collection.limit(2)).thenReturn(limited);
    when(() => limited.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => limited.get()).thenAnswer((_) => server.future);

    expect(await client.query<String>(partial, (_, id) => id), ['a']);
    final completed = expectLater(client.query<String>(complete, (_, id) => id), completion(['a', 'b']));
    server.complete(_snapshot(['a', 'b']));
    await completed;
    verify(() => limited.get()).called(1);
  });

  test('diskFirst skips background refresh while fresh and revalidates once stale', () async {
    DateTime now = DateTime.utc(2026, 6, 1, 12);
    final firestore = _MockFirestore();
    final timedClient = FirestoreTrackedClient(firestore, sink, clock: () => now);
    when(() => firestore.collection('walls')).thenReturn(collection);

    var serverCalls = 0;
    when(() => collection.get(any(that: predicate<GetOptions?>(_isCache)))).thenAnswer((_) async => snapA);
    when(() => collection.get()).thenAnswer((_) async {
      serverCalls++;
      return serverCalls == 1 ? snapB : snapNet;
    });

    // Cold read hits disk and triggers one background refresh.
    expect(await timedClient.query<String>(spec, (data, id) => id), <String>['a']);
    await Future<void>.delayed(Duration.zero);
    expect(serverCalls, 1);

    // Fresh memory hit within 30s TTL: no disk read, no background refresh.
    now = now.add(const Duration(seconds: 10));
    expect(await timedClient.query<String>(spec, (data, id) => id), <String>['b']);
    await Future<void>.delayed(Duration.zero);
    expect(serverCalls, 1);

    // Stale memory hit past 30s TTL: serves stale value immediately and refreshes once in background.
    now = now.add(const Duration(seconds: 31));
    expect(await timedClient.query<String>(spec, (data, id) => id), <String>['b']);
    await Future<void>.delayed(Duration.zero);
    expect(serverCalls, 2);
    expect(await timedClient.query<String>(spec, (data, id) => id), <String>['net']);
  });

  test('diskFirst accepts partial disk pages when allowPartialDiskPage is true', () async {
    const limitedPartial = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.disk_first_partial',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 10,
      allowPartialDiskPage: true,
    );
    final limitedQuery = _MockLimitedQuery();
    final server = Completer<QuerySnapshot<Map<String, dynamic>>>();
    when(() => collection.limit(10)).thenReturn(limitedQuery);
    when(
      () => limitedQuery.get(any(that: predicate<GetOptions?>(_isCache))),
    ).thenAnswer((_) async => _snapshot(['a', 'b']));
    when(() => limitedQuery.get()).thenAnswer((_) => server.future);

    expect(await client.query<String>(limitedPartial, (data, id) => id), <String>['a', 'b']);
    await Future<void>.delayed(Duration.zero);
    verify(() => limitedQuery.get()).called(1);
    server.complete(_snapshot(['a', 'b', 'c']));
    await Future<void>.delayed(Duration.zero);
  });

  test('diskFirst serves partial disk page as offline fallback when network is unavailable', () async {
    const limited = FirestoreQuerySpec(
      collection: 'walls',
      sourceTag: 'test.disk_first_offline_partial',
      cachePolicy: FirestoreCachePolicy.diskFirst,
      limit: 10,
    );
    final limitedQuery = _MockLimitedQuery();
    when(() => collection.limit(10)).thenReturn(limitedQuery);
    when(
      () => limitedQuery.get(any(that: predicate<GetOptions?>(_isCache))),
    ).thenAnswer((_) async => _snapshot(['a', 'b']));
    when(
      () => limitedQuery.get(),
    ).thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable', message: 'offline'));

    expect(await client.query<String>(limited, (data, id) => id), <String>['a', 'b']);
  });
}
