import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/public_profile/data/repositories/public_profile_repository_impl.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/wallpaper_recommendation_repository_impl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/profile_user_fixture.dart';

const Duration _profileSnapshotDiskObservationTimeout = Duration(seconds: 10);

class _WatchingClient extends FakeFirestoreClient implements FirestoreQueryCacheInvalidator {
  final List<String?> invalidatedCollections = <String?>[];

  @override
  void clearQueryCache({String? collection}) => invalidatedCollections.add(collection);

  Future<List<FakeDocRow>> Function(FirestoreQuerySpec)? delayedQuery;

  final List<String> getByIdCalls = <String>[];
  final List<bool> getByIdPreferCacheFirst = <bool>[];
  Object? getByIdError;

  /// Fails only the profile read of this uid.
  String? failProfileUid;

  /// Offline, the SDK answers a normal query from its cache. Only a server read fails.
  bool offlineWithCache = false;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    getByIdCalls.add('$collection/$id');
    getByIdPreferCacheFirst.add(preferCacheFirst);
    final Object? error = getByIdError;
    if (error != null) return Future<T?>.error(error);
    if (collection == 'profiles' && id == failProfileUid) return Future<T?>.error(StateError('offline'));
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (offlineWithCache && spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      querySpecs.add(spec);
      throw StateError('offline');
    }
    final delayed = delayedQuery;
    if (delayed == null) return super.query(spec, map);
    querySpecs.add(spec);
    return (await delayed(spec)).map((row) => map(row.data, row.id)).toList();
  }

  final StreamController<List<FakeDocRow>> rows = StreamController<List<FakeDocRow>>.broadcast();
  final StreamController<int> _watchChanges = StreamController<int>.broadcast();
  final List<FirestoreQuerySpec> watchSpecs = <FirestoreQuerySpec>[];
  final StreamController<int> _cancellationChanges = StreamController<int>.broadcast();
  int cancelledWatchers = 0;
  int? failTransactionWriteNumber;
  final List<String> transactionTags = <String>[];

  /// Applies the writes of a transaction all together, or none of them, as Firestore does.
  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) async {
    transactionTags.add(sourceTag);
    final _BufferedTransaction buffer = _BufferedTransaction(failTransactionWriteNumber);
    final T value = await action(buffer);
    for (final write in buffer.writes) {
      await super.updateDoc(write.collection, write.id, write.data, sourceTag: sourceTag);
    }
    return value;
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    watchSpecs.add(spec);
    _watchChanges.add(watchSpecs.length);
    return Stream<List<T>>.multi((controller) {
      final StreamSubscription<List<FakeDocRow>> subscription = rows.stream.listen(
        (list) => controller.add(list.map((row) => map(row.data, row.id)).toList()),
        onError: controller.addError,
      );
      controller.onCancel = () async {
        cancelledWatchers++;
        _cancellationChanges.add(cancelledWatchers);
        await subscription.cancel();
      };
    });
  }

  Future<void> waitForWatchers(int count) async {
    while (watchSpecs.length < count) {
      await _watchChanges.stream.first;
    }
  }

  Future<void> waitForCancelledWatchers(int count) async {
    while (cancelledWatchers < count) {
      await _cancellationChanges.stream.first;
    }
  }
}

class _GatedStore extends InMemoryLocalStore {
  Completer<void>? gate;

  @override
  Future<void> set(String key, Object? value) async {
    await gate?.future;
    await super.set(key, value);
  }
}

class _BufferedTransaction implements FirestoreTransaction {
  _BufferedTransaction(this.failWriteNumber);

  final int? failWriteNumber;
  final List<({String collection, String id, Map<String, dynamic> data})> writes =
      <({String collection, String id, Map<String, dynamic> data})>[];

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => null;

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    if (writes.length + 1 == failWriteNumber) throw StateError('write $failWriteNumber failed');
    writes.add((collection: collection, id: id, data: data));
  }

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) =>
      throw UnimplementedError();

  @override
  void deleteDoc(String collection, String id) => throw UnimplementedError();
}

FakeDocRow _user(String uid, {String name = '', String username = 'person'}) =>
    (id: uid, data: <String, dynamic>{'name': name, 'username': username, 'email': 'private@example.test'});

Future<void> _firstProfile(List<PublicProfileEntity?> emitted) async {
  while (!emitted.any((profile) => profile != null)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

typedef _Edge = ({String id, int createdAt});

/// 75 edges, u00 newest. u11 shares u10's createdAt and u30 shares u29's, so the id tie break decides their order.
List<_Edge> _relationEdges() {
  final List<_Edge> edges = <_Edge>[
    for (int i = 0; i < 75; i++) (id: 'u${i.toString().padLeft(2, '0')}', createdAt: 1000 - i),
  ];
  edges[11] = (id: edges[11].id, createdAt: edges[10].createdAt);
  edges[30] = (id: edges[30].id, createdAt: edges[29].createdAt);
  return edges;
}

/// Same order as the repository query: createdAt desc, then document id desc.
int _compareEdges(_Edge a, _Edge b) {
  final int byCreatedAt = b.createdAt.compareTo(a.createdAt);
  return byCreatedAt != 0 ? byCreatedAt : b.id.compareTo(a.id);
}

List<FakeDocRow> _profileRows(FirestoreQuerySpec spec) => <FakeDocRow>[
  for (final Object? id in spec.filters.single.value! as List<Object?>)
    (id: id! as String, data: <String, dynamic>{'name': 'N', 'username': id}),
];

/// Answers `profiles/P/followers` from [edges] and `profiles` lookups by id.
List<FakeDocRow> Function(FirestoreQuerySpec) _relationQuery(List<_Edge> edges) => (spec) {
  if (spec.collection == 'profiles') return _profileRows(spec);
  if (spec.collection != 'profiles/P/followers') return const <FakeDocRow>[];
  final List<_Edge> sorted = <_Edge>[...edges]..sort(_compareEdges);
  final List<Object?>? after = spec.startAfterFieldValues;
  if (after != null) {
    final _Edge cursor = (id: after[1]! as String, createdAt: after[0]! as int);
    sorted.retainWhere((edge) => _compareEdges(edge, cursor) > 0);
  }
  return <FakeDocRow>[
    for (final _Edge edge in sorted.take(spec.limit ?? sorted.length))
      (id: edge.id, data: <String, dynamic>{'createdAt': edge.createdAt}),
  ];
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storeDirectory;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => storeDirectory.path,
  );
  late _WatchingClient client;
  late FakeUserBlockRepository blocks;
  late PublicProfileRepositoryImpl repo;

  setUp(() async {
    storeDirectory = await Directory.systemTemp.createTemp('prism-public-profile-test-');
    client = _WatchingClient();
    blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    repo = PublicProfileRepositoryImpl(client, blocks);
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  tearDown(() async {
    await repo.flushPendingSnapshotWrites();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await client.rows.close();
    await client._watchChanges.close();
    await client._cancellationChanges.close();
    await storeDirectory.delete(recursive: true);
  });

  group('watchProfile', () {
    test('rejects email-shaped identifiers without querying private user collections', () async {
      final profile = await repo.watchProfile(' person@example.test ').first;
      expect(profile, isNull);
      expect(client.watchSpecs, isEmpty);
      expect(client.querySpecs, isEmpty);
    });

    test('queries a profile by exact UID and exposes only public projection fields', () async {
      const String uid = 'UserABC';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{
          'name': 'Ana',
          'username': 'ana',
          'bio': 'Public bio',
          'email': 'private@example.test',
          'phoneNumber': 'private phone',
          'privateField': 'secret',
          'followers': <String>['secret uid'],
          'followerCount': 7,
          'followingCount': 3,
        },
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile(uid).listen(emitted.add);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[(id: uid, data: client.docs['profiles']![uid]!)]);
      await _firstProfile(emitted);
      await sub.cancel();

      expect(client.watchSpecs.singleWhere((s) => s.collection == 'profiles').filters.single.value, uid);
      final profile = emitted.whereType<PublicProfileEntity>().last;
      expect((profile.id, profile.name, profile.username, profile.bio), (uid, 'Ana', 'ana', 'Public bio'));
      expect(profile.email, isEmpty);
      expect(profile.links.keys, isNot(contains('privateField')));
      expect((profile.followerCount, profile.followingCount), (7, 3));
      final List<String> relationCollections = <String>[
        ...client.watchSpecs.map((s) => s.collection),
        ...client.querySpecs.map((s) => s.collection),
      ].where((c) => c.endsWith('/followers') || c.endsWith('/following')).toList();
      expect(relationCollections, isEmpty);
    });

    test('a signed-in viewer watches one following edge doc, never the relation subcollections', () async {
      const String uid = 'UserABC';
      app_state.prismUser = profileUser(id: 'viewer-uid');
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile(uid).listen(emitted.add);
      await client.waitForWatchers(2).timeout(const Duration(seconds: 2));
      await sub.cancel();

      final edge = client.watchSpecs.singleWhere((s) => s.collection == 'profiles/viewer-uid/following');
      expect(edge.sourceTag, 'profile.following_edge');
      expect(edge.limit, 1);
      expect(client.watchSpecs.map((s) => s.collection), isNot(contains('profiles/$uid/followers')));
      expect(client.watchSpecs.map((s) => s.collection), isNot(contains('profiles/$uid/following')));
    });

    test('fetchRelationIds runs one capped, newest first query per list', () async {
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'f1', data: <String, dynamic>{}),
        (id: 'f2', data: <String, dynamic>{}),
      ];
      final result = await repo.fetchRelationIds(profileUid: 'UserABC', kind: UserRelationKind.followers);

      expect(result.data, <String>['f1', 'f2']);
      final spec = client.querySpecs.single;
      expect(spec.collection, 'profiles/UserABC/followers');
      expect(spec.sourceTag, 'public_profile.relation_ids.followers');
      expect(spec.limit, PublicProfileRepository.relationIdsLimit);
      expect((spec.orderBy.single.field, spec.orderBy.single.descending), ('createdAt', true));
    });

    test('maps cover, badges, frame, name glow and xp from the profiles document', () async {
      const String uid = 'UserABC';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile(uid).listen(emitted.add);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[
        (
          id: uid,
          data: <String, dynamic>{
            'name': 'Ana',
            'username': 'ana',
            'coverPhoto': 'https://example.test/cover.jpg',
            'badges': <String>['early_adopter', 'creator'],
            'xp': 1234,
            'cosmetics': <String, dynamic>{'frame': 'gold', 'nameGlow': 'aqua'},
            'followerCount': 7,
          },
        ),
      ]);
      while (!emitted.any((p) => p?.coverPhoto.isNotEmpty == true)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await sub.cancel();

      final profile = emitted.whereType<PublicProfileEntity>().last;
      expect(profile.coverPhoto, 'https://example.test/cover.jpg');
      expect(profile.badges, <String>['early_adopter', 'creator']);
      expect((profile.frameId, profile.nameGlowId, profile.xp, profile.followerCount), ('gold', 'aqua', 1234, 7));
      expect(profile.premium, isFalse);
    });

    test('maps proBadge true from the profiles document', () async {
      const String uid = 'ProUser';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'proBadge': true},
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile(uid).listen(emitted.add);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[
        (id: uid, data: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'proBadge': true}),
      ]);
      await _firstProfile(emitted);
      await sub.cancel();

      expect(emitted.whereType<PublicProfileEntity>().last.proBadge, isTrue);
    });

    test('maps proBadge to false when the profiles document has none', () async {
      const String uid = 'PlainUser';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ben', 'username': 'ben'},
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile(uid).listen(emitted.add);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[
        (id: uid, data: <String, dynamic>{'name': 'Ben', 'username': 'ben'}),
      ]);
      await _firstProfile(emitted);
      await sub.cancel();

      expect(emitted.whereType<PublicProfileEntity>().last.proBadge, isFalse);
    });

    test('does not restore an old Pro badge from a durable profile snapshot', () async {
      const String uid = 'ExpiredProUser';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      await DurableJsonStore(
        'public_profiles',
      ).write('v2::__guest::$uid', <String, Object?>{'id': uid, 'name': 'Ana', 'username': 'ana', 'proBadge': true});

      final PublicProfileEntity? cached = await repo.watchProfile(uid).first.timeout(const Duration(seconds: 2));

      expect(cached, isNotNull);
      expect(cached!.proBadge, isFalse);
    });

    test('updates a live Pro badge when the projection removes it and keeps it out of the durable snapshot', () async {
      const String uid = 'ChangingProUser';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'proBadge': true},
      };
      final emitted = <PublicProfileEntity?>[];
      final shown = Completer<void>();
      final removed = Completer<void>();
      final sub = repo.watchProfile(uid).listen((profile) {
        emitted.add(profile);
        if (profile?.proBadge == true && !shown.isCompleted) shown.complete();
        if (profile?.proBadge == false && !removed.isCompleted) removed.complete();
      });
      addTearDown(sub.cancel);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[
        (id: uid, data: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'proBadge': true}),
      ]);
      await shown.future.timeout(_profileSnapshotDiskObservationTimeout);
      await pumpEventQueue();
      await repo.flushPendingSnapshotWrites();
      expect(emitted.whereType<PublicProfileEntity>().last.proBadge, isTrue);
      expect((await DurableJsonStore('public_profiles').read('v2::__guest::$uid'))?.containsKey('proBadge'), isFalse);

      client.rows.add(<FakeDocRow>[
        (id: uid, data: <String, dynamic>{'name': 'Ana', 'username': 'ana'}),
      ]);
      await removed.future.timeout(_profileSnapshotDiskObservationTimeout);

      expect(emitted.whereType<PublicProfileEntity>().map((profile) => profile.proBadge), <bool>[true, false]);
    });

    test('treats UID casing as significant', () async {
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        'UserABC': <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      expect(await repo.watchProfile('userabc').first, isNull);
      expect(client.querySpecs, hasLength(1));
      expect(client.querySpecs.every((spec) => spec.collection == 'profiles'), isTrue);
    });

    test('unknown and incomplete profiles emit null', () async {
      expect(await repo.watchProfile('missing-uid').first, isNull);
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        'incomplete-uid': <String, dynamic>{'name': 'No username'},
      };
      final emitted = <PublicProfileEntity?>[];
      final sub = repo.watchProfile('incomplete-uid').listen(emitted.add);
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(const <FakeDocRow>[
        (id: 'incomplete-uid', data: <String, dynamic>{'name': 'No username'}),
      ]);
      await pumpEventQueue();
      await sub.cancel();
      expect(emitted, <PublicProfileEntity?>[null]);
    });

    test('deleted remote projection emits null after a profile was cached', () async {
      const String uid = 'deleted-uid';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      final emitted = <String?>[];
      final sub = repo.watchProfile(uid).listen((profile) => emitted.add(profile?.name));
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      await pumpEventQueue();
      client.rows.add(<FakeDocRow>[_user(uid, name: 'Ana', username: 'ana')]);
      while (!emitted.contains('Ana')) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      client.rows.add(const <FakeDocRow>[]);
      await pumpEventQueue();
      await sub.cancel();
      expect(emitted, containsAllInOrder(<String?>['Ana', null]));
    });

    test('profile and graph streams cancel when listener cancels', () async {
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        'cancel-uid': <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };
      final sub = repo.watchProfile('cancel-uid').listen((_) {});
      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      await sub.cancel().timeout(const Duration(seconds: 2));
      await client.waitForCancelledWatchers(1).timeout(const Duration(seconds: 2));
    });
  });

  group('fetchRelationPage', () {
    test('returns all 75 edges in 3 pages, no duplicates, then stops', () async {
      blocks.completeInitial(<String>{});
      final List<_Edge> edges = _relationEdges();
      client.onQuery = _relationQuery(edges);
      final List<_Edge> sorted = <_Edge>[...edges]..sort(_compareEdges);

      final List<RelationPage> pages = <RelationPage>[];
      final List<String> ids = <String>[];
      RelationCursor? cursor;
      do {
        final RelationPage page = (await repo.fetchRelationPage(
          profileUid: 'P',
          kind: UserRelationKind.followers,
          cursor: cursor,
        )).data!;
        pages.add(page);
        ids.addAll(page.users.map((user) => user.id));
        cursor = page.next;
      } while (cursor != null);

      expect(pages, hasLength(3));
      expect(pages.last.next, isNull);
      expect(ids, sorted.map((edge) => edge.id).toList());
      expect(ids.toSet(), hasLength(75));

      final List<FirestoreQuerySpec> edgeSpecs = client.querySpecs
          .where((spec) => spec.collection == 'profiles/P/followers')
          .toList();
      expect(edgeSpecs, hasLength(3));
      for (final FirestoreQuerySpec spec in edgeSpecs) {
        expect(spec.orderBy.map((order) => order.field).toList(), <String>['createdAt', firestoreDocumentIdField]);
        expect(spec.orderBy.every((order) => order.descending), isTrue);
        expect(spec.limit, 30);
        expect(spec.sourceTag, 'public_profile.relation_page.followers');
      }
      expect(edgeSpecs[0].startAfterFieldValues, isNull);
      expect(edgeSpecs[1].startAfterFieldValues, <Object?>[sorted[29].createdAt, sorted[29].id]);
    });

    test('continues after a deleted boundary edge without skipping tied timestamps', () async {
      final List<_Edge> edges = _relationEdges();
      client.onQuery = _relationQuery(edges);
      final List<_Edge> sorted = <_Edge>[...edges]..sort(_compareEdges);
      final RelationPage first = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      )).data!;
      expect(first.next!.edgeId, sorted[29].id);
      expect(sorted[29].createdAt, sorted[30].createdAt);
      edges.removeWhere((edge) => edge.id == first.next!.edgeId);

      final RelationPage second = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
        cursor: first.next,
      )).data!;

      expect(second.users.map((user) => user.id).toList(), sorted.skip(30).take(30).map((edge) => edge.id).toList());
      expect(
        second.users.map((user) => user.id).toSet().intersection(first.users.map((user) => user.id).toSet()),
        isEmpty,
      );
    });

    test('exactly 30 edges require one terminal empty page and then stop', () async {
      final List<_Edge> edges = _relationEdges().take(30).toList();
      client.onQuery = _relationQuery(edges);
      final RelationPage first = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      )).data!;
      expect(first.users, hasLength(30));
      expect(first.next, isNotNull);

      final RelationPage last = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
        cursor: first.next,
      )).data!;

      expect(last.users, isEmpty);
      expect(last.next, isNull);
      expect(client.querySpecs.where((spec) => spec.collection == 'profiles/P/followers'), hasLength(2));
    });

    test('a fully blocked page still advances by its last edge', () async {
      final List<_Edge> edges = _relationEdges();
      final List<_Edge> sorted = <_Edge>[...edges]..sort(_compareEdges);
      blocks.completeInitial(sorted.take(30).map((edge) => edge.id).toSet());
      client.onQuery = _relationQuery(edges);
      final RelationPage first = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      )).data!;
      expect(first.users, isEmpty);
      expect(first.next!.edgeId, sorted[29].id);
      expect(client.querySpecs.where((spec) => spec.collection == 'profiles'), isEmpty);

      final RelationPage second = (await repo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
        cursor: first.next,
      )).data!;

      expect(second.users.map((user) => user.id).toList(), sorted.skip(30).take(30).map((edge) => edge.id).toList());
    });

    test('hides users the viewer blocked', () async {
      blocks.completeInitial(<String>{'u01', 'u05'});
      client.onQuery = _relationQuery(_relationEdges());

      final RelationPage page = (await repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers)).data!;

      final List<String> ids = page.users.map((user) => user.id).toList();
      expect(ids, isNot(contains('u01')));
      expect(ids, isNot(contains('u05')));
      expect(ids, hasLength(28));
      expect(page.next, isNotNull);
      final List<Object?> lookedUp = client.querySpecs
          .where((spec) => spec.collection == 'profiles')
          .expand((spec) => spec.filters.single.value! as List<Object?>)
          .toList();
      expect(lookedUp, isNot(contains('u01')));
      expect(lookedUp, isNot(contains('u05')));
    });

    test('fails when the block list is unknown', () async {
      blocks = FakeUserBlockRepository.pending();
      repo = PublicProfileRepositoryImpl(client, blocks);
      blocks.timeOutInitialLoad();
      client.onQuery = _relationQuery(_relationEdges());

      final result = await repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers);

      expect(result.isFailure, isTrue);
      expect(client.querySpecs.where((spec) => spec.collection == 'profiles'), isEmpty);
    });

    test('following uses the following edges', () async {
      blocks.completeInitial(<String>{});

      await repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.following);

      final FirestoreQuerySpec spec = client.querySpecs.single;
      expect(spec.collection, 'profiles/P/following');
      expect(spec.sourceTag, 'public_profile.relation_page.following');
    });
  });

  group('searchUsersByUsername', () {
    test('fails without reading profiles when the block list is unknown', () async {
      blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      repo = PublicProfileRepositoryImpl(client, blocks);
      client.onQuery = (spec) => _profileRows(spec);

      final result = await repo.searchUsersByUsername(query: 'b', scopeUserIds: <String>['b1']);

      expect(result.isFailure, isTrue);
      expect(client.querySpecs, isEmpty);
    });

    test('hides blocked users', () async {
      blocks.completeInitial(<String>{'b1'});
      client.onQuery = (spec) => spec.collection == 'profiles' ? _profileRows(spec) : const <FakeDocRow>[];

      final result = await repo.searchUsersByUsername(query: 'b', scopeUserIds: <String>['b1', 'b2']);

      expect(result.data!.map((user) => user.id).toList(), <String>['b2']);
    });
  });

  test('clearing owner removes versioned profile and wall caches and blocks late writes', () async {
    app_state.prismUser = profileUser(id: 'profile-owner');
    final snapshots = DurableJsonStore('public_profiles');
    await snapshots.write('v2::profile-owner::target-uid', <String, Object?>{'id': 'target-uid'});
    await snapshots.write('v2::profile-owner::walls:target-uid', <String, Object?>{'itemsJson': '[]'});
    await snapshots.write('v3::profile-owner::summaries:0:identity', <String, Object?>{'itemsJson': '[]'});
    await snapshots.write('v2::another-owner::target-uid', <String, Object?>{'id': 'target-uid'});
    await repo.clearForUser('profile-owner');
    expect(await snapshots.read('v2::profile-owner::target-uid'), isNull);
    expect(await snapshots.read('v2::profile-owner::walls:target-uid'), isNull);
    expect(await snapshots.read('v3::profile-owner::summaries:0:identity'), isNull);
    expect(await snapshots.read('v2::another-owner::target-uid'), isNotNull);
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  test('cancelling first after a cached profile cancels the remote watchers', () async {
    const String uid = 'cached-first-cancel-uid';
    client.docs['profiles'] = <String, Map<String, dynamic>>{
      uid: <String, dynamic>{'name': 'Cached profile', 'username': 'cached'},
    };
    final Completer<void> receivedProfile = Completer<void>();
    final initial = repo.watchProfile(uid).listen((profile) {
      if (profile?.name == 'Cached profile' && !receivedProfile.isCompleted) receivedProfile.complete();
    });
    await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
    client.rows.add(<FakeDocRow>[_user(uid, name: 'Cached profile', username: 'cached')]);
    await receivedProfile.future.timeout(_profileSnapshotDiskObservationTimeout);
    await pumpEventQueue();
    await repo.flushPendingSnapshotWrites();
    await initial.cancel();
    await client.waitForCancelledWatchers(1).timeout(const Duration(seconds: 2));

    final first = repo.watchProfile(uid).first.timeout(const Duration(seconds: 2));
    await client.waitForWatchers(2).timeout(const Duration(seconds: 2));

    expect((await first)?.name, 'Cached profile');
    await client.waitForCancelledWatchers(2).timeout(const Duration(seconds: 2));
    client.rows.add(<FakeDocRow>[_user(uid, name: 'Changed after cancellation', username: 'cached')]);
    await pumpEventQueue();

    final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
    expect((await snapshots.read('v2::__guest::$uid'))?['name'], 'Cached profile');
  });

  test('cancelling before the first remote profile cancels the watchers and ignores later rows', () async {
    const String uid = 'cancel-before-profile-uid';
    client.docs['profiles'] = <String, Map<String, dynamic>>{
      uid: <String, dynamic>{'name': 'Ana', 'username': 'ana'},
    };
    final subscription = repo.watchProfile(uid).listen((_) {});
    await client.waitForWatchers(1).timeout(const Duration(seconds: 2));

    await subscription.cancel().timeout(const Duration(seconds: 2));
    await client.waitForCancelledWatchers(1).timeout(const Duration(seconds: 2));
    client.rows.add(<FakeDocRow>[_user(uid, name: 'After cancellation')]);
    await pumpEventQueue();

    final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
    expect(await snapshots.read('v2::__guest::$uid'), isNull);
  });

  group('follow', () {
    test('sends only the target UID to the server-owned follow action', () async {
      final calls = <(String, bool)>[];
      final followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (uid, following) async {
          calls.add((uid, following));
        },
      );
      final result = await followRepo.follow(
        currentUserId: 'me',
        currentUserEmail: 'me@x.com',
        targetUserId: 'them',
        targetUserEmail: 'them@x.com',
      );

      expect(result.isSuccess, isTrue);
      expect(calls, <(String, bool)>[('them', true)]);
      expect(client.writes, isEmpty);
    });

    test('reports server action failures without client-side graph writes', () async {
      final followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (_, _) async => throw StateError('offline'),
      );
      final result = await followRepo.follow(
        currentUserId: 'me',
        currentUserEmail: 'me@x.com',
        targetUserId: 'them',
        targetUserEmail: 'them@x.com',
      );

      expect(result.failure, isA<ServerFailure>());
      expect(client.writes, isEmpty);
    });

    test('unfollow sends only a UID and does not write graph documents from the client', () async {
      final calls = <(String, bool)>[];
      final followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (uid, following) async {
          calls.add((uid, following));
        },
      );
      final result = await followRepo.unfollow(
        currentUserId: 'me',
        currentUserEmail: 'me@x.com',
        targetUserId: 'them',
        targetUserEmail: 'them@x.com',
      );

      expect(result.isSuccess, isTrue);
      expect(calls, <(String, bool)>[('them', false)]);
      expect(client.writes, isEmpty);
    });

    group('with open starter follows', () {
      late _GatedStore store;
      late SettingsLocalDataSource settings;

      setUp(() async {
        store = _GatedStore();
        settings = SettingsLocalDataSource(store);
        getIt.registerSingleton<SettingsLocalDataSource>(settings);
        app_state.prismUser = profileUser(id: 'me');
        await settings.set(StarterFollows.keyFor('me'), 'me|a|');
      });

      tearDown(() async {
        await StarterFollows.clearForUser(settings, 'me');
        await getIt.unregister<SettingsLocalDataSource>();
      });

      Future<Result<void>> send({required bool follow}) {
        final followRepo = PublicProfileRepositoryImpl(client, blocks, setFollow: (_, _) async {});
        return (follow ? followRepo.follow : followRepo.unfollow)(
          currentUserId: 'me',
          currentUserEmail: 'me@x.com',
          targetUserId: ' them ',
          targetUserEmail: 'them@x.com',
        );
      }

      String record() => settings.get<String>(StarterFollows.keyFor('me'), defaultValue: '');

      test('an unfollow is noted and a follow is not', () async {
        expect((await send(follow: true)).isSuccess, isTrue);
        await pumpEventQueue();
        expect(record(), 'me|a|');

        expect((await send(follow: false)).isSuccess, isTrue);
        await pumpEventQueue();
        expect(record(), 'me|a||them');
      });

      test('a slow or failed write of the note does not hold up or fail the unfollow', () async {
        final Completer<void> write = store.gate = Completer<void>();
        final Result<void> result = await send(follow: false).timeout(const Duration(seconds: 5));
        expect(result.isSuccess, isTrue);
        expect(record(), 'me|a|');

        write.completeError(StateError('The device did not save the local data.'));
        await pumpEventQueue();
        expect(record(), 'me|a|');
      });
    });
  });

  group('fetchUserSummariesPage', () {
    test('search overlaps following batches with a bounded number of reads', () async {
      app_state.prismUser = profileUser(id: 'viewer');
      final gate = Completer<void>();
      client.delayedQuery = (spec) async {
        if (spec.sourceTag == 'public_profile.following_ids') await gate.future;
        return const <FakeDocRow>[];
      };
      final pending = repo.searchUsersByUsername(
        query: 'an',
        scopeUserIds: List<String>.generate(150, (i) => 'uid-$i'),
      );
      await pumpEventQueue();
      final inFlight = client.querySpecs.where((spec) => spec.sourceTag == 'public_profile.following_ids').length;
      gate.complete();
      final result = await pending;
      expect(result.isSuccess, isTrue);
      expect(inFlight, 4);
      expect(client.querySpecs.where((spec) => spec.sourceTag == 'public_profile.following_ids'), hasLength(5));
    });

    for (final search in <bool>[false, true]) {
      test('${search ? 'search' : 'summaries'} overlaps profile and following reads', () async {
        app_state.prismUser = profileUser(id: 'viewer');
        final gate = Completer<void>();
        client.delayedQuery = (spec) async {
          await gate.future;
          return spec.collection == 'profiles'
              ? <FakeDocRow>[_user('uid-a', name: 'Ana', username: 'ana')]
              : <FakeDocRow>[(id: 'uid-a', data: <String, dynamic>{})];
        };
        final pending = search
            ? repo.searchUsersByUsername(query: 'an', scopeUserIds: <String>['uid-a'])
            : repo.fetchUserSummariesPage(userIds: <String>['uid-a'], page: 0);
        await Future<void>.delayed(Duration.zero);
        final started = client.querySpecs.map((spec) => spec.sourceTag).toList();
        gate.complete();
        final result = await pending;
        expect(result.isSuccess, isTrue);
        expect(started, contains('public_profile.following_ids'));
        expect(started, contains(search ? 'public_profile.search_by_username' : 'public_profile.fetch_user_summaries'));
      });
    }

    test('queries profile document IDs and restores safe snapshots offline', () async {
      app_state.prismUser = profileUser(id: 'summary-owner');
      const ids = <String>['uid-a', 'uid-b'];
      client.onQuery = (spec) => spec.collection == 'profiles'
          ? <FakeDocRow>[
              (id: 'uid-a', data: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'email': 'private@example.test'}),
              (id: 'uid-b', data: <String, dynamic>{'name': 'Bo', 'username': 'bo'}),
            ]
          : const <FakeDocRow>[];

      final result = await repo.fetchUserSummariesPage(userIds: ids, page: 0);
      expect(result.data!.items.map((user) => user.id), ids);
      expect(result.data!.items.map((user) => user.email), <String>['', '']);
      final profileQuery = client.querySpecs.singleWhere((spec) => spec.collection == 'profiles');
      expect(profileQuery.filters.single.field, firestoreDocumentIdField);
      expect(profileQuery.filters.single.value, ids);

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restarted = PublicProfileRepositoryImpl(offlineClient, blocks);
      final restored = await restarted.fetchUserSummariesPage(userIds: ids, page: 0);
      expect(restored.isSuccess, isTrue);
      expect(restored.data!.items.map((user) => user.id), ids);
      expect(restored.data!.items.map((user) => user.email), <String>['', '']);
    });

    test('deduplicates UIDs, preserves relation order, and flags followed UIDs', () async {
      app_state.prismUser = profileUser(id: 'viewer');
      app_state.prismUser.following = <String>['uid-3'];
      const ids = <String>[' uid-1 ', 'uid-2', 'uid-3', 'uid-1', ' '];
      client.onQuery = (spec) => spec.collection == 'profiles'
          ? <FakeDocRow>[
              for (final id in (spec.filters.single.value! as List<Object?>).reversed)
                (id: id! as String, data: <String, dynamic>{'name': id, 'username': id}),
            ]
          : <FakeDocRow>[(id: 'uid-3', data: <String, dynamic>{})];

      final result = await repo.fetchUserSummariesPage(userIds: ids, page: 0);
      final page = result.data!;
      expect(page.items.map((user) => user.id), <String>['uid-1', 'uid-2', 'uid-3']);
      expect(page.items.map((user) => user.email), <String>['', '', '']);
      expect(page.items.map((user) => user.isFollowedByCurrentUser), <bool>[false, false, true]);
      expect(page.hasMore, isFalse);
      expect(client.querySpecs.singleWhere((spec) => spec.collection == 'profiles').filters.single.value, <String>[
        'uid-1',
        'uid-2',
        'uid-3',
      ]);
    });

    test('pages by unique UID and does not query an email-shaped identifier', () async {
      client.onQuery = (spec) => <FakeDocRow>[
        for (final id in spec.filters.single.value! as List<Object?>)
          if (id != 'private@example.test')
            (id: id! as String, data: <String, dynamic>{'name': 'Name', 'username': 'name'}),
      ];
      final ids = <String>[for (int index = 0; index < 21; index++) 'uid-$index', 'private@example.test'];

      final first = (await repo.fetchUserSummariesPage(userIds: ids, page: 0)).data!;
      final second = (await repo.fetchUserSummariesPage(userIds: ids, page: 1)).data!;
      expect(first.items, hasLength(20));
      expect(first.hasMore, isTrue);
      expect(second.items.map((user) => user.id), <String>['uid-20']);
      expect(second.items.every((user) => user.email.isEmpty), isTrue);
      expect(client.querySpecs.last.filters.single.value, <String>['uid-20']);
    });
  });

  group('fetchWalls', () {
    List<FakeDocRow> wallRows(String prefix, {int count = 12}) => <FakeDocRow>[
      for (int i = 0; i < count; i++) (id: '$prefix-$i', data: <String, dynamic>{'wallpaper_url': '$prefix/$i'}),
    ];

    test('an old page cannot replace a refreshed cursor or durable snapshot', () async {
      client.onQuery = (_) => wallRows('initial');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      final stale = Completer<List<FakeDocRow>>();
      client.delayedQuery = (_) => stale.future;
      final oldPage = repo.fetchWalls(userId: 'creator-uid', refresh: false);
      await pumpEventQueue();
      client.delayedQuery = null;
      client.onQuery = (_) => wallRows('fresh');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      stale.complete(wallRows('stale'));
      await oldPage;
      client.onQuery = (_) => wallRows('next', count: 1);
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      expect(client.querySpecs.last.startAfterDocId, 'fresh-11');
      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items.map((w) => w.id), [...List.generate(12, (i) => 'fresh-$i'), 'next-0']);
    });

    test('overlapping refreshes discard the earlier response and an empty refresh clears the cursor', () async {
      client.onQuery = (_) => wallRows('initial');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      final stale = Completer<List<FakeDocRow>>();
      client.delayedQuery = (_) => stale.future;
      final oldRefresh = repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await pumpEventQueue();
      client.delayedQuery = null;
      client.onQuery = (_) => <FakeDocRow>[];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      stale.complete(wallRows('stale'));
      await oldRefresh;
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      expect(client.querySpecs.last.startAfterDocId, isNull);
    });

    test('returning to the same account cannot commit an earlier session cursor or snapshot', () async {
      app_state.prismUser = profileUser(id: 'owner');
      final stale = Completer<List<FakeDocRow>>();
      client.delayedQuery = (_) => stale.future;
      final oldRefresh = repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: 'other');
      CoinsService.instance.resetSession();
      app_state.prismUser = profileUser(id: 'owner');
      CoinsService.instance.resetSession();
      client.delayedQuery = null;
      client.onQuery = (_) => wallRows('fresh');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      stale.complete(wallRows('stale'));
      expect((await oldRefresh).isFailure, isTrue);
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      expect(client.querySpecs.last.startAfterDocId, 'fresh-11');
    });

    test('category, not description, reaches detail before and after durable cache restore', () async {
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'lake',
          data: <String, dynamic>{
            'category': 'Nature',
            'desc': 'A lake at dawn',
            'wallpaper_url': 'https://example.test/lake.jpg',
          },
        ),
      ];
      final fresh = await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect((fresh.data!.items.single.toFeedItem() as PrismFeedItem).wallpaper.core.category, 'Nature');
      expect(fresh.data!.items.single.desc, 'A lake at dawn');
      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect((restored.data!.items.single.toFeedItem() as PrismFeedItem).wallpaper.core.category, 'Nature');
      expect(restored.data!.items.single.desc, 'A lake at dawn');
      final similarClient = FakeFirestoreClient();
      final similar = WallpaperRecommendationRepositoryImpl(
        firestore: () => similarClient,
        blocks: () => blocks,
        wallhaven: () => throw StateError('Prism category lookup does not use Wallhaven'),
        pexels: () => throw StateError('Prism category lookup does not use Pexels'),
        settings: () => SettingsLocalDataSource(InMemoryLocalStore()),
        localSearch: (_) async => const [],
      );
      for (final result in [fresh, restored]) {
        await similar.load(current: result.data!.items.single.toFeedItem(), sessionKey: 'profile');
        expect(similarClient.querySpecs.last.filters.map((f) => (f.field, f.value)), contains(('category', 'Nature')));
      }
    });

    test('legacy snapshots without category do not classify description as category', () async {
      await DurableJsonStore('public_profiles').write('v2::__guest::walls:creator-uid', <String, Object?>{
        'itemsJson': '[{"id":"old","desc":"A lake at dawn","wallpaper_url":"https://x/old"}]',
        'hasMore': false,
      });
      client.queryError = StateError('offline');
      final restored = await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect((restored.data!.items.single.toFeedItem() as PrismFeedItem).wallpaper.core.category, isNull);
      expect(restored.data!.items.single.desc, 'A lake at dawn');
    });

    test('hides walls of a blocked creator without querying', () async {
      blocks.blockedRows = const <BlockedUserListRow>[BlockedUserListRow(blockedUid: 'blocked-uid')];
      blocks.completeInitial(<String>{'blocked-uid'});

      final result = await repo.fetchWalls(userId: 'blocked-uid', refresh: true);

      expect(result.data!.items, isEmpty);
      expect(result.data!.hasMore, isFalse);
      expect(client.querySpecs, isEmpty);
    });

    test('a full page of twelve means there is more', () async {
      client.onQuery = (spec) => <FakeDocRow>[
        for (int i = 0; i < 12; i++) (id: 'w$i', data: <String, dynamic>{'wallpaper_url': 'u$i'}),
      ];

      final result = await repo.fetchWalls(userId: 'creator-uid', refresh: true);

      expect(result.data!.items, hasLength(12));
      expect(result.data!.hasMore, isTrue);
    });

    test('a wall keeps its Firestore document id next to its own id', () async {
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-a', data: <String, dynamic>{'id': 'WALLA', 'wallpaper_url': 'https://example.test/a.jpg'}),
        (id: 'doc-b', data: <String, dynamic>{'wallpaper_url': 'https://example.test/b.jpg'}),
      ];

      final result = await repo.fetchWalls(userId: 'creator-uid', refresh: true);

      final walls = result.data!.items.map((wall) => (wall.toFeedItem() as PrismFeedItem).wallpaper);
      expect(walls.map((wall) => (wall.id, wall.firestoreDocumentId)), <(String, String?)>[
        ('WALLA', 'doc-a'),
        ('doc-b', 'doc-b'),
      ]);
    });

    test('profile walls restore from a real durable snapshot after restart while offline', () async {
      const String owner = 'walls-restart-owner';
      app_state.prismUser = profileUser(id: owner);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'offline-wall',
          data: <String, dynamic>{'wallpaper_url': 'https://example.test/wall.jpg', 'email': 'creator@prism.test'},
        ),
      ];
      final first = await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(first.data!.items.single.id, 'offline-wall');

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restarted = PublicProfileRepositoryImpl(offlineClient, blocks);
      final restored = await restarted.fetchWalls(userId: 'creator-uid', refresh: true);

      expect(restored.isSuccess, isTrue);
      expect(restored.data!.items.single.id, 'offline-wall');
      expect(restored.data!.items.single.wallpaperUrl, 'https://example.test/wall.jpg');
    });

    test('a wall keeps its Firestore document id after a restart restores it from the cache', () async {
      app_state.prismUser = profileUser(id: 'walls-document-id-owner');
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-a', data: <String, dynamic>{'id': 'WALLA', 'wallpaper_url': 'https://example.test/a.jpg'}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-b', data: <String, dynamic>{'wallpaper_url': 'https://example.test/b.jpg'}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restored = await PublicProfileRepositoryImpl(
        offlineClient,
        blocks,
      ).fetchWalls(userId: 'creator-uid', refresh: true);

      final walls = restored.data!.items.map((wall) => (wall.toFeedItem() as PrismFeedItem).wallpaper);
      expect(walls.map((wall) => (wall.id, wall.firestoreDocumentId)), <(String, String?)>[
        ('WALLA', 'doc-a'),
        ('doc-b', 'doc-b'),
      ]);
    });

    test('cached walls still restore offline when their document id metadata is corrupt', () async {
      app_state.prismUser = profileUser(id: 'walls-corrupt-ids-owner');
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-a', data: <String, dynamic>{'id': 'WALLA', 'wallpaper_url': 'https://example.test/a.jpg'}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      const String key = 'v2::walls-corrupt-ids-owner::walls:creator-uid';
      await snapshots.write(key, <String, Object?>{...?await snapshots.read(key), 'documentIdsJson': '{'});

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restored = await PublicProfileRepositoryImpl(
        offlineClient,
        blocks,
      ).fetchWalls(userId: 'creator-uid', refresh: true);

      expect(restored.isSuccess, isTrue);
      final walls = restored.data!.items.map((wall) => (wall.toFeedItem() as PrismFeedItem).wallpaper);
      expect(walls.map((wall) => (wall.id, wall.firestoreDocumentId)), <(String, String?)>[('WALLA', null)]);
    });

    test('a fetched next page is kept when the cached document id metadata is corrupt', () async {
      app_state.prismUser = profileUser(id: 'walls-corrupt-append-owner');
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-a', data: <String, dynamic>{'id': 'WALLA', 'wallpaper_url': 'https://example.test/a.jpg'}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      const String key = 'v2::walls-corrupt-append-owner::walls:creator-uid';
      await snapshots.write(key, <String, Object?>{...?await snapshots.read(key), 'documentIdsJson': '[7]'});
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'doc-b', data: <String, dynamic>{'wallpaper_url': 'https://example.test/b.jpg'}),
      ];

      final page = await repo.fetchWalls(userId: 'creator-uid', refresh: false);

      expect(page.isSuccess, isTrue);
      expect(page.data!.items.map((wall) => wall.id), <String>['doc-b']);
      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restored = await PublicProfileRepositoryImpl(
        offlineClient,
        blocks,
      ).fetchWalls(userId: 'creator-uid', refresh: true);
      final walls = restored.data!.items.map((wall) => (wall.toFeedItem() as PrismFeedItem).wallpaper);
      expect(walls.map((wall) => (wall.id, wall.firestoreDocumentId)), <(String, String?)>[
        ('WALLA', null),
        ('doc-b', 'doc-b'),
      ]);
    });

    test('a wall keeps its Depth Effect tier on the feed item, also after a restart while offline', () async {
      const String owner = 'walls-depth-owner';
      app_state.prismUser = profileUser(id: owner);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'checked',
          data: <String, dynamic>{
            'wallpaper_url': 'https://example.test/a.jpg',
            'email': 'creator@prism.test',
            'depth': <String, dynamic>{'tier': 'menu', 'by': 'detector'},
          },
        ),
        (id: 'unchecked', data: <String, dynamic>{'wallpaper_url': 'https://example.test/b.jpg'}),
      ];
      final first = await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(first.data!.items.map((wall) => wall.depthTier), <WallDepthTier?>[WallDepthTier.menu, null]);

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restored = await PublicProfileRepositoryImpl(
        offlineClient,
        blocks,
      ).fetchWalls(userId: 'creator-uid', refresh: true);

      expect(restored.data!.items.map((wall) => wall.depthTier), <WallDepthTier?>[WallDepthTier.menu, null]);
      expect((restored.data!.items.first.toFeedItem() as PrismFeedItem).wallpaper.depthTier, WallDepthTier.menu);
    });

    test('a wall keeps its Spatial Scene tier and map, and a wall without spatial stays null', () async {
      app_state.prismUser = profileUser(id: 'walls-spatial-owner');
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'spatial',
          data: <String, dynamic>{
            'wallpaper_url': 'https://example.test/a.jpg',
            'email': 'creator@prism.test',
            'spatial': <String, dynamic>{'tier': 'great', 'map': 'https://img.prismwalls.com/spatial/v1/w.png', 'v': 1},
          },
        ),
        (id: 'unchecked', data: <String, dynamic>{'wallpaper_url': 'https://example.test/b.jpg'}),
      ];

      final result = await repo.fetchWalls(userId: 'creator-uid', refresh: true);

      expect(result.data!.items.map((wall) => wall.spatial), <WallSpatial?>[
        const WallSpatial(tier: WallSpatialTier.great, mapUrl: 'https://img.prismwalls.com/spatial/v1/w.png'),
        null,
      ]);
    });

    test('uses cached loadBlockedCreators instead of networkOnly fetchBlockedUsersList', () async {
      final _CountingBlockRepo countingBlocks = _CountingBlockRepo()..completeInitial(<String>{'blocked-uid'});
      final PublicProfileRepositoryImpl subject = PublicProfileRepositoryImpl(client, countingBlocks);

      final result = await subject.fetchWalls(userId: 'blocked-uid', refresh: true);

      expect(result.isSuccess, isTrue);
      expect(result.data!.items, isEmpty);
      expect(countingBlocks.loadCalls, 1);
      expect(countingBlocks.fetchListCalls, 0);
      expect(client.querySpecs, isEmpty);
    });

    test('production-like walls with createdAt and Firestore map values persist and restore offline', () async {
      const String owner = 'walls-prod-owner';
      app_state.prismUser = profileUser(id: owner);
      final DateTime created = DateTime.utc(2026, 12, 1, 9);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'doc-prod-1',
          data: <String, dynamic>{
            'id': 'prod-1',
            'wallpaper_url': 'https://example.test/prod.jpg',
            'wallpaper_thumb': 'https://example.test/prod_thumb.webp',
            'createdAt': Timestamp.fromDate(created),
            'review': true,
            'isAiGenerated': true,
            'aiModel': 'Seedream 5 Lite',
            'aiMetadata': <String, Object?>{'prompt': 'minimal peak', 'generatedAt': Timestamp.fromDate(created)},
            'depth': <String, Object?>{'tier': 'menu', 'top': 0.12},
            'spatial': <String, Object?>{'tier': 'great', 'map': 'https://example.test/map.png'},
            'kind': 'live',
            'live': <String, Object?>{'video': 'https://example.test/loop.mp4', 'durationMs': 4800, 'verified': true},
          },
        ),
      ];

      final fresh = await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(fresh.isSuccess, isTrue);
      await repo.flushPendingSnapshotWrites();

      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      final Map<String, Object?>? saved = await snapshots.read('v2::$owner::walls:creator-uid');
      expect(saved, isNotNull);

      final offlineClient = _WatchingClient()..queryError = StateError('offline after restart');
      final restored = await PublicProfileRepositoryImpl(
        offlineClient,
        blocks,
      ).fetchWalls(userId: 'creator-uid', refresh: true);

      expect(restored.isSuccess, isTrue);
      final wall = restored.data!.items.single;
      expect(wall.id, 'prod-1');
      expect(wall.firestoreDocumentId, 'doc-prod-1');
      expect(wall.createdAt?.toUtc(), created);
      expect(wall.live?.videoUrl, 'https://example.test/loop.mp4');
      expect(wall.spatial?.mapUrl, 'https://example.test/map.png');
    });

    test('logs a warning once when saving the profile walls snapshot fails', () async {
      const String owner = 'walls-log-once-owner';
      app_state.prismUser = profileUser(id: owner);
      InMemoryLogSink.instance.clear();
      client.onQuery = (_) => wallRows('w', count: 1);
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      // A directory in place of the record makes every later save fail.
      final File record = storeDirectory.listSync(recursive: true).whereType<File>().single;
      record.deleteSync();
      Directory(record.path).createSync();

      for (int i = 0; i < 2; i++) {
        await repo.fetchWalls(userId: 'creator-uid', refresh: true);
        await repo.flushPendingSnapshotWrites();
      }

      final int warningCount = InMemoryLogSink.instance.records
          .where((record) => record.message.contains('Could not save profile walls snapshot.'))
          .length;
      expect(warningCount, 1);
    });

    test('onCached emits the saved walls first and the fresh response replaces removed or updated walls', () async {
      const String owner = 'walls-swr-memory-owner';
      app_state.prismUser = profileUser(id: owner);
      DateTime now = DateTime.utc(2026, 12, 1, 12);
      final PublicProfileRepositoryImpl timedRepo = PublicProfileRepositoryImpl(client, blocks, clock: () => now);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'doc-1',
          data: <String, dynamic>{
            'id': 'w1',
            'wallpaper_url': 'https://example.test/1.jpg',
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12)),
          },
        ),
        (
          id: 'doc-2',
          data: <String, dynamic>{
            'id': 'w2',
            'wallpaper_url': 'https://example.test/2.jpg',
            'collections': <String>['Minimal'],
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 30)),
          },
        ),
      ];
      await timedRepo.fetchWalls(userId: 'creator-uid', refresh: true);
      await timedRepo.flushPendingSnapshotWrites();

      // Advance past the 2-minute memory TTL so SWR revalidates from network while painting cached walls first.
      now = now.add(const Duration(minutes: 3));
      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      client.delayedQuery = (_) => network.future;
      final Completer<List<String>> cachedIds = Completer<List<String>>();
      final refresh = timedRepo.fetchWalls(
        userId: 'creator-uid',
        refresh: true,
        onCached: (cached) => cachedIds.complete(cached.items.map((w) => w.id).toList()),
      );

      expect(await cachedIds.future.timeout(const Duration(seconds: 2)), <String>['w1', 'w2']);
      network.complete(<FakeDocRow>[
        (
          id: 'doc-2',
          data: <String, dynamic>{
            'id': 'w2',
            'wallpaper_url': 'https://example.test/2.jpg',
            'collections': <String>['Pro'],
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 30)),
          },
        ),
      ]);
      final result = await refresh;
      expect(result.isSuccess, isTrue);
      expect(result.data!.items.map((w) => w.id), <String>['w2']);
      expect(result.data!.items.single.collections, <String>['Pro']);
    });

    test(
      'returns fresh memory walls cache before querying network on profile reopen and bypasses on pull-to-refresh',
      () async {
        DateTime now = DateTime.utc(2026, 12, 1, 12);
        final PublicProfileRepositoryImpl timedRepo = PublicProfileRepositoryImpl(client, blocks, clock: () => now);
        client.onQuery = (_) => wallRows('cached', count: 12);

        final first = await timedRepo.fetchWalls(userId: 'creator-uid', refresh: true, onCached: (_) {});
        expect(first.isSuccess, isTrue);
        expect(client.querySpecs, hasLength(1));

        // Reopening the profile within TTL serves memory cache with 0 Firestore queries.
        final second = await timedRepo.fetchWalls(userId: 'creator-uid', refresh: true, onCached: (_) {});
        expect(second.isSuccess, isTrue);
        expect(second.data!.items.map((w) => w.id), first.data!.items.map((w) => w.id));
        expect(client.querySpecs, hasLength(1));

        // Explicit pull-to-refresh (onCached: null) bypasses memory cache and fetches from network.
        client.onQuery = (_) => wallRows('refreshed', count: 2);
        final refreshed = await timedRepo.fetchWalls(userId: 'creator-uid', refresh: true);
        expect(refreshed.isSuccess, isTrue);
        expect(refreshed.data!.items.map((w) => w.id), <String>['refreshed-0', 'refreshed-1']);
        expect(client.querySpecs, hasLength(2));
      },
    );

    test('falls back to cached walls offline even when blocked creators load times out and query times out', () async {
      app_state.prismUser = profileUser(id: 'walls-offline-unknown-blocks');
      client.onQuery = (_) => wallRows('saved', count: 2);
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      final FakeUserBlockRepository unknownBlocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      final _WatchingClient stalledClient = _WatchingClient()
        ..delayedQuery = (_) => Completer<List<FakeDocRow>>().future;
      final PublicProfileRepositoryImpl offlineRepo = PublicProfileRepositoryImpl(
        stalledClient,
        unknownBlocks,
        wallsQueryTimeout: const Duration(milliseconds: 25),
      );

      final result = await offlineRepo.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(result.isSuccess, isTrue);
      expect(result.data!.items.map((w) => w.id), <String>['saved-0', 'saved-1']);
    });

    test('onCached emits disk-cached walls after restart before a slow refresh fails offline', () async {
      const String owner = 'walls-swr-disk-owner';
      app_state.prismUser = profileUser(id: owner);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'doc-1',
          data: <String, dynamic>{
            'id': 'w1',
            'wallpaper_url': 'https://example.test/1.jpg',
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12)),
          },
        ),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      final _WatchingClient restartedClient = _WatchingClient()..delayedQuery = (_) => network.future;
      final PublicProfileRepositoryImpl restarted = PublicProfileRepositoryImpl(restartedClient, blocks);
      final Completer<List<String>> cachedSeen = Completer<List<String>>();
      final refresh = restarted.fetchWalls(
        userId: 'creator-uid',
        refresh: true,
        onCached: (cached) => cachedSeen.complete(cached.items.map((w) => w.id).toList()),
      );

      expect(await cachedSeen.future.timeout(const Duration(seconds: 2)), <String>['w1']);
      network.completeError(StateError('offline'));
      final result = await refresh;
      expect(result.isSuccess, isTrue);
      expect(result.data!.items.map((w) => w.id), <String>['w1']);
    });

    test('onCached shows one page of a longer saved list, so the fresh page does not shrink the grid', () async {
      client.onQuery = (_) => wallRows('first');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      client.onQuery = (_) => wallRows('second', count: 3);
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      await repo.flushPendingSnapshotWrites();

      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      final restarted = PublicProfileRepositoryImpl(_WatchingClient()..delayedQuery = (_) => network.future, blocks);
      final cachedSeen = Completer<({List<String> ids, bool hasMore})>();
      final refresh = restarted.fetchWalls(
        userId: 'creator-uid',
        refresh: true,
        onCached: (cached) =>
            cachedSeen.complete((ids: cached.items.map((w) => w.id).toList(), hasMore: cached.hasMore)),
      );
      final cached = await cachedSeen.future.timeout(const Duration(seconds: 2));
      network.complete(wallRows('first'));
      await refresh;

      expect(cached.ids, List<String>.generate(12, (i) => 'first-$i'));
      expect(cached.hasMore, isTrue);
    });

    test('a later page is not saved as the start of the list when the first page is not saved', () async {
      client.onQuery = (_) => wallRows('first');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      await snapshots.clear();

      client.onQuery = (_) => wallRows('second');
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      await repo.flushPendingSnapshotWrites();

      expect(await snapshots.readAll(), isEmpty);
    });

    test('a page is not saved when the page before it was not saved', () async {
      client.onQuery = (_) => wallRows('first');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      client.onQuery = (_) => <FakeDocRow>[
        for (final row in wallRows('second')) (id: row.id, data: <String, dynamic>{...row.data, 'desc': 'x' * 100000}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      client.onQuery = (_) => wallRows('third');
      await repo.fetchWalls(userId: 'creator-uid', refresh: false);
      await repo.flushPendingSnapshotWrites();

      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items.map((w) => w.id), List<String>.generate(12, (i) => 'first-$i'));
    });

    test('a first page that load more fetched without a cursor is not put after the saved walls', () async {
      client.onQuery = (_) => wallRows('old');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      // The refresh drops the cursor and then fails, because the block list is unknown.
      final unknownBlocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      final subject = PublicProfileRepositoryImpl(client, unknownBlocks);
      expect((await subject.fetchWalls(userId: 'creator-uid', refresh: true)).isFailure, isTrue);
      unknownBlocks.completeInitial(<String>{});
      client.onQuery = (_) => wallRows('new');
      await subject.fetchWalls(userId: 'creator-uid', refresh: false);
      expect(client.querySpecs.last.startAfterDocId, isNull);
      await subject.flushPendingSnapshotWrites();

      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items.map((w) => w.id), List<String>.generate(12, (i) => 'old-$i'));
    });

    test('a first page without a cursor is not put after legacy saved walls lacking document ids', () async {
      client.onQuery = (_) => wallRows('old');
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      const String key = 'v2::__guest::walls:creator-uid';
      final Map<String, Object?> legacy = Map<String, Object?>.of((await snapshots.read(key))!)
        ..remove('documentIdsJson');
      await snapshots.write(key, legacy);

      final unknownBlocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      final subject = PublicProfileRepositoryImpl(client, unknownBlocks);
      expect((await subject.fetchWalls(userId: 'creator-uid', refresh: true)).isFailure, isTrue);
      unknownBlocks.completeInitial(<String>{});
      client.onQuery = (_) => wallRows('new');
      await subject.fetchWalls(userId: 'creator-uid', refresh: false);
      expect(client.querySpecs.last.startAfterDocId, isNull);
      await subject.flushPendingSnapshotWrites();

      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items.map((w) => w.id), List<String>.generate(12, (i) => 'old-$i'));
    });

    test('the saved list stops growing after 120 walls and still has more', () async {
      for (int page = 0; page < 12; page++) {
        client.onQuery = (_) => wallRows('p$page');
        await repo.fetchWalls(userId: 'creator-uid', refresh: page == 0);
      }
      await repo.flushPendingSnapshotWrites();

      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items, hasLength(120));
      expect(restored.data!.items.last.id, 'p9-11');
      expect(restored.data!.hasMore, isTrue);
    });

    test('a page that crosses 120 walls is cut at 120 and still has more', () async {
      for (int page = 0; page < 11; page++) {
        client.onQuery = (_) => wallRows(
          'p$page',
          count: switch (page) {
            0 => 11,
            10 => 3,
            _ => 12,
          },
        );
        await repo.fetchWalls(userId: 'creator-uid', refresh: page == 0);
      }
      await repo.flushPendingSnapshotWrites();

      final offline = PublicProfileRepositoryImpl(_WatchingClient()..queryError = StateError('offline'), blocks);
      final restored = await offline.fetchWalls(userId: 'creator-uid', refresh: true);
      expect(restored.data!.items, hasLength(120));
      expect(restored.data!.items.last.id, 'p10-0');
      expect(restored.data!.hasMore, isTrue);
    });

    for (final bool restarted in <bool>[true, false]) {
      test('load more continues after the ${restarted ? 'saved' : 'remembered'} walls of a failed refresh', () async {
        client.onQuery = (_) => wallRows('first');
        await repo.fetchWalls(userId: 'creator-uid', refresh: true);
        client.onQuery = (_) => wallRows('second');
        await repo.fetchWalls(userId: 'creator-uid', refresh: false);
        await repo.flushPendingSnapshotWrites();

        final PublicProfileRepositoryImpl subject = restarted ? PublicProfileRepositoryImpl(client, blocks) : repo;
        client.queryError = StateError('offline');
        final shown = await subject.fetchWalls(userId: 'creator-uid', refresh: true);
        // A failed next page must not move the cursor either.
        await subject.fetchWalls(userId: 'creator-uid', refresh: false);
        client.queryError = null;
        client.onQuery = (_) => wallRows('next');
        await subject.fetchWalls(userId: 'creator-uid', refresh: false);

        expect(shown.data!.hasMore, isTrue);
        expect(shown.data!.items.last.id, restarted ? 'second-11' : 'first-11');
        expect(client.querySpecs.last.startAfterDocId, shown.data!.items.last.id);
      });
    }

    test('a list that is too large to save does not clear the other saved profiles', () async {
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      await snapshots.write('other', const <String, Object?>{'kept': true});
      client.onQuery = (_) => <FakeDocRow>[
        (id: 'big', data: <String, dynamic>{'id': 'big', 'desc': 'x' * DurableJsonStore.maxRecordBytes}),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      expect(await snapshots.read('other'), isNotNull);
      expect(await snapshots.read('v2::__guest::walls:creator-uid'), isNull);
    });

    test('a full store starts again, so new creators are saved', () async {
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      await snapshots.writeBatch(<String, Map<String, Object?>>{
        for (int i = 0; i < DurableJsonStore.maxRecords; i++) 'old-$i': const <String, Object?>{},
      });
      client.onQuery = (_) => wallRows('w', count: 1);

      for (int i = 0; i < 2; i++) {
        await repo.fetchWalls(userId: 'creator-uid', refresh: true);
        await repo.flushPendingSnapshotWrites();
      }

      expect(await snapshots.read('v2::__guest::walls:creator-uid'), isNotNull);
    });

    test('a store that is full by size starts again', () async {
      final DurableJsonStore snapshots = DurableJsonStore('public_profiles');
      await snapshots.write('other', const <String, Object?>{});
      final File record = storeDirectory.listSync(recursive: true).whereType<File>().single;
      final RandomAccessFile handle = await File('${record.parent.path}/full.json').open(mode: FileMode.write);
      await handle.truncate(DurableJsonStore.maxStoreBytes);
      await handle.close();
      client.onQuery = (_) => wallRows('w', count: 1);
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      expect(await snapshots.readAll(), isEmpty);
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();
      expect(await snapshots.read('v2::__guest::walls:creator-uid'), isNotNull);
    });

    test('onCached never emits walls of a blocked creator when blocks load asynchronously', () async {
      const String owner = 'walls-swr-blocked-owner';
      app_state.prismUser = profileUser(id: owner);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'doc-1',
          data: <String, dynamic>{
            'id': 'w1',
            'wallpaper_url': 'https://example.test/1.jpg',
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12)),
          },
        ),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      final FakeUserBlockRepository pendingBlocks = FakeUserBlockRepository.pending();
      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      final _WatchingClient restartedClient = _WatchingClient()..delayedQuery = (_) => network.future;
      final PublicProfileRepositoryImpl restarted = PublicProfileRepositoryImpl(restartedClient, pendingBlocks);
      bool sawCached = false;
      final refresh = restarted.fetchWalls(userId: 'creator-uid', refresh: true, onCached: (_) => sawCached = true);
      await pumpEventQueue();
      expect(sawCached, isFalse);

      pendingBlocks.completeInitial(<String>{'creator-uid'});
      await pumpEventQueue();
      network.complete(<FakeDocRow>[
        (id: 'doc-1', data: <String, dynamic>{'id': 'w1', 'wallpaper_url': 'https://example.test/1.jpg'}),
      ]);
      final result = await refresh;
      expect(sawCached, isFalse);
      expect(result.data!.items, isEmpty);
    });

    test('hides and does not save walls when the creator is blocked while the query is in flight', () async {
      const String owner = 'walls-blocked-inflight-owner';
      app_state.prismUser = profileUser(id: owner);
      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      client.delayedQuery = (_) => network.future;

      final pending = repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await pumpEventQueue();
      blocks.completeInitial(<String>{'creator-uid'});
      network.complete(wallRows('blocked', count: 2));

      final result = await pending;
      await repo.flushPendingSnapshotWrites();
      expect(result.isSuccess, isTrue);
      expect(result.data!.items, isEmpty);
      expect(await DurableJsonStore('public_profiles').read('v2::$owner::walls:creator-uid'), isNull);
    });

    test('onCached does not emit when the account changes before the disk read finishes', () async {
      const String owner = 'walls-swr-account-a';
      app_state.prismUser = profileUser(id: owner);
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'doc-1',
          data: <String, dynamic>{
            'id': 'w1',
            'wallpaper_url': 'https://example.test/1.jpg',
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12)),
          },
        ),
      ];
      await repo.fetchWalls(userId: 'creator-uid', refresh: true);
      await repo.flushPendingSnapshotWrites();

      final Completer<List<FakeDocRow>> network = Completer<List<FakeDocRow>>();
      final _WatchingClient restartedClient = _WatchingClient()..delayedQuery = (_) => network.future;
      final PublicProfileRepositoryImpl restarted = PublicProfileRepositoryImpl(restartedClient, blocks);
      bool sawCached = false;
      final refresh = restarted.fetchWalls(userId: 'creator-uid', refresh: true, onCached: (_) => sawCached = true);
      app_state.prismUser = profileUser(id: 'walls-swr-account-b');
      CoinsService.instance.resetSession();
      network.complete(<FakeDocRow>[]);
      final result = await refresh;
      expect(sawCached, isFalse);
      expect(result.isFailure, isTrue);
    });
  });

  group('fetchProfile', () {
    test('resolves a profile in one cached getById without opening any live watchQuery stream', () async {
      const String uid = 'UserOneShot';
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        uid: <String, dynamic>{'name': 'Ana', 'username': 'ana', 'bio': 'Creator'},
      };

      final PublicProfileEntity? first = await repo.fetchProfile(uid);
      final PublicProfileEntity? second = await repo.fetchProfile(uid);

      expect(first, isNotNull);
      expect((first!.id, first.name, first.username), (uid, 'Ana', 'ana'));
      expect(second?.id, uid);
      expect(client.watchSpecs, isEmpty, reason: 'one-shot fetchProfile must not open live streams');
      expect(client.getByIdCalls, <String>['profiles/$uid'], reason: 'must reuse resolved doc and memory cache');
    });

    test('fails closed on email-shaped identifiers without hitting Firestore', () async {
      expect(await repo.fetchProfile('person@example.test'), isNull);
      expect(client.watchSpecs, isEmpty);
      expect(client.getByIdCalls, isEmpty);
    });

    test('reads profiles cache-first, but asks the server who owns a username', () async {
      client.docs['usernames'] = <String, Map<String, dynamic>>{
        'ana': <String, dynamic>{'uid': 'uid-ana'},
      };
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        'uid-ana': <String, dynamic>{'name': 'Ana', 'username': 'ana'},
      };

      final PublicProfileEntity? profile = await repo.fetchProfile('ana');

      expect(profile?.id, 'uid-ana');
      expect(client.getByIdPreferCacheFirst.first, isTrue);
      expect(client.getByIdPreferCacheFirst[1], isFalse);
    });
  });

  group('offline cache-first profiles and relations', () {
    test('watchProfile emits disk snapshot immediately offline without waiting on _resolveProfile', () async {
      const String uid = 'cold-offline-uid';
      await DurableJsonStore(
        'public_profiles',
      ).write('v2::__guest::$uid', <String, Object?>{'id': uid, 'name': 'Offline Ana', 'username': 'offline_ana'});
      client.getByIdError = StateError('offline');

      final PublicProfileEntity? first = await repo.watchProfile(uid).first.timeout(const Duration(seconds: 2));

      expect(first?.id, uid);
      expect(first?.name, 'Offline Ana');
      expect(
        client.getByIdCalls,
        isEmpty,
        reason: 'disk snapshot with matching UID skips redundant pre-stream getById',
      );
    });

    test('watchProfile by username emits disk snapshot immediately even when resolve fails offline', () async {
      await DurableJsonStore('public_profiles').write('v2::__guest::offline_ana', <String, Object?>{
        'id': 'cold-uid-2',
        'name': 'Offline Ana',
        'username': 'offline_ana',
      });
      client.getByIdError = StateError('offline');

      final PublicProfileEntity? first = await repo
          .watchProfile('offline_ana')
          .first
          .timeout(const Duration(seconds: 2));

      expect(first?.id, 'cold-uid-2');
      expect(first?.name, 'Offline Ana');
    });

    test('a username that moved to another account replaces the saved profile', () async {
      await DurableJsonStore(
        'public_profiles',
      ).write('v2::__guest::ana', <String, Object?>{'id': 'old-uid', 'name': 'Old Ana', 'username': 'ana'});
      client.docs['usernames'] = <String, Map<String, dynamic>>{
        'ana': <String, dynamic>{'uid': 'new-uid'},
      };
      client.docs['profiles'] = <String, Map<String, dynamic>>{
        'new-uid': <String, dynamic>{'name': 'New Ana', 'username': 'ana'},
      };

      final List<PublicProfileEntity?> emitted = await repo
          .watchProfile('ana')
          .take(2)
          .toList()
          .timeout(const Duration(seconds: 5));

      expect(emitted.map((profile) => profile?.id), <String>['old-uid', 'new-uid']);
    });

    test('a moved username still opens the new profile when its first read fails', () async {
      await DurableJsonStore(
        'public_profiles',
      ).write('v2::__guest::ana', <String, Object?>{'id': 'old-uid', 'name': 'Old Ana', 'username': 'ana'});
      client
        ..docs['usernames'] = <String, Map<String, dynamic>>{
          'ana': <String, dynamic>{'uid': 'new-uid'},
        }
        ..failProfileUid = 'new-uid';
      final List<Object?> emitted = <Object?>[];
      final StreamSubscription<PublicProfileEntity?> subscription = repo
          .watchProfile('ana')
          .listen((profile) => emitted.add(profile?.id), onError: (Object _) => emitted.add('error'));
      addTearDown(subscription.cancel);

      await client.waitForWatchers(1).timeout(const Duration(seconds: 2));
      client.rows.add(<FakeDocRow>[
        (id: 'new-uid', data: <String, dynamic>{'name': 'New Ana', 'username': 'ana'}),
      ]);
      await pumpEventQueue();

      expect(emitted, <Object?>['old-uid', null, 'new-uid']);
    });

    test('an offline relation answer from the SDK cache is not saved as the list', () async {
      Future<Result<RelationPage>> page({bool refresh = false}) =>
          repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers, refresh: refresh);
      client
        ..offlineWithCache = true
        ..onQuery = _relationQuery(const <_Edge>[]);
      expect((await page()).isSuccess, isFalse);

      client
        ..offlineWithCache = false
        ..onQuery = _relationQuery(_relationEdges().take(5).toList());
      expect((await page()).data!.users, hasLength(5));

      client.offlineWithCache = true;
      expect((await page(refresh: true)).isSuccess, isFalse);
      expect((await page()).data!.users, hasLength(5));
    });

    test('an old relation page is refreshed from the server only, also after the clock went back', () async {
      DateTime now = DateTime.utc(2027, 12);
      PublicProfileRepositoryImpl open() => PublicProfileRepositoryImpl(client, blocks, clock: () => now);
      Future<int> users(PublicProfileRepositoryImpl from) async =>
          (await from.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers)).data!.users.length;
      Future<void> settle(PublicProfileRepositoryImpl of) async {
        await pumpEventQueue();
        await of.flushPendingSnapshotWrites();
      }

      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      final PublicProfileRepositoryImpl first = open();
      expect(await users(first), 5);
      await settle(first);

      now = DateTime.utc(2026, 12);
      client.offlineWithCache = true;
      final PublicProfileRepositoryImpl offline = open();
      expect(await users(offline), 5);
      await settle(offline);

      client
        ..offlineWithCache = false
        ..onQuery = _relationQuery(_relationEdges().take(2).toList());
      final PublicProfileRepositoryImpl online = open();
      expect(await users(online), 5);
      await settle(online);
      expect(await users(online), 2);
    });

    test('an unblocked user comes back to a saved relation page at once', () async {
      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      blocks.completeInitial(<String>{'u01'});
      Future<int> users(PublicProfileRepositoryImpl from) async =>
          (await from.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers)).data!.users.length;
      expect(await users(repo), 4);
      await repo.flushPendingSnapshotWrites();
      final PublicProfileRepositoryImpl restarted = PublicProfileRepositoryImpl(client, blocks);
      expect(await users(restarted), 4);

      blocks.completeInitial(<String>{});
      expect(await users(repo), 5);
      expect(await users(restarted), 5);
    });

    test('a first relation page without its profiles is not saved', () async {
      final List<FakeDocRow> Function(FirestoreQuerySpec) online = _relationQuery(_relationEdges().take(5).toList());
      client.onQuery = (spec) {
        if (spec.collection != 'profiles') return online(spec);
        if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) throw StateError('offline');
        return const <FakeDocRow>[];
      };
      final Result<RelationPage> page = await repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers);
      await repo.flushPendingSnapshotWrites();

      expect(page.isSuccess, isFalse);
      expect(
        (await DurableJsonStore('public_profiles').readAll()).keys.where((k) => k.contains('relation_page')),
        isEmpty,
      );
    });

    test('a saved relation page keeps its age after a restart', () async {
      DateTime now = DateTime.utc(2026, 12, 1, 12);
      PublicProfileRepositoryImpl open() => PublicProfileRepositoryImpl(client, blocks, clock: () => now);
      Future<Result<RelationPage>> page(PublicProfileRepositoryImpl from) =>
          from.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers);
      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      final PublicProfileRepositoryImpl first = open();
      await page(first);
      await first.flushPendingSnapshotWrites();

      now = now.add(const Duration(minutes: 4));
      final PublicProfileRepositoryImpl restarted = open();
      await page(restarted);
      final int before = client.querySpecs.length;
      now = now.add(const Duration(minutes: 2));
      expect((await page(restarted)).data!.users, hasLength(5));
      await pumpEventQueue();

      expect(client.querySpecs.length, greaterThan(before));
    });

    test('an older background read does not replace a refreshed relation page', () async {
      DateTime now = DateTime.utc(2026, 12, 1, 12);
      final PublicProfileRepositoryImpl timedRepo = PublicProfileRepositoryImpl(client, blocks, clock: () => now);
      Future<Result<RelationPage>> page({bool refresh = false}) =>
          timedRepo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers, refresh: refresh);
      final List<FakeDocRow> Function(FirestoreQuerySpec) old = _relationQuery(_relationEdges().take(5).toList());
      client.onQuery = old;
      await page();
      await timedRepo.flushPendingSnapshotWrites();
      now = now.add(const Duration(minutes: 6));

      final Completer<void> gate = Completer<void>();
      final Completer<void> started = Completer<void>();
      client.delayedQuery = (spec) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return old(spec);
      };
      await page();
      await started.future;
      client.delayedQuery = null;
      client.onQuery = _relationQuery(_relationEdges().take(2).toList());
      expect((await page(refresh: true)).data!.users, hasLength(2));
      gate.complete();
      await pumpEventQueue();
      await timedRepo.flushPendingSnapshotWrites();

      expect((await page()).data!.users, hasLength(2));
    });

    test('a follow that ends after an account change drops the pages of the account that followed', () async {
      final Completer<void> callable = Completer<void>();
      final PublicProfileRepositoryImpl followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (_, _) => callable.future,
      );
      client.onQuery = _relationQuery(_relationEdges().take(2).toList());
      for (final String viewer in <String>['switch-b', 'switch-a']) {
        app_state.prismUser = profileUser(id: viewer);
        await followRepo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers);
      }
      final Future<Result<void>> following = followRepo.follow(
        currentUserId: 'switch-a',
        currentUserEmail: '',
        targetUserId: 'u01',
        targetUserEmail: '',
      );
      app_state.prismUser = profileUser(id: 'switch-b');
      callable.complete();
      await following;
      await followRepo.flushPendingSnapshotWrites();

      final Iterable<String> keys = (await DurableJsonStore(
        'public_profiles',
      ).readAll()).keys.where((key) => key.contains('relation_page'));
      expect(keys.single, contains('switch-b'));
    });

    test('a relation refresh reads the server and reports a failure', () async {
      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      Future<Result<RelationPage>> page({bool refresh = false}) =>
          repo.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers, refresh: refresh);
      expect((await page()).data!.users, hasLength(5));

      client.onQuery = _relationQuery(_relationEdges().take(2).toList());
      expect((await page(refresh: true)).data!.users, hasLength(2));
      expect(
        client.querySpecs.lastWhere((spec) => spec.collection == 'profiles/P/followers').cachePolicy,
        FirestoreCachePolicy.serverOnly,
      );

      client.queryError = StateError('offline');
      expect((await page(refresh: true)).isSuccess, isFalse);
      expect((await page()).data!.users, hasLength(2));
    });

    test('a follow forgets every saved relation page, also one that was still loading', () async {
      app_state.prismUser = profileUser(id: 'relation-viewer');
      final PublicProfileRepositoryImpl followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (_, _) async {},
      );
      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      Future<Result<RelationPage>> page(UserRelationKind kind) =>
          followRepo.fetchRelationPage(profileUid: 'P', kind: kind);
      Future<Iterable<String>> savedPages() async {
        await followRepo.flushPendingSnapshotWrites();
        return (await DurableJsonStore('public_profiles').readAll()).keys.where((key) => key.contains('relation_page'));
      }

      await page(UserRelationKind.followers);
      expect(await savedPages(), hasLength(1));
      final Completer<void> gate = Completer<void>();
      client.delayedQuery = (spec) async {
        await gate.future;
        return const <FakeDocRow>[];
      };
      final Future<Result<RelationPage>> loading = page(UserRelationKind.following);
      await pumpEventQueue();

      final Result<void> followed = await followRepo.follow(
        currentUserId: 'relation-viewer',
        currentUserEmail: '',
        targetUserId: 'u01',
        targetUserEmail: '',
      );
      expect(followed.isSuccess, isTrue);
      gate.complete();
      await loading;

      expect(await savedPages(), isEmpty);
      expect(client.invalidatedCollections, <String>['profiles/relation-viewer/following', 'profiles/u01/followers']);
    });

    test('a search of a relation list shows a follow made after the last search', () async {
      app_state.prismUser = profileUser(id: 'relation-viewer');
      final PublicProfileRepositoryImpl followRepo = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (_, _) async {},
      );
      bool followed = false;
      client.onQuery = (spec) {
        if (spec.collection == 'profiles') return _profileRows(spec);
        return <FakeDocRow>[if (followed) (id: 'u01', data: const <String, dynamic>{})];
      };
      Future<bool> searchShowsFollowed() async => (await followRepo.searchUsersByUsername(
        query: 'u01',
        scopeUserIds: const <String>['u01', 'u02'],
      )).data!.single.isFollowedByCurrentUser;
      expect(await searchShowsFollowed(), isFalse);

      followed = true;
      await followRepo.follow(
        currentUserId: 'relation-viewer',
        currentUserEmail: '',
        targetUserId: 'u01',
        targetUserEmail: '',
      );

      expect(await searchShowsFollowed(), isTrue);
      await followRepo.flushPendingSnapshotWrites();
    });

    test('a follow during the disk read of a relation page does not bring the old page back', () async {
      app_state.prismUser = profileUser(id: 'relation-viewer');
      client.onQuery = _relationQuery(_relationEdges().take(5).toList());
      Future<Result<RelationPage>> page(PublicProfileRepositoryImpl from) =>
          from.fetchRelationPage(profileUid: 'P', kind: UserRelationKind.followers);
      await page(repo);
      await repo.flushPendingSnapshotWrites();
      client.onQuery = _relationQuery(_relationEdges().take(2).toList());
      final PublicProfileRepositoryImpl restarted = PublicProfileRepositoryImpl(
        client,
        blocks,
        setFollow: (_, _) async {},
      );

      final Future<Result<RelationPage>> loading = page(restarted);
      await restarted.follow(
        currentUserId: 'relation-viewer',
        currentUserEmail: '',
        targetUserId: 'u01',
        targetUserEmail: '',
      );
      await loading;
      await restarted.flushPendingSnapshotWrites();

      expect((await page(restarted)).data!.users, hasLength(2));
    });

    test('fetchRelationPage caches page 0 in memory & disk with SWR and opens offline after restart', () async {
      DateTime now = DateTime.utc(2026, 12, 1, 12);
      final PublicProfileRepositoryImpl timedRepo = PublicProfileRepositoryImpl(client, blocks, clock: () => now);
      final List<_Edge> edges = _relationEdges().take(5).toList();
      client.onQuery = _relationQuery(edges);

      final Result<RelationPage> first = await timedRepo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      );
      expect(first.isSuccess, isTrue);
      expect(first.data!.users, hasLength(5));
      await timedRepo.flushPendingSnapshotWrites();
      final int queriesAfterFirst = client.querySpecs.length;

      // Second tap within TTL returns cached page with 0 Firestore queries.
      final Result<RelationPage> cachedTap = await timedRepo.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      );
      expect(cachedTap.isSuccess, isTrue);
      expect(cachedTap.data!.users.map((u) => u.id), first.data!.users.map((u) => u.id));
      expect(client.querySpecs, hasLength(queriesAfterFirst));

      // Cold restart while completely offline (even with unknown block list) still opens cached followers!
      final _WatchingClient offlineClient = _WatchingClient()..queryError = StateError('offline');
      final FakeUserBlockRepository unknownBlocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      final PublicProfileRepositoryImpl restartedOffline = PublicProfileRepositoryImpl(
        offlineClient,
        unknownBlocks,
        clock: () => now,
      );
      final Result<RelationPage> offlineResult = await restartedOffline.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      );
      expect(offlineResult.isSuccess, isTrue);
      expect(offlineResult.data!.users.map((u) => u.id), first.data!.users.map((u) => u.id));
      expect(offlineClient.querySpecs, isEmpty);

      // After TTL expires, SWR returns cached snapshot immediately and revalidates in background.
      now = now.add(const Duration(minutes: 6));
      final _WatchingClient revalidateClient = _WatchingClient()..onQuery = _relationQuery(edges.take(2).toList());
      final PublicProfileRepositoryImpl restartedOnline = PublicProfileRepositoryImpl(
        revalidateClient,
        blocks,
        clock: () => now,
      );
      final Result<RelationPage> staleImmediate = await restartedOnline.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      );
      expect(staleImmediate.data!.users, hasLength(5));
      await pumpEventQueue();
      await restartedOnline.flushPendingSnapshotWrites();

      final Result<RelationPage> afterRevalidate = await restartedOnline.fetchRelationPage(
        profileUid: 'P',
        kind: UserRelationKind.followers,
      );
      expect(afterRevalidate.data!.users, hasLength(2));
    });
  });
}

class _CountingBlockRepo extends FakeUserBlockRepository {
  _CountingBlockRepo() : super.pending();

  int loadCalls = 0;
  int fetchListCalls = 0;

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    loadCalls++;
    return super.loadBlockedCreators();
  }

  @override
  Future<Result<List<BlockedUserListRow>>> fetchBlockedUsersList() {
    fetchListCalls++;
    return super.fetchBlockedUsersList();
  }
}
