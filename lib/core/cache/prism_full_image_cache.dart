import 'dart:async';
import 'dart:io' as io;

import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// A [BaseCacheManager] wrapper that maintains a bounded synchronous in-memory index of cached full-image files
/// so grid tiles can check for a cached full wallpaper in O(1) without touching SQLite or the filesystem on a miss.
class IndexedFullImageCacheManager implements BaseCacheManager {
  IndexedFullImageCacheManager(
    this._createDelegate, {
    int maxEntries = PrismFullImageCache.maxObjects,
    DurableJsonStore? indexStore,
  }) : _maxEntries = maxEntries,
       _indexStore = indexStore,
       _indexLoaded = indexStore == null;

  static const String _indexRecordKey = 'entries';

  final BaseCacheManager Function() _createDelegate;
  final int _maxEntries;
  final DurableJsonStore? _indexStore;
  BaseCacheManager? _delegate;
  final Map<String, io.File> _cachedFiles = <String, io.File>{};
  final ValueNotifier<int> _indexVersion = ValueNotifier<int>(0);
  bool _indexLoaded;
  bool _warmRequested = false;
  Future<void>? _loadingIndex;
  bool _persistScheduled = false;

  BaseCacheManager get _inner => _delegate ??= _createDelegate();

  /// Whether the persisted full-image cache index has been loaded into memory.
  bool get isIndexLoaded => _indexLoaded;

  /// Whether at least one full image is currently present in the synchronous in-memory index.
  bool get hasAnyCachedEntries => _cachedFiles.isNotEmpty;

  /// Notifies listeners when the persisted full-image index finishes loading.
  ValueListenable<int> get indexVersion => _indexVersion;

  /// Loads the persisted URL-to-file index once without instantiating the underlying SQLite cache manager.
  Future<void> warmIndex() {
    if (_indexLoaded) return Future<void>.value();
    final Future<void>? existing = _loadingIndex;
    if (existing != null) return existing;
    _warmRequested = true;
    final Future<void> loading = _loadPersistedIndex();
    _loadingIndex = loading;
    return loading.whenComplete(() {
      if (identical(_loadingIndex, loading)) _loadingIndex = null;
    });
  }

  void _warmIndexIfNeeded() {
    if (_indexLoaded || _warmRequested) return;
    unawaited(warmIndex());
  }

  Future<void> _loadPersistedIndex() async {
    final DurableJsonStore? store = _indexStore;
    if (store == null) {
      _indexLoaded = true;
      return;
    }
    var pruned = false;
    try {
      final Map<String, Object?>? stored = await store.read(_indexRecordKey);
      if (stored != null && stored.isNotEmpty) {
        final List<MapEntry<String, String>> candidates = <MapEntry<String, String>>[];
        for (final MapEntry<String, Object?> entry in stored.entries) {
          final Object? rawPath = entry.value;
          if (rawPath is String && rawPath.isNotEmpty) {
            candidates.add(MapEntry<String, String>(entry.key, rawPath));
          } else {
            pruned = true;
          }
          if (candidates.length >= _maxEntries) break;
        }
        final List<MapEntry<String, io.File>?> verified = await Future.wait<MapEntry<String, io.File>?>(
          candidates.map((MapEntry<String, String> entry) async {
            try {
              final io.File file = io.File(entry.value);
              if (await file.exists()) {
                return MapEntry<String, io.File>(entry.key, file);
              }
            } on io.FileSystemException {
              // Drop vanished cache files.
            }
            pruned = true;
            return null;
          }),
        );
        for (final MapEntry<String, io.File>? entry in verified) {
          if (entry == null) continue;
          if (!_cachedFiles.containsKey(entry.key) && _cachedFiles.length < _maxEntries) {
            _cachedFiles[entry.key] = entry.value;
          }
        }
      }
    } catch (_) {
      // Best-effort persisted hint; fall back to normal cache behavior on read error.
    } finally {
      _indexLoaded = true;
      _indexVersion.value++;
    }
    if (pruned) {
      _schedulePersistIndex();
    }
  }

  void _schedulePersistIndex() {
    final DurableJsonStore? store = _indexStore;
    if (store == null || _persistScheduled) return;
    _persistScheduled = true;
    scheduleMicrotask(() {
      _persistScheduled = false;
      final Map<String, Object?> snapshot = <String, Object?>{
        for (final MapEntry<String, io.File> entry in _cachedFiles.entries) entry.key: entry.value.path,
      };
      unawaited(store.write(_indexRecordKey, snapshot).catchError((Object _) {}));
    });
  }

  /// Returns the cached [io.File] if [url] is in the in-memory index, or `null` on a miss with zero I/O.
  io.File? getCachedFileSync(String url) => _cachedFiles[url];

  /// Removes [url] from the in-memory index (e.g. after a corrupt/deleted file read failure).
  void evictFromSyncIndex(String url) {
    if (_cachedFiles.remove(url) != null) {
      _schedulePersistIndex();
    }
  }

  void _record(String cacheKey, io.File file) {
    _cachedFiles.remove(cacheKey);
    _cachedFiles[cacheKey] = file;
    while (_cachedFiles.length > _maxEntries) {
      _cachedFiles.remove(_cachedFiles.keys.first);
    }
    _schedulePersistIndex();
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
    } else if (_cachedFiles.remove(key) != null) {
      _schedulePersistIndex();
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
    if (_cachedFiles.remove(key) != null) {
      _schedulePersistIndex();
    }
    return _inner.removeFile(key);
  }

  @override
  Future<void> emptyCache() {
    if (_cachedFiles.isNotEmpty) {
      _cachedFiles.clear();
      _schedulePersistIndex();
    }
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
        indexStore: DurableJsonStore('prism_full_index'),
      ));

  /// Whether [instance] maintains a synchronous in-memory index of cached full URLs.
  ///
  /// Always `true` in production; `false` when a test overrides [testOverride] with a raw mock [BaseCacheManager].
  static bool get hasSyncIndex => instance is IndexedFullImageCacheManager;

  /// Whether the persisted full-image sync index has finished loading.
  static bool get isIndexLoaded {
    final BaseCacheManager manager = instance;
    return manager is IndexedFullImageCacheManager && manager.isIndexLoaded;
  }

  /// Whether the synchronous full-image index currently tracks at least one cached file.
  static bool get hasAnyCachedEntries {
    final BaseCacheManager manager = instance;
    return manager is IndexedFullImageCacheManager && manager.hasAnyCachedEntries;
  }

  /// Notifies listeners when the persisted full-image index finishes loading.
  static ValueListenable<int>? get indexVersion {
    final BaseCacheManager manager = instance;
    return manager is IndexedFullImageCacheManager ? manager.indexVersion : null;
  }

  /// Starts loading the persisted full-image index once in the background without touching SQLite.
  static void warmIndex() {
    final BaseCacheManager manager = instance;
    if (manager is IndexedFullImageCacheManager) {
      manager._warmIndexIfNeeded();
    }
  }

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
