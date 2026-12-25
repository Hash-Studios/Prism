import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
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
        for (final (String path, String name) in <(String, String)>[
          ('home', HomeTabRoute.name),
          ('search', SearchTabRoute.name),
        ])
          AutoRoute(
            path: path,
            page: PageInfo(name, builder: (_) => Text(name)),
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
    expect(events, contains('view_trending'));
  });
}
