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
import 'package:Prism/features/creator_directory/views/creator_follow_changes.dart';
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
  static const Duration _cacheTtl = Duration(minutes: 5);
  static const Duration followedByCacheTtl = Duration(minutes: 3);
  static const int _maxFollowedByEntries = 64;
  static const int _similarCacheSize = 32;
  static const int _defaultPageCacheSize = 8;

  final FirestoreClient _firestore;
  final UserBlockRepository _blocks;
  final Future<Object?> Function(String name, Map<String, Object?> data) _call;
  final DateTime Function() _clock;
  final LinkedHashMap<String, _CachedFollowedBy> _followedByCache = LinkedHashMap<String, _CachedFollowedBy>();
  final Map<String, Future<FollowedBy>> _inFlightFollowedBy = <String, Future<FollowedBy>>{};
  final Map<String, _CachedEntry<List<DirectoryCreator>>> _similarCache =
      <String, _CachedEntry<List<DirectoryCreator>>>{};
  final Map<String, _CachedPage> _defaultPageCache = <String, _CachedPage>{};

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions.httpsCallable(name).call<Object?>(data)).data;

  String get _viewer => app_state.prismUser.loggedIn ? app_state.prismUser.id : '';

  bool _sameViewer(String viewer) => viewer.isNotEmpty && _viewer == viewer;

  T? _readCache<T>(Map<String, _CachedEntry<T>> cache, String key) {
    final _CachedEntry<T>? hit = cache.remove(key);
    if (hit == null) return null;
    if (!DateTime.now().isBefore(hit.expiresAt)) return null;
    cache[key] = hit;
    return hit.value;
  }

  void _writeCache<T>(Map<String, _CachedEntry<T>> cache, String key, T value, int maxSize) {
    cache.remove(key);
    cache[key] = _CachedEntry<T>(value: value, expiresAt: DateTime.now().add(_cacheTtl));
    if (cache.length > maxSize) cache.remove(cache.keys.first);
  }

  @override
  Future<CreatorPage> fetchPage({
    String? category,
    int? afterRank,
    int limit = CreatorDirectoryRepository.pageSize,
  }) async {
    final String viewer = _viewer;
    final bool isDefaultPage = category == null && afterRank == null;
    final String defaultKey = '$viewer::$limit';

    if (isDefaultPage) {
      final _CachedPage? hit = _defaultPageCache.remove(defaultKey);
      if (hit != null && DateTime.now().isBefore(hit.expiresAt)) {
        final BlockedCreators blocked = await _blocks.loadBlockedCreators();
        if (_viewer != viewer) return const CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
        if (blocked is KnownBlockedCreators && hit.blockedUids != null && setEquals(blocked.uids, hit.blockedUids)) {
          _defaultPageCache[defaultKey] = hit;
          return hit.page;
        }
      }
    }

    // Overlap loading blocked creators with the directory query.
    final (List<CreatorDirectoryEntry> entries, BlockedCreators blocked) = await (
      _firestore.query<CreatorDirectoryEntry>(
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
      ),
      _blocks.loadBlockedCreators(),
    ).wait;

    final List<DirectoryCreator> creators = await _withWalls(_filterVisible(entries, blocked, viewer));
    // A guest reads the directory too. A sign-in or sign-out during the read drops the page.
    if (_viewer != viewer) return const CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
    final CreatorPage page = CreatorPage(
      creators: creators,
      nextRank: entries.length < limit ? null : entries.last.rank,
    );
    if (isDefaultPage && blocked is KnownBlockedCreators) {
      _defaultPageCache.remove(defaultKey);
      _defaultPageCache[defaultKey] = _CachedPage(
        page: page,
        blockedUids: Set<String>.of(blocked.uids),
        expiresAt: DateTime.now().add(_cacheTtl),
      );
      if (_defaultPageCache.length > _defaultPageCacheSize) {
        _defaultPageCache.remove(_defaultPageCache.keys.first);
      }
    }
    return page;
  }

  @override
  Future<Set<String>> followedAmong(List<String> uids) async {
    final String viewer = _viewer;
    if (viewer.isEmpty || uids.isEmpty) return <String>{};
    final List<List<String>> batches = await Future.wait<List<String>>(<Future<List<String>>>[
      for (int i = 0; i < uids.length; i += _inLimit)
        _firestore.query<String>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.profileFollowing(viewer),
            sourceTag: 'creator_directory.followed_among',
            filters: <FirestoreFilter>[
              FirestoreFilter(
                field: 'targetUid',
                op: FirestoreFilterOp.whereIn,
                value: uids.sublist(i, (i + _inLimit).clamp(0, uids.length)),
              ),
            ],
          ),
          (_, docId) => docId,
        ),
    ]);
    return batches.expand((rows) => rows).toSet();
  }

  @override
  Future<List<DirectoryCreator>> similarTo(String uid, {int limit = 6}) async {
    final String viewer = _viewer;
    if (viewer.isEmpty) return const <DirectoryCreator>[];
    final int followVersion = creatorFollowChanges.version;
    final String cacheKey = '$viewer::$uid::$limit::$followVersion';
    final List<DirectoryCreator>? cached = _readCache(_similarCache, cacheKey);
    if (cached != null) return cached;

    // Overlap blocked creators lookup with the source directory document read.
    final (CreatorDirectoryEntry? source, BlockedCreators blocked) = await (
      _firestore.getById<CreatorDirectoryEntry>(
        _collection,
        uid,
        (data, docId) => CreatorDirectoryEntry.fromMap(data, docId),
        sourceTag: 'creator_directory.similar_source',
      ),
      _blocks.loadBlockedCreators(),
    ).wait;
    final List<String> ids = source?.similar.where((id) => id != uid).toList(growable: false) ?? const <String>[];
    if (ids.isEmpty) return const <DirectoryCreator>[];

    final List<List<CreatorDirectoryEntry>> batches = await Future.wait<List<CreatorDirectoryEntry>>(
      <Future<List<CreatorDirectoryEntry>>>[
        for (int i = 0; i < ids.length; i += _inLimit)
          _firestore.query<CreatorDirectoryEntry>(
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
      ],
    );
    final Map<String, CreatorDirectoryEntry> byId = <String, CreatorDirectoryEntry>{
      for (final CreatorDirectoryEntry e in batches.expand((rows) => rows)) e.uid: e,
    };
    final List<CreatorDirectoryEntry> visible = _filterVisible(
      <CreatorDirectoryEntry>[
        for (final String id in ids)
          if (byId[id] case final CreatorDirectoryEntry e) e,
      ],
      blocked,
      viewer,
    );
    if (visible.isEmpty) return const <DirectoryCreator>[];

    final Set<String> followed = await followedAmong(visible.map((e) => e.uid).toList(growable: false));
    final List<DirectoryCreator> creators = await _withWalls(
      visible.where((e) => !followed.contains(e.uid)).take(limit).toList(growable: false),
    );
    if (!_sameViewer(viewer)) return const <DirectoryCreator>[];
    if (creatorFollowChanges.version == followVersion) {
      _writeCache(_similarCache, cacheKey, creators, _similarCacheSize);
    }
    return creators;
  }

  @override
  Future<FollowedBy> followedBy(String creatorUid, {bool forceRefresh = false}) {
    final String viewer = _viewer;
    if (viewer.isEmpty || creatorUid.isEmpty || creatorUid == viewer) {
      return Future<FollowedBy>.value(FollowedBy.none);
    }
    final String key = '$viewer|$creatorUid';
    final int followVersion = creatorFollowChanges.version;
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedFollowedBy? cached = _followedByCache[key];
      if (cached != null) {
        if (cached.followVersion == followVersion && now.difference(cached.cachedAt) <= followedByCacheTtl) {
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
    request = _loadFollowedBy(viewer: viewer, creatorUid: creatorUid, key: key, followVersion: followVersion)
        .whenComplete(() {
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

  Future<FollowedBy> _loadFollowedBy({
    required String viewer,
    required String creatorUid,
    required String key,
    required int followVersion,
  }) async {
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
    if (creatorFollowChanges.version == followVersion) {
      _followedByCache.remove(key);
      if (_followedByCache.length >= _maxFollowedByEntries) {
        _followedByCache.remove(_followedByCache.keys.first);
      }
      _followedByCache[key] = _CachedFollowedBy(value: result, cachedAt: _clock(), followVersion: followVersion);
    }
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

  List<CreatorDirectoryEntry> _filterVisible(
    List<CreatorDirectoryEntry> entries,
    BlockedCreators blocked,
    String viewer,
  ) => entries
      .where((e) => e.uid != viewer && !BlockedCreatorsFilter.hidesCreatorUid(e.uid, blocked))
      .toList(growable: false);

  /// Loads every creator's top walls in parallel `in` chunks. A wall removed since the job ran is left out, and a
  /// creator with no walls left is dropped.
  Future<List<DirectoryCreator>> _withWalls(List<CreatorDirectoryEntry> entries) async {
    final List<String> ids = <String>{for (final e in entries) ...e.wallIds}.toList(growable: false);
    final Map<String, PrismWallpaper> walls = <String, PrismWallpaper>{};
    if (ids.isNotEmpty) {
      final List<List<({String docId, PrismWallDocDto? doc})>> batches =
          await Future.wait<List<({String docId, PrismWallDocDto? doc})>>(
            <Future<List<({String docId, PrismWallDocDto? doc})>>>[
              for (int i = 0; i < ids.length; i += _inLimit)
                _firestore.query<({String docId, PrismWallDocDto? doc})>(
                  FirestoreQuerySpec(
                    collection: FirebaseCollections.walls,
                    sourceTag: 'creator_directory.walls',
                    keepOnDevice: true,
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
                ),
            ],
          );
      for (final ({String docId, PrismWallDocDto? doc}) row in batches.expand((rows) => rows)) {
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

class _CachedEntry<T> {
  const _CachedEntry({required this.value, required this.expiresAt});

  final T value;
  final DateTime expiresAt;
}

class _CachedPage {
  const _CachedPage({required this.page, required this.blockedUids, required this.expiresAt});

  final CreatorPage page;
  final Set<String>? blockedUids;
  final DateTime expiresAt;
}

class _CachedFollowedBy {
  const _CachedFollowedBy({required this.value, required this.cachedAt, required this.followVersion});

  final FollowedBy value;
  final DateTime cachedAt;
  final int followVersion;
}
