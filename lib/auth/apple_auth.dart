import 'dart:convert';
import 'dart:math';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/auth/post_sign_in.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/state/auth_runtime.dart';
import 'package:Prism/logger/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

class AppleAuth {
  AppleAuth({FirebaseAuth? auth, GoogleAuth? googleAuth, Future<bool> Function()? firebaseReady})
    : _authOverride = auth,
      _googleAuth = googleAuth,
      _firebaseReady = firebaseReady ?? FirebaseInit.defaultAppReady;

  final FirebaseAuth? _authOverride;
  FirebaseAuth? _resolvedAuth;
  final Future<bool> Function() _firebaseReady;
  final GoogleAuth? _googleAuth;

  Future<void> _requireAuth() async {
    if (_authOverride != null || _resolvedAuth != null) return;
    if (!await _firebaseReady()) throw const FirebaseUnavailableException();
    _resolvedAuth = FirebaseAuth.instance;
  }

  FirebaseAuth get _auth {
    final FirebaseAuth? resolved = _authOverride ?? _resolvedAuth;
    if (resolved == null) throw const FirebaseUnavailableException();
    return resolved;
  }

  String _generateNonce([int length = 32]) {
    const charset = '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(length, (_) => charset[random.nextInt(charset.length)]).join();
  }

  String _sha256ofString(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  Future<SignInOutcome> signInWithApple() => NamelessSession.holdFor(_signInWithApple);

  Future<SignInOutcome> _signInWithApple() async {
    logger.i('signInWithApple start', tag: 'AppleAuth');
    final SignInSession session = SignInSession();
    await _requireAuth();
    session.bindAuthenticatedUid(() => _auth.currentUser?.uid);
    bool firebaseSignedIn = false;
    try {
      final rawNonce = _generateNonce();
      final nonce = _sha256ofString(rawNonce);

      final appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
        nonce: nonce,
      );
      session.requireCurrent();

      // The Apple-specific credential; the generic OAuthProvider('apple.com') path fails on iOS with invalid-credential.
      final oauthCredential = AppleAuthProvider.credentialWithIDToken(
        appleCredential.identityToken!,
        rawNonce,
        AppleFullPersonName(givenName: appleCredential.givenName, familyName: appleCredential.familyName),
      );

      final UserCredential authResult = await _auth.signInWithCredential(oauthCredential);
      firebaseSignedIn = true;
      final User? user = authResult.user;

      if (user == null) {
        throw Exception('Apple sign-in returned null user');
      }
      session.acceptCredential(user);

      // Apple only provides the name on the very first sign-in.
      final String displayName = (appleCredential.givenName ?? '').isNotEmpty
          ? '${appleCredential.givenName} ${appleCredential.familyName ?? ''}'.trim()
          : user.displayName ?? user.email?.split('@')[0] ?? 'Prism User';

      if ((appleCredential.givenName ?? '').isNotEmpty && user.displayName == null) {
        await user.updateDisplayName(displayName);
        session.requireCurrent();
      }

      final String email = appleCredential.email ?? user.email ?? '';
      final String photoURL = user.photoURL ?? app_state.defaultProfilePhotoUrl;

      await completeSignIn(
        user: user,
        displayName: displayName,
        email: email,
        photoUrl: photoURL,
        sourceTagPrefix: 'apple_auth.signin',
        session: session,
      );
      session.requireCurrent();
      await analytics.track(
        const AuthLoginResultEvent(
          method: AuthMethodValue.apple,
          result: EventResultValue.success,
          sourceContext: 'apple_auth',
        ),
      );
      session.requireCurrent();
      return SignInOutcome.signedIn;
    } on SignInWithAppleAuthorizationException catch (e) {
      if (firebaseSignedIn) {
        await _rollbackFirebaseSignIn(session);
      }
      if (e.code == AuthorizationErrorCode.canceled) {
        if (session.isCurrent) {
          await _trackSignInResult(
            const AuthLoginResultEvent(
              method: AuthMethodValue.apple,
              result: EventResultValue.cancelled,
              reason: AnalyticsReasonValue.userCancelled,
              sourceContext: 'apple_auth',
            ),
          );
        }
        logger.i('signInWithApple canceled by user', tag: 'AppleAuth');
        return SignInOutcome.cancelled;
      }
      if (session.isCurrent) {
        await _trackSignInResult(
          const AuthLoginResultEvent(
            method: AuthMethodValue.apple,
            result: EventResultValue.failure,
            reason: AnalyticsReasonValue.error,
            sourceContext: 'apple_auth',
          ),
        );
      }
      logger.e('signInWithApple authorization failed', tag: 'AppleAuth', error: e);
      rethrow;
    } catch (e, st) {
      if (firebaseSignedIn) {
        await _rollbackFirebaseSignIn(session);
      }
      if (session.isCurrent) {
        await _trackSignInResult(
          const AuthLoginResultEvent(
            method: AuthMethodValue.apple,
            result: EventResultValue.failure,
            reason: AnalyticsReasonValue.error,
            sourceContext: 'apple_auth',
          ),
        );
      }
      logger.e('signInWithApple failed', tag: 'AppleAuth', error: e, stackTrace: st);
      rethrow;
    }
  }

  Future<void> _rollbackFirebaseSignIn(SignInSession session) async {
    try {
      await (_googleAuth ?? globalGoogleAuth).signOutGoogle(session: session);
    } catch (error, stackTrace) {
      logger.w('Failed to roll back Apple Firebase sign-in.', tag: 'AppleAuth', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _trackSignInResult(AuthLoginResultEvent event) async {
    try {
      await analytics.track(event);
    } catch (error, stackTrace) {
      logger.w('Failed to track Apple sign-in result.', tag: 'AppleAuth', error: error, stackTrace: stackTrace);
    }
  }

  /// Re-authenticates with a fresh Apple credential, then revokes the Sign in
  /// with Apple authorization. Required by Apple before account deletion
  /// (HIG: apps must let users revoke "Sign in with Apple" on deletion).
  Future<void> reauthenticateCurrentUser() async {
    final SignInSession session = SignInSession();
    await _requireAuth();
    session.bindAuthenticatedUid(() => _auth.currentUser?.uid);
    final rawNonce = _generateNonce();
    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: [AppleIDAuthorizationScopes.email],
      nonce: _sha256ofString(rawNonce),
    );
    session.requireCurrent();
    final oauthCredential = AppleAuthProvider.credentialWithIDToken(
      credential.identityToken!,
      rawNonce,
      AppleFullPersonName(),
    );
    await _auth.currentUser!.reauthenticateWithCredential(oauthCredential);
    session.requireCurrent();
    if (credential.authorizationCode.isNotEmpty) {
      await _auth.revokeTokenWithAuthorizationCode(credential.authorizationCode);
      session.requireCurrent();
    }
  }
}
