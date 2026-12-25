import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/ads/ads.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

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

Future<OriginalAccessQuote?> quoteOriginalWithConsent(
  BuildContext context, {
  required String url,
  required String? wallpaperId,
  required WallpaperSource? wallpaperSource,
  required OriginalAccessAction action,
  required String label,
  String? requestId,
  Future<OriginalAccessQuote> Function()? quoteProvider,
  VoidCallback? onGetCoins,
  bool desktop = false,
  String? desktopVersion,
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
  while (context.mounted && _isSignedInOwner(owner)) {
    final quote =
        await (quoteProvider?.call() ??
            service.quote(wallpaperId: wallpaperId!, action: action, desktop: desktop, desktopVersion: desktopVersion));
    if (!context.mounted || !_isSignedInOwner(owner)) return null;
    CoinsService.instance.applyServerBalance(quote.currentBalance, ownerId: owner);
    if (quote.requiredCoins > 0) {
      final l10n = context.l10n;
      final enough = quote.currentBalance >= quote.requiredCoins;
      final adsAllowed =
          !enough && (CoinsService.instance.adsRemainingToday ?? 1) > 0 && await AdConsent.instance.ensure();
      if (!context.mounted || !_isSignedInOwner(owner)) return null;
      final int missing = enough ? 0 : quote.requiredCoins - quote.currentBalance;
      final int? adsRemaining = CoinsService.instance.adsRemainingToday;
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
              : l10n.economyDownloadCoinsNeeded(
                  quote.requiredCoins - quote.currentBalance,
                  CoinsService.instance.adsRewardNow,
                  adsAllowed ? 'true' : 'false',
                  adsAllowed ? 'none' : 'disabled',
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
      if (!context.mounted || !_isSignedInOwner(owner)) return null;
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
        final credited = await CoinGate.forContext(context).watchAdForCoins(
          sourceTag: 'original_access.rewarded_ad',
          upsellSource: 'original_access',
          isMounted: () => context.mounted && _isSignedInOwner(owner),
        );
        if (!credited) return null;
        continue;
      }
      if (choice != CoinGateChoice.spend) return null;
    }
    return quote;
  }
  return null;
}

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
  while (context.mounted && _isSignedInOwner(owner)) {
    final quote = await quoteOriginalWithConsent(
      context,
      url: url,
      wallpaperId: wallpaperId,
      wallpaperSource: wallpaperSource,
      action: action,
      label: label,
      requestId: requestId,
      desktop: desktop,
      desktopVersion: desktopVersion,
    );
    if (quote == null || !context.mounted || !_isSignedInOwner(owner)) return null;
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
      );
      return context.mounted && _isSignedInOwner(owner) ? resolved : null;
    } on OriginalAccessInsufficientBalance {
      continue;
    }
  }
  return null;
}
