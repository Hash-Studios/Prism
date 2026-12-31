import 'package:Prism/features/place/views/widgets/place_cooldown_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/a11y_guidelines.dart';
import 'package:prism_design/prism_design.dart';

void main() {
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 12, 14, 12);
  });

  Widget ring(DateTime? nextAt, {Duration cooldown = const Duration(minutes: 3)}) => a11yApp(
    Scaffold(
      body: Center(
        child: PlaceCooldownRing(nextAt: nextAt, cooldown: cooldown, clock: () => now),
      ),
    ),
  );

  testWidgets('waiting shows the time left and a ring half full at the halfway point', (WidgetTester tester) async {
    await tester.pumpWidget(ring(now.add(const Duration(seconds: 90))));

    expect(find.text('1:30'), findsOneWidget);
    final CircularProgressIndicator indicator = tester.widget(find.byType(CircularProgressIndicator));
    expect(indicator.value, closeTo(0.5, 0.001));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the time left counts down once a second', (WidgetTester tester) async {
    await tester.pumpWidget(ring(now.add(const Duration(seconds: 90))));

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('1:29'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('with no next time it is ready: a check and no time text', (WidgetTester tester) async {
    await tester.pumpWidget(ring(null));

    expect(find.byIcon(PrismIcons.check), findsOneWidget);
    expect(find.textContaining(':'), findsNothing);
  });

  testWidgets('when the wait ends it shows the check and no timer is left pending', (WidgetTester tester) async {
    await tester.pumpWidget(ring(now.add(const Duration(seconds: 2)), cooldown: const Duration(seconds: 2)));

    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));

    expect(find.byIcon(PrismIcons.check), findsOneWidget);
    expect(find.textContaining(':'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
