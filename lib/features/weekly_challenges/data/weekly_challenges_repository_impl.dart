import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/wall_remix/data/wall_remix_repository.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: WeeklyChallengesRepository)
class WeeklyChallengesRepositoryImpl implements WeeklyChallengesRepository {
  WeeklyChallengesRepositoryImpl(this._walls, this._admission) : _call = _callable, _clock = DateTime.now {
    _admission.submissionListeners.add(_invalidateChallenge);
  }
  @visibleForTesting
  WeeklyChallengesRepositoryImpl.withCaller(this._walls, this._admission, this._call, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _admission.submissionListeners.add(_invalidateChallenge);
  }

  static const Duration cacheTtl = Duration(minutes: 2);

  final WallRemixRepository _walls;
  final ChallengeAdmissionTracker _admission;
  final Future<Object?> Function(String, Map<String, Object?>) _call;
  final DateTime Function() _clock;

  final Map<String, _CachedEntry<List<WeeklyChallenge>>> _listCache = <String, _CachedEntry<List<WeeklyChallenge>>>{};
  final Map<String, Future<List<WeeklyChallenge>>> _inFlightLists = <String, Future<List<WeeklyChallenge>>>{};
  final Map<String, _CachedEntry<ChallengeDetail>> _detailCache = <String, _CachedEntry<ChallengeDetail>>{};
  final Map<String, Future<ChallengeDetail>> _inFlightDetails = <String, Future<ChallengeDetail>>{};
  final Map<String, _CachedWall> _approvedWallCache = <String, _CachedWall>{};
  final Map<String, Future<PrismWallpaper?>> _inFlightWalls = <String, Future<PrismWallpaper?>>{};

  String get _viewerUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  void _invalidateChallenge(String challengeId) {
    _detailCache.removeWhere((String key, _) => key.contains('|$challengeId|'));
  }

  @visibleForTesting
  void clearCache() {
    _listCache.clear();
    _detailCache.clear();
    _approvedWallCache.clear();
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
  Future<PrismWallpaper?> _fetchApprovedWallCached(String wallId) {
    final DateTime now = _clock();
    final _CachedWall? cached = _approvedWallCache[wallId];
    if (cached != null && now.difference(cached.cachedAt) <= cacheTtl) {
      return Future<PrismWallpaper?>.value(cached.wall);
    }
    final Future<PrismWallpaper?>? existing = _inFlightWalls[wallId];
    if (existing != null) return existing;

    late final Future<PrismWallpaper?> request;
    request = _walls
        .fetchApprovedWallFromServer(wallId)
        .then((PrismWallpaper? wall) {
          if (wall != null) {
            _approvedWallCache[wallId] = _CachedWall(wall: wall, cachedAt: _clock());
          }
          return wall;
        })
        .whenComplete(() {
          if (identical(_inFlightWalls[wallId], request)) {
            _inFlightWalls.remove(wallId);
          }
        });
    _inFlightWalls[wallId] = request;
    return request;
  }

  Future<ChallengeEntry?> _hydrate(ChallengeEntry entry, BlockedCreators blocked) async {
    if (BlockedCreatorsFilter.hidesCreatorUid(entry.creatorUid, blocked)) return null;
    final PrismWallpaper? wall = await _fetchApprovedWallCached(entry.wallId);
    if (wall == null ||
        wall.id != entry.wallLogicalId ||
        (wall.core.authorUid != null && wall.core.authorUid != entry.creatorUid) ||
        BlockedCreatorsFilter.hidesCreatorUid(wall.core.authorUid, blocked)) {
      return null;
    }
    return entry.copyWith(wall: wall);
  }

  Future<WeeklyChallenge> _challenge(Object? value, BlockedCreators blocked) async {
    final WeeklyChallenge challenge = WeeklyChallenge.fromMap(_map(value));
    return challenge.withWinner(challenge.winner == null ? null : await _hydrate(challenge.winner!, blocked));
  }

  Future<({BlockedCreators? blocked, Object? error})> _startBlockedCreatorsLoad() =>
      _walls.loadBlockedCreators().then<({BlockedCreators? blocked, Object? error})>(
        (BlockedCreators blocked) => (blocked: blocked, error: null),
        onError: (Object error) => (blocked: null, error: error),
      );

  @override
  Future<List<WeeklyChallenge>> list({required bool past, bool forceRefresh = false}) {
    final String viewer = _viewerUid;
    final String key = '$viewer|${past ? 'past' : 'open'}';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedEntry<List<WeeklyChallenge>>? cached = _listCache[key];
      if (cached != null && now.difference(cached.cachedAt) <= cacheTtl && _walls.blockedCreators == cached.blocked) {
        return Future<List<WeeklyChallenge>>.value(cached.value);
      }
    }
    final Future<List<WeeklyChallenge>>? existing = _inFlightLists[key];
    if (existing != null) return existing;

    late final Future<List<WeeklyChallenge>> request;
    request = _loadList(past: past, viewer: viewer, cacheKey: key).whenComplete(() {
      if (identical(_inFlightLists[key], request)) {
        _inFlightLists.remove(key);
      }
    });
    _inFlightLists[key] = request;
    return request;
  }

  Future<List<WeeklyChallenge>> _loadList({
    required bool past,
    required String viewer,
    required String cacheKey,
  }) async {
    final Future<({BlockedCreators? blocked, Object? error})> blockedFuture = _startBlockedCreatorsLoad();
    final rows = <Object?>[];
    final cursors = <String>{};
    String? cursor;
    do {
      final body = await _invoke('listWeeklyChallenges', <String, Object?>{
        'kind': past ? 'past' : 'open',
        if (cursor != null) 'cursor': cursor,
      });
      rows.addAll(body['challenges']! as List);
      cursor = body['nextCursor'] as String?;
      if (cursor != null && !cursors.add(cursor)) throw const ChallengeException(ChallengeError.unknown);
    } while (cursor != null);
    final ({BlockedCreators? blocked, Object? error}) blockedOutcome = await blockedFuture;
    if (blockedOutcome.error != null) throw const ChallengeException(ChallengeError.unknown);
    final BlockedCreators blocked = blockedOutcome.blocked!;
    final challenges = await Future.wait(rows.map((Object? row) => _challenge(row, blocked)));
    if (_walls.blockedCreators != blocked) throw const ChallengeException(ChallengeError.unknown);
    if (blocked is KnownBlockedCreators && _viewerUid == viewer) {
      _listCache[cacheKey] = _CachedEntry<List<WeeklyChallenge>>(
        value: challenges,
        blocked: blocked,
        cachedAt: _clock(),
      );
    }
    return challenges;
  }

  @override
  Future<ChallengeDetail> get(String challengeId, ChallengeSort sort, {bool forceRefresh = false}) {
    final String viewer = _viewerUid;
    final String sortKey = sort == ChallengeSort.top ? 'top' : 'new';
    final String key = '$viewer|$challengeId|$sortKey';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedEntry<ChallengeDetail>? cached = _detailCache[key];
      if (cached != null && now.difference(cached.cachedAt) <= cacheTtl && _walls.blockedCreators == cached.blocked) {
        return Future<ChallengeDetail>.value(cached.value);
      }
    }
    final Future<ChallengeDetail>? existing = _inFlightDetails[key];
    if (existing != null) return existing;

    late final Future<ChallengeDetail> request;
    request = _loadDetail(challengeId: challengeId, sort: sort, viewer: viewer, cacheKey: key).whenComplete(() {
      if (identical(_inFlightDetails[key], request)) {
        _inFlightDetails.remove(key);
      }
    });
    _inFlightDetails[key] = request;
    return request;
  }

  Future<ChallengeDetail> _loadDetail({
    required String challengeId,
    required ChallengeSort sort,
    required String viewer,
    required String cacheKey,
  }) async {
    // Overlap block-list hydration with the Cloud Function callable to eliminate a sequential round-trip.
    final Future<({BlockedCreators? blocked, Object? error})> blockedFuture = _startBlockedCreatorsLoad();
    final allEntries = <Object?>[];
    final cursors = <String>{};
    Map<String, Object?> body;
    String? cursor;
    do {
      body = await _invoke('getWeeklyChallenge', <String, Object?>{
        'challengeId': challengeId,
        'sort': sort == ChallengeSort.top ? 'top' : 'new',
        if (cursor != null) 'cursor': cursor,
      });
      allEntries.addAll(body['entries']! as List);
      cursor = body['nextCursor'] as String?;
      if (cursor != null && !cursors.add(cursor)) throw const ChallengeException(ChallengeError.unknown);
    } while (cursor != null);
    final admitted = (body['myAdmittedWallIds'] as List?)?.whereType<String>().toList() ?? <String>[];
    final Future<void> admissionFuture = _admission.confirm(challengeId, admitted).catchError((Object _) {});
    final ({BlockedCreators? blocked, Object? error}) blockedOutcome = await blockedFuture;
    if (blockedOutcome.error != null) throw const ChallengeException(ChallengeError.unknown);
    final BlockedCreators blocked = blockedOutcome.blocked!;
    final Future<List<ChallengeEntry?>> entriesFuture = Future.wait(
      allEntries.map((Object? row) => _hydrate(ChallengeEntry.fromMap(_map(row)), blocked)),
    );
    final Future<WeeklyChallenge> challengeFuture = _challenge(body['challenge'], blocked);
    final List<ChallengeEntry?> entries = await entriesFuture;
    final WeeklyChallenge challenge = await challengeFuture;
    await admissionFuture;
    if (_walls.blockedCreators != blocked) throw const ChallengeException(ChallengeError.unknown);
    final ChallengeDetail detail = ChallengeDetail(
      challenge: challenge,
      entries: {
        for (final entry in entries.whereType<ChallengeEntry>()) entry.id: entry,
      }.values.toList(growable: false),
      myEntryCount: (body['myEntryCount']! as num).toInt(),
      myAdmittedWallIds: admitted,
    );
    if (blocked is KnownBlockedCreators && _viewerUid == viewer) {
      _detailCache[cacheKey] = _CachedEntry<ChallengeDetail>(value: detail, blocked: blocked, cachedAt: _clock());
    }
    return detail;
  }

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async {
    final body = await _invoke('setChallengeVote', <String, Object?>{
      'challengeId': challengeId,
      'entryId': entryId,
      'vote': vote,
    });
    _invalidateChallenge(challengeId);
    return (voted: body['voted']! as bool, voteCount: (body['voteCount']! as num).toInt());
  }
}

class _CachedEntry<T> {
  const _CachedEntry({required this.value, required this.blocked, required this.cachedAt});

  final T value;
  final KnownBlockedCreators blocked;
  final DateTime cachedAt;
}

class _CachedWall {
  const _CachedWall({required this.wall, required this.cachedAt});

  final PrismWallpaper wall;
  final DateTime cachedAt;
}
