import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/data/collections/provider/collections_without_provider.dart';
import 'package:Prism/data/offline/offline_snapshot_codec.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';

class _ThrowingFeedCache extends FakeFeedCacheLocalDataSource {
  @override
  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) => Future<void>.error(StateError('cache unavailable'));
}

class _HangingFirestoreClient extends FakeFirestoreClient {
  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) =>
      Completer<List<T>>().future;
}

class _SlowFirestoreClient extends FakeFirestoreClient {
  final Completer<List<FakeDocRow>> gate = Completer<List<FakeDocRow>>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, Object?>, String) map) async {
    querySpecs.add(spec);
    return (await gate.future).map((row) => map(row.data, row.id)).toList();
  }
}

/// 30 rows in pages. While [offline], a server read fails, and every other read gets the 2 rows on the SDK disk.
class _SdkFallbackFirestoreClient extends FakeFirestoreClient {
  bool offline = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (offline && spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      throw FirestoreError(code: 'unavailable', message: 'offline');
    }
    final int start = spec.startAfterDocId == null ? 0 : int.parse(spec.startAfterDocId!) + 1;
    return <T>[
      for (int i = start; i < (offline ? start + 2 : 30) && i < start + spec.limit!; i++)
        map(<String, dynamic>{..._wall('$i'), 'name': '$i'}, '$i'),
    ];
  }
}

class _PendingBlockRepository extends FakeUserBlockRepository {
  _PendingBlockRepository() : super.pending();

  final Completer<void> requested = Completer<void>();

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    if (!requested.isCompleted) requested.complete();
    return super.loadBlockedCreators();
  }
}

class _BlockedWhileFiltering extends FakeUserBlockRepository {
  _BlockedWhileFiltering(this.next) : super.pending();

  final Set<String> next;

  @override
  Future<BlockedCreators> loadBlockedCreators() async {
    completeInitial(next);
    return KnownBlockedCreators(const <String>{});
  }
}

class _GatedCache extends FakeFeedCacheLocalDataSource {
  String? gatedScope;
  final Completer<void> readStarted = Completer<void>();
  final Completer<void> readGate = Completer<void>();

  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async {
    final snapshot = snapshots['$source/$scope'];
    if (scope == gatedScope && !readStarted.isCompleted) {
      readStarted.complete();
      await readGate.future;
    }
    return snapshot;
  }
}

class _FirstFilterGated extends FakeUserBlockRepository {
  _FirstFilterGated() : super.pending();

  final Completer<void> started = Completer<void>();
  final Completer<BlockedCreators> gate = Completer<BlockedCreators>();

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    if (!started.isCompleted) {
      started.complete();
      return gate.future.then((blocked) {
        if (blocked case KnownBlockedCreators(:final uids)) completeInitial(uids);
        return blocked;
      });
    }
    completeInitial(<String>{});
    return Future<BlockedCreators>.value(KnownBlockedCreators(<String>{}));
  }
}

class _FirstQueryGated extends FakeFirestoreClient {
  final Completer<void> started = Completer<void>();
  final Completer<List<FakeDocRow>> gate = Completer<List<FakeDocRow>>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (started.isCompleted) return super.query(spec, map);
    querySpecs.add(spec);
    started.complete();
    return (await gate.future).map((row) => map(row.data, row.id)).toList();
  }
}

FeedSnapshot _savedWalls(String id, {bool hasMore = true}) => FeedSnapshot(
  payload: OfflineSnapshotCodec.encodeCollectionWalls(
    items: <Map<String, dynamic>>[_wall(id)],
    lastDocId: '$id-doc',
    hasMore: hasMore,
  ),
  cachedAtUtc: DateTime.now().toUtc(),
  ttlHours: 24,
);

Map<String, dynamic> _wall(String id) => <String, dynamic>{'id': id, 'creatorUid': id};

void main() {
  late FakeFirestoreClient firestore;

  setUp(() {
    collections = <Map<String, dynamic>>[];
    anyCollectionWalls = <Map<String, dynamic>>[];
    firestore = FakeFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial(<String>{}));
  });

  tearDown(() async {
    collections = <Map<String, dynamic>>[];
    anyCollectionWalls = <Map<String, dynamic>>[];
    await getIt.reset();
  });

  group('getCollections', () {
    test('a delayed old index cache cannot replace a newer index or start another query', () async {
      final cache = _GatedCache()..gatedScope = 'index';
      cache.snapshots['collections/index'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionIndex(<Map<String, dynamic>>[
          <String, dynamic>{'name': 'old'},
        ]),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      final first = getCollections();
      await cache.readStarted.future;
      firestore.onQuery = (_) => <FakeDocRow>[
        (id: 'new', data: <String, dynamic>{'name': 'new'}),
      ];
      await getCollections(forceRefresh: true);
      cache.readGate.complete();
      await first;

      expect(collections.single['name'], 'new');
      expect(firestore.querySpecs, hasLength(1));
      expect(OfflineSnapshotCodec.decodeCollectionIndex(cache.snapshots['collections/index']).single['name'], 'new');
    });

    test('successful empty index replaces and persists a warm index for an offline reopen', () async {
      firestore.onQuery = (_) => <FakeDocRow>[
        (id: 'old', data: <String, dynamic>{'name': 'old'}),
      ];
      await getCollections();
      firestore.onQuery = (_) => <FakeDocRow>[];

      await getCollections(forceRefresh: true);

      expect(collections, isEmpty);
      final cache = getIt<FeedCacheLocalDataSource>();
      expect(
        OfflineSnapshotCodec.decodeCollectionIndex(await cache.read(source: 'collections', scope: 'index')),
        isEmpty,
      );
      collections = <Map<String, dynamic>>[];
      firestore.queryError = StateError('offline');
      await getCollections();
      expect(collections, isEmpty);
    });

    test('an older index query cannot replace a newer index', () async {
      final remote = _FirstQueryGated();
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);
      final first = getCollections();
      await remote.started.future;
      remote.onQuery = (_) => <FakeDocRow>[
        (id: 'new', data: <String, dynamic>{'name': 'new'}),
      ];
      await getCollections();
      remote.gate.complete(<FakeDocRow>[
        (id: 'old', data: <String, dynamic>{'name': 'old'}),
      ]);
      await first;

      expect(collections.single['name'], 'new');
      final snapshot = await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'index');
      expect(OfflineSnapshotCodec.decodeCollectionIndex(snapshot).single['name'], 'new');
    });

    test('replaces the list once the query succeeds', () async {
      firestore.onQuery = (_) => <FakeDocRow>[
        (id: 'c1', data: <String, dynamic>{'name': 'space'}),
      ];

      await getCollections();

      expect(collections.map((row) => row['name']), <String>['space']);
    });

    test('keeps the list on screen when the query throws', () async {
      collections = <Map<String, dynamic>>[
        <String, dynamic>{'name': 'old'},
      ];
      firestore.queryError = StateError('permission-denied');

      await getCollections();

      expect(collections.map((row) => row['name']), <String>['old']);
    });

    test('keeps a successful remote list when cache persistence fails', () async {
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(_ThrowingFeedCache());
      firestore.onQuery = (_) => <FakeDocRow>[
        (id: 'c1', data: <String, dynamic>{'name': 'space'}),
      ];

      await getCollections();

      expect(collections.map((row) => row['name']), <String>['space']);
    });

    test('returns cached collections when the remote query never completes', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/index'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionIndex(<Map<String, dynamic>>[
          <String, dynamic>{'name': 'saved'},
        ]),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(_HangingFirestoreClient());

      await getCollections();

      expect(collections.map((row) => row['name']), <String>['saved']);
    });

    test('short-circuits on a fresh saved list without starting a Firestore query', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/index'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionIndex(<Map<String, dynamic>>[
          <String, dynamic>{'name': 'cached-fresh'},
        ]),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      firestore.onQuery = (_) => <FakeDocRow>[
        (id: 'c1', data: <String, dynamic>{'name': 'remote'}),
      ];

      await getCollections();
      expect(collections.map((row) => row['name']), <String>['cached-fresh']);
      await pumpEventQueue();
      expect(firestore.querySpecs, isEmpty, reason: 'fresh 24h index must not start a 100-doc Firestore query');

      // Explicit forceRefresh still fetches the latest list from Firestore.
      await getCollections(forceRefresh: true);
      expect(collections.map((row) => row['name']), <String>['remote']);
      expect(firestore.querySpecs.single.limit, 100);
    });

    test('ignores background fetch and save errors when a stale saved list times out', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/index'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionIndex(<Map<String, dynamic>>[
          <String, dynamic>{'name': 'cached-stale'},
        ]),
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
        ttlHours: 24,
      );
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      final remote = _SlowFirestoreClient();
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);

      await getCollections();
      expect(collections.map((row) => row['name']), <String>['cached-stale']);
      remote.gate.completeError(StateError('offline'));
      await pumpEventQueue();
      expect(collections.map((row) => row['name']), <String>['cached-stale']);
      final saved = OfflineSnapshotCodec.decodeCollectionIndex(cache.snapshots['collections/index']);
      expect(saved.map((row) => row['name']), <String>['cached-stale']);
    });
  });

  test('the list and an open collection are saved when their documents have dates', () async {
    final Timestamp date = Timestamp.fromDate(DateTime.utc(2026, 12));
    firestore.onQuery = (spec) => <FakeDocRow>[
      for (final String id in <String>['one', 'two'])
        (id: id, data: <String, dynamic>{'id': id, 'name': id, 'createdAt': date, 'lastEditTime': date}),
    ];
    await getCollections();
    await getCollectionWithName('space');

    firestore.onQuery = (_) => throw StateError('offline');
    collections = <Map<String, dynamic>>[];
    anyCollectionWalls = <Map<String, dynamic>>[];
    await getCollections();
    await getCollectionWithName('space');

    expect(collections.map((row) => row['name']), <String>['one', 'two']);
    expect(anyCollectionWalls.map((wall) => wall['id']), <String>['one', 'two']);
  });

  test('an answer slower than the limit is saved for the next open', () async {
    firestore.onQuery = (_) => <FakeDocRow>[
      (id: 'old', data: <String, dynamic>{'id': 'old', 'name': 'old'}),
    ];
    await getCollections();
    await getCollectionWithName('space');
    final cache = getIt<FeedCacheLocalDataSource>() as FakeFeedCacheLocalDataSource;
    final FeedSnapshot oldWalls = cache.snapshots['collections/walls.space']!;
    cache.snapshots['collections/walls.space'] = FeedSnapshot(
      payload: oldWalls.payload,
      cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
      ttlHours: oldWalls.ttlHours,
    );
    final remote = _SlowFirestoreClient();
    await getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(remote);

    await Future.wait(<Future<void>>[getCollections(forceRefresh: true), getCollectionWithName('space')]);
    expect(collections.single['name'], 'old');
    expect(anyCollectionWalls.single['id'], 'old');

    remote.gate.complete(<FakeDocRow>[
      (id: 'new', data: <String, dynamic>{'id': 'new', 'name': 'new'}),
    ]);
    await pumpEventQueue();

    final index = OfflineSnapshotCodec.decodeCollectionIndex(await cache.read(source: 'collections', scope: 'index'));
    final walls = OfflineSnapshotCodec.decodeCollectionWalls(
      await cache.read(source: 'collections', scope: 'walls.space'),
    )!;
    expect(index.single['name'], 'new');
    expect(walls.items.single['id'], 'new');
    expect(walls.lastDocId, 'new');
    expect(anyCollectionWalls.single['id'], 'old');
    expect(collections.single['name'], 'old');
  });

  group('offline with an incomplete SDK disk cache', () {
    late FakeFeedCacheLocalDataSource cache;
    late _SdkFallbackFirestoreClient remote;

    void expire(String key) => cache.snapshots[key] = FeedSnapshot(
      payload: cache.snapshots[key]!.payload,
      cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
      ttlHours: 24,
    );

    setUp(() async {
      cache = getIt<FeedCacheLocalDataSource>() as FakeFeedCacheLocalDataSource;
      remote = _SdkFallbackFirestoreClient();
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);
      await getCollections();
      await getCollectionWithName('space');
      remote.offline = true;
    });

    for (final bool forceRefresh in <bool>[false, true]) {
      test('an old saved list stays, and stays old (refresh: $forceRefresh)', () async {
        expire('collections/index');

        await getCollections(forceRefresh: forceRefresh);
        await pumpEventQueue();

        expect(collections, hasLength(30));
        expect(cache.snapshots['collections/index']!.isStale, isTrue);
      });
    }

    test('a refresh keeps the walls, the cursor and the saved copy', () async {
      expire('collections/walls.space');

      await refreshCollectionWithName();

      expect(anyCollectionWalls, hasLength(24));
      expect(collectionHasMore, isTrue);
      expect(cache.snapshots['collections/walls.space']!.isStale, isTrue);
    });

    test('a next page that fails does not end the list', () async {
      await expectLater(seeMoreCollectionWithName(), throwsA(isA<FirestoreError>()));

      expect(collectionHasMore, isTrue);
      remote.offline = false;
      await seeMoreCollectionWithName();
      expect(anyCollectionWalls, hasLength(30));
      expect(collectionHasMore, isFalse);
    });

    test('a first open without a saved copy fails, and saves nothing', () async {
      await expectLater(getCollectionWithName('new'), throwsA(isA<FirestoreError>()));

      expect(cache.snapshots.containsKey('collections/walls.new'), isFalse);
    });

    test('a next page does not make an old first page look new', () async {
      remote.offline = false;
      expire('collections/walls.space');
      await getCollectionWithName('space');

      await seeMoreCollectionWithName();
      await pumpEventQueue();

      expect(anyCollectionWalls, hasLength(30));
      expect(cache.snapshots['collections/walls.space']!.isStale, isTrue);
    });

    test('a next page keeps a new first page new', () async {
      remote.offline = false;
      await seeMoreCollectionWithName();

      expect(cache.snapshots['collections/walls.space']!.isStale, isFalse);
    });
  });

  group('a late collection answer', () {
    Future<void> useFirestore(FirestoreClient client) async {
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(client);
    }

    Future<_SlowFirestoreClient> loadSlowly(Future<void> Function() load) async {
      final cache = getIt<FeedCacheLocalDataSource>() as FakeFeedCacheLocalDataSource;
      final FeedSnapshot saved = cache.snapshots['collections/walls.a']!;
      cache.snapshots['collections/walls.a'] = FeedSnapshot(
        payload: saved.payload,
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
        ttlHours: saved.ttlHours,
      );
      final slow = _SlowFirestoreClient();
      await useFirestore(slow);
      await load();
      expect(slow.querySpecs, hasLength(1), reason: 'the pending response must have a reader');
      await useFirestore(firestore);
      return slow;
    }

    Future<void> answer(_SlowFirestoreClient slow, String id) async {
      slow.gate.complete(<FakeDocRow>[(id: id, data: _wall(id))]);
      await pumpEventQueue();
    }

    Future<List<Object?>> savedIds() async => OfflineSnapshotCodec.decodeCollectionWalls(
      await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'walls.a'),
    )!.items.map((wall) => wall['id']).toList();

    setUp(() async {
      firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'old-$i', data: _wall('old-$i')));
      await getCollectionWithName('a');
    });

    test('does not replace the walls of a newer load', () async {
      final slow = await loadSlowly(() => getCollectionWithName('a'));
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'newer', data: _wall('newer'))];
      await refreshCollectionWithName();
      await answer(slow, 'late');

      expect(await savedIds(), <String>['newer']);
    });

    test('does not replace the late answer of a newer load', () async {
      final older = await loadSlowly(() => getCollectionWithName('a'));
      final newer = await loadSlowly(refreshCollectionWithName);
      await answer(newer, 'newer');
      await answer(older, 'older');

      expect(await savedIds(), <String>['newer']);
    });

    test('does not replace the longer list that a next page saved', () async {
      final slow = await loadSlowly(() => getCollectionWithName('a'));
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'next', data: _wall('next'))];
      await seeMoreCollectionWithName();
      await answer(slow, 'late');

      final saved = OfflineSnapshotCodec.decodeCollectionWalls(
        await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'walls.a'),
      )!;
      expect(saved.items, hasLength(25));
      expect(saved.lastDocId, 'next');
    });

    test('is not saved when the block list changes while it is filtered', () async {
      final slow = await loadSlowly(() => getCollectionWithName('a'));
      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(_BlockedWhileFiltering(<String>{'late'}));
      await answer(slow, 'late');

      expect(await savedIds(), hasLength(24));
    });
  });

  group('refreshCollectionWithName', () {
    Future<void> openCollection() async {
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'd1', data: _wall('one'))];
      await getCollectionWithName('space');
      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['one']);
    }

    test('swaps in the fresh walls', () async {
      await openCollection();
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'd2', data: _wall('two'))];

      await refreshCollectionWithName();

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['two']);
    });

    test('successful empty replacement clears cached walls, cursor and pagination through offline reopen', () async {
      await openCollection();
      firestore.onQuery = (_) => <FakeDocRow>[];

      await refreshCollectionWithName();

      expect(anyCollectionWalls, isEmpty);
      expect(collectionHasMore, isFalse);
      final cache = getIt<FeedCacheLocalDataSource>();
      final saved = OfflineSnapshotCodec.decodeCollectionWalls(
        await cache.read(source: 'collections', scope: 'walls.space'),
      )!;
      expect(saved.items, isEmpty);
      expect(saved.lastDocId, isNull);
      expect(saved.hasMore, isFalse);
      firestore.queryError = StateError('offline');
      await getCollectionWithName('space');
      expect(anyCollectionWalls, isEmpty);
      expect(collectionHasMore, isFalse);
      final queryCount = firestore.querySpecs.length;
      await seeMoreCollectionWithName();
      expect(firestore.querySpecs, hasLength(queryCount));
    });

    test('a delayed A cache cannot replace B or launch another query', () async {
      final cache = _GatedCache()..gatedScope = 'walls.a';
      cache.snapshots['collections/walls.a'] = _savedWalls('old-a');
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      final a = getCollectionWithName('a');
      await cache.readStarted.future;
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'b-doc', data: _wall('b'))];
      await getCollectionWithName('b');
      cache.readGate.complete();
      await a;

      expect(anyCollectionWalls.single['id'], 'b');
      expect(collectionHasMore, isFalse);
      expect(firestore.querySpecs, hasLength(1));
      expect(
        OfflineSnapshotCodec.decodeCollectionWalls(cache.snapshots['collections/walls.a'])!.items.single['id'],
        'old-a',
      );
      expect(OfflineSnapshotCodec.decodeCollectionWalls(cache.snapshots['collections/walls.b'])!.lastDocId, 'b-doc');
    });

    for (final bool cached in <bool>[false, true]) {
      test('a delayed ${cached ? 'cached' : 'remote'} A filter cannot commit into B', () async {
        final cache = getIt<FeedCacheLocalDataSource>() as FakeFeedCacheLocalDataSource;
        if (cached) cache.snapshots['collections/walls.a'] = _savedWalls('saved-a');
        final blocks = _FirstFilterGated();
        await getIt.unregister<UserBlockRepository>();
        getIt.registerSingleton<UserBlockRepository>(blocks);
        firestore.onQuery = (_) => <FakeDocRow>[(id: 'a-doc', data: _wall('a'))];
        final a = getCollectionWithName('a');
        await blocks.started.future;
        firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'b-$i', data: _wall('b-$i')));
        await getCollectionWithName('b');
        blocks.gate.complete(KnownBlockedCreators(<String>{}));
        await a;

        expect(firestore.querySpecs, hasLength(cached ? 1 : 2));
        expect(anyCollectionWalls.map((wall) => wall['id']), List<String>.generate(24, (i) => 'b-$i'));
        expect(collectionHasMore, isTrue);
        final savedB = OfflineSnapshotCodec.decodeCollectionWalls(cache.snapshots['collections/walls.b'])!;
        expect(savedB.items, hasLength(24));
        expect(savedB.lastDocId, 'b-23');
        expect(savedB.hasMore, isTrue);
        if (cached) {
          expect(
            OfflineSnapshotCodec.decodeCollectionWalls(cache.snapshots['collections/walls.a'])!.items.single['id'],
            'saved-a',
          );
        } else {
          expect(cache.snapshots['collections/walls.a'], isNull);
        }
        firestore.onQuery = (_) => <FakeDocRow>[];
        await seeMoreCollectionWithName();
        expect(firestore.querySpecs.last.startAfterDocId, 'b-23');
      });
    }

    test('A to B to A rejects the original A query by generation', () async {
      final remote = _FirstQueryGated();
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);
      final oldA = getCollectionWithName('a');
      await remote.started.future;
      remote.onQuery = (_) => <FakeDocRow>[(id: 'b-doc', data: _wall('b'))];
      await getCollectionWithName('b');
      remote.onQuery = (_) => <FakeDocRow>[(id: 'new-a-doc', data: _wall('new-a'))];
      await getCollectionWithName('a');
      remote.gate.complete(<FakeDocRow>[(id: 'old-a-doc', data: _wall('old-a'))]);
      await oldA;

      expect(anyCollectionWalls.single['id'], 'new-a');
      final snapshot = await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'walls.a');
      expect(OfflineSnapshotCodec.decodeCollectionWalls(snapshot)!.lastDocId, 'new-a-doc');
    });

    test('a refresh supersedes an older page waiting for the block filter without partial state changes', () async {
      firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'old-$i', data: _wall('old-$i')));
      await getCollectionWithName('a');
      final blocks = _FirstFilterGated();
      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'page-doc', data: _wall('page'))];
      final page = seeMoreCollectionWithName();
      await blocks.started.future;
      expect(anyCollectionWalls, hasLength(24));
      expect(collectionHasMore, isTrue);
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'fresh-doc', data: _wall('fresh'))];
      await refreshCollectionWithName();
      blocks.gate.complete(KnownBlockedCreators(<String>{}));
      await page;

      expect(anyCollectionWalls.single['id'], 'fresh');
      expect(collectionHasMore, isFalse);
      final snapshot = await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'walls.a');
      final saved = OfflineSnapshotCodec.decodeCollectionWalls(snapshot)!;
      expect(saved.items.single['id'], 'fresh');
      expect(saved.lastDocId, 'fresh-doc');
      expect(saved.hasMore, isFalse);
    });

    test('load more during refresh cannot use the old cursor or supersede the replacement', () async {
      firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'old-$i', data: _wall('old-$i')));
      await getCollectionWithName('a');
      final remote = _FirstQueryGated()
        ..onQuery = (_) => <FakeDocRow>[(id: 'stale-page-doc', data: _wall('stale-page'))];
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);

      final refresh = refreshCollectionWithName();
      await remote.started.future;
      await seeMoreCollectionWithName();
      remote.gate.complete(<FakeDocRow>[(id: 'fresh-doc', data: _wall('fresh'))]);
      await refresh;

      expect(remote.querySpecs, hasLength(1));
      expect(remote.querySpecs.single.startAfterDocId, isNull);
      expect(anyCollectionWalls.single['id'], 'fresh');
      expect(collectionHasMore, isFalse);
      final snapshot = await getIt<FeedCacheLocalDataSource>().read(source: 'collections', scope: 'walls.a');
      final saved = OfflineSnapshotCodec.decodeCollectionWalls(snapshot)!;
      expect(saved.items.single['id'], 'fresh');
      expect(saved.lastDocId, 'fresh-doc');
    });

    test('a duplicate load more call does not invalidate the pending page', () async {
      firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'old-$i', data: _wall('old-$i')));
      await getCollectionWithName('a');
      final remote = _FirstQueryGated()..onQuery = (_) => <FakeDocRow>[];
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(remote);

      final page = seeMoreCollectionWithName();
      await remote.started.future;
      await seeMoreCollectionWithName();
      remote.gate.complete(<FakeDocRow>[(id: 'next-doc', data: _wall('next'))]);
      await page;

      expect(remote.querySpecs, hasLength(1));
      expect(remote.querySpecs.single.startAfterDocId, 'old-23');
      expect(anyCollectionWalls, hasLength(25));
      expect(anyCollectionWalls.last['id'], 'next');
      expect(collectionHasMore, isFalse);
    });

    test('a failed next page is reported while the loaded page and cursor remain available', () async {
      firestore.onQuery = (_) =>
          List<FakeDocRow>.generate(24, (index) => (id: 'wall-$index', data: _wall('wall-$index')));
      await getCollectionWithName('space');
      firestore.queryError = StateError('offline');

      await expectLater(seeMoreCollectionWithName(), throwsA(isA<StateError>()));

      expect(anyCollectionWalls, hasLength(24));
      expect(collectionHasMore, isTrue);
      expect(firestore.querySpecs.last.startAfterDocId, 'wall-23');
    });

    test('load more cannot use the previous collection cursor while an initial cache read is pending', () async {
      firestore.onQuery = (_) => List<FakeDocRow>.generate(24, (i) => (id: 'old-$i', data: _wall('old-$i')));
      await getCollectionWithName('a');
      final cache = _GatedCache()..gatedScope = 'walls.b';
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      final queryCount = firestore.querySpecs.length;
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'b-doc', data: _wall('b'))];

      final opening = getCollectionWithName('b');
      await cache.readStarted.future;
      await seeMoreCollectionWithName();
      cache.readGate.complete();
      await opening;

      expect(firestore.querySpecs, hasLength(queryCount + 1));
      expect(firestore.querySpecs.last.startAfterDocId, isNull);
      expect(anyCollectionWalls.single['id'], 'b');
    });

    test('persisted collection snapshots are detached from mutable displayed maps', () async {
      firestore.onQuery = (_) => <FakeDocRow>[
        (
          id: 'c',
          data: <String, dynamic>{
            'name': 'old',
            'details': <String, Object?>{'label': 'saved'},
          },
        ),
      ];
      await getCollections();
      (collections.single['details'] as Map<String, Object?>)['label'] = 'changed';
      firestore.onQuery = (_) => <FakeDocRow>[
        (
          id: 'w',
          data: <String, dynamic>{
            ..._wall('wall'),
            'details': <String, Object?>{'label': 'saved'},
          },
        ),
      ];
      await getCollectionWithName('a');
      (anyCollectionWalls.single['details'] as Map<String, Object?>)['label'] = 'changed';

      final cache = getIt<FeedCacheLocalDataSource>();
      final index = OfflineSnapshotCodec.decodeCollectionIndex(await cache.read(source: 'collections', scope: 'index'));
      final walls = OfflineSnapshotCodec.decodeCollectionWalls(
        await cache.read(source: 'collections', scope: 'walls.a'),
      )!;
      expect((index.single['details'] as Map<String, Object?>)['label'], 'saved');
      expect((walls.items.single['details'] as Map<String, Object?>)['label'], 'saved');
    });

    test('keeps the walls on screen when the reload fails', () async {
      await openCollection();
      firestore.queryError = StateError('offline');

      await refreshCollectionWithName();

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['one']);
    });

    test('rethrows a query timeout on a first open with no saved walls', () async {
      firestore.queryError = TimeoutException('network');

      await expectLater(getCollectionWithName('space'), throwsA(isA<TimeoutException>()));
    });

    test('restores a saved collection before a new offline open', () async {
      await openCollection();
      firestore.queryError = StateError('offline');
      anyCollectionWalls = <Map<String, dynamic>>[];

      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['one']);
    });

    test('keeps a successful remote page when cache persistence fails', () async {
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(_ThrowingFeedCache());
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'd1', data: _wall('one'))];

      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['one']);
      expect(collectionHasMore, isFalse);
    });

    test('returns saved walls when the remote query never completes', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/walls.space'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionWalls(
          items: <Map<String, dynamic>>[_wall('saved')],
          lastDocId: 'saved-doc',
          hasMore: true,
          preserveLastItemsCount: 1,
        ),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      await getIt.unregister<FirestoreClient>();
      getIt.registerSingleton<FirestoreClient>(_HangingFirestoreClient());

      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['saved']);
      expect(collectionHasMore, isTrue);
    });

    test('filters saved walls after the current owner block snapshot is ready', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/walls.space'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionWalls(
          items: <Map<String, dynamic>>[_wall('blocked')],
          lastDocId: 'blocked-doc',
          hasMore: false,
          preserveLastItemsCount: 1,
        ),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      final _PendingBlockRepository blocks = _PendingBlockRepository();
      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      firestore.queryError = StateError('offline');

      final Future<void> opening = getCollectionWithName('space');
      await blocks.requested.future;
      blocks.completeInitial(<String>{'blocked'});
      try {
        await opening;
      } on Object {}

      expect(anyCollectionWalls, isEmpty);
    });

    test('an unknown block list drops saved walls with a creator and keeps creator-less walls', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/walls.space'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionWalls(
          items: <Map<String, dynamic>>[
            <String, dynamic>{'id': 'creator-wall', 'creatorUid': 'creator-uid'},
            <String, dynamic>{'id': 'no-creator-wall'},
          ],
          lastDocId: 'no-creator-wall-doc',
          hasMore: false,
        ),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(blocks);
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      firestore.queryError = StateError('offline');

      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['no-creator-wall']);
    });

    test('a missing block repository hides saved creator walls', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/walls.space'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionWalls(
          items: <Map<String, dynamic>>[
            <String, dynamic>{'id': 'creator-wall', 'creatorUid': 'creator-uid'},
            <String, dynamic>{'id': 'no-creator-wall'},
          ],
          lastDocId: 'no-creator-wall-doc',
          hasMore: false,
        ),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      await getIt.unregister<UserBlockRepository>();
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      firestore.queryError = StateError('offline');

      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['no-creator-wall']);
    });

    test('an unknown block snapshot does not overwrite saved walls with filtered results', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      cache.snapshots['collections/walls.space'] = FeedSnapshot(
        payload: OfflineSnapshotCodec.encodeCollectionWalls(
          items: <Map<String, dynamic>>[_wall('saved')],
          lastDocId: 'saved-doc',
          hasMore: false,
          preserveLastItemsCount: 1,
        ),
        cachedAtUtc: DateTime.now().toUtc(),
        ttlHours: 24,
      );
      final FakeUserBlockRepository unknown = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(unknown);
      await getIt.unregister<FeedCacheLocalDataSource>();
      getIt.registerSingleton<FeedCacheLocalDataSource>(cache);
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'fresh-doc', data: _wall('fresh'))];

      await getCollectionWithName('space');

      final saved = OfflineSnapshotCodec.decodeCollectionWalls(cache.snapshots['collections/walls.space'])!;
      expect(saved.items.single['id'], 'saved');
      expect(saved.lastDocId, 'saved-doc');

      await getIt.unregister<UserBlockRepository>();
      getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial(<String>{}));
      firestore.queryError = StateError('offline');
      await getCollectionWithName('space');

      expect(anyCollectionWalls.map((wall) => wall['id']), <String>['saved']);
    });
  });

  test('collection wall codec drops old items before the incoming page at the durable limit', () {
    final List<Map<String, dynamic>> oldPage = List<Map<String, dynamic>>.generate(
      50,
      (index) => <String, dynamic>{'id': 'old-$index', 'metadata': 'x' * 10000},
    );
    final Map<String, Object?> snapshot = OfflineSnapshotCodec.encodeCollectionWalls(
      items: <Map<String, dynamic>>[...oldPage, _wall('new')],
      lastDocId: 'new-doc',
      hasMore: false,
      preserveLastItemsCount: 1,
    );

    expect((snapshot['items']! as List).last['id'], 'new');
    expect(OfflineSnapshotCodec.maxSnapshotBytes, FeedCacheLocalDataSource.maxSnapshotBytes);
  });
}
