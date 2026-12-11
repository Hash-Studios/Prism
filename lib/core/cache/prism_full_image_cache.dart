import 'dart:async';
import 'dart:io' as io;

import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// A [BaseCacheManager] wrapper that maintains a bounded synchronous in-memory index of cached full-image files
/// so grid tiles can check for a cached full wallpaper in O(1) without touching SQLite or the filesystem on a miss.
class IndexedFullImageCacheManager implements BaseCacheManager {
  IndexedFullImageCacheManager(this._createDelegate, {int maxEntries = PrismFullImageCache.maxObjects})
    : _maxEntries = maxEntries;

  final BaseCacheManager Function() _createDelegate;
  final int _maxEntries;
  BaseCacheManager? _delegate;
  final Map<String, io.File> _cachedFiles = <String, io.File>{};

  BaseCacheManager get _inner => _delegate ??= _createDelegate();

  /// Returns the cached [io.File] if [url] is in the in-memory index, or `null` on a miss with zero I/O.
  io.File? getCachedFileSync(String url) => _cachedFiles[url];

  /// Removes [url] from the in-memory index (e.g. after a corrupt/deleted file read failure).
  void evictFromSyncIndex(String url) => _cachedFiles.remove(url);

  void _record(String cacheKey, io.File file) {
    _cachedFiles.remove(cacheKey);
    _cachedFiles[cacheKey] = file;
    while (_cachedFiles.length > _maxEntries) {
      _cachedFiles.remove(_cachedFiles.keys.first);
    }
  }

  @override
  Future<cache_file.File> getSingleFile(String url, {String? key, Map<String, String>? headers}) async {
    final String cacheKey = key ?? url;
    final cache_file.File file = switch ((key, headers)) {
      (final String k, final Map<String, String> h) => await _inner.getSingleFile(url, key: k, headers: h),
      (final String k, null) => await _inner.getSingleFile(url, key: k),
      (null, final Map<String, String> h) => await _inner.getSingleFile(url, headers: h),
      (null, null) => await _inner.getSingleFile(url),
    };
    _record(cacheKey, file);
    return file;
  }

  @override
  @Deprecated('Prefer to use the new getFileStream method')
  Stream<FileInfo> getFile(String url, {String? key, Map<String, String>? headers}) =>
      getFileStream(url, key: key, headers: headers).where((FileResponse r) => r is FileInfo).cast<FileInfo>();

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    final String cacheKey = key ?? url;
    return _inner.getFileStream(url, key: key, headers: headers, withProgress: withProgress).map((
      FileResponse response,
    ) {
      if (response is FileInfo) {
        _record(cacheKey, response.file);
      }
      return response;
    });
  }

  @override
  Future<FileInfo> downloadFile(String url, {String? key, Map<String, String>? authHeaders, bool force = false}) async {
    final String cacheKey = key ?? url;
    final FileInfo info = await _inner.downloadFile(url, key: key, authHeaders: authHeaders, force: force);
    _record(cacheKey, info.file);
    return info;
  }

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) async {
    final FileInfo? info = await _inner.getFileFromCache(key, ignoreMemCache: ignoreMemCache);
    if (info != null) {
      _record(key, info.file);
    } else {
      _cachedFiles.remove(key);
    }
    return info;
  }

  @override
  Future<FileInfo?> getFileFromMemory(String key) async {
    final FileInfo? info = await _inner.getFileFromMemory(key);
    if (info != null) {
      _record(key, info.file);
    }
    return info;
  }

  @override
  Future<cache_file.File> putFile(
    String url,
    Uint8List fileBytes, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) async {
    final String cacheKey = key ?? url;
    final cache_file.File file = await _inner.putFile(
      url,
      fileBytes,
      key: key,
      eTag: eTag,
      maxAge: maxAge,
      fileExtension: fileExtension,
    );
    _record(cacheKey, file);
    return file;
  }

  @override
  Future<cache_file.File> putFileStream(
    String url,
    Stream<List<int>> source, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) async {
    final String cacheKey = key ?? url;
    final cache_file.File file = await _inner.putFileStream(
      url,
      source,
      key: key,
      eTag: eTag,
      maxAge: maxAge,
      fileExtension: fileExtension,
    );
    _record(cacheKey, file);
    return file;
  }

  @override
  Future<void> removeFile(String key) {
    _cachedFiles.remove(key);
    return _inner.removeFile(key);
  }

  @override
  Future<void> emptyCache() {
    _cachedFiles.clear();
    return _inner.emptyCache();
  }

  @override
  Future<void> dispose() {
    _cachedFiles.clear();
    final BaseCacheManager? delegate = _delegate;
    _delegate = null;
    return delegate == null ? Future<void>.value() : delegate.dispose();
  }
}

/// The disk cache for full-size wallpapers. The default manager keeps 200 files for 30 days, which at 2 to 5 MB each
/// can grow to about 1 GB. This one keeps 60 files for 7 days.
class PrismFullImageCache {
  PrismFullImageCache._();

  static const String key = 'prism_full';
  static const int maxObjects = 60;
  static const Duration stalePeriod = Duration(days: 7);

  static IndexedFullImageCacheManager? _shared;

  /// Shares the keep-alive client but sends no `Accept: image/webp`: Download, Set Wallpaper, AI Save and Edit read
  /// these files, so they must keep the original JPEG or PNG bytes.
  static HttpFileService createFileService() => HttpFileService(httpClient: PrismImageFileService.sharedHttpClient);

  /// Created on first use, so nothing touches the file system before an image loads.
  static BaseCacheManager get instance =>
      testOverride ??
      (_shared ??= IndexedFullImageCacheManager(
        () => CacheManager(
          Config(key, stalePeriod: stalePeriod, maxNrOfCacheObjects: maxObjects, fileService: createFileService()),
        ),
      ));

  /// Whether [instance] maintains a synchronous in-memory index of cached full URLs.
  ///
  /// Always `true` in production; `false` when a test overrides [testOverride] with a raw mock [BaseCacheManager].
  static bool get hasSyncIndex => instance is IndexedFullImageCacheManager;

  /// Synchronous O(1) lookup for a cached full wallpaper file without querying SQLite or initializing the cache.
  static io.File? getCachedFileSync(String url) {
    final BaseCacheManager manager = instance;
    return manager is IndexedFullImageCacheManager ? manager.getCachedFileSync(url) : null;
  }

  /// Drops [url] from the synchronous in-memory index after a failed local read.
  static void evictFromSyncIndex(String url) {
    final BaseCacheManager manager = instance;
    if (manager is IndexedFullImageCacheManager) {
      manager.evictFromSyncIndex(url);
    }
  }

  /// Replaces the cache manager in tests. Set it back to `null` to restore the shared one.
  @visibleForTesting
  static BaseCacheManager? testOverride;
}
