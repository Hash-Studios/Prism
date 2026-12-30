import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/creator_stats/domain/creator_stats.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: CreatorStatsRepository)
class CreatorStatsRepositoryImpl implements CreatorStatsRepository {
  CreatorStatsRepositoryImpl() : _call = _callable, _clock = DateTime.now, _store = DurableJsonStore('creator_stats');

  @visibleForTesting
  CreatorStatsRepositoryImpl.withCaller(
    Future<Object?> Function() call, {
    DateTime Function()? clock,
    DurableJsonStore? store,
  }) : _call = ((Map<String, Object?> _) => call()),
       _clock = clock ?? DateTime.now,
       _store = store;

  @visibleForTesting
  CreatorStatsRepositoryImpl.withRequestCaller(this._call, {DateTime Function()? clock, DurableJsonStore? store})
    : _clock = clock ?? DateTime.now,
      _store = store;

  /// Matches the server-side 5-minute snapshot cache (`CACHE_MS = 5 * 60000`).
  static const Duration cacheTtl = Duration(minutes: 5);

  /// Default page size for compact v2 requests (`limit: 30` saves ~85% bytes for large creator catalogs).
  static const int defaultPageLimit = 30;

  final Future<Object?> Function(Map<String, Object?> request) _call;
  final DateTime Function() _clock;
  final DurableJsonStore? _store;
  final Map<String, _CachedCreatorStats> _cache = <String, _CachedCreatorStats>{};
  final Map<String, Future<CreatorStats>> _inFlight = <String, Future<CreatorStats>>{};
  bool _serverSupportsV2 = true;
  bool _serverSupportsIfAsOf = true;

  static Future<Object?> _callable(Map<String, Object?> request) async =>
      (await appFunctions.httpsCallable('getCreatorStats').call<Object?>(request)).data;

  String get _viewerUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  static String _diskKey(String uid) => 'v2::$uid';

  @override
  Future<CreatorStats> fetch({bool forceRefresh = false, String? cursor, int limit = defaultPageLimit}) async {
    final String uid = _viewerUid;
    if (cursor != null) {
      return _fetchCursorPage(cursor: cursor, limit: limit);
    }

    final DateTime now = _clock();
    final _CachedCreatorStats? memCached = _cache[uid];
    if (!forceRefresh && memCached != null && now.difference(memCached.cachedAt) <= cacheTtl) {
      return memCached.stats;
    }

    // Cold memory: hydrate from DurableJsonStore for instant offline-first SWR rendering.
    if (!forceRefresh && memCached == null && _store != null && uid.isNotEmpty) {
      final _CachedCreatorStats? diskCached = await _readDiskSnapshot(uid);
      if (diskCached != null && _viewerUid == uid) {
        _cache[uid] = diskCached;
        if (now.difference(diskCached.cachedAt) <= cacheTtl) {
          return diskCached.stats;
        }
        // Stale disk snapshot: return immediately and revalidate in the background via ifAsOf.
        unawaited(_startRevalidation(uid: uid, prior: diskCached, limit: limit).then<void>((_) {}, onError: (_) {}));
        return diskCached.stats;
      }
    }

    final Future<CreatorStats>? existing = _inFlight[uid];
    if (existing != null) return existing;

    return _startRevalidation(uid: uid, prior: memCached, limit: limit, allowStaleFallback: !forceRefresh);
  }

  /// Fetches the next wall page using the cached snapshot's [CreatorStats.nextCursor], merges it into the cached
  /// snapshot, and persists the combined snapshot. Returns null when no next page is available.
  Future<CreatorStats?> fetchMore({int limit = defaultPageLimit}) async {
    final String uid = _viewerUid;
    final _CachedCreatorStats? current = _cache[uid];
    final String? cursor = current?.stats.nextCursor;
    if (current == null || cursor == null || cursor.isEmpty) return null;

    final CreatorStats nextPage = await _fetchCursorPage(cursor: cursor, limit: limit);
    final CreatorStats merged = _mergePage(current.stats, nextPage);
    if (_viewerUid == uid) {
      final DateTime now = _clock();
      final Map<String, Object?> serialized = _serializeV2Snapshot(merged);
      _cache[uid] = _CachedCreatorStats(stats: merged, cachedAt: now, rawPayload: serialized);
      await _persistSnapshot(uid, serialized, now);
    }
    return merged;
  }

  Future<CreatorStats> _startRevalidation({
    required String uid,
    required _CachedCreatorStats? prior,
    required int limit,
    bool allowStaleFallback = false,
  }) {
    final Future<CreatorStats>? existing = _inFlight[uid];
    if (existing != null) return existing;

    late final Future<CreatorStats> request;
    request = _fetchRemote(uid: uid, prior: prior, limit: limit, allowStaleFallback: allowStaleFallback).whenComplete(
      () {
        if (identical(_inFlight[uid], request)) {
          _inFlight.remove(uid);
        }
      },
    );
    _inFlight[uid] = request;
    return request;
  }

  Future<CreatorStats> _fetchCursorPage({required String cursor, required int limit}) async {
    final Object? raw = await _callWithCompat(limit: limit, cursor: cursor);
    return parseCreatorStats(raw);
  }

  Future<CreatorStats> _fetchRemote({
    required String uid,
    required _CachedCreatorStats? prior,
    required int limit,
    required bool allowStaleFallback,
  }) async {
    final String? ifAsOf = prior?.stats.asOf.toUtc().toIso8601String();
    try {
      final Object? raw = await _callWithCompat(limit: limit, ifAsOf: ifAsOf);
      final DateTime now = _clock();

      if (prior != null && _isNotModifiedResponse(raw, expectedAsOf: prior.stats.asOf)) {
        if (_viewerUid == uid) {
          _cache[uid] = _CachedCreatorStats(stats: prior.stats, cachedAt: now, rawPayload: prior.rawPayload);
          await _persistSnapshot(uid, prior.rawPayload, now);
        }
        return prior.stats;
      }

      final CreatorStats stats = parseCreatorStats(raw);
      final Map<String, Object?> payloadToPersist = _normalizePersistablePayload(raw, stats);
      if (_viewerUid == uid) {
        _cache[uid] = _CachedCreatorStats(stats: stats, cachedAt: now, rawPayload: payloadToPersist);
        await _persistSnapshot(uid, payloadToPersist, now);
      }
      return stats;
    } catch (_) {
      if (allowStaleFallback && _store != null && prior != null && _viewerUid == uid) {
        return prior.stats;
      }
      rethrow;
    }
  }

  Future<Object?> _callWithCompat({required int limit, String? cursor, String? ifAsOf}) async {
    if (!_serverSupportsV2) {
      return _call(const <String, Object?>{});
    }

    final bool sendIfAsOf = ifAsOf != null && cursor == null && _serverSupportsIfAsOf;
    final Map<String, Object?> v2Request = <String, Object?>{
      'schemaVersion': 2,
      'limit': limit,
      if (cursor != null) 'cursor': cursor,
      if (sendIfAsOf) 'ifAsOf': ifAsOf,
    };

    try {
      return await _call(v2Request);
    } on FirebaseFunctionsException catch (error) {
      if (error.code != 'invalid-argument') rethrow;

      // Older v2 servers (PR #949 before ifAsOf) reject `ifAsOf` with invalid-argument: retry v2 without it.
      if (sendIfAsOf) {
        _serverSupportsIfAsOf = false;
        try {
          return await _call(<String, Object?>{'schemaVersion': 2, 'limit': limit});
        } on FirebaseFunctionsException catch (v2Error) {
          if (v2Error.code != 'invalid-argument') rethrow;
          _serverSupportsV2 = false;
          return _call(const <String, Object?>{});
        }
      }

      // Older v1-only servers reject `schemaVersion: 2` with invalid-argument: fall back to legacy `{}`.
      if (cursor != null) rethrow;
      _serverSupportsV2 = false;
      return _call(const <String, Object?>{});
    }
  }

  Future<_CachedCreatorStats?> _readDiskSnapshot(String uid) async {
    final DurableJsonStore? store = _store;
    if (store == null || uid.isEmpty) return null;
    try {
      final Map<String, Object?>? record = await store.read(_diskKey(uid));
      if (record == null) return null;
      final Object? cachedAtRaw = record['cachedAt'];
      final Object? payload = record['payload'];
      if (cachedAtRaw is! String || payload is! Map) return null;
      final DateTime cachedAt = DateTime.parse(cachedAtRaw).toUtc();
      final CreatorStats stats = parseCreatorStats(payload);
      return _CachedCreatorStats(stats: stats, cachedAt: cachedAt, rawPayload: _cloneJsonMap(payload));
    } catch (error) {
      logger.w('Could not read cached creator stats snapshot: $error', tag: 'CreatorStats');
      return null;
    }
  }

  Future<void> _persistSnapshot(String uid, Map<String, Object?> rawPayload, DateTime cachedAt) async {
    final DurableJsonStore? store = _store;
    if (store == null || uid.isEmpty) return;
    try {
      await store.write(_diskKey(uid), <String, Object?>{
        'cachedAt': cachedAt.toUtc().toIso8601String(),
        'payload': rawPayload,
      });
    } catch (error) {
      logger.w('Could not persist creator stats snapshot: $error', tag: 'CreatorStats');
    }
  }

  @visibleForTesting
  void clearCache() {
    _cache.clear();
    _serverSupportsV2 = true;
    _serverSupportsIfAsOf = true;
  }
}

class _CachedCreatorStats {
  const _CachedCreatorStats({required this.stats, required this.cachedAt, required this.rawPayload});

  final CreatorStats stats;
  final DateTime cachedAt;
  final Map<String, Object?> rawPayload;
}

bool _isNotModifiedResponse(Object? value, {required DateTime expectedAsOf}) {
  if (value is! Map) return false;
  if (value['notModified'] != true) return false;
  final Object? schemaVersion = value['schemaVersion'];
  if (schemaVersion != 2 && schemaVersion != 1) return false;
  final Object? rawAsOf = value['asOf'];
  if (rawAsOf is! String) return false;
  try {
    return DateTime.parse(rawAsOf).toUtc() == expectedAsOf.toUtc();
  } on FormatException {
    return false;
  }
}

CreatorStats _mergePage(CreatorStats base, CreatorStats next) {
  final Set<String> seenWallIds = <String>{for (final WallStats wall in base.walls) wall.wallId};
  final List<WallStats> combinedWalls = <WallStats>[
    ...base.walls,
    for (final WallStats wall in next.walls)
      if (seenWallIds.add(wall.wallId)) wall,
  ];
  return CreatorStats(
    generatedAt: next.generatedAt,
    asOf: next.asOf,
    approvedWallCount: next.approvedWallCount,
    totals: next.totals,
    coverage: next.coverage,
    weeks: next.weeks,
    walls: List<WallStats>.unmodifiable(combinedWalls),
    tips: CreatorTips(
      count: next.tips.count,
      coins: next.tips.coins,
      weeks: next.tips.weeks,
      walls: <String, TipTally>{...base.tips.walls, ...next.tips.walls},
    ),
    sales: CreatorTips(
      count: next.sales.count,
      coins: next.sales.coins,
      weeks: next.sales.weeks,
      walls: <String, TipTally>{...base.sales.walls, ...next.sales.walls},
    ),
    nextCursor: next.nextCursor,
  );
}

Map<String, Object?> _normalizePersistablePayload(Object? raw, CreatorStats stats) {
  if (raw is Map && raw['schemaVersion'] == 2) {
    return _cloneJsonMap(raw);
  }
  return _serializeV2Snapshot(stats);
}

Map<String, Object?> _serializeV2Snapshot(CreatorStats stats) {
  List<int?> tuple(Map<StatsMetric, int?> counts) => <int?>[for (final StatsMetric m in StatsMetric.values) counts[m]];
  Map<String, Object?> serializeTips(CreatorTips tips) => <String, Object?>{
    'count': tips.count,
    'coins': tips.coins,
    'weeks': <List<int>>[
      if (tips.weeks.length == stats.weeks.length)
        for (final TipWeek w in tips.weeks) <int>[w.count, w.coins]
      else
        for (int i = 0; i < stats.weeks.length; i++) const <int>[0, 0],
    ],
    'walls': <List<Object>>[
      for (final MapEntry<String, TipTally> entry in tips.walls.entries)
        <Object>[entry.key, entry.value.count, entry.value.coins],
    ],
  };

  return <String, Object?>{
    'schemaVersion': 2,
    'timezone': 'UTC',
    'generatedAt': stats.generatedAt.toUtc().toIso8601String(),
    'asOf': stats.asOf.toUtc().toIso8601String(),
    'metricOrder': <String>[for (final StatsMetric m in StatsMetric.values) m.name],
    'weekIds': <String>[for (final StatsWeek w in stats.weeks) w.week],
    'weekStarts': <String>[for (final StatsWeek w in stats.weeks) w.start.toUtc().toIso8601String()],
    'approvedWallCount': stats.approvedWallCount,
    'totals': tuple(stats.totals),
    'coverage': <String, Object?>{
      for (final StatsMetric m in StatsMetric.values)
        m.name: <String, Object?>{
          'weeklyFrom': stats.coverage[m]?.weeklyFrom?.toUtc().toIso8601String(),
          'totalBasis': stats.coverage[m]!.totalBasis,
          'totalFrom': stats.coverage[m]?.totalFrom?.toUtc().toIso8601String(),
        },
    },
    'weeks': <List<int?>>[for (final StatsWeek w in stats.weeks) tuple(w.metrics)],
    'walls': <Map<String, Object?>>[
      for (final WallStats wall in stats.walls)
        <String, Object?>{
          'wallId': wall.wallId,
          'title': wall.title,
          'thumbnailUrl': wall.thumbnailUrl,
          'totals': tuple(wall.totals),
          'weeks': <List<int?>>[for (final StatsWeek w in wall.weeks) tuple(w.metrics)],
        },
    ],
    'nextCursor': stats.nextCursor,
    'tips': serializeTips(stats.tips),
    'sales': serializeTips(stats.sales),
  };
}

Map<String, Object?> _cloneJsonMap(Map<Object?, Object?> map) => <String, Object?>{
  for (final MapEntry<Object?, Object?> entry in map.entries) entry.key.toString(): _cloneJsonValue(entry.value),
};

Object? _cloneJsonValue(Object? value) {
  if (value == null || value is String || value is num || value is bool) return value;
  if (value is List) {
    return List<Object?>.generate(value.length, (int i) => _cloneJsonValue(value[i]), growable: false);
  }
  if (value is Map) return _cloneJsonMap(value);
  return value;
}

T _read<T>(Object? value) {
  if (value is T) return value;
  throw const FormatException('Malformed creator stats');
}

Map<String, Object?> _map(Object? value) {
  final map = _read<Map<Object?, Object?>>(value);
  if (map.keys.any((key) => key is! String)) throw const FormatException('Invalid stats keys');
  return map.map((key, value) => MapEntry(key! as String, value));
}

DateTime _date(Object? value) => DateTime.parse(_read<String>(value)).toUtc();

Map<StatsMetric, int?> _counts(Object? value) {
  final map = _map(value);
  if (StatsMetric.values.any((metric) => !map.containsKey(metric.name))) {
    throw const FormatException('Missing stats metric');
  }
  return {
    for (final metric in StatsMetric.values)
      metric: switch (map[metric.name]) {
        null => null,
        final int count when count >= 0 => count,
        _ => throw const FormatException('Invalid stats count'),
      },
  };
}

List<StatsMetric> _metricOrder(Object? value) {
  final List<Object?> raw = _read<List<Object?>>(value);
  if (raw.length != StatsMetric.values.length) {
    throw const FormatException('Invalid metric order');
  }
  final Map<String, StatsMetric> byName = <String, StatsMetric>{
    for (final StatsMetric metric in StatsMetric.values) metric.name: metric,
  };
  final List<StatsMetric> order = <StatsMetric>[];
  final Set<StatsMetric> seen = <StatsMetric>{};
  for (final Object? entry in raw) {
    final StatsMetric? metric = entry is String ? byName[entry] : null;
    if (metric == null || !seen.add(metric)) {
      throw const FormatException('Invalid metric order');
    }
    order.add(metric);
  }
  return order;
}

Map<StatsMetric, int?> _tupleCounts(Object? value, List<StatsMetric> order) {
  final List<Object?> tuple = _read<List<Object?>>(value);
  if (tuple.length != order.length) {
    throw const FormatException('Invalid metric tuple');
  }
  return <StatsMetric, int?>{
    for (int i = 0; i < order.length; i++)
      order[i]: switch (tuple[i]) {
        null => null,
        final int count when count >= 0 => count,
        _ => throw const FormatException('Invalid stats count'),
      },
  };
}

List<StatsWeek> _weeks(Object? value) {
  final weeks = _read<List<Object?>>(value)
      .map((value) {
        final m = _map(value);
        return StatsWeek(
          week: _read<String>(m['week']),
          start: _date(m['start']),
          endExclusive: _date(m['endExclusive']),
          metrics: _counts(m['metrics']),
        );
      })
      .toList(growable: false);
  _validateUtcWeeks(weeks);
  return weeks;
}

List<({String week, DateTime start, DateTime endExclusive})> _v2WeekHeaders(Object? idsRaw, Object? startsRaw) {
  final List<Object?> ids = _read<List<Object?>>(idsRaw);
  final List<Object?> starts = _read<List<Object?>>(startsRaw);
  if (ids.length != 8 || starts.length != 8) {
    throw const FormatException('Expected eight weeks');
  }
  final List<({String week, DateTime start, DateTime endExclusive})> headers =
      List<({String week, DateTime start, DateTime endExclusive})>.generate(8, (int i) {
        final DateTime start = _date(starts[i]);
        return (week: _read<String>(ids[i]), start: start, endExclusive: start.add(const Duration(days: 7)));
      }, growable: false);
  for (int i = 0; i < headers.length; i++) {
    final ({String week, DateTime start, DateTime endExclusive}) w = headers[i];
    if (w.start.weekday != DateTime.monday ||
        w.start.hour != 0 ||
        w.start.minute != 0 ||
        w.start.second != 0 ||
        w.start.millisecond != 0 ||
        w.start.microsecond != 0 ||
        w.week != _isoWeek(w.start) ||
        (i > 0 && headers[i - 1].endExclusive != w.start)) {
      throw const FormatException('Invalid UTC weeks');
    }
  }
  return headers;
}

List<StatsWeek> _v2Weeks(
  Object? tuplesRaw,
  List<({String week, DateTime start, DateTime endExclusive})> headers,
  List<StatsMetric> order,
) {
  final List<Object?> tuples = _read<List<Object?>>(tuplesRaw);
  if (tuples.length != headers.length) {
    throw const FormatException('Expected eight weeks');
  }
  return List<StatsWeek>.generate(
    headers.length,
    (int i) => StatsWeek(
      week: headers[i].week,
      start: headers[i].start,
      endExclusive: headers[i].endExclusive,
      metrics: _tupleCounts(tuples[i], order),
    ),
    growable: false,
  );
}

void _validateUtcWeeks(List<StatsWeek> weeks) {
  if (weeks.length != 8) throw const FormatException('Expected eight weeks');
  for (var i = 0; i < weeks.length; i++) {
    final w = weeks[i];
    if (w.start.weekday != DateTime.monday ||
        w.start.hour != 0 ||
        w.start.minute != 0 ||
        w.start.second != 0 ||
        w.start.millisecond != 0 ||
        w.start.microsecond != 0 ||
        w.week != _isoWeek(w.start) ||
        w.endExclusive.difference(w.start) != const Duration(days: 7) ||
        (i > 0 && weeks[i - 1].endExclusive != w.start)) {
      throw const FormatException('Invalid UTC weeks');
    }
  }
}

String _isoWeek(DateTime monday) {
  final thursday = monday.add(const Duration(days: 3));
  final first = DateTime.utc(thursday.year, 1, 4);
  final firstMonday = first.subtract(Duration(days: first.weekday - 1));
  final number = monday.difference(firstMonday).inDays ~/ 7 + 1;
  return '${thursday.year}-W${number.toString().padLeft(2, '0')}';
}

int _count(Object? value) => switch (value) {
  final int count when count >= 0 => count,
  _ => throw const FormatException('Invalid tip count'),
};

Map<StatsMetric, StatsCoverage> _coverage(Object? value) {
  final Map<String, Object?> coverage = _map(value);
  return <StatsMetric, StatsCoverage>{
    for (final StatsMetric metric in StatsMetric.values)
      metric: (() {
        final Map<String, Object?> c = _map(coverage[metric.name]);
        if (!const <String>{'recordedLifetime', 'currentMembership', 'since'}.contains(c['totalBasis'])) {
          throw const FormatException('Invalid coverage basis');
        }
        return StatsCoverage(
          weeklyFrom: c['weeklyFrom'] == null ? null : _date(c['weeklyFrom']),
          totalBasis: _read<String>(c['totalBasis']),
          totalFrom: c['totalFrom'] == null ? null : _date(c['totalFrom']),
        );
      })(),
  };
}

/// Servers older than tips send no `tips`; that reads as no tips.
CreatorTips _tips(Object? value, List<StatsWeek> weeks) {
  if (value == null) return CreatorTips.empty;
  final m = _map(value);
  final tipWeeks = _read<List<Object?>>(m['weeks'])
      .map((value) {
        final w = _map(value);
        return TipWeek(
          week: _read<String>(w['week']),
          start: _date(w['start']),
          count: _count(w['count']),
          coins: _count(w['coins']),
        );
      })
      .toList(growable: false);
  if (tipWeeks.length != weeks.length ||
      [for (var i = 0; i < weeks.length; i++) tipWeeks[i].week == weeks[i].week].contains(false)) {
    throw const FormatException('Mismatched tip weeks');
  }
  return CreatorTips(
    count: _count(m['count']),
    coins: _count(m['coins']),
    weeks: tipWeeks,
    walls: {
      for (final value in _read<List<Object?>>(m['walls']))
        _read<String>(_map(value)['wallId']): TipTally(
          count: _count(_map(value)['count']),
          coins: _count(_map(value)['coins']),
        ),
    },
  );
}

CreatorTips _tipsV2(Object? value, List<({String week, DateTime start, DateTime endExclusive})> headers) {
  if (value == null) return CreatorTips.empty;
  final Map<String, Object?> m = _map(value);
  final List<Object?> rawWeeks = _read<List<Object?>>(m['weeks']);
  if (rawWeeks.length != headers.length) {
    throw const FormatException('Mismatched tip weeks');
  }
  final List<TipWeek> tipWeeks = List<TipWeek>.generate(headers.length, (int i) {
    final List<Object?> pair = _read<List<Object?>>(rawWeeks[i]);
    if (pair.length != 2) throw const FormatException('Malformed tip week tuple');
    return TipWeek(week: headers[i].week, start: headers[i].start, count: _count(pair[0]), coins: _count(pair[1]));
  }, growable: false);

  final Map<String, TipTally> walls = <String, TipTally>{};
  for (final Object? entry in _read<List<Object?>>(m['walls'])) {
    final List<Object?> triple = _read<List<Object?>>(entry);
    if (triple.length != 3) throw const FormatException('Malformed tip wall tuple');
    walls[_read<String>(triple[0])] = TipTally(count: _count(triple[1]), coins: _count(triple[2]));
  }

  return CreatorTips(count: _count(m['count']), coins: _count(m['coins']), weeks: tipWeeks, walls: walls);
}

CreatorStats parseCreatorStats(Object? value) {
  final m = _map(value);
  if (m['timezone'] != 'UTC') throw const FormatException('Unsupported creator stats');
  final Object? schemaVersion = m['schemaVersion'];
  if (schemaVersion == 2) return _parseCreatorStatsV2(m);
  if (schemaVersion == 1) return _parseCreatorStatsV1(m);
  throw const FormatException('Unsupported creator stats');
}

CreatorStats _parseCreatorStatsV1(Map<String, Object?> m) {
  final weeks = _weeks(m['weeks']);
  final walls = _read<List<Object?>>(m['walls'])
      .map((value) {
        final w = _map(value);
        final history = _weeks(w['weeks']);
        for (var i = 0; i < 8; i++) {
          if (history[i].week != weeks[i].week ||
              history[i].start != weeks[i].start ||
              history[i].endExclusive != weeks[i].endExclusive) {
            throw const FormatException('Mismatched wall weeks');
          }
        }
        return WallStats(
          wallId: _read<String>(w['wallId']),
          title: _read<String>(w['title']),
          thumbnailUrl: _read<String>(w['thumbnailUrl']),
          totals: _counts(w['totals']),
          weeks: history,
        );
      })
      .toList(growable: false);
  if (m['approvedWallCount'] != walls.length || walls.map((w) => w.wallId).toSet().length != walls.length) {
    throw const FormatException('Incomplete creator walls');
  }
  final asOf = _date(m['asOf']);
  if (asOf.isBefore(weeks.last.start) || !asOf.isBefore(weeks.last.endExclusive)) {
    throw const FormatException('Invalid current week');
  }
  return CreatorStats(
    generatedAt: _date(m['generatedAt']),
    asOf: asOf,
    approvedWallCount: _read<int>(m['approvedWallCount']),
    totals: _counts(m['totals']),
    coverage: _coverage(m['coverage']),
    weeks: weeks,
    walls: walls,
    tips: _tips(m['tips'], weeks),
    sales: _tips(m['sales'], weeks),
  );
}

CreatorStats _parseCreatorStatsV2(Map<String, Object?> m) {
  final List<StatsMetric> order = _metricOrder(m['metricOrder']);
  final List<({String week, DateTime start, DateTime endExclusive})> headers = _v2WeekHeaders(
    m['weekIds'],
    m['weekStarts'],
  );
  final List<StatsWeek> weeks = _v2Weeks(m['weeks'], headers, order);
  final List<WallStats> walls = _read<List<Object?>>(m['walls'])
      .map((Object? value) {
        final Map<String, Object?> w = _map(value);
        return WallStats(
          wallId: _read<String>(w['wallId']),
          title: _read<String>(w['title']),
          thumbnailUrl: _read<String>(w['thumbnailUrl']),
          totals: _tupleCounts(w['totals'], order),
          weeks: _v2Weeks(w['weeks'], headers, order),
        );
      })
      .toList(growable: false);

  final int approvedWallCount = _read<int>(m['approvedWallCount']);
  if (approvedWallCount < 0 ||
      walls.length > approvedWallCount ||
      walls.map((WallStats w) => w.wallId).toSet().length != walls.length) {
    throw const FormatException('Incomplete creator walls');
  }

  final Object? rawCursor = m['nextCursor'];
  if (rawCursor != null && (rawCursor is! String || rawCursor.isEmpty)) {
    throw const FormatException('Invalid nextCursor');
  }

  final DateTime asOf = _date(m['asOf']);
  if (asOf.isBefore(weeks.last.start) || !asOf.isBefore(weeks.last.endExclusive)) {
    throw const FormatException('Invalid current week');
  }

  return CreatorStats(
    generatedAt: _date(m['generatedAt']),
    asOf: asOf,
    approvedWallCount: approvedWallCount,
    totals: _tupleCounts(m['totals'], order),
    coverage: _coverage(m['coverage']),
    weeks: weeks,
    walls: walls,
    tips: _tipsV2(m['tips'], headers),
    sales: _tipsV2(m['sales'], headers),
    nextCursor: rawCursor as String?,
  );
}
