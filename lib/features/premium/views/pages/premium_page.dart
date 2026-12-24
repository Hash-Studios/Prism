import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/manage_subscription.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/purchases/restore_message.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/creator_walls/domain/creator_walls_flag.dart';
import 'package:Prism/features/premium/views/widgets/plan_label.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

@RoutePage()
class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key});

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> {
  bool _presenting = false;
  bool _unavailable = false;
  bool _restoring = false;
  StreamSubscription<Object?>? _session;

  @override
  void initState() {
    super.initState();
    // Pro can end or start with no plan before or after it, and the session stream is the only signal for that.
    if (getIt.isRegistered<SessionRepository>()) {
      _session = getIt<SessionRepository>().watchCurrentUser().skip(1).listen((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    unawaited(_session?.cancel());
    super.dispose();
  }

  Future<void> _viewPlans() async {
    if (_presenting) return;
    final bool wasUnavailable = _unavailable;
    unawaited(
      analytics.track(
        PremiumPageCtaEvent(
          cta: PremiumCtaValue.upgrade,
          surface: 'premium_page',
          isTrialActive: false,
          unavailableRetry: wasUnavailable,
        ),
      ),
    );
    setState(() {
      _presenting = true;
      _unavailable = false;
    });
    try {
      final PaywallResultValue? result = await PaywallOrchestrator.instance.presentOrRequireSignIn(
        context,
        placement: PaywallPlacement.mainUpsell,
        source: 'premium_page',
      );
      if (mounted) {
        setState(() {
          _unavailable = <PaywallResultValue>{
            PaywallResultValue.notPresented,
            PaywallResultValue.noOffering,
            PaywallResultValue.rcError,
            PaywallResultValue.error,
          }.contains(result);
        });
      }
    } finally {
      if (mounted) setState(() => _presenting = false);
    }
  }

  // Same outcomes and messages as Restore purchases in Settings.
  Future<void> _restore() async {
    if (_restoring) return;
    unawaited(
      analytics.track(
        const PremiumPageCtaEvent(cta: PremiumCtaValue.restore, surface: 'premium_page', isTrialActive: false),
      ),
    );
    setState(() => _restoring = true);
    try {
      if (!await requireSignedInAction(context) || !mounted) {
        unawaited(analytics.track(const PremiumRestoreResultEvent(result: 'sign_in_cancelled')));
        return;
      }
      await _restoreSignedIn();
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _restoreSignedIn() async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final String requestedUserId = app_state.prismUser.id.trim();
    final bool requestedLoggedIn = app_state.prismUser.loggedIn;
    bool isCurrentAccount() =>
        requestedUserId == app_state.prismUser.id.trim() && requestedLoggedIn == app_state.prismUser.loggedIn;
    final AppLocalizations l10n = context.l10n;
    try {
      final PurchaseEntitlementStatus status = await PurchasesService.instance.restore();
      if (!isCurrentAccount()) return;
      if (status == PurchaseEntitlementStatus.serverConfirmed) {
        unawaited(
          analytics.track(PremiumRestoreResultEvent(result: 'confirmed', durationMs: stopwatch.elapsedMilliseconds)),
        );
        if (mounted) toasts.success(l10n.accountPurchasesRestored);
      } else if (status == PurchaseEntitlementStatus.guestSignInRequired) {
        unawaited(
          analytics.track(PremiumRestoreResultEvent(result: 'guest', durationMs: stopwatch.elapsedMilliseconds)),
        );
        if (mounted) toasts.success(l10n.premiumGuestStorePurchaseActive);
      } else if (app_state.prismUser.premium) {
        unawaited(
          analytics.track(PremiumRestoreResultEvent(result: 'pending', durationMs: stopwatch.elapsedMilliseconds)),
        );
        if (mounted) toasts.success(l10n.accountPurchasesRestoredPending);
      } else {
        unawaited(
          analytics.track(PremiumRestoreResultEvent(result: 'none', durationMs: stopwatch.elapsedMilliseconds)),
        );
        if (mounted) toasts.error(l10n.accountNoPurchasesToRestore);
      }
    } catch (error) {
      if (isCurrentAccount()) {
        unawaited(
          analytics.track(PremiumRestoreResultEvent(result: 'error', durationMs: stopwatch.elapsedMilliseconds)),
        );
        if (mounted) toasts.error(restoreErrorMessage(l10n, error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final PurchasesService purchases = PurchasesService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[purchases.activeTrial, purchases.activePlan]),
      builder: (BuildContext context, _) =>
          _build(context, l10n, purchases.activeTrial.value, purchases.activePlan.value),
    );
  }

  void _manage(AppLocalizations l10n, {required bool isTrialActive}) {
    unawaited(
      analytics.track(
        PremiumPageCtaEvent(cta: PremiumCtaValue.manage, surface: 'premium_page', isTrialActive: isTrialActive),
      ),
    );
    openManageSubscription(l10n);
  }

  Widget _build(BuildContext context, AppLocalizations l10n, ActiveTrial? trial, ActivePlan? plan) {
    final bool isPro = trial == null && app_state.prismUser.premium;
    // The plan is unknown until RevenueCat answers. The stored tier still tells a lifetime buyer apart.
    final bool canManage = plan == null
        ? app_state.prismUser.subscriptionTier != SubscriptionTier.lifetime.name
        : plan.billingStore != null;
    final String? otherStore = trial != null || isPro ? otherStoreMessage(l10n) : null;
    final String? planName = isPro && plan != null ? planLabel(l10n, plan.period) : null;
    final DateTime? planEndsAt = isPro ? plan?.endsAt : null;
    final Widget manageButton = PrismButton(
      label: l10n.accountManageSubscription,
      variant: PrismButtonVariant.tonal,
      expand: true,
      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
      onPressed: () => _manage(l10n, isTrialActive: trial != null),
    );
    final List<(IconData, String, String?)> benefits = <(IconData, String, String?)>[
      (
        Icons.collections_rounded,
        l10n.premiumBenefitWalls,
        CreatorWallsFlag.enabled ? l10n.premiumBenefitWallsNote : null,
      ),
      (Icons.download_rounded, l10n.premiumBenefitFree, null),
      (Icons.casino_rounded, l10n.premiumBenefitSpin, null),
      (Icons.autorenew_rounded, l10n.premiumBenefitAutomation, null),
      (Icons.animation_rounded, l10n.premiumBenefitLiveStyles, null),
      (Icons.auto_awesome_rounded, l10n.premiumBenefitAiClean, null),
    ];
    return PrismPage(
      title: l10n.premiumPageTitle,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          PrismSpace.page,
          PrismSpace.xs,
          PrismSpace.page,
          PrismSpace.xl + (trial == null || otherStore != null ? MediaQuery.paddingOf(context).bottom : 0),
        ),
        children: <Widget>[
          // A short banner, so View plans and Restore purchases stay above the fold on a 852 point phone.
          SizedBox(height: 104, child: CoverMosaic(seed: l10n.premiumPageTitle)),
          const SizedBox(height: PrismSpace.md),
          Text(isPro ? l10n.premiumActiveHeadline : l10n.premiumPageHeadline, style: PrismTextStyles.display(context)),
          if (trial != null) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: PrismTag(
                label: l10n.premiumTrialEnds(DateFormat.yMMMd(l10n.localeName).format(trial.endsAt.toLocal())),
                tone: PrismTone.accent,
                icon: Icons.schedule_rounded,
              ),
            ),
            if (!trial.willRenew) ...<Widget>[
              const SizedBox(height: PrismSpace.xs),
              Text(l10n.premiumTrialAutoRenewOff, style: PrismTextStyles.body(context)),
            ],
          ],
          if (planName != null) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: PrismTag(label: planName, tone: PrismTone.accent, icon: Icons.workspace_premium_rounded),
            ),
          ],
          if (plan != null && planEndsAt != null && planEndsAt.isAfter(DateTime.now())) ...<Widget>[
            const SizedBox(height: PrismSpace.xs),
            Text(_planDate(l10n, planEndsAt, willRenew: plan.willRenew), style: PrismTextStyles.body(context)),
          ],
          if (otherStore != null) ...<Widget>[
            const SizedBox(height: PrismSpace.xs),
            Text(otherStore, style: PrismTextStyles.body(context)),
          ],
          const SizedBox(height: PrismSpace.xl),
          PrismGroup(
            children: <Widget>[
              for (final (IconData icon, String title, String? note) in benefits)
                PrismRow(icon: icon, title: title, subtitle: note),
            ],
          ),
          // The page is short, so the actions follow the benefits instead of sitting in a bottom bar.
          if (isPro && canManage && otherStore == null) ...<Widget>[
            const SizedBox(height: PrismSpace.xl),
            manageButton,
          ],
          if (trial == null && !isPro) ...<Widget>[
            const SizedBox(height: PrismSpace.xl),
            if (_unavailable) ...<Widget>[
              Text(l10n.premiumPagePlansUnavailable, textAlign: TextAlign.center, style: PrismTextStyles.body(context)),
              const SizedBox(height: PrismSpace.sm),
            ],
            PrismButton(
              label: _unavailable ? l10n.premiumPageTryAgain : l10n.premiumPageViewPlans,
              loading: _presenting,
              expand: true,
              onPressed: _viewPlans,
            ),
          ],
          // A guest with a store purchase still needs Restore, because it signs them in and puts Pro on the account.
          if (trial == null && (!isPro || !app_state.prismUser.loggedIn)) ...<Widget>[
            const SizedBox(height: PrismSpace.xxs),
            PrismButton(
              label: l10n.accountRestorePurchases,
              haptic: false,
              variant: PrismButtonVariant.ghost,
              loading: _restoring,
              expand: true,
              onPressed: _restore,
            ),
          ],
          if (trial == null && !isPro && defaultTargetPlatform == TargetPlatform.android) ...<Widget>[
            const SizedBox(height: PrismSpace.xs),
            Text(l10n.premiumTrialPlayRule, textAlign: TextAlign.center, style: PrismTextStyles.caption(context)),
          ],
        ],
      ),
      bottomBar: trial == null || otherStore != null ? null : manageButton,
    );
  }

  String _planDate(AppLocalizations l10n, DateTime endsAt, {required bool willRenew}) {
    final String date = DateFormat.yMMMd(l10n.localeName).format(endsAt.toLocal());
    return willRenew ? l10n.premiumPlanRenews(date) : l10n.premiumPlanEnds(date);
  }
}
