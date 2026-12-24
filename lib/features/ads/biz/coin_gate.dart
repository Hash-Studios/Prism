import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/biz/bloc/ads_bloc.j.dart';
import 'package:Prism/features/ads/biz/coin_gate_port.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum CoinGateResult {
  /// Coins were spent and the action succeeded.
  performed,

  /// Premium user: the action ran without a charge.
  performedFree,

  /// The user dismissed the prompt, chose to upgrade, or the ad was not credited.
  cancelled,

  /// The balance is too low and the user did not top up.
  insufficient,

  /// The spend call failed. The caller did not receive a confirmed charge.
  spendFailed,

  /// The action failed after a charge and the coins were refunded.
  failedRefunded,

  /// The action failed and no refund happened (free action, or the refund did not confirm).
  failedNotRefunded,
}

/// What the user picked in the gate prompt.
enum CoinGateChoice {
  /// Spend coins now.
  spend,

  /// Watch an ad, then retry the spend.
  watchAd,

  /// Open the paywall.
  upgrade,

  /// Open coin packs / rewards to get more coins.
  getCoins,

  /// Stop.
  cancel,

  /// Nudge only: carry on as if the nudge was not shown.
  proceed,
}

enum CoinGatePhase { nudge, insufficient }

class CoinGatePrompt {
  const CoinGatePrompt({
    required this.phase,
    required this.cost,
    required this.balance,
    this.adsAllowed = true,
    this.adsRemaining,
    this.noFill = false,
  });

  final CoinGatePhase phase;
  final int cost;
  final int balance;

  /// False when the user refused ad consent. The prompt must not offer an ad.
  final bool adsAllowed;

  /// Rewarded ads left today, when known.
  final int? adsRemaining;

  /// True for a short time after an ad request found no ad. See [CoinGate.noFillRecently].
  final bool noFill;

  /// Coins the user still lacks. Zero when the balance covers the cost.
  int get missing => (cost - balance).clamp(0, cost);

  /// Whether the prompt may offer a rewarded ad: consent is given, the daily limit is not reached and the last request
  /// did not just find no ad.
  bool get canWatchAd => adsAllowed && !noFill && (adsRemaining ?? 1) > 0;

  /// Whether the prompt should say that no ad is available, because only that hides the ad.
  bool get adUnavailable => adsAllowed && noFill && (adsRemaining ?? 1) > 0;

  bool get canSpend => balance >= cost;
}

/// The analytics `sourceTag` strings for each step. Keep them stable: dashboards read them.
class CoinGateTags {
  const CoinGateTags({
    required this.spend,
    required this.ad,
    required this.insufficient,
    this.nudge,
    this.promptSpend,
    this.nudgeSpend,
    this.retrySpend,
  });

  final String spend;
  final String ad;

  /// Logged when the pre-spend nudge shows. Defaults to [insufficient].
  final String? nudge;

  /// Spend tag when the user explicitly picks spend in a prompt.
  final String? promptSpend;

  /// Logged when the spend is refused for low balance and the prompt shows.
  final String insufficient;

  /// Spend tag when the user explicitly chooses to spend. Defaults to the phase-specific tag.
  final String? nudgeSpend;

  /// Spend tag for the retry after a rewarded ad. Defaults to [spend].
  final String? retrySpend;
}

class CoinGateSpec {
  const CoinGateSpec({
    required this.action,
    required this.tags,
    required this.upsellSource,
    required this.upgradeSource,
    required this.perform,
    required this.choose,
    required this.isMounted,
    this.resolvePrompt,
    this.reason,
    this.label,
    this.pendingDownloadLink,
    this.spend,
    this.nudgeBelow,
    this.confirmFirst = false,
    this.toastWhenInsufficient = false,
    this.logInsufficientOnlyWhenLow = false,
    this.precheckBalance = false,
    this.repromptOnNudgeSpendInsufficient = true,
    this.creditAfterUnmount = true,
    this.refundOnFailure = true,
    this.adErrorMessage,
    this.spendErrorMessage,
    this.describeSpendError,
    this.failureLabel,
    this.refundReason = 'download_failed_refund',
    this.onAttempt,
    this.onWatchChosen,
    this.onPaid,
    this.onSpent,
    this.retrySpec,
    this.premiumBypass = true,
    this.trackPromptAnalytics = true,
  });

  final CoinSpendAction action;
  final CoinGateTags tags;

  /// Source for the "3rd ad watched" paywall upsell.
  final String upsellSource;
  final String upgradeSource;

  /// The gated work. Return false (or throw) when it failed; the gate attempts a refund for a confirmed charge if enabled.
  final Future<bool> Function() perform;

  /// Shows the caller's sheet. The gate logs the nudge event before calling it.
  final Future<CoinGateChoice> Function(CoinGatePrompt prompt) choose;
  final bool Function() isMounted;

  /// Optional override that adjusts the prompt (e.g. server-quoted cost/balance) before analytics and [choose].
  final CoinGatePrompt Function(CoinGatePrompt prompt)? resolvePrompt;
  final String? reason;

  /// Text for the coin history row of this spend.
  final String? label;

  /// Marks the spend as a download of this link, so a download that never finishes is refunded.
  final String? pendingDownloadLink;

  /// Replaces the plain coin spend (for example the 24h preview unlock).
  final Future<CoinMutationResult> Function(String sourceTag)? spend;

  /// Show the nudge first when the balance is below this.
  final int? nudgeBelow;

  /// Show the nudge first even when the balance is fine.
  final bool confirmFirst;

  /// Toast "Need N more coins." before re-prompting after a refused spend.
  final bool toastWhenInsufficient;

  /// Preserve callers that log an insufficient prompt only while the local balance is below cost.
  final bool logInsufficientOnlyWhenLow;

  /// Open the insufficient prompt instead of attempting an initial spend when the visible balance is short.
  final bool precheckBalance;

  /// Reopen the low-balance prompt if a nudge's spend choice is refused.
  final bool repromptOnNudgeSpendInsufficient;

  /// Keep rewarded-ad crediting after dismissal except for flows that historically stopped on unmount.
  final bool creditAfterUnmount;

  /// Disable refunds when the spend callable grants access and the gated work only navigates.
  final bool refundOnFailure;

  /// Error text for rewarded-ad credit or upsell exceptions. Unchanged credits use the standard credit error.
  final String? adErrorMessage;
  final String? spendErrorMessage;

  /// The message for a spend that failed, with the error if there is one. Null falls back to [spendErrorMessage].
  final Future<String?> Function(Object? error)? describeSpendError;
  final String? failureLabel;
  final String refundReason;
  final void Function(String spendTag)? onAttempt;
  final VoidCallback? onWatchChosen;

  /// Called with the ledger id of a tracked download right after its charge, before the mounted check, so a caller that
  /// has left the screen still learns it. The gate settles that id on every way out: [perform] succeeded or a refund was
  /// confirmed clears it, anything else releases it to recovery.
  final void Function(String txId)? onPaid;

  /// Called when coins really left the balance, before [perform].
  final void Function(String spendTag, CoinMutationResult result)? onSpent;

  /// Build the next gate attempt after an ad was credited. Null means try once, then return if still insufficient.
  final CoinGateSpec Function()? retrySpec;

  /// False makes Pro users go through the spend too, for sinks that Pro pays for.
  final bool premiumBypass;

  /// False suppresses `coin_gate_shown` / `coin_gate_choice` when a non-interactive caller runs without a sheet.
  final bool trackPromptAnalytics;
}

/// Sheets the home tabs open with no tap, often when the app resumes after an ad. The user did not leave the page.
const Set<String> _selfOpenedSheets = <String>{
  'badge_celebrate_sheet',
  'daily_claim_sheet',
  'daily_moment_sheet',
  'store_update_sheet',
};

bool _isUnderSelfOpenedSheet(Route<Object?> route) {
  String? top;
  // Reads the top route. It pops nothing, because the first answer is true.
  route.navigator?.popUntil((Route<dynamic> candidate) {
    top = candidate.settings.name;
    return true;
  });
  return _selfOpenedSheets.contains(top);
}

/// True when the user has no other page, sheet or tab over the page of [context], in its navigator and in the outer
/// ones. The tab stack hides a tab without pausing its tickers, so [Visibility] is checked too.
bool _isPageOnTop(BuildContext context) {
  if (!context.mounted || !TickerMode.getValuesNotifier(context).value.enabled || !Visibility.of(context)) return false;
  ModalRoute<Object?>? route = ModalRoute.of(context);
  while (route != null) {
    if (!route.isCurrent && !_isUnderSelfOpenedSheet(route)) return false;
    final BuildContext? navigator = route.navigator?.context;
    route = navigator == null ? null : ModalRoute.of(navigator);
  }
  return true;
}

/// One place for the premium bypass, spend, low-balance sheet, rewarded ad, credit, retry, refund sequence.
class CoinGate {
  CoinGate(this._port, {AppLocalizations? l10n}) : _l10n = l10n ?? AppLocalizationsEn();

  factory CoinGate.forContext(BuildContext context) => CoinGate(
    AppCoinGatePort(
      () => context.read<AdsBloc>(),
      isPresentationCurrent: () => context.mounted,
      isPageOnTop: () => _isPageOnTop(context),
      confirmRewardQuote: (rewardCoins) async {
        if (!context.mounted) return false;
        final int estimated = CoinsService.instance.adsRewardNow;
        unawaited(
          analytics.track(
            CoinGateRewardQuoteEvent(outcome: 'shown', rewardCoins: rewardCoins, estimatedCoins: estimated),
          ),
        );
        final bool accepted =
            await showPrismSheet<bool>(
              context,
              routeName: 'reward_quote_sheet',
              builder: (sheetContext) => PrismSheetBody(
                title: sheetContext.l10n.economyWatchAdForCoins(rewardCoins),
                actions: <Widget>[
                  PrismButton(
                    label: sheetContext.l10n.economyWatchAdForCoins(rewardCoins),
                    expand: true,
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                  ),
                  PrismButton(
                    label: sheetContext.l10n.coreCancel,
                    expand: true,
                    variant: PrismButtonVariant.tonal,
                    onPressed: () => Navigator.of(sheetContext).pop(false),
                  ),
                ],
              ),
            ) ??
            false;
        unawaited(
          analytics.track(
            CoinGateRewardQuoteEvent(
              outcome: accepted ? 'accepted' : 'cancelled',
              rewardCoins: rewardCoins,
              estimatedCoins: estimated,
            ),
          ),
        );
        return accepted;
      },
    ),
    l10n: context.l10n,
  );

  final CoinGatePort _port;
  final AppLocalizations _l10n;

  /// How long the prompts hide the ad option after a request found no ad.
  static const Duration noFillCooldown = Duration(minutes: 2);

  @visibleForTesting
  static DateTime? lastNoFillAt;

  static bool get noFillRecently {
    final DateTime? at = lastNoFillAt;
    if (at == null) return false;
    final Duration elapsed = DateTime.now().difference(at);
    return !elapsed.isNegative && elapsed < noFillCooldown;
  }

  /// [startInsufficient] opens the low-balance prompt first when the balance is short, as after an ad that did not
  /// cover the cost.
  Future<CoinGateResult> run(CoinGateSpec spec, {bool startInsufficient = false}) async {
    if (!spec.isMounted()) {
      return CoinGateResult.cancelled;
    }
    final String owner = _port.userId;
    bool isStillActive() => spec.isMounted() && _port.userId == owner;
    if (_premiumShortcut(spec)) {
      return await _perform(spec, 'premium_bypass') ? CoinGateResult.performedFree : CoinGateResult.failedNotRefunded;
    }

    final int cost = spec.action.cost();
    CoinGatePrompt? prompt;
    final int? nudgeBelow = spec.nudgeBelow;
    final int balance = _port.balance;
    final bool low = nudgeBelow != null && balance < nudgeBelow;
    final int effectiveCost =
        spec.resolvePrompt
            ?.call(CoinGatePrompt(phase: CoinGatePhase.insufficient, cost: cost, balance: balance))
            .cost ??
        cost;
    if (startInsufficient && balance < effectiveCost) {
      prompt = CoinGatePrompt(phase: CoinGatePhase.insufficient, cost: cost, balance: balance);
    } else if (low || spec.confirmFirst) {
      prompt = CoinGatePrompt(phase: CoinGatePhase.nudge, cost: cost, balance: balance);
    } else if (spec.precheckBalance && balance < cost) {
      prompt = CoinGatePrompt(phase: CoinGatePhase.insufficient, cost: cost, balance: balance);
    }
    String spendTag = spec.tags.spend;

    while (true) {
      if (_premiumShortcut(spec)) {
        return await _perform(spec, 'premium_bypass') ? CoinGateResult.performedFree : CoinGateResult.failedNotRefunded;
      }
      bool nudgeSpendSelected = false;
      if (prompt != null) {
        if (!spec.isMounted()) {
          return CoinGateResult.cancelled;
        }
        final CoinGatePrompt current = prompt;
        prompt = null;
        final String promptSourceTag = current.phase == CoinGatePhase.nudge
            ? spec.tags.nudge ?? spec.tags.insufficient
            : spec.tags.insufficient;
        final bool shouldLogInsufficient =
            current.phase == CoinGatePhase.insufficient && (!spec.logInsufficientOnlyWhenLow || _port.balance < cost);
        if (shouldLogInsufficient || (current.phase == CoinGatePhase.nudge && low)) {
          _port.logLowBalanceNudge(
            sourceTag: promptSourceTag,
            requiredCoins: spec.resolvePrompt?.call(current).cost ?? cost,
          );
        }
        final CoinGatePrompt baseEnriched = await _withAdState(current);
        final CoinGatePrompt promptWithAdState = spec.resolvePrompt?.call(baseEnriched) ?? baseEnriched;
        if (!spec.isMounted()) {
          return CoinGateResult.cancelled;
        }
        if (promptWithAdState.adsRemaining == 0) {
          unawaited(analytics.track(AdDailyCapHitEvent(surface: 'coin_gate', sourceTag: spec.tags.ad)));
        }
        final String phase = promptWithAdState.phase.name;
        final LifecycleDwellSession? dwell = spec.trackPromptAnalytics
            ? (LifecycleDwellSession()
                ..attach()
                ..start())
            : null;
        final CoinGateChoice choice;
        final int durationMs;
        try {
          if (spec.trackPromptAnalytics) {
            unawaited(
              analytics.track(
                CoinGateShownEvent(
                  action: spec.action,
                  phase: phase,
                  cost: promptWithAdState.cost,
                  balance: promptWithAdState.balance,
                  canWatchAd: promptWithAdState.canWatchAd,
                ),
              ),
            );
          }
          choice = await spec.choose(promptWithAdState);
          durationMs = dwell?.finish() ?? 0;
        } finally {
          dwell?.dispose();
        }
        if (spec.trackPromptAnalytics) {
          unawaited(
            analytics.track(
              CoinGateChoiceEvent(
                action: spec.action,
                choice: _choiceValue(choice),
                durationMs: durationMs,
                phase: phase,
                cost: promptWithAdState.cost,
                balance: promptWithAdState.balance,
                missing: promptWithAdState.missing,
                canWatchAd: promptWithAdState.canWatchAd,
                adsRemaining: promptWithAdState.adsRemaining,
                sourceTag: promptSourceTag,
              ),
            ),
          );
        }
        if (!isStillActive()) {
          return CoinGateResult.cancelled;
        }
        switch (choice) {
          case CoinGateChoice.cancel || CoinGateChoice.getCoins:
            return CoinGateResult.cancelled;
          case CoinGateChoice.upgrade:
            if (isStillActive()) {
              await _port.presentLowBalancePaywall(source: spec.upgradeSource);
            }
            return CoinGateResult.cancelled;
          case CoinGateChoice.watchAd:
            return _watchAndRetry(spec, promptWithAdState.cost, owner);
          case CoinGateChoice.spend:
            nudgeSpendSelected = current.phase == CoinGatePhase.nudge;
            spendTag =
                spec.tags.promptSpend ??
                (current.phase == CoinGatePhase.nudge ? spec.tags.nudgeSpend ?? spec.tags.spend : spec.tags.spend);
          case CoinGateChoice.proceed:
            if (current.phase == CoinGatePhase.insufficient) {
              return CoinGateResult.cancelled;
            }
            if (!current.canSpend) {
              prompt = CoinGatePrompt(phase: CoinGatePhase.insufficient, cost: cost, balance: current.balance);
              continue;
            }
            spendTag = spec.tags.spend;
        }
      }

      if (!isStillActive()) {
        return CoinGateResult.cancelled;
      }
      if (_premiumShortcut(spec)) {
        return await _perform(spec, 'premium_bypass') ? CoinGateResult.performedFree : CoinGateResult.failedNotRefunded;
      }
      final CoinGateResult result = await _spendAndPerform(spec, spendTag);
      if (result != CoinGateResult.insufficient) {
        return result;
      }
      if (!spec.isMounted()) {
        return CoinGateResult.cancelled;
      }
      if (spec.toastWhenInsufficient) {
        _port.showError(_l10n.economyNeedMoreCoins((cost - _port.balance).clamp(1, cost)));
      }
      if (nudgeSpendSelected && !spec.repromptOnNudgeSpendInsufficient) {
        return result;
      }
      prompt = CoinGatePrompt(phase: CoinGatePhase.insufficient, cost: cost, balance: _port.balance);
    }
  }

  /// Pro runs the action free only for actions in the config bypass set, as the server does.
  bool _premiumShortcut(CoinGateSpec spec) =>
      _port.isPremium &&
      spec.spend == null &&
      spec.premiumBypass &&
      EconomyConfig.current.proBypassActions.contains(spec.action.name);

  Future<CoinGatePrompt> _withAdState(CoinGatePrompt prompt) async {
    bool adsAllowed = true;
    try {
      adsAllowed = await _port.adsAllowed();
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: 'coins.gate.ads_allowed', error: error, stackTrace: stackTrace);
    }
    return CoinGatePrompt(
      phase: prompt.phase,
      cost: prompt.cost,
      balance: prompt.balance,
      adsAllowed: adsAllowed,
      adsRemaining: _port.adsRemaining,
      noFill: noFillRecently,
    );
  }

  /// Watch a rewarded ad and credit the coins. Returns true when the coins landed.
  ///
  /// With [finishesAction] the caller goes on with a paid action after the credit. A late confirmation is then waited
  /// for here, in the same tap, so the action finishes by itself and can only be charged once.
  Future<bool> watchAdForCoins({
    required String sourceTag,
    required String upsellSource,
    required bool Function() isMounted,
    bool creditAfterUnmount = true,
    String? adErrorMessage,
    void Function(int creditedCoins)? onCredited,
    bool finishesAction = false,
  }) async {
    if (!isMounted()) {
      return false;
    }
    final String owner = _port.userId;
    // Some flows start below their own overlay. Only a page that was on top can be left by opening another one.
    final bool startedOnTop = finishesAction && _port.isPageOnTop;
    bool isStillActive() => isMounted() && _port.userId == owner && (!startedOnTop || _port.isPageOnTop);
    CoinMutationResult credit;
    bool waitedPending = false;
    try {
      credit = await _port.watchVerifiedReward(sourceTag);
      final String pendingSession = credit.unknownOutcomeTransactionId;
      if (finishesAction &&
          !credit.changed &&
          pendingSession.isNotEmpty &&
          pendingSession != unknownRewardSession &&
          isStillActive()) {
        waitedPending = true;
        _port.showInfo(_l10n.economyAdConfirming);
        credit = await _port.awaitPendingReward(credit, isActive: isStillActive);
      }
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: sourceTag, error: error, stackTrace: stackTrace);
      if (isStillActive()) {
        _port.showError(adErrorMessage ?? _l10n.economyAdCreditFailure);
      }
      return false;
    }
    if (!credit.changed) {
      if (credit.reason == 'ad_noFill') lastNoFillAt = DateTime.now();
      if (credit.reason == 'reward_quote_cancelled') return false;
      if (isStillActive()) {
        if (credit.unknownOutcomeTransactionId.isNotEmpty) {
          _port.showInfo(waitedPending ? _l10n.economyAdConfirmingSlow : rewardPendingMessage(_l10n));
        } else {
          _port.showError(creditFailureMessage(_l10n, credit));
        }
      }
      return false;
    }
    lastNoFillAt = null;
    if (isStillActive()) {
      try {
        onCredited?.call(credit.delta);
      } catch (error, stackTrace) {
        _port.logCoinError(sourceTag: sourceTag, error: error, stackTrace: stackTrace);
      }
    }
    // The coins landed, but the user opened another page, so the paid action must not run behind it.
    if (startedOnTop && !_port.isPageOnTop) return false;
    return true;
  }

  Future<CoinGateResult> _watchAndRetry(CoinGateSpec spec, int cost, String owner) async {
    bool isStillActive() => spec.isMounted() && _port.userId == owner;
    spec.onWatchChosen?.call();
    final bool credited = await watchAdForCoins(
      sourceTag: spec.tags.ad,
      upsellSource: spec.upsellSource,
      isMounted: isStillActive,
      creditAfterUnmount: spec.creditAfterUnmount,
      adErrorMessage: spec.adErrorMessage,
      finishesAction: true,
    );
    if (!credited) {
      return CoinGateResult.cancelled;
    }
    if (!isStillActive()) {
      return CoinGateResult.cancelled;
    }
    final CoinGateSpec Function()? retrySpec = spec.retrySpec;
    if (retrySpec != null) {
      return run(retrySpec());
    }
    if (_port.balance < cost) {
      return run(spec, startInsufficient: true);
    }
    final CoinGateResult result = await _spendAndPerform(spec, spec.tags.retrySpend ?? spec.tags.spend);
    // The price rose while the ad was confirmed. Ask again at the new price.
    if (result == CoinGateResult.insufficient && spec.confirmFirst && isStillActive()) {
      return run(spec, startInsufficient: true);
    }
    return result;
  }

  Future<CoinGateResult> _spendAndPerform(CoinGateSpec spec, String tag) async {
    spec.onAttempt?.call(tag);
    final CoinMutationResult spent;
    final String payer = _port.userId;
    try {
      spent =
          await (spec.spend?.call(tag) ??
              _port.spend(
                spec.action,
                sourceTag: tag,
                reason: spec.reason,
                label: spec.label,
                pendingDownloadLink: spec.pendingDownloadLink,
              ));
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: tag, error: error, stackTrace: stackTrace);
      await _showSpendError(spec, error);
      return CoinGateResult.spendFailed;
    }
    if (!spent.success) {
      if (spent.insufficientBalance) {
        return CoinGateResult.insufficient;
      }
      await _showSpendError(spec, null);
      return CoinGateResult.spendFailed;
    }
    final String txId = spent.changed ? spent.pendingDownloadTxId : '';
    if (txId.isNotEmpty) {
      try {
        spec.onPaid?.call(txId);
      } catch (error, stackTrace) {
        _port.logCoinError(sourceTag: tag, error: error, stackTrace: stackTrace);
      }
    }
    if (!spec.isMounted()) {
      if (spent.changed && spec.refundOnFailure) {
        return _refund(spec, tag, spent, txId, payer);
      }
      await _release(tag, txId);
      return spent.changed ? CoinGateResult.performed : CoinGateResult.failedNotRefunded;
    }
    if (spent.changed) {
      try {
        spec.onSpent?.call(tag, spent);
      } catch (error, stackTrace) {
        _port.logCoinError(sourceTag: tag, error: error, stackTrace: stackTrace);
      }
    }
    if (await _perform(spec, tag)) {
      await _clear(tag, txId);
      return CoinGateResult.performed;
    }
    if (spent.changed && spec.refundOnFailure) {
      return _refund(spec, tag, spent, txId, payer);
    }
    await _release(tag, txId);
    return CoinGateResult.failedNotRefunded;
  }

  Future<bool> _perform(CoinGateSpec spec, String tag) async {
    if (!spec.isMounted()) {
      return false;
    }
    try {
      return await spec.perform();
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: tag, error: error, stackTrace: stackTrace);
      return false;
    }
  }

  Future<CoinGateResult> _refund(
    CoinGateSpec spec,
    String tag,
    CoinMutationResult spent,
    String txId,
    String payer,
  ) async {
    final String refundTag = '$tag.refund';
    try {
      final CoinMutationResult refund = await _port.refundSpend(
        spec.action,
        sourceTag: refundTag,
        transactionId: spent.transactionId,
        reason: spec.refundReason,
        userId: payer,
      );
      if (refund.success && refund.changed) {
        await _clear(tag, txId);
        unawaited(
          analytics.track(
            CoinGateRefundResultEvent(
              action: spec.action,
              result: 'failed_refunded',
              reason: spec.refundReason,
              sourceTag: refundTag,
              amount: refund.delta,
            ),
          ),
        );
        if (spec.isMounted()) {
          _port.showSuccess(
            _l10n.economyCoinGateRefunded(spec.failureLabel ?? _l10n.economyDownloadFailedLabel, refund.delta),
          );
        }
        return CoinGateResult.failedRefunded;
      }
      _port.logCoinError(sourceTag: refundTag, error: StateError('Coin refund was not applied: ${refund.reason}'));
      unawaited(
        analytics.track(
          CoinGateRefundResultEvent(
            action: spec.action,
            result: 'failed_not_refunded',
            reason: refund.reason.isNotEmpty ? refund.reason : spec.refundReason,
            sourceTag: refundTag,
          ),
        ),
      );
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: refundTag, error: error, stackTrace: stackTrace);
      unawaited(
        analytics.track(
          CoinGateRefundResultEvent(
            action: spec.action,
            result: 'failed_not_refunded',
            reason: analyticsErrorCode(error),
            sourceTag: refundTag,
          ),
        ),
      );
    }
    await _release(tag, txId);
    if (spec.isMounted()) {
      _port.showError(_l10n.economyCoinGateRefundUnconfirmed(spec.failureLabel ?? _l10n.economyDownloadFailedLabel));
    }
    return CoinGateResult.failedNotRefunded;
  }

  static CoinGateChoiceValue _choiceValue(CoinGateChoice choice) => switch (choice) {
    CoinGateChoice.spend => CoinGateChoiceValue.spend,
    CoinGateChoice.watchAd => CoinGateChoiceValue.watchAd,
    CoinGateChoice.upgrade => CoinGateChoiceValue.upgrade,
    CoinGateChoice.getCoins => CoinGateChoiceValue.getCoins,
    CoinGateChoice.cancel => CoinGateChoiceValue.cancel,
    CoinGateChoice.proceed => CoinGateChoiceValue.proceed,
  };

  Future<void> _clear(String tag, String txId) async {
    if (txId.isEmpty) return;
    try {
      await _port.clearPendingDownload(txId);
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: '$tag.ledger_clear', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _showSpendError(CoinGateSpec spec, Object? error) async {
    if (!spec.isMounted()) return;
    String? described;
    if (spec.describeSpendError != null) {
      try {
        described = await spec.describeSpendError!(error);
      } catch (_) {
        described = null;
      }
    }
    if (spec.isMounted()) _port.showError(described ?? spec.spendErrorMessage ?? _l10n.economyCoinSpendFailed);
  }

  Future<void> _release(String tag, String txId) async {
    if (txId.isEmpty) return;
    try {
      await _port.releasePendingDownload(txId);
    } catch (error, stackTrace) {
      _port.logCoinError(sourceTag: '$tag.ledger_release', error: error, stackTrace: stackTrace);
    }
  }
}

String rewardPendingMessage(AppLocalizations l10n) => l10n.economyAdVerificationPending;

/// What to tell the user when a watched ad did not add coins.
String creditFailureMessage(AppLocalizations l10n, CoinMutationResult credit) => switch (credit.reason) {
  'rewarded_ad_limit' => l10n.economyAdDailyLimit,
  'ad_not_completed' => l10n.economyAdNotCompleted,
  'ad_timeout' => l10n.economyAdNotCompleted,
  'ad_other' => l10n.economyAdNotCompleted,
  'ad_consent' => l10n.economyAdsOffPrivacy,
  'ad_noFill' || 'ad_cooldown' => l10n.economyAdUnavailable,
  'ad_offline' => l10n.economyAdOffline,
  _ => l10n.economyAdCreditFailure,
};
