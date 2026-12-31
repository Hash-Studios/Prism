import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_server_read.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/leaderboard/domain/entities/leaderboard_entry.dart';
import 'package:Prism/features/leaderboard/domain/repositories/leaderboard_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:injectable/injectable.dart';
import 'package:rxdart/rxdart.dart';

@LazySingleton(as: LeaderboardRepository)
class LeaderboardRepositoryImpl implements LeaderboardRepository {
  LeaderboardRepositoryImpl(
    this._firestoreClient, {
    @ignoreParam DurableJsonStore? store,
    @ignoreParam Duration readTimeout = _sdkReadTimeout,
    @ignoreParam DateTime Function()? now,
  }) : _store = store ?? DurableJsonStore('leaderboard_read_snapshots'),
       _readTimeout = readTimeout,
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final DurableJsonStore _store;
  final Duration _readTimeout;
  final DateTime Function() _now;

  static const int _maxFollowedUids = 90;
  static const Duration _sdkReadTimeout = Duration(seconds: 5);
  static const Duration _boardCacheTtl = Duration(seconds: 60);
  static const String _globalKey = 'global';
  static const int _maxEntries = 100;
  static final Map<String, int> _friendGenerations = <String, int>{};
  static final Map<String, Future<void>> _friendPersistenceTails = <String, Future<void>>{};
  static int _boardCacheEpoch = 0;

  ({Map<String, Object?>? data, DateTime cachedAt, int epoch})? _cachedBoard;
  Future<Map<String, Object?>?>? _inflightBoard;
  int _inflightBoardEpoch = -1;

  /// Fires after each change of the block list, with whether the list was unknown before. Null without a block list.
  Stream<bool>? watchBlockChanges() => getIt.isRegistered<UserBlockRepository>()
      ? getIt<UserBlockRepository>().watchBlockedCreators().distinct().pairwise().map(
          (change) => change.first is UnknownBlockedCreators,
        )
      : null;

  Future<List<LeaderboardEntry>?> readCachedGlobal() async {
    final String myId = app_state.prismUser.id;
    try {
      final Object? raw = (await _store.read(_globalKey))?['entries'];
      if (raw is! List) return null;
      return await _visibleEntries(raw.whereType<Map>().take(_maxEntries).map((item) => _fromStored(item, myId)));
    } on Object {
      return null;
    }
  }

  Future<List<LeaderboardEntry>?> readCachedFriends(String currentWeekKey) async {
    final String myId = app_state.prismUser.loggedIn ? app_state.prismUser.id : '';
    if (myId.isEmpty) return null;
    final int generation = _friendGenerations[myId] ?? 0;
    try {
      final Object? raw = await _store.read('friends-public-v2:$myId');
      if (!_isFriendRequestCurrent(myId, generation)) return null;
      if (raw is Map && raw['weekKey'] == currentWeekKey && raw['cacheVersion'] == 2) {
        final Object? rows = raw['entries'];
        if (rows is List) {
          final List<LeaderboardEntry> visible = await _visibleEntries(
            rows.whereType<Map>().take(_maxEntries).map((item) => _fromStored(item, myId)),
          );
          return _isFriendRequestCurrent(myId, generation) ? visible : null;
        }
      }
    } on Object {}
    return null;
  }

  Future<Map<String, Object?>?> _fetchCurrentBoardDoc({required String sourceTag}) {
    final int epoch = _boardCacheEpoch;
    final ({Map<String, Object?>? data, DateTime cachedAt, int epoch})? cached = _cachedBoard;
    if (cached != null && cached.epoch == epoch && _now().difference(cached.cachedAt) < _boardCacheTtl) {
      return Future<Map<String, Object?>?>.value(cached.data);
    }
    final Future<Map<String, Object?>?>? inflight = _inflightBoard;
    if (inflight != null && _inflightBoardEpoch == epoch) {
      return inflight;
    }
    final Future<Map<String, Object?>?> future = _firestoreClient
        .getFromServer<Map<String, Object?>>(
          FirebaseCollections.leaderboards,
          'current',
          (data, _) => data,
          sourceTag: sourceTag,
          timeout: _readTimeout,
        )
        .timeout(_readTimeout)
        .then((Map<String, Object?>? data) {
          if (_boardCacheEpoch == epoch) {
            _cachedBoard = (data: data, cachedAt: _now(), epoch: epoch);
          }
          return data;
        });
    _inflightBoard = future;
    _inflightBoardEpoch = epoch;
    return future.whenComplete(() {
      if (identical(_inflightBoard, future)) _inflightBoard = null;
    });
  }

  @override
  Future<Result<List<LeaderboardEntry>>> fetchGlobal() async {
    final String ownerAtStart = app_state.prismUser.id;
    try {
      final String myId = ownerAtStart;
      final Map<String, Object?>? boardDoc = await _fetchCurrentBoardDoc(sourceTag: 'leaderboard.global');
      final Object? raw = boardDoc?['entries'];
      final List<LeaderboardEntry> entries = raw is List
          ? raw.map((Object? e) => _fromBoardEntry(toJsonMap(e), myId)).toList(growable: false)
          : const <LeaderboardEntry>[];
      if (app_state.prismUser.id != ownerAtStart) {
        return Result.error(const ServerFailure("Couldn't load the leaderboard: account changed during the request."));
      }
      try {
        await _store.write(_globalKey, <String, Object?>{
          'entries': entries.take(_maxEntries).map(_toMap).toList(growable: false),
        });
      } on Object {}
      if (app_state.prismUser.id != ownerAtStart) {
        return Result.error(const ServerFailure("Couldn't load the leaderboard: account changed during the request."));
      }
      return await _visibleResult(entries, "Couldn't load the leaderboard.");
    } catch (e) {
      Object? raw;
      try {
        raw = (await _store.read(_globalKey))?['entries'];
      } on Object {
        return Result.error(ServerFailure("Couldn't load the leaderboard: $e"));
      }
      if (_isTransient(e) && raw is List) {
        final String myId = app_state.prismUser.id;
        return await _visibleResult(
          raw.whereType<Map>().take(_maxEntries).map((item) => _fromStored(item, myId)),
          "Couldn't load the leaderboard: $e",
        );
      }
      if (_isPermissionDenied(e)) {
        try {
          await _store.delete(_globalKey);
        } on Object {}
      }
      return Result.error(ServerFailure("Couldn't load the leaderboard: $e"));
    }
  }

  @override
  Future<Result<List<LeaderboardEntry>>> fetchFriends(
    List<String> _legacyFollowingEmails,
    String currentWeekKey,
  ) async {
    final String ownerAtStart = app_state.prismUser.loggedIn ? app_state.prismUser.id : '';
    final int generationAtStart = _friendGenerations[ownerAtStart] ?? 0;
    try {
      final String myId = ownerAtStart;
      if (!app_state.prismUser.loggedIn || myId.isEmpty) {
        return Result.error(const ServerFailure("Couldn't load your friends' ranks: account is not signed in."));
      }
      final List<String> followedUids = await _firestoreClient
          .queryFromServer<String>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.profileFollowing(myId),
              sourceTag: 'leaderboard.following',
              limit: _maxFollowedUids,
            ),
            (data, docId) => docId,
            timeout: _readTimeout,
          )
          .timeout(_readTimeout)
          .then(_normalizeUids);
      final Map<String, Object?>? boardDoc = followedUids.isEmpty
          ? null
          : await _fetchCurrentBoardDoc(sourceTag: 'leaderboard.friends');
      final List<LeaderboardEntry> publishedEntries = boardDoc == null || boardDoc['weekKey'] != currentWeekKey
          ? const <LeaderboardEntry>[]
          : switch (boardDoc['entries']) {
              final List<Object?> raw =>
                raw
                    .map((Object? row) => _fromBoardEntry(toJsonMap(row), myId))
                    .where((LeaderboardEntry entry) => followedUids.contains(entry.uid))
                    .toList(growable: false),
              _ => const <LeaderboardEntry>[],
            };
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != myId ||
          (_friendGenerations[myId] ?? 0) != generationAtStart) {
        return Result.error(
          const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
        );
      }
      final List<LeaderboardEntry> friends = <LeaderboardEntry>[
        ...publishedEntries.where((LeaderboardEntry e) => !e.isMe),
        if (myId.isNotEmpty) _myEntry(myId),
      ]..sort(_byXpThenUid);
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != myId ||
          (_friendGenerations[myId] ?? 0) != generationAtStart) {
        return Result.error(
          const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
        );
      }
      try {
        await _serializeFriendPersistence(myId, () async {
          if (!_isFriendRequestCurrent(myId, generationAtStart)) return;
          await _store.write('friends-public-v2:$myId', <String, Object?>{
            'cacheVersion': 2,
            'weekKey': currentWeekKey,
            'uids': followedUids,
            'entries': friends.take(_maxEntries).map(_toMap).toList(growable: false),
          });
        });
      } on Object {}
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != myId ||
          (_friendGenerations[myId] ?? 0) != generationAtStart) {
        return Result.error(
          const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
        );
      }
      final Result<List<LeaderboardEntry>> visible = await _visibleResult(
        friends,
        "Couldn't load your friends' ranks.",
      );
      return _isFriendRequestCurrent(myId, generationAtStart)
          ? visible
          : Result.error(const ServerFailure("Couldn't load your friends' ranks: account changed during the request."));
    } catch (e) {
      final String activeUid = ownerAtStart;
      if (activeUid.isEmpty) {
        return Result.error(ServerFailure("Couldn't load your friends' ranks: $e"));
      }
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != activeUid ||
          (_friendGenerations[activeUid] ?? 0) != generationAtStart) {
        return Result.error(
          const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
        );
      }
      Object? raw;
      try {
        raw = await _store.read('friends-public-v2:$activeUid');
      } on Object {
        return Result.error(ServerFailure("Couldn't load your friends' ranks: $e"));
      }
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != activeUid ||
          (_friendGenerations[activeUid] ?? 0) != generationAtStart) {
        return Result.error(
          const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
        );
      }
      if (_isTransient(e) && raw is Map && raw['weekKey'] == currentWeekKey && raw['cacheVersion'] == 2) {
        final Object? rows = raw['entries'];
        if (rows is List) {
          final Result<List<LeaderboardEntry>> visible = await _visibleResult(
            rows.whereType<Map>().take(_maxEntries).map((item) => _fromStored(item, activeUid)),
            "Couldn't load your friends' ranks: $e",
          );
          return _isFriendRequestCurrent(activeUid, generationAtStart)
              ? visible
              : Result.error(
                  const ServerFailure("Couldn't load your friends' ranks: account changed during the request."),
                );
        }
      }
      if (_isPermissionDenied(e)) {
        try {
          await _serializeFriendPersistence(activeUid, () async {
            if (_isFriendRequestCurrent(activeUid, generationAtStart)) {
              await _store.delete('friends-public-v2:$activeUid');
            }
          });
        } on Object {}
      }
      return Result.error(ServerFailure("Couldn't load your friends' ranks: $e"));
    }
  }

  static Future<List<LeaderboardEntry>> _visibleEntries(Iterable<LeaderboardEntry> entries) async {
    if (entries.isEmpty || !app_state.prismUser.loggedIn) return entries.toList(growable: false);
    final String uid = app_state.prismUser.id;
    final UserBlockRepository blocks = getIt<UserBlockRepository>();
    await blocks.loadBlockedCreators();
    if (!app_state.prismUser.loggedIn || app_state.prismUser.id != uid) return const <LeaderboardEntry>[];
    final blocked = blocks.blockedCreators;
    return entries.where((entry) => !blocked.blocks(entry.uid.trim())).toList(growable: false);
  }

  /// An unknown block list hides every row. That is a failed load, not an empty board.
  static Future<Result<List<LeaderboardEntry>>> _visibleResult(
    Iterable<LeaderboardEntry> entries,
    String message,
  ) async {
    final List<LeaderboardEntry> visible = await _visibleEntries(entries);
    final bool unknown =
        visible.isEmpty &&
        entries.isNotEmpty &&
        app_state.prismUser.loggedIn &&
        getIt<UserBlockRepository>().blockedCreators is UnknownBlockedCreators;
    return unknown ? Result.error(ServerFailure(message)) : Result.success(visible);
  }

  static int _byXpThenUid(LeaderboardEntry a, LeaderboardEntry b) {
    final int byXp = b.xp.compareTo(a.xp);
    return byXp != 0 ? byXp : a.uid.compareTo(b.uid);
  }

  static LeaderboardEntry _fromBoardEntry(Map<String, Object?> raw, String myId) {
    final String uid = raw['uid']?.toString() ?? '';
    return LeaderboardEntry(
      uid: uid,
      name: raw['name']?.toString() ?? '',
      username: raw['username']?.toString() ?? '',
      photo: raw['photo']?.toString() ?? '',
      xp: parseIntOr(raw['xp']),
      rank: raw['rank']?.toString() ?? '',
      frameId: _nonEmpty(raw['frame']),
      premium: raw['premium'] == true,
      isMe: uid.isNotEmpty && uid == myId,
    );
  }

  static LeaderboardEntry _myEntry(String myId) {
    final CoinsService coins = CoinsService.instance;
    final PrismUsersV2 me = app_state.prismUser;
    return LeaderboardEntry(
      uid: myId,
      name: me.name,
      username: me.username,
      photo: me.profilePhoto,
      xp: coins.xpNotifier.value.weekXp,
      rank: coins.xpNotifier.value.rank.id,
      frameId: coins.inventoryNotifier.value.frame,
      premium: me.premium,
      isMe: true,
    );
  }

  static String? _nonEmpty(Object? value) {
    final String text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static Future<void> clearForUser(String uid, {DurableJsonStore? store}) async {
    _boardCacheEpoch++;
    _friendGenerations[uid] = (_friendGenerations[uid] ?? 0) + 1;
    final int generation = _friendGenerations[uid]!;
    await _serializeFriendPersistence(uid, () async {
      if ((_friendGenerations[uid] ?? 0) == generation) {
        final DurableJsonStore snapshots = store ?? DurableJsonStore('leaderboard_read_snapshots');
        await snapshots.delete('friends-public-v2:$uid');
        await snapshots.delete('friends:$uid');
      }
    });
  }

  static Future<void> _serializeFriendPersistence(String uid, Future<void> Function() operation) {
    final Future<void> result = (_friendPersistenceTails[uid] ?? Future<void>.value()).then((_) => operation());
    _friendPersistenceTails[uid] = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static bool _isFriendRequestCurrent(String uid, int generation) =>
      app_state.prismUser.loggedIn && app_state.prismUser.id == uid && (_friendGenerations[uid] ?? 0) == generation;

  static Map<String, Object?> _toMap(LeaderboardEntry entry) => <String, Object?>{
    'uid': entry.uid,
    'name': entry.name,
    'username': entry.username,
    'photo': entry.photo,
    'xp': entry.xp,
    'rank': entry.rank,
    'frameId': entry.frameId,
    'premium': entry.premium,
  };

  static LeaderboardEntry _fromStored(Map raw, String myId) => LeaderboardEntry(
    uid: raw['uid']?.toString() ?? '',
    name: raw['name']?.toString() ?? '',
    username: raw['username']?.toString() ?? '',
    photo: raw['photo']?.toString() ?? '',
    xp: parseIntOr(raw['xp']),
    rank: raw['rank']?.toString() ?? '',
    frameId: _nonEmpty(raw['frameId']),
    premium: raw['premium'] == true,
    isMe: raw['uid'] == myId && myId.isNotEmpty,
  );

  static List<String> _normalizeUids(List<String> uids) => uids
      .map((String uid) => uid.trim())
      .where((String uid) => uid.isNotEmpty)
      .toSet()
      .take(_maxFollowedUids)
      .toList(growable: false);

  static bool _isTransient(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'internal',
        'resource-exhausted',
      }.contains(error is FirestoreError ? error.code : null);

  static bool _isPermissionDenied(Object error) => error is FirestoreError && error.code == 'permission-denied';
}
