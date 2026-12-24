import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_app_analytics.dart';
import '../../../../support/fake_firestore_client.dart';
import '../../../../support/fake_user_block_repository.dart';
import '../../../../support/in_memory_local_store.dart';

class _MockFetchPersonalizedFeedUseCase extends Mock implements FetchPersonalizedFeedUseCase {}

class _MockPersonalizedFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _MockDropsRepository extends Mock implements DropsRepository {}

FeedItemEntity _item(String id) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/$id.jpg',
      thumbnailUrl: 'https://example.com/$id-thumb.jpg',
      authorUid: 'creator@example.com',
    ),
  ),
);

void main() {
  late _MockFetchPersonalizedFeedUseCase fetchUseCase;
  late _MockPersonalizedFeedRepository repository;
  late _MockDropsRepository dropsRepository;
  late FakeAppAnalytics analytics;

  setUpAll(() {
    registerFallbackValue(_item('fallback'));
    registerFallbackValue(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
  });

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    fetchUseCase = _MockFetchPersonalizedFeedUseCase();
    repository = _MockPersonalizedFeedRepository();
    dropsRepository = _MockDropsRepository();
    EconomyConfig.current = EconomyConfig.defaults;
    when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(null));
    when(() => repository.readCached()).thenAnswer((_) async => null);
    when(() => repository.lessLikeThis(any())).thenAnswer((_) async {});
    when(() => repository.undoLessLikeThis(any())).thenAnswer((_) async {});
    when(() => repository.recordShown(any())).thenAnswer((_) async {});
  });

  tearDown(() {
    AnalyticsRuntime.reset();
    EconomyConfig.current = EconomyConfig.defaults;
  });

  test('tracks initial chip exposure, cache fallback context, and less-like-this hide/undo', () async {
    final FeedItemEntity wall = _item('wall-1');
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[wall], hasMore: false, fromCache: true, isStale: true),
      ),
    );
    final bloc = PersonalizedFeedBloc(
      fetchUseCase,
      repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      dropsRepository,
    );
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);

    final FeedChipExposedEvent exposed = analytics.events.whereType<FeedChipExposedEvent>().single;
    expect(exposed.chip, HomeFeedChip.forYou);

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.fromCache, isTrue);
    expect(loaded.isStale, isTrue);
    expect(loaded.page, 1);

    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(wall));
    await Future<void>.delayed(Duration.zero);
    bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(wall, index: 0));
    await Future<void>.delayed(Duration.zero);

    final List<FeedLessLikeThisEvent> feedback = analytics.events.whereType<FeedLessLikeThisEvent>().toList();
    expect(feedback, hasLength(2));
    expect(feedback[0].itemId, 'wall-1');
    expect(feedback[0].undone, isFalse);
    expect(feedback[1].itemId, 'wall-1');
    expect(feedback[1].undone, isTrue);
    expect(feedback[1].index, 0);
  });

  test('feed_chip_exposed marks isRestored false on fresh install and true when restored from saved prefs', () async {
    when(
      () => fetchUseCase(any()),
    ).thenAnswer((_) async => Result.success(const PersonalizedFeedPage(items: <FeedItemEntity>[], hasMore: false)));
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final LayoutPrefsStore freshLayout = LayoutPrefsStore(settings, FakeFirestoreClient());
    addTearDown(freshLayout.dispose);

    final freshBloc = PersonalizedFeedBloc(
      fetchUseCase,
      repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      dropsRepository,
      freshLayout,
    );
    addTearDown(freshBloc.close);

    freshBloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);

    final FeedChipExposedEvent freshExposed = analytics.events.whereType<FeedChipExposedEvent>().single;
    expect(freshExposed.chip, HomeFeedChip.forYou);
    expect(freshExposed.isRestored, isFalse);

    // Switching chip persists trending and emits exposure with isRestored: false.
    freshBloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.trending));
    await Future<void>.delayed(Duration.zero);
    final FeedChipExposedEvent switchExposed = analytics.events.whereType<FeedChipExposedEvent>().last;
    expect(switchExposed.chip, HomeFeedChip.trending);
    expect(switchExposed.isRestored, isFalse);

    // New bloc reading the same persisted store restores trending with isRestored: true.
    analytics.events.clear();
    final LayoutPrefsStore restoredLayout = LayoutPrefsStore(settings, FakeFirestoreClient());
    addTearDown(restoredLayout.dispose);
    final restoredBloc = PersonalizedFeedBloc(
      fetchUseCase,
      repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      dropsRepository,
      restoredLayout,
    );
    addTearDown(restoredBloc.close);

    restoredBloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);

    final FeedChipExposedEvent restoredExposed = analytics.events.whereType<FeedChipExposedEvent>().single;
    expect(restoredExposed.chip, HomeFeedChip.trending);
    expect(restoredExposed.isRestored, isTrue);
  });
}
