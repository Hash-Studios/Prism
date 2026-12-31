import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_sentinels.dart';
import 'package:Prism/core/network/connectivity_service.dart';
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
    @ignoreParam ConnectivityService? connectivity,
  }) : _syncService = syncService,
       _connectivity = connectivity;

  final FirestoreClient _firestoreClient;
  final FavoritesLocalDataSource _favoritesLocal;
  final GuestFavouritesStore _guestStore;
  final PrismWallpaperRepository _prismWallpapers;
  final FavouritesSyncService? _syncService;
  final ConnectivityService? _connectivity;
  final PrismFavouriteHydrationCache _localHydrationCache = PrismFavouriteHydrationCache();
  String? _lastLocalCacheUserId;

  String _collectionPath(String userId) => 'usersv2/$userId/images';

  Future<bool> _isKnownOffline() async {
    final ConnectivityService? service =
        _connectivity ?? (getIt.isRegistered<ConnectivityService>() ? getIt<ConnectivityService>() : null);
    if (service == null) return false;
    try {
      return !(await service.hasConnection().timeout(const Duration(milliseconds: 100), onTimeout: () => true));
    } catch (_) {
      return false;
    }
  }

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
      final List<FavouriteWallEntity> items = saved.entries.map(_guestWall).toList()..sort(compareByCreatedAtDesc);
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
      final List<FavouriteWallEntity> hydrated = await hydratePrismFavourites(merged, _prismWallpapers, cache: cache);
      if (userId.isNotEmpty) {
        unawaited(
          _favoritesLocal
              .persistHydratedWalls(userId, hydrated, basedOn: merged)
              .catchError((Object e) => logger.w('Persisting hydrated favourites failed: $e', tag: 'Favourites')),
        );
      }
      return Result.success(hydrated);
    } catch (error) {
      try {
        final List<FavouriteWallEntity> cached = await _favoritesLocal.readWallSnapshot(userId);
        if (cached.isNotEmpty) {
          return Result.success(
            await hydratePrismFavourites(cached, _prismWallpapers, cache: cache, fetchMissing: false),
          );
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
    final bool add = !currentlyFavourited;
    if (userId.isEmpty) {
      if (add) return Result.error(const ValidationFailure('Sign in to add favourites.'));
      final Result<bool> removed = await _removeGuestFavourites(<String>[wall.key]);
      return removed.isSuccess ? Result.success(false) : removed;
    }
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
      if (await _isKnownOffline()) {
        logger.w('Favourite write queued offline immediately for $key.', tag: 'Favourites');
        return Result.success(add);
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

  /// Removes the favourites with [keys] from this device. The guest list may hold a wall under its raw ID (older
  /// builds) or under its favourite key, so the stored wall gives the key.
  Future<Result<bool>> _removeGuestFavourites(List<String> keys) async {
    try {
      final Set<String> drop = keys.toSet();
      await _guestStore.remove(<String>[
        for (final MapEntry<String, Map<String, Object?>> entry in (await _guestStore.readAll()).entries)
          if (drop.contains(_guestWall(entry).key)) entry.key,
      ]);
      await _favoritesLocal.setWallFavourites('', <String, bool>{for (final String key in drop) key: false});
      await _favoritesLocal.updateWallSnapshot(
        '',
        (current) => current.where((wall) => !drop.contains(wall.key)).toList(growable: false),
      );
      return Result.success(true);
    } catch (error) {
      return Result.error(CacheFailure('Unable to remove guest favourites: $error'));
    }
  }

  /// Puts back favourites that a guest just removed. Stores under [FavouriteWallEntity.key] so two sources with the
  /// same raw ID never overwrite each other, and writes oldest first so max-item eviction drops the oldest entry.
  Future<Result<bool>> _restoreGuestFavourites(List<FavouriteWallEntity> walls) async {
    try {
      final List<FavouriteWallEntity> unique = <FavouriteWallEntity>[];
      final Set<String> seen = <String>{};
      for (final FavouriteWallEntity wall in walls) {
        if (wall.id.isEmpty || !seen.add(wall.key)) continue;
        unique.add(wall.withPinnedAt(null));
      }
      for (final FavouriteWallEntity wall in unique.reversed) {
        await _guestStore.put(wall.key, favouriteWallToDoc(wall));
      }
      // A full list dropped its oldest entries, so their hearts must go too.
      final Set<String> kept = <String>{
        for (final MapEntry<String, Map<String, Object?>> entry in (await _guestStore.readAll()).entries)
          _guestWall(entry).key,
      };
      await _favoritesLocal.replaceWallFavourites('', kept);
      await _favoritesLocal.updateWallSnapshot(
        '',
        (current) => <FavouriteWallEntity>[
          ...current.where((item) => !seen.contains(item.key)),
          ...unique,
        ].where((item) => kept.contains(item.key)).toList(growable: false),
      );
      return Result.success(true);
    } catch (error) {
      return Result.error(CacheFailure('Unable to restore guest favourites: $error'));
    }
  }

  FavouriteWallEntity _guestWall(MapEntry<String, Map<String, Object?>> entry) =>
      mapFavouriteWallDoc(FavouriteWallDocDto.fromJson(Map<String, dynamic>.of(entry.value)), entry.key);

  bool _isBundledStarter(FavouriteWallEntity wall) => BundledWallpapers.isStarterIdentity(wall.id, wall.source);

  /// The favourite's key doc, plus the raw-ID doc an older build wrote for the same wall.
  Future<Set<String>> _docIdsToDelete(String userId, WallpaperSource source, String id) async => <String>{
    favouriteKey(source, id),
    ...await existingFavouriteDocIds(_firestoreClient, _collectionPath(userId), source, id),
  };

  @override
  Future<Result<bool>> clearAll({required String userId, required List<String> wallIds}) async {
    if (userId.isEmpty) return _removeGuestFavourites(wallIds);
    try {
      // [wallIds] are favourite keys (FavouriteWallEntity.key).
      final List<String> ids = wallIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList();
      for (int start = 0; start < ids.length; start += _maxBatchDeletes) {
        final List<String> chunk = ids.sublist(start, math.min(start + _maxBatchDeletes, ids.length));
        final Set<String> chunkSet = chunk.toSet();
        final Map<String, String> operationIds = <String, String>{};
        final Set<String> docIds = <String>{};
        final List<FavouriteWallEntity> cachedBefore = await _favoritesLocal.readWallSnapshot(userId);
        final Map<String, FavouriteWallEntity> cachedByKey = <String, FavouriteWallEntity>{
          for (final FavouriteWallEntity wall in cachedBefore) wall.key: wall,
        };
        final Set<String> bundledStarterIds = <String>{
          for (final String id in chunk)
            if (cachedByKey[id] case final FavouriteWallEntity wall when _isBundledStarter(wall)) id,
        };
        final Map<String, bool> setUpdates = <String, bool>{};
        final List<Future<Set<String>>> docIdLookups = <Future<Set<String>>>[];
        for (final String id in chunk) {
          setUpdates[id] = false;
          if (bundledStarterIds.contains(id)) continue;
          final FavouriteWallEntity? oldWall = cachedByKey[id];
          final Map<String, Object?> operation = await _favoritesLocal.createFavouriteOperation(
            userId,
            id,
            desired: false,
            wall: oldWall == null ? const <String, Object?>{} : Map<String, Object?>.from(favouriteWallToDoc(oldWall)),
          );
          operationIds[id] = operation['operationId']! as String;
          if (oldWall == null) {
            docIds.add(id);
          } else {
            docIdLookups.add(_docIdsToDelete(userId, oldWall.source, oldWall.id));
          }
        }
        await _favoritesLocal.setWallFavourites(userId, setUpdates);
        if (docIdLookups.isNotEmpty) {
          final List<Set<String>> resolved = await Future.wait<Set<String>>(docIdLookups);
          for (final Set<String> resolvedIds in resolved) {
            docIds.addAll(resolvedIds);
          }
        }
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => current.where((wall) => !chunkSet.contains(wall.key)).toList(growable: false),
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
          final Map<String, bool> rollbackSet = <String, bool>{};
          for (final entry in operationIds.entries) {
            final rejected = await _favoritesLocal.updateFavouriteOperationStatus(
              userId,
              entry.key,
              entry.value,
              status: 'rejected',
            );
            if (rejected) rollbackSet[entry.key] = true;
          }
          if (rollbackSet.isNotEmpty) {
            await _favoritesLocal.setWallFavourites(userId, rollbackSet);
          }
          await _favoritesLocal.updateWallSnapshot(
            userId,
            (current) => <FavouriteWallEntity>[
              ...current.where((wall) => !chunkSet.contains(wall.key)),
              ...cachedBefore.where((wall) => chunkSet.contains(wall.key)),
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

  @override
  Future<Result<bool>> restoreMany({required String userId, required List<FavouriteWallEntity> walls}) async {
    if (userId.isEmpty) return _restoreGuestFavourites(walls);
    if (walls.isEmpty) return Result.success(true);
    try {
      final List<FavouriteWallEntity> unique = <FavouriteWallEntity>[];
      final Set<String> seen = <String>{};
      for (final FavouriteWallEntity wall in walls) {
        if (wall.id.isEmpty || !seen.add(wall.key)) continue;
        unique.add(wall.withPinnedAt(null));
      }
      for (int start = 0; start < unique.length; start += _maxBatchDeletes) {
        final List<FavouriteWallEntity> chunk = unique.sublist(
          start,
          math.min(start + _maxBatchDeletes, unique.length),
        );
        final Set<String> chunkKeys = <String>{for (final FavouriteWallEntity wall in chunk) wall.key};
        final Map<String, String> operationIds = <String, String>{};
        final List<FavouriteWallEntity> remoteWalls = <FavouriteWallEntity>[];
        final List<FavouriteWallEntity> snapshotWalls = <FavouriteWallEntity>[];
        final Map<String, bool> setUpdates = <String, bool>{};
        for (final FavouriteWallEntity wall in chunk) {
          final String key = wall.key;
          setUpdates[key] = true;
          if (_isBundledStarter(wall)) {
            snapshotWalls.add(wall);
            continue;
          }
          final Map<String, Object?> operation = await _favoritesLocal.createFavouriteOperation(
            userId,
            key,
            desired: true,
            wall: Map<String, Object?>.from(favouriteWallToDoc(wall)),
          );
          operationIds[key] = operation['operationId']! as String;
          remoteWalls.add(wall);
          snapshotWalls.add(wall.withSyncStatus(FavouriteSyncStatus.pending));
        }
        await _favoritesLocal.setWallFavourites(userId, setUpdates);
        await _favoritesLocal.updateWallSnapshot(
          userId,
          (current) => <FavouriteWallEntity>[
            ...current.where((item) => !chunkKeys.contains(item.key)),
            ...snapshotWalls,
          ],
        );
        if (operationIds.isEmpty) continue;
        try {
          final bool sent = await _favoritesLocal.runFavouriteOperationsIfCurrent(
            userId,
            operationIds,
            () => _firestoreClient
                .runBatch((batch) async {
                  for (final FavouriteWallEntity wall in remoteWalls) {
                    batch.setDoc(_collectionPath(userId), wall.key, favouriteWallToDoc(wall));
                  }
                }, sourceTag: 'favourite_walls.restore.set')
                .timeout(_writeTimeout),
          );
          if (!sent) return Result.error(const ServerFailure('Newer favourite choices replaced this restore.'));
          for (final MapEntry<String, String> entry in operationIds.entries) {
            await _favoritesLocal.updateFavouriteOperationStatus(userId, entry.key, entry.value, status: 'synced');
          }
        } on TimeoutException {
          logger.w('Favourite restore queued offline for ${chunk.length} walls.', tag: 'Favourites');
        } catch (error) {
          if (!_isPermanentFavouriteFailure(error)) {
            logger.w('Favourite restore remains pending for retry.', tag: 'Favourites', error: error);
            continue;
          }
          final Map<String, bool> rollbackSet = <String, bool>{};
          final Set<String> rejectedKeys = <String>{};
          for (final MapEntry<String, String> entry in operationIds.entries) {
            final bool rejected = await _favoritesLocal.updateFavouriteOperationStatus(
              userId,
              entry.key,
              entry.value,
              status: 'rejected',
            );
            if (rejected) {
              rollbackSet[entry.key] = false;
              rejectedKeys.add(entry.key);
            }
          }
          if (rollbackSet.isNotEmpty) {
            await _favoritesLocal.setWallFavourites(userId, rollbackSet);
            await _favoritesLocal.updateWallSnapshot(
              userId,
              (current) => current.where((item) => !rejectedKeys.contains(item.key)).toList(growable: false),
            );
          }
          rethrow;
        }
      }
      return Result.success(true);
    } catch (error) {
      return Result.error(ServerFailure('Unable to restore favourite walls: $error'));
    }
  }
}
