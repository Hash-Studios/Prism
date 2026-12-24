import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/placeholder_color.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/home/refreshable_glint_state.dart';
import 'package:Prism/core/widgets/live_tag.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/ios_widgets/views/wotd_widget_card.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_archive_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

/// The last 30 Wall of the Day picks, newest first.
@RoutePage()
class WotdArchivePage extends StatefulWidget implements AutoRouteWrapper {
  const WotdArchivePage({super.key});

  @override
  Widget wrappedRoute(BuildContext context) => BlocProvider<WotdArchiveBloc>(
    create: (_) => getIt<WotdArchiveBloc>()..add(const WotdArchiveEvent.started()),
    child: this,
  );

  @override
  State<WotdArchivePage> createState() => _WotdArchivePageState();
}

class _WotdArchivePageState extends State<WotdArchivePage> {
  late final LifecycleDwellSession _dwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  final ScrollMilestoneTracker _scrollMilestoneTracker = ScrollMilestoneTracker();
  WallpaperImpressionSession _impressions = WallpaperImpressionSession();
  int _itemsOpened = 0;
  int? _ttfoMs;
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
  }

  void _onDwellLifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_isVisible) return;
        if (_dwell.tracker.isActive) {
          _dwell.resume();
        } else {
          _itemsOpened = 0;
          _ttfoMs = null;
          _dwell.start();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _flushDwell();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _dwell.pause();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _isVisible = visible;
    _dwell.setVisible(visible);
    if (visible && _dwell.isResumed && !_dwell.tracker.isActive) {
      _itemsOpened = 0;
      _ttfoMs = null;
      _dwell.start();
    }
  }

  void _flushDwell() {
    if (!_dwell.tracker.isActive) return;
    final int durationMs = _dwell.finish();
    final int itemsOpened = _itemsOpened;
    final int? ttfoMs = _ttfoMs;
    _itemsOpened = 0;
    _ttfoMs = null;
    if (durationMs <= 0 && itemsOpened == 0) return;
    unawaited(
      analytics.track(
        DiscoveryDwellEvent(
          surface: AnalyticsSurfaceValue.wotdArchivePage,
          durationMs: durationMs,
          itemsOpened: itemsOpened,
          timeToFirstOpenMs: ttfoMs,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _flushDwell();
    _dwell.dispose();
    super.dispose();
  }

  void _recordItemOpened() {
    _ttfoMs ??= _dwell.elapsedMs;
    _itemsOpened++;
  }

  Future<void> _refresh(BuildContext context, {bool fromPull = false}) {
    _scrollMilestoneTracker.reset();
    if (fromPull) {
      unawaited(
        analytics.track(
          const FeedPullRefreshEvent(
            surface: AnalyticsSurfaceValue.wotdArchivePage,
            sourceContext: 'wotd_archive_refresh',
          ),
        ),
      );
    }
    final WotdArchiveBloc bloc = context.read<WotdArchiveBloc>();
    final Future<WotdArchiveState> settled = bloc.stream.firstWhere(
      (state) => state.status != LoadStatus.loading,
      orElse: () => bloc.state,
    );
    bloc.add(const WotdArchiveEvent.refreshRequested());
    return settled.then((state) {
      if (mounted && state.status == LoadStatus.success) {
        setState(() => _impressions = WallpaperImpressionSession());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      maxContentWidth: double.infinity,
      title: context.l10n.wallpaperPastPicksTitle,
      body: BlocBuilder<WotdArchiveBloc, WotdArchiveState>(
        builder: (context, state) {
          if (state.picks.isEmpty && state.status != LoadStatus.success && state.status != LoadStatus.failure) {
            return const LoadingCards();
          }
          if (state.picks.isEmpty) {
            final bool failed = state.status == LoadStatus.failure;
            return RefreshableGlintState(
              kind: failed ? GlintStateKind.error : GlintStateKind.empty,
              title: failed ? context.l10n.wallpaperPastPicksLoadError : context.l10n.wallpaperPastPicksEmpty,
              body: failed ? context.l10n.wallpaperCheckConnection : context.l10n.wallpaperCheckBackTomorrow,
              actionLabel: failed ? context.l10n.wallpaperTryAgain : null,
              onAction: failed
                  ? () {
                      unawaited(
                        analytics.track(
                          const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.wotdArchivePage, cta: 'retry'),
                        ),
                      );
                      unawaited(_refresh(context));
                    }
                  : null,
              onRefresh: () => _refresh(context, fromPull: true),
            );
          }
          return PrismRefresh(
            onRefresh: () => _refresh(context, fromPull: true),
            child: WallpaperImpressionScope(
              session: _impressions,
              child: NotificationListener<ScrollNotification>(
                onNotification: (ScrollNotification notification) {
                  if (notification.depth == 0) {
                    _scrollMilestoneTracker.onScroll(
                      metrics: notification.metrics,
                      itemCount: state.picks.length,
                      onMilestoneReached: (depth, {required int itemCount}) async {
                        await analytics.track(
                          ScrollMilestoneReachedEvent(
                            surface: AnalyticsSurfaceValue.wotdArchivePage,
                            listName: ScrollListNameValue.wotdArchiveGrid,
                            depth: depth,
                            sourceContext: 'wotd_archive_scroll',
                            itemCount: itemCount,
                          ),
                        );
                      },
                    );
                  }
                  return false;
                },
                child: _PicksGrid(picks: state.picks, session: _impressions, onTileOpened: _recordItemOpened),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PicksGrid extends StatelessWidget {
  const _PicksGrid({required this.picks, required this.session, required this.onTileOpened});

  final List<WotdPastPick> picks;
  final WallpaperImpressionSession session;
  final VoidCallback onTileOpened;

  @override
  Widget build(BuildContext context) {
    final int columns = PrismWallGrid.columns(context);
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xxs, PrismSpace.page, 0),
            child: WotdWidgetCard(),
          ),
        ),
        SliverPadding(
          padding: PrismWallGrid.padding.copyWith(top: PrismSpace.xs, bottom: PrismSpace.bottomBarClearance),
          sliver: SliverGrid(
            gridDelegate: PrismWallGrid.delegate(
              context,
              footerHeight: favouriteFooterHeight,
              columns: columns,
              aspectRatio: 0.45,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => _PickTile(pick: picks[index], index: index, session: session, onOpened: onTileOpened),
              childCount: picks.length,
            ),
          ),
        ),
      ],
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.pick, required this.index, required this.session, required this.onOpened});

  final WotdPastPick pick;
  final int index;
  final WallpaperImpressionSession session;
  final VoidCallback onOpened;

  void _open(BuildContext context, String heroTag) {
    PrismHaptics.tap();
    onOpened();
    final String featuredDate = pick.date.toUtc().toIso8601String().substring(0, 10);
    unawaited(
      analytics.track(
        WotdOpenedEvent(
          wallId: pick.wallpaper.id,
          source: 'archive',
          featuredDate: featuredDate,
          index: index,
          requestId: session.requestId,
        ),
      ),
    );
    context.router.push(
      WallpaperDetailRoute(
        entity: PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper),
        heroTag: heroTag,
        requestId: session.requestId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String locale = Localizations.localeOf(context).toString();
    final String dateLabel = DateFormat.yMMMd(locale).format(pick.date.toLocal());
    final String heroTag = prismHeroTag(pick, index, pick.wallpaper.id);
    final int decodeHeight = gridTileDecodeHeight(
      context,
      crossAxisCount: PrismWallGrid.columns(context),
      aspectRatio: 0.45,
    );
    return WallpaperImpression(
      itemId: pick.wallpaper.id,
      provider: 'prism',
      surface: AnalyticsSurfaceValue.wotdArchivePage,
      source: 'wotd_archive_tile',
      index: index,
      session: session,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: PrismSpace.xs),
            child: ExcludeSemantics(
              child: Text(
                dateLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTextStyles.rowTitle(context),
              ),
            ),
          ),
          Expanded(
            child: FavouriteWallpaperCard(
              item: PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper),
              child: PrismWallTile(
                url: pick.wallpaper.thumbnailUrl,
                fallbackUrl: pick.wallpaper.fullUrl,
                placeholderColor: placeholderColorOf(
                  PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper),
                  Theme.of(context).colorScheme.surface,
                ),
                memCacheHeight: decodeHeight,
                heroTag: heroTag,
                semanticLabel: context.l10n.wallpaperWotdPickedOn(
                  wallpaperSemanticLabel(pick.wallpaper.core.authorName, context.l10n),
                  dateLabel,
                ),
                overlay: stackTags(<Widget?>[
                  liveTagFor(pick.wallpaper.kind),
                  depthTagFor(pick.wallpaper.depthTier),
                  spatialTagFor(pick.wallpaper.spatial?.tier),
                ]),
                onTap: () => _open(context, heroTag),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
