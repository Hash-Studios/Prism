import 'dart:async';
import 'dart:convert';

import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/auth/post_sign_in.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/analytics_event.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/monitoring/monitoring_runtime.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/platform/pigeon/prism_widget_api.g.dart';
import 'package:Prism/core/platform/streak_widget_sync.dart';
import 'package:Prism/core/platform/widget_channel.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_app_analytics.dart';
import '../support/fake_error_reporter.dart';
import '../support/fake_firestore_client.dart';
import '../support/in_memory_local_store.dart';
import '../support/profile_user_fixture.dart';

/// Every call the sign-out path makes, in order.
final List<String> _log = <String>[];

class _LoggingFirestore extends FakeFirestoreClient {
  bool failReads = false;
  Object? readError;
  Completer<void>? loggedOutWriteStarted;
  Completer<void>? loggedOutWriteGate;
  Completer<void>? followingQueryStarted;
  Completer<void>? followingQueryGate;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (spec.collection.startsWith('${FirebaseCollections.profiles}/')) {
      followingQueryStarted?.complete();
      await followingQueryGate?.future;
    }
    return super.query(spec, map);
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    if (readError != null) return Future<T?>.error(readError!);
    if (failReads) return Future<T?>.error(StateError('offline'));
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    _log.add('firestore.update $collection/$id $data');
    if (data['loggedIn'] == false) {
      loggedOutWriteStarted?.complete();
      await loggedOutWriteGate?.future;
    }
    await super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }
}

class _FakeUser extends Fake implements User {
  _FakeUser({this.uid = 'u1', this.email = 'user@example.com'});

  @override
  final String uid;
  @override
  final String? email;
  @override
  String? get displayName => 'User';
  @override
  String? get photoURL => null;
}

class _FakeUserCredential extends Fake implements UserCredential {
  @override
  User? get user => _FakeUser();
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth({this.user, this.signOutError});

  User? user;
  final Object? signOutError;
  Completer<void>? signOutStarted;
  Completer<void>? signOutGate;

  @override
  User? get currentUser => user;

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    _log.add('auth.signIn');
    user = _FakeUser();
    return _FakeUserCredential();
  }

  @override
  Future<void> signOut() async {
    _log.add('auth.signOut');
    if (signOutError != null) throw signOutError!;
    user = null;
    signOutStarted?.complete();
    await signOutGate?.future;
  }
}

// ignore: avoid_implementing_value_types
class _FakeAccount extends Fake implements GoogleSignInAccount {
  @override
  String? get displayName => 'User';
  @override
  String? get photoUrl => null;
  @override
  GoogleSignInAuthentication get authentication => const GoogleSignInAuthentication(idToken: 'id-token');
}

class _FakeGoogleSignIn extends Fake implements GoogleSignIn {
  _FakeGoogleSignIn({this.initializeError});

  final Object? initializeError;
  Completer<void>? signOutStarted;
  Completer<void>? signOutGate;

  @override
  Future<void> initialize({String? clientId, String? serverClientId, String? nonce, String? hostedDomain}) async {
    if (initializeError != null) throw initializeError!;
  }

  @override
  Future<GoogleSignInAccount> authenticate({List<String> scopeHint = const <String>[]}) async => _FakeAccount();

  @override
  Future<void> signOut() async {
    signOutStarted?.complete();
    await signOutGate?.future;
  }
}

class _FakeMessaging extends Fake implements FirebaseMessaging {
  @override
  Future<String?> getAPNSToken() async => 'apns';

  @override
  Future<void> unsubscribeFromTopic(String topic) async => _log.add('fcm.unsubscribe $topic');

  @override
  Future<void> deleteToken() async => _log.add('fcm.deleteToken');
}

/// FCM without Google Play services: no call ever answers.
class _SilentMessaging extends Fake implements FirebaseMessaging {
  @override
  Future<String?> getAPNSToken() => Completer<String?>().future;

  @override
  Future<void> unsubscribeFromTopic(String topic) => Completer<void>().future;

  @override
  Future<void> deleteToken() => Completer<void>().future;
}

class _ThrowingAnalytics extends FakeAppAnalytics {
  _ThrowingAnalytics({this.failure, this.failIdentity = false});

  final Object? failure;
  final bool failIdentity;
  int userIdAttempts = 0;
  int propertyAttempts = 0;

  @override
  Future<void> track(AnalyticsEvent event) => Future<void>.error(failure ?? StateError('analytics unavailable'));

  @override
  Future<void> setUserId(String? userId) {
    userIdAttempts++;
    if (failIdentity) return Future<void>.error(StateError('analytics unavailable'));
    return super.setUserId(userId);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) {
    propertyAttempts++;
    if (failIdentity) return Future<void>.error(StateError('analytics unavailable'));
    return super.setUserProperty(name: name, value: value);
  }
}

class _ThrowingErrorReporter extends FakeErrorReporter {
  @override
  Future<void> clearUser() => Future<void>.error(StateError('monitoring unavailable'));
}

class _FailingTasteSignalStore extends TasteSignalStore {
  _FailingTasteSignalStore(super.settingsLocal);

  @override
  Future<void> clear({bool allowReseed = false}) => Future<void>.error(StateError('disk full'));
}

class _DelayedTasteSignalStore extends TasteSignalStore {
  _DelayedTasteSignalStore(super.settingsLocal);
  final started = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<void> clear({bool allowReseed = false}) async {
    await super.clear(allowReseed: allowReseed);
    started.complete();
    await gate.future;
  }
}

void main() {
  late _LoggingFirestore firestore;
  late SettingsLocalDataSource settings;
  late GoogleAuth auth;

  TestWidgetsFlutterBinding.ensureInitialized();

  for (final bool duringGoogleSignOut in <bool>[false, true]) {
    test(
      'Google rollback stops after a switch during ${duringGoogleSignOut ? 'SDK sign-out' : 'remote cleanup'}',
      () async {
        firestore.failReads = true;
        final firebase = _FakeAuth();
        final google = _FakeGoogleSignIn();
        final started = Completer<void>();
        final gate = Completer<void>();
        if (duringGoogleSignOut) {
          google.signOutStarted = started;
          google.signOutGate = gate;
        } else {
          firestore.loggedOutWriteStarted = started;
          firestore.loggedOutWriteGate = gate;
        }
        final analytics = FakeAppAnalytics();
        AnalyticsRuntime.instance = analytics;
        final pending = GoogleAuth(
          auth: firebase,
          googleSignIn: google,
          messaging: _FakeMessaging(),
        ).signInWithGoogle();
        final rejected = expectLater(pending, throwsStateError);
        await started.future;
        final replacement = profileUser(id: 'other');
        app_state.prismUser = replacement;
        firebase.user = _FakeUser(uid: 'other');
        gate.complete();
        await rejected;
        expect(_log, isNot(contains('auth.signOut')));
        expect(firebase.currentUser?.uid, 'other');
        expect(app_state.prismUser, same(replacement));
        expect(analytics.userIds, isEmpty);
        expect(analytics.events, isEmpty);
      },
    );
  }

  setUp(() async {
    _log.clear();
    AnalyticsRuntime.reset();
    await getIt.reset();
    firestore = _LoggingFirestore();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt
      ..registerSingleton<FirestoreClient>(firestore)
      ..registerSingleton<TasteSignalStore>(TasteSignalStore(settings))
      ..registerSingleton<FeedImpressionStore>(FeedImpressionStore(settings))
      ..registerSingleton<WallpaperHistoryStore>(WallpaperHistoryStore(settings))
      ..registerSingleton<RecentlyViewedStore>(RecentlyViewedStore(settings))
      ..registerSingleton<SyncedHistoryStore>(SyncedHistoryStore(settings, firestore, ownerId: () => 'u1'));
    auth = GoogleAuth(auth: _FakeAuth(), googleSignIn: _FakeGoogleSignIn(), messaging: _FakeMessaging());
  });

  test('Google rollback stops creator topic dispatch after the UID graph read returns', () async {
    app_state.prismUser = profileUser()..following = <String>['creator@example.com'];
    firestore.failReads = true;
    firestore.followingQueryStarted = Completer<void>();
    firestore.followingQueryGate = Completer<void>();
    final firebase = _FakeAuth();
    final pending = GoogleAuth(
      auth: firebase,
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
    ).signInWithGoogle();
    final rejected = expectLater(pending, throwsStateError);
    await firestore.followingQueryStarted!.future;
    final replacement = profileUser(id: 'other');
    app_state.prismUser = replacement;
    firebase.user = _FakeUser(uid: 'other');
    firestore.followingQueryGate!.complete();
    await rejected;
    expect(_log.where((call) => call.startsWith('fcm.unsubscribe posts_')), isEmpty);
    expect(_log, isNot(contains('auth.signOut')));
    expect(app_state.prismUser, same(replacement));
  });

  test('Google rollback stops sequential personalization cleanup when the owner changes', () async {
    firestore.failReads = true;
    final firebase = _FakeAuth();
    final taste = _DelayedTasteSignalStore(settings);
    await getIt.unregister<TasteSignalStore>();
    getIt.registerSingleton<TasteSignalStore>(taste);
    final pending = GoogleAuth(
      auth: firebase,
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
    ).signInWithGoogle();
    final rejected = expectLater(pending, throwsStateError);
    await taste.started.future;
    final replacement = profileUser(id: 'other');
    app_state.prismUser = replacement;
    firebase.user = _FakeUser(uid: 'other');
    final impressions = getIt<FeedImpressionStore>();
    final now = DateTime.now().toUtc();
    await impressions.recordShown(<String>['replacement-wall'], now);
    taste.gate.complete();
    await rejected;
    expect(impressions.recentShows(now), contains('replacement-wall'));
    expect(_log, isNot(contains('auth.signOut')));
    expect(app_state.prismUser, same(replacement));
  });

  test('Google rollback completion cannot publish guest over a replacement during Firebase sign-out', () async {
    firestore.failReads = true;
    final firebase = _FakeAuth()
      ..signOutStarted = Completer<void>()
      ..signOutGate = Completer<void>();
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final pending = GoogleAuth(
      auth: firebase,
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
    ).signInWithGoogle();
    final rejected = expectLater(pending, throwsStateError);
    await firebase.signOutStarted!.future;
    final replacement = profileUser(id: 'other');
    app_state.prismUser = replacement;
    firebase.user = _FakeUser(uid: 'other');
    firebase.signOutGate!.complete();
    await rejected;
    expect(app_state.prismUser, same(replacement));
    expect(firebase.currentUser?.uid, 'other');
    expect(analytics.userIds, isEmpty);
    expect(analytics.events, isEmpty);
  });

  tearDown(() async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    AnalyticsRuntime.reset();
    MonitoringRuntime.reset();
    await getIt.reset();
  });

  test('clears the Shortcuts favourites list so the next user does not inherit it', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PersistenceKeys.shortcutsFavourites: '[{"id":"one","url":"https://example.com/one.jpg"}]',
    });
    app_state.prismUser = profileUser();

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await auth.signOutGoogle();

    expect((await SharedPreferences.getInstance()).getString(PersistenceKeys.shortcutsFavourites), '[]');
  });

  test('clears the Shortcuts folders snapshot on iOS sign-out', () async {
    final List<String> cleared = <String>[];
    app_state.prismUser = profileUser();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    auth = GoogleAuth(
      auth: _FakeAuth(),
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
      clearShortcutsFolders: () async => cleared.add('folders'),
    );

    await auth.signOutGoogle();

    expect(cleared, <String>['folders']);
  });

  test('does not clear the Shortcuts folders snapshot on Android sign-out', () async {
    final List<String> cleared = <String>[];
    app_state.prismUser = profileUser();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    auth = GoogleAuth(
      auth: _FakeAuth(),
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
      clearShortcutsFolders: () async => cleared.add('folders'),
    );

    await auth.signOutGoogle();

    expect(cleared, isEmpty);
  });

  test('clears the iOS streak widget snapshot so the next user does not inherit it', () async {
    final _FakeWidgetApi widgets = _FakeWidgetApi();
    WidgetChannel.api = widgets;
    WidgetChannel.isSupportedPlatform = () => true;
    addTearDown(() {
      WidgetChannel.api = PrismWidgetHostApi();
      WidgetChannel.isSupportedPlatform = () => false;
      StreakWidgetSync.resetForTest();
    });
    app_state.prismUser = profileUser();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await auth.signOutGoogle();

    expect(widgets.snapshots, <StreakWidgetSnapshot?>[null]);
  });

  test('clears the Android streak widget snapshot so the next user does not inherit it', () async {
    final _FakeWidgetApi widgets = _FakeWidgetApi();
    WidgetChannel.api = widgets;
    WidgetChannel.isSupportedPlatform = () => true;
    addTearDown(() {
      WidgetChannel.api = PrismWidgetHostApi();
      WidgetChannel.isSupportedPlatform = () => false;
      StreakWidgetSync.resetForTest();
    });
    app_state.prismUser = profileUser();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await auth.signOutGoogle();

    expect(widgets.snapshots, <StreakWidgetSnapshot?>[null]);
  });

  test('a switch during Shortcuts cleanup cannot clear the replacement account widget', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    final widgets = _FakeWidgetApi();
    WidgetChannel.api = widgets;
    WidgetChannel.isSupportedPlatform = () => true;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      WidgetChannel.api = PrismWidgetHostApi();
      WidgetChannel.isSupportedPlatform = () => false;
      StreakWidgetSync.resetForTest();
    });
    app_state.prismUser = profileUser();
    final firebase = _FakeAuth(user: _FakeUser());
    final pending = GoogleAuth(
      auth: firebase,
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
      clearShortcutsFavourites: () async {
        started.complete();
        await gate.future;
      },
    ).signOutGoogle();
    await started.future;
    app_state.prismUser = profileUser(id: 'replacement');
    firebase.user = _FakeUser(uid: 'replacement');
    final snapshot = StreakWidgetSnapshot(count: 7, lastKeptDay: '2026-10-27', utcOffsetMinutes: 0, freezes: 0);
    await WidgetChannel.setStreak(snapshot);
    gate.complete();
    expect(await pending, isFalse);
    expect(widgets.snapshots, <StreakWidgetSnapshot?>[snapshot]);
    expect(firebase.currentUser?.uid, 'replacement');
    expect(_log, isNot(contains('auth.signOut')));
  });

  test('marks the user logged out and drops their topics before Firebase sign-out', () async {
    app_state.prismUser = profileUser()..following = <String>['creator@example.com'];

    await auth.signOutGoogle();

    final int signOutAt = _log.indexOf('auth.signOut');
    expect(signOutAt, isNonNegative);
    for (final String call in <String>[
      'firestore.update usersv2/u1 {loggedIn: false}',
      'fcm.unsubscribe u_u1',
      'fcm.unsubscribe u_u1_loc_v1',
      'fcm.unsubscribe user',
      'fcm.unsubscribe creator_posts',
    ]) {
      expect(_log.indexOf(call), allOf(isNonNegative, lessThan(signOutAt)), reason: call);
    }
    expect(_log.indexOf('fcm.deleteToken'), allOf(isNonNegative, lessThan(signOutAt)));
    expect(app_state.prismUser.id, isEmpty);
  });

  test('waits for the logged-out server write to finish before Firebase sign-out', () async {
    app_state.prismUser = profileUser();
    firestore.loggedOutWriteStarted = Completer<void>();
    firestore.loggedOutWriteGate = Completer<void>();

    final Future<bool> signOut = auth.signOutGoogle();
    await firestore.loggedOutWriteStarted!.future;
    expect(_log, isNot(contains('auth.signOut')));

    firestore.loggedOutWriteGate!.complete();
    expect(await signOut, isTrue);
    expect(_log.indexOf('auth.signOut'), greaterThan(_log.indexOf('firestore.update usersv2/u1 {loggedIn: false}')));
  });

  test('an offline logged-out write that never completes does not hang sign-out', () async {
    GoogleAuth.signOutStepTimeout = const Duration(milliseconds: 50);
    addTearDown(() => GoogleAuth.signOutStepTimeout = const Duration(seconds: 3));
    app_state.prismUser = profileUser();
    firestore.loggedOutWriteGate = Completer<void>(); // never completed, like an offline write

    expect(await auth.signOutGoogle().timeout(const Duration(seconds: 2)), isTrue);
    expect(_log, contains('auth.signOut'));
    expect(app_state.prismUser.id, isEmpty);
  });

  test('FCM calls that never answer do not hang sign-out', () async {
    GoogleAuth.signOutStepTimeout = const Duration(milliseconds: 50);
    addTearDown(() => GoogleAuth.signOutStepTimeout = const Duration(seconds: 3));
    app_state.prismUser = profileUser();
    final GoogleAuth silent = GoogleAuth(
      auth: _FakeAuth(),
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _SilentMessaging(),
    );

    expect(await silent.signOutGoogle().timeout(const Duration(seconds: 2)), isTrue);
    expect(_log, contains('auth.signOut'));
    expect(app_state.prismUser.id, isEmpty);
  });

  test('a failed logged-out write does not block sign-out', () async {
    app_state.prismUser = profileUser();
    getIt
      ..unregister<FirestoreClient>()
      ..registerSingleton<FirestoreClient>(_ThrowingFirestore());

    expect(await auth.signOutGoogle(), isTrue);
    expect(_log, contains('auth.signOut'));
  });

  test('an already deleted Firebase account still completes local sign-out', () async {
    app_state.prismUser = profileUser();
    final TasteSignalStore taste = getIt<TasteSignalStore>();
    final FeedImpressionStore impressions = getIt<FeedImpressionStore>();
    final DateTime now = DateTime.now().toUtc();
    await taste.record(TasteSignal(action: TasteAction.favourite, at: now, terms: const <String>['private']));
    await impressions.recordShown(<String>['private'], now);
    getIt
      ..unregister<FirestoreClient>()
      ..registerSingleton<FirestoreClient>(_ThrowingFirestore());

    expect(await auth.signOutGoogle(), isTrue);
    expect(_log, contains('auth.signOut'));
    expect(taste.read(), isEmpty);
    expect(impressions.recentShows(now), isEmpty);
  });

  test('a Google SDK initialization failure does not block Firebase sign-out', () async {
    app_state.prismUser = profileUser();
    auth = GoogleAuth(
      auth: _FakeAuth(),
      googleSignIn: _FakeGoogleSignIn(initializeError: StateError('offline')),
    );

    expect(await auth.signOutGoogle(), isTrue);
    expect(_log, contains('auth.signOut'));
  });

  test('sign-out cleans up the authenticated uid when app state is stale', () async {
    app_state.prismUser = profileUser(id: 'stale')..email = 'stale@example.com';
    auth = GoogleAuth(
      auth: _FakeAuth(user: _FakeUser(uid: 'current', email: null)),
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
    );
    firestore.docs['usersv2'] = <String, Map<String, dynamic>>{
      'current': <String, dynamic>{
        'email': 'current@example.com',
        'following': <String>['creator@example.com'],
      },
    };

    await auth.signOutGoogle();

    expect(_log, contains('firestore.update usersv2/current {loggedIn: false}'));
    expect(_log, isNot(contains('firestore.update usersv2/stale {loggedIn: false}')));
    expect(_log, contains('fcm.unsubscribe u_current'));
    expect(_log, contains('fcm.unsubscribe current'));
    expect(_log, contains('fcm.unsubscribe creator_posts'));
    expect(_log, isNot(contains('fcm.unsubscribe stale')));
  });

  test('reports Firebase sign-out failure after completing local cleanup', () async {
    app_state.prismUser = profileUser();
    auth = GoogleAuth(
      auth: _FakeAuth(user: _FakeUser(), signOutError: StateError('offline')),
      googleSignIn: _FakeGoogleSignIn(),
      messaging: _FakeMessaging(),
    );

    expect(await auth.signOutGoogle(), isFalse);
    expect(_log, contains('auth.signOut'));
    expect(app_state.prismUser.id, isEmpty);
  });

  test('clears on-device personalization so the next user starts fresh', () async {
    app_state.prismUser = profileUser();
    final TasteSignalStore taste = getIt<TasteSignalStore>();
    final FeedImpressionStore impressions = getIt<FeedImpressionStore>();
    final DateTime now = DateTime.now().toUtc();
    await taste.record(TasteSignal(action: TasteAction.favourite, at: now, terms: const <String>['anime']));
    await taste.markSeeded();
    await impressions.recordShown(<String>['seen'], now);
    await impressions.hide('hidden', now);

    await auth.signOutGoogle();

    expect(taste.read(), isEmpty);
    expect(taste.isSeeded, isFalse, reason: 'the next user seeds from their own favourites');
    expect(impressions.recentShows(now), isEmpty);
  });

  test('clears the applied-wallpaper history', () async {
    app_state.prismUser = profileUser();
    final WallpaperHistoryStore history = getIt<WallpaperHistoryStore>();
    await history.record(
      AppliedWallpaper(
        id: 'a',
        source: 'prism',
        thumbnailUrl: 'u',
        fullUrl: 'u',
        target: 'home',
        appliedAt: DateTime.now().toUtc(),
      ),
    );
    expect(history.items(), hasLength(1));

    await auth.signOutGoogle();

    expect(history.items(), isEmpty);
  });

  test('clears recently viewed and the local synced history, not the account copy', () async {
    app_state.prismUser = profileUser();
    final RecentlyViewedStore viewed = getIt<RecentlyViewedStore>();
    final SyncedHistoryStore synced = getIt<SyncedHistoryStore>();
    final HistoryWall wall = HistoryWall.tryCreate(
      id: 'a',
      source: WallpaperSource.wallhaven,
      thumbnailUrl: 'https://th.wallhaven.cc/small/ab/a.jpg',
      action: HistoryAction.set,
      at: DateTime.utc(2026, 10, 20, 12),
    )!;
    await viewed.record(wall);
    await settings.set(PersistenceKeys.syncedHistoryItems, jsonEncode(<Map<String, Object?>>[wall.toJson()]));
    expect(viewed.items(), hasLength(1));
    expect(synced.items(), hasLength(1));
    firestore.writes.clear();

    await auth.signOutGoogle();

    expect(viewed.items(), isEmpty);
    expect(synced.items(), isEmpty);
    expect(firestore.writes.where((write) => write.op == 'delete'), isEmpty);
  });

  test('clears feed impressions even when the taste store is not registered', () async {
    app_state.prismUser = profileUser();
    final FeedImpressionStore impressions = getIt<FeedImpressionStore>();
    final DateTime now = DateTime.now().toUtc();
    await impressions.recordShown(<String>['seen'], now);
    await getIt.unregister<TasteSignalStore>();

    await auth.signOutGoogle();

    expect(impressions.recentShows(now), isEmpty);
  });

  test('clears feed impressions when taste-store cleanup throws', () async {
    app_state.prismUser = profileUser();
    final FeedImpressionStore impressions = getIt<FeedImpressionStore>();
    final DateTime now = DateTime.now().toUtc();
    await impressions.recordShown(<String>['seen'], now);
    await getIt.unregister<TasteSignalStore>();
    getIt.registerSingleton<TasteSignalStore>(_FailingTasteSignalStore(settings));

    await auth.signOutGoogle();

    expect(impressions.recentShows(now), isEmpty);
  });

  test('analytics and monitoring cleanup errors do not interrupt sign-out cleanup', () async {
    app_state.prismUser = profileUser();
    final _ThrowingAnalytics analytics = _ThrowingAnalytics(failIdentity: true);
    AnalyticsRuntime.instance = analytics;
    MonitoringRuntime.reporter = _ThrowingErrorReporter();

    expect(await auth.signOutGoogle(), isTrue);

    expect(_log, contains('auth.signOut'));
    expect(app_state.prismUser.id, isEmpty);
    expect(analytics.userIdAttempts, 1);
    expect(analytics.propertyAttempts, 3);
  });

  test('a sign-in that fails after Firebase accepted the credential signs out again', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    firestore.failReads = true;
    AnalyticsRuntime.instance = _ThrowingAnalytics(failure: StateError('analytics unavailable'));

    await expectLater(
      auth.signInWithGoogle(),
      throwsA(isA<StateError>().having((StateError error) => error.message, 'message', 'offline')),
    );

    expect(_log.first, 'auth.signIn');
    expect(_log.last, 'auth.signOut');
    expect(_log, contains('firestore.update usersv2/u1 {loggedIn: false}'));
  });

  test('a cancellation-classified error after credential acceptance still rolls Firebase back', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    firestore.readError = const GoogleSignInException(code: GoogleSignInExceptionCode.canceled);

    expect(await auth.signInWithGoogle(), SignInOutcome.cancelled);

    expect(_log.last, 'auth.signOut');
    expect(_log, contains('firestore.update usersv2/u1 {loggedIn: false}'));
  });

  test('sign-out clears the first-wallpaper paywall flag, while a failed guest sign-in rollback keeps it', () async {
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    app_state.prismUser = profileUser();
    await FirstWallpaperPaywall.arm(settings);
    expect(await auth.signOutGoogle(), isTrue);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isFalse);

    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await FirstWallpaperPaywall.arm(settings);
    firestore.failReads = true;
    await expectLater(auth.signInWithGoogle(), throwsA(isA<StateError>()));
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);
  });

  test('sign-out resets the first 48 hours ritual, while a failed guest sign-in rollback keeps it', () async {
    First48hRitualConfig.enabledOverride = true;
    addTearDown(First48hRitualConfig.resetOverrides);
    final First48hRitualStore store = First48hRitualStore(settings);
    final First48hRitualCubit ritual = First48hRitualCubit(store, _FakeDropProvider());
    addTearDown(ritual.close);
    getIt.registerSingleton<First48hRitualCubit>(ritual);
    app_state.prismUser = profileUser();
    await ritual.startRitual();
    expect(store.read().stage, RitualStage.quizInProgress);
    expect(await auth.signOutGoogle(), isTrue);
    expect(ritual.state, First48hRitualState.initial());
    expect(store.read(), First48hRitualState.initial());

    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await ritual.startRitual();
    firestore.failReads = true;
    await expectLater(auth.signInWithGoogle(), throwsA(isA<StateError>()));
    expect(ritual.state.stage, RitualStage.quizInProgress);
  });
}

class _FakeDropProvider extends Fake implements RitualDropCandidateProvider {}

class _ThrowingFirestore extends Fake implements FirestoreClient {
  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) =>
      Future<void>.error(StateError('permission-denied'));
}

class _FakeWidgetApi implements PrismWidgetHostApi {
  final List<StreakWidgetSnapshot?> snapshots = <StreakWidgetSnapshot?>[];

  @override
  Future<void> setStreakSnapshot(StreakWidgetSnapshot? snapshot) async => snapshots.add(snapshot);

  @override
  Future<void> reloadWallOfTheDay() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
