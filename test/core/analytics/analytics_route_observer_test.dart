import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/widgets/prism_sheet/prism_sheet_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

void main() {
  testWidgets('emits normalized screen transitions once per route change', (WidgetTester tester) async {
    final List<String> screens = <String>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        screens.add(screenName);
      },
      observeLifecycle: false,
    );

    final MaterialPageRoute<void> homeRoute = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: '/home'),
    );
    final MaterialPageRoute<void> detailsRoute = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: '/details'),
    );

    observer.didPush(homeRoute, null);
    observer.didPush(detailsRoute, homeRoute);
    observer.didPop(detailsRoute, homeRoute);

    await tester.pump();

    expect(screens, <String>['home', 'details', 'home']);
  });

  testWidgets('counts distinct same-name routes while ignoring duplicate callbacks', (WidgetTester tester) async {
    final List<String> screens = <String>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        screens.add(screenName);
      },
      observeLifecycle: false,
    );

    final MaterialPageRoute<void> firstHome = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: '/home'),
    );
    final MaterialPageRoute<void> replacementHome = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: '/home'),
    );

    observer.didPush(firstHome, null);
    observer.didPush(firstHome, null);
    observer.didReplace(newRoute: replacementHome, oldRoute: firstHome);
    observer.didReplace(newRoute: replacementHome, oldRoute: firstHome);
    observer.didPop(replacementHome, firstHome);

    await tester.pump();

    expect(screens, <String>['home', 'home', 'home']);
  });

  testWidgets('falls back to normalized route type when route name is missing', (WidgetTester tester) async {
    final List<String> screens = <String>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        screens.add(screenName);
      },
      observeLifecycle: false,
    );

    final MaterialPageRoute<void> unnamedRoute = MaterialPageRoute<void>(builder: (_) => const SizedBox());

    observer.didPush(unnamedRoute, null);

    await tester.pump();

    expect(screens.single, 'material_page_route');
    expect(observer.currentScreenName, 'material_page_route');
  });

  testWidgets('runtime observers route events to the current analytics instance', (WidgetTester tester) async {
    addTearDown(AnalyticsRuntime.reset);
    AnalyticsRuntime.reset();
    final List<NavigatorObserver> observers = AnalyticsRuntime.buildNavigatorObservers();
    final AnalyticsRouteObserver observer = observers.single as AnalyticsRouteObserver;
    final _RecordingAnalytics firstRuntime = _RecordingAnalytics();
    AnalyticsRuntime.instance = firstRuntime;

    observer.didPush(
      MaterialPageRoute<void>(
        builder: (_) => const SizedBox(),
        settings: const RouteSettings(name: '/first'),
      ),
      null,
    );
    await tester.pump();

    final _RecordingAnalytics secondRuntime = _RecordingAnalytics();
    AnalyticsRuntime.instance = secondRuntime;
    observer.didPush(
      MaterialPageRoute<void>(
        builder: (_) => const SizedBox(),
        settings: const RouteSettings(name: '/second'),
      ),
      null,
    );
    await tester.pump();

    expect(firstRuntime.screenViews, <String>['first']);
    expect(secondRuntime.screenViews, <String>['second']);
  });

  testWidgets('tracks active screen dwell across push, replace, pop, remove, and filters short noise', (
    WidgetTester tester,
  ) async {
    DateTime now = DateTime.utc(2026, 12, 22, 10);
    final List<ScreenDwellEvent> dwells = <ScreenDwellEvent>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {},
      onScreenDwell: (ScreenDwellEvent event) async => dwells.add(event),
      clock: () => now,
      observeLifecycle: false,
    );

    final MaterialPageRoute<void> splash = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'splash'),
    );
    final MaterialPageRoute<void> home = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'home'),
    );
    final MaterialPageRoute<void> detail = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'detail'),
    );
    final MaterialPageRoute<void> editor = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'editor'),
    );

    observer.didPush(splash, null);
    // 50ms redirect should be filtered out (< 100ms minDwellMs).
    now = now.add(const Duration(milliseconds: 50));
    observer.didReplace(newRoute: home, oldRoute: splash);
    expect(dwells, isEmpty);

    now = now.add(const Duration(seconds: 4));
    observer.didPush(detail, home);
    expect(dwells.length, 1);
    expect(dwells.last.screenName, 'home');
    expect(dwells.last.durationMs, 4000);
    expect(dwells.last.exitAction, ScreenExitActionValue.push);
    expect(dwells.last.nextScreenName, 'detail');

    now = now.add(const Duration(seconds: 2));
    observer.didPush(editor, detail);
    expect(dwells.length, 2);
    expect(dwells.last.screenName, 'detail');
    expect(dwells.last.durationMs, 2000);

    // Removing a non-active route under the top route does not disturb active editor dwell.
    observer.didRemove(detail, home);
    expect(dwells.length, 2);
    expect(observer.currentScreenName, 'editor');

    // Removing the active route emits remove dwell and restores previousRoute.
    now = now.add(const Duration(milliseconds: 1500));
    observer.didRemove(editor, home);
    expect(dwells.length, 3);
    expect(dwells.last.screenName, 'editor');
    expect(dwells.last.durationMs, 1500);
    expect(dwells.last.exitAction, ScreenExitActionValue.remove);
    expect(dwells.last.nextScreenName, 'home');
    expect(observer.currentScreenName, 'home');

    // Popping home to null emits pop dwell with null nextScreenName.
    now = now.add(const Duration(milliseconds: 500));
    observer.didPop(home, null);
    expect(dwells.length, 4);
    expect(dwells.last.screenName, 'home');
    expect(dwells.last.durationMs, 500);
    expect(dwells.last.exitAction, ScreenExitActionValue.pop);
    expect(dwells.last.nextScreenName, isNull);
    expect(observer.currentScreenName, isNull);
  });

  testWidgets('excludes inactive and background time and emits background dwell once', (WidgetTester tester) async {
    DateTime now = DateTime.utc(2026, 12, 22, 10);
    final List<ScreenDwellEvent> dwells = <ScreenDwellEvent>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {},
      onScreenDwell: (ScreenDwellEvent event) async => dwells.add(event),
      clock: () => now,
      observeLifecycle: false,
    );

    final MaterialPageRoute<void> home = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'home'),
    );
    final MaterialPageRoute<void> details = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'details'),
    );

    observer.didPush(home, null);
    now = now.add(const Duration(seconds: 3));

    // Brief inactive overlay (5s) should be excluded without emitting.
    observer.onLifecycleChanged(AppLifecycleState.inactive);
    now = now.add(const Duration(seconds: 5));
    observer.onLifecycleChanged(AppLifecycleState.resumed);
    expect(dwells, isEmpty);

    now = now.add(const Duration(seconds: 2));
    // hidden + paused back-to-back should emit background dwell exactly once for 3s + 2s = 5000ms.
    observer.onLifecycleChanged(AppLifecycleState.hidden);
    observer.onLifecycleChanged(AppLifecycleState.paused);
    expect(dwells.length, 1);
    expect(dwells.single.screenName, 'home');
    expect(dwells.single.durationMs, 5000);
    expect(dwells.single.exitAction, ScreenExitActionValue.background);
    expect(dwells.single.nextScreenName, isNull);

    // 10 minutes in background must not accumulate.
    now = now.add(const Duration(minutes: 10));
    observer.onLifecycleChanged(AppLifecycleState.resumed);
    now = now.add(const Duration(seconds: 4));
    observer.didPush(details, home);

    expect(dwells.length, 2);
    expect(dwells.last.screenName, 'home');
    expect(dwells.last.durationMs, 4000);
    expect(dwells.last.exitAction, ScreenExitActionValue.push);
    expect(dwells.last.nextScreenName, 'details');
  });

  testWidgets('shared tracker keeps exact screen_view/screen_dwell parity across root and nested observers', (
    WidgetTester tester,
  ) async {
    DateTime now = DateTime.utc(2026, 12, 22, 10);
    final List<String> views = <String>[];
    final List<ScreenDwellEvent> dwells = <ScreenDwellEvent>[];
    final AnalyticsScreenTracker shared = AnalyticsScreenTracker(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        views.add(screenName);
      },
      onScreenDwell: (ScreenDwellEvent event) async => dwells.add(event),
      clock: () => now,
      observeLifecycle: false,
      notifyGlobalListeners: false,
    );
    addTearDown(shared.dispose);

    // Root observer + inherited nested navigator observer share ONE tracker (simulating AutoTabsRouter + AutoRouter).
    final AnalyticsRouteObserver rootObserver = AnalyticsRouteObserver.shared(shared);
    final AnalyticsRouteObserver nestedObserver = AnalyticsRouteObserver.shared(shared);

    final MaterialPageRoute<void> dashboard = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'DashboardRoute'),
    );
    final MaterialPageRoute<void> detail = MaterialPageRoute<void>(
      builder: (_) => const SizedBox(),
      settings: const RouteSettings(name: 'WallpaperDetailRoute'),
    );

    rootObserver.didPush(dashboard, null);
    shared.trackSyntheticScreen(screenName: 'dashboard_home', screenClass: 'DashboardPage', ownerRoute: dashboard);

    now = now.add(const Duration(seconds: 6));
    shared.trackSyntheticScreen(screenName: 'dashboard_search', screenClass: 'DashboardPage', ownerRoute: dashboard);

    expect(dwells.length, 1);
    expect(dwells.last.screenName, 'dashboard_home');
    expect(dwells.last.durationMs, 6000);
    expect(dwells.last.exitAction, ScreenExitActionValue.tabSwitch);
    expect(dwells.last.nextScreenName, 'dashboard_search');

    // Push detail on root navigator while nested observer exists.
    now = now.add(const Duration(seconds: 3));
    rootObserver.didPush(detail, dashboard);
    expect(dwells.length, 2);
    expect(dwells.last.screenName, 'dashboard_search');
    expect(dwells.last.durationMs, 3000);
    expect(dwells.last.exitAction, ScreenExitActionValue.push);
    expect(dwells.last.nextScreenName, 'wallpaper_detail_route');

    // Programmatic tab switch on DashboardRoute while detail is still on top stores the tab on dashboard without
    // interrupting detail dwell.
    now = now.add(const Duration(seconds: 2));
    shared.trackSyntheticScreen(screenName: 'dashboard_rewards', screenClass: 'DashboardPage', ownerRoute: dashboard);
    expect(shared.currentScreenName, 'wallpaper_detail_route');
    expect(dwells.length, 2);

    // Popping detail emits normalized wallpaper_detail_route dwell and restores dashboard_rewards!
    now = now.add(const Duration(seconds: 3));
    rootObserver.didPop(detail, dashboard);
    expect(dwells.length, 3);
    expect(dwells.last.screenName, 'wallpaper_detail_route');
    expect(dwells.last.durationMs, 5000);
    expect(dwells.last.exitAction, ScreenExitActionValue.pop);
    expect(dwells.last.nextScreenName, 'dashboard_rewards');
    expect(shared.currentScreenName, 'dashboard_rewards');
    expect(nestedObserver.currentScreenName, 'dashboard_rewards');

    // Every screen_view and screen_dwell uses identical normalized snake_case names.
    expect(views, <String>[
      'dashboard_route',
      'dashboard_home',
      'dashboard_search',
      'wallpaper_detail_route',
      'dashboard_rewards',
    ]);
    for (final ScreenDwellEvent dwell in dwells) {
      expect(views, contains(dwell.screenName));
      if (dwell.nextScreenName != null) {
        expect(views, contains(dwell.nextScreenName));
      }
    }
  });

  testWidgets('showPrismSheet forwards routeName and uses constant unnamed_sheet fallback', (
    WidgetTester tester,
  ) async {
    final List<String> screens = <String>[];
    final AnalyticsRouteObserver observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        screens.add(screenName);
      },
      observeLifecycle: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: <NavigatorObserver>[observer],
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Column(
              children: <Widget>[
                ElevatedButton(
                  onPressed: () => showPrismSheet<void>(
                    context,
                    routeName: 'share_sheet',
                    builder: (_) => const SizedBox(height: 80),
                  ),
                  child: const Text('named'),
                ),
                ElevatedButton(
                  onPressed: () => showPrismSheet<void>(context, builder: (_) => const SizedBox(height: 80)),
                  child: const Text('unnamed'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('named'));
    await tester.pumpAndSettle();
    expect(screens.last, 'share_sheet');

    Navigator.of(tester.element(find.text('named'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('unnamed'));
    await tester.pumpAndSettle();
    expect(screens.last, 'unnamed_sheet');
  });

  testWidgets('nested Navigator pushes (like SearchTabPage AutoRouter) do not break Dashboard tab switching', (
    WidgetTester tester,
  ) async {
    DateTime now = DateTime.utc(2026, 12, 22, 10);
    final List<String> views = <String>[];
    final List<ScreenDwellEvent> dwells = <ScreenDwellEvent>[];
    final AnalyticsScreenTracker shared = AnalyticsScreenTracker(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        views.add(screenName);
      },
      onScreenDwell: (ScreenDwellEvent event) async => dwells.add(event),
      clock: () => now,
      observeLifecycle: false,
      notifyGlobalListeners: false,
    );
    addTearDown(shared.dispose);

    final GlobalKey<NavigatorState> rootNavKey = GlobalKey<NavigatorState>();
    final GlobalKey<NavigatorState> nestedNavKey = GlobalKey<NavigatorState>();
    Route<dynamic>? dashboardRoute;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: rootNavKey,
        navigatorObservers: <NavigatorObserver>[AnalyticsRouteObserver.shared(shared)],
        onGenerateRoute: (RouteSettings settings) {
          if (settings.name == '/detail') {
            return MaterialPageRoute<void>(
              settings: const RouteSettings(name: 'WallpaperDetailRoute'),
              builder: (_) => const SizedBox(),
            );
          }
          return MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'DashboardRoute'),
            builder: (BuildContext context) {
              dashboardRoute = ModalRoute.of(context);
              return Navigator(
                key: nestedNavKey,
                observers: <NavigatorObserver>[AnalyticsRouteObserver.shared(shared)],
                onGenerateRoute: (RouteSettings nestedSettings) {
                  if (nestedSettings.name == '/users') {
                    return MaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'UserSearchRoute'),
                      builder: (_) => const SizedBox(),
                    );
                  }
                  return MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'SearchRoute'),
                    builder: (_) => const SizedBox(),
                  );
                },
              );
            },
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    // Nested SearchRoute pushed on startup inside DashboardRoute is the Search tab itself.
    expect(shared.currentScreenName, 'dashboard_search');

    // Push UserSearchRoute inside nested Search navigator.
    now = now.add(const Duration(seconds: 2));
    nestedNavKey.currentState!.pushNamed('/users');
    await tester.pumpAndSettle();
    expect(shared.currentScreenName, 'user_search_route');

    // Switch bottom tab to Home passing ownerRoute: dashboardRoute -> MUST NOT be suppressed!
    now = now.add(const Duration(seconds: 3));
    shared.trackSyntheticScreen(screenName: 'dashboard_home', screenClass: 'DashboardPage', ownerRoute: dashboardRoute);
    expect(shared.currentScreenName, 'dashboard_home');
    expect(dwells.last.screenName, 'user_search_route');
    expect(dwells.last.durationMs, 3000);
    expect(dwells.last.exitAction, ScreenExitActionValue.tabSwitch);
    expect(dwells.last.nextScreenName, 'dashboard_home');

    // Push root WallpaperDetailRoute -> dashboard_home dwell emitted.
    now = now.add(const Duration(seconds: 4));
    rootNavKey.currentState!.pushNamed('/detail');
    await tester.pumpAndSettle();
    expect(shared.currentScreenName, 'wallpaper_detail_route');
    expect(dwells.last.screenName, 'dashboard_home');
    expect(dwells.last.durationMs, 4000);

    // Tab switch while root detail route is on top IS suppressed, stored for pop restoration.
    now = now.add(const Duration(seconds: 2));
    shared.trackSyntheticScreen(
      screenName: 'dashboard_rewards',
      screenClass: 'DashboardPage',
      ownerRoute: dashboardRoute,
    );
    expect(shared.currentScreenName, 'wallpaper_detail_route');

    // Popping root detail restores dashboard_rewards!
    now = now.add(const Duration(seconds: 3));
    rootNavKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(shared.currentScreenName, 'dashboard_rewards');
    expect(dwells.last.screenName, 'wallpaper_detail_route');
    expect(dwells.last.durationMs, 5000);
    expect(dwells.last.nextScreenName, 'dashboard_rewards');
    expect(
      views,
      containsAllInOrder(<String>[
        'dashboard_search',
        'user_search_route',
        'dashboard_home',
        'wallpaper_detail_route',
        'dashboard_rewards',
      ]),
    );
  });

  testWidgets('resetting shared tracker on in-process app restart restores root navigator tab tracking', (
    WidgetTester tester,
  ) async {
    DateTime now = DateTime.utc(2026, 12, 22, 10);
    final List<String> views = <String>[];
    final List<ScreenDwellEvent> dwells = <ScreenDwellEvent>[];
    final AnalyticsScreenTracker shared = AnalyticsScreenTracker(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {
        views.add(screenName);
      },
      onScreenDwell: (ScreenDwellEvent event) async => dwells.add(event),
      clock: () => now,
      observeLifecycle: false,
      notifyGlobalListeners: false,
    );
    addTearDown(shared.dispose);

    Route<dynamic>? secondDashboardRoute;
    Widget buildApp({required Key key, required bool captureSecondDashboard}) {
      return MaterialApp(
        key: key,
        navigatorObservers: <NavigatorObserver>[AnalyticsRouteObserver.shared(shared)],
        onGenerateRoute: (RouteSettings settings) => MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'DashboardRoute'),
          builder: (BuildContext context) {
            if (captureSecondDashboard) {
              secondDashboardRoute = ModalRoute.of(context);
            }
            return const SizedBox();
          },
        ),
      );
    }

    // First root navigator (pre-restart).
    await tester.pumpWidget(buildApp(key: const ValueKey<String>('first'), captureSecondDashboard: false));
    await tester.pumpAndSettle();
    expect(shared.currentScreenName, 'dashboard_route');

    // Simulate RestartWidget.restartApp: _MyAppState.initState resets sharedTracker before new root navigator mounts.
    shared.reset();
    await tester.pumpWidget(buildApp(key: const ValueKey<String>('second'), captureSecondDashboard: true));
    await tester.pumpAndSettle();
    expect(secondDashboardRoute, isNotNull);

    shared.trackSyntheticScreen(
      screenName: 'dashboard_home',
      screenClass: 'DashboardPage',
      ownerRoute: secondDashboardRoute,
    );
    now = now.add(const Duration(seconds: 3));
    shared.trackSyntheticScreen(
      screenName: 'dashboard_collection',
      screenClass: 'DashboardPage',
      ownerRoute: secondDashboardRoute,
    );

    expect(shared.currentScreenName, 'dashboard_collection');
    expect(dwells.last.screenName, 'dashboard_home');
    expect(dwells.last.durationMs, 3000);
    expect(dwells.last.exitAction, ScreenExitActionValue.tabSwitch);
    expect(dwells.last.nextScreenName, 'dashboard_collection');
  });
}

class _RecordingAnalytics extends FakeAppAnalytics {
  final List<String> screenViews = <String>[];

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object?>? parameters,
  }) async {
    screenViews.add(screenName);
  }
}
