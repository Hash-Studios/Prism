import 'dart:async';

import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/updates/code_push_updater.dart';
import 'package:Prism/core/updates/ota_update_controller.dart';
import 'package:Prism/data/collections/provider/collections_without_provider.dart' as collections_data;
import 'package:Prism/features/badges/domain/repositories/badge_repository.dart';
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/category_feed/views/pages/collection_screen.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/navigation/views/pages/collection_tab_page.dart';
import 'package:Prism/features/navigation/views/pages/dashboard_page.dart';
import 'package:Prism/features/navigation/views/pages/home_tab_page.dart';
import 'package:Prism/features/navigation/views/pages/search_tab_page.dart';
import 'package:Prism/features/navigation/views/widgets/prism_fab.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';

class _Notifications extends MockBloc<InAppNotificationsEvent, InAppNotificationsState>
    implements InAppNotificationsBloc {}

class _Categories extends MockBloc<CategoryFeedEvent, CategoryFeedState> implements CategoryFeedBloc {}

class _Badges extends Mock implements BadgeRepository {}

class _Router extends AppRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(DashboardRoute.name, builder: (_) => const DashboardPage()),
      children: <AutoRoute>[
        for (final route in <String>[
          HomeTabRoute.name,
          SearchTabRoute.name,
          RewardsTabRoute.name,
          CollectionTabRoute.name,
          SetupsTabRoute.name,
        ])
          AutoRoute(
            path: route,
            initial: route == HomeTabRoute.name,
            page: PageInfo(
              route,
              builder: (_) => switch (route) {
                HomeTabRoute.name => HomeTabTickerMode(child: Scaffold(body: Text('Page $route'))),
                // Search hosts a nested navigator, which pushes its own first route when the tab mounts.
                SearchTabRoute.name => Navigator(
                  observers: AnalyticsRuntime.buildNavigatorObservers(),
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'SearchRoute'),
                    builder: (_) => Scaffold(body: Text('Page $route')),
                  ),
                ),
                _ => Scaffold(body: Text('Page $route')),
              },
            ),
          ),
      ],
    ),
  ];
}

/// The Search tab with its real nested stack, where a deep link can open user search without the landing page.
class _NestedSearchRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(DashboardRoute.name, builder: (_) => const DashboardPage()),
      children: <AutoRoute>[
        AutoRoute(
          path: 'home',
          initial: true,
          page: PageInfo(HomeTabRoute.name, builder: (_) => const Scaffold(body: Text('Home page'))),
        ),
        AutoRoute(
          path: 'search',
          page: PageInfo(SearchTabRoute.name, builder: (_) => const SearchTabPage()),
          children: <AutoRoute>[
            AutoRoute(
              path: '',
              page: PageInfo(SearchRoute.name, builder: (_) => const Scaffold(body: Text('Search page'))),
            ),
            AutoRoute(
              path: 'users',
              page: PageInfo(UserSearchRoute.name, builder: (_) => const Scaffold(body: Text('User search'))),
            ),
          ],
        ),
        for (final String route in <String>[RewardsTabRoute.name, CollectionTabRoute.name, SetupsTabRoute.name])
          AutoRoute(
            path: route,
            page: PageInfo(
              route,
              builder: (_) =>
                  route == CollectionTabRoute.name ? const CollectionTabPage() : Scaffold(body: Text(route)),
            ),
          ),
      ],
    ),
    AutoRoute(
      path: '/cover',
      page: PageInfo(WotdArchiveRoute.name, builder: (_) => const Scaffold(body: Text('Cover page'))),
    ),
  ];
}

void main() {
  testWidgets('dashboard starts its feeds once and back returns a secondary tab to home', (tester) async {
    final notifications = _Notifications();
    final categories = _Categories();
    final badges = _Badges();
    final unseen = ValueNotifier<List<EarnedBadge>>(<EarnedBadge>[]);
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
    when(() => categories.state).thenReturn(CategoryFeedState.initial());
    when(() => badges.unseen).thenReturn(unseen);
    getIt.registerSingleton<InAppNotificationsBloc>(notifications);
    getIt.registerSingleton<BadgeRepository>(badges);
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<OtaUpdateController>(
      OtaUpdateController(
        updater: ShorebirdCodePushUpdater(track: () => 'stable'),
        settings: settings,
        analytics: FakeAppAnalytics(),
        release: () => (version: '3.14.0', build: '353'),
      ),
    );
    app_state.prismUser = constants.createGuestPrismUser()
      ..id = 'test-user'
      ..loggedIn = true;
    final router = _Router();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      unseen.dispose();
      await getIt.reset();
      app_state.prismUser = constants.createGuestPrismUser();
    });

    await tester.pumpWidget(
      BlocProvider<CategoryFeedBloc>.value(
        value: categories,
        child: MaterialApp.router(
          routerConfig: router.config(navigatorObservers: AnalyticsRuntime.buildNavigatorObservers),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page HomeTabRoute'), findsOneWidget);
    verify(() => notifications.add(const InAppNotificationsEvent.started())).called(1);
    verifyNever(() => categories.add(const CategoryFeedEvent.started()));

    final tabs = AutoTabsRouter.of(tester.element(find.text('Page HomeTabRoute')));
    final Animation<double> fabTurns = tester
        .widget<RotationTransition>(
          find.descendant(of: find.byType(PrismFab), matching: find.byType(RotationTransition)).first,
        )
        .turns;
    expect(fabTurns.status, AnimationStatus.completed);
    expect(TickerMode.valuesOf(tester.element(find.text('Page HomeTabRoute'))).enabled, isTrue);
    tabs.setActiveIndex(1);
    await tester.pump();
    expect(find.text('Page SearchTabRoute'), findsOneWidget);
    expect(AnalyticsRouteObserver.activeScreenName, 'dashboard_search');
    void expectPageFullyOpaque(String routeName) {
      final Finder fades = find.ancestor(of: find.text('Page $routeName'), matching: find.byType(FadeTransition));
      for (final Element fade in fades.evaluate()) {
        expect(tester.widget<FadeTransition>(find.byWidget(fade.widget)).opacity.value, 1);
      }
    }

    expectPageFullyOpaque(SearchTabRoute.name);
    expect(
      tester
          .widget<RotationTransition>(
            find.descendant(of: find.byType(PrismFab), matching: find.byType(RotationTransition)).first,
          )
          .turns,
      same(fabTurns),
    );
    expect(fabTurns.status, AnimationStatus.completed);
    final homeFinder = find.text('Page HomeTabRoute', skipOffstage: false);
    expect(TickerMode.valuesOf(tester.element(homeFinder)).enabled, isFalse);
    tabs.setActiveIndex(2);
    await tester.pump();
    expect(find.text('Page RewardsTabRoute'), findsOneWidget);
    expectPageFullyOpaque(RewardsTabRoute.name);
    verifyNever(() => categories.add(const CategoryFeedEvent.started()));
    tabs.setActiveIndex(3);
    await tester.pump();
    await tester.pump();
    expect(find.text('Page CollectionTabRoute'), findsOneWidget);
    expectPageFullyOpaque(CollectionTabRoute.name);
    verify(() => categories.add(const CategoryFeedEvent.started())).called(1);
    expect(
      tester
          .widget<RotationTransition>(
            find.descendant(of: find.byType(PrismFab), matching: find.byType(RotationTransition)).first,
          )
          .turns,
      same(fabTurns),
    );
    expect(fabTurns.status, AnimationStatus.completed);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(tabs.activeIndex, 0);
    expect(find.text('Page HomeTabRoute'), findsOneWidget);
    expectPageFullyOpaque(HomeTabRoute.name);
    expect(
      tester
          .widget<RotationTransition>(
            find.descendant(of: find.byType(PrismFab), matching: find.byType(RotationTransition)).first,
          )
          .turns,
      same(fabTurns),
    );
    expect(fabTurns.status, AnimationStatus.completed);
    expect(TickerMode.valuesOf(tester.element(find.text('Page HomeTabRoute'))).enabled, isTrue);
    tabs.setActiveIndex(3);
    await tester.pump();
    await tester.pump();
    verifyNever(() => categories.add(const CategoryFeedEvent.started()));
    verifyNever(() => notifications.add(const InAppNotificationsEvent.started()));
  });

  for (final bool searchMounted in <bool>[false, true]) {
    testWidgets('a user search link keeps its screen name (search tab mounted: $searchMounted)', (tester) async {
      final notifications = _Notifications();
      final categories = _Categories();
      final badges = _Badges();
      final unseen = ValueNotifier<List<EarnedBadge>>(<EarnedBadge>[]);
      when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
      when(() => categories.state).thenReturn(CategoryFeedState.initial());
      when(() => badges.unseen).thenReturn(unseen);
      getIt.registerSingleton<InAppNotificationsBloc>(notifications);
      getIt.registerSingleton<BadgeRepository>(badges);
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      getIt.registerSingleton<OtaUpdateController>(
        OtaUpdateController(
          updater: ShorebirdCodePushUpdater(track: () => 'stable'),
          settings: settings,
          analytics: FakeAppAnalytics(),
          release: () => (version: '3.14.0', build: '353'),
        ),
      );
      app_state.prismUser = constants.createGuestPrismUser()
        ..id = 'test-user'
        ..loggedIn = true;
      AnalyticsRouteObserver.sharedTracker.reset();
      final router = _NestedSearchRouter();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        router.dispose();
        unseen.dispose();
        await getIt.reset();
        app_state.prismUser = constants.createGuestPrismUser();
      });
      await tester.pumpWidget(
        BlocProvider<CategoryFeedBloc>.value(
          value: categories,
          child: MaterialApp.router(
            routerConfig: router.config(navigatorObservers: AnalyticsRuntime.buildNavigatorObservers),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (searchMounted) {
        final tabs = AutoTabsRouter.of(tester.element(find.text('Home page')));
        tabs.setActiveIndex(1);
        await tester.pumpAndSettle();
        expect(AnalyticsRouteObserver.activeScreenName, 'dashboard_search');
        tabs.setActiveIndex(0);
        await tester.pumpAndSettle();
        final Finder hidden = find.text('Search page', skipOffstage: false);
        expect(TickerMode.valuesOf(tester.element(hidden)).enabled, isFalse, reason: 'a hidden tab draws no frames');
      }

      unawaited(
        router.navigate(
          const DashboardRoute(
            children: <PageRouteInfo>[
              SearchTabRoute(children: <PageRouteInfo>[UserSearchRoute()]),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('User search'), findsOneWidget);
      expect(TickerMode.valuesOf(tester.element(find.text('User search'))).enabled, isTrue);
      expect(AnalyticsRouteObserver.activeScreenName, 'user_search_route');

      // The page is still on top of the Search tab after a page over the dashboard closes.
      final NavigatorState root = router.navigatorKey.currentState!;
      unawaited(
        root.push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'cover'),
            builder: (_) => const Scaffold(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(AnalyticsRouteObserver.activeScreenName, 'cover');
      root.pop();
      await tester.pumpAndSettle();
      expect(AnalyticsRouteObserver.activeScreenName, 'user_search_route');

      // The same holds after a visit to another tab.
      final TabsRouter tabs = AutoTabsRouter.of(tester.element(find.text('User search')));
      tabs.setActiveIndex(0);
      await tester.pumpAndSettle();
      expect(AnalyticsRouteObserver.activeScreenName, 'dashboard_home');
      tabs.setActiveIndex(1);
      await tester.pumpAndSettle();
      expect(AnalyticsRouteObserver.activeScreenName, 'user_search_route');

      // A tag search closes the page in the same frame that shows the tab, so the page is not a screen view.
      final List<String> views = <String>[];
      AnalyticsRouteObserver.screenViewListeners.add(views.add);
      addTearDown(() => AnalyticsRouteObserver.screenViewListeners.remove(views.add));
      for (final bool covered in <bool>[false, true]) {
        unawaited(
          router.navigate(
            const DashboardRoute(
              children: <PageRouteInfo>[
                SearchTabRoute(children: <PageRouteInfo>[UserSearchRoute()]),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(AnalyticsRouteObserver.activeScreenName, 'user_search_route');
        if (covered) {
          unawaited(router.push(const WotdArchiveRoute()));
        } else {
          tabs.setActiveIndex(0);
        }
        await tester.pumpAndSettle();
        views.clear();
        unawaited(router.navigate(const DashboardRoute(children: <PageRouteInfo>[SearchTabRoute()])));
        await tester.pumpAndSettle();
        expect(find.text('Search page'), findsOneWidget);
        expect(views, <String>['dashboard_search'], reason: 'covered: $covered');
      }
    });
  }

  testWidgets('a route pushed into the hidden search tab finishes its transition once the tab opens', (tester) async {
    final notifications = _Notifications();
    final categories = _Categories();
    final badges = _Badges();
    final unseen = ValueNotifier<List<EarnedBadge>>(<EarnedBadge>[]);
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
    when(() => categories.state).thenReturn(CategoryFeedState.initial());
    when(() => badges.unseen).thenReturn(unseen);
    getIt.registerSingleton<InAppNotificationsBloc>(notifications);
    getIt.registerSingleton<BadgeRepository>(badges);
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<OtaUpdateController>(
      OtaUpdateController(
        updater: ShorebirdCodePushUpdater(track: () => 'stable'),
        settings: settings,
        analytics: FakeAppAnalytics(),
        release: () => (version: '3.14.0', build: '353'),
      ),
    );
    app_state.prismUser = constants.createGuestPrismUser()
      ..id = 'test-user'
      ..loggedIn = true;
    final router = _NestedSearchRouter();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      unseen.dispose();
      await getIt.reset();
      app_state.prismUser = constants.createGuestPrismUser();
    });

    await tester.pumpWidget(
      BlocProvider<CategoryFeedBloc>.value(
        value: categories,
        child: MaterialApp.router(
          routerConfig: router.config(navigatorObservers: AnalyticsRuntime.buildNavigatorObservers),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TabsRouter tabs = AutoTabsRouter.of(tester.element(find.text('Home page')));
    tabs.setActiveIndex(1);
    await tester.pumpAndSettle();
    tabs.setActiveIndex(0);
    await tester.pumpAndSettle();

    final StackRouter searchRouter = tabs.innerRouterOf<StackRouter>(SearchTabRoute.name)!;
    unawaited(searchRouter.push(const UserSearchRoute()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    tabs.setActiveIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('User search'), findsOneWidget);
    final ModalRoute<dynamic> route = ModalRoute.of(tester.element(find.text('User search')))!;
    expect(route.animation?.status, AnimationStatus.completed);
    expect(TickerMode.valuesOf(tester.element(find.text('User search'))).enabled, isTrue);
  });

  testWidgets('CollectionTabPage pauses tickers while hidden without rebuilding its scaffold on other tab switches', (
    tester,
  ) async {
    collections_data.collections = <Map<String, dynamic>>[];
    final FakeFirestoreClient firestore = FakeFirestoreClient()..queryError = Exception('offline');
    final notifications = _Notifications();
    final categories = _Categories();
    final badges = _Badges();
    final unseen = ValueNotifier<List<EarnedBadge>>(<EarnedBadge>[]);
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
    when(() => categories.state).thenReturn(CategoryFeedState.initial());
    when(() => badges.unseen).thenReturn(unseen);
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    getIt.registerSingleton<InAppNotificationsBloc>(notifications);
    getIt.registerSingleton<BadgeRepository>(badges);
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<OtaUpdateController>(
      OtaUpdateController(
        updater: ShorebirdCodePushUpdater(track: () => 'stable'),
        settings: settings,
        analytics: FakeAppAnalytics(),
        release: () => (version: '3.14.0', build: '353'),
      ),
    );
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = constants.createGuestPrismUser()
      ..id = 'test-user'
      ..loggedIn = true;
    final router = _NestedSearchRouter();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      unseen.dispose();
      AnalyticsRuntime.reset();
      await getIt.reset();
      app_state.prismUser = constants.createGuestPrismUser();
    });

    await tester.pumpWidget(
      BlocProvider<CategoryFeedBloc>.value(
        value: categories,
        child: MaterialApp.router(
          routerConfig: router.config(navigatorObservers: AnalyticsRuntime.buildNavigatorObservers),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TabsRouter tabs = AutoTabsRouter.of(tester.element(find.text('Home page')));
    tabs.setActiveIndex(3);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CollectionScreen), findsOneWidget);
    expect(TickerMode.valuesOf(tester.element(find.byType(CollectionScreen))).enabled, isTrue);
    expect(tester.binding.hasScheduledFrame, isTrue);

    tabs.setActiveIndex(0);
    await tester.pumpAndSettle();
    final Finder hiddenCollection = find.byType(CollectionScreen, skipOffstage: false);
    expect(TickerMode.valuesOf(tester.element(hiddenCollection)).enabled, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    final Finder hiddenScaffold = find.descendant(
      of: find.byType(CollectionTabPage, skipOffstage: false),
      matching: find.byType(Scaffold, skipOffstage: false),
    );
    final Scaffold scaffoldBefore = tester.widget<Scaffold>(hiddenScaffold);
    tabs.setActiveIndex(1);
    await tester.pump();
    expect(tester.widget<Scaffold>(hiddenScaffold), same(scaffoldBefore));

    tabs.setActiveIndex(3);
    await tester.pump();
    expect(TickerMode.valuesOf(tester.element(find.byType(CollectionScreen))).enabled, isTrue);
  });

  testWidgets('CollectionTabPage keeps tickers enabled outside a tabs router', (tester) async {
    collections_data.collections = <Map<String, dynamic>>[];
    getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient(onQuery: (_) => const <FakeDocRow>[]));
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    final categories = _Categories();
    when(() => categories.state).thenReturn(CategoryFeedState.initial());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    await tester.pumpWidget(
      BlocProvider<CategoryFeedBloc>.value(
        value: categories,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CollectionTabPage(),
        ),
      ),
    );
    await tester.pump();

    expect(TickerMode.valuesOf(tester.element(find.byType(CollectionScreen))).enabled, isTrue);
  });
}
