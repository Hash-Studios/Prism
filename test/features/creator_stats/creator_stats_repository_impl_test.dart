import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/creator_stats/data/creator_stats_repository_impl.dart';
import 'package:Prism/features/creator_stats/domain/creator_stats.dart';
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
}
