import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:Prism/features/wallpaper_history/data/history_owner.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/features/wallpaper_history/domain/recently_viewed_rules.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

class _PickUpMemo {
  String? owner;
  SyncedHistoryStore? syncedStore;
  int syncedRevision = -1;
  WallpaperHistoryStore? appliedStore;
  int appliedRevision = -1;
  Set<String> usedKeys = const <String>{};

  RecentlyViewedStore? viewedStore;
  int viewedRevision = -1;
  DateTime? sessionStart;
  bool returningSession = false;
  List<HistoryWall> windowCandidates = const <HistoryWall>[];
  List<HistoryWall> noFavResult = const <HistoryWall>[];
}

final _PickUpMemo _pickUpMemo = _PickUpMemo();

/// The pick-up walls for this session. A wall the user saved, set or downloaded is left
/// out, so are walls viewed in this session.
///
/// Memoizes the synced/applied key join and time-windowed candidate list by store revision counters so repeated
/// Home builds do not re-join 700 items synchronously on the UI thread.
List<HistoryWall> pickUpWallsForSession({DateTime? now}) {
  if (!getIt.isRegistered<RecentlyViewedStore>() || !getIt.isRegistered<SyncedHistoryStore>()) {
    return const <HistoryWall>[];
  }
  final RecentlyViewedStore viewed = getIt<RecentlyViewedStore>();
  if (!viewed.enabled) return const <HistoryWall>[];
  final bool returningSession = AppSessionTracker.instance.sessionNumber > 1;
  if (!returningSession) return const <HistoryWall>[];

  final String owner = currentHistoryOwner();
  final SyncedHistoryStore synced = getIt<SyncedHistoryStore>();
  final WallpaperHistoryStore? applied = getIt.isRegistered<WallpaperHistoryStore>()
      ? getIt<WallpaperHistoryStore>()
      : null;
  final int syncedRev = synced.revision;
  final int appliedRev = applied?.revision ?? -1;
  final bool usedChanged =
      _pickUpMemo.owner != owner ||
      !identical(_pickUpMemo.syncedStore, synced) ||
      _pickUpMemo.syncedRevision != syncedRev ||
      !identical(_pickUpMemo.appliedStore, applied) ||
      _pickUpMemo.appliedRevision != appliedRev;
  if (usedChanged) {
    _pickUpMemo
      ..owner = owner
      ..syncedStore = synced
      ..syncedRevision = syncedRev
      ..appliedStore = applied
      ..appliedRevision = appliedRev
      ..usedKeys = <String>{
        ...synced.items().map((wall) => wall.key),
        if (applied != null) ...appliedHistoryForSync(applied).map((wall) => wall.key),
      };
  }

  final DateTime sessionStart = now ?? DateTime.now();
  final int viewedRev = viewed.revision;
  final bool candidatesChanged =
      usedChanged ||
      !identical(_pickUpMemo.viewedStore, viewed) ||
      _pickUpMemo.viewedRevision != viewedRev ||
      _pickUpMemo.sessionStart != sessionStart ||
      _pickUpMemo.returningSession != returningSession;
  if (candidatesChanged) {
    final DateTime since = sessionStart.subtract(pickUpWindow);
    final Set<String> used = _pickUpMemo.usedKeys;
    final List<HistoryWall> candidates = viewed
        .items()
        .where((wall) => wall.at.isBefore(sessionStart) && wall.at.isAfter(since) && !used.contains(wall.key))
        .toList(growable: false);
    final List<HistoryWall> capped = candidates.length < pickUpMin
        ? const <HistoryWall>[]
        : (candidates.length > pickUpMax ? candidates.sublist(0, pickUpMax) : candidates);
    _pickUpMemo
      ..viewedStore = viewed
      ..viewedRevision = viewedRev
      ..sessionStart = sessionStart
      ..returningSession = returningSession
      ..windowCandidates = candidates
      ..noFavResult = capped;
  }

  if (_pickUpMemo.windowCandidates.length < pickUpMin) return const <HistoryWall>[];

  final FavoritesLocalDataSource? favourites = getIt.isRegistered<FavoritesLocalDataSource>()
      ? getIt<FavoritesLocalDataSource>()
      : null;
  if (favourites == null) return _pickUpMemo.noFavResult;

  final String userId = app_state.prismUser.id;
  return pickUpWalls(
    viewedNewestFirst: _pickUpMemo.windowCandidates,
    sessionStart: sessionStart,
    returningSession: true,
    kept: (wall) => favourites.isWallFavourite(userId, favouriteKey(wall.source, wall.id)),
  );
}

/// "Pick up where you left off" on Home: walls the user opened before and did not keep. Nothing when [walls] is empty.
class PickUpRow extends StatefulWidget {
  const PickUpRow({super.key, required this.walls, this.onItemOpened});

  final List<HistoryWall> walls;

  /// Called when a pick-up tile is tapped to open detail.
  final VoidCallback? onItemOpened;

  @override
  State<PickUpRow> createState() => _PickUpRowState();
}

class _PickUpRowState extends State<PickUpRow> {
  static const double _visibleCards = 3.4;

  @override
  void initState() {
    super.initState();
    if (widget.walls.isNotEmpty) unawaited(analytics.track(PickUpRowSeenEvent(count: widget.walls.length)));
  }

  void _open(int index) {
    final HistoryWall wall = widget.walls[index];
    PrismHaptics.tap();
    widget.onItemOpened?.call();
    unawaited(
      analytics.track(
        PickUpTileOpenedEvent(
          provider: wall.source.wireValue,
          position: index,
          itemId: wall.id,
          rowCount: widget.walls.length,
        ),
      ),
    );
    unawaited(
      context.router.push(WallpaperDetailRoute(wallId: wall.id, source: wall.source, thumbnailUrl: wall.thumbnailUrl)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<HistoryWall> walls = widget.walls;
    if (walls.isEmpty) return const SizedBox.shrink();
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double cardWidth = (MediaQuery.sizeOf(context).width - PrismFeedLayout.gridSpacing * 3) / _visibleCards;
    final double cardHeight = cardWidth / PrismFeedLayout.gridTileAspectRatio;
    final int decodeWidth = (cardWidth * MediaQuery.devicePixelRatioOf(context)).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            PrismFeedLayout.gridSpacing + 4,
            PrismSpace.md,
            PrismFeedLayout.gridSpacing + 4,
            PrismSpace.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              l10n.pickUpTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTextStyles.sectionTitle(context),
            ),
          ),
        ),
        SizedBox(
          height: cardHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: PrismFeedLayout.gridPadding,
            itemCount: walls.length,
            separatorBuilder: (_, _) => const SizedBox(width: PrismFeedLayout.gridSpacing),
            itemBuilder: (context, index) => SizedBox(
              key: ValueKey<String>('pick-up-${walls[index].key}'),
              width: cardWidth,
              child: Semantics(
                button: true,
                image: true,
                label: l10n.pickUpTileLabel(index + 1, walls.length),
                child: PressScale(
                  scale: 0.97,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _open(index),
                    child: ClipRRect(
                      borderRadius: PrismWallGrid.tileRadius,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          ColoredBox(color: scheme.surfaceContainerHigh),
                          PrismImageTile(url: walls[index].thumbnailUrl, memCacheWidth: decodeWidth),
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: PrismWallGrid.tileRadius,
                                border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: PrismFeedLayout.gridSpacing),
      ],
    );
  }
}
