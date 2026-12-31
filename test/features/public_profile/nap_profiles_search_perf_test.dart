import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/analytics_enums.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/popup/edit_profile_panel.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/creator_directory/data/creator_directory_repository_impl.dart';
import 'package:Prism/features/creator_directory/views/creator_follow_changes.dart';
import 'package:Prism/features/creator_stats/data/creator_stats_repository_impl.dart';
import 'package:Prism/features/creator_stats/domain/creator_stats.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/public_profile/biz/show_pro_badge_cubit.dart';
import 'package:Prism/features/public_profile/data/repositories/public_profile_repository_impl.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/public_profile/domain/usecases/public_profile_usecases.dart';
import 'package:Prism/features/public_profile/views/pages/profile_screen.dart';
import 'package:Prism/features/public_profile/views/widgets/user_profile_grid.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_search/biz/bloc/search_discovery_bloc.j.dart';
import 'package:Prism/features/user_search/biz/bloc/user_search_bloc.j.dart';
import 'package:Prism/features/user_search/data/repositories/user_search_repository_impl.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/data/wallpaper_search_service.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/domain/usecases/search_users_usecase.dart';
import 'package:Prism/features/user_search/views/pages/search_screen.dart';
import 'package:Prism/features/user_search/views/pages/user_search_page.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';
import '../creator_directory/creator_directory_test_support.dart';

class _RecordingFirestore extends FakeFirestoreClient {
  _RecordingFirestore({super.docs, super.onQuery});

  int getByIdCalls = 0;
  int watchCalls = 0;
  final List<FirestoreQuerySpec> activeQueries = <FirestoreQuerySpec>[];
  int maxConcurrentQueries = 0;
  Future<List<FakeDocRow>> Function(FirestoreQuerySpec spec)? asyncQuery;
  Future<void> Function(String collection, String id, Map<String, dynamic> data)? onUpdate;
  final StreamController<List<FakeDocRow>> streamController = StreamController<List<FakeDocRow>>.broadcast();

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    getByIdCalls++;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final handler = asyncQuery;
    if (handler == null) return super.query(spec, map);
    querySpecs.add(spec);
    activeQueries.add(spec);
    if (activeQueries.length > maxConcurrentQueries) maxConcurrentQueries = activeQueries.length;
    try {
      final List<FakeDocRow> rows = await handler(spec);
      return rows.map((row) => map(row.data, row.id)).toList(growable: false);
    } finally {
      activeQueries.remove(spec);
    }
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    watchCalls++;
    return streamController.stream.map((rows) => rows.map((row) => map(row.data, row.id)).toList(growable: false));
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    final handler = onUpdate;
    if (handler != null) {
      await handler(collection, id, data);
      return;
    }
    return super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }
}

class _MockWalls extends Mock implements FetchPublicProfileWallsUseCase {}

class _MockFollow extends Mock implements FollowUserUseCase {}

class _MockUnfollow extends Mock implements UnfollowUserUseCase {}

class _MockRelationPage extends Mock implements FetchRelationPageUseCase {}

class _MockRelationIds extends Mock implements FetchRelationIdsUseCase {}

class _MockRelationSearch extends Mock implements SearchUsersByUsernameUseCase {}

class _MockUserSearchUseCase extends Mock implements SearchUsersUseCase {}

class _MockWallpaperSearchService extends Mock implements WallpaperSearchService {}

class _MockSearchDiscoveryBloc extends MockBloc<SearchDiscoveryEvent, SearchDiscoveryState>
    implements SearchDiscoveryBloc {}

class _MockPublicProfileBloc extends MockBloc<PublicProfileEvent, PublicProfileState> implements PublicProfileBloc {}

class _MockUserSearchBloc extends MockBloc<UserSearchEvent, UserSearchState> implements UserSearchBloc {}

class _FakeProfileRepo extends Fake implements PublicProfileRepository {
  final StreamController<PublicProfileEntity?> controller = StreamController<PublicProfileEntity?>.broadcast();

  @override
  Stream<PublicProfileEntity?> watchProfile(String identifier) => controller.stream;
}

Map<String, Object?> _statsPayload({int views = 10}) {
  final start = DateTime.utc(2026, 8, 31);
  final weeks = List<Map<String, Object?>>.generate(
    8,
    (i) => <String, Object?>{
      'week': '2026-W${36 + i}',
      'start': start.add(Duration(days: i * 7)).toIso8601String(),
      'endExclusive': start.add(Duration(days: (i + 1) * 7)).toIso8601String(),
      'metrics': <String, Object?>{for (final m in StatsMetric.values) m.name: i == 0 ? null : i},
    },
  );
  final totals = <String, Object?>{for (final m in StatsMetric.values) m.name: views};
  return <String, Object?>{
    'schemaVersion': 1,
    'timezone': 'UTC',
    'generatedAt': '2026-10-21T12:00:00Z',
    'asOf': '2026-10-21T12:00:00Z',
    'approvedWallCount': 1,
    'totals': totals,
    'coverage': <String, Object?>{
      for (final m in StatsMetric.values)
        m.name: <String, Object?>{'weeklyFrom': null, 'totalBasis': 'currentMembership', 'totalFrom': null},
    },
    'weeks': weeks,
    'walls': <Map<String, Object?>>[
      <String, Object?>{'wallId': 'w1', 'title': 'Sky', 'thumbnailUrl': '', 'totals': totals, 'weeks': weeks},
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpFavouriteCounts();

  setUpAll(() {
    registerFallbackValue(const FetchRelationIdsParams(profileUid: '', kind: UserRelationKind.followers));
    registerFallbackValue(const SearchUsersByUsernameParams(query: '', scopeUserIds: <String>[]));
    registerFallbackValue(const SearchUsersParams(query: ''));
    registerFallbackValue(const SearchFilters());
    registerFallbackValue(const UserSearchEvent.cleared());
  });

  group('PublicProfileRepositoryImpl memory cache & relation search cache', () {
    late Directory storeDir;
    late _RecordingFirestore client;
    late FakeUserBlockRepository blocks;
    late PublicProfileRepositoryImpl repo;

    setUp(() async {
      storeDir = await Directory.systemTemp.createTemp('nap-profile-perf-test-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => storeDir.path,
      );
      client = _RecordingFirestore();
      blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      repo = PublicProfileRepositoryImpl(client, blocks);
      app_state.prismUser = profileUser(id: '', loggedIn: false);
    });

    tearDown(() async {
      await repo.flushPendingSnapshotWrites();
      await client.streamController.close();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      await storeDir.delete(recursive: true);
    });

    test(
      'publishes directProfile from _resolveProfileUid without discarding it, then serves 0ms memory cache',
      () async {
        client.docs[FirebaseCollections.profiles] = <String, Map<String, dynamic>>{
          'creator-1': <String, dynamic>{'name': 'Maya', 'username': 'maya', 'followerCount': 42},
        };

        // First open: directProfile is published immediately even before watchQuery emits any row.
        final PublicProfileEntity? first = await repo
            .watchProfile('creator-1')
            .first
            .timeout(const Duration(seconds: 2));
        expect(first?.id, 'creator-1');
        expect(first?.name, 'Maya');
        expect(first?.followerCount, 42);
        expect(client.getByIdCalls, 1);

        // Second open: served synchronously from memory cache with zero additional getById calls.
        final PublicProfileEntity? second = await repo
            .watchProfile('creator-1')
            .first
            .timeout(const Duration(seconds: 2));
        expect(second?.name, 'Maya');
        expect(client.getByIdCalls, 1);
      },
    );

    test('legacy username fallback queries run in parallel via Future.wait', () async {
      final Completer<void> gate = Completer<void>();
      client.asyncQuery = (spec) async {
        await gate.future;
        return spec.filters.single.value == 'OldHandle'
            ? <FakeDocRow>[
                (id: 'legacy-1', data: <String, dynamic>{'name': 'Old', 'username': 'OldHandle'}),
              ]
            : const <FakeDocRow>[];
      };

      final Future<PublicProfileEntity?> pending = repo.watchProfile('OldHandle').first;
      // The saved profile is read from disk first. The gate holds a sequential second query back, so it never reaches 2.
      final Stopwatch waited = Stopwatch()..start();
      while (client.maxConcurrentQueries < 2 && waited.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(client.maxConcurrentQueries, 2);
      gate.complete();

      final PublicProfileEntity? profile = await pending.timeout(const Duration(seconds: 2));
      expect(profile?.id, 'legacy-1');
      expect(profile?.username, 'OldHandle');
    });

    test('a profile still loads when the saved copy cannot be read', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => throw PlatformException(code: 'unavailable'),
      );
      client.docs[FirebaseCollections.profiles] = <String, Map<String, dynamic>>{
        'creator-1': <String, dynamic>{'name': 'Maya', 'username': 'maya'},
      };

      final PublicProfileEntity? profile = await repo
          .watchProfile('creator-1')
          .first
          .timeout(const Duration(seconds: 2));
      expect(profile?.name, 'Maya');
    });

    test('searchUsersByUsername caches resolved scope so subsequent keystrokes fire 0 Firestore queries', () async {
      final List<String> scope = List<String>.generate(40, (i) => 'uid-$i');
      client.onQuery = (spec) {
        if (spec.collection != FirebaseCollections.profiles) return const <FakeDocRow>[];
        final List<Object?> ids = spec.filters.single.value! as List<Object?>;
        return <FakeDocRow>[
          for (final Object? rawId in ids)
            if (rawId is String)
              (id: rawId, data: <String, dynamic>{'name': 'User $rawId', 'username': 'alice_${rawId.substring(4)}'}),
        ];
      };

      final first = await repo.searchUsersByUsername(query: 'a', scopeUserIds: scope);
      expect(first.isSuccess, isTrue);
      expect(first.data, hasLength(5));
      final int queriesAfterFirst = client.querySpecs.length;
      expect(queriesAfterFirst, greaterThanOrEqualTo(2));

      final second = await repo.searchUsersByUsername(query: 'alice_1', scopeUserIds: scope);
      final third = await repo.searchUsersByUsername(query: 'alice_12', scopeUserIds: scope);
      expect(second.isSuccess, isTrue);
      expect(third.data!.map((u) => u.username), <String>['alice_12']);
      expect(client.querySpecs.length, queriesAfterFirst);
    });
  });

  group('PublicProfileBloc & UserSearchBloc preemption', () {
    test('PublicProfileBloc preempts stale relation search via switchMap transformer', () async {
      final relationIds = _MockRelationIds();
      final relationSearch = _MockRelationSearch();
      when(() => relationIds(any())).thenAnswer((_) async => Result.success<List<String>>(<String>['u1', 'u2']));
      final Completer<Result<List<UserSummaryEntity>>> slow = Completer<Result<List<UserSummaryEntity>>>();
      final Completer<Result<List<UserSummaryEntity>>> fast = Completer<Result<List<UserSummaryEntity>>>();
      when(() => relationSearch(any())).thenAnswer((invocation) {
        final String q = (invocation.positionalArguments.single as SearchUsersByUsernameParams).query;
        return q == 'a' ? slow.future : fast.future;
      });
      final bloc = PublicProfileBloc(
        _MockWalls(),
        _MockFollow(),
        _MockUnfollow(),
        _MockRelationPage(),
        relationIds,
        relationSearch,
      );
      addTearDown(bloc.close);

      bloc.add(
        const PublicProfileEvent.relationSearchRequested(kind: UserRelationKind.followers, profileUid: 'p', query: 'a'),
      );
      await pumpEventQueue();
      bloc.add(
        const PublicProfileEvent.relationSearchRequested(
          kind: UserRelationKind.followers,
          profileUid: 'p',
          query: 'al',
        ),
      );
      await pumpEventQueue();

      fast.complete(
        Result.success<List<UserSummaryEntity>>(<UserSummaryEntity>[
          const UserSummaryEntity(
            id: 'u2',
            name: 'Alice',
            email: '',
            username: 'alice',
            profilePhoto: '',
            isFollowedByCurrentUser: false,
          ),
        ]),
      );
      await pumpEventQueue();
      slow.complete(
        Result.success<List<UserSummaryEntity>>(<UserSummaryEntity>[
          const UserSummaryEntity(
            id: 'u1',
            name: 'Aaron',
            email: '',
            username: 'aaron',
            profilePhoto: '',
            isFollowedByCurrentUser: false,
          ),
        ]),
      );
      await pumpEventQueue();

      expect(bloc.state.followers.searchResults?.map((u) => u.id), <String>['u2']);
      expect(bloc.state.followers.isSearching, isFalse);
    });

    test('UserSearchBloc preempts stale search immediately via switchMap', () async {
      final useCase = _MockUserSearchUseCase();
      final Map<String, Completer<Result<List<UserSearchUser>>>> pending =
          <String, Completer<Result<List<UserSearchUser>>>>{};
      when(() => useCase(any())).thenAnswer((invocation) {
        final String q = (invocation.positionalArguments.single as SearchUsersParams).query;
        return (pending[q] = Completer<Result<List<UserSearchUser>>>()).future;
      });
      final bloc = UserSearchBloc(useCase);
      addTearDown(bloc.close);

      bloc.add(const UserSearchEvent.searchRequested(query: 'k'));
      await pumpEventQueue();
      bloc.add(const UserSearchEvent.searchRequested(query: 'ke'));
      await pumpEventQueue();
      bloc.add(const UserSearchEvent.searchRequested(query: 'kev'));
      await pumpEventQueue();

      pending['kev']!.complete(
        Result.success<List<UserSearchUser>>(const <UserSearchUser>[
          UserSearchUser(id: 'u3', name: 'Kevin', username: 'kevin', profilePhoto: '', followerCount: 5),
        ]),
      );
      await pumpEventQueue();
      pending['k']!.complete(
        Result.success<List<UserSearchUser>>(const <UserSearchUser>[
          UserSearchUser(id: 'u1', name: 'Kate', username: 'kate', profilePhoto: '', followerCount: 1),
        ]),
      );
      pending['ke']!.complete(Result.error<List<UserSearchUser>>(const ServerFailure('stale error')));
      await pumpEventQueue();

      expect(bloc.state.query, 'kev');
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.users.map((u) => u.id), <String>['u3']);
    });
  });

  group('UserSearchRepositoryImpl query cache & prefix narrowing', () {
    test('caches non-saturated queries and narrows extended prefixes locally with 0 Firestore reads', () async {
      final client = _RecordingFirestore(
        onQuery: (spec) {
          if (spec.sourceTag == 'user_search.search_profiles_by_name') {
            return <FakeDocRow>[
              (id: 'u1', data: <String, dynamic>{'name': 'Kevin', 'username': 'kevin', 'followerCount': 4}),
              (id: 'u2', data: <String, dynamic>{'name': 'Kelly', 'username': 'kelly', 'followerCount': 2}),
            ];
          }
          return const <FakeDocRow>[];
        },
      );
      final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final repo = UserSearchRepositoryImpl(client, blocks);

      final first = await repo.searchUsers('Ke');
      expect(first.data!.map((u) => u.id), <String>['u1', 'u2']);
      final int initialQueries = client.querySpecs.length;
      expect(initialQueries, greaterThan(0));

      // Exact repeat -> 0 queries.
      final repeat = await repo.searchUsers('Ke');
      expect(repeat.data!.map((u) => u.id), <String>['u1', 'u2']);
      expect(client.querySpecs.length, initialQueries);

      // Extended prefix ('Kev') -> client-side narrowed from non-saturated 'Ke' -> 0 queries!
      final narrowed = await repo.searchUsers('Kev');
      expect(narrowed.data!.map((u) => u.id), <String>['u1']);
      expect(client.querySpecs.length, initialQueries);
    });
  });

  group('ShowProBadgeCubit serialization & latest-intent-wins', () {
    test(
      'rapid toggles serialize writes, skip superseded intermediate write, and roll back to confirmed state',
      () async {
        final List<Completer<void>> gates = <Completer<void>>[];
        final List<bool> written = <bool>[];
        bool failNext = false;
        final client =
            _RecordingFirestore(
                docs: <String, Map<String, Map<String, dynamic>>>{
                  FirebaseCollections.usersV2: <String, Map<String, dynamic>>{
                    'me': <String, dynamic>{'showProBadge': true},
                  },
                },
              )
              ..onUpdate = (_, _, data) async {
                final bool value = data['showProBadge'] as bool;
                written.add(value);
                final Completer<void> gate = Completer<void>();
                gates.add(gate);
                await gate.future;
                if (failNext) throw StateError('offline');
              };

        final cubit = ShowProBadgeCubit(client, () => 'me');
        addTearDown(cubit.close);
        await cubit.load();
        expect(cubit.state, (loaded: true, shown: true));

        // Toggle off, let the first Firestore write start in flight, then toggle on -> off.
        final f1 = cubit.setShown(false);
        await pumpEventQueue();
        expect(written, <bool>[false]);

        final f2 = cubit.setShown(true);
        final f3 = cubit.setShown(false);
        expect(cubit.state.shown, isFalse);
        await pumpEventQueue();
        expect(written, <bool>[false]);

        // First write fails, but it is superseded by f3 so UI stays false until f3 completes.
        failNext = true;
        gates[0].complete();
        expect(await f1, isFalse);
        expect(await f2, isTrue); // superseded intermediate write skipped
        await pumpEventQueue();
        expect(written, <bool>[false, false]);

        // Latest write also fails -> rolls back cleanly to _confirmedShown (true).
        gates[1].complete();
        expect(await f3, isFalse);
        expect(cubit.state.shown, isTrue);
      },
    );
  });

  group('CreatorDirectoryRepositoryImpl parallel chunks & TTL cache', () {
    setUp(() => app_state.prismUser = profileUser(id: 'viewer-1'));
    tearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    test('followedAmong runs >30 UID chunks in parallel via Future.wait', () async {
      final Completer<void> gate = Completer<void>();
      final client = _RecordingFirestore()
        ..asyncQuery = (spec) async {
          await gate.future;
          final List<Object?> ids = spec.filters.single.value! as List<Object?>;
          return <FakeDocRow>[(id: ids.first! as String, data: <String, dynamic>{})];
        };
      final repo = CreatorDirectoryRepositoryImpl.withCaller(
        client,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        (_, _) async => null,
      );

      final Future<Set<String>> pending = repo.followedAmong(List<String>.generate(65, (i) => 'u$i'));
      await pumpEventQueue();
      expect(client.maxConcurrentQueries, 3);
      gate.complete();
      final Set<String> followed = await pending;
      expect(followed, <String>{'u0', 'u30', 'u60'});
    });

    test('default fetchPage and similarTo hit 5-min TTL cache on repeat', () async {
      final client = _RecordingFirestore(
        docs: <String, Map<String, Map<String, dynamic>>>{
          'creatorDirectory': <String, Map<String, dynamic>>{
            'src': <String, dynamic>{
              'uid': 'src',
              'name': 'Src',
              'username': 'src',
              'profilePhoto': '',
              'followerCount': 5,
              'walls': <Map<String, dynamic>>[],
              'categories': <String>['nature'],
              'similar': <String>['c1'],
              'rank': 1,
            },
          },
        },
        onQuery: (spec) {
          if (spec.collection == 'creatorDirectory') {
            return <FakeDocRow>[
              (
                id: 'c1',
                data: <String, dynamic>{
                  'uid': 'c1',
                  'name': 'Creator 1',
                  'username': 'c1',
                  'profilePhoto': '',
                  'followerCount': 10,
                  'walls': <Map<String, dynamic>>[
                    <String, dynamic>{'id': 'w1'},
                  ],
                  'categories': <String>['nature'],
                  'similar': <String>[],
                  'rank': 2,
                },
              ),
            ];
          }
          if (spec.collection == FirebaseCollections.walls) {
            return <FakeDocRow>[
              (
                id: 'doc-w1',
                data: <String, dynamic>{
                  'id': 'w1',
                  'wallpaper_url': 'https://example.com/w1.jpg',
                  'wallpaper_thumb': 'https://example.com/w1-t.jpg',
                  'wallpaper_provider': 'prism',
                  'resolution': '1080x2400',
                  'createdAt': DateTime.utc(2026).toIso8601String(),
                  'by': 'Creator 1',
                  'email': 'c1@example.com',
                  'creatorUid': 'c1',
                  'review': true,
                  'collections': <String>[],
                },
              ),
            ];
          }
          return const <FakeDocRow>[];
        },
      );
      final repo = CreatorDirectoryRepositoryImpl.withCaller(
        client,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        (_, _) async => null,
      );

      final page1 = await repo.fetchPage();
      final int specsAfterPage1 = client.querySpecs.length;
      final page2 = await repo.fetchPage();
      expect(page1.creators.single.uid, 'c1');
      expect(page2.creators.single.uid, 'c1');
      expect(client.querySpecs.length, specsAfterPage1);

      final sim1 = await repo.similarTo('src');
      final int specsAfterSim1 = client.querySpecs.length;
      final sim2 = await repo.similarTo('src');
      expect(sim1.single.uid, 'c1');
      expect(sim2.single.uid, 'c1');
      expect(client.querySpecs.length, specsAfterSim1);

      // Follow change invalidates similarTo cache.
      creatorFollowChanges.record('c1', true);
      await repo.similarTo('src');
      expect(client.querySpecs.length, greaterThan(specsAfterSim1));
    });
  });

  group('CreatorStatsRepositoryImpl TTL cache', () {
    tearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    test('caches per ownerUid within TTL, isolates accounts, and expires after TTL', () async {
      int calls = 0;
      app_state.prismUser = profileUser(id: 'alice');
      DateTime clock = DateTime.utc(2026, 10, 21, 12);
      final repo = CreatorStatsRepositoryImpl.withCaller(() async {
        calls++;
        return _statsPayload(views: calls * 10);
      }, clock: () => clock);

      final CreatorStats first = await repo.fetch();
      final CreatorStats second = await repo.fetch();
      expect(calls, 1);
      expect(first.totals[StatsMetric.views], 10);
      expect(second.totals[StatsMetric.views], 10);

      // Switching accounts misses the cache.
      app_state.prismUser = profileUser(id: 'bob');
      final CreatorStats bobStats = await repo.fetch();
      expect(calls, 2);
      expect(bobStats.totals[StatsMetric.views], 20);

      // Advancing past TTL expires bob's cache.
      clock = clock.add(CreatorStatsRepositoryImpl.cacheTtl + const Duration(seconds: 1));
      final CreatorStats bobRefreshed = await repo.fetch();
      expect(calls, 3);
      expect(bobRefreshed.totals[StatsMetric.views], 30);
    });
  });

  group('Optimistic EditProfilePanel save & rollback', () {
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

    setUp(() async {
      await getIt.reset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        toastChannel,
        (_) async => true,
      );
      app_state.prismUser = profileUser(
        id: 'me',
        username: 'creator_01',
        bio: 'Original bio',
        links: const <String, String>{'custom link': 'https://example.com'},
      )..name = 'Original Name';
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
      await getIt.reset();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
    });

    testWidgets('text-only save pops immediately at 0ms and rolls back app_state.prismUser if Firestore fails', (
      tester,
    ) async {
      final Completer<void> writeGate = Completer<void>();
      final client = _RecordingFirestore()
        ..onUpdate = (_, _, _) async {
          await writeGate.future;
          throw StateError('firestore down');
        };
      getIt.registerSingleton<FirestoreClient>(client);

      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EditProfilePanel())),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Original Name'), 'Optimistic Name');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Popped immediately while Firestore write is STILL pending, with optimistic state applied!
      expect(find.text('open'), findsOneWidget);
      expect(find.text('Edit profile'), findsNothing);
      expect(app_state.prismUser.name, 'Optimistic Name');

      // Now fail the background Firestore write -> rolls back to Original Name!
      writeGate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(app_state.prismUser.name, 'Original Name');
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('ProfileScreen optimistic followerCount & UserProfileGrid buildWhen', () {
    late _MockPublicProfileBloc bloc;
    late _FakeProfileRepo repo;
    late FakeUserBlockRepository blocks;

    setUp(() async {
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      bloc = _MockPublicProfileBloc();
      repo = _FakeProfileRepo();
      blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      getIt
        ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()))
        ..registerFactory<PublicProfileBloc>(() => bloc)
        ..registerSingleton<PublicProfileRepository>(repo)
        ..registerSingleton<UserBlockRepository>(blocks);
      registerCreatorDirectoryFakes(profileBloc: false);
      app_state.prismUser = profileUser(id: 'viewer-1');
    });

    tearDown(() async {
      await repo.controller.close();
      AnalyticsRuntime.reset();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await getIt.reset();
    });

    testWidgets('shows optimistic +1 followerCount at 0ms without double-counting when server confirms', (
      tester,
    ) async {
      final StreamController<PublicProfileState> states = StreamController<PublicProfileState>.broadcast();
      addTearDown(states.close);
      final PublicProfileState baseState = PublicProfileState.initial().copyWith(
        profileId: 'u2',
        status: LoadStatus.success,
      );
      whenListen(bloc, states.stream, initialState: baseState);
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProfileScreen(profileIdentifier: 'u2'),
          builder: favouriteTestBuilder,
        ),
      );
      repo.controller.add(
        const PublicProfileEntity(
          id: 'u2',
          name: 'Ana',
          email: '',
          username: 'ana',
          profilePhoto: '',
          bio: '',
          links: <String, String>{},
          coverPhoto: '',
          followerCount: 10,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('10 Followers', findRichText: true), findsOneWidget);

      // Optimistic follow override -> 11 immediately.
      states.add(baseState.copyWith(followOverrides: const <String, bool>{'u2': true}));
      await tester.pump();
      expect(find.text('11 Followers', findRichText: true), findsOneWidget);

      // Server confirms followerCount: 11 & isFollowedByCurrentUser: true -> stays 11 (no double-count!).
      repo.controller.add(
        const PublicProfileEntity(
          id: 'u2',
          name: 'Ana',
          email: '',
          username: 'ana',
          profilePhoto: '',
          bio: '',
          links: <String, String>{},
          coverPhoto: '',
          followerCount: 11,
          isFollowedByCurrentUser: true,
        ),
      );
      await tester.pump();
      expect(find.text('11 Followers', findRichText: true), findsOneWidget);
    });

    testWidgets('UserProfileGrid does not rebuild its tiles on follow override changes', (tester) async {
      final StreamController<PublicProfileState> states = StreamController<PublicProfileState>.broadcast();
      addTearDown(states.close);
      final PublicProfileState baseState = PublicProfileState.initial().copyWith(
        profileId: 'u2',
        status: LoadStatus.success,
        walls: const <PublicProfileWallEntity>[
          PublicProfileWallEntity(id: 'w1', wallpaperUrl: 'https://example.com/1.jpg'),
        ],
        hasMoreWalls: false,
      );
      whenListen(bloc, states.stream, initialState: baseState);
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump();
      final Element gridElementBefore = tester.element(find.byType(SliverGrid));
      final Widget tileBefore = tester.widget(find.byKey(const ValueKey<String>('w1')));

      // Emit a followOverride change -> buildWhen must ignore it!
      states.add(baseState.copyWith(followOverrides: const <String, bool>{'u2': true}));
      await tester.pump();
      expect(identical(tester.element(find.byType(SliverGrid)), gridElementBefore), isTrue);
      expect(identical(tester.widget(find.byKey(const ValueKey<String>('w1'))), tileBefore), isTrue);
    });
  });

  group('SearchScreen alive discovery & UserSearchPage alive CreatorDirectoryCubit', () {
    setUp(() async {
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      app_state.prismUser = profileUser(id: 'me');
    });

    tearDown(() async {
      AnalyticsRuntime.reset();
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    testWidgets('SearchScreen keeps discovery alive across submit -> back without re-fetching creators', (
      tester,
    ) async {
      final service = _MockWallpaperSearchService();
      when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
        (_) async => (
          provider: SearchProviderValue.wallhaven,
          results: const <FeedItemEntity>[],
          prismResults: const <FeedItemEntity>[],
          isLocal: false,
        ),
      );
      final discoveryBloc = _MockSearchDiscoveryBloc();
      whenListen(
        discoveryBloc,
        const Stream<SearchDiscoveryState>.empty(),
        initialState: SearchDiscoveryState.initial(),
      );
      final directory = FakeCreatorDirectoryRepository();
      getIt
        ..registerSingleton<WallpaperSearchService>(service)
        ..registerFactory<SearchDiscoveryBloc>(() => discoveryBloc);
      registerCreatorDirectoryFakes(repository: directory);

      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SearchScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();
      final int initialCreatorFetches = directory.fetchCalls.length;
      expect(initialCreatorFetches, 1);

      // Submit search and return to discovery -> CreatorsSection stayed alive, 0 re-fetches!
      await tester.enterText(find.byType(TextField), 'forest');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      await tester.pump();

      expect(directory.fetchCalls.length, initialCreatorFetches);
    });

    testWidgets('UserSearch keeps CreatorDirectoryCubit alive across typing and clearing without re-fetching', (
      tester,
    ) async {
      final bloc = _MockUserSearchBloc();
      final StreamController<UserSearchState> states = StreamController<UserSearchState>.broadcast();
      addTearDown(states.close);
      whenListen(bloc, states.stream, initialState: UserSearchState.initial());
      final directory = FakeCreatorDirectoryRepository();
      directory.pages[(null, null)] = creatorPage(<DirectoryCreator>[directoryCreator('c1')]);
      getIt.registerFactory<UserSearchBloc>(() => bloc);
      registerCreatorDirectoryFakes(repository: directory);

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UserSearch(),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(directory.fetchCalls, hasLength(1));

      // Transition to searching, then back to initial (cleared).
      states.add(UserSearchState.initial().copyWith(status: LoadStatus.loading, query: 'an'));
      await tester.pump();
      states.add(UserSearchState.initial());
      await tester.pump();
      await tester.pump();

      expect(directory.fetchCalls, hasLength(1));
    });
  });
}
