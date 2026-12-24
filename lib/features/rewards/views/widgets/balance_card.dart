import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_card.dart';
import 'package:Prism/core/widgets/prism/prism_row.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// The coin balance with a link to what the coins buy, and a Pro note for people who do not have Pro.
class BalanceCard extends StatelessWidget {
  const BalanceCard({super.key, required this.onSeeUses});

  /// Scrolls to the spend section.
  final VoidCallback onSeeUses;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ValueListenableBuilder<int>(
            valueListenable: CoinsService.instance.balanceNotifier,
            builder: (context, balance, _) => Semantics(
              label: context.l10n.economyBalanceSemantics(balance),
              excludeSemantics: true,
              child: Wrap(
                spacing: PrismSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  const PrismCoinIcon(size: 36),
                  Text(
                    formatLocalizedNumber(balance, context.l10n),
                    style: PrismTextStyles.numeral(context, 40).copyWith(letterSpacing: -0.4),
                  ),
                  Text(context.l10n.economyCoinsWord, style: PrismTextStyles.body(context)),
                ],
              ),
            ),
          ),
          const SizedBox(height: PrismSpace.sm),
          if (CoinPacksFlag.available) ...<Widget>[
            PrismButton(
              label: context.l10n.coinPacksBuyCoins,
              variant: PrismButtonVariant.tonal,
              onPressed: () {
                unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'balance_card', cta: 'buy_coins')));
                showCoinPacksSheet(context, source: 'wallet');
              },
            ),
            const SizedBox(height: PrismSpace.sm),
          ],
          Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.08)),
          PrismRow(
            title: context.l10n.economyCoinsWhatYouCanDo,
            onTap: () {
              PrismHaptics.tap();
              unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'balance_card', cta: 'see_uses')));
              onSeeUses();
            },
            padding: const EdgeInsets.symmetric(vertical: PrismSpace.sm),
          ),
          if (!app_state.prismUser.premium)
            Row(
              children: <Widget>[
                Expanded(child: Text(context.l10n.economyProDownloadsFilters, style: PrismTextStyles.caption(context))),
                PrismButton(
                  label: context.l10n.economySeePro,
                  variant: PrismButtonVariant.ghost,
                  size: PrismButtonSize.compact,
                  onPressed: () {
                    unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'balance_card', cta: 'see_pro')));
                    PaywallOrchestrator.instance.presentOrRequireSignIn(
                      context,
                      placement: PaywallPlacement.mainUpsell,
                      source: 'rewards_balance_card',
                    );
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
