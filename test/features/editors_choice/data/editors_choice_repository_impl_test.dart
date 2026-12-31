import 'dart:async';
import 'dart:io';

import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/data/editors_choice_repository_impl.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/offline_sdk_firestore_client.dart';

Map<String, dynamic> _wall(
  String id, {
  List<String> collections = const <String>[],
  bool protected = true,
  bool withPickTime = true,
}) => <String, dynamic>{
  'id': id,
  'wallpaper_url': 'https://example.com/$id.jpg',
  'wallpaper_thumb': 'https://example.com/$id-thumb.jpg',
  'wallpaper_provider': 'Prism',
  'by': 'Ana',
  'creatorUid': 'creator-id',
  'review': true,
  'originalProtected': protected,
  'collections': collections,
  'is_streak_exclusive': false,
  'dropReserved': false,
  'dropWeek': null,
  'editorsChoiceAt': withPickTime ? '2026-10-30T10:00:00Z' : null,
};

class _PendingPicksClient extends FakeFirestoreClient {
  final reply = Completer<List<FakeDocRow>>();
  int queries = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, Object?>, String) map) async {
    queries++;
    return (await reply.future).map((row) => map(row.data, row.id)).toList();
  }
}

class _RacingPicksClient extends FakeFirestoreClient {
  final smaller = Completer<List<FakeDocRow>>();
  final larger = Completer<List<FakeDocRow>>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, Object?>, String) map) async {
    final rows = await (spec.limit == 60 ? smaller : larger).future;
    return rows.map((row) => map(row.data, row.id)).toList();
  }
}

void main() {
  late FakeFirestoreClient client;
  late FakeUserBlockRepository blocks;
  late SettingsLocalDataSource settings;
  late List<({String name, Map<String, Object?> data})> calls;
  Future<Object?> Function(String, Map<String, Object?>)? callerError;

  EditorsChoiceRepositoryImpl repository() => EditorsChoiceRepositoryImpl(
    client,
    blocks,
    settings,
    caller: (name, data) async {
      calls.add((name: name, data: data));
      final Future<Object?> Function(String, Map<String, Object?>)? error = callerError;
      if (error != null) return error(name, data);
      return <String, Object?>{'ok': true};
    },
  );

  setUp(() {
    client = FakeFirestoreClient();
    blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    calls = <({String name, Map<String, Object?> data})>[];
    callerError = null;
  });

  group('fetchPicks', () {
    test('drops ineligible picks and keeps the server order', () async {
      final Map<String, Map<String, dynamic>> walls = <String, Map<String, dynamic>>{
        'NEWEST': _wall('NEWEST'),
        'PREMIUM': _wall('PREMIUM', collections: <String>['mesh gradients']),
        'UNPROTECTED': _wall('UNPROTECTED', protected: false),
        'NOT_PICKED': _wall('NOT_PICKED', withPickTime: false),
        'OLDEST': _wall('OLDEST'),
      };
      client.onQuery = (spec) => <FakeDocRow>[for (final String id in walls.keys) (id: id, data: walls[id]!)];

      final List<String> ids = (await repository().fetchPicks(limit: 30)).map((wall) => wall.id).toList();

      expect(ids, <String>['NEWEST', 'OLDEST']);
      final FirestoreQuerySpec spec = client.querySpecs.single;
      expect(spec.collection, FirebaseCollections.walls);
      expect(spec.limit, 60);
      expect(spec.filters.single, const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true));
      expect(spec.orderBy.single, const FirestoreOrderBy(field: 'editorsChoiceAt', descending: true));
    });
    test('ineligible picks do not use up the limit', () async {
      final Map<String, Map<String, dynamic>> walls = <String, Map<String, dynamic>>{
        'PREMIUM': _wall('PREMIUM', collections: <String>['mesh gradients']),
        'UNPROTECTED': _wall('UNPROTECTED', protected: false),
        'A': _wall('A'),
        'B': _wall('B'),
        'C': _wall('C'),
      };
      client.onQuery = (spec) => <FakeDocRow>[
        for (final String id in walls.keys.take(spec.limit!)) (id: id, data: walls[id]!),
      ];

      final List<String> ids = (await repository().fetchPicks(limit: 2)).map((wall) => wall.id).toList();

      expect(ids, <String>['A', 'B']);
    });
  });

  group('setPick', () {
    test('updates mounted row and screen after a successful pick change', () async {
      List<FakeDocRow> rows = <FakeDocRow>[(id: 'PICK', data: _wall('PICK'))];
      client.onQuery = (_) => rows;
      final EditorsChoiceRepositoryImpl repo = repository();
      final EditorsChoiceCubit row = EditorsChoiceCubit(repo);
      final EditorsChoiceCubit screen = EditorsChoiceCubit(repo);
      addTearDown(row.close);
      addTearDown(screen.close);
      await Future.wait(<Future<void>>[row.load(limit: 30), screen.load(limit: 60)]);

      rows = <FakeDocRow>[];
      await repo.setPick(wallDocId: 'PICK', picked: false);
      await Future<void>.delayed(Duration.zero);

      expect((row.state as EditorsChoiceLoaded).walls, isEmpty);
      expect((screen.state as EditorsChoiceLoaded).walls, isEmpty);
      expect(client.querySpecs.map((spec) => spec.limit), <int>[60, 120, 60, 120]);
    });

    test('a failed pick change keeps the loaded picks without a reload', () async {
      client.onQuery = (_) => <FakeDocRow>[(id: 'PICK', data: _wall('PICK'))];
      final EditorsChoiceRepositoryImpl repo = repository();
      final EditorsChoiceCubit cubit = EditorsChoiceCubit(repo);
      addTearDown(cubit.close);
      await cubit.load(limit: 30);
      callerError = (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');

      await expectLater(repo.setPick(wallDocId: 'PICK', picked: false), throwsA(isA<FirebaseFunctionsException>()));
      await Future<void>.delayed(Duration.zero);

      expect((cubit.state as EditorsChoiceLoaded).walls.single.id, 'PICK');
      expect(client.querySpecs, hasLength(1));
    });

    test('pick changes skip closed cubits and cubits that have not loaded', () async {
      client.onQuery = (_) => <FakeDocRow>[];
      final EditorsChoiceRepositoryImpl repo = repository();
      final EditorsChoiceCubit closed = EditorsChoiceCubit(repo);
      final EditorsChoiceCubit idle = EditorsChoiceCubit(repo);
      addTearDown(idle.close);
      await closed.load(limit: 30);
      await closed.close();

      await repo.setPick(wallDocId: 'PICK', picked: false);
      await Future<void>.delayed(Duration.zero);

      expect(closed.isClosed, isTrue);
      expect(idle.state, isA<EditorsChoiceLoading>());
      expect(client.querySpecs, hasLength(1));
    });

    test('sends the wall id, the flag and a 32-character request id to setEditorsChoice', () async {
      await repository().setPick(wallDocId: 'wall-1', picked: true);

      expect(calls.single.name, 'setEditorsChoice');
      expect(calls.single.data['wallId'], 'wall-1');
      expect(calls.single.data['picked'], true);
      expect(calls.single.data['requestId'], isA<String>().having((id) => id.length, 'length', 32));
    });

    test('turns failed-precondition into EditorsChoiceNotEligible', () async {
      callerError = (_, _) async =>
          throw FirebaseFunctionsException(code: 'failed-precondition', message: 'not eligible');

      await expectLater(
        repository().setPick(wallDocId: 'wall-1', picked: true),
        throwsA(isA<EditorsChoiceNotEligible>()),
      );
    });

    test('rethrows other callable errors', () async {
      callerError = (_, _) async => throw FirebaseFunctionsException(code: 'permission-denied', message: 'no');

      await expectLater(
        repository().setPick(wallDocId: 'wall-1', picked: true),
        throwsA(isA<FirebaseFunctionsException>()),
      );
    });
  });

  for (final bool unknown in <bool>[false, true]) {
    test('cached picks use blocks after the disk read (unknown: $unknown)', () async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-picks-blocks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final started = Completer<void>();
      final resume = Completer<void>();
      final store = DurableJsonStore(
        'picks',
        directory: dir,
        beforeReadContents: (_) async {
          started.complete();
          await resume.future;
        },
      );
      client.onQuery = (_) => <FakeDocRow>[(id: 'A', data: _wall('A'))];
      await EditorsChoiceRepositoryImpl(client, blocks, settings, store: store).fetchPicks(limit: 10);

      final reader = EditorsChoiceRepositoryImpl(client, blocks, settings, store: store);
      final pending = reader.readCachedPicks(limit: 10);
      await started.future;
      if (unknown) {
        blocks.emitUnknown();
      } else {
        blocks.completeInitial(<String>{'creator-id'});
      }
      resume.complete();

      expect(await pending, unknown ? isNull : isEmpty);
    });
  }

  test('a fetch started before removing a pick cannot restore either snapshot', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-picks-mutation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = DurableJsonStore('picks', directory: dir);
    final pendingClient = _PendingPicksClient();
    final repo = EditorsChoiceRepositoryImpl(
      pendingClient,
      blocks,
      settings,
      store: store,
      caller: (_, _) async => null,
    );
    final pending = repo.fetchPicks(limit: 10);
    await repo.setPick(wallDocId: 'A', picked: false);
    pendingClient.reply.complete(<FakeDocRow>[(id: 'A', data: _wall('A'))]);
    await pending;

    final restarted = EditorsChoiceRepositoryImpl(client, blocks, settings, store: store);
    final disk = await restarted.readCachedPicks(limit: 10);
    final memoryOrDisk = await repo.readCachedPicks(limit: 10);
    expect((disk, memoryOrDisk), (null, null));
  });

  group('disk SWR and memory cache', () {
    test('the smaller query finishing last cannot replace the larger saved snapshot until expiry', () async {
      final dir = Directory.systemTemp.createTempSync('prism-picks-race');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('picks', directory: dir);
      final racing = _RacingPicksClient();
      DateTime now = DateTime.utc(2026);
      final repo = EditorsChoiceRepositoryImpl(racing, blocks, settings, store: store, now: () => now);
      final smaller = repo.fetchPicks(limit: 30);
      final larger = repo.fetchPicks(limit: 60);
      final rows = <FakeDocRow>[for (int i = 0; i < 100; i++) (id: 'wall-$i', data: _wall('wall-$i'))];
      racing.larger.complete(rows);
      expect(await larger, hasLength(60));
      racing.smaller.complete(rows.take(40).toList());
      expect(await smaller, hasLength(30));
      expect(await repo.readCachedPicks(limit: 60), hasLength(60));

      final restarted = EditorsChoiceRepositoryImpl(client, blocks, settings, store: store);
      expect(await restarted.readCachedPicks(limit: 60), hasLength(60));

      now = now.add(const Duration(minutes: 6));
      expect(await repo.fetchPicks(limit: 30), hasLength(30));
      expect(await restarted.readCachedPicks(limit: 60), hasLength(40));
    });

    test('caches picks in memory within TTL and serves disk snapshot offline', () async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-editors-choice-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final DurableJsonStore store = DurableJsonStore('editors_choice', directory: dir);
      DateTime now = DateTime.utc(2026, 11, 1, 12);
      client.onQuery = (_) => <FakeDocRow>[(id: 'A', data: _wall('A'))];
      final EditorsChoiceRepositoryImpl repo = EditorsChoiceRepositoryImpl(
        client,
        blocks,
        settings,
        store: store,
        now: () => now,
      );

      expect((await repo.fetchPicks(limit: 10)).single.id, 'A');
      expect(client.querySpecs, hasLength(1));

      // Within 5m TTL, repeat fetch hits memory cache (0 Firestore reads).
      now = now.add(const Duration(minutes: 2));
      expect((await repo.fetchPicks(limit: 10)).single.id, 'A');
      expect(client.querySpecs, hasLength(1));

      // Restarted offline repository serves persisted disk snapshot immediately.
      final FakeFirestoreClient offline = FakeFirestoreClient()
        ..queryError = FirestoreError(code: 'unavailable', message: 'offline');
      final EditorsChoiceRepositoryImpl restarted = EditorsChoiceRepositoryImpl(
        offline,
        blocks,
        settings,
        store: store,
        now: () => now,
      );
      expect((await restarted.readCachedPicks(limit: 10))?.single.id, 'A');
      expect((await restarted.fetchPicks(limit: 10)).single.id, 'A');
    });
  });

  test('an incomplete SDK cache offline cannot replace the saved picks', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-picks-sdk-cache');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('editors_choice', directory: dir);
    final sdk = OfflineSdkFirestoreClient(onQuery: (_) => <FakeDocRow>[(id: 'A', data: _wall('A'))])..online = true;
    EditorsChoiceRepositoryImpl open() => EditorsChoiceRepositoryImpl(sdk, blocks, settings, store: store);
    await open().fetchPicks(limit: 10);

    sdk
      ..online = false
      ..onQuery = (_) => const <FakeDocRow>[];
    expect((await open().fetchPicks(limit: 10)).single.id, 'A');
    expect((await open().readCachedPicks(limit: 10))!.single.id, 'A');
  });

  test('a block made while the picks are open hides that creator', () async {
    client.onQuery = (_) => <FakeDocRow>[
      (id: 'A', data: _wall('A')),
      (id: 'B', data: _wall('B')..['creatorUid'] = 'other'),
    ];
    final EditorsChoiceCubit cubit = EditorsChoiceCubit(repository());
    addTearDown(cubit.close);
    await cubit.load(limit: 10);
    expect((cubit.state as EditorsChoiceLoaded).walls, hasLength(2));

    blocks.completeInitial(<String>{'creator-id'});
    await pumpEventQueue();

    expect((cubit.state as EditorsChoiceLoaded).walls.map((w) => w.id), <String>['B']);
    expect(client.querySpecs, hasLength(1));
  });

  test('saved picks paint when the block list loads, before the server answers', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-picks-start');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('editors_choice', directory: dir);
    client.onQuery = (_) => <FakeDocRow>[(id: 'A', data: _wall('A'))];
    await EditorsChoiceRepositoryImpl(client, blocks, settings, store: store).fetchPicks(limit: 10);

    final starting = FakeUserBlockRepository.pending();
    final server = _PendingPicksClient();
    final EditorsChoiceCubit cubit = EditorsChoiceCubit(
      EditorsChoiceRepositoryImpl(server, starting, settings, store: store),
    );
    addTearDown(cubit.close);
    unawaited(cubit.load(limit: 10));
    await pumpEventQueue();
    expect(cubit.state, isA<EditorsChoiceLoading>());

    final painted = cubit.stream.firstWhere((s) => s is EditorsChoiceLoaded);
    starting.completeInitial(<String>{});
    expect(((await painted.timeout(const Duration(seconds: 2))) as EditorsChoiceLoaded).walls.single.id, 'A');
    await pumpEventQueue();
    expect(server.queries, 1);
  });
}
