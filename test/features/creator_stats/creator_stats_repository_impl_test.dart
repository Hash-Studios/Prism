import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/creator_stats/data/creator_stats_repository_impl.dart';
import 'package:Prism/features/creator_stats/domain/creator_stats.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _statsFixture({int views = 10}) {
  final DateTime start = DateTime.utc(2026, 8, 31);
  final List<Map<String, Object?>> weeks = List<Map<String, Object?>>.generate(
    8,
    (int i) => <String, Object?>{
      'week': '2026-W${36 + i}',
      'start': start.add(Duration(days: i * 7)).toIso8601String(),
      'endExclusive': start.add(Duration(days: (i + 1) * 7)).toIso8601String(),
      'metrics': <String, Object?>{for (final StatsMetric m in StatsMetric.values) m.name: i},
    },
  );
  final Map<String, Object?> totals = <String, Object?>{
    for (final StatsMetric m in StatsMetric.values) m.name: m == StatsMetric.views ? views : 1,
  };
  return <String, Object?>{
    'schemaVersion': 1,
    'timezone': 'UTC',
    'generatedAt': '2026-10-21T12:00:00Z',
    'asOf': '2026-10-21T12:00:00Z',
    'approvedWallCount': 1,
    'totals': totals,
    'coverage': <String, Object?>{
      for (final StatsMetric m in StatsMetric.values)
        m.name: <String, Object?>{'weeklyFrom': null, 'totalBasis': 'currentMembership', 'totalFrom': null},
    },
    'weeks': weeks,
    'walls': <Object?>[
      <String, Object?>{'wallId': 'one', 'title': 'Blue sky', 'thumbnailUrl': '', 'totals': totals, 'weeks': weeks},
    ],
  };
}

Map<String, Object?> _statsV2Fixture({
  int views = 10,
  String asOf = '2026-10-21T12:00:00.000Z',
  int approvedWallCount = 1,
  List<String> wallIds = const <String>['one'],
  String? nextCursor,
  String? snapshotId,
  int firstWeek = 36,
}) {
  final DateTime start = DateTime.utc(2026, 8, 31).add(Duration(days: (firstWeek - 36) * 7));
  final List<String> weekIds = List<String>.generate(8, (int i) => '2026-W${firstWeek + i}');
  final List<String> weekStarts = List<String>.generate(
    8,
    (int i) => start.add(Duration(days: i * 7)).toIso8601String(),
  );
  final List<List<int?>> weekTuples = List<List<int?>>.generate(
    8,
    (int i) => <int?>[i == 0 ? null : i, i, i, i, i, i, i],
  );
  final List<int?> totalsTuple = <int?>[views, 1, 2, 3, 4, 5, 6];
  return <String, Object?>{
    'schemaVersion': 2,
    'timezone': 'UTC',
    'generatedAt': asOf,
    'asOf': asOf,
    if (snapshotId != null) 'snapshotId': snapshotId,
    'metricOrder': <String>[for (final StatsMetric m in StatsMetric.values) m.name],
    'weekIds': weekIds,
    'weekStarts': weekStarts,
    'approvedWallCount': approvedWallCount,
    'totals': totalsTuple,
    'coverage': <String, Object?>{
      for (final StatsMetric m in StatsMetric.values)
        m.name: <String, Object?>{'weeklyFrom': null, 'totalBasis': 'currentMembership', 'totalFrom': null},
    },
    'weeks': weekTuples,
    'walls': <Map<String, Object?>>[
      for (final String id in wallIds)
        <String, Object?>{
          'wallId': id,
          'title': 'Wall $id',
          'thumbnailUrl': 'https://images.test/$id.jpg',
          'totals': totalsTuple,
          'weeks': weekTuples,
        },
    ],
    'nextCursor': nextCursor,
    'tips': <String, Object?>{
      'count': 2,
      'coins': 35,
      'weeks': List<List<int>>.generate(8, (int i) => i == 7 ? <int>[2, 35] : <int>[0, 0]),
      'walls': <List<Object>>[
        for (final String id in wallIds) <Object>[id, 1, 20],
      ],
    },
    'sales': <String, Object?>{
      'count': 1,
      'coins': 100,
      'weeks': List<List<int>>.generate(8, (int i) => i == 7 ? <int>[1, 100] : <int>[0, 0]),
      'walls': <List<Object>>[
        if (wallIds.isNotEmpty) <Object>[wallIds.first, 1, 100],
      ],
    },
  };
}

void main() {
  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'creator-1'
      ..loggedIn = true;
  });

  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  test('caches stats for 5 minutes per account and refetches after TTL or forceRefresh', () async {
    DateTime now = DateTime.utc(2026, 11, 1, 12);
    int calls = 0;
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withCaller(() async {
      calls++;
      return _statsFixture(views: calls * 10);
    }, clock: () => now);

    final CreatorStats first = await repo.fetch();
    now = now.add(const Duration(minutes: 4, seconds: 59));
    final CreatorStats cached = await repo.fetch();

    expect(calls, 1);
    expect(first.totals[StatsMetric.views], 10);
    expect(cached.totals[StatsMetric.views], 10);

    // Different account does not share cache.
    app_state.prismUser.id = 'creator-2';
    final CreatorStats other = await repo.fetch();
    expect(calls, 2);
    expect(other.totals[StatsMetric.views], 20);

    // Back to creator-1 after 5-minute TTL expires.
    app_state.prismUser.id = 'creator-1';
    now = now.add(const Duration(seconds: 2));
    final CreatorStats refreshed = await repo.fetch();
    expect(calls, 3);
    expect(refreshed.totals[StatsMetric.views], 30);

    // Explicit forceRefresh bypasses fresh cache.
    final CreatorStats forced = await repo.fetch(forceRefresh: true);
    expect(calls, 4);
    expect(forced.totals[StatsMetric.views], 40);
  });

  test('coalesces concurrent fetch calls and does not cache failures', () async {
    int calls = 0;
    final Completer<Object?> pending = Completer<Object?>();
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withCaller(() {
      calls++;
      if (calls == 1) return pending.future;
      if (calls == 2) return Future<Object?>.error(StateError('offline'));
      return Future<Object?>.value(_statsFixture(views: 99));
    });

    final Future<CreatorStats> a = repo.fetch();
    final Future<CreatorStats> b = repo.fetch();
    pending.complete(_statsFixture(views: 42));
    final List<CreatorStats> results = await Future.wait(<Future<CreatorStats>>[a, b]);

    expect(calls, 1);
    expect(results[0].totals[StatsMetric.views], 42);
    expect(results[1].totals[StatsMetric.views], 42);

    repo.clearCache();
    await expectLater(repo.fetch(), throwsStateError);
    final CreatorStats recovered = await repo.fetch();
    expect(calls, 3);
    expect(recovered.totals[StatsMetric.views], 99);
  });

  test('parses compact v2 tuples losslessly including nulls, tips, sales, and nextCursor', () {
    final CreatorStats stats = parseCreatorStats(
      _statsV2Fixture(views: 77, approvedWallCount: 50, wallIds: const <String>['w1', 'w2'], nextCursor: 'cur_2'),
    );

    expect(stats.approvedWallCount, 50);
    expect(stats.nextCursor, 'cur_2');
    expect(stats.totals[StatsMetric.views], 77);
    expect(stats.totals[StatsMetric.remixes], 6);
    expect(stats.weeks, hasLength(8));
    expect(stats.weeks.first.metrics[StatsMetric.views], isNull);
    expect(stats.weeks[1].metrics[StatsMetric.views], 1);
    expect(stats.walls.map((WallStats w) => w.wallId), <String>['w1', 'w2']);
    expect(stats.tips.count, 2);
    expect(stats.tips.coins, 35);
    expect(stats.tips.walls['w2']?.coins, 20);
    expect(stats.sales.count, 1);
    expect(stats.sales.coins, 100);
    expect(stats.sales.walls['w1']?.coins, 100);
  });

  test('requests every wall in v2, sends ifSnapshot on revalidation, and handles notModified', () async {
    DateTime now = DateTime.utc(2026, 11, 1, 12);
    final List<Map<String, Object?>> sentRequests = <Map<String, Object?>>[];
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withRequestCaller((
      Map<String, Object?> req,
    ) async {
      sentRequests.add(Map<String, Object?>.from(req));
      if (sentRequests.length == 1) {
        return _statsV2Fixture(views: 120, snapshotId: 'snap-1');
      }
      return <String, Object?>{'schemaVersion': 2, 'notModified': true, 'asOf': '2026-10-21T12:00:00.000Z'};
    }, clock: () => now);

    final CreatorStats initial = await repo.fetch();
    expect(sentRequests.single, <String, Object?>{'schemaVersion': 2});
    expect(initial.totals[StatsMetric.views], 120);

    // Expire TTL -> revalidates with ifSnapshot -> server returns notModified -> refreshes TTL without re-downloading.
    now = now.add(const Duration(minutes: 6));
    final CreatorStats revalidated = await repo.fetch();
    expect(sentRequests, hasLength(2));
    expect(sentRequests.last, <String, Object?>{'schemaVersion': 2, 'ifSnapshot': 'snap-1'});
    expect(revalidated.totals[StatsMetric.views], 120);

    // Within renewed 5-minute TTL -> served from memory without another callable call.
    now = now.add(const Duration(minutes: 2));
    await repo.fetch();
    expect(sentRequests, hasLength(2));
  });

  test('supports cursor pagination via fetch(cursor:) and fetchMore()', () async {
    final List<Map<String, Object?>> sentRequests = <Map<String, Object?>>[];
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withRequestCaller((
      Map<String, Object?> req,
    ) async {
      sentRequests.add(Map<String, Object?>.from(req));
      if (req['cursor'] == null) {
        return _statsV2Fixture(approvedWallCount: 3, wallIds: const <String>['w1', 'w2'], nextCursor: 'cursor_p2');
      }
      return _statsV2Fixture(approvedWallCount: 3, wallIds: const <String>['w3']);
    });

    final CreatorStats page1 = await repo.fetch(limit: 2);
    expect(page1.walls.map((WallStats w) => w.wallId), <String>['w1', 'w2']);
    expect(page1.nextCursor, 'cursor_p2');

    final CreatorStats? merged = await repo.fetchMore(limit: 2);
    expect(merged, isNotNull);
    expect(merged!.walls.map((WallStats w) => w.wallId), <String>['w1', 'w2', 'w3']);
    expect(merged.nextCursor, isNull);
    expect(merged.tips.walls.keys, containsAll(<String>['w1', 'w2', 'w3']));
    expect(sentRequests[1], <String, Object?>{'schemaVersion': 2, 'limit': 2, 'cursor': 'cursor_p2'});

    // No further cursor -> fetchMore returns null without calling backend.
    expect(await repo.fetchMore(), isNull);
    expect(sentRequests, hasLength(2));
  });

  test('fetchMore starts again when a new week began between the pages', () async {
    int firstPages = 0;
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withRequestCaller((
      Map<String, Object?> req,
    ) async {
      if (req['cursor'] == null && ++firstPages == 1) {
        return _statsV2Fixture(approvedWallCount: 2, wallIds: const <String>['w1'], nextCursor: 'cursor_p2');
      }
      return _statsV2Fixture(
        asOf: '2026-10-26T00:01:00.000Z',
        approvedWallCount: 2,
        wallIds: <String>[if (req['cursor'] == null) 'w1' else 'w2'],
        nextCursor: req['cursor'] == null ? 'cursor_p2' : null,
        firstWeek: 37,
      );
    });

    await repo.fetch(limit: 1);
    final CreatorStats? restarted = await repo.fetchMore(limit: 1);
    expect(firstPages, 2);
    expect(restarted!.walls.map((WallStats w) => w.wallId), <String>['w1']);
    expect(restarted.weeks.first.week, '2026-W37');
    expect(restarted.nextCursor, 'cursor_p2');
  });

  test('falls back to v1 on a server without v2', () async {
    final List<Map<String, Object?>> v1Requests = <Map<String, Object?>>[];
    final CreatorStatsRepositoryImpl v1OnlyRepo = CreatorStatsRepositoryImpl.withRequestCaller((
      Map<String, Object?> req,
    ) async {
      v1Requests.add(Map<String, Object?>.from(req));
      if (req.isNotEmpty) {
        throw FirebaseFunctionsException(code: 'invalid-argument', message: 'v1 only');
      }
      return _statsFixture(views: 55);
    });

    final CreatorStats v1Stats = await v1OnlyRepo.fetch();
    expect(v1Stats.totals[StatsMetric.views], 55);
    expect(v1Requests, <Map<String, Object?>>[
      <String, Object?>{'schemaVersion': 2},
      <String, Object?>{},
    ]);
  });

  test('keeps a snapshot on disk for a warm restart and for when the server cannot be reached', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('creator_stats_swr_');
    addTearDown(() => tempDir.delete(recursive: true));
    final DurableJsonStore store = DurableJsonStore('creator_stats_test', directory: tempDir);

    DateTime now = DateTime.utc(2026, 10, 21, 12);
    int remoteCalls = 0;
    final CreatorStatsRepositoryImpl firstSession = CreatorStatsRepositoryImpl.withRequestCaller(
      (Map<String, Object?> _) async {
        remoteCalls++;
        return _statsV2Fixture(views: 111, snapshotId: 'snap-1');
      },
      clock: () => now,
      store: store,
    );

    final CreatorStats seeded = await firstSession.fetch();
    expect(seeded.totals[StatsMetric.views], 111);
    expect(remoteCalls, 1);

    // Cold app restart within 5-minute TTL: hydrates from disk with 0 network calls.
    now = now.add(const Duration(minutes: 2));
    final CreatorStatsRepositoryImpl warmRestart = CreatorStatsRepositoryImpl.withRequestCaller(
      (Map<String, Object?> _) async {
        remoteCalls++;
        return _statsV2Fixture(views: 999);
      },
      clock: () => now,
      store: store,
    );
    final CreatorStats fromDiskFresh = await warmRestart.fetch();
    expect(fromDiskFresh.totals[StatsMetric.views], 111);
    expect(remoteCalls, 1);

    // Cold app restart after the 5-minute TTL while offline: the disk snapshot is the answer.
    now = now.add(const Duration(minutes: 10));
    final CreatorStatsRepositoryImpl offlineRestart = CreatorStatsRepositoryImpl.withRequestCaller(
      (Map<String, Object?> _) async => throw StateError('offline'),
      clock: () => now,
      store: store,
    );
    expect((await offlineRestart.fetch()).totals[StatsMetric.views], 111);

    // In a new week the snapshot would show last week as this week, so the screen shows its error state.
    final CreatorStatsRepositoryImpl nextWeekRestart = CreatorStatsRepositoryImpl.withRequestCaller(
      (Map<String, Object?> _) async => throw StateError('offline'),
      clock: () => DateTime.utc(2026, 10, 26),
      store: store,
    );
    await expectLater(nextWeekRestart.fetch(), throwsStateError);

    // The first restart while online: the screen gets the new numbers, not the old ones.
    Map<String, Object?>? request;
    final CreatorStatsRepositoryImpl onlineRestart = CreatorStatsRepositoryImpl.withRequestCaller(
      (Map<String, Object?> req) async {
        request = req;
        return _statsV2Fixture(views: 222);
      },
      clock: () => now,
      store: store,
    );
    expect((await onlineRestart.fetch()).totals[StatsMetric.views], 222);
    expect(request?['ifSnapshot'], 'snap-1');
  });

  test('a switch of account while the disk is read never stores the new account under the old one', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('creator_stats_switch_');
    addTearDown(() => tempDir.delete(recursive: true));
    final DurableJsonStore store = DurableJsonStore('creator_stats_test', directory: tempDir);
    final Completer<void> gate = Completer<void>();
    final List<String> callers = <String>[];
    final CreatorStatsRepositoryImpl repo = CreatorStatsRepositoryImpl.withRequestCaller((
      Map<String, Object?> _,
    ) async {
      final String caller = app_state.prismUser.id;
      callers.add(caller);
      if (callers.length == 1) await gate.future;
      return _statsV2Fixture(views: caller == 'creator-1' ? 1 : 2);
    }, store: store);

    final Future<CreatorStats> first = repo.fetch();
    app_state.prismUser.id = 'creator-2';
    while (callers.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    app_state.prismUser.id = 'creator-1';
    final Future<CreatorStats> back = repo.fetch();
    gate.complete();
    await first;
    expect((await back).totals[StatsMetric.views], 1);
    expect((await repo.fetch()).totals[StatsMetric.views], 1);
    expect(callers, <String>['creator-2', 'creator-1']);
  });
}
