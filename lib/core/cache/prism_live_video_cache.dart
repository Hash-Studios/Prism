import 'dart:io';

import 'package:Prism/features/wallpaper_upload/biz/live_upload_limits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// Bounded disk cache shared between [LiveWallVideo] playback (feed and detail) and live-wallpaper actions (Set Live
/// and Save Video) so an MP4 is downloaded once instead of once per surface/action.
class PrismLiveVideoCache {
  PrismLiveVideoCache._();

  static const String key = 'prism_live_videos';
  static const int maxObjects = 12;
  static const Duration stalePeriod = Duration(days: 3);

  static BaseCacheManager? _shared;
  static final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};

  /// Created on first use, so nothing touches the file system before a live video loads.
  static BaseCacheManager get instance =>
      testOverride ??
      (_shared ??= CacheManager(Config(key, stalePeriod: stalePeriod, maxNrOfCacheObjects: maxObjects)));

  /// Replaces the cache manager in tests. Set it back to `null` to restore the shared one.
  @visibleForTesting
  static BaseCacheManager? testOverride;

  /// Returns a verified cached video file for [url] without touching the network, or `null` on miss/error.
  static Future<File?> cachedFile(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return null;
    try {
      final BaseCacheManager? manager = testOverride ?? _shared;
      if (manager == null) {
        final Directory temp = await getTemporaryDirectory();
        if (!await Directory('${temp.path}/$key').exists()) return null;
      }
      final FileInfo? info = await instance.getFileFromCache(url);
      if (info == null) return null;
      return await _verifyVideoFile(info.file, url);
    } catch (_) {
      return null;
    }
  }

  /// Returns the cached video file for [uri], downloading it into the shared disk cache on a miss.
  /// Concurrent calls for the same URL share one download. Returns `null` on failure so callers can fall back.
  static Future<File?> resolveFile(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return Future<File?>.value();
    final String url = uri.toString();
    return _inFlight.putIfAbsent(
      url,
      () => _resolveFile(url).whenComplete(() {
        _inFlight.remove(url);
      }),
    );
  }

  static Future<File?> _resolveFile(String url) async {
    final File? hit = await cachedFile(url);
    if (hit != null) return hit;
    try {
      final File downloaded = await instance.getSingleFile(url);
      return await _verifyVideoFile(downloaded, url);
    } catch (_) {
      return null;
    }
  }

  static Future<File?> _verifyVideoFile(File file, String url) async {
    try {
      final FileStat stat = await file.stat();
      if (stat.type == FileSystemEntityType.file && stat.size > 0 && stat.size <= LiveUploadLimits.maxBytes) {
        return file;
      }
      await instance.removeFile(url);
    } catch (_) {}
    return null;
  }
}
