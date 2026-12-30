import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/placeholder_color.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/home/feed_scroll.dart';
import 'package:Prism/core/widgets/home/wallpapers/see_more_button.dart';
import 'package:Prism/core/widgets/live_tag.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/personalized_feed/views/widgets/prefetch_tiles.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/data/wallpaper_search_service.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

String? _authorName(FeedItemEntity wallpaper) => wallpaper.when(
  prism: (_, wall) => wall.core.authorName,
  wallhaven: (_, _) => null,
  pexels: (_, wall) => wall.core.authorName,
);

class SearchGrid extends StatefulWidget {
  const SearchGrid({
    super.key,
    required this.query,
    required this.provider,
    required this.initialResults,
    this.prismResults = const <FeedItemEntity>[],
    this.filters = const SearchFilters(),
    this.isLocal = false,
    this.searchId,
    this.trackInitialResults = true,
    this.footer,
    this.fromPhoto = false,
    this.onResultClicked,
    this.clock,
  });

  final String query;
  final SearchProviderValue provider;
  final List<FeedItemEntity> initialResults;

  /// Prism catalogue walls that match [query]. Shown first, in a "From Prism" row.
  final List<FeedItemEntity> prismResults;
  final SearchFilters filters;
  final bool isLocal;
  final String? searchId;
  final bool trackInitialResults;

  /// Shown under the results, above the bottom bar clearance. Gets the number of results in the grid, which a refresh
  /// can change.
  final Widget Function(int resultCount)? footer;

  /// The results are for a picked photo, so an opened result also sends [PhotoSearchResultOpenedEvent].
  final bool fromPhoto;

  /// Notifies the host screen when a user clicks a search result (for session zero-click abandonment metrics).
  final VoidCallback? onResultClicked;

  /// Optional clock override for deterministic `time_to_click_ms` tests.
  final DateTime Function()? clock;

  @override
  State<SearchGrid> createState() => _SearchGridState();
}

class _SearchGridState extends State<SearchGrid> {
  final WallpaperSearchService _search = getIt<WallpaperSearchService>();
  late List<FeedItemEntity> _results = widget.initialResults;
  bool seeMoreLoader = false;
  late bool _hasMore = _hasExternalResults;
  bool _loadMoreFailed = false;
  int _currentPage = 1;
  int _loadGeneration = 0;
  late WallpaperImpressionSession _impressions = WallpaperImpressionSession(requestId: widget.searchId);
  final ScrollMilestoneTracker _scrollMilestoneTracker = ScrollMilestoneTracker();
  late DateTime _resultsShownAt;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  bool get _showAi =>
      !getIt.isRegistered<SettingsLocalDataSource>() || AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());

  List<FeedItemEntity>? _cachedVisibleResults;
  List<FeedItemEntity>? _cachedVisiblePrismResults;
  List<FeedItemEntity>? _cachedResultsSource;
  List<FeedItemEntity>? _cachedPrismSource;
  bool? _cachedShowAi;

  void _ensureVisibleCache() {
    final bool showAi = _showAi;
    if (_cachedVisibleResults == null || !identical(_cachedResultsSource, _results) || _cachedShowAi != showAi) {
      _cachedResultsSource = _results;
      // Drop repeated source/ID pairs, matching Home and More like this.
      _cachedVisibleResults = distinctWalls(AiContentFilter.filterFeedItems(_results, showAi: showAi));
    }
    if (_cachedVisiblePrismResults == null ||
        !identical(_cachedPrismSource, widget.prismResults) ||
        _cachedShowAi != showAi) {
      _cachedPrismSource = widget.prismResults;
      _cachedVisiblePrismResults = AiContentFilter.filterFeedItems(widget.prismResults, showAi: showAi);
    }
    _cachedShowAi = showAi;
  }

  List<FeedItemEntity> get _visibleResults {
    _ensureVisibleCache();
    return _cachedVisibleResults!;
  }

  List<FeedItemEntity> get _visiblePrismResults {
    _ensureVisibleCache();
    return _cachedVisiblePrismResults!;
  }

  bool get _hasExternalResults => !widget.isLocal && widget.provider != SearchProviderValue.prism;

  int get _queryLength => widget.query.trim().length;

  int get _resultCount => _visibleResults.length + _visiblePrismResults.length;

  void _trackResultsLoaded({required int page, required EventResultValue result, String? reason, int? durationMs}) {
    analytics.track(
      SearchResultsLoadedEvent(
        provider: widget.provider,
        queryLength: _queryLength,
        resultCount: result == EventResultValue.cancelled ? 0 : _resultCount,
        page: page,
        result: result,
        searchId: widget.searchId,
        reason: reason,
        durationMs: durationMs,
        isLocal: widget.isLocal,
        fromPhoto: widget.fromPhoto,
      ),
    );
  }

  /// Fetches the thumbnails below the first screen of [items], at the size the tiles decode them.
  void _prefetch(List<FeedItemEntity> items, {bool firstScreen = false}) {
    final int columns = PrismWallGrid.columns(context);
    prefetchTileImages(
      context,
      items,
      memCacheHeight: gridTileDecodeHeight(context, crossAxisCount: columns),
      skip: firstScreen ? visibleTileCount(context, columns) : 0,
    );
  }

  EventResultValue get _loadedResult => _resultCount > 0 ? EventResultValue.success : EventResultValue.empty;

  void _onFeedSettingsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _requestNextPage() async {
    if (seeMoreLoader || !_hasMore) {
      return;
    }
    setState(() {
      seeMoreLoader = true;
      _loadMoreFailed = false;
    });
    final int nextPage = _currentPage + 1;
    final int generation = _loadGeneration;
    analytics.track(
      SearchPaginationRequestedEvent(
        provider: widget.provider,
        queryLength: _queryLength,
        page: nextPage,
        searchId: widget.searchId,
      ),
    );
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final more = await _search.fetchPage(widget.provider, widget.query, refresh: false, filters: widget.filters);
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      if (!mounted || generation != _loadGeneration) {
        _trackResultsLoaded(
          page: nextPage,
          result: EventResultValue.cancelled,
          reason: 'superseded',
          durationMs: durationMs,
        );
        return;
      }
      setState(() {
        _results = <FeedItemEntity>[..._results, ...more];
        _currentPage = nextPage;
        _hasMore = more.isNotEmpty;
      });
      _prefetch(more);
      _trackResultsLoaded(page: nextPage, result: _loadedResult, durationMs: durationMs);
    } catch (error, stackTrace) {
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      if (!mounted || generation != _loadGeneration) {
        _trackResultsLoaded(
          page: nextPage,
          result: EventResultValue.cancelled,
          reason: 'superseded',
          durationMs: durationMs,
        );
        return;
      }
      logger.e('Failed to load search results page.', error: error, stackTrace: stackTrace);
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadMoreFailed = true);
      }
      _trackResultsLoaded(page: nextPage, result: EventResultValue.failure, durationMs: durationMs);
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          seeMoreLoader = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _resultsShownAt = _now();
    personalizedFeedSettingsRevision.addListener(_onFeedSettingsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _prefetch(_visibleResults, firstScreen: true);
      if (widget.trackInitialResults) _trackResultsLoaded(page: 1, result: _loadedResult);
    });
  }

  @override
  void didUpdateWidget(SearchGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchId != widget.searchId ||
        oldWidget.query != widget.query ||
        !identical(oldWidget.initialResults, widget.initialResults) ||
        !identical(oldWidget.prismResults, widget.prismResults)) {
      _resultsShownAt = _now();
    }
  }

  @override
  void dispose() {
    cancelPendingTilePrefetches();
    personalizedFeedSettingsRevision.removeListener(_onFeedSettingsChanged);
    super.dispose();
  }

  Future<void> refreshList() async {
    if (!_hasExternalResults) {
      return;
    }
    _scrollMilestoneTracker.reset();
    unawaited(
      analytics.track(
        const FeedPullRefreshEvent(
          surface: AnalyticsSurfaceValue.searchWallpaperScreen,
          sourceContext: 'search_results_refresh',
        ),
      ),
    );
    final int generation = ++_loadGeneration;
    setState(() => seeMoreLoader = false);
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final fresh = await _search.fetchPage(widget.provider, widget.query, refresh: true, filters: widget.filters);
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        if (fresh.isNotEmpty) {
          _results = fresh;
        }
        _resultsShownAt = _now();
        _currentPage = 1;
        _hasMore = fresh.isNotEmpty;
        _loadMoreFailed = false;
      });
      if (fresh.isNotEmpty) _prefetch(fresh, firstScreen: true);
      _trackResultsLoaded(page: 1, result: _loadedResult, durationMs: durationMs);
    } catch (error, stackTrace) {
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      if (!mounted || generation != _loadGeneration) return;
      logger.e('Failed to refresh search results.', error: error, stackTrace: stackTrace);
      toasts.error(context.l10n.accountCouldNotRefreshSearch);
      _trackResultsLoaded(page: 1, result: EventResultValue.failure, durationMs: durationMs);
    }
  }

  int get _timeToClickMs => _now().difference(_resultsShownAt).inMilliseconds.clamp(0, 86400000);

  void _trackPhotoResultOpened(SearchProviderValue provider, FeedItemEntity wallpaper, int index) {
    if (!widget.fromPhoto) return;
    analytics.track(
      PhotoSearchResultOpenedEvent(provider: provider, itemId: wallpaper.id, index: index, searchId: widget.searchId),
    );
  }

  void _openWallpaper(BuildContext grid, FeedItemEntity wallpaper, int index) {
    final int timeToClickMs = _timeToClickMs;
    widget.onResultClicked?.call();
    _trackPhotoResultOpened(widget.provider, wallpaper, index);
    analytics.track(
      SearchResultOpenedEvent(
        provider: widget.provider,
        itemType: ItemTypeValue.wallpaper,
        itemId: wallpaper.id,
        index: index,
        queryLength: _queryLength,
        searchId: widget.searchId,
        timeToClickMs: timeToClickMs,
        section: 'main_grid',
        fromPhoto: widget.fromPhoto,
      ),
    );
    context.router.push(
      WallpaperDetailRoute(
        entity: wallpaper,
        analyticsSurface: AnalyticsSurfaceValue.searchWallpaperScreen,
        requestId: widget.searchId,
        heroTag: prismHeroTag(this, index, wallpaper.id),
        feed: WallpaperFeed(
          grid: grid,
          tiles: [
            for (final (i, wall) in _visibleResults.indexed)
              (item: wall, index: i, heroTag: prismHeroTag(this, i, wall.id)),
          ],
        ),
      ),
    );
  }

  void _openPrismWallpaper(BuildContext grid, FeedItemEntity wallpaper, int index, List<FeedItemEntity> results) {
    final int timeToClickMs = _timeToClickMs;
    widget.onResultClicked?.call();
    _trackPhotoResultOpened(SearchProviderValue.prism, wallpaper, index);
    analytics.track(
      SearchResultOpenedEvent(
        provider: SearchProviderValue.prism,
        itemType: ItemTypeValue.wallpaper,
        itemId: wallpaper.id,
        index: index,
        queryLength: _queryLength,
        searchId: widget.searchId,
        timeToClickMs: timeToClickMs,
        section: 'from_prism_row',
        fromPhoto: widget.fromPhoto,
      ),
    );
    context.router.push(
      WallpaperDetailRoute(
        entity: wallpaper,
        analyticsSurface: AnalyticsSurfaceValue.searchWallpaperScreen,
        requestId: widget.searchId,
        heroTag: prismHeroTag(results, index, wallpaper.id),
        feed: WallpaperFeed(
          grid: grid,
          tiles: [
            for (final (i, wall) in results.indexed) (item: wall, index: i, heroTag: prismHeroTag(results, i, wall.id)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<FeedItemEntity> results = _visibleResults;
    final List<FeedItemEntity> prismResults = _visiblePrismResults;
    final bool showFooter = _hasMore && _results.length >= 24;
    final int columns = PrismWallGrid.columns(context);
    final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: columns);
    return PrismRefresh(
      onRefresh: () {
        return refreshList();
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification scrollInfo) {
          // The "From Prism" row scrolls sideways inside this list. Only the results list asks for more.
          if (scrollInfo.depth != 0) return false;
          _scrollMilestoneTracker.onScroll(
            metrics: scrollInfo.metrics,
            itemCount: _resultCount,
            onMilestoneReached: (depth, {required int itemCount}) async {
              await analytics.track(
                ScrollMilestoneReachedEvent(
                  surface: AnalyticsSurfaceValue.searchWallpaperScreen,
                  listName: ScrollListNameValue.searchResultsGrid,
                  depth: depth,
                  sourceContext: 'search_results_scroll',
                  itemCount: itemCount,
                ),
              );
            },
          );
          // Under 24 results there is no "See more" button, so a list too short to scroll loads more on any drag.
          if (!_loadMoreFailed && (scrollInfo.metrics.maxScrollExtent <= 0 || isNearFeedEnd(scrollInfo.metrics))) {
            unawaited(_requestNextPage());
          }
          return false;
        },
        child: ValueListenableBuilder<bool>(
          valueListenable: LowDataMode.enabled,
          builder: (context, _, _) => CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            scrollCacheExtent: gridScrollCacheExtent(),
            slivers: <Widget>[
              if (widget.isLocal)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.sm, PrismSpace.md, PrismSpace.xs),
                    child: Text(context.l10n.accountSavedOnThisDevice, style: PrismTextStyles.caption(context)),
                  ),
                ),
              if (prismResults.isNotEmpty)
                SliverToBoxAdapter(
                  child: _FromPrismRow(
                    results: prismResults,
                    onOpen: (grid, wallpaper, index) => _openPrismWallpaper(grid, wallpaper, index, prismResults),
                    session: _impressions,
                  ),
                ),
              if (prismResults.isNotEmpty && results.isNotEmpty)
                SliverToBoxAdapter(
                  child: PrismSectionHeader(
                    title: context.l10n.searchMoreWallpapers,
                    small: true,
                    padding: const EdgeInsets.fromLTRB(
                      PrismWallGrid.margin,
                      PrismSpace.md,
                      PrismWallGrid.margin,
                      PrismSpace.xs,
                    ),
                  ),
                ),
              SliverPadding(
                padding: PrismWallGrid.padding.copyWith(
                  top: PrismSpace.xxs,
                  bottom: widget.footer == null ? PrismSpace.bottomBarClearance : PrismSpace.md,
                ),
                sliver: SliverGrid(
                  gridDelegate: PrismWallGrid.delegate(context, footerHeight: favouriteFooterHeight),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (showFooter && index == results.length) {
                      return SeeMoreButton(
                        seeMoreLoader: seeMoreLoader,
                        failed: _loadMoreFailed,
                        func: _requestNextPage,
                      );
                    }
                    final FeedItemEntity wallpaper = results[index];
                    return WallpaperImpression(
                      itemId: wallpaper.id,
                      provider: wallpaper.source.name,
                      surface: AnalyticsSurfaceValue.searchWallpaperScreen,
                      source: 'search_results',
                      index: index,
                      session: _impressions,
                      child: FavouriteWallpaperCard(
                        item: wallpaper,
                        child: PrismWallTile(
                          key: ValueKey<String>(wallpaper.id),
                          url: wallpaper.thumbnailUrl,
                          fallbackUrl: wallpaper.fullUrl,
                          cachedFullUrl: WallpaperDisplaySource.of(wallpaper).full,
                          placeholderColor: placeholderColorOf(wallpaper, Theme.of(context).colorScheme.surface),
                          memCacheHeight: decodeHeight,
                          heroTag: prismHeroTag(this, index, wallpaper.id),
                          semanticLabel: wallpaperSemanticLabel(_authorName(wallpaper), context.l10n),
                          overlay: stackTags(<Widget?>[
                            liveTagFor(kindOf(wallpaper)),
                            depthTagFor(depthTierOf(wallpaper)),
                            spatialTagFor(spatialOf(wallpaper)?.tier),
                          ]),
                          onTap: () {
                            PrismHaptics.tap();
                            _openWallpaper(context, wallpaper, index);
                          },
                        ),
                      ),
                    );
                  }, childCount: results.length + (showFooter ? 1 : 0)),
                ),
              ),
              if (widget.footer case final Widget Function(int) footer)
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: PrismSpace.bottomBarClearance),
                  sliver: SliverToBoxAdapter(child: footer(_results.length + widget.prismResults.length)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Prism catalogue walls that match the query, as a sideways row above the provider results.
class _FromPrismRow extends StatelessWidget {
  const _FromPrismRow({required this.results, required this.onOpen, required this.session});
  final WallpaperImpressionSession session;

  final List<FeedItemEntity> results;
  final void Function(BuildContext grid, FeedItemEntity wallpaper, int index) onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PrismSectionHeader(
          title: context.l10n.accountFromPrism,
          small: true,
          padding: EdgeInsets.fromLTRB(PrismWallGrid.margin, PrismSpace.xs, PrismWallGrid.margin, PrismSpace.xs),
        ),
        SizedBox(
          height: 176 + favouriteFooterHeight,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            padding: PrismWallGrid.padding,
            itemCount: results.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 1,
              mainAxisExtent: 88,
              mainAxisSpacing: PrismWallGrid.spacing,
            ),
            itemBuilder: (context, index) {
              final FeedItemEntity wallpaper = results[index];
              return WallpaperImpression(
                itemId: wallpaper.id,
                provider: wallpaper.source.name,
                surface: AnalyticsSurfaceValue.searchWallpaperScreen,
                source: 'search_prism_results',
                index: index,
                session: session,
                child: FavouriteWallpaperCard(
                  item: wallpaper,
                  child: PrismWallTile(
                    key: ValueKey<String>('prism-${wallpaper.id}'),
                    url: wallpaper.thumbnailUrl,
                    fallbackUrl: wallpaper.fullUrl,
                    cachedFullUrl: WallpaperDisplaySource.of(wallpaper).full,
                    placeholderColor: placeholderColorOf(wallpaper, Theme.of(context).colorScheme.surface),
                    memCacheHeight: 400,
                    heroTag: prismHeroTag(results, index, wallpaper.id),
                    semanticLabel: wallpaperSemanticLabel(_authorName(wallpaper), context.l10n),
                    overlay: stackTags(<Widget?>[
                      liveTagFor(kindOf(wallpaper)),
                      depthTagFor(depthTierOf(wallpaper)),
                      spatialTagFor(spatialOf(wallpaper)?.tier),
                    ]),
                    onTap: () {
                      PrismHaptics.tap();
                      onOpen(context, wallpaper, index);
                    },
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: PrismSpace.xs),
      ],
    );
  }
}
