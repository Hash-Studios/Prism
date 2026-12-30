// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/auth/post_sign_in.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/notifications/fcm_token_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_app_analytics.dart';
import '../support/fake_firestore_client.dart';
import '../support/in_memory_local_store.dart';
import '../support/profile_user_fixture.dart';

class _User extends Fake implements User {
  _User({required this.isAnonymous});

  @override
  final bool isAnonymous;
  @override
  String get uid => isAnonymous ? 'phone' : 'u1';
  @override
  String? get email => null;
  @override
  String? get displayName => null;
  @override
  String? get photoURL => null;
}

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);
  @override
  final User user;
}

class _Auth extends Fake implements FirebaseAuth {
  User? user;
  Object? error;
  Completer<void>? gate;
  int attempts = 0;

  @override
  User? get currentUser => user;

  @override
  Future<UserCredential> signInAnonymously() async {
    attempts++;
    await gate?.future;
    if (error case final Object error?) throw error;
    return _Credential(user = _User(isAnonymous: true));
  }

  @override
  Future<void> signOut() async => user = null;
}

class _Messaging extends Fake implements FirebaseMessaging {
  final List<String> topics = <String>[];
  @override
  Future<String?> getAPNSToken() async => null;
  @override
  Future<String?> getToken({String? vapidKey, String? serviceWorkerScriptPath}) async => null;
  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();
  @override
  Future<void> subscribeToTopic(String topic) async => topics.add(topic);
  @override
  Future<void> unsubscribeFromTopic(String topic) async {}
}

class _Firestore extends FakeFirestoreClient {
  Object? readError;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
  }) async {
    if (readError case final Object error?) throw error;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel purchases = MethodChannel('purchases_flutter');
  late _Auth auth;
  late _Firestore firestore;
  late _Messaging messaging;
  late FakeAppAnalytics analytics;
  late int usernameClaims;

  Map<String, dynamic>? stored() => firestore.docs[FirebaseCollections.usersV2]?['phone'];
  List<Object?> results() => <Object?>[
    for (final event in analytics.events)
      if (event.eventName == 'nameless_session') event.toWireParameters()['result'],
  ];

  setUp(() async {
    await getIt.reset();
    app_state.prismUser = createGuestPrismUser();
    AnalyticsRuntime.instance = analytics = FakeAppAnalytics();
    firestore = _Firestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    usernameClaims = 0;
    UsernameService.instance = UsernameService(
      request: (data) async {
        usernameClaims++;
        return <String, Object?>{'username': data['username']};
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      purchases,
      (_) async => null,
    );
    NamelessSession.reset();
    NamelessSession.authOverride = auth = _Auth();
    NamelessSession.messagingOverride = messaging = _Messaging();
  });

  tearDown(() async {
    await waitForSignInBootstraps();
    await FcmTokenService.instance.cancelAndWait();
    NamelessSession.reset();
    app_state.prismUser = createGuestPrismUser();
    UsernameService.instance = UsernameService();
    AnalyticsRuntime.reset();
    await getIt.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchases, null);
  });

  test('makes a session that has nothing other people can see', () async {
    expect(await NamelessSession.ensure(source: 'test'), isTrue);

    expect(app_state.prismUser.id, 'phone');
    expect(app_state.prismUser.loggedIn, isTrue);
    expect(app_state.prismUser.nameless, isTrue);
    expect(app_state.prismUser.hasAccount, isFalse);
    expect(stored(), containsPair('nameless', true));
    // firestore.rules refuses the create when one of these is there.
    expect(
      stored()!.keys,
      isNot(
        anyElement(
          isIn(<String>['name', 'username', 'usernameCandidate', 'profilePhoto', 'coverPhoto', 'bio', 'links']),
        ),
      ),
    );
    expect(stored(), containsPair('email', ''));
    expect(usernameClaims, 0);
    expect(messaging.topics, isEmpty);
    expect(analytics.userProperties.lastWhere((entry) => entry.key == 'logged_in').value, '0');
    expect(results(), <String>['success']);
  });

  test('a stored nameless record gives empty names, not the text "null"', () async {
    auth.user = _User(isAnonymous: true);
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'phone': <String, dynamic>{'id': 'phone', 'nameless': true, 'coins': 40},
    };

    expect(await NamelessSession.ensure(source: 'test'), isTrue);

    expect(auth.attempts, 0, reason: 'The account from before is used again');
    final PrismUsersV2 user = app_state.prismUser;
    expect(<String>[user.name, user.username, user.email, user.profilePhoto], everyElement(''));
    expect(user.coins, 40);
    expect(user.nameless, isTrue);
  });

  test('stops asking once Firebase says the provider is off, and stays a guest', () async {
    auth.error = FirebaseAuthException(code: 'admin-restricted-operation');

    expect(await NamelessSession.ensure(source: 'test'), isFalse);
    expect(NamelessSession.canStart, isFalse);
    expect(await NamelessSession.ensure(source: 'test'), isFalse);

    expect(auth.attempts, 1);
    expect(app_state.prismUser.loggedIn, isFalse);
    expect(results(), <String>['unavailable']);
  });

  test('a build without the switch never asks Firebase', () async {
    NamelessSession.authOverride = null;
    expect(NamelessSession.canStart, isFalse);
    expect(await NamelessSession.ensure(source: 'test'), isFalse);
    expect(auth.attempts, 0);
    expect(results(), isEmpty);
  });

  test('two calls share one attempt', () async {
    auth.gate = Completer<void>();
    final Future<List<bool>> both = Future.wait(<Future<bool>>[
      NamelessSession.ensure(source: 'a'),
      NamelessSession.ensure(source: 'b'),
    ]);
    auth.gate!.complete();
    expect(await both, <bool>[true, true]);
    expect(auth.attempts, 1);
  });

  test('a failed record leaves a guest, and the next try finishes the same account', () async {
    firestore.readError = StateError('offline');
    expect(await NamelessSession.ensure(source: 'test'), isFalse);
    expect(app_state.prismUser.loggedIn, isFalse);
    expect(app_state.prismUser.id, isEmpty);

    firestore.readError = null;
    expect(await NamelessSession.ensure(source: 'test'), isTrue);
    expect(auth.attempts, 1);
    expect(app_state.prismUser.id, 'phone');
    expect(results(), <String>['failure', 'success']);
  });

  test('never replaces a real account', () async {
    app_state.prismUser = profileUser();
    expect(await NamelessSession.ensure(source: 'test'), isTrue);

    app_state.prismUser = createGuestPrismUser();
    auth.user = _User(isAnonymous: false);
    expect(await NamelessSession.ensure(source: 'test'), isFalse);
    expect(auth.attempts, 0);
  });

  test('a profile stored by an older version is a real account', () {
    final Map<String, dynamic> json = profileUser().toJson()..remove('nameless');
    expect(PrismUsersV2.fromJson(json).hasAccount, isTrue);
  });

  test('an anonymous sign-in that ends after the time limit never replaces a real account', () {
    fakeAsync((async) {
      auth.gate = Completer<void>();
      bool? made;
      unawaited(NamelessSession.ensure(source: 'test').then((bool value) => made = value));
      async.elapse(const Duration(seconds: 11));
      expect(made, isFalse);

      // The person signs in with Google, and then Firebase finishes the old call.
      auth.user = _User(isAnonymous: false);
      app_state.prismUser = profileUser();
      auth.gate!.complete();
      async.flushMicrotasks();

      expect(auth.user?.isAnonymous, isNot(isTrue));
      expect(app_state.prismUser.hasAccount, isTrue);
    });
  });

  test('a late anonymous sign-in stays for a guest, and the next try uses it', () {
    fakeAsync((async) {
      auth.gate = Completer<void>();
      unawaited(NamelessSession.ensure(source: 'test'));
      async.elapse(const Duration(seconds: 11));
      auth.gate!.complete();
      async.flushMicrotasks();

      expect(auth.user?.isAnonymous, isTrue);
    });
  });

  test('a try after the time limit waits for the same request, so there is never a second account', () {
    // The setup after the request starts background work, which must not live in the fake clock.
    firestore.readError = StateError('offline');
    fakeAsync((async) {
      auth.gate = Completer<void>();
      unawaited(NamelessSession.ensure(source: 'test'));
      async.elapse(const Duration(seconds: 11));

      bool? made;
      unawaited(NamelessSession.ensure(source: 'test').then((bool value) => made = value));
      async.flushMicrotasks();
      expect(auth.attempts, 1);

      auth.gate!.complete();
      async.elapse(const Duration(seconds: 1));
      expect(made, isFalse);
      expect(auth.user?.uid, 'phone');
      expect(auth.attempts, 1);
    });
  });

  test('a request that failed after the time limit does not block the next try', () {
    firestore.readError = StateError('offline');
    fakeAsync((async) {
      auth
        ..gate = Completer<void>()
        ..error = FirebaseAuthException(code: 'network-request-failed');
      unawaited(NamelessSession.ensure(source: 'test'));
      async.elapse(const Duration(seconds: 11));
      auth.gate!.complete();
      async.flushMicrotasks();

      auth.error = null;
      unawaited(NamelessSession.ensure(source: 'test'));
      async.elapse(const Duration(seconds: 1));
      expect(auth.attempts, 2);
      expect(auth.user?.uid, 'phone');
    });
  });

  test('no attempt starts while a real sign-in runs, so that sign-in stays the current one', () async {
    late SignInSession signIn;
    late bool made;
    await NamelessSession.holdFor(() async {
      signIn = SignInSession();
      made = await NamelessSession.ensure(source: 'test');
    });

    expect(made, isFalse);
    expect(auth.attempts, 0);
    expect(signIn.isCurrent, isTrue);
    expect(await NamelessSession.ensure(source: 'test'), isTrue, reason: 'It starts again after the sign-in');
  });

  test('a real sign-in also waits for an attempt that another caller starts after the first one', () async {
    app_state.prismUser = createGuestPrismUser();
    auth
      ..user = null
      ..error = FirebaseAuthException(code: 'network-request-failed');
    final Completer<void> first = auth.gate = Completer<void>();
    final Completer<void> second = Completer<void>();
    unawaited(
      NamelessSession.ensure(source: 'test').then<bool>((_) {
        auth.gate = second;
        return NamelessSession.ensure(source: 'test');
      }),
    );
    bool? quiet;
    final Future<void> held = NamelessSession.holdFor(() async {
      quiet = NamelessSession.pending == null;
    });
    first.complete();
    await pumpEventQueue();
    second.complete();
    await held;

    expect(quiet, isTrue);
  });
}
