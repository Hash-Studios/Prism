import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:expressive_loading_indicator/expressive_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    expect(bar.strokeWidth, 6);
    expect(tester.getSize(find.byType(PrismProgressBar)).height, 6);
  });

  testWidgets('PrismSpinner morphs at 24 px and up and falls back to the ring under reduce motion', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const PrismSpinner(size: 24)));
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(tester.getSize(find.byType(PrismSpinner)), const Size.square(24));

    await tester.pumpWidget(_host(const PrismSpinner(size: 24), reduceMotion: true));
    expect(find.byType(LoadingIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a spinner squeezed below 24 px by its parent stays the spinning ring', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const SizedBox.square(dimension: 18, child: PrismSpinner())));
    expect(find.byType(LoadingIndicator), findsNothing);
    expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, isNull);
  });

  testWidgets('reduce motion stops both indeterminate indicators', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(const Column(children: [PrismProgressBar(), PrismSpinner(size: 20)]), reduceMotion: true),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('each animated indicator isolates its repaints', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const Column(children: [PrismProgressBar(value: 0.5), PrismSpinner()])));
    for (final type in [WavyLinearProgressIndicator, LoadingIndicator]) {
      expect(find.ancestor(of: find.byType(type), matching: find.byType(RepaintBoundary)).first, findsOneWidget);
    }
    final barBoundary = find
        .ancestor(of: find.byType(WavyLinearProgressIndicator), matching: find.byType(RepaintBoundary))
        .first;
    final spinnerBoundary = find
        .ancestor(of: find.byType(LoadingIndicator), matching: find.byType(RepaintBoundary))
        .first;
    expect(tester.element(barBoundary), isNot(tester.element(spinnerBoundary)));
  });

  testWidgets('default spinner keeps the previous circular indicator footprint', (WidgetTester tester) async {
    await tester.pumpWidget(_host(const PrismSpinner()));
    expect(tester.getSize(find.byType(PrismSpinner)), const Size.square(36));
  });
  testWidgets('progress semantics follow values and allow labels and custom values', (WidgetTester tester) async {
    final semantics = tester.ensureSemantics();
    for (final value in [0.0, 0.4, 1.0]) {
      await tester.pumpWidget(_host(PrismProgressBar(value: value, semanticsLabel: 'Download')));
      expect(
        tester.getSemantics(find.byType(WavyLinearProgressIndicator)),
        matchesSemantics(label: 'Download', value: '${(value * 100).round()}%'),
      );
    }
    await tester.pumpWidget(
      _host(const PrismProgressBar(value: 0.5, semanticsLabel: 'Download', semanticsValue: 'Half done')),
    );
    expect(
      tester.getSemantics(find.byType(WavyLinearProgressIndicator)),
      matchesSemantics(label: 'Download', value: 'Half done'),
    );
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        _host(
          const PrismSpinner(size: 20, semanticsLabel: 'Loading', semanticsValue: 'Please wait'),
          reduceMotion: reduced,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Loading')),
        matchesSemantics(label: 'Loading', value: 'Please wait'),
      );
    }
    semantics.dispose();
  });

  testWidgets('finished bars, disabled tickers and disposal leave no frame callbacks', (WidgetTester tester) async {
    for (final value in [null, 0.4, 1.0, 0.0, 0.6, null, 1.0]) {
      await tester.pumpWidget(_host(PrismProgressBar(value: value)));
      await tester.pump(const Duration(seconds: 1));
      if (value == 0 || value == 1) {
        expect(tester.binding.transientCallbackCount, 0);
      } else {
        expect(tester.binding.transientCallbackCount, greaterThan(0));
      }
    }
    await tester.pumpWidget(
      _host(const TickerMode(enabled: false, child: Column(children: [PrismProgressBar(), PrismSpinner(size: 20)]))),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('spinner stays non-contained and keeps the same button height', (WidgetTester tester) async {
    await tester.pumpWidget(_host(FilledButton(onPressed: () {}, child: const SizedBox.square(dimension: 20))));
    final before = tester.getSize(find.byType(FilledButton));
    await tester.pumpWidget(_host(FilledButton(onPressed: () {}, child: const PrismSpinner(size: 20))));
    expect(tester.getSize(find.byType(FilledButton)), before);
    final paints = tester.widgetList<CustomPaint>(
      find.descendant(of: find.byType(LoadingIndicator), matching: find.byType(CustomPaint)),
    );
    expect(paints.every((paint) => paint.painter == null), isTrue);
  });
  testWidgets('flat progress fills from the reading edge in both text directions', (WidgetTester tester) async {
    for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
      await tester.pumpWidget(
        _host(
          Directionality(
            textDirection: direction,
            child: const PrismProgressBar(value: 0.25, color: Colors.red, trackColor: Colors.blue),
          ),
          reduceMotion: true,
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(PrismProgressBar), matching: find.byType(RepaintBoundary)),
      );
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final bytes = (await tester.runAsync(() => image.toByteData()))!;
      final left = (image.width * (image.height ~/ 2) + 20) * 4;
      final right = (image.width * (image.height ~/ 2) + image.width - 20) * 4;
      expect(bytes.getUint8(left) > bytes.getUint8(left + 2), direction == TextDirection.ltr);
      expect(bytes.getUint8(right) > bytes.getUint8(right + 2), direction == TextDirection.rtl);
      image.dispose();
    }
  });
  testWidgets('both indicators follow the active light and dark color schemes', (WidgetTester tester) async {
    for (final brightness in Brightness.values) {
      final theme = ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: brightness),
      );
      await tester.pumpWidget(
        _host(
          Theme(
            data: theme,
            child: const Column(children: [PrismProgressBar(value: 0.4), PrismSpinner()]),
          ),
        ),
      );
      final bar = tester.widget<WavyLinearProgressIndicator>(find.byType(WavyLinearProgressIndicator));
      final spinner = tester.widget<LoadingIndicator>(find.byType(LoadingIndicator));
      expect(bar.color, theme.colorScheme.primary);
      expect(bar.trackColor, theme.colorScheme.onSurface.withValues(alpha: 0.08));
      expect(spinner.activeIndicatorColor, theme.colorScheme.primary);
    }
  });
}
