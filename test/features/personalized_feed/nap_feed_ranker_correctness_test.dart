import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/premium_wall_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/data/feed_cache/paged_feed_cache.dart';
import 'package:Prism/data/feed_cache/pagination_session.dart';
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/data/repositories/category_feed_repository_impl.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/source_feed_grid.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_tile.dart';
import 'package:Prism/features/drops/biz/bloc/drops_bloc.j.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/drops/views/pages/drops_page.dart';
import 'package:Prism/features/drops/views/widgets/drop_card.dart';
import 'package:Prism/features/drops/views/widgets/drop_wall_tiles.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/wall_mood_rules.dart';
import 'package:Prism/features/moods/domain/wall_mood_rules_data.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_carousel.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/trending/data/repositories/trending_repository_impl.dart';
import 'package:Prism/features/trending/domain/repositories/trending_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import '../drops/drop_fixtures.dart';

class _MockPrism extends Mock implements PrismWallpaperRepository {}

class _MockWallhaven extends Mock implements WallhavenWallpaperRepository {}

class _MockPexels extends Mock implements PexelsWallpaperRepository {}

class _MockDropsRepository extends Mock implements DropsRepository {}

class _MockDropsBloc extends MockBloc<DropsEvent, DropsState> implements DropsBloc {}

class _MockWotdBloc extends MockBloc<WotdEvent, WotdState> implements WotdBloc {}

class _MockCategoryFeedBloc extends MockBloc<CategoryFeedEvent, CategoryFeedState> implements CategoryFeedBloc {}

class _FakeTabsRouter extends ChangeNotifier implements TabsRouter {
  @override
  int get activeIndex => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedTrendingFirestore extends FakeFirestoreClient {
  final Completer<void> pointerStarted = Completer<void>();
  final Completer<void> releasePointer = Completer<void>();

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    if (!pointerStarted.isCompleted) pointerStarted.complete();
    await releasePointer.future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _TrackingBlockRepository extends Fake implements UserBlockRepository {
  int loadCalls = 0;

  @override
  BlockedCreators get blockedCreators => KnownBlockedCreators(const <String>{});

  @override
  Future<BlockedCreators> loadBlockedCreators() async {
    loadCalls++;
    return KnownBlockedCreators(const <String>{});
  }
}

/// Exact legacy O(N^2) byte-budget trim kept here as reference oracle for equivalence tests.
List<Map<String, Object?>> _legacyTrimCategoryItems(
  List<FeedItemEntity> items, {
  required bool hasMore,
  required int ttlHours,
  required int maxItems,
  required int maxSnapshotBytes,
  required DateTime nowUtc,
}) {
  List<FeedItemEntity> current = items;
  final String stamp = nowUtc.toIso8601String();
  while (current.length > maxItems ||
      utf8
              .encode(
                jsonEncode(<String, Object?>{
                  'cachedAtUtc': stamp,
                  'ttlHours': ttlHours,
                  'payload': <String, Object?>{
                    'items': current.map(encodeFeedItem).toList(growable: false),
                    'hasMore': hasMore,
                  },
                }),
              )
              .length >
          maxSnapshotBytes) {
    if (current.isEmpty) break;
    current = current.skip(1).toList(growable: false);
  }
  return current.map(encodeFeedItem).toList(growable: false);
}

/// Legacy List-backed mood matcher oracle for equivalence tests.
List<WallMood> _legacyWallMoodsOf(WallMoodFields wall) {
  final List<Map<String, Object?>> rules = (jsonDecode(wallMoodRulesJson) as List<Object?>)
      .cast<Map<String, Object?>>();
  List<String>? listOf(Map<String, Object?> rule, String key) => (rule[key] as List<Object?>?)?.cast<String>();
  bool matches(Map<String, Object?> rule) {
    final List<String> colors = wall.colors;
    final List<String> tags = wall.tags.map((tag) => tag.trim().toLowerCase()).toList();
    final List<String> labels = wall.visionLabels.map((label) => label.toLowerCase()).toList();
    final List<String> collections = <String>[
      ...wall.collections.map((c) => c.trim().toLowerCase()),
      wall.category.toLowerCase(),
    ];
    final List<String>? anyTag = listOf(rule, 'anyTag');
    if (anyTag != null && !tags.any(anyTag.contains)) return false;
    final List<String>? firstColour = listOf(rule, 'firstColour');
    if (firstColour != null && (colors.isEmpty || !firstColour.contains(colors.first))) return false;
    final List<String>? onlyColours = listOf(rule, 'onlyColours');
    if (onlyColours != null && !colors.every(onlyColours.contains)) return false;
    final int? maxColours = rule['maxColours'] as int?;
    if (maxColours != null && colors.length > maxColours) return false;
    if (rule['minColoursFrom'] case {'colours': final List<Object?> colours, 'count': final int count}) {
      if (colors.where(colours.contains).length < count) return false;
    }
    final List<String>? noColours = listOf(rule, 'noColours');
    if (noColours != null && colors.any(noColours.contains)) return false;
    final List<String>? anyLabel = listOf(rule, 'anyLabel');
    if (anyLabel != null && !labels.any(anyLabel.contains)) return false;
    final List<String>? noLabel = listOf(rule, 'noLabel');
    if (noLabel != null && labels.any(noLabel.contains)) return false;
    final List<String>? anyCollection = listOf(rule, 'anyCollection');
    if (anyCollection != null && !collections.any(anyCollection.contains)) return false;
    final List<String>? spatialTiers = listOf(rule, 'spatialTiers');
    if (spatialTiers != null && !spatialTiers.contains(wall.spatialTier)) return false;
    final List<String>? depthTiers = listOf(rule, 'depthTiers');
    if (depthTiers != null && !depthTiers.contains(wall.depthTier)) return false;
    return true;
  }

  return <WallMood>[
    for (final Map<String, Object?> rule in rules)
      if (WallMood.parse(rule['id']) case final WallMood mood when matches(rule)) mood,
  ];
}

FeedItemEntity _sampleItem(int index, {String padding = ''}) => FeedItemEntity.prism(
  id: 'w-$index',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'w-$index',
      source: WallpaperSource.prism,
      fullUrl: 'https://example.test/walls/w-$index-$padding.jpg',
      thumbnailUrl: 'https://example.test/thumbs/w-$index.jpg',
      authorName: 'Creator $index',
      category: 'Nature',
    ),
    title: 'Wall $index $padding',
  ),
);

void main() {
  setUpAll(() {
    registerFallbackValue(DateTime.utc(2026));
    registerFallbackValue(const DropsEvent.started());
  });

  group('TasteSignalStore & FeedImpressionStore caching + version', () {
    test('TasteSignalStore caches parsed list and bumps version on record, clear, and external writes', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final TasteSignalStore store = TasteSignalStore(settings);
      final int v0 = store.version;
      expect(store.read(), isEmpty);
      expect(store.version, v0);

      await store.record(TasteSignal(action: TasteAction.open, at: DateTime.utc(2026), terms: const <String>['sky']));
      final int v1 = store.version;
      expect(v1, greaterThan(v0));
      final List<TasteSignal> firstRead = store.read();
      final List<TasteSignal> secondRead = store.read();
      expect(identical(firstRead, secondRead), isTrue, reason: 'cached list instance should be reused');

      // External mutation through another store on the same backing SettingsLocalDataSource.
      await TasteSignalStore(
        settings,
      ).record(TasteSignal(action: TasteAction.favourite, at: DateTime.utc(2026, 2), terms: const <String>['ocean']));
      final int v2 = store.version;
      expect(v2, greaterThan(v1));
      expect(store.read(), hasLength(2));

      await store.clear();
      expect(store.version, greaterThan(v2));
      expect(store.read(), isEmpty);
    });

    test('FeedImpressionStore caches parsed structures and bumps version on every mutation', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final FeedImpressionStore store = FeedImpressionStore(settings);
      final DateTime now = DateTime.utc(2026, 6, 1, 12);

      final int v0 = store.version;
      await store.recordShown(<String>['a', 'b'], now);
      final int v1 = store.version;
      expect(v1, greaterThan(v0));

      await store.hide('c', now);
      final int v2 = store.version;
      expect(v2, greaterThan(v1));

      await store.unhide('absent');
      expect(store.version, v2);

      await store.unhide('c');
      final int v3 = store.version;
      expect(v3, greaterThan(v2));

      // External write via a second FeedImpressionStore instance.
      await FeedImpressionStore(settings).hide('ext', now);
      final int v4 = store.version;
      expect(v4, greaterThan(v3));
      expect(store.recentShows(now)['ext'], FeedImpressionStore.hiddenShows);

      await store.clear();
      expect(store.version, greaterThan(v4));
      expect(store.recentShows(now), isEmpty);
    });
  });

  group('CategoryFeedRepositoryImpl O(N) trim & Desktop check caching', () {
    test('trimEncodedCategoryItems matches legacy O(N^2) trim across boundary and UTF-8 cases', () {
      final DateTime fixedNow = DateTime.utc(2026, 10, 15, 12, 30, 45);
      final List<List<FeedItemEntity>> cases = <List<FeedItemEntity>>[
        const <FeedItemEntity>[],
        <FeedItemEntity>[_sampleItem(0)],
        <FeedItemEntity>[_sampleItem(0, padding: 'x' * 5000)],
        <FeedItemEntity>[for (int i = 0; i < 40; i++) _sampleItem(i, padding: '日本語🎨${'a' * (i * 15)}')],
        <FeedItemEntity>[for (int i = 0; i < 260; i++) _sampleItem(i, padding: 'p' * 20)],
      ];

      for (final List<FeedItemEntity> items in cases) {
        for (final int budget in <int>[1024, 4096, 16384, FeedCacheLocalDataSource.maxSnapshotBytes]) {
          final List<Map<String, Object?>> fast = CategoryFeedRepositoryImpl.trimEncodedCategoryItems(
            items,
            hasMore: true,
            ttlHours: 6,
            maxSnapshotBytes: budget,
            nowUtc: fixedNow,
          );
          final List<Map<String, Object?>> legacy = _legacyTrimCategoryItems(
            items,
            hasMore: true,
            ttlHours: 6,
            maxItems: 240,
            maxSnapshotBytes: budget,
            nowUtc: fixedNow,
          );
          expect(fast.length, legacy.length, reason: 'count mismatch for ${items.length} items, budget $budget');
          expect(jsonEncode(fast), jsonEncode(legacy));
        }
      }
    });

    test('getCategories checks the desktop walls once and again when the AI filter changes', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final _MockPrism prism = _MockPrism();
      when(() => prism.fetchDesktopCompanions()).thenAnswer(
        (_) async => Result.success(<PrismWallpaper>[
          for (int i = 0; i < 12; i++)
            PrismWallpaper(
              core: WallpaperCore(
                id: 'd$i',
                source: WallpaperSource.prism,
                fullUrl: 'https://example.test/d$i.jpg',
                thumbnailUrl: 'https://example.test/d$i-t.jpg',
              ),
            ),
        ]),
      );
      final CategoryFeedRepositoryImpl repo = CategoryFeedRepositoryImpl(
        settings,
        FakeFeedCacheLocalDataSource(),
        prism,
        _MockWallhaven(),
        _MockPexels(),
      );

      final first = await repo.getCategories();
      final second = await repo.getCategories();
      expect(first.data!.any((c) => c.searchType == CategorySearchType.desktop), isTrue);
      expect(second.data!.any((c) => c.searchType == CategorySearchType.desktop), isTrue);
      verify(() => prism.fetchDesktopCompanions()).called(1);

      await AiContentFilter.setShowsAi(settings, false);
      await repo.getCategories();
      verify(() => prism.fetchDesktopCompanions()).called(1);
    });
  });

  group('PaginationSession & PagedFeedCache', () {
    test('marks detail: and personalized: keys as ephemeral', () {
      expect(isEphemeralPaginationKey('detail:wall-1:wallhaven'), isTrue);
      expect(isEphemeralPaginationKey('personalized:Nature'), isTrue);
      expect(isEphemeralPaginationKey('Nature'), isFalse);
      expect(isEphemeralPaginationKey('custom:Nature'), isFalse);
    });

    test('non-durable PagedFeedCache advances cursor without writing to disk', () async {
      final FakeFeedCacheLocalDataSource local = FakeFeedCacheLocalDataSource();
      final PagedFeedCache cache = PagedFeedCache(local, source: 'pexels', durable: false);
      await cache.write(
        'personalized:Nature',
        scope: 'nature',
        payload: <String, dynamic>{'photos': <Object?>[]},
        nextPage: 4,
        hasMore: true,
      );
      expect(cache.pageFor('personalized:Nature'), 4);
      expect(cache.hasMore('personalized:Nature'), isTrue);
      expect(local.snapshots, isEmpty);
      expect(local.scopes, isEmpty);
    });
  });

  group('wallMoodsOf equivalence', () {
    test('precompiled Set-backed wallMoodsOf matches legacy List-backed matcher for diverse walls', () {
      final List<WallMoodFields> samples = <WallMoodFields>[
        const WallMoodFields(),
        const WallMoodFields(
          colors: <String>['#0a0a0a', '#111111'],
          tags: <String>[' Dark ', 'AMOLED', 'minimal'],
          visionLabels: <String>['Night', 'Black'],
          collections: <String>[' Dark '],
          category: 'Minimal',
        ),
        const WallMoodFields(
          colors: <String>['#ff0088', '#00ffcc', '#ffff00', '#ff6600'],
          tags: <String>['vibrant', 'neon', 'colorful'],
          visionLabels: <String>['Art', 'Neon'],
          collections: <String>['Vibrant'],
          category: 'Abstract',
        ),
        const WallMoodFields(
          colors: <String>['#ffd1dc', '#e6e6fa'],
          tags: <String>['pastel', 'dreamy', 'soft'],
          visionLabels: <String>['Cloud', 'Sky'],
          collections: <String>['Pastel'],
          category: 'Dreamy',
        ),
        const WallMoodFields(
          colors: <String>['#ffffff'],
          tags: <String>['clean', 'simple'],
          spatialTier: 'high',
          depthTier: 'strong',
        ),
        const WallMoodFields(tags: <String>['duo', 'foldable', 'split'], spatialTier: 'medium', depthTier: 'subtle'),
      ];

      for (final WallMoodFields wall in samples) {
        expect(wallMoodsOf(wall), _legacyWallMoodsOf(wall));
      }
    });
  });

  group('isPremiumWall Set-backed lookup', () {
    test('handles repeated calls, fresh list copies, mutations, whitespace, and empty lists', () {
      final List<String> base = <String>['space', 'abstract', 'neon'];
      expect(isPremiumWall(const <String>[], const <String>['space']), isFalse);
      expect(isPremiumWall(base, const <Object?>[]), isFalse);
      expect(isPremiumWall(base, const <Object?>['  space  ']), isTrue);
      expect(isPremiumWall(base, const <Object?>['nature', null, 42]), isFalse);

      // Fresh copy (just like app_state.premiumCollections returns List.from(...)).
      expect(isPremiumWall(List<String>.from(base), const <Object?>['neon']), isTrue);
      expect(isPremiumWall(List<String>.from(base), const <Object?>['forest']), isFalse);

      // Different contents invalidate cache cleanly.
      final List<String> updated = <String>['forest', 'ocean', 'desert'];
      expect(isPremiumWall(updated, const <Object?>['space']), isFalse);
      expect(isPremiumWall(updated, const <Object?>['ocean']), isTrue);
    });
  });

  group('TrendingRepositoryImpl parallel block load', () {
    test('starts loadBlockedCreators in parallel with trending/current query', () async {
      final _GatedTrendingFirestore firestore = _GatedTrendingFirestore();
      final _TrackingBlockRepository blocks = _TrackingBlockRepository();
      final TrendingRepositoryImpl repo = TrendingRepositoryImpl(
        firestore,
        FakeFeedCacheLocalDataSource(),
        blocks,
        SettingsLocalDataSource(InMemoryLocalStore()),
      );

      final Future<TrendingFetch> pending = repo.fetch();
      await firestore.pointerStarted.future;
      expect(blocks.loadCalls, 1, reason: 'block list load should start before Firestore pointer finishes');

      firestore.releasePointer.complete();
      final TrendingFetch result = await pending;
      expect(result.result.isSuccess, isTrue);
    });
  });

  group('DropsBloc vault gating & DropsPage tick isolation', () {
    setUpFavouriteCounts();

    test('disableVault() skips _fillVault RPCs even with owned past drops', () async {
      final _MockDropsRepository repo = _MockDropsRepository();
      when(() => repo.fetchLive(any())).thenAnswer((_) async => Result.success(dropEntity()));
      when(() => repo.fetchByWeekKey(any())).thenAnswer((_) async => Result.success(null));
      CoinsService.instance.dropsUnlockedNotifier.value = <String, DropUnlock>{
        for (int i = 0; i < 15; i++)
          'W$i': DropUnlock(wallId: 'W$i', weekKey: '2025-W${(i + 1).toString().padLeft(2, '0')}', url: 'https://x/$i'),
      };
      addTearDown(() => CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{});

      final DropsBloc bloc = DropsBloc(repo)..disableVault();
      addTearDown(bloc.close);

      bloc.add(const DropsEvent.started());
      await bloc.stream.firstWhere((s) => s.status == LoadStatus.success);
      await pumpEventQueue();

      expect(bloc.state.drop, isNotNull);
      expect(bloc.state.past, isEmpty);
      verify(() => repo.fetchLive(any())).called(1);
      verifyNever(() => repo.fetchByWeekKey(any()));
    });

    testWidgets('DropCard disables vault loading before starting DropsBloc', (tester) async {
      final _MockDropsBloc bloc = _MockDropsBloc();
      when(() => bloc.close()).thenAnswer((_) async {});
      whenListen(bloc, const Stream<DropsState>.empty(), initialState: DropsState.initial());
      getIt.registerFactory<DropsBloc>(() => bloc);
      EconomyConfig.current = EconomyConfig.defaults;
      addTearDown(() async {
        EconomyConfig.current = EconomyConfig.defaults;
        await getIt.reset();
      });

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DropCard()),
        ),
      );
      await tester.pump();

      verify(() => bloc.disableVault()).called(1);
      verify(() => bloc.add(const DropsEvent.started())).called(1);
    });

    testWidgets('DropsPage minute tick updates DropTimeTag without rebuilding DropWallGrid', (tester) async {
      final _MockDropsBloc bloc = _MockDropsBloc();
      final StreamController<DropsState> controller = StreamController<DropsState>.broadcast(sync: true);
      final DateTime t0 = DateTime(2026, 10, 20, 12);
      final DropEntity liveDrop = DropEntity(
        weekKey: '2026-W42',
        title: 'Weekly Drop 2026-W42',
        startsAt: t0.subtract(const Duration(days: 1)),
        endsAt: t0.add(const Duration(hours: 5, minutes: 20)),
        priceWall: 30,
        pricePack: 100,
        count: 4,
        walls: dropEntity().walls,
      );
      final DropsState initial = DropsState(status: LoadStatus.success, now: t0, drop: liveDrop);
      when(() => bloc.close()).thenAnswer((_) async {});
      whenListen(bloc, controller.stream, initialState: initial);
      getIt.registerFactory<DropsBloc>(() => bloc);
      app_state.prismUser = app_constants.createGuestPrismUser();
      addTearDown(() async {
        await controller.close();
        await getIt.reset();
      });

      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DropsPage(),
        ),
      );
      await tester.pump();

      expect(find.text('Ends in 5h 20m'), findsOneWidget);
      final DropWallGrid gridBefore = tester.widget<DropWallGrid>(find.byType(DropWallGrid));

      controller.add(initial.copyWith(now: t0.add(const Duration(minutes: 1))));
      await tester.pump();

      expect(find.text('Ends in 5h 19m'), findsOneWidget);
      final DropWallGrid gridAfter = tester.widget<DropWallGrid>(find.byType(DropWallGrid));
      expect(identical(gridBefore, gridAfter), isTrue, reason: 'minute tick must not rebuild DropWallGrid');
    });
  });

  group('FeedCarousel zero full-rebuild on page change', () {
    testWidgets('swiping carousel updates FeedCarouselDots without rebuilding CarouselSlider', (tester) async {
      final _MockWotdBloc wotd = _MockWotdBloc();
      when(() => wotd.state).thenReturn(WotdState.initial());
      final _FakeTabsRouter tabsRouter = _FakeTabsRouter();
      addTearDown(tabsRouter.dispose);

      PrismFeedItem wall(String id) =>
          FeedItemEntity.prism(
                id: id,
                wallpaper: PrismWallpaper(
                  core: WallpaperCore(
                    id: id,
                    source: WallpaperSource.prism,
                    fullUrl: '',
                    thumbnailUrl: '',
                    authorName: 'Ana',
                  ),
                ),
              )
              as PrismFeedItem;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: TabsRouterScope(
            controller: tabsRouter,
            stateHash: 0,
            child: Scaffold(
              body: BlocProvider<WotdBloc>.value(
                value: wotd,
                child: FeedCarousel(previewWalls: <PrismFeedItem>[wall('a'), wall('b')]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Let the 1-second initial settle timer finish before measuring page-turn rebuilds.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      final CarouselSlider sliderBefore = tester.widget<CarouselSlider>(find.byType(CarouselSlider));
      expect(tester.widget<FeedCarouselDots>(find.byType(FeedCarouselDots)).current, 0);

      await tester.fling(find.byType(CarouselSlider), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();

      final CarouselSlider sliderAfter = tester.widget<CarouselSlider>(find.byType(CarouselSlider));
      expect(tester.widget<FeedCarouselDots>(find.byType(FeedCarouselDots)).current, 1);
      expect(
        identical(sliderBefore, sliderAfter),
        isTrue,
        reason: 'page turn must only rebuild FeedCarouselDots, not CarouselSlider',
      );
    });
  });

  group('SourceFeedGrid memCacheHeight & crossAxisCount', () {
    setUpFavouriteCounts();

    testWidgets('passes crossAxisCount and memCacheHeight to WallpaperTile', (tester) async {
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      addTearDown(getIt.reset);

      final _MockCategoryFeedBloc bloc = _MockCategoryFeedBloc();
      const FeedItemEntity wall = FeedItemEntity.prism(
        id: 'tile-1',
        wallpaper: PrismWallpaper(
          core: WallpaperCore(id: 'tile-1', source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
        ),
      );
      when(() => bloc.state).thenReturn(
        CategoryFeedState.initial().copyWith(
          status: LoadStatus.success,
          items: const <FeedItemEntity>[wall],
          hasMore: false,
        ),
      );

      WallpaperTile? capturedTile;
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<CategoryFeedBloc>.value(
            value: bloc,
            child: SourceFeedGrid<PrismFeedItem>(
              surface: AnalyticsSurfaceValue.homeWallpaperGrid,
              listName: ScrollListNameValue.wallpaperGrid,
              sourceContextPrefix: 'test',
              itemWrapper: (_, _, tile) {
                capturedTile = tile as WallpaperTile;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(capturedTile, isNotNull);
      expect(capturedTile!.crossAxisCount, greaterThan(0));
      expect(capturedTile!.memCacheHeight, isNotNull);
      expect(capturedTile!.memCacheHeight, greaterThan(0));
    });
  });
}
