// Device QA entry point for sign-in: the real app and its real sign-in code, with fake Google, Apple and Firebase Auth
// plugins. No account is used. A small QA menu picks the case, then hides. Relaunch the app between cases.
// Run: fvm flutter build ios --debug --simulator -t test/qa_render/sign_in_device_main.dart
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member
import 'dart:async';

import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/startup/session_ended_navigation.dart';
import 'package:Prism/core/startup/session_ended_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/main.dart' as prism;
import 'package:auto_route/auto_route.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';

import '../support/fake_firestore_client.dart';

class _Auth extends FirebaseAuthPlatform {
  UserPlatform? _user;

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;
  @override
  FirebaseAuthPlatform setInitialValues({InternalUserDetails? currentUser, String? languageCode}) => this;
  @override
  UserPlatform? get currentUser => _user;
  @override
  Stream<UserPlatform?> authStateChanges() => Stream<UserPlatform?>.value(_user);
  @override
  Stream<UserPlatform?> idTokenChanges() => Stream<UserPlatform?>.value(_user);
  @override
  Stream<UserPlatform?> userChanges() => Stream<UserPlatform?>.value(_user);
  @override
  Future<UserCredentialPlatform> signInWithCredential(AuthCredential credential) async =>
      _Credential(auth: this, user: _user = _User(this));
  @override
  Future<UserCredentialPlatform> signInWithProvider(AuthProvider provider) async =>
      throw FirebaseAuthException(code: 'internal-error');
  @override
  Future<void> signOut() async => _user = null;
}

class _Credential extends UserCredentialPlatform {
  _Credential({required super.auth, super.user});
}

class _User extends UserPlatform {
  _User(FirebaseAuthPlatform auth)
    : super(
        auth,
        _MultiFactor(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(
            uid: 'qa-user',
            email: 'mira@example.com',
            displayName: 'Mira',
            isAnonymous: false,
            isEmailVerified: true,
          ),
          providerData: const <Map<Object?, Object?>?>[],
        ),
      );

  @override
  Future<void> updateProfile(Map<String, String?> profile) async {}
}

class _MultiFactor extends MultiFactorPlatform {
  _MultiFactor(super.auth);
}

class _Google extends GoogleSignInPlatform {
  bool hasAccount = true;

  @override
  Future<void> init(InitParameters params) async {}
  @override
  bool supportsAuthenticate() => true;
  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async => hasAccount
      ? const AuthenticationResults(
          user: GoogleSignInUserData(email: 'mira@example.com', id: 'qa', displayName: 'Mira'),
          authenticationTokens: AuthenticationTokenData(idToken: 'qa-token'),
        )
      : throw const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description: 'No credential available: No credentials available on this device.',
        );
  @override
  Future<void> signOut(SignOutParams params) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineApple extends SignInWithApplePlatform {
  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) async => throw const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.unknown, message: '');
}

final _Google _google = _Google();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FirebaseAuthPlatform.instance = _Auth();
  GoogleSignInPlatform.instance = _google;
  SignInWithApplePlatform.instance = _OfflineApple();
  unawaited(prism.main());
  Timer.periodic(const Duration(seconds: 1), (Timer timer) {
    final BuildContext? context = PaywallOrchestrator.instance.navigatorContext?.call();
    final OverlayState? overlay = context == null ? null : Navigator.of(context).overlay;
    if (overlay == null) return;
    timer.cancel();
    _showMenu(overlay);
  });
}

BuildContext get _root => PaywallOrchestrator.instance.navigatorContext!()!;

void _showMenu(OverlayState overlay) {
  late final OverlayEntry entry;
  Widget button(String label, void Function() run) => FilledButton(
    onPressed: () {
      entry.remove();
      run();
    },
    child: Text(label),
  );
  entry = OverlayEntry(
    builder: (_) => Positioned(
      top: 120,
      left: 40,
      right: 40,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: <Widget>[
            button('QA save', _save),
            button('QA apple offline', () {}),
            button('QA no google account', () {
              debugDefaultTargetPlatformOverride = TargetPlatform.android;
              _google.hasAccount = false;
            }),
            button('QA username fails', () {
              UsernameService.instance = UsernameService(request: (_) async => throw StateError('offline'));
              getIt.unregister<FirestoreClient>();
              getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
            }),
            button('QA session ended', () => unawaited(_sessionEnded())),
            button('QA android sheet', () {
              debugDefaultTargetPlatformOverride = TargetPlatform.android;
              unawaited(googleSignInPopUp(_root, () {}, triggerSource: 'qa'));
            }),
          ],
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

/// The real Save button over a real public wall, as a guest.
void _save() => unawaited(
  Navigator.of(_root).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.network(_wall, fit: BoxFit.cover),
            const Align(
              alignment: Alignment(0, 0.85),
              child: DownloadButton(
                link: _wall,
                contentId: 'qa-wall',
                wallpaperSource: WallpaperSource.prism,
                primary: true,
                label: 'Save',
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

const String _wall =
    'https://img.prismwalls.com/previews/17178b61fa1febf9269a5ebab8fbffd627e0ba2211edc7262516d990e60f089a.img';

Future<void> _sessionEnded() async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  app_state.prismUser = createGuestPrismUser()..loggedIn = true;
  await handleSessionEndedNavigation(
    router: _root.router.root,
    signOut: () async {
      app_state.prismUser = createGuestPrismUser();
      return true;
    },
    isMounted: () => true,
    // On master this parameter is called showGuestPrompt.
    showSessionEndedPrompt: () => showSessionEndedSheet(_root, onSignedIn: () {}),
  );
}
