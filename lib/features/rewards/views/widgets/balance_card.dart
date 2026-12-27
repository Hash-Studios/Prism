import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_card.dart';
import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:Prism/core/widgets/prism/prism_row.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/features/rewards/domain/coin_goal.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// The coin balance and what it means now: the way to the next wallpaper. With [onSeeUses] it also links to what the
/// coins buy, and shows a Pro note to people who do not have Pro.
class BalanceCard extends StatelessWidget {
  const BalanceCard({super.key, this.onSeeUses});

  /// Scrolls to the spend section.
  final VoidCallback? onSeeUses;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final VoidCallback? onSeeUses = this.onSeeUses;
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
          const _Goal(),
          if (CoinPacksFlag.available) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            PrismButton(
              label: context.l10n.coinPacksBuyCoins,
              variant: PrismButtonVariant.tonal,
              onPressed: () {
                unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'balance_card', cta: 'buy_coins')));
                showCoinPacksSheet(context, source: 'wallet');
              },
            ),
          ],
          if (onSeeUses != null) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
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
                  Expanded(
                    child: Text(context.l10n.economyProDownloadsFilters, style: PrismTextStyles.caption(context)),
                  ),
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
        ],
      ),
    );
  }
}

class _Goal extends StatefulWidget {
  const _Goal();

  @override
  State<_Goal> createState() => _GoalState();
}

class _GoalState extends State<_Goal> {
  /// Pro and the account change with no coin change.
  final Stream<PrismUsersV2>? _session = getIt.isRegistered<SessionRepository>()
      ? getIt<SessionRepository>().watchCurrentUser()
      : null;

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<PrismUsersV2>(stream: _session, builder: (BuildContext context, _) => _buildGoal(context));

  Widget _buildGoal(BuildContext context) {
    // Rebuilds when balance, free saves, session/day boundary, private economy or live config change.
    TickerMode.valuesOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        CoinsService.instance.balanceNotifier,
        CoinsService.instance.economyReadyUserId,
        CoinsService.instance.creatorNotifier,
        CoinsService.instance.graceDownloadsUsedNotifier,
        CoinsService.instance.dailyFreeSaveDayNotifier,
        CoinsService.instance.sessionRevisionNotifier,
        EconomyConfig.notifier,
      ]),
      builder: (context, _) {
        final AppLocalizations l10n = context.l10n;
        final CoinGoal? goal = CoinGoal.of(
          balance: CoinsService.instance.balanceNotifier.value,
          price: CoinSpendAction.wallpaperDownload.cost(),
          freeSavesLeft: CoinsService.instance.freeSavesLeft,
          isPro: app_state.prismUser.premium,
        );
        if (goal == null) return const SizedBox.shrink();
        final String line = switch (goal) {
          CoinDebt(:final coins) => l10n.economyRefundDebt(coins),
          FreeSaves(:final price) when CoinsService.instance.graceDownloadsLeft == 0 => l10n.economyGoalDailySave(
            price,
          ),
          FreeSaves(:final left, :final price) => l10n.economyGoalFreeSaves(left, price),
          CanAfford(:final wallpapers) => l10n.economyGoalCanAfford(wallpapers),
          NextWallpaper(:final missing) => l10n.economyGoalNextWallpaper(missing),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: PrismSpace.xs),
            Text(line, style: PrismTextStyles.cardTitle(context)),
            if (goal case NextWallpaper(:final progress)) ...<Widget>[
              const SizedBox(height: PrismSpace.sm),
              ExcludeSemantics(child: PrismProgressBar(value: progress)),
            ],
          ],
        );
      },
    );
  }
}
