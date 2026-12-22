import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// A grid of walls with the feed tile, so a tap opens the detail page and swipes through these walls.
class WallIdsGrid extends StatefulWidget {
  const WallIdsGrid({
    super.key,
    required this.walls,
    required this.surface,
    required this.sourceContext,
    this.header,
    this.top,
    this.scrollListName,
    this.onTileOpened,
  });

  final List<PrismWallpaper> walls;

  /// Text above the grid, aligned with the page title.
  final String? header;

  /// A widget above the grid, for example a folder header.
  final Widget? top;

  /// Real analytics surface forwarded to tiles and impressions (prevents leaking into `home_wallpaper_grid`).
  final AnalyticsSurfaceValue surface;

  /// Real analytics source context forwarded to tiles and impressions.
  final String sourceContext;

  /// Optional scroll depth list name; when set, scroll depth milestones are emitted.
  final ScrollListNameValue? scrollListName;

  /// Called when any tile in this grid is tapped to open detail.
  final VoidCallback? onTileOpened;

  @override
  State<WallIdsGrid> createState() => _WallIdsGridState();
}

class _WallIdsGridState extends State<WallIdsGrid> {
  final ScrollMilestoneTracker _scrollMilestoneTracker = ScrollMilestoneTracker();
  final WallpaperImpressionSession _impressions = WallpaperImpressionSession();

  @override
  Widget build(BuildContext context) {
    final List<FeedItemEntity> items = <FeedItemEntity>[
      for (final PrismWallpaper wall in widget.walls) PrismFeedItem(id: wall.id, wallpaper: wall),
    ];
    final int columns = math.min(PrismWallGrid.columns(context), math.max(2, widget.walls.length));
    final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: columns);
    return WallpaperImpressionScope(
      session: _impressions,
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification notification) {
          final ScrollListNameValue? listName = widget.scrollListName;
          if (listName != null && notification.depth == 0) {
            _scrollMilestoneTracker.onScroll(
              metrics: notification.metrics,
              itemCount: items.length,
              onMilestoneReached: (depth, {required int itemCount}) async {
                await analytics.track(
                  ScrollMilestoneReachedEvent(
                    surface: widget.surface,
                    listName: listName,
                    depth: depth,
                    sourceContext: '${widget.sourceContext}_scroll',
                    itemCount: itemCount,
                  ),
                );
              },
            );
          }
          return false;
        },
        child: CustomScrollView(
          slivers: <Widget>[
            if (widget.header != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
                  child: Text(widget.header!, style: PrismTextStyles.body(context)),
                ),
              ),
            if (widget.top != null) SliverToBoxAdapter(child: widget.top),
            SliverPadding(
              padding: PrismFeedLayout.gridPadding,
              sliver: SliverGrid(
                gridDelegate: PrismWallGrid.delegate(
                  context,
                  footerHeight: favouriteFooterHeight,
                  columns: columns,
                  spacing: PrismFeedLayout.gridSpacing,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final FeedItemEntity item = items[index];
                  return KeyedSubtree(
                    key: ValueKey<String>(item.id),
                    child: FeedWallTile(
                      item: item,
                      index: index,
                      crossAxisCount: columns,
                      memCacheHeight: decodeHeight,
                      feed: items,
                      surface: widget.surface,
                      sourceContext: widget.sourceContext,
                      onOpened: widget.onTileOpened,
                    ),
                  );
                }, childCount: items.length),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.bottomBarClearance)),
          ],
        ),
      ),
    );
  }
}
