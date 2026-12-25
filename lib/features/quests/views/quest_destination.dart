import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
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
  'trending_view' => () => _openTrending(context),
  'wotd_view' => () => _openWallOfTheDay(context),
  _ => null,
};

void _openTab(BuildContext context, PageRouteInfo tab) =>
    unawaited(context.router.root.navigate(DashboardRoute(children: <PageRouteInfo>[tab])));

void _openTrending(BuildContext context) {
  if (getIt.isRegistered<LayoutPrefsStore>()) unawaited(getIt<LayoutPrefsStore>().setFeedTab(HomeFeedChip.trending));
  _openTab(context, const HomeTabRoute());
  // Home reports the quest only when its tab changes, and it can already be on Trending.
  CoinsService.instance.reportQuestEvent(QuestEvent.viewTrending);
}

void _openWallOfTheDay(BuildContext context) {
  final WallOfTheDayEntity? entity = context.read<WotdBloc>().state.entity;
  if (entity == null) return _openTab(context, const HomeTabRoute());
  openWallOfTheDay(context, entity, source: 'quest');
}
