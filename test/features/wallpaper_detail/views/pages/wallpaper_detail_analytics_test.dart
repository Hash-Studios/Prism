// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:file/local.dart' as local;
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_app_analytics.dart';
import '../../../../support/favourite_test_scope.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../../../support/offline_asset_fixture.dart';

class _MockDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState> implements WallpaperDetailBloc {}

FeedItemEntity _wallhaven(String id) => FeedItemEntity.wallhaven(
  id: id,
  wallpaper: WallhavenWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.wallhaven,
      fullUrl: 'https://w.wallhaven.cc/full/$id/wallhaven-$id.png',
      thumbnailUrl: 'https://th.wallhaven.cc/lg/$id/$id.png',
    ),
  ),
);

WallpaperFeed _feedOf(BuildContext context, List<FeedItemEntity> items) => WallpaperFeed(
  grid: context,
  tiles: [for (final (int i, FeedItemEntity item) in items.indexed) (item: item, index: i, heroTag: 'tile-$i')],
);

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  final Stopwatch clock = Stopwatch()..start();
  while (!done() && clock.elapsed < const Duration(seconds: 5)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'condition not reached in time');
}

void main() {
  setUpFavouriteCounts();
  setUpAll(() => registerFallbackValue(const OnPanelOpened()));

  late OfflineAssetFixture offlineAssets;
  late FakeAppAnalytics analytics;
  final Set<String> failingUrls = <String>{};
  final List<FeedItemEntity> blocWalls = <FeedItemEntity>[];

  setUp(() async {
    failingUrls.clear();
    blocWalls.clear();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    offlineAssets = await OfflineAssetFixture.create(cacheMissByDefault: true);
    offlineAssets.install();
    final File pngFile = offlineAssets.createImageSync('wall.png');
    when(() => offlineAssets.cacheManager.removeFile(any())).thenAnswer((_) async {});
    when(
      () => offlineAssets.cacheManager.getFileStream(
        any(),
        withProgress: any(named: 'withProgress'),
        headers: any(named: 'headers'),
        key: any(named: 'key'),
      ),
    ).thenAnswer((Invocation invocation) async* {
      final String url = invocation.positionalArguments.first as String;
      if (failingUrls.contains(url)) throw Exception('network failure for $url');
      yield FileInfo(
        const local.LocalFileSystem().file(pngFile.path),
        FileSource.Online,
        DateTime.now().add(const Duration(days: 7)),
        url,
      );
    });

    getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
    getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore())));
    getIt.registerLazySingleton<RecentlyViewedStore>(
      () => RecentlyViewedStore(SettingsLocalDataSource(InMemoryLocalStore())),
    );
    getIt.registerFactory<WallpaperDetailBloc>(() {
      final _MockDetailBloc bloc = _MockDetailBloc();
      final FeedItemEntity entity = blocWalls.removeAt(0);
      whenListen(
        bloc,
        const Stream<WallpaperDetailState>.empty(),
        initialState: WallpaperDetailLoaded(
          entity: entity,
          paletteLoading: false,
          recommendations: const RecommendationState.exhausted(),
        ),
      );
      return bloc;
    });
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    PaintingBinding.instance.imageCache.clear();
    await offlineAssets.dispose();
    await getIt.reset();
  });

  Future<void> pumpFeed(WidgetTester tester, {required List<FeedItemEntity> feed, required FeedItemEntity open}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => WallpaperDetailScreen(
            entity: open,
            feed: _feedOf(context, feed),
            heroTag: 'tile-${feed.indexOf(open)}',
          ).wrappedRoute(context),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('wall that loads emits exactly one success wallpaper_image_load_result and zero failures', (
    tester,
  ) async {
    final FeedItemEntity a = _wallhaven('a');
    blocWalls.add(a);
    await pumpFeed(tester, feed: <FeedItemEntity>[a], open: a);

    await _pumpUntil(tester, () => analytics.events.whereType<WallpaperImageLoadResultEvent>().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    final List<WallpaperImageLoadResultEvent> results = analytics.events
        .whereType<WallpaperImageLoadResultEvent>()
        .toList();
    expect(results, hasLength(1));
    expect(results.single.itemId, 'a');
    expect(results.single.result, BinaryResultValue.success);
    expect(results.single.isRetry, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wall whose full image fails emits exactly one failure wallpaper_image_load_result', (tester) async {
    final FeedItemEntity a = _wallhaven('a');
    failingUrls.add(a.fullUrl);
    blocWalls.add(a);
    await pumpFeed(tester, feed: <FeedItemEntity>[a], open: a);

    await _pumpUntil(tester, () => analytics.events.whereType<WallpaperImageLoadResultEvent>().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    final List<WallpaperImageLoadResultEvent> results = analytics.events
        .whereType<WallpaperImageLoadResultEvent>()
        .toList();
    expect(results, hasLength(1));
    expect(results.single.itemId, 'a');
    expect(results.single.result, BinaryResultValue.failure);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wall with no full link succeeds when its thumbnail paints', (tester) async {
    const FeedItemEntity exclusive = FeedItemEntity.prism(
      id: 'exclusive',
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: 'exclusive',
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/exclusive-thumb.jpg',
        ),
      ),
    );
    blocWalls.add(exclusive);
    await pumpFeed(tester, feed: <FeedItemEntity>[exclusive], open: exclusive);
    await _pumpUntil(tester, () => analytics.events.whereType<WallpaperImageLoadResultEvent>().isNotEmpty);
    final WallpaperImageLoadResultEvent result = analytics.events.whereType<WallpaperImageLoadResultEvent>().single;
    expect(result.itemId, 'exclusive');
    expect(result.result, BinaryResultValue.success);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a late failure of the variant that faded out does not end the new variant attempt', (tester) async {
    final FeedItemEntity a = _wallhaven('a');
    final FeedItemEntity b = _wallhaven('b');
    failingUrls.add(a.fullUrl);
    final StreamController<WallpaperDetailState> states = StreamController<WallpaperDetailState>.broadcast();
    addTearDown(states.close);
    WallpaperDetailLoaded loaded(FeedItemEntity entity) => WallpaperDetailLoaded(
      entity: entity,
      paletteLoading: false,
      recommendations: const RecommendationState.exhausted(),
    );
    await getIt.unregister<WallpaperDetailBloc>();
    getIt.registerFactory<WallpaperDetailBloc>(() {
      final _MockDetailBloc bloc = _MockDetailBloc();
      whenListen(bloc, states.stream, initialState: loaded(a));
      return bloc;
    });
    await pumpFeed(tester, feed: <FeedItemEntity>[a], open: a);
    states.add(loaded(b));
    await tester.pump();
    await tester.pump();
    await _pumpUntil(tester, () => analytics.events.whereType<WallpaperImageLoadResultEvent>().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    final WallpaperImageLoadResultEvent result = analytics.events.whereType<WallpaperImageLoadResultEvent>().single;
    expect(result.itemId, 'b');
    expect(result.result, BinaryResultValue.success);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a neighbour whose picture paints during a drag reports it once the feed settles on it', (tester) async {
    final FeedItemEntity a = _wallhaven('a');
    final FeedItemEntity b = _wallhaven('b');
    blocWalls.addAll(<FeedItemEntity>[a, b]);
    await pumpFeed(tester, feed: <FeedItemEntity>[a, b], open: a);
    Iterable<WallpaperImageLoadResultEvent> resultsOf(String id) =>
        analytics.events.whereType<WallpaperImageLoadResultEvent>().where((event) => event.itemId == id);

    final TestGesture drag = await tester.startGesture(tester.getCenter(find.byType(WallpaperQuickActionRegion).first));
    // The first step only starts the drag. Five more clear the halfway point, where rounding would pick the wall.
    for (int i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(-100, 0));
      await tester.pump();
    }
    bool neighbourShown() => tester
        .widgetList<ProgressiveWallpaperImage>(find.byType(ProgressiveWallpaperImage, skipOffstage: false))
        .where((image) => image.display.id == 'b')
        .isNotEmpty;
    expect(neighbourShown(), isTrue);
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(resultsOf('b'), isEmpty);

    await drag.up();
    await tester.pumpAndSettle();

    expect(resultsOf('b').single.result, BinaryResultValue.success);
    expect(resultsOf('b').single.durationMs, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wall opened by id times its picture from the open, not from the first paint', (tester) async {
    await getIt.unregister<WallpaperDetailBloc>();
    getIt.registerFactory<WallpaperDetailBloc>(() {
      final _MockDetailBloc bloc = _MockDetailBloc();
      whenListen(bloc, const Stream<WallpaperDetailState>.empty(), initialState: const WallpaperDetailLoading());
      return bloc;
    });
    final File file = offlineAssets.createImageSync('downloaded.png');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => WallpaperDetailScreen(
            wallId: 'a',
            source: WallpaperSource.wallhaven,
            localFile: file,
          ).wrappedRoute(context),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await _pumpUntil(tester, () => analytics.events.whereType<WallpaperImageLoadResultEvent>().isNotEmpty);

    final WallpaperImageLoadResultEvent result = analytics.events.whereType<WallpaperImageLoadResultEvent>().single;
    expect(result.itemId, 'a');
    expect(result.durationMs, greaterThanOrEqualTo(100));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('detail dwell flushes per wall across feed swipes with accurate swipeIndex', (tester) async {
    final FeedItemEntity a = _wallhaven('a');
    final FeedItemEntity b = _wallhaven('b');
    blocWalls.addAll(<FeedItemEntity>[a, b]);
    await pumpFeed(tester, feed: <FeedItemEntity>[a, b], open: a);

    await tester.fling(find.byType(WallpaperQuickActionRegion).first, const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    final List<WallpaperDetailDwellEvent> afterSwipe = analytics.events.whereType<WallpaperDetailDwellEvent>().toList();
    expect(afterSwipe, hasLength(1));
    expect(afterSwipe.single.itemId, 'a');
    expect(afterSwipe.single.swipeIndex, 0);

    await tester.pumpWidget(const SizedBox());

    final List<WallpaperDetailDwellEvent> all = analytics.events.whereType<WallpaperDetailDwellEvent>().toList();
    expect(all, hasLength(2));
    expect(all.last.itemId, 'b');
    expect(all.last.swipeIndex, 1);
  });

  testWidgets('covering detail with another route pauses dwell without flushing and preserves action flags', (
    tester,
  ) async {
    final FeedItemEntity a = _wallhaven('a');
    blocWalls.add(a);
    await pumpFeed(tester, feed: <FeedItemEntity>[a], open: a);

    tester.widget<DownloadButton>(find.byType(DownloadButton)).onDownloaded!();
    await tester.pump();

    final NavigatorState navigator = Navigator.of(tester.element(find.byType(WallpaperDetailScreen)));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Other Screen')))));
    await tester.pumpAndSettle();

    // Covering the route must NOT flush dwell.
    expect(analytics.events.whereType<WallpaperDetailDwellEvent>(), isEmpty);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(analytics.events.whereType<WallpaperDetailDwellEvent>(), isEmpty);

    await tester.pumpWidget(const SizedBox());
    final List<WallpaperDetailDwellEvent> dwells = analytics.events.whereType<WallpaperDetailDwellEvent>().toList();
    expect(dwells, hasLength(1));
    expect(dwells.single.itemId, 'a');
    expect(dwells.single.didDownload, isTrue);
  });

  testWidgets('backgrounding flushes dwell, resets action flags, and prevents background restart', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final ValueNotifier<double> scale = ValueNotifier<double>(1.0);
    addTearDown(scale.dispose);
    final FeedItemEntity a = _wallhaven('a');
    blocWalls.add(a);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => ValueListenableBuilder<double>(
          valueListenable: scale,
          builder: (BuildContext context, double factor, Widget? inner) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(factor)),
            child: inner!,
          ),
          child: child,
        ),
        home: Builder(
          builder: (BuildContext context) => WallpaperDetailScreen(
            entity: a,
            feed: _feedOf(context, <FeedItemEntity>[a]),
            heroTag: 'tile-0',
          ).wrappedRoute(context),
        ),
      ),
    );
    await tester.pump();

    tester.widget<DownloadButton>(find.byType(DownloadButton)).onDownloaded!();
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    final List<WallpaperDetailDwellEvent> afterPause = analytics.events.whereType<WallpaperDetailDwellEvent>().toList();
    expect(afterPause, hasLength(1));
    expect(afterPause.single.itemId, 'a');
    expect(afterPause.single.didDownload, isTrue);

    // Trigger didChangeDependencies while paused: dwell must not restart while backgrounded.
    scale.value = 1.25;
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(analytics.events.whereType<WallpaperDetailDwellEvent>(), hasLength(1));

    // Resuming starts a fresh dwell with action flags reset.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    final List<WallpaperDetailDwellEvent> all = analytics.events.whereType<WallpaperDetailDwellEvent>().toList();
    expect(all, hasLength(2));
    expect(all.last.itemId, 'a');
    expect(all.last.didDownload, isFalse);
  });
}
