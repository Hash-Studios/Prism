import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/daily_flow/data/coins_daily_moment_repository.dart';
import 'package:Prism/features/daily_flow/views/daily_moment_page.dart';
import 'package:Prism/features/daily_flow/views/daily_next_up.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

class DailyMomentTodayCard extends StatefulWidget {
  const DailyMomentTodayCard({super.key});

  @override
  State<DailyMomentTodayCard> createState() => _DailyMomentTodayCardState();
}

class _DailyMomentTodayCardState extends State<DailyMomentTodayCard> with WidgetsBindingObserver {
  Timer? _dayTimer;
  late final Listenable _listenable;

  @override
  void initState() {
    super.initState();
    final CoinsService coins = CoinsService.instance;
    _listenable = Listenable.merge(<Listenable>[
      coins.balanceNotifier,
      coins.questsNotifier,
      coins.spinWheelNotifier,
      coins.lastClaimNotifier,
      coins.streakNotifier,
    ]);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool active = TickerMode.valuesOf(context).enabled;
    if (active) {
      _dayTimer ??= Timer.periodic(const Duration(minutes: 1), (_) => _refreshDay());
    } else {
      _dayTimer?.cancel();
      _dayTimer = null;
    }
  }

  void _refreshDay() {
    CoinsService.instance.refreshSpinWheelStatus();
    if (mounted) setState(() {});
  }

  void _seeNewWalls() {
    unawaited(analytics.track(const DailyMomentActionEvent(action: 'today_card_new_walls')));
    if (getIt.isRegistered<LayoutPrefsStore>()) unawaited(getIt<LayoutPrefsStore>().setFeedTab(HomeFeedChip.latest));
    unawaited(context.router.root.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()])));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  @override
  void dispose() {
    _dayTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CoinsService coins = CoinsService.instance;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final repository = CoinsDailyMomentRepository();
        final bool streak = repository.pendingReceipt != null || repository.streakAvailable;
        final bool chest = repository.chest?.opened == false;
        final bool spin = coins.spinWheelNotifier.value.freeSpinAvailable;
        final bool complete = !streak && !chest && !spin && repository.chest != null;
        // A phone ahead of UTC starts its streak day first, so today's chest is still to come.
        final bool chestToCome = complete && repository.streakAheadOfChest;
        return PrismCard(
          padding: const EdgeInsets.all(PrismSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(context.l10n.dailyMomentToday, style: PrismTextStyles.sectionTitle(context))),
                  const Glint(size: 56),
                ],
              ),
              const SizedBox(height: PrismSpace.sm),
              Text(
                chestToCome
                    ? nextChestLine(context.l10n, repository.now())
                    : complete
                    ? context.l10n.dailyMomentComplete
                    : context.l10n.dailyMomentReady,
                style: PrismTextStyles.cardTitle(context),
              ),
              const SizedBox(height: PrismSpace.xs),
              Text(context.l10n.dailyMomentBalance(repository.balance), style: PrismTextStyles.body(context)),
              if (streak) Text(context.l10n.dailyMomentStreakLeft, style: PrismTextStyles.caption(context)),
              if (chest) Text(context.l10n.dailyMomentChestLeft, style: PrismTextStyles.caption(context)),
              if (spin) Text(context.l10n.dailyMomentSpinLeft, style: PrismTextStyles.caption(context)),
              if (complete) ...<Widget>[
                const SizedBox(height: PrismSpace.sm),
                DailyNextUp(
                  key: ValueKey<DateTime?>(AnalyticsSessionManager.instance.previousSessionAt),
                  repository: repository,
                  showChest: !chestToCome,
                  onSeeNewWalls: _seeNewWalls,
                ),
              ] else ...<Widget>[
                const SizedBox(height: PrismSpace.md),
                PrismButton(
                  label: context.l10n.dailyMomentResume,
                  maxLines: null,
                  onPressed: () {
                    unawaited(analytics.track(const DailyMomentActionEvent(action: 'today_card_resume')));
                    unawaited(showDailyMoment(context));
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
