import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/user_search/biz/bloc/search_discovery_bloc.j.dart';
import 'package:Prism/features/user_search/biz/bloc/user_search_bloc.j.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/data/search_tags.dart';
import 'package:Prism/features/user_search/data/wallpaper_search_service.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/domain/usecases/search_users_usecase.dart';
import 'package:Prism/features/user_search/views/pages/search_screen.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import '../creator_directory/creator_directory_test_support.dart';

class _MockWallpaperSearchService extends Mock implements WallpaperSearchService {}

class _MockSearchDiscoveryBloc extends MockBloc<SearchDiscoveryEvent, SearchDiscoveryState>
    implements SearchDiscoveryBloc {}

class _MockSearchUsersUseCase extends Mock implements SearchUsersUseCase {}

/// Moves the app through [states] in order. Flutter refuses a jump such as paused to resumed.
void _lifecycle(WidgetTester tester, List<AppLifecycleState> states) =>
    states.forEach(tester.binding.handleAppLifecycleStateChanged);

const List<AppLifecycleState> _toBackground = <AppLifecycleState>[
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const List<AppLifecycleState> _toForeground = <AppLifecycleState>[
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

void main() {
  setUpFavouriteCounts();

  late _MockWallpaperSearchService service;
  late FakeAppAnalytics analytics;

  setUpAll(() {
    registerFallbackValue(const SearchFilters());
    registerFallbackValue(const SearchUsersParams(query: ''));
  });

  setUp(() {
    service = _MockWallpaperSearchService();
    final discoveryBloc = _MockSearchDiscoveryBloc();
    when(() => discoveryBloc.state).thenReturn(SearchDiscoveryState.initial());
    whenListen(discoveryBloc, const Stream<SearchDiscoveryState>.empty(), initialState: SearchDiscoveryState.initial());
    getIt
      ..registerSingleton<WallpaperSearchService>(service)
      ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()))
      ..registerFactory<SearchDiscoveryBloc>(() => discoveryBloc);
    registerCreatorDirectoryFakes();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  testWidgets('SearchTagSelectedEvent uses real active provider and zero-click session abandonment tracks on dispose', (
    tester,
  ) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: const <FeedItemEntity>[],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchScreen(),
      ),
    );
    await tester.pump();

    final String firstTag = curatedSearchTags.first;
    await tester.tap(find.text(firstTag));
    await tester.pump();
    await tester.pump();

    final SearchTagSelectedEvent tagEvent = analytics.events.whereType<SearchTagSelectedEvent>().single;
    expect(tagEvent.provider, SearchProviderValue.auto);
    expect(tagEvent.tag, firstTag.toLowerCase());
    expect(tagEvent.index, 0);

    final SearchEmptyShownEvent emptyEvent = analytics.events.whereType<SearchEmptyShownEvent>().single;
    expect(emptyEvent.provider, SearchProviderValue.wallhaven);
    expect(emptyEvent.queryLen, firstTag.trim().length);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final SearchSessionEndedEvent sessionEnded = analytics.events.whereType<SearchSessionEndedEvent>().single;
    expect(sessionEnded.queriesCount, 1);
    expect(sessionEnded.clicksCount, 0);
    expect(sessionEnded.abandonedZeroClick, isTrue);
  });

  testWidgets('a result that lands after the session ended does not mark the next session', (tester) async {
    final Completer<WallpaperSearchPage> first = Completer<WallpaperSearchPage>();
    final Completer<WallpaperSearchPage> second = Completer<WallpaperSearchPage>();
    int calls = 0;
    when(
      () => service.search(any(), filters: any(named: 'filters')),
    ).thenAnswer((_) => calls++ == 0 ? first.future : second.future);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Widget screen({required bool active}) => MaterialApp(
      builder: favouriteTestBuilder,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TickerMode(enabled: active, child: const SearchScreen()),
    );
    Future<void> submit(String query) async {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
    }

    await tester.pumpWidget(screen(active: true));
    await tester.pump();
    await submit('ocean');
    await tester.pumpWidget(screen(active: false));
    await tester.pump();
    first.complete((
      provider: SearchProviderValue.wallhaven,
      results: const <FeedItemEntity>[],
      prismResults: const <FeedItemEntity>[],
      isLocal: false,
    ));
    await tester.pump();
    await tester.pumpWidget(screen(active: true));
    await tester.pump();
    await submit('forest');
    second.completeError(StateError('offline'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final List<SearchSessionEndedEvent> ended = analytics.events.whereType<SearchSessionEndedEvent>().toList();
    expect(ended, hasLength(2));
    expect(ended.last.abandonedZeroClick, isFalse);
    expect(analytics.events.whereType<SearchEmptyShownEvent>(), isEmpty, reason: 'the empty state never showed');
  });

  for (final bool returns in <bool>[true, false]) {
    testWidgets('a search that ends ${returns ? 'after the app returns' : 'in the background'} '
        '${returns ? 'tracks' : 'does not track'} the empty state', (tester) async {
      final Completer<WallpaperSearchPage> search = Completer<WallpaperSearchPage>();
      when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer((_) => search.future);
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SearchScreen(),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(curatedSearchTags.first));
      await tester.pump();
      _lifecycle(tester, _toBackground);
      if (returns) _lifecycle(tester, _toForeground);
      search.complete((
        provider: SearchProviderValue.wallhaven,
        results: const <FeedItemEntity>[],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ));
      await tester.pump();

      expect(analytics.events.whereType<SearchEmptyShownEvent>(), hasLength(returns ? 1 : 0));
    });
  }

  test('UserSearchBloc tracks user_search_results_loaded with searchId for success and empty results', () async {
    final searchUsers = _MockSearchUsersUseCase();
    when(() => searchUsers(any())).thenAnswer((_) async => Result.success(const <UserSearchUser>[]));
    final bloc = UserSearchBloc(searchUsers);
    addTearDown(bloc.close);

    bloc.activeSearchId = 'user-search-42';
    bloc.add(const UserSearchEvent.searchRequested(query: 'akshay'));
    await Future<void>.delayed(Duration.zero);

    final UserSearchResultsLoadedEvent loaded = analytics.events.whereType<UserSearchResultsLoadedEvent>().single;
    expect(loaded.queryLen, 6);
    expect(loaded.resultCount, 0);
    expect(loaded.result, EventResultValue.empty);
    expect(loaded.durationMs, greaterThanOrEqualTo(0));
    expect(loaded.searchId, 'user-search-42');
  });

  testWidgets('SearchScreen flushes search_session_ended on tab leave and app pause, not on clearing text field', (
    tester,
  ) async {
    when(() => service.search(any(), filters: any(named: 'filters'))).thenAnswer(
      (_) async => (
        provider: SearchProviderValue.wallhaven,
        results: const <FeedItemEntity>[],
        prismResults: const <FeedItemEntity>[],
        isLocal: false,
      ),
    );
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    DateTime now = DateTime.utc(2026, 12, 22, 12);
    final ValueNotifier<bool> tickerEnabled = ValueNotifier<bool>(true);
    addTearDown(tickerEnabled.dispose);

    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ValueListenableBuilder<bool>(
          valueListenable: tickerEnabled,
          builder: (_, enabled, child) => TickerMode(enabled: enabled, child: child!),
          child: SearchScreen(sessionClock: () => now),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text(curatedSearchTags.first).first);
    await tester.pump();
    await tester.pump();

    now = now.add(const Duration(milliseconds: 500));
    // Clearing the text field to type another query must NOT end the search session.
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(analytics.events.whereType<SearchSessionEndedEvent>(), isEmpty);

    // Leaving the Search tab flushes the search session.
    now = now.add(const Duration(milliseconds: 400));
    tickerEnabled.value = false;
    await tester.pump();

    final SearchSessionEndedEvent tabEnded = analytics.events.whereType<SearchSessionEndedEvent>().single;
    expect(tabEnded.queriesCount, 1);
    expect(tabEnded.clicksCount, 0);
    expect(tabEnded.abandonedZeroClick, isTrue);
    expect(tabEnded.durationMs, 900);

    // Return to Search tab, submit a new query, and pause app lifecycle -> flushes immediately.
    tickerEnabled.value = true;
    await tester.pump();
    await tester.tap(find.text(curatedSearchTags.first).first);
    await tester.pump();
    await tester.pump();
    now = now.add(const Duration(milliseconds: 700));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    final List<SearchSessionEndedEvent> ended = analytics.events.whereType<SearchSessionEndedEvent>().toList();
    expect(ended, hasLength(2));
    expect(ended.last.durationMs, 700);
    expect(ended.last.queriesCount, 1);
    expect(ended.last.abandonedZeroClick, isTrue);
  });
}
