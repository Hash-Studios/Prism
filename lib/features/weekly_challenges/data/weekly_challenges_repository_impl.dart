import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/wall_remix/data/wall_remix_repository.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

typedef _BlockOutcome = ({BlockedCreators? blocked, Object? error});
typedef _ChallengeRequest<T> = ({Future<T> result, BlockedCreators initialBlocks, Future<_BlockOutcome> blocks});

@LazySingleton(as: WeeklyChallengesRepository)
class WeeklyChallengesRepositoryImpl implements WeeklyChallengesRepository {
  WeeklyChallengesRepositoryImpl(
    this._walls,
    this._admission, {
    @ignoreParam DurableJsonStore? store,
    @ignoreParam FirestoreClient? firestoreClient,
  }) : _call = _callable,
       _clock = DateTime.now,
       _store = store ?? DurableJsonStore('weekly_challenges_snapshots'),
       _firestoreClient = firestoreClient {
    _admission.submissionListeners.add(_invalidateChallenge);
  }
  @visibleForTesting
  WeeklyChallengesRepositoryImpl.withCaller(
    this._walls,
    this._admission,
    this._call, {
    DateTime Function()? clock,
    DurableJsonStore? store,
    FirestoreClient? firestoreClient,
  }) : _clock = clock ?? DateTime.now,
       _store = store,
       _firestoreClient = firestoreClient {
    _admission.submissionListeners.add(_invalidateChallenge);
  }

  static const Duration cacheTtl = Duration(minutes: 2);
  static const int _whereInLimit = 30;
  static const Duration _wallBatchTimeout = Duration(seconds: 10);

  final WallRemixRepository _walls;
  final ChallengeAdmissionTracker _admission;
  final Future<Object?> Function(String, Map<String, Object?>) _call;
  final DateTime Function() _clock;
  final DurableJsonStore? _store;
  final FirestoreClient? _firestoreClient;

  FirestoreClient? get _resolvedFirestore =>
      _firestoreClient ?? (getIt.isRegistered<FirestoreClient>() ? getIt<FirestoreClient>() : null);

  final Map<String, _CachedEntry<List<WeeklyChallenge>>> _listCache = <String, _CachedEntry<List<WeeklyChallenge>>>{};
  final Map<String, _ChallengeRequest<List<WeeklyChallenge>>> _inFlightLists = {};
  final Map<String, _CachedEntry<ChallengeDetail>> _detailCache = <String, _CachedEntry<ChallengeDetail>>{};
  final Map<String, _ChallengeRequest<ChallengeDetail>> _inFlightDetails = {};
  final Map<String, _CachedWall> _approvedWallCache = <String, _CachedWall>{};
  final Map<String, Future<PrismWallpaper?>> _inFlightWalls = <String, Future<PrismWallpaper?>>{};

  String get _viewerUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  ({String viewer, BlockedCreators blocked}) get cacheScope => (viewer: _viewerUid, blocked: _walls.blockedCreators);

  Stream<BlockedCreators> watchBlockedCreators() => _walls.watchBlockedCreators();

  final Map<String, int> _detailGenerations = <String, int>{};

  int _detailGeneration(String key) => _detailGenerations[key] ?? 0;

  void _invalidateChallenge(String challengeId) => _invalidateViewerDetail(_viewerUid, challengeId);

  void _invalidateViewerDetail(String viewer, String challengeId) {
    final DurableJsonStore? store = _store;
    for (final String sort in ['top', 'new']) {
      final String key = '$viewer|$challengeId|$sort';
      _detailGenerations[key] = _detailGeneration(key) + 1;
      _detailCache.remove(key);
      _inFlightDetails.remove(key);
      if (store != null) unawaited(store.delete('detail:$key').catchError((Object _) {}));
    }
  }

  @visibleForTesting
  void clearCache() {
    _listCache.clear();
    _detailCache.clear();
    _approvedWallCache.clear();
  }

  Future<List<WeeklyChallenge>?> readCachedList({required bool past}) async {
    final scope = cacheScope;
    final BlockedCreators blocked = scope.blocked;
    if (blocked is! KnownBlockedCreators) return null;
    final String key = '${scope.viewer}|${past ? 'past' : 'open'}';
    final _CachedEntry<List<WeeklyChallenge>>? mem = _listCache[key];
    if (mem != null) {
      return filterChallenges(mem.value, blocked);
    }
    final _DiskSnapshot<List<WeeklyChallenge>>? disk = await _readDiskList(key);
    if (disk == null || cacheScope != scope) return null;
    return filterChallenges(disk.value, blocked);
  }

  Future<ChallengeDetail?> readCachedDetail(String challengeId, ChallengeSort sort) async {
    final scope = cacheScope;
    final BlockedCreators blocked = scope.blocked;
    if (blocked is! KnownBlockedCreators) return null;
    final String sortKey = sort == ChallengeSort.top ? 'top' : 'new';
    final String key = '${scope.viewer}|$challengeId|$sortKey';
    final _CachedEntry<ChallengeDetail>? mem = _detailCache[key];
    if (mem != null) {
      return filterDetail(mem.value, blocked);
    }
    final int generation = _detailGeneration(key);
    final _DiskSnapshot<ChallengeDetail>? disk = await _readDiskDetail(key);
    if (disk == null || cacheScope != scope || _detailGeneration(key) != generation) return null;
    return filterDetail(disk.value, blocked);
  }

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 20)))
              .call<Object?>(data))
          .data;
  Future<Map<String, Object?>> _invoke(String name, Map<String, Object?> args) async {
    try {
      return _map(await _call(name, args));
    } on cf.FirebaseFunctionsException catch (e) {
      throw ChallengeException(switch (e.code) {
        'unauthenticated' => ChallengeError.signedOut,
        'resource-exhausted' => ChallengeError.dailyLimit,
        'not-found' => ChallengeError.missing,
        'failed-precondition' when e.message == 'own-entry' => ChallengeError.ownEntry,
        'failed-precondition' when e.message == 'entry-limit' => ChallengeError.entryLimit,
        'failed-precondition' when e.message == 'challenge-closed' => ChallengeError.closed,
        _ => ChallengeError.unknown,
      });
    } on ChallengeException {
      rethrow;
    } catch (_) {
      throw const ChallengeException(ChallengeError.unknown);
    }
  }

  static Map<String, Object?> _map(Object? value) => Map<String, Object?>.from(value! as Map);

  Future<Map<String, PrismWallpaper>> _fetchApprovedWallsCached(
    Iterable<String> wallIds, {
    required bool revalidate,
  }) async {
    final DateTime now = _clock();
    final Map<String, PrismWallpaper> resolved = <String, PrismWallpaper>{};
    final List<String> missing = <String>[];
    final List<MapEntry<String, Future<PrismWallpaper?>>> awaiting = <MapEntry<String, Future<PrismWallpaper?>>>[];
    final Set<String> seen = <String>{};
    for (final String rawId in wallIds) {
      final String wallId = rawId.trim();
      if (wallId.isEmpty || !seen.add(wallId)) continue;
      final _CachedWall? cached = _approvedWallCache[wallId];
      if (!revalidate && cached != null && now.difference(cached.cachedAt) <= cacheTtl) {
        resolved[wallId] = cached.wall;
        continue;
      }
      final Future<PrismWallpaper?>? existing = _inFlightWalls[wallId];
      if (!revalidate && existing != null) {
        awaiting.add(MapEntry<String, Future<PrismWallpaper?>>(wallId, existing));
        continue;
      }
      _approvedWallCache.remove(wallId);
      missing.add(wallId);
    }
    if (missing.isNotEmpty) {
      final Future<Map<String, PrismWallpaper>> batchRequest = _fetchApprovedWallsBatched(missing);
      for (final String wallId in missing) {
        late final Future<PrismWallpaper?> entryFuture;
        entryFuture = batchRequest
            .then((Map<String, PrismWallpaper> map) {
              final PrismWallpaper? wall = map[wallId];
              if (wall != null && identical(_inFlightWalls[wallId], entryFuture)) {
                _approvedWallCache[wallId] = _CachedWall(wall: wall, cachedAt: _clock());
              }
              return wall;
            })
            .whenComplete(() {
              if (identical(_inFlightWalls[wallId], entryFuture)) {
                _inFlightWalls.remove(wallId);
              }
            });
        _inFlightWalls[wallId] = entryFuture;
        awaiting.add(MapEntry<String, Future<PrismWallpaper?>>(wallId, entryFuture));
      }
    }
    if (awaiting.isNotEmpty) {
      final List<PrismWallpaper?> fetched = await Future.wait(awaiting.map((entry) => entry.value));
      for (int i = 0; i < awaiting.length; i++) {
        final PrismWallpaper? wall = fetched[i];
        if (wall != null) resolved[awaiting[i].key] = wall;
      }
    }
    return resolved;
  }

  Future<Map<String, PrismWallpaper>> _fetchApprovedWallsBatched(List<String> docIds) async {
    final FirestoreClient? client = _resolvedFirestore;
    if (client == null) {
      final List<PrismWallpaper?> rows = await Future.wait(docIds.map(_walls.fetchApprovedWallFromServer));
      return <String, PrismWallpaper>{
        for (int i = 0; i < docIds.length; i++)
          if (rows[i] case final PrismWallpaper wall) docIds[i]: wall,
      };
    }
    final List<List<PrismWallpaper>> batches = await Future.wait(
      docIds.slices(_whereInLimit).map((List<String> batch) {
        return client
            .query<PrismWallpaper>(
              FirestoreQuerySpec(
                collection: FirebaseCollections.walls,
                sourceTag: 'weekly_challenges.approved_walls',
                filters: <FirestoreFilter>[
                  FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.whereIn, value: batch),
                  const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
                ],
                limit: batch.length,
                cachePolicy: FirestoreCachePolicy.serverOnly,
              ),
              (data, id) => PrismWallDocDto.fromJson(data).toDomain(docId: id),
            )
            .timeout(_wallBatchTimeout);
      }),
    );
    return <String, PrismWallpaper>{
      for (final PrismWallpaper wall in batches.expand((List<PrismWallpaper> rows) => rows))
        if (wall.firestoreDocumentId case final String docId) docId: wall,
    };
  }

  ChallengeEntry? _hydrateWithWall(ChallengeEntry entry, Map<String, PrismWallpaper> walls, BlockedCreators blocked) {
    if (BlockedCreatorsFilter.hidesCreatorUid(entry.creatorUid, blocked)) return null;
    final PrismWallpaper? wall = walls[entry.wallId];
    if (wall == null ||
        wall.id != entry.wallLogicalId ||
        (wall.core.authorUid != null && wall.core.authorUid != entry.creatorUid) ||
        BlockedCreatorsFilter.hidesCreatorUid(wall.core.authorUid, blocked)) {
      return null;
    }
    return entry.copyWith(wall: wall);
  }

  Future<_BlockOutcome> _startBlockedCreatorsLoad() => _walls.loadBlockedCreators().then<_BlockOutcome>(
    (BlockedCreators blocked) => (blocked: blocked, error: null),
    onError: (Object error) => (blocked: null, error: error),
  );

  Future<T>? _join<T>(
    Map<String, _ChallengeRequest<T>> inFlight,
    String key,
    ({String viewer, BlockedCreators blocked}) scope,
    Future<T> Function() restart,
  ) {
    final _ChallengeRequest<T>? existing = inFlight[key];
    if (existing == null) return null;
    if (existing.initialBlocks == scope.blocked) return existing.result;
    // A pending block load can still supply the new list without repeating the callable.
    return existing.blocks.then((outcome) {
      _checkVisibility(scope.viewer, scope.blocked);
      if (outcome.blocked == scope.blocked) return existing.result;
      if (identical(inFlight[key]?.result, existing.result)) inFlight.remove(key);
      return restart();
    });
  }

  @override
  Future<List<WeeklyChallenge>> list({required bool past, bool forceRefresh = false}) {
    final scope = cacheScope;
    final String viewer = scope.viewer;
    final String key = '$viewer|${past ? 'past' : 'open'}';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedEntry<List<WeeklyChallenge>>? cached = _listCache[key];
      if (cached != null && now.difference(cached.cachedAt) <= cacheTtl && _walls.blockedCreators == cached.blocked) {
        return Future<List<WeeklyChallenge>>.value(filterChallenges(cached.value, cached.blocked));
      }
    }
    final Future<List<WeeklyChallenge>>? existing = _join(
      _inFlightLists,
      key,
      scope,
      () => list(past: past, forceRefresh: forceRefresh),
    );
    if (existing != null) return existing;

    final Future<_BlockOutcome> blockedFuture = _startBlockedCreatorsLoad();
    late final Future<List<WeeklyChallenge>> request;
    request = _loadList(past: past, viewer: viewer, cacheKey: key, blockedFuture: blockedFuture).whenComplete(() {
      if (identical(_inFlightLists[key]?.result, request)) {
        _inFlightLists.remove(key);
      }
    });
    _inFlightLists[key] = (result: request, initialBlocks: scope.blocked, blocks: blockedFuture);
    return request;
  }

  Future<List<WeeklyChallenge>> _loadList({
    required bool past,
    required String viewer,
    required String cacheKey,
    required Future<_BlockOutcome> blockedFuture,
  }) async {
    final _CachedEntry<List<WeeklyChallenge>>? priorMem = _listCache[cacheKey];
    final _DiskSnapshot<List<WeeklyChallenge>>? priorDisk = priorMem == null ? await _readDiskList(cacheKey) : null;
    final List<WeeklyChallenge>? priorList = priorMem?.value ?? priorDisk?.value;
    final String? priorRevision = priorMem?.revision ?? priorDisk?.revision;

    final rows = <Object?>[];
    final cursors = <String>{};
    String? cursor;
    String? responseRevision;
    bool notModified = false;
    try {
      do {
        if (_viewerUid != viewer) throw const ChallengeException(ChallengeError.signedOut);
        final body = await _invoke('listWeeklyChallenges', <String, Object?>{
          'kind': past ? 'past' : 'open',
          if (cursor != null) 'cursor': cursor,
          if (cursor == null && priorRevision != null && priorList != null) 'ifRevision': priorRevision,
        });
        responseRevision ??= body['revision'] as String?;
        if (cursor == null && body['notModified'] == true && priorList != null) {
          notModified = true;
          break;
        }
        rows.addAll(body['challenges']! as List);
        cursor = body['nextCursor'] as String?;
        if (cursor != null && !cursors.add(cursor)) throw const ChallengeException(ChallengeError.unknown);
      } while (cursor != null);
    } on ChallengeException catch (e) {
      if (e.error == ChallengeError.unknown && priorList != null) {
        final _BlockOutcome blockedOutcome = await blockedFuture;
        final BlockedCreators? blocked = blockedOutcome.blocked;
        if (blocked is KnownBlockedCreators && _walls.blockedCreators == blocked && _viewerUid == viewer) {
          return filterChallenges(priorList, blocked);
        }
      }
      rethrow;
    }

    final _BlockOutcome blockedOutcome = await blockedFuture;
    if (blockedOutcome.error != null) throw const ChallengeException(ChallengeError.unknown);
    final BlockedCreators blocked = blockedOutcome.blocked!;
    if (notModified && priorList != null) {
      _checkVisibility(viewer, blocked);
      final List<WeeklyChallenge> filtered = filterChallenges(priorList, blocked);
      if (blocked is KnownBlockedCreators && _viewerUid == viewer) {
        _listCache[cacheKey] = _CachedEntry<List<WeeklyChallenge>>(
          value: priorList,
          blocked: blocked,
          cachedAt: _clock(),
          revision: responseRevision ?? priorRevision,
        );
      }
      return filtered;
    }
    final List<WeeklyChallenge> rawChallenges = rows
        .map((Object? row) => WeeklyChallenge.fromMap(_map(row)))
        .toList(growable: false);
    final Set<String> winnerWallIds = <String>{
      for (final WeeklyChallenge challenge in rawChallenges)
        if (challenge.winner != null && !BlockedCreatorsFilter.hidesCreatorUid(challenge.winner!.creatorUid, blocked))
          challenge.winner!.wallId,
    };
    final Map<String, PrismWallpaper> wallsById = winnerWallIds.isEmpty
        ? const <String, PrismWallpaper>{}
        : await _fetchApprovedWallsCached(
            winnerWallIds,
            revalidate: priorRevision != null && priorRevision != responseRevision,
          );
    final List<WeeklyChallenge> challenges = rawChallenges
        .map(
          (WeeklyChallenge challenge) => challenge.withWinner(
            challenge.winner == null ? null : _hydrateWithWall(challenge.winner!, wallsById, blocked),
          ),
        )
        .toList(growable: false);
    _checkVisibility(viewer, blocked);
    final bool complete = !rawChallenges.indexed.any(
      (pair) => pair.$2.winner != null && challenges[pair.$1].winner == null,
    );
    final String? revision = complete ? responseRevision : null;
    if (blocked is KnownBlockedCreators) {
      _listCache[cacheKey] = _CachedEntry<List<WeeklyChallenge>>(
        value: challenges,
        blocked: blocked,
        cachedAt: _clock(),
        revision: revision,
      );
      unawaited(_writeDiskList(cacheKey, challenges, revision: revision));
    }
    return challenges;
  }

  @override
  Future<ChallengeDetail> get(String challengeId, ChallengeSort sort, {bool forceRefresh = false}) {
    final scope = cacheScope;
    final String viewer = scope.viewer;
    final String sortKey = sort == ChallengeSort.top ? 'top' : 'new';
    final String key = '$viewer|$challengeId|$sortKey';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedEntry<ChallengeDetail>? cached = _detailCache[key];
      if (cached != null && now.difference(cached.cachedAt) <= cacheTtl && _walls.blockedCreators == cached.blocked) {
        return Future<ChallengeDetail>.value(filterDetail(cached.value, cached.blocked));
      }
    }
    final Future<ChallengeDetail>? existing = _join(
      _inFlightDetails,
      key,
      scope,
      () => get(challengeId, sort, forceRefresh: forceRefresh),
    );
    if (existing != null) return existing;

    // Overlap block-list hydration with the callable.
    final Future<_BlockOutcome> blockedFuture = _startBlockedCreatorsLoad();
    late final Future<ChallengeDetail> request;
    request =
        _loadDetail(
          challengeId: challengeId,
          sort: sort,
          viewer: viewer,
          cacheKey: key,
          generation: _detailGeneration(key),
          blockedFuture: blockedFuture,
        ).whenComplete(() {
          if (identical(_inFlightDetails[key]?.result, request)) {
            _inFlightDetails.remove(key);
          }
        });
    _inFlightDetails[key] = (result: request, initialBlocks: scope.blocked, blocks: blockedFuture);
    return request;
  }

  Future<ChallengeDetail> _loadDetail({
    required String challengeId,
    required ChallengeSort sort,
    required String viewer,
    required String cacheKey,
    required int generation,
    required Future<_BlockOutcome> blockedFuture,
  }) async {
    final _CachedEntry<ChallengeDetail>? priorMem = _detailCache[cacheKey];
    final _DiskSnapshot<ChallengeDetail>? priorDisk = priorMem == null ? await _readDiskDetail(cacheKey) : null;
    final ChallengeDetail? priorDetail = priorMem?.value ?? priorDisk?.value;
    final String? priorRevision = priorMem?.revision ?? priorDisk?.revision;

    final allEntries = <Object?>[];
    final cursors = <String>{};
    late Map<String, Object?> body;
    String? cursor;
    String? responseRevision;
    bool notModified = false;
    try {
      do {
        if (_viewerUid != viewer) throw const ChallengeException(ChallengeError.signedOut);
        body = await _invoke('getWeeklyChallenge', <String, Object?>{
          'challengeId': challengeId,
          'sort': sort == ChallengeSort.top ? 'top' : 'new',
          if (cursor != null) 'cursor': cursor,
          if (cursor == null && priorRevision != null && priorDetail != null) 'ifRevision': priorRevision,
        });
        responseRevision ??= body['revision'] as String?;
        if (cursor == null && body['notModified'] == true && priorDetail != null) {
          notModified = true;
          break;
        }
        allEntries.addAll(body['entries']! as List);
        cursor = body['nextCursor'] as String?;
        if (cursor != null && !cursors.add(cursor)) throw const ChallengeException(ChallengeError.unknown);
      } while (cursor != null);
    } on ChallengeException catch (e) {
      if (e.error == ChallengeError.unknown && priorDetail != null) {
        final _BlockOutcome blockedOutcome = await blockedFuture;
        final BlockedCreators? blocked = blockedOutcome.blocked;
        if (blocked is KnownBlockedCreators && _walls.blockedCreators == blocked && _viewerUid == viewer) {
          return filterDetail(priorDetail, blocked);
        }
      }
      rethrow;
    }

    if (notModified && priorDetail != null) {
      final _BlockOutcome blockedOutcome = await blockedFuture;
      if (blockedOutcome.error != null) throw const ChallengeException(ChallengeError.unknown);
      final BlockedCreators blocked = blockedOutcome.blocked!;
      _checkVisibility(viewer, blocked);
      final ChallengeDetail filtered = filterDetail(priorDetail, blocked);
      if (blocked is KnownBlockedCreators && _detailGeneration(cacheKey) == generation) {
        _detailCache[cacheKey] = _CachedEntry<ChallengeDetail>(
          value: priorDetail,
          blocked: blocked,
          cachedAt: _clock(),
          revision: responseRevision ?? priorRevision,
        );
      }
      return filtered;
    }

    final admitted = (body['myAdmittedWallIds'] as List?)?.whereType<String>().toList() ?? <String>[];
    final Future<void> admissionFuture = _admission.confirm(challengeId, admitted).catchError((Object _) {});
    final _BlockOutcome blockedOutcome = await blockedFuture;
    if (blockedOutcome.error != null) throw const ChallengeException(ChallengeError.unknown);
    final BlockedCreators blocked = blockedOutcome.blocked!;

    final List<ChallengeEntry> rawEntries = allEntries
        .map((Object? row) => ChallengeEntry.fromMap(_map(row)))
        .toList(growable: false);
    final WeeklyChallenge rawChallenge = WeeklyChallenge.fromMap(_map(body['challenge']));
    final Set<String> wallIds = <String>{
      for (final ChallengeEntry entry in rawEntries)
        if (!BlockedCreatorsFilter.hidesCreatorUid(entry.creatorUid, blocked)) entry.wallId,
      if (rawChallenge.winner != null &&
          !BlockedCreatorsFilter.hidesCreatorUid(rawChallenge.winner!.creatorUid, blocked))
        rawChallenge.winner!.wallId,
    };
    final Map<String, PrismWallpaper> wallsById = wallIds.isEmpty
        ? const <String, PrismWallpaper>{}
        : await _fetchApprovedWallsCached(
            wallIds,
            revalidate: priorRevision != null && priorRevision != responseRevision,
          );
    final List<ChallengeEntry> hydratedEntries = <ChallengeEntry>[
      for (final ChallengeEntry entry in rawEntries)
        if (_hydrateWithWall(entry, wallsById, blocked) case final ChallengeEntry hydrated) hydrated,
    ];
    final WeeklyChallenge challenge = rawChallenge.withWinner(
      rawChallenge.winner == null ? null : _hydrateWithWall(rawChallenge.winner!, wallsById, blocked),
    );
    await admissionFuture;
    _checkVisibility(viewer, blocked);
    final ChallengeDetail detail = ChallengeDetail(
      challenge: challenge,
      entries: {for (final entry in hydratedEntries) entry.id: entry}.values.toList(growable: false),
      myEntryCount: (body['myEntryCount']! as num).toInt(),
      myAdmittedWallIds: admitted,
    );
    final bool complete =
        hydratedEntries.length == rawEntries.length && (rawChallenge.winner == null || challenge.winner != null);
    final String? revision = complete && cursors.isEmpty ? responseRevision : null;
    if (blocked is KnownBlockedCreators && _detailGeneration(cacheKey) == generation) {
      _detailCache[cacheKey] = _CachedEntry<ChallengeDetail>(
        value: detail,
        blocked: blocked,
        cachedAt: _clock(),
        revision: revision,
      );
      unawaited(_writeDiskDetail(cacheKey, detail, revision: revision));
    }
    return detail;
  }

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async {
    final String viewer = _viewerUid;
    final body = await _invoke('setChallengeVote', <String, Object?>{
      'challengeId': challengeId,
      'entryId': entryId,
      'vote': vote,
    });
    _invalidateViewerDetail(viewer, challengeId);
    return (voted: body['voted']! as bool, voteCount: (body['voteCount']! as num).toInt());
  }

  void _checkVisibility(String viewer, BlockedCreators blocked) {
    if (_viewerUid != viewer) throw const ChallengeException(ChallengeError.signedOut);
    if (_walls.blockedCreators != blocked) throw const ChallengeException(ChallengeError.unknown);
  }

  static WeeklyChallenge filterChallenge(WeeklyChallenge challenge, BlockedCreators blocked) {
    final ChallengeEntry? winner = challenge.winner;
    if (winner == null) return challenge;
    return blocked is UnknownBlockedCreators ||
            BlockedCreatorsFilter.hidesCreatorUid(winner.creatorUid, blocked) ||
            BlockedCreatorsFilter.hidesCreatorUid(winner.wall?.core.authorUid, blocked)
        ? challenge.withWinner(null)
        : challenge;
  }

  static List<WeeklyChallenge> filterChallenges(List<WeeklyChallenge> list, BlockedCreators blocked) =>
      blocked is KnownBlockedCreators && blocked.uids.isEmpty
      ? list
      : list.map((challenge) => filterChallenge(challenge, blocked)).toList(growable: false);

  static ChallengeDetail filterDetail(ChallengeDetail detail, BlockedCreators blocked) {
    if (blocked is KnownBlockedCreators && blocked.uids.isEmpty) return detail;
    final WeeklyChallenge challenge = filterChallenge(detail.challenge, blocked);
    final List<ChallengeEntry> entries = detail.entries
        .where(
          (ChallengeEntry entry) =>
              blocked is KnownBlockedCreators &&
              !BlockedCreatorsFilter.hidesCreatorUid(entry.creatorUid, blocked) &&
              !BlockedCreatorsFilter.hidesCreatorUid(entry.wall?.core.authorUid, blocked),
        )
        .toList(growable: false);
    return ChallengeDetail(
      challenge: challenge,
      entries: entries,
      myEntryCount: detail.myEntryCount,
      myAdmittedWallIds: detail.myAdmittedWallIds,
    );
  }

  Future<void> _writeDiskList(String cacheKey, List<WeeklyChallenge> challenges, {String? revision}) async {
    final DurableJsonStore? store = _store;
    if (store == null) return;
    try {
      await store.write('list:$cacheKey', <String, Object?>{
        if (revision != null) 'revision': revision,
        'challenges': challenges.map(_encodeChallenge).toList(growable: false),
      });
    } on Object {}
  }

  Future<_DiskSnapshot<List<WeeklyChallenge>>?> _readDiskList(String cacheKey) async {
    final DurableJsonStore? store = _store;
    if (store == null) return null;
    try {
      final Map<String, Object?>? saved = await store.read('list:$cacheKey');
      final Object? raw = saved?['challenges'];
      if (raw is! List) return null;
      final List<WeeklyChallenge> parsed = <WeeklyChallenge>[];
      for (final Object? item in raw) {
        if (item is! Map) continue;
        parsed.add(_decodeChallenge(Map<String, Object?>.from(item)));
      }
      return _DiskSnapshot<List<WeeklyChallenge>>(value: parsed, revision: saved?['revision'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> _writeDiskDetail(String cacheKey, ChallengeDetail detail, {String? revision}) async {
    final DurableJsonStore? store = _store;
    if (store == null) return;
    try {
      await store.write('detail:$cacheKey', <String, Object?>{
        if (revision != null) 'revision': revision,
        'challenge': _encodeChallenge(detail.challenge),
        'entries': detail.entries.map(_encodeEntry).toList(growable: false),
        'myEntryCount': detail.myEntryCount,
        'myAdmittedWallIds': detail.myAdmittedWallIds,
      });
    } on Object {}
  }

  Future<_DiskSnapshot<ChallengeDetail>?> _readDiskDetail(String cacheKey) async {
    final DurableJsonStore? store = _store;
    if (store == null) return null;
    try {
      final Map<String, Object?>? saved = await store.read('detail:$cacheKey');
      if (saved == null || saved['challenge'] is! Map || saved['entries'] is! List) return null;
      final WeeklyChallenge challenge = _decodeChallenge(Map<String, Object?>.from(saved['challenge']! as Map));
      final List<ChallengeEntry> entries = <ChallengeEntry>[
        for (final Object? item in saved['entries']! as List)
          if (item is Map) _decodeEntry(Map<String, Object?>.from(item)),
      ];
      final List<String> admitted = (saved['myAdmittedWallIds'] as List?)?.whereType<String>().toList() ?? <String>[];
      return _DiskSnapshot<ChallengeDetail>(
        value: ChallengeDetail(
          challenge: challenge,
          entries: entries,
          myEntryCount: (saved['myEntryCount'] as num?)?.toInt() ?? 0,
          myAdmittedWallIds: admitted,
        ),
        revision: saved['revision'] as String?,
      );
    } on Object {
      return null;
    }
  }

  static Map<String, Object?> _encodeChallenge(WeeklyChallenge c) => <String, Object?>{
    'id': c.id,
    'theme': c.theme,
    'state': switch (c.state) {
      ChallengeState.scheduled => 'scheduled',
      ChallengeState.open => 'open',
      ChallengeState.votingClosed => 'voting_closed',
      ChallengeState.winnerPicked => 'winner_picked',
      ChallengeState.archived => 'archived',
    },
    'opensAtMs': c.opensAt.millisecondsSinceEpoch,
    'closesAtMs': c.closesAt.millisecondsSinceEpoch,
    if (c.winner != null) 'winner': _encodeEntry(c.winner!),
    'reservedDate': c.reservedDate,
    'noWinner': c.noWinner,
  };

  static WeeklyChallenge _decodeChallenge(Map<String, Object?> map) {
    final WeeklyChallenge base = WeeklyChallenge.fromMap(map);
    final Object? rawWinner = map['winner'];
    if (rawWinner is! Map) return base;
    return base.withWinner(_decodeEntry(Map<String, Object?>.from(rawWinner)));
  }

  static Map<String, Object?> _encodeEntry(ChallengeEntry e) => <String, Object?>{
    'id': e.id,
    'wallId': e.wallId,
    'wallLogicalId': e.wallLogicalId,
    'creatorUid': e.creatorUid,
    'creatorName': e.creatorName,
    'thumbUrl': e.thumbUrl,
    'title': e.title,
    'voteCount': e.voteCount,
    'approvedAtMs': e.approvedAt.millisecondsSinceEpoch,
    'voted': e.voted,
    'mine': e.mine,
    if (e.wall != null) 'wall': encodeFeedItem(PrismFeedItem(id: e.wall!.id, wallpaper: e.wall!)),
  };

  static ChallengeEntry _decodeEntry(Map<String, Object?> map) {
    final ChallengeEntry base = ChallengeEntry.fromMap(map);
    final Object? rawWall = map['wall'];
    if (rawWall is! Map) return base;
    final FeedItemEntity? decoded = decodeFeedItem(toJsonMap(rawWall));
    return decoded is PrismFeedItem ? base.copyWith(wall: decoded.wallpaper) : base;
  }
}

class _CachedEntry<T> {
  const _CachedEntry({required this.value, required this.blocked, required this.cachedAt, this.revision});

  final T value;
  final KnownBlockedCreators blocked;
  final DateTime cachedAt;
  final String? revision;
}

class _DiskSnapshot<T> {
  const _DiskSnapshot({required this.value, this.revision});

  final T value;
  final String? revision;
}

class _CachedWall {
  const _CachedWall({required this.wall, required this.cachedAt});

  final PrismWallpaper wall;
  final DateTime cachedAt;
}
