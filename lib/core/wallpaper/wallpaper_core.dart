import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/l10n/l10n.dart';

/// What screen readers say for a wallpaper tile in any grid.
String wallpaperSemanticLabel(String? author, AppLocalizations l10n) {
  final String name = author?.trim() ?? '';
  return name.isEmpty ? l10n.coreWallpaperSemanticLabel : l10n.coreWallpaperBySemanticLabel(name);
}

/// Diagnostic label for wallpaper lookup failures. Views choose localized copy from failure type and code.
const String wallpaperLoadFailureMessage = 'Wallpaper lookup failed';

final RegExp _wallhavenCropPath = RegExp('^/(?:lg|small)/');

bool isSafePrismThumbnailUrl(String value) {
  final Uri? uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort && uri.port != 443 ||
      uri.hasQuery ||
      uri.hasFragment) {
    return false;
  }
  final String previewBase = Env.normalize(Env.r2PreviewBaseUrl);
  if (uri.host == 'prismwalls.com' &&
      RegExp(r'^/api/ai/assets/ai/studio/thumb_[A-Za-z0-9_-]+\.jpg$').hasMatch(uri.path)) {
    return true;
  }
  final Uri? base = Uri.tryParse(previewBase);
  if (base != null &&
      base.scheme == 'https' &&
      base.host.isNotEmpty &&
      base.userInfo.isEmpty &&
      !base.hasPort &&
      !base.hasQuery &&
      !base.hasFragment) {
    final String prefix = '${base.path.replaceFirst(RegExp(r'/$'), '')}/previews/';
    if (uri.origin == base.origin &&
        uri.path.startsWith(prefix) &&
        RegExp(r'^[a-f0-9]{64}\.img$').hasMatch(uri.path.substring(prefix.length))) {
      return true;
    }
  }
  if (uri.host != 'raw.githubusercontent.com' ||
      uri.pathSegments.length < 4 ||
      Env.normalize(Env.ghUsername).isEmpty ||
      Env.normalize(Env.ghRepoWalls).isEmpty ||
      uri.pathSegments.any((part) => part.isEmpty || part == '.' || part == '..' || part.contains('/')) ||
      uri.pathSegments[0].toLowerCase() != Env.normalize(Env.ghUsername).toLowerCase() ||
      uri.pathSegments[1] != Env.normalize(Env.ghRepoWalls) ||
      uri.pathSegments.last.isEmpty) {
    return false;
  }
  return uri.pathSegments.last.startsWith('thumb_');
}

const int _pexelsGridThumbnailWidth = 540;
const int _normalizedThumbCacheLimit = 512;
final Map<String, String> _normalizedThumbCache = <String, String>{};

String normalizeWallpaperThumbnailUrl(String thumbnailUrl) {
  if (!thumbnailUrl.contains('th.wallhaven.cc') && !thumbnailUrl.contains('images.pexels.com')) {
    return thumbnailUrl;
  }
  final String? cached = _normalizedThumbCache[thumbnailUrl];
  if (cached != null) return cached;

  String result = thumbnailUrl;
  final Uri? uri = Uri.tryParse(thumbnailUrl);
  if (uri != null) {
    if (uri.host == 'th.wallhaven.cc') {
      final String path = uri.path;
      if (_wallhavenCropPath.hasMatch(path)) {
        // lg and small are 432x243 and 300x200 landscape crops. orig is about 212x300 at the wall's own aspect.
        result = uri.replace(path: path.replaceFirst(_wallhavenCropPath, '/orig/')).toString();
      }
    } else if (uri.host == 'images.pexels.com') {
      try {
        final Map<String, String> query = uri.queryParameters;
        if (query['fit'] == 'crop' && query.containsKey('w') && query.containsKey('h')) {
          final Map<String, String> updated = Map<String, String>.from(query)
            ..['fit'] = 'max'
            ..['fm'] = 'webp'
            ..remove('h');
          final int? existingWidth = int.tryParse(query['w'] ?? '');
          final int parsedDpr = int.tryParse(query['dpr'] ?? '') ?? 1;
          final int dpr = parsedDpr > 0 ? parsedDpr : 1;
          if (existingWidth != null && existingWidth > 0) {
            final int effectiveWidth = existingWidth * dpr;
            final int width = effectiveWidth > _pexelsGridThumbnailWidth ? _pexelsGridThumbnailWidth : effectiveWidth;
            updated['w'] = '$width';
            updated.remove('dpr');
          }
          result = uri.replace(queryParameters: updated).toString();
        }
      } on FormatException {
        result = thumbnailUrl;
      }
    }
  }
  if (_normalizedThumbCache.length >= _normalizedThumbCacheLimit) {
    _normalizedThumbCache.remove(_normalizedThumbCache.keys.first);
  }
  _normalizedThumbCache[thumbnailUrl] = result;
  return result;
}

class WallpaperCore {
  const WallpaperCore({
    required this.id,
    required this.source,
    required this.fullUrl,
    required String thumbnailUrl,
    this.resolution,
    this.sizeBytes,
    this.authorName,
    this.authorEmail,
    this.authorUid,
    this.authorPhoto,
    this.authorId,
    this.category,
    this.createdAt,
    this.width,
    this.height,
    this.favourites,
  }) : _thumbnailUrl = thumbnailUrl;

  final String id;
  final WallpaperSource source;
  final String fullUrl;
  final String _thumbnailUrl;

  /// Wallhaven lg/small and Pexels tiny variants crop the original aspect ratio, so this maps them to uncropped ones.
  String get thumbnailUrl => normalizeWallpaperThumbnailUrl(_thumbnailUrl);

  final String? resolution;
  final int? sizeBytes;
  final String? authorName;
  final String? authorEmail;
  final String? authorUid;
  final String? authorPhoto;
  final String? authorId;
  final String? category;
  final DateTime? createdAt;
  final int? width;
  final int? height;
  final int? favourites;
}
