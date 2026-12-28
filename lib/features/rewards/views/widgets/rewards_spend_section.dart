import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_card.dart';
import 'package:Prism/core/widgets/prism/prism_section.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_cover_art.dart';
import 'package:Prism/features/shop/domain/shop_catalog.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// "Use your coins": what coins buy, with the price of each. Streak freeze runs [onStreakFreeze].
class RewardsSpendSection extends StatelessWidget {
  const RewardsSpendSection({super.key, this.onStreakFreeze});

  final VoidCallback? onStreakFreeze;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[
      CoinsService.instance.graceDownloadsUsedNotifier,
      CoinsService.instance.dailyFreeSaveDayNotifier,
      CoinsService.instance.sessionRevisionNotifier,
      EconomyConfig.notifier,
    ]),
    builder: (context, _) => _buildSection(context),
  );

  Widget _buildSection(BuildContext context) {
    final int graceLeft = CoinsService.instance.graceDownloadsLeft;
    final int freeLeft = CoinsService.instance.freeSavesLeft;
    final bool isPro = app_state.prismUser.premium;
    final int aiFrom = proPrice(CoinPolicy.aiGenerationFast, isPro);
    final int dropWall = proPrice(CoinPolicy.dropWall, isPro);
    final int shopFrom = shopFromPrice(DateTime.now());
    final bool dailySaves = EconomyConfig.current.flags.dailyFreeSave;
    final String? graceNote = graceLeft <= 0
        ? (freeLeft > 0 ? context.l10n.economyDailySaveLeft : null)
        : graceLeft == CoinPolicy.graceDownloads
        ? context.l10n.economyFirstDownloadsFree(graceLeft)
        : context.l10n.economyFreeDownloadsLeft(freeLeft);
    final String boostInfo = context.l10n.economyBoostInfo(CoinPolicy.boostWall);
    final String giftInfo = context.l10n.economyGiftPassInfo(CoinPolicy.giftPremiumPass);
    final String welcomeInfo = context.l10n.economyDownloadsInfo(
      CoinPolicy.wallpaperDownload,
      CoinPolicy.graceDownloads,
      (graceLeft > 0).toString(),
    );
    final String downloadsInfo = dailySaves ? '$welcomeInfo ${context.l10n.economyDownloadsDailyInfo}' : welcomeInfo;
    final List<_SpendTile> tiles = <_SpendTile>[
      _SpendTile(
        art: rewardsCoverAsset(0),
        icon: Icons.auto_awesome_rounded,
        label: context.l10n.economyAiWallpaper,
        price: context.l10n.economyPriceFrom(aiFrom),
        spokenPrice: context.l10n.economyPriceFromCoins(aiFrom),
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'ai_wallpaper')));
          context.router.root.push(AiTabRoute());
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(1),
        icon: Icons.lock_open_rounded,
        label: context.l10n.economyDrops,
        price: context.l10n.economyPriceCoinsPerWall(dropWall),
        spokenPrice: context.l10n.economyPriceCoinsPerWallSemantics(dropWall),
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'drops')));
          context.router.root.push(const DropsRoute());
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(2),
        icon: Icons.storefront_rounded,
        label: context.l10n.economyShopTitle,
        price: context.l10n.economyPriceFrom(shopFrom),
        spokenPrice: context.l10n.economyPriceFromCoins(shopFrom),
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'shop')));
          context.router.root.push(const ShopRoute());
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(3),
        icon: Icons.workspace_premium_rounded,
        label: context.l10n.economyPremiumCollection,
        price: context.l10n.economyPriceForHours(CoinPolicy.premiumPreview24h, 24),
        spokenPrice: context.l10n.economyPriceCoinsForHours(CoinPolicy.premiumPreview24h, 24),
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'premium_collection')));
          context.router.root.navigate(const DashboardRoute(children: <PageRouteInfo>[CollectionTabRoute()]));
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(4),
        icon: Icons.rocket_launch_rounded,
        label: context.l10n.economyBoost,
        price: '${CoinPolicy.boostWall}',
        spokenPrice: context.l10n.economyPriceCoins(CoinPolicy.boostWall),
        caption: boostInfo,
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'boost')));
          _showInfo(context, title: context.l10n.economyBoost, body: boostInfo, showPro: false);
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(5),
        icon: Icons.card_giftcard_rounded,
        label: context.l10n.economyGiftPass,
        price: '${CoinPolicy.giftPremiumPass}',
        spokenPrice: context.l10n.economyPriceCoins(CoinPolicy.giftPremiumPass),
        caption: giftInfo,
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'gift_pass')));
          _showInfo(context, title: context.l10n.economyGiftPass, body: giftInfo, showPro: false);
        },
      ),
      _SpendTile(
        art: rewardsCoverAsset(6),
        icon: Icons.ac_unit_rounded,
        label: context.l10n.economyStreakFreeze,
        price: '${CoinPolicy.streakFreezeCost}',
        spokenPrice: context.l10n.economyPriceCoins(CoinPolicy.streakFreezeCost),
        onTap: onStreakFreeze == null
            ? null
            : () {
                unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'streak_freeze')));
                onStreakFreeze!();
              },
        haptic: false,
      ),
      _SpendTile(
        art: rewardsCoverAsset(7),
        icon: Icons.download_rounded,
        label: context.l10n.economyDownloads,
        price: '${CoinPolicy.wallpaperDownload}',
        note: graceNote,
        spokenPrice: context.l10n.economyPriceCoinsWithNote(
          CoinPolicy.wallpaperDownload,
          (graceNote != null).toString(),
          graceNote ?? '',
        ),
        caption: downloadsInfo,
        onTap: () {
          unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend', cta: 'downloads')));
          _showInfo(context, title: context.l10n.economyDownloads, body: downloadsInfo);
        },
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PrismSectionHeader(
          title: context.l10n.economyUseYourCoins,
          padding: const EdgeInsets.only(top: PrismSpace.xxl, bottom: PrismSpace.sm),
        ),
        for (int i = 0; i < tiles.length; i += 2) ...<Widget>[
          if (i > 0) const SizedBox(height: PrismSpace.xs + 2),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: tiles[i]),
                const SizedBox(width: PrismSpace.xs + 2),
                Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static void _showInfo(BuildContext context, {required String title, required String body, bool showPro = true}) {
    showPrismSheet<void>(
      context,
      routeName: 'rewards_spend_info_sheet',
      builder: (sheetContext) => PrismSheetBody(
        title: title,
        message: body,
        actions: <Widget>[
          if (showPro)
            PrismButton(
              label: sheetContext.l10n.economySeePro,
              expand: true,
              onPressed: () {
                unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'spend_info', cta: 'see_pro')));
                Navigator.of(sheetContext).pop();
                PaywallOrchestrator.instance.presentOrRequireSignIn(
                  context,
                  placement: PaywallPlacement.mainUpsell,
                  source: 'rewards_spend_sheet',
                );
              },
            ),
          PrismButton(
            label: sheetContext.l10n.actionClose,
            expand: true,
            variant: showPro ? PrismButtonVariant.ghost : PrismButtonVariant.primary,
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    );
  }
}

class _SpendTile extends StatelessWidget {
  const _SpendTile({
    required this.art,
    required this.icon,
    required this.label,
    required this.price,
    required this.spokenPrice,
    required this.onTap,
    this.note,
    this.caption,
    this.haptic = true,
  });

  /// Bundled wallpaper cover shown behind the tile.
  final String art;
  final IconData icon;
  final String label;
  final String price;
  final String spokenPrice;
  final VoidCallback? onTap;

  /// A second caption line under the price, for example "first 3 free".
  final String? note;

  /// The info body, clipped to two lines under the price.
  final String? caption;
  final bool haptic;

  @override
  Widget build(BuildContext context) {
    final TextStyle title = PrismTextStyles.rowTitle(context).copyWith(color: Colors.white);
    final TextStyle captionStyle = PrismTextStyles.caption(
      context,
    ).copyWith(color: Colors.white.withValues(alpha: 0.88));
    void handleTap() {
      if (haptic) PrismHaptics.tap();
      onTap?.call();
    }

    return PrismCard(
      onTap: onTap == null ? null : handleTap,
      semanticLabel: context.l10n.economySpendItemSemantics(label, spokenPrice),
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(PrismRadius.lg - 1),
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: RewardsCoverArt(asset: art)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 120),
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Icon(icon, size: 20, color: Colors.white),
                      const SizedBox(height: PrismSpace.xl),
                      Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: title),
                      const SizedBox(height: PrismSpace.xs),
                      Row(
                        children: <Widget>[
                          const PrismCoinIcon(size: 14),
                          const SizedBox(width: 6),
                          Expanded(child: Text(price, style: title)),
                        ],
                      ),
                      if (caption != null) ...<Widget>[
                        const SizedBox(height: PrismSpace.xxs),
                        Text(caption!, maxLines: 2, overflow: TextOverflow.ellipsis, style: captionStyle),
                      ],
                      if (note != null) Text(note!, style: captionStyle),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
