import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/wallpaper/placeholder_color.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/gesture_hint.dart';
import 'package:Prism/core/widgets/live_tag.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/creator_walls/creator_walls.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/personalized_feed/views/pages/personalized_feed_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// One wallpaper of a feed grid. It opens the wallpaper detail page and records the tap.
class WallpaperTile extends StatelessWidget {
  const WallpaperTile({
    super.key,
    required this.item,
    required this.index,
    this.memCacheHeight,
    this.crossAxisCount,
    this.onShowLessLikeThis,
    this.surface,
    this.sourceContext,
    this.overlay,
    this.impressionSession,
    this.onVisible,
    this.onOpened,
    this.isBoosted,
    this.feed,
    this.gridItems,
    this.desktopDownload = false,
  });

  final FeedItemEntity item;
  final int index;
  final WallpaperImpressionSession? impressionSession;
  final VoidCallback? onVisible;

  /// Called when the tile is tapped to open the detail screen.
  final VoidCallback? onOpened;

  /// Whether this tile is currently boosted.
  final bool? isBoosted;

  /// Replaces the analytics surface that the tile derives from the wallpaper source.
  final AnalyticsSurfaceValue? surface;

  /// The loaded walls of this tile's feed, for swiping between them in the detail page.
  final List<FeedItemEntity>? feed;

  /// The walls of this tile's grid, in grid order, when [feed] spans several grids. Back from the detail page scrolls
  /// to a wall only when it is in this grid. Null means the grid holds all of [feed].
  final List<FeedItemEntity>? gridItems;

  /// Optional decode-height override in physical pixels.
  final int? memCacheHeight;

  /// Offers the personalized feed's real dismiss and undo flow.
  final VoidCallback? onShowLessLikeThis;

  /// Replaces the analytics source context that the tile derives from the wallpaper source.
  final String? sourceContext;

  /// Drawn over the image, for example a positioned tag.
  final Widget? overlay;

  /// Legacy grid-column hint for callers that need a fixed decode size.
  final int? crossAxisCount;

  /// Opens the detail page with Download set to the desktop version.
  final bool desktopDownload;

  AnalyticsSurfaceValue get _surface =>
      surface ??
      switch (item.source) {
        WallpaperSource.wallhaven => AnalyticsSurfaceValue.homeWallhavenGrid,
        WallpaperSource.pexels => AnalyticsSurfaceValue.homePexelsGrid,
        _ => AnalyticsSurfaceValue.homeWallpaperGrid,
      };

  String get _sourceContext =>
      sourceContext ??
      switch (item.source) {
        WallpaperSource.wallhaven => 'home_wallhaven_grid_tile',
        WallpaperSource.pexels => 'home_pexels_grid_tile',
        _ => 'home_wallpaper_grid_tile',
      };

  /// The one-time hold hint goes on the first tile of a Home grid (For you, Following, Trending) only. Home's
  /// horizontal rows and every other grid do not get it.
  bool _showsHoldHint(BuildContext context, ScrollableState? scrollable) =>
      index == 0 &&
      !GestureHints.seen(GestureHint.holdToSave).value &&
      scrollable != null &&
      axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical &&
      context.findAncestorWidgetOfExactType<PersonalizedFeedScreen>() != null;

  Widget? _overlay(BuildContext context, {required bool holdHint}) {
    final List<Widget> layers = <Widget>[
      ?overlay,
      ?liveFeedLayerFor(item, radius: PrismWallGrid.tileRadius),
      ?depthTagFor(depthTierOf(item)),
      ?spatialTagFor(spatialOf(item)?.tier),
      if (item case PrismFeedItem(:final wallpaper) when wallpaper.isCreatorPriced)
        PositionedDirectional(
          top: 6,
          start: 6,
          child: IgnorePointer(child: CreatorPriceChip(price: wallpaper.creatorPrice)),
        ),
      if (holdHint)
        ClipRRect(
          borderRadius: PrismWallGrid.tileRadius,
          child: GestureHintOverlay(hint: GestureHint.holdToSave, label: context.l10n.gestureHintHoldToSave),
        ),
    ];
    if (layers.length < 2) return layers.firstOrNull;
    return Stack(fit: StackFit.expand, children: layers);
  }

  @override
  Widget build(BuildContext context) {
    final WallpaperImpressionSession session = impressionSession ?? WallpaperImpressionSession.forContext(context);
    final ScrollableState? scrollable = Scrollable.maybeOf(context);
    final Object heroScope = scrollable ?? context;
    final String heroTag = prismHeroTag(heroScope, index, item.id);
    final List<FeedItemEntity>? walls = feed;
    final int? columns = crossAxisCount;
    final int? decodeHeight =
        memCacheHeight ??
        (columns == null || columns <= 0 ? null : (MediaQuery.sizeOf(context).width / columns * 3).round());
    final Color? placeholderColor = placeholderColorOf(item, Theme.of(context).colorScheme.surface);
    final String? cachedFullUrl =
        PrismFullImageCache.hasSyncIndex &&
            PrismFullImageCache.isIndexLoaded &&
            !PrismFullImageCache.hasAnyCachedEntries
        ? null
        : WallpaperDisplaySource.of(item).full;
    return WallpaperImpression(
      itemId: item.id,
      provider: item.source.name,
      surface: _surface,
      source: _sourceContext,
      index: index,
      session: session,
      onVisible: onVisible,
      child: FavouriteWallpaperCard(
        item: item,
        surface: _surface,
        tone: placeholderColor,
        onShowLessLikeThis: onShowLessLikeThis,
        child: PrismWallTile(
          url: item.thumbnailUrl,
          fallbackUrl: item.fullUrl,
          cachedFullUrl: cachedFullUrl,
          heroTag: heroTag,
          semanticLabel: item.semanticLabel(context.l10n),
          memCacheHeight: decodeHeight,
          placeholderColor: placeholderColor,
          overlay: _overlay(context, holdHint: _showsHoldHint(context, scrollable)),
          onTap: () {
            PrismHaptics.tap();
            onOpened?.call();
            unawaited(
              analytics.track(
                SurfaceActionTappedEvent(
                  surface: _surface,
                  action: AnalyticsActionValue.tileOpened,
                  sourceContext: _sourceContext,
                  itemType: ItemTypeValue.wallpaper,
                  itemId: item.id,
                  index: index,
                  requestId: session.requestId,
                  provider: item.source.name,
                  // A boost can end while the tile stays on screen.
                  isBoosted: switch (item) {
                    PrismFeedItem(:final wallpaper) when isBoosted == true =>
                      wallpaper.isBoostedAt(DateTime.now()) ? true : null,
                    _ => isBoosted,
                  },
                ),
              ),
            );
            context.router.push(
              WallpaperDetailRoute(
                entity: item,
                heroTag: heroTag,
                requestId: session.requestId,
                feed: walls == null ? null : _wallpaperFeed(context, heroScope, walls),
                desktopDownload: desktopDownload,
              ),
            );
          },
        ),
      ),
    );
  }
}

WallpaperFeed _wallpaperFeed(BuildContext grid, Object heroScope, List<FeedItemEntity> walls) {
  late final WallpaperFeed feed;
  return feed = WallpaperFeed(
    grid: grid,
    indexInGrid: (wall) => _currentFeedIndex(feed.grid, wall),
    tiles: [
      for (final (i, wall) in walls.indexed) (item: wall, index: i, heroTag: prismHeroTag(heroScope, i, wall.id)),
    ],
  );
}

int _currentFeedIndex(BuildContext grid, FeedItemEntity target) {
  if (!grid.mounted) return -1;
  List<FeedItemEntity>? feed;
  void visit(Element element) {
    if (feed != null) return;
    final Widget child = element.widget;
    if (child is WallpaperTile && child.feed != null) {
      feed = child.gridItems ?? child.feed;
      return;
    }
    element.visitChildren(visit);
  }

  grid.visitChildElements(visit);
  final List<FeedItemEntity>? currentFeed = feed;
  return currentFeed?.indexWhere((item) => item.source == target.source && item.id == target.id) ?? -1;
}
