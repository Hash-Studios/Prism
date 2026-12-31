import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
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
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/drops/data/drop_mapper.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart' show HttpsCallableResult;
import 'package:injectable/injectable.dart';
import 'package:rxdart/rxdart.dart';

typedef _DropSnapshot = ({DropEntity drop, DateTime? fetchedAt});

@LazySingleton(as: DropsRepository)
class DropsRepositoryImpl implements DropsRepository {
  DropsRepositoryImpl(
    this._firestoreClient, {
    @ignoreParam DurableJsonStore? store,
    @ignoreParam Duration readTimeout = _sdkReadTimeout,
    @ignoreParam DateTime Function()? now,
  }) : _store = store ?? DurableJsonStore('drop_read_snapshots'),
       _readTimeout = readTimeout,
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final DurableJsonStore _store;
  final Duration _readTimeout;
  final DateTime Function() _now;
  Future<void> _snapshotTail = Future<void>.value();

  static const Duration _sdkReadTimeout = Duration(seconds: 5);
  static const Duration _endedRevalidationInterval = Duration(days: 1);
  static const String _snapshotKey = 'recent';
  static const int _maxRecentWeeks = 60;
  static const String _liveFailure = "Couldn't load this week's Drop. Check your connection and try again.";
  static const String _weekFailure = "Couldn't load this Drop. Check your connection and try again.";

  /// Fires after each change of the block list, with whether the list was unknown before. Null without a block list.
  Stream<bool>? watchBlockChanges() => getIt.isRegistered<UserBlockRepository>()
      ? getIt<UserBlockRepository>().watchBlockedCreators().distinct().pairwise().map(
          (change) => change.first is UnknownBlockedCreators,
        )
      : null;

  Future<DropEntity?> readCachedLive(DateTime now) async {
    try {
      return await _visibleDrop(_liveFrom(await _readRecent(), now));
    } on Object {
      return null;
    }
  }

  Future<DropEntity?> readCachedByWeekKey(String weekKey) async {
    try {
      return await _visibleDrop((await _readByWeekKey(weekKey))?.drop);
    } on Object {
      return null;
    }
  }

  Future<List<DropEntity>> readCachedPast(Iterable<String> weekKeys) async {
    final Set<String> wanted = weekKeys.toSet();
    if (wanted.isEmpty) return const <DropEntity>[];
    try {
      final List<_DropSnapshot> saved = await _readRecent();
      final BlockedCreators blocked = await _loadBlocks();
      return saved
          .where((snapshot) => wanted.contains(snapshot.drop.weekKey))
          .map((snapshot) => _filterWalls(snapshot.drop, blocked))
          .nonNulls
          .toList(growable: false)
        ..sort((a, b) => b.weekKey.compareTo(a.weekKey));
    } on Object {
      return const <DropEntity>[];
    }
  }

  Future<Set<String>> cachedWeeksNeedingRefresh() async {
    final DateTime now = _now();
    try {
      return {
        for (final _DropSnapshot snapshot in await _readRecent())
          if (!_isFreshEnded(snapshot, now)) snapshot.drop.weekKey,
      };
    } on Object {
      return <String>{};
    }
  }

  static bool _isFreshEnded(_DropSnapshot snapshot, DateTime now) {
    final DateTime? fetchedAt = snapshot.fetchedAt;
    // Live reads can miss the final collectors count. Ended Drops still get renamed.
    return fetchedAt != null &&
        !fetchedAt.isBefore(snapshot.drop.endsAt) &&
        !fetchedAt.isAfter(now) &&
        now.difference(fetchedAt) < _endedRevalidationInterval;
  }

  static DropEntity? _liveFrom(List<_DropSnapshot> saved, DateTime now) =>
      saved.where((snapshot) => snapshot.drop.isLiveAt(now)).firstOrNull?.drop;

  Future<_DropSnapshot?> _readByWeekKey(String weekKey) async =>
      (await _readRecent()).where((snapshot) => snapshot.drop.weekKey == weekKey).firstOrNull;

  static Future<BlockedCreators> _loadBlocks() async {
    if (!app_state.prismUser.loggedIn) return KnownBlockedCreators(const <String>[]);
    final String uid = app_state.prismUser.id;
    final UserBlockRepository blocks = getIt<UserBlockRepository>();
    await blocks.loadBlockedCreators();
    if (!app_state.prismUser.loggedIn || app_state.prismUser.id != uid) return const UnknownBlockedCreators();
    return blocks.blockedCreators;
  }

  static Future<DropEntity?> _visibleDrop(DropEntity? drop) async =>
      drop == null ? null : _filterWalls(drop, await _loadBlocks());

  /// An unknown block list hides the Drop. That is a failed load, not the answer that there is no Drop.
  static Future<Result<DropEntity?>> _visibleResult(DropEntity? drop, String message) async {
    if (drop == null) return Result.success(null);
    final BlockedCreators blocked = await _loadBlocks();
    return blocked is KnownBlockedCreators
        ? Result.success(_filterWalls(drop, blocked))
        : Result.error(ServerFailure(message));
  }

  static DropEntity? _filterWalls(DropEntity drop, BlockedCreators blocked) {
    if (blocked is! KnownBlockedCreators) return null;
    if (blocked.uids.isEmpty) return drop;
    final List<DropWall> walls = drop.walls.where((wall) => !blocked.blocks(wall.creatorUid)).toList(growable: false);
    if (walls.length == drop.walls.length) return drop;
    return walls.isEmpty ? null : _copyDrop(drop, walls: walls);
  }

  @override
  Future<Result<DropEntity?>> fetchLive(DateTime now) async {
    final DateTime readStartedAt = _now();
    try {
      final List<DropEntity?> rows = await _firestoreClient
          .queryFromServer<DropEntity?>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.drops,
              sourceTag: 'drops.live',
              filters: <FirestoreFilter>[
                FirestoreFilter(
                  field: 'endsAt',
                  op: FirestoreFilterOp.isGreaterThan,
                  value: now.millisecondsSinceEpoch,
                ),
              ],
              orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'endsAt')],
              limit: 1,
            ),
            (data, docId) => dropFromMap(data, docId),
            timeout: _readTimeout,
          )
          .timeout(_readTimeout);
      final DropEntity? drop = rows.nonNulls.firstOrNull;
      final DropEntity? live = drop != null && drop.isLiveAt(now) ? drop : null;
      try {
        await _rememberLive(drop, now, readStartedAt);
      } on Object {}
      return await _visibleResult(live, _liveFailure);
    } catch (error, stackTrace) {
      logger.e('[DropsRepository] fetchLive failed', error: error, stackTrace: stackTrace);
      try {
        if (_isTransient(error)) {
          final DropEntity? saved = await readCachedLive(now);
          if (saved != null) return Result.success(saved);
        }
      } on Object {}
      if (_isPermissionDenied(error)) {
        try {
          await _store.delete(_snapshotKey);
        } on Object {}
      }
      return Result.error(const ServerFailure(_liveFailure));
    }
  }

  @override
  Future<Result<DropEntity?>> fetchByWeekKey(String weekKey, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      try {
        final _DropSnapshot? cached = await _readByWeekKey(weekKey);
        if (cached != null && _isFreshEnded(cached, _now())) {
          return await _visibleResult(cached.drop, _weekFailure);
        }
      } on Object {
        // A snapshot read failure must not prevent the server read.
      }
    }
    final DateTime readStartedAt = _now();
    try {
      final DropEntity? drop = await _firestoreClient
          .getFromServer<DropEntity?>(
            FirebaseCollections.drops,
            weekKey,
            (data, docId) => dropFromMap(data, docId),
            sourceTag: 'drops.byWeek',
            timeout: _readTimeout,
          )
          .timeout(_readTimeout);
      try {
        await _remember(drop, weekKey, readStartedAt);
      } on Object {}
      return await _visibleResult(drop, _weekFailure);
    } catch (error, stackTrace) {
      logger.e('[DropsRepository] fetchByWeekKey failed', error: error, stackTrace: stackTrace);
      try {
        if (_isTransient(error)) {
          final _DropSnapshot? cached = await _readByWeekKey(weekKey);
          if (cached != null) return await _visibleResult(cached.drop, _weekFailure);
        }
      } on Object {}
      if (_isPermissionDenied(error)) {
        try {
          await _remember(null, weekKey, readStartedAt);
        } on Object {}
      }
      return Result.error(const ServerFailure(_weekFailure));
    }
  }

  @override
  Future<Result<String>> rename(String weekKey, String title) async {
    try {
      final HttpsCallableResult<Object?> response = await appFunctions.httpsCallable('setDropTitle').call<Object?>(
        <String, Object?>{'weekKey': weekKey, 'title': title},
      );
      final Object? payload = response.data;
      final Object? saved = payload is Map ? payload['title'] : null;
      final String savedTitle = saved is String ? saved : title;
      try {
        await _rememberTitle(weekKey, savedTitle);
      } on Object catch (error, stackTrace) {
        logger.w(
          'Unable to update renamed Drop snapshot',
          tag: 'DropsRepository',
          error: error,
          stackTrace: stackTrace,
        );
      }
      return Result.success(savedTitle);
    } catch (error, stackTrace) {
      logger.e('[DropsRepository] rename failed', error: error, stackTrace: stackTrace);
      return Result.error(const ServerFailure("Couldn't rename the Drop."));
    }
  }

  Future<void> _rememberTitle(String weekKey, String title) => _serializeSnapshot(() async {
    final List<_DropSnapshot> recent = await _readRecent();
    final int index = recent.indexWhere((snapshot) => snapshot.drop.weekKey == weekKey);
    if (index < 0) return;
    final _DropSnapshot snapshot = recent[index];
    recent[index] = (drop: _copyDrop(snapshot.drop, title: title), fetchedAt: snapshot.fetchedAt);
    await _writeRecent(recent);
  });

  static DropEntity _copyDrop(DropEntity drop, {String? title, List<DropWall>? walls}) => DropEntity(
    weekKey: drop.weekKey,
    title: title ?? drop.title,
    startsAt: drop.startsAt,
    endsAt: drop.endsAt,
    priceWall: drop.priceWall,
    pricePack: drop.pricePack,
    count: drop.count,
    walls: walls ?? drop.walls,
    collectors: drop.collectors,
  );

  Future<void> _remember(DropEntity? drop, String weekKey, DateTime fetchedAt) => _serializeSnapshot(() async {
    final List<_DropSnapshot> recent = await _readRecent()
      ..removeWhere((item) => item.drop.weekKey == weekKey);
    if (drop != null) recent.insert(0, (drop: drop, fetchedAt: fetchedAt));
    await _writeRecent(recent);
  });

  Future<void> _rememberLive(DropEntity? drop, DateTime now, DateTime fetchedAt) => _serializeSnapshot(() async {
    final List<_DropSnapshot> recent = await _readRecent()
      ..removeWhere((item) => item.drop.endsAt.isAfter(now) || item.drop.weekKey == drop?.weekKey);
    if (drop != null) recent.insert(0, (drop: drop, fetchedAt: fetchedAt));
    await _writeRecent(recent);
  });

  Future<void> _writeRecent(List<_DropSnapshot> recent) => _store.write(_snapshotKey, <String, Object?>{
    'drops': recent.take(_maxRecentWeeks).map((snapshot) => _toMap(snapshot.drop, snapshot.fetchedAt)).toList(),
  });

  Future<void> _serializeSnapshot(Future<void> Function() operation) {
    final Future<void> result = _snapshotTail.then((_) => operation());
    _snapshotTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<List<_DropSnapshot>> _readRecent() async {
    final Object? raw = (await _store.read(_snapshotKey))?['drops'];
    if (raw is! List) return <_DropSnapshot>[];
    final List<_DropSnapshot> recent = <_DropSnapshot>[];
    for (final Object? item in raw) {
      if (item is! Map) continue;
      try {
        final Map<String, Object?> row = Map<String, Object?>.from(item);
        final Object? weekKey = row['weekKey'];
        if (weekKey is! String) continue;
        final DropEntity? drop = dropFromMap(row, weekKey);
        if (drop == null) continue;
        final Object? timestamp = row['fetchedAtMs'];
        recent.add((
          drop: drop,
          fetchedAt: timestamp is int ? DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true) : null,
        ));
      } on Object {
        continue;
      }
      if (recent.length == _maxRecentWeeks) break;
    }
    return recent;
  }

  static Map<String, Object?> _toMap(DropEntity drop, DateTime? fetchedAt) => <String, Object?>{
    'fetchedAtMs': fetchedAt?.millisecondsSinceEpoch,
    'weekKey': drop.weekKey,
    'title': drop.title,
    'startsAt': drop.startsAt.millisecondsSinceEpoch,
    'endsAt': drop.endsAt.millisecondsSinceEpoch,
    'priceWall': drop.priceWall,
    'pricePack': drop.pricePack,
    'count': drop.count,
    'collectors': drop.collectors,
    'walls': drop.walls
        .map(
          (DropWall wall) => <String, Object?>{
            'id': wall.id,
            'title': wall.title,
            'thumb': wall.thumb,
            'resolution': wall.resolution,
            'by': wall.by,
            'seriesId': wall.seriesId,
            'creatorUid': wall.creatorUid,
          },
        )
        .toList(growable: false),
  };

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
