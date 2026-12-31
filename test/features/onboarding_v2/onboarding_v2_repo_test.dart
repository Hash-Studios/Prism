import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/onboarding_v2/src/data/repo/onboarding_v2_repo_impl.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';

class _MockFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

void main() {
  late FakeFirestoreClient firestore;
  late OnboardingV2RepositoryImpl repository;
  late SettingsLocalDataSource settings;

  setUp(() {
    firestore = FakeFirestoreClient();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    repository = OnboardingV2RepositoryImpl(firestore, settings, remoteConfig: _MockRemoteConfig());
  });

  test('a user doc with onboardingV2.completed true is reported as completed', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{
        'onboardingV2': <String, dynamic>{'completed': true},
      },
    };

    final status = (await repository.fetchUserCompletionStatus(userId: 'u1')).data!;

    expect(status.completed, isTrue);
    expect(status.hasInterests, isFalse);
    expect(status.hasFollows, isFalse);
  });

  test('constructs and loads starter pack defaults without Firebase Remote Config', () async {
    final localOnly = OnboardingV2RepositoryImpl(firestore, settings);

    final result = await localOnly.fetchStarterPack();

    expect(result.isSuccess, isTrue);
    expect(result.data, isEmpty);
  });

  test('protected creator previews use thumbnails and never fall back to an original', () async {
    final config = _MockRemoteConfig();
    when(() => config.getString(any())).thenReturn('[{"uid":"creator-1","rank":1}]');
    repository = OnboardingV2RepositoryImpl(firestore, settings, remoteConfig: config);
    firestore.docs[FirebaseCollections.profiles] = <String, Map<String, dynamic>>{
      'creator-1': <String, dynamic>{'name': 'Artist', 'profilePhoto': 'photo', 'followerCount': 42},
    };
    firestore.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      'safe': <String, dynamic>{
        'creatorUid': 'creator-1',
        'review': true,
        'originalProtected': true,
        'wallpaper_url': '',
        'wallpaper_thumb':
            'https://images.example.com/previews/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.img',
      },
      'missing-thumb': <String, dynamic>{
        'creatorUid': 'creator-1',
        'review': true,
        'originalProtected': true,
        'wallpaper_url': 'https://legacy.example.test/original.jpg',
      },
    };
    firestore.onQuery = (spec) => spec.collection == FirebaseCollections.walls
        ? firestore.docs[FirebaseCollections.walls]!.entries.map((entry) => (id: entry.key, data: entry.value)).toList()
        : <FakeDocRow>[];
    final result = await repository.fetchStarterPack();
    expect(result.data!.single.userId, 'creator-1');
    expect(result.data!.single.followerCount, 42);
    expect(result.data!.single.previewUrls, <String>[
      'https://images.example.com/previews/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.img',
    ]);
  });

  test('starter pack entries without a public profile are omitted', () async {
    final config = _MockRemoteConfig();
    when(() => config.getString(any())).thenReturn('[{"userId":"missing-profile","rank":1}]');
    repository = OnboardingV2RepositoryImpl(firestore, settings, remoteConfig: config);

    final result = await repository.fetchStarterPack();

    expect(result.isSuccess, isTrue);
    expect(result.data, isEmpty);
  });

  test('starter pack skips Remote Config entries that only carry an email', () async {
    final config = _MockRemoteConfig();
    when(() => config.getString(any())).thenReturn('[{"email":"artist@example.test","rank":1}]');
    repository = OnboardingV2RepositoryImpl(firestore, settings, remoteConfig: config);

    final result = await repository.fetchStarterPack();

    expect(result.isSuccess, isTrue);
    expect(result.data, isEmpty);
    expect(firestore.writes, isEmpty);
  });

  test('starter pack follows creators through the UID callable', () async {
    final followed = <String>[];
    final feed = _MockFeedRepository();
    when(() => feed.invalidateFollowingCache(userId: any(named: 'userId'))).thenAnswer((_) async {});
    getIt.registerSingleton<PersonalizedFeedRepository>(feed);
    addTearDown(() => getIt.unregister<PersonalizedFeedRepository>());
    repository = OnboardingV2RepositoryImpl(
      firestore,
      settings,
      remoteConfig: _MockRemoteConfig(),
      setFollow: (String uid, bool following) async {
        expect(following, isTrue);
        followed.add(uid);
      },
    );
    final result = await repository.followCreators(
      currentUserId: 'owner',
      currentUserEmail: 'owner@example.test',
      creators: [
        const OnboardingStarterCreatorEntity(
          userId: 'creator-1',
          email: 'creator-1',
          name: 'Artist',
          photoUrl: '',
          previewUrls: <String>[],
          rank: 1,
          followerCount: 0,
        ),
      ],
    );
    expect(result.isSuccess, isTrue);
    expect(followed, <String>['creator-1']);
    verify(() => feed.invalidateFollowingCache(userId: 'owner')).called(1);
    expect(firestore.writes, isEmpty);
  });

  test('each follow makes the saved follow list old while another follow is still running', () async {
    final slow = Completer<void>();
    final feed = _MockFeedRepository();
    when(() => feed.invalidateFollowingCache(userId: any(named: 'userId'))).thenAnswer((_) async {});
    getIt.registerSingleton<PersonalizedFeedRepository>(feed);
    addTearDown(() => getIt.unregister<PersonalizedFeedRepository>());
    repository = OnboardingV2RepositoryImpl(
      firestore,
      settings,
      remoteConfig: _MockRemoteConfig(),
      setFollow: (String uid, bool following) async {
        if (uid == 'slow') await slow.future;
      },
    );
    final result = repository.followCreators(
      currentUserId: 'owner',
      currentUserEmail: 'owner@example.test',
      creators: <OnboardingStarterCreatorEntity>[
        for (final String uid in <String>['fast', 'slow'])
          OnboardingStarterCreatorEntity(
            userId: uid,
            email: uid,
            name: uid,
            photoUrl: '',
            previewUrls: const <String>[],
            rank: 1,
            followerCount: 0,
          ),
      ],
    );
    await pumpEventQueue();
    verify(() => feed.invalidateFollowingCache(userId: 'owner')).called(1);

    slow.complete();
    expect((await result).isSuccess, isTrue);
    verify(() => feed.invalidateFollowingCache(userId: 'owner')).called(1);
  });

  test('a user doc without the onboarding map is not completed', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{
        'interestCategories': <String>['a', 'b', 'c'],
      },
    };

    final status = (await repository.fetchUserCompletionStatus(userId: 'u1')).data!;

    expect(status.completed, isFalse);
    expect(status.hasInterests, isTrue);
  });

  group('syncLocalInterests', () {
    test('guest picks go to an account that has fewer than the minimum interests', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'interestCategories': <String>['Space'],
        },
      };

      final result = await repository.syncLocalInterests(userId: 'u1');

      expect(result.isSuccess, isTrue);
      final write = firestore.writes.single;
      expect(write.id, 'u1');
      expect(write.data?['interestCategories'], <String>['Nature', 'Anime', 'Minimal']);
      expect(write.data?['onboardingV2.selectedInterests'], <String>['Nature', 'Anime', 'Minimal']);
    });

    test('a new account gets the guest picks', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{'u1': <String, dynamic>{}};

      await repository.syncLocalInterests(userId: 'u1');

      expect(firestore.docs[FirebaseCollections.usersV2]!['u1']!['interestCategories'], <String>[
        'Nature',
        'Anime',
        'Minimal',
      ]);
    });

    test('an account with enough interests wins and the device copy follows it', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'interestCategories': <String>['Space', 'Cars', 'Art'],
        },
      };

      await repository.syncLocalInterests(userId: 'u1');

      expect(firestore.writes, isEmpty);
      expect(settings.get<String>(OnboardingV2Keys.selectedInterests, defaultValue: ''), 'Space,Cars,Art');
    });

    test('nothing is written when the device has no picks', () async {
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{'u1': <String, dynamic>{}};

      final result = await repository.syncLocalInterests(userId: 'u1');

      expect(result.isSuccess, isTrue);
      expect(firestore.writes, isEmpty);
    });

    test('a failed read is reported as an error instead of throwing', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      final failing = OnboardingV2RepositoryImpl(
        _ThrowingFirestoreClient(),
        settings,
        remoteConfig: _MockRemoteConfig(),
      );

      final result = await failing.syncLocalInterests(userId: 'u1');

      expect(result.isFailure, isTrue);
    });

    test('given fewer than 3 account interests makes no read and writes guest picks', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      final client = _CountingFirestoreClient();
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.syncLocalInterests(userId: 'u1', accountInterests: const <String>['Space']);

      expect(result.isSuccess, isTrue);
      expect(client.getByIdCalls, 0);
      final write = client.writes.single;
      expect(write.id, 'u1');
      expect(write.data?['interestCategories'], <String>['Nature', 'Anime', 'Minimal']);
      expect(write.data?['onboardingV2.selectedInterests'], <String>['Nature', 'Anime', 'Minimal']);
    });

    test('given empty account interests makes no read and writes guest picks', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      final client = _CountingFirestoreClient();
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.syncLocalInterests(userId: 'u1', accountInterests: const <String>[]);

      expect(result.isSuccess, isTrue);
      expect(client.getByIdCalls, 0);
      expect(client.writes.single.data?['interestCategories'], <String>['Nature', 'Anime', 'Minimal']);
    });

    test('given 3 or more account interests makes no read and takes the account picks', () async {
      await settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Anime,Minimal');
      final client = _CountingFirestoreClient();
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.syncLocalInterests(
        userId: 'u1',
        accountInterests: const <String>['Space', 'Cars', 'Art'],
      );

      expect(result.isSuccess, isTrue);
      expect(client.getByIdCalls, 0);
      expect(client.writes, isEmpty);
      expect(settings.get<String>(OnboardingV2Keys.selectedInterests, defaultValue: ''), 'Space,Cars,Art');
    });
  });

  group('fetchUserCompletionStatus', () {
    test('starts user doc read and follows query together', () async {
      final Completer<void> userReadGate = Completer<void>();
      final Completer<void> userReadStarted = Completer<void>();
      final Completer<void> followsQueryStarted = Completer<void>();
      final client = _GatedFirestoreClient(
        userReadStarted: userReadStarted,
        userReadGate: userReadGate,
        followsQueryStarted: followsQueryStarted,
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.usersV2: <String, Map<String, dynamic>>{
            'u1': <String, dynamic>{
              'interestCategories': <String>['a', 'b', 'c'],
              'onboardingV2': <String, dynamic>{'completed': true},
            },
          },
        },
        onQuery: (spec) => const <FakeDocRow>[
          (id: 'c1', data: <String, dynamic>{}),
          (id: 'c2', data: <String, dynamic>{}),
          (id: 'c3', data: <String, dynamic>{}),
        ],
      );
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final pending = repo.fetchUserCompletionStatus(userId: 'u1');
      await userReadStarted.future;
      await followsQueryStarted.future;
      userReadGate.complete();

      final status = (await pending).data!;
      expect(status.hasInterests, isTrue);
      expect(status.hasFollows, isTrue);
      expect(status.completed, isTrue);
    });

    test('missing user doc still reports follows count', () async {
      firestore.onQuery = (_) => const <FakeDocRow>[
        (id: 'c1', data: <String, dynamic>{}),
        (id: 'c2', data: <String, dynamic>{}),
        (id: 'c3', data: <String, dynamic>{}),
      ];

      final status = (await repository.fetchUserCompletionStatus(userId: 'u1')).data!;

      expect(status.hasInterests, isFalse);
      expect(status.hasFollows, isTrue);
      expect(status.completed, isFalse);
    });

    test('error in user doc read returns failure with the original error', () async {
      final repo = OnboardingV2RepositoryImpl(_ThrowingFirestoreClient(), settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.fetchUserCompletionStatus(userId: 'u1');

      expect(result.isFailure, isTrue);
      expect(result.failure!.message, 'Failed to fetch user completion status: Bad state: offline');
    });

    test('error in follows query returns failure with the original error', () async {
      firestore.queryError = StateError('follows offline');

      final result = await repository.fetchUserCompletionStatus(userId: 'u1');

      expect(result.isFailure, isTrue);
      expect(result.failure!.message, 'Failed to fetch user completion status: Bad state: follows offline');
    });

    test('a failed user doc read does not wait for a slow follows query', () async {
      final client = _HangingQueryFirestoreClient();
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.fetchUserCompletionStatus(userId: 'u1').timeout(const Duration(seconds: 2));

      expect(client.queryStarted, isTrue);
      expect(result.failure!.message, 'Failed to fetch user completion status: Bad state: offline');
    });

    test('error in both reads returns the user doc error cleanly', () async {
      final client = _ThrowingFirestoreClient()..queryError = StateError('follows offline');
      final repo = OnboardingV2RepositoryImpl(client, settings, remoteConfig: _MockRemoteConfig());

      final result = await repo.fetchUserCompletionStatus(userId: 'u1');

      expect(result.isFailure, isTrue);
      expect(result.failure!.message, 'Failed to fetch user completion status: Bad state: offline');
    });
  });
}

class _ThrowingFirestoreClient extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => Future<T?>.error(StateError('offline'));
}

class _HangingQueryFirestoreClient extends _ThrowingFirestoreClient {
  bool queryStarted = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    queryStarted = true;
    return Completer<List<T>>().future;
  }
}

class _CountingFirestoreClient extends FakeFirestoreClient {
  int getByIdCalls = 0;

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
}

class _GatedFirestoreClient extends FakeFirestoreClient {
  _GatedFirestoreClient({
    required this.userReadStarted,
    required this.userReadGate,
    required this.followsQueryStarted,
    super.docs,
    super.onQuery,
  });

  final Completer<void> userReadStarted;
  final Completer<void> userReadGate;
  final Completer<void> followsQueryStarted;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    if (!userReadStarted.isCompleted) userReadStarted.complete();
    await userReadGate.future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    if (!followsQueryStarted.isCompleted) followsQueryStarted.complete();
    return super.query(spec, map);
  }
}
