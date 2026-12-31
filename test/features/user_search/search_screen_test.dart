import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/home/wallpapers/loading.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/user_search/biz/bloc/search_discovery_bloc.j.dart';
import 'package:Prism/features/user_search/data/recent_searches_store.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/data/wallpaper_search_service.dart';
import 'package:Prism/features/user_search/views/pages/search_screen.dart';
import 'package:Prism/features/user_search/views/widgets/search_grid.dart';
import 'package:Prism/features/wallpaper_detail/biz/tag_search_launcher.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/generated/app_localizations_es.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_design/prism_design.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import '../creator_directory/creator_directory_test_support.dart';

class _MockWallpaperSearchService extends Mock implements WallpaperSearchService {}

class _MockSearchDiscoveryBloc extends MockBloc<SearchDiscoveryEvent, SearchDiscoveryState>
    implements SearchDiscoveryBloc {}

FeedItemEntity _wallpaper(String id) => PexelsFeedItem(
  id: id,
  wallpaper: PexelsWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.pexels, fullUrl: '', thumbnailUrl: '', authorName: id),
  ),
);

FeedItemEntity _aiWallpaper(String id) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
    isAiGenerated: true,
  ),
);

WallpaperSearchPage _page(
  List<FeedItemEntity> results, {
  SearchProviderValue provider = SearchProviderValue.wallhaven,
  List<FeedItemEntity> prismResults = const <FeedItemEntity>[],
  bool isLocal = false,
}) => (provider: provider, results: results, prismResults: prismResults, isLocal: isLocal);

void main() {
  setUpFavouriteCounts();
  late _MockWallpaperSearchService service;
  late InMemoryLocalStore store;
  late FakeAppAnalytics analytics;
  late _MockSearchDiscoveryBloc discoveryBloc;

  setUpAll(() {
    registerFallbackValue(const SearchFilters());
    registerFallbackValue(SearchProviderValue.wallhaven);
  });

  void stubDiscovery(SearchDiscoveryState state) {
    discoveryBloc = _MockSearchDiscoveryBloc();
    when(() => discoveryBloc.state).thenReturn(state);
    whenListen(discoveryBloc, const Stream<SearchDiscoveryState>.empty(), initialState: state);
    getIt.registerFactory<SearchDiscoveryBloc>(() => discoveryBloc);
  }

  setUp(() {
    service = _MockWallpaperSearchService();
    store = InMemoryLocalStore();
    getIt
      ..registerSingleton<WallpaperSearchService>(service)
      ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(store));
    stubDiscovery(SearchDiscoveryState.initial());
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    registerCreatorDirectoryFakes();
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  Future<void> pumpScreen(WidgetTester tester, {Locale? locale}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SearchScreen(),
      ),
    );
    await tester.pump();
  }

  Future<void> enterQuery(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
  }

  Future<void> submit(WidgetTester tester, String query) async {
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchScreen(),
      ),
    );
    await enterQuery(tester, query);
  }

  testWidgets('Search by photo button carries the photoSearch feature hint', (tester) async {
    await pumpScreen(tester);

    final Finder hint = find.ancestor(
      of: find.byTooltip('Search by photo'),
      matching: find.byWidgetPredicate((Widget w) => w is FeatureHint && w.id == HintId.photoSearch),
    );
    expect(hint, findsOneWidget);
    expect(tester.widget<FeatureHint>(hint).enabled, isTrue);
  });

  testWidgets('idle: title, pill field, tag chips and the discovery sections', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Search wallpapers'), findsOneWidget);
    expect(find.widgetWithText(PrismChip, 'Nature'), findsOneWidget);
    expect(find.text('#Nature'), findsNothing);
    expect(find.text('Find creators'), findsOneWidget);
    expect(find.text('Trending now'), findsOneWidget);
    expect(find.text('Browse by category'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Browse by colour'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Browse by colour'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsNothing);
  });

  testWidgets('focusing the field slides in Cancel in place of the photo and filter buttons; Cancel reverses it', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byTooltip('Filters'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'fog');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byTooltip('Filters'), findsNothing);
    expect(find.byTooltip('Search by photo'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pump(); // The focus change rebuilds the header; the 160 ms swap starts on this frame.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Cancel'), findsNothing);
    expect(find.byTooltip('Filters'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isFalse);
  });

  testWidgets('the photo and filter buttons leave in 100 ms before Cancel comes in, and back on unfocus', (
    tester,
  ) async {
    await pumpScreen(tester);
    double opacity(Finder of) => of.evaluate().isEmpty
        ? 0
        : tester
              .widget<FadeTransition>(find.ancestor(of: of, matching: find.byType(FadeTransition)).first)
              .opacity
              .value;
    final Finder icons = find.byTooltip('Filters');
    final Finder cancel = find.text('Cancel');

    Future<void> check(Finder leaving, Finder arriving) async {
      await tester.pump(); // The focus change rebuilds the header; the swap starts on this frame.
      for (int ms = 10; ms <= 240; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
        final double out = opacity(leaving);
        final double inn = opacity(arriving);
        expect(out * inn, lessThan(0.0001), reason: 'both visible at $ms ms ($out, $inn)');
        if (ms < 100) expect(out, greaterThan(0), reason: 'still leaving at $ms ms');
        if (ms > 110) expect(out, 0, reason: 'gone at $ms ms');
        if (ms > 110 && ms < 220) expect(inn, inExclusiveRange(0, 1), reason: 'arriving at $ms ms');
      }
      expect(opacity(arriving), 1);
      expect(leaving, findsNothing);
    }

    await tester.showKeyboard(find.byType(TextField));
    await check(icons, cancel);
    await tester.tap(cancel);
    await check(cancel, icons);
  });

  testWidgets('Cancel on a results page returns to discovery', (tester) async {
    when(
      () => service.search(any(), filters: any(named: 'filters')),
    ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wh-1')]));
    await pumpScreen(tester);
    await enterQuery(tester, 'forest');
    await tester.pump();
    expect(find.byType(SearchGrid), findsOneWidget);

    await tester.showKeyboard(find.byType(TextField));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.byType(SearchGrid), findsNothing);
    expect(find.text('Find creators'), findsOneWidget);
  });

  testWidgets('shows the trending skeleton while loading and an error with retry when it fails', (tester) async {
    await getIt.unregister<SearchDiscoveryBloc>();
    stubDiscovery(
      SearchDiscoveryState.initial().copyWith(status: LoadStatus.failure, failure: const NetworkFailure('x')),
    );

    await pumpScreen(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.widgetWithText(GlintState, "Couldn't load trending"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('submitting shows the query, the results grid and tracks the search', (tester) async {
    when(() => service.search('anime', filters: any(named: 'filters'))).thenAnswer(
      (_) async =>
          _page(List<FeedItemEntity>.generate(4, (i) => _wallpaper('wall-$i')), provider: SearchProviderValue.pexels),
    );
    await pumpScreen(tester);

    await enterQuery(tester, 'anime');
    expect(find.byType(LoadingCards), findsOneWidget);
    await tester.pump();
    await tester.pump();

    expect(find.byType(PrismWallTile), findsNWidgets(4));
    expect(find.text('Find creators'), findsNothing);
    expect(analytics.events.whereType<SearchSubmittedEvent>(), hasLength(1));
  });

  testWidgets('no results shows a calm empty state with a hint', (tester) async {
    when(() => service.search('zzz', filters: any(named: 'filters'))).thenAnswer((_) async => _page(const []));
    await pumpScreen(tester);

    await enterQuery(tester, 'zzz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(AppLocalizationsEn().accountNoWallpapersFoundForQuery('zzz')), findsOneWidget);
    expect(find.text("Can't find it?"), findsOneWidget);
    expect(find.text('Request it'), findsOneWidget);
  });

  testWidgets('a word in the app language searches its English tag and keeps the word on screen', (tester) async {
    when(
      () => service.search(any(), filters: any(named: 'filters')),
    ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wall-1')]));
    await pumpScreen(tester, locale: const Locale('es'));

    await enterQuery(tester, 'bosque');
    await tester.pump();
    await tester.pump();

    verify(() => service.search('Forest', filters: any(named: 'filters'))).called(1);
    expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).query, 'Forest');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'bosque');
    expect(RecentSearchesStore(getIt<SettingsLocalDataSource>()).read(), <String>['bosque']);
  });

  testWidgets('changing app language while results are on screen keeps SearchGrid paging on the same query', (
    tester,
  ) async {
    when(
      () => service.search(any(), filters: any(named: 'filters')),
    ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wall-1')]));
    final ValueNotifier<Locale> locale = ValueNotifier<Locale>(const Locale('es'));
    addTearDown(locale.dispose);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ValueListenableBuilder<Locale>(
        valueListenable: locale,
        builder: (context, value, _) => MaterialApp(
          locale: value,
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SearchScreen(),
        ),
      ),
    );
    await tester.pump();

    await enterQuery(tester, 'bosque');
    await tester.pump();
    await tester.pump();
    expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).query, 'Forest');

    locale.value = const Locale('en');
    await tester.pump();
    expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).query, 'Forest');
  });

  testWidgets('in another language Discover and an empty search say English words find more', (tester) async {
    final AppLocalizationsEs es = AppLocalizationsEs();
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer((_) async => _page(const []));
    await pumpScreen(tester, locale: const Locale('es'));
    expect(find.text(es.searchEnglishHint), findsOneWidget);

    await enterQuery(tester, 'gatos');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(es.accountNoWallpapersFoundForQuery('gatos')), findsOneWidget);
    expect(find.textContaining(es.searchEnglishHint), findsOneWidget);
    expect(find.text(es.searchRequestAction), findsOneWidget);
  });

  testWidgets('an English app shows no hint about English words', (tester) async {
    await pumpScreen(tester);

    expect(find.text(AppLocalizationsEn().searchEnglishHint), findsNothing);
  });

  testWidgets('a failed search shows an error and retries the same query', (tester) async {
    var calls = 0;
    when(() => service.search('anime', filters: any(named: 'filters'))).thenAnswer((_) {
      calls++;
      return calls == 1
          ? Future<WallpaperSearchPage>.delayed(const Duration(milliseconds: 50), () => throw Exception('offline'))
          : Future<WallpaperSearchPage>.value(
              _page(<FeedItemEntity>[_wallpaper('wall-1')], provider: SearchProviderValue.pexels),
            );
    });
    await pumpScreen(tester);

    await enterQuery(tester, 'anime');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(GlintState, "Couldn't search right now"), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(PrismWallTile), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('the clear button empties the field and returns to discovery', (tester) async {
    when(
      () => service.search('anime', filters: any(named: 'filters')),
    ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wall-1')], provider: SearchProviderValue.pexels));
    await pumpScreen(tester);
    await enterQuery(tester, 'anime');
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Clear search'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('Find creators'), findsOneWidget);
    expect(find.byType(PrismWallTile), findsNothing);
  });

  testWidgets('tapping a tag runs that search', (tester) async {
    when(
      () => service.search('Nature', filters: any(named: 'filters')),
    ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wall-1')]));
    await pumpScreen(tester);

    await tester.tap(find.widgetWithText(PrismChip, 'Nature'));
    await tester.pump();
    await tester.pump();

    verify(() => service.search('Nature', filters: any(named: 'filters'))).called(1);
  });

  testWidgets('a search failure shows an error with Try again, not "No wallpapers found"', (tester) async {
    when(
      () => service.search(any(), filters: any(named: 'filters')),
    ).thenAnswer((_) => Future<WallpaperSearchPage>.error(const WallpaperSearchException('down')));

    await submit(tester, 'forest');
    await tester.pump();

    expect(find.text("Couldn't search right now"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('No wallpapers found'), findsNothing);
    expect(find.byType(LoadingCards), findsNothing);
  });

  testWidgets('a successful empty search shows the empty state', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: const <FeedItemEntity>[],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );

    await submit(tester, 'zzzz');
    await tester.pump();

    expect(find.text(AppLocalizationsEn().accountNoWallpapersFoundForQuery('zzzz')), findsOneWidget);
    expect(find.text("Couldn't search right now"), findsNothing);
  });

  testWidgets('a settings change reruns an empty search that was captured while AI was hidden', (tester) async {
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    await settings.set('showAiWallpapers', false);
    int calls = 0;
    when(() => service.search('ai', filters: any(named: 'filters'))).thenAnswer((_) async {
      calls++;
      return calls == 1
          ? _page(const <FeedItemEntity>[], provider: SearchProviderValue.prism)
          : _page(
              const <FeedItemEntity>[],
              provider: SearchProviderValue.prism,
              prismResults: <FeedItemEntity>[_aiWallpaper('ai-result')],
            );
    });

    await submit(tester, 'ai');
    await tester.pump();
    expect(find.byType(GlintState), findsOneWidget);
    expect(calls, 1);

    await setShowAiWallpapers(settings, true);
    await tester.pump();
    await tester.pump();

    expect(calls, 2);
    expect(find.byKey(const ValueKey<String>('prism-ai-result')), findsOneWidget);
  });

  testWidgets('shows a From Prism row before the provider results', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: <FeedItemEntity>[_wallpaper('prism-1')],
        isLocal: false,
      ),
    );

    await submit(tester, 'forest');
    await tester.pump();

    expect(find.byType(SearchGrid), findsOneWidget);
    expect(find.text('From Prism'), findsOneWidget);
    final loaded = analytics.events.whereType<SearchResultsLoadedEvent>().single;
    expect(loaded.resultCount, 2);
    expect(loaded.result, EventResultValue.success);
  });

  testWidgets('a Prism-only search reports its displayed row as a successful result', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => _page(
        const <FeedItemEntity>[],
        provider: SearchProviderValue.prism,
        prismResults: <FeedItemEntity>[_wallpaper('prism-1')],
      ),
    );

    await submit(tester, 'forest');
    await tester.pump();

    expect(find.text('From Prism'), findsOneWidget);
    final loaded = analytics.events.whereType<SearchResultsLoadedEvent>().single;
    expect(loaded.resultCount, 1);
    expect(loaded.result, EventResultValue.success);
  });

  testWidgets('a search is saved as a recent search and listed after the clear button is used', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    await submit(tester, 'forest');
    await tester.pump();

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();

    expect(find.byType(SearchGrid), findsNothing);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('forest'), findsOneWidget);
  });

  testWidgets('system back from results returns to discover before leaving', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    await submit(tester, 'forest');
    await tester.pump();
    expect(find.byType(SearchGrid), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.byType(SearchGrid), findsNothing);
    expect(find.byType(SearchScreen), findsOneWidget);
  });

  testWidgets('a tag chip search waiting when the screen opens runs at once and is cleared', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    pendingSearch.value = (query: 'mountains', filters: null);
    addTearDown(() => pendingSearch.value = null);

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchScreen(),
      ),
    );
    await tester.pump();
    await tester.pump();

    verify(() => service.search('mountains', filters: any(named: 'filters'))).called(1);
    expect(pendingSearch.value, isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'mountains');
  });

  testWidgets('a tag chip search sent while the screen is open runs the search', (tester) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchScreen(),
      ),
    );

    pendingSearch.value = (query: 'ocean', filters: null);
    await tester.pump();
    await tester.pump();

    verify(() => service.search('ocean', filters: any(named: 'filters'))).called(1);
    expect(pendingSearch.value, isNull);
  });

  testWidgets('submission and results share an opaque ID across provider fallback', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.pexels,
        results: <FeedItemEntity>[_wallpaper('px-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );

    await submit(tester, 'forest');
    await tester.pump();

    final SearchSubmittedEvent event = analytics.events.whereType<SearchSubmittedEvent>().single;
    expect(event.provider, SearchProviderValue.auto);
    expect(event.sourceContext, 'search_textfield');
    final SearchResultsLoadedEvent loaded = analytics.events.whereType<SearchResultsLoadedEvent>().single;
    expect(loaded.provider, SearchProviderValue.pexels);
    expect(loaded.searchId, event.searchId);
    expect(event.searchId, isNotEmpty);
    expect(event.toWireParameters().values, isNot(contains('forest')));
  });

  testWidgets('changing filters drops the old results while the new search runs', (tester) async {
    final Completer<WallpaperSearchPage> filtered = Completer<WallpaperSearchPage>();
    when(
      () => service.search(
        any(),
        filters: any(named: 'filters', that: equals(const SearchFilters())),
      ),
    ).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('unfiltered-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    when(
      () => service.search(any(), filters: const SearchFilters(minResolution: '1440x2560')),
    ).thenAnswer((_) => filtered.future);

    await submit(tester, 'forest');
    await tester.pump();
    expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).initialResults.single.id, 'unfiltered-1');

    await tester.tap(find.byTooltip('Filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('1440p'));
    await tester.tap(find.text('Apply'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SearchGrid), findsNothing);
    expect(find.byType(LoadingCards), findsOneWidget);

    filtered.complete((
      provider: SearchProviderValue.wallhaven,
      results: <FeedItemEntity>[_wallpaper('filtered-1')],
      prismResults: const <FeedItemEntity>[],
      isLocal: false,
    ));
    await tester.pump();
    await tester.pump();

    final SearchGrid grid = tester.widget<SearchGrid>(find.byType(SearchGrid));
    expect(grid.initialResults.single.id, 'filtered-1');
  });

  testWidgets('the tag row lists the classifier names in the same order every time the screen opens', (tester) async {
    Future<List<String>> openTags() async {
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          key: UniqueKey(),
          home: const SearchScreen(),
        ),
      );
      final Iterable<Text> labels = tester.widgetList<Text>(
        find.descendant(of: find.byType(PrismChip), matching: find.byType(Text)),
      );
      return labels.take(3).map((text) => text.data!).toList();
    }

    final List<String> first = await openTags();
    final List<String> second = await openTags();

    expect(first, <String>['Nature', 'Architecture', 'Cars']);
    expect(second, first);
  });

  testWidgets('one discovery bloc serves the screen, so returning from a search does not reload trending', (
    tester,
  ) async {
    int created = 0;
    final discovery = _MockSearchDiscoveryBloc();
    when(() => discovery.state).thenReturn(SearchDiscoveryState.initial());
    await getIt.unregister<SearchDiscoveryBloc>();
    getIt.registerFactory<SearchDiscoveryBloc>(() {
      created++;
      return discovery;
    });
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: <FeedItemEntity>[_wallpaper('wh-1')],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );

    await submit(tester, 'forest');
    await tester.pump();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    expect(created, 1);
    verify(() => discovery.close()).called(1);
  });

  group('colour search', () {
    final SearchFilters red = SearchFilters(color: paletteColorById('red'));

    void answerWith(List<FeedItemEntity> results) {
      when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
        (_) async => (
          provider: SearchProviderValue.wallhaven,
          results: results,
          prismResults: const <FeedItemEntity>[],
          isLocal: false,
        ),
      );
    }

    Future<void> tapSwatch(WidgetTester tester, String name) async {
      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SearchScreen(),
        ),
      );
      await tester.pump();
      // Colours sit below Trending and the categories, under the fold of the test view.
      await tester.ensureVisible(find.bySemanticsLabel(name));
      await tester.tap(find.bySemanticsLabel(name));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a Browse by colour swatch searches that colour with an empty query', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);

      await tapSwatch(tester, 'Red');

      verify(() => service.search('', filters: red)).called(1);
      expect(find.byType(SearchGrid), findsOneWidget);
      expect(find.widgetWithText(PrismChip, 'Red'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });

    testWidgets('a colour search reports the colour_search quest event, a text search does not', (tester) async {
      final CoinsTestBackend backend = CoinsTestBackend();
      await backend.install();
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
      final List<String> events = <String>[];
      backend.onCall = (String name, Map<String, dynamic> params) async {
        if (name == 'progressQuest') events.add(params['event'] as String);
        return <String, Object?>{'success': true, 'rev': 1};
      };
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);

      await submit(tester, 'forest');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(events, isEmpty);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      await tester.ensureVisible(find.bySemanticsLabel('Red'));
      await tester.tap(find.bySemanticsLabel('Red'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

      expect(events, <String>['colour_search']);
    });

    testWidgets('a colour-only search is not saved as a recent search', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);

      await tapSwatch(tester, 'Red');

      expect(store.data.keys.where((key) => key.contains('search.recent')), isEmpty);
    });

    testWidgets('an empty colour-only search says which colour had no wallpapers', (tester) async {
      answerWith(const <FeedItemEntity>[]);

      await tapSwatch(tester, 'Teal');

      expect(find.text(AppLocalizationsEn().accountNoWallpapersForFilters('teal')), findsOneWidget);
    });

    testWidgets('clearing the colour chip returns to discover', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);
      await tapSwatch(tester, 'Red');

      await tester.tap(find.byTooltip('Clear colour'));
      await tester.pump();

      expect(find.byType(SearchGrid), findsNothing);
      expect(find.text('Browse by colour'), findsOneWidget);
    });

    testWidgets('clearing the colour on a text search searches the text again without the colour', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);
      when(() => service.search('forest', filters: red)).thenAnswer(
        (_) async => (
          provider: SearchProviderValue.wallhaven,
          results: <FeedItemEntity>[_wallpaper('red-forest')],
          prismResults: const <FeedItemEntity>[],
          isLocal: false,
        ),
      );
      await submit(tester, 'forest');
      await tester.pump();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.bySemanticsLabel('Red'));
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).initialResults.single.id, 'red-forest');

      await tester.tap(find.byTooltip('Clear colour'));
      await tester.pump();
      await tester.pump();

      verify(() => service.search('forest')).called(2);
      expect(find.byTooltip('Clear colour'), findsNothing);
    });

    testWidgets('picking a colour in the filter sheet with an empty field runs a colour-only search', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);
      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SearchScreen(),
        ),
      );

      await tester.tap(find.byTooltip('Filters'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.descendant(of: find.byType(PrismSheetBody), matching: find.bySemanticsLabel('Red')));
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      verify(() => service.search('', filters: red)).called(1);
      expect(find.byType(SearchGrid), findsOneWidget);
    });

    testWidgets('going back from a colour-only search drops the colour', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);
      await tapSwatch(tester, 'Red');

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(find.byType(SearchGrid), findsNothing);
      expect(find.text('Browse by colour'), findsOneWidget);
      final Badge badge = tester.widget<Badge>(find.byType(Badge));
      expect(badge.isLabelVisible, isFalse);
    });

    testWidgets('an empty field and no colour does not search', (tester) async {
      answerWith(<FeedItemEntity>[_wallpaper('wh-1')]);
      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SearchScreen(),
        ),
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      verifyNever(() => service.search(any(), filters: any(named: 'filters')));
    });
  });

  group('Spatial Scene row', () {
    for (final TargetPlatform platform in <TargetPlatform>[TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('on ${platform.name} it lists Spatial walls with an empty query', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
            (_) async => _page(const <FeedItemEntity>[], prismResults: <FeedItemEntity>[_wallpaper('prism-1')]),
          );
          await pumpScreen(tester);

          await tester.ensureVisible(find.text('Spatial'));
          await tester.tap(find.text('Spatial'));
          await tester.pump();
          await tester.pump();

          verify(() => service.search('', filters: const SearchFilters(spatialOnly: true))).called(1);
          expect(find.byType(SearchGrid), findsOneWidget);
          expect(find.byTooltip('Clear Spatial'), findsOneWidget);
          expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
          expect(analytics.events.whereType<SearchSubmittedEvent>().single.sourceContext, 'search_spatial');
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  group('Depth Effect row', () {
    testWidgets('on iOS it lists Depth Effect walls with an empty query', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
          (_) async => _page(const <FeedItemEntity>[], prismResults: <FeedItemEntity>[_wallpaper('prism-1')]),
        );
        await pumpScreen(tester);

        await tester.ensureVisible(find.text('Depth Effect'));
        await tester.tap(find.text('Depth Effect'));
        await tester.pump();
        await tester.pump();

        verify(() => service.search('', filters: const SearchFilters(depthOnly: true))).called(1);
        expect(find.byType(SearchGrid), findsOneWidget);
        expect(find.byTooltip('Clear Depth Effect'), findsOneWidget);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
        expect(analytics.events.whereType<SearchSubmittedEvent>().single.sourceContext, 'search_depth');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('off iOS the row is not shown', (tester) async {
      await pumpScreen(tester);

      expect(find.text('Find creators'), findsOneWidget);
      expect(find.text('Depth Effect'), findsNothing);
    });
  });

  group('Prism wall kind filters', () {
    const String kindNote = 'Only Prism walls have these kinds, so Wallhaven and Pexels results are hidden.';
    const SearchFilters liveOnly = SearchFilters(kinds: <PrismWallKind>{PrismWallKind.live});

    tearDown(() => pendingSearch.value = null);

    Future<void> pumpWithScale(
      WidgetTester tester, {
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection direction = TextDirection.ltr,
    }) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      when(
        () => service.search(any(), filters: any(named: 'filters')),
      ).thenAnswer((_) async => _page(<FeedItemEntity>[_wallpaper('wh-1')]));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => Directionality(
            textDirection: direction,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: favouriteTestBuilder(context, child),
            ),
          ),
          home: const SearchScreen(),
        ),
      );
      await tester.pump();
    }

    Future<void> sendRequest(WidgetTester tester, ({String query, SearchFilters? filters}) request) async {
      pendingSearch.value = request;
      await tester.pump();
      await tester.pump();
    }

    Finder kindChip(String label) => find.widgetWithText(PrismChip, label);

    testWidgets('a forgotten fit sort clears the filter count and uses relevance again', (tester) async {
      const fit = SearchFilters(sort: SearchSort.homeFit);
      final settings = getIt<SettingsLocalDataSource>();
      HomeFit.debugOverride = true;
      addTearDown(() => HomeFit.debugOverride = null);
      await settings.set(HomeFit.maskKey, 'iosPhone:${'e' * 24}');
      await pumpWithScale(tester);
      await sendRequest(tester, (query: 'mountains', filters: fit));
      expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).filters, fit);
      await HomeFit.forget(settings);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<SearchGrid>(find.byType(SearchGrid)).filters, const SearchFilters());
      expect(analytics.events.whereType<HomeFitSortChangedEvent>(), isEmpty);
    });

    testWidgets('a kind link runs the search and shows the Live chip, Clear all and the Prism-only note', (
      tester,
    ) async {
      await pumpWithScale(tester);

      await sendRequest(tester, (query: '', filters: liveOnly));

      verify(() => service.search('', filters: liveOnly)).called(1);
      expect(kindChip('Live'), findsOneWidget);
      expect(find.text('Clear all'), findsOneWidget);
      expect(find.text(kindNote), findsOneWidget);
    });

    testWidgets('an empty kind-only search names the active kind', (tester) async {
      await pumpWithScale(tester);
      when(
        () => service.search('', filters: liveOnly),
      ).thenAnswer((_) async => _page(const <FeedItemEntity>[], provider: SearchProviderValue.prism));

      await sendRequest(tester, (query: '', filters: liveOnly));

      expect(find.text(AppLocalizationsEn().accountNoWallpapersForFilters('Live')), findsOneWidget);
      expect(find.text(AppLocalizationsEn().accountNoWallpapersForFilters('')), findsNothing);
    });

    testWidgets('a newer link replaces an in-flight search and its filters', (tester) async {
      await pumpWithScale(tester);
      final Completer<WallpaperSearchPage> oldSearch = Completer<WallpaperSearchPage>();
      when(() => service.search('old', filters: liveOnly)).thenAnswer((_) => oldSearch.future);
      await sendRequest(tester, (query: 'old', filters: liveOnly));

      await sendRequest(tester, (query: 'new', filters: const SearchFilters()));
      oldSearch.complete(_page(<FeedItemEntity>[_wallpaper('obsolete')]));
      await tester.pump();
      await tester.pump();

      final SearchGrid grid = tester.widget<SearchGrid>(find.byType(SearchGrid));
      expect(grid.query, 'new');
      expect(grid.filters, const SearchFilters());
      expect(grid.initialResults.single.id, 'wh-1');
      expect(kindChip('Live'), findsNothing);
    });

    testWidgets('back from a kind browse removes kinds before the next tag search', (tester) async {
      await pumpWithScale(tester);
      await sendRequest(tester, (query: '', filters: liveOnly));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();

      expect(find.byTooltip('Filters'), findsOneWidget);
      await tester.tap(find.widgetWithText(PrismChip, 'Nature'));
      await tester.pump();
      verify(() => service.search('Nature')).called(1);
    });

    for (final (String how, Future<void> Function(WidgetTester) leave)
        in <(String, Future<void> Function(WidgetTester))>[
          ('clearing the text', (tester) => tester.tap(find.byTooltip('Clear search'))),
          (
            'cancelling',
            (tester) async {
              await tester.tap(find.byType(TextField));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 250));
              await tester.tap(find.text('Cancel'));
            },
          ),
          ('going back', (tester) => tester.binding.handlePopRoute()),
        ]) {
      testWidgets('$how after a text search drops its filters before the next search', (tester) async {
        await pumpWithScale(tester);
        await sendRequest(tester, (
          query: 'forest',
          filters: const SearchFilters(kinds: <PrismWallKind>{PrismWallKind.live}, sort: SearchSort.latest),
        ));
        expect(kindChip('Live'), findsOneWidget);

        await leave(tester);
        await tester.pump();
        await tester.pump();
        await tester.tap(find.widgetWithText(PrismChip, 'Nature'));
        await tester.pump();
        verify(() => service.search('Nature')).called(1);
      });
    }

    testWidgets('filters set on Discover before a search stay for that search', (tester) async {
      await pumpWithScale(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('Latest'));
      await tester.tap(find.text('Latest'));
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.widgetWithText(PrismChip, 'Nature'));
      await tester.pump();
      verify(() => service.search('Nature', filters: const SearchFilters(sort: SearchSort.latest))).called(1);
    });

    testWidgets('the filter button says Filters, 1 on and shows a badge of 1 while one kind is on', (tester) async {
      await pumpWithScale(tester);
      expect(find.byTooltip('Filters'), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
      expect(find.text('1'), findsNothing);

      await sendRequest(tester, (query: '', filters: liveOnly));

      expect(find.byTooltip('Filters, 1 on'), findsOneWidget);
      expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
    });

    testWidgets('Clear all resets the kind filter and returns to discovery', (tester) async {
      await pumpWithScale(tester);
      await sendRequest(tester, (query: '', filters: liveOnly));

      await tester.tap(find.text('Clear all'));
      await tester.pump();
      await tester.pump();

      expect(kindChip('Live'), findsNothing);
      expect(find.text(kindNote), findsNothing);
      expect(find.text('Clear all'), findsNothing);
      expect(find.text('Find creators'), findsOneWidget);
    });

    testWidgets('tapping the Live chip removes that filter and returns to discovery', (tester) async {
      await pumpWithScale(tester);
      await sendRequest(tester, (query: '', filters: liveOnly));

      await tester.tap(kindChip('Live'));
      await tester.pump();
      await tester.pump();

      expect(kindChip('Live'), findsNothing);
      expect(find.text(kindNote), findsNothing);
      expect(find.text('Find creators'), findsOneWidget);
    });

    testWidgets('a Prism-only link shows the Prism walls only chip but not the kind note', (tester) async {
      await pumpWithScale(tester);

      await sendRequest(tester, (query: 'sky', filters: const SearchFilters(source: SearchSource.prism)));

      expect(kindChip('Prism walls only'), findsOneWidget);
      expect(find.text(kindNote), findsNothing);
    });

    testWidgets('at 2x text the three kind chips and Clear all render without an overflow', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(2));

      await sendRequest(tester, (
        query: '',
        filters: const SearchFilters(
          kinds: <PrismWallKind>{PrismWallKind.live, PrismWallKind.desktop, PrismWallKind.lightDark},
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(kindChip('Live'), findsOneWidget);
      expect(kindChip('Desktop version'), findsOneWidget);
      expect(kindChip('Light and dark'), findsOneWidget);
      expect(find.text('Clear all'), findsOneWidget);
    });

    testWidgets('at 3x text the filter count stays inside the screen', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(3));
      await sendRequest(tester, (query: '', filters: liveOnly));

      final Finder count = find.descendant(of: find.byType(Badge), matching: find.text('1'));
      final double width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(tester.getRect(count).right, lessThanOrEqualTo(width));
      expect(tester.getSize(count).height, lessThan(14 * 2), reason: 'the count scales at most 1.5 times');
    });

    testWidgets('normal text filters shrink to their content and results fill the rest', (tester) async {
      await pumpWithScale(tester);
      await sendRequest(tester, (query: '', filters: liveOnly));

      final Finder filters = find.ancestor(of: find.text(kindNote), matching: find.byType(SingleChildScrollView));
      final Rect filterRect = tester.getRect(filters);
      final Rect noteRect = tester.getRect(find.text(kindNote));
      final Rect results = tester.getRect(find.byType(SearchGrid));
      expect(filterRect.height, lessThan(844 / 3));
      expect(filterRect.bottom, closeTo(noteRect.bottom + PrismSpace.xs, 0.01));
      expect(results.top, closeTo(filterRect.bottom, 0.01));
      expect(results.bottom, 844);
    });

    testWidgets('large text filter scrolling is separate from results and pull to refresh', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(3));
      when(
        () => service.search(any(), filters: any(named: 'filters')),
      ).thenAnswer((_) async => _page(List<FeedItemEntity>.generate(20, (i) => _wallpaper('wall-$i'))));
      await sendRequest(tester, (
        query: '',
        filters: const SearchFilters(
          kinds: <PrismWallKind>{PrismWallKind.live, PrismWallKind.desktop, PrismWallKind.lightDark},
        ),
      ));
      final Finder filters = find.ancestor(of: find.text(kindNote), matching: find.byType(SingleChildScrollView));
      final Finder filterScroll = find.descendant(of: filters, matching: find.byType(Scrollable));
      final Finder resultScroll = find.descendant(of: find.byType(SearchGrid), matching: find.byType(Scrollable)).first;
      final ScrollPosition filterPosition = tester.state<ScrollableState>(filterScroll).position;
      final ScrollPosition resultPosition = tester.state<ScrollableState>(resultScroll).position;
      expect(filterPosition.maxScrollExtent, greaterThan(0));
      await tester.drag(filters, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(filterPosition.pixels, greaterThan(0));
      expect(resultPosition.pixels, 0);
      when(
        () => service.fetchPage(any(), any(), refresh: true, filters: any(named: 'filters')),
      ).thenAnswer((_) async => <FeedItemEntity>[_wallpaper('refreshed')]);
      final double filterOffset = filterPosition.pixels;
      await tester.drag(resultScroll, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(resultPosition.pixels, greaterThan(0));
      expect(filterPosition.pixels, filterOffset);
      resultPosition.jumpTo(0);
      clearInteractions(service);
      await tester.drag(filters, const Offset(0, 400));
      await tester.pumpAndSettle();
      verifyNever(() => service.fetchPage(any(), any(), refresh: true, filters: any(named: 'filters')));
      await tester.drag(resultScroll, const Offset(0, 400));
      await tester.pumpAndSettle();
      verify(() => service.fetchPage(any(), any(), refresh: true, filters: any(named: 'filters'))).called(1);
    });

    testWidgets('large text active filters fit above results with the keyboard open', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(3));
      await sendRequest(tester, (
        query: '',
        filters: const SearchFilters(
          kinds: <PrismWallKind>{PrismWallKind.live, PrismWallKind.desktop, PrismWallKind.lightDark},
        ),
      ));
      tester.view.viewInsets = const FakeViewPadding(bottom: 1200);
      await tester.showKeyboard(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(SearchGrid)).height, greaterThan(0));
    });

    testWidgets('keyboard scrolling results does not collide with the filter scroller', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(3));
      await sendRequest(tester, (query: '', filters: liveOnly));
      final BuildContext context = tester.element(find.byType(SearchGrid));
      Actions.invoke(context, const ScrollIntent(direction: AxisDirection.down));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(PrimaryScrollController.of(context).positions.length, 1);
    });

    for (final TextDirection direction in TextDirection.values) {
      testWidgets('3x badge keeps its tap target and accessible count in $direction', (tester) async {
        final SemanticsHandle semantics = tester.ensureSemantics();
        await pumpWithScale(tester, textScaler: const TextScaler.linear(3), direction: direction);
        await sendRequest(tester, (query: '', filters: liveOnly));
        final Finder button = find.byTooltip('Filters, 1 on');
        final Rect target = tester.getRect(find.ancestor(of: button, matching: find.byType(IconButton)));
        final double minimum = prismTapTarget(tester.element(button));
        expect(target.width, greaterThanOrEqualTo(minimum));
        expect(target.height, greaterThanOrEqualTo(minimum));
        expect(tester.getSemantics(button).getSemanticsData().tooltip, 'Filters, 1 on');
        final Rect count = tester.getRect(find.descendant(of: find.byType(Badge), matching: find.text('1')));
        expect(count.left, greaterThanOrEqualTo(0));
        expect(count.right, lessThanOrEqualTo(390));
        await tester.tapAt(target.center + Offset(0, minimum / 2 - 2));
        await tester.pumpAndSettle();
        expect(find.text('Apply'), findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('keyboard focus reveals offscreen Clear all and Enter clears filters', (tester) async {
      await pumpWithScale(tester, textScaler: const TextScaler.linear(3));
      await sendRequest(tester, (
        query: '',
        filters: const SearchFilters(
          kinds: <PrismWallKind>{PrismWallKind.live, PrismWallKind.desktop, PrismWallKind.lightDark},
        ),
      ));
      final Finder filters = find.ancestor(of: find.text(kindNote), matching: find.byType(SingleChildScrollView));
      final ScrollPosition position = tester
          .state<ScrollableState>(find.descendant(of: filters, matching: find.byType(Scrollable)))
          .position;
      final Finder clear = find.widgetWithText(FilledButton, 'Clear all');
      expect(tester.getRect(clear).top, greaterThanOrEqualTo(tester.getRect(filters).bottom));
      final Finder headerFocus = find.descendant(
        of: find.ancestor(of: find.byTooltip('Filters, 3 on'), matching: find.byType(IconButton)),
        matching: find.byWidgetPredicate((Widget widget) => widget is Focus),
      );
      final Widget headerFocusChild = tester.widget<Focus>(headerFocus.first).child;
      Focus.of(tester.element(find.byWidget(headerFocusChild))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(tester.getRect(clear).top, greaterThanOrEqualTo(tester.getRect(filters).top));
      // The label, not the button: its transparent tap padding may stay under the edge.
      expect(tester.getRect(find.text('Clear all')).bottom, lessThanOrEqualTo(tester.getRect(filters).bottom));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text(kindNote), findsNothing);
      expect(find.text('Clear all'), findsNothing);
      expect(find.text('Find creators'), findsOneWidget);
    });

    testWidgets('filter keyboard focus opens its sheet', (tester) async {
      await pumpWithScale(tester);
      await sendRequest(tester, (query: '', filters: liveOnly));
      final Finder button = find.byTooltip('Filters, 1 on');
      final Finder focus = find.descendant(
        of: find.ancestor(of: button, matching: find.byType(IconButton)),
        matching: find.byWidgetPredicate((Widget widget) => widget is Focus),
      );
      final Widget focusChild = tester.widget<Focus>(focus.first).child;
      Focus.of(tester.element(find.byWidget(focusChild))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Apply'), findsOneWidget);
    });

    testWidgets('in RTL the same kind state renders without an exception', (tester) async {
      await pumpWithScale(tester, direction: TextDirection.rtl);

      await sendRequest(tester, (
        query: '',
        filters: const SearchFilters(
          kinds: <PrismWallKind>{PrismWallKind.live, PrismWallKind.desktop, PrismWallKind.lightDark},
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(kindChip('Live'), findsOneWidget);
      expect(find.text('Clear all'), findsOneWidget);
      expect(find.text(kindNote), findsOneWidget);
      final double width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(
        tester.getTopRight(kindChip('Live')).dx,
        greaterThan(width / 2),
        reason: 'the first chip starts on the right',
      );
      expect(
        tester.getTopLeft(kindChip('Desktop version')).dx,
        lessThan(tester.getTopLeft(kindChip('Live')).dx),
        reason: 'the next chip sits to its left',
      );
    });

    testWidgets('a link with a Prism filter and no query stays on discovery and counts the filter', (tester) async {
      await pumpWithScale(tester);

      await sendRequest(tester, (query: '', filters: const SearchFilters(source: SearchSource.prism)));

      verifyNever(() => service.search(any(), filters: any(named: 'filters')));
      expect(find.text('Find creators'), findsOneWidget);
      expect(find.byTooltip('Filters, 1 on'), findsOneWidget);
    });
  });
}
