import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/data/user_blocks/firebase_user_block_repository.dart';
import 'package:Prism/features/drops/data/repositories/drops_repository_impl.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/offline_block_list.dart';

class _NeverQueryClient extends FakeFirestoreClient {
  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) => Stream<({List<T> items, bool isFromCache})>.empty();
}

class _MetadataFirestoreClient extends FakeFirestoreClient {
  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) async* {
    yield (items: <T>[], isFromCache: true);
    yield (items: await query<T>(spec, map), isFromCache: false);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    querySpecs.add(spec);
    if (queryError case final Object error) throw error;
    final FirestoreFilter? idFilter = spec.filters
        .where((FirestoreFilter filter) => filter.field == firestoreDocumentIdField)
        .firstOrNull;
    if (idFilter != null) {
      final String id = idFilter.value! as String;
      final Map<String, dynamic>? data = docs[spec.collection]?[id];
      return data == null ? <T>[] : <T>[map(data, id)];
    }
    return (onQuery?.call(spec) ?? const <FakeDocRow>[])
        .map((FakeDocRow row) => map(row.data, row.id))
        .toList(growable: false);
  }
}

Map<String, dynamic> _doc({required int startsAt, required int endsAt}) => <String, dynamic>{
  'title': 'Autumn',
  'startsAt': startsAt,
  'endsAt': endsAt,
  'priceWall': 30,
  'pricePack': 150,
  'count': 2,
  'walls': <Map<String, Object?>>[
    <String, Object?>{
      'id': 'A',
      'title': 'One',
      'thumb': 't1',
      'resolution': '1x1',
      'by': 'Ana',
      'seriesId': 's',
      'creatorUid': 'uid-ana',
    },
    <String, Object?>{'id': '', 'title': 'No id'},
    <String, Object?>{'id': 'B', 'title': 'Two', 'thumb': 't2'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final DateTime now = DateTime.utc(2026, 10, 14, 12);
  final int ms = now.millisecondsSinceEpoch;
  late FakeFirestoreClient client;
  late DropsRepositoryImpl repository;
  late Directory directory;

  setUp(() {
    client = _MetadataFirestoreClient();
    directory = Directory.systemTemp.createTempSync('prism-drops-test');
    repository = DropsRepositoryImpl(client, store: DurableJsonStore('drops', directory: directory));
  });

  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    directory.deleteSync(recursive: true);
  });

  test('rename updates the offline Drop snapshot used after a transient read failure', () async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial(<String>{}));
    backend.onCall = (_, _) async => <String, Object?>{'title': 'Night Swim', 'applied': 'drop'};
    client.docs[FirebaseCollections.drops] = {'2026-W42': _doc(startsAt: ms - 1000, endsAt: ms + 5000)};
    expect((await repository.fetchByWeekKey('2026-W42')).data!.title, 'Autumn');

    final Result<String> renamed = await repository.rename('2026-W42', '  Night   Swim  ');
    expect(renamed.data, 'Night Swim');

    repository = DropsRepositoryImpl(client, store: DurableJsonStore('drops', directory: directory));
    client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final Result<DropEntity?> offline = await repository.fetchByWeekKey('2026-W42');

    expect(offline.data!.title, 'Night Swim');
  });

  group('fetchLive', () {
    test('asks for the next Drop that has not ended, oldest end first', () async {
      await repository.fetchLive(now);

      final FirestoreQuerySpec spec = client.querySpecs.single;
      expect(spec.collection, FirebaseCollections.drops);
      expect(spec.sourceTag, 'drops.live');
      expect(spec.filters.single.field, 'endsAt');
      expect(spec.filters.single.op, FirestoreFilterOp.isGreaterThan);
      expect(spec.filters.single.value, ms);
      expect(spec.orderBy.single.field, 'endsAt');
      expect(spec.orderBy.single.descending, isFalse);
      expect(spec.limit, 1);
    });

    test('maps the doc, skips walls without an id and reads epoch ms times', () async {
      client.onQuery = (_) => [(id: '2026-W42', data: _doc(startsAt: ms - 1000, endsAt: ms + 1000))];

      final drop = (await repository.fetchLive(now)).data!;

      expect(drop.weekKey, '2026-W42');
      expect(drop.title, 'Autumn');
      expect(drop.startsAt, DateTime.fromMillisecondsSinceEpoch(ms - 1000, isUtc: true));
      expect((drop.priceWall, drop.pricePack, drop.count), (30, 150, 2));
      expect(drop.walls.map((w) => w.id), <String>['A', 'B']);
      expect(drop.walls.first.by, 'Ana');
      expect(drop.walls.first.creatorUid, 'uid-ana');
      // Drops planned before the snapshot copied creatorUid hold only Studio walls.
      expect(drop.walls.last.creatorUid, 'prism-studio');
    });

    test('is null when the next Drop has not started yet', () async {
      client.onQuery = (_) => [(id: '2026-W43', data: _doc(startsAt: ms + 1000, endsAt: ms + 5000))];

      expect((await repository.fetchLive(now)).data, isNull);
    });

    test('is null when there is no Drop, and a failure when the query throws', () async {
      expect((await repository.fetchLive(now)).data, isNull);

      client.queryError = StateError('boom');
      expect((await repository.fetchLive(now)).isFailure, isTrue);
    });

    test('skips a doc with no time window', () async {
      client.onQuery = (_) => [
        (id: '2026-W42', data: <String, dynamic>{'title': 'Broken'}),
      ];

      expect((await repository.fetchLive(now)).data, isNull);
    });
  });

  group('fetchByWeekKey', () {
    test('reads the doc by id', () async {
      client.docs[FirebaseCollections.drops] = {'2026-W41': _doc(startsAt: ms - 9000, endsAt: ms - 1000)};

      expect((await repository.fetchByWeekKey('2026-W41')).data!.weekKey, '2026-W41');
      expect((await repository.fetchByWeekKey('2026-W01')).data, isNull);
    });
  });

  test('persists recent weeks across repository restart for transient failures only', () async {
    client.onQuery = (_) => [(id: '2026-W42', data: _doc(startsAt: ms - 1000, endsAt: ms + 5000))];
    expect((await repository.fetchLive(now)).data!.title, 'Autumn');

    final FakeFirestoreClient offline = _MetadataFirestoreClient()
      ..queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final DropsRepositoryImpl restarted = DropsRepositoryImpl(
      offline,
      store: DurableJsonStore('drops', directory: directory),
      readTimeout: const Duration(milliseconds: 10),
    );
    final DropEntity savedDrop = (await restarted.fetchLive(now)).data!;
    expect(savedDrop.weekKey, '2026-W42');
    expect(savedDrop.walls.first.creatorUid, 'uid-ana');

    final FakeFirestoreClient empty = _MetadataFirestoreClient();
    final DropsRepositoryImpl authoritative = DropsRepositoryImpl(
      empty,
      store: DurableJsonStore('drops', directory: directory),
    );
    expect((await authoritative.fetchLive(now)).data, isNull);
    empty.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    expect((await authoritative.fetchLive(now)).isFailure, isTrue);
  });

  test('reads legacy and blank creator UIDs from saved Drops as Prism Studio', () async {
    final DurableJsonStore store = DurableJsonStore('drops', directory: directory);
    await store.write('recent', <String, Object?>{
      'drops': <Object?>[
        <String, Object?>{
          'weekKey': '2026-W42',
          'title': 'Autumn',
          'startsAt': ms - 1000,
          'endsAt': ms + 5000,
          'walls': <Object?>[
            <String, Object?>{'id': 'legacy'},
            <String, Object?>{'id': 'blank', 'creatorUid': ''},
            <String, Object?>{'id': 'whitespace', 'creatorUid': '   '},
          ],
        },
      ],
    });
    final FakeFirestoreClient offline = _MetadataFirestoreClient()
      ..queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final DropsRepositoryImpl restarted = DropsRepositoryImpl(offline, store: store);

    final DropEntity? savedDrop = (await restarted.fetchLive(now)).data;

    expect(savedDrop!.walls.map((DropWall wall) => wall.creatorUid), <String>[
      'prism-studio',
      'prism-studio',
      'prism-studio',
    ]);
  });

  test('skips malformed saved Drops and persists a successful server result', () async {
    final DurableJsonStore store = DurableJsonStore('drops', directory: directory);
    await store.write('recent', <String, Object?>{
      'drops': <Object?>[
        <String, Object?>{'weekKey': 'broken'},
      ],
    });
    client.onQuery = (_) => [(id: '2026-W42', data: _doc(startsAt: ms - 1000, endsAt: ms + 5000))];

    expect((await repository.fetchLive(now)).data!.weekKey, '2026-W42');

    final FakeFirestoreClient offline = _MetadataFirestoreClient()
      ..queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final DropsRepositoryImpl restarted = DropsRepositoryImpl(offline, store: store);
    expect((await restarted.fetchLive(now)).data!.weekKey, '2026-W42');
  });

  test('bounded repository timeout falls back to the recent saved Drop', () async {
    client.onQuery = (_) => [(id: '2026-W42', data: _doc(startsAt: ms - 1000, endsAt: ms + 5000))];
    await repository.fetchLive(now);
    final DropsRepositoryImpl timedOut = DropsRepositoryImpl(
      _NeverQueryClient(),
      store: DurableJsonStore('drops', directory: directory),
      readTimeout: const Duration(milliseconds: 1),
    );
    expect((await timedOut.fetchLive(now)).data!.weekKey, '2026-W42');
  });

  test('saved Drops hide blocked walls and do not expose walls while the block list is unknown', () async {
    const week = '2026-W42';
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    await getIt.reset();
    getIt.registerSingleton<UserBlockRepository>(blocks);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'viewer'
      ..loggedIn = true;
    client.onQuery = (_) => [(id: week, data: _doc(startsAt: ms - 1000, endsAt: ms + 1000))];
    expect((await repository.fetchLive(now)).data!.walls.map((wall) => wall.id), ['A', 'B']);

    blocks.completeInitial(<String>{'uid-ana'});
    expect((await repository.readCachedLive(now))!.walls.map((wall) => wall.id), ['B']);
    expect((await repository.readCachedByWeekKey(week))!.walls.map((wall) => wall.id), ['B']);
    expect((await repository.readCachedPast([week])).single.walls.map((wall) => wall.id), ['B']);
    client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    expect((await repository.fetchLive(now)).data!.walls.map((wall) => wall.id), ['B']);

    blocks.emitUnknown();
    blocks.timeOutInitialLoad();
    expect(await repository.readCachedByWeekKey(week), isNull);
    expect((await repository.fetchByWeekKey(week)).data, isNull);

    blocks.completeInitial(<String>{});
    expect((await repository.readCachedByWeekKey(week))!.walls.map((wall) => wall.id), ['A', 'B']);
  });

  test('an ended Drop uses its saved title until the revalidation window expires', () async {
    const week = '2026-W42';
    DateTime clock = now;
    final store = DurableJsonStore('drops', directory: directory);
    final repo = DropsRepositoryImpl(client, store: store, now: () => clock);
    final doc = _doc(startsAt: ms - 5000, endsAt: ms - 1000);
    client.docs[FirebaseCollections.drops] = {week: doc};
    expect((await repo.fetchByWeekKey(week)).data!.title, 'Autumn');
    doc['title'] = 'Renamed on another device';

    clock = now.add(const Duration(hours: 1));
    expect((await repo.fetchByWeekKey(week)).data!.title, 'Autumn');
    expect(client.querySpecs, hasLength(1));

    clock = now.add(const Duration(days: 2));
    final restarted = DropsRepositoryImpl(client, store: store, now: () => clock);
    expect((await restarted.readCachedByWeekKey(week))!.title, 'Autumn');
    expect((await restarted.fetchByWeekKey(week)).data!.title, 'Renamed on another device');
    expect(client.querySpecs, hasLength(2));
  });

  test('a live snapshot gets revalidated after closing and remains usable offline', () async {
    const week = '2026-W42';
    DateTime clock = now;
    final store = DurableJsonStore('drops', directory: directory);
    final doc = _doc(startsAt: ms - 1000, endsAt: ms + 1000)..['collectors'] = 2;
    client.onQuery = (_) => [(id: week, data: doc)];
    client.docs[FirebaseCollections.drops] = {week: doc};
    final repo = DropsRepositoryImpl(client, store: store, now: () => clock);
    expect((await repo.fetchLive(clock)).data!.collectors, 2);

    clock = now.add(const Duration(seconds: 2));
    final restarted = DropsRepositoryImpl(client, store: store, now: () => clock);
    doc['collectors'] = 8;
    client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    expect((await restarted.fetchByWeekKey(week)).data!.collectors, 2);
    expect(client.querySpecs, hasLength(2));

    client.queryError = null;
    expect((await restarted.fetchByWeekKey(week)).data!.collectors, 8);
    expect((await restarted.fetchByWeekKey(week)).data!.collectors, 8);
    expect(client.querySpecs, hasLength(3));
  });

  test('caches up to 60 past weeks on disk and skips repeat reads for fresh ended Drops', () async {
    final DurableJsonStore store = DurableJsonStore('drops', directory: directory);
    final DropsRepositoryImpl repo = DropsRepositoryImpl(client, store: store, now: () => now);
    client.docs[FirebaseCollections.drops] = <String, Map<String, dynamic>>{
      for (int i = 1; i <= 55; i++)
        '2025-W${i.toString().padLeft(2, '0')}': _doc(startsAt: ms - 9000 - i * 1000, endsAt: ms - 1000 - i * 1000),
    };
    for (int i = 1; i <= 55; i++) {
      final String week = '2025-W${i.toString().padLeft(2, '0')}';
      expect((await repo.fetchByWeekKey(week)).data!.weekKey, week);
    }
    expect(client.querySpecs, hasLength(55));

    // Restarting with an offline/empty client serves all 55 ended Drops directly from disk with 0 server reads.
    final FakeFirestoreClient freshClient = _MetadataFirestoreClient();
    final DropsRepositoryImpl restarted = DropsRepositoryImpl(freshClient, store: store, now: () => now);
    for (int i = 1; i <= 55; i++) {
      final String week = '2025-W${i.toString().padLeft(2, '0')}';
      expect((await restarted.fetchByWeekKey(week)).data!.weekKey, week);
    }
    expect(freshClient.querySpecs, isEmpty);
  });

  group('block list', () {
    const week = '2026-W42';
    void signIn() => app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'viewer'
      ..loggedIn = true;

    test('an unknown list fails the load, so it never reads as no live Drop', () async {
      signIn();
      final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      client.onQuery = (_) => [(id: week, data: _doc(startsAt: ms - 1000, endsAt: ms + 1000))];
      client.docs[FirebaseCollections.drops] = {week: _doc(startsAt: ms - 1000, endsAt: ms + 1000)};

      expect((await repository.fetchLive(now)).isFailure, isTrue);
      expect((await repository.fetchByWeekKey(week)).isFailure, isTrue);
      client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
      expect((await repository.fetchLive(now)).isFailure, isTrue);
      expect((await repository.fetchByWeekKey(week)).isFailure, isTrue);

      // With no Drop on the server the answer is a real empty one, also while the list is unknown.
      client
        ..queryError = null
        ..onQuery = (_) => [];
      expect((await repository.fetchLive(now)).isSuccess, isTrue);
    });

    test('a list on disk lets the saved Drop paint while the server list never answers', () async {
      signIn();
      client.onQuery = (_) => [(id: week, data: _doc(startsAt: ms - 1000, endsAt: ms + 1000))];
      getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial(<String>{}));
      await repository.fetchLive(now);
      await getIt.reset();
      final FirebaseUserBlockRepository blocks = await offlineBlockList('viewer', <String>{'uid-ana'});
      getIt.registerSingleton<UserBlockRepository>(blocks);

      final DropEntity? saved = await repository.readCachedLive(now).timeout(const Duration(seconds: 2));
      expect(saved!.walls.map((wall) => wall.id), <String>['B']);
    });
  });
}
