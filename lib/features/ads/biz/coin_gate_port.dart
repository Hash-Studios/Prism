import 'dart:async';

import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ads/biz/bloc/ads_bloc.j.dart';
import 'package:Prism/features/ads/biz/rewarded_ad_flow.dart' as flow;
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/repositories/ads_repository_impl.dart';
import 'package:Prism/features/ads/domain/repositories/ads_repository.dart';
import 'package:Prism/theme/toasts.dart' as toasts;

/// The transaction id of a pending reward whose ad session is not known, so nothing can wait for it.
const String unknownRewardSession = 'verified_session';

/// Everything the coin gate needs from the outside world. Production uses [AppCoinGatePort]; tests use a fake.
abstract interface class CoinGatePort {
  Future<CoinMutationResult> watchVerifiedReward(String placement);

  /// Waits for the server to confirm the ad behind [pending], a [watchVerifiedReward] result. Returns [pending] when the
  /// wait ends first or [isActive] turns false.
  Future<CoinMutationResult> awaitPendingReward(CoinMutationResult pending, {required bool Function() isActive});

  /// False while a page, sheet or tab the user opened covers the page of the action, which can stay mounted below it.
  bool get isPageOnTop;
  bool get isPremium;
  int get balance;
  String get userId;

  /// Rewarded ads the user can still watch today, when the server has said so.
  int? get adsRemaining;

  /// False when the user refused ad consent, so no ad can play.
  Future<bool> adsAllowed();

  /// Loads and shows a rewarded ad. The result says whether the user earned it, and why not when no ad played.
  Future<flow.RewardedAdResult> watchRewardedAdResult();
  Future<CoinMutationResult> spend(
    CoinSpendAction action, {
    required String sourceTag,
    String? reason,
    String? label,
    String? pendingDownloadLink,
  });
  Future<CoinMutationResult> award(CoinEarnAction action, {required String sourceTag});
  Future<CoinMutationResult> refundSpend(
    CoinSpendAction action, {
    required String sourceTag,
    required String transactionId,
    required String reason,
    required String userId,
  });

  /// Removes the ledger entry of a paid download whose save finished or whose refund was confirmed.
  Future<void> clearPendingDownload(String txId);

  /// Hands a paid download that ended with no confirmed save and no confirmed refund to recovery.
  Future<void> releasePendingDownload(String txId);
  Future<void> recordRewardedAdWatch({required String source});
  Future<void> presentLowBalancePaywall({required String source});
  void logLowBalanceNudge({required String sourceTag, required int requiredCoins});
  void logCoinError({required String sourceTag, required Object error, StackTrace? stackTrace});
  void showError(String message);
  void showSuccess(String message);
  void showInfo(String message);
}

class AppCoinGatePort implements CoinGatePort {
  /// [ads] is read lazily so a gate can run without an [AdsBloc] until an ad is actually needed.
  AppCoinGatePort(this._ads, {this.confirmRewardQuote, this.isPresentationCurrent, bool Function()? isPageOnTop})
    : _isPageOnTop = isPageOnTop;

  final AdsBloc Function() _ads;
  final Future<bool> Function(int rewardCoins)? confirmRewardQuote;
  final bool Function()? isPresentationCurrent;
  final bool Function()? _isPageOnTop;
  static bool _watching = false;

  /// The latest ad. An ad can stay open past the 60 second limit of [watchVerifiedReward].
  static ({String sessionId, Future<CoinMutationResult> result})? _lastWatch;

  @override
  Future<CoinMutationResult> watchVerifiedReward(String placement) => _watchVerifiedReward(placement);

  Future<CoinMutationResult> _watchVerifiedReward(String placement) async {
    CoinMutationResult pending([String sessionId = unknownRewardSession]) => CoinMutationResult.noChange(
      balance: balance,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: sessionId,
    );
    if (_watching) return pending();
    _watching = true;
    bool fullscreenStarted = false;
    final int displayedEstimate = CoinsService.instance.adsRewardNow;
    try {
      final session = await CoinsService.instance.beginRewardedSession(placement);
      if (session == null) {
        final String? reason = CoinsService.instance.rewardedSessionUnavailableReason;
        return reason == null
            ? pending()
            : CoinMutationResult.noChange(
                balance: balance,
                success: false,
                reason: switch (reason) {
                  'daily_limit' => 'rewarded_ad_limit',
                  // The server spaces ads 20 seconds apart. An ad may well fill after that.
                  'cooldown' => 'ad_cooldown',
                  // Another session is open, or ads are off on the server. A retry now finds no ad either.
                  _ => 'ad_noFill',
                },
              );
      }
      if (session.rewardCoins != displayedEstimate && !(await confirmRewardQuote?.call(session.rewardCoins) ?? false)) {
        return CoinMutationResult.noChange(balance: balance, success: false, reason: 'reward_quote_cancelled');
      }
      final repository = getIt<AdsRepository>();
      if (repository is! AdsRepositoryImpl) return pending();
      final loaded = await repository.prepareSession(session, placement: session.placement);
      if (loaded.data?.adLoaded != true) {
        return CoinMutationResult.noChange(
          balance: balance,
          success: false,
          reason: 'ad_${loaded.data?.failureReason?.name ?? 'other'}',
        );
      }
      if (!(isPresentationCurrent?.call() ?? true)) {
        return CoinMutationResult.noChange(balance: balance, success: false, reason: 'reward_quote_cancelled');
      }
      Future<CoinMutationResult> finishFullscreen() async {
        final shown = await repository.showRewardedAd();
        await CoinsService.instance.reconcileRewardedSession();
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (shown.data?.rewardPending == true &&
            app_state.prismUser.id == session.userId &&
            !CoinsService.instance.rewardSessionSettled(session.sessionId) &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(seconds: 2));
          if (app_state.prismUser.id != session.userId) break;
          await CoinsService.instance.reconcileRewardedSession();
        }
        final bool settled =
            app_state.prismUser.id == session.userId && CoinsService.instance.rewardSessionSettled(session.sessionId);
        return settled
            ? _confirmedReward(session.sessionId)
            : shown.data?.rewardPending == true
            ? pending(session.sessionId)
            : CoinMutationResult.noChange(balance: balance, success: false, reason: 'ad_not_completed');
      }

      fullscreenStarted = true;
      final completion = finishFullscreen().whenComplete(() => _watching = false);
      _lastWatch = (sessionId: session.sessionId, result: completion);
      return await completion.timeout(const Duration(seconds: 60), onTimeout: () => pending(session.sessionId));
    } finally {
      if (!fullscreenStarted) _watching = false;
    }
  }

  CoinMutationResult _confirmedReward(String sessionId) {
    final int rewardCoins = CoinsService.instance.confirmedRewardCoins(sessionId);
    return CoinMutationResult(
      success: true,
      changed: true,
      previousBalance: balance - rewardCoins,
      currentBalance: balance,
      delta: rewardCoins,
    );
  }

  static const Duration _openAdWait = Duration(minutes: 3);
  static const Duration _pendingRewardWait = Duration(minutes: 2);
  static const Duration _pendingRewardPoll = Duration(seconds: 3);

  @override
  Future<CoinMutationResult> awaitPendingReward(CoinMutationResult pending, {required bool Function() isActive}) async {
    final String sessionId = pending.unknownOutcomeTransactionId;
    final String owner = userId;
    bool stillWaiting() => app_state.prismUser.loggedIn && userId == owner && isActive();
    if (sessionId == unknownRewardSession || owner.isEmpty || !stillWaiting()) return pending;
    // An ad that is still open decides first: closed early, there is nothing to wait for.
    final lastWatch = _lastWatch;
    if (lastWatch != null && lastWatch.sessionId == sessionId) {
      CoinMutationResult? watched;
      for (Duration waited = Duration.zero; watched == null && waited < _openAdWait; waited += _pendingRewardPoll) {
        watched = await Future.any(<Future<CoinMutationResult?>>[
          lastWatch.result,
          Future<CoinMutationResult?>.delayed(_pendingRewardPoll),
        ]);
        if (!stillWaiting()) return pending;
      }
      if (watched != null && (watched.changed || watched.unknownOutcomeTransactionId.isEmpty)) return watched;
    }
    // The check stores the settled session before it adds the coins, so the stored session alone does not count. A
    // balance change after it does, even while the same check still waits for another session.
    bool landed = false;
    void onBalance() => landed = landed || CoinsService.instance.rewardSessionSettled(sessionId);
    CoinsService.instance.balanceNotifier.addListener(onBalance);
    try {
      for (Duration waited = Duration.zero; waited < _pendingRewardWait; waited += _pendingRewardPoll) {
        // A slow check must not stretch the round. It goes on in the background and the next round joins it.
        final Future<void> round = Future<void>.delayed(_pendingRewardPoll);
        bool checked = false;
        // A failed check does not end the wait. The next round asks again.
        final Future<void> check = CoinsService.instance.reconcileRewardedSession().then<void>(
          (_) => checked = true,
          onError: (Object _) {},
        );
        await Future.any(<Future<void>>[check, round]);
        if (!stillWaiting()) return pending;
        if ((checked || landed) && CoinsService.instance.rewardSessionSettled(sessionId)) {
          return _confirmedReward(sessionId);
        }
        await round;
        if (!stillWaiting()) return pending;
      }
    } finally {
      CoinsService.instance.balanceNotifier.removeListener(onBalance);
    }
    return pending;
  }

  @override
  bool get isPageOnTop => _isPageOnTop?.call() ?? true;

  @override
  bool get isPremium => app_state.prismUser.premium;

  @override
  int get balance => CoinsService.instance.balanceNotifier.value;

  @override
  String get userId => app_state.prismUser.id;

  @override
  int? get adsRemaining => CoinsService.instance.adsRemainingToday;

  @override
  Future<bool> adsAllowed() => AdConsent.instance.ensure();

  @override
  Future<flow.RewardedAdResult> watchRewardedAdResult() => flow.watchRewardedAdResult(_ads());

  @override
  Future<CoinMutationResult> spend(
    CoinSpendAction action, {
    required String sourceTag,
    String? reason,
    String? label,
    String? pendingDownloadLink,
  }) => CoinsService.instance.spend(
    action,
    sourceTag: sourceTag,
    reason: reason,
    label: label,
    pendingDownloadLink: pendingDownloadLink,
  );

  @override
  Future<CoinMutationResult> award(CoinEarnAction action, {required String sourceTag}) =>
      CoinsService.instance.award(action, sourceTag: sourceTag);

  @override
  Future<CoinMutationResult> refundSpend(
    CoinSpendAction action, {
    required String sourceTag,
    required String transactionId,
    required String reason,
    required String userId,
  }) => CoinsService.instance.refundSpend(
    action,
    sourceTag: sourceTag,
    transactionId: transactionId,
    reason: reason,
    userId: userId,
  );

  @override
  Future<void> clearPendingDownload(String txId) => CoinsService.instance.clearPendingDownload(txId);

  @override
  Future<void> releasePendingDownload(String txId) => CoinsService.instance.releasePendingDownload(txId);

  @override
  Future<void> recordRewardedAdWatch({required String source}) =>
      PaywallOrchestrator.instance.recordRewardedAdWatchAndMaybeUpsell(source: source);

  @override
  Future<void> presentLowBalancePaywall({required String source}) =>
      PaywallOrchestrator.instance.present(placement: PaywallPlacement.lowBalance, source: source);

  @override
  void logLowBalanceNudge({required String sourceTag, required int requiredCoins}) =>
      CoinsService.instance.logLowBalanceNudge(sourceTag: sourceTag, requiredCoins: requiredCoins);

  @override
  void logCoinError({required String sourceTag, required Object error, StackTrace? stackTrace}) =>
      CoinsService.instance.logCoinError(sourceTag: sourceTag, error: error, stackTrace: stackTrace);

  @override
  void showError(String message) => toasts.error(message);

  @override
  void showSuccess(String message) => toasts.success(message);

  @override
  void showInfo(String message) => toasts.info(message);
}
