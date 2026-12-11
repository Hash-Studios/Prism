import 'dart:math' as math;

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:collection/collection.dart';
import 'package:injectable/injectable.dart';

typedef PublicFolderCallable = Future<Object?> Function(String name, Map<String, Object?> data);

PublicFolderEntity publicFolderFromDoc(Map<String, dynamic> data, String id) {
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

DiscoverFolder discoverFolderFromMap(Map<String, dynamic> data) {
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

FolderDiscoverLists folderDiscoverListsFromDoc(Map<String, dynamic> data) {
  List<DiscoverFolder> list(Object? value) => value is List
      ? value
            .whereType<Map<Object?, Object?>>()
            .map((entry) => discoverFolderFromMap(Map<String, dynamic>.from(entry)))
            .where((folder) => folder.id.isNotEmpty && folder.ownerId.isNotEmpty && folder.name.isNotEmpty)
            .toList(growable: false)
      : const <DiscoverFolder>[];
  return FolderDiscoverLists(trending: list(data['trending']), fresh: list(data['new']));
}

/// Maps a callable error to the refusal the UI explains. The server sends the reason in the message.
PublicFolderFailure publicFolderFailure(Object error) {
  if (error is! FirebaseFunctionsException) return PublicFolderFailure('$error');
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
  PublicFoldersRepositoryImpl(this._firestoreClient, {@ignoreParam PublicFolderCallable? callFunction})
    : _call = callFunction ?? _callFunction;

  final FirestoreClient _firestoreClient;
  final PublicFolderCallable _call;

  static const int _whereInLimit = 30;
  static const int _maxFolderItems = 500;
  static const int _maxOwnerFolders = 100;
  static const int _maxFollowedFolders = 100;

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

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async {
    try {
      return Result.success(
        await _firestoreClient.getById<PublicFolderEntity>(
          FirebaseCollections.publicFolders,
          folderId,
          publicFolderFromDoc,
          sourceTag: 'public_folders.fetch_folder',
        ),
      );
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
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) => _guard(
    'load public folders',
    () => _firestoreClient.query<PublicFolderEntity>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.publicFolders,
        sourceTag: 'public_folders.fetch_owner_folders',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'ownerId', op: FirestoreFilterOp.isEqualTo, value: ownerId)],
        orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'updatedAt', descending: true)],
        limit: _maxOwnerFolders,
      ),
      publicFolderFromDoc,
    ),
  );

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) =>
      _guard('load followed folders', () async {
        final List<String> ids = await _firestoreClient.query<String>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.followedFolders(userId),
            sourceTag: 'public_folders.fetch_followed',
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: _maxFollowedFolders,
          ),
          (data, docId) => docId,
        );
        if (ids.isEmpty) return const <PublicFolderEntity>[];
        final List<List<PublicFolderEntity>> chunks = await Future.wait(
          ids.slices(_whereInLimit).map((chunk) async {
            try {
              return await _firestoreClient.query<PublicFolderEntity>(
                FirestoreQuerySpec(
                  collection: FirebaseCollections.publicFolders,
                  sourceTag: 'public_folders.fetch_followed_batch',
                  filters: <FirestoreFilter>[
                    FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.whereIn, value: chunk),
                  ],
                  limit: chunk.length,
                  cachePolicy: FirestoreCachePolicy.memoryFirst,
                ),
                publicFolderFromDoc,
              );
            } catch (error) {
              // If any single folder in the batch is owned by a blocked user, Firestore denies the batch.
              // Fall back to per-id reads for that chunk so blocked/private folders are skipped individually.
              if (mapFirestoreError(error).code != 'permission-denied') rethrow;
              final List<Result<PublicFolderEntity?>> folders = await Future.wait(chunk.map(fetchFolder));
              final Object? failure = folders.where((folder) => folder.isFailure).firstOrNull?.failure;
              if (failure != null) throw failure;
              return <PublicFolderEntity>[
                for (final Result<PublicFolderEntity?> folder in folders)
                  if (folder.data != null) folder.data!,
              ];
            }
          }),
        );
        final Map<String, PublicFolderEntity> byId = <String, PublicFolderEntity>{
          for (final PublicFolderEntity folder in chunks.expand((rows) => rows)) folder.id: folder,
        };
        return <PublicFolderEntity>[for (final String id in ids) ?byId[id]];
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
  Future<Result<FolderDiscoverLists>> fetchDiscover() => _guard(
    'load discover folders',
    () async =>
        await _firestoreClient.getById<FolderDiscoverLists>(
          FirebaseCollections.folderTrending,
          'current',
          (data, docId) => folderDiscoverListsFromDoc(data),
          sourceTag: 'public_folders.discover',
        ) ??
        FolderDiscoverLists.empty,
  );

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {
    await _guard(
      'record folder ${signal.name}',
      () => _call('recordFolderSignal', <String, Object?>{'folderId': folderId, 'signal': signal.name}),
    );
  }

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) => _guard(
    following ? 'follow folder' : 'unfollow folder',
    () => _call('setFolderFollow', <String, Object?>{'folderId': folderId, 'following': following}),
  );

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) => _guard(
    'change folder visibility',
    () async {
      final Object? data = await _call('setFolderPublic', <String, Object?>{'folderId': folderId, 'public': isPublic});
      return data is Map && data['public'] is bool ? data['public'] as bool : isPublic;
    },
  );
}
