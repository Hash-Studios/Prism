import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_sentinels.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/data/favourites_sync_service.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_store.dart';
import 'package:Prism/features/favourite_walls/data/hydrate_prism_favourites.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:injectable/injectable.dart';

const int _maxBatchDeletes = 400;

/// A Firestore write waits for the server. Offline it never completes, so the app stops waiting
/// after this long. The SDK keeps the write and sends it when the network returns.
const Duration _writeTimeout = Duration(seconds: 8);
const Duration _readTimeout = Duration(seconds: 8);

bool _isPermanentFavouriteFailure(Object error) => const <String>{
  'permission-denied',
  'invalid-argument',
  'failed-precondition',
  'unauthenticated',
}.contains(mapFirestoreError(error).code);

@LazySingleton(as: FavouriteWallsRepository)
class FavouriteWallsRepositoryImpl implements FavouriteWallsRepository {
  FavouriteWallsRepositoryImpl(
    this._firestoreClient,
    this._favoritesLocal,
    this._guestStore,
    this._prismWallpapers, {
    @ignoreParam FavouritesSyncService? syncService,
  }) : _syncService = syncService;

  final FirestoreClient _firestoreClient;
  final FavoritesLocalDataSource _favoritesLocal;
  final GuestFavouritesStore _guestStore;
  final PrismWallpaperRepository _prismWallpapers;
  final FavouritesSyncService? _syncService;
  final PrismFavouriteHydrationCache _localHydrationCache = PrismFavouriteHydrationCache();
  String? _lastLocalCacheUserId;

  String _collectionPath(String userId) => 'usersv2/$userId/images';

  FavouritesSyncService? get _resolvedSyncService =>
      _syncService ?? (getIt.isRegistered<FavouritesSyncService>() ? getIt<FavouritesSyncService>() : null);

  FavouritesSyncUpdate? _warmedSyncSnapshot(String userId) {
    final FavouritesSyncService? sync = _resolvedSyncService;
    if (sync == null) return null;
    try {
      return sync.latestFor(userId);
    } catch (_) {
      // Partial Fake FavouritesSyncService instances in unrelated widget tests may not implement latestFor.
      return null;
    }
  }

  PrismFavouriteHydrationCache _effectiveHydrationCache(String userId) {
    final FavouritesSyncService? sync = _resolvedSyncService;
    if (sync != null) {
      try {
        return sync.hydrationCache;
      } catch (_) {
        // Partial Fake FavouritesSyncService instances in unrelated widget tests may not implement hydrationCache.
      }
    }
    if (_lastLocalCacheUserId != null && _lastLocalCacheUserId != userId) {
      _localHydrationCache.clear();
    }
    _lastLocalCacheUserId = userId;
    return _localHydrationCache;
  }

  Future<List<FavouriteWallEntity>> _read(String userId) async {
    if (userId.isEmpty) {
      final Map<String, Map<String, Object?>> saved = await _guestStore.readAll();
      final List<FavouriteWallEntity> items =
          saved.entries
              .map(
                (entry) =>
                    mapFavouriteWallDoc(FavouriteWallDocDto.fromJson(Map<String, dynamic>.of(entry.value)), entry.key),
              )
              .toList()
            ..sort(compareByCreatedAtDesc);
      return items;
    }
    final List<FavouriteWallEntity> rows = await _firestoreClient
        .query<FavouriteWallEntity>(
          FirestoreQuerySpec(
            collection: _collectionPath(userId),
            sourceTag: 'favourite_walls.read',
            // Server only: an offline read of an empty SDK cache must fail, not wipe the saved snapshot.
            cachePolicy: FirestoreCachePolicy.serverOnly,
          ),
          (data, docId) => mapFavouriteWallDoc(FavouriteWallDocDto.fromJson(data), docId),
        )
        .timeout(_readTimeout);
    return rows.toList()..sort(compareByCreatedAtDesc);
  }

  Future<List<FavouriteWallEntity>> _overlayLocalChanges(
    String userId,
    List<FavouriteWallEntity> syncedItems,
    PrismFavouriteHydrationCache cache,
  ) async {
    final List<FavouriteWallEntity> localSnapshot = await _favoritesLocal.readWallSnapshot(userId);
    final Map<String, Map<String, Object?>> operations = await _favoritesLocal.readFavouriteOperations(userId);

    final Map<String, FavouriteWallEntity> desired = <String, FavouriteWallEntity>{
      for (final FavouriteWallEntity item in syncedItems)
        if (!_isBundledStarter(item)) item.key: item,
    };
    for (final FavouriteWallEntity starter in localSnapshot.where(_isBundledStarter)) {
      desired[starter.key] = starter;
    }

    for (final MapEntry<String, Map<String, Object?>> entry in operations.entries) {
      final Map<String, Object?> operation = entry.value;
      if (operation['owner'] != userId) continue;
      final String? status = operation['status'] as String?;
      if (status != 'pending' && status != 'rejected') continue;
      final FavouriteWallEntity? opWall = switch (operation['wall']) {
        final Map<String, dynamic> raw when raw.isNotEmpty => mapFavouriteWallDoc(
          FavouriteWallDocDto.fromJson(raw),
          entry.key,
        ),
        final Map<Object?, Object?> raw when raw.isNotEmpty => mapFavouriteWallDoc(
          FavouriteWallDocDto.fromJson(Map<String, dynamic>.from(raw)),
          entry.key,
        ),
        _ => null,
      };
      final String key = opWall?.key ?? entry.key;
      if (operation['desired'] == false) {
        if (status == 'pending') {
          desired.remove(key);
        } else if (desired[key] != null) {
          desired[key] = desired[key]!.withSyncStatus(FavouriteSyncStatus.rejected);
        }
      } else if (opWall != null) {
        FavouriteWallEntity resolved = opWall;
        final FavouriteWallEntity? existing = desired[key];
        if (resolved is PrismFavouriteWall) {
          final PrismWallpaper? cached = cache.contains(resolved.id) ? cache[resolved.id] : null;
          if (cached != null && cached.id == resolved.id) {
            resolved = PrismFavouriteWall(
              id: resolved.id,
              wallpaper: cached,
              favouritedAt: resolved.favouritedAt,
              pinnedAt: resolved.pinnedAt,
            );
          } else if (existing is PrismFavouriteWall && existing.wallpaper.review == true) {
            resolved = PrismFavouriteWall(
              id: resolved.id,
              wallpaper: existing.wallpaper,
              favouritedAt: resolved.favouritedAt,
              pinnedAt: resolved.pinnedAt,
            );
          }
        }
        desired[key] = resolved.withSyncStatus(
          status == 'pending' ? FavouriteSyncStatus.pending : FavouriteSyncStatus.rejected,
        );
      }
    }

    return desired.values.toList()..sort(compareByCreatedAtDesc);
  }

  @override
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId}) async {
    final PrismFavouriteHydrationCache cache = _effectiveHydrationCache(userId);
    try {
      if (userId.isNotEmpty) {
        final FavouritesSyncUpdate? synced = _warmedSyncSnapshot(userId);
        if (synced != null) {
          return Result.success(await _overlayLocalChanges(userId, synced.items, cache));
        }
      }
      final List<FavouriteWallEntity> items = await _read(userId);
      final List<FavouriteWallEntity> local = userId.isEmpty
          ? const <FavouriteWallEntity>[]
          : await _favoritesLocal.readWallSnapshot(userId);
      final List<FavouriteWallEntity> merged = await _favoritesLocal.mergeServerWallSnapshot(
        userId,
        <FavouriteWallEntity>[...items, ...local.where(_isBundledStarter)],
      );
      return Result.success(await hydratePrismFavourites(merged, _prismWallpapers, cache: cache));
    } catch (error) {
      try {
        final List<FavouriteWallEntity> cached = await _favoritesLocal.readWallSnapshot(userId);
        if (cached.isNotEmpty) {
          return Result.success(await hydratePrismFavourites(cached, _prismWallpapers, cache: cache));
        }
      } catch (cacheError) {
        return Result.error(ServerFailure('Unable to fetch favourite walls: $error; local read failed: $cacheError'));
      }
      return Result.error(ServerFailure('Unable to fetch favourite walls: $error'));
    }
  }

  @override
  Future<Result<bool>> toggleFavourite({
    required String userId,
    required FavouriteWallEntity wall,
    required bool currentlyFavourited,
  }) async {
    if (userId.isEmpty) return Result.error(const ValidationFailure('Sign in to change favourites.'));
    final bool add = !currentlyFavourited;
    final FavouriteWallEntity savedWall = add ? wall.withPinnedAt(null) : wall;
    if (add &&
        savedWall is PrismFavouriteWall &&
        !_isBundledStarter(savedWall) &&
        savedWall.wallpaper.review == true &&
        savedWall.wallpaper.thumbnailUrl.isNotEmpty) {
      _effectiveHydrationCache(userId).seedCanonical(savedWall.wallpaper);
    }
    try {
      final String key = wall.key;
      if (_isBundledStarter(wall)) {
        await _favoritesLocal.setWallFavourite(userId, key, add);
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => <FavouriteWallEntity>[...current.where((item) => item.key != key), if (add) savedWall],
        );
        return Result.success(add);
      }
      final Map<String, Object?> operation = await _favoritesLocal.createFavouriteOperation(
        userId,
        key,
        desired: add,
        wall: Map<String, Object?>.from(favouriteWallToDoc(savedWall)),
      );
      final String operationId = operation['operationId']! as String;
      await _favoritesLocal.setWallFavourite(userId, key, add);
      if (add) {
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => <FavouriteWallEntity>[
            ...current.where((item) => item.key != key),
            savedWall.withSyncStatus(FavouriteSyncStatus.pending),
          ],
        );
      } else {
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => current.where((item) => item.key != key).toList(growable: false),
        );
      }
      try {
        final bool sent = await _favoritesLocal.runFavouriteOperationsIfCurrent(
          userId,
          <String, String>{key: operationId},
          () async {
            if (add) {
              await _firestoreClient
                  .setDoc(
                    _collectionPath(userId),
                    key,
                    favouriteWallToDoc(savedWall),
                    sourceTag: 'favourite_walls.toggle.set',
                  )
                  .timeout(_writeTimeout);
            } else {
              for (final String docId in await _docIdsToDelete(userId, wall.source, wall.id)) {
                await _firestoreClient
                    .deleteDoc(_collectionPath(userId), docId, sourceTag: 'favourite_walls.toggle.delete')
                    .timeout(_writeTimeout);
              }
            }
          },
        );
        if (!sent) return Result.error(const ServerFailure('A newer favourite choice replaced this action.'));
        await _favoritesLocal.updateFavouriteOperationStatus(userId, key, operationId, status: 'synced');
      } on TimeoutException {
        logger.w('Favourite write queued offline for $key.', tag: 'Favourites');
      } catch (error) {
        if (!_isPermanentFavouriteFailure(error)) {
          logger.w('Favourite write remains pending for retry: $key.', tag: 'Favourites', error: error);
          return Result.success(add);
        }
        final rejected = await _favoritesLocal.updateFavouriteOperationStatus(
          userId,
          key,
          operationId,
          status: 'rejected',
        );
        if (rejected) {
          await _favoritesLocal.setWallFavourite(userId, key, !add);
          await _favoritesLocal.updateWallSnapshot(
            userId,
            (current) => <FavouriteWallEntity>[
              ...current.where((item) => item.key != key),
              if (!add) wall.withSyncStatus(FavouriteSyncStatus.rejected),
            ],
          );
        }
        rethrow;
      }
      return Result.success(add);
    } catch (error) {
      return Result.error(ServerFailure('Unable to toggle favourite wall: $error'));
    }
  }

  @override
  Future<Result<void>> setPinned({
    required String userId,
    required FavouriteWallEntity wall,
    DateTime? pinnedAt,
  }) async {
    if (userId.isEmpty) return Result.error(const ValidationFailure('Sign in to change favourites.'));
    try {
      // A bundled starter wall lives only on this device.
      if (_isBundledStarter(wall)) {
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => <FavouriteWallEntity>[
            for (final FavouriteWallEntity item in current) item.key == wall.key ? item.withPinnedAt(pinnedAt) : item,
          ],
        );
        return Result.success(null);
      }

      await _favoritesLocal.runFavouriteOperationsIfCurrent(userId, const <String, String>{}, () async {
        final List<FavouriteWallEntity> current = await _favoritesLocal.readWallSnapshot(userId);
        final FavouriteWallEntity? previous = current.where((item) => item.key == wall.key).firstOrNull;
        if (previous == null) {
          throw const ServerFailure('Cannot pin a wall that is not a favourite.');
        }
        final FavouriteWallEntity next = previous.withPinnedAt(pinnedAt);
        final Map<String, Object?>? operation = await _favoritesLocal.readFavouriteOperation(userId, wall.key);
        final bool? desired = switch (operation?['desired']) {
          final bool value => value,
          _ => null,
        };
        final String? status = switch (operation?['status']) {
          final String value => value,
          _ => null,
        };
        if (desired == false && status == 'pending') {
          throw const ServerFailure('Cannot pin a wall while its removal is pending.');
        }

        if (desired == true && (status == 'pending' || status == 'rejected')) {
          final Map<String, Object?> updatedOperation = await _favoritesLocal.createFavouriteOperation(
            userId,
            wall.key,
            desired: true,
            wall: Map<String, Object?>.from(favouriteWallToDoc(next)),
          );
          if (status == 'rejected') {
            await _favoritesLocal.updateFavouriteOperationStatus(
              userId,
              wall.key,
              updatedOperation['operationId']! as String,
              status: 'rejected',
            );
          }
          await _favoritesLocal.updateWallSnapshot(
            userId,
            (items) => <FavouriteWallEntity>[
              for (final FavouriteWallEntity item in items)
                if (item.key == wall.key)
                  next.withSyncStatus(status == 'rejected' ? FavouriteSyncStatus.rejected : FavouriteSyncStatus.pending)
                else
                  item,
            ],
          );
          return;
        }

        await _favoritesLocal.updateWallSnapshot(
          userId,
          (items) => <FavouriteWallEntity>[
            for (final FavouriteWallEntity item in items)
              if (item.key == wall.key) next else item,
          ],
        );
        try {
          final List<String> docIds = await existingFavouriteDocIds(
            _firestoreClient,
            _collectionPath(userId),
            wall.source,
            wall.id,
          );
          for (final String docId in docIds.isEmpty ? <String>[wall.key] : docIds) {
            await _firestoreClient
                .updateDoc(_collectionPath(userId), docId, <String, dynamic>{
                  'pinnedAt': pinnedAt ?? FirestoreSentinels.delete(),
                }, sourceTag: 'favourite_walls.pin')
                .timeout(_writeTimeout);
          }
        } on TimeoutException {
          logger.w('Favourite pin queued offline for ${wall.key}.', tag: 'Favourites');
        } catch (error) {
          await _favoritesLocal.updateWallSnapshot(
            userId,
            (items) => <FavouriteWallEntity>[
              for (final FavouriteWallEntity item in items)
                if (item.key == wall.key) item.withPinnedAt(previous.pinnedAt) else item,
            ],
          );
          rethrow;
        }
      });
      return Result.success(null);
    } catch (error) {
      return Result.error(ServerFailure('Unable to pin favourite wall: $error'));
    }
  }

  bool _isBundledStarter(FavouriteWallEntity wall) => BundledWallpapers.isStarterIdentity(wall.id, wall.source);

  /// The favourite's key doc, plus the raw-ID doc an older build wrote for the same wall.
  Future<Set<String>> _docIdsToDelete(String userId, WallpaperSource source, String id) async => <String>{
    favouriteKey(source, id),
    ...await existingFavouriteDocIds(_firestoreClient, _collectionPath(userId), source, id),
  };

  @override
  Future<Result<bool>> clearAll({required String userId, required List<String> wallIds}) async {
    if (userId.isEmpty) return Result.error(const ValidationFailure('Sign in to change favourites.'));
    try {
      // [wallIds] are favourite keys (FavouriteWallEntity.key).
      final List<String> ids = wallIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList();
      for (int start = 0; start < ids.length; start += _maxBatchDeletes) {
        final List<String> chunk = ids.sublist(start, math.min(start + _maxBatchDeletes, ids.length));
        final Map<String, String> operationIds = <String, String>{};
        final Set<String> docIds = <String>{};
        final cachedBefore = await _favoritesLocal.readWallSnapshot(userId);
        final Set<String> bundledStarterIds = cachedBefore
            .where((wall) => chunk.contains(wall.key) && _isBundledStarter(wall))
            .map((wall) => wall.key)
            .toSet();
        for (final String id in chunk) {
          if (bundledStarterIds.contains(id)) {
            await _favoritesLocal.setWallFavourite(userId, id, false);
            continue;
          }
          final oldWall = cachedBefore.where((wall) => wall.key == id).firstOrNull;
          final operation = await _favoritesLocal.createFavouriteOperation(
            userId,
            id,
            desired: false,
            wall: oldWall == null ? const <String, Object?>{} : Map<String, Object?>.from(favouriteWallToDoc(oldWall)),
          );
          await _favoritesLocal.setWallFavourite(userId, id, false);
          operationIds[id] = operation['operationId']! as String;
          docIds.addAll(oldWall == null ? <String>{id} : await _docIdsToDelete(userId, oldWall.source, oldWall.id));
        }
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => current.where((wall) => !chunk.contains(wall.key)).toList(growable: false),
        );
        if (operationIds.isEmpty) continue;
        try {
          final bool sent = await _favoritesLocal.runFavouriteOperationsIfCurrent(
            userId,
            operationIds,
            () => _firestoreClient
                .runBatch((batch) async {
                  for (final String id in docIds) {
                    batch.deleteDoc(_collectionPath(userId), id);
                  }
                }, sourceTag: 'favourite_walls.clear_all.delete')
                .timeout(_writeTimeout),
          );
          if (!sent) return Result.error(const ServerFailure('Newer favourite choices replaced this removal.'));
          for (final entry in operationIds.entries) {
            await _favoritesLocal.updateFavouriteOperationStatus(userId, entry.key, entry.value, status: 'synced');
          }
        } on TimeoutException {
          logger.w('Favourite clear queued offline for ${chunk.length} walls.', tag: 'Favourites');
        } catch (error) {
          if (!_isPermanentFavouriteFailure(error)) {
            logger.w('Favourite clear remains pending for retry.', tag: 'Favourites', error: error);
            continue;
          }
          for (final entry in operationIds.entries) {
            final rejected = await _favoritesLocal.updateFavouriteOperationStatus(
              userId,
              entry.key,
              entry.value,
              status: 'rejected',
            );
            if (rejected) await _favoritesLocal.setWallFavourite(userId, entry.key, true);
          }
          await _favoritesLocal.updateWallSnapshot(
            userId,
            (current) => <FavouriteWallEntity>[
              ...current.where((wall) => !chunk.contains(wall.key)),
              ...cachedBefore.where((wall) => chunk.contains(wall.key)),
            ],
          );
          rethrow;
        }
      }
      return Result.success(true);
    } catch (error) {
      return Result.error(ServerFailure('Unable to clear favourite walls: $error'));
    }
  }
}
