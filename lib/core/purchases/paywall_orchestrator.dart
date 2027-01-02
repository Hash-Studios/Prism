import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/purchase_analytics.dart';
import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/purchases/trial_reminder.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/features/in_app_notifications/views/widgets/notification_settings_sheet.dart';
import 'package:Prism/features/premium/views/pages/trial_timeline_page.dart';
import 'package:Prism/features/premium/views/widgets/guest_plans_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';

class PaywallPlacement {
  const PaywallPlacement._();

  static const String mainUpsell = 'main_upsell';
  static const String lowBalance = 'low_balance';
  static const String afterAdWatch3 = 'after_ad_watch_3';
  static const String uploadLimitReached = 'upload_limit_reached';
  static const String autoRotate = 'auto_rotate';
}

/// Tracks overlapping presentations so an early result cannot hide a paywall that is still open.
class PaywallPresentationGate {
  final ValueNotifier<bool> presenting = ValueNotifier<bool>(false);
  int _activePresentations = 0;

  Future<T> run<T>(Future<T> Function() presentation) async {
    _activePresentations++;
    presenting.value = true;
    try {
      return await presentation();
    } finally {
      _activePresentations--;
      presenting.value = _activePresentations > 0;
    }
  }

  void dispose() => presenting.dispose();
}

class PaywallOrchestrator {
  PaywallOrchestrator._();

  static final PaywallOrchestrator instance = PaywallOrchestrator._();

  static const int _adWatchThreshold = 3;
  static const String _adWatchCountKey = 'paywall_ad_watch_count';
  static const String _adWatchPromptedAtKey = 'paywall_ad_watch_prompted_at';
  static const Duration _adWatchPromptGap = Duration(hours: 24);

  /// A RevenueCat setup or offerings call that never settles must not leave the caller loading forever.
  static const Duration _loadTimeout = Duration(seconds: 10);

  /// Prices are a courtesy before sign-in, so a slow store sends a guest to sign-in sooner.
  static const Duration _guestPlansTimeout = Duration(seconds: 3);
  static const Duration _permissionRequestTimeout = Duration(seconds: 2);

  /// A button that names the free trial is already on screen, so a later answer must not change its text.
  static const Duration _trialLabelTimeout = Duration(milliseconds: 500);
  bool get _rcPaywallsEnabled => app_state.useRcPaywalls;
  SettingsLocalDataSource get _settings => getIt<SettingsLocalDataSource>();
  int _activePresentations = 0;
  bool _guestPlansActive = false;

  /// The root navigator context. The trial timeline is a Flutter page, and many callers pass no context.
  BuildContext? Function()? navigatorContext;

  @visibleForTesting
  Stopwatch Function() rcStopwatchFactory = Stopwatch.new;

  @visibleForTesting
  DateTime Function()? dwellClock;

  @visibleForTesting
  Future<TrialOfferLookup> Function(Offering offering)? trialOfferLookupOverride;

  @visibleForTesting
  Future<Offering?> Function()? guestOfferingOverride;

  @visibleForTesting
  Future<int?> Function()? trialDaysOverride;

  /// True while a paywall is loading or on screen. Prompts that Prism opens on its own wait until it is false.
  final PaywallPresentationGate _presentationGate = PaywallPresentationGate();
  ValueListenable<bool> get presenting => _presentationGate.presenting;

  /// [canPresent] is read again after every wait before a page opens. [onPresented] runs when a page really opened, also
  /// when the result is an error later. It can run more than once. [onOpening] runs right before the native page opens,
  /// because its SDK says only afterwards whether it did.
  Future<PaywallResultValue> present({
    required String placement,
    required String source,
    AppLocalizations? messages,
    BuildContext? context,
    bool quietWhenUnavailable = false,
    bool Function()? canPresent,
    VoidCallback? onOpening,
    VoidCallback? onPresented,
  }) => _presentationGate.run(() async {
    _activePresentations++;
    DailyMomentPresentationGate.instance.purchaseActive = true;
    try {
      return await _presentSignedIn(
        placement: placement,
        source: source,
        messages: messages,
        context: context,
        quietWhenUnavailable: quietWhenUnavailable,
        canPresent: canPresent,
        onOpening: onOpening,
        onPresented: onPresented,
      );
    } finally {
      _activePresentations--;
      DailyMomentPresentationGate.instance.purchaseActive = _activePresentations > 0;
    }
  });

  Future<PaywallResultValue> _presentSignedIn({
    required String placement,
    required String source,
    required bool quietWhenUnavailable,
    AppLocalizations? messages,
    BuildContext? context,
    bool Function()? canPresent,
    VoidCallback? onOpening,
    VoidCallback? onPresented,
  }) async {
    if (!app_state.prismUser.loggedIn) {
      if (context == null) return PaywallResultValue.guestSignInRequired;
      if (!await _showGuestPlans(context) || !context.mounted) return PaywallResultValue.guestSignInRequired;
      final bool signedIn = await requireSignedInAction(context, triggerSource: 'paywall.$placement');
      if (!signedIn || !context.mounted) return PaywallResultValue.guestSignInRequired;
    }
    final BuildContext? presentationContext = context?.mounted == true ? context : null;
    return _present(
      placement: placement,
      source: source,
      messages: messages,
      context: presentationContext,
      quietWhenUnavailable: quietWhenUnavailable,
      canPresent: canPresent,
      onOpening: onOpening,
      onPresented: onPresented,
    );
  }

  /// True when the guest goes on to sign-in. A second tap while the prices load must not open a second sheet.
  Future<bool> _showGuestPlans(BuildContext context) async {
    if (_guestPlansActive) return false;
    _guestPlansActive = true;
    try {
      final Offering? offering = await _guestOffering();
      // The guest can leave the page or open another sheet, such as the sign-in for Restore, while the prices load.
      if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return false;
      return offering == null || await showGuestPlansSheet(context, offering);
    } finally {
      _guestPlansActive = false;
    }
  }

  /// The plans a guest sees before sign-in. Null sends the guest straight to sign-in.
  Future<Offering?> _guestOffering() async {
    if (!_rcPaywallsEnabled) return null;
    try {
      final Future<Offering?> Function()? override = guestOfferingOverride;
      if (override != null) return await override();
      return await PurchasesService.instance
          .ensureConfigured('')
          .then((_) => PurchasesService.instance.proOffering(timeout: _guestPlansTimeout))
          .timeout(_guestPlansTimeout);
    } catch (error, stackTrace) {
      logger.w('Plans for a guest did not load.', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// The trial that [present] opens the timeline with. The weekly plan test opens on its plan list, so the two test
  /// groups differ on the first screen. The annual trial stays available there through the paywall's own intro-offer text.
  Future<TrialOfferLookup> _timelineOffer(Offering offering, {Duration? timeout = _loadTimeout}) async {
    if (offering.weekly != null) return (offer: null, reason: null);
    final Future<TrialOfferLookup> lookup = (trialOfferLookupOverride ?? PurchasesService.instance.trialOffer)(
      offering,
    );
    if (timeout == null) return lookup;
    return lookup.timeout(timeout, onTimeout: () => (offer: null, reason: TrialUnavailableReason.eligibilityUnknown));
  }

  /// The free days a button to the Pro page can promise. Null when that page would not open on the free trial, when
  /// nobody is signed in, or when the store does not answer in time.
  Future<int?> trialDays() async {
    final Future<int?> Function()? override = trialDaysOverride;
    if (override != null) return override();
    final String userId = app_state.prismUser.id.trim();
    bool stillEligible() =>
        _rcPaywallsEnabled &&
        app_state.prismUser.loggedIn &&
        !app_state.prismUser.premium &&
        userId.isNotEmpty &&
        userId == app_state.prismUser.id.trim() &&
        navigatorContext?.call()?.mounted == true;
    if (!stillEligible()) return null;

    bool cancelled = false;
    Future<int?> lookup() async {
      await PurchasesService.instance.ensureConfigured(userId);
      if (cancelled || !stillEligible()) return null;
      final Offering? offering = await PurchasesService.instance.proOffering();
      if (cancelled || offering == null || !stillEligible()) return null;
      final int? days = (await _timelineOffer(offering, timeout: null)).offer?.days;
      if (cancelled || !stillEligible() || days == null || days <= 0) return null;
      return days;
    }

    try {
      return await lookup().timeout(
        _trialLabelTimeout,
        onTimeout: () {
          cancelled = true;
          return null;
        },
      );
    } catch (error) {
      cancelled = true;
      logger.d('No free trial for a button: $error');
      return null;
    }
  }

  Future<PaywallResultValue> _present({
    required String placement,
    required String source,
    required bool quietWhenUnavailable,
    AppLocalizations? messages,
    BuildContext? context,
    bool Function()? canPresent,
    VoidCallback? onOpening,
    VoidCallback? onPresented,
  }) async {
    if (canPresent != null && !canPresent()) return PaywallResultValue.notPresented;
    final String normalizedPlacement = placement.trim().isEmpty ? PaywallPlacement.mainUpsell : placement.trim();
    _logPlacementTriggerContext(placement: normalizedPlacement, source: source);
    if (!_rcPaywallsEnabled) {
      analytics.track(
        PaywallImpressionEvent(
          source: source,
          placement: normalizedPlacement,
          rcOrFallback: RcOrFallbackValue.fallbackOnly,
        ),
      );
    }

    // Without RevenueCat paywalls there is no fallback screen.
    final PaywallResultValue result = _rcPaywallsEnabled
        ? await _presentRevenueCatPaywall(
            placement: normalizedPlacement,
            source: source,
            context: context,
            canPresent: canPresent,
            onOpening: onOpening,
            onPresented: onPresented,
          )
        : PaywallResultValue.notPresented;
    if (_unavailableResults.contains(result)) {
      // Nobody asked for this paywall, so an error about it would only confuse.
      if (quietWhenUnavailable) return result;
      final AppLocalizations localized = messages ?? await loadDeviceAppLocalizations();
      toasts.error(localized.premiumPagePlansUnavailable);
    } else if (result == PaywallResultValue.paymentPending) {
      final AppLocalizations localized = messages ?? await loadDeviceAppLocalizations();
      toasts.info(localized.premiumPaymentPending);
    }
    return result;
  }

  static const Set<PaywallResultValue> _unavailableResults = <PaywallResultValue>{
    PaywallResultValue.notPresented,
    PaywallResultValue.noOffering,
    PaywallResultValue.rcError,
  };

  Future<PaywallResultValue?> presentOrRequireSignIn(
    BuildContext context, {
    required String placement,
    required String source,
  }) async {
    if (!context.mounted) return null;
    final result = await present(
      placement: placement,
      source: source,
      messages: AppLocalizations.of(context),
      context: context,
    );
    return result == PaywallResultValue.guestSignInRequired ? null : result;
  }

  Future<void> recordRewardedAdWatchAndMaybeUpsell({required String source}) async {
    if (app_state.prismUser.premium) {
      _resetAdWatchCounter();
      return;
    }

    final int count = (_settings.get<int>(_adWatchCountKey, defaultValue: 0)) + 1;
    _settings.set(_adWatchCountKey, count);
    final int promptedAtMs = _settings.get<int>(_adWatchPromptedAtKey, defaultValue: 0);
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (count < _adWatchThreshold || nowMs - promptedAtMs < _adWatchPromptGap.inMilliseconds) {
      return;
    }
    _settings.set(_adWatchPromptedAtKey, nowMs);
    await present(placement: PaywallPlacement.afterAdWatch3, source: source);
  }

  void _resetAdWatchCounter() {
    _settings.set(_adWatchCountKey, 0);
    _settings.delete(_adWatchPromptedAtKey);
  }

  void _logPlacementTriggerContext({required String placement, required String source}) {
    switch (placement) {
      case PaywallPlacement.lowBalance:
        analytics.track(SubscriptionTriggerLowBalanceEvent(source: source, placement: placement));
        return;
      case PaywallPlacement.afterAdWatch3:
        analytics.track(SubscriptionTriggerAfterAdWatch3Event(source: source, placement: placement));
        return;
      case PaywallPlacement.uploadLimitReached:
        analytics.track(SubscriptionTriggerUploadLimitBlockEvent(source: source, placement: placement));
        return;
      default:
        return;
    }
  }

  Future<PaywallResultValue> _presentRevenueCatPaywall({
    required String placement,
    required String source,
    BuildContext? context,
    bool Function()? canPresent,
    VoidCallback? onOpening,
    VoidCallback? onPresented,
  }) async {
    final String requestedUserId = app_state.prismUser.id.trim();
    final bool requestedLoggedIn = app_state.prismUser.loggedIn;
    bool isCurrentAccount() =>
        requestedUserId == app_state.prismUser.id.trim() && requestedLoggedIn == app_state.prismUser.loggedIn;
    bool stillEligible() => canPresent?.call() ?? true;
    bool impressionTracked = false;
    int paywallDurationMs = 0;
    Stopwatch? rcStopwatch;
    try {
      await PurchasesService.instance.ensureConfigured(requestedUserId).timeout(_loadTimeout);
      if (!isCurrentAccount()) return PaywallResultValue.error;
      if (!stillEligible()) return PaywallResultValue.notPresented;
      // Never substitute legacy pricing when the v3 catalog is unavailable.
      final Offering? offering = await PurchasesService.instance.proOffering(timeout: _loadTimeout);
      if (!isCurrentAccount()) return PaywallResultValue.error;
      if (!stillEligible()) return PaywallResultValue.notPresented;
      impressionTracked = true;
      analytics.track(
        PaywallImpressionEvent(
          source: source,
          placement: placement,
          rcOrFallback: RcOrFallbackValue.rcAttempt,
          offeringId: offering?.identifier,
        ),
      );
      if (offering == null) {
        analytics.track(
          PaywallResultEvent(
            source: source,
            placement: placement,
            result: PaywallResultValue.noOffering,
            rcOrFallback: RcOrFallbackValue.rc,
            durationMs: 0,
          ),
        );
        return PaywallResultValue.noOffering;
      }

      PaywallResultValue? timelineResult;
      Offering sheetOffering = offering;
      final TrialOfferLookup trial = await _timelineOffer(offering);
      if (!isCurrentAccount()) return PaywallResultValue.error;
      if (!stillEligible()) return PaywallResultValue.notPresented;
      StartupModalSlot.markPromptShown();
      final TrialOffer? trialOffer = trial.offer;
      final BuildContext? timelineContext = navigatorContext?.call() ?? context;
      if (trialOffer != null && timelineContext != null && timelineContext.mounted) {
        final timeline = await _presentTrialTimeline(
          timelineContext,
          offer: trialOffer,
          placement: placement,
          source: source,
          isCurrentAccount: isCurrentAccount,
          stillEligible: stillEligible,
          onPresented: onPresented,
        );
        timelineResult = timeline.result;
        paywallDurationMs += timeline.durationMs;
        // The trial purchase refreshes the offering, so "See all plans" must show that one, not the stale one.
        sheetOffering = timeline.offering ?? sheetOffering;
        if (!isCurrentAccount()) return PaywallResultValue.error;
        if (timelineResult == PaywallResultValue.cancelled) {
          analytics.track(
            PaywallResultEvent(
              source: source,
              placement: placement,
              result: PaywallResultValue.cancelled,
              rcOrFallback: RcOrFallbackValue.rc,
              selectedOffering: sheetOffering.identifier,
              durationMs: paywallDurationMs,
            ),
          );
          return isCurrentAccount() ? PaywallResultValue.cancelled : PaywallResultValue.error;
        }
      } else if (trial.reason != null && trial.reason != TrialUnavailableReason.noAnnualPackage) {
        analytics.track(TrialNotEligibleShownEvent(source: source, placement: placement, reason: trial.reason!.name));
      }

      if (!isCurrentAccount()) return PaywallResultValue.error;
      final PaywallResultValue resultValue;
      if (timelineResult != null) {
        resultValue = timelineResult;
      } else if (!stillEligible()) {
        // The trial page can stay open for a long time before "See all plans".
        resultValue = PaywallResultValue.notPresented;
      } else {
        // RevenueCat presents a separate native PaywallActivity on Android, which pauses Flutter's lifecycle.
        // A plain Stopwatch keeps running across that native handoff so paywall_result.duration_ms is accurate.
        rcStopwatch = rcStopwatchFactory()..start();
        try {
          resultValue = await _presentRevenueCatSheet(
            sheetOffering,
            placement: placement,
            source: source,
            onOpening: onOpening,
            onPresented: onPresented,
          );
        } finally {
          rcStopwatch.stop();
          paywallDurationMs += rcStopwatch.elapsedMilliseconds;
          rcStopwatch = null;
        }
      }
      if (resultValue == PaywallResultValue.notPresented ||
          resultValue == PaywallResultValue.error ||
          resultValue == PaywallResultValue.paymentPending) {
        analytics.track(
          PaywallResultEvent(
            source: source,
            placement: placement,
            result: resultValue,
            rcOrFallback: RcOrFallbackValue.rc,
            selectedOffering: sheetOffering.identifier,
            durationMs: paywallDurationMs,
          ),
        );
        return isCurrentAccount() ? resultValue : PaywallResultValue.error;
      }

      final bool completed = resultValue == PaywallResultValue.purchased || resultValue == PaywallResultValue.restored;
      final PurchaseEntitlementStatus status = isCurrentAccount() && completed
          ? await PurchasesService.instance.checkPurchaseEntitlement()
          : PurchaseEntitlementStatus.none;
      final bool confirmedForCurrentAccount = isCurrentAccount() && status == PurchaseEntitlementStatus.serverConfirmed;
      if (confirmedForCurrentAccount) {
        _resetAdWatchCounter();
      }

      analytics.track(
        PaywallResultEvent(
          source: source,
          placement: placement,
          result: resultValue,
          selectedOffering: sheetOffering.identifier,
          entitlementSynced: confirmedForCurrentAccount ? 1 : 0,
          entitlement: PurchaseConstants.entitlementV3ProAccess,
          rcOrFallback: RcOrFallbackValue.rc,
          durationMs: paywallDurationMs,
        ),
      );
      if (!isCurrentAccount()) return PaywallResultValue.error;
      if (completed && status == PurchaseEntitlementStatus.guestSignInRequired) {
        final AppLocalizations l10n = await loadDeviceAppLocalizations();
        if (!isCurrentAccount()) return PaywallResultValue.error;
        toasts.info(l10n.premiumGuestStorePurchaseActive);
        return PaywallResultValue.guestSignInRequired;
      }
      if (completed && !confirmedForCurrentAccount) {
        final AppLocalizations l10n = await loadDeviceAppLocalizations();
        if (app_state.prismUser.premium) {
          toasts.info(l10n.premiumPurchasePending);
        } else {
          toasts.error(l10n.premiumPurchaseUnconfirmed);
        }
        return PaywallResultValue.error;
      }
      return resultValue;
    } catch (error) {
      if (rcStopwatch != null) {
        rcStopwatch.stop();
        paywallDurationMs += rcStopwatch.elapsedMilliseconds;
        rcStopwatch = null;
      }
      if (!isCurrentAccount()) return PaywallResultValue.error;
      if (!impressionTracked) {
        analytics.track(
          PaywallImpressionEvent(source: source, placement: placement, rcOrFallback: RcOrFallbackValue.rcAttempt),
        );
      }
      analytics.track(
        PaywallResultEvent(
          source: source,
          placement: placement,
          result: PaywallResultValue.rcError,
          error: analyticsErrorCode(error),
          rcOrFallback: RcOrFallbackValue.rc,
          durationMs: paywallDurationMs,
        ),
      );
      return PaywallResultValue.rcError;
    }
  }

  Future<PaywallResultValue> _presentRevenueCatSheet(
    Offering offering, {
    required String placement,
    required String source,
    VoidCallback? onOpening,
    VoidCallback? onPresented,
  }) async {
    Package? selectedPackage;
    PurchasesErrorCode? lastPurchaseError;
    onOpening?.call();
    final PaywallResult paywallResult = await RevenueCatUI.presentPaywall(
      offering: offering,
      onPurchaseStarted: (package) {
        selectedPackage = package;
        // Android can end the app behind the store's own page, so this must not wait for the result.
        onPresented?.call();
      },
      onPurchaseError: (PurchasesError error) => lastPurchaseError = error.code,
      onRestoreError: (_) => lastPurchaseError = null,
      onPurchaseCompleted: (customerInfo, transaction) =>
          _recordVerifiedPurchase(transaction, selectedPackage, customerInfo, source: source, placement: placement),
      onRestoreCompleted: (customerInfo) {
        for (final event in restoredPurchaseEvents(
          customerInfo.entitlements.active.values.map((e) => e.productIdentifier),
        )) {
          analytics.track(event);
        }
      },
      customVariables: <String, CustomVariableValue>{
        'placement': CustomVariableValue.string(placement),
        'source': CustomVariableValue.string(source),
      },
    );
    final PaywallResultValue result = paywallResultValueFromSdkName(paywallResult.name);
    if (result != PaywallResultValue.notPresented) onPresented?.call();
    // The SDK has no pending result. A pending store payment arrives as an error, and Pro unlocks when it clears.
    return result == PaywallResultValue.error && lastPurchaseError == PurchasesErrorCode.paymentPendingError
        ? PaywallResultValue.paymentPending
        : result;
  }

  void _recordVerifiedPurchase(
    StoreTransaction transaction,
    Package? selectedPackage,
    CustomerInfo customerInfo, {
    required String source,
    required String placement,
  }) {
    const String transactionKey = 'analytics_verified_purchase_transactions';
    final List<String> recorded = List<String>.from(
      _settings.get<List<Object?>>(transactionKey, defaultValue: const <Object?>[]),
    );
    final events = verifiedPurchaseEvents(
      transaction: transaction,
      selectedPackage: selectedPackage,
      recordedTransactions: recorded,
      source: source,
      placement: placement,
      subscriptionTier: PurchasesService.instance.tierFromCustomerInfo(customerInfo).name,
      freeTrial: startsFreeTrial(customerInfo, transaction.productIdentifier),
    );
    if (events.isEmpty) return;
    _settings.set(transactionKey, recorded);
    for (final event in events) {
      analytics.track(event);
    }
  }

  /// Starting the trial buys the annual package from the timeline. "See all plans" returns null, so the RevenueCat
  /// paywall shows next.
  Future<({PaywallResultValue? result, Offering? offering, int durationMs})> _presentTrialTimeline(
    BuildContext context, {
    required TrialOffer offer,
    required String placement,
    required String source,
    required bool Function() isCurrentAccount,
    required bool Function() stillEligible,
    VoidCallback? onPresented,
  }) async {
    if (!context.mounted || !isCurrentAccount()) return (result: null, offering: null, durationMs: 0);
    if (!stillEligible()) return (result: PaywallResultValue.notPresented, offering: null, durationMs: 0);
    // The reminder is on by default on the page. No wait between the checks above and the page: a page that does not
    // open must not turn it on, and starting the trial stores the choice again.
    unawaited(
      TrialReminder.instance.setOptIn(true).catchError((Object error, StackTrace stackTrace) {
        logger.w('Could not store the default trial reminder choice.', error: error, stackTrace: stackTrace);
      }),
    );
    analytics.track(
      TrialTimelineShownEvent(source: source, placement: placement, productId: offer.productId, trialDays: offer.days),
    );
    onPresented?.call();
    final LifecycleDwellSession timelineDwell = LifecycleDwellSession(clock: dwellClock)
      ..attach()
      ..start();
    try {
      Future<PaywallResultValue>? purchaseInFlight;
      Offering? refreshedOffering;
      final TrialTimelineChoice? choice = await Navigator.of(context, rootNavigator: true).push<TrialTimelineChoice>(
        MaterialPageRoute<TrialTimelineChoice>(
          settings: const RouteSettings(name: 'trial_timeline'),
          fullscreenDialog: true,
          builder: (BuildContext pageContext) => TrialTimelinePage(
            offer: offer,
            onReminderToggled: (bool enabled) {
              analytics.track(TrialReminderToggledEvent(enabled: enabled));
              unawaited(TrialReminder.instance.setOptIn(enabled));
            },
            onStartTrial: ({required bool remind}) async {
              final Future<PaywallResultValue> purchase = purchaseInFlight = _purchaseTrial(
                offer,
                remind: remind,
                placement: placement,
                source: source,
                timelineDwell: timelineDwell,
                isCurrentAccount: isCurrentAccount,
                onOfferingRefreshed: (Offering refreshed) => refreshedOffering = refreshed,
                isTimelineCurrent: () => pageContext.mounted && ModalRoute.of(pageContext)?.isCurrent == true,
                dismissTimeline: (TrialTimelineChoice choice) {
                  if (pageContext.mounted && ModalRoute.of(pageContext)?.isCurrent == true) {
                    Navigator.of(pageContext, rootNavigator: true).pop(choice);
                  }
                },
              );
              return await purchase == PaywallResultValue.purchased;
            },
          ),
        ),
      );
      // The page is gone now. Work that still runs for it is not time spent on it. Late purchase events still read the
      // stopped value.
      timelineDwell.setVisible(false);
      final int durationMs = timelineDwell.elapsedMs;
      if (choice == TrialTimelineChoice.closed || choice == null) {
        final PaywallResultValue finalResult = await purchaseInFlight ?? PaywallResultValue.cancelled;
        final TrialTimelineActionValue action = switch (finalResult) {
          PaywallResultValue.purchased => TrialTimelineActionValue.continueTrial,
          PaywallResultValue.paymentPending => TrialTimelineActionValue.paymentPending,
          _ => TrialTimelineActionValue.closed,
        };
        analytics.track(
          TrialTimelineActionEvent(
            source: source,
            placement: placement,
            productId: offer.productId,
            action: action,
            durationMs: durationMs,
          ),
        );
        return (result: finalResult, offering: refreshedOffering, durationMs: durationMs);
      }
      final TrialTimelineActionValue action = switch (choice) {
        TrialTimelineChoice.started => TrialTimelineActionValue.continueTrial,
        TrialTimelineChoice.seeAllPlans => TrialTimelineActionValue.seeAllPlans,
        TrialTimelineChoice.closed => TrialTimelineActionValue.closed,
      };
      analytics.track(
        TrialTimelineActionEvent(
          source: source,
          placement: placement,
          productId: offer.productId,
          action: action,
          durationMs: durationMs,
        ),
      );
      final PaywallResultValue? result = switch (choice) {
        TrialTimelineChoice.started => PaywallResultValue.purchased,
        TrialTimelineChoice.seeAllPlans => null,
        TrialTimelineChoice.closed => PaywallResultValue.cancelled,
      };
      return (result: result, offering: refreshedOffering, durationMs: durationMs);
    } finally {
      timelineDwell.dispose();
    }
  }

  Future<PaywallResultValue> _purchaseTrial(
    TrialOffer offer, {
    required bool remind,
    required String placement,
    required String source,
    required LifecycleDwellSession timelineDwell,
    required bool Function() isCurrentAccount,
    required bool Function() isTimelineCurrent,
    required ValueChanged<TrialTimelineChoice> dismissTimeline,
    required ValueChanged<Offering> onOfferingRefreshed,
  }) async {
    if (!isCurrentAccount()) {
      dismissTimeline(TrialTimelineChoice.closed);
      return PaywallResultValue.cancelled;
    }
    try {
      await TrialReminder.instance.setOptIn(remind);
      if (!isCurrentAccount()) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.cancelled;
      }
      Offering? latestOffering;
      try {
        latestOffering = await PurchasesService.instance.proOffering(timeout: _loadTimeout);
      } on TimeoutException {
        latestOffering = null;
      }
      if (!isCurrentAccount()) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.cancelled;
      }
      if (!isTimelineCurrent()) return PaywallResultValue.cancelled;
      if (latestOffering != null) onOfferingRefreshed(latestOffering);
      final Future<TrialOfferLookup> Function(Offering) lookupTrialOffer =
          trialOfferLookupOverride ?? PurchasesService.instance.trialOffer;
      final TrialOfferLookup? latestLookup = latestOffering == null
          ? null
          : await lookupTrialOffer(
              latestOffering,
            ).timeout(_loadTimeout, onTimeout: () => (offer: null, reason: TrialUnavailableReason.eligibilityUnknown));
      if (!isCurrentAccount()) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.cancelled;
      }
      if (!isTimelineCurrent()) return PaywallResultValue.cancelled;
      final TrialOffer? latestOffer = latestLookup?.offer;
      if (latestOffer == null) {
        analytics.track(
          TrialNotEligibleShownEvent(
            source: source,
            placement: placement,
            reason: latestLookup?.reason?.name ?? TrialUnavailableReason.eligibilityUnknown.name,
          ),
        );
        dismissTimeline(TrialTimelineChoice.seeAllPlans);
        return PaywallResultValue.cancelled;
      }
      if (latestOffer.productId != offer.productId ||
          latestOffer.days != offer.days ||
          latestOffer.priceString != offer.priceString) {
        dismissTimeline(TrialTimelineChoice.seeAllPlans);
        return PaywallResultValue.cancelled;
      }
      if (!isTimelineCurrent()) return PaywallResultValue.cancelled;

      final PurchaseResult result = await Purchases.purchase(PurchaseParams.package(latestOffer.package));
      final bool currentAccount = isCurrentAccount();
      if (currentAccount) {
        _recordVerifiedPurchase(
          result.storeTransaction,
          latestOffer.package,
          result.customerInfo,
          source: source,
          placement: placement,
        );
      }
      if (remind && currentAccount) {
        final Future<bool> permissionRequest = const NotificationPermissionGateway().request();
        try {
          await permissionRequest.timeout(_permissionRequestTimeout);
        } on TimeoutException {
          _refreshReminderAfterPermissionRequest(permissionRequest, isCurrentAccount: isCurrentAccount);
        } catch (error) {
          logger.w('Notification permission request failed.', error: error);
        }
      }
      return PaywallResultValue.purchased;
    } on PlatformException catch (error) {
      if (!isCurrentAccount()) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.cancelled;
      }
      final int? code = int.tryParse(error.code);
      if (code == PurchasesErrorCode.purchaseCancelledError.index) {
        analytics.track(
          TrialTimelineActionEvent(
            source: source,
            placement: placement,
            productId: offer.productId,
            action: TrialTimelineActionValue.purchaseCancelled,
            durationMs: timelineDwell.elapsedMs,
          ),
        );
        return PaywallResultValue.cancelled;
      }
      if (code == PurchasesErrorCode.paymentPendingError.index) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.paymentPending;
      }
      analytics.track(
        TrialTimelineActionEvent(
          source: source,
          placement: placement,
          productId: offer.productId,
          action: TrialTimelineActionValue.error,
          durationMs: timelineDwell.elapsedMs,
          errorCode: analyticsErrorCode(error),
        ),
      );
      await _showTrialPurchaseFailure(error, StackTrace.current, isCurrentAccount: isCurrentAccount);
      return PaywallResultValue.cancelled;
    } catch (error, stackTrace) {
      if (!isCurrentAccount()) {
        dismissTimeline(TrialTimelineChoice.closed);
        return PaywallResultValue.cancelled;
      }
      analytics.track(
        TrialTimelineActionEvent(
          source: source,
          placement: placement,
          productId: offer.productId,
          action: TrialTimelineActionValue.error,
          durationMs: timelineDwell.elapsedMs,
          errorCode: analyticsErrorCode(error),
        ),
      );
      await _showTrialPurchaseFailure(error, stackTrace, isCurrentAccount: isCurrentAccount);
      return PaywallResultValue.cancelled;
    }
  }

  void _refreshReminderAfterPermissionRequest(
    Future<bool> permissionRequest, {
    required bool Function() isCurrentAccount,
  }) {
    unawaited(
      permissionRequest
          .then((_) async {
            if (!isCurrentAccount()) return;
            PurchasesService.instance.invalidateAppliedCustomerInfo();
            await PurchasesService.instance.checkAndPersistPremium();
          })
          .catchError((Object error, StackTrace stackTrace) {
            logger.w(
              'Unable to refresh trial reminder after permission request.',
              error: error,
              stackTrace: stackTrace,
            );
          }),
    );
  }

  Future<void> _showTrialPurchaseFailure(
    Object error,
    StackTrace stackTrace, {
    required bool Function() isCurrentAccount,
  }) async {
    logger.w('Trial purchase failed.', error: error, stackTrace: stackTrace);
    try {
      if (!isCurrentAccount()) return;
      final AppLocalizations l10n = await loadDeviceAppLocalizations();
      if (!isCurrentAccount()) return;
      toasts.error(l10n.trialTimelineStartFailed);
    } catch (localizationError, localizationStackTrace) {
      logger.w(
        'Unable to show the trial purchase error.',
        error: localizationError,
        stackTrace: localizationStackTrace,
      );
    }
  }
}
