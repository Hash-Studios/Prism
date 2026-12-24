import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/moods/biz/mood_walls_cubit.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/repositories/mood_repository.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/following_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/popular_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/personalized_feed/views/pages/personalized_feed_screen.dart';
import 'package:Prism/features/prism_feed/biz/bloc/latest_feed_bloc.j.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/trending/biz/bloc/trending_bloc.j.dart';
import 'package:Prism/features/trending/domain/usecases/fetch_trending_usecase.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/empty_editors_choice_repository.dart';
import '../../../support/empty_weekly_challenges_repository.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/favourite_test_scope.dart';
import '../../../support/in_memory_local_store.dart';
import '../../creator_directory/creator_directory_test_support.dart';

class _MockFetchUseCase extends Mock implements FetchPersonalizedFeedUseCase {}

class _MockFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _MockPrismRepository extends Mock implements PrismWallpaperRepository {}

class _MockFetchTrending extends Mock implements FetchTrendingUseCase {}

class _MockWotdBloc extends MockBloc<WotdEvent, WotdState> implements WotdBloc {}

class _MockFavouriteBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState> implements FavouriteWallsBloc {}

class _MockNotificationsBloc extends MockBloc<InAppNotificationsEvent, InAppNotificationsState>
    implements InAppNotificationsBloc {}

class _FakeDropsRepository implements DropsRepository {
  @override
  Future<Result<DropEntity?>> fetchLive(DateTime now) async => Result.success<DropEntity?>(null);

  @override
  Future<Result<DropEntity?>> fetchByWeekKey(String weekKey) async => Result.success<DropEntity?>(null);

  @override
  Future<Result<String>> rename(String weekKey, String title) async => Result.success<String>(title);
}

class _EmptyMoodRepository implements MoodRepository {
  @override
  Future<List<MoodList>> fetchMoods() async => const <MoodList>[];

  @override
  Future<List<PrismWallpaper>> fetchMoodWalls(List<String> ids, {bool keepOrder = false}) async =>
      const <PrismWallpaper>[];

  @override
  Stream<void> watchVisibilityChanges() => const Stream<void>.empty();
}

void main() {
  setUpFavouriteCounts();

  late FakeAppAnalytics analytics;

  setUpAll(() {
    registerFallbackValue(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    registerFallbackValue(const NoParams());
  });

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    EconomyConfig.current = EconomyConfig.defaults;
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u1'
      ..loggedIn = true;

    final fetchUseCase = _MockFetchUseCase();
    final feedRepository = _MockFeedRepository();
    final prismRepository = _MockPrismRepository();
    final fetchTrending = _MockFetchTrending();
    final blockRepository = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final moodRepository = _EmptyMoodRepository();

    when(() => feedRepository.readCached()).thenAnswer((_) async => null);
    when(() => feedRepository.recordShown(any())).thenAnswer((_) async {});
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(const PersonalizedFeedPage(items: <FeedItemEntity>[], hasMore: false)));
    when(() => fetchTrending.readCached()).thenAnswer((_) async => const <PrismWallpaper>[]);
    when(
      () => fetchTrending(any(), forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => TrendingFetch.success(const <PrismWallpaper>[]));

    getIt
      ..registerFactory<WeeklyChallengesCubit>(() => WeeklyChallengesCubit(const EmptyWeeklyChallengesRepository()))
      ..registerFactory<PersonalizedFeedBloc>(
        () => PersonalizedFeedBloc(fetchUseCase, feedRepository, blockRepository, _FakeDropsRepository()),
      )
      ..registerFactory<LatestFeedBloc>(() => LatestFeedBloc(prismRepository))
      ..registerFactory<FollowingFeedBloc>(() => FollowingFeedBloc(feedRepository))
      ..registerFactory<PopularFeedBloc>(() => PopularFeedBloc(feedRepository))
      ..registerFactory<TrendingBloc>(() => TrendingBloc(fetchTrending, blockRepository))
      ..registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()))
      ..registerSingleton<UserBlockRepository>(blockRepository)
      ..registerLazySingleton<MoodsCubit>(() => MoodsCubit(moodRepository))
      ..registerFactory<MoodWallsCubit>(() => MoodWallsCubit(moodRepository))
      ..registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(const EmptyEditorsChoiceRepository()));
    registerCreatorDirectoryFakes();
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    EconomyConfig.current = EconomyConfig.defaults;
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  testWidgets('feed_chip_dwell pauses on tab switch, flushes on pause, and ignores resume while hidden', (
    tester,
  ) async {
    final wotd = _MockWotdBloc();
    when(() => wotd.state).thenReturn(WotdState.initial());
    final favourites = _MockFavouriteBloc();
    when(() => favourites.state).thenReturn(FavouriteWallsState.initial());
    final notifications = _MockNotificationsBloc();
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());

    DateTime now = DateTime.utc(2026, 12, 22, 12);
    final ValueNotifier<bool> tabVisible = ValueNotifier<bool>(true);
    addTearDown(tabVisible.dispose);

    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: tabVisible,
            builder: (_, visible, child) => TickerMode(enabled: visible, child: child!),
            child: MultiBlocProvider(
              providers: [
                BlocProvider<WotdBloc>.value(value: wotd),
                BlocProvider<FavouriteWallsBloc>.value(value: favourites),
                BlocProvider<InAppNotificationsBloc>.value(value: notifications),
              ],
              child: PersonalizedFeedScreen(dwellClock: () => now),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Active dwell on Home tab for 2s.
    now = now.add(const Duration(milliseconds: 2000));

    // Switch to another bottom-nav tab -> TickerMode becomes false -> dwell pauses.
    tabVisible.value = false;
    await tester.pump();
    now = now.add(const Duration(seconds: 10));

    // App goes to background -> flushes the 2s segment (excluding the 10s away on another tab).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    final FeedChipDwellEvent backgroundFlush = analytics.events.whereType<FeedChipDwellEvent>().single;
    expect(backgroundFlush.chip, HomeFeedChip.forYou);
    expect(backgroundFlush.durationMs, 2000);

    // App resumes while STILL on another tab -> MUST NOT start/count dwell.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    now = now.add(const Duration(seconds: 8));

    // Return to Home tab -> starts fresh segment and counts only visible time (1.5s).
    tabVisible.value = true;
    await tester.pump();
    now = now.add(const Duration(milliseconds: 1500));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final List<FeedChipDwellEvent> dwells = analytics.events.whereType<FeedChipDwellEvent>().toList();
    expect(dwells, hasLength(2));
    expect(dwells.last.chip, HomeFeedChip.forYou);
    expect(dwells.last.durationMs, 1500);
  });
}
