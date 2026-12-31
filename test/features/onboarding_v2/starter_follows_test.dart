import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

String _pack(List<(String, int)> creators) => jsonEncode(<Object?>[
  for (final (String uid, int rank) in creators) <String, Object?>{'uid': uid, 'rank': rank},
]);

class _MockFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _FailableLocalStore extends InMemoryLocalStore {
  bool ready = true;
  int? failWritesAfter;
  void Function(String key, Object? value)? onSet;
  int _writeCount = 0;

  @override
  bool get isReady => ready;

  @override
  Future<void> set(String key, Object? value) async {
    if (failWritesAfter != null && _writeCount >= failWritesAfter!) {
      throw StateError('The device did not save the local data.');
    }
    _writeCount++;
    await super.set(key, value);
    onSet?.call(key, value);
  }
}

class _FakeRemoteConfig extends Fake implements FirebaseRemoteConfig {
  _FakeRemoteConfig({required this.initialValue, required this.fetchedValue});

  final String initialValue;
  final String fetchedValue;
  bool _fetched = false;
  int fetchCalls = 0;

  @override
  String getString(String key) {
    expect(key, OnboardingV2Config.remoteConfigStarterPackKey);
    return _fetched ? fetchedValue : initialValue;
  }

  @override
  Future<bool> fetchAndActivate() async {
    fetchCalls++;
    _fetched = true;
    return true;
  }
}

void main() {
  late _FailableLocalStore store;
  late SettingsLocalDataSource settings;
  late FakeAppAnalytics analytics;
  late List<String> followed;

  void signIn(String uid) => app_state.prismUser = createGuestPrismUser()
    ..id = uid
    ..loggedIn = true;

  setUp(() {
    store = _FailableLocalStore();
    settings = SettingsLocalDataSource(store);
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    AnalyticsRuntime.instance = analytics = FakeAppAnalytics();
    followed = <String>[];
    StarterFollows.packOverride = () async => _pack(<(String, int)>[('d', 4), ('b', 2), ('a', 1), ('c', 3)]);
    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    signIn('new');
  });

  tearDown(() async {
    StarterFollows.packOverride = null;
    StarterFollows.followOverride = null;
    AnalyticsRuntime.reset();
    app_state.prismUser = createGuestPrismUser();
    await getIt.reset();
  });

  test('a new account follows the first three creators by rank, once', () async {
    await StarterFollows.startForNewAccount('new');
    await StarterFollows.resume('new');

    expect(followed, <String>['a', 'b', 'c']);
    expect(analytics.events.whereType<FollowResultEvent>().map((e) => e.source).toSet(), <String>{'new_account_auto'});
    expect(StarterFollows.ranFor(settings, 'new'), isTrue);
  });

  test('each confirmed starter follow makes the saved follow list old', () async {
    final _MockFeedRepository feed = _MockFeedRepository();
    when(() => feed.invalidateFollowingCache(userId: any(named: 'userId'))).thenAnswer((_) async {});
    getIt.registerSingleton<PersonalizedFeedRepository>(feed);

    await StarterFollows.startForNewAccount('new');

    verify(() => feed.invalidateFollowingCache(userId: 'new')).called(3);
  });

  test('a starter follow whose reply is lost makes the saved follow list old', () async {
    final _MockFeedRepository feed = _MockFeedRepository();
    when(() => feed.invalidateFollowingCache(userId: any(named: 'userId'))).thenAnswer((_) async {});
    getIt.registerSingleton<PersonalizedFeedRepository>(feed);
    StarterFollows.followOverride = (_) async =>
        throw FirebaseFunctionsException(code: 'unavailable', message: 'reply lost');

    await StarterFollows.startForNewAccount('new');

    verify(() => feed.invalidateFollowingCache(userId: 'new')).called(1);
  });

  test('an account that was here before follows nobody', () async {
    await StarterFollows.resume('new');

    expect(followed, isEmpty);
    expect(StarterFollows.ranFor(settings, 'new'), isFalse);
  });

  test('a lost connection continues on the next start without following anyone twice', () async {
    StarterFollows.followOverride = (String uid) async {
      if (uid == 'b') throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      followed.add(uid);
    };
    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a']);

    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('Remote Config that is not there yet is read again on the next start', () async {
    final Future<String?> Function() pack = StarterFollows.packOverride!;
    StarterFollows.packOverride = () async => null;
    await StarterFollows.startForNewAccount('new');
    expect(followed, isEmpty);

    StarterFollows.packOverride = pack;
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('default [] Remote Config value fetches again instead of stopping with zero follows', () async {
    final String realPack = _pack(<(String, int)>[('a', 1), ('b', 2), ('c', 3)]);
    final _FakeRemoteConfig remoteConfig = _FakeRemoteConfig(
      initialValue: defaultOnboardingStarterPack,
      fetchedValue: realPack,
    );

    expect(await StarterFollows.loadPackFromRemoteConfig(remoteConfig), realPack);
    expect(remoteConfig.fetchCalls, 1);

    // Once valid creators are cached, no extra fetch runs.
    expect(await StarterFollows.loadPackFromRemoteConfig(remoteConfig), realPack);
    expect(remoteConfig.fetchCalls, 1);
  });

  test('waits for startup bootstrap before reading Remote Config so it avoids a duplicate fetch', () async {
    final String realPack = _pack(<(String, int)>[('a', 1), ('b', 2), ('c', 3)]);
    final _FakeRemoteConfig remoteConfig = _FakeRemoteConfig(
      initialValue: defaultOnboardingStarterPack,
      fetchedValue: realPack,
    );
    final Completer<void> bootstrap = Completer<void>();
    StartupRepositoryImpl.bootstrapping = bootstrap.future;
    addTearDown(() => StartupRepositoryImpl.bootstrapping = null);

    final Future<String?> load = StarterFollows.loadPackFromRemoteConfig(remoteConfig);
    await pumpEventQueue();
    expect(remoteConfig.fetchCalls, 0);

    // Bootstrap activates the pack before completing.
    remoteConfig._fetched = true;
    StartupRepositoryImpl.bootstrapping = null;
    bootstrap.complete();

    expect(await load, realPack);
    expect(remoteConfig.fetchCalls, 0);
  });

  for (final String emptyOrBroken in <String>['', '[]', '{"not":"a list"}', 'not json', '[{"name":"no uid"}]']) {
    test('pack "$emptyOrBroken" follows nobody, does not throw, and retries on the next start', () async {
      final Future<String?> Function() realPack = StarterFollows.packOverride!;
      StarterFollows.packOverride = () async => emptyOrBroken;
      await StarterFollows.startForNewAccount('new');
      expect(followed, isEmpty);
      expect(StarterFollows.ranFor(settings, 'new'), isFalse);

      StarterFollows.packOverride = realPack;
      await StarterFollows.resume('new');
      expect(followed, <String>['a', 'b', 'c']);
    });
  }

  test('malformed pack entries do not break valid creators or corrupt stored state', () async {
    StarterFollows.packOverride = () async => jsonEncode(<Object?>[
      'not-a-map',
      <String, Object?>{'uid': 123, 'rank': 0},
      <String, Object?>{'uid': 'bad|id', 'rank': 0},
      <String, Object?>{'uid': 'bad,id', 'rank': 0},
      <String, Object?>{'uid': '   ', 'userId': 'b', 'rank': '2'},
      <String, Object?>{'uid': 'c', 'rank': true},
      <String, Object?>{'uid': 'a', 'rank': 1},
    ]);

    await StarterFollows.startForNewAccount('new');

    expect(followed, <String>['c', 'a', 'b']);
    expect(StarterFollows.ranFor(settings, 'new'), isTrue);
  });

  test('a creator the server refuses is replaced, and nobody follows themselves', () async {
    signIn('a');
    StarterFollows.followOverride = (String uid) async {
      if (uid == 'b') throw FirebaseFunctionsException(code: 'failed-precondition', message: 'gone');
      followed.add(uid);
    };
    await StarterFollows.startForNewAccount('a');

    expect(followed, <String>['c', 'd']);
  });

  test('permission-denied waits for the next start instead of skipping the whole pack', () async {
    StarterFollows.followOverride = (String uid) async {
      if (uid == 'b') throw FirebaseFunctionsException(code: 'permission-denied', message: 'denied');
      followed.add(uid);
    };
    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a']);

    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('two overlapping runs for the same account follow each creator once', () async {
    final Completer<void> gate = Completer<void>();
    StarterFollows.followOverride = (String uid) async {
      followed.add(uid);
      if (uid == 'a') await gate.future;
    };

    final Future<void> first = StarterFollows.startForNewAccount('new');
    await pumpEventQueue();
    final Future<void> second = StarterFollows.resume('new');
    gate.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(followed, <String>['a', 'b', 'c']);
  });

  test('a sign-out or account switch in between stops without touching the next account', () async {
    final Completer<void> firstFollow = Completer<void>();
    StarterFollows.followOverride = (String uid) async {
      followed.add('${app_state.prismUser.id}:$uid');
      if (app_state.prismUser.id == 'new' && uid == 'a') await firstFollow.future;
    };

    final Future<void> oldRun = StarterFollows.startForNewAccount('new');
    await pumpEventQueue();
    signIn('other');
    await StarterFollows.startForNewAccount('other');
    firstFollow.complete();
    await oldRun;

    expect(followed, <String>['new:a', 'other:a', 'other:b', 'other:c']);
    expect(settings.get<String>(StarterFollows.keyFor('other'), defaultValue: ''), 'other|a,b,c|done');
    expect(analytics.events.whereType<FollowResultEvent>(), hasLength(3));
  });

  test('an unfinished account continues after another account was made on the phone', () async {
    StarterFollows.followOverride = (String uid) async {
      if (uid == 'b') throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      followed.add('${app_state.prismUser.id}:$uid');
    };
    await StarterFollows.startForNewAccount('new');
    StarterFollows.followOverride = (String uid) async => followed.add('${app_state.prismUser.id}:$uid');
    signIn('other');
    await StarterFollows.startForNewAccount('other');
    signIn('new');
    expect(StarterFollows.ranFor(settings, 'new'), isTrue);
    await StarterFollows.resume('new');

    expect(followed, <String>['new:a', 'other:a', 'other:b', 'other:c', 'new:b', 'new:c']);
  });

  test('a creator the person unfollowed is not followed again when the first answer was lost', () async {
    StarterFollows.followOverride = (String uid) async {
      followed.add(uid);
      if (uid == 'b') throw FirebaseFunctionsException(code: 'deadline-exceeded', message: 'no answer');
    };
    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a', 'b']);
    await StarterFollows.noteUnfollow('b');

    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('an unfollow while the follow is still running is kept', () async {
    final Completer<void> gate = Completer<void>();
    StarterFollows.followOverride = (String uid) async {
      followed.add(uid);
      if (uid == 'a') {
        await gate.future;
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      }
    };
    final Future<void> run = StarterFollows.startForNewAccount('new');
    await pumpEventQueue();
    await StarterFollows.noteUnfollow('a');
    gate.complete();
    await run;

    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('a sign-out before the request was sent does not use up the creator', () async {
    store.onSet = (String key, Object? value) {
      if (value == 'new|a|') app_state.prismUser = createGuestPrismUser();
    };
    await StarterFollows.startForNewAccount('new');
    expect(followed, isEmpty);

    store.onSet = null;
    signIn('new');
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('an unfollow while the creator is being stored stops the follow', () async {
    final List<Future<void>> notes = <Future<void>>[];
    store.onSet = (String key, Object? value) {
      if (value == 'new|a|') notes.add(StarterFollows.noteUnfollow('a'));
    };
    await StarterFollows.startForNewAccount('new');
    await Future.wait(notes);

    expect(notes, isNotEmpty);
    expect(followed, <String>['b', 'c']);
  });

  test('an unfollow of somebody else is not a starter follow and does not use one up', () async {
    final Future<String?> Function() pack = StarterFollows.packOverride!;
    StarterFollows.packOverride = () async => null;
    await StarterFollows.startForNewAccount('new');
    await StarterFollows.noteUnfollow('friend');
    expect(StarterFollows.ranFor(settings, 'new'), isFalse);

    StarterFollows.packOverride = pack;
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
    expect(StarterFollows.ranFor(settings, 'new'), isTrue);
  });

  test('a new account does not start with the unfollows of an earlier run', () async {
    StarterFollows.packOverride = () async => null;
    await StarterFollows.startForNewAccount('new');
    await StarterFollows.noteUnfollow('a');
    await settings.delete(StarterFollows.keyFor('new'));

    StarterFollows.packOverride = () async => _pack(<(String, int)>[('a', 1), ('b', 2), ('c', 3)]);
    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('an unfollow by an account without open starter follows stores nothing', () async {
    await StarterFollows.noteUnfollow('a');
    expect(settings.get<String>(StarterFollows.keyFor('new'), defaultValue: ''), isEmpty);
  });

  test('account deletion clears only the deleted user and stops an in-flight run from writing back', () async {
    signIn('deleted');
    final Completer<void> midFlight = Completer<void>();
    StarterFollows.followOverride = (String uid) async {
      followed.add(uid);
      if (uid == 'a') await midFlight.future;
    };
    final Future<void> pending = StarterFollows.startForNewAccount('deleted');
    await pumpEventQueue();
    app_state.prismUser = createGuestPrismUser();
    await StarterFollows.clearForUser(settings, 'deleted');
    midFlight.complete();
    await pending;

    expect(settings.get<String>(StarterFollows.keyFor('deleted'), defaultValue: ''), isEmpty);
    expect(StarterFollows.ranFor(settings, 'deleted'), isFalse);

    // Clearing another user leaves the active user's record intact.
    signIn('keeper');
    StarterFollows.followOverride = (String uid) async => followed.add(uid);
    await StarterFollows.startForNewAccount('keeper');
    await StarterFollows.clearForUser(settings, 'deleted');
    expect(settings.get<String>(StarterFollows.keyFor('keeper'), defaultValue: ''), 'keeper|a,b,c|done');
  });

  test('a phone that cannot store state never follows unrecorded or re-follows after an unfollow', () async {
    // Cannot write initial state: nobody is followed.
    store.failWritesAfter = 0;
    await StarterFollows.startForNewAccount('new');
    expect(followed, isEmpty);
    expect(StarterFollows.ranFor(settings, 'new'), isFalse);

    // Succeeds for initial state + pre-write of 'a', then disk fails before 'b'.
    store = _FailableLocalStore()..failWritesAfter = 2;
    settings = SettingsLocalDataSource(store);
    await getIt.unregister<SettingsLocalDataSource>();
    getIt.registerSingleton<SettingsLocalDataSource>(settings);

    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a']);

    // Storage recovers after the user unfollowed 'a': resume follows only 'b' and 'c'.
    store.failWritesAfter = null;
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('a storage failure on the final done write still does not re-follow on the next start', () async {
    // 1 initial + 3 pre-writes succeed; 5th write (done: true) fails.
    store.failWritesAfter = 4;
    await StarterFollows.startForNewAccount('new');
    expect(followed, <String>['a', 'b', 'c']);

    store.failWritesAfter = null;
    await StarterFollows.resume('new');
    expect(followed, <String>['a', 'b', 'c']);
    expect(settings.get<String>(StarterFollows.keyFor('new'), defaultValue: ''), 'new|a,b,c|done');
  });

  test('sign-out onboarding reset keeps the state for the same account without affecting another account', () async {
    await StarterFollows.startForNewAccount('new');
    await resetOnboardingLocalState(settings);

    expect(StarterFollows.ranFor(settings, 'new'), isTrue);
    expect(StarterFollows.ranFor(settings, 'other'), isFalse);

    signIn('other');
    await StarterFollows.resume('other');
    expect(followed, <String>['a', 'b', 'c']);
  });

  test('default pack loader returns cleanly when Firebase was not initialized in tests', () async {
    InMemoryLogSink.instance.clear();
    StarterFollows.packOverride = null;
    await StarterFollows.startForNewAccount('new');

    expect(followed, isEmpty);
    expect(StarterFollows.ranFor(settings, 'new'), isFalse);
    expect(InMemoryLogSink.instance.records.where((r) => r.tag == 'StarterFollows'), isEmpty);
  });
}
