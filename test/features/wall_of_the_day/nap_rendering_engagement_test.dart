import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/coins/spin_wheel.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/cosmetics/glow_text.dart';
import 'package:Prism/core/widgets/glint/glint.dart';
import 'package:Prism/core/widgets/prism/prism_page.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/core/widgets/pulse_placeholder.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/daily_flow/biz/daily_moment_cubit.dart';
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/rewards/data/coin_history_repository.dart';
import 'package:Prism/features/rewards/domain/rank_progress.dart';
import 'package:Prism/features/rewards/views/pages/coin_history_page.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_activity_section.dart';
import 'package:Prism/features/shop/domain/cosmetic_styles.dart';
import 'package:Prism/features/shop/domain/shop_catalog.dart';
import 'package:Prism/features/spin_wheel/domain/bulb_pattern.dart';
import 'package:Prism/features/spin_wheel/views/widgets/coin_burst.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_face.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_geometry.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_machine.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_archive_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/data/repositories/wall_of_the_day_repository_impl.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:Prism/features/wall_of_the_day/domain/usecases/fetch_wotd_archive_usecase.dart';
import 'package:Prism/features/wall_remix/data/wall_remix_repository.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/data/weekly_challenges_repository_impl.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_daily_moment_repository.dart';
import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';

class _MockFetchWotdArchiveUseCase extends Mock implements FetchWotdArchiveUseCase {}

class _MockPrismWallpaperRepository extends Mock implements PrismWallpaperRepository {}

class _TrackingWeeklyChallengesRepo implements WeeklyChallengesRepository {
  final List<String> log = <String>[];
  Completer<ChallengeDetail>? getCompleter;
  Completer<List<WeeklyChallenge>>? pastCompleter;
  int pastCalls = 0;

  ChallengeDetail makeDetail(String id, ChallengeSort sort) => ChallengeDetail(
    challenge: WeeklyChallenge(
      id: id,
      theme: 'Quiet oceans',
      state: ChallengeState.open,
      opensAt: DateTime.utc(2020),
      closesAt: DateTime.utc(2100),
    ),
    entries: <ChallengeEntry>[
      ChallengeEntry(
        id: sort == ChallengeSort.top ? 'top-1' : 'new-1',
        wallId: 'wall-1',
        wallLogicalId: 'logical-1',
        creatorUid: 'creator-1',
        creatorName: 'Maya',
        thumbUrl: '',
        title: sort == ChallengeSort.top ? 'Top pick' : 'Newest pick',
        voteCount: 10,
        approvedAt: DateTime.utc(2026),
        voted: false,
        mine: false,
      ),
    ],
    myEntryCount: 0,
  );

  final List<WeeklyChallenge> pastList = <WeeklyChallenge>[
    WeeklyChallenge(
      id: '2026-10-19',
      theme: 'Past theme',
      state: ChallengeState.archived,
      opensAt: DateTime.utc(2026, 10, 19),
      closesAt: DateTime.utc(2026, 10, 26),
    ),
  ];

  @override
  Future<ChallengeDetail> get(String challengeId, ChallengeSort sort) async {
    log.add('get:$challengeId:${sort.name}');
    if (getCompleter != null) return getCompleter!.future;
    return makeDetail(challengeId, sort);
  }

  @override
  Future<List<WeeklyChallenge>> list({required bool past}) async {
    log.add('list:${past ? 'past' : 'open'}');
    if (past) {
      pastCalls++;
      if (pastCompleter != null) return pastCompleter!.future;
      return pastList;
    }
    return const <WeeklyChallenge>[];
  }

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async =>
      (voted: vote, voteCount: vote ? 11 : 10);
}

class _GateBlockRepo extends FakeUserBlockRepository {
  _GateBlockRepo() : super.pending();

  bool loadStarted = false;
  final Completer<BlockedCreators> gate = Completer<BlockedCreators>();

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    loadStarted = true;
    return gate.future.then((BlockedCreators blocked) {
      if (blocked case KnownBlockedCreators(:final Set<String> uids)) completeInitial(uids);
      return blocked;
    });
  }
}

class _GateFirestoreClient extends FakeFirestoreClient {
  _GateFirestoreClient({super.docs});

  bool pointerStarted = false;
  final Completer<void> pointerGate = Completer<void>();

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    pointerStarted = true;
    await pointerGate.future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

WotdPastPick _pastPick(int index, {int titleLen = 24}) => WotdPastPick(
  date: DateTime.utc(2026).add(Duration(days: index)),
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'wall-$index',
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/wall-$index.jpg',
      thumbnailUrl: 'https://example.com/wall-$index-thumb.jpg',
      authorName: 'Artist $index',
      authorUid: 'uid-$index',
    ),
    title: 'T' * titleLen,
    review: true,
    firestoreDocumentId: 'doc-$index',
  ),
);

List<Map<String, Object?>> _legacySelectArchiveEntries(List<WotdPastPick> picks, {required int maxBytes}) {
  final List<Map<String, Object?>> cachedPicks = <Map<String, Object?>>[];
  for (final WotdPastPick pick in picks.take(100)) {
    final Map<String, Object?> entry = <String, Object?>{
      'dateUtc': pick.date.toUtc().toIso8601String(),
      'item': encodeFeedItem(PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper)),
    };
    final List<Map<String, Object?>> candidate = <Map<String, Object?>>[...cachedPicks, entry];
    final Map<String, Object?> wrappedSnapshot = <String, Object?>{
      'cachedAtUtc': '9999-12-31T23:59:59.999999Z',
      'ttlHours': 24,
      'payload': <String, Object?>{'picks': candidate},
    };
    if (utf8.encode(jsonEncode(wrappedSnapshot)).length <= maxBytes) {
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

void main() {
  setUpAll(() {
    registerFallbackValue(const NoParams());
  });

  group('Core rendering & formatting optimizations', () {
    testWidgets('Glint triggers 0 widget rebuilds across 1 second of 60fps animation', (WidgetTester tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: Glint(mood: GlintMood.celebrate)),
        ),
      );

      final Element glintElement = tester.element(find.byType(Glint));
      final Element poseElement = tester.element(find.byType(GlintPose));
      final Element paintElement = tester.element(
        find.descendant(of: find.byType(Glint), matching: find.byType(CustomPaint)),
      );
      final Widget initialPose = poseElement.widget;
      final Widget initialPaint = paintElement.widget;

      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(glintElement.dirty, isFalse);
      expect(identical(poseElement.widget, initialPose), isTrue);
      expect(identical(paintElement.widget, initialPaint), isTrue);
      expect(tester.widget<GlintPose>(find.byType(GlintPose)).seconds, greaterThan(0.9));
    });

    testWidgets('PrismLoader triggers 0 CustomPaint widget rebuilds across looping animation', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: Center(child: PrismLoader())));
      final Element paintElement = tester.element(
        find.descendant(of: find.byType(PrismLoader), matching: find.byType(CustomPaint)),
      );
      final Widget initialPaint = paintElement.widget;

      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(identical(paintElement.widget, initialPaint), isTrue);
    });

    testWidgets('PrismPage crossing scroll threshold does not rebuild its body', (WidgetTester tester) async {
      int bodyBuilds = 0;
      final ScrollController controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PrismPage(
            title: 'Settings',
            showBack: false,
            body: Builder(
              builder: (BuildContext context) {
                bodyBuilds++;
                return ListView.builder(
                  controller: controller,
                  itemCount: 30,
                  itemBuilder: (_, int i) => SizedBox(height: 60, child: Text('Item $i')),
                );
              },
            ),
          ),
        ),
      );
      expect(bodyBuilds, 1);

      controller.jumpTo(120);
      await tester.pump();
      expect(find.byWidgetPredicate((Widget w) => w is AnimatedOpacity && w.opacity == 1), findsOneWidget);
      expect(bodyBuilds, 1, reason: 'Crossing pixels > 2 must only rebuild the 1px divider');

      controller.jumpTo(0);
      await tester.pump();
      expect(find.byWidgetPredicate((Widget w) => w is AnimatedOpacity && w.opacity == 0), findsOneWidget);
      expect(bodyBuilds, 1);
    });

    testWidgets('PulsePlaceholder reuses the same Animation instance when parent rebuilds with unchanged theme', (
      WidgetTester tester,
    ) async {
      final List<Animation<double>> observed = <Animation<double>>[];
      Widget host(int tick) => MaterialApp(
        home: PulsePlaceholder(
          builder: (BuildContext context, Color _) {
            return SizedBox(width: 20.0 + tick, height: 20, child: const PulseFill());
          },
        ),
      );

      await tester.pumpWidget(host(0));
      final AnimatedBuilder firstBuilder = tester.widget<AnimatedBuilder>(
        find.descendant(of: find.byType(PulseFill), matching: find.byType(AnimatedBuilder)),
      );
      await tester.pumpWidget(host(1));
      final AnimatedBuilder secondBuilder = tester.widget<AnimatedBuilder>(
        find.descendant(of: find.byType(PulseFill), matching: find.byType(AnimatedBuilder)),
      );
      expect(observed, isEmpty);
      expect(identical(firstBuilder.listenable, secondBuilder.listenable), isTrue);
    });

    test('formatLocalizedNumber matches fresh NumberFormat.decimalPattern across all supported locales', () {
      const List<int> samples = <int>[-1234567, -1, 0, 7, 999, 1000, 12345, 987654321];
      for (final Locale locale in AppLocalizations.supportedLocales) {
        final AppLocalizations l10n = lookupAppLocalizations(locale);
        final NumberFormat oracle = NumberFormat.decimalPattern(l10n.localeName);
        for (final int value in samples) {
          expect(formatLocalizedNumber(value, l10n), oracle.format(value), reason: '${l10n.localeName}: $value');
          expect(groupedXp(value, l10n), oracle.format(value), reason: 'groupedXp ${l10n.localeName}: $value');
        }
      }
    });

    test('readableGlowStop cache matches uncached contrast stepping across themes and glow styles', () {
      for (final ThemeData theme in <ThemeData>[kLightTheme, kDarkTheme]) {
        final ColorScheme cs = theme.colorScheme;
        for (final ShopItem item in shopCatalog.where((ShopItem i) => i.kind == ShopItemKind.nameGlow)) {
          for (final Color stop in glowStyle(item.id).colors) {
            final Color expected = _uncachedReadableGlowStop(stop, cs.onSurface, cs.surface);
            final Color first = readableGlowStop(stop, cs.onSurface, cs.surface);
            final Color second = readableGlowStop(stop, cs.onSurface, cs.surface);
            expect(first, expected, reason: '${theme.brightness} ${item.id}');
            expect(second, expected, reason: '${theme.brightness} ${item.id} cached');
          }
        }
      }
    });
  });

  group('Spin Wheel rendering optimizations', () {
    testWidgets('CoinBurst renders coins without per-coin Opacity saveLayer wrappers', (WidgetTester tester) async {
      final AnimationController controller = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 700),
      )..value = 0.5;
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: CoinBurst(animation: controller, radius: 120)),
          ),
        ),
      );
      expect(find.descendant(of: find.byType(CoinBurst), matching: find.byType(Opacity)), findsNothing);
      expect(find.descendant(of: find.byType(CoinBurst), matching: find.byType(Image)), findsNWidgets(10));
    });

    testWidgets('WheelMachine landing dimAnimation uses FadeTransition overlay without rebuilding WheelFace', (
      WidgetTester tester,
    ) async {
      final ValueNotifier<double> theta = ValueNotifier<double>(0);
      final ValueNotifier<double> flapper = ValueNotifier<double>(0);
      final ValueNotifier<BulbFrame> bulbs = ValueNotifier<BulbFrame>(const BulbFrame());
      final AnimationController dim = AnimationController(vsync: tester, duration: const Duration(milliseconds: 400));
      addTearDown(() {
        theta.dispose();
        flapper.dispose();
        bulbs.dispose();
        dim.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: WheelMachine(
                segments: defaultWheel,
                geometry: const WheelGeometry(280),
                theta: theta,
                flapper: flapper,
                bulbs: bulbs,
                winner: 2,
                dimAnimation: dim,
              ),
            ),
          ),
        ),
      );

      final Element faceElement = tester.element(find.byType(WheelFace));
      final Widget initialFace = faceElement.widget;
      expect(find.descendant(of: find.byType(WheelMachine), matching: find.byType(FadeTransition)), findsOneWidget);

      dim.forward();
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(identical(faceElement.widget, initialFace), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Wall of the Day O(N) serialization, concurrency & cached-first', () {
    test('O(N) selectArchiveEntriesWithinBudget matches legacy O(N^2) byte-for-byte including oversized skip', () {
      final List<WotdPastPick> picks = <WotdPastPick>[
        _pastPick(0, titleLen: 600000), // Oversized: must be skipped, not abort
        for (int i = 1; i <= 25; i++) _pastPick(i, titleLen: 35000),
      ];

      final List<Map<String, Object?>> fast = WallOfTheDayRepositoryImpl.selectArchiveEntriesWithinBudget(picks);
      final List<Map<String, Object?>> legacy = _legacySelectArchiveEntries(
        picks,
        maxBytes: FeedCacheLocalDataSource.maxSnapshotBytes,
      );

      expect(fast.length, legacy.length);
      expect(jsonEncode(fast), jsonEncode(legacy));

      final int totalBytes = utf8
          .encode(
            jsonEncode(<String, Object?>{
              'cachedAtUtc': '9999-12-31T23:59:59.999999Z',
              'ttlHours': 24,
              'payload': <String, Object?>{'picks': fast},
            }),
          )
          .length;
      expect(totalBytes, lessThanOrEqualTo(FeedCacheLocalDataSource.maxSnapshotBytes));
    });

    test('WotdArchiveBloc emits cached picks immediately before network fetch resolves', () async {
      final _MockFetchWotdArchiveUseCase useCase = _MockFetchWotdArchiveUseCase();
      final Completer<Result<List<WotdPastPick>>> network = Completer<Result<List<WotdPastPick>>>();
      final List<WotdPastPick> cached = <WotdPastPick>[_pastPick(1)];
      final List<WotdPastPick> fresh = <WotdPastPick>[_pastPick(2), _pastPick(1)];

      when(() => useCase.readCached()).thenAnswer((_) async => cached);
      when(() => useCase(any())).thenAnswer((_) => network.future);

      final WotdArchiveBloc bloc = WotdArchiveBloc(useCase);
      addTearDown(bloc.close);

      bloc.add(const WotdArchiveEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.picks.map((WotdPastPick p) => p.wallpaper.id), <String>['wall-1']);

      network.complete(Result.success(fresh));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.picks.map((WotdPastPick p) => p.wallpaper.id), <String>['wall-2', 'wall-1']);
    });

    test('WallOfTheDayRepositoryImpl.fetchToday overlaps loadBlockedCreators and pointer read', () async {
      final DateTime day = DateTime.now().toUtc();
      final _GateFirestoreClient firestore = _GateFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.wallOfTheDay: <String, Map<String, dynamic>>{
            'current': <String, dynamic>{'wallId': 'doc-1', 'date': day},
          },
        },
      );
      final _GateBlockRepo blocks = _GateBlockRepo();
      final _MockPrismWallpaperRepository prismRepo = _MockPrismWallpaperRepository();
      when(() => prismRepo.fetchByDocumentId('doc-1')).thenAnswer((_) async => Result.success(_pastPick(1).wallpaper));

      final WallOfTheDayRepositoryImpl repo = WallOfTheDayRepositoryImpl(
        firestore,
        prismRepo,
        blocks,
        feedCacheLocal: FakeFeedCacheLocalDataSource(),
      );

      final Future<Result<Object?>> pending = repo.fetchToday();
      await Future<void>.delayed(Duration.zero);

      expect(blocks.loadStarted, isTrue);
      expect(firestore.pointerStarted, isTrue, reason: 'Pointer read must start before loadBlockedCreators finishes');

      blocks.gate.complete(KnownBlockedCreators(<String>{}));
      firestore.pointerGate.complete();
      final Result<Object?> result = await pending;
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
    });
  });

  group('Daily Flow, Weekly Challenges & Rewards optimizations', () {
    test('DailyMomentCubit skips duplicate refresh when advancing/skipping streak -> chest -> spin', () async {
      final FakeDailyMomentRepository repo = FakeDailyMomentRepository()
        ..pendingReceipt = null
        ..chest = const DailyChestStatus(opened: true, questsLeft: 0, price: 20)
        ..freeSpinAvailable = true;
      final DailyMomentCubit cubit = DailyMomentCubit(repo);
      addTearDown(cubit.close);

      await cubit.start();
      expect(cubit.state.step, DailyMomentStep.spin);
      expect(repo.calls.where((String c) => c == 'refresh'), hasLength(1));
    });

    test(
      'WeeklyChallengesCubit.load runs get & list(past: true) in parallel and preserves state on sort toggle',
      () async {
        AnalyticsRuntime.instance = FakeAppAnalytics();
        addTearDown(AnalyticsRuntime.reset);

        final _TrackingWeeklyChallengesRepo repo = _TrackingWeeklyChallengesRepo();
        final Completer<ChallengeDetail> getGate = Completer<ChallengeDetail>();
        final Completer<List<WeeklyChallenge>> pastGate = Completer<List<WeeklyChallenge>>();
        repo.getCompleter = getGate;
        repo.pastCompleter = pastGate;

        final WeeklyChallengesCubit cubit = WeeklyChallengesCubit(repo);
        addTearDown(cubit.close);

        final Future<void> initialLoad = cubit.load('2026-10-26');
        await Future<void>.delayed(Duration.zero);
        expect(repo.log, containsAll(<String>['get:2026-10-26:top', 'list:past']));

        getGate.complete(repo.makeDetail('2026-10-26', ChallengeSort.top));
        pastGate.complete(repo.pastList);
        await initialLoad;
        expect(repo.pastCalls, 1);

        // Sort switch: detail & past stay preserved (no skeleton wipe), and past is NOT refetched.
        final Completer<ChallengeDetail> sortGate = Completer<ChallengeDetail>();
        repo.getCompleter = sortGate;
        repo.pastCompleter = null;
        final Future<void> sortFuture = cubit.load('2026-10-26', sort: ChallengeSort.newest);
        await Future<void>.delayed(Duration.zero);

        expect(cubit.state.loading, isFalse);
        expect(cubit.state.detail, isNotNull);
        expect(cubit.state.past, hasLength(1));
        expect(cubit.state.sort, ChallengeSort.newest);
        expect(repo.pastCalls, 1, reason: 'Sort toggle must reuse already-loaded past list');

        sortGate.complete(repo.makeDetail('2026-10-26', ChallengeSort.newest));
        await sortFuture;
        expect(cubit.state.detail!.entries.single.id, 'new-1');
      },
    );

    test('WeeklyChallengesRepositoryImpl.get overlaps loadBlockedCreators with callable', () async {
      final _GateBlockRepo blocks = _GateBlockRepo();
      final Completer<Object?> callableGate = Completer<Object?>();
      bool callableStarted = false;

      final WeeklyChallengesRepositoryImpl repo = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(FakeFirestoreClient(), blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (String name, Map<String, Object?> args) {
          callableStarted = true;
          return callableGate.future;
        },
      );

      final Future<ChallengeDetail> pending = repo.get('2026-10-26', ChallengeSort.top);
      await Future<void>.delayed(Duration.zero);

      expect(blocks.loadStarted, isTrue);
      expect(callableStarted, isTrue);

      blocks.gate.complete(KnownBlockedCreators(<String>{}));
      callableGate.complete(<String, Object?>{
        'challenge': <String, Object?>{
          'id': '2026-10-26',
          'theme': 'Quiet oceans',
          'state': 'open',
          'opensAtMs': 1,
          'closesAtMs': 4102444800000,
          'winner': null,
          'reservedDate': null,
          'noWinner': false,
        },
        'entries': <Object?>[],
        'myEntryCount': 0,
        'myAdmittedWallIds': <String>[],
      });

      final ChallengeDetail detail = await pending;
      expect(detail.challenge.id, '2026-10-26');
    });

    testWidgets('CoinHistoryPage paints cached recent transactions from RewardsActivitySection immediately', (
      WidgetTester tester,
    ) async {
      AnalyticsRuntime.instance = FakeAppAnalytics();
      final FakeFirestoreClient firestore = FakeFirestoreClient(
        onQuery: (_) => <FakeDocRow>[
          (
            id: 'tx-1',
            data: <String, dynamic>{
              'userId': 'user-cache',
              'action': 'dailyLogin',
              'delta': 15,
              'balanceBefore': 85,
              'balanceAfter': 100,
              'description': '',
              'createdAt': DateTime.utc(2026, 5),
            },
          ),
        ],
      );
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'user-cache'
        ..loggedIn = true;
      CoinsService.instance.balanceNotifier.value = 100;
      getIt.registerSingleton<FirestoreClient>(firestore);
      addTearDown(() async {
        app_state.prismUser = app_constants.createGuestPrismUser();
        CoinsService.instance.balanceNotifier.value = 0;
        AnalyticsRuntime.reset();
        await getIt.reset();
      });

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: RewardsActivitySection())),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('+15'), findsOneWidget);

      // Opening CoinHistoryPage immediately paints +15 from the cached-first seed without skeleton flash.
      final Completer<List<FakeDocRow>> slow = Completer<List<FakeDocRow>>();
      firestore.onQuery = (_) => throw StateError('unused');
      final _SlowQueryFirestore slowFirestore = _SlowQueryFirestore(slow.future);
      // Verify same client caches; switch to same client returning slow future via CoinHistoryRepository cache check.
      expect(
        CoinHistoryRepository.cachedRecent(user: app_state.prismUser, balance: 100, client: firestore),
        hasLength(1),
      );
      expect(
        CoinHistoryRepository.cachedRecent(user: app_state.prismUser, balance: 101, client: firestore),
        isNull,
        reason: 'Balance change must invalidate cached transactions',
      );
      expect(
        CoinHistoryRepository.cachedRecent(user: app_state.prismUser, balance: 100, client: slowFirestore),
        isNull,
      );

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CoinHistoryPage(),
        ),
      );
      // Even on the very first frame before async query settles, cached row is painted.
      expect(find.text('+15'), findsOneWidget);
      slow.complete(const <FakeDocRow>[]);
    });

    test('RankProgress cached index matches expected sorted milestones', () {
      const EconomyConfig config = EconomyConfig.defaults;
      final RankProgress progress = RankProgress(xp: 500, owned: const <String>{}, config: config);
      for (int i = 1; i < progress.rewards.length; i++) {
        expect(progress.rewards[i].rank.min, greaterThanOrEqualTo(progress.rewards[i - 1].rank.min));
      }
      final RankProgress second = RankProgress(xp: 500, owned: const <String>{}, config: config);
      expect(second.rewards.length, progress.rewards.length);
    });
  });
}

class _SlowQueryFirestore extends FakeFirestoreClient {
  _SlowQueryFirestore(this._future);
  final Future<List<FakeDocRow>> _future;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async =>
      (await _future).map((FakeDocRow row) => map(row.data, row.id)).toList();
}
