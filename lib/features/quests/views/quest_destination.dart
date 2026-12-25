import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/views/widgets/wall_of_the_day_card.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens the place where quest [id] is done. Null for a quest this build does not know.
VoidCallback? questDestination(BuildContext context, String id) => switch (id) {
  'set_wall' ||
  'fav_3' ||
  'share_wall' ||
  'download_2' ||
  'browse_10' ||
  'weekly_set_5' => () => _openTab(context, const HomeTabRoute()),
  'colour_search' => () => _openTab(context, const SearchTabRoute()),
  'trending_view' => () => unawaited(_openTrending(context)),
  'wotd_view' => () => _openWallOfTheDay(context),
  _ => null,
};

void _openTab(BuildContext context, PageRouteInfo tab) =>
    unawaited(context.router.root.navigate(DashboardRoute(children: <PageRouteInfo>[tab])));

int _trendingRequest = 0;

Future<void> _openTrending(BuildContext context) async {
  final RootStackRouter router = context.router.root;
  final int request = ++_trendingRequest;
  final (String, bool, int) owner = (
    app_state.prismUser.id,
    app_state.prismUser.loggedIn,
    CoinsService.instance.economySession,
  );
  _openTab(context, const HomeTabRoute());
  // Home reports the quest only when its tab changes, and it can already be on Trending. Wait until Home is really
  // on screen before switching the feed tab or reporting.
  for (int frame = 0; frame < 10; frame++) {
    await WidgetsBinding.instance.endOfFrame;
    if (request != _trendingRequest) return;
    if (router.topRoute.name != HomeTabRoute.name || router.hasPagelessTopRoute) continue;
    if (owner != (app_state.prismUser.id, app_state.prismUser.loggedIn, CoinsService.instance.economySession)) return;
    final LayoutPrefsStore? prefs = getIt.isRegistered<LayoutPrefsStore>() ? getIt<LayoutPrefsStore>() : null;
    final bool alreadyTrending = prefs == null || prefs.value.feedTab == HomeFeedChip.trending;
    if (prefs != null) unawaited(prefs.setFeedTab(HomeFeedChip.trending));
    if (alreadyTrending) CoinsService.instance.reportQuestEvent(QuestEvent.viewTrending);
    return;
  }
}

void _openWallOfTheDay(BuildContext context) {
  final WallOfTheDayEntity? entity = context.read<WotdBloc>().state.entity;
  if (entity == null) return _openTab(context, const HomeTabRoute());
  openWallOfTheDay(context, entity, source: 'quest');
}
