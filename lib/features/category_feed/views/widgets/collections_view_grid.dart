import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/content_load_tracker.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/placeholder_color.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/home/feed_scroll.dart';
import 'package:Prism/core/widgets/home/wallpapers/see_more_button.dart';
import 'package:Prism/core/widgets/live_tag.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/data/collections/provider/collections_without_provider.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class CollectionViewGrid extends StatefulWidget {
  const CollectionViewGrid({super.key, this.onItemOpened, this.requestElapsedMs = 0});

  /// How long the screen waited for the collection before it built this grid.
  final int requestElapsedMs;

  /// Called when any wallpaper tile in the collection is tapped to open detail.
  final VoidCallback? onItemOpened;

  @override
  _CollectionViewGridState createState() => _CollectionViewGridState();
}

class _CollectionViewGridState extends State<CollectionViewGrid> {
  final ScrollMilestoneTracker _scrollMilestoneTracker = ScrollMilestoneTracker();
  final ContentLoadTracker _contentLoadTracker = ContentLoadTracker();

  /// The wait before this grid was built belongs to the first load only.
  late int _requestElapsedMs = widget.requestElapsedMs;
  WallpaperImpressionSession _impressions = WallpaperImpressionSession();

  static const int _maxEmptyPages = 5;

  bool seeMoreLoader = false;
  int _emptyPagesLoaded = 0;
  bool _emptyPageLoadScheduled = false;
  bool _loadMoreFailed = false;

  // Memoized DTO -> domain mapping per source list reference so scroll/rebuild never re-parses JSON.
  List<Map<String, dynamic>>? _memoEntitySource;
  int _memoEntitySourceLength = 0;
  final Map<Map<String, dynamic>, PrismFeedItem> _entityCache = Map<Map<String, dynamic>, PrismFeedItem>.identity();

  List<Map<String, dynamic>>? _memoVisibleSource;
  int _memoVisibleSourceLength = 0;
  bool? _memoVisibleShowAi;
  List<Map<String, dynamic>> _memoVisibleWalls = const <Map<String, dynamic>>[];

  Object? _wallValue(Map<String, dynamic> wall, String key) => wall[key];
  String _wallString(Map<String, dynamic> wall, String key) => _wallValue(wall, key)?.toString() ?? '';

  /// The wall as the detail screen and the quick actions use it, so no second fetch is needed.
  PrismFeedItem _entityFor(Map<String, dynamic> wall, [String? wallId]) {
    final List<Map<String, dynamic>> source = anyCollectionWalls;
    if (!identical(source, _memoEntitySource) || source.length < _memoEntitySourceLength) {
      _entityCache.clear();
      _memoEntitySource = source;
    }
    _memoEntitySourceLength = source.length;
    return _entityCache.putIfAbsent(wall, () {
      final String id = wallId ?? _wallString(wall, 'id');
      return PrismFeedItem(
        id: id,
        wallpaper: PrismWallDocDto.fromJson(wall).toDomain(docId: id),
      );
    });
  }

  List<Map<String, dynamic>> _visibleWalls() {
    final List<Map<String, dynamic>> source = anyCollectionWalls;
    final bool showAi = AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());
    if (identical(source, _memoVisibleSource) &&
        source.length == _memoVisibleSourceLength &&
        showAi == _memoVisibleShowAi) {
      return _memoVisibleWalls;
    }
    final List<Map<String, dynamic>> visible = showAi
        ? source
        : source.where((wall) => !_isAiWall(wall)).toList(growable: false);
    _memoVisibleSource = source;
    _memoVisibleSourceLength = source.length;
    _memoVisibleShowAi = showAi;
    return _memoVisibleWalls = visible;
  }

  Set<String> _visibleWallIds() =>
      _visibleWalls().map((wall) => _wallString(wall, 'id')).where((id) => id.isNotEmpty).toSet();

  bool _preservesLoadedWalls(List<Map<String, dynamic>> previous, List<Map<String, dynamic>> current) {
    if (identical(previous, current) || current.length < previous.length) return false;
    for (int index = 0; index < previous.length; index++) {
      if (!identical(current[index], previous[index])) return false;
    }
    return true;
  }

  bool _isAiWall(Map<String, dynamic> wall) => AiContentFilter.isAi(_entityFor(wall).wallpaper);

  Future<void> _showAiAgain() async {
    unawaited(
      analytics.track(
        const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.homeCollectionsViewGrid, cta: 'show_ai_walls'),
      ),
    );
    try {
      await setShowAiWallpapers(getIt<SettingsLocalDataSource>(), true);
    } catch (_) {
      if (mounted) toasts.error(context.l10n.wallpaperFeedSaveError);
      return;
    }
    if (!mounted) return;
    // The time on the "no walls" view is not load time.
    _requestElapsedMs = 0;
    _contentLoadTracker.start();
    await _refresh();
  }

  Future<void> _refresh({bool fromPull = false}) async {
    _scrollMilestoneTracker.reset();
    if (fromPull) {
      unawaited(
        analytics.track(
          const FeedPullRefreshEvent(
            surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
            sourceContext: 'home_collections_grid_refresh',
          ),
        ),
      );
    }
    try {
      final List<Map<String, dynamic>> before = anyCollectionWalls;
      await refreshCollectionWithName();
      // A failed refresh keeps the same list, so its walls are not a new result set.
      if (mounted && !identical(before, anyCollectionWalls)) {
        setState(() {
          _impressions = WallpaperImpressionSession();
        });
      }
    } catch (error, stackTrace) {
      logger.w('Failed to refresh the collection.', error: error, stackTrace: stackTrace);
      if (mounted) toasts.error(context.l10n.wallpaperCollectionRefreshError);
    }
    if (mounted) {
      setState(() {
        _loadMoreFailed = false;
        _emptyPagesLoaded = 0;
      });
    }
  }

  Future<void> _loadMore() async {
    if (seeMoreLoader || !collectionHasMore) {
      return;
    }
    setState(() {
      seeMoreLoader = true;
      _loadMoreFailed = false;
    });
    try {
      // Hidden AI walls can fill whole pages, so keep going until a visible wall arrives.
      final bool showAiAtStart = AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());
      final Set<String> visibleBefore = _visibleWallIds();
      for (int page = 0; page < _maxEmptyPages; page++) {
        final List<Map<String, dynamic>> previousWalls = anyCollectionWalls;
        await seeMoreCollectionWithName();
        if (!mounted ||
            showAiAtStart ||
            AiContentFilter.showsAi(getIt<SettingsLocalDataSource>()) ||
            !_preservesLoadedWalls(previousWalls, anyCollectionWalls) ||
            !collectionHasMore ||
            _visibleWallIds().difference(visibleBefore).isNotEmpty) {
          break;
        }
      }
    } catch (error, stackTrace) {
      logger.w('Failed to load more collection walls.', error: error, stackTrace: stackTrace);
      if (mounted) {
        setState(() => _loadMoreFailed = true);
      }
    } finally {
      if (mounted) {
        setState(() {
          seeMoreLoader = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _contentLoadTracker.start();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: personalizedFeedSettingsRevision,
      builder: (context, _, _) => _buildGrid(context),
    );
  }

  Widget _buildGrid(BuildContext context) {
    final bool hideAi = !AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());
    final List<Map<String, dynamic>> loaded = anyCollectionWalls;
    final List<Map<String, dynamic>> walls = _visibleWalls();
    if (walls.isNotEmpty || !hideAi) _emptyPagesLoaded = 0;
    if (walls.isEmpty && hideAi && loaded.isNotEmpty) {
      if (seeMoreLoader) return const Center(child: PrismLoader());
      if (_loadMoreFailed) {
        return PrismInlineState(
          icon: Icons.error_outline_rounded,
          title: context.l10n.wallpaperFeedWallsLoadError,
          actionLabel: context.l10n.wallpaperTryAgain,
          onAction: () => unawaited(_loadMore()),
        );
      }
      if (collectionHasMore && _emptyPagesLoaded < _maxEmptyPages) {
        if (!seeMoreLoader && !_emptyPageLoadScheduled) {
          _emptyPageLoadScheduled = true;
          final int settingsRevision = personalizedFeedSettingsRevision.value;
          final List<Map<String, dynamic>> scheduledWalls = loaded;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _emptyPageLoadScheduled = false;
            if (!mounted) return;
            if (settingsRevision != personalizedFeedSettingsRevision.value ||
                !identical(anyCollectionWalls, scheduledWalls)) {
              setState(() {});
              return;
            }
            if (collectionHasMore && !seeMoreLoader) {
              _emptyPagesLoaded = _maxEmptyPages;
              unawaited(_loadMore());
            }
          });
        }
        return const Center(child: PrismLoader());
      }
      if (collectionHasMore) {
        return PrismInlineState(
          icon: Icons.auto_awesome_rounded,
          title: context.l10n.wallpaperCollectionsEmptyTitle,
          body: context.l10n.wallpaperCollectionsEmptyBody,
          actionLabel: context.l10n.wallpaperTryAgain,
          onAction: () => unawaited(_loadMore()),
        );
      }
      return Center(
        child: PrismInlineState(
          icon: Icons.auto_awesome_rounded,
          title: context.l10n.feedNoHumanWalls,
          actionLabel: context.l10n.feedShowAiWalls,
          onAction: _showAiAgain,
        ),
      );
    }
    if (walls.isEmpty && !collectionHasMore) {
      _contentLoadTracker.success(
        itemCount: 0,
        onSuccess: ({required int loadTimeMs, int? itemCount}) async {
          await analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
              result: EventResultValue.empty,
              loadTimeMs: _requestElapsedMs + loadTimeMs,
              sourceContext: 'home_collections_grid_initial',
              itemCount: 0,
            ),
          );
        },
      );
      return GlintState(
        kind: GlintStateKind.empty,
        title: context.l10n.wallpaperCollectionsEmptyTitle,
        body: context.l10n.wallpaperCollectionsEmptyBody,
      );
    }
    final bool showFooter = collectionHasMore;
    if (walls.isNotEmpty) {
      _contentLoadTracker.success(
        itemCount: walls.length,
        onSuccess: ({required int loadTimeMs, int? itemCount}) async {
          await analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
              result: EventResultValue.success,
              loadTimeMs: _requestElapsedMs + loadTimeMs,
              sourceContext: 'home_collections_grid_initial',
              itemCount: itemCount,
            ),
          );
        },
      );
    }
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int columns = PrismWallGrid.columns(context);
    final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: columns, aspectRatio: 0.6625);
    return PrismRefresh(
      onRefresh: () => _refresh(fromPull: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification notification) {
          _scrollMilestoneTracker.onScroll(
            metrics: notification.metrics,
            itemCount: walls.length,
            onMilestoneReached: (depth, {required int itemCount}) async {
              await analytics.track(
                ScrollMilestoneReachedEvent(
                  surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
                  listName: ScrollListNameValue.collectionsViewGrid,
                  depth: depth,
                  sourceContext: 'home_collections_grid_scroll',
                  itemCount: itemCount,
                ),
              );
            },
          );
          if (showFooter && !_loadMoreFailed && isNearFeedEnd(notification.metrics)) {
            unawaited(_loadMore());
          }
          return false;
        },
        child: GridView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          scrollCacheExtent: const ScrollCacheExtent.viewport(1.5),
          padding: PrismWallGrid.padding.copyWith(
            top: PrismSpace.xxs,
            bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md,
          ),
          itemCount: walls.length + (showFooter ? 1 : 0),
          gridDelegate: PrismWallGrid.delegate(
            context,
            footerHeight: favouriteFooterHeight,
            columns: columns,
            aspectRatio: 0.6625,
          ),
          itemBuilder: (context, index) {
            if (index == walls.length && showFooter) {
              return SeeMoreButton(
                seeMoreLoader: seeMoreLoader,
                failed: _loadMoreFailed,
                func: () {
                  unawaited(
                    analytics.track(
                      const SurfaceActionTappedEvent(
                        surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
                        action: AnalyticsActionValue.seeMoreTapped,
                        sourceContext: 'home_collections_grid_see_more',
                      ),
                    ),
                  );
                  _loadMore();
                },
              );
            }
            final Map<String, dynamic> wall = walls[index];
            final String wallId = _wallString(wall, 'id');
            final String wallpaperThumb = normalizeWallpaperThumbnailUrl(_wallString(wall, 'wallpaper_thumb'));
            final String wallpaperUrl = _wallString(wall, 'wallpaper_url');
            final bool protectedPreview = wall['originalProtected'] == true && wallpaperUrl.isEmpty;
            final bool validPayload =
                wallId.trim().isNotEmpty &&
                isValidNetworkUrl(wallpaperThumb) &&
                (protectedPreview || isValidNetworkUrl(wallpaperUrl));
            if (!validPayload) {
              logger.w(
                'Skipping malformed collection tile payload.',
                tag: 'CollectionsGrid',
                fields: <String, Object?>{'wall_id': wallId, 'thumb': wallpaperThumb, 'url': wallpaperUrl},
              );
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.06),
                  borderRadius: PrismWallGrid.tileRadius,
                ),
                child: Center(child: Icon(Icons.broken_image_outlined, color: cs.onSurface.withValues(alpha: 0.4))),
              );
            }
            final FeedItemEntity entity = _entityFor(wall, wallId);
            return KeyedSubtree(
              key: ValueKey<String>(wallId),
              child: WallpaperImpression(
                itemId: wallId,
                provider: entity.source.name,
                surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
                source: 'home_collections_grid_tile',
                index: index,
                session: _impressions,
                child: FavouriteWallpaperCard(
                  item: entity,
                  child: PrismWallTile(
                    url: wallpaperThumb,
                    fallbackUrl: wallpaperUrl,
                    memCacheHeight: decodeHeight,
                    heroTag: prismHeroTag(this, index, wallId),
                    placeholderColor: placeholderColorOf(entity, Theme.of(context).colorScheme.surface),
                    semanticLabel: wallpaperSemanticLabel(_wallString(wall, 'by'), context.l10n),
                    overlay: stackTags(<Widget?>[
                      liveFeedLayerFor(entity, radius: PrismWallGrid.tileRadius),
                      depthTagFor(depthTierOf(entity)),
                      spatialTagFor(spatialOf(entity)?.tier),
                    ]),
                    onTap: () {
                      PrismHaptics.tap();
                      widget.onItemOpened?.call();
                      unawaited(
                        analytics.track(
                          SurfaceActionTappedEvent(
                            surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
                            action: AnalyticsActionValue.tileOpened,
                            sourceContext: 'home_collections_grid_tile',
                            itemType: ItemTypeValue.wallpaper,
                            itemId: wallId,
                            index: index,
                            requestId: _impressions.requestId,
                            provider: entity.source.name,
                          ),
                        ),
                      );
                      context.router.push(
                        WallpaperDetailRoute(
                          entity: entity,
                          analyticsSurface: AnalyticsSurfaceValue.shareWallpaperView,
                          requestId: _impressions.requestId,
                          heroTag: prismHeroTag(this, index, wallId),
                        ),
                      );
                    },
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
