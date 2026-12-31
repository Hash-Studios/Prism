import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/creator_directory/data/creator_directory_repository_impl.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_entities.dart';
import 'package:Prism/features/creator_directory/views/creator_follow_changes.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/profile_user_fixture.dart';

const String _viewer = 'viewer';

typedef _Row = ({String id, Map<String, dynamic> data});

/// Serves the three collections the repository reads. Filters on `in`, `==`, and `array-contains` only.
class _FakeFirestore extends Fake implements FirestoreClient {
  _FakeFirestore({required this.directory, this.walls = const <_Row>[], this.following = const <String>[]});

  final List<_Row> directory;
  final List<_Row> walls;
  final List<String> following;
  final List<FirestoreQuerySpec> specs = <FirestoreQuerySpec>[];
  Object? queryError;

  /// The connection is gone for the wall reads. The SDK cache has no walls.
  bool wallsOffline = false;

  /// Offline, the SDK answers a normal query from its cache. Only a server read fails.
  bool offlineWithCache = false;
  Completer<void>? gate;

  /// A query that starts while this is set waits for it and then fails.
  Completer<void>? failGate;

  List<_Row> _rows(String collection) {
    if (collection == 'creatorDirectory') return directory;
    if (collection == FirebaseCollections.walls) return walls;
    if (collection == FirebaseCollections.profileFollowing(_viewer)) {
      return <_Row>[
        for (final String uid in following) (id: uid, data: <String, dynamic>{'targetUid': uid}),
      ];
    }
    return const <_Row>[];
  }

  bool _matches(FirestoreFilter f, _Row row) {
    final Object? value = f.field == firestoreDocumentIdField ? row.id : row.data[f.field];
    return switch (f.op) {
      FirestoreFilterOp.whereIn => (f.value! as List<Object?>).contains(value),
      FirestoreFilterOp.isEqualTo => value == f.value,
      FirestoreFilterOp.arrayContains => value is List && value.contains(f.value),
      _ => throw UnsupportedError('Unsupported filter ${f.op}'),
    };
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    specs.add(spec);
    if (queryError != null) throw queryError!;
    if (wallsOffline && spec.collection == FirebaseCollections.walls) {
      if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw StateError('offline');
      return <T>[];
    }
    if (offlineWithCache && spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw StateError('offline');
    if (failGate case final Completer<void> failing) {
      await failing.future;
      throw StateError('offline');
    }
    await gate?.future;
    final List<_Row> rows = <_Row>[
      for (final _Row row in _rows(spec.collection))
        if (spec.filters.every((f) => _matches(f, row))) row,
    ];
    if (spec.orderBy.isNotEmpty) {
      rows.sort((a, b) => ((a.data['rank'] ?? 0) as num).compareTo((b.data['rank'] ?? 0) as num));
    }
    final Iterable<_Row> limited = spec.limit == null ? rows : rows.take(spec.limit!);
    return <T>[for (final _Row row in limited) map(row.data, row.id)];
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
    for (final _Row row in _rows(collection)) {
      if (row.id == id) return map(row.data, row.id);
    }
    return null;
  }
}

class _FakeBlocks extends Fake implements UserBlockRepository {
  Completer<void>? gate;
  Set<String> uids = <String>{'blocked'};

  @override
  BlockedCreators get blockedCreators => KnownBlockedCreators(uids);

  @override
  Future<BlockedCreators> loadBlockedCreators() async {
    await gate?.future;
    return KnownBlockedCreators(uids);
  }
}

Future<Object?> _noCall(String name, Map<String, Object?> data) async => null;

_Row _dir(String uid, int rank, {List<String> walls = const <String>[], List<String> similar = const <String>[]}) => (
  id: uid,
  data: <String, dynamic>{
    'uid': uid,
    'name': 'Name $uid',
    'username': uid,
    'profilePhoto': '',
    'followerCount': 3,
    'walls': <Map<String, dynamic>>[
      for (final String id in walls) <String, dynamic>{'id': id},
    ],
    'categories': <String>['nature'],
    'similar': similar,
    'rank': rank,
  },
);

_Row _wall(String id) => (
  id: 'doc-$id',
  data: <String, dynamic>{
    'id': id,
    'wallpaper_url': 'https://example.com/full/$id.jpg',
    'wallpaper_thumb': 'https://example.com/thumb/$id.jpg',
    'wallpaper_provider': 'prism',
    'resolution': '1440x3200',
    'createdAt': DateTime.utc(2026).toIso8601String(),
    'by': 'Creator $id',
    'email': 'creator@example.com',
    'creatorUid': 'creator',
    'review': true,
    'collections': <String>[],
  },
);

void main() {
  setUp(() => app_state.prismUser = profileUser(id: _viewer));
  tearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

  group('CreatorDirectoryRepositoryImpl', () {
    test('guests read the directory but no follows, similar creators or followedBy', () async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      final firestore = _FakeFirestore(directory: const <_Row>[]);
      int calls = 0;
      final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), (_, _) async {
        calls++;
        return null;
      });
      expect((await repo.fetchPage()).creators, isEmpty);
      expect(firestore.specs.map((spec) => spec.collection), <String>['creatorDirectory']);
      expect(await repo.followedAmong(<String>['creator']), isEmpty);
      expect(await repo.similarTo('creator'), isEmpty);
      expect((await repo.followedBy('creator')).count, 0);
      expect(firestore.specs, hasLength(1));
      expect(calls, 0);
    });

    test('walls restricted after the directory build are excluded', () async {
      final restrictions = <Map<String, dynamic>>[
        <String, dynamic>{'dropReserved': true},
        <String, dynamic>{'dropWeek': '2026-10'},
        <String, dynamic>{'is_streak_exclusive': true},
        <String, dynamic>{
          'collections': <String>['mesh gradients'],
        },
      ];
      for (final restriction in restrictions) {
        final wall = _wall('w');
        final firestore = _FakeFirestore(
          directory: <_Row>[
            _dir('creator', 1, walls: <String>['w']),
          ],
          walls: <_Row>[
            (id: wall.id, data: <String, dynamic>{...wall.data, ...restriction}),
          ],
        );
        final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), _noCall);
        expect((await repo.fetchPage()).creators, isEmpty, reason: restriction.toString());
        expect(
          firestore.specs.singleWhere((spec) => spec.collection == FirebaseCollections.walls).cachePolicy,
          FirestoreCachePolicy.serverOnly,
        );
      }
    });

    test('fetchPage hides a blocked creator and the viewer own uid', () async {
      final firestore = _FakeFirestore(
        directory: <_Row>[
          _dir(_viewer, 1, walls: const <String>['w-viewer']),
          _dir('blocked', 2, walls: const <String>['w-blocked']),
          _dir('ok', 3, walls: const <String>['w-ok']),
        ],
        walls: <_Row>[_wall('w-viewer'), _wall('w-blocked'), _wall('w-ok')],
      );
      final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), _noCall);

      final CreatorPage page = await repo.fetchPage();

      expect(page.creators.map((c) => c.uid).toList(), <String>['ok']);
    });

    test('fetchPage drops a creator whose walls no longer exist', () async {
      final firestore = _FakeFirestore(
        directory: <_Row>[
          _dir('gone', 1, walls: const <String>['w-missing']),
          _dir('ok', 2, walls: const <String>['w-ok']),
        ],
        walls: <_Row>[_wall('w-ok')],
      );
      final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), _noCall);

      final CreatorPage page = await repo.fetchPage();

      expect(page.creators.map((c) => c.uid).toList(), <String>['ok']);
    });

    test('nextRank is null when fewer than limit entries come back', () async {
      final firestore = _FakeFirestore(
        directory: <_Row>[
          _dir('a', 1, walls: const <String>['w-a']),
          _dir('b', 2, walls: const <String>['w-b']),
          _dir('c', 3, walls: const <String>['w-c']),
        ],
        walls: <_Row>[_wall('w-a'), _wall('w-b'), _wall('w-c')],
      );
      final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), _noCall);

      final CreatorPage page = await repo.fetchPage(limit: 5);
      expect(page.nextRank, isNull);

      final CreatorPage full = await repo.fetchPage(limit: 2);
      expect(full.nextRank, 2);
    });

    test('similarTo skips followed and blocked creators, keeps server order, and caps at the limit', () async {
      final firestore = _FakeFirestore(
        directory: <_Row>[
          _dir('src', 1, similar: const <String>['b', 'follow', 'a', 'blocked', 'c', 'src']),
          _dir('a', 2, walls: const <String>['w-a']),
          _dir('b', 3, walls: const <String>['w-b']),
          _dir('c', 4, walls: const <String>['w-c']),
          _dir('follow', 5, walls: const <String>['w-follow']),
          _dir('blocked', 6, walls: const <String>['w-blocked']),
        ],
        walls: <_Row>[_wall('w-a'), _wall('w-b'), _wall('w-c'), _wall('w-follow'), _wall('w-blocked')],
        following: const <String>['follow'],
      );
      final repo = CreatorDirectoryRepositoryImpl.withCaller(firestore, _FakeBlocks(), _noCall);

      final List<DirectoryCreator> similar = await repo.similarTo('src', limit: 2);

      expect(similar.map((c) => c.uid).toList(), <String>['b', 'a']);
    });

    test(
      'followedBy caches within TTL, coalesces concurrent calls, and revalidates after TTL, follow change, or invalidation',
      () async {
        DateTime now = DateTime.utc(2026, 11, 1, 12);
        final List<String> calledNames = <String>[];
        int calls = 0;
        Future<Object?> call(String name, Map<String, Object?> data) async {
          calls++;
          calledNames.add(name);
          return <String, Object?>{
            'count': 2,
            'people': <Object?>[
              <String, Object?>{'name': 'Ann', 'photo': 'u'},
              <String, Object?>{'name': '', 'photo': ''},
            ],
          };
        }

        final repo = CreatorDirectoryRepositoryImpl.withCaller(
          _FakeFirestore(directory: const <_Row>[]),
          _FakeBlocks(),
          call,
          clock: () => now,
        );

        final List<FollowedBy> concurrent = await Future.wait(<Future<FollowedBy>>[
          repo.followedBy('c1'),
          repo.followedBy('c1'),
        ]);
        final FollowedBy first = concurrent.first;
        final FollowedBy cached = await repo.followedBy('c1');

        expect(first.count, 2);
        expect(first.people.length, 1);
        expect(first.people.single.name, 'Ann');
        expect(first.people.single.photoUrl, 'u');
        expect(cached.count, 2);
        expect(calls, 1);

        // A follow change invalidates the cache so the next read revalidates.
        creatorFollowChanges.record('c1', true);
        await repo.followedBy('c1');
        expect(calls, 2);

        // Revalidates after TTL expiry.
        now = now.add(CreatorDirectoryRepositoryImpl.followedByCacheTtl + const Duration(seconds: 1));
        await repo.followedBy('c1');
        expect(calls, 3);

        // Revalidates immediately after explicit invalidation.
        repo.invalidateFollowedBy('c1');
        await repo.followedBy('c1');
        expect(calls, 4);
        expect(calledNames, <String>['getFollowedBy', 'getFollowedBy', 'getFollowedBy', 'getFollowedBy']);
      },
    );

    test('a failed followedBy call is not cached', () async {
      int calls = 0;
      bool fail = true;
      Future<Object?> call(String name, Map<String, Object?> data) async {
        calls++;
        if (fail) throw StateError('offline');
        return <String, Object?>{'count': 1, 'people': <Object?>[]};
      }

      final repo = CreatorDirectoryRepositoryImpl.withCaller(
        _FakeFirestore(directory: const <_Row>[]),
        _FakeBlocks(),
        call,
      );

      await expectLater(repo.followedBy('c1'), throwsStateError);
      fail = false;
      final FollowedBy result = await repo.followedBy('c1');

      expect(calls, 2);
      expect(result.count, 1);
    });

    test(
      'fetchPage persists SWR disk snapshot, opens instantly offline within 30m TTL, and revalidates when stale',
      () async {
        final Directory tmpDir = await Directory.systemTemp.createTemp('prism-creator-dir-test-');
        addTearDown(() => tmpDir.delete(recursive: true));
        DateTime now = DateTime.utc(2026, 12, 1, 12);
        final DurableJsonStore snapshots = DurableJsonStore('creator_dir_test', directory: tmpDir);

        final _FakeFirestore onlineFirestore = _FakeFirestore(
          directory: <_Row>[
            _dir('a', 1, walls: const <String>['w-a']),
            _dir('b', 2, walls: const <String>['w-b']),
          ],
          walls: <_Row>[_wall('w-a'), _wall('w-b')],
          following: const <String>['a'],
        );
        final CreatorDirectoryRepositoryImpl onlineRepo = CreatorDirectoryRepositoryImpl.withCaller(
          onlineFirestore,
          _FakeBlocks(),
          _noCall,
          clock: () => now,
          snapshots: snapshots,
        );

        final CreatorPage first = await onlineRepo.fetchPage(limit: 2);
        expect(first.creators.map((c) => c.uid).toList(), <String>['a', 'b']);
        expect(await onlineRepo.followedAmong(<String>['a', 'b']), <String>{'a'});
        await pumpEventQueue();

        // Cold restart while completely offline: opens instantly from DurableJsonStore with 0 Firestore queries!
        final _FakeFirestore offlineFirestore = _FakeFirestore(directory: const <_Row>[])
          ..queryError = StateError('offline');
        final CreatorDirectoryRepositoryImpl offlineRepo = CreatorDirectoryRepositoryImpl.withCaller(
          offlineFirestore,
          _FakeBlocks(),
          _noCall,
          clock: () => now,
          snapshots: snapshots,
        );
        final CreatorPage restored = await offlineRepo.fetchPage(limit: 2);
        expect(restored.creators.map((c) => c.uid).toList(), <String>['a', 'b']);
        expect(restored.nextRank, 2);
        expect(offlineFirestore.specs, isEmpty);
        expect(await offlineRepo.followedAmong(<String>['a', 'b']), <String>{'a'});

        // After 30m TTL expires, SWR returns cached page immediately and revalidates in background.
        now = now.add(const Duration(minutes: 31));
        final _FakeFirestore refreshedFirestore = _FakeFirestore(
          directory: <_Row>[
            _dir('c', 1, walls: const <String>['w-c']),
          ],
          walls: <_Row>[_wall('w-c')],
        );
        final CreatorDirectoryRepositoryImpl swrRepo = CreatorDirectoryRepositoryImpl.withCaller(
          refreshedFirestore,
          _FakeBlocks(),
          _noCall,
          clock: () => now,
          snapshots: snapshots,
        );
        final CreatorPage staleImmediate = await swrRepo.fetchPage(limit: 2);
        expect(staleImmediate.creators.map((c) => c.uid).toList(), <String>['a', 'b']);

        // The background refresh writes real files, so its length depends on the machine.
        CreatorPage afterRevalidate = await swrRepo.fetchPage(limit: 2);
        final Stopwatch waited = Stopwatch()..start();
        while (afterRevalidate.creators.first.uid != 'c' && waited.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          afterRevalidate = await swrRepo.fetchPage(limit: 2);
        }
        expect(afterRevalidate.creators.map((c) => c.uid).toList(), <String>['c']);
      },
    );

    group('saved pages', () {
      late DurableJsonStore snapshots;
      late DateTime now;

      setUp(() async {
        final Directory tmpDir = await Directory.systemTemp.createTemp('prism-creator-dir-test-');
        snapshots = DurableJsonStore('creator_dir_test', directory: tmpDir);
        addTearDown(() async {
          // clear() runs after the writes that fetchPage does not wait for.
          await snapshots.clear();
          await tmpDir.delete(recursive: true);
        });
        now = DateTime.utc(2026, 12, 1, 12);
      });

      _FakeFirestore serve(List<String> uids) => _FakeFirestore(
        directory: <_Row>[
          for (final (int i, String uid) in uids.indexed) _dir(uid, i + 1, walls: <String>['w-$uid']),
        ],
        walls: <_Row>[for (final String uid in uids) _wall('w-$uid')],
      );

      CreatorDirectoryRepositoryImpl open(_FakeFirestore firestore, [_FakeBlocks? blocks]) =>
          CreatorDirectoryRepositoryImpl.withCaller(
            firestore,
            blocks ?? _FakeBlocks(),
            _noCall,
            clock: () => now,
            snapshots: snapshots,
          );

      Future<List<String>> uidsOf(CreatorDirectoryRepositoryImpl repo) async =>
          (await repo.fetchPage(limit: 2)).creators.map((c) => c.uid).toList();

      Future<void> waitForSaved(String uid) async {
        final Stopwatch waited = Stopwatch()..start();
        while (!(await snapshots.readAll()).toString().contains('uid: $uid,')) {
          if (waited.elapsed > const Duration(seconds: 5)) fail('No saved page has $uid.');
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      test('a read that waits for the blocked list does not put the old page back over a refreshed one', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        final _FakeBlocks blocks = _FakeBlocks();
        final CreatorDirectoryRepositoryImpl repo = open(serve(<String>['c']), blocks);
        expect(await uidsOf(repo), <String>['a', 'b']);

        final Completer<void> gate = blocks.gate = Completer<void>();
        final Future<List<String>> waiting = uidsOf(repo);
        await waitForSaved('c');
        gate.complete();
        await waiting;

        expect(await uidsOf(repo), <String>['c']);
      });

      test('a page saved for one viewer is not shown to another', () async {
        app_state.prismUser = profileUser(id: 'a');
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['b']);

        app_state.prismUser = profileUser(id: _viewer);
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
      });

      test('a refresh that ends after an account change is saved for nobody', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        final _FakeFirestore refreshed = serve(<String>['c']);
        final Completer<void> gate = refreshed.gate = Completer<void>();
        expect(await uidsOf(open(refreshed)), <String>['a', 'b']);

        app_state.prismUser = profileUser(id: 'other');
        gate.complete();
        await pumpEventQueue();

        expect((await snapshots.readAll()).toString(), isNot(contains('uid: c,')));
      });

      test('an unblocked creator comes back at once', () async {
        final _FakeBlocks blocks = _FakeBlocks()..uids = <String>{'a'};
        expect(await uidsOf(open(serve(<String>['a', 'b']), blocks)), <String>['b']);

        expect(await uidsOf(open(serve(<String>['a', 'b']), blocks..uids = <String>{})), <String>['a', 'b']);
      });

      test('an offline refresh does not make an old page look new', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        final _FakeFirestore offline = serve(<String>['a', 'b'])..offlineWithCache = true;
        expect(await uidsOf(open(offline)), <String>['a', 'b']);
        await pumpEventQueue();
        await snapshots.readAll();
        now = now.add(const Duration(minutes: 1));

        expect(await uidsOf(open(serve(<String>['c']))), <String>['a', 'b']);
        await waitForSaved('c');
      });

      test('a page saved with a clock in the future is refreshed', () async {
        now = now.add(const Duration(days: 365));
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        await waitForSaved('b');
        now = now.subtract(const Duration(days: 365));

        expect(await uidsOf(open(serve(<String>['c']))), <String>['a', 'b']);
        await waitForSaved('c');
      });

      test('an empty server answer removes the saved creators', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        expect(await uidsOf(open(serve(<String>[]))), <String>['a', 'b']);
        final Stopwatch waited = Stopwatch()..start();
        while ((await snapshots.readAll()).isNotEmpty && waited.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }

        expect(await uidsOf(open(serve(<String>[]))), isEmpty);
      });

      test('a refresh that loses the connection before the walls keeps the saved page', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        expect(await uidsOf(open(serve(<String>['a', 'b'])..wallsOffline = true)), <String>['a', 'b']);
        await pumpEventQueue();

        expect(await snapshots.readAll(), hasLength(1));
      });

      test('an unblock while the connection drops keeps the whole saved page', () async {
        final _FakeBlocks blocks = _FakeBlocks()..uids = <String>{'z'};
        expect(await uidsOf(open(serve(<String>['a', 'b']), blocks)), <String>['a', 'b']);
        await open(serve(<String>['a', 'b'])..wallsOffline = true, blocks..uids = <String>{}).fetchPage(limit: 2);
        await pumpEventQueue();

        expect((await snapshots.readAll()).toString(), allOf(contains('uid: a,'), contains('uid: b,')));
      });

      test('a follow by the next account does not change the saved follows of the first one', () async {
        addTearDown(() => creatorFollowChanges.resetForViewer(''));
        final _FakeFirestore firestore = _FakeFirestore(directory: const <_Row>[]);
        final Completer<void> gate = firestore.gate = Completer<void>();
        final Future<Set<String>> lookup = open(firestore).followedAmong(<String>['x']);
        await pumpEventQueue();
        app_state.prismUser = profileUser(id: 'other');
        creatorFollowChanges.record('x', true);
        gate.complete();

        expect(await lookup, isEmpty);
      });

      test('a saved wall whose collection is premium now stays out', () async {
        final _FakeFirestore firestore = _FakeFirestore(
          directory: <_Row>[
            _dir('a', 1, walls: const <String>['w-a']),
            _dir('b', 2, walls: const <String>['w-b']),
          ],
          walls: <_Row>[
            _wall('w-a'),
            (
              id: 'doc-w-b',
              data: <String, dynamic>{
                ..._wall('w-b').data,
                'collections': <String>['neon'],
              },
            ),
          ],
        );
        expect(await uidsOf(open(firestore)), <String>['a', 'b']);

        final MapEntry<String, Map<String, Object?>> saved = (await snapshots.readAll()).entries.single;
        final String json = jsonEncode(saved.value).replaceAll('neon', app_state.premiumCollections.first);
        await snapshots.write(saved.key, Map<String, Object?>.from(jsonDecode(json) as Map));
        expect(await uidsOf(open(firestore)), <String>['a']);
      });

      test('a failed follow lookup uses what another lookup found meanwhile', () async {
        final _FakeFirestore firestore = _FakeFirestore(directory: const <_Row>[], following: const <String>['a']);
        final CreatorDirectoryRepositoryImpl repo = open(firestore);
        firestore.failGate = Completer<void>();
        final Future<Set<String>> failing = repo.followedAmong(<String>['a', 'b']);
        await pumpEventQueue();
        final Completer<void> gate = firestore.failGate!;
        firestore.failGate = null;
        expect(await repo.followedAmong(<String>['a']), <String>{'a'});
        gate.complete();

        expect(await failing, <String>{'a'});
      });

      test('a follow from this session wins over an older answer', () async {
        addTearDown(() => creatorFollowChanges.resetForViewer(''));
        creatorFollowChanges.record('a', true);
        creatorFollowChanges.record('b', false);
        final CreatorDirectoryRepositoryImpl repo = open(
          _FakeFirestore(directory: const <_Row>[], following: const <String>['b', 'c']),
        );

        expect(await repo.followedAmong(<String>['a', 'b', 'c']), <String>{'a', 'c'});
      });

      test('a slow disk read does not put the old page over a refreshed one', () async {
        expect(await uidsOf(open(serve(<String>['a', 'b']))), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 31));
        final _FakeBlocks blocks = _FakeBlocks();
        final _FakeFirestore refreshed = serve(<String>['c']);
        final Completer<void> network = refreshed.gate = Completer<void>();
        final CreatorDirectoryRepositoryImpl repo = open(refreshed, blocks);
        expect(await uidsOf(repo), <String>['a', 'b']);
        now = now.add(const Duration(minutes: 6));

        final Completer<void> gate = blocks.gate = Completer<void>();
        final Future<List<String>> waiting = uidsOf(repo);
        await snapshots.readAll();
        await pumpEventQueue();
        network.complete();
        await waitForSaved('c');
        await pumpEventQueue();
        gate.complete();
        await waiting;

        expect(await uidsOf(repo), <String>['c']);
      });

      test('a later part of the follow list keeps the saved follows, and an unfollow counts offline', () async {
        _FakeFirestore follows(List<String> uids) => _FakeFirestore(directory: const <_Row>[], following: uids);
        await open(follows(<String>['a', 'b'])).followedAmong(<String>['a', 'b']);
        await open(follows(<String>[])).followedAmong(<String>['c']);

        final CreatorDirectoryRepositoryImpl offline = open(follows(<String>[])..queryError = StateError('offline'));
        expect(await offline.followedAmong(<String>['a', 'b', 'c']), <String>{'a', 'b'});
        creatorFollowChanges.record('a', false);
        addTearDown(() => creatorFollowChanges.resetForViewer(''));
        expect(await offline.followedAmong(<String>['a', 'b', 'c']), <String>{'b'});
      });

      test(
        'account deletion removes the saved pages and follows, and a read in flight does not bring them back',
        () async {
          final _FakeFirestore firestore = _FakeFirestore(
            directory: <_Row>[
              _dir('a', 1, walls: const <String>['w-a']),
            ],
            walls: <_Row>[_wall('w-a')],
            following: const <String>['a'],
          );
          final CreatorDirectoryRepositoryImpl repo = open(firestore);
          await repo.fetchPage(limit: 2);
          await repo.followedAmong(<String>['a']);
          expect(await snapshots.readAll(), hasLength(2));
          final Completer<void> gate = firestore.gate = Completer<void>();
          final Future<CreatorPage> page = repo.fetchPage(category: 'nature', limit: 2);
          final Future<Set<String>> followed = repo.followedAmong(<String>['a']);
          await pumpEventQueue();

          await repo.clearForUser(_viewer);
          gate.complete();
          await Future.wait<Object>(<Future<Object>>[page, followed]);
          await pumpEventQueue();

          expect(await snapshots.readAll(), isEmpty);
        },
      );
    });
  });
}
