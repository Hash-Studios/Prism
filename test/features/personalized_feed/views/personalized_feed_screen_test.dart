import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math' as math;

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_tile.dart';
import 'package:Prism/features/creator_directory/biz/creator_directory_cubit.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_repository.dart';
import 'package:Prism/features/creator_directory/views/widgets/creators_section.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/views/widgets/editors_choice_row.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/moods/biz/mood_walls_cubit.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/repositories/mood_repository.dart';
import 'package:Prism/features/moods/views/widgets/mood_row.dart';
import 'package:Prism/features/navigation/views/widgets/prism_top_app_bar.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/following_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/popular_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/personalized_feed/views/pages/personalized_feed_screen.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_carousel.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_hero_card.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_loading_more.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/features/personalized_feed/views/widgets/home_feed_tab_bar.dart';
import 'package:Prism/features/personalized_feed/views/widgets/paged_chip_sliver.dart';
import 'package:Prism/features/prism_feed/biz/bloc/latest_feed_bloc.j.dart';
import 'package:Prism/features/prism_feed/biz/bloc/paged_feed_bloc.j.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:Prism/features/session/data/repositories/session_repository_impl.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/trending/biz/bloc/trending_bloc.j.dart';
import 'package:Prism/features/trending/domain/usecases/fetch_trending_usecase.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/features/wallpaper_history/views/widgets/pick_up_row.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:bloc_test/bloc_test.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_floating_bottom_bar/flutter_floating_bottom_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/app_fonts.dart';
import '../../../support/coins_test_backend.dart';
import '../../../support/empty_editors_choice_repository.dart';
import '../../../support/empty_weekly_challenges_repository.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/favourite_test_scope.dart';
import '../../../support/in_memory_local_store.dart';
import '../../creator_directory/creator_directory_test_support.dart';
import '../../editors_choice/fake_editors_choice_repository.dart';

class _MockFetchUseCase extends Mock implements FetchPersonalizedFeedUseCase {}

class _MockFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _MockPrismRepository extends Mock implements PrismWallpaperRepository {}

class _FakeMoodRepository implements MoodRepository {
  final StreamController<void> visibility = StreamController<void>.broadcast(sync: true);

  @override
  Stream<void> watchVisibilityChanges() => visibility.stream;

  List<MoodList> moods = const <MoodList>[];
  final List<List<String>> fetchedWallIds = <List<String>>[];
  Completer<List<MoodList>>? pendingMoods;

  @override
  Future<List<MoodList>> fetchMoods() => pendingMoods?.future ?? Future<List<MoodList>>.value(moods);

  @override
  Future<List<PrismWallpaper>> fetchMoodWalls(List<String> ids, {bool keepOrder = false}) async {
    fetchedWallIds.add(ids);
    return const <PrismWallpaper>[];
  }
}

class _MockFetchTrending extends Mock implements FetchTrendingUseCase {}

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _MockWotdBloc extends MockBloc<WotdEvent, WotdState> implements WotdBloc {}

class _MockFavouriteBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState> implements FavouriteWallsBloc {}

class _MockPagedFeedBloc extends MockBloc<PagedFeedEvent, PagedFeedState> implements PagedFeedBloc {
  @override
  AnalyticsSurfaceValue get surface => AnalyticsSurfaceValue.homeLatestGrid;

  @override
  String get sourceContext => 'home_latest_grid';
}

class _MockNotificationsBloc extends MockBloc<InAppNotificationsEvent, InAppNotificationsState>
    implements InAppNotificationsBloc {}

FeedItemEntity _item(
  String id, {
  List<String>? collections,
  bool isAiGenerated = false,
  Map<String, Object?>? aiMetadata,
}) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: '', authorEmail: '$id@x.com'),
    collections: collections,
    isAiGenerated: isAiGenerated,
    aiMetadata: aiMetadata,
  ),
);

PrismWallpaper _wall(
  String id, {
  DateTime? boostedUntil,
  bool isAiGenerated = false,
  Map<String, Object?>? aiMetadata,
}) => PrismWallpaper(
  core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: '', authorEmail: '$id@x.com'),
  boostedUntil: boostedUntil,
  isAiGenerated: isAiGenerated,
  aiMetadata: aiMetadata,
);

PersonalizedFeedPage _page(
  List<String> ids, {
  bool hasMore = false,
  bool isStale = false,
  Set<String> premium = const <String>{},
}) => PersonalizedFeedPage(
  items: ids
      .map((id) => _item(id, collections: premium.contains(id) ? const <String>['mesh gradients'] : null))
      .toList(),
  hasMore: hasMore,
  isStale: isStale,
  usedKeys: ids,
);

class _FakeDropsRepository implements DropsRepository {
  @override
  Future<Result<DropEntity?>> fetchLive(DateTime now) async => Result.success<DropEntity?>(null);

  @override
  Future<Result<DropEntity?>> fetchByWeekKey(String weekKey) async => Result.success<DropEntity?>(null);

  @override
  Future<Result<String>> rename(String weekKey, String title) async => Result.success(title);
}

void main() {
  setUpFavouriteCounts();
  List<String> recordHaptics(WidgetTester tester) {
    const MethodChannel channel = MethodChannel('prism/haptics');
    final bool wasEnabled = PrismHaptics.enabled;
    PrismHaptics.enabled = true;
    final List<String> events = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'play') events.add(call.arguments! as String);
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      PrismHaptics.enabled = wasEnabled;
    });
    return events;
  }

  late _MockFetchUseCase fetchUseCase;
  late _MockFeedRepository feedRepository;
  late _MockPrismRepository prismRepository;
  late _MockFetchTrending fetchTrending;
  late _MockCacheManager cache;
  late _FakeMoodRepository moodRepository;
  late FakeUserBlockRepository blockRepository;

  setUpAll(() async {
    await loadAppFontsForTest();
    registerFallbackValue(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    registerFallbackValue(_item('fallback'));
    registerFallbackValue(const NoParams());
  });

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    fetchUseCase = _MockFetchUseCase();
    feedRepository = _MockFeedRepository();
    prismRepository = _MockPrismRepository();
    cache = _MockCacheManager();
    moodRepository = _FakeMoodRepository();
    blockRepository = FakeUserBlockRepository.pending();
    PrismImageCache.testOverride = cache;
    when(
      () => cache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => Stream<FileResponse>.error(const SocketException('offline')));
    when(() => feedRepository.readCached()).thenAnswer((_) async => null);
    when(() => feedRepository.readCachedFollowing()).thenAnswer((_) async => null);
    when(() => feedRepository.readCachedPopular()).thenAnswer((_) async => null);
    when(() => feedRepository.recordShown(any())).thenAnswer((_) async {});
    when(() => feedRepository.lessLikeThis(any())).thenAnswer((_) async {});
    when(() => feedRepository.undoLessLikeThis(any())).thenAnswer((_) async {});
    when(
      () => feedRepository.fetchFollowing(
        page: any(named: 'page'),
        forceRefresh: any(named: 'forceRefresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async => Result.success(_page(<String>[])));
    when(
      () => feedRepository.fetchPopular(
        forceRefresh: any(named: 'forceRefresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async => Result.success(_page(<String>['pop1', 'pop2'])));
    when(
      () => prismRepository.fetchFeed(
        refresh: any(named: 'refresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async => Result.success(<PrismWallpaper>[_wall('late1')]));
    when(() => prismRepository.hasMore).thenReturn(false);
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], hasMore: true)));
    fetchTrending = _MockFetchTrending();
    when(
      () => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => TrendingFetch.success(<PrismWallpaper>[]));
    app_state.prismUser = _user(loggedIn: true);
    getIt.registerFactory<WeeklyChallengesCubit>(() => WeeklyChallengesCubit(const EmptyWeeklyChallengesRepository()));
    getIt
      ..registerFactory<PersonalizedFeedBloc>(
        () => PersonalizedFeedBloc(fetchUseCase, feedRepository, blockRepository, _FakeDropsRepository()),
      )
      ..registerFactory<LatestFeedBloc>(() => LatestFeedBloc(prismRepository))
      ..registerFactory<FollowingFeedBloc>(() => FollowingFeedBloc(feedRepository))
      ..registerFactory<PopularFeedBloc>(() => PopularFeedBloc(feedRepository))
      ..registerFactory<TrendingBloc>(() => TrendingBloc(fetchTrending, FakeUserBlockRepository.pending()))
      ..registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()))
      ..registerSingleton<UserBlockRepository>(blockRepository)
      ..registerLazySingleton<MoodsCubit>(() => MoodsCubit(moodRepository))
      ..registerFactory<MoodWallsCubit>(() => MoodWallsCubit(moodRepository))
      ..registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(const EmptyEditorsChoiceRepository()));
    registerCreatorDirectoryFakes();
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    PrismImageCache.testOverride = null;
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    bool disableAnimations = false,
    TextDirection textDirection = TextDirection.ltr,
    ValueListenable<bool>? reduceMotionSignal,
    bool tickersEnabled = true,
    WallOfTheDayEntity? wotdEntity,
    VoidCallback? onTuneTap,
    DateTime? sessionStartedAt,
    Size viewSize = const Size(600, 3000),
    Size? mediaSize,
    double statusBar = 0,
    BottomBarController? bottomBar,
  }) async {
    // Tall by default, so the header, the carousel and the first rows of tiles are all on screen.
    tester.view.physicalSize = viewSize;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: statusBar);
    tester.view.viewPadding = FakeViewPadding(top: statusBar);
    addTearDown(tester.view.reset);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final wotd = _MockWotdBloc();
    when(() => wotd.state).thenReturn(
      WotdState.initial().copyWith(
        status: wotdEntity == null ? LoadStatus.initial : LoadStatus.success,
        entity: wotdEntity,
      ),
    );
    final favourites = _MockFavouriteBloc();
    when(() => favourites.state).thenReturn(FavouriteWallsState.initial());
    final notifications = _MockNotificationsBloc();
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        builder: (context, child) {
          Widget withMotion(bool reduceMotion) => MediaQuery(
            data: MediaQuery.of(context).copyWith(size: mediaSize, disableAnimations: reduceMotion),
            child: Directionality(textDirection: textDirection, child: favouriteTestBuilder(context, child)),
          );
          final ValueListenable<bool>? signal = reduceMotionSignal;
          return signal == null
              ? withMotion(disableAnimations)
              : ValueListenableBuilder<bool>(valueListenable: signal, builder: (_, value, _) => withMotion(value));
        },
        home: Scaffold(
          body: TickerMode(
            enabled: tickersEnabled,
            child: MultiBlocProvider(
              providers: [
                BlocProvider<WotdBloc>.value(value: wotd),
                BlocProvider<FavouriteWallsBloc>.value(value: favourites),
                BlocProvider<InAppNotificationsBloc>.value(value: notifications),
              ],
              child: Builder(
                builder: (context) {
                  final Widget feed = PersonalizedFeedScreen(onTuneTap: onTuneTap, sessionStartedAt: sessionStartedAt);
                  return bottomBar == null
                      ? feed
                      : BottomBar(
                          controller: bottomBar,
                          showIcon: false,
                          body: feed,
                          child: const SizedBox(height: 60),
                        );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Finder tab(String label) => find.widgetWithText(Tab, label);

  /// The tabs scroll sideways when they are wider than the screen, so bring one into view before the tap.
  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.ensureVisible(tab(label));
    await tester.pump();
    await tester.tap(tab(label));
  }

  PersonalizedFeedBloc feedBloc(WidgetTester tester) =>
      tester.element(find.byType(CustomScrollView)).read<PersonalizedFeedBloc>();

  CreatorDirectoryCubit homeCreatorsCubit(WidgetTester tester) => tester
      .element(find.byType(BlocBuilder<CreatorDirectoryCubit, CreatorDirectoryState>, skipOffstage: false))
      .read<CreatorDirectoryCubit>();

  PublicProfileBloc homeProfileBloc(WidgetTester tester) => tester
      .element(find.byType(BlocListener<PublicProfileBloc, PublicProfileState>, skipOffstage: false))
      .read<PublicProfileBloc>();

  Future<void> expectCreatorsRefreshPreservesSection(WidgetTester tester, {required bool hasMoodChunk}) async {
    final FakeCreatorDirectoryRepository directory =
        getIt<CreatorDirectoryRepository>() as FakeCreatorDirectoryRepository;
    blockRepository.completeInitial(<String>{});
    directory.pages[(null, null)] = creatorPage(<DirectoryCreator>[directoryCreator('a')]);
    moodRepository.moods = hasMoodChunk
        ? <MoodList>[MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i'))]
        : const <MoodList>[];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester, viewSize: const Size(600, 9000));

    final CreatorDirectoryCubit cubit = homeCreatorsCubit(tester);
    final PublicProfileBloc profileBloc = homeProfileBloc(tester);
    expect(directory.fetchCalls, hasLength(1));
    expect(find.text('Creators to follow', skipOffstage: false), findsOneWidget);

    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await _settle(tester);
    await tester.pump();

    expect(directory.fetchCalls, hasLength(2));
    expect(find.text('Creators to follow', skipOffstage: false), findsOneWidget);
    expect(
      <Object?>[identical(homeCreatorsCubit(tester), cubit), identical(homeProfileBloc(tester), profileBloc)],
      <Object?>[true, true],
    );
  }

  testWidgets('the pickup row excludes this session and recomputes after clear and disable', (tester) async {
    final settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(AppSessionTracker.sessionCountKey, 1);
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    final viewed = RecentlyViewedStore(settings);
    getIt.registerSingleton<RecentlyViewedStore>(viewed);
    getIt.registerSingleton<SyncedHistoryStore>(SyncedHistoryStore(settings, FakeFirestoreClient(), ownerId: () => ''));
    final sessionStart = DateTime(2026, 10, 29, 10);
    Future<void> seed() async {
      for (var i = 0; i < 8; i++) {
        await viewed.record(
          HistoryWall.tryCreate(
            id: 'pickup-$i',
            source: WallpaperSource.prism,
            thumbnailUrl: 'https://example.com/pickup-$i-thumb.jpg',
            action: HistoryAction.view,
            at: sessionStart.add(Duration(minutes: i < 4 ? -60 - i : i)),
          )!,
        );
      }
    }

    await seed();
    await pumpScreen(tester, sessionStartedAt: sessionStart);
    expect(tester.widget<PickUpRow>(find.byType(PickUpRow)).walls.map((wall) => wall.id), [
      'pickup-0',
      'pickup-1',
      'pickup-2',
      'pickup-3',
    ]);

    await viewed.clear();
    await tester.pump();
    expect(find.byType(PickUpRow), findsNothing);

    await seed();
    await tester.pump();
    expect(find.byType(PickUpRow), findsOneWidget);
    await viewed.setEnabled(false);
    await tester.pump();
    expect(find.byType(PickUpRow), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the pickup row hides when the session changes without clearing viewed history', (tester) async {
    final settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(AppSessionTracker.sessionCountKey, 1);
    getIt.registerSingleton<SessionRepository>(SessionRepositoryImpl(SessionLocalDataSource(InMemoryLocalStore())));
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    final viewed = RecentlyViewedStore(settings);
    getIt.registerSingleton<RecentlyViewedStore>(viewed);
    getIt.registerSingleton<SyncedHistoryStore>(SyncedHistoryStore(settings, FakeFirestoreClient()));
    final sessionStart = DateTime(2026, 10, 29, 10);
    final PrismUsersV2 account = app_constants.createGuestPrismUser()
      ..id = 'first'
      ..loggedIn = true;
    app_state.prismUser = account;
    for (var i = 0; i < 4; i++) {
      await viewed.record(
        HistoryWall.tryCreate(
          id: 'pickup-$i',
          source: WallpaperSource.prism,
          thumbnailUrl: 'https://example.com/pickup-$i-thumb.jpg',
          action: HistoryAction.view,
          at: sessionStart.subtract(Duration(hours: i + 1)),
        )!,
      );
    }

    await pumpScreen(tester, sessionStartedAt: sessionStart);
    expect(find.byType(PickUpRow), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.pump();
    await tester.pump();
    expect(find.byType(PickUpRow), findsNothing);

    app_state.prismUser = account;
    await tester.pump();
    await tester.pump();
    expect(find.byType(PickUpRow), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shows the five tabs in the header, with For you chosen', (tester) async {
    await pumpScreen(tester);

    final List<String> labels = <String>['For you', 'Following', 'Trending', 'Latest', 'Popular'];
    final List<double> lefts = labels.map((label) => tester.getTopLeft(find.text(label)).dx).toList();
    expect(find.byType(Tab), findsNWidgets(5));
    expect(lefts, <double>[...lefts]..sort());
    expect(feedBloc(tester).state.chip, HomeFeedChip.forYou);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    expect(find.byType(WallpaperTile), findsWidgets);
  });

  testWidgets('the mood chips show on For you and not on Latest', (tester) async {
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
      MoodList(mood: WallMood.minimal, wallIds: List<String>.generate(12, (i) => 'm$i')),
    ];
    await pumpScreen(tester);

    expect(find.text('Dreamy'), findsWidgets);

    await tapTab(tester, 'Latest');
    await _settle(tester);

    expect(find.text('Dreamy'), findsNothing);
  });

  testWidgets('feed settings changes reload the visible mood row walls', (tester) async {
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
    ];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester);

    expect(moodRepository.fetchedWallIds, hasLength(1));

    personalizedFeedSettingsRevision.value++;
    await _settle(tester);

    expect(moodRepository.fetchedWallIds, hasLength(2));
  });

  testWidgets('For you filters stale AI flag and metadata from its carousel and grid', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[
            _item('for-you-flagged', isAiGenerated: true),
            _item('for-you-metadata', aiMetadata: const <String, Object?>{'model': 'legacy'}),
            for (int i = 0; i < 6; i++) _item('for-you-human-$i'),
          ],
          hasMore: false,
        ),
      ),
    );

    await pumpScreen(tester);

    final FeedCarousel carousel = tester.widget<FeedCarousel>(find.byType(FeedCarousel));
    expect(carousel.previewWalls.map((item) => item.id), <String>[
      'for-you-human-0',
      'for-you-human-1',
      'for-you-human-2',
      'for-you-human-3',
    ]);
    expect(find.byKey(const ValueKey<String>('for-you-human-4')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('for-you-flagged')), findsNothing);
    expect(find.byKey(const ValueKey<String>('for-you-metadata')), findsNothing);
  });

  testWidgets('hiding AI immediately removes mixed cached content from every loaded tab', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await setShowAiWallpapers(settings, true);
    PersonalizedFeedPage mixedPage(String prefix) => PersonalizedFeedPage(
      items: <FeedItemEntity>[
        _item('$prefix-human'),
        _item('$prefix-flagged', isAiGenerated: true),
        _item('$prefix-metadata', aiMetadata: const <String, Object?>{'model': 'legacy'}),
      ],
      hasMore: false,
    );

    when(
      () => feedRepository.fetchFollowing(
        page: any(named: 'page'),
        forceRefresh: any(named: 'forceRefresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async {
      if (!settings.get<bool>('showAiWallpapers', defaultValue: true)) {
        return Result.error(const NetworkFailure('offline'));
      }
      return Result.success(mixedPage('following'));
    });
    when(
      () => feedRepository.fetchPopular(
        forceRefresh: any(named: 'forceRefresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async {
      if (!settings.get<bool>('showAiWallpapers', defaultValue: true)) {
        return Result.error(const NetworkFailure('offline'));
      }
      return Result.success(mixedPage('popular'));
    });
    when(
      () => prismRepository.fetchFeed(
        refresh: any(named: 'refresh'),
        allowSavedFallback: any(named: 'allowSavedFallback'),
      ),
    ).thenAnswer((_) async {
      if (!settings.get<bool>('showAiWallpapers', defaultValue: true)) {
        return Result.error(const NetworkFailure('offline'));
      }
      return Result.success(<PrismWallpaper>[
        _wall('latest-human'),
        _wall('latest-flagged', isAiGenerated: true),
        _wall('latest-metadata', aiMetadata: const <String, Object?>{'model': 'legacy'}),
      ]);
    });
    when(() => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh'))).thenAnswer((_) async {
      if (!settings.get<bool>('showAiWallpapers', defaultValue: true)) {
        return TrendingFetch.error(const NetworkFailure('offline'));
      }
      return TrendingFetch.success(<PrismWallpaper>[
        _wall('trending-human'),
        _wall('trending-flagged', isAiGenerated: true),
        _wall('trending-metadata', aiMetadata: const <String, Object?>{'model': 'legacy'}),
      ]);
    });

    await pumpScreen(tester);
    for (final String label in <String>['Latest', 'Following', 'Popular', 'Trending']) {
      await tapTab(tester, label);
      await _settle(tester);
      final String prefix = label.toLowerCase();
      expect(find.byKey(ValueKey<String>('$prefix-human')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('$prefix-flagged')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('$prefix-metadata')), findsOneWidget);
    }

    await setShowAiWallpapers(settings, false);
    await _settle(tester);

    for (final (String label, String prefix) in <(String, String)>[
      ('Latest', 'latest'),
      ('Following', 'following'),
      ('Popular', 'popular'),
      ('Trending', 'trending'),
    ]) {
      await tapTab(tester, label);
      await _settle(tester);
      expect(find.byKey(ValueKey<String>('$prefix-human')), findsOneWidget, reason: '$label keeps human content');
      expect(find.byKey(ValueKey<String>('$prefix-flagged')), findsNothing, reason: '$label hides the AI flag');
      expect(find.byKey(ValueKey<String>('$prefix-metadata')), findsNothing, reason: '$label hides AI metadata');
    }
  });

  testWidgets('continues past an AI-only page by itself and retries a failed next page', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    int pageTwoCalls = 0;
    when(
      () => feedRepository.fetchFollowing(
        page: any(named: 'page'),
        forceRefresh: any(named: 'forceRefresh'),
      ),
    ).thenAnswer((invocation) async {
      final int page = invocation.namedArguments[#page] as int;
      if (page == 1) {
        return Result.success(
          PersonalizedFeedPage(
            items: <FeedItemEntity>[
              _item('following-hidden-flag', isAiGenerated: true),
              _item('following-hidden-metadata', aiMetadata: const <String, Object?>{'model': 'legacy'}),
            ],
            hasMore: true,
          ),
        );
      }
      pageTwoCalls++;
      if (pageTwoCalls == 1) return Result.error(const NetworkFailure('offline'));
      return Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[_item('following-human')], hasMore: false));
    });

    await pumpScreen(tester);
    await tapTab(tester, 'Following');
    await _settle(tester);

    expect(find.byKey(const ValueKey<String>('following-hidden-flag')), findsNothing);
    expect(find.byKey(const ValueKey<String>('following-hidden-metadata')), findsNothing);
    expect(pageTwoCalls, 1, reason: 'the AI-only first page asks for page 2 by itself');
    expect(find.text("Couldn't load more. Try again"), findsOneWidget);

    await tester.tap(find.text("Couldn't load more. Try again"));
    await _settle(tester);

    expect(find.byKey(const ValueKey<String>('following-human')), findsOneWidget);
    expect(pageTwoCalls, 2);
  });

  testWidgets('a first start with no connection loads, then offers Try again below the bundled starters', (
    tester,
  ) async {
    final PersonalizedFeedPage starters = _page(<String>['starter-sunset', 'starter-prism']);
    Completer<Result<PersonalizedFeedPage>> load = Completer<Result<PersonalizedFeedPage>>();
    when(() => feedRepository.readCached()).thenAnswer((_) async => starters);
    when(() => fetchUseCase(any())).thenAnswer((_) => load.future);
    await pumpScreen(tester);
    final Finder tryAgain = find.widgetWithText(PrismButton, 'Try again');
    expect(find.byType(LoadingCards), findsOneWidget);
    expect(tryAgain, findsNothing);

    load.complete(Result.error(const NetworkFailure('offline')));
    await _settle(tester);
    expect(find.byType(LoadingCards), findsNothing);
    expect(tryAgain, findsOneWidget);

    // With no source at all the repository answers with the starters again, and no more pages.
    load = Completer<Result<PersonalizedFeedPage>>();
    await tester.tap(tryAgain);
    await tester.pump();
    load.complete(Result.success(PersonalizedFeedPage(items: starters.items, hasMore: false, fromCache: true)));
    await _settle(tester);
    expect(find.text(AppLocalizationsEn().wallpaperFeedCaughtUpTitle), findsNothing);
    expect(tryAgain, findsOneWidget);

    load = Completer<Result<PersonalizedFeedPage>>()
      ..complete(Result.success(_page(<String>['w1', 'w2', 'w3', 'w4', 'w5', 'w6'])));
    await tester.tap(tryAgain);
    await _settle(tester);
    expect(tryAgain, findsNothing);
    expect(find.byType(WallpaperTile), findsWidgets);
  });

  testWidgets('scrolling the starter-only error screen does not auto-page, and fetching more shows loading', (
    tester,
  ) async {
    final PersonalizedFeedPage starters = _page(<String>['starter-sunset', 'starter-prism']);
    int calls = 0;
    final Completer<Result<PersonalizedFeedPage>> secondCall = Completer<Result<PersonalizedFeedPage>>();
    when(() => feedRepository.readCached()).thenAnswer((_) async => starters);
    when(() => fetchUseCase(any())).thenAnswer((_) {
      calls++;
      if (calls == 1) return Future<Result<PersonalizedFeedPage>>.value(Result.error(const NetworkFailure('offline')));
      return secondCall.future;
    });
    await pumpScreen(tester, viewSize: const Size(400, 600), disableAnimations: true);

    final Finder tryAgain = find.widgetWithText(PrismButton, 'Try again');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await _settle(tester);
    expect(tryAgain, findsOneWidget);
    expect(calls, 1, reason: 'scrolling the offline starter error must not ask for page 2');

    feedBloc(tester).add(const PersonalizedFeedEvent.fetchMoreRequested());
    await _settle(tester);
    expect(find.byType(LoadingCards), findsOneWidget);
    expect(tryAgain, findsNothing);

    secondCall.complete(Result.error(const NetworkFailure('offline')));
    await _settle(tester);
  });

  testWidgets('hiding AI walls beside starters does not report a connection error', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[_item('starter-sunset'), _item('starter-prism'), _item('ai-1', isAiGenerated: true)],
          hasMore: false,
        ),
      ),
    );
    await pumpScreen(tester);

    expect(find.widgetWithText(PrismButton, 'Try again'), findsNothing);
    expect(find.text(AppLocalizationsEn().wallpaperFeedLoadError), findsNothing);
  });

  testWidgets('Try again stays clear of the bottom bar on a small phone', (tester) async {
    when(() => feedRepository.readCached()).thenAnswer((_) async => _page(<String>['starter-sunset', 'starter-prism']));
    when(() => fetchUseCase(any())).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
    await pumpScreen(tester, viewSize: const Size(360, 800), statusBar: 24);
    await _settle(tester);

    // The bar and the gesture area take about 100 of the 800 on the phone where the bar covered the button.
    expect(tester.getRect(find.widgetWithText(PrismButton, 'Try again')).bottom, lessThan(700));
  });

  testWidgets('Latest continues past an AI-only page by itself when AI is hidden', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    int pageCalls = 0;
    when(() => prismRepository.fetchFeed(refresh: any(named: 'refresh'))).thenAnswer((invocation) async {
      pageCalls++;
      final bool isFirstPage = invocation.namedArguments[#refresh] as bool;
      if (isFirstPage) return Result.success(<PrismWallpaper>[_wall('latest-hidden-ai', isAiGenerated: true)]);
      return Result.success(<PrismWallpaper>[_wall('latest-human')]);
    });
    when(() => prismRepository.hasMore).thenAnswer((_) => pageCalls == 1);

    await pumpScreen(tester);
    await tapTab(tester, 'Latest');
    await _settle(tester);

    expect(find.byKey(const ValueKey<String>('latest-hidden-ai')), findsNothing);
    expect(pageCalls, 2);
    expect(find.byKey(const ValueKey<String>('latest-human')), findsOneWidget);
  });

  testWidgets('hidden pages auto-page at most five pages and never after disposal', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    int pageTwoCalls = 0;
    when(
      () => feedRepository.fetchFollowing(
        page: any(named: 'page'),
        forceRefresh: any(named: 'forceRefresh'),
      ),
    ).thenAnswer((invocation) async {
      final int page = invocation.namedArguments[#page] as int;
      if (page == 1) {
        return Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_item('following-hidden', isAiGenerated: true)], hasMore: true),
        );
      }
      pageTwoCalls++;
      return Result.success(const PersonalizedFeedPage(items: <FeedItemEntity>[], hasMore: true));
    });

    await pumpScreen(tester);
    await tapTab(tester, 'Following');
    await _settle(tester);
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(pageTwoCalls, 4, reason: 'page 1 plus four more pages is the cap');
    expect(find.text('Try again'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _settle(tester);

    expect(pageTwoCalls, 4);
  });

  testWidgets('blocked creator changes reload the visible mood row walls', (tester) async {
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
    ];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester);
    expect(moodRepository.fetchedWallIds, hasLength(1));

    moodRepository.visibility.add(null);
    await _settle(tester);

    expect(moodRepository.fetchedWallIds, hasLength(2));
  });

  testWidgets('reentry waits for the current mood list before building rows from singleton state', (tester) async {
    final List<MoodList> oldMoods = <MoodList>[
      const MoodList(mood: WallMood.dreamy, wallIds: <String>['old-wall']),
    ];
    final List<MoodList> newMoods = <MoodList>[
      const MoodList(mood: WallMood.minimal, wallIds: <String>['new-wall']),
    ];
    moodRepository.moods = oldMoods;
    await getIt<MoodsCubit>().load();
    moodRepository.moods = newMoods;
    moodRepository.pendingMoods = Completer<List<MoodList>>();
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));

    await pumpScreen(tester);

    expect(find.text('Dreamy'), findsNothing);
    expect(moodRepository.fetchedWallIds, isEmpty);

    moodRepository.pendingMoods!.complete(newMoods);
    await _settle(tester);

    expect(find.text('Minimal'), findsWidgets);
    expect(moodRepository.fetchedWallIds, <List<String>>[
      <String>['new-wall'],
    ]);
  });

  testWidgets('tapping Latest selects it and the underline follows', (tester) async {
    await pumpScreen(tester);

    await tapTab(tester, 'Latest');
    await _settle(tester);

    expect(feedBloc(tester).state.chip, HomeFeedChip.latest);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 3);
  });

  testWidgets('with reduce motion on, a tab tap moves the underline at once', (tester) async {
    await pumpScreen(tester, disableAnimations: true);

    await tapTab(tester, 'Latest');
    await tester.pump();

    final TabController tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(tabs.index, 3);
    expect(tabs.animationDuration, Duration.zero);
    expect(tabs.animation!.value, 3);
    expect(tabs.indexIsChanging, isFalse);
  });

  testWidgets('the For you header has no section title and no tune button', (tester) async {
    var tuned = 0;
    await pumpScreen(tester, onTuneTap: () => tuned++);

    expect(find.text('For you'), findsOneWidget, reason: 'only the tab says it');
    expect(find.byTooltip('Tune your feed'), findsNothing);
    expect(find.text('Tune your feed'), findsNothing);
    expect(find.byIcon(PrismIcons.tune), findsNothing);
    expect(tuned, 0);
  });

  testWidgets('tapping For you while it is chosen opens the feed settings once', (tester) async {
    var tuned = 0;
    await pumpScreen(tester, onTuneTap: () => tuned++);

    await tapTab(tester, 'For you');
    await _settle(tester);

    expect(tuned, 1);
    expect(feedBloc(tester).state.chip, HomeFeedChip.forYou);
  });

  testWidgets('tapping For you from another tab selects it and does not open the feed settings', (tester) async {
    var tuned = 0;
    await pumpScreen(tester, onTuneTap: () => tuned++);
    await tapTab(tester, 'Popular');
    await _settle(tester);

    await tapTab(tester, 'For you');
    await _settle(tester);

    expect(tuned, 0);
    expect(feedBloc(tester).state.chip, HomeFeedChip.forYou);
  });

  testWidgets('the carousel is For you content: the other tabs have none', (tester) async {
    await pumpScreen(tester);
    expect(find.byType(FeedCarousel), findsOneWidget);

    await tapTab(tester, 'Latest');
    await _settle(tester);

    expect(find.byType(FeedCarousel), findsNothing);
  });

  testWidgets('a tab change slides both contents one way, the old fading out before the new fades in', (tester) async {
    await pumpScreen(tester);
    final Finder outgoing = find.byKey(const ValueKey<String>('home-tab-outgoing'));
    double incomingOpacity() => tester.widget<SliverFadeTransition>(find.byType(SliverFadeTransition)).opacity.value;
    double outgoingOpacity() =>
        tester.widget<Opacity>(find.descendant(of: outgoing, matching: find.byType(Opacity))).opacity;
    double outgoingDx() => tester.widget<Transform>(outgoing).transform.getTranslation().x;
    Finder latestTile() => find.descendant(of: find.byType(PagedChipSliver), matching: find.byType(FeedWallTile)).first;
    expect(outgoing, findsNothing);

    await tapTab(tester, 'Latest');
    await tester.pump();
    expect(find.byType(FeedCarousel), findsNothing, reason: 'the new content shows from the first frame');
    expect(outgoing, findsOneWidget, reason: 'a picture of the old content stays over it');

    final List<double> lastDx = <double>[];
    double lastOutgoing = 1;
    for (int frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(incomingOpacity(), 0, reason: 'the new grid waits until the old one is mostly gone: no double exposure');
      expect(outgoingOpacity(), inExclusiveRange(0, lastOutgoing));
      lastOutgoing = outgoingOpacity();
      expect(outgoingDx(), inInclusiveRange(-96, 0), reason: 'Latest is to the right, so the old content goes left');
      lastDx.add(outgoingDx());
    }
    expect(lastDx.last, lessThan(lastDx.first));
    await tester.pump();
    final double movingX = tester.getTopLeft(latestTile()).dx;

    // 30 % to 40 % of 320 ms: the only overlap.
    await tester.pump(const Duration(milliseconds: 40));
    expect(outgoingOpacity(), lessThan(0.1));
    await tester.pump(const Duration(milliseconds: 40));
    expect(outgoingOpacity(), 0, reason: 'the old grid is gone by 40 %');
    expect(incomingOpacity(), inExclusiveRange(0, 1));

    await _settle(tester);
    expect(outgoing, findsNothing);
    expect(incomingOpacity(), 1);
    final double restX = tester.getTopLeft(latestTile()).dx;
    expect(
      movingX - restX,
      inExclusiveRange(24, 96),
      reason: 'the new content came in from the right, far enough to read',
    );

    await tapTab(tester, 'Following');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(outgoingDx(), greaterThan(0), reason: 'Following is to the left, so the old content goes right');
    await _settle(tester);
  });

  testWidgets('a tab change takes about 320 ms and is still visibly moving halfway through', (tester) async {
    await pumpScreen(tester);
    await tapTab(tester, 'Latest');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final Finder outgoing = find.byKey(const ValueKey<String>('home-tab-outgoing'));
    expect(outgoing, findsOneWidget);
    // Halfway, the slide must still be under way: a curve that front-loads nearly all of it reads as a cut on a
    // 60 Hz screen.
    expect(tester.widget<Transform>(outgoing).transform.getTranslation().x.abs(), lessThan(92));
    await tester.pump(const Duration(milliseconds: 140));
    expect(outgoing, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('home-tab-outgoing')), findsNothing);
    expect(tester.widget<SliverFadeTransition>(find.byType(SliverFadeTransition)).opacity.value, 1);
  });

  testWidgets('RTL tab content follows the visual chip direction', (tester) async {
    await pumpScreen(tester, textDirection: TextDirection.rtl);
    await tapTab(tester, 'Latest');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final outgoing = find.byKey(const ValueKey<String>('home-tab-outgoing'));
    expect(tester.widget<Transform>(outgoing).transform.getTranslation().x, greaterThan(0));
    await _settle(tester);
    await tapTab(tester, 'Following');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.widget<Transform>(outgoing).transform.getTranslation().x, lessThan(0));
    await _settle(tester);
  });

  testWidgets('with reduce motion on, a tab change swaps the content at once', (tester) async {
    await pumpScreen(tester, disableAnimations: true);

    await tapTab(tester, 'Latest');
    await tester.pump();

    expect(find.byType(FeedCarousel), findsNothing);
    expect(tester.widget<SliverFadeTransition>(find.byType(SliverFadeTransition)).opacity.value, 1);
    expect(find.byKey(const ValueKey<String>('home-tab-outgoing')), findsNothing, reason: 'no slide, no picture');
  });

  testWidgets('the carousel does not turn for 5 s after a touch', (tester) async {
    await pumpScreen(tester);
    int page() => tester.widget<FeedCarouselDots>(find.byType(FeedCarouselDots)).current;
    Future<void> wait(Duration total) async {
      for (Duration d = Duration.zero; d < total; d += const Duration(milliseconds: 100)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Count from the last rebuild of the carousel: it settles 1 s, then the next turn is due in 5 s.
    await wait(const Duration(milliseconds: 5800));
    final int start = page();
    await wait(const Duration(milliseconds: 3500));
    expect(page(), start);

    // Below the carousel: a touch on the carousel already pauses it by itself.
    final TestGesture touch = await tester.startGesture(
      Offset(4, tester.getRect(find.byType(FeedCarousel)).bottom + 200),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await touch.up();
    await wait(const Duration(milliseconds: 4500));
    expect(page(), start, reason: 'the touch restarted the countdown');

    // 1 s of settle after the lift, then the 5 s interval.
    await wait(const Duration(seconds: 2));
    expect(page(), isNot(start));
  });

  testWidgets('a touch released between frames still pauses the carousel', (tester) async {
    await pumpScreen(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    bool autoPlay() => tester.widget<CarouselSlider>(find.byType(CarouselSlider)).options.autoPlay;
    expect(autoPlay(), isTrue);

    final TestGesture touch = await tester.startGesture(
      Offset(4, tester.getRect(find.byType(FeedCarousel)).bottom + 200),
    );
    await touch.up();
    await tester.pump();
    await tester.pump();
    expect(autoPlay(), isFalse);
    await tester.pump(const Duration(milliseconds: 900));
    expect(autoPlay(), isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(autoPlay(), isTrue);
  });

  testWidgets('a swipe on the carousel still turns its page while the touch holds the auto-advance', (tester) async {
    await pumpScreen(tester);
    int page() => tester.widget<FeedCarouselDots>(find.byType(FeedCarouselDots)).current;
    final int start = page();

    await tester.fling(find.byType(FeedCarousel), const Offset(-300, 0), 1000);
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(page(), isNot(start));
    expect(
      tester
          .widget<TickerMode>(find.ancestor(of: find.byType(FeedCarousel), matching: find.byType(TickerMode)).first)
          .enabled,
      isTrue,
    );
  });

  testWidgets('the home loads the trending week list once at start, and has no Trending strip', (tester) async {
    await pumpScreen(tester);

    verify(() => fetchTrending(any())).called(1);
    expect(find.text('Trending this week'), findsNothing);
    expect(find.text('See all'), findsNothing);
  });

  testWidgets('the Trending tab shows the trending walls in the home grid, with no range switch', (tester) async {
    when(() => fetchTrending(any())).thenAnswer(
      (_) async => TrendingFetch.success(<PrismWallpaper>[
        _wall('hot1', boostedUntil: DateTime.now().add(const Duration(hours: 3))),
        _wall('hot2'),
        _wall('hot3'),
        _wall('hot4'),
      ]),
    );
    await pumpScreen(tester);

    await tapTab(tester, 'Trending');
    await _settle(tester);

    verify(() => fetchTrending(any())).called(1);
    expect(find.text('This week'), findsNothing);
    expect(find.text('All time'), findsNothing);
    expect(find.byType(WallpaperTile), findsNWidgets(4));
    expect(find.text('Boosted'), findsOneWidget);
    expect(find.byType(FeedCarousel), findsNothing);
    final Rect first = tester.getRect(find.byType(WallpaperTile).first);
    final Rect second = tester.getRect(find.byType(WallpaperTile).at(1));
    expect(first.left, 16, reason: 'a 16 px side margin');
    expect(second.left - first.right, 8, reason: 'an 8 px gap');
  });

  testWidgets('an empty Trending tab says nothing is trending', (tester) async {
    await pumpScreen(tester);

    await tapTab(tester, 'Trending');
    await _settle(tester);

    expect(find.text('Nothing is trending yet'), findsOneWidget);
    expect(find.byType(WallpaperTile), findsNothing);
  });

  testWidgets('a failed Trending load offers Try again and loads again', (tester) async {
    int calls = 0;
    when(() => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh'))).thenAnswer(
      (_) async => ++calls == 1
          ? TrendingFetch.error(const NetworkFailure('offline'))
          : TrendingFetch.success(<PrismWallpaper>[_wall('hot1')]),
    );
    await pumpScreen(tester);
    await tapTab(tester, 'Trending');
    await _settle(tester);
    expect(find.text("Couldn't load trending wallpapers"), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Try again'));
    await _settle(tester);

    expect(find.text("Couldn't load trending wallpapers"), findsNothing);
    expect(find.byType(WallpaperTile), findsOneWidget);
  });

  testWidgets('pull to refresh on the Trending tab reloads the trending list and waits for it', (tester) async {
    await pumpScreen(tester);
    await tapTab(tester, 'Trending');
    await _settle(tester);
    verify(() => fetchTrending(any())).called(1);
    final Completer<TrendingFetch> pending = Completer<TrendingFetch>();
    when(() => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh'))).thenAnswer((_) => pending.future);

    bool refreshed = false;
    final Future<void> refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh()
        .then((_) => refreshed = true);
    await tester.pump();

    verify(() => fetchTrending(any(), forceRefresh: true)).called(1);
    expect(refreshed, isFalse, reason: 'the spinner lasts as long as the load');

    pending.complete(TrendingFetch.success(<PrismWallpaper>[_wall('hot1')]));
    await refresh;
    await tester.pump();

    expect(refreshed, isTrue);
  });

  testWidgets('pull to refresh on the Latest tab reloads Latest and not the trending list', (tester) async {
    await pumpScreen(tester);
    await tapTab(tester, 'Latest');
    await _settle(tester);
    verify(() => prismRepository.fetchFeed(refresh: true)).called(1);
    verify(() => fetchTrending(any())).called(1);

    await tester.drag(
      find.descendant(of: find.byType(RefreshIndicator), matching: find.byType(CustomScrollView)).first,
      const Offset(0, 1200),
    );
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    verify(() => prismRepository.fetchFeed(refresh: true, allowSavedFallback: false)).called(1);
    verifyNever(() => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh')));
  });

  testWidgets('pull to refresh on For you reloads the feed and the trending list that feeds the carousel', (
    tester,
  ) async {
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
    ];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester);
    verify(() => fetchTrending(any())).called(1);
    expect(moodRepository.fetchedWallIds, hasLength(1));
    clearInteractions(fetchUseCase);

    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await _settle(tester);

    verify(() => fetchUseCase(any())).called(1);
    verify(() => fetchTrending(any())).called(1);
    expect(moodRepository.fetchedWallIds, hasLength(2));
  });

  testWidgets('pull to refresh on For you reloads a Creators row that first loaded empty', (tester) async {
    final FakeCreatorDirectoryRepository directory =
        getIt<CreatorDirectoryRepository>() as FakeCreatorDirectoryRepository;
    blockRepository.completeInitial(<String>{});
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
    ];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(24, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester, viewSize: const Size(600, 9000));
    await _settle(tester);
    final CreatorDirectoryCubit cubit = homeCreatorsCubit(tester);
    final PublicProfileBloc profileBloc = homeProfileBloc(tester);
    // The row sits below the first screen, in the built area past the viewport.
    expect(find.byType(CreatorsSection, skipOffstage: false), findsOneWidget);
    expect(find.text('Creators to follow', skipOffstage: false), findsNothing);

    // The directory gets its first creators after the row loaded empty.
    directory.pages[(null, null)] = creatorPage(<DirectoryCreator>[directoryCreator('a')]);
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await _settle(tester);

    expect(find.text('Creators to follow', skipOffstage: false), findsOneWidget);
    expect(cubit.state.status, CreatorDirectoryStatus.loaded);
    expect(cubit.state.creators, hasLength(1));
    expect(directory.fetchCalls, hasLength(2));
    expect(homeCreatorsCubit(tester), same(cubit));
    expect(homeProfileBloc(tester), same(profileBloc));
  });

  testWidgets("the Editors' Choice row sits after the first mood row and before the Creators row", (tester) async {
    getIt.unregister<EditorsChoiceCubit>();
    getIt.registerFactory<EditorsChoiceCubit>(
      () => EditorsChoiceCubit(FakeEditorsChoiceRepository(walls: pickWalls(4))),
    );
    blockRepository.completeInitial(<String>{});
    moodRepository.moods = <MoodList>[
      MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
    ];
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(List<String>.generate(40, (i) => 'wall-$i', growable: false))));
    await pumpScreen(tester, viewSize: const Size(600, 9000));
    await _settle(tester);

    expect(find.text("Editors' Choice", skipOffstage: false), findsOneWidget);
    final double mood = tester.getTopLeft(find.byType(MoodRow, skipOffstage: false).first).dy;
    final double picks = tester.getTopLeft(find.byType(EditorsChoiceRow, skipOffstage: false)).dy;
    final double creators = tester.getTopLeft(find.byType(CreatorsSection, skipOffstage: false)).dy;
    expect(mood, lessThan(picks));
    expect(picks, lessThan(creators));
  });

  testWidgets('refresh preserves the Creators section after its second-chunk insertion point', (tester) async {
    await expectCreatorsRefreshPreservesSection(tester, hasMoodChunk: true);
  });

  testWidgets('refresh preserves the Creators section after the only chunk', (tester) async {
    await expectCreatorsRefreshPreservesSection(tester, hasMoodChunk: false);
  });

  testWidgets('refresh preserves impression dedupe while pending and failed, then resets on success', (tester) async {
    await pumpScreen(tester);
    WallpaperImpressionSession session() =>
        tester.widget<WallpaperImpressionScope>(find.byType(WallpaperImpressionScope).first).session;
    expect(session().record('prism', 'probe'), isTrue);
    final pending = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) => pending.future);
    final Future<void> failedRefresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator).first).onRefresh();
    await tester.pump();
    expect(session().record('prism', 'probe'), isFalse);
    pending.complete(Result.error(const NetworkFailure('offline')));
    await tester.pump();
    await failedRefresh;
    await tester.pump();
    expect(session().record('prism', 'probe'), isFalse);
    when(() => fetchUseCase(any())).thenAnswer((_) async => Result.success(_page(<String>['a', 'b', 'c'])));
    final Future<void> successfulRefresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator).first)
        .onRefresh();
    await tester.pump();
    await successfulRefresh;
    await tester.pump();
    expect(session().record('prism', 'probe'), isTrue);
  });

  testWidgets('the Latest tab loads the newest Prism walls', (tester) async {
    await pumpScreen(tester);
    verifyNever(() => prismRepository.fetchFeed(refresh: any(named: 'refresh')));

    await tapTab(tester, 'Latest');
    await _settle(tester);

    verify(() => prismRepository.fetchFeed(refresh: true)).called(1);
    expect(feedBloc(tester).state.chip, HomeFeedChip.latest);
    expect(find.byType(WallpaperTile), findsOneWidget);
  });

  testWidgets('the Popular tab shows the popular walls', (tester) async {
    await pumpScreen(tester);

    await tapTab(tester, 'Popular');
    await _settle(tester);

    verify(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).called(1);
    expect(find.byType(WallpaperTile), findsNWidgets(2));
  });

  testWidgets('a failed Popular load offers Try again and loads the walls', (tester) async {
    int calls = 0;
    when(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).thenAnswer(
      (_) async => ++calls == 1
          ? Result.error(const ServerFailure('Failed to fetch popular feed: blocked accounts did not load'))
          : Result.success(_page(<String>['retried-popular'])),
    );
    await pumpScreen(tester);

    await tapTab(tester, 'Popular');
    await _settle(tester);

    expect(find.text("Couldn't load popular wallpapers"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Try again'));
    await _settle(tester);

    expect(find.text("Couldn't load popular wallpapers"), findsNothing);
    expect(find.byType(WallpaperTile), findsOneWidget);
    verify(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).called(2);
  });

  testWidgets('an empty Popular page can refresh after a failure and load walls', (tester) async {
    int calls = 0;
    when(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).thenAnswer(
      (_) async => switch (++calls) {
        1 => Result.success(_page(<String>[])),
        2 => Result.error(const ServerFailure('Failed to fetch popular feed: blocked accounts did not load')),
        _ => Result.success(_page(<String>['refreshed-popular'])),
      },
    );
    await pumpScreen(tester);

    await tapTab(tester, 'Popular');
    await _settle(tester);
    expect(find.text('No popular wallpapers yet'), findsOneWidget);

    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator).first).onRefresh();
    await _settle(tester);

    expect(find.text("Couldn't load popular wallpapers"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.widgetWithText(PrismButton, 'Try again'));
    await _settle(tester);

    expect(find.byType(WallpaperTile), findsOneWidget);
    verify(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).called(3);
  });

  testWidgets('turning on reduce motion ends an in-progress tab transition', (tester) async {
    final ValueNotifier<bool> reduceMotion = ValueNotifier<bool>(false);
    addTearDown(reduceMotion.dispose);
    await pumpScreen(tester, reduceMotionSignal: reduceMotion);

    await tapTab(tester, 'Latest');
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byKey(const ValueKey<String>('home-tab-outgoing')), findsOneWidget);

    reduceMotion.value = true;
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('home-tab-outgoing')), findsNothing);
  });

  testWidgets('a tab is loaded once, however often the user comes back to it', (tester) async {
    await pumpScreen(tester);

    for (final label in <String>['Popular', 'For you', 'Popular']) {
      await tapTab(tester, label);
      await _settle(tester);
    }

    verify(() => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh'))).called(1);
  });

  testWidgets('the Trending tab reports the daily trending quest once a day', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    final List<String> events = <String>[];
    await tester.runAsync(backend.install);
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'progressQuest') events.add(params['event'] as String);
      return <String, Object?>{
        'success': true,
        'rev': 1,
        'quests': <String, Object?>{'dayKey': economyDayKey(DateTime.now())},
      };
    };
    await pumpScreen(tester);

    for (final label in <String>['Trending', 'Latest', 'Trending']) {
      await tapTab(tester, label);
      await _settle(tester);
    }

    expect(events, <String>['view_trending']);
  });

  testWidgets('opening the home alone reports no trending quest, the Trending tab does', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    final List<String> events = <String>[];
    await tester.runAsync(backend.install);
    backend.onCall = (String name, Map<String, dynamic> params) async {
      if (name == 'progressQuest') events.add(params['event'] as String);
      return <String, Object?>{
        'success': true,
        'rev': 1,
        'quests': <String, Object?>{'dayKey': economyDayKey(DateTime.now())},
      };
    };
    await pumpScreen(tester);

    expect(events, isEmpty);

    await tapTab(tester, 'Trending');
    await _settle(tester);

    expect(events, <String>['view_trending']);
  });

  testWidgets('Following with nobody followed explains how to fill it and offers a way to find creators', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tapTab(tester, 'Following');
    await _settle(tester);

    final AppLocalizationsEn l10n = AppLocalizationsEn();
    expect(find.text(l10n.wallpaperFeedFollowingEmptyTitle), findsOneWidget);
    expect(find.widgetWithText(PrismButton, l10n.accountFindCreators), findsOneWidget);
    expect(find.byType(WallpaperTile), findsNothing);
  });

  testWidgets('Following lists the followed creators walls', (tester) async {
    when(
      () => feedRepository.fetchFollowing(page: 1, forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => Result.success(_page(<String>['f1', 'f2', 'f3'])));
    await pumpScreen(tester);

    await tapTab(tester, 'Following');
    await _settle(tester);

    expect(find.byType(WallpaperTile), findsNWidgets(3));
  });

  testWidgets('a guest is asked to sign in on the Following tab and nothing is fetched', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    await pumpScreen(tester);

    await tapTab(tester, 'Following');
    await _settle(tester);

    expect(find.text('Sign in to use Following'), findsOneWidget);
    verifyNever(
      () => feedRepository.fetchFollowing(
        page: any(named: 'page'),
        forceRefresh: any(named: 'forceRefresh'),
      ),
    );
  });

  testWidgets('signing in as another account from the Following SignInPrompt replaces the previous account feed', (
    tester,
  ) async {
    final Future<bool> Function(BuildContext) previousSignIn = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = previousSignIn);
    when(() => feedRepository.fetchFollowing(page: 1, forceRefresh: any(named: 'forceRefresh'))).thenAnswer((_) async {
      final String id = app_state.prismUser.id;
      return Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[_item('wall_$id')], hasMore: false));
    });
    app_state.prismUser = _user(loggedIn: true)..id = 'user_a';
    await pumpScreen(tester);

    await tapTab(tester, 'Following');
    await _settle(tester);
    verify(() => feedRepository.fetchFollowing(page: 1, forceRefresh: any(named: 'forceRefresh'))).called(1);

    // Session ends without restarting, then another user signs in in-place from the Following prompt.
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tapTab(tester, 'For you');
    await _settle(tester);
    await tapTab(tester, 'Following');
    await _settle(tester);
    expect(find.text('Sign in to use Following'), findsOneWidget);

    signedInActionSignIn = (_) async {
      app_state.prismUser = _user(loggedIn: true)..id = 'user_b';
      return true;
    };
    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await _settle(tester);

    expect(find.text('Sign in to use Following'), findsNothing);
    verify(() => feedRepository.fetchFollowing(page: 1, forceRefresh: any(named: 'forceRefresh'))).called(1);
  });

  testWidgets('a failed Latest load offers Try again', (tester) async {
    when(
      () => prismRepository.fetchFeed(refresh: any(named: 'refresh')),
    ).thenAnswer((_) async => Result.error(const NetworkFailure('x')));
    await pumpScreen(tester);

    await tapTab(tester, 'Latest');
    await _settle(tester);

    expect(find.text(AppLocalizationsEn().wallpaperFeedLatestLoadError), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Try again'), findsOneWidget);
  });

  testWidgets('cached walls show at once with an Updating bar, which goes when the fresh page lands', (tester) async {
    final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
    when(
      () => feedRepository.readCached(),
    ).thenAnswer((_) async => _page(<String>['c1', 'c2', 'c3', 'c4', 'c5', 'c6', 'c7'], isStale: true));
    when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
    await pumpScreen(tester);

    expect(find.byType(WallpaperTile), findsWidgets);
    final Finder updating = find.bySemanticsLabel('Updating');
    expect(
      find.descendant(of: find.byType(HomeFeedTabBar), matching: find.byType(LinearProgressIndicator)),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(updating, findsOneWidget);

    fresh.complete(Result.success(_page(<String>['n1', 'n2', 'n3', 'n4', 'n5', 'n6', 'n7'])));
    await _settle(tester);

    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('Show less like this gives an Undo that brings the wallpaper back', (tester) async {
    await pumpScreen(tester);
    // The Undo lives on the in-app toast, which needs the app's overlay.
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
    addTearDown(() => toasts.overlayResolver = null);
    final int before = find.byType(WallpaperTile).evaluate().length;
    final gesture = await tester.startGesture(tester.getCenter(find.byType(WallpaperTile).first));
    await tester.pump(const Duration(milliseconds: 600));
    await _settle(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Show less like this')));
    await gesture.up();
    await _settle(tester);

    expect(find.byType(WallpaperTile).evaluate().length, lessThan(before));
    expect(find.text('Undo'), findsOneWidget);
    verify(() => feedRepository.lessLikeThis(any())).called(1);

    await tester.tap(find.text('Undo'));
    await _settle(tester);

    verify(() => feedRepository.undoLessLikeThis(any())).called(1);
    expect(find.byType(WallpaperTile).evaluate().length, before);
  });

  testWidgets('the tiles the screen builds are reported as shown in one batch, a second after the dwell', (
    tester,
  ) async {
    await pumpScreen(tester);
    // A tile counts after a 1 s dwell, then the bloc batches the seen tiles for another second.
    await tester.pump(const Duration(seconds: 1));
    verifyNever(() => feedRepository.recordShown(any()));

    await tester.pump(const Duration(seconds: 1));

    final List<Iterable<String>> calls = verify(
      () => feedRepository.recordShown(captureAny()),
    ).captured.cast<Iterable<String>>();
    expect(calls, hasLength(1));
    expect(calls.single, isNotEmpty);
  });

  testWidgets('loading shows skeletons, not a spinner, and the tabs stay usable', (tester) async {
    final Completer<Result<PersonalizedFeedPage>> never = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) => never.future);

    await pumpScreen(tester);

    expect(find.byType(LoadingCards), findsOneWidget);
    expect(find.byType(PrismSkeleton), findsOneWidget, reason: 'a card-shaped block holds the carousel place');
    expect(find.byType(PrismSpinner), findsNothing);
  });

  testWidgets('a feed with no items explains how to shape it and opens the tune sheet', (tester) async {
    final List<String> haptics = recordHaptics(tester);
    when(() => fetchUseCase(any())).thenAnswer((_) async => Result.success(_page(<String>[])));
    var tuned = 0;

    await pumpScreen(tester, onTuneTap: () => tuned++);

    expect(find.text('Shape this feed'), findsOneWidget);
    await tester.tap(find.text('Tune your feed'));
    await tester.pump();
    expect(tuned, 1);
    expect(haptics, <String>['tap']);
  });

  testWidgets('with AI walls hidden, an empty For you offers to show them instead of the tune sheet', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set('showAiWallpapers', false);
    when(() => fetchUseCase(any())).thenAnswer((_) async => Result.success(_page(<String>[])));

    await pumpScreen(tester, onTuneTap: () {});

    expect(find.text('Shape this feed'), findsNothing);
    expect(find.text('No human-made walls here yet'), findsOneWidget);
    await tester.tap(find.text('Show AI walls'));
    await _settle(tester);
    expect(settings.get<bool>('showAiWallpapers', defaultValue: false), isTrue);
    expect(find.text('Shape this feed'), findsOneWidget);
  });

  testWidgets('content shows the grid and the caught up state', (tester) async {
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'])));

    await pumpScreen(tester);

    expect(find.byType(FeedWallTile), findsWidgets);
    expect(find.byType(PrismWallTile), findsWidgets);
    await tester.scrollUntilVisible(find.text('You are all caught up'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('You are all caught up'), findsOneWidget);
  });

  testWidgets('fetching more shows skeleton tiles, not a spinner', (tester) async {
    int calls = 0;
    final Completer<Result<PersonalizedFeedPage>> nextPage = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer(
      (_) => ++calls == 1
          ? Future<Result<PersonalizedFeedPage>>.value(
              Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], hasMore: true)),
            )
          : nextPage.future,
    );
    await pumpScreen(tester);

    tester
        .element(find.byType(CustomScrollView))
        .read<PersonalizedFeedBloc>()
        .add(const PersonalizedFeedEvent.fetchMoreRequested());
    await _settle(tester);
    await tester.scrollUntilVisible(find.byType(FeedLoadingMore), 300, scrollable: find.byType(Scrollable).first);

    expect(find.byType(FeedLoadingMore), findsOneWidget);
    expect(find.byType(PrismSpinner), findsNothing);
  });

  testWidgets('For you load-more retry emits one tap haptic and requests another page', (tester) async {
    final List<String> haptics = recordHaptics(tester);
    int calls = 0;
    final Completer<Result<PersonalizedFeedPage>> retriedPage = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) {
      calls++;
      if (calls == 1) return Future.value(Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f'], hasMore: true)));
      if (calls == 2) return Future.value(Result.error(const NetworkFailure('offline')));
      return retriedPage.future;
    });
    await pumpScreen(tester, disableAnimations: true);
    tester
        .element(find.byType(CustomScrollView))
        .read<PersonalizedFeedBloc>()
        .add(const PersonalizedFeedEvent.fetchMoreRequested());
    await _settle(tester);
    final Finder retry = find.text("Couldn't load more. Try again");
    await tester.ensureVisible(retry);
    haptics.clear();

    await tester.tap(retry);
    await _settle(tester);

    expect(haptics, <String>['tap']);
    expect(calls, 3);
  });

  testWidgets('a paged chip load-more retry emits one tap haptic and requests another page', (tester) async {
    final List<String> haptics = recordHaptics(tester);
    final _MockPagedFeedBloc paged = _MockPagedFeedBloc();
    when(() => paged.state).thenReturn(
      PagedFeedState.initial().copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.failure,
        items: <FeedItemEntity>[_item('a')],
      ),
    );
    final _MockFavouriteBloc favourites = _MockFavouriteBloc();
    when(() => favourites.state).thenReturn(FavouriteWallsState.initial());
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: BlocProvider<FavouriteWallsBloc>.value(
            value: favourites,
            child: CustomScrollView(
              slivers: <Widget>[
                PagedChipSliver(
                  bloc: paged,
                  failureTitle: 'Failed',
                  emptyTitle: 'Empty',
                  crossAxisCount: 3,
                  tileMemCacheHeight: 400,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text("Couldn't load more. Try again"));
    await tester.pump();

    expect(haptics, <String>['tap']);
    verify(() => paged.add(const PagedFeedEvent.fetchMoreRequested())).called(1);
  });

  testWidgets('the carousel shows Wall of the Day first, inset by 16 px, with the dots inside the image', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      wotdEntity: const WallOfTheDayEntity(wallId: 'wotd-1', url: '', thumbnailUrl: '', photographer: 'Ana'),
    );

    expect(find.text('Wall of the day'), findsOneWidget);
    expect(find.text('by Ana'), findsOneWidget);
    final Rect card = tester.getRect(find.byType(FeedHeroCard).first);
    final Rect dots = tester.getRect(find.byType(FeedCarouselDots));
    expect(card.left, 16);
    expect(card.width, 568);
    expect(card.height, closeTo(272.64, 0.01));
    expect(dots.top, greaterThanOrEqualTo(card.top));
    expect(dots.bottom, lessThanOrEqualTo(card.bottom));
  });

  testWidgets('the For you grid has a 16 px side margin, 8 px gaps and rounded tiles', (tester) async {
    await pumpScreen(tester);

    final List<Rect> tiles = [for (int i = 0; i < 4; i++) tester.getRect(find.byType(FeedWallTile).at(i))];
    expect(tiles[0].left, 16);
    expect(tiles[2].right, closeTo(584, 0.01));
    expect(tiles[1].left - tiles[0].right, closeTo(8, 0.01));
    expect(tiles[3].top - tiles[0].bottom, closeTo(8, 0.01));
    expect(
      tester.widget<PrismWallTile>(find.byType(PrismWallTile).first).borderRadius,
      BorderRadius.circular(PrismRadius.tile),
    );
  });

  testWidgets('the carousel and the first grid row are 8 px apart', (tester) async {
    await pumpScreen(tester);

    final double carouselBottom = tester.getRect(find.byType(CarouselSlider)).bottom;
    expect(tester.getRect(find.byType(FeedWallTile).first).top - carouselBottom, closeTo(8, 0.01));
  });

  testWidgets('the Latest grid has a 16 px side margin, 8 px gaps and rounded tiles', (tester) async {
    when(
      () => prismRepository.fetchFeed(refresh: any(named: 'refresh')),
    ).thenAnswer((_) async => Result.success(<PrismWallpaper>[_wall('l1'), _wall('l2'), _wall('l3'), _wall('l4')]));
    await pumpScreen(tester);

    await tapTab(tester, 'Latest');
    await _settle(tester);

    final List<Rect> tiles = [for (int i = 0; i < 4; i++) tester.getRect(find.byType(FeedWallTile).at(i))];
    expect(tiles[0].left, 16);
    expect(tiles[1].left - tiles[0].right, closeTo(8, 0.01));
    expect(tiles[3].top - tiles[0].bottom, closeTo(8, 0.01));
    expect(
      tester.widget<PrismWallTile>(find.byType(PrismWallTile).first).borderRadius,
      BorderRadius.circular(PrismRadius.tile),
    );
  });

  group('boosted walls on the home', () {
    DateTime inThreeHours() => DateTime.now().add(const Duration(hours: 3));

    String shownWallId(WidgetTester tester) => tester
        .widget<WallpaperImpression>(
          find.descendant(of: find.byType(CarouselSlider), matching: find.byType(WallpaperImpression)),
        )
        .itemId;

    Future<void> nextPage(WidgetTester tester) async {
      await tester.fling(find.byType(CarouselSlider), const Offset(-300, 0), 1500);
      await _settle(tester);
      await _settle(tester);
    }

    List<String> gridWallIds(WidgetTester tester) =>
        tester.widgetList<FeedWallTile>(find.byType(FeedWallTile)).map((tile) => tile.item.id).toList();

    const WallOfTheDayEntity wotd = WallOfTheDayEntity(
      wallId: 'wotd-1',
      url: '',
      thumbnailUrl: '',
      photographer: 'Ana',
    );

    testWidgets('follow the Wall of the Day in server order, each with a Boosted tag', (tester) async {
      when(() => fetchTrending(any())).thenAnswer(
        (_) async => TrendingFetch.success(<PrismWallpaper>[
          _wall('hot1', boostedUntil: inThreeHours()),
          _wall('hot2', boostedUntil: inThreeHours()),
          _wall('plain'),
        ]),
      );

      await pumpScreen(tester, disableAnimations: true, wotdEntity: wotd);

      expect(find.text('Wall of the day'), findsOneWidget);
      expect(shownWallId(tester), 'wotd-1');
      expect(find.text('Boosted'), findsNothing);

      await nextPage(tester);

      expect(shownWallId(tester), 'hot1');
      expect(find.text('Boosted'), findsOneWidget);
      expect(find.text('Wall of the day'), findsNothing);

      await nextPage(tester);

      expect(shownWallId(tester), 'hot2');
      expect(find.text('Boosted'), findsOneWidget);
    });

    testWidgets('leave out a boost that has ended', (tester) async {
      when(() => fetchTrending(any())).thenAnswer(
        (_) async => TrendingFetch.success(<PrismWallpaper>[
          _wall('old', boostedUntil: DateTime.now().subtract(const Duration(minutes: 1))),
          _wall('hot1', boostedUntil: inThreeHours()),
        ]),
      );

      await pumpScreen(tester, disableAnimations: true);

      expect(shownWallId(tester), 'hot1');
      expect(tester.widget<FeedCarousel>(find.byType(FeedCarousel)).boostedWalls.map((wall) => wall.id), <String>[
        'hot1',
      ]);
    });

    testWidgets('a boosted wall that is also in the feed shows in the carousel only, not in the grid', (tester) async {
      when(() => fetchTrending(any())).thenAnswer(
        (_) async => TrendingFetch.success(<PrismWallpaper>[_wall('a', boostedUntil: inThreeHours()), _wall('plain')]),
      );

      await pumpScreen(tester, disableAnimations: true);

      expect(shownWallId(tester), 'a');
      expect(tester.widget<FeedCarousel>(find.byType(FeedCarousel)).previewWalls.map((wall) => wall.id), <String>[
        'b',
        'c',
        'd',
        'e',
      ]);
      expect(gridWallIds(tester), <String>['f', 'g', 'h']);
    });

    testWidgets('with no boosted walls the carousel starts with Wall of the Day and the grid keeps every wall', (
      tester,
    ) async {
      when(() => fetchTrending(any())).thenAnswer((_) async => TrendingFetch.success(<PrismWallpaper>[_wall('plain')]));

      await pumpScreen(tester, disableAnimations: true, wotdEntity: wotd);

      expect(find.text('Wall of the day'), findsOneWidget);
      expect(find.text('Boosted'), findsNothing);
      expect(gridWallIds(tester), <String>['e', 'f', 'g', 'h']);
    });

    testWidgets('that arrive after the feed join after the Wall of the Day and do not move the grid', (tester) async {
      final Completer<TrendingFetch> late = Completer<TrendingFetch>();
      when(() => fetchTrending(any())).thenAnswer((_) => late.future);
      await pumpScreen(tester, disableAnimations: true, wotdEntity: wotd);
      expect(find.text('Wall of the day'), findsOneWidget);
      final Rect carouselBefore = tester.getRect(find.byType(CarouselSlider));
      final double gridTopBefore = tester.getRect(find.byType(FeedWallTile).first).top;

      late.complete(TrendingFetch.success(<PrismWallpaper>[_wall('hot1', boostedUntil: inThreeHours())]));
      await _settle(tester);

      expect(find.text('Wall of the day'), findsOneWidget);
      expect(find.text('Boosted'), findsNothing);
      expect(tester.getRect(find.byType(CarouselSlider)), carouselBefore);
      expect(tester.getRect(find.byType(FeedWallTile).first).top, gridTopBefore);

      await nextPage(tester);

      expect(shownWallId(tester), 'hot1');
      expect(find.text('Boosted'), findsOneWidget);
    });

    testWidgets('stay out of the other tabs, which have no carousel', (tester) async {
      when(
        () => fetchTrending(any()),
      ).thenAnswer((_) async => TrendingFetch.success(<PrismWallpaper>[_wall('hot1', boostedUntil: inThreeHours())]));
      await pumpScreen(tester, disableAnimations: true);

      await tapTab(tester, 'Latest');
      await _settle(tester);

      expect(find.byType(FeedCarousel), findsNothing);
      expect(find.text('Boosted'), findsNothing);
    });
  });

  testWidgets('only a premium wallpaper gets the gold star badge', (tester) async {
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f', 'g'], premium: <String>{'g'})),
    );

    await pumpScreen(tester);

    expect(find.byType(PremiumStarBadge), findsOneWidget);
  });

  group('carousel', () {
    bool autoPlay(WidgetTester tester) =>
        tester.widget<CarouselSlider>(find.byType(CarouselSlider, skipOffstage: false)).options.autoPlay;

    testWidgets('turns pages by itself while the feed is on screen', (tester) async {
      await pumpScreen(tester);
      // A carousel that just showed settles for 1 s first.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(autoPlay(tester), isTrue);
    });

    testWidgets('stays still under reduce motion', (tester) async {
      await pumpScreen(tester, disableAnimations: true);

      expect(autoPlay(tester), isFalse);
    });

    testWidgets('stays still while another tab hides the feed', (tester) async {
      await pumpScreen(tester, tickersEnabled: false);

      expect(autoPlay(tester), isFalse);
    });

    testWidgets('stops while a screen is pushed over the feed and resumes when it closes', (tester) async {
      await pumpScreen(tester);
      final NavigatorState navigator = tester.state<NavigatorState>(find.byType(Navigator));

      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('covering')))));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('covering'), findsOneWidget);
      expect(autoPlay(tester), isFalse);

      navigator.pop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(autoPlay(tester), isTrue);
    });

    testWidgets('decodes its banner tile at the carousel height', (tester) async {
      await pumpScreen(tester);

      final Iterable<PrismImageTile> tiles = tester.widgetList<PrismImageTile>(
        find.descendant(of: find.byType(CarouselSlider), matching: find.byType(PrismImageTile)),
      );

      // 600 px wide at a pixel ratio of 1, so the page is 568 px wide and 0.48 as tall: 272.64 px.
      expect(tiles, isNotEmpty);
      expect(tiles.map((tile) => tile.memCacheHeight), everyElement(273));
    });
  });

  testWidgets('the feed keeps 0.5 screens of tiles ready beyond the viewport (0.2 in LowDataMode)', (tester) async {
    await pumpScreen(tester);

    CustomScrollView scrollView = tester.widget<CustomScrollView>(find.byType(CustomScrollView));

    expect(scrollView.scrollCacheExtent, isA<ScrollCacheExtent>());
    expect(scrollView.scrollCacheExtent!.value, 0.5);

    LowDataMode.enabled.value = true;
    addTearDown(() => LowDataMode.enabled.value = false);
    await tester.pump();

    scrollView = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    expect(scrollView.scrollCacheExtent!.value, 0.2);
  });

  testWidgets('the first load shows skeletons laid out like the grid', (tester) async {
    final Completer<Result<PersonalizedFeedPage>> never = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) => never.future);

    await pumpScreen(tester);

    expect(tester.widget<LoadingCards>(find.byType(LoadingCards)).useFeedLayout, isTrue);
    expect(tab('Latest'), findsOneWidget, reason: 'the tabs are usable while it loads');
    final Finder bone = find.descendant(of: find.byType(PrismSkeleton), matching: find.byType(PrismBone));
    expect(tester.getRect(bone).left, 16);
    expect(tester.getSize(bone).width, 568);
    expect(tester.getSize(bone).height, closeTo(272.64, 0.01));
  });

  for (final viewport in <({String name, Size size, double cardWidth, double cardHeight})>[
    (name: 'narrow phone', size: const Size(320, 480), cardWidth: 288, cardHeight: 138.24),
    (
      name: 'Android emulator',
      size: const Size(1080 / 2.625, 2400 / 2.625),
      cardWidth: 379.428571,
      cardHeight: 182.125714,
    ),
  ]) {
    for (final bool emptyMedia in <bool>[true, false]) {
      testWidgets('${viewport.name} keeps its carousel slot with ${emptyMedia ? 'empty' : 'normal'} media size', (
        tester,
      ) async {
        final firstPage = Completer<Result<PersonalizedFeedPage>>();
        when(() => fetchUseCase(any())).thenAnswer((_) => firstPage.future);

        await pumpScreen(tester, viewSize: viewport.size, mediaSize: emptyMedia ? Size.zero : null);

        expect(tester.takeException(), isNull);
        final Finder bone = find.descendant(of: find.byType(PrismSkeleton), matching: find.byType(PrismBone));
        final Rect placeholder = tester.getRect(bone);
        expect(placeholder.left, 16);
        expect(placeholder.width, closeTo(viewport.cardWidth, 0.01));
        expect(placeholder.height, closeTo(viewport.cardHeight, 0.01));
        expect(placeholder.top, greaterThanOrEqualTo(0));
        expect(placeholder.bottom, lessThan(viewport.size.height));

        firstPage.complete(Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'])));
        await _settle(tester);

        expect(tester.takeException(), isNull);
        final Rect carousel = tester.getRect(find.byType(CarouselSlider));
        expect(carousel.width, closeTo(viewport.size.width, 0.01));
        expect(carousel.height, closeTo(viewport.cardHeight, 0.01));
        expect(carousel.top, closeTo(placeholder.top, 0.01));
        expect(find.byType(FeedWallTile), findsWidgets);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
        await tester.pump();
        final double offset = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
        expect(offset, greaterThan(0));
        if (emptyMedia) {
          await pumpScreen(tester, viewSize: viewport.size);
          expect(tester.takeException(), isNull);
          expect(tester.getSize(find.byType(CarouselSlider)).height, closeTo(viewport.cardHeight, 0.01));
          expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels, closeTo(offset, 0.01));
        }
      });
    }
  }

  testWidgets('a failed first load offers Try again and loads again', (tester) async {
    int calls = 0;
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => ++calls == 1
          ? Result.error(const NetworkFailure('offline'))
          : Result.success(_page(<String>['a', 'b', 'c', 'd', 'e', 'f'])),
    );
    await pumpScreen(tester);
    expect(find.text("Couldn't load your feed"), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Try again'));
    await _settle(tester);

    expect(find.text("Couldn't load your feed"), findsNothing);
    expect(find.byType(WallpaperTile), findsWidgets);
  });

  testWidgets('a changed content filter loads the feed again', (tester) async {
    await pumpScreen(tester);
    verify(() => fetchUseCase(any())).called(1);
    clearInteractions(fetchUseCase);

    personalizedFeedSettingsRevision.value += 1;
    await _settle(tester);

    verify(() => fetchUseCase(any())).called(1);
  });

  group('floating header', () {
    bool shown(WidgetTester tester, Finder finder) => finder.evaluate().isNotEmpty && tester.getRect(finder).bottom > 0;

    Future<void> scroll(WidgetTester tester, double dy) async {
      await tester.drag(find.byType(CustomScrollView), Offset(0, dy));
      await _settle(tester);
      await _settle(tester);
    }

    testWidgets('sits at the top at first: the top bar is 52 high and the tabs are 44 high under it', (tester) async {
      await pumpScreen(tester, viewSize: const Size(600, 800));

      expect(tester.getRect(find.byType(PrismTopAppBar)), const Rect.fromLTWH(0, 0, 600, 52));
      expect(tester.getRect(find.byType(HomeFeedTabBar)), const Rect.fromLTWH(0, 52, 600, 44));
    });

    testWidgets('scrolling down hides the top bar and the tabs, and a small scroll up brings them back', (
      tester,
    ) async {
      await pumpScreen(tester, viewSize: const Size(600, 800));

      await scroll(tester, -700);

      expect(shown(tester, find.byType(PrismAvatar)), isFalse);
      expect(shown(tester, find.byType(HomeFeedTabBar)), isFalse);

      await scroll(tester, 80);

      expect(shown(tester, find.byType(PrismAvatar)), isTrue);
      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
      expect(tester.getRect(find.byType(HomeFeedTabBar)).bottom, 96);
    });

    testWidgets('keeps a solid status bar strip, and the header slides in under it, not behind it', (tester) async {
      await pumpScreen(tester, viewSize: const Size(600, 800), statusBar: 47);

      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 47);
      expect(tester.getRect(find.byType(HomeFeedTabBar)).bottom, 47 + 96);

      await scroll(tester, -700);
      expect(shown(tester, find.byType(PrismAvatar)), isFalse);
      final Finder strip = find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox &&
            widget.color == Theme.of(tester.element(find.byType(CustomScrollView))).colorScheme.surface &&
            tester.getRect(find.byWidget(widget)) == const Rect.fromLTWH(0, 0, 600, 47),
      );
      expect(strip, findsOneWidget);

      await scroll(tester, 80);

      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 47);
      expect(tester.getRect(find.byType(HomeFeedTabBar)).bottom, 47 + 96);
    });

    testWidgets('the pull to refresh spinner shows under the header', (tester) async {
      await pumpScreen(tester, viewSize: const Size(600, 800), statusBar: 47);

      expect(tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).edgeOffset, 96);
    });

    // `tapTab` would first scroll the feed up to the tab bar.
    for (final bool reduceMotion in <bool>[false, true]) {
      testWidgets('a tab comes back where the user left it, with the header on screen'
          '${reduceMotion ? ', also with reduce motion on' : ''}', (tester) async {
        when(
          () => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh')),
        ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'pop$i'))));
        when(
          () => fetchUseCase(any()),
        ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
        await pumpScreen(tester, viewSize: const Size(600, 800), disableAnimations: reduceMotion);
        final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
        await scroll(tester, -700);
        await scroll(tester, -700);
        await scroll(tester, 80);
        final double forYou = position.pixels;
        expect(forYou, greaterThan(1000));

        await tester.tap(tab('Popular'));
        await _settle(tester);
        expect(position.pixels, 0);
        await scroll(tester, -300);
        await scroll(tester, 40);
        final double popular = position.pixels;
        expect(popular, inExclusiveRange(0, forYou));

        await tester.tap(tab('For you'));
        await _settle(tester);
        expect(position.pixels, forYou);
        expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
        expect(tester.getRect(find.byType(HomeFeedTabBar)).bottom, 96);

        await tester.tap(tab('Popular'));
        await _settle(tester);
        expect(position.pixels, popular);
        expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);

        await scroll(tester, -300);
        expect(shown(tester, find.byType(HomeFeedTabBar)), isFalse);
      });
    }

    testWidgets('coming back to a deep tab keeps the bottom bar on screen', (tester) async {
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      final BottomBarController bottomBar = BottomBarController();
      addTearDown(bottomBar.dispose);
      await pumpScreen(tester, viewSize: const Size(600, 800), bottomBar: bottomBar);
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      await scroll(tester, -700);
      expect(bottomBar.isVisible, isFalse);
      await scroll(tester, 80);
      final double forYou = position.pixels;
      await tester.tap(tab('Popular'));
      await _settle(tester);

      await tester.tap(tab('For you'));
      await _settle(tester);

      expect(position.pixels, forYou);
      expect(bottomBar.isVisible, isTrue);
    });

    testWidgets('a changed content filter sends the other tabs back to the top', (tester) async {
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800));
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      await scroll(tester, -700);
      await scroll(tester, 80);
      await tester.tap(tab('Popular'));
      await _settle(tester);

      personalizedFeedSettingsRevision.value += 1;
      await _settle(tester);
      await tester.tap(tab('For you'));
      await _settle(tester);

      expect(position.pixels, 0);
    });

    for (final double scrolled in <double>[0, 700]) {
      testWidgets('a fresh page never changes the walls on screen, scrolled $scrolled', (tester) async {
        final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
        when(
          () => feedRepository.readCached(),
        ).thenAnswer((_) async => _page(List<String>.generate(60, (i) => 'old$i'), isStale: true));
        when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
        await pumpScreen(tester, viewSize: const Size(600, 800));
        final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
        if (scrolled > 0) await scroll(tester, -scrolled);
        final double before = position.pixels;
        Map<String, Rect> walls() => <String, Rect>{
          for (final Element tile in find.byType(FeedWallTile).evaluate())
            if ((tile.widget as FeedWallTile).item.id case final String id)
              if (tester.getRect(find.byWidget(tile.widget)) case final Rect rect
                  when rect.overlaps(const Rect.fromLTWH(0, 0, 600, 800)))
                id: rect,
        };
        final Map<String, Rect> shown = walls();
        expect(shown, isNotEmpty);

        fresh.complete(Result.success(_page(List<String>.generate(60, (i) => 'new$i'))));
        await _settle(tester);

        expect(position.pixels, before);
        expect(walls(), shown);
        for (int i = 0; i < 6; i++) {
          await scroll(tester, -700);
        }
        // The fresh walls follow below, each one once.
        final List<String> feed = tester
            .widget<FeedWallTile>(find.byType(FeedWallTile).last)
            .feed!
            .map((item) => item.id)
            .toList(growable: false);
        final int firstFresh = feed.indexWhere((id) => id.startsWith('new'));
        expect(feed.take(firstFresh), everyElement(startsWith('old')));
        expect(feed.skip(firstFresh), List<String>.generate(60, (i) => 'new$i'));
        expect(firstFresh, lessThan(45));
      });
    }

    testWidgets('fresh page replaces off-screen cache-extent tiles instead of keeping the whole saved page', (
      tester,
    ) async {
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(
        () => feedRepository.readCached(),
      ).thenAnswer((_) async => _page(List<String>.generate(24, (i) => 'old$i'), isStale: true));
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      await pumpScreen(tester, viewSize: const Size(600, 800));
      Map<String, Rect> visibleWalls() => <String, Rect>{
        for (final Element tile in find.byType(FeedWallTile).evaluate())
          if ((tile.widget as FeedWallTile).item.id case final String id)
            if (tester.getRect(find.byWidget(tile.widget)) case final Rect rect
                when rect.overlaps(const Rect.fromLTWH(0, 0, 600, 800)))
              id: rect,
      };
      final Map<String, Rect> shown = visibleWalls();
      expect(shown, isNotEmpty);
      // Scroll cache extent builds more tiles below the viewport than are visible on screen.
      expect(find.byType(FeedWallTile, skipOffstage: false).evaluate().length, greaterThan(shown.length));

      fresh.complete(Result.success(_page(List<String>.generate(24, (i) => 'new$i'))));
      await _settle(tester);

      expect(visibleWalls(), shown);
      final List<String> feed = tester
          .widget<FeedWallTile>(find.byType(FeedWallTile).first)
          .feed!
          .map((item) => item.id)
          .toList(growable: false);
      final int firstFresh = feed.indexWhere((id) => id.startsWith('new'));
      expect(firstFresh, shown.length);
      expect(feed.take(firstFresh), everyElement(startsWith('old')));
      expect(feed.skip(firstFresh), List<String>.generate(24, (i) => 'new$i'));
    });

    testWidgets('scrolling back up before the fresh page arrives does not keep tiles scrolled off screen', (
      tester,
    ) async {
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(
        () => feedRepository.readCached(),
      ).thenAnswer((_) async => _page(List<String>.generate(24, (i) => 'old$i'), isStale: true));
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      await pumpScreen(tester, viewSize: const Size(600, 800));
      await scroll(tester, -700);
      await scroll(tester, 700);
      final int visibleCount = find
          .byType(FeedWallTile)
          .evaluate()
          .where((tile) => tester.getRect(find.byWidget(tile.widget)).overlaps(const Rect.fromLTWH(0, 0, 600, 800)))
          .length;
      expect(visibleCount, greaterThan(0));

      fresh.complete(Result.success(_page(List<String>.generate(24, (i) => 'new$i'))));
      await _settle(tester);

      final List<String> feed = tester
          .widget<FeedWallTile>(find.byType(FeedWallTile).first)
          .feed!
          .map((item) => item.id)
          .toList(growable: false);
      expect(feed.indexWhere((id) => id.startsWith('new')), visibleCount);
    });

    testWidgets('deep carousel preview walls do not keep unbuilt external grid walls ahead of the fresh page', (
      tester,
    ) async {
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      FeedItemEntity externalItem(String id) => FeedItemEntity.wallhaven(
        id: id,
        wallpaper: WallhavenWallpaper(
          core: WallpaperCore(id: id, source: WallpaperSource.wallhaven, fullUrl: '', thumbnailUrl: ''),
        ),
      );
      final List<FeedItemEntity> cachedItems = <FeedItemEntity>[
        for (int i = 0; i < 12; i++) externalItem('ext$i'),
        for (int i = 0; i < 12; i++) _item('prism$i'),
      ];
      when(() => feedRepository.readCached()).thenAnswer(
        (_) async => PersonalizedFeedPage(
          items: cachedItems,
          hasMore: true,
          isStale: true,
          usedKeys: cachedItems.map((item) => item.canonicalKey).toList(growable: false),
        ),
      );
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      await pumpScreen(tester, viewSize: const Size(600, 800));
      final int visibleCount = find
          .byType(FeedWallTile)
          .evaluate()
          .where((tile) => tester.getRect(find.byWidget(tile.widget)).overlaps(const Rect.fromLTWH(0, 0, 600, 800)))
          .length;
      expect(visibleCount, lessThan(12));

      fresh.complete(Result.success(_page(List<String>.generate(24, (i) => 'new$i'))));
      await _settle(tester);

      final FeedCarousel carousel = tester.widget<FeedCarousel>(find.byType(FeedCarousel));
      expect(carousel.previewWalls.map((item) => item.id), <String>['prism0', 'prism1', 'prism2', 'prism3']);
      final List<String> feed = tester
          .widget<FeedWallTile>(find.byType(FeedWallTile).first)
          .feed!
          .map((item) => item.id)
          .toList(growable: false);
      expect(feed.indexWhere((id) => id.startsWith('new')), visibleCount);
      expect(feed.take(visibleCount), List<String>.generate(visibleCount, (i) => 'ext$i'));
    });

    testWidgets('boosted first wall and extra feed rows keep scroll position and layout steady on fresh page', (
      tester,
    ) async {
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      final settings = SettingsLocalDataSource(InMemoryLocalStore());
      await settings.set(AppSessionTracker.sessionCountKey, 1);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      final viewed = RecentlyViewedStore(settings);
      getIt.registerSingleton<RecentlyViewedStore>(viewed);
      getIt.registerSingleton<SyncedHistoryStore>(
        SyncedHistoryStore(settings, FakeFirestoreClient(), ownerId: () => ''),
      );
      final DateTime sessionStart = DateTime(2026, 10, 29, 10);
      for (int i = 0; i < 4; i++) {
        await viewed.record(
          HistoryWall.tryCreate(
            id: 'pickup-$i',
            source: WallpaperSource.prism,
            thumbnailUrl: 'https://example.com/pickup-$i-thumb.jpg',
            action: HistoryAction.view,
            at: sessionStart.subtract(Duration(minutes: 60 + i)),
          )!,
        );
      }
      moodRepository.moods = <MoodList>[
        MoodList(mood: WallMood.dreamy, wallIds: List<String>.generate(12, (i) => 'd$i')),
        MoodList(mood: WallMood.minimal, wallIds: List<String>.generate(12, (i) => 'm$i')),
      ];
      when(() => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh'))).thenAnswer(
        (_) async => TrendingFetch.success(<PrismWallpaper>[
          _wall('old0', boostedUntil: DateTime.now().add(const Duration(hours: 2))),
        ]),
      );
      when(
        () => feedRepository.readCached(),
      ).thenAnswer((_) async => _page(List<String>.generate(24, (i) => 'old$i'), isStale: true));
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      await pumpScreen(tester, viewSize: const Size(600, 800), sessionStartedAt: sessionStart);
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      await scroll(tester, -700);
      final double before = position.pixels;
      expect(before, greaterThan(0));
      Map<String, Rect> visibleWalls() => <String, Rect>{
        for (final Element tile in find.byType(FeedWallTile).evaluate())
          if ((tile.widget as FeedWallTile).item.id case final String id)
            if (tester.getRect(find.byWidget(tile.widget)) case final Rect rect
                when rect.overlaps(const Rect.fromLTWH(0, 0, 600, 800)))
              id: rect,
      };
      final Map<String, Rect> shown = visibleWalls();
      expect(shown, isNotEmpty);
      final Rect? pickUpBefore = find.byType(PickUpRow).evaluate().isEmpty
          ? null
          : tester.getRect(find.byType(PickUpRow));
      final Rect? moodBefore = find.byType(MoodRow).evaluate().isEmpty
          ? null
          : tester.getRect(find.byType(MoodRow).first);

      fresh.complete(Result.success(_page(List<String>.generate(24, (i) => 'new$i'))));
      await _settle(tester);

      expect(position.pixels, before);
      expect(visibleWalls(), shown);
      if (pickUpBefore != null) expect(tester.getRect(find.byType(PickUpRow)), pickUpBefore);
      if (moodBefore != null) expect(tester.getRect(find.byType(MoodRow).first), moodBefore);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a fresh For you page moves For you to the top and leaves the shown tab alone', (tester) async {
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(
        () => feedRepository.readCached(),
      ).thenAnswer((_) async => _page(List<String>.generate(60, (i) => 'old$i'), isStale: true));
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      when(
        () => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh')),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'pop$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800));
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      await scroll(tester, -700);
      await scroll(tester, 80);
      await tester.tap(tab('Popular'));
      await _settle(tester);
      await scroll(tester, -500);
      await scroll(tester, 80);
      final double popular = position.pixels;

      fresh.complete(Result.success(_page(List<String>.generate(60, (i) => 'new$i'))));
      await _settle(tester);
      expect(position.pixels, popular);

      await tester.tap(tab('For you'));
      await _settle(tester);
      expect(position.pixels, 0);
    });

    testWidgets('returning to a shorter tab clamps the offset without bouncing past the end', (tester) async {
      int popularCalls = 0;
      when(
        () => feedRepository.fetchPopular(
          forceRefresh: any(named: 'forceRefresh'),
          allowSavedFallback: any(named: 'allowSavedFallback'),
        ),
      ).thenAnswer((_) async {
        popularCalls++;
        final int count = popularCalls == 1 ? 60 : 2;
        return Result.success(_page(List<String>.generate(count, (i) => 'pop$i')));
      });
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800), disableAnimations: true);
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      await tester.tap(tab('Popular'));
      await _settle(tester);
      await scroll(tester, -700);
      await scroll(tester, -700);
      await scroll(tester, 80);
      expect(position.pixels, greaterThan(1000));

      // Leave Popular while its saved offset is > 1000, then shrink Popular's content while offscreen.
      final PagedFeedBloc popularBloc = tester.widget<PagedChipSliver>(find.byType(PagedChipSliver)).bloc;
      await tester.tap(tab('For you'));
      await _settle(tester);
      popularBloc.add(const PagedFeedEvent.refreshRequested());
      await _settle(tester);

      await tester.tap(tab('Popular'));
      await tester.pump();
      expect(position.pixels, lessThanOrEqualTo(position.maxScrollExtent));
      expect(position.pixels, 0);
      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
    });

    testWidgets('switching from a scrolled tab does not fire scroll milestones on the destination tab', (tester) async {
      final FakeAppAnalytics tracked = FakeAppAnalytics();
      AnalyticsRuntime.instance = tracked;
      when(
        () => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh')),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'pop$i'))));
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800));

      await tester.tap(tab('Popular'));
      await _settle(tester);
      await tester.tap(tab('For you'));
      await _settle(tester);

      await scroll(tester, -700);
      await scroll(tester, -700);
      await scroll(tester, 80);
      tracked.events.clear();

      await tester.tap(tab('Popular'));
      await _settle(tester);

      final List<ScrollMilestoneReachedEvent> popularMilestones = tracked.events
          .whereType<ScrollMilestoneReachedEvent>()
          .where((e) => e.surface == AnalyticsSurfaceValue.homePopularGrid)
          .toList();
      expect(popularMilestones, isEmpty);
    });

    testWidgets('restoring a tab near the bottom still triggers auto-paging for that tab', (tester) async {
      int latestCalls = 0;
      final Completer<Result<List<PrismWallpaper>>> page2 = Completer<Result<List<PrismWallpaper>>>();
      when(() => prismRepository.hasMore).thenReturn(true);
      when(() => prismRepository.fetchFeed(refresh: any(named: 'refresh'))).thenAnswer((_) {
        latestCalls++;
        if (latestCalls == 1) {
          return Future<Result<List<PrismWallpaper>>>.value(
            Result.success(List<PrismWallpaper>.generate(24, (i) => _wall('late1_$i'))),
          );
        }
        if (latestCalls == 2) return page2.future;
        return Future<Result<List<PrismWallpaper>>>.value(
          Result.success(List<PrismWallpaper>.generate(24, (i) => _wall('late3_$i'))),
        );
      });
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800), disableAnimations: true);
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      await tapTab(tester, 'Latest');
      await _settle(tester);
      expect(latestCalls, 1);

      position.jumpTo(position.maxScrollExtent - 100);
      await _settle(tester);
      expect(latestCalls, 2);
      await scroll(tester, 80);

      await tester.tap(tab('For you'));
      await _settle(tester);
      page2.complete(Result.success(<PrismWallpaper>[_wall('late2_0')]));
      await _settle(tester);
      expect(latestCalls, 2);

      await tapTab(tester, 'Latest');
      await _settle(tester);
      expect(latestCalls, 3);
    });

    testWidgets('a programmatic tab change while scrolling stops the snap and reveals the header', (tester) async {
      when(
        () => feedRepository.fetchPopular(forceRefresh: any(named: 'forceRefresh')),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'pop$i'))));
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800));
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      await tester.tap(tab('Popular'));
      await _settle(tester);
      await scroll(tester, -600);
      await scroll(tester, 80);
      final double popular = position.pixels;
      expect(popular, greaterThan(400));

      await tester.tap(tab('For you'));
      await _settle(tester);
      // Fling For you so it is actively moving with the header hidden, then switch via the bloc (push/link).
      await tester.fling(find.byType(CustomScrollView), const Offset(0, -1200), 1800);
      await tester.pump(const Duration(milliseconds: 50));
      feedBloc(tester).add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.popular));
      await _settle(tester);

      expect(position.pixels, popular);
      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
      expect(tester.getRect(find.byType(HomeFeedTabBar)).bottom, 96);
    });

    testWidgets('signing out drops saved Following scroll offset before showing sign-in prompt', (tester) async {
      when(
        () => feedRepository.fetchFollowing(
          page: any(named: 'page'),
          forceRefresh: any(named: 'forceRefresh'),
        ),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'fol$i'))));
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800), disableAnimations: true);
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      await tapTab(tester, 'Following');
      await _settle(tester);
      await scroll(tester, -700);
      await scroll(tester, 80);
      expect(position.pixels, greaterThan(400));

      await tester.tap(tab('For you'));
      await _settle(tester);
      app_state.prismUser = app_constants.createGuestPrismUser();

      await tapTab(tester, 'Following');
      await _settle(tester);

      expect(position.pixels, 0);
      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
    });

    testWidgets('a tab opened for the first time starts at the top', (tester) async {
      await pumpScreen(tester, viewSize: const Size(600, 800));
      await scroll(tester, -700);
      await scroll(tester, 80);
      final ScrollableState scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.pixels, greaterThan(0));

      await tapTab(tester, 'Popular');
      await _settle(tester);

      expect(scrollable.position.pixels, 0);
      expect(tester.getRect(find.byType(PrismTopAppBar)).top, 0);
    });

    testWidgets('a steady fast scroll does not wait at the end for the next page', (tester) async {
      int page = 0;
      when(() => fetchUseCase(any())).thenAnswer((_) async {
        final int current = page++;
        // A page takes this long on a real phone.
        if (current > 0) await Future<void>.delayed(const Duration(milliseconds: 1100));
        return Result.success(_page(List<String>.generate(24, (i) => 'p$current-$i'), hasMore: true));
      });
      await pumpScreen(tester, viewSize: const Size(360, 800));
      final ScrollPosition position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;

      int waitedMs = 0;
      // 1,500 pixels a second for 12,000 pixels.
      for (double scrolled = 0; scrolled < 12000 && waitedMs < 20000;) {
        final double next = math.min(position.pixels + 24, position.maxScrollExtent);
        if (next > position.pixels) {
          scrolled += next - position.pixels;
          position.jumpTo(next);
        } else {
          waitedMs += 16;
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
      await _settle(tester);

      expect(page, greaterThan(2));
      expect(waitedMs, lessThan(100));
    });

    testWidgets('switching from a scrolled tab to a short tab at the top does not fetch page 2', (tester) async {
      int latestCalls = 0;
      when(() => prismRepository.hasMore).thenReturn(true);
      when(() => prismRepository.fetchFeed(refresh: any(named: 'refresh'))).thenAnswer((_) async {
        latestCalls++;
        return Result.success(List<PrismWallpaper>.generate(12, (i) => _wall('late${latestCalls}_$i')));
      });
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(_page(List<String>.generate(60, (i) => 'wall$i'))));
      await pumpScreen(tester, viewSize: const Size(600, 800), disableAnimations: true);

      await tapTab(tester, 'Latest');
      await _settle(tester);
      expect(latestCalls, 1);

      await tester.tap(tab('For you'));
      await _settle(tester);
      await scroll(tester, -700);
      await scroll(tester, 80);

      await tapTab(tester, 'Latest');
      await _settle(tester);

      expect(latestCalls, 1);
    });
  });
}

PrismUsersV2 _user({required bool loggedIn}) {
  final String now = DateTime.now().toUtc().toIso8601String();
  return PrismUsersV2(
    username: '',
    email: 'me@example.com',
    id: 'me',
    createdAt: now,
    premium: false,
    lastLoginAt: now,
    links: const <String, String>{},
    followers: const <String>[],
    following: const <String>[],
    profilePhoto: '',
    bio: '',
    loggedIn: loggedIn,
    badges: const [],
    subPrisms: const <String>[],
    coins: 0,
    transactions: const [],
    name: '',
    coverPhoto: '',
  );
}

/// The skeletons and the progress bar animate for ever, so `pumpAndSettle` would hang.
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
