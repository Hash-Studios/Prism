import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';

/// The final wall as a feed item, so wallpaper detail can set, save and share it.
PrismFeedItem placeWallFeedItem(PlaceCanvas canvas, {required String title}) {
  final String id = '${OriginalAccessService.placeWallIdPrefix}${canvas.weekKey}';
  return PrismFeedItem(
    id: id,
    wallpaper: PrismWallpaper(
      core: WallpaperCore(
        id: id,
        source: WallpaperSource.prism,
        fullUrl: canvas.wallUrl,
        thumbnailUrl: canvas.thumbUrl.isEmpty ? canvas.wallUrl : canvas.thumbUrl,
        resolution: '1440x3120',
        authorName: 'Prism Place',
      ),
      title: title,
      review: true,
      firestoreDocumentId: id,
      // Not a walls doc, so wallpaper detail must not reload it from the catalog.
      byStudio: true,
    ),
  );
}

void placeTrackOpened(String source, PlaceCanvas? canvas, {bool? isGuest}) => unawaited(
  analytics.track(
    PlaceOpenedEvent(
      source: source,
      status: canvas?.status.name ?? 'none',
      weekKey: canvas?.weekKey,
      isGuest: isGuest,
      contributors: canvas?.contributors,
      placements: canvas?.placements,
    ),
  ),
);

void placeTrackRefused(PlaceRefusal refusal, {String? weekKey, String? action}) =>
    unawaited(analytics.track(PlacePixelRefusedEvent(reason: refusal.name, weekKey: weekKey, action: action)));

void placeTrackPlaced(int colour, {String? weekKey, int? placementsInSession, int? durationMs}) => unawaited(
  analytics.track(
    PlacePixelPlacedEvent(
      colour: colour,
      weekKey: weekKey,
      placementsInSession: placementsInSession,
      durationMs: durationMs,
    ),
  ),
);

void placeTrackFindMine(int count) => unawaited(analytics.track(PlaceFindMineEvent(count: count)));
