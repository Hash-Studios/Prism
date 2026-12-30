import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/post_sign_in.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/env/env.dart';
import 'package:Prism/logger/logger.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Makes the account that the person never sees (Firebase anonymous sign-in), so Prism works with no sign-in. Signing
/// in with Google or Apple comes later, for the things in `docs/features/nameless-accounts.md`.
///
/// `Env.namelessSession` turns it on for a build, and the Anonymous provider in Firebase for everyone. While one of
/// them is off, [ensure] answers false and the app asks people to sign in, as before.
// ignore: avoid_classes_with_only_static_members
abstract final class NamelessSession {
  static const Duration _limit = Duration(seconds: 10);
  static const Set<String> _turnedOffCodes = <String>{'operation-not-allowed', 'admin-restricted-operation'};

  static Future<bool>? _inFlight;

  /// The request to Firebase, which can outlive the attempt that made it. A second request beside it would make a second
  /// account, and the slower one would replace the account that the app already uses. So the next try waits for this one.
  static Future<UserCredential>? _request;
  static bool _turnedOff = false;
  static int _realSignIns = 0;

  @visibleForTesting
  static FirebaseAuth? authOverride;

  @visibleForTesting
  static FirebaseMessaging? messagingOverride;

  /// Replaces the whole attempt.
  @visibleForTesting
  static Future<bool> Function()? startForTesting;

  @visibleForTesting
  static void reset() {
    _inFlight = null;
    _request = null;
    _turnedOff = false;
    _realSignIns = 0;
    authOverride = null;
    messagingOverride = null;
    startForTesting = null;
  }

  static bool get _allowed =>
      !_turnedOff && (authOverride != null || (Env.namelessSession && !Env.localQa && !Env.skipFirebaseInit));

  /// False when a try is pointless now: the provider is off, or this build has no real Firebase.
  static bool get canStart => _allowed && (authOverride != null || FirebaseInit.hasDefaultApp);

  /// True when the person has a session at the end: the one they had, or a new nameless one. Calls share one attempt.
  static Future<bool> ensure({required String source}) {
    if (app_state.prismUser.loggedIn) return Future<bool>.value(true);
    if (_realSignIns > 0) return Future<bool>.value(false);
    return _inFlight ??= (startForTesting?.call() ?? _start(source)).whenComplete(() => _inFlight = null);
  }

  /// The running attempt, or null. Google and Apple sign-in wait for it in [holdFor]: Firebase would otherwise replace
  /// the account they just signed in to with the nameless one. It never throws.
  static Future<void>? get pending => _inFlight?.then<void>((_) {}, onError: (Object _) {});

  /// Google, Apple and reviewer sign-in run inside this. It waits for a running attempt, and no attempt starts before
  /// the sign-in ends: a new attempt would end that sign-in.
  static Future<T> holdFor<T>(Future<T> Function() signIn) async {
    // A loop: a caller that waited for the same attempt can start the next one first.
    for (Future<void>? running = pending; running != null; running = pending) {
      await running;
    }
    _realSignIns++;
    try {
      return await signIn();
    } finally {
      _realSignIns--;
    }
  }

  /// Firebase can finish an anonymous sign-in after the time limit. It then replaces the account that the person
  /// signed in to meanwhile, so that late session is ended. For a guest it stays, and the next try uses it.
  static Future<void> _endIfLate(FirebaseAuth auth, Future<UserCredential> signIn) async {
    try {
      final User? late = (await signIn).user;
      if (late == null || auth.currentUser?.uid != late.uid) return;
      if (app_state.prismUser.hasAccount || _realSignIns > 0) await auth.signOut();
    } catch (error) {
      logger.w('The late nameless sign-in failed.', tag: 'Auth', error: error);
    }
  }

  static Future<bool> _start(String source) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    void track(NamelessSessionResultValue result, {String? reason}) => unawaited(
      analytics.track(
        NamelessSessionEvent(source: source, result: result, reason: reason, durationMs: stopwatch.elapsedMilliseconds),
      ),
    );
    if (!_allowed || (authOverride == null && !await FirebaseInit.defaultAppReady())) return false;
    if (app_state.prismUser.loggedIn) return true;
    final FirebaseAuth auth = authOverride ?? FirebaseAuth.instance;
    final SignInSession session = SignInSession(authenticatedUid: () => auth.currentUser?.uid);
    bool accepted = false;
    try {
      // An earlier start can have made the account and lost the connection before its record.
      final User? existing = auth.currentUser;
      if (existing != null && !existing.isAnonymous) return false;
      User? user = existing;
      if (user == null) {
        final Future<UserCredential> signIn = _request ??= auth.signInAnonymously().whenComplete(() => _request = null);
        try {
          user = (await signIn.timeout(_limit)).user;
        } on TimeoutException {
          unawaited(_endIfLate(auth, signIn));
          rethrow;
        }
      }
      if (user == null) throw StateError('Firebase returned no nameless user.');
      session.acceptCredential(user);
      accepted = true;
      await completeSignIn(
        user: user,
        displayName: '',
        email: '',
        photoUrl: app_state.defaultProfilePhotoUrl,
        sourceTagPrefix: 'auth.nameless',
        messaging: messagingOverride,
        session: session,
      ).timeout(_limit);
      track(NamelessSessionResultValue.success);
      return true;
    } on FirebaseAuthException catch (error) {
      if (_turnedOffCodes.contains(error.code)) {
        _turnedOff = true;
        track(NamelessSessionResultValue.unavailable, reason: error.code);
        return false;
      }
      return _failed(error, session, accepted: accepted, track: track, reason: error.code);
    } catch (error, stackTrace) {
      return _failed(error, session, accepted: accepted, track: track, stackTrace: stackTrace);
    }
  }

  /// Keeps the Firebase account, so the next try finishes it, but the app goes on as a guest.
  static bool _failed(
    Object error,
    SignInSession session, {
    required bool accepted,
    required void Function(NamelessSessionResultValue result, {String? reason}) track,
    String? reason,
    StackTrace? stackTrace,
  }) {
    logger.w('No nameless session.', tag: 'Auth', error: error, stackTrace: stackTrace);
    track(NamelessSessionResultValue.failure, reason: reason ?? error.runtimeType.toString());
    if (accepted && session.finishSignOut(firebaseSucceeded: false, guest: createGuestPrismUser())) {
      SignInSession(); // Ends the setup that may still be running after its time limit.
      unawaited(app_state.persistPrismUser());
    }
    return app_state.prismUser.loggedIn;
  }
}
