import 'dart:async';

import 'package:Prism/core/analytics/analytics_event_normalizer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

typedef AnalyticsScreenViewCallback =
    Future<void> Function({required String screenName, String? screenClass, Map<String, Object?>? parameters});

/// Single shared screen and foreground dwell tracker used across the root navigator and all inherited nested
/// navigators (`AutoTabsRouter`, nested `AutoRouter` stacks) so there is always one dwell clock, one normalized
/// current screen name, and one lifecycle observer.
class AnalyticsScreenTracker {
  AnalyticsScreenTracker({
    required this.onScreenView,
    Future<void> Function(ScreenDwellEvent event)? onScreenDwell,
    void Function(String screenName)? onActiveScreenChanged,
    DateTime Function()? clock,
    this.minDwellMs = defaultMinDwellMs,
    bool observeLifecycle = true,
    bool notifyGlobalListeners = true,
    AnalyticsEventNormalizer normalizer = const AnalyticsEventNormalizer(),
  }) : _onScreenDwell = onScreenDwell,
       _onActiveScreenChanged = onActiveScreenChanged,
       _observeLifecycle = observeLifecycle,
       _notifyGlobalListeners = notifyGlobalListeners,
       _normalizer = normalizer {
    _dwellSession = LifecycleDwellSession(clock: clock, onLifecycle: onLifecycleChanged);
  }

  static const int defaultMinDwellMs = 100;

  /// First pages of nested tab navigators. Each one is its tab, so it takes the screen that the dashboard reports.
  static const Map<String, ({String screenName, String? screenClass})> _tabLandingScreens =
      <String, ({String screenName, String? screenClass})>{
        'SearchRoute': (screenName: 'dashboard_search', screenClass: 'DashboardPage'),
      };

  final AnalyticsScreenViewCallback onScreenView;
  final Future<void> Function(ScreenDwellEvent event)? _onScreenDwell;
  final void Function(String screenName)? _onActiveScreenChanged;
  final int minDwellMs;
  final bool _observeLifecycle;
  final bool _notifyGlobalListeners;
  final AnalyticsEventNormalizer _normalizer;

  late final LifecycleDwellSession _dwellSession;
  final Map<Route<dynamic>, ({String screenName, String? screenClass})> _syntheticScreens =
      <Route<dynamic>, ({String screenName, String? screenClass})>{};

  NavigatorState? _rootNavigator;
  Route<dynamic>? _nestedTopRoute;

  /// Set while the report of a tab with a nested page waits for the end of the frame.
  Object? _pendingTabReport;
  Route<dynamic>? _activeRootRoute;
  Route<dynamic>? _activeRoute;
  String? _currentScreenName;
  String? _currentScreenClass;
  bool _backgrounded = false;

  String? get currentScreenName => _currentScreenName;

  String? get currentScreenClass => _currentScreenClass;

  void handlePush(Route<dynamic> route) {
    _trackRoute(route, exitAction: ScreenExitActionValue.push);
  }

  void handleReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) {
      _syntheticScreens.remove(oldRoute);
    }
    _trackRoute(newRoute, exitAction: ScreenExitActionValue.replace);
  }

  void handlePop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _syntheticScreens.remove(route);
    _trackRoute(previousRoute, exitAction: ScreenExitActionValue.pop);
  }

  void handleRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _syntheticScreens.remove(route);
    if (identical(_activeRoute, route)) {
      _trackRoute(previousRoute, exitAction: ScreenExitActionValue.remove);
    }
  }

  /// Tracks a synthetic screen transition (for example, switching bottom-navigation tabs inside [AutoTabsRouter])
  /// through the same normalized screen view and active dwell pipeline as navigator routes.
  ///
  /// When [ownerRoute] is supplied, the synthetic screen is recorded for that route. If [ownerRoute] is not currently
  /// the active top route (for example, switching tabs while a pushed route is still on top before popping), the
  /// synthetic screen is stored for when [ownerRoute] returns to the top without interrupting the active route's dwell.
  void trackSyntheticScreen({
    required String screenName,
    String? screenClass,
    Route<dynamic>? ownerRoute,
    ScreenExitActionValue exitAction = ScreenExitActionValue.tabSwitch,
  }) {
    final String trimmed = screenName.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final ({String screenName, String? screenClass}) tab = (
      screenName: _normalizer.normalizeScreenName(trimmed),
      screenClass: _nonEmptyOrNull(screenClass),
    );

    final Route<dynamic>? targetRoute = ownerRoute ?? _activeRootRoute ?? _activeRoute;
    if (targetRoute != null) {
      _syntheticScreens[targetRoute] = tab;
    }

    if (ownerRoute != null && _activeRootRoute != null && !identical(_activeRootRoute, ownerRoute)) {
      return;
    }

    _pendingTabReport = null;
    if (_visibleTabScreen(tab) != tab) {
      _reportTabAfterFrame(tab, ownerRoute: ownerRoute, exitAction: exitAction);
      return;
    }
    _reportTab(tab, ownerRoute: ownerRoute, exitAction: exitAction);
  }

  /// Reports what [tab] shows at the end of the frame. A link or a tag search that opens the tab closes its nested page
  /// in the same frame, so that page is never on screen.
  void _reportTabAfterFrame(
    ({String screenName, String? screenClass}) tab, {
    required Route<dynamic>? ownerRoute,
    required ScreenExitActionValue exitAction,
  }) {
    final Object pending = _pendingTabReport = Object();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!identical(_pendingTabReport, pending)) return;
        _pendingTabReport = null;
        _reportTab(_visibleTabScreen(tab), ownerRoute: ownerRoute, exitAction: exitAction);
      })
      ..ensureVisualUpdate();
  }

  void _reportTab(
    ({String screenName, String? screenClass}) visible, {
    required Route<dynamic>? ownerRoute,
    required ScreenExitActionValue exitAction,
  }) {
    final (screenName: String normalizedName, screenClass: String? normalizedClass) = visible;
    if (_currentScreenName == normalizedName && _currentScreenClass == normalizedClass && _dwellSession.isRunning) {
      return;
    }
    if (_observeLifecycle) {
      _dwellSession.attach();
    }

    _emitDwellIfEligible(exitAction: exitAction, nextScreenName: normalizedName);

    if (ownerRoute != null) {
      _activeRoute = ownerRoute;
    }
    _currentScreenName = normalizedName;
    _currentScreenClass = normalizedClass;
    _startDwellIfForeground();

    _notifyScreenChanged(normalizedName);
    unawaited(onScreenView(screenName: normalizedName, screenClass: normalizedClass));
  }

  /// Pauses or finishes active dwell on app lifecycle transitions and resumes cleanly on foreground return.
  void onLifecycleChanged(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_currentScreenName == null) {
          return;
        }
        if (_backgrounded) {
          _backgrounded = false;
          _dwellSession.start();
        } else {
          _dwellSession.resume();
        }
      case AppLifecycleState.inactive:
        _dwellSession.pause();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (_backgrounded) {
          return;
        }
        _backgrounded = true;
        _emitDwellIfEligible(exitAction: ScreenExitActionValue.background, nextScreenName: null);
    }
  }

  void reset() {
    _dwellSession.detach();
    _dwellSession.reset();
    _syntheticScreens.clear();
    _rootNavigator = null;
    _nestedTopRoute = null;
    _pendingTabReport = null;
    _activeRootRoute = null;
    _activeRoute = null;
    _currentScreenName = null;
    _currentScreenClass = null;
    _backgrounded = false;
  }

  void dispose() {
    _dwellSession.dispose();
    _syntheticScreens.clear();
    _rootNavigator = null;
    _nestedTopRoute = null;
    _pendingTabReport = null;
    _activeRootRoute = null;
    _activeRoute = null;
    _currentScreenName = null;
    _currentScreenClass = null;
    _backgrounded = false;
  }

  void _trackRoute(Route<dynamic>? route, {required ScreenExitActionValue exitAction}) {
    if (route == null) {
      _pendingTabReport = null;
      _emitDwellIfEligible(exitAction: exitAction, nextScreenName: null);
      _activeRootRoute = null;
      _activeRoute = null;
      _currentScreenName = null;
      _currentScreenClass = null;
      _backgrounded = false;
      return;
    }

    final NavigatorState? navigator = route.navigator;
    if (navigator != null && _rootNavigator == null) {
      _rootNavigator = navigator;
    }
    final bool isRootRoute = navigator == null || identical(navigator, _rootNavigator);

    if (!isRootRoute) {
      _nestedTopRoute = route;
      if (_pendingTabReport != null) return;
    }

    if (identical(_activeRoute, route)) {
      if (isRootRoute) {
        _activeRootRoute = route;
      }
      return;
    }

    _pendingTabReport = null;
    final ({String screenName, String? screenClass})? tabLanding = isRootRoute
        ? null
        : _tabLandingScreens[route.settings.name];
    if (tabLanding != null && tabLanding.screenName == _currentScreenName) {
      _activeRoute = route;
      return;
    }
    final ({String screenName, String? screenClass})? tab = _syntheticScreens[route];
    if (isRootRoute && tab != null && _visibleTabScreen(tab) != tab) {
      _activeRootRoute = route;
      _activeRoute = route;
      _reportTabAfterFrame(tab, ownerRoute: route, exitAction: exitAction);
      return;
    }
    final ({String screenName, String? screenClass})? synthetic = tab ?? tabLanding;
    final String? rawName = synthetic?.screenName ?? _resolveRouteName(route);
    if (rawName == null) {
      return;
    }
    final String normalizedName = _normalizer.normalizeScreenName(rawName);
    final String? routeClass = synthetic?.screenClass ?? _nonEmptyOrNull(route.runtimeType.toString());

    if (_observeLifecycle) {
      _dwellSession.attach();
    }

    _emitDwellIfEligible(exitAction: exitAction, nextScreenName: normalizedName);

    if (isRootRoute) {
      _activeRootRoute = route;
    }
    _activeRoute = route;
    _currentScreenName = normalizedName;
    _currentScreenClass = routeClass;
    _startDwellIfForeground();

    if (!kReleaseMode) {
      final Stopwatch sw = Stopwatch()..start();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PerformanceProbe.emit(kind: 'route_first_frame', name: normalizedName, durationMs: sw.elapsedMilliseconds);
      });
    }

    _notifyScreenChanged(normalizedName);
    unawaited(onScreenView(screenName: normalizedName, screenClass: routeClass));
  }

  /// The page on top of [tab]'s nested navigator, or [tab] itself on its landing page. The nested stack stays while
  /// another tab or a root page covers it, and no route callback runs when it shows again.
  ({String screenName, String? screenClass}) _visibleTabScreen(({String screenName, String? screenClass}) tab) {
    final Route<dynamic>? nested = _nestedTopRoute;
    if (nested == null || !nested.isActive || _tabLandingScreens.containsKey(nested.settings.name)) return tab;
    if (!_tabLandingScreens.values.any((landing) => landing.screenName == tab.screenName)) return tab;
    final String? name = _resolveRouteName(nested);
    if (name == null) return tab;
    return (
      screenName: _normalizer.normalizeScreenName(name),
      screenClass: _nonEmptyOrNull(nested.runtimeType.toString()),
    );
  }

  void _startDwellIfForeground() {
    final AppLifecycleState? lifecycle = _currentLifecycleState();
    if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.detached) {
      _backgrounded = true;
      _dwellSession.reset();
      return;
    }
    _backgrounded = false;
    _dwellSession.start();
    if (lifecycle == AppLifecycleState.inactive) {
      _dwellSession.pause();
    }
  }

  AppLifecycleState? _currentLifecycleState() {
    try {
      return WidgetsBinding.instance.lifecycleState;
    } catch (_) {
      return null;
    }
  }

  void _emitDwellIfEligible({required ScreenExitActionValue exitAction, required String? nextScreenName}) {
    final String? leavingScreen = _currentScreenName;
    final String? leavingClass = _currentScreenClass;
    final int durationMs = _dwellSession.finish();
    if (leavingScreen == null || durationMs < minDwellMs) {
      return;
    }
    final ScreenDwellEvent event = ScreenDwellEvent(
      screenName: leavingScreen,
      screenClass: leavingClass,
      durationMs: durationMs,
      exitAction: exitAction,
      nextScreenName: nextScreenName,
    );
    final Future<void> Function(ScreenDwellEvent event) dispatch =
        _onScreenDwell ?? (ScreenDwellEvent dwell) => AnalyticsRuntime.instance.track(dwell);
    unawaited(dispatch(event));
  }

  void _notifyScreenChanged(String screenName) {
    _onActiveScreenChanged?.call(screenName);
    if (_notifyGlobalListeners) {
      AnalyticsRouteObserver._notifyGlobalListeners(screenName);
    }
  }

  String? _resolveRouteName(Route<dynamic>? route) {
    if (route == null) {
      return null;
    }

    final String? settingsName = route.settings.name?.trim();
    if (settingsName != null && settingsName.isNotEmpty) {
      return settingsName;
    }

    final String fallback = _sanitizeFallbackRouteName(route.runtimeType.toString());
    if (fallback.isEmpty) {
      return null;
    }
    return fallback;
  }

  String _sanitizeFallbackRouteName(String raw) {
    final int genericStart = raw.indexOf('<');
    final String withoutGenerics = genericStart >= 0 ? raw.substring(0, genericStart) : raw;
    final String stripped = withoutGenerics.replaceFirst(RegExp('^_+'), '').trim();
    return stripped.isEmpty ? raw.trim() : stripped;
  }

  String? _nonEmptyOrNull(String? value) {
    if (value == null) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Thin [NavigatorObserver] that forwards route transitions to an [AnalyticsScreenTracker].
///
/// Production builds use [AnalyticsRouteObserver.shared] backed by one shared [AnalyticsScreenTracker] so inherited
/// observers on nested `AutoTabsRouter` and `AutoRouter` stacks never steal focus or detach lifecycle hooks.
class AnalyticsRouteObserver extends NavigatorObserver {
  AnalyticsRouteObserver({
    required AnalyticsScreenViewCallback onScreenView,
    Future<void> Function(ScreenDwellEvent event)? onScreenDwell,
    void Function(String screenName)? onActiveScreenChanged,
    DateTime Function()? clock,
    int minDwellMs = AnalyticsScreenTracker.defaultMinDwellMs,
    bool observeLifecycle = true,
    bool registerAsActive = false,
  }) : _tracker = AnalyticsScreenTracker(
         onScreenView: onScreenView,
         onScreenDwell: onScreenDwell,
         onActiveScreenChanged: onActiveScreenChanged,
         clock: clock,
         minDwellMs: minDwellMs,
         observeLifecycle: observeLifecycle,
         notifyGlobalListeners: registerAsActive,
       ),
       _ownsTracker = true {
    if (registerAsActive) {
      _sharedTracker = _tracker;
    }
  }

  AnalyticsRouteObserver.shared(AnalyticsScreenTracker tracker) : _tracker = tracker, _ownsTracker = false;

  static const int defaultMinDwellMs = AnalyticsScreenTracker.defaultMinDwellMs;

  static AnalyticsScreenTracker? _sharedTracker;

  /// Listeners notified whenever the active screen changes (route push/pop/replace/remove or synthetic tab switch).
  static final List<void Function(String screenName)> screenViewListeners = <void Function(String screenName)>[];

  static AnalyticsScreenTracker get sharedTracker => _sharedTracker ??= AnalyticsScreenTracker(
    onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) =>
        AnalyticsRuntime.instance.logScreenView(
          screenName: screenName,
          screenClass: screenClass,
          parameters: parameters,
        ),
  );

  static String? get activeScreenName => _sharedTracker?.currentScreenName;

  static void resetSharedTracker() {
    _sharedTracker?.dispose();
    _sharedTracker = null;
  }

  /// Reports a synthetic screen change (such as a bottom-navigation tab switch) through the shared tracker.
  static void reportSyntheticScreen({
    required String screenName,
    String? screenClass,
    Route<dynamic>? ownerRoute,
    ScreenExitActionValue exitAction = ScreenExitActionValue.tabSwitch,
  }) {
    sharedTracker.trackSyntheticScreen(
      screenName: screenName,
      screenClass: screenClass,
      ownerRoute: ownerRoute,
      exitAction: exitAction,
    );
  }

  static void _notifyGlobalListeners(String screenName) {
    for (final void Function(String screenName) listener in List<void Function(String screenName)>.of(
      screenViewListeners,
    )) {
      try {
        listener(screenName);
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stackTrace, library: 'Prism analytics route observer'),
        );
      }
    }
  }

  final AnalyticsScreenTracker _tracker;
  final bool _ownsTracker;

  String? get currentScreenName => _tracker.currentScreenName;

  String? get currentScreenClass => _tracker.currentScreenClass;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker.handlePush(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _tracker.handleReplace(newRoute: newRoute, oldRoute: oldRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker.handlePop(route, previousRoute);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _tracker.handleRemove(route, previousRoute);
    super.didRemove(route, previousRoute);
  }

  void trackSyntheticScreen({
    required String screenName,
    String? screenClass,
    Route<dynamic>? ownerRoute,
    ScreenExitActionValue exitAction = ScreenExitActionValue.tabSwitch,
  }) {
    _tracker.trackSyntheticScreen(
      screenName: screenName,
      screenClass: screenClass,
      ownerRoute: ownerRoute,
      exitAction: exitAction,
    );
  }

  void onLifecycleChanged(AppLifecycleState state) {
    _tracker.onLifecycleChanged(state);
  }

  void dispose() {
    if (_ownsTracker) {
      if (identical(_sharedTracker, _tracker)) {
        _sharedTracker = null;
      }
      _tracker.dispose();
    }
  }
}
