// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';

class TestFirebaseAuth extends FirebaseAuthPlatform {
  static final TestFirebaseAuth instance = TestFirebaseAuth();
  final StreamController<UserPlatform?> _changes = StreamController<UserPlatform?>.broadcast(sync: true);
  String? uid;
  bool anonymous = false;
  List<String> providerIds = const <String>[];

  /// When the account was made. Null, as after every [install], is an unknown age.
  DateTime? createdAt;
  Completer<void>? restoration;

  Future<void> install(String? userId) async {
    FirebaseAuthPlatform.instance = this;
    if (Firebase.apps.isEmpty) {
      setupFirebaseCoreMocks();
      await Firebase.initializeApp();
    }
    uid = userId;
    anonymous = false;
    providerIds = const <String>[];
    createdAt = null;
    restoration = null;
  }

  void emit(String? userId) {
    uid = userId;
    _changes.add(currentUser);
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({InternalUserDetails? currentUser, String? languageCode}) => this;

  @override
  UserPlatform? get currentUser => uid == null
      ? null
      : _TestUser(
          this,
          _TestMultiFactor(this),
          InternalUserDetails(
            userInfo: InternalUserInfo(
              uid: uid!,
              isAnonymous: anonymous,
              isEmailVerified: true,
              creationTimestamp: createdAt?.millisecondsSinceEpoch,
            ),
            providerData: <Map<Object?, Object?>?>[
              for (final String id in providerIds)
                <Object?, Object?>{'providerId': id, 'uid': uid, 'isAnonymous': false, 'isEmailVerified': true},
            ],
          ),
        );

  @override
  Stream<UserPlatform?> authStateChanges() async* {
    await restoration?.future;
    yield currentUser;
    yield* _changes.stream;
  }
}

class _TestMultiFactor extends MultiFactorPlatform {
  _TestMultiFactor(super.auth);
}

class _TestUser extends UserPlatform {
  _TestUser(super.auth, super.multiFactor, super.userData);
}
