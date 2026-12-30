import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/monitoring/sentry_user_scope.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/review_live_activity_sync.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/favourite_walls/data/favourites_sync_service.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/onboarding_v2/src/data/repo/onboarding_v2_repo.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/theme_mode/domain/repositories/theme_repository.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/fcm_token_service.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

enum SignInOutcome { signedIn, cancelled }

/// Ownership of one provider operation, including its post-sign-in work and rollback.
/// A newer auth operation invalidates an older one even if it returns to the same account.
class SignInSession {
  SignInSession({String? Function()? authenticatedUid})
    : _authenticatedUid = authenticatedUid,
      _expectedUid = authenticatedUid?.call(),
      _generation = ++_latestGeneration;

  static int _latestGeneration = 0;
  final int _generation;
  String? Function()? _authenticatedUid;
  String? _expectedUid;
  String _ownerId = app_state.prismUser.id;
  bool _ownerLoggedIn = app_state.prismUser.loggedIn;
  int _economySession = CoinsService.instance.economySession;

  bool get _ownsLocalSession =>
      _generation == _latestGeneration &&
      app_state.prismUser.id == _ownerId &&
      app_state.prismUser.loggedIn == _ownerLoggedIn &&
      _economySession == CoinsService.instance.economySession;

  bool get isCurrent => _ownsLocalSession && (_authenticatedUid == null || _authenticatedUid?.call() == _expectedUid);

  void requireCurrent() {
    if (!isCurrent) throw StateError('The sign-in session changed.');
  }

  /// Reserve local ownership before waiting for Firebase, then bind its restored user once it is ready.
  void bindAuthenticatedUid(String? Function() authenticatedUid) {
    requireCurrent();
    if (_authenticatedUid != null) throw StateError('The sign-in session already has an auth owner.');
    _authenticatedUid = authenticatedUid;
    _expectedUid = authenticatedUid();
  }

  /// Firebase itself changes the authenticated user while accepting our credential.
  void acceptCredential(User user) {
    if (!_ownsLocalSession || _authenticatedUid?.call() != user.uid) {
      throw StateError('The sign-in session changed.');
    }
    _expectedUid = user.uid;
  }

  void publish(PrismUsersV2 profile) {
    requireCurrent();
    app_state.prismUser = profile;
    _ownerId = profile.id;
    _ownerLoggedIn = profile.loggedIn;
  }

  /// Only our own Firebase sign-out may rebind ownership to a guest session.
  bool finishSignOut({required bool firebaseSucceeded, required PrismUsersV2 guest}) {
    if (!_ownsLocalSession) return false;
    final String? expected = firebaseSucceeded ? null : _expectedUid;
    if (_authenticatedUid != null && _authenticatedUid?.call() != expected) return false;
    _expectedUid = expected;
    publish(guest);
    CoinsService.instance.resetSession();
    _economySession = CoinsService.instance.economySession;
    return true;
  }
}

/// How long sign-in waits for the username. A slower claim still lands when it completes.
@visibleForTesting
Duration initialUsernameWait = const Duration(seconds: 8);

/// Asks the server for the account's first username. The server returns the name the account already has, so calling
/// this again is safe. It throws only when the server refuses the account itself, not when the name fails.
Future<void> _claimInitialUsername(String displayName, {required bool Function() isCurrent}) async {
  final String claimed;
  try {
    claimed = await UsernameService.instance.claim(sanitizeUsername(displayName), initial: true);
  } on FirebaseFunctionsException catch (error, stackTrace) {
    if (error.code == 'failed-precondition' || error.code == 'unauthenticated') rethrow;
    logger.w('Initial username was not claimed.', tag: 'Auth', error: error, stackTrace: stackTrace);
    return;
  } catch (error, stackTrace) {
    logger.w('Initial username was not claimed.', tag: 'Auth', error: error, stackTrace: stackTrace);
    return;
  }
  await _publishInitialUsername(claimed, isCurrent: isCurrent);
}

Future<void> _publishInitialUsername(String username, {required bool Function() isCurrent}) async {
  if (!isCurrent() || app_state.prismUser.username.isNotEmpty) return;
  app_state.prismUser.username = username;
  await app_state.persistPrismUser();
}

/// Names a signed-in account whose first claim failed or never answered. A name the profile got meanwhile wins: the
/// server replaces a name that is not in its registry, such as one an old app version wrote.
Future<void> retryInitialUsername() async {
  final PrismUsersV2 user = app_state.prismUser;
  final String userId = user.id;
  bool isUnnamed() =>
      app_state.prismUser.hasAccount && app_state.prismUser.id == userId && app_state.prismUser.username.isEmpty;
  if (userId.isEmpty || !isUnnamed()) return;
  try {
    final String? stored = await firestoreClient.getById<String>(
      FirebaseCollections.usersV2,
      userId,
      (data, _) => data['username']?.toString().trim() ?? '',
      sourceTag: 'auth.username_retry.find_user_doc',
    );
    if (stored != null && stored.isNotEmpty) return await _publishInitialUsername(stored, isCurrent: isUnnamed);
    if (isUnnamed()) await _claimInitialUsername(user.name, isCurrent: isUnnamed);
  } catch (error, stackTrace) {
    logger.w('Initial username retry failed.', tag: 'Auth', error: error, stackTrace: stackTrace);
  }
}

final Set<Future<void>> _signInBootstraps = <Future<void>>{};

Future<void> _startFavouritesSync(String userId) async {
  try {
    await getIt<FavouritesSyncService>().start(userId);
  } catch (error, stackTrace) {
    logger.w('Favourites sync did not start.', tag: 'Auth', error: error, stackTrace: stackTrace);
  }
}

Future<void> _syncAccountTheme(String userId) async {
  try {
    await getIt<ThemeRepository>().syncWithAccount(userId);
  } catch (error, stackTrace) {
    logger.w('Theme did not sync with the account.', tag: 'Auth', error: error, stackTrace: stackTrace);
  }
}

Future<void> _syncAccountLayout(String userId) async {
  try {
    await getIt<LayoutPrefsStore>().syncWithAccount(userId);
  } catch (error, stackTrace) {
    logger.w('Layout did not sync with the account.', tag: 'Auth', error: error, stackTrace: stackTrace);
  }
}

Future<void> waitForSignInBootstraps() async {
  while (_signInBootstraps.isNotEmpty) {
    await Future.wait<void>(_signInBootstraps.toList(growable: false));
  }
}

/// Runs the steps every provider shares once Firebase has accepted the credential:
/// upsert the user document, publish the user to analytics, subscribe to topics,
/// sync the FCM token and start the coins and purchases bootstrap.
///
/// [syncProfile] gets a stored profile and returns the fields to copy into it from the provider.
///
/// A nameless [user] gets the same setup without a name, a username, follows or anything else that people see.
Future<void> completeSignIn({
  required User user,
  required String displayName,
  required String email,
  required String photoUrl,
  required String sourceTagPrefix,
  Map<String, String> Function(PrismUsersV2 profile)? syncProfile,
  FirebaseMessaging? messaging,
  SignInSession? session,
}) async {
  final SignInSession operation = session ?? SignInSession();
  final bool nameless = user.isAnonymous;
  PrismUsersV2 owner = app_state.prismUser;
  operation.requireCurrent();

  final Map<String, dynamic>? existing = await firestoreClient.getById<Map<String, dynamic>>(
    FirebaseCollections.usersV2,
    user.uid,
    (data, _) => data,
    sourceTag: '$sourceTagPrefix.find_user_doc',
  );
  operation.requireCurrent();
  final String now = DateTime.now().toUtc().toIso8601String();
  if (existing != null) {
    final Map<String, String> synced =
        syncProfile?.call(PrismUsersV2.fromMapWithUser(existing, user)) ?? const <String, String>{};
    owner = PrismUsersV2.fromMapWithUser(<String, dynamic>{...existing, ...synced}, user);
    operation.publish(owner);
    await firestoreClient.updateDoc(FirebaseCollections.usersV2, user.uid, {
      'id': user.uid,
      'lastLoginAt': now,
      'loggedIn': true,
      ...synced,
    }, sourceTag: '$sourceTagPrefix.update_last_login');
  } else {
    owner = PrismUsersV2(
      name: displayName,
      bio: '',
      createdAt: now,
      email: user.email ?? '',
      username: '',
      followers: [],
      following: [],
      id: user.uid,
      lastLoginAt: now,
      links: {},
      premium: false,
      loggedIn: true,
      nameless: nameless,
      profilePhoto: photoUrl,
      badges: [],
      coins: 0,
      subPrisms: [],
      transactions: [],
      coverPhoto: '',
    );
    operation.publish(owner);
    final Map<String, dynamic> document = owner.toJson();
    if (nameless) {
      // firestore.rules refuses these for a nameless account.
      const <String>['name', 'username', 'profilePhoto', 'coverPhoto', 'bio', 'links'].forEach(document.remove);
    } else {
      document.remove('nameless');
      document['usernameCandidate'] = sanitizeUsername(displayName);
    }
    await firestoreClient.setDoc(
      FirebaseCollections.usersV2,
      user.uid,
      document,
      sourceTag: '$sourceTagPrefix.create_user',
    );
  }
  operation.requireCurrent();
  owner = app_state.prismUser;

  // Retry unfinished initial naming on the next sign-in too. A creation trigger may already have won.
  if (owner.username.isEmpty && !nameless) {
    await _claimInitialUsername(
      displayName,
      isCurrent: () => operation.isCurrent,
    ).timeout(initialUsernameWait, onTimeout: () {});
    operation.requireCurrent();
    owner = app_state.prismUser;
  }

  await app_state.persistPrismUser();
  operation.requireCurrent();
  // Any account that was here before is a returning one. A guest who signs up from inside the app never finishes
  // onboarding on the server, so `onboardingV2.completed` alone would miss that account the next time.
  if (existing != null && !nameless && getIt.isRegistered<SettingsLocalDataSource>()) {
    try {
      await FirstWallpaperPaywall.disarm(getIt<SettingsLocalDataSource>());
    } catch (error, stackTrace) {
      logger.w('Could not clear the first-wallpaper paywall flag.', tag: 'Auth', error: error, stackTrace: stackTrace);
    }
  }
  operation.requireCurrent();
  try {
    final Object? rawInterests = existing?['interestCategories'];
    final List<String> accountInterests = rawInterests is List
        ? rawInterests.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    await getIt<OnboardingV2Repository>().syncLocalInterests(userId: user.uid, accountInterests: accountInterests);
  } catch (error, stackTrace) {
    logger.w('Guest interests did not sync.', tag: 'Auth', error: error, stackTrace: stackTrace);
  }
  operation.requireCurrent();
  await AnalyticsIdentitySync().sync(
    loggedIn: true,
    userId: user.uid,
    subscriptionTier: owner.subscriptionTier,
    isPremium: owner.premium,
    sourceTag: '$sourceTagPrefix.post_sign_in',
    nameless: nameless,
    isCurrent: () => operation.isCurrent,
  );
  operation.requireCurrent();
  final FirebaseMessaging resolvedMessaging = messaging ?? FirebaseMessaging.instance;
  // Sign-in does not wait for FCM. Without Google Play services, topic calls only end at their timeout.
  unawaited(() async {
    final String? legacyUserTopic = userTopicFromId(user.uid);
    if (legacyUserTopic != null) {
      await unsubscribeFromTopicSafely(
        resolvedMessaging,
        legacyUserTopic,
        sourceTag: '$sourceTagPrefix.user_topic_cleanup',
        isCurrent: () => operation.isCurrent,
      );
    }
    final String? followersTopic = followersTopicFromEmail(email);
    if (followersTopic != null) {
      await subscribeToTopicSafely(
        resolvedMessaging,
        followersTopic,
        sourceTag: '$sourceTagPrefix.followers_topic',
        isCurrent: () => operation.isCurrent,
      );
    }
  }());
  unawaited(FcmTokenService.instance.syncToken(userId: user.uid, messaging: resolvedMessaging));
  FcmTokenService.instance.listenForTokenRefresh(userId: user.uid, messaging: resolvedMessaging);
  if (!nameless) {
    unawaited(ReviewLiveActivitySync.start());
    unawaited(existing == null ? StarterFollows.startForNewAccount(user.uid) : StarterFollows.resume(user.uid));
  }
  Future<void> runBootstrap() async {
    operation.requireCurrent();
    final Future<void> favourites = _startFavouritesSync(user.uid);
    final Future<void> history = restoreAccountHistory(user.uid);
    await PurchasesService.instance.checkAndPersistPremium();
    operation.requireCurrent();
    await CoinsService.instance.bootstrapForCurrentUser();
    operation.requireCurrent();
    await _syncAccountTheme(user.uid);
    operation.requireCurrent();
    await _syncAccountLayout(user.uid);
    operation.requireCurrent();
    await CoinsService.instance.claimDailyLoginAndStreakIfEligible();
    operation.requireCurrent();
    await CoinsService.instance.processPendingReferralIfEligible();
    await favourites;
    await history;
  }

  late final Future<void> bootstrap;
  bootstrap = runBootstrap()
      .catchError((Object error, StackTrace stackTrace) {
        logger.w('Sign-in bootstrap failed.', tag: 'Auth', error: error, stackTrace: stackTrace);
      })
      .whenComplete(() => _signInBootstraps.remove(bootstrap));
  _signInBootstraps.add(bootstrap);
  unawaited(bootstrap);
  await syncSentryUserScope(loggedIn: owner.loggedIn, id: user.uid, email: owner.email, username: owner.username);
  operation.requireCurrent();
}
