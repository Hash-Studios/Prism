import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setup_progress_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/pages/home_setup_page.dart';
import 'package:Prism/features/setups/views/pages/setup_steps_page.dart';
import 'package:Prism/features/setups/views/pages/setups_explore_page.dart';
import 'package:Prism/features/setups/views/pages/setups_tab_page.dart';
import 'package:Prism/features/setups/views/pages/share_setup_page.dart';
import 'package:Prism/features/setups/views/widgets/my_setups_list.dart';
import 'package:Prism/features/setups/views/widgets/saved_setups_grid.dart';
import 'package:Prism/features/setups/views/widgets/setup_heart.dart';
import 'package:Prism/features/setups/views/widgets/setup_shot_view.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';
import 'setup_fixtures.dart';

class _Repository extends SetupsRepository {
  _Repository(FakeFirestoreClient firestore, this.sent)
    : super.withCaller(
        firestore,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        (String name, Map<String, Object?> data) async => sent.add((name, data)),
      );

  final List<(String, Map<String, Object?>)> sent;
  final StreamController<List<HomeSetup>> mine = StreamController<List<HomeSetup>>.broadcast();

  @override
  Stream<List<HomeSetup>> watchMine(String uid) => mine.stream;

  /// Set to make every read of one setup fail.
  Object? readError;

  @override
  Future<HomeSetup?> byId(String id) => readError == null ? super.byId(id) : Future<HomeSetup?>.error(readError!);
}

class _TestRouter extends RootStackRouter {
  _TestRouter(this.page);

  final Widget page;
  final List<String> opened = <String>[];

  @override
  RouteType get defaultRouteType => const RouteType.material();

  PageInfo _stub(String name) => PageInfo(
    name,
    builder: (_) {
      opened.add(name);
      return Scaffold(body: Text('opened $name'));
    },
  );

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo('Test', builder: (_) => page),
    ),
    for (final String name in <String>[
      SetupsExploreRoute.name,
      SetupShelfRoute.name,
      HomeSetupRoute.name,
      SetupStepsRoute.name,
      ShareSetupRoute.name,
      WallpaperDetailRoute.name,
      ReviewRoute.name,
      ProfileRoute.name,
    ])
      AutoRoute(path: '/$name', page: _stub(name)),
  ];
}

class _Session extends Fake implements SessionRepository {
  final StreamController<PrismUsersV2> _users = StreamController<PrismUsersV2>.broadcast();

  @override
  PrismUsersV2 currentUser = profileUser();

  @override
  Future<Result<SessionEntity>> replaceCurrentUser(PrismUsersV2 user) async {
    _users.add(currentUser = user);
    return Result.success(SessionEntity.guest);
  }

  @override
  Stream<PrismUsersV2> watchCurrentUser() async* {
    yield currentUser;
    yield* _users.stream;
  }
}

class _Favourites extends MockBloc<FavouriteWallsEvent, FavouriteWallsState> implements FavouriteWallsBloc {}

void main() {
  late FakeFirestoreClient firestore;
  late _Repository repository;
  late InMemoryLocalStore local;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = profileUser();
    firestore = FakeFirestoreClient();
    repository = _Repository(firestore, <(String, Map<String, Object?>)>[]);
    local = InMemoryLocalStore();
    await getIt.reset();
    getIt
      ..registerSingleton<SetupsRepository>(repository)
      ..registerSingleton<SavedSetupsStore>(SavedSetupsStore(repository))
      ..registerSingleton<SetupProgressStore>(SetupProgressStore(SettingsLocalDataSource(local)));
  });
  tearDown(() async {
    AnalyticsRuntime.reset();
    await getIt.reset();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  Future<_TestRouter> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    Locale? locale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final _TestRouter router = _TestRouter(page);
    await tester.pumpWidget(
      MaterialApp.router(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router.config(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return router;
  }

  /// Foundation overrides must be gone before the test ends, so each test restores the platform itself.
  void test(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
    try {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  List<FakeDocRow> rows(int count) => <FakeDocRow>[
    for (int i = 0; i < count; i++)
      (
        id: 's$i',
        data: setupDoc(name: 'Setup $i', saveCount: i, approvedAt: DateTime.now().subtract(const Duration(days: 1))),
      ),
  ];

  test('the tab opens on this phone, names the setup of the week and filters by style', (tester) async {
    firestore.onQuery = (_) => rows(5);
    final _TestRouter router = await pump(tester, const SetupsTabPage());
    FirestoreQuerySpec last() => firestore.querySpecs.lastWhere((FirestoreQuerySpec s) => s.collection == 'homeSetups');
    expect(last().filters.first.value, 'platform:android');
    expect(tester.widget<SetupOfTheWeekCard>(find.byType(SetupOfTheWeekCard)).setup.id, 's4');
    expect(find.byType(SetupTile), findsWidgets);

    await tester.tap(find.widgetWithText(PrismChip, 'Dark'));
    await tester.pump();
    await tester.pump();
    expect(last().filters.first.value, 'android/style:dark');
    expect(find.byType(SetupOfTheWeekCard), findsNothing);

    await tester.tap(find.bySemanticsLabel(RegExp('^Setup 0 by')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(router.opened, contains(HomeSetupRoute.name));
  });

  test('an empty phone offers every phone, and a failed load offers a retry', (tester) async {
    await pump(tester, const SetupsTabPage());
    expect(find.text('No setups here yet'), findsOneWidget);
    firestore.queryError = StateError('offline');
    await tester.tap(find.text('Show all phones'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Setups did not load'), findsOneWidget);
    firestore
      ..queryError = null
      ..onQuery = (_) => rows(1);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SetupTile), findsOneWidget);
  });

  test('explore builds its shelves from what people used', (tester) async {
    firestore.onQuery = (_) => rows(3);
    await pump(tester, const SetupsExplorePage(platform: SetupPlatform.android), size: const Size(390, 2400));
    expect(find.text('Lots of widgets'), findsOneWidget);
    expect(find.widgetWithText(PrismChip, 'Arcticons'), findsOneWidget);
    expect(find.widgetWithText(PrismRow, 'KWGT'), findsOneWidget);
    expect(find.widgetWithText(PrismRow, 'Clock'), findsNothing, reason: 'a part of the phone is not an app to find');
    expect(find.text('3 setups'), findsWidgets);
  });

  test('a setup for this phone leads to the steps, and one for the other phone to its wallpaper', (tester) async {
    _TestRouter router = await pump(tester, HomeSetupPage(setupId: 's', setup: setupOf('s')));
    await tester.tap(find.text('Get this setup'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(router.opened, contains(SetupStepsRoute.name));

    router = await pump(
      tester,
      HomeSetupPage(
        setupId: 'i',
        setup: setupOf('i', setupDoc(platform: 'ios', launcher: '')),
      ),
    );
    expect(find.text('Made for iPhone'), findsOneWidget);
    await tester.tap(find.text('Use the wallpaper'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(router.opened, contains(WallpaperDetailRoute.name));
  });

  test('explore counts a setup with two widgets of one app once', (tester) async {
    const Map<String, dynamic> kwgt = <String, dynamic>{'name': 'KWGT', 'builtIn': false};
    firestore.onQuery = (_) => <FakeDocRow>[
      (id: 'a', data: setupDoc(widgets: const <Map<String, dynamic>>[kwgt, kwgt])),
    ];
    await pump(tester, const SetupsExplorePage());
    await tester.scrollUntilVisible(find.text('KWGT'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('1 setup'), findsWidgets);
    expect(find.text('2 setups'), findsNothing);
  });

  test('a setup saved on another page joins the saved grid, newest first', (tester) async {
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{
      'a': setupDoc(name: 'First'),
      'b': setupDoc(name: 'Second'),
    };
    firestore.onQuery = (_) => <FakeDocRow>[(id: 'a', data: <String, dynamic>{})];
    await pump(tester, const Scaffold(body: SavedSetupsGrid()));
    expect(find.text('First'), findsOneWidget);
    await getIt<SavedSetupsStore>().setSaved('b', saved: true, surface: 'test');
    await tester.pump();
    await tester.pump();
    expect(tester.widgetList<SetupTile>(find.byType(SetupTile)).map((SetupTile t) => t.setup.id), <String>['b', 'a']);
  });

  test('a session that ends takes the saved setups off the screen', (tester) async {
    getIt.registerSingleton<SessionRepository>(_Session());
    final _Favourites favourites = _Favourites();
    // The wallpapers next to the setups stay on their skeleton.
    whenListen(
      favourites,
      StreamController<FavouriteWallsState>.broadcast().stream,
      initialState: FavouriteWallsState.initial(),
    );
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{'a': setupDoc(name: 'First')};
    firestore.onQuery = (_) => <FakeDocRow>[(id: 'a', data: <String, dynamic>{})];
    await pump(
      tester,
      BlocProvider<FavouriteWallsBloc>.value(
        value: favourites,
        child: const Scaffold(body: FavouritesWithSetups()),
      ),
    );
    await tester.tap(find.text('Setups'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('First'), findsOneWidget);

    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('First'), findsNothing);
    expect(find.byType(SavedSetupsGrid), findsNothing);
  });

  test('a new save that did not load offers a retry, not an empty list', (tester) async {
    await pump(tester, const Scaffold(body: SavedSetupsGrid()));
    expect(find.text('Try again'), findsNothing);
    repository.readError = StateError('offline');
    await getIt<SavedSetupsStore>().setSaved('b', saved: true, surface: 'test');
    await tester.pump();
    await tester.pump();
    expect(find.text('Setups did not load'), findsOneWidget);
    repository.readError = null;
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{'b': setupDoc(name: 'Second')};
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Second'), findsOneWidget);
  });

  test('another account can take over the saved grid while a heart is on screen', (tester) async {
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{'a': setupDoc(name: 'First')};
    firestore.onQuery = (_) => <FakeDocRow>[(id: 'a', data: <String, dynamic>{})];
    late StateSetter rebuild;
    await pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            rebuild = setState;
            return Column(
              children: <Widget>[
                SetupHeart(setup: setupOf('a'), surface: 'test'),
                Expanded(child: SavedSetupsGrid(key: ValueKey<String>(app_state.prismUser.id))),
              ],
            );
          },
        ),
      ),
    );
    expect(find.text('First'), findsOneWidget);
    app_state.prismUser = profileUser(id: 'u2');
    firestore.onQuery = (_) => <FakeDocRow>[];
    rebuild(() {});
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(find.text('First'), findsNothing);
  });

  test('a setup that is gone says so', (tester) async {
    await pump(tester, const HomeSetupPage(setupId: 'gone'));
    expect(find.text('This setup is gone'), findsOneWidget);
  });

  test('transparent pinned bar lets taps reach the screenshot and solid bar blocks hidden rows', (tester) async {
    final HomeSetup setup = setupOf('s');
    final _TestRouter router = await pump(
      tester,
      HomeSetupPage(setupId: 's', setup: setup),
      size: const Size(390, 480),
    );
    final ScrollableState scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final Finder backButton = find.ancestor(of: find.byTooltip('Back'), matching: find.byType(PrismIconButton));

    // Scroll slightly so the phone screenshot sits visibly under the transparent middle of the bar (y = 30).
    scroll.position.jumpTo(120);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<PrismIconButton>(backButton).onImage, isTrue);

    await tester.tapAt(const Offset(195, 30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Back').hitTestable(), findsNothing);

    // Dismiss the full-screen view, then scroll the creator row behind the solid bar and verify taps are blocked.
    Navigator.of(tester.element(find.byType(HomeSetupPage)), rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    scroll.position.jumpTo(450);
    await tester.pump();
    final double delta = tester.getCenter(find.text('Mira Sol')).dy - 30;
    scroll.position.jumpTo(scroll.position.pixels + delta);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<PrismIconButton>(backButton).onImage, isFalse);
    final Offset hiddenCreator = tester.getCenter(find.text('Mira Sol'));
    expect(hiddenCreator.dy, inInclusiveRange(0, 60));

    await tester.tapAt(Offset(195, hiddenCreator.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(router.opened, isEmpty);
  });

  test('rotating from landscape to portrait updates the pinned bar state', (tester) async {
    final HomeSetup setup = setupOf('s');
    await pump(
      tester,
      HomeSetupPage(setupId: 's', setup: setup),
      size: const Size(844, 390),
    );
    final ScrollableState scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final Finder backButton = find.ancestor(of: find.byTooltip('Back'), matching: find.byType(PrismIconButton));
    // In landscape (height 390), stageHeight = 480, threshold = 420. Offset 460 is past the stage.
    scroll.position.jumpTo(460);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<PrismIconButton>(backButton).onImage, isFalse);

    // Rotate to portrait (height 844): stageHeight = 609.52, threshold = 549.52. Offset 460 is now over the stage.
    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<PrismIconButton>(backButton).onImage, isTrue);
  });

  test('the checklist keeps its ticks and ends with an invitation to share', (tester) async {
    final HomeSetup setup = setupOf(
      's',
      setupDoc(
        launcher: '',
        icons: null,
        widgets: const <Map<String, dynamic>>[
          <String, dynamic>{'name': 'Clock', 'builtIn': true},
        ],
      ),
    );
    await pump(tester, SetupStepsPage(setupId: 's', setup: setup));
    expect(find.text('0 of 2 steps done. You can leave and come back.'), findsOneWidget);
    await tester.tap(find.byTooltip('Mark as done: Set the wallpaper'));
    await tester.pump();
    expect(getIt<SetupProgressStore>().unfinished?.name, 'Night Harvest');
    expect(SetupProgressStore(SettingsLocalDataSource(local)).doneOf('s'), <String>{'wallpaper:WALL1'});

    await tester.tap(find.widgetWithText(PrismButton, 'Done'));
    await tester.pump();
    expect(find.text("That's the look"), findsOneWidget);
    expect(find.text('Share your setup'), findsOneWidget);
    expect(getIt<SetupProgressStore>().unfinished, isNull);
  });

  test('sharing goes from a screenshot to a sent setup', (tester) async {
    final Uint8List png = (await tester.runAsync(_plainScreenshot))!;
    await pump(tester, ShareSetupPage(pickShot: () async => png));
    PrismButton button(String label) => tester.widget<PrismButton>(find.widgetWithText(PrismButton, label));
    expect(button('Next').onPressed, isNull, reason: 'a setup needs its Home Screen');

    await tester.runAsync(() async {
      await tester.tap(find.text('Home Screen'));
      for (int i = 0; i < 100 && find.byType(SetupShotView).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(find.byType(SetupShotView), findsOneWidget);
    // Both screens name their squares the same, so a screen reader needs to hear which screen it is on.
    expect(
      find.ancestor(
        of: find.byType(SetupShotView),
        matching: find.byWidgetPredicate(
          (Widget w) => w is Semantics && w.container && w.properties.label == 'Home Screen',
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text("What's in it?"), findsOneWidget);
    expect(find.text('Another wallpaper'), findsOneWidget);

    await tester.tap(find.text('Add a widget'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('KWGT'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.widgetWithText(PrismRow, 'KWGT'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(button('Send for review').onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'Evening Post');
    await tester.tap(find.widgetWithText(PrismChip, 'Soft'));
    await tester.pump();
    expect(button('Send for review').onPressed, isNotNull);
  });

  test('a rejected setup shows the reason and opens filled in', (tester) async {
    final _TestRouter router = await pump(tester, const Scaffold(body: MySetupsList()));
    repository.mine.add(<HomeSetup>[
      setupOf('r', setupDoc(name: 'Loud Monday', state: 'rejected', reason: 'Blur your calendar.')),
      setupOf('p', setupDoc(name: 'Evening Post', state: 'pending')),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Blur your calendar.'), findsOneWidget);
    expect(find.text('Withdraw'), findsOneWidget);
    await tester.tap(find.text('Fix it'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(router.opened, contains(ShareSetupRoute.name));
  });

  test('withdrawing asks first, then removes the setup', (tester) async {
    await pump(tester, const Scaffold(body: MySetupsList()));
    repository.mine.add(<HomeSetup>[setupOf('p', setupDoc(name: 'Evening Post', state: 'pending'))]);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Withdraw'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(repository.sent, isEmpty);
    await tester.tap(find.text('Withdraw').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(repository.sent.single.$1, 'withdrawHomeSetup');
  });

  test('SetupStepsPage does not celebrate completion when there are no steps for this phone', (tester) async {
    final HomeSetup iosOtherWall = setupOf(
      'ios-other',
      setupDoc(platform: 'ios', launcher: '', wallpaper: <String, dynamic>{'kind': 'other', 'label': 'My photo'}),
    );
    await pump(tester, SetupStepsPage(setupId: 'ios-other', setup: iosOtherWall));
    expect(find.text("That's the look"), findsNothing);
    expect(find.text('All steps are done.'), findsNothing);
  });

  test('ShareSetupPage fix flow asks before leaving after editing note or style', (tester) async {
    final HomeSetup rejected = setupOf('r', setupDoc(state: 'rejected', reason: 'Update style'));
    await pump(tester, ShareSetupPage(fix: rejected));
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(PrismChip, 'Soft'));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Leave without sending?'), findsOneWidget);
  });

  test('ShareSetupPage ignores a second tap while the photo picker is still open', (tester) async {
    final Completer<Uint8List?> picker = Completer<Uint8List?>();
    int calls = 0;
    await pump(
      tester,
      ShareSetupPage(
        pickShot: () {
          calls++;
          return picker.future;
        },
      ),
    );
    await tester.tap(find.byType(PrismCard).first);
    await tester.pump();
    await tester.tap(find.byType(PrismCard).first);
    await tester.tap(find.byType(PrismCard).last);
    await tester.pump();
    expect(calls, 1);
    picker.complete(null);
    await tester.pump();
  });

  test('ShareSetupPage does not submit a second time after a successful send', (tester) async {
    final HomeSetup rejected = setupOf('r', setupDoc(state: 'rejected', reason: 'Fix name'));
    await pump(tester, ShareSetupPage(fix: rejected));
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Send for review'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repository.sent, hasLength(1));

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final Finder send = find.widgetWithText(PrismButton, 'Send for review');
    if (send.evaluate().isNotEmpty) {
      expect(tester.widget<PrismButton>(send).onPressed, isNull);
    }
    expect(repository.sent, hasLength(1));
  });

  for (final (Size size, double text, Locale? locale) in <(Size, double, Locale?)>[
    (const Size(320, 568), 1, null),
    (const Size(320, 568), 2, null),
    (const Size(320, 568), 2, const Locale('de')),
    (const Size(360, 740), 2, null),
  ]) {
    test('nothing overflows at ${size.width.round()} points, ${text}x text (${locale?.languageCode ?? 'en'})', (
      tester,
    ) async {
      firestore.onQuery = (_) => rows(5);
      final HomeSetup setup = setupOf('s', setupDoc(name: 'A rather long name for one setup here'));
      for (final Widget page in <Widget>[
        const SetupsTabPage(),
        const SetupsExplorePage(),
        HomeSetupPage(setupId: 's', setup: setup),
        SetupStepsPage(setupId: 's', setup: setup),
        const ShareSetupPage(),
        ShareSetupPage(fix: setup),
      ]) {
        await pump(tester, page, size: size, text: text, locale: locale);
        expect(tester.takeException(), isNull, reason: '$page');
      }
    });
  }
}

/// A flat 720 x 1560 picture.
Future<Uint8List> _plainScreenshot() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xFF334455), ui.BlendMode.src);
  final ui.Image image = await recorder.endRecording().toImage(720, 1560);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}
