import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_card.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/features/streak/data/streak_rescue_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

void trackStreakRescueOffered(StreakRescueOffer offer, {required String surface}) {
  final int balance = CoinsService.instance.balanceNotifier.value;
  unawaited(
    analytics.track(
      StreakRescueOfferedEvent(
        streakCount: offer.count,
        surface: surface,
        cost: kStreakRescueCost,
        balance: balance,
        canAfford: balance >= kStreakRescueCost,
      ),
    ),
  );
}

/// Buys the streak back and says why when it cannot. A balance that is already short never reaches the server.
Future<StreakRescueResult> buyStreakBack(
  BuildContext context,
  StreakRescueService service,
  StreakRescueOffer offer,
) async {
  if (CoinsService.instance.balanceNotifier.value < kStreakRescueCost) {
    unawaited(
      analytics.track(
        StreakRescueUsedEvent(result: 'insufficientBalance', reason: 'client_short_balance', streakCount: offer.count),
      ),
    );
    return const StreakRescueResult(StreakRescueOutcome.insufficientBalance);
  }
  final String owner = app_state.prismUser.id;
  StreakRescueResult result;
  try {
    result = await service.restore();
  } catch (_) {
    result = const StreakRescueResult(StreakRescueOutcome.failed);
  }
  if (!context.mounted || app_state.prismUser.id != owner) return result;
  switch (result.outcome) {
    case StreakRescueOutcome.restored:
      PrismHaptics.success();
    case StreakRescueOutcome.insufficientBalance:
      PrismHaptics.warning();
    case StreakRescueOutcome.unavailable:
      toasts.error(switch (result.reason) {
        'streak_rescue_cooldown' => context.l10n.economyStreakRescueCooldown,
        'streak_rescue_expired' => context.l10n.economyStreakRescueExpired,
        _ => context.l10n.economyStreakRescueUnavailable,
      });
    case StreakRescueOutcome.failed:
      toasts.error(context.l10n.economyStreakRescueFailed);
  }
  return result;
}

/// The offer to restore a broken streak, with its price and the way to get coins when the balance is short.
class StreakRescueCard extends StatelessWidget {
  const StreakRescueCard({super.key, required this.offer, required this.busy, required this.onRestore});

  final StreakRescueOffer offer;
  final bool busy;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: CoinsService.instance.balanceNotifier,
      builder: (context, balance, _) {
        final bool short = balance < kStreakRescueCost;
        return PrismCard(
          padding: const EdgeInsets.all(PrismSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      context.l10n.economyRestoreStreak(offer.count, kStreakRescueCost),
                      style: PrismTextStyles.rowTitle(context),
                    ),
                  ),
                  const SizedBox(width: PrismSpace.xs),
                  const PrismCoinIcon(size: 18),
                ],
              ),
              if (short) ...<Widget>[
                const SizedBox(height: PrismSpace.xxs),
                Text(
                  context.l10n.economyStreakRestoreShort(balance, kStreakRescueCost),
                  style: PrismTextStyles.caption(context),
                ),
              ],
              const SizedBox(height: PrismSpace.sm),
              PrismButton(
                label: !short
                    ? context.l10n.economyRestore
                    : CoinPacksFlag.available
                    ? context.l10n.coinPacksBuyCoins
                    : context.l10n.economyEarnCoins,
                expand: true,
                loading: busy,
                size: PrismButtonSize.compact,
                maxLines: null,
                onPressed: busy ? null : onRestore,
              ),
            ],
          ),
        );
      },
    );
  }
}
