import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_sentinels.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/favourite_walls/data/favourite_wall_doc_mapper.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_member.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/smart_rule.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:injectable/injectable.dart';

const int _maxBatchWrites = 400;
const int _membershipConcurrency = 10;
const Duration _membershipCacheTtl = Duration(seconds: 60);

/// Offline, a write never completes. The SDK keeps it and sends it when the network returns, so the app stops
/// waiting after this long and treats the write as queued.
const Duration _writeTimeout = Duration(seconds: 8);

FolderEntity folderFromDoc(Map<String, dynamic> data, String id) {
  final DateTime now = DateTime.now().toUtc();
  final Object? covers = data['covers'];
  final Object? count = data['itemCount'];
  return FolderEntity(
    id: id,
    ownerId: parseString(data['ownerId']),
    name: parseString(data['name']),
    createdAt: parseDateTime(data['createdAt']) ?? now,
    updatedAt: parseDateTime(data['updatedAt']) ?? now,
    itemCount: count is num ? math.max(0, count.toInt()) : 0,
    covers: covers is List ? covers.whereType<String>().take(folderMaxCovers).toList() : const <String>[],
    isPublic: data['public'] == true,
    editors: folderEditorsFromDoc(data['members']),
    sections: folderSectionsFromDoc(data['sections']),
    smartRules: smartRulesFromDoc(data['smartRules']),
  );
}

/// The server-owned `members` map: uid to `{addedBy, addedAt}`. Oldest first.
List<FolderMember> folderEditorsFromDoc(Object? members) {
  if (members is! Map) return const <FolderMember>[];
  final DateTime epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return <FolderMember>[
    for (final MapEntry<Object?, Object?> entry in members.entries)
      if (entry.key is String && (entry.key! as String).isNotEmpty)
        FolderMember(
          uid: entry.key! as String,
          role: FolderRole.editor,
          addedBy: entry.value is Map ? parseString((entry.value! as Map)['addedBy']) : '',
          addedAt: (entry.value is Map ? parseDateTime((entry.value! as Map)['addedAt']) : null) ?? epoch,
        ),
  ]..sort((a, b) {
    final int byTime = a.addedAt.compareTo(b.addedAt);
    return byTime != 0 ? byTime : a.uid.compareTo(b.uid);
  });
}

@LazySingleton(as: FoldersRepository)
class FoldersRepositoryImpl implements FoldersRepository {
  FoldersRepositoryImpl(
    this._firestoreClient, {
    @ignoreParam DurableJsonStore? store,
    @ignoreParam Future<bool> Function()? isOnline,
    @ignoreParam DateTime Function()? now,
  }) : _store = store ?? DurableJsonStore('folders_snapshots'),
       _isOnline = isOnline ?? _defaultIsOnline,
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final DurableJsonStore _store;
  final Future<bool> Function() _isOnline;
  final DateTime Function() _now;
  final StreamController<FolderWriteFailure> _writeFailures = StreamController<FolderWriteFailure>.broadcast();
  final Map<String, ({Set<String> keys, DateTime cachedAt})> _folderItemKeys =
      <String, ({Set<String> keys, DateTime cachedAt})>{};
  final Map<(String, String), ({bool present, DateTime cachedAt})> _membershipCache =
      <(String, String), ({bool present, DateTime cachedAt})>{};
  int _writeRevision = 0;
  Future<void> _snapshotTail = Future<void>.value();

  static Future<bool> _defaultIsOnline() async {
    if (!getIt.isRegistered<ConnectivityService>()) return true;
    try {
      return await getIt<ConnectivityService>().hasConnection();
    } catch (_) {
      return true;
    }
  }

  @override
  int get writeRevision => _writeRevision;

  @override
  Stream<FolderWriteFailure> get writeFailures => _writeFailures.stream;

  Future<List<FolderEntity>?> readCachedFolders(String userId) async {
    await _snapshotTail;
    return _readFoldersSnapshot(userId);
  }

  Future<List<FolderItem>?> readCachedItems(String folderId, {required String userId, int? limit}) async {
    await _snapshotTail;
    final List<FolderItem>? items = await _readItemsSnapshot(userId, folderId);
    return limit == null ? items : items?.take(limit).toList(growable: false);
  }

  Future<void> removeCachedFolder(String folderId, {required String userId}) {
    final bool Function() maySave = _saveGuard(userId);
    return _updateSnapshot(() => _removeFolderSnapshot(userId, folderId, maySave: maySave));
  }

  Future<void> saveCachedVisibility(String folderId, {required String userId, required bool isPublic}) {
    final bool Function() maySave = _saveGuard(userId);
    return _updateSnapshot(() async {
      final List<FolderEntity>? folders = await _readFoldersSnapshot(userId);
      if (folders == null || !maySave()) return;
      await _saveFoldersSnapshot(userId, <FolderEntity>[
        for (final FolderEntity folder in folders)
          if (folder.id == folderId) folder.copyWith(isPublic: isPublic) else folder,
      ]);
    });
  }

  /// Drains pending snapshot updates before listing the records to delete.
  Future<void> clearCachedForUser(String userId) async {
    await _snapshotTail;
    final records = await _store.readAll();
    await _store.deleteBatch(records.keys.where((key) => key == 'folders:$userId' || key.startsWith('items:$userId:')));
  }

  /// Whether a read for [userId] may still be saved. Deleting the account clears its copies, and a late answer must not
  /// bring them back.
  static bool Function() _saveGuard(String userId) {
    bool signedIn() => app_state.prismUser.loggedIn && app_state.prismUser.id == userId;
    final bool atStart = signedIn();
    return () => !atStart || signedIn();
  }

  /// Runs snapshot updates one at a time, so two updates never start from the same old copy.
  Future<void> _updateSnapshot(Future<void> Function() update) =>
      _snapshotTail = _snapshotTail.then((_) => update()).catchError((Object _) {});

  Future<List<FolderEntity>?> _readFoldersSnapshot(String userId) async {
    if (userId.isEmpty) return null;
    try {
      final Object? raw = (await _store.read('folders:$userId'))?['folders'];
      if (raw is! List) return null;
      return <FolderEntity>[
        for (final Object? entry in raw)
          if (entry is Map) _folderFromSnapshot(Map<String, dynamic>.from(entry)),
      ];
    } on Object {
      return null;
    }
  }

  Future<List<FolderItem>?> _readItemsSnapshot(String userId, String folderId) async {
    if (userId.isEmpty || folderId.isEmpty) return null;
    try {
      final Object? raw = (await _store.read('items:$userId:$folderId'))?['items'];
      if (raw is! List) return null;
      return <FolderItem>[
        for (final Object? entry in raw)
          if (entry is Map) _folderItemFromSnapshot(Map<String, dynamic>.from(entry)),
      ];
    } on Object {
      return null;
    }
  }

  /// [itemsFolderId] is the folder whose items the write changes.
  Future<void> _write(
    Future<void> Function(FirestoreBatch batch) action,
    String sourceTag, {
    required String ownerId,
    String? itemsFolderId,
    Future<void> Function()? localUpdate,
  }) async {
    final int revision = ++_writeRevision;
    bool queued = false;
    bool rejected = false;
    final Future<void> pending = _firestoreClient.runBatch(action, sourceTag: sourceTag).onError((
      Object error,
      StackTrace stackTrace,
    ) {
      rejected = true;
      if (itemsFolderId != null) _forgetMembership(itemsFolderId);
      if (!queued) Error.throwWithStackTrace(error, stackTrace);
      // Both snapshots can contain the refused optimistic change.
      unawaited(
        _updateSnapshot(() async {
          await _store.deleteBatch(<String>[
            'folders:$ownerId',
            if (itemsFolderId != null) 'items:$ownerId:$itemsFolderId',
          ]);
        }),
      );
      logger.e('Queued folder write rejected: $sourceTag', tag: 'Folders', error: error, stackTrace: stackTrace);
      _writeFailures.add((
        ownerId: ownerId,
        revision: revision,
        failure: ServerFailure('Unable to save folders: $error'),
      ));
    });
    // The write can fail during the connection check, before anything awaits it.
    pending.ignore();
    if (!await _isOnline()) {
      if (rejected) return pending;
      queued = true;
      if (localUpdate != null) await _updateSnapshot(localUpdate);
      logger.w('Folder write queued offline immediately: $sourceTag', tag: 'Folders');
      return;
    }
    try {
      await pending.timeout(_writeTimeout);
      if (localUpdate != null) unawaited(_updateSnapshot(localUpdate));
    } on TimeoutException {
      queued = true;
      if (localUpdate != null) unawaited(_updateSnapshot(localUpdate));
      logger.w('Folder write queued offline: $sourceTag', tag: 'Folders');
    }
  }

  Future<Result<T>> _guard<T>(String what, Future<T> Function() body) async {
    try {
      return Result.success(await body());
    } catch (error) {
      return Result.error(ServerFailure('Unable to $what: $error'));
    }
  }

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) => _guard('load folders', () async {
    if (userId.isEmpty) return const <FolderEntity>[];
    final bool Function() maySave = _saveGuard(userId);
    Future<List<FolderEntity>> query(String sourceTag, FirestoreFilter filter, FirestoreCachePolicy cachePolicy) =>
        _firestoreClient.query<FolderEntity>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.folders,
            sourceTag: sourceTag,
            filters: <FirestoreFilter>[filter],
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'updatedAt', descending: true)],
            cachePolicy: cachePolicy,
          ),
          folderFromDoc,
        );
    Future<List<FolderEntity>> read(FirestoreCachePolicy cachePolicy) async {
      final List<List<FolderEntity>> lists = await Future.wait(<Future<List<FolderEntity>>>[
        query(
          'folders.fetch_folders',
          FirestoreFilter(field: 'ownerId', op: FirestoreFilterOp.isEqualTo, value: userId),
          cachePolicy,
        ),
        query(
          'folders.fetch_shared_folders',
          FirestoreFilter(field: 'memberIds', op: FirestoreFilterOp.arrayContains, value: userId),
          cachePolicy,
        ),
      ]);
      final Set<String> seen = <String>{};
      return <FolderEntity>[
        for (final FolderEntity folder in lists.expand((list) => list))
          if (seen.add(folder.id)) folder,
      ];
    }

    try {
      // Offline, an incomplete SDK disk cache would replace the saved folders.
      final List<FolderEntity> merged = await read(FirestoreCachePolicy.serverOnly);
      unawaited(
        _updateSnapshot(() async {
          if (maySave()) await _saveFoldersSnapshot(userId, merged);
        }),
      );
      return merged;
    } catch (error) {
      if (_isTransientError(error)) {
        final List<FolderEntity>? cached = await readCachedFolders(userId);
        if (cached != null) return cached;
        final List<FolderEntity> fromSdk = await read(FirestoreCachePolicy.networkOnly);
        if (fromSdk.isNotEmpty) return fromSdk;
      }
      rethrow;
    }
  });

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) =>
      _guard('load folder items', () async {
        if (userId.isEmpty) return null;
        final bool Function() maySave = _saveGuard(userId);
        try {
          // Items belong to the folder owner, also when an editor added them. The rules allow only that filter.
          final String? ownerId = await _firestoreClient.getById<String>(
            FirebaseCollections.folders,
            folderId,
            (data, _) => parseString(data['ownerId']),
            sourceTag: 'folders.fetch_items.owner',
          );
          if (ownerId == null || ownerId.isEmpty) return null;
          Future<List<FolderItem>> read(FirestoreCachePolicy cachePolicy) => _firestoreClient.query<FolderItem>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.folderItems(folderId),
              sourceTag: 'folders.fetch_items',
              filters: <FirestoreFilter>[
                FirestoreFilter(field: 'ownerId', op: FirestoreFilterOp.isEqualTo, value: ownerId),
              ],
              orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'addedAt', descending: true)],
              limit: limit,
              cachePolicy: cachePolicy,
            ),
            (data, docId) => FolderItem(
              mapFavouriteWallDoc(
                FavouriteWallDocDto.fromJson(data),
                parseString(data['wallpaperDocumentId'], fallback: parseString(data['id'], fallback: docId)),
              ),
              sectionId: isFolderSectionId(data['sectionId']) ? data['sectionId'] as String : null,
            ),
          );
          final List<FolderItem> items;
          try {
            // Offline, an incomplete SDK disk cache would replace the saved walls.
            items = await read(FirestoreCachePolicy.serverOnly);
          } catch (error) {
            if (!_isTransientError(error) || await readCachedItems(folderId, userId: userId) != null) rethrow;
            final List<FolderItem> fromSdk = await read(FirestoreCachePolicy.networkOnly);
            if (fromSdk.isEmpty) rethrow;
            return fromSdk;
          }
          if (limit == null) {
            _folderItemKeys[folderId] = (
              keys: <String>{for (final FolderItem item in items) folderItemKey(item.wall)},
              cachedAt: _now(),
            );
            unawaited(
              _updateSnapshot(() async {
                if (maySave()) await _saveItemsSnapshot(userId, folderId, items);
              }),
            );
          }
          return items;
        } catch (error) {
          // The rules refuse reads of a folder that is gone or belongs to someone else.
          if (mapFirestoreError(error).code == 'permission-denied') return null;
          if (_isTransientError(error)) {
            final List<FolderItem>? cached = await readCachedItems(folderId, userId: userId, limit: limit);
            if (cached != null) return cached;
          }
          rethrow;
        }
      });

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) =>
      _guard('read folder membership', () async {
        final DateTime now = _now();
        final Set<String> present = <String>{};
        final List<String> uncached = <String>[];
        for (final String folderId in folderIds) {
          final ({Set<String> keys, DateTime cachedAt})? fullKeys = _folderItemKeys[folderId];
          if (fullKeys != null && now.difference(fullKeys.cachedAt) < _membershipCacheTtl) {
            if (fullKeys.keys.contains(itemKey)) present.add(folderId);
            continue;
          }
          final ({bool present, DateTime cachedAt})? single = _membershipCache[(folderId, itemKey)];
          if (single != null && now.difference(single.cachedAt) < _membershipCacheTtl) {
            if (single.present) present.add(folderId);
            continue;
          }
          uncached.add(folderId);
        }
        // Bound concurrency so checking membership across many folders never creates an unbounded getById burst.
        for (int start = 0; start < uncached.length; start += _membershipConcurrency) {
          final List<String> chunk = uncached.sublist(start, math.min(start + _membershipConcurrency, uncached.length));
          final List<({bool present, bool cacheable})> found =
              await Future.wait<({bool present, bool cacheable})>(<Future<({bool present, bool cacheable})>>[
                for (final String folderId in chunk)
                  _firestoreClient
                      .getById<bool>(
                        FirebaseCollections.folderItems(folderId),
                        itemKey,
                        (_, _) => true,
                        // The SDK tries the server first and still falls back to its disk cache offline.
                        sourceTag: 'folders.membership',
                      )
                      .then((value) => (present: value ?? false, cacheable: true))
                      .onError((Object error, StackTrace stackTrace) {
                        // A recreated folder can still contain a former owner's item with this key.
                        if (mapFirestoreError(error).code == 'permission-denied') {
                          return (present: false, cacheable: false);
                        }
                        Error.throwWithStackTrace(error, stackTrace);
                      }),
              ]);
          final DateTime stamp = _now();
          for (int i = 0; i < chunk.length; i++) {
            if (found[i].cacheable) {
              _membershipCache[(chunk[i], itemKey)] = (present: found[i].present, cachedAt: stamp);
            }
            if (found[i].present) present.add(chunk[i]);
          }
        }
        return present;
      });

  // A pin belongs to Favourites, and the folder item rules allow no pinnedAt.
  Map<String, dynamic> _itemDoc(FolderEntity folder, FavouriteWallEntity wall, String userId) => <String, dynamic>{
    ...favouriteWallToDoc(wall.withPinnedAt(null)),
    'ownerId': folder.ownerId,
    'addedBy': userId,
    'addedAt': FirestoreSentinels.serverTimestamp(),
    if (wall case PrismFavouriteWall(:final wallpaper)) 'wallpaperDocumentId': wallpaper.firestoreDocumentId ?? wall.id,
  };

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) =>
      _guard('create folder', () async {
        final String? firstKey = firstWall == null ? null : folderItemKey(firstWall);
        _folderItemKeys[folder.id] = (keys: <String>{if (firstKey != null) firstKey}, cachedAt: _now());
        if (firstKey != null) _membershipCache[(folder.id, firstKey)] = (present: true, cachedAt: _now());
        await _write(
          (batch) async {
            batch.setDoc(FirebaseCollections.folders, folder.id, <String, dynamic>{
              'ownerId': folder.ownerId,
              'name': folder.name,
              'createdAt': FirestoreSentinels.serverTimestamp(),
              'updatedAt': FirestoreSentinels.serverTimestamp(),
              'itemCount': folder.itemCount,
              'covers': folder.covers,
            });
            if (firstWall != null) {
              batch.setDoc(
                FirebaseCollections.folderItems(folder.id),
                folderItemKey(firstWall),
                _itemDoc(folder, firstWall, folder.ownerId),
              );
            }
          },
          'folders.create',
          ownerId: folder.ownerId,
          itemsFolderId: folder.id,
          localUpdate: () async {
            await _upsertFolderSnapshot(folder.ownerId, folder);
            // Also when empty, so addItem has a list to add to.
            await _saveItemsSnapshot(folder.ownerId, folder.id, <FolderItem>[
              if (firstWall != null) FolderItem(firstWall),
            ]);
          },
        );
      });

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) => _guard('rename folder', () async {
    await _write(
      (batch) async {
        batch.updateDoc(FirebaseCollections.folders, folder.id, <String, dynamic>{
          'name': folder.name,
          'updatedAt': FirestoreSentinels.serverTimestamp(),
        });
      },
      'folders.rename',
      ownerId: folder.ownerId,
      localUpdate: () => _upsertFolderSnapshot(folder.ownerId, folder),
    );
  });

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) =>
      _guard('delete folder', () async {
        if (userId.isEmpty) throw StateError('Sign in to delete folders.');
        void ensureActive() {
          if (isCancelled?.call() ?? false) throw StateError('Folder operation cancelled.');
        }

        ensureActive();
        // The server owns the items of a smart folder and deletes them with it. The rules refuse a client delete.
        final bool smart =
            await _firestoreClient.getById<bool>(
              FirebaseCollections.folders,
              folderId,
              (data, _) => data['smartRules'] is List,
              sourceTag: 'folders.delete.kind',
            ) ??
            false;
        ensureActive();
        final List<String> keys = smart
            ? const <String>[]
            : await _firestoreClient.query<String>(
                FirestoreQuerySpec(
                  collection: FirebaseCollections.folderItems(folderId),
                  sourceTag: 'folders.delete.list',
                  filters: <FirestoreFilter>[
                    FirestoreFilter(field: 'ownerId', op: FirestoreFilterOp.isEqualTo, value: userId),
                  ],
                ),
                (_, docId) => docId,
              );
        ensureActive();
        for (int start = 0; start < keys.length; start += _maxBatchWrites) {
          ensureActive();
          final List<String> chunk = keys.sublist(start, math.min(start + _maxBatchWrites, keys.length));
          await _write(
            (batch) async {
              ensureActive();
              for (final String key in chunk) {
                batch.deleteDoc(FirebaseCollections.folderItems(folderId), key);
              }
            },
            'folders.delete.items',
            ownerId: userId,
          );
        }
        // The folder goes last, so a failed run leaves it in place and deleteAccount still finds its items.
        ensureActive();
        _forgetMembership(folderId);
        await _write(
          (batch) async {
            ensureActive();
            batch.deleteDoc(FirebaseCollections.folders, folderId);
          },
          'folders.delete.folder',
          ownerId: userId,
          localUpdate: () => _removeFolderSnapshot(userId, folderId),
        );
      });

  Map<String, dynamic> _folderCounts(FolderEntity folder, int delta) => <String, dynamic>{
    'itemCount': FirestoreSentinels.increment(delta),
    'covers': folder.covers,
    'updatedAt': FirestoreSentinels.serverTimestamp(),
  };

  // An editor writes only the item. The server sets the count and covers, which only the owner may write.
  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) =>
      _guard('add to folder', () async {
        final String itemKey = folderItemKey(wall);
        _recordMembershipMutation(folder.id, itemKey, present: true);
        await _write(
          (batch) async {
            batch.setDoc(FirebaseCollections.folderItems(folder.id), itemKey, _itemDoc(folder, wall, userId));
            if (folder.isOwnedBy(userId))
              batch.updateDoc(FirebaseCollections.folders, folder.id, _folderCounts(folder, 1));
          },
          'folders.add_item',
          ownerId: userId,
          itemsFolderId: folder.id,
          localUpdate: () async {
            await _upsertFolderSnapshot(userId, folder);
            final List<FolderItem>? existing = await _readItemsSnapshot(userId, folder.id);
            if (existing != null) {
              final List<FolderItem> updated = <FolderItem>[
                FolderItem(wall),
                ...existing.where((FolderItem item) => folderItemKey(item.wall) != itemKey),
              ];
              await _saveItemsSnapshot(userId, folder.id, updated);
            }
          },
        );
      });

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) =>
      _guard('remove from folder', () async {
        final String itemKey = folderItemKey(wall);
        _recordMembershipMutation(folder.id, itemKey, present: false);
        await _write(
          (batch) async {
            batch.deleteDoc(FirebaseCollections.folderItems(folder.id), itemKey);
            if (folder.isOwnedBy(userId)) {
              batch.updateDoc(FirebaseCollections.folders, folder.id, _folderCounts(folder, -1));
            }
          },
          'folders.remove_item',
          ownerId: userId,
          itemsFolderId: folder.id,
          localUpdate: () async {
            await _upsertFolderSnapshot(userId, folder);
            final List<FolderItem>? existing = await _readItemsSnapshot(userId, folder.id);
            if (existing != null) {
              final List<FolderItem> updated = existing
                  .where((FolderItem item) => folderItemKey(item.wall) != itemKey)
                  .toList(growable: false);
              await _saveItemsSnapshot(userId, folder.id, updated);
            }
          },
        );
      });

  void _recordMembershipMutation(String folderId, String itemKey, {required bool present}) {
    final DateTime stamp = _now();
    _membershipCache[(folderId, itemKey)] = (present: present, cachedAt: stamp);
    final ({Set<String> keys, DateTime cachedAt})? full = _folderItemKeys[folderId];
    if (full != null) {
      final Set<String> next = Set<String>.of(full.keys);
      if (present) {
        next.add(itemKey);
      } else {
        next.remove(itemKey);
      }
      _folderItemKeys[folderId] = (keys: next, cachedAt: full.cachedAt);
    }
  }

  /// Drops what is known about the folder's walls, so the next check reads the server.
  void _forgetMembership(String folderId) {
    _folderItemKeys.remove(folderId);
    _membershipCache.removeWhere(((String, String) key, _) => key.$1 == folderId);
  }

  Future<void> _saveFoldersSnapshot(String userId, List<FolderEntity> folders) async {
    try {
      await _store.write('folders:$userId', <String, Object?>{
        'folders': folders.map(_folderToSnapshot).toList(growable: false),
      });
    } on Object {}
  }

  Future<void> _upsertFolderSnapshot(String userId, FolderEntity folder) async {
    final List<FolderEntity>? existing = await _readFoldersSnapshot(userId);
    if (existing == null) return;
    final List<FolderEntity> updated = <FolderEntity>[
      folder,
      ...existing.where((FolderEntity item) => item.id != folder.id),
    ];
    await _saveFoldersSnapshot(userId, updated);
  }

  Future<void> _removeFolderSnapshot(String userId, String folderId, {bool Function()? maySave}) async {
    final List<FolderEntity>? existing = await _readFoldersSnapshot(userId);
    if (maySave?.call() == false) return;
    if (existing != null) {
      await _saveFoldersSnapshot(
        userId,
        existing.where((FolderEntity item) => item.id != folderId).toList(growable: false),
      );
    }
    try {
      await _store.delete('items:$userId:$folderId');
    } on Object {}
  }

  Future<void> _saveItemsSnapshot(String userId, String folderId, List<FolderItem> items) async {
    try {
      await _store.write('items:$userId:$folderId', <String, Object?>{
        'items': items.map(_folderItemToSnapshot).toList(growable: false),
      });
    } on Object {}
  }

  static Map<String, Object?> _folderToSnapshot(FolderEntity folder) => <String, Object?>{
    'id': folder.id,
    'ownerId': folder.ownerId,
    'name': folder.name,
    'createdAt': folder.createdAt.toUtc().toIso8601String(),
    'updatedAt': folder.updatedAt.toUtc().toIso8601String(),
    'itemCount': folder.itemCount,
    'covers': folder.covers,
    'public': folder.isPublic,
    'members': <String, Object?>{
      for (final FolderMember member in folder.editors)
        member.uid: <String, Object?>{'addedBy': member.addedBy, 'addedAt': member.addedAt.toUtc().toIso8601String()},
    },
    'sections': <Map<String, String>>[for (final FolderSection section in folder.sections) section.toDoc()],
    if (folder.smartRules != null)
      'smartRules': <Map<String, Object?>>[for (final SmartRule rule in folder.smartRules!) rule.toJson()],
  };

  static FolderEntity _folderFromSnapshot(Map<String, dynamic> data) => folderFromDoc(data, parseString(data['id']));

  static Map<String, Object?> _folderItemToSnapshot(FolderItem item) {
    final FavouriteWallEntity wall = item.wall;
    return <String, Object?>{
      // The store writes JSON, which has no dates.
      for (final MapEntry<String, dynamic> field in favouriteWallToDoc(wall.withPinnedAt(null)).entries)
        field.key: switch (field.value) {
          final DateTime date => date.toUtc().toIso8601String(),
          final Object? value => value,
        },
      // The doc puts today in place of a date the wall does not have.
      'createdAt': wall.createdAt?.toUtc().toIso8601String(),
      'favouritedAt': wall.favouritedAt?.toUtc().toIso8601String(),
      'docId': folderItemKey(wall),
      if (wall case PrismFavouriteWall(:final wallpaper))
        'wallpaperDocumentId': wallpaper.firestoreDocumentId ?? wall.id,
      if (item.sectionId != null) 'sectionId': item.sectionId,
    };
  }

  static FolderItem _folderItemFromSnapshot(Map<String, dynamic> data) => FolderItem(
    mapFavouriteWallDoc(
      FavouriteWallDocDto.fromJson(data),
      parseString(data['wallpaperDocumentId'], fallback: parseString(data['id'], fallback: parseString(data['docId']))),
    ),
    sectionId: isFolderSectionId(data['sectionId']) ? data['sectionId'] as String : null,
  );

  static bool _isTransientError(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'internal',
        'resource-exhausted',
      }.contains(mapFirestoreError(error).code);

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) => _guard('organize folder', () async {
    final List<MapEntry<String, String?>> entries = moves.entries.toList();
    // The batch that writes the sections carries the first moves, so a new section and its walls land together.
    final int firstChunk = sections == null ? folderOrganizeMaxWrites : folderOrganizeMaxWrites - 1;
    int start = 0;
    do {
      final int end = math.min(start + (start == 0 ? firstChunk : folderOrganizeMaxWrites), entries.length);
      final List<MapEntry<String, String?>> chunk = entries.sublist(start, end);
      final bool withSections = start == 0 && sections != null;
      await _write(
        (batch) async {
          if (withSections) {
            batch.updateDoc(FirebaseCollections.folders, folder.id, <String, dynamic>{
              'sections': <Map<String, String>>[for (final FolderSection section in sections) section.toDoc()],
            });
          }
          for (final MapEntry<String, String?> move in chunk) {
            batch.updateDoc(FirebaseCollections.folderItems(folder.id), move.key, <String, dynamic>{
              'sectionId': move.value ?? FirestoreSentinels.delete(),
            });
          }
        },
        'folders.organize',
        ownerId: userId,
        itemsFolderId: folder.id,
        localUpdate: () async {
          if (withSections) {
            final List<FolderEntity>? folders = await _readFoldersSnapshot(userId);
            if (folders != null) {
              await _saveFoldersSnapshot(userId, <FolderEntity>[
                for (final FolderEntity saved in folders)
                  if (saved.id == folder.id) saved.copyWith(sections: sections) else saved,
              ]);
            }
          }
          final Map<String, String?> moved = Map<String, String?>.fromEntries(chunk);
          final List<FolderItem>? items = moved.isEmpty ? null : await _readItemsSnapshot(userId, folder.id);
          if (items != null) {
            await _saveItemsSnapshot(userId, folder.id, <FolderItem>[
              for (final FolderItem item in items)
                if (folderItemKey(item.wall) case final String key when moved.containsKey(key))
                  FolderItem(item.wall, sectionId: moved[key])
                else
                  item,
            ]);
          }
        },
      );
      start = end;
    } while (start < entries.length);
  });
}
