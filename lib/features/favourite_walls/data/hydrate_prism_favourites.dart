import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';

/// Session-scoped in-memory cache of canonical Prism wallpaper lookups keyed by wall `id`.
///
/// Stores both resolved [PrismWallpaper] objects and confirmed misses (`null`) so repeated
/// snapshots and favourite toggles avoid redundant Firestore reads. Transient lookup errors
/// and timeouts are not cached so a subsequent online sync can retry them.
class PrismFavouriteHydrationCache {
  final Map<String, PrismWallpaper?> _entries = <String, PrismWallpaper?>{};

  bool contains(String wallId) => _entries.containsKey(wallId);

  PrismWallpaper? operator [](String wallId) => _entries[wallId];

  void putIfAbsent(String wallId, PrismWallpaper? canonical) {
    if (wallId.isEmpty) return;
    _entries.putIfAbsent(wallId, () => canonical);
  }

  void seedCanonical(PrismWallpaper wallpaper) {
    if (wallpaper.id.isEmpty) return;
    _entries[wallpaper.id] = wallpaper;
  }

  void clear() => _entries.clear();
}

PrismFavouriteWall _withCanonical(PrismFavouriteWall wall, PrismWallpaper canonical) => PrismFavouriteWall(
  id: wall.id,
  wallpaper: canonical,
  favouritedAt: wall.favouritedAt,
  syncStatus: wall.syncStatus,
  pinnedAt: wall.pinnedAt,
);

/// True when [wall] already carries a canonical `walls` document loaded in memory rather than
/// a denormalized `usersv2/{uid}/images` snapshot doc (which has `review == null` and
/// `firestoreDocumentId == wall.id`).
bool _hasCompleteCanonicalFields(PrismFavouriteWall wall) {
  final PrismWallpaper wallpaper = wall.wallpaper;
  final String? docId = wallpaper.firestoreDocumentId;
  return wallpaper.review == true &&
      wallpaper.thumbnailUrl.isNotEmpty &&
      docId != null &&
      docId.isNotEmpty &&
      docId != wall.id;
}

Future<List<FavouriteWallEntity>> hydratePrismFavourites(
  List<FavouriteWallEntity> walls,
  PrismWallpaperRepository prismWallpapers, {
  PrismFavouriteHydrationCache? cache,
  bool fetchMissing = true,
  bool Function()? canCommitCache,
}) async {
  if (walls.isEmpty) return const <FavouriteWallEntity>[];
  final List<FavouriteWallEntity> hydrated = walls.toList();
  final Map<String, List<int>> missingIndicesById = <String, List<int>>{};

  for (int index = 0; index < walls.length; index++) {
    final FavouriteWallEntity wall = walls[index];
    if (wall is! PrismFavouriteWall || BundledWallpapers.isStarterIdentity(wall.id, wall.source)) continue;
    if (cache != null && cache.contains(wall.id)) {
      final PrismWallpaper? cached = cache[wall.id];
      if (cached != null && cached.id == wall.id) {
        hydrated[index] = _withCanonical(wall, cached);
      }
      continue;
    }
    if (_hasCompleteCanonicalFields(wall)) {
      if (cache != null && (canCommitCache == null || canCommitCache())) {
        cache.putIfAbsent(wall.id, wall.wallpaper);
      }
      continue;
    }
    (missingIndicesById[wall.id] ??= <int>[]).add(index);
  }

  if (!fetchMissing || missingIndicesById.isEmpty) return hydrated;

  final List<String> missingIds = missingIndicesById.keys.toList(growable: false);
  final Completer<void> expired = Completer<void>();
  final Timer timer = Timer(const Duration(seconds: 8), () {
    if (!expired.isCompleted) expired.complete();
  });

  try {
    if (prismWallpapers is PrismWallpaperRepositoryImpl) {
      try {
        final Result<Map<String, PrismWallpaper>>? result =
            await Future.any<Result<Map<String, PrismWallpaper>>?>(<Future<Result<Map<String, PrismWallpaper>>?>>[
              prismWallpapers.fetchCanonicalByIds(missingIds),
              expired.future.then<Result<Map<String, PrismWallpaper>>?>((_) => null),
            ]);
        if (result != null && result.isSuccess) {
          final Map<String, PrismWallpaper> canonicalById = result.data ?? const <String, PrismWallpaper>{};
          final bool commit = cache != null && (canCommitCache == null || canCommitCache());
          for (final MapEntry<String, List<int>> entry in missingIndicesById.entries) {
            final PrismWallpaper? canonical = canonicalById[entry.key];
            if (commit) cache.putIfAbsent(entry.key, canonical);
            if (canonical != null && canonical.id == entry.key) {
              for (final int index in entry.value) {
                hydrated[index] = _withCanonical(walls[index] as PrismFavouriteWall, canonical);
              }
            }
          }
        }
      } catch (_) {
        // Keep saved favourite walls intact and leave IDs uncached for a later retry.
      }
      return hydrated;
    }

    var nextIndex = 0;
    Future<void> hydrateNext() async {
      while (nextIndex < missingIds.length && !expired.isCompleted) {
        final String wallId = missingIds[nextIndex++];
        try {
          final Result<PrismWallpaper?>? result = await Future.any<Result<PrismWallpaper?>?>(
            <Future<Result<PrismWallpaper?>?>>[
              prismWallpapers.fetchCanonicalById(wallId),
              expired.future.then<Result<PrismWallpaper?>?>((_) => null),
            ],
          );
          if (result != null && result.isSuccess) {
            final PrismWallpaper? canonical = result.data;
            if (cache != null && (canCommitCache == null || canCommitCache())) {
              cache.putIfAbsent(wallId, canonical);
            }
            if (canonical != null && canonical.id == wallId) {
              for (final int index in missingIndicesById[wallId]!) {
                hydrated[index] = _withCanonical(walls[index] as PrismFavouriteWall, canonical);
              }
            }
          }
        } catch (_) {
          continue;
        }
      }
    }

    await Future.wait(List.generate(math.min(4, missingIds.length), (_) => hydrateNext()));
    return hydrated;
  } finally {
    timer.cancel();
  }
}
