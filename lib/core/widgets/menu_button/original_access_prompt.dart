import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/ads/ads.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

/// What the next tap on Set or Edit takes: a free save from [freeLeft], or [cost] coins.
typedef OriginalTapPrice = ({int cost, int? freeLeft});

/// The price to show on a Set or Edit button before the tap, or null when the tap is free. It only informs: the server
/// prices the tap by the same rules (`functions/src/originalAccess.ts`). Edit and Make it live never use a free save.
OriginalTapPrice? originalTapPrice({
  required String? url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
  bool premiumContent = false,
  bool owned = false,
}) {
  final String id = wallpaperId?.trim() ?? '';
  final CoinsService coins = CoinsService.instance;
  if (id.isEmpty ||
      owned ||
      !app_state.prismUser.loggedIn ||
      app_state.prismUser.premium ||
      (premiumContent && coins.premiumContentUnlocked) ||
      !OriginalAccessService.requiresGrant(url ?? '', id, wallpaperSource) ||
      (getIt.isRegistered<DownloadedWallIndex>() &&
          getIt<DownloadedWallIndex>().hasOriginal(id: id, source: WallpaperSource.prism))) {
    return null;
  }
  final int cost = (premiumContent ? CoinSpendAction.premiumWallpaperDownload : CoinSpendAction.wallpaperDownload)
      .cost();
  final int freeLeft = action == OriginalAccessAction.edit || action == OriginalAccessAction.live || premiumContent
      ? 0
      : coins.freeSavesLeft;
  if (freeLeft > 0) return (cost: 0, freeLeft: freeLeft);
  return cost > 0 ? (cost: cost, freeLeft: null) : null;
}

/// True when [originalTapPrice] expects this single-wall grant to cost 0 coins.
/// Always false for desktop companions, empty ids, signed-out users and walls that do not require a grant.
bool expectsFreeOriginal({
  required String? url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
  bool premiumContent = false,
  bool owned = false,
  bool desktop = false,
}) {
  final String id = wallpaperId?.trim() ?? '';
  if (id.isEmpty ||
      desktop ||
      !app_state.prismUser.loggedIn ||
      !OriginalAccessService.requiresGrant(url ?? '', id, wallpaperSource)) {
    return false;
  }
  final OriginalTapPrice? price = originalTapPrice(
    url: url,
    wallpaperId: id,
    wallpaperSource: wallpaperSource,
    action: action,
    premiumContent: premiumContent,
    owned: owned,
  );
  return price == null || price.cost == 0;
}

/// The note under a Set or Download button that uses a free save. After the welcome ones, only today's is left.
String freeSavesNote(AppLocalizations l10n) => CoinsService.instance.graceDownloadsLeft > 0
    ? l10n.economyFreeSavesLeft(CoinsService.instance.freeSavesLeft)
    : l10n.economyDailySaveLeft;

/// [message] of a sheet that asks for coins, plus when the next free save comes. Empty for a wallpaper that never uses
/// one.
String withNextFreeSave(String message, AppLocalizations l10n, {required bool usesFreeSaves}) =>
    usesFreeSaves && EconomyConfig.current.flags.dailyFreeSave ? '$message ${l10n.economyDailySaveTomorrow}' : message;

/// Rebuilds a price when the server prices, free saves, passes, Drop unlocks, Downloads index, balance or session change.
final Listenable originalTapPriceChanges = Listenable.merge(<Listenable>[
  EconomyConfig.notifier,
  CoinsService.instance.graceDownloadsUsedNotifier,
  CoinsService.instance.dailyFreeSaveDayNotifier,
  CoinsService.instance.passesNotifier,
  CoinsService.instance.dropsUnlockedNotifier,
  CoinsService.instance.balanceNotifier,
  CoinsService.instance.sessionRevisionNotifier,
  DownloadedWallIndex.changes,
]);

/// What to tell the user when a Prism original could not be loaded: refused for good, no connection, or [fallback].
Future<({String message, String? reason})> originalFailure(
  Object? error,
  AppLocalizations l10n, {
  required String fallback,
}) async {
  if (error is FirebaseFunctionsException && error.code == 'permission-denied') {
    return (message: l10n.economyCollectionRequirementsUnmet, reason: 'not_available');
  }
  if (await isOfflineFailure(error)) return (message: l10n.economyAdOffline, reason: 'offline');
  return (message: fallback, reason: null);
}

bool _isSignedInOwner(String owner) => app_state.prismUser.loggedIn && owner == app_state.prismUser.id;

CoinSpendAction _coinSpendActionFor(OriginalAccessAction action) => switch (action) {
  OriginalAccessAction.download => CoinSpendAction.wallpaperDownload,
  OriginalAccessAction.set => CoinSpendAction.wallpaperDownload,
  OriginalAccessAction.edit => CoinSpendAction.wallpaperDownload,
  OriginalAccessAction.live => CoinSpendAction.wallpaperDownload,
};

Future<bool> signInForOriginal(
  BuildContext context, {
  required String url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
}) {
  return requireSignedInAction(context, title: _signInTitle(context.l10n, action));
}

String _signInTitle(AppLocalizations l10n, OriginalAccessAction action) => switch (action) {
  OriginalAccessAction.download => l10n.coreSignInToSaveWallpaper,
  OriginalAccessAction.set || OriginalAccessAction.live => l10n.coreSignInToSetWallpaper,
  OriginalAccessAction.edit => l10n.coreSignInToEditWallpaper,
};

/// [isActive] stops the flow before it charges, for a caller with its own Cancel button.
Future<OriginalAccessQuote?> quoteOriginalWithConsent(
  BuildContext context, {
  required String url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
  required String label,
  String? requestId,
  Future<OriginalAccessQuote> Function()? quoteProvider,
  OriginalAccessQuote? initialQuote,
  VoidCallback? onGetCoins,
  bool desktop = false,
  String? desktopVersion,
  bool premiumContent = false,
  bool isPair = false,
  bool Function()? isActive,
}) async {
  if (!await requireSignedInAction(
    context,
    triggerSource: 'original_access.${action.name}',
    title: _signInTitle(context.l10n, action),
  )) {
    return null;
  }
  final service = OriginalAccessService.instance;
  if (!OriginalAccessService.requiresGrant(url, wallpaperId, wallpaperSource, desktop: desktop)) {
    return const OriginalAccessQuote(0, 0);
  }
  final owner = app_state.prismUser.id;
  bool active() => _isSignedInOwner(owner) && (isActive?.call() ?? true);
  // The price the user watched an ad for. The action goes on at that price or less, with no second question.
  int agreedCoins = 0;
  // True when the page was on top as the ad started. A page opened over it later stops the action.
  bool adStartedOnTop = false;
  OriginalAccessQuote? readyQuote = initialQuote;
  while (context.mounted && active()) {
    final quote =
        readyQuote ??
        await (quoteProvider?.call() ??
            service.quote(wallpaperId: wallpaperId!, action: action, desktop: desktop, desktopVersion: desktopVersion));
    readyQuote = null;
    if (!context.mounted || !active()) return null;
    CoinsService.instance.applyServerBalance(quote.currentBalance, ownerId: owner);
    if (adStartedOnTop && !isPageOnTop(context)) return null;
    final enough = quote.currentBalance >= quote.requiredCoins;
    if (quote.requiredCoins > 0 && !(enough && quote.requiredCoins <= agreedCoins)) {
      final l10n = context.l10n;
      final bool noFill = !enough && CoinGate.noFillRecently;
      final bool consentAllowed = !enough && await AdConsent.instance.ensure();
      if (!context.mounted || !active()) return null;
      final int missing = enough ? 0 : quote.requiredCoins - quote.currentBalance;
      final int? adsRemaining = CoinsService.instance.adsRemainingToday;
      final bool adsAllowed = !enough && consentAllowed && !noFill && (adsRemaining ?? 1) > 0;
      final String adState = !consentAllowed
          ? 'disabled'
          : (adsRemaining ?? 1) <= 0
          ? 'limit'
          : noFill
          ? 'noFill'
          : 'none';
      final String phase = enough ? 'confirm' : 'insufficient';
      final CoinSpendAction spendAction = _coinSpendActionFor(action);
      final LifecycleDwellSession dwell = LifecycleDwellSession()
        ..attach()
        ..start();
      bool tappedGetCoins = false;
      final CoinGateChoice? choice;
      final int durationMs;
      try {
        unawaited(
          analytics.track(
            CoinGateShownEvent(
              action: spendAction,
              phase: phase,
              cost: quote.requiredCoins,
              balance: quote.currentBalance,
              canWatchAd: adsAllowed,
            ),
          ),
        );
        choice = await showCoinGateSheet<CoinGateChoice>(
          context,
          routeName: 'coin_gate_sheet',
          onGetCoins: () => tappedGetCoins = true,
          title: enough ? label : l10n.economyNotEnoughCoins,
          cost: quote.requiredCoins,
          message: (_) => enough
              ? l10n.economyDownloadCost(label, quote.requiredCoins)
              : withNextFreeSave(
                  l10n.economyDownloadCoinsNeeded(
                    quote.requiredCoins - quote.currentBalance,
                    CoinsService.instance.adsRewardNow,
                    adsAllowed ? 'true' : 'false',
                    adState,
                  ),
                  l10n,
                  // A premium wall, Edit or Make it live never gets a free save. The app does not know if a wall in a
                  // pair is premium, so a pair never promises one.
                  usesFreeSaves:
                      !premiumContent &&
                      !isPair &&
                      (action == OriginalAccessAction.download || action == OriginalAccessAction.set) &&
                      CoinSpendAction.wallpaperDownload.cost() > 0 &&
                      quote.requiredCoins == CoinSpendAction.wallpaperDownload.cost(),
                ),
          options: [
            if (enough) CoinGateOption(label: label, value: CoinGateChoice.spend),
            if (adsAllowed) CoinGateOption(label: watchAdOptionLabel(l10n), value: CoinGateChoice.watchAd),
            CoinGateOption(label: l10n.economyUpgradeToPro, value: CoinGateChoice.upgrade, outlined: true),
          ],
        );
        durationMs = dwell.finish();
      } finally {
        dwell.dispose();
      }
      final CoinGateChoiceValue trackedChoice = tappedGetCoins
          ? CoinGateChoiceValue.getCoins
          : switch (choice) {
              CoinGateChoice.spend => CoinGateChoiceValue.spend,
              CoinGateChoice.watchAd => CoinGateChoiceValue.watchAd,
              CoinGateChoice.upgrade => CoinGateChoiceValue.upgrade,
              CoinGateChoice.getCoins => CoinGateChoiceValue.getCoins,
              CoinGateChoice.cancel => CoinGateChoiceValue.cancel,
              CoinGateChoice.proceed => CoinGateChoiceValue.proceed,
              null => CoinGateChoiceValue.dismissed,
            };
      unawaited(
        analytics.track(
          CoinGateChoiceEvent(
            action: spendAction,
            choice: trackedChoice,
            durationMs: durationMs,
            phase: phase,
            cost: quote.requiredCoins,
            balance: quote.currentBalance,
            missing: missing,
            canWatchAd: adsAllowed,
            adsRemaining: adsRemaining,
            sourceTag: 'original_access.${action.name}',
          ),
        ),
      );
      if (!context.mounted || !active()) return null;
      if (tappedGetCoins) {
        if (onGetCoins != null) {
          onGetCoins();
        } else {
          openCoinGateGetCoins(context);
        }
        return null;
      }
      if (choice == CoinGateChoice.upgrade) {
        await PaywallOrchestrator.instance.presentOrRequireSignIn(
          context,
          placement: PaywallPlacement.mainUpsell,
          source: 'original_access',
        );
        return null;
      }
      if (choice == CoinGateChoice.watchAd) {
        adStartedOnTop = isPageOnTop(context);
        final credited = await CoinGate.forContext(context).watchAdForCoins(
          sourceTag: 'original_access.rewarded_ad',
          upsellSource: 'original_access',
          isMounted: () => context.mounted && active(),
          finishesAction: true,
        );
        if (!credited) return null;
        agreedCoins = quote.requiredCoins;
        continue;
      }
      if (choice != CoinGateChoice.spend) return null;
    }
    return quote;
  }
  return null;
}

/// [isActive] stops the flow before it charges, for a caller with its own Cancel button. A granted original is returned
/// even when [context] is gone, because it can be paid for, so check [context] before you use it again.
Future<String?> resolveOriginalWithConsent(
  BuildContext context, {
  required String url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
  required String label,
  String? requestId,
  bool desktop = false,
  String? desktopVersion,
  bool premiumContent = false,
  bool owned = false,
  bool Function()? isActive,
}) async {
  if (!await signInForOriginal(
        context,
        url: url,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        action: action,
      ) ||
      !context.mounted) {
    return null;
  }
  final owner = app_state.prismUser.id;
  bool active() => _isSignedInOwner(owner) && (isActive?.call() ?? true);
  OriginalAccessQuote? pendingQuote;
  if (context.mounted &&
      active() &&
      expectsFreeOriginal(
        url: url,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        action: action,
        premiumContent: premiumContent,
        owned: owned,
        desktop: desktop,
      )) {
    try {
      final resolved = await OriginalAccessService.instance.resolve(
        url: url,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        action: action,
        requestId: requestId,
        maxCoins: 0,
        desktop: desktop,
        desktopVersion: desktopVersion,
        isActive: () => context.mounted && active(),
      );
      return _isSignedInOwner(owner) ? resolved : null;
    } on OriginalAccessCancelled {
      return null;
    } on OriginalAccessInsufficientBalance catch (error) {
      if (!context.mounted || !active()) return null;
      pendingQuote = OriginalAccessQuote(error.requiredCoins, error.currentBalance);
    }
  }
  while (context.mounted && active()) {
    final quote = await quoteOriginalWithConsent(
      context,
      url: url,
      wallpaperId: wallpaperId,
      wallpaperSource: wallpaperSource,
      action: action,
      label: label,
      requestId: requestId,
      initialQuote: pendingQuote,
      desktop: desktop,
      desktopVersion: desktopVersion,
      premiumContent: premiumContent,
      isActive: isActive,
    );
    pendingQuote = null;
    if (quote == null || !context.mounted || !active()) return null;
    try {
      final resolved = await OriginalAccessService.instance.resolve(
        url: url,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        action: action,
        requestId: requestId,
        maxCoins: quote.requiredCoins,
        desktop: desktop,
        desktopVersion: desktopVersion,
        isActive: () => context.mounted && active(),
      );
      return _isSignedInOwner(owner) ? resolved : null;
    } on OriginalAccessCancelled {
      return null;
    } on OriginalAccessInsufficientBalance {
      continue;
    }
  }
  return null;
}
