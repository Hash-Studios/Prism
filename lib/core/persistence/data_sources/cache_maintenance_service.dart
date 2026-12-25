import 'dart:convert';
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

const int cacheOrphanCleanupVersionTarget = 1;
const String _autoRotateAppliedSourcesKey = 'autoRotate.appliedSources';

const Map<String, Duration> prismCacheStalePeriods = <String, Duration>{
  DefaultCacheManager.key: Duration(days: 30),
  PrismImageCache.key: PrismImageCache.stalePeriod,
  PrismFullImageCache.key: PrismFullImageCache.stalePeriod,
  PrismLiveVideoCache.key: PrismLiveVideoCache.stalePeriod,
};

const List<String> prismCacheSizeFolders = <String>[
  DefaultCacheManager.key,
  PrismImageCache.key,
  PrismFullImageCache.key,
  PrismLiveVideoCache.key,
  tintedWallpaperFolder,
];

class OrphanCacheSweepArgs {
  const OrphanCacheSweepArgs({
    required this.tempPath,
    required this.maxAgeMsByFolder,
    required this.nowMs,
    this.protectedPaths = const <String>[],
  });

  final String tempPath;
  final Map<String, int> maxAgeMsByFolder;
  final int nowMs;
  final List<String> protectedPaths;
}

class OrphanCacheSweepResult {
  const OrphanCacheSweepResult({required this.deletedFiles, required this.failedFiles, required this.freedBytes});

  final int deletedFiles;
  final int failedFiles;
  final int freedBytes;
}

String? _normalizeLocalPath(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  String candidate;
  if (trimmed.startsWith('file://')) {
    try {
      candidate = Uri.parse(trimmed).toFilePath();
    } catch (_) {
      return null;
    }
  } else if (trimmed.startsWith('/')) {
    candidate = trimmed;
  } else {
    return null;
  }
  return path.normalize(candidate.replaceAll('/0//', '/0/'));
}

Set<String> _expandProtectedPaths(Iterable<String> rawPaths) {
  final Set<String> protected = <String>{};
  for (final String raw in rawPaths) {
    final String? normalized = _normalizeLocalPath(raw);
    if (normalized == null) continue;
    protected.add(normalized);
    try {
      protected.add(path.normalize(File(normalized).resolveSymbolicLinksSync()));
    } on FileSystemException {
      // File may already be missing; keep its normalized path anyway.
    }
  }
  return protected;
}

List<String> collectProtectedCachePaths(SettingsLocalDataSource settings) {
  final Set<String> paths = <String>{};
  void addIfLocal(Object? value) {
    if (value is! String) return;
    final String? normalized = _normalizeLocalPath(value);
    if (normalized != null) paths.add(normalized);
  }

  try {
    final String rawHistory = settings.get<String>(PersistenceKeys.wallpaperHistoryItems, defaultValue: '');
    if (rawHistory.isNotEmpty) {
      final Object? decoded = jsonDecode(rawHistory);
      if (decoded is List<Object?>) {
        for (final Object? entry in decoded) {
          if (entry is Map<Object?, Object?>) {
            addIfLocal(entry['fullUrl']);
            addIfLocal(entry['thumbnailUrl']);
          }
        }
      }
    }
  } catch (_) {}

  try {
    final String rawRotate = settings.get<String>(_autoRotateAppliedSourcesKey, defaultValue: '');
    if (rawRotate.isNotEmpty) {
      final Object? decoded = jsonDecode(rawRotate);
      if (decoded is List<Object?>) {
        for (final Object? entry in decoded) {
          addIfLocal(entry);
        }
      }
    }
  } catch (_) {}

  return paths.toList(growable: false);
}

int computeImageCacheBytesInIsolate(String tempPath) {
  int total = 0;
  for (final String name in prismCacheSizeFolders) {
    final Directory dir = Directory(path.join(tempPath, name));
    try {
      if (FileSystemEntity.typeSync(dir.path, followLinks: false) != FileSystemEntityType.directory) continue;
      for (final FileSystemEntity entry in dir.listSync(recursive: true, followLinks: false)) {
        if (entry is! File) continue;
        try {
          total += entry.lengthSync();
        } on FileSystemException {
          continue;
        }
      }
    } on FileSystemException {
      continue;
    }
  }
  return total;
}

OrphanCacheSweepResult sweepOrphanedCacheFilesInIsolate(OrphanCacheSweepArgs args) {
  final Set<String> protected = _expandProtectedPaths(args.protectedPaths);
  int deletedFiles = 0;
  int failedFiles = 0;
  int freedBytes = 0;

  for (final MapEntry<String, int> folder in args.maxAgeMsByFolder.entries) {
    final Directory dir = Directory(path.join(args.tempPath, folder.key));
    final DateTime cutoff = DateTime.fromMillisecondsSinceEpoch(args.nowMs - folder.value);
    try {
      if (FileSystemEntity.typeSync(dir.path, followLinks: false) != FileSystemEntityType.directory) continue;
      for (final FileSystemEntity entry in dir.listSync(recursive: true, followLinks: false)) {
        if (entry is! File) continue;
        final String normalized = path.normalize(entry.path);
        if (protected.contains(normalized)) continue;
        if (protected.isNotEmpty) {
          try {
            if (protected.contains(path.normalize(entry.resolveSymbolicLinksSync()))) continue;
          } on FileSystemException {
            // Fall through to stat/delete handling.
          }
        }
        try {
          final FileStat stat = entry.statSync();
          if (stat.type != FileSystemEntityType.file || !stat.modified.isBefore(cutoff)) continue;
          entry.deleteSync();
          deletedFiles++;
          freedBytes += stat.size;
        } on FileSystemException {
          failedFiles++;
        }
      }
    } on FileSystemException {
      failedFiles++;
    }
  }
  return OrphanCacheSweepResult(deletedFiles: deletedFiles, failedFiles: failedFiles, freedBytes: freedBytes);
}

int deleteCacheDirectoryFilesInIsolate(List<String> dirPaths) {
  int failedFiles = 0;
  for (final String dirPath in dirPaths) {
    final Directory dir = Directory(dirPath);
    try {
      if (FileSystemEntity.typeSync(dir.path, followLinks: false) != FileSystemEntityType.directory) continue;
      for (final FileSystemEntity entry in dir.listSync(recursive: true, followLinks: false)) {
        if (entry is! File) continue;
        try {
          entry.deleteSync();
        } on FileSystemException {
          failedFiles++;
        }
      }
    } on FileSystemException {
      failedFiles++;
    }
  }
  return failedFiles;
}

/// Deletes files older than each cache's stale period left behind by `flutter_cache_manager` 3.4.1.
/// Runs once per [cacheOrphanCleanupVersionTarget] off the main isolate and skips paths referenced
/// by wallpaper history or auto-rotate.
Future<OrphanCacheSweepResult?> cleanupOrphanedCacheFilesOnce({
  required SettingsLocalDataSource settings,
  Future<Directory> Function()? tempDirectoryProvider,
  DateTime? now,
  int targetVersion = cacheOrphanCleanupVersionTarget,
}) async {
  final int doneVersion = settings.get<int>(PersistenceKeys.cacheOrphanCleanupVersion, defaultValue: 0);
  if (doneVersion >= targetVersion) return null;
  try {
    final Directory temp = await (tempDirectoryProvider ?? getTemporaryDirectory)();
    final List<String> protectedPaths = collectProtectedCachePaths(settings);
    final OrphanCacheSweepArgs args = OrphanCacheSweepArgs(
      tempPath: temp.path,
      maxAgeMsByFolder: <String, int>{
        for (final MapEntry<String, Duration> entry in prismCacheStalePeriods.entries)
          entry.key: entry.value.inMilliseconds,
      },
      nowMs: (now ?? DateTime.now()).millisecondsSinceEpoch,
      protectedPaths: protectedPaths,
    );
    final OrphanCacheSweepResult result = await compute(sweepOrphanedCacheFilesInIsolate, args);
    await settings.set(PersistenceKeys.cacheOrphanCleanupVersion, targetVersion);
    return result;
  } catch (error, stackTrace) {
    logger.w('Orphaned cache cleanup failed', tag: 'Cache', error: error, stackTrace: stackTrace);
    return null;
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
      final Directory temp = await getTemporaryDirectory();
      final List<String> cacheDirs = <String>[
        for (final String name in prismCacheStalePeriods.keys) path.join(temp.path, name),
      ];
      final int failedFiles = await compute(deleteCacheDirectoryFilesInIsolate, cacheDirs);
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
