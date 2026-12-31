// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/auth/badge_model.dart';
import 'package:Prism/auth/transaction_model.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/personalized_feed/data/personalized_feed_repository_impl.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_user_block_repository.dart';
import '../../../../support/in_memory_local_store.dart';

class _EmptyFeedCache extends FeedCacheLocalDataSource {
  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async => null;

  @override
  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) async {}
}

class _CountingFirestore extends Fake implements FirestoreClient {
  int freshCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    if (spec.sourceTag != 'personalized.fresh') return <T>[];
    freshCalls++;
    return <T>[
      map(<String, dynamic>{
        'wallpaper_url': 'https://example.com/primed-result.jpg',
        'wallpaper_thumb': 'https://example.com/primed-result-thumb.jpg',
        'wallpaper_provider': 'prism',
        'review': true,
        'email': 'primed@example.com',
        'creatorUid': 'primed-creator',
        'createdAt': '2026-09-01T00:00:00Z',
      }, 'primed-result'),
    ];
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async => null;
}

class _EmptyWallhaven extends Fake implements WallhavenWallpaperRepository {
  @override
  Future<Result<List<WallhavenWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int categories = 100,
    int purity = 100,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? minResolution,
    String? sorting,
    String? colors,
    bool preferFreshCache = false,
  }) async => Result.success(<WallhavenWallpaper>[]);
}

class _EmptyPexels extends Fake implements PexelsWallpaperRepository {
  @override
  Future<Result<List<PexelsWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? color,
    bool preferFreshCache = false,
  }) async => Result.success(<PexelsWallpaper>[]);
}

class _EmptyFavourites extends Fake implements FavouriteWallsRepository {
  _EmptyFavourites({this.gate});

  final Completer<void>? gate;

  @override
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId}) async {
    if (gate != null) await gate!.future;
    return Result.success(<FavouriteWallEntity>[]);
  }
}

class _EmptyBlocks extends Fake implements UserBlockRepository {
  @override
  BlockedCreators get blockedCreators => KnownBlockedCreators(const <String>{});

  @override
  Future<BlockedCreators> loadBlockedCreators() async => KnownBlockedCreators(const <String>{});
}

class _NoopOfflineCatalog extends OfflineWallpaperCatalog {
  @override
  Future<void> remember(Iterable<FeedItemEntity> items) async {}
}

class _EmptyDrops extends Fake implements DropsRepository {
  @override
  Future<Result<DropEntity?>> fetchLive(DateTime now) async => Result.success<DropEntity?>(null);
}

PrismUsersV2 _signedInUser({required String id, bool premium = false}) {
  final String now = DateTime.now().toUtc().toIso8601String();
  return PrismUsersV2(
    username: 'tester',
    email: '$id@example.com',
    id: id,
    createdAt: now,
    premium: premium,
    lastLoginAt: now,
    links: const <String, String>{},
    followers: const <String>[],
    following: const <String>[],
    profilePhoto: '',
    bio: '',
    loggedIn: true,
    badges: const <Badge>[],
    subPrisms: const <String>[],
    coins: 0,
    transactions: const <PrismTransaction>[],
    name: 'Tester',
    coverPhoto: '',
  );
}

({PersonalizedFeedRepositoryImpl repository, SettingsLocalDataSource settings, TasteSignalStore tasteSignals})
_buildRepository({required _CountingFirestore firestore, FavouriteWallsRepository? favourites}) {
  final settings = SettingsLocalDataSource(InMemoryLocalStore());
  final tasteSignals = TasteSignalStore(settings);
  return (
    repository: PersonalizedFeedRepositoryImpl(
      firestore,
      _EmptyFeedCache(),
      settings,
      _EmptyWallhaven(),
      _EmptyPexels(),
      _EmptyBlocks(),
      favourites ?? _EmptyFavourites(),
      tasteSignals,
      FeedImpressionStore(settings),
      offlineCatalog: _NoopOfflineCatalog(),
    ),
    settings: settings,
    tasteSignals: tasteSignals,
  );
}

void main() {
  setUp(() => app_state.prismUser = createGuestPrismUser());
  tearDown(() {
    app_state.prismUser = createGuestPrismUser();
    AnalyticsRuntime.reset();
    EconomyConfig.current = EconomyConfig.defaults;
  });

  test('onboarding prime survives end-of-onboarding writes and Home takes it with one query', () async {
    app_state.prismUser = _signedInUser(id: 'new-user');
    final firestore = _CountingFirestore();
    final env = _buildRepository(firestore: firestore);
    await env.settings.set(OnboardingV2Keys.selectedInterests, 'Nature,Abstract');
    env.repository.warmCache();

    final PersonalizedFeedPage? firstPrime = await env.repository.primeFirstPage();
    final PersonalizedFeedPage? secondPrime = await env.repository.primeFirstPage();
    expect(firstPrime?.items.map((item) => item.id), <String>['primed-result']);
    expect(secondPrime?.items.map((item) => item.id), <String>['primed-result']);
    expect(firestore.freshCalls, 1);

    await env.settings.set('analytics_verified_purchase_transactions', <String>['tx-1']);
    await env.settings.set('paywall_ad_watch_count', 0);
    await env.settings.set(OnboardingV2Keys.onboardedNew, true);
    app_state.prismUser = _signedInUser(id: 'new-user', premium: true);

    final bloc = PersonalizedFeedBloc(
      FetchPersonalizedFeedUseCase(env.repository),
      env.repository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _EmptyDrops(),
    );
    addTearDown(bloc.close);

    final List<List<String>> visiblePages = <List<String>>[];
    final subscription = bloc.stream.listen((state) {
      if (state.items.isNotEmpty) visiblePages.add(state.items.map((item) => item.id).toList());
    });
    addTearDown(subscription.cancel);

    bloc.add(const PersonalizedFeedEvent.started());
    await bloc.stream.firstWhere((state) => state.status == LoadStatus.success && !state.isRefreshing);

    expect(visiblePages.first, <String>['primed-result']);
    expect(bloc.state.items.map((item) => item.id), <String>['primed-result']);
    expect(firestore.freshCalls, 1);

    // Refresh before Home records any impressions, so the prime key has not changed.
    final Future<PersonalizedFeedState> refreshed = bloc.stream
        .skipWhile((state) => state.status != LoadStatus.loading)
        .firstWhere((state) => state.status == LoadStatus.success && !state.isRefreshing);
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await refreshed;
    expect(firestore.freshCalls, 2);
  });

  test('a slow empty favourites seed after timeout does not invalidate the primed page', () async {
    app_state.prismUser = _signedInUser(id: 'slow-fav-user');
    final firestore = _CountingFirestore();
    final favouritesGate = Completer<void>();
    final env = _buildRepository(
      firestore: firestore,
      favourites: _EmptyFavourites(gate: favouritesGate),
    );

    final PersonalizedFeedPage? primed = await env.repository.primeFirstPage();
    expect(primed?.items.map((item) => item.id), <String>['primed-result']);
    expect(firestore.freshCalls, 1);

    favouritesGate.complete();
    await pumpEventQueue();
    expect(env.tasteSignals.isSeeded, isTrue);

    final result = await env.repository.fetch(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    expect(result.isSuccess, isTrue);
    expect(result.data?.items.map((item) => item.id), <String>['primed-result']);
    expect(firestore.freshCalls, 1);
  });
}
