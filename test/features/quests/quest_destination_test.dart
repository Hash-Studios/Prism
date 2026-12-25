import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_catalog_resolver.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/quests/biz/bloc/quests_bloc.j.dart';
import 'package:Prism/features/quests/views/quest_destination.dart';
import 'package:Prism/features/quests/views/widgets/quest_tile.dart';
import 'package:Prism/features/quests/views/widgets/today_card.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import 'fake_quests_repository.dart';

class _WotdBloc extends MockBloc<WotdEvent, WotdState> implements WotdBloc {}

class _Router extends RootStackRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(
        DashboardRoute.name,
        builder: (_) =>
            const AutoTabsRouter(routes: <PageRouteInfo>[HomeTabRoute(), SearchTabRoute(), RewardsTabRoute()]),
      ),
      children: <AutoRoute>[
        AutoRoute(
          path: 'home',
          page: PageInfo(HomeTabRoute.name, builder: (_) => const Text(HomeTabRoute.name)),
        ),
        AutoRoute(
          path: 'search',
          page: PageInfo(SearchTabRoute.name, builder: (_) => const AutoRouter()),
          children: <AutoRoute>[
            AutoRoute(
              path: '',
              page: PageInfo(SearchRoute.name, builder: (_) => const Text(SearchTabRoute.name)),
            ),
            AutoRoute(
              path: 'users',
              page: PageInfo(UserSearchRoute.name, builder: (_) => const Text('People search')),
            ),
          ],
        ),
        AutoRoute(
          path: 'rewards',
          initial: true,
          page: PageInfo(
            RewardsTabRoute.name,
            builder: (_) => const Scaffold(body: SingleChildScrollView(child: TodayCard())),
          ),
        ),
      ],
    ),
    AutoRoute(
      path: '/wallpaper-detail',
      page: PageInfo(
        WallpaperDetailRoute.name,
        builder: (data) => Text('Wall ${data.argsAs<WallpaperDetailRouteArgs>().wallId}'),
      ),
    ),
    AutoRoute(
      path: '/rewards',
      page: PageInfo(
        RewardsRoute.name,
        builder: (_) => const Scaffold(body: SingleChildScrollView(child: TodayCard())),
      ),
    ),
  ];
}

const List<String> _catalog = <String>[
  'set_wall',
  'fav_3',
  'wotd_view',
  'colour_search',
  'trending_view',
  'share_wall',
  'download_2',
  'browse_10',
  'weekly_set_5',
];

void main() {
  late FakeAppAnalytics analytics;

  setUp(() {
    DailyMomentConfig.enabledOverride = true;
    AnalyticsRuntime.instance = analytics = FakeAppAnalytics();
  });

  tearDown(() async {
    DailyMomentConfig.enabledOverride = null;
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  Future<_Router> pumpRewards(WidgetTester tester, List<QuestItem> items, {WallOfTheDayEntity? wotd}) async {
    getIt.registerFactory<QuestsBloc>(() => QuestsBloc(FakeQuestsRepository(quests: questState(items: items))));
    final _WotdBloc bloc = _WotdBloc();
    whenListen(
      bloc,
      const Stream<WotdState>.empty(),
      initialState: WotdState(status: LoadStatus.success, entity: wotd),
    );
    final _Router router = _Router();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<WotdBloc>.value(
        value: bloc,
        child: MaterialApp.router(
          routerConfig: router.config(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return router;
  }

  Future<void> tapQuest(WidgetTester tester, String title) async {
    await tester.tap(find.text(title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  final AppLocalizationsEn l10n = AppLocalizationsEn();

  testWidgets('every quest the server deals opens a place', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    for (final String id in _catalog) {
      expect(questDestination(context, id), isNotNull, reason: id);
    }
    expect(questDestination(context, 'from_a_newer_server'), isNull);
  });

  testWidgets('a wallpaper quest row opens Home and is counted', (tester) async {
    await pumpRewards(tester, <QuestItem>[questItem('set_wall', QuestEvent.setWallpaper)]);
    await tapQuest(tester, l10n.economyQuestSetWall);
    expect(find.text(HomeTabRoute.name), findsOneWidget);
    final QuestActionEvent event = analytics.events.whereType<QuestActionEvent>().single;
    expect(event.action, 'row_tapped');
    expect(event.questId, 'set_wall');
  });

  testWidgets('the colour quest row opens Search', (tester) async {
    await pumpRewards(tester, <QuestItem>[questItem('colour_search', QuestEvent.colourSearch)]);
    await tapQuest(tester, l10n.economyQuestColourSearch);
    expect(find.text(SearchTabRoute.name), findsOneWidget);
  });

  testWidgets('the colour quest row opens wallpaper search after people search was open', (tester) async {
    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('colour_search', QuestEvent.colourSearch)]);
    Future<void> go(PageRouteInfo tab) async {
      router.navigate(DashboardRoute(children: <PageRouteInfo>[tab]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await go(const SearchTabRoute(children: <PageRouteInfo>[UserSearchRoute()]));
    expect(find.text('People search'), findsOneWidget);
    await go(const RewardsTabRoute());
    await tapQuest(tester, l10n.economyQuestColourSearch);
    expect(find.text(SearchTabRoute.name), findsOneWidget);
    expect(find.text('People search'), findsNothing);
  });

  testWidgets('the Wall of the Day quest row opens that wall, or Home while it is not loaded', (tester) async {
    await pumpRewards(tester, <QuestItem>[
      questItem('wotd_view', QuestEvent.viewWotd),
    ], wotd: const WallOfTheDayEntity(wallId: 'W1', url: '', thumbnailUrl: '', photographer: 'Ana'));
    await tapQuest(tester, l10n.economyQuestWotd);
    expect(find.text('Wall W1'), findsOneWidget);
    expect(analytics.events.whereType<WotdOpenedEvent>().single.source, 'quest');
    await getIt.reset();

    await pumpRewards(tester, <QuestItem>[questItem('wotd_view', QuestEvent.viewWotd)]);
    await tapQuest(tester, l10n.economyQuestWotd);
    expect(find.text(HomeTabRoute.name), findsOneWidget);
  });

  testWidgets('a finished quest row opens nothing', (tester) async {
    await pumpRewards(tester, <QuestItem>[
      questItem('set_wall', QuestEvent.setWallpaper, progress: 1, claimed: true),
      questItem('fav_3', QuestEvent.favourite, target: 3),
    ]);
    QuestTile tile(String id) => tester.widget<QuestTile>(find.byKey(ValueKey<String>(id)));
    expect(tile('set_wall').onTap, isNull);
    expect(tile('fav_3').onTap, isNotNull);
  });

  testWidgets('quests on the pushed /rewards route open Home, Search and Wall of the Day', (tester) async {
    final _Router router = await pumpRewards(tester, <QuestItem>[
      questItem('set_wall', QuestEvent.setWallpaper),
      questItem('colour_search', QuestEvent.colourSearch),
      questItem('wotd_view', QuestEvent.viewWotd),
    ], wotd: const WallOfTheDayEntity(wallId: 'W2', url: '', thumbnailUrl: '', photographer: 'Bo'));
    router.push(RewardsRoute());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tapQuest(tester, l10n.economyQuestColourSearch);
    expect(find.text(SearchTabRoute.name), findsOneWidget);

    router.push(RewardsRoute());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tapQuest(tester, l10n.economyQuestWotd);
    expect(find.text('Wall W2'), findsOneWidget);
  });

  testWidgets('the trending quest completes even when Home is already on Trending', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };
    final LayoutPrefsStore prefs = LayoutPrefsStore(
      SettingsLocalDataSource(InMemoryLocalStore()),
      CoinsTestFirestore(),
    );
    await prefs.setFeedTab(HomeFeedChip.trending);
    getIt.registerSingleton<LayoutPrefsStore>(prefs);

    await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    await tapQuest(tester, l10n.economyQuestTrending);
    expect(find.text(HomeTabRoute.name), findsOneWidget);
    expect(prefs.value.feedTab, HomeFeedChip.trending);
    expect(events.where((e) => e == 'view_trending'), hasLength(1));
  });

  testWidgets('the trending quest works from the pushed /rewards route', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };
    final LayoutPrefsStore prefs = LayoutPrefsStore(
      SettingsLocalDataSource(InMemoryLocalStore()),
      CoinsTestFirestore(),
    );
    await prefs.setFeedTab(HomeFeedChip.trending);
    getIt.registerSingleton<LayoutPrefsStore>(prefs);

    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    router.push(RewardsRoute());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(l10n.economyQuestTrending).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(HomeTabRoute.name), findsOneWidget);
    expect(events.where((e) => e == 'view_trending'), hasLength(1));
  });

  testWidgets('when Home is on For You, trending reports only once Home is on screen and never twice', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };
    final LayoutPrefsStore prefs = LayoutPrefsStore(
      SettingsLocalDataSource(InMemoryLocalStore()),
      CoinsTestFirestore(),
    );
    HomeFeedChip seen = prefs.value.feedTab;
    // Mirrors PersonalizedFeedScreen: switching to Trending reports view_trending once.
    void onLayoutChanged() {
      final HomeFeedChip next = prefs.value.feedTab;
      if (next == seen) return;
      seen = next;
      if (next == HomeFeedChip.trending) CoinsService.instance.reportQuestEvent(QuestEvent.viewTrending);
    }

    prefs.addListener(onLayoutChanged);
    addTearDown(() => prefs.removeListener(onLayoutChanged));
    getIt.registerSingleton<LayoutPrefsStore>(prefs);

    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    await tester.tap(find.text(l10n.economyQuestTrending));
    router.push(RewardsRoute());
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(prefs.value.feedTab, HomeFeedChip.forYou);
    expect(events, isEmpty, reason: 'Home never showed, so neither feed tab nor quest should fire');

    await tester.tap(find.text(l10n.economyQuestTrending).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(HomeTabRoute.name), findsOneWidget);
    expect(prefs.value.feedTab, HomeFeedChip.trending);
    expect(events.where((e) => e == 'view_trending'), hasLength(1));
  });

  testWidgets('double-tapping trending before Home appears reports once, and switching account suppresses it', (
    tester,
  ) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };

    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    final Finder tile = find.text(l10n.economyQuestTrending);
    await tester.tap(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(events.where((e) => e == 'view_trending'), hasLength(1));

    events.clear();
    router.navigate(const DashboardRoute(children: <PageRouteInfo>[RewardsTabRoute()]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(l10n.economyQuestTrending));
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'other-user'
      ..loggedIn = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(events, isEmpty);
  });

  testWidgets('trending waits for a sheet over Home to close, and stops when the user leaves Home', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };

    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    await tester.tap(find.text(l10n.economyQuestTrending));
    showDialog<void>(
      context: router.navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Blocking dialog')),
    );
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Times out if the wait keeps drawing frames.
    await tester.pumpAndSettle();
    expect(events, isEmpty);

    router.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(events.where((e) => e == 'view_trending'), hasLength(1));

    events.clear();
    router.navigate(const DashboardRoute(children: <PageRouteInfo>[RewardsTabRoute()]));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.economyQuestTrending));
    showDialog<void>(
      context: router.navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Blocking dialog')),
    );
    await tester.pumpAndSettle();
    router.navigatorKey.currentState!.pop();
    router.navigate(const DashboardRoute(children: <PageRouteInfo>[SearchTabRoute()]));
    // One frame away from Home is enough to drop the tap.
    await tester.pump();
    router.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()]));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
  });

  testWidgets('a link that names a feed tab beats a trending tap that still waits under a sheet', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };
    final LayoutPrefsStore prefs = LayoutPrefsStore(
      SettingsLocalDataSource(InMemoryLocalStore()),
      CoinsTestFirestore(),
    );
    getIt.registerSingleton<LayoutPrefsStore>(prefs);

    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    await tester.tap(find.text(l10n.economyQuestTrending));
    showDialog<void>(
      context: router.navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Blocking dialog')),
    );
    await tester.pumpAndSettle();
    const String link = '/dashboard/home?feed=forYou';
    await routeForPageLink(const PageLinkIntent(path: link, rawUri: link));
    router.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text(HomeTabRoute.name), findsOneWidget);
    expect(prefs.value.feedTab, HomeFeedChip.forYou);
    expect(events, isEmpty);
  });

  testWidgets('the trending quest is not reported when Home never shows', (tester) async {
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final List<String?> events = <String?>[];
    backend.onCall = (name, payload) async {
      if (name == 'progressQuest') events.add(payload['event'] as String?);
      return <String, Object>{'success': true};
    };
    final _Router router = await pumpRewards(tester, <QuestItem>[questItem('trending_view', QuestEvent.viewTrending)]);
    await tester.tap(find.text(l10n.economyQuestTrending));
    router.push(RewardsRoute());
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(events, isNot(contains('view_trending')));
  });
}
