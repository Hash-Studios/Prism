import 'dart:async';

import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/core/account/delete_account_service.dart';
import 'package:Prism/core/account/reauth_cancelled.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';
import '../../support/test_firebase_auth.dart';

class _ProviderInfo extends Fake implements UserInfo {
  _ProviderInfo(this.providerId);

  @override
  final String providerId;
}

class _User extends Fake implements User {
  _User(this.providerIds);

  final List<String> providerIds;

  @override
  List<UserInfo> get providerData => <UserInfo>[for (final String id in providerIds) _ProviderInfo(id)];
}

void main() {
  late List<String> calls;

  DeleteAccountService build({Future<void> Function()? reauthenticate, Future<void> Function()? deleteOnServer}) {
    return DeleteAccountService(
      reauthenticate: reauthenticate ?? () async => calls.add('reauth'),
      deleteOnServer: deleteOnServer ?? () async => calls.add('server'),
      signOut: () async {
        calls.add('signOut');
        return true;
      },
      clearLocalData: (String userId) async => calls.add('clear:$userId'),
    );
  }

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await TestFirebaseAuth.instance.install('user-1');
    calls = <String>[];
    app_state.prismUser = profileUser(id: 'user-1');
  });

  for (final state in <String>['empty', 'signed out', 'auth missing', 'wrong uid']) {
    test('does not start deletion when $state', () async {
      if (state == 'empty') app_state.prismUser.id = '';
      if (state == 'signed out') app_state.prismUser.loggedIn = false;
      if (state == 'auth missing') TestFirebaseAuth.instance.uid = null;
      if (state == 'wrong uid') TestFirebaseAuth.instance.uid = 'other';

      await build().deleteAccount();

      expect(calls, isEmpty);
    });
  }

  test('does not delete a different account after reauthentication', () async {
    await build(
      reauthenticate: () async {
        TestFirebaseAuth.instance.uid = 'other';
      },
    ).deleteAccount();

    expect(calls, isEmpty);
  });

  test('re-authenticates, deletes on the server, signs out, then clears this device', () async {
    await build().deleteAccount();

    expect(calls, <String>['reauth', 'server', 'signOut', 'clear:user-1']);
  });

  test('a cancelled re-authentication stops before the server and leaves local data alone', () async {
    final service = build(
      reauthenticate: () async => throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
    );

    await expectLater(service.deleteAccount(), throwsA(isA<GoogleSignInException>()));

    expect(calls, isEmpty);
  });

  test('a server failure keeps the local data', () async {
    final service = build(deleteOnServer: () async => throw StateError('server down'));

    await expectLater(service.deleteAccount(), throwsStateError);

    expect(calls, <String>['reauth']);
  });

  test('another account that signed in during the deletion stays signed in', () async {
    await build(
      deleteOnServer: () async {
        calls.add('server');
        TestFirebaseAuth.instance.uid = 'user-2';
        app_state.prismUser = profileUser(id: 'user-2');
      },
    ).deleteAccount(expectedUserId: 'user-1');

    expect(calls, <String>['reauth', 'server', 'clear:user-1']);
  });

  test('a user who logged out during the deletion is not signed out a second time', () async {
    await build(
      deleteOnServer: () async {
        calls.add('server');
        TestFirebaseAuth.instance.uid = null;
        app_state.prismUser = profileUser(id: '', loggedIn: false);
      },
    ).deleteAccount(expectedUserId: 'user-1');

    expect(calls, <String>['reauth', 'server', 'clear:user-1']);
  });

  test('a cleanup that fails on this device still counts as a deleted account', () async {
    final service = DeleteAccountService(
      reauthenticate: () async {},
      deleteOnServer: () async {},
      signOut: () async => throw StateError('sign-out failed'),
      clearLocalData: (String userId) async => calls.add('clear:$userId'),
    );

    expect(await service.deleteAccount(), isTrue);
    expect(calls, <String>['clear:user-1']);
  });

  for (final loggedOut in <bool>[true, false]) {
    test(
      'the onboarding state is ${loggedOut ? 'kept for a guest who logged out' : 'reset'} after a deletion',
      () async {
        final settings = SettingsLocalDataSource(InMemoryLocalStore());
        await settings.set(OnboardingV2Keys.onboardedNew, true);
        getIt
          ..registerSingleton<SettingsLocalDataSource>(settings)
          ..registerSingleton<SessionLocalDataSource>(SessionLocalDataSource(InMemoryLocalStore()));
        addTearDown(getIt.reset);
        final service = DeleteAccountService(
          reauthenticate: () async {},
          deleteOnServer: () async {
            if (loggedOut) app_state.prismUser = profileUser(id: '', loggedIn: false);
          },
          signOut: () async {
            app_state.prismUser = profileUser(id: '', loggedIn: false);
            return true;
          },
        );

        expect(await service.deleteAccount(), isTrue);
        expect(settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false), loggedOut);
      },
    );
  }

  test('a second deletion does not start while the first one runs, and a retry after a failure does', () async {
    final Completer<void> server = Completer<void>();
    final service = build(
      deleteOnServer: () {
        calls.add('server');
        return server.future;
      },
    );
    final Future<void> first = expectLater(service.deleteAccount(), throwsStateError);

    expect(await service.deleteAccount(), isFalse);
    expect(calls, <String>['reauth', 'server']);

    server.completeError(StateError('server down'));
    await first;
    await expectLater(service.deleteAccount(), throwsStateError);
    expect(calls, <String>['reauth', 'server', 'reauth', 'server']);
  });

  test('the server call may run as long as a batch delete needs', () {
    expect(DeleteAccountService.serverTimeout, const Duration(seconds: 300));
  });

  group('isReauthCancelled', () {
    test('is true for a closed Google or Apple prompt', () {
      expect(isReauthCancelled(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled)), isTrue);
      expect(
        isReauthCancelled(
          const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.canceled, message: ''),
        ),
        isTrue,
      );
    });

    test('is false for real failures', () {
      expect(isReauthCancelled(const GoogleSignInException(code: GoogleSignInExceptionCode.unknownError)), isFalse);
      expect(
        isReauthCancelled(
          const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.failed, message: ''),
        ),
        isFalse,
      );
      expect(isReauthCancelled(StateError('no token')), isFalse);
    });
  });

  test('reads the sign-in providers only after Firebase startup restores the user', () async {
    final Completer<bool> ready = Completer<bool>();
    User? restored;
    final Future<Set<String>> providers = DeleteAccountService.signedInProviderIds(
      firebaseReady: () => ready.future,
      currentUser: () => restored,
    );

    restored = _User(<String>['apple.com']);
    ready.complete(true);

    expect(await providers, <String>{'apple.com'});
  });

  test('a Firebase startup that never finishes stops before any reauthentication', () async {
    await expectLater(
      DeleteAccountService.signedInProviderIds(firebaseReady: () async => false, currentUser: () => null),
      throwsA(isA<FirebaseUnavailableException>()),
    );
  });
}
