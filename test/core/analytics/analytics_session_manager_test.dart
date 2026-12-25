import 'dart:async';

import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

void main() {
  late FakeAppAnalytics analytics;
  late SettingsLocalDataSource settings;
  late DateTime now;
  late int idCounter;

  AnalyticsSessionManager createManager({
    String? Function()? currentScreenName,
    Duration idleTimeout = AnalyticsSessionManager.defaultIdleTimeout,
  }) {
    return AnalyticsSessionManager(
      analytics: () => analytics,
      settings: () => settings,
      currentScreenName: currentScreenName,
      clock: () => now,
      idGenerator: () => 'sess_${++idCounter}',
      lifecycleStateProvider: () => AppLifecycleState.resumed,
      idleTimeout: idleTimeout,
    );
  }

  setUp(() {
    analytics = FakeAppAnalytics();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    now = DateTime.utc(2026, 12, 22, 10);
    idCounter = 0;
  });

  test('deferred cold start captures late entry_source and ignores foreground sources without leaking', () async {
    final AnalyticsSessionManager firstLaunch = createManager();
    // Matches production order: prepareColdSession before runApp, push arrives in initState, then emitColdSessionStart.
    firstLaunch.prepareColdSession(scheduleFallbackEmit: false);
    now = now.add(const Duration(milliseconds: 300));
    firstLaunch.setEntrySource(SessionEntrySourceValue.push);
    firstLaunch.emitColdSessionStart();
    // Second emit is a no-op.
    firstLaunch.emitColdSessionStart();
    await pumpEventQueue();

    final AppSessionStartEvent firstStart = analytics.events.whereType<AppSessionStartEvent>().single;
    expect(firstStart.launchType, SessionLaunchTypeValue.cold);
    expect(firstStart.entrySource, SessionEntrySourceValue.push);
    expect(firstStart.sessionNumber, 1);
    expect(firstStart.daysSinceInstall, 0);
    expect(firstStart.daysSinceLastSession, isNull);

    // Foreground deep link must NOT leak into a later idle-rotated session.
    firstLaunch.setEntrySource(SessionEntrySourceValue.deepLink);
    firstLaunch.onLifecycleChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 45));
    firstLaunch.onLifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();

    final AppSessionStartEvent rotatedStart = analytics.events.whereType<AppSessionStartEvent>().last;
    expect(rotatedStart.launchType, SessionLaunchTypeValue.resumeRotated);
    expect(rotatedStart.entrySource, SessionEntrySourceValue.launcher);

    // 5 days later, second cold start.
    now = now.add(const Duration(days: 5));
    final AnalyticsSessionManager secondLaunch = createManager();
    secondLaunch.startColdSession();
    await pumpEventQueue();

    final AppSessionStartEvent secondStart = analytics.events.whereType<AppSessionStartEvent>().last;
    expect(secondStart.launchType, SessionLaunchTypeValue.cold);
    expect(secondStart.entrySource, SessionEntrySourceValue.launcher);
    expect(secondStart.sessionNumber, 3);
    expect(secondStart.daysSinceInstall, 5);
    expect(secondStart.daysSinceLastSession, 5);
    expect(secondLaunch.daysSinceLastSession, 5);
  });

  test('emits app_session_end with end_sequence, segment_duration_ms, and accurate bounce rule', () async {
    String? activeScreen = 'dashboard_home';
    final AnalyticsSessionManager manager = createManager(currentScreenName: () => activeScreen);
    manager.startColdSession();

    // Short session with a feed impression (500ms home auto-impression) MUST still count as bounce!
    now = now.add(const Duration(seconds: 4));
    manager.recordScreenView('dashboard_home');
    manager.onTracked(
      const WallpaperImpressionEvent(
        itemId: 'w1',
        provider: 'prism',
        surface: 'home',
        requestId: 'r1',
        index: 0,
        source: 'home',
      ),
    );

    // hidden + paused back-to-back must only emit ONE app_session_end.
    manager.onLifecycleChanged(AppLifecycleState.hidden);
    manager.onLifecycleChanged(AppLifecycleState.paused);
    await pumpEventQueue();

    final List<AppSessionEndEvent> ends = analytics.events.whereType<AppSessionEndEvent>().toList();
    expect(ends.length, 1);
    expect(ends.single.durationMs, 4000);
    expect(ends.single.segmentDurationMs, 4000);
    expect(ends.single.endSequence, 1);
    expect(ends.single.screensViewed, 1);
    expect(ends.single.wallpapersViewed, 0);
    expect(ends.single.wallpapersUsed, 0);
    expect(ends.single.searchesCount, 0);
    expect(ends.single.aiGenerationsCount, 0);
    expect(ends.single.hadError, isFalse);
    expect(ends.single.isBounce, isTrue);
    expect(ends.single.exitScreen, 'dashboard_home');
    expect(ends.single.exitReason, SessionExitReasonValue.background);

    // Resume after 10 minutes (< 30 min idle timeout): same session ID, no new app_session_start!
    final String sessionIdBefore = manager.currentSessionId;
    now = now.add(const Duration(minutes: 10));
    manager.onLifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();

    expect(manager.currentSessionId, sessionIdBefore);
    expect(analytics.events.whereType<AppSessionStartEvent>().length, 1);

    // Engage in the resumed session by opening wallpaper detail + applying/downloading/searching.
    now = now.add(const Duration(seconds: 3));
    activeScreen = 'wallpaper_detail_route';
    manager.recordScreenView('wallpaper_detail_route');
    manager.onTracked(const SetWallEvent(wallpaperTarget: WallpaperTarget.home, result: BinaryResultValue.failure));
    manager.onTracked(const SetWallEvent(wallpaperTarget: WallpaperTarget.home, result: BinaryResultValue.success));
    manager.onTracked(const SetWallPairEvent(homeSource: 'detail', lockSource: 'detail', result: 'success'));
    manager.onTracked(const DownloadWallpaperEvent(link: 'https://example.com/wall.png'));
    manager.onTracked(
      const SearchSubmittedEvent(
        provider: SearchProviderValue.prism,
        queryLength: 4,
        queryWordCount: 1,
        sourceContext: 'search',
        fromSuggestion: false,
      ),
    );
    manager.onTracked(const AiGenerateStartedEvent(style: 'minimal', quality: 'hd', mode: AiChargeMode.proIncluded));
    manager.onTracked(const AppErrorEvent(errorSource: 'test'));

    manager.onLifecycleChanged(AppLifecycleState.detached);
    await pumpEventQueue();

    final AppSessionEndEvent secondEnd = analytics.events.whereType<AppSessionEndEvent>().last;
    expect(secondEnd.durationMs, 7000);
    expect(secondEnd.segmentDurationMs, 3000);
    expect(secondEnd.endSequence, 2);
    expect(secondEnd.screensViewed, 2);
    expect(secondEnd.wallpapersViewed, 1);
    expect(secondEnd.wallpapersUsed, 3);
    expect(secondEnd.searchesCount, 1);
    expect(secondEnd.aiGenerationsCount, 1);
    expect(secondEnd.hadError, isTrue);
    expect(secondEnd.isBounce, isFalse);
    expect(secondEnd.exitScreen, 'wallpaper_detail_route');
    expect(secondEnd.exitReason, SessionExitReasonValue.detached);
  });

  test(
    'rotates session ID, keeps AppSessionTracker separate, starts screensViewed at 1 when visible, and emits resume_rotated',
    () async {
      final AnalyticsSessionManager manager = createManager();
      manager.startColdSession();
      final String initialSessionId = manager.currentSessionId;

      now = now.add(const Duration(seconds: 20));
      manager.recordScreenView('dashboard_home');
      manager.onTracked(const DownloadWallpaperEvent(link: 'https://example.com/w.png'));
      manager.onLifecycleChanged(AppLifecycleState.paused);
      await pumpEventQueue();

      // Backgrounded for 31 minutes >= 30 minute idle timeout, returning via deep link right before resume.
      now = now.add(const Duration(minutes: 31));
      manager.setEntrySource(SessionEntrySourceValue.deepLink);
      manager.onLifecycleChanged(AppLifecycleState.resumed);
      await pumpEventQueue();

      expect(manager.currentSessionId, isNot(initialSessionId));
      expect(manager.sessionNumber, 2);
      expect(settings.get<int>(AnalyticsSessionManager.sessionCountKey, defaultValue: 0), 2);
      // AppSessionTracker's own process-launch counter is untouched.
      expect(settings.get<int>(AppSessionTracker.sessionCountKey, defaultValue: 0), 0);
      expect(manager.screensViewed, 1);
      expect(manager.wallpapersUsed, 0);

      final List<AppSessionStartEvent> starts = analytics.events.whereType<AppSessionStartEvent>().toList();
      expect(starts.length, 2);
      expect(starts.last.launchType, SessionLaunchTypeValue.resumeRotated);
      expect(starts.last.entrySource, SessionEntrySourceValue.deepLink);
      expect(starts.last.sessionNumber, 2);
      expect(starts.last.daysSinceInstall, 0);
      expect(starts.last.daysSinceLastSession, 0);
    },
  );

  test('attach and detach wire runtime trackListeners and route observer screenViewListeners', () async {
    final AnalyticsSessionManager manager = createManager()..attach();
    addTearDown(manager.detach);

    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);

    manager.startColdSession();
    AnalyticsRouteObserver.reportSyntheticScreen(screenName: 'dashboard_search', screenClass: 'DashboardPage');
    await AnalyticsRuntime.instance.track(
      const SearchSubmittedEvent(
        provider: SearchProviderValue.auto,
        queryLength: 5,
        queryWordCount: 1,
        sourceContext: 'search',
        fromSuggestion: false,
      ),
    );

    expect(manager.screensViewed, 1);
    expect(manager.searchesCount, 1);
    expect(manager.currentScreenName, 'dashboard_search');

    manager.detach();
    await AnalyticsRuntime.instance.track(
      const SearchSubmittedEvent(
        provider: SearchProviderValue.auto,
        queryLength: 3,
        queryWordCount: 1,
        sourceContext: 'search',
        fromSuggestion: false,
      ),
    );
    expect(manager.searchesCount, 1);
  });

  testWidgets('cold start from FCM routeInitialMessage post-frame callback captures push entry_source', (
    WidgetTester tester,
  ) async {
    final AnalyticsSessionManager manager = createManager();
    manager.prepareColdSession(scheduleFallbackEmit: false);

    // Mirror exact production order: routeInitialMessage schedules onPushTap in post-frame, then whenComplete
    // schedules emitColdSessionStart in post-frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      manager.setEntrySource(SessionEntrySourceValue.push);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      manager.emitColdSessionStart();
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    final AppSessionStartEvent start = analytics.events.whereType<AppSessionStartEvent>().single;
    expect(start.launchType, SessionLaunchTypeValue.cold);
    expect(start.entrySource, SessionEntrySourceValue.push);
  });

  test('process launched in background starts dwell clock on first resume within idle timeout', () async {
    final AnalyticsSessionManager manager = AnalyticsSessionManager(
      analytics: () => analytics,
      settings: () => settings,
      clock: () => now,
      idGenerator: () => 'sess_${++idCounter}',
      lifecycleStateProvider: () => AppLifecycleState.paused,
    );

    manager.prepareColdSession(scheduleFallbackEmit: false);
    expect(manager.isInBackground, isTrue);

    // 5 minutes later (< 30 min idle timeout), user opens the app for the first time.
    now = now.add(const Duration(minutes: 5));
    manager.onLifecycleChanged(AppLifecycleState.resumed);
    now = now.add(const Duration(seconds: 12));
    manager.onLifecycleChanged(AppLifecycleState.paused);
    await pumpEventQueue();

    final AppSessionEndEvent end = analytics.events.whereType<AppSessionEndEvent>().single;
    expect(end.durationMs, 12000);
    expect(end.isBounce, isFalse);
  });

  group('rotated start with resume intents', () {
    Future<(AnalyticsSessionManager, Completer<void>)> rotate(WidgetTester tester) async {
      final AnalyticsSessionManager manager = createManager()..startColdSession();
      manager.onLifecycleChanged(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 31));
      final Completer<void> intents = Completer<void>();
      manager.onLifecycleChanged(AppLifecycleState.resumed, resumeIntents: intents.future);
      return (manager, intents);
    }

    List<SessionEntrySourceValue> rotatedSources() => analytics.events
        .whereType<AppSessionStartEvent>()
        .where((AppSessionStartEvent event) => event.launchType == SessionLaunchTypeValue.resumeRotated)
        .map((AppSessionStartEvent event) => event.entrySource)
        .toList();

    testWidgets('a share read after resume stamps share_in', (WidgetTester tester) async {
      final (AnalyticsSessionManager manager, Completer<void> intents) = await rotate(tester);
      expect(rotatedSources(), isEmpty);
      manager.setEntrySource(SessionEntrySourceValue.shareIn);
      intents.complete();
      await tester.pump();
      expect(rotatedSources(), <SessionEntrySourceValue>[SessionEntrySourceValue.shareIn]);

      // Steady-state sources stay rejected, and the fallback timer does not emit again.
      manager.setEntrySource(SessionEntrySourceValue.push);
      await tester.pump(AnalyticsSessionManager.defaultRotatedStartEmitTimeout);
      expect(rotatedSources(), hasLength(1));
    });

    testWidgets('a source left over from the background does not skip the wait for the share', (tester) async {
      final AnalyticsSessionManager manager = createManager()..startColdSession();
      manager.onLifecycleChanged(AppLifecycleState.paused);
      manager.setEntrySource(SessionEntrySourceValue.shareIn);
      now = now.add(const Duration(minutes: 31));
      final Completer<void> intents = Completer<void>();
      manager.onLifecycleChanged(AppLifecycleState.resumed, resumeIntents: intents.future);
      expect(rotatedSources(), isEmpty);
      manager.setEntrySource(SessionEntrySourceValue.shareIn);
      intents.complete();
      await tester.pump();
      expect(rotatedSources(), <SessionEntrySourceValue>[SessionEntrySourceValue.shareIn]);
    });

    testWidgets('stuck intents fall back to launcher after the timeout', (WidgetTester tester) async {
      await rotate(tester);
      await tester.pump(AnalyticsSessionManager.defaultRotatedStartEmitTimeout);
      expect(rotatedSources(), <SessionEntrySourceValue>[SessionEntrySourceValue.launcher]);
    });

    testWidgets('backgrounding first emits the start before the end', (WidgetTester tester) async {
      final (AnalyticsSessionManager manager, _) = await rotate(tester);
      manager.onLifecycleChanged(AppLifecycleState.paused);
      expect(rotatedSources(), hasLength(1));
      expect(analytics.events.last, isA<AppSessionEndEvent>());
    });
  });

  test('previousSessionAt is when the user last left, after a cold start and after an idle resume', () {
    final AnalyticsSessionManager first = createManager()..prepareColdSession(scheduleFallbackEmit: false);
    expect(first.previousSessionAt, isNull);
    now = now.add(const Duration(minutes: 5));
    final DateTime left = now;
    first.onLifecycleChanged(AppLifecycleState.paused);
    now = now.add(const Duration(hours: 3));

    final AnalyticsSessionManager cold = createManager()..prepareColdSession(scheduleFallbackEmit: false);
    expect(cold.previousSessionAt, left);
    first.onLifecycleChanged(AppLifecycleState.resumed);
    expect(first.previousSessionAt, left);
  });
}
