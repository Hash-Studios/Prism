import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

void main() {
  late FakeAppAnalytics analytics;
  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });
  tearDown(() {
    LowDataMode.enabled.value = false;
    AnalyticsRuntime.reset();
  });

  Widget tile(WallpaperImpressionSession session) => WallpaperImpression(
    itemId: 'wall',
    provider: 'prism',
    surface: AnalyticsSurfaceValue.homeWallpaperGrid,
    source: 'test',
    index: 0,
    session: session,
    child: const SizedBox(width: 100, height: 100),
  );

  testWidgets('requires dwell and deduplicates recycled tiles until request reset', (tester) async {
    WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'first');
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Align(alignment: Alignment.topLeft, child: tile(session)),
      ),
    );
    await show();
    await tester.pump(const Duration(milliseconds: 800));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await show();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));
    session = WallpaperImpressionSession(requestId: 'refreshed');
    await show();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>().last.requestId, 'refreshed');
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(2));
  });

  testWidgets('nested offscreen tiles wait for ancestor scroll and reset dwell in background', (tester) async {
    final ScrollController vertical = ScrollController();
    final WallpaperImpressionSession session = WallpaperImpressionSession();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: SingleChildScrollView(
          controller: vertical,
          child: Column(
            children: [
              const SizedBox(height: 700),
              SizedBox(
                height: 100,
                child: ListView(scrollDirection: Axis.horizontal, children: [tile(session)]),
              ),
              const SizedBox(height: 700),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    vertical.jumpTo(700);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 1));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 800));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));
    await tester.pumpWidget(const SizedBox());
    vertical.dispose();
  });

  testWidgets('less than half visible and covered routes do not count; returning starts fresh dwell', (tester) async {
    final ScrollController scroll = ScrollController(initialScrollOffset: 60);
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    final WallpaperImpressionSession session = WallpaperImpressionSession();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        navigatorKey: navigator,
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                Align(alignment: Alignment.topLeft, child: tile(session)),
                const SizedBox(height: 1000),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    scroll.jumpTo(40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pumpAndSettle();
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));
    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
  });

  testWidgets('suppresses wallpaper_impression analytics in LowDataMode while keeping onVisible', (tester) async {
    LowDataMode.enabled.value = true;
    int visibleCallbacks = 0;
    final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'low-data');

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Align(
          alignment: Alignment.topLeft,
          child: WallpaperImpression(
            itemId: 'wall-low-data',
            provider: 'prism',
            surface: AnalyticsSurfaceValue.homeWallpaperGrid,
            source: 'test',
            index: 0,
            session: session,
            onVisible: () => visibleCallbacks++,
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    expect(visibleCallbacks, 1);
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
  });

  testWidgets('deduplicates impressions per wall and surface across scroll-back and rebuilds', (tester) async {
    final ScrollController scroll = ScrollController();
    final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'surface-dedupe');

    Widget buildTree(AnalyticsSurfaceValue surface) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SingleChildScrollView(
        controller: scroll,
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.topLeft,
              child: WallpaperImpression(
                itemId: 'wall-1',
                provider: 'prism',
                surface: surface,
                source: 'test',
                index: 0,
                session: session,
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
            const SizedBox(height: 1500),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildTree(AnalyticsSurfaceValue.homeWallpaperGrid));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));

    // Scroll away and back: never re-emits the same wall+surface impression.
    scroll.jumpTo(1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));

    // Rebuilding with a different surface on the same wall records once for the new surface.
    await tester.pumpWidget(buildTree(AnalyticsSurfaceValue.searchWallpaperScreen));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(2));

    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
  });

  testWidgets('non-scroll layout shift moving tile offscreen and back resets continuous 1000 ms dwell', (tester) async {
    final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'layout-shift');
    final ValueNotifier<double> topInset = ValueNotifier<double>(0);
    addTearDown(topInset.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ValueListenableBuilder<double>(
          valueListenable: topInset,
          builder: (_, double inset, Widget? child) => OverflowBox(
            alignment: Alignment.topLeft,
            maxHeight: double.infinity,
            child: Column(
              children: <Widget>[
                SizedBox(height: inset),
                child!,
              ],
            ),
          ),
          child: tile(session),
        ),
      ),
    );
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Visible for 500 ms, then pushed offscreen by a layout change, then returned at 600 ms.
    await tester.pump(const Duration(milliseconds: 500));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);

    topInset.value = 1200;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    topInset.value = 0;
    await tester.pump();

    // At t = 1100 ms total (only 500 ms since returning onscreen), must NOT record yet.
    await tester.pump(const Duration(milliseconds: 500));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // After full 1000 ms of continuous visibility since returning, records once.
    await tester.pump(const Duration(milliseconds: 500));
    expect(analytics.events.whereType<WallpaperImpressionEvent>(), hasLength(1));
  });

  testWidgets('caps per-surface analytics impressions per session while keeping onVisible uncapped', (tester) async {
    final WallpaperImpressionSession session = WallpaperImpressionSession(requestId: 'capped', maxTrackedPerSurface: 2);
    final List<String> visibleIds = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < 3; i++)
              WallpaperImpression(
                itemId: 'home-$i',
                provider: 'prism',
                surface: AnalyticsSurfaceValue.homeWallpaperGrid,
                source: 'test',
                index: i,
                session: session,
                onVisible: () => visibleIds.add('home-$i'),
                child: const SizedBox(width: 80, height: 80),
              ),
            WallpaperImpression(
              itemId: 'search-0',
              provider: 'prism',
              surface: AnalyticsSurfaceValue.searchWallpaperScreen,
              source: 'test',
              index: 0,
              session: session,
              onVisible: () => visibleIds.add('search-0'),
              child: const SizedBox(width: 80, height: 80),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    expect(visibleIds, <String>['home-0', 'home-1', 'home-2', 'search-0']);
    final List<WallpaperImpressionEvent> tracked = analytics.events.whereType<WallpaperImpressionEvent>().toList();
    expect(tracked.where((e) => e.surface == AnalyticsSurfaceValue.homeWallpaperGrid.wireValue), hasLength(2));
    expect(tracked.where((e) => e.surface == AnalyticsSurfaceValue.searchWallpaperScreen.wireValue), hasLength(1));
  });
}
