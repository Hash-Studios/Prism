import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_detail_rules.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Longest side, in pixels, that a large surface decodes. A 4K original stays whole; an 8K one is halved.
const int maxWallpaperDecodeSide = 4096;

/// Target pixel width for Pexels banner/carousel previews: crisp at 3x Retina on a phone-width card (~390 dp).
const int pexelsBannerWidth = 1170;

const List<int> _prismPreviewWidthPresets = <int>[600, 1170, 1440, 2560];
const int _prismCompactPreviewWidth = 600;
const int _prismBannerPreviewWidth = 1170;

/// Snaps [requestedWidth] up to the smallest server preview width preset (`[600, 1170, 1440, 2560]`).
int snapPrismPreviewWidth(int requestedWidth) {
  if (requestedWidth <= 0) return _prismBannerPreviewWidth;
  for (final int preset in _prismPreviewWidthPresets) {
    if (requestedWidth <= preset) return preset;
  }
  return _prismPreviewWidthPresets.last;
}

int _defaultPrismPreviewWidth() {
  if (LowDataMode.enabled.value) return _prismCompactPreviewWidth;
  final Iterable<ui.FlutterView> views = ui.PlatformDispatcher.instance.views;
  if (views.isEmpty) return _prismBannerPreviewWidth;
  final Size physicalSize = views.first.physicalSize;
  if (physicalSize.isEmpty || !physicalSize.shortestSide.isFinite) {
    return _prismBannerPreviewWidth;
  }
  return snapPrismPreviewWidth(physicalSize.shortestSide.ceil());
}

String _capPrismPreviewUrl(String url, {required int maxWidth}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.path != '/wallpaperPreview' || !uri.queryParameters.containsKey('id')) {
    return url;
  }
  final Map<String, String> query = Map<String, String>.from(uri.queryParameters);
  final int? existingWidth = int.tryParse(query['w'] ?? '');
  final int targetWidth = existingWidth != null && existingWidth > 0 && existingWidth < maxWidth
      ? snapPrismPreviewWidth(existingWidth)
      : snapPrismPreviewWidth(maxWidth);
  query['fmt'] = 'webp';
  query['w'] = '$targetWidth';
  return uri.replace(queryParameters: query).toString();
}

String _pexelsResizedUrl(String url, {required int maxWidth}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https' || uri.host != 'images.pexels.com' || uri.path.isEmpty) {
    return url;
  }
  try {
    final Map<String, String> query = Map<String, String>.from(uri.queryParameters);
    final int? existingWidth = int.tryParse(query['w'] ?? '');
    final int parsedDpr = int.tryParse(query['dpr'] ?? '') ?? 1;
    final int dpr = parsedDpr > 0 ? parsedDpr : 1;
    final int? effectiveWidth = existingWidth != null && existingWidth > 0 ? existingWidth * dpr : null;
    final int width = effectiveWidth != null && effectiveWidth < maxWidth ? effectiveWidth : maxWidth;
    final int? existingHeight = int.tryParse(query['h'] ?? '');
    if (query['fit'] == 'crop' && existingHeight != null && existingHeight > 0) {
      // A crop keeps its aspect only when `h` scales with `w`. Without a width the aspect is unknown, so keep the URL.
      if (effectiveWidth == null) return url;
      query['h'] = '${(existingHeight * dpr * width / effectiveWidth).round()}';
    } else {
      query.remove('h');
    }
    // `w` and `h` are physical pixels now, so `dpr` must not scale them again.
    query.remove('dpr');
    query['auto'] = 'compress';
    query['cs'] = 'tinysrgb';
    query['fm'] = 'webp';
    query['w'] = '$width';
    return uri.replace(queryParameters: query).toString();
  } on FormatException {
    return url;
  }
}

/// Rewrites an `images.pexels.com` URL to a crisp [pexelsBannerWidth]-wide WebP Imgix derivative for banner cards.
/// Never upscales URLs whose effective pixel width is already narrower, and leaves non-Pexels or malformed URLs as-is.
String pexelsBannerUrl(String url) => _pexelsResizedUrl(url, maxWidth: pexelsBannerWidth);

/// Returns a capped 600 px WebP preview URL for [url] in Data saver mode, or empty when [url] cannot be resized
/// server-side (such as an unresized Wallhaven original), telling the caller to stay on the thumbnail.
String lowDataWallpaperPreviewUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return '';
  if (isPrismWallpaperPreviewUrl(trimmed)) {
    return _capPrismPreviewUrl(trimmed, maxWidth: _prismCompactPreviewWidth);
  }
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.scheme == 'https' && uri.host == 'images.pexels.com' && uri.path.isNotEmpty) {
    return _pexelsResizedUrl(trimmed, maxWidth: _prismCompactPreviewWidth);
  }
  return '';
}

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
  factory WallpaperDisplaySource.of(FeedItemEntity entity, {String? projectId, int? previewWidth}) =>
      WallpaperDisplaySource.forWall(
        id: entity.id,
        source: entity.source,
        thumbnail: entity.thumbnailUrl,
        fullUrl: entity.fullUrl,
        withheld: entity.maybeWhen(prism: (_, wall) => wall.isStreakExclusive, orElse: () => false),
        pixelSize: wallpaperPixelSize(entity.wallpaperCore),
        projectId: projectId,
        previewWidth: previewWidth,
      );

  /// The same rules as [WallpaperDisplaySource.of], from the fields a route carries.
  ///
  /// A Prism wall gets the preview derivative, or only its thumbnail when it is [withheld] (streak-exclusive) or
  /// the preview cannot be addressed. A bundled starter uses its file. Wallhaven and Pexels use their public original,
  /// so full-screen surfaces never lose detail.
  /// A [fullUrl] that is not a network URL is never read as a path here: a feed field must not open a local file.
  factory WallpaperDisplaySource.forWall({
    required String id,
    required WallpaperSource source,
    required String thumbnail,
    String fullUrl = '',
    bool withheld = false,
    Size? pixelSize,
    String? projectId,
    int? previewWidth,
  }) {
    final String thumb = thumbnail.trim();
    final String original = fullUrl.trim();
    final String thumbnailCandidate = source == WallpaperSource.prism && thumb == original ? '' : thumb;
    final String displayThumb = isValidNetworkUrl(thumbnailCandidate) ? thumbnailCandidate : '';
    final String full;
    if (BundledWallpapers.isStarterIdentity(id, source)) {
      full = '${Directory.systemTemp.path}/prism-bundled-wallpapers/$id.jpg';
    } else if (OriginalAccessService.isPlaceWall(id, source)) {
      // A Place wall is a public render with no walls doc. The preview endpoint rejects its colon id.
      full = isValidNetworkUrl(original) ? original : '';
    } else if (source == WallpaperSource.prism) {
      full = withheld
          ? ''
          : prismWallpaperPreviewUrl(
              id: id,
              thumbnail: displayThumb,
              projectId: projectId ?? _projectId(),
              width: previewWidth,
            );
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

  /// Returns a copy right-sized for a Home carousel or WOTD banner card.
  /// Pexels originals are capped to a crisp [pexelsBannerWidth]-wide WebP Imgix derivative and Prism server previews
  /// are capped to 1170 px WebP (600 px in Data saver mode), while Detail/Download/Set keep the untouched [full].
  WallpaperDisplaySource forBanner() {
    if (full.isEmpty) return this;
    if (source == WallpaperSource.pexels) {
      final String sized = pexelsBannerUrl(full);
      if (sized == full) return this;
      return WallpaperDisplaySource(
        thumbnail: thumbnail,
        full: sized,
        id: id,
        source: source,
        pixelSize: pixelSize,
        withheld: withheld,
      );
    }
    if (source == WallpaperSource.prism && isPrismWallpaperPreviewUrl(full)) {
      final int cap = LowDataMode.enabled.value ? _prismCompactPreviewWidth : _prismBannerPreviewWidth;
      final String sized = _capPrismPreviewUrl(full, maxWidth: cap);
      if (sized == full) return this;
      return WallpaperDisplaySource(
        thumbnail: thumbnail,
        full: sized,
        id: id,
        source: source,
        pixelSize: pixelSize,
        withheld: withheld,
      );
    }
    return this;
  }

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

/// The server's display derivative of a Prism wall: WebP snapped to the smallest width preset covering the display
/// (`[600, 1170, 1440, 2560]`), never the original bytes. Empty when it cannot be addressed, so the caller keeps the
/// thumbnail.
String prismWallpaperPreviewUrl({
  required String id,
  required String thumbnail,
  required String? projectId,
  int? width,
}) {
  final String thumb = thumbnail.trim();
  if (id.isEmpty || thumb.isEmpty || projectId == null || projectId.isEmpty) return '';
  final int resolvedWidth = LowDataMode.enabled.value
      ? _prismCompactPreviewWidth
      : width != null
      ? snapPrismPreviewWidth(width)
      : _defaultPrismPreviewWidth();
  return Uri.https('us-central1-$projectId.cloudfunctions.net', '/wallpaperPreview', <String, String>{
    'id': id,
    'thumb': thumb,
    'fmt': 'webp',
    'w': '$resolvedWidth',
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

/// Width for Pexels tile previews via Imgix (taste quiz tiles). Sharp on half-width tablet tiles. Full-screen surfaces
/// keep the raw original.
const int pexelsTilePreviewWidth = 1200;

/// Returns a tile-sized Pexels preview URL. Only for small display slots; full-screen surfaces use the original.
String pexelsTilePreviewUrl(String originalUrl, {String? large2x}) {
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
            'w': '$pexelsTilePreviewWidth',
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
