import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:expressive_loading_indicator/expressive_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_wavy_progress_indicator/material_wavy_progress_indicator.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('PrismProgressBar shows the value on a wavy bar and keeps its height', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const PrismProgressBar(value: 0.4)));

    final WavyLinearProgressIndicator bar = tester.widget(find.byType(WavyLinearProgressIndicator));
    expect(bar.value, 0.4);
    expect(bar.amplitude, greaterThan(0));
    expect(tester.getSize(find.byType(PrismProgressBar)).height, 6);
  });

  testWidgets('PrismProgressBar keeps a flat bar and its height under reduce motion', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const PrismProgressBar(value: 0.4), reduceMotion: true));

    final WavyLinearProgressIndicator bar = tester.widget(find.byType(WavyLinearProgressIndicator));
    expect(bar.amplitude, 0);
    expect(bar.waveSpeed, 0);
    expect(tester.getSize(find.byType(PrismProgressBar)).height, 6);
  });

  testWidgets('PrismSpinner morphs by default and falls back to the ring under reduce motion', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const PrismSpinner(size: 20)));
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(tester.getSize(find.byType(PrismSpinner)), const Size.square(20));

    await tester.pumpWidget(_host(const PrismSpinner(size: 20), reduceMotion: true));
    expect(find.byType(LoadingIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
