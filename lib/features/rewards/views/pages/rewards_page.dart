import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/coins/coin_pill.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/views/widgets/experimental_inline_ad.dart';
import 'package:Prism/features/badges/views/widgets/rewards_badges_section.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/daily_flow/views/daily_moment_today_card.dart';
import 'package:Prism/features/drops/drops.dart';
import 'package:Prism/features/promo_codes/domain/entities/promo_code.dart';
import 'package:Prism/features/promo_codes/views/redeem_code_sheet.dart';
import 'package:Prism/features/quests/quests.dart';
import 'package:Prism/features/rewards/views/widgets/balance_card.dart';
import 'package:Prism/features/rewards/views/widgets/creator_progress_card.dart';
import 'package:Prism/features/rewards/views/widgets/freeze_card.dart';
import 'package:Prism/features/rewards/views/widgets/rank_progress_card.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_activity_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_collection_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_earn_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_hero.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_links_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_spend_section.dart';
import 'package:Prism/features/rewards/views/widgets/streak_details.dart';
import 'package:Prism/features/spin_wheel/spin_wheel.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// Streak, freezes and coins in one page. It is the Rewards tab, and a pushed route with a back button.
@RoutePage()
class RewardsPage extends StatefulWidget {
  const RewardsPage({super.key, this.showBack = true, this.scrollToEarn = false, this.redeemCode});

  final bool showBack;

  /// From a `/redeem?code=` link. Opens the redeem sheet with this code filled in; it never redeems by itself.
  final String? redeemCode;

  /// Scrolls to "Earn coins" once the page is laid out.
  final bool scrollToEarn;

  @override
  State<RewardsPage> createState() => _RewardsPageState();
}

class _RewardsPageState extends State<RewardsPage> with WidgetsBindingObserver {
  final GlobalKey _spendKey = GlobalKey();
  final GlobalKey _earnKey = GlobalKey();

  final ScrollController _scroll = ScrollController();
  bool _moreOpen = false;
  bool? _tabWasActive;
  bool _redeemSheetOpened = false;
  bool _redeemSheetActive = false;
  String _loadedUserId = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (app_state.prismUser.loggedIn) _loadedUserId = app_state.prismUser.id;
    unawaited(
      analytics.track(
        RewardsHubViewedEvent(
          isTab: !widget.showBack,
          isGuest: !app_state.prismUser.loggedIn,
          dailyMomentEnabled: DailyMomentConfig.enabled,
          balance: app_state.prismUser.loggedIn ? CoinsService.instance.balanceNotifier.value : null,
          scrollToEarn: widget.scrollToEarn,
        ),
      ),
    );
    unawaited(EconomyConfig.refreshIfStale());
    _scheduleCreatorProgressRefresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        CoinsService.instance.refreshSpinWheelStatus();
        CoinsService.instance.refreshDayBoundary();
      }
    });
    if (widget.scrollToEarn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_earnKey));
    }
    if (widget.redeemCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openRedeemLink());
    }
  }

  @override
  void didUpdateWidget(covariant RewardsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.redeemCode != null && widget.redeemCode != oldWidget.redeemCode) {
      _redeemSheetOpened = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openRedeemLink());
    }
  }

  Future<void> _openRedeemLink() async {
    if (!mounted || _redeemSheetOpened || _redeemSheetActive) return;
    final String? code = widget.redeemCode;
    _redeemSheetOpened = true;
    _redeemSheetActive = true;
    try {
      await showRedeemCodeSheet(context, source: RedeemSheetSource.link, initialCode: code);
    } finally {
      _redeemSheetActive = false;
      if (mounted && widget.redeemCode != null && widget.redeemCode != code) {
        unawaited(_openRedeemLink());
      }
    }
  }

  void _scheduleCreatorProgressRefresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(CoinsService.instance.refreshCreatorProgress());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final TabsRouter? tabs = TabsRouterScope.of(context, watch: true)?.controller;
    if (widget.showBack || tabs == null) return;
    final bool active = tabs.current.name == RewardsTabRoute.name;
    if (active && _tabWasActive == false) _scheduleCreatorProgressRefresh();
    _tabWasActive = active;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(CoinsService.instance.refreshCreatorProgress());
  }

  /// The list builds rows lazily, so the target may not exist yet. Look a screen at a time, up and then down.
  Future<void> _scrollTo(GlobalKey key) async {
    for (final int direction in const <int>[-1, 1]) {
      for (int step = 0; step < 12 && mounted && key.currentContext == null; step++) {
        if (!_scroll.hasClients) return;
        final ScrollPosition position = _scroll.position;
        final double next = (position.pixels + direction * position.viewportDimension).clamp(
          0.0,
          position.maxScrollExtent,
        );
        if (next == position.pixels) break;
        _scroll.jumpTo(next);
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    final BuildContext? target = key.currentContext;
    if (target == null || !target.mounted || !mounted) return;
    final Duration duration = context.motion(PrismDurations.slow);
    await Scrollable.ensureVisible(target, duration: duration, curve: PrismCurves.move);
  }

  void _toggleMore() {
    PrismHaptics.tap();
    setState(() => _moreOpen = !_moreOpen);
    unawaited(analytics.track(RewardsCtaTappedEvent(section: 'more', cta: _moreOpen ? 'open' : 'close')));
  }

  void _back() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    // Coin callables need auth; guests sign in first.
    if (!app_state.prismUser.loggedIn) {
      _loadedUserId = '';
      return PrismPage(
        title: context.l10n.economyRewardsTitle,
        showBack: widget.showBack,
        onBack: _back,
        body: SignInPrompt(feature: context.l10n.economyRewardsTitle),
      );
    }
    final String userId = app_state.prismUser.id;
    if (_loadedUserId != userId) {
      _loadedUserId = userId;
      _scheduleCreatorProgressRefresh();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) CoinsService.instance.refreshSpinWheelStatus();
      });
    }
    const SizedBox gap = SizedBox(height: PrismSpace.sm);
    final double bottom = widget.showBack
        ? PrismSpace.xxl + MediaQuery.paddingOf(context).bottom
        : PrismSpace.bottomBarClearance;
    return PrismPage(
      title: context.l10n.economyRewardsTitle,
      showBack: widget.showBack,
      onBack: _back,
      actions: <Widget>[
        if (!DailyMomentConfig.enabled)
          ValueListenableBuilder<int>(
            valueListenable: CoinsService.instance.balanceNotifier,
            builder: (context, balance, _) => CoinBalancePill(balance: balance),
          ),
        const SizedBox(width: PrismSpace.xs),
      ],
      body: CustomScrollView(
        controller: _scroll,
        slivers: <Widget>[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, bottom),
            sliver: SliverList.list(
              children: <Widget>[
                if (DailyMomentConfig.enabled) ...<Widget>[
                  const BalanceCard(),
                  gap,
                  const DailyMomentTodayCard(),
                  const SizedBox(height: PrismSpace.xxl),
                  TodayCard(onOpenSpin: () => unawaited(showSpinWheel(context))),
                  KeyedSubtree(key: _earnKey, child: const RewardsEarnSection()),
                  LayoutBuilder(
                    builder: (context, constraints) => ExperimentalInlineAd(
                      format: AdExperimentFormat.banner,
                      active: widget.showBack || (_tabWasActive ?? false),
                      availableWidth: constraints.maxWidth,
                    ),
                  ),
                  KeyedSubtree(
                    key: _spendKey,
                    child: RewardsSpendSection(
                      onStreakFreeze: () => buyStreakFreezeFlow(context, onEarnCoins: () => _scrollTo(_earnKey)),
                    ),
                  ),
                  const SizedBox(height: PrismSpace.lg),
                  _MoreRow(open: _moreOpen, onTap: _toggleMore),
                  if (_moreOpen) ...<Widget>[
                    gap,
                    PrismGroup(
                      children: <Widget>[
                        PrismRow(
                          icon: Icons.calendar_today_outlined,
                          title: context.l10n.economyDailyStreak,
                          showChevron: true,
                          onTap: () {
                            unawaited(
                              analytics.track(const RewardsCtaTappedEvent(section: 'more', cta: 'daily_streak')),
                            );
                            showStreakDetails(context, onEarnCoins: () => _scrollTo(_earnKey));
                          },
                        ),
                        PrismRow(
                          icon: Icons.toll_outlined,
                          title: context.l10n.economySpinTheWheel,
                          showChevron: true,
                          onTap: () {
                            unawaited(analytics.track(const RewardsCtaTappedEvent(section: 'more', cta: 'spin_wheel')));
                            context.router.root.push(SpinWheelRoute());
                          },
                        ),
                      ],
                    ),
                    gap,
                    const DropCard(),
                    RankProgressCard(onOpenShop: () => context.router.root.push(const ShopRoute())),
                    gap,
                    const CreatorProgressCard(),
                    gap,
                    FreezeCard(onEarnCoins: () => _scrollTo(_earnKey)),
                    const RewardsLinksSection(),
                    const RewardsBadgesSection(),
                    const RewardsCollectionSection(),
                    const RewardsActivitySection(),
                  ],
                ] else ...<Widget>[
                  const RewardsHero(),
                  gap,
                  const DropCard(),
                  RankProgressCard(onOpenShop: () => context.router.root.push(const ShopRoute())),
                  gap,
                  const CreatorProgressCard(),
                  gap,
                  TodayCard(onOpenSpin: () => unawaited(showSpinWheel(context))),
                  gap,
                  const SpinWheelCard(),
                  gap,
                  FreezeCard(onEarnCoins: () => _scrollTo(_earnKey)),
                  gap,
                  BalanceCard(onSeeUses: () => _scrollTo(_spendKey)),
                  KeyedSubtree(key: _earnKey, child: const RewardsEarnSection()),
                  LayoutBuilder(
                    builder: (context, constraints) => ExperimentalInlineAd(
                      format: AdExperimentFormat.banner,
                      active: widget.showBack || (_tabWasActive ?? false),
                      availableWidth: constraints.maxWidth,
                    ),
                  ),
                  KeyedSubtree(
                    key: _spendKey,
                    child: RewardsSpendSection(
                      onStreakFreeze: () => buyStreakFreezeFlow(context, onEarnCoins: () => _scrollTo(_earnKey)),
                    ),
                  ),
                  const RewardsLinksSection(),
                  const RewardsBadgesSection(),
                  const RewardsCollectionSection(),
                  const RewardsActivitySection(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens and closes the slower rewards: streak, Drops, rank, badges, collection and coin history.
class _MoreRow extends StatelessWidget {
  const _MoreRow({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    key: const ValueKey<String>('rewards-more'),
    child: Semantics(
      expanded: open,
      child: PrismGroup(
        children: <Widget>[
          PrismRow(
            icon: Icons.more_horiz_rounded,
            title: context.l10n.dailyMomentMore,
            subtitle: context.l10n.economyMoreRewards,
            trailing: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20),
            onTap: onTap,
          ),
        ],
      ),
    ),
  );
}

/// The Rewards tab body. Kept apart from [RewardsPage] so the tab and the pushed route have distinct routes.
///
/// The tab stack never pauses a hidden tab's tickers, so this does: the chest and Glint stop drawing off screen, and
/// the Today card sees the tab show again.
@RoutePage()
class RewardsTabPage extends StatelessWidget {
  const RewardsTabPage({super.key});

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: context.watchTabsRouter.current.name == RewardsTabRoute.name,
    child: const RewardsPage(showBack: false),
  );
}
