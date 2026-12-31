import 'dart:io';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter_test/flutter_test.dart';

class _SpecFirestore extends Fake implements FirestoreClient, FirestoreQueryCacheInvalidator {
  final List<String?> invalidated = <String?>[];

  @override
  void clearQueryCache({String? collection}) => invalidated.add(collection);

  FirestoreQuerySpec? spec;
  final List<FirestoreQuerySpec> specs = <FirestoreQuerySpec>[];
  bool? lastPreferCacheFirst;
  Object? queryError;

  /// Offline, the SDK answers a normal query from its cache, here an empty one. Only a server read fails.
  bool offlineWithEmptyCache = false;

  /// The memory cache holds an empty answer from before the first canvas.
  bool emptyCache = false;
  Map<String, dynamic> rowData = <String, dynamic>{'status': 'frozen', 'startsAt': 1000, 'endsAt': 2000};
  String rowId = '2027-W01';

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    this.spec = spec;
    specs.add(spec);
    if (queryError != null) throw queryError!;
    final bool server = spec.cachePolicy == FirestoreCachePolicy.serverOnly;
    if (offlineWithEmptyCache) {
      if (server) throw StateError('offline');
      return <T>[];
    }
    if (emptyCache && !server) return <T>[];
    return <T>[map(rowData, rowId)];
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    lastPreferCacheFirst = preferCacheFirst;
    return map(rowData, id);
  }
}

void main() {
  Future<PlaceResult> placeWith(Future<Object?> Function(String, Map<String, Object?>) call) =>
      PlaceRepository.withCaller(
        _SpecFirestore(),
        call,
      ).place(x: 1, y: 2, colour: 3, requestId: 'r', weekKey: '2027-W01');

  test('placePixel carries the week the user was looking at', () async {
    Map<String, Object?>? sent;
    await placeWith((String name, Map<String, Object?> data) async {
      sent = data;
      return <String, Object?>{'ok': true, 'nextAtMs': 5, 'cooldownMs': 180000};
    });
    expect(sent!['weekKey'], '2027-W01');
  });

  test('a transport failure is unconfirmed, a definite refusal is not', () async {
    for (final String code in <String>['unavailable', 'deadline-exceeded', 'internal']) {
      final PlaceResult result = await placeWith(
        (_, _) async => throw cf.FirebaseFunctionsException(code: code, message: ''),
      );
      expect((result as PlaceRefused).refusal, PlaceRefusal.unconfirmed, reason: code);
    }
    expect(
      ((await placeWith((_, _) async => throw StateError('socket'))) as PlaceRefused).refusal,
      PlaceRefusal.unconfirmed,
    );
    expect(((await placeWith((_, _) async => null)) as PlaceRefused).refusal, PlaceRefusal.unconfirmed);
    final PlaceResult denied = await placeWith(
      (_, _) async => throw cf.FirebaseFunctionsException(code: 'invalid-argument', message: ''),
    );
    expect((denied as PlaceRefused).refusal, PlaceRefusal.failed);
    final PlaceResult closed = await placeWith(
      (_, _) async => <String, Object?>{'ok': false, 'reason': 'place_closed'},
    );
    expect((closed as PlaceRefused).refusal, PlaceRefusal.closed);
    final PlaceResult guest = await placeWith(
      (_, _) async => throw cf.FirebaseFunctionsException(code: 'unauthenticated', message: ''),
    );
    expect((guest as PlaceRefused).refusal, PlaceRefusal.guest);
  });

  test('latestFrozen asks for the newest frozen canvas only, from the server', () async {
    final _SpecFirestore firestore = _SpecFirestore();
    final PlaceCanvas? canvas = await PlaceRepository.withCaller(firestore, (_, _) async => null).latestFrozen();
    expect(canvas?.weekKey, '2027-W01');
    final FirestoreQuerySpec spec = firestore.spec!;
    expect(spec.limit, 1);
    expect(spec.filters.single.field, 'status');
    expect(spec.filters.single.value, 'frozen');
    expect(spec.orderBy.single.field, 'endsAt');
    expect(spec.orderBy.single.descending, isTrue);
    expect(spec.cachePolicy, FirestoreCachePolicy.serverOnly);
  });

  test('a canvas that was taken down does not come back from the saved final wall', () async {
    final Directory tmpDir = await Directory.systemTemp.createTemp('prism-place-repo-test-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final _SpecFirestore firestore = _SpecFirestore();
    final PlaceRepository repo = PlaceRepository.withCaller(
      firestore,
      (_, _) async => null,
      snapshots: DurableJsonStore('place_repo_test', directory: tmpDir),
      clock: () => DateTime.fromMillisecondsSinceEpoch(1500),
    );
    await repo.latestFrozen();
    firestore.rowData = <String, dynamic>{'status': 'removed', 'startsAt': 1000, 'endsAt': 2000};
    await repo.latest();
    expect(firestore.invalidated, <String>['placeCanvases']);
    firestore.queryError = StateError('offline');
    await expectLater(repo.latestFrozen(), throwsStateError);
  });

  test('a takedown of an older week keeps the saved newer one', () async {
    final Directory tmpDir = await Directory.systemTemp.createTemp('prism-place-repo-test-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final _SpecFirestore firestore = _SpecFirestore()..rowId = '2027-W02';
    final PlaceRepository repo = PlaceRepository.withCaller(
      firestore,
      (_, _) async => null,
      snapshots: DurableJsonStore('place_repo_test', directory: tmpDir),
    );
    await repo.latestFromServer();
    firestore
      ..rowId = '2027-W01'
      ..rowData = <String, dynamic>{'status': 'removed', 'startsAt': 1000, 'endsAt': 2000};
    await repo.latestFromServer();

    firestore.queryError = StateError('offline');
    expect((await repo.latest())?.weekKey, '2027-W02');
  });

  test('latest asks the server when the saved canvas is an old frozen week', () async {
    final _SpecFirestore firestore = _SpecFirestore();
    await PlaceRepository.withCaller(
      firestore,
      (_, _) async => null,
      clock: () => DateTime.fromMillisecondsSinceEpoch(2500),
    ).latest();
    expect(firestore.specs.map((s) => s.cachePolicy), <FirestoreCachePolicy>[
      FirestoreCachePolicy.diskFirst,
      FirestoreCachePolicy.serverOnly,
    ]);
  });

  test('latest uses diskFirst, asks the server once the open canvas ends, and falls back to disk offline', () async {
    final Directory tmpDir = await Directory.systemTemp.createTemp('prism-place-repo-test-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final DurableJsonStore snapshots = DurableJsonStore('place_repo_test', directory: tmpDir);
    DateTime now = DateTime.fromMillisecondsSinceEpoch(1500);

    final _SpecFirestore firestore = _SpecFirestore()
      ..rowData = <String, dynamic>{'status': 'open', 'startsAt': 1000, 'endsAt': 2000};
    final PlaceRepository repo = PlaceRepository.withCaller(
      firestore,
      (_, _) async => null,
      snapshots: snapshots,
      clock: () => now,
    );

    final PlaceCanvas? open = await repo.latest();
    expect(open?.status, PlaceStatus.open);
    expect(firestore.specs.single.cachePolicy, FirestoreCachePolicy.diskFirst);
    expect(firestore.specs.single.dedupeWindowMs, greaterThan(0));
    await pumpEventQueue();

    // Offline fallback restores persisted canvas from DurableJsonStore.
    firestore.queryError = StateError('offline');
    final PlaceCanvas? offline = await repo.latest();
    expect(offline?.weekKey, '2027-W01');
    expect(offline?.status, PlaceStatus.open);

    // Once endsAt passes, latest() asks the server to catch the freeze transition.
    firestore.queryError = null;
    firestore.specs.clear();
    now = DateTime.fromMillisecondsSinceEpoch(2500);
    await repo.latest();
    expect(firestore.specs.map((s) => s.cachePolicy).toList(), <FirestoreCachePolicy>[
      FirestoreCachePolicy.diskFirst,
      FirestoreCachePolicy.serverOnly,
    ]);

    await repo.canvasForWeek('2027-W01');
    expect(firestore.lastPreferCacheFirst, isFalse);
  });

  test('latest does not take an empty cache answer as no canvas', () async {
    final Directory tmpDir = await Directory.systemTemp.createTemp('prism-place-repo-test-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final DurableJsonStore snapshots = DurableJsonStore('place_repo_test', directory: tmpDir);
    final _SpecFirestore firestore = _SpecFirestore()
      ..rowData = <String, dynamic>{'status': 'open', 'startsAt': 1000, 'endsAt': 2000}
      ..emptyCache = true;
    final PlaceRepository repo = PlaceRepository.withCaller(
      firestore,
      (_, _) async => null,
      snapshots: snapshots,
      clock: () => DateTime.fromMillisecondsSinceEpoch(1500),
    );
    expect((await repo.latest())?.weekKey, '2027-W01');
    await snapshots.readAll();

    firestore.offlineWithEmptyCache = true;
    expect((await repo.latest())?.weekKey, '2027-W01');
    await pumpEventQueue();
    expect(await snapshots.readAll(), hasLength(1));
  });

  test('latest fails when offline with nothing saved, so Home can try again', () async {
    final Directory tmpDir = await Directory.systemTemp.createTemp('prism-place-repo-test-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final PlaceRepository repo = PlaceRepository.withCaller(
      _SpecFirestore()..offlineWithEmptyCache = true,
      (_, _) async => null,
      snapshots: DurableJsonStore('place_repo_test', directory: tmpDir),
    );
    await expectLater(repo.latest(), throwsStateError);
  });
}
