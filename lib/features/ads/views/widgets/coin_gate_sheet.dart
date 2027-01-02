import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

class CoinGateOption<T> {
  const CoinGateOption({required this.label, required this.value, this.outlined = false});

  final String label;
  final T value;
  final bool outlined;
}

/// Label of the watch-ad option, with what the next ad really pays (more for the first ad of the day).
String watchAdOptionLabel(AppLocalizations l10n) =>
    l10n.economyWatchVideoRewardCoins(CoinsService.instance.adsRewardNow);

/// Opens the default "Get coins" destination (coin packs sheet when enabled, otherwise the rewards route).
void openCoinGateGetCoins(BuildContext context) {
  if (CoinPacksFlag.available) {
    showCoinPacksSheet(context, source: 'coin_gate');
  } else {
    context.router.pushPath('/rewards');
  }
}

/// Bottom sheet for a coin-gated action. Pops with the chosen option's value. The [CoinGateChoice.upgrade] option names
/// the free trial when the user can get one.
Future<T?> showCoinGateSheet<T>(
  BuildContext context, {
  required String title,
  required int cost,
  required String Function(int missing) message,
  required List<CoinGateOption<T>> options,
  String routeName = 'coin_gate_sheet',
  VoidCallback? onGetCoins,
  CoinSpendAction? action,
  String? sourceTag,
}) {
  final Future<int?>? trialDays = options.any((CoinGateOption<T> option) => option.value == CoinGateChoice.upgrade)
      ? PaywallOrchestrator.instance.trialDays()
      : null;
  return showPrismSheet<T>(
    context,
    routeName: routeName,
    builder: (sheetContext) {
      final int balance = CoinsService.instance.balanceNotifier.value;
      final int missing = math.max(0, cost - balance);
      return PrismSheetBody(
        title: title,
        message: message(missing),
        mood: missing > 0 ? GlintMood.worried : null,
        centered: true,
        actions: <Widget>[
          for (final (int index, CoinGateOption<T> option) in options.indexed)
            FutureBuilder<int?>(
              future: option.value == CoinGateChoice.upgrade ? trialDays : null,
              builder: (BuildContext context, AsyncSnapshot<int?> trial) => PrismButton(
                label: switch (trial.data) {
                  final int days when days > 0 => context.l10n.economyTryProFree(days),
                  _ => option.label,
                },
                expand: true,
                maxLines: 2,
                variant: index == 0 && !option.outlined ? PrismButtonVariant.primary : PrismButtonVariant.tonal,
                onPressed: () => Navigator.of(sheetContext).pop(option.value),
              ),
            ),
          if (missing > 0)
            PrismButton(
              label: sheetContext.l10n.economyGetCoins,
              expand: true,
              variant: PrismButtonVariant.ghost,
              onPressed: () {
                if (onGetCoins != null) {
                  onGetCoins();
                  Navigator.of(sheetContext).pop();
                  return;
                } else if (action != null) {
                  final int? adsRemaining = CoinsService.instance.adsRemainingToday;
                  unawaited(
                    analytics.track(
                      CoinGateChoiceEvent(
                        action: action,
                        phase: 'insufficient',
                        choice: CoinGateChoiceValue.getCoins,
                        cost: cost,
                        balance: balance,
                        missing: missing,
                        canWatchAd: !CoinGate.noFillRecently && (adsRemaining ?? 1) > 0,
                        adsRemaining: adsRemaining,
                        sourceTag: sourceTag ?? 'coin_gate_sheet',
                      ),
                    ),
                  );
                }
                if (CoinPacksFlag.available) {
                  Navigator.of(sheetContext).pop();
                  showCoinPacksSheet(context, source: 'coin_gate');
                } else {
                  final StackRouter router = context.router;
                  Navigator.of(sheetContext).pop();
                  router.pushPath('/rewards');
                }
              },
            ),
        ],
        child: _CostAndBalance(cost: cost),
      );
    },
  );
}

/// The price of the action and the coins the user has now.
class _CostAndBalance extends StatelessWidget {
  const _CostAndBalance({required this.cost});

  final int cost;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (cost > 0)
          Semantics(
            label: context.l10n.economyCoins(cost),
            excludeSemantics: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const PrismCoinIcon(size: 32),
                const SizedBox(width: PrismSpace.xs),
                Text(formatLocalizedNumber(cost, context.l10n), style: PrismTextStyles.numeral(context, 36)),
              ],
            ),
          ),
        const SizedBox(height: PrismSpace.xs),
        ValueListenableBuilder<int>(
          valueListenable: CoinsService.instance.balanceNotifier,
          builder: (context, balance, _) => Text(
            <String>[
              context.l10n.economyYouHaveCoins(balance),
              if (balance < 0) context.l10n.economyRefundDebt(-balance),
            ].join('\n'),
            style: PrismTextStyles.caption(context),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
