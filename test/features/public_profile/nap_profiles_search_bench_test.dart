import 'dart:async';
import 'dart:io';

import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/creator_directory/data/creator_directory_repository_impl.dart';
import 'package:Prism/features/creator_stats/data/creator_stats_repository_impl.dart';
import 'package:Prism/features/creator_stats/domain/creator_stats.dart';
import 'package:Prism/features/public_profile/data/repositories/public_profile_repository_impl.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:Prism/features/user_search/data/photo_match_ranking.dart';
import 'package:Prism/features/user_search/data/repositories/user_search_repository_impl.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/domain/entities/photo_query.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/profile_user_fixture.dart';

class _LatencyFirestoreClient extends FakeFirestoreClient {
  _LatencyFirestoreClient({
    required this.getByIdDelay,
    required this.queryDelay,
    required this.watchFirstRowDelay,
    super.docs,
    super.onQuery,
  });

  final Duration getByIdDelay;
  final Duration queryDelay;
  final Duration watchFirstRowDelay;
  int getByIdCount = 0;
  int queryCount = 0;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
  }) async {
    getByIdCount++;
    if (getByIdDelay > Duration.zero) await Future<void>.delayed(getByIdDelay);
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    queryCount++;
    if (queryDelay > Duration.zero) await Future<void>.delayed(queryDelay);
    return super.query(spec, map);
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    return Stream<List<T>>.multi((controller) {
      unawaited(
        Future<void>.delayed(watchFirstRowDelay).then((_) {
          if (controller.isClosed) return;
          final String? id = spec.filters.isNotEmpty ? spec.filters.first.value as String? : null;
          final Map<String, dynamic>? data = id == null ? null : docs[spec.collection]?[id];
          if (data != null && id != null) {
            controller.add(<T>[map(data, id)]);
          }
        }),
      );
    });
  }
}

Map<String, Object?> _statsPayload() {
  final start = DateTime.utc(2026, 8, 31);
  final weeks = List<Map<String, Object?>>.generate(
    8,
    (i) => <String, Object?>{
      'week': '2026-W${36 + i}',
      'start': start.add(Duration(days: i * 7)).toIso8601String(),
      'endExclusive': start.add(Duration(days: (i + 1) * 7)).toIso8601String(),
      'metrics': <String, Object?>{for (final m in StatsMetric.values) m.name: i == 0 ? null : i * 10},
    },
  );
  final totals = <String, Object?>{for (final m in StatsMetric.values) m.name: 100};
  return <String, Object?>{
    'schemaVersion': 1,
    'timezone': 'UTC',
    'generatedAt': '2026-10-21T12:00:00Z',
    'asOf': '2026-10-21T12:00:00Z',
    'approvedWallCount': 1,
    'totals': totals,
    'coverage': <String, Object?>{
      for (final m in StatsMetric.values)
        m.name: <String, Object?>{'weeklyFrom': null, 'totalBasis': 'currentMembership', 'totalFrom': null},
    },
    'weeks': weeks,
    'walls': <Map<String, Object?>>[
      <String, Object?>{'wallId': 'w1', 'title': 'Sky', 'thumbnailUrl': '', 'totals': totals, 'weeks': weeks},
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NAP-09 Reproducible Performance Benchmarks', () {
    test('BENCH 1: Cached public profile open vs uncached waterfall', () async {
      final Directory dir = await Directory.systemTemp.createTemp('nap-bench-profile-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
        await dir.delete(recursive: true);
      });

      final client = _LatencyFirestoreClient(
        getByIdDelay: const Duration(milliseconds: 250),
        queryDelay: Duration.zero,
        watchFirstRowDelay: const Duration(milliseconds: 250),
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.profiles: <String, Map<String, dynamic>>{
            'creator-bench': <String, dynamic>{'name': 'Bench Creator', 'username': 'bench_creator'},
          },
        },
      );
      final repo = PublicProfileRepositoryImpl(client, FakeUserBlockRepository.pending()..completeInitial(<String>{}));
      addTearDown(repo.flushPendingSnapshotWrites);

      // Baseline simulated uncached waterfall (getById + watchQuery before directProfile publishing = 500ms).
      final swBaseline = Stopwatch()..start();
      await client.getById<Map<String, dynamic>>(
        FirebaseCollections.profiles,
        'creator-bench',
        (d, _) => d,
        sourceTag: 'bench.baseline',
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      swBaseline.stop();

      // Cold open with non-discarded directProfile (only 1 RTT: 250ms, skips waiting for watchQuery!).
      final swCold = Stopwatch()..start();
      final coldProfile = await repo.watchProfile('creator-bench').first;
      swCold.stop();
      expect(coldProfile?.name, 'Bench Creator');

      // Warm repeat open from in-memory LRU/TTL cache (0 Firestore getById calls, <1ms!).
      final int getByIdBeforeWarm = client.getByIdCount;
      final swWarm = Stopwatch()..start();
      final warmProfile = await repo.watchProfile('creator-bench').first;
      swWarm.stop();
      expect(warmProfile?.name, 'Bench Creator');
      expect(client.getByIdCount, getByIdBeforeWarm);

      final double speedup = swBaseline.elapsedMicroseconds / swWarm.elapsedMicroseconds.clamp(1, 1 << 30);
      debugPrint(
        '[BENCH 1 Profile Open] baseline=${(swBaseline.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'cold=${(swCold.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'warm=${(swWarm.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(swWarm.elapsedMilliseconds, lessThan(5));
      expect(speedup, greaterThan(100));
    });

    test('BENCH 2: Repeated relation search (300 UIDs) — 300ms waterfall vs <1ms cached keystroke', () async {
      final List<String> scope = List<String>.generate(300, (i) => 'uid-$i');
      final client = _LatencyFirestoreClient(
        getByIdDelay: Duration.zero,
        queryDelay: const Duration(milliseconds: 300),
        watchFirstRowDelay: Duration.zero,
        onQuery: (spec) {
          if (spec.collection != FirebaseCollections.profiles) return const <FakeDocRow>[];
          final List<Object?> ids = spec.filters.single.value! as List<Object?>;
          return <FakeDocRow>[
            for (final Object? rawId in ids)
              if (rawId is String)
                (
                  id: rawId,
                  data: <String, dynamic>{'name': 'User $rawId', 'username': 'creator_${rawId.substring(4)}'},
                ),
          ];
        },
      );
      final repo = PublicProfileRepositoryImpl(client, FakeUserBlockRepository.pending()..completeInitial(<String>{}));

      final swCold = Stopwatch()..start();
      final first = await repo.searchUsersByUsername(query: 'c', scopeUserIds: scope);
      swCold.stop();
      expect(first.isSuccess, isTrue);
      final int queriesCold = client.queryCount;

      const int warmRuns = 50;
      final swWarm = Stopwatch()..start();
      Result<List<UserSummaryEntity>>? second;
      for (int i = 0; i < warmRuns; i++) {
        second = await repo.searchUsersByUsername(query: 'creator_12', scopeUserIds: scope);
      }
      swWarm.stop();
      expect(second!.data!.map((u) => u.username), contains('creator_12'));
      expect(client.queryCount, queriesCold);

      final double warmAvgUs = swWarm.elapsedMicroseconds / warmRuns;
      final double speedup = swCold.elapsedMicroseconds / (warmAvgUs < 1 ? 1 : warmAvgUs);
      debugPrint(
        '[BENCH 2 Relation Search] cold=${(swCold.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms ($queriesCold queries) '
        'warm=${(warmAvgUs / 1000).toStringAsFixed(3)}ms/call (avg of $warmRuns, 0 queries) '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(warmAvgUs, lessThan(5000));
      expect(speedup, greaterThan(100));
    });

    test('BENCH 3: User search prefix narrowing + single whereIn vs sequential getById', () async {
      final client = _LatencyFirestoreClient(
        getByIdDelay: const Duration(milliseconds: 60),
        queryDelay: const Duration(milliseconds: 150),
        watchFirstRowDelay: Duration.zero,
        onQuery: (spec) {
          if (spec.collection == FirebaseCollections.usernames) {
            return <FakeDocRow>[
              for (int i = 0; i < 16; i++) (id: 'kevin$i', data: <String, dynamic>{'uid': 'u-$i'}),
            ];
          }
          if (spec.sourceTag == 'user_search.profile_for_username') {
            final List<Object?> ids = spec.filters.single.value! as List<Object?>;
            return <FakeDocRow>[
              for (final Object? rawId in ids)
                if (rawId is String)
                  (
                    id: rawId,
                    data: <String, dynamic>{
                      'name': 'Kevin $rawId',
                      'username': 'kevin_${rawId.substring(2)}',
                      'followerCount': 5,
                    },
                  ),
            ];
          }
          return const <FakeDocRow>[];
        },
      );
      final repo = UserSearchRepositoryImpl(client, FakeUserBlockRepository.pending()..completeInitial(<String>{}));

      // Cold query ("kev") resolves 16 missing UIDs in ONE batched whereIn query (2 RTTs = ~300ms).
      final swCold = Stopwatch()..start();
      final first = await repo.searchUsers('kev');
      swCold.stop();
      expect(first.data, hasLength(16));
      final int queriesAfterCold = client.queryCount;

      // Extending non-saturated prefix ("kevin_1") narrows client-side with ZERO Firestore reads!
      const int narrowRuns = 50;
      final swNarrow = Stopwatch()..start();
      Result<List<UserSearchUser>>? narrowed;
      for (int i = 0; i < narrowRuns; i++) {
        narrowed = await repo.searchUsers('kevin_1');
      }
      swNarrow.stop();
      expect(narrowed!.data, isNotEmpty);
      expect(client.queryCount, queriesAfterCold);

      final double narrowAvgUs = swNarrow.elapsedMicroseconds / narrowRuns;
      final double speedup = swCold.elapsedMicroseconds / (narrowAvgUs < 1 ? 1 : narrowAvgUs);
      debugPrint(
        '[BENCH 3 User Search] cold=${(swCold.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'prefixNarrow=${(narrowAvgUs / 1000).toStringAsFixed(3)}ms/call (avg of $narrowRuns, 0 queries) '
        'speedup=${speedup.toStringAsFixed(1)}x',
      );
      expect(narrowAvgUs, lessThan(5000));
      expect(speedup, greaterThan(100));
    });

    test('BENCH 4: CreatorStats & CreatorDirectory followedBy TTL caches (300ms -> <1ms)', () async {
      app_state.prismUser = profileUser(id: 'bench-viewer');
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

      int statsCalls = 0;
      final statsRepo = CreatorStatsRepositoryImpl.withCaller(() async {
        statsCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return _statsPayload();
      });

      final swStatsCold = Stopwatch()..start();
      await statsRepo.fetch();
      swStatsCold.stop();
      final swStatsWarm = Stopwatch()..start();
      await statsRepo.fetch();
      swStatsWarm.stop();
      expect(statsCalls, 1);

      int followedByCalls = 0;
      final dirRepo = CreatorDirectoryRepositoryImpl.withCaller(
        FakeFirestoreClient(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        (_, _) async {
          followedByCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return <String, Object?>{
            'count': 2,
            'people': <Object?>[
              <String, Object?>{'name': 'Ann', 'photo': ''},
            ],
          };
        },
      );

      final swDirCold = Stopwatch()..start();
      await dirRepo.followedBy('creator-target');
      swDirCold.stop();
      final swDirWarm = Stopwatch()..start();
      await dirRepo.followedBy('creator-target');
      swDirWarm.stop();
      expect(followedByCalls, 1);

      final double statsSpeedup = swStatsCold.elapsedMicroseconds / swStatsWarm.elapsedMicroseconds.clamp(1, 1 << 30);
      final double dirSpeedup = swDirCold.elapsedMicroseconds / swDirWarm.elapsedMicroseconds.clamp(1, 1 << 30);
      debugPrint(
        '[BENCH 4a CreatorStats] cold=${(swStatsCold.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'warm=${(swStatsWarm.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms speedup=${statsSpeedup.toStringAsFixed(1)}x',
      );
      debugPrint(
        '[BENCH 4b FollowedBy] cold=${(swDirCold.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'warm=${(swDirWarm.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms speedup=${dirSpeedup.toStringAsFixed(1)}x',
      );
      expect(statsSpeedup, greaterThan(100));
      expect(dirSpeedup, greaterThan(100));
    });

    test('BENCH 5: SearchFilters.acceptsResolution static RegExp & rankPhotoMatches Set lookup', () {
      const SearchFilters filters = SearchFilters(minResolution: '1080x1920');
      const int iterations = 25000;

      // Baseline: recompiling RegExp on every parse (old implementation).
      bool oldAcceptsResolution(String value) {
        final Match? m = RegExp(r'^\s*(\d+)\s*[xX]\s*(\d+)\s*$').firstMatch(value);
        if (m == null) return true;
        final int w = int.parse(m.group(1)!);
        final int h = int.parse(m.group(2)!);
        if (h < w) return false;
        final Match? minM = RegExp(r'^\s*(\d+)\s*[xX]\s*(\d+)\s*$').firstMatch('1080x1920');
        return minM == null || (w >= int.parse(minM.group(1)!) && h >= int.parse(minM.group(2)!));
      }

      // Warm up JIT for both paths before timing.
      for (int i = 0; i < 1000; i++) {
        oldAcceptsResolution(i.isEven ? '1440x3200' : '1920x1080');
        filters.acceptsResolution(i.isEven ? '1440x3200' : '1920x1080');
      }

      int oldCount = 0;
      final swOldRegex = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        if (oldAcceptsResolution(i.isEven ? '1440x3200' : '1920x1080')) oldCount++;
      }
      swOldRegex.stop();

      int newCount = 0;
      final swNewRegex = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        if (filters.acceptsResolution(i.isEven ? '1440x3200' : '1920x1080')) newCount++;
      }
      swNewRegex.stop();
      expect(newCount, oldCount);

      // Paired benchmark: rankPhotoMatches Set lookup vs old linear List.contains.
      final PhotoQuery query = PhotoQuery(
        preview: Uint8List(0),
        palette: <PaletteShare>[(color: paletteColorById('blue')!, share: 1)],
        labels: const <String>['blue sky', 'mountain lake', 'minimal dark', 'neon city', 'ocean wave'],
        labelsStatus: PhotoLabelsStatus.found,
      );
      final List<PhotoCandidate> candidates = List<PhotoCandidate>.generate(
        300,
        (i) => (
          wall: PrismWallpaper(
            core: WallpaperCore(
              id: 'w$i',
              source: WallpaperSource.prism,
              fullUrl: 'https://x/$i.jpg',
              thumbnailUrl: 'https://x/$i-t.jpg',
            ),
            colors: const <String>['blue'],
          ),
          terms: List<String>.generate(120, (j) => 'term_${(i + j) % 150}')..add('ocean'),
        ),
      );

      final List<String> qTerms = photoQueryTerms(query);
      final swOldRank = Stopwatch()..start();
      for (int run = 0; run < 40; run++) {
        final scored = <({PrismWallpaper wall, double score, int order})>[
          for (final (int i, PhotoCandidate c) in candidates.indexed)
            (
              wall: c.wall,
              score:
                  0.5 * paletteCloseness(query.palette, c.wall.colors) +
                  0.5 * qTerms.where(c.terms.contains).length / qTerms.length,
              order: i,
            ),
        ]..sort((a, b) => b.score.compareTo(a.score));
        expect(scored.length, 300);
      }
      swOldRank.stop();

      final swNewRank = Stopwatch()..start();
      for (int run = 0; run < 40; run++) {
        final ranked = rankPhotoMatches(query, candidates);
        expect(ranked.length, 12);
      }
      swNewRank.stop();

      final double regexSpeedup = swOldRegex.elapsedMicroseconds / swNewRegex.elapsedMicroseconds.clamp(1, 1 << 30);
      final double rankSpeedup = swOldRank.elapsedMicroseconds / swNewRank.elapsedMicroseconds.clamp(1, 1 << 30);
      debugPrint(
        '[BENCH 5a SearchFilters RegExp x$iterations] before=${(swOldRegex.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'after=${(swNewRegex.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms speedup=${regexSpeedup.toStringAsFixed(2)}x',
      );
      debugPrint(
        '[BENCH 5b rankPhotoMatches 300x120 x40] before=${(swOldRank.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
        'after=${(swNewRank.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms speedup=${rankSpeedup.toStringAsFixed(2)}x',
      );
      expect(swNewRegex.elapsedMicroseconds, lessThan(swOldRegex.elapsedMicroseconds));
    });
  });
}
