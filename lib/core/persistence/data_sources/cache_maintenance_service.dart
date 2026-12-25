import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/cache/prism_live_video_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/app_icons_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/features/wallpaper_detail/data/wallpaper_tint_renderer.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// The `flutter_cache_manager` folders under the temp directory. Each has a database with the same name.
const List<String> prismCacheFolders = <String>[
  DefaultCacheManager.key,
  PrismImageCache.key,
  PrismFullImageCache.key,
  PrismLiveVideoCache.key,
];

/// A download has no database row until it ends, so a file written this recently is never a leftover.
const Duration _downloadGrace = Duration(minutes: 10);

int computeImageCacheBytesInIsolate(String tempPath) {
  int total = 0;
  for (final String name in const <String>[...prismCacheFolders, tintedWallpaperFolder]) {
    final Directory dir = Directory(path.join(tempPath, name));
    if (!dir.existsSync()) continue;
    for (final FileSystemEntity entry in dir.listSync(recursive: true, followLinks: false)) {
      if (entry is! File) continue;
      try {
        total += entry.lengthSync();
      } on PathNotFoundException {
        continue;
      }
    }
  }
  return total;
}

/// Deletes the files in each folder of [keepByFolder] whose name is not kept. Returns how many could not be deleted.
Future<int> _deleteLeftovers(String tempPath, Map<String, Set<String>> keepByFolder) => compute(
  _deleteLeftoversInIsolate,
  (tempPath: tempPath, keepByFolder: keepByFolder, writtenBefore: DateTime.now().subtract(_downloadGrace)),
);

int _deleteLeftoversInIsolate(({String tempPath, Map<String, Set<String>> keepByFolder, DateTime writtenBefore}) args) {
  int failed = 0;
  for (final MapEntry<String, Set<String>> folder in args.keepByFolder.entries) {
    final Directory dir = Directory(path.join(args.tempPath, folder.key));
    if (!dir.existsSync()) continue;
    for (final FileSystemEntity entry in dir.listSync(followLinks: false)) {
      if (entry is! File || folder.value.contains(path.basename(entry.path))) continue;
      try {
        if (entry.lastModifiedSync().isBefore(args.writtenBefore)) entry.deleteSync();
      } on PathNotFoundException {
        continue;
      } on FileSystemException {
        failed++;
      }
    }
  }
  return failed;
}

/// The files the cache [key] still knows. sqflite shares one connection per database, so closing this one would close
/// the cache manager's too.
Future<Set<String>> _trackedCacheFiles(String key) async {
  final CacheObjectProvider rows = CacheObjectProvider(databaseName: key);
  await rows.open();
  return <String>{for (final CacheObject row in await rows.getAllObjects()) row.relativePath};
}

/// Deletes, once per install, the files that `flutter_cache_manager` 3.4.1 dropped from its database but left on disk.
Future<void> deleteUntrackedCacheFilesOnce(
  SettingsLocalDataSource settings, {
  @visibleForTesting Future<Set<String>> Function(String key) trackedFiles = _trackedCacheFiles,
}) async {
  if (settings.get<bool>(PersistenceKeys.untrackedCacheFilesDeleted, defaultValue: false)) return;
  try {
    final String temp = (await getTemporaryDirectory()).path;
    final Map<String, Set<String>> keep = <String, Set<String>>{
      for (final String key in prismCacheFolders)
        if (await Directory(path.join(temp, key)).exists()) key: await trackedFiles(key),
    };
    final int failed = await _deleteLeftovers(temp, keep);
    if (failed > 0) {
      logger.w('Could not delete $failed leftover cache file(s)', tag: 'Cache');
      return;
    }
    await settings.set(PersistenceKeys.untrackedCacheFilesDeleted, true);
  } catch (error, stackTrace) {
    logger.w('Leftover cache cleanup failed', tag: 'Cache', error: error, stackTrace: stackTrace);
  }
}

@lazySingleton
class CacheMaintenanceService {
  CacheMaintenanceService(
    this._appIconsLocal, {
    @ignoreParam BaseCacheManager? imageCache,
    @ignoreParam BaseCacheManager? thumbnailCache,
    @ignoreParam BaseCacheManager? fullImageCache,
    @ignoreParam BaseCacheManager? liveVideoCache,
    @ignoreParam OfflineAssetStore? offlineAssetStore,
  }) : _imageCache = imageCache,
       _thumbnailCache = thumbnailCache,
       _fullImageCache = fullImageCache,
       _liveVideoCache = liveVideoCache,
       _offlineAssetStore = offlineAssetStore;

  final AppIconsLocalDataSource _appIconsLocal;
  final BaseCacheManager? _imageCache;
  final BaseCacheManager? _thumbnailCache;
  final BaseCacheManager? _fullImageCache;
  final BaseCacheManager? _liveVideoCache;
  final OfflineAssetStore? _offlineAssetStore;

  Future<int> retainedAssetBytes() => (_offlineAssetStore ?? OfflineAssetStore.instance).storedBytes;

  Future<void> clearRetainedAssets() => (_offlineAssetStore ?? OfflineAssetStore.instance).clearRetained();

  /// Runs every step even when one fails. Returns whether all of them worked.
  Future<bool> clearTransientCache() async {
    bool cleared = true;
    final steps = <Future<void> Function()>[
      () => (_imageCache ?? DefaultCacheManager()).emptyCache(),
      () => (_thumbnailCache ?? PrismImageCache.instance).emptyCache(),
      () => (_fullImageCache ?? PrismFullImageCache.instance).emptyCache(),
      () => (_liveVideoCache ?? PrismLiveVideoCache.instance).emptyCache(),
      () async => PaintingBinding.instance.imageCache.clear(),
      clearTintedWallpapers,
      _appIconsLocal.clear,
      () async {
        final documents = await getApplicationDocumentsDirectory();
        if (await documents.exists()) {
          final deletions = <Future<void>>[];
          await for (final entry in documents.list(followLinks: false)) {
            final name = path.basename(entry.path);
            if ((entry is Directory && name == 'images') ||
                (entry is File &&
                    name.startsWith('filtered_') &&
                    name.endsWith('_pic.jpg') &&
                    name.length >= 'filtered__pic.jpg'.length)) {
              deletions.add(() async {
                try {
                  await entry.delete(recursive: entry is Directory);
                } catch (error, stackTrace) {
                  cleared = false;
                  logger.w('Could not delete editor scratch entry', tag: 'Cache', error: error, stackTrace: stackTrace);
                }
              }());
            }
          }
          if (deletions.isNotEmpty) {
            await Future.wait(deletions);
          }
        }
      },
    ];

    await Future.wait(
      steps.map((Future<void> Function() step) async {
        try {
          await step();
        } catch (error, stackTrace) {
          cleared = false;
          logger.w('A cache clear step failed', tag: 'Cache', error: error, stackTrace: stackTrace);
        }
      }),
    );

    try {
      final String temp = (await getTemporaryDirectory()).path;
      final int failedFiles = await _deleteLeftovers(temp, <String, Set<String>>{
        for (final String key in prismCacheFolders) key: const <String>{},
      });
      if (failedFiles > 0) {
        cleared = false;
        logger.w('Could not delete $failedFiles cached file(s)', tag: 'Cache');
      }
    } catch (error, stackTrace) {
      cleared = false;
      logger.w('Could not sweep cache folders', tag: 'Cache', error: error, stackTrace: stackTrace);
    }
    return cleared;
  }
}
