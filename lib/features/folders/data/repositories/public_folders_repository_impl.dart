import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_server_read.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:injectable/injectable.dart';

typedef PublicFolderCallable = Future<Object?> Function(String name, Map<String, Object?> data);

PublicFolderEntity publicFolderFromDoc(Map<String, Object?> data, String id) {
  final Object? covers = data['covers'];
  int count(Object? value) => value is num ? math.max(0, value.toInt()) : 0;
  return PublicFolderEntity(
    id: id,
    ownerId: parseString(data['ownerId']),
    name: parseString(data['name']),
    itemCount: count(data['itemCount']),
    covers: covers is List ? covers.whereType<String>().take(folderMaxCovers).toList() : const <String>[],
    followerCount: count(data['followerCount']),
    shareImage: parseString(data['shareImage']),
    sections: folderSectionsFromDoc(data['sections']),
  );
}

DiscoverFolder discoverFolderFromMap(Map<String, Object?> data) {
  List<String> strings(Object? value, int max) =>
      value is List ? value.whereType<String>().take(max).toList(growable: false) : const <String>[];
  int count(Object? value) => value is num ? math.max(0, value.toInt()) : 0;
  return DiscoverFolder(
    id: parseString(data['id']),
    ownerId: parseString(data['ownerId']),
    ownerName: parseString(data['ownerName']),
    ownerPhoto: parseString(data['ownerPhoto']),
    name: parseString(data['name']),
    itemCount: count(data['itemCount']),
    covers: strings(data['covers'], folderMaxCovers),
    followerCount: count(data['followerCount']),
    moods: strings(data['moods'], 3),
    categories: strings(data['categories'], 3),
  );
}

FolderDiscoverLists folderDiscoverListsFromDoc(Map<String, Object?> data) {
  List<DiscoverFolder> list(Object? value) => value is List
      ? value
            .whereType<Map<Object?, Object?>>()
            .map((entry) => discoverFolderFromMap(Map<String, Object?>.from(entry)))
            .where((folder) => folder.id.isNotEmpty && folder.ownerId.isNotEmpty && folder.name.isNotEmpty)
            .toList(growable: false)
      : const <DiscoverFolder>[];
  return FolderDiscoverLists(trending: list(data['trending']), fresh: list(data['new']));
}

/// Maps a callable error to the refusal the UI explains. The server sends the reason in the message.
PublicFolderFailure publicFolderFailure(Object error) {
  if (error is PublicFolderFailure) return error;
  if (error is! FirebaseFunctionsException) {
    final String? code = error is TimeoutException ? 'deadline-exceeded' : mapFirestoreError(error).code;
    return PublicFolderFailure('$error', code: code);
  }
  final String message = error.message ?? '';
  final PublicFolderRefusal? refusal = switch (error.code) {
    'resource-exhausted' => PublicFolderRefusal.limit,
    'failed-precondition' when message == 'name' => PublicFolderRefusal.name,
    'failed-precondition' when message == 'hidden' => PublicFolderRefusal.hidden,
    'failed-precondition' || 'not-found' => PublicFolderRefusal.unavailable,
    _ => null,
  };
  return PublicFolderFailure(message.isEmpty ? error.code : message, refusal: refusal, code: error.code);
}

@LazySingleton(as: PublicFoldersRepository)
class PublicFoldersRepositoryImpl implements PublicFoldersRepository {
  PublicFoldersRepositoryImpl(
    this._firestoreClient, {
    @ignoreParam PublicFolderCallable? callFunction,
    @ignoreParam DurableJsonStore? store,
    @ignoreParam DateTime Function()? now,
  }) : _call = callFunction ?? _callFunction,
       _store = store ?? DurableJsonStore('public_folders_snapshots'),
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final PublicFolderCallable _call;
  final DurableJsonStore _store;
  final DateTime Function() _now;
  final Map<String, ({PublicFolderEntity? folder, DateTime cachedAt})> _folderCache =
      <String, ({PublicFolderEntity? folder, DateTime cachedAt})>{};

  int _snapshotGeneration = 0;
  Future<void> _snapshotTail = Future<void>.value();

  Future<void> _updateSnapshot(Future<void> Function() update) =>
      _snapshotTail = _snapshotTail.then((_) => update()).catchError((Object _) {});

  static BlockedCreators get _blocks => getIt.isRegistered<UserBlockRepository>()
      ? getIt<UserBlockRepository>().blockedCreators
      : KnownBlockedCreators(const <String>{});

  static bool _visible(PublicFolderEntity folder, BlockedCreators blocks) =>
      !BlockedCreatorsFilter.hidesCreatorUid(folder.ownerId, blocks);

  static List<PublicFolderEntity> _visibleFolders(List<PublicFolderEntity> folders) {
    final BlockedCreators blocks = _blocks;
    return folders.where((folder) => _visible(folder, blocks)).toList(growable: false);
  }

  static const int _maxFolderItems = 500;
  static const int _maxOwnerFolders = 100;
  static const int _followedFetchConcurrency = 10;
  static const Duration _folderCacheTtl = Duration(minutes: 5);

  /// Matches MAX_FOLLOWED_FOLDERS in functions/src/publicFolders.ts.
  static const int _maxFollowedFolders = 500;

  static Future<Object?> _callFunction(String name, Map<String, Object?> data) async =>
      (await appFunctions.httpsCallable(name).call<Object?>(data)).data;

  Future<Result<T>> _guard<T>(String what, Future<T> Function() body) async {
    try {
      return Result.success(await body());
    } catch (error, stackTrace) {
      logger.w('Public folders: could not $what', tag: 'Folders', error: error, stackTrace: stackTrace);
      return Result.error(publicFolderFailure(error));
    }
  }

  Future<FolderDiscoverLists?> readCachedDiscover() async {
    try {
      await _snapshotTail;
      final Map<String, Object?>? saved = await _store.read('discover');
      if (saved == null) return null;
      return folderDiscoverListsFromDoc(saved);
    } on Object {
      return null;
    }
  }

  Future<List<PublicFolderEntity>?> readCachedOwnerFolders(String ownerId) async {
    if (ownerId.isEmpty) return null;
    return _readVisibleFolderListSnapshot('owner:$ownerId');
  }

  Future<List<PublicFolderEntity>?> readCachedFollowedFolders(String userId) async {
    if (userId.isEmpty) return null;
    return _readVisibleFolderListSnapshot('followed:$userId');
  }

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async {
    final Result<PublicFolderEntity?> result = await _fetchFolder(folderId);
    final PublicFolderEntity? folder = result.data;
    return folder != null && !_visible(folder, _blocks) ? Result.success(null) : result;
  }

  Future<Result<PublicFolderEntity?>> _fetchFolder(String folderId) async {
    final ({PublicFolderEntity? folder, DateTime cachedAt})? cached = _folderCache[folderId];
    if (cached != null && _now().difference(cached.cachedAt) < _folderCacheTtl) {
      return Result.success(cached.folder);
    }
    final int generation = _snapshotGeneration;
    try {
      final PublicFolderEntity? folder = await _firestoreClient.getById<PublicFolderEntity>(
        FirebaseCollections.publicFolders,
        folderId,
        publicFolderFromDoc,
        // Try the server after the memory TTL, with the SDK's offline fallback.
        sourceTag: 'public_folders.fetch_folder',
      );
      if (generation == _snapshotGeneration) {
        _folderCache[folderId] = (folder: folder, cachedAt: _now());
      }
      return Result.success(folder);
    } catch (error) {
      // The rules refuse a private folder and a folder hidden by a block. Both look like a missing folder.
      if (mapFirestoreError(error).code == 'permission-denied') return Result.success(null);
      return Result.error(publicFolderFailure(error));
    }
  }

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async {
    try {
      return Result.success(
        await _firestoreClient.query<PublicFolderWall>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.publicFolderItems(folderId),
            sourceTag: 'public_folders.fetch_items',
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'addedAt', descending: true)],
            limit: _maxFolderItems,
          ),
          (data, docId) => (
            id: parseString(data['id']),
            sectionId: isFolderSectionId(data['sectionId']) ? data['sectionId'] as String : null,
          ),
        ),
      );
    } catch (error) {
      // The folder can become private or blocked after its header was read. Rules deny the item query in that case.
      final FirestoreError firestoreError = mapFirestoreError(error);
      if (firestoreError.code == 'permission-denied') {
        return Result.error(
          PublicFolderFailure(
            'The folder is private or no longer available.',
            refusal: PublicFolderRefusal.unavailable,
            code: firestoreError.code,
          ),
        );
      }
      return Result.error(publicFolderFailure(error));
    }
  }

  @override
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) => _guard('load public folders', () async {
    final int generation = _snapshotGeneration;
    try {
      final List<PublicFolderEntity> folders = await _firestoreClient.query<PublicFolderEntity>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.publicFolders,
          sourceTag: 'public_folders.fetch_owner_folders',
          filters: <FirestoreFilter>[
            FirestoreFilter(field: 'ownerId', op: FirestoreFilterOp.isEqualTo, value: ownerId),
          ],
          orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'updatedAt', descending: true)],
          limit: _maxOwnerFolders,
          // Offline, use the snapshot we can update after a visibility change.
          cachePolicy: FirestoreCachePolicy.serverOnly,
        ),
        publicFolderFromDoc,
      );
      if (generation == _snapshotGeneration) {
        final DateTime stamp = _now();
        for (final PublicFolderEntity folder in folders) {
          _folderCache[folder.id] = (folder: folder, cachedAt: stamp);
        }
        unawaited(_updateSnapshot(() => _saveFolderListSnapshot('owner:$ownerId', folders)));
      }
      return _visibleFolders(folders);
    } catch (error) {
      if (_isTransientError(error)) {
        final List<PublicFolderEntity>? cached = await readCachedOwnerFolders(ownerId);
        if (cached != null) return cached;
      }
      rethrow;
    }
  });

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) =>
      _guard('load followed folders', () async {
        final int generation = _snapshotGeneration;
        Set<String>? stillAvailable;
        bool signedIn() => app_state.prismUser.loggedIn && app_state.prismUser.id == userId;
        final bool signedInAtStart = signedIn();
        try {
          final List<String> ids = await _firestoreClient.query<String>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.followedFolders(userId),
              sourceTag: 'public_folders.fetch_followed',
              orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
              limit: _maxFollowedFolders,
              // The offline snapshot reflects successful follow changes; the SDK cache may not.
              cachePolicy: FirestoreCachePolicy.serverOnly,
            ),
            (data, docId) => docId,
          );
          // Per-id reads (bounded concurrency + 5m cache): the publicFolders read rule checks blocks through
          // resource.data.ownerId, which a batched `__name__ in` list query cannot satisfy for signed-in readers.
          final List<Result<PublicFolderEntity?>> folders = <Result<PublicFolderEntity?>>[];
          for (int start = 0; start < ids.length; start += _followedFetchConcurrency) {
            final List<String> chunk = ids.sublist(start, math.min(start + _followedFetchConcurrency, ids.length));
            folders.addAll(await Future.wait(chunk.map(_fetchFolder)));
          }
          final failures = folders.map((folder) => folder.failure).nonNulls;
          final Object? failure =
              failures.where((error) => !_isTransientError(error)).firstOrNull ?? failures.firstOrNull;
          if (failure != null) {
            // Offline fallback must not restore a header that this refresh confirmed is gone.
            stillAvailable = <String>{
              for (int i = 0; i < ids.length; i++)
                if (folders[i].isFailure || folders[i].data != null) ids[i],
            };
            throw failure;
          }
          final List<PublicFolderEntity> resolved = <PublicFolderEntity>[
            for (final Result<PublicFolderEntity?> folder in folders)
              if (folder.data != null) folder.data!,
          ];
          if (generation == _snapshotGeneration) {
            unawaited(
              _updateSnapshot(() async {
                // Deleting the account clears this copy, and a late answer must not bring it back.
                if (!signedInAtStart || signedIn()) await _saveFolderListSnapshot('followed:$userId', resolved);
              }),
            );
          }
          return _visibleFolders(resolved);
        } catch (error) {
          if (_isTransientError(error)) {
            final List<PublicFolderEntity>? cached = await readCachedFollowedFolders(userId);
            if (cached != null) {
              final Set<String>? available = stillAvailable;
              return available == null
                  ? cached
                  : cached.where((folder) => available.contains(folder.id)).toList(growable: false);
            }
          }
          rethrow;
        }
      });

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) => _guard(
    'load follow state',
    () async =>
        await _firestoreClient.getById<bool>(
          FirebaseCollections.followedFolders(userId),
          folderId,
          (data, docId) => true,
          sourceTag: 'public_folders.is_following',
        ) ??
        false,
  );

  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) => _guard(
    'load followed folder ids',
    () async => (await _firestoreClient.query<String>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.followedFolders(userId),
        sourceTag: 'public_folders.followed_ids',
        limit: _maxFollowedFolders,
      ),
      (data, docId) => docId,
    )).toSet(),
  );

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() => _guard('load discover folders', () async {
    final int generation = _snapshotGeneration;
    try {
      final FolderDiscoverLists lists =
          await _firestoreClient.getFromServer<FolderDiscoverLists>(
            FirebaseCollections.folderTrending,
            'current',
            (data, docId) => folderDiscoverListsFromDoc(data),
            sourceTag: 'public_folders.discover',
          ) ??
          FolderDiscoverLists.empty;
      if (generation == _snapshotGeneration) {
        unawaited(_updateSnapshot(() => _saveDiscoverSnapshot(lists)));
      }
      return lists;
    } catch (error) {
      if (_isTransientError(error)) {
        final FolderDiscoverLists? cached = await readCachedDiscover();
        if (cached != null) return cached;
      }
      rethrow;
    }
  });

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {
    await _guard(
      'record folder ${signal.name}',
      () => _call('recordFolderSignal', <String, Object?>{'folderId': folderId, 'signal': signal.name}),
    );
  }

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) =>
      _guard(following ? 'follow folder' : 'unfollow folder', () async {
        final String userId = app_state.prismUser.id;
        await _call('setFolderFollow', <String, Object?>{'folderId': folderId, 'following': following});
        _snapshotGeneration++;
        _folderCache.remove(folderId);
        if (userId.isNotEmpty) {
          final String key = 'followed:$userId';
          await _updateSnapshot(() async {
            if (following) {
              await _store.delete(key);
            } else if (await _store.read(key) case final Map<String, Object?> saved) {
              await _removeFromLists(folderId, <String, Map<String, Object?>>{key: saved});
            }
          });
        }
      });

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) => _guard(
    'change folder visibility',
    () async {
      final String ownerId = app_state.prismUser.id;
      final Object? data = await _call('setFolderPublic', <String, Object?>{'folderId': folderId, 'public': isPublic});
      final bool nowPublic = data is Map && data['public'] is bool ? data['public'] as bool : isPublic;
      _snapshotGeneration++;
      _folderCache.remove(folderId);
      await _updateSnapshot(() async {
        if (!nowPublic) {
          await _removeFromLists(folderId, await _store.readAll());
        } else if (ownerId.isNotEmpty) {
          await _store.delete('owner:$ownerId');
        }
      });
      return nowPublic;
    },
  );

  Future<void> _removeFromLists(String folderId, Map<String, Map<String, Object?>> records) async {
    final updates = <String, Map<String, Object?>>{};
    for (final MapEntry(:key, :value) in records.entries) {
      final updated = Map<String, Object?>.of(value);
      bool changed = false;
      for (final String field in key == 'discover' ? const ['trending', 'new'] : const ['folders']) {
        if (value[field] case final List<Object?> entries) {
          final List<Object?> kept = entries.where((entry) => entry is! Map || entry['id'] != folderId).toList();
          if (kept.length != entries.length) {
            updated[field] = kept;
            changed = true;
          }
        }
      }
      if (changed) updates[key] = updated;
    }
    if (updates.isNotEmpty) await _store.writeBatch(updates);
  }

  Future<List<PublicFolderEntity>?> _readVisibleFolderListSnapshot(String key) async {
    await _snapshotTail;
    final List<PublicFolderEntity>? folders = await _readFolderListSnapshot(key);
    return folders == null ? null : _visibleFolders(folders);
  }

  Future<void> _saveDiscoverSnapshot(FolderDiscoverLists lists) async {
    try {
      await _store.write('discover', <String, Object?>{
        'trending': lists.trending.map(_discoverToMap).toList(growable: false),
        'new': lists.fresh.map(_discoverToMap).toList(growable: false),
      });
    } on Object {}
  }

  Future<void> _saveFolderListSnapshot(String key, List<PublicFolderEntity> folders) async {
    try {
      await _store.write(key, <String, Object?>{'folders': folders.map(_publicFolderToMap).toList(growable: false)});
    } on Object {}
  }

  Future<List<PublicFolderEntity>?> _readFolderListSnapshot(String key) async {
    try {
      final Object? raw = (await _store.read(key))?['folders'];
      if (raw is! List) return null;
      return <PublicFolderEntity>[
        for (final Object? entry in raw)
          if (entry is Map) publicFolderFromDoc(Map<String, Object?>.from(entry), parseString(entry['id'])),
      ];
    } on Object {
      return null;
    }
  }

  static Map<String, Object?> _discoverToMap(DiscoverFolder folder) => <String, Object?>{
    'id': folder.id,
    'ownerId': folder.ownerId,
    'ownerName': folder.ownerName,
    'ownerPhoto': folder.ownerPhoto,
    'name': folder.name,
    'itemCount': folder.itemCount,
    'covers': folder.covers,
    'followerCount': folder.followerCount,
    'moods': folder.moods,
    'categories': folder.categories,
  };

  static Map<String, Object?> _publicFolderToMap(PublicFolderEntity folder) => <String, Object?>{
    'id': folder.id,
    'ownerId': folder.ownerId,
    'name': folder.name,
    'itemCount': folder.itemCount,
    'covers': folder.covers,
    'followerCount': folder.followerCount,
    'shareImage': folder.shareImage,
    'sections': <Map<String, String>>[for (final FolderSection section in folder.sections) section.toDoc()],
  };

  static bool _isTransientError(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'internal',
        'resource-exhausted',
      }.contains(error is PublicFolderFailure ? error.code : mapFirestoreError(error).code);
}
