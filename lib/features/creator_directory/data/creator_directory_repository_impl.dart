import 'dart:collection';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_entities.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_repository.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: CreatorDirectoryRepository)
class CreatorDirectoryRepositoryImpl implements CreatorDirectoryRepository {
  CreatorDirectoryRepositoryImpl(this._firestore, this._blocks) : _call = _callable, _clock = DateTime.now;

  @visibleForTesting
  CreatorDirectoryRepositoryImpl.withCaller(this._firestore, this._blocks, this._call, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const String _collection = 'creatorDirectory';
  static const int _inLimit = 30;
  static const Duration followedByCacheTtl = Duration(minutes: 3);
  static const int _maxFollowedByEntries = 64;

  final FirestoreClient _firestore;
  final UserBlockRepository _blocks;
  final Future<Object?> Function(String name, Map<String, Object?> data) _call;
  final DateTime Function() _clock;
  final LinkedHashMap<String, _CachedFollowedBy> _followedByCache = LinkedHashMap<String, _CachedFollowedBy>();
  final Map<String, Future<FollowedBy>> _inFlightFollowedBy = <String, Future<FollowedBy>>{};

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions.httpsCallable(name).call<Object?>(data)).data;

  String get _viewer => app_state.prismUser.loggedIn ? app_state.prismUser.id : '';

  bool _sameViewer(String viewer) => viewer.isNotEmpty && _viewer == viewer;

  @override
  Future<CreatorPage> fetchPage({
    String? category,
    int? afterRank,
    int limit = CreatorDirectoryRepository.pageSize,
  }) async {
    final String viewer = _viewer;
    final List<CreatorDirectoryEntry> entries = await _firestore.query<CreatorDirectoryEntry>(
      FirestoreQuerySpec(
        collection: _collection,
        sourceTag: 'creator_directory.page',
        filters: <FirestoreFilter>[
          if (category != null)
            FirestoreFilter(field: 'categories', op: FirestoreFilterOp.arrayContains, value: category),
        ],
        orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'rank')],
        startAfterFieldValues: afterRank == null ? null : <Object?>[afterRank],
        limit: limit,
        cachePolicy: FirestoreCachePolicy.staleWhileRevalidate,
        dedupeWindowMs: 30000,
      ),
      (data, docId) => CreatorDirectoryEntry.fromMap(data, docId),
    );
    final List<DirectoryCreator> creators = await _withWalls(await _visible(entries));
    // A guest reads the directory too. A sign-in or sign-out during the read drops the page.
    if (_viewer != viewer) return const CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
    return CreatorPage(creators: creators, nextRank: entries.length < limit ? null : entries.last.rank);
  }

  @override
  Future<Set<String>> followedAmong(List<String> uids) async {
    final String viewer = _viewer;
    if (viewer.isEmpty || uids.isEmpty) return <String>{};
    final Set<String> followed = <String>{};
    for (int i = 0; i < uids.length; i += _inLimit) {
      final List<String> chunk = uids.sublist(i, (i + _inLimit).clamp(0, uids.length));
      followed.addAll(
        await _firestore.query<String>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.profileFollowing(viewer),
            sourceTag: 'creator_directory.followed_among',
            filters: <FirestoreFilter>[
              FirestoreFilter(field: 'targetUid', op: FirestoreFilterOp.whereIn, value: chunk),
            ],
          ),
          (_, docId) => docId,
        ),
      );
    }
    return followed;
  }

  @override
  Future<List<DirectoryCreator>> similarTo(String uid, {int limit = 6}) async {
    final String viewer = _viewer;
    if (viewer.isEmpty) return const <DirectoryCreator>[];
    final CreatorDirectoryEntry? source = await _firestore.getById<CreatorDirectoryEntry>(
      _collection,
      uid,
      (data, docId) => CreatorDirectoryEntry.fromMap(data, docId),
      sourceTag: 'creator_directory.similar_source',
    );
    final List<String> ids = source?.similar.where((id) => id != uid).toList(growable: false) ?? const <String>[];
    if (ids.isEmpty) return const <DirectoryCreator>[];
    final List<CreatorDirectoryEntry> entries = <CreatorDirectoryEntry>[];
    for (int i = 0; i < ids.length; i += _inLimit) {
      entries.addAll(
        await _firestore.query<CreatorDirectoryEntry>(
          FirestoreQuerySpec(
            collection: _collection,
            sourceTag: 'creator_directory.similar',
            filters: <FirestoreFilter>[
              FirestoreFilter(
                field: 'uid',
                op: FirestoreFilterOp.whereIn,
                value: ids.sublist(i, (i + _inLimit).clamp(0, ids.length)),
              ),
            ],
          ),
          (data, docId) => CreatorDirectoryEntry.fromMap(data, docId),
        ),
      );
    }
    final Map<String, CreatorDirectoryEntry> byId = <String, CreatorDirectoryEntry>{for (final e in entries) e.uid: e};
    final List<CreatorDirectoryEntry> visible = await _visible(<CreatorDirectoryEntry>[
      for (final String id in ids)
        if (byId[id] case final CreatorDirectoryEntry e) e,
    ]);
    final Set<String> followed = await followedAmong(visible.map((e) => e.uid).toList(growable: false));
    final List<DirectoryCreator> creators = await _withWalls(
      visible.where((e) => !followed.contains(e.uid)).take(limit).toList(growable: false),
    );
    return _sameViewer(viewer) ? creators : const <DirectoryCreator>[];
  }

  @override
  Future<FollowedBy> followedBy(String creatorUid, {bool forceRefresh = false}) {
    final String viewer = _viewer;
    if (viewer.isEmpty || creatorUid.isEmpty || creatorUid == viewer) {
      return Future<FollowedBy>.value(FollowedBy.none);
    }
    final String key = '$viewer|$creatorUid';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedFollowedBy? cached = _followedByCache[key];
      if (cached != null) {
        if (now.difference(cached.cachedAt) <= followedByCacheTtl) {
          _followedByCache.remove(key);
          _followedByCache[key] = cached;
          return Future<FollowedBy>.value(cached.value);
        }
        _followedByCache.remove(key);
      }
    }
    final Future<FollowedBy>? existing = _inFlightFollowedBy[key];
    if (existing != null) return existing;

    late final Future<FollowedBy> request;
    request = _loadFollowedBy(viewer: viewer, creatorUid: creatorUid, key: key).whenComplete(() {
      if (identical(_inFlightFollowedBy[key], request)) {
        _inFlightFollowedBy.remove(key);
      }
    });
    _inFlightFollowedBy[key] = request;
    return request;
  }

  void invalidateFollowedBy([String? creatorUid]) {
    if (creatorUid == null) {
      _followedByCache.clear();
      return;
    }
    _followedByCache.removeWhere((String key, _) => key.endsWith('|$creatorUid'));
  }

  Future<FollowedBy> _loadFollowedBy({required String viewer, required String creatorUid, required String key}) async {
    final Object? raw = await _call('getFollowedBy', <String, Object?>{'creatorUid': creatorUid});
    if (!_sameViewer(viewer)) return FollowedBy.none;
    final FollowedBy result;
    if (raw is! Map) {
      result = FollowedBy.none;
    } else {
      final Object? count = raw['count'];
      final Object? people = raw['people'];
      result = FollowedBy(
        count: count is num ? count.toInt() : 0,
        people: people is List
            ? <FollowedByPerson>[
                for (final Object? p in people)
                  if (p is Map && p['name'] is String && (p['name']! as String).isNotEmpty)
                    (name: p['name']! as String, photoUrl: p['photo'] is String ? p['photo']! as String : ''),
              ]
            : const <FollowedByPerson>[],
      );
    }
    _followedByCache.remove(key);
    if (_followedByCache.length >= _maxFollowedByEntries) {
      _followedByCache.remove(_followedByCache.keys.first);
    }
    _followedByCache[key] = _CachedFollowedBy(value: result, cachedAt: _clock());
    return result;
  }

  @override
  Future<bool> isOptedOut() async {
    final String viewer = _viewer;
    if (viewer.isEmpty) return false;
    return await _firestore.getById<bool>(
          FirebaseCollections.usersV2,
          viewer,
          (data, _) => data['creatorDirectoryOptOut'] == true,
          sourceTag: 'creator_directory.opt_out.read',
        ) ??
        false;
  }

  @override
  Future<void> setOptedOut(bool optOut) async {
    final String viewer = _viewer;
    if (viewer.isEmpty) throw StateError('Sign in to change directory visibility.');
    await _firestore.updateDoc(FirebaseCollections.usersV2, viewer, <String, dynamic>{
      'creatorDirectoryOptOut': optOut,
    }, sourceTag: 'creator_directory.opt_out.write');
  }

  Future<List<CreatorDirectoryEntry>> _visible(List<CreatorDirectoryEntry> entries) async {
    final BlockedCreators blocked = await _blocks.loadBlockedCreators();
    final String viewer = _viewer;
    return entries
        .where((e) => e.uid != viewer && !BlockedCreatorsFilter.hidesCreatorUid(e.uid, blocked))
        .toList(growable: false);
  }

  /// Loads every creator's top walls in as few queries as the `in` limit allows. A wall removed since the job ran is
  /// left out, and a creator with no walls left is dropped.
  Future<List<DirectoryCreator>> _withWalls(List<CreatorDirectoryEntry> entries) async {
    final List<String> ids = <String>{for (final e in entries) ...e.wallIds}.toList(growable: false);
    final Map<String, PrismWallpaper> walls = <String, PrismWallpaper>{};
    for (int i = 0; i < ids.length; i += _inLimit) {
      final rows = await _firestore.query<({String docId, PrismWallDocDto? doc})>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.walls,
          sourceTag: 'creator_directory.walls',
          filters: <FirestoreFilter>[
            FirestoreFilter(
              field: 'id',
              op: FirestoreFilterOp.whereIn,
              value: ids.sublist(i, (i + _inLimit).clamp(0, ids.length)),
            ),
            const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
          ],
          cachePolicy: FirestoreCachePolicy.memoryFirst,
        ),
        (data, docId) => (
          docId: docId,
          doc:
              data['is_streak_exclusive'] == true ||
                  data['dropReserved'] == true ||
                  (data['dropWeek'] != null && data['dropWeek'] != '') ||
                  data['collections'] is! List ||
                  (data['collections']! as List).any(
                    (c) => c is! String || app_state.premiumCollections.contains(c.trim()),
                  )
              ? null
              : PrismWallDocDto.fromJson(data),
        ),
      );
      for (final row in rows) {
        final PrismWallDocDto? doc = row.doc;
        if (doc == null) continue;
        final PrismWallpaper wall = doc.toDomain(docId: row.docId);
        walls[doc.id] = wall;
      }
    }
    return <DirectoryCreator>[
      for (final e in entries)
        if (<PrismWallpaper>[
              for (final String id in e.wallIds)
                if (walls[id] case final PrismWallpaper w) w,
            ]
            case final List<PrismWallpaper> own when own.isNotEmpty)
          DirectoryCreator(entry: e, walls: own),
    ];
  }
}

class _CachedFollowedBy {
  const _CachedFollowedBy({required this.value, required this.cachedAt});

  final FollowedBy value;
  final DateTime cachedAt;
}
