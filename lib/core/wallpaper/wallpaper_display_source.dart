import 'dart:io';
import 'dart:math' as math;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_detail_rules.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Longest side, in pixels, that a large surface decodes. A 4K original stays whole; an 8K one is halved.
const int maxWallpaperDecodeSide = 4096;

/// What a large wallpaper surface may draw: the [thumbnail] first, then [full].
///
/// [full] is a network URL, an `assets/` path, a file path, or empty when only the thumbnail may show. For a Prism
/// wall it is never the gated original: it is the server's display derivative, and the original shows only when the
/// signed-in user already holds it on this device (see [wallpaperOfflineCopy]).
@immutable
class WallpaperDisplaySource {
  const WallpaperDisplaySource({
    required this.thumbnail,
    required this.full,
    this.id,
    this.source,
    this.pixelSize,
    this.withheld = false,
  });

  /// The best picture the user may see of [entity].
  factory WallpaperDisplaySource.of(FeedItemEntity entity, {String? projectId}) => WallpaperDisplaySource.forWall(
    id: entity.id,
    source: entity.source,
    thumbnail: entity.thumbnailUrl,
    fullUrl: entity.fullUrl,
    withheld: entity.maybeWhen(prism: (_, wall) => wall.isStreakExclusive, orElse: () => false),
    pixelSize: wallpaperPixelSize(entity.wallpaperCore),
    projectId: projectId,
    pexelsLarge2x: entity.maybeWhen(pexels: (_, wall) => wall.src?.large2x, orElse: () => null),
  );

  /// The same rules as [WallpaperDisplaySource.of], from the fields a route carries.
  ///
  /// A Prism wall gets the preview derivative, or only its thumbnail when it is [withheld] (streak-exclusive) or
  /// the preview cannot be addressed. A bundled starter uses its file. Pexels walls get a display-sized Imgix WebP
  /// preview while keeping the raw original for download and set. Wallhaven uses its public original.
  /// A [fullUrl] that is not a network URL is never read as a path here: a feed field must not open a local file.
  factory WallpaperDisplaySource.forWall({
    required String id,
    required WallpaperSource source,
    required String thumbnail,
    String fullUrl = '',
    bool withheld = false,
    Size? pixelSize,
    String? projectId,
    String? pexelsLarge2x,
  }) {
    final String thumb = thumbnail.trim();
    final String original = fullUrl.trim();
    final String thumbnailCandidate = source == WallpaperSource.prism && thumb == original ? '' : thumb;
    final String displayThumb = isValidNetworkUrl(thumbnailCandidate) ? thumbnailCandidate : '';
    final String full;
    if (BundledWallpapers.isStarterIdentity(id, source)) {
      full = '${Directory.systemTemp.path}/prism-bundled-wallpapers/$id.jpg';
    } else if (source == WallpaperSource.prism) {
      full = withheld
          ? ''
          : prismWallpaperPreviewUrl(id: id, thumbnail: displayThumb, projectId: projectId ?? _projectId());
    } else if (source == WallpaperSource.pexels) {
      full = isValidNetworkUrl(original) ? pexelsDisplayPreviewUrl(original, large2x: pexelsLarge2x) : '';
    } else {
      full = isValidNetworkUrl(original) ? original : '';
    }
    return WallpaperDisplaySource(
      thumbnail: isValidNetworkUrl(displayThumb) ? displayThumb : '',
      full: full,
      id: id,
      source: source,
      pixelSize: pixelSize,
      withheld: withheld,
    );
  }

  final String thumbnail;
  final String full;
  final String? id;
  final WallpaperSource? source;

  /// The wall's own size in pixels, when known. It picks the side the decode follows.
  final Size? pixelSize;

  /// Whether access rules withhold the Prism original even when this device has an older local copy.
  final bool withheld;

  /// [full], or [thumbnail] when no full image may show. For a route that takes one link.
  String get bestLink => full.isNotEmpty ? full : thumbnail;

  /// The quick picture a route shows before its wall loads: the thumbnail, else a public original. Never a Prism
  /// original, so a Prism wall with no thumbnail gets none.
  String get placeholder => thumbnail.isNotEmpty || source == WallpaperSource.prism ? thumbnail : full;

  @override
  bool operator ==(Object other) =>
      other is WallpaperDisplaySource &&
      other.thumbnail == thumbnail &&
      other.full == full &&
      other.id == id &&
      other.source == source &&
      other.pixelSize == pixelSize &&
      other.withheld == withheld;

  @override
  int get hashCode => Object.hash(thumbnail, full, id, source, pixelSize, withheld);
}

String? _projectId() => Firebase.apps.isEmpty ? null : Firebase.app().options.projectId;

/// The server's display derivative of a Prism wall: at most 2560 px, never the original bytes. Empty when it cannot be
/// addressed, so the caller keeps the thumbnail.
String prismWallpaperPreviewUrl({required String id, required String thumbnail, required String? projectId}) {
  final String thumb = thumbnail.trim();
  if (id.isEmpty || thumb.isEmpty || projectId == null || projectId.isEmpty) return '';
  return Uri.https('us-central1-$projectId.cloudfunctions.net', '/wallpaperPreview', {
    'id': id,
    'thumb': thumb,
  }).toString();
}

/// True when [url] is a server-generated Prism display derivative cached in `PrismFullImageCache`.
bool isPrismWallpaperPreviewUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.path == '/wallpaperPreview' &&
      uri.queryParameters.containsKey('id');
}

/// Width for on-screen Pexels display previews via Imgix. Sharp on phone screens up to QHD+ while avoiding multi-MB raw
/// originals during browsing; Download and Set still use `core.fullUrl` (the raw original).
const int pexelsDisplayPreviewWidth = 1440;

/// Returns a display-sized Pexels preview URL for on-screen rendering while keeping raw originals for download/set.
String pexelsDisplayPreviewUrl(String originalUrl, {String? large2x}) {
  final String trimmed = originalUrl.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.toLowerCase() == 'images.pexels.com') {
    if (uri.queryParameters.containsKey('w') || uri.queryParameters.containsKey('h')) {
      return trimmed;
    }
    return uri
        .replace(
          queryParameters: <String, String>{
            ...uri.queryParameters,
            'auto': 'compress',
            'cs': 'tinysrgb',
            'w': '$pexelsDisplayPreviewWidth',
            'fm': 'webp',
          },
        )
        .toString();
  }
  final String fallback = large2x?.trim() ?? '';
  if (isValidNetworkUrl(fallback)) return fallback;
  return trimmed;
}

/// [provider] resized for a wall drawn with [BoxFit.cover] in [box] logical pixels: enough pixels to cover the box,
/// at most [maxWallpaperDecodeSide] on the long side, and never more than the wall has. With an unknown [pixelSize]
/// the wall decodes at its own size within that cap, so a wide wall still covers a tall box.
ImageProvider sizedWallpaperImage(ImageProvider provider, Size box, double devicePixelRatio, Size? pixelSize) {
  final double boxWidth = math.max(1, box.width * devicePixelRatio);
  final double boxHeight = math.max(1, box.height * devicePixelRatio);
  if (pixelSize == null ||
      pixelSize.isEmpty ||
      !pixelSize.width.isFinite ||
      !pixelSize.height.isFinite ||
      !boxWidth.isFinite ||
      !boxHeight.isFinite) {
    return ResizeImage(
      provider,
      width: maxWallpaperDecodeSide,
      height: maxWallpaperDecodeSide,
      policy: ResizeImagePolicy.fit,
    );
  }
  final double cover = math.max(boxWidth / pixelSize.width, boxHeight / pixelSize.height);
  final double scale = math.min(1, math.min(cover, maxWallpaperDecodeSide / pixelSize.longestSide));
  final int width = math.max(1, math.min(maxWallpaperDecodeSide, (pixelSize.width * scale).round()));
  final int height = math.max(1, math.min(maxWallpaperDecodeSide, (pixelSize.height * scale).round()));
  return ResizeImage(provider, width: width, height: height, policy: ResizeImagePolicy.fit);
}

/// The copy of [display] already on this device, or null: for a Prism wall the original the signed-in user downloaded,
/// then a kept copy of [WallpaperDisplaySource.full] itself. Never touches the network.
Future<File?> wallpaperOfflineCopy(WallpaperDisplaySource display) async {
  final String? id = display.id;
  final WallpaperSource? source = display.source;
  if (id == null || id.isEmpty || source == null) return null;
  try {
    if (source == WallpaperSource.prism) {
      if (display.withheld) return null;
      final String ownerId = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
      if (ownerId.isNotEmpty && getIt.isRegistered<DownloadedWallIndex>()) {
        final File? original = await getIt<DownloadedWallIndex>().localFileForIdentity(id: id, source: source);
        if (!_isCurrentOwner(ownerId)) return null;
        final File? verified = original == null ? null : await OfflineAssetStore.instance.lookup(original.path);
        if (!_isCurrentOwner(ownerId)) return null;
        if (verified != null) return verified;
      }
      return isValidNetworkUrl(display.full) ? await OfflineAssetStore.instance.lookup(display.full) : null;
    }
    if (!isValidNetworkUrl(display.full)) return null;
    return await WallpaperService.resolveToLocalFile(
      display.full,
      allowNetwork: false,
      wallpaperId: id,
      wallpaperSource: source,
    );
  } catch (_) {
    return null;
  }
}

bool _isCurrentOwner(String ownerId) => app_state.prismUser.loggedIn && app_state.prismUser.id.trim() == ownerId;
