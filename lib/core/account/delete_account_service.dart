import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/core/account/local_account_data_cleaner.dart';
import 'package:Prism/core/account/reauth_cancelled.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/authenticated_user.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/state/auth_runtime.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

typedef _Step = Future<void> Function();

class DeleteAccountService {
  DeleteAccountService({
    _Step? reauthenticate,
    _Step? deleteOnServer,
    Future<bool> Function()? signOut,
    Future<void> Function(String userId)? clearLocalData,
  }) : _reauthenticate = reauthenticate ?? _reauthenticateWithProvider,
       _deleteOnServer = deleteOnServer ?? _callDeleteAccount,
       _signOut = signOut ?? (() => globalGoogleAuth.signOutGoogle()),
       _clearSharedData = clearLocalData == null ? LocalAccountDataCleaner.clearSharedForUser : ((_) async {}),
       _clearLocalData = clearLocalData == null
           ? _clearLocalAccountData
           : ((String userId, {required bool ownsSession}) => clearLocalData(userId));

  static DeleteAccountService instance = DeleteAccountService();

  /// The server deletes in batches and can take up to 300 seconds.
  static const Duration serverTimeout = Duration(seconds: 300);

  final _Step _reauthenticate;
  final _Step _deleteOnServer;
  final Future<bool> Function() _signOut;
  final Future<void> Function(String userId) _clearSharedData;
  final Future<void> Function(String userId, {required bool ownsSession}) _clearLocalData;
  final Set<String> _deleting = <String>{};

  /// True from the Google or Apple prompt until this device is cleared.
  bool isDeleting(String userId) => _deleting.contains(userId);

  /// True for the Google Play reviewer: the deletion then starts with no Google or Apple prompt.
  static bool get signedInWithPassword =>
      FirebaseInit.hasDefaultApp &&
      (_currentFirebaseUser()?.providerData.any((info) => info.providerId == EmailAuthProvider.PROVIDER_ID) ?? false);

  /// True when the server's answer was lost, so the account may be gone. iOS reports a dropped connection as `unknown`.
  static bool isUnconfirmed(Object error) =>
      error is FirebaseFunctionsException &&
      const <String>{'unavailable', 'deadline-exceeded', 'unknown'}.contains(error.code);

  /// Performs a full account deletion:
  ///   1. Re-authenticates (required before the server will act on this account)
  ///   2. Calls the `deleteAccount` callable, which deletes all user data and the
  ///      Firebase Auth user server-side
  ///   3. Clears local persistence and signs out of the Google SDK
  Future<bool> deleteAccount({String? expectedUserId}) async {
    final String? userId = authenticatedUserId;
    if (userId == null || (expectedUserId != null && expectedUserId != userId) || !_deleting.add(userId)) return false;
    try {
      return await _delete(userId);
    } finally {
      _deleting.remove(userId);
    }
  }

  Future<bool> _delete(String userId) async {
    logger.i('[DeleteAccount] Starting deletion for userId=$userId', tag: 'DeleteAccount');
    final Stopwatch stopwatch = Stopwatch()..start();

    try {
      // If the user cancels re-authentication this throws and we never reach the server.
      await _reauthenticate();
      if (authenticatedUserId != userId) {
        unawaited(analytics.track(const AccountDeleteFailedEvent(reason: AccountDeleteFailReasonValue.wrongAccount)));
        return false;
      }
      await _deleteOnServer();
    } catch (error) {
      if (isReauthCancelled(error)) {
        unawaited(analytics.track(const AccountDeleteCancelledEvent(stage: 'reauth')));
      } else if (error is WrongAccountException) {
        unawaited(analytics.track(const AccountDeleteFailedEvent(reason: AccountDeleteFailReasonValue.wrongAccount)));
      } else if (error.toString().contains('requires-recent-login')) {
        unawaited(
          analytics.track(const AccountDeleteFailedEvent(reason: AccountDeleteFailReasonValue.requiresRecentLogin)),
        );
      } else {
        unawaited(analytics.track(const AccountDeleteFailedEvent(reason: AccountDeleteFailReasonValue.error)));
      }
      rethrow;
    }

    // Track before sign-out so the event carries this session and triggers the critical-event flush.
    unawaited(
      analytics.track(AccountDeleteCompletedEvent(durationMs: stopwatch.elapsedMilliseconds)).catchError((Object _) {}),
    );

    // The user can leave the progress sheet, so they can be a guest or on another account by now.
    await _cleanUp('Clearing the shared stores', () => _clearSharedData(userId));
    final bool ownsSession = LocalAccountDataCleaner.isSignedIn(userId);
    // Sign out from Google SDK so silent re-auth doesn't recreate the account.
    if (ownsSession) await _cleanUp('Signing out', _signOut);
    // Does nothing after a sign-out. When the sign-out failed, the deleted account can have saved history meanwhile.
    await _cleanUp('Clearing the shared stores again', () => _clearSharedData(userId));
    await _cleanUp('Clearing this device', () => _clearLocalData(userId, ownsSession: ownsSession));

    logger.i('[DeleteAccount] Done', tag: 'DeleteAccount');
    return true;
  }

  /// The account is gone by now, so a failure on this device must not read as a failed deletion.
  static Future<void> _cleanUp(String what, Future<void> Function() step) async {
    try {
      await step();
    } catch (error, stackTrace) {
      logger.e('[DeleteAccount] $what failed', tag: 'DeleteAccount', error: error, stackTrace: stackTrace);
    }
  }

  static Future<void> _reauthenticateWithProvider() async {
    final Set<String> providerIds = await signedInProviderIds();
    // Only the Google Play reviewer has a password. A Google prompt would ask to add that account to the phone, which
    // Play refuses. The server still refuses a sign-in older than 5 minutes.
    if (providerIds.contains(EmailAuthProvider.PROVIDER_ID)) return;
    if (providerIds.contains('apple.com')) {
      await globalAppleAuth.reauthenticateCurrentUser();
    } else {
      await globalGoogleAuth.reauthenticateCurrentUser();
    }
  }

  /// Waits for Firebase startup first. A user restored late would otherwise read as no user, and an Apple user would
  /// get the Google reauthentication.
  @visibleForTesting
  static Future<Set<String>> signedInProviderIds({
    Future<bool> Function() firebaseReady = FirebaseInit.defaultAppReady,
    User? Function() currentUser = _currentFirebaseUser,
  }) async {
    if (!await firebaseReady()) throw const FirebaseUnavailableException();
    return currentUser()?.providerData.map((provider) => provider.providerId).toSet() ?? <String>{};
  }

  static User? _currentFirebaseUser() => FirebaseAuth.instance.currentUser;

  static Future<void> _callDeleteAccount() async {
    await appFunctions
        .httpsCallable('deleteAccount', options: HttpsCallableOptions(timeout: serverTimeout))
        .call<dynamic>();
  }

  static Future<void> _clearLocalAccountData(String userId, {required bool ownsSession}) async {
    bool otherAccount() => app_state.prismUser.loggedIn && app_state.prismUser.id != userId;
    await LocalAccountDataCleaner().clearForUser(userId);
    if (!ownsSession || otherAccount()) return;
    await getIt<SessionLocalDataSource>().clearCurrentUser();
    if (otherAccount()) return;
    await resetOnboardingLocalState(getIt<SettingsLocalDataSource>());
  }
}
