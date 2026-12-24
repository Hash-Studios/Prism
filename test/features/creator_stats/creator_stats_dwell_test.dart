import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/creator_stats/views/pages/creator_stats_page.dart';
import 'package:Prism/features/session/biz/bloc/session_bloc.j.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';

class _MockSessionBloc extends MockBloc<SessionEvent, SessionState> implements SessionBloc {}

void main() {
  testWidgets('the overview does not count time under another page', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    final _MockSessionBloc session = _MockSessionBloc();
    when(() => session.state).thenReturn(SessionState.initial());
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    final Stopwatch total = Stopwatch()..start();
    await tester.pumpWidget(
      BlocProvider<SessionBloc>.value(
        value: session,
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CreatorStatsPage(),
        ),
      ),
    );
    await tester.pump();
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The tracker reads the real clock, so let real time pass while the page is covered.
    final Stopwatch covered = Stopwatch()..start();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    covered.stop();
    await tester.pumpWidget(const SizedBox.shrink());
    total.stop();

    final CreatorStatsActionEvent dwell = analytics.events.whereType<CreatorStatsActionEvent>().single;
    expect(dwell.action, 'dwell');
    expect(dwell.durationMs, lessThanOrEqualTo(total.elapsedMilliseconds - covered.elapsedMilliseconds));
  });
}
