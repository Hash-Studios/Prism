import 'dart:io';

import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/features/wallpaper_upload/biz/live_upload_limits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// Bounded disk cache of live wall MP4s. Set Live and Save Video fill it; [LiveWallVideo] plays a hit from disk and
/// streams a miss, so playback never waits on a full download.
class PrismLiveVideoCache {
  PrismLiveVideoCache._();

  static const String key = 'prism_live_videos';
  static const int maxObjects = 12;
  static const Duration stalePeriod = Duration(days: 3);

  static BaseCacheManager? _shared;

  /// Created on first use, so nothing touches the file system before a live video loads.
  static BaseCacheManager get instance =>
      testOverride ??
      (_shared ??= CacheManager(
        Config(
          key,
          stalePeriod: stalePeriod,
          maxNrOfCacheObjects: maxObjects,
          fileService: HttpFileService(httpClient: PrismHttpClient.instance),
        ),
      ));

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

  /// Copies a downloaded live wall [file] into the shared cache so feed and detail playback reuse it offline.
  /// Never throws: a failed save only costs a later stream.
  static Future<void> save(String url, File file) async {
    try {
      await instance.putFileStream(url, file.openRead(), fileExtension: 'mp4');
    } catch (_) {}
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
