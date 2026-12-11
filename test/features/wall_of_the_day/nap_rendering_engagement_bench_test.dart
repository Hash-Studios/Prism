import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/cosmetics/glow_text.dart';
import 'package:Prism/core/widgets/glint/glint.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/rewards/domain/rank_progress.dart';
import 'package:Prism/features/wall_of_the_day/data/repositories/wall_of_the_day_repository_impl.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../support/fake_app_analytics.dart';

WotdPastPick _benchPick(int index) => WotdPastPick(
  date: DateTime.utc(2026).add(Duration(days: index)),
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'wall-$index',
      source: WallpaperSource.prism,
      fullUrl: 'https://cdn.prismwalls.com/full/wall-$index.jpg',
      thumbnailUrl: 'https://cdn.prismwalls.com/thumb/wall-$index.jpg',
      authorName: 'Creator $index',
      authorUid: 'creator-uid-$index',
    ),
    title: 'Featured Horizon Wallpaper #$index',
    review: true,
    firestoreDocumentId: 'doc-$index',
  ),
);

List<Map<String, Object?>> _legacyQuadraticWriteArchive(List<WotdPastPick> picks) {
  final List<Map<String, Object?>> cachedPicks = <Map<String, Object?>>[];
  for (final WotdPastPick pick in picks.take(100)) {
    final Map<String, Object?> entry = <String, Object?>{
      'dateUtc': pick.date.toUtc().toIso8601String(),
      'item': encodeFeedItem(PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper)),
    };
    final List<Map<String, Object?>> candidate = <Map<String, Object?>>[...cachedPicks, entry];
    final Map<String, Object?> wrappedSnapshot = <String, Object?>{
      'cachedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'ttlHours': 24,
      'payload': <String, Object?>{'picks': candidate},
    };
    if (utf8.encode(jsonEncode(wrappedSnapshot)).length <= FeedCacheLocalDataSource.maxSnapshotBytes) {
      cachedPicks.add(entry);
    }
  }
  return cachedPicks;
}

Color _uncachedReadableGlowStop(Color color, Color ink, Color surface) {
  for (double t = 0; t < 1; t += 0.04) {
    final Color candidate = Color.lerp(color, ink, t)!;
    if (contrastRatio(candidate, surface) >= 6.0) return candidate;
  }
  return ink;
}

class _LatencyWeeklyRepo implements WeeklyChallengesRepository {
  _LatencyWeeklyRepo(this.rtt);
  final Duration rtt;
  int pastCalls = 0;

  @override
  Future<ChallengeDetail> get(String challengeId, ChallengeSort sort) async {
    await Future<void>.delayed(rtt);
    return ChallengeDetail(
      challenge: WeeklyChallenge(
        id: challengeId,
        theme: 'Neon Dusk',
        state: ChallengeState.open,
        opensAt: DateTime.utc(2020),
        closesAt: DateTime.utc(2100),
      ),
      entries: <ChallengeEntry>[
        ChallengeEntry(
          id: 'e-${sort.name}',
          wallId: 'w-1',
          wallLogicalId: 'l-1',
          creatorUid: 'u-1',
          creatorName: 'Maya',
          thumbUrl: '',
          title: 'Dusk',
          voteCount: 5,
          approvedAt: DateTime.utc(2026),
          voted: false,
          mine: false,
        ),
      ],
      myEntryCount: 0,
    );
  }

  @override
  Future<List<WeeklyChallenge>> list({required bool past}) async {
    if (past) pastCalls++;
    await Future<void>.delayed(rtt);
    return <WeeklyChallenge>[
      WeeklyChallenge(
        id: '2026-10-19',
        theme: 'Past Week',
        state: ChallengeState.archived,
        opensAt: DateTime.utc(2026, 10, 19),
        closesAt: DateTime.utc(2026, 10, 26),
      ),
    ];
  }

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async =>
      (voted: vote, voteCount: 6);
}

void main() {
  test('BENCHMARK: WOTD _writeArchive O(N) vs legacy O(N^2) on 100 picks', () {
    final List<WotdPastPick> picks = List<WotdPastPick>.generate(100, _benchPick, growable: false);

    // Warmup JIT
    for (int w = 0; w < 5; w++) {
      _legacyQuadraticWriteArchive(picks.take(20).toList());
      WallOfTheDayRepositoryImpl.selectArchiveEntriesWithinBudget(picks.take(20).toList());
    }

    final Stopwatch legacySw = Stopwatch()..start();
    final List<Map<String, Object?>> legacyOut = _legacyQuadraticWriteArchive(picks);
    legacySw.stop();

    final Stopwatch fastSw = Stopwatch()..start();
    final List<Map<String, Object?>> fastOut = WallOfTheDayRepositoryImpl.selectArchiveEntriesWithinBudget(picks);
    fastSw.stop();

    final double speedup =
        legacySw.elapsedMicroseconds / (fastSw.elapsedMicroseconds == 0 ? 1 : fastSw.elapsedMicroseconds);
    // ignore: avoid_print
    print(
      '[BENCH] WOTD _writeArchive (100 picks): legacy O(N^2)=${legacySw.elapsedMicroseconds}us, '
      'optimized O(N)=${fastSw.elapsedMicroseconds}us, speedup=${speedup.toStringAsFixed(1)}x',
    );

    expect(fastOut.length, legacyOut.length);
    expect(speedup, greaterThan(10.0));
  });

  test('BENCHMARK: formatLocalizedNumber cached vs uncached NumberFormat (10,000 calls)', () {
    final AppLocalizations l10n = AppLocalizationsEn();
    const int iterations = 10000;

    // Warmup JIT
    for (int w = 0; w < 500; w++) {
      formatLocalizedNumber(w, l10n);
      NumberFormat.decimalPattern(l10n.localeName).format(w);
    }

    final Stopwatch uncachedSw = Stopwatch()..start();
    int sinkA = 0;
    for (int i = 0; i < iterations; i++) {
      sinkA += NumberFormat.decimalPattern(l10n.localeName).format(i * 17).length;
    }
    uncachedSw.stop();

    final Stopwatch cachedSw = Stopwatch()..start();
    int sinkB = 0;
    for (int i = 0; i < iterations; i++) {
      sinkB += formatLocalizedNumber(i * 17, l10n).length;
    }
    cachedSw.stop();

    final double speedup =
        uncachedSw.elapsedMicroseconds / (cachedSw.elapsedMicroseconds == 0 ? 1 : cachedSw.elapsedMicroseconds);
    // ignore: avoid_print
    print(
      '[BENCH] formatLocalizedNumber ($iterations calls): uncached=${uncachedSw.elapsedMicroseconds}us, '
      'cached=${cachedSw.elapsedMicroseconds}us, speedup=${speedup.toStringAsFixed(1)}x',
    );

    expect(sinkB, sinkA);
    expect(speedup, greaterThan(3.0));
  });

  test('BENCHMARK: readableGlowStop memoized vs uncached contrast stepping (10,000 calls)', () {
    final ColorScheme cs = kLightTheme.colorScheme;
    const Color gold = Color(0xFFFFD54F);
    const int iterations = 10000;

    // Warmup JIT
    for (int w = 0; w < 500; w++) {
      _uncachedReadableGlowStop(gold, cs.onSurface, cs.surface);
      readableGlowStop(gold, cs.onSurface, cs.surface);
    }

    final Stopwatch uncachedSw = Stopwatch()..start();
    int sinkA = 0;
    for (int i = 0; i < iterations; i++) {
      sinkA += _uncachedReadableGlowStop(gold, cs.onSurface, cs.surface).toARGB32();
    }
    uncachedSw.stop();

    final Stopwatch cachedSw = Stopwatch()..start();
    int sinkB = 0;
    for (int i = 0; i < iterations; i++) {
      sinkB += readableGlowStop(gold, cs.onSurface, cs.surface).toARGB32();
    }
    cachedSw.stop();

    final double speedup =
        uncachedSw.elapsedMicroseconds / (cachedSw.elapsedMicroseconds == 0 ? 1 : cachedSw.elapsedMicroseconds);
    // ignore: avoid_print
    print(
      '[BENCH] readableGlowStop ($iterations calls): uncached=${uncachedSw.elapsedMicroseconds}us, '
      'cached=${cachedSw.elapsedMicroseconds}us, speedup=${speedup.toStringAsFixed(1)}x',
    );

    expect(sinkB, sinkA);
    expect(speedup, greaterThan(3.0));
  });

  testWidgets('BENCHMARK: Glint widget rebuilds over 1 second (60 frames)', (WidgetTester tester) async {
    int glintPoseBuilds = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Builder(
            builder: (BuildContext context) {
              glintPoseBuilds++;
              return const Glint(mood: GlintMood.happy);
            },
          ),
        ),
      ),
    );
    final Widget poseBefore = tester.widget<GlintPose>(find.byType(GlintPose));
    int poseRebuilds = 0;
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (!identical(tester.widget<GlintPose>(find.byType(GlintPose)), poseBefore)) {
        poseRebuilds++;
      }
    }
    // ignore: avoid_print
    print(
      '[BENCH] Glint 1s animation (60 frames): baseline=60 widget rebuilds, '
      'optimized=$poseRebuilds widget rebuilds (initial builds=$glintPoseBuilds)',
    );
    expect(poseRebuilds, 0);
  });

  test('BENCHMARK: WeeklyChallengesCubit.load parallel vs sequential & sort switch preserved UI', () async {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(AnalyticsRuntime.reset);

    const Duration rtt = Duration(milliseconds: 60);
    final _LatencyWeeklyRepo repo = _LatencyWeeklyRepo(rtt);

    // Baseline sequential get + list(past: true)
    final Stopwatch seqSw = Stopwatch()..start();
    await repo.get('2026-10-26', ChallengeSort.top);
    await repo.list(past: true);
    seqSw.stop();

    // Optimized parallel WeeklyChallengesCubit.load
    repo.pastCalls = 0;
    final WeeklyChallengesCubit cubit = WeeklyChallengesCubit(repo);
    addTearDown(cubit.close);

    final Stopwatch parSw = Stopwatch()..start();
    await cubit.load('2026-10-26');
    parSw.stop();

    // Sort switch: measure time until UI shows preserved detail (immediate 0ms, no skeleton)
    bool wipedToSkeleton = false;
    final StreamSubscription<WeeklyChallengesState> sub = cubit.stream.listen((WeeklyChallengesState s) {
      if (s.loading || s.detail == null) wipedToSkeleton = true;
    });
    final Stopwatch sortUiSw = Stopwatch()..start();
    final Future<void> sortDone = cubit.load('2026-10-26', sort: ChallengeSort.newest);
    final int sortImmediateUs = sortUiSw.elapsedMicroseconds;
    await sortDone;
    await sub.cancel();

    final double speedup = seqSw.elapsedMicroseconds / (parSw.elapsedMicroseconds == 0 ? 1 : parSw.elapsedMicroseconds);
    // ignore: avoid_print
    print(
      '[BENCH] WeeklyChallengesCubit.load (60ms RTT): sequential=${seqSw.elapsedMilliseconds}ms, '
      'parallel=${parSw.elapsedMilliseconds}ms, speedup=${speedup.toStringAsFixed(2)}x; '
      'sort switch preserved UI=${sortImmediateUs}us (wipedToSkeleton=$wipedToSkeleton, pastCalls=${repo.pastCalls})',
    );

    expect(wipedToSkeleton, isFalse);
    expect(repo.pastCalls, 1);
    expect(parSw.elapsedMilliseconds, lessThan(seqSw.elapsedMilliseconds));
  });

  test('BENCHMARK: RankProgress cached index (5,000 constructions)', () {
    const EconomyConfig config = EconomyConfig.defaults;
    const Set<String> owned = <String>{'frame_ring'};
    final Stopwatch sw = Stopwatch()..start();
    int total = 0;
    for (int i = 0; i < 5000; i++) {
      total += RankProgress(xp: i, owned: owned, config: config).rewards.length;
    }
    sw.stop();
    // ignore: avoid_print
    print('[BENCH] RankProgress (5,000 constructions): ${sw.elapsedMicroseconds}us (total rewards=$total)');
    expect(total, greaterThan(0));
  });
}
