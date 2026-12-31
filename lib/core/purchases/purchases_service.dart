import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/providers/firebase_analytics_provider.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/meta_attribution.dart';
import 'package:Prism/core/purchases/purchase_analytics.dart';
import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:Prism/core/purchases/trial_reminder.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/env/env.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

enum _SubscriptionPersistResult { confirmed, mismatch, failed, stale }

typedef _AppliedCustomerInfoSnapshot = ({
  String userId,
  bool loggedIn,
  int identityRevision,
  SubscriptionTier tier,
  String activeEntitlements,
  ActiveTrial? activeTrial,
  PurchaseEntitlementStatus status,
});

/// Local store access is separate from the server confirmation required for paid account actions.
enum PurchaseEntitlementStatus { serverConfirmed, guestSignInRequired, pending, none }

/// Singleton service that owns all RevenueCat SDK interactions.
/// Use [checkAndPersistPremium] to sync premium status; use [prismUser.premium] as the single source of truth.
class PurchasesService {
  PurchasesService._()
    : _addCustomerInfoListener = Purchases.addCustomerInfoUpdateListener,
      _syncSubscriptionOverride = null,
      _syncRetryBackoff = const Duration(seconds: 2),
      _confirmRetryDelay = const Duration(seconds: 6),
      _paidConfirmRetryDelay = const Duration(seconds: 31),
      _configurePurchases = Purchases.configure,
      _logIn = Purchases.logIn,
      _getCustomerInfo = Purchases.getCustomerInfo,
      _apiKey = _resolveApiKey,
      _onCustomerInfo = TrialReminder.instance.apply,
      _resetTrialState = TrialReminder.instance.clear,
      _syncPurchases = Purchases.syncPurchases,
      _tagAttributionOverride = null;

  @visibleForTesting
  PurchasesService.forTesting({
    required void Function(CustomerInfoUpdateListener listener) addCustomerInfoListener,
    Future<Map<String, dynamic>> Function()? syncSubscription,
    Duration syncRetryBackoff = Duration.zero,
    Duration confirmRetryDelay = Duration.zero,
    Duration paidConfirmRetryDelay = const Duration(seconds: 31),
    Future<void> Function(PurchasesConfiguration configuration)? configurePurchases,
    Future<void> Function(String userId)? logIn,
    Future<CustomerInfo> Function()? getCustomerInfo,
    String Function()? apiKey,
    Future<void> Function(CustomerInfo info, {required String userId})? onCustomerInfo,
    Future<void> Function({String? keepUserId})? resetTrialState,
    Future<void> Function()? syncPurchases,
    Future<void> Function()? tagAttribution,
  }) : _addCustomerInfoListener = addCustomerInfoListener,
       _syncSubscriptionOverride = syncSubscription,
       _syncRetryBackoff = syncRetryBackoff,
       _confirmRetryDelay = confirmRetryDelay,
       _paidConfirmRetryDelay = paidConfirmRetryDelay,
       _configurePurchases = configurePurchases ?? Purchases.configure,
       _logIn = logIn ?? Purchases.logIn,
       _getCustomerInfo = getCustomerInfo ?? Purchases.getCustomerInfo,
       _apiKey = apiKey ?? _resolveApiKey,
       _onCustomerInfo = onCustomerInfo ?? _ignoreCustomerInfo,
       _resetTrialState = resetTrialState ?? _ignoreTrialStateReset,
       _syncPurchases = syncPurchases,
       _tagAttributionOverride = tagAttribution ?? _noAttribution;

  static Future<void> _noAttribution() async {}
  static Future<void> _ignoreCustomerInfo(CustomerInfo info, {required String userId}) async {}
  static Future<void> _ignoreTrialStateReset({String? keepUserId}) async {}

  static final PurchasesService instance = PurchasesService._();

  final void Function(CustomerInfoUpdateListener listener) _addCustomerInfoListener;
  final Future<Map<String, dynamic>> Function()? _syncSubscriptionOverride;
  final Duration _syncRetryBackoff;

  /// After a purchase or restore, the server may still answer with the old tier. A stored-Free user can retry after
  /// the server's 5-second floor; a stored-paid user must wait beyond its 30-second cooldown.
  final Duration _confirmRetryDelay;
  final Duration _paidConfirmRetryDelay;
  static const int _confirmAttempts = 3;
  static const Duration _customerInfoTimeout = Duration(seconds: 10);
  final Future<void> Function(PurchasesConfiguration configuration) _configurePurchases;
  final Future<dynamic> Function(String userId) _logIn;
  final Future<CustomerInfo> Function() _getCustomerInfo;
  final String Function() _apiKey;

  /// The free trial in the last CustomerInfo applied for the current user, or null.
  final ValueNotifier<ActiveTrial?> activeTrial = ValueNotifier<ActiveTrial?>(null);

  /// The Pro plan in the last CustomerInfo applied for the current user, or null.
  final ValueNotifier<ActivePlan?> activePlan = ValueNotifier<ActivePlan?>(null);

  /// Keeps the trial reminder and trial analytics in step with each CustomerInfo the app applies.
  final Future<void> Function(CustomerInfo info, {required String userId}) _onCustomerInfo;
  final Future<void> Function({String? keepUserId}) _resetTrialState;

  /// Sends the store's purchases to RevenueCat for the signed-in account, with no store sign-in prompt. Null in tests
  /// that do not ask for it.
  final Future<void> Function()? _syncPurchases;

  /// Tags the current RevenueCat customer for ad attribution. Runs after configure and after each account switch.
  final Future<void> Function()? _tagAttributionOverride;
  Future<void> _setupQueue = Future<void>.value();
  bool _configured = false;
  bool _customerInfoListenerRegistered = false;
  bool _identityTransitionInProgress = false;
  String _configuredUserId = '';
  int _identityRevision = 0;

  /// Prevents an earlier background read from overwriting a restore or purchase-check result.
  int _forcedApplies = 0;
  int _customerInfoApplies = 0;

  /// Accounts whose store purchases this process already synced before removing Pro.
  final Set<String> _storeSyncedUsers = <String>{};
  final Map<int, Future<CustomerInfo?>> _storeSyncsInFlight = <int, Future<CustomerInfo?>>{};

  /// Skip redundant Firestore subscription updates when state unchanged (co-ordinate with coin sync / reduce usersv2 writes).
  static const Duration _subscriptionPersistThrottle = Duration(minutes: 5);
  static const Duration _subscriptionResyncAfter = Duration(hours: 24);
  static const String _lastSyncedKeyPrefix = 'lastSyncedSubscription.';
  static const String _firebaseInstanceIdTaggedPrefix = 'purchases.firebaseInstanceIdTagged.';
  static const String _guestHasEntitlementKey = 'purchases.guestHasEntitlement';
  bool? _lastPersistedPremium;
  String? _lastPersistedUserId;
  String? _lastPersistedTier;
  DateTime? _lastPersistSubscriptionTime;
  _AppliedCustomerInfoSnapshot? _lastAppliedCustomerInfo;

  /// Forces the next non-forced customer info apply to run even when the snapshot is unchanged.
  void invalidateAppliedCustomerInfo() => _lastAppliedCustomerInfo = null;

  static bool _sameActiveTrial(ActiveTrial? a, ActiveTrial? b) =>
      a?.productId == b?.productId && a?.endsAt == b?.endsAt && a?.willRenew == b?.willRenew;

  static String _activeEntitlementsKey(CustomerInfo info) {
    final List<String> keys = info.entitlements.active.keys.toList()..sort();
    return keys.join(',');
  }

  static const Set<String> _legacyGrandfatheredEntitlementKeys = <String>{
    PurchaseConstants.entitlementPremium,
    PurchaseConstants.entitlementPro,
    PurchaseConstants.entitlementCollections,
  };

  static String _resolveApiKey() {
    final String fallbackApiKey = Env.normalize(Env.rcApiKey);
    final String iosKey = Env.normalize(Env.rcIosApiKey);
    final String androidKey = Env.normalize(Env.rcAndroidApiKey);
    if (Platform.isIOS) return iosKey.isNotEmpty ? iosKey : fallbackApiKey;
    if (Platform.isAndroid) return androidKey.isNotEmpty ? androidKey : fallbackApiKey;
    return androidKey.isNotEmpty ? androidKey : fallbackApiKey;
  }

  Future<void> _configure(String userId) async {
    if (kDebugMode && Env.localQa) throw StateError('Purchases are unavailable in local QA.');
    if (kDebugMode) {
      await Purchases.setLogLevel(LogLevel.debug);
    }
    // The SDK default is on. It would collect the IDFA, IDFV and IP when Meta consent is refused, so identifiers go
    // only through explicit calls that MetaAttribution makes after the flag and consent allow it.
    final configuration = PurchasesConfiguration(_apiKey())..automaticDeviceIdentifierCollectionEnabled = false;
    if (userId.isNotEmpty) {
      configuration.appUserID = userId;
    }
    await _configurePurchases(configuration);
    _configured = true;
    _configuredUserId = userId;
    _identityRevision++;
    _lastAppliedCustomerInfo = null;
    registerCustomerInfoListener();
    _startAttributionTagging();
  }

  /// Attribution is best effort: a failure must never block purchases.
  void _startAttributionTagging() {
    final Future<void> Function() tagCall = _tagAttributionOverride ?? () => _tagAdAttribution(settings: _settings);
    unawaited(
      Future<void>(tagCall).catchError((Object error, StackTrace stackTrace) {
        logger.w('RevenueCat attribution tagging failed.', error: error, stackTrace: stackTrace);
      }),
    );
  }

  /// On iOS, RevenueCat sends the AdServices token so Apple Search Ads installs, trials and purchases carry their
  /// campaign and keyword. Standard attribution needs no ATT answer, so this does not wait for one. The SDK posts the
  /// token once for each customer, so an account switch gets it too. The Firebase app instance id lets RevenueCat's
  /// Google Analytics events join this install's Firebase events. Meta tagging waits for its own gate and never throws.
  static Future<void> _tagAdAttribution({SettingsLocalDataSource? settings}) {
    unawaited(MetaAttribution.instance.tagCustomer());
    return tagAdAttribution(
      isIOS: Platform.isIOS,
      enableAdServices: Purchases.enableAdServicesAttributionTokenCollection,
      firebaseReady: () => FirebaseInit.readyFuture,
      appInstanceId: FirebaseAnalyticsProvider.appInstanceId,
      setFirebaseAppInstanceId: Purchases.setFirebaseAppInstanceId,
      settings: settings,
      customerId: () => Purchases.appUserID,
    );
  }

  /// Startup configures RevenueCat after the first frame while Firebase may still be starting, so the instance id
  /// waits for Firebase. Reading it earlier throws, and this customer would never get it. Persists the last tagged
  /// instance id per RevenueCat customer so cold starts skip redundant subscriber-attribute POSTs.
  @visibleForTesting
  static Future<void> tagAdAttribution({
    required bool isIOS,
    required Future<void> Function() enableAdServices,
    required Future<bool> Function() firebaseReady,
    required Future<String?> Function() appInstanceId,
    required Future<void> Function(String id) setFirebaseAppInstanceId,
    SettingsLocalDataSource? settings,
    Future<String> Function()? customerId,
  }) async {
    // Empty when the customer cannot be read. The tag still goes out, but no marker is read or saved.
    Future<String> currentCustomer() async {
      try {
        return (await customerId?.call())?.trim() ?? '';
      } catch (_) {
        return '';
      }
    }

    if (isIOS) await enableAdServices();
    if (!await firebaseReady()) return;
    final String instanceId = (await appInstanceId())?.trim() ?? '';
    if (instanceId.isEmpty) return;
    final String customer = await currentCustomer();
    final String storageKey = '$_firebaseInstanceIdTaggedPrefix$customer';
    if (customer.isNotEmpty &&
        settings != null &&
        settings.isOpen &&
        settings.get<String>(storageKey, defaultValue: '') == instanceId) {
      return;
    }
    await setFirebaseAppInstanceId(instanceId);
    if (customer.isEmpty || settings == null) return;
    // The SDK tags whoever is current, so an account switch during the write leaves this customer unmarked.
    if (await currentCustomer() == customer && settings.isOpen) {
      unawaited(settings.set(storageKey, instanceId).catchError((Object _) {}));
    }
  }

  Future<T> _serializeSetup<T>(Future<T> Function() action) {
    final Future<T> result = _setupQueue.then((_) => action());
    _setupQueue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Keeps premium in step with store changes (renewal, expiry, refund, purchase on another device) while the app
  /// is open. Safe to call more than once.
  @visibleForTesting
  void registerCustomerInfoListener() {
    if (kDebugMode && Env.localQa) return;
    if (_customerInfoListenerRegistered) return;
    _customerInfoListenerRegistered = true;
    _addCustomerInfoListener((CustomerInfo info) {
      final String eventUserId = _configuredUserId;
      final int eventIdentityRevision = _identityRevision;
      final int eventForcedApplies = _forcedApplies;
      if (_identityTransitionInProgress || eventUserId != app_state.prismUser.id.trim()) return;
      unawaited(
        Future<void>(() async {
          if (_identityTransitionInProgress ||
              eventIdentityRevision != _identityRevision ||
              eventUserId != _configuredUserId ||
              eventUserId != app_state.prismUser.id.trim()) {
            return;
          }
          await _applyCustomerInfo(
            info,
            userId: eventUserId,
            identityRevision: eventIdentityRevision,
            forcedAppliesAtRead: eventForcedApplies,
            loggedIn: app_state.prismUser.loggedIn,
          );
        }).catchError((Object error, StackTrace stackTrace) {
          logger.w('Unable to apply a customer info update.', error: error, stackTrace: stackTrace);
        }),
      );
    });
  }

  /// True until RevenueCat has answered once for a guest on this install, and after that only while the answer was Pro.
  /// The first check covers a guest who paid on an older version, which saved no marker (iOS 5.1.1(v)).
  bool guestEntitlementCheckDue() => _settings?.get<bool>(_guestHasEntitlementKey, defaultValue: true) ?? false;

  /// Startup calls this before it wipes a signed-out user's stored premium. Only a RevenueCat answer changes it, so a
  /// check that fails or never finishes runs again on the next launch.
  Future<void> keepCheckingGuestEntitlement() async {
    try {
      await _settings?.set(_guestHasEntitlementKey, true);
    } catch (error, stackTrace) {
      logger.w('Could not save the guest entitlement marker.', error: error, stackTrace: stackTrace);
    }
  }

  /// Configures RevenueCat after the first frame so startup is not blocked.
  /// No-op if already configured, if API key is empty, or for an anonymous guest whose last check found no Pro
  /// (deferred until paywall/restore/purchase tap to save cold-start wire bytes).
  ///
  /// A saved account configures as itself. An anonymous ID can take the account's subscription when the SDK posts
  /// store transactions before `logIn`, and only a store restore brings it back (#526).
  Future<void> configureEarly() async {
    if (kDebugMode && Env.localQa) return;
    if (_apiKey().isEmpty) return;
    final String savedUserId = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
    if (savedUserId.isEmpty && !app_state.prismUser.premium && !guestEntitlementCheckDue()) {
      return;
    }
    try {
      await PerformanceProbe.measure(
        'startup',
        'revenuecat.configure',
        () => _serializeSetup<void>(() async {
          if (_configured) return;
          if (savedUserId.isNotEmpty) await _clearTrialState(keepUserId: savedUserId);
          await _configure(savedUserId);
        }),
      );
    } catch (error, stackTrace) {
      logger.w('RevenueCat early configure failed; will retry on first use.', error: error, stackTrace: stackTrace);
    }
  }

  /// Ensures RevenueCat is configured and logged in as the given user.
  Future<void> ensureConfigured(String userId) async {
    if (kDebugMode && Env.localQa) throw StateError('Purchases are unavailable in local QA.');
    final targetUserId = userId.trim();
    await _serializeSetup<void>(() async {
      if (!_configured) {
        await _clearTrialState(keepUserId: targetUserId.isEmpty ? null : targetUserId);
        await _configure(targetUserId);
      } else if (targetUserId.isNotEmpty && targetUserId != _configuredUserId) {
        _identityTransitionInProgress = true;
        _identityRevision++;
        _lastAppliedCustomerInfo = null;
        await _clearTrialState(keepUserId: targetUserId);
        try {
          await _logIn(targetUserId);
          _configuredUserId = targetUserId;
          _startAttributionTagging();
        } on PlatformException catch (e) {
          logger.w('RevenueCat login sync failed: $e');
          rethrow;
        } finally {
          _identityTransitionInProgress = false;
        }
      } else if (targetUserId.isEmpty && _configuredUserId.isNotEmpty) {
        await _logOutConfigured();
      } else if (targetUserId.isEmpty) {
        await _clearTrialState();
      }
    });
  }

  bool _hasLegacyGrandfatheredAccess(String key, EntitlementInfo entitlement) {
    if (!_legacyGrandfatheredEntitlementKeys.contains(key)) {
      return false;
    }
    if (entitlement.latestPurchaseDate.isEmpty) {
      return false;
    }
    final String? expiration = entitlement.expirationDate;
    return expiration == null || expiration.isEmpty;
  }

  bool _hasPaidAccessForEntitlement(String key, EntitlementInfo entitlement) {
    if (entitlement.isActive) {
      return true;
    }
    return _hasLegacyGrandfatheredAccess(key, entitlement);
  }

  SubscriptionTier tierFromCustomerInfo(CustomerInfo info) {
    bool paid = false;
    bool lifetime = false;
    for (final key in PurchaseConstants.paidEntitlementKeys) {
      final entitlement = info.entitlements.all[key];
      if (entitlement == null) {
        continue;
      }
      final bool hasAccess = _hasPaidAccessForEntitlement(key, entitlement);
      if (!hasAccess) {
        continue;
      }
      paid = true;
      final String? expiry = entitlement.expirationDate;
      if (expiry == null || expiry.isEmpty) {
        lifetime = true;
      }
    }
    if (!paid) {
      return SubscriptionTier.free;
    }
    return lifetime ? SubscriptionTier.lifetime : SubscriptionTier.pro;
  }

  SettingsLocalDataSource? get _settings {
    if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    return settings.isOpen ? settings : null;
  }

  /// The last tier the server accepted, with the time, kept across launches so an unchanged tier is not re-synced.
  bool _syncedRecently(String userId, SubscriptionTier tier, DateTime now) {
    final String saved = _settings?.get<String>('$_lastSyncedKeyPrefix$userId', defaultValue: '') ?? '';
    final List<String> parts = saved.split('|');
    final int? syncedAtMs = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (parts.first != tier.name || syncedAtMs == null) return false;
    final Duration age = now.difference(DateTime.fromMillisecondsSinceEpoch(syncedAtMs));
    return !age.isNegative && age < _subscriptionResyncAfter;
  }

  /// The daily server check can mark an account free before the app runs. The tier the server last confirmed on this
  /// phone still shows the account had Pro.
  bool _lastConfirmedPaid(String userId) {
    final String saved = _settings?.get<String>('$_lastSyncedKeyPrefix$userId', defaultValue: '') ?? '';
    final List<String> parts = saved.split('|');
    final int? syncedAtMs = parts.length == 2 ? int.tryParse(parts[1]) : null;
    return syncedAtMs != null &&
        syncedAtMs >= 0 &&
        syncedAtMs <= DateTime.now().millisecondsSinceEpoch &&
        SubscriptionTier.fromValue(parts.first).isPaid;
  }

  bool _matchesSubscriptionRequest(String userId, int identityRevision, bool loggedIn, SubscriptionTier tier) =>
      _matchesSubscriptionIdentity(userId, identityRevision, loggedIn) &&
      app_state.prismUser.subscriptionTier == tier.name;

  bool _matchesSubscriptionIdentity(String userId, int identityRevision, bool loggedIn) =>
      !_identityTransitionInProgress &&
      userId == app_state.prismUser.id.trim() &&
      loggedIn == app_state.prismUser.loggedIn &&
      identityRevision == _identityRevision &&
      (loggedIn ? userId == _configuredUserId : _configuredUserId.isEmpty);

  Future<_SubscriptionPersistResult> _persistSubscriptionStateToFirestore({
    required bool isPremium,
    required SubscriptionTier tier,
    required String userId,
    required int identityRevision,
    required bool loggedIn,
    bool force = false,
  }) async {
    if (userId.isEmpty || !loggedIn) {
      return force ? _SubscriptionPersistResult.mismatch : _SubscriptionPersistResult.confirmed;
    }
    final DateTime now = DateTime.now();
    if (!force && _syncedRecently(userId, tier, now)) return _SubscriptionPersistResult.confirmed;
    if (!force &&
        _lastPersistedUserId == userId &&
        _lastPersistedPremium == isPremium &&
        _lastPersistedTier == tier.name &&
        _lastPersistSubscriptionTime != null &&
        now.difference(_lastPersistSubscriptionTime!) < _subscriptionPersistThrottle) {
      return _SubscriptionPersistResult.confirmed;
    }
    int failures = 0;
    int mismatches = 0;
    while (true) {
      if (!_matchesSubscriptionRequest(userId, identityRevision, loggedIn, tier)) {
        return _SubscriptionPersistResult.stale;
      }
      try {
        final Map<String, dynamic> confirmed = await _callSyncSubscription();
        if (!_matchesSubscriptionRequest(userId, identityRevision, loggedIn, tier)) {
          return _SubscriptionPersistResult.stale;
        }
        final Object? confirmedPremium = confirmed['premium'];
        final Object? confirmedTier = confirmed['subscriptionTier'];
        if (confirmedPremium is! bool || confirmedTier is! String) {
          throw const FormatException('syncSubscription returned a malformed reply.');
        }
        _lastPersistedUserId = userId;
        _lastPersistedPremium = confirmedPremium;
        _lastPersistedTier = confirmedTier;
        _lastPersistSubscriptionTime = now;
        try {
          await _settings?.set('$_lastSyncedKeyPrefix$userId', '$confirmedTier|${now.millisecondsSinceEpoch}');
        } catch (error, stackTrace) {
          logger.w('Unable to remember the synced subscription.', error: error, stackTrace: stackTrace);
        }
        final bool held = confirmedPremium == isPremium && confirmedTier == tier.name;
        if (held) return _SubscriptionPersistResult.confirmed;
        if (!force || !tier.isPaid || ++mismatches >= _confirmAttempts) return _SubscriptionPersistResult.mismatch;
        await Future<void>.delayed(confirmedPremium ? _paidConfirmRetryDelay : _confirmRetryDelay);
      } catch (error, stackTrace) {
        if (!_matchesSubscriptionRequest(userId, identityRevision, loggedIn, tier)) {
          return _SubscriptionPersistResult.stale;
        }
        if (++failures < 2) {
          await Future<void>.delayed(_syncRetryBackoff);
          continue;
        }
        logger.w('Unable to persist subscription state to Firestore.', error: error, stackTrace: stackTrace);
        return _SubscriptionPersistResult.failed;
      }
    }
  }

  Future<Map<String, dynamic>> _callSyncSubscription() async {
    final Future<Map<String, dynamic>> Function()? override = _syncSubscriptionOverride;
    if (override != null) return override();
    // The server owns `premium`/`subscriptionTier`; it derives them itself, so this callable takes no payload.
    final HttpsCallableResult<dynamic> result = await appFunctions
        .httpsCallable('syncSubscription', options: HttpsCallableOptions(timeout: const Duration(seconds: 20)))
        .call<dynamic>();
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> _syncAnalyticsSubscriptionState({required bool isPremium, required SubscriptionTier tier}) async {
    await AnalyticsIdentitySync().sync(
      loggedIn: app_state.prismUser.loggedIn,
      userId: app_state.prismUser.id,
      subscriptionTier: tier.name,
      isPremium: isPremium,
      sourceTag: 'purchases_service.entitlement_sync',
    );
  }

  /// Checks canonical + grandfathered paid entitlements; updates local user state in local persistence.
  /// Returns the new premium value. Only updates when we successfully fetch CustomerInfo.
  /// [forceSync] waits for the server sync request even when the tier is unchanged, and returns true only once the
  /// server confirms the paid tier.
  Future<bool> checkAndPersistPremium({bool forceSync = false}) async {
    final PurchaseEntitlementStatus status = await _checkAndPersistPremium(forceSync: forceSync);
    return forceSync ? status == PurchaseEntitlementStatus.serverConfirmed : status != PurchaseEntitlementStatus.none;
  }

  /// Acknowledges fresh local guest access without treating it as server-confirmed paid access.
  Future<PurchaseEntitlementStatus> checkPurchaseEntitlement() => _checkAndPersistPremium(forceSync: true);

  PurchaseEntitlementStatus _cachedEntitlementStatus(bool forceSync) =>
      !forceSync && app_state.prismUser.premium ? PurchaseEntitlementStatus.pending : PurchaseEntitlementStatus.none;

  Future<PurchaseEntitlementStatus> _checkAndPersistPremium({required bool forceSync}) async {
    final String requestedUserId = app_state.prismUser.id.trim();
    try {
      await ensureConfigured(requestedUserId);
      if (_configuredUserId != requestedUserId || app_state.prismUser.id.trim() != requestedUserId) {
        return _cachedEntitlementStatus(forceSync);
      }
      final int requestedIdentityRevision = _identityRevision;
      final int requestedForcedApplies = _forcedApplies;
      final bool requestedLoggedIn = app_state.prismUser.loggedIn;
      final CustomerInfo info = await _getCustomerInfo().timeout(_customerInfoTimeout);
      if (requestedIdentityRevision != _identityRevision ||
          requestedUserId != _configuredUserId ||
          requestedUserId != app_state.prismUser.id.trim() ||
          requestedLoggedIn != app_state.prismUser.loggedIn) {
        return _cachedEntitlementStatus(forceSync);
      }
      return await _applyCustomerInfo(
        info,
        forceSync: forceSync,
        userId: requestedUserId,
        identityRevision: requestedIdentityRevision,
        forcedAppliesAtRead: requestedForcedApplies,
        loggedIn: requestedLoggedIn,
      );
    } on PlatformException catch (e) {
      analytics.track(
        SubscriptionEntitlementRefreshEvent(
          result: SubscriptionEntitlementRefreshResultValue.failure,
          errorCode: e.code,
          errorMessage: e.message ?? '',
        ),
      );
      logger.d('checkAndPersistPremium failed: $e');
      return _cachedEntitlementStatus(forceSync);
    } catch (error, stackTrace) {
      analytics.track(
        SubscriptionEntitlementRefreshEvent(
          result: SubscriptionEntitlementRefreshResultValue.failure,
          errorCode: 'unknown',
          errorMessage: '$error',
        ),
      );
      logger.w('checkAndPersistPremium failed.', error: error, stackTrace: stackTrace);
      return _cachedEntitlementStatus(forceSync);
    }
  }

  Future<PurchaseEntitlementStatus> _applyCustomerInfo(
    CustomerInfo info, {
    bool forceSync = false,
    required String userId,
    required int identityRevision,
    required int forcedAppliesAtRead,
    required bool loggedIn,
  }) async {
    final SubscriptionTier tier = tierFromCustomerInfo(info);
    final bool isPremium = tier.isPaid;
    final String activeEntitlementsKey = _activeEntitlementsKey(info);
    final ActiveTrial? nextTrial = activeTrialFrom(info);
    final ActivePlan? nextPlan = activePlanFrom(info, tier);
    if (!_matchesSubscriptionIdentity(userId, identityRevision, loggedIn)) {
      return _cachedEntitlementStatus(forceSync);
    }
    if (forceSync) {
      _forcedApplies++;
    } else if (forcedAppliesAtRead != _forcedApplies) {
      return _cachedEntitlementStatus(forceSync);
    }
    if (!isPremium &&
        !forceSync &&
        (app_state.prismUser.premium || _lastConfirmedPaid(userId)) &&
        loggedIn &&
        userId.isNotEmpty) {
      final int appliesBeforeSync = _customerInfoApplies;
      final CustomerInfo? synced = await _syncStoreBeforeRemovingPro(userId, identityRevision, loggedIn);
      if (!_matchesSubscriptionIdentity(userId, identityRevision, loggedIn) ||
          forcedAppliesAtRead != _forcedApplies ||
          appliesBeforeSync != _customerInfoApplies) {
        return _cachedEntitlementStatus(forceSync);
      }
      if (synced != null) {
        return _applyCustomerInfo(
          synced,
          userId: userId,
          identityRevision: identityRevision,
          forcedAppliesAtRead: forcedAppliesAtRead,
          loggedIn: loggedIn,
        );
      }
    }

    final _AppliedCustomerInfoSnapshot? lastApplied = _lastAppliedCustomerInfo;
    if (!forceSync &&
        lastApplied != null &&
        lastApplied.userId == userId &&
        lastApplied.loggedIn == loggedIn &&
        lastApplied.identityRevision == identityRevision &&
        lastApplied.tier == tier &&
        lastApplied.activeEntitlements == activeEntitlementsKey &&
        _sameActiveTrial(lastApplied.activeTrial, nextTrial) &&
        app_state.prismUser.premium == isPremium &&
        app_state.prismUser.subscriptionTier == tier.name &&
        _sameActiveTrial(activeTrial.value, nextTrial)) {
      // A renewal or a cancellation changes the plan but not the access.
      activePlan.value = nextPlan;
      // Startup can mark the guest check as due again after this answer was first applied.
      _saveGuestAnswer(isPremium: isPremium, loggedIn: loggedIn, userId: userId);
      return lastApplied.status;
    }

    _customerInfoApplies++;
    app_state.prismUser.premium = isPremium;
    app_state.prismUser.subscriptionTier = tier.name;
    app_state.persistPrismUser();
    _saveGuestAnswer(isPremium: isPremium, loggedIn: loggedIn, userId: userId);
    activeTrial.value = nextTrial;
    activePlan.value = nextPlan;
    if (loggedIn && userId.isNotEmpty) {
      unawaited(
        _onCustomerInfo(info, userId: userId).catchError((Object error, StackTrace stackTrace) {
          logger.w('Unable to update the trial reminder.', error: error, stackTrace: stackTrace);
        }),
      );
    }
    final _SubscriptionPersistResult syncResult = await _persistSubscriptionStateToFirestore(
      isPremium: isPremium,
      tier: tier,
      userId: userId,
      identityRevision: identityRevision,
      loggedIn: loggedIn,
      force: forceSync,
    );
    if (syncResult == _SubscriptionPersistResult.stale ||
        !_matchesSubscriptionRequest(userId, identityRevision, loggedIn, tier)) {
      return _cachedEntitlementStatus(forceSync);
    }
    final bool syncFailed =
        syncResult == _SubscriptionPersistResult.failed ||
        (forceSync && syncResult != _SubscriptionPersistResult.confirmed);
    await _syncAnalyticsSubscriptionState(isPremium: isPremium, tier: tier);
    if (!_matchesSubscriptionRequest(userId, identityRevision, loggedIn, tier)) {
      return _cachedEntitlementStatus(forceSync);
    }
    analytics.track(
      SubscriptionEntitlementRefreshEvent(
        result: syncFailed
            ? SubscriptionEntitlementRefreshResultValue.failure
            : SubscriptionEntitlementRefreshResultValue.success,
        errorCode: syncFailed ? 'sync_subscription' : null,
        subscriptionTier: tier.name,
        isPremium: isPremium ? 1 : 0,
        activeEntitlements: info.entitlements.active.keys.join(','),
      ),
    );
    if (kDebugMode) {
      logger.d('Premium status: $isPremium');
    }
    final PurchaseEntitlementStatus status = !isPremium
        ? PurchaseEntitlementStatus.none
        : (!loggedIn && userId.isEmpty)
        ? PurchaseEntitlementStatus.guestSignInRequired
        : (syncResult == _SubscriptionPersistResult.confirmed
              ? PurchaseEntitlementStatus.serverConfirmed
              : PurchaseEntitlementStatus.pending);
    if (syncResult == _SubscriptionPersistResult.confirmed) {
      _lastAppliedCustomerInfo = (
        userId: userId,
        loggedIn: loggedIn,
        identityRevision: identityRevision,
        tier: tier,
        activeEntitlements: activeEntitlementsKey,
        activeTrial: nextTrial,
        status: status,
      );
    }
    return status;
  }

  /// Saves RevenueCat's answer for a guest, so [guestEntitlementCheckDue] stays true only while the answer is Pro.
  void _saveGuestAnswer({required bool isPremium, required bool loggedIn, required String userId}) {
    if (loggedIn || userId.isNotEmpty) return;
    final SettingsLocalDataSource? settings = _settings;
    if (settings != null && settings.get<bool>(_guestHasEntitlementKey, defaultValue: !isPremium) != isPremium) {
      unawaited(settings.set(_guestHasEntitlementKey, isPremium).catchError((Object _) {}));
    }
  }

  /// A paid purchase can sit on another RevenueCat app user ID, for example one an older build created anonymously.
  /// Before Pro is removed, send the store's purchases to RevenueCat once for this account and read it again (#526).
  /// Null when there is nothing new to apply.
  Future<CustomerInfo?> _syncStoreBeforeRemovingPro(String userId, int identityRevision, bool loggedIn) {
    final Future<CustomerInfo?>? pending = _storeSyncsInFlight[identityRevision];
    if (pending != null) return pending;
    final Future<void> Function()? syncPurchases = _syncPurchases;
    if (syncPurchases == null || !_storeSyncedUsers.add(userId)) return Future<CustomerInfo?>.value();
    final Future<CustomerInfo?> recovery =
        (() async {
              await syncPurchases();
              if (!_matchesSubscriptionIdentity(userId, identityRevision, loggedIn)) return null;
              return _getCustomerInfo();
            })()
            .timeout(_customerInfoTimeout)
            .catchError((Object error, StackTrace stackTrace) {
              logger.w('Store purchase sync before removing Pro failed.', error: error, stackTrace: stackTrace);
              return null;
            })
            .whenComplete(() {
              _storeSyncsInFlight.remove(identityRevision);
            });
    _storeSyncsInFlight[identityRevision] = recovery;
    return recovery;
  }

  Future<void> _clearTrialState({String? keepUserId}) async {
    activeTrial.value = null;
    activePlan.value = null;
    try {
      await _resetTrialState(keepUserId: keepUserId);
    } catch (error, stackTrace) {
      logger.w('Unable to clear the trial reminder.', error: error, stackTrace: stackTrace);
    }
  }

  /// Restores store purchases while distinguishing local guest access from server confirmation.
  Future<PurchaseEntitlementStatus> restore() async {
    final String requestedUserId = app_state.prismUser.id.trim();
    try {
      await ensureConfigured(requestedUserId);
      if (_configuredUserId != requestedUserId || app_state.prismUser.id.trim() != requestedUserId) {
        return PurchaseEntitlementStatus.none;
      }
      final int requestedIdentityRevision = _identityRevision;
      final int requestedForcedApplies = _forcedApplies;
      final bool requestedLoggedIn = app_state.prismUser.loggedIn;
      final CustomerInfo info = await Purchases.restorePurchases();
      if (!_matchesSubscriptionIdentity(requestedUserId, requestedIdentityRevision, requestedLoggedIn)) {
        return PurchaseEntitlementStatus.none;
      }
      for (final event in restoredPurchaseEvents(info.entitlements.active.values.map((e) => e.productIdentifier))) {
        analytics.track(event);
      }
      return await _applyCustomerInfo(
        info,
        forceSync: true,
        userId: requestedUserId,
        identityRevision: requestedIdentityRevision,
        forcedAppliesAtRead: requestedForcedApplies,
        loggedIn: requestedLoggedIn,
      );
    } catch (error, stackTrace) {
      // The caller tells the user; "no purchases found" would be wrong when the store call itself failed.
      unawaited(analytics.track(PurchaseRestoreFailedEvent(errorCode: analyticsErrorCode(error))));
      logger.w('restorePurchases failed.', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The annual free trial this user can start, from the store's own eligibility answer.
  Future<TrialOfferLookup> trialOffer(Offering offering) async {
    if (!Platform.isIOS) return trialOfferFor(offering, isIos: false);
    final Package? annual = offering.annual;
    if (annual == null || freeTrialDays(annual.storeProduct, isIos: true) == null) {
      return trialOfferFor(offering, isIos: true);
    }
    IntroEligibilityStatus? status;
    try {
      final String productId = annual.storeProduct.identifier;
      status = (await Purchases.checkTrialOrIntroductoryPriceEligibility(<String>[productId]))[productId]?.status;
    } on PlatformException catch (e) {
      logger.d('checkTrialOrIntroductoryPriceEligibility failed: $e');
    }
    return trialOfferFor(offering, isIos: true, iosEligibility: status);
  }

  Future<Offerings?> getOfferings() async {
    if (kDebugMode && Env.localQa) return null;
    try {
      return await Purchases.getOfferings();
    } on PlatformException catch (e) {
      logger.d('getOfferings failed: $e');
      return null;
    }
  }

  /// The offering the Pro paywall and its trial timeline use. A RevenueCat Experiment or targeting rule on the
  /// [PurchaseConstants.placementProPaywall] placement may pick a `v3_*` variant. The legacy `default` offering is what
  /// RevenueCat returns when nothing matches, so anything outside `v3_` falls back to `v3_default`.
  ///
  /// When [timeout] is set, it bounds both the placement lookup and any `v3_default` fallback together and prevents a
  /// timed-out placement lookup from starting a late fallback fetch. Non-platform errors from `getOfferings()` still
  /// propagate to callers, matching the previous catalog-only path.
  Future<Offering?> proOffering({Duration? timeout}) {
    if (kDebugMode && Env.localQa) return Future<Offering?>.value();
    bool cancelled = false;
    Future<Offering?> resolve() async {
      final int revision = _identityRevision;
      if (_identityTransitionInProgress) return null;
      try {
        final Offering? placed = await getCurrentOfferingForPlacement(PurchaseConstants.placementProPaywall);
        if (cancelled || revision != _identityRevision || _identityTransitionInProgress) return null;
        if (placed != null && placed.identifier.startsWith('v3_')) return placed;
      } catch (error, stackTrace) {
        if (cancelled) return null;
        logger.w('Pro placement offering failed, using v3_default.', error: error, stackTrace: stackTrace);
      }
      if (cancelled || revision != _identityRevision || _identityTransitionInProgress) return null;
      final Offerings? offerings = await getOfferings();
      if (cancelled || revision != _identityRevision || _identityTransitionInProgress) return null;
      return offerings?.all[PurchaseConstants.offeringV3Default];
    }

    final Future<Offering?> lookup = resolve();
    if (timeout == null) return lookup;
    return lookup.timeout(
      timeout,
      onTimeout: () {
        cancelled = true;
        throw TimeoutException('Pro offering lookup timed out.', timeout);
      },
    );
  }

  Future<Offering?> getCurrentOfferingForPlacement(String placementIdentifier) async {
    if (kDebugMode && Env.localQa) return null;
    final String placement = placementIdentifier.trim();
    if (placement.isEmpty) {
      return null;
    }
    try {
      return await Purchases.getCurrentOfferingForPlacement(placement);
    } on PlatformException catch (e) {
      logger.d('getCurrentOfferingForPlacement failed: $e');
      return null;
    }
  }

  /// Logs out the current RC user. No-op if the SDK has not been configured yet,
  /// since there is no session to end and calling logOut before configure
  /// triggers a native fatalError on iOS.
  Future<void> logOut() => _serializeSetup<void>(() async {
    if (!_configured) {
      await _clearTrialState();
      return;
    }
    await _logOutConfigured();
  });

  Future<void> _logOutConfigured() async {
    _identityTransitionInProgress = true;
    _identityRevision++;
    _lastAppliedCustomerInfo = null;
    await _clearTrialState();
    try {
      try {
        await Purchases.logOut();
      } on PlatformException catch (e) {
        if (e.code != PurchasesErrorCode.logOutWithAnonymousUserError.index.toString()) {
          rethrow;
        }
        logger.w('Skipping RevenueCat logout for anonymous user.');
      }
      _configuredUserId = '';
      _startAttributionTagging();
    } finally {
      _identityTransitionInProgress = false;
    }
  }
}
