import 'dart:async';

import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/updates/app_update_host.dart';
import 'package:Prism/core/updates/ota_update_controller.dart';
import 'package:Prism/core/utils/edge_to_edge_overlay_style.dart';
import 'package:Prism/features/badges/views/widgets/badge_celebrate_host.dart';
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/navigation/views/widgets/bottom_nav_bar.dart';
import 'package:Prism/features/profile_completeness/services/profile_completeness_nudge_service.dart';
import 'package:Prism/features/quests/views/widgets/quest_award_toasts.dart';
import 'package:Prism/features/rewards/views/widgets/daily_claim_host.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

@RoutePage()
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  static const int _collectionTabIndex = 3;
  static const List<String> _tabScreenNames = <String>[
    'dashboard_home',
    'dashboard_search',
    'dashboard_rewards',
    'dashboard_collection',
    'dashboard_setups',
  ];

  bool _checkedProfileCompletenessNudge = false;
  bool _categoryFeedStarted = false;
  late final InAppNotificationsBloc _notificationsBloc;
  TabsRouter? _tabsRouter;
  int? _lastTrackedTabIndex;

  @override
  void initState() {
    super.initState();
    _notificationsBloc = getIt<InAppNotificationsBloc>()..add(const InAppNotificationsEvent.started());
  }

  @override
  void dispose() {
    _tabsRouter?.removeListener(_onActiveTabChanged);
    super.dispose();
  }

  void _attachTabsRouter(TabsRouter router) {
    if (identical(_tabsRouter, router)) {
      return;
    }
    _tabsRouter?.removeListener(_onActiveTabChanged);
    _tabsRouter = router;
    router.addListener(_onActiveTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onActiveTabChanged());
  }

  /// Reports at once, so a page that a link opens inside the tab keeps its own screen name.
  void _onActiveTabChanged() {
    final TabsRouter? router = _tabsRouter;
    if (router == null || !mounted) {
      return;
    }
    _trackActiveTab(router.activeIndex);
  }

  void _trackActiveTab(int activeIndex) {
    if (_lastTrackedTabIndex == activeIndex) {
      return;
    }
    if (activeIndex < 0 || activeIndex >= _tabScreenNames.length) {
      return;
    }
    _lastTrackedTabIndex = activeIndex;
    AnalyticsRouteObserver.reportSyntheticScreen(
      screenName: _tabScreenNames[activeIndex],
      screenClass: 'DashboardPage',
      ownerRoute: ModalRoute.of(context),
    );
  }

  void _ensureCategoryFeedStarted(int activeIndex) {
    if (_categoryFeedStarted || activeIndex != _collectionTabIndex) {
      return;
    }
    _categoryFeedStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final CategoryFeedBloc bloc = context.read<CategoryFeedBloc>();
      if (bloc.state.categories.isEmpty) {
        bloc.add(const CategoryFeedEvent.started());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checkedProfileCompletenessNudge) {
      return;
    }
    _checkedProfileCompletenessNudge = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(ProfileCompletenessNudgeService.instance.maybeShowNudge(context, sourceContext: 'dashboard_entry'));
    });
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final overlayStyle = edgeToEdgeOverlayStyle(
      statusBarIconBrightness: brightness == Brightness.dark ? Brightness.light : Brightness.dark,
    );
    return BlocProvider<InAppNotificationsBloc>.value(
      value: _notificationsBloc,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: AutoTabsRouter(
          routes: const [HomeTabRoute(), SearchTabRoute(), RewardsTabRoute(), CollectionTabRoute(), SetupsTabRoute()],
          // Keep the page body switch immediate; the bar's active circle shows the change.
          duration: Duration.zero,
          transitionBuilder: (context, child, animation) => child,
          builder: (context, child) {
            final tabsRouter = AutoTabsRouter.of(context);
            _attachTabsRouter(tabsRouter);
            _ensureCategoryFeedStarted(tabsRouter.activeIndex);
            return PopScope(
              canPop: tabsRouter.activeIndex == 0,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) {
                  tabsRouter.setActiveIndex(0);
                }
              },
              child: DailyClaimSheetHost(
                onSeeRewards: () => tabsRouter.setActiveIndex(2),
                onEarnCoins: () => context.router.push(RewardsRoute(scrollToEarn: true)),
                child: BadgeCelebrateHost(
                  onSeeRewards: () => tabsRouter.setActiveIndex(2),
                  child: AppUpdateHost(
                    controller: getIt<OtaUpdateController>(),
                    storeUpdate: () => app_state.storeUpdate,
                    child: QuestAwardToasts(child: BottomBar(child: child)),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
