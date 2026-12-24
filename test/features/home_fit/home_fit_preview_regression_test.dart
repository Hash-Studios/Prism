import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/home_fit/views/home_fit_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/a11y_guidelines.dart';
import '../../support/fake_app_analytics.dart';
import 'home_fit_fixtures.dart';

/// A scorer whose answers the test releases by hand.
class _HandScorer extends WallFitScorer {
  final List<(String, HomeScreenMask, Completer<int?>)> calls = <(String, HomeScreenMask, Completer<int?>)>[];

  @override
  Future<int?> scoreOf(String url, HomeScreenMask mask) {
    final Completer<int?> done = Completer<int?>();
    calls.add((url, mask, done));
    return done.future;
  }
}

Widget _badge(String url, HomeScreenMask mask, WallFitScorer scorer) => a11yApp(
  Scaffold(
    body: Center(
      child: HomeFitBadge(thumbnailUrl: url, mask: mask, scorer: scorer),
    ),
  ),
);

void main() {
  late FakeAppAnalytics events;
  late HomeScreenMask mask;

  setUp(() {
    HomeFit.debugOverride = true;
    events = FakeAppAnalytics();
    AnalyticsRuntime.instance = events;
    mask = homeFixtures().first.expected;
  });

  tearDown(() {
    HomeFit.debugOverride = null;
    AnalyticsRuntime.reset();
  });

  testWidgets('a score for a wall the user already left is not reported as shown', (tester) async {
    final _HandScorer scorer = _HandScorer();
    await tester.pumpWidget(_badge('a', mask, scorer));
    await tester.pumpWidget(_badge('b', mask, scorer));
    expect(scorer.calls.map((c) => c.$1), <String>['a', 'b']);
    scorer.calls[1].$3.complete(90);
    scorer.calls[0].$3.complete(10);
    await tester.pump();
    await tester.pump();
    final List<HomeFitBadgeShownEvent> shown = events.events.whereType<HomeFitBadgeShownEvent>().toList();
    expect(shown, hasLength(1));
    expect(shown.single.scoreBucket, 80);
    expect(find.textContaining('90'), findsOneWidget);
  });

  testWidgets('a pending score never shows the previous wall badge', (tester) async {
    final scorer = _HandScorer();
    await tester.pumpWidget(_badge('a', mask, scorer));
    scorer.calls.single.$3.complete(90);
    await tester.pump();
    await tester.pump();
    expect(find.text('90% fit'), findsOneWidget);
    await tester.pumpWidget(_badge('b', mask, scorer));
    expect(find.text('90% fit'), findsNothing);
  });

  testWidgets('a score that arrives after the page closed is not reported', (tester) async {
    final _HandScorer scorer = _HandScorer();
    await tester.pumpWidget(_badge('a', mask, scorer));
    await tester.pumpWidget(const SizedBox());
    scorer.calls.single.$3.complete(90);
    await tester.pump();
    expect(events.events.whereType<HomeFitBadgeShownEvent>(), isEmpty);
  });

  testWidgets('a new mask scores the wall again', (tester) async {
    final _HandScorer scorer = _HandScorer();
    final HomeScreenMask edited = mask.withCell(12, HomeCell.icon);
    await tester.pumpWidget(_badge('a', mask, scorer));
    await tester.pumpWidget(_badge('a', edited, scorer));
    expect(scorer.calls, hasLength(2));
    expect(scorer.calls.last.$2, edited);
  });

  test('widget cells far apart are separate blocks, touching ones are one', () {
    final HomeScreenMask base = homeFixtures().first.expected;
    HomeScreenMask withWidgets(Iterable<int> cells) => HomeScreenMask(base.layout, <HomeCell>[
      for (int i = 0; i < base.layout.cellCount; i++)
        if (cells.contains(i)) HomeCell.widget else HomeCell.empty,
    ]);
    // Cols 0 and 3 of row 0: apart. Cells 0, 1, 4: touching.
    final List<Rect> apart = homeFitWidgetBlocks(withWidgets(<int>[0, 3]), 2);
    expect(apart, hasLength(2));
    expect(apart[0].overlaps(apart[1]), isFalse);
    final List<Rect> together = homeFitWidgetBlocks(withWidgets(<int>[0, 1, 4]), 2);
    expect(together, hasLength(1));
    expect(homeFitWidgetBlocks(withWidgets(<int>[]), 2), isEmpty);
  });
}
