import 'dart:async';

import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_search/data/repositories/user_search_repository_impl.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';

UserSearchRepositoryImpl _repo(FakeFirestoreClient firestore, {Set<String> blocked = const <String>{}}) =>
    UserSearchRepositoryImpl(firestore, FakeUserBlockRepository.pending()..completeInitial(blocked));

void main() {
  test('starts registry and cached block reads while prefix queries are pending', () async {
    final firestore = _GatedSearchClient();
    final blocks = _TrackingSearchBlocks()..completeInitial(<String>{});
    final pending = UserSearchRepositoryImpl(firestore, blocks).searchUsers('kev');
    await pumpEventQueue();
    final registryStarted = firestore.querySpecs.any((spec) => spec.collection == 'usernames');
    final blocksStarted = blocks.loadStarted;
    firestore.queryGate.complete();
    expect((await pending).isSuccess, isTrue);
    expect(registryStarted, isTrue);
    expect(blocksStarted, isTrue);
    expect(blocks.fetchListCalls, 0);
  });

  test('batches missing profile lookups into a single whereIn(30) query and preserves registry order', () async {
    final firestore = _GatedSearchClient()..queryGate.complete();
    firestore.onQuery = (spec) {
      if (spec.collection == 'usernames') {
        return <FakeDocRow>[
          for (var i = 0; i < 20; i++) (id: 'kev$i', data: <String, dynamic>{'uid': 'uid-$i'}),
          (id: 'duplicate', data: <String, dynamic>{'uid': 'uid-0'}),
          (id: 'blocked', data: <String, dynamic>{'uid': 'blocked'}),
        ];
      }
      if (spec.sourceTag == 'user_search.profile_for_username') {
        final List<Object?> ids = spec.filters.single.value! as List<Object?>;
        // Return in reversed order to verify registry order preservation.
        return <FakeDocRow>[
          for (final Object? id in ids.reversed) (id: id! as String, data: <String, dynamic>{'name': id}),
        ];
      }
      return const <FakeDocRow>[];
    };
    final blocks = _TrackingSearchBlocks()..completeInitial(<String>{'blocked'});
    final result = await UserSearchRepositoryImpl(firestore, blocks).searchUsers('kev');
    expect(result.isSuccess, isTrue);
    expect(firestore.profileReads, isEmpty, reason: 'must batch via whereIn instead of individual getById');
    final List<FirestoreQuerySpec> batchSpecs = firestore.querySpecs
        .where((spec) => spec.sourceTag == 'user_search.profile_for_username')
        .toList();
    expect(batchSpecs, hasLength(1));
    expect(batchSpecs.single.filters.single.field, firestoreDocumentIdField);
    expect(batchSpecs.single.filters.single.op, FirestoreFilterOp.whereIn);
    expect(batchSpecs.single.filters.single.value, List.generate(20, (i) => 'uid-$i'));
    expect(result.data!.map((user) => user.id), List.generate(20, (i) => 'uid-$i'));
  });

  test('a blank query does not hit Firestore', () async {
    final firestore = FakeFirestoreClient();

    final result = await _repo(firestore).searchUsers('   ');

    expect(result.data, isEmpty);
    expect(firestore.querySpecs, isEmpty);
  });

  test('searches public names and usernames, then resolves registered usernames through profiles', () async {
    final firestore = FakeFirestoreClient(
      onQuery: (spec) {
        if (spec.collection == 'usernames') {
          return <FakeDocRow>[
            (id: 'kev2', data: <String, dynamic>{'uid': 'kev2'}),
          ];
        }
        if (spec.sourceTag == 'user_search.profile_for_username') {
          return <FakeDocRow>[
            (id: 'kev2', data: <String, dynamic>{'name': 'Kev', 'username': 'kev2', 'followerCount': 0}),
          ];
        }
        return <FakeDocRow>[
          (id: 'doc_kevin', data: <String, dynamic>{'name': 'Kevin', 'username': 'kevin', 'followerCount': 2}),
        ];
      },
    );

    final result = await _repo(firestore).searchUsers(' kev ');

    expect(firestore.querySpecs.map((spec) => spec.collection), <String>[
      'profiles',
      'profiles',
      'usernames',
      'profiles',
    ]);
    expect(firestore.querySpecs.first.filters.map((f) => f.field), <String>['name', 'name']);
    final FirestoreQuerySpec usernameSpec = firestore.querySpecs.singleWhere((s) => s.collection == 'usernames');
    expect(usernameSpec.filters.map((f) => f.field), <String>['__name__', '__name__']);
    expect(usernameSpec.filters.map((f) => f.op), <FirestoreFilterOp>[
      FirestoreFilterOp.isGreaterThanOrEqualTo,
      FirestoreFilterOp.isLessThan,
    ]);
    expect(usernameSpec.filters.map((f) => f.value), <String>['kev', 'kev\uf8ff']);
    final users = result.data!;
    expect(users.map((user) => user.id), <String>['doc_kevin', 'kev2']);
    expect(users.first.followerCount, 2);
    expect(users.first.id, 'doc_kevin');
  });

  test('a failed query becomes a failure result', () async {
    final firestore = FakeFirestoreClient()..queryError = StateError('offline');

    final result = await _repo(firestore).searchUsers('kev');

    expect(result.isFailure, isTrue);
  });

  test('a mixed-case query uses the exact projection fields without hidden lowercase keys', () async {
    final firestore = FakeFirestoreClient();

    await _repo(firestore).searchUsers('KeViN');

    final namePrefix = firestore.querySpecs.firstWhere(
      (spec) => spec.sourceTag == 'user_search.search_profiles_by_name',
    );
    final legacyUsernamePrefix = firestore.querySpecs.firstWhere(
      (spec) => spec.sourceTag == 'user_search.search_legacy_usernames',
    );
    final usernamePrefix = firestore.querySpecs.singleWhere((spec) => spec.collection == 'usernames');
    expect(namePrefix.filters.first.value, 'KeViN');
    expect(legacyUsernamePrefix.filters.first.value, 'KeViN');
    expect(usernamePrefix.filters.first.value, 'kevin');
  });

  test('finds an older public profile username without a registry document', () async {
    final firestore = FakeFirestoreClient(
      onQuery: (spec) => spec.sourceTag == 'user_search.search_legacy_usernames'
          ? <FakeDocRow>[
              (id: 'legacy-uid', data: <String, dynamic>{'name': 'Legacy', 'username': 'kev_old', 'followerCount': 0}),
            ]
          : const <FakeDocRow>[],
    );

    final result = await _repo(firestore).searchUsers('kev');

    expect(result.data!.map((user) => (user.id, user.username)), <(String, String)>[('legacy-uid', 'kev_old')]);
    expect(firestore.querySpecs.every((spec) => spec.collection != 'usersv2'), isTrue);
  });

  test('a name prefix is read from the public projection', () async {
    final firestore = FakeFirestoreClient(
      onQuery: (spec) => spec.collection == 'profiles'
          ? <FakeDocRow>[
              (id: 'd1', data: <String, dynamic>{'name': 'John'}),
            ]
          : const <FakeDocRow>[],
    );

    final result = await _repo(firestore).searchUsers('john');

    expect(result.data!.map((UserSearchUser u) => u.name), <String>['John']);
  });

  test('creators the user blocked never show up in the results', () async {
    final firestore = FakeFirestoreClient(
      onQuery: (spec) => spec.collection == 'profiles'
          ? <FakeDocRow>[
              (id: 'd1', data: <String, dynamic>{'name': 'Kev', 'username': 'kev', 'email': 'Blocked@X.com'}),
              (id: 'd2', data: <String, dynamic>{'name': 'Kevin', 'username': 'kevin', 'email': 'ok@x.com'}),
            ]
          : const <FakeDocRow>[],
    );

    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{'d1'});
    final result = await UserSearchRepositoryImpl(firestore, blocks).searchUsers('kev');

    expect(result.data!.map((UserSearchUser u) => u.id), <String>['d2']);
  });
}

class _GatedSearchClient extends FakeFirestoreClient {
  final queryGate = Completer<void>();
  final profileGate = Completer<void>();
  final profileReads = <String>[];
  bool holdProfiles = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    querySpecs.add(spec);
    if (spec.collection == 'profiles') await queryGate.future;
    return (onQuery?.call(spec) ?? const <FakeDocRow>[]).map((row) => map(row.data, row.id)).toList();
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    profileReads.add(id);
    if (holdProfiles) await profileGate.future;
    return map(<String, dynamic>{'name': id}, id);
  }
}

class _TrackingSearchBlocks extends FakeUserBlockRepository {
  _TrackingSearchBlocks() : super.pending();
  bool loadStarted = false;
  int fetchListCalls = 0;

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    loadStarted = true;
    return super.loadBlockedCreators();
  }

  @override
  Future<Result<List<BlockedUserListRow>>> fetchBlockedUsersList() {
    fetchListCalls++;
    return super.fetchBlockedUsersList();
  }
}
