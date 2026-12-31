import 'dart:async';
import 'dart:collection';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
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
  CreatorDirectoryRepositoryImpl(this._firestore, this._blocks, {@ignoreParam DurableJsonStore? snapshots})
    : _call = _callable,
      _clock = DateTime.now,
      _snapshots = snapshots ?? DurableJsonStore('creator_directory_snapshots');

  @visibleForTesting
  CreatorDirectoryRepositoryImpl.withCaller(
    this._firestore,
    this._blocks,
    this._call, {
    DateTime Function()? clock,
    DurableJsonStore? snapshots,
  }) : _clock = clock ?? DateTime.now,
       _snapshots = snapshots ?? DurableJsonStore('creator_directory_snapshots');

  static const String _collection = 'creatorDirectory';
  static const int _inLimit = 30;
  static const Duration _cacheTtl = Duration(minutes: 5);
  static const Duration _diskSnapshotTtl = Duration(minutes: 30);
  static const Duration followedByCacheTtl = Duration(minutes: 3);
  static const int _maxFollowedByEntries = 64;
  static const int _similarCacheSize = 32;
  static const int _defaultPageCacheSize = 8;

  final FirestoreClient _firestore;
  final UserBlockRepository _blocks;
  final Future<Object?> Function(String name, Map<String, Object?> data) _call;
  final DateTime Function() _clock;
  final DurableJsonStore _snapshots;
  final LinkedHashMap<String, _CachedFollowedBy> _followedByCache = LinkedHashMap<String, _CachedFollowedBy>();
  final Map<String, Future<FollowedBy>> _inFlightFollowedBy = <String, Future<FollowedBy>>{};
  final Map<String, _CachedEntry<List<DirectoryCreator>>> _similarCache =
      <String, _CachedEntry<List<DirectoryCreator>>>{};
  final Map<String, _CachedPage> _defaultPageCache = <String, _CachedPage>{};
  final Set<String> _revalidatingPages = <String>{};
  final Set<String> _clearedViewers = <String>{};
  final Map<String, Set<String>> _followedByViewerCache = <String, Set<String>>{};

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions.httpsCallable(name).call<Object?>(data)).data;

  String get _viewer => app_state.prismUser.loggedIn ? app_state.prismUser.id : '';

  bool _sameViewer(String viewer) => viewer.isNotEmpty && _viewer == viewer;

  T? _readCache<T>(Map<String, _CachedEntry<T>> cache, String key) {
    final _CachedEntry<T>? hit = cache.remove(key);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    cache[key] = hit;
    return hit.value;
  }

  void _writeCache<T>(Map<String, _CachedEntry<T>> cache, String key, T value, int maxSize) {
    cache.remove(key);
    cache[key] = _CachedEntry<T>(value: value, expiresAt: _clock().add(_cacheTtl));
    if (cache.length > maxSize) cache.remove(cache.keys.first);
  }

  /// A saved page leaves out the viewer and the creators they block, so each viewer has their own.
  static String _diskPageKey(String viewer, String? category, int limit) =>
      'v2::page::$viewer::${category ?? '__all'}::$limit';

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
      final _CachedPage? hit = _defaultPageCache[defaultKey];
      if (hit != null && _clock().isBefore(hit.expiresAt)) {
        final BlockedCreators blocked = await _blocks.loadBlockedCreators();
        if (_viewer != viewer) return const CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
        if (blocked is KnownBlockedCreators && hit.blockedUids != null && setEquals(blocked.uids, hit.blockedUids)) {
          // A background refresh can save a newer page during the wait above. Keep that one.
          if (identical(_defaultPageCache[defaultKey], hit)) {
            _defaultPageCache.remove(defaultKey);
            _defaultPageCache[defaultKey] = hit;
          }
          return hit.page;
        }
      }
    }

    final String? diskKey = afterRank == null ? _diskPageKey(viewer, category, limit) : null;
    if (diskKey != null) {
      final _CachedPage? memoryBefore = _defaultPageCache[defaultKey];
      final _DiskCreatorPage? diskHit = await _readDiskPage(diskKey);
      final BlockedCreators? blocked = diskHit == null ? null : await _blocks.loadBlockedCreators();
      if (_viewer != viewer) return const CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
      // The page has no creator that was blocked when it was saved, so an unblock needs a new read.
      if (diskHit != null && blocked != null && !diskHit.missesUnblocked(blocked)) {
        final List<DirectoryCreator> visible = _filterCachedCreators(diskHit.page.creators, blocked, viewer);
        final CreatorPage page = CreatorPage(creators: visible, nextRank: diskHit.page.nextRank);
        // A background refresh can save a newer page during the reads above. Keep that one.
        if (isDefaultPage &&
            blocked is KnownBlockedCreators &&
            identical(_defaultPageCache[defaultKey], memoryBefore)) {
          _saveDefaultPageCache(defaultKey, page, blocked.uids);
        }
        final int ageMs = _clock().millisecondsSinceEpoch - diskHit.cachedAtMs;
        final bool isFresh = ageMs >= 0 && ageMs < _diskSnapshotTtl.inMilliseconds;
        if (!isFresh) {
          _revalidatePageInBackground(viewer: viewer, category: category, limit: limit, diskKey: diskKey);
        }
        return page;
      }
    }

    const CreatorPage dropped = CreatorPage(creators: <DirectoryCreator>[], nextRank: null);
    if (diskKey == null) {
      final _FetchedPage next = await _fetchFrom(
        viewer: viewer,
        category: category,
        afterRank: afterRank,
        limit: limit,
        confirmed: false,
      );
      // A guest reads the directory too. A sign-in or sign-out during the read drops the page.
      return _viewer == viewer ? next.page : dropped;
    }
    try {
      final _FetchedPage first = await _fetchFrom(viewer: viewer, category: category, limit: limit, confirmed: true);
      if (_viewer != viewer) return dropped;
      if (first.blocked case KnownBlockedCreators(:final uids)) {
        if (isDefaultPage) _saveDefaultPageCache(defaultKey, first.page, uids);
        unawaited(_writeDiskPage(viewer, diskKey, first.records, nextRank: first.page.nextRank, blockedUids: uids));
      }
      return first.page;
    } catch (_) {
      final _DiskCreatorPage? fallback = await _readDiskPage(diskKey);
      if (_viewer != viewer) return dropped;
      if (fallback != null) {
        final List<DirectoryCreator> visible = _filterCachedCreators(
          fallback.page.creators,
          _blocks.blockedCreators,
          viewer,
        );
        return CreatorPage(creators: visible, nextRank: fallback.page.nextRank);
      }
      // Nothing is saved yet. The SDK cache can still have a part of the page, which is shown but not saved.
      final _FetchedPage part = await _fetchFrom(viewer: viewer, category: category, limit: limit, confirmed: false);
      return _viewer == viewer ? part.page : dropped;
    }
  }

  /// Reads one page. With [confirmed] every read must come from the server, because offline any other policy can
  /// answer with a part of the page, and only a complete page may be saved.
  Future<_FetchedPage> _fetchFrom({
    required String viewer,
    required String? category,
    required int limit,
    required bool confirmed,
    int? afterRank,
  }) async {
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
          cachePolicy: confirmed ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.staleWhileRevalidate,
          dedupeWindowMs: confirmed ? 0 : 30000,
        ),
        (data, docId) => CreatorDirectoryEntry.fromMap(data, docId),
      ),
      _blocks.loadBlockedCreators(),
    ).wait;
    final _LoadedDirectoryCreators loaded = await _withWallsAndDtos(
      _filterVisible(entries, blocked, viewer),
      cachePolicy: confirmed ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.memoryFirst,
    );
    return (
      page: CreatorPage(creators: loaded.creators, nextRank: entries.length < limit ? null : entries.last.rank),
      records: loaded.records,
      blocked: blocked,
    );
  }

  void _saveDefaultPageCache(String key, CreatorPage page, Set<String> blockedUids) {
    _defaultPageCache.remove(key);
    _defaultPageCache[key] = _CachedPage(
      page: page,
      blockedUids: Set<String>.of(blockedUids),
      expiresAt: _clock().add(_cacheTtl),
    );
    if (_defaultPageCache.length > _defaultPageCacheSize) {
      _defaultPageCache.remove(_defaultPageCache.keys.first);
    }
  }

  List<DirectoryCreator> _filterCachedCreators(
    List<DirectoryCreator> creators,
    BlockedCreators blocked,
    String viewer,
  ) => creators
      .where((DirectoryCreator c) => c.uid != viewer && (blocked is! KnownBlockedCreators || !blocked.blocks(c.uid)))
      .toList(growable: false);

  void _revalidatePageInBackground({
    required String viewer,
    required String? category,
    required int limit,
    required String diskKey,
  }) {
    if (!_revalidatingPages.add(diskKey)) return;
    unawaited(() async {
      try {
        final _FetchedPage fresh = await _fetchFrom(viewer: viewer, category: category, limit: limit, confirmed: true);
        // After an account change the block list can be the new viewer's.
        final BlockedCreators blocked = fresh.blocked;
        if (_viewer != viewer || blocked is! KnownBlockedCreators) return;
        await _writeDiskPage(viewer, diskKey, fresh.records, nextRank: fresh.page.nextRank, blockedUids: blocked.uids);
        if (category == null && _viewer == viewer) {
          _saveDefaultPageCache('$viewer::$limit', fresh.page, blocked.uids);
        }
      } catch (_) {
        // Offline or transient failure during background SWR refresh: keep disk snapshot.
      } finally {
        _revalidatingPages.remove(diskKey);
      }
    }());
  }

  /// Saves the page, or removes the saved one when the server has no creators any more.
  Future<void> _writeDiskPage(
    String viewer,
    String key,
    List<_SerializedDirectoryCreator> records, {
    required int? nextRank,
    required Set<String> blockedUids,
  }) async {
    if (_clearedViewers.contains(viewer)) return;
    try {
      if (records.isEmpty) {
        await _snapshots.delete(key);
        return;
      }
      await _snapshots.write(key, <String, Object?>{
        'blockedUids': blockedUids.toList(growable: false),
        'cachedAtMs': _clock().millisecondsSinceEpoch,
        'nextRank': nextRank,
        'creators': records
            .map(
              (_SerializedDirectoryCreator record) => <String, Object?>{
                'entry': <String, Object?>{
                  'uid': record.entry.uid,
                  'name': record.entry.name,
                  'username': record.entry.username,
                  'profilePhoto': record.entry.photoUrl,
                  'followerCount': record.entry.followerCount,
                  'walls': <Map<String, Object?>>[
                    for (final String id in record.entry.wallIds) <String, Object?>{'id': id},
                  ],
                  'categories': record.entry.categories,
                  'similar': record.entry.similar,
                  'rank': record.entry.rank,
                },
                'walls': record.walls
                    .map(
                      (({String docId, PrismWallDocDto doc}) wall) => <String, Object?>{
                        'docId': wall.docId,
                        'doc': toJsonSafe(wall.doc.toJson()),
                      },
                    )
                    .toList(growable: false),
              },
            )
            .toList(growable: false),
      });
    } catch (_) {
      // Best-effort offline snapshot: ignore storage errors (e.g. unit tests without path_provider).
    }
  }

  Future<_DiskCreatorPage?> _readDiskPage(String key) async {
    try {
      final Map<String, Object?>? saved = await _snapshots.read(key);
      if (saved == null) return null;
      final Object? rawCreators = saved['creators'];
      if (rawCreators is! List || rawCreators.isEmpty) return null;
      final List<DirectoryCreator> creators = <DirectoryCreator>[];
      for (final Object? rawItem in rawCreators) {
        if (rawItem is! Map) continue;
        final Map<String, Object?> item = Map<String, Object?>.from(rawItem);
        final Object? rawEntry = item['entry'];
        final Object? rawWalls = item['walls'];
        if (rawEntry is! Map || rawWalls is! List) continue;
        final Map<String, Object?> entryMap = Map<String, Object?>.from(rawEntry);
        final Object? uid = entryMap['uid'];
        if (uid is! String || uid.isEmpty) continue;
        final CreatorDirectoryEntry entry = CreatorDirectoryEntry.fromMap(entryMap, uid);
        final List<PrismWallpaper> walls = <PrismWallpaper>[];
        for (final Object? rawWall in rawWalls) {
          if (rawWall is! Map) continue;
          final Object? docId = rawWall['docId'];
          final Object? docData = rawWall['doc'];
          if (docId is! String || docId.isEmpty || docData is! Map) continue;
          // The premium list can have changed since the page was saved.
          if (_hasPremiumCollection(docData['collections'])) continue;
          walls.add(PrismWallDocDto.fromJson(toJsonMap(docData)).toDomain(docId: docId));
        }
        if (walls.isNotEmpty) {
          creators.add(DirectoryCreator(entry: entry, walls: walls));
        }
      }
      if (creators.isEmpty) return null;
      final Object? rawNextRank = saved['nextRank'];
      final Object? rawCachedAt = saved['cachedAtMs'];
      final Object? rawBlocked = saved['blockedUids'];
      return _DiskCreatorPage(
        page: CreatorPage(creators: creators, nextRank: rawNextRank is num ? rawNextRank.toInt() : null),
        cachedAtMs: rawCachedAt is num ? rawCachedAt.toInt() : 0,
        blockedUids: rawBlocked is List ? rawBlocked.whereType<String>().toSet() : const <String>{},
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Set<String>> followedAmong(List<String> uids) async {
    final String viewer = _viewer;
    if (viewer.isEmpty || uids.isEmpty) return <String>{};
    final Future<Set<String>?> savedFollowed = _savedFollowed(viewer);
    try {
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
              cachePolicy: FirestoreCachePolicy.memoryFirst,
              dedupeWindowMs: 30000,
            ),
            (_, docId) => docId,
          ),
      ]);
      final Set<String> found = batches.expand((rows) => rows).toSet();
      final Set<String> followed = _withSessionFollows(viewer, uids, found);
      // [uids] is only a part of the list, so keep what is known about the others.
      final Set<String> saved = await savedFollowed ?? <String>{};
      if (_clearedViewers.contains(viewer)) return followed;
      final Set<String> known = _followedByViewerCache.putIfAbsent(viewer, () => saved);
      known
        ..removeAll(uids)
        ..addAll(followed);
      unawaited(
        _snapshots
            .write(_followedDiskKey(viewer), <String, Object?>{'uids': known.toList(growable: false)})
            .catchError((Object _) {}),
      );
      return followed;
    } catch (_) {
      final Set<String>? saved = await savedFollowed;
      return _withSessionFollows(viewer, uids, _followedByViewerCache[viewer] ?? saved ?? const <String>{});
    }
  }

  /// The [uids] in [known], with the follows and unfollows of this session on top. Those are newer than a saved list
  /// or an SDK cache answer.
  Set<String> _withSessionFollows(String viewer, List<String> uids, Set<String> known) {
    // The session follows belong to the current account, which can change during a read.
    final bool sameViewer = _sameViewer(viewer);
    return uids
        .where((uid) => (sameViewer ? creatorFollowChanges.following(uid) : null) ?? known.contains(uid))
        .toSet();
  }

  static String _followedDiskKey(String viewer) => 'v1::followed::$viewer';

  Future<Set<String>?> _savedFollowed(String viewer) async {
    final Set<String>? memory = _followedByViewerCache[viewer];
    if (memory != null) return memory;
    try {
      final Object? raw = (await _snapshots.read(_followedDiskKey(viewer)))?['uids'];
      return raw is List ? raw.whereType<String>().toSet() : null;
    } catch (_) {
      return null;
    }
  }

  /// Removes everything saved for a deleted account, and stops reads in flight from saving it again.
  Future<void> clearForUser(String userId) async {
    final String viewer = userId.trim();
    if (viewer.isEmpty) return;
    _clearedViewers.add(viewer);
    _followedByViewerCache.remove(viewer);
    _defaultPageCache.removeWhere((key, _) => key.startsWith('$viewer::'));
    _similarCache.removeWhere((key, _) => key.startsWith('$viewer::'));
    _followedByCache.removeWhere((key, _) => key.startsWith('$viewer|'));
    await _snapshots.delete(_followedDiskKey(viewer));
    final Map<String, Map<String, Object?>> records = await _snapshots.readAll();
    for (final String key in records.keys.where((key) => key.startsWith('v2::page::$viewer::'))) {
      await _snapshots.delete(key);
    }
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

  /// True also when the list cannot be read, so a wall that may be premium stays out.
  static bool _hasPremiumCollection(Object? collections) =>
      collections is! List || collections.any((c) => c is! String || app_state.premiumCollections.contains(c.trim()));

  /// Loads every creator's top walls in parallel `in` chunks. A wall removed since the job ran is left out, and a
  /// creator with no walls left is dropped.
  Future<List<DirectoryCreator>> _withWalls(List<CreatorDirectoryEntry> entries) async =>
      (await _withWallsAndDtos(entries)).creators;

  Future<_LoadedDirectoryCreators> _withWallsAndDtos(
    List<CreatorDirectoryEntry> entries, {
    FirestoreCachePolicy cachePolicy = FirestoreCachePolicy.memoryFirst,
  }) async {
    final List<String> ids = <String>{for (final e in entries) ...e.wallIds}.toList(growable: false);
    final Map<String, ({String docId, PrismWallDocDto doc, PrismWallpaper wall})> walls =
        <String, ({String docId, PrismWallDocDto doc, PrismWallpaper wall})>{};
    if (ids.isNotEmpty) {
      final List<List<({String docId, PrismWallDocDto? doc})>> batches =
          await Future.wait<List<({String docId, PrismWallDocDto? doc})>>(
            <Future<List<({String docId, PrismWallDocDto? doc})>>>[
              for (int i = 0; i < ids.length; i += _inLimit)
                _firestore.query<({String docId, PrismWallDocDto? doc})>(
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
                    cachePolicy: cachePolicy,
                  ),
                  (data, docId) => (
                    docId: docId,
                    doc:
                        data['is_streak_exclusive'] == true ||
                            data['dropReserved'] == true ||
                            (data['dropWeek'] != null && data['dropWeek'] != '') ||
                            _hasPremiumCollection(data['collections'])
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
        walls[doc.id] = (docId: row.docId, doc: doc, wall: wall);
      }
    }
    final List<DirectoryCreator> creators = <DirectoryCreator>[];
    final List<_SerializedDirectoryCreator> records = <_SerializedDirectoryCreator>[];
    for (final CreatorDirectoryEntry e in entries) {
      final List<PrismWallpaper> ownWalls = <PrismWallpaper>[];
      final List<({String docId, PrismWallDocDto doc})> ownDtos = <({String docId, PrismWallDocDto doc})>[];
      for (final String id in e.wallIds) {
        final ({String docId, PrismWallDocDto doc, PrismWallpaper wall})? found = walls[id];
        if (found != null) {
          ownWalls.add(found.wall);
          ownDtos.add((docId: found.docId, doc: found.doc));
        }
      }
      if (ownWalls.isNotEmpty) {
        creators.add(DirectoryCreator(entry: e, walls: ownWalls));
        records.add(_SerializedDirectoryCreator(entry: e, walls: ownDtos));
      }
    }
    return _LoadedDirectoryCreators(creators: creators, records: records);
  }
}

typedef _FetchedPage = ({CreatorPage page, List<_SerializedDirectoryCreator> records, BlockedCreators blocked});

class _LoadedDirectoryCreators {
  const _LoadedDirectoryCreators({required this.creators, required this.records});

  final List<DirectoryCreator> creators;
  final List<_SerializedDirectoryCreator> records;
}

class _SerializedDirectoryCreator {
  const _SerializedDirectoryCreator({required this.entry, required this.walls});

  final CreatorDirectoryEntry entry;
  final List<({String docId, PrismWallDocDto doc})> walls;
}

class _DiskCreatorPage {
  const _DiskCreatorPage({required this.page, required this.cachedAtMs, required this.blockedUids});

  final CreatorPage page;
  final int cachedAtMs;

  /// The creators the viewer blocked when the page was saved.
  final Set<String> blockedUids;

  bool missesUnblocked(BlockedCreators blocked) =>
      blocked is KnownBlockedCreators && !blocked.uids.containsAll(blockedUids);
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
