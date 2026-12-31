import 'dart:math' as math;

import 'package:Prism/core/widgets/glint/glint.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

Widget _app(void Function(BuildContext context) open, {ThemeData? theme}) => MaterialApp(
  theme: theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

double _dim(WidgetTester tester) =>
    tester.widgetList<ModalBarrier>(find.byType(ModalBarrier)).map((b) => b.color?.a ?? 0).reduce(math.max);

BorderRadius _surfaceRadius(WidgetTester tester) {
  final DecoratedBox box = tester
      .widgetList<DecoratedBox>(find.byType(DecoratedBox))
      .firstWhere((b) => (b.decoration as BoxDecoration?)?.boxShadow == PrismBottomSheet.shadow);
  return (box.decoration as BoxDecoration).borderRadius! as BorderRadius;
}

void main() {
  testWidgets('shows the title in the header and closes from the close button', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    expect(find.text('Sort by'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Sort by'), findsNothing);
  });

  testWidgets('closing slides the sheet away over its whole duration', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final double rest = tester.getTopLeft(find.text('Sort by')).dy;
    final double height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    Navigator.of(tester.element(find.text('Sort by'))).pop();
    await tester.pump();
    // The sheet travels its own height, so measure against the way to the bottom of the screen.
    double travelled() => (tester.getTopLeft(find.text('Sort by')).dy - rest) / (height - rest);
    await tester.pump(const Duration(milliseconds: 80));
    expect(travelled(), greaterThan(0.1), reason: 'the sheet is visibly on its way');
    expect(travelled(), lessThan(0.5), reason: 'not front-loaded into one frame, which reads as a cut');
    await tester.pump(const Duration(milliseconds: 80));
    expect(travelled(), greaterThan(0.5));
    await tester.pumpAndSettle();
  });

  testWidgets('opens in 280 ms, closes in 240 ms, and the dim fades on the same curves', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_dim(tester), inExclusiveRange(0, PrismBottomSheet.barrier.a));
    await tester.pump(const Duration(milliseconds: 181));
    final ModalRoute<Object?> route = ModalRoute.of(tester.element(find.text('Sort by')))!;
    expect(route.animation!.status, AnimationStatus.completed);
    expect(_dim(tester), closeTo(PrismBottomSheet.barrier.a, 0.001));

    Navigator.of(tester.element(find.text('Sort by'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Halfway through an ease-in-out exit, about half the dim is left, and the sheet is still sliding.
    expect(_dim(tester), inInclusiveRange(PrismBottomSheet.barrier.a * 0.35, PrismBottomSheet.barrier.a * 0.65));
    expect(find.text('Sort by'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 121));
    expect(find.text('Sort by'), findsNothing);
  });

  for (final bool swipe in <bool>[false, true]) {
    testWidgets('the dim fades in step with the sheet for the whole ${swipe ? 'swipe-down' : 'close'}', (tester) async {
      await tester.pumpWidget(
        _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
      );
      await _open(tester);
      final double height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
      Finder surface() => find.byWidgetPredicate(
        (w) => w is DecoratedBox && (w.decoration as BoxDecoration?)?.boxShadow == PrismBottomSheet.shadow,
      );
      final double rest = tester.getRect(surface()).top;
      // The share of the way from rest to off screen that the sheet still has to go: 1 at rest, 0 once it is gone.
      double left() => ((height - tester.getRect(surface()).top) / (height - rest)).clamp(0.0, 1.0);
      double dim() => _dim(tester) / PrismBottomSheet.barrier.a;

      if (swipe) {
        final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Sort by')));
        for (int i = 0; i < 3; i++) {
          await gesture.moveBy(const Offset(0, 15));
          await tester.pump(const Duration(milliseconds: 16));
          // smooth_sheets dims by how much of the sheet shows inside the inset viewport, so allow the inset.
          expect(dim(), closeTo(left(), 0.1));
        }
        // Drag most of the way down and let go: past the dismiss point, the sheet leaves.
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
      } else {
        Navigator.of(tester.element(find.text('Sort by'))).pop();
      }
      await tester.pump();
      int moving = 0;
      for (int frame = 0; frame < 60 && surface().evaluate().isNotEmpty; frame++) {
        final double share = left();
        if (share > 0.05 && share < 0.95) moving++;
        expect(dim(), closeTo(share, swipe ? 0.1 : 0.02));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(surface(), findsNothing);
      // The sheet is visibly on its way down for most of the close, not gone in the first frames.
      expect(moving, greaterThanOrEqualTo(swipe ? 1 : 5));
    });
  }

  testWidgets('the close button slides the sheet down over several frames, with the dim fading', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final double rest = tester.getTopLeft(find.text('Sort by')).dy;
    await tester.tap(find.byTooltip('Close'));
    final List<double> offsets = <double>[];
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      offsets.add(tester.getTopLeft(find.text('Sort by')).dy - rest);
    }
    for (int i = 1; i < offsets.length; i++) {
      expect(offsets[i], greaterThan(offsets[i - 1]));
    }
    expect(_dim(tester), lessThan(PrismBottomSheet.barrier.a));
    await tester.pumpAndSettle();
    expect(find.text('Sort by'), findsNothing);
  });

  testWidgets('a released swipe settles from the finger position without a jump', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Sort by')));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    final double draggedTop = tester.getTopLeft(find.text('Sort by')).dy;

    await gesture.up();
    await tester.pump();
    final double releasedTop = tester.getTopLeft(find.text('Sort by')).dy;
    expect(releasedTop, closeTo(draggedTop, 1));

    await tester.pump(const Duration(milliseconds: 30));
    final double settledTop = tester.getTopLeft(find.text('Sort by')).dy;
    expect(settledTop, greaterThan(releasedTop));
    await tester.pumpAndSettle();
  });

  testWidgets('a close interrupted during a swipe keeps moving in the same direction', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Sort by')));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump();
    final double draggedTop = tester.getTopLeft(find.text('Sort by')).dy;

    Navigator.of(tester.element(find.text('Sort by'))).pop();
    await tester.pump();
    final double closeStart = tester.getTopLeft(find.text('Sort by')).dy;
    expect(closeStart, closeTo(draggedTop, 1));
    await tester.pump(const Duration(milliseconds: 30));
    final double closeProgress = tester.getTopLeft(find.text('Sort by')).dy;
    expect(closeProgress, greaterThan(closeStart));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Sort by'), findsNothing);
  });

  testWidgets('interrupting a close reverses from its current position without a jump', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final ModalRoute<dynamic> route = ModalRoute.of(tester.element(find.text('Sort by')))!;
    final Animation<double> routeAnimation = route.animation!;
    final ProxyAnimation proxy = routeAnimation as ProxyAnimation;
    final AnimationController controller = proxy.parent! as AnimationController;

    Navigator.of(tester.element(find.text('Sort by'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final double closingTop = tester.getTopLeft(find.text('Sort by')).dy;

    controller.forward();
    await tester.pump();
    final double reversedTop = tester.getTopLeft(find.text('Sort by')).dy;
    expect(reversedTop, closeTo(closingTop, 1));
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.getTopLeft(find.text('Sort by')).dy, lessThan(reversedTop));
    await tester.pumpAndSettle();
  });

  testWidgets('reaches the sides and the bottom, with round corners only at the top', (tester) async {
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Sort by'))),
    );
    await _open(tester);
    final Rect sheet = tester.getRect(find.byType(SheetContentScaffold));
    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(sheet.left, 0);
    expect(sheet.right, screen.width);
    expect(sheet.bottom, screen.height);
    expect(_surfaceRadius(tester), const BorderRadius.vertical(top: Radius.circular(PrismBottomSheet.topRadius)));
  });

  for (final bool pinned in <bool>[true, false]) {
    testWidgets('the last part clears the home indicator, ${pinned ? 'pinned actions' : 'body only'}', (tester) async {
      tester.view.viewPadding = FakeViewPadding(bottom: 34 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(
        _app(
          (context) => showPrismSheet<void>(
            context,
            builder: (_) => PrismSheetBody(
              title: 'Sort by',
              actions: <Widget>[if (pinned) PrismButton(label: 'Done', onPressed: () {})],
              child: const Text('Done here'),
            ),
          ),
        ),
      );
      await _open(tester);
      final double screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final Rect last = tester.getRect(pinned ? find.byType(PrismButton) : find.text('Done here'));
      expect(last.bottom, lessThanOrEqualTo(screen - 34));
    });
  }

  testWidgets('goes flush with the screen edges at full height', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          initialDetent: PrismSheetDetent.large,
          builder: (_) => const PrismSheetBody(title: 'Tall'),
        ),
      ),
    );
    await _open(tester);
    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final Rect content = tester.getRect(find.byType(SheetContentScaffold));
    expect(content.width, screen.width);
    expect(_surfaceRadius(tester).bottomLeft, Radius.zero);
  });

  testWidgets('keeps the actions pinned below a body that scrolls', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (_) => PrismSheetBody(
            title: 'Long',
            actions: <Widget>[PrismButton(label: 'Save', expand: true, onPressed: () {})],
            child: Column(children: <Widget>[for (int i = 0; i < 60; i++) SizedBox(height: 40, child: Text('row $i'))]),
          ),
        ),
      ),
    );
    await _open(tester);
    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final Rect save = tester.getRect(find.widgetWithText(PrismButton, 'Save'));
    expect(save.bottom, lessThanOrEqualTo(screen.height));
    expect(find.text('row 59').hitTestable(), findsNothing);
    expect(find.text('Save').hitTestable(), findsOneWidget);
  });

  testWidgets('a moment sheet shows its headline under Glint, not in the header', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (_) => const PrismSheetBody(title: 'Nice', message: 'You did it', mood: GlintMood.celebrate),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final Rect headline = tester.getRect(find.text('Nice'));
    final Rect close = tester.getRect(find.byTooltip('Close'));
    expect(headline.top, greaterThan(close.bottom));
  });

  testWidgets('a trailing action runs without closing the sheet', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (_) => PrismSheetBody(
            title: 'Filters',
            trailingAction: PrismSheetAction(label: 'Clear', onTap: () => taps++),
          ),
        ),
      ),
    );
    await _open(tester);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(find.text('Filters'), findsOneWidget);
  });

  testWidgets('a two-word trailing action stays on one line with the inherited text style', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (_) => PrismSheetBody(
            title: 'Filters',
            trailingAction: PrismSheetAction(label: 'Clear all', onTap: () {}),
          ),
        ),
        theme: ThemeData(textTheme: const TextTheme(bodyMedium: TextStyle(letterSpacing: -1))),
      ),
    );
    await _open(tester);
    final RenderParagraph label = tester.renderObject<RenderParagraph>(find.text('Clear all'));
    expect(label.didExceedMaxLines, isFalse);
    final Finder actionSlot = find
        .ancestor(
          of: find.text('Clear all'),
          matching: find.byWidgetPredicate((Widget widget) => widget is SizedBox && widget.width != null),
        )
        .first;
    final TextPainter renderedLabel = TextPainter(
      text: TextSpan(text: 'Clear all', style: label.text.style),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(
      tester.getSize(actionSlot).width,
      closeTo(renderedLabel.width.ceilToDouble() + PrismSpace.xs + PrismSpace.xxs, 0.5),
      reason: 'the reserved action slot should use the same style as the rendered label',
    );
    renderedLabel.dispose();
    expect(
      label.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 9)).map((box) => box.top).toSet(),
      hasLength(1),
      reason: 'every glyph sits on one line',
    );
  });

  testWidgets('showPrismConfirm resolves true only from the confirm button', (tester) async {
    final List<bool> results = <bool>[];
    await tester.pumpWidget(
      _app(
        (context) async => results.add(await showPrismConfirm(context, title: 'Sign out?', confirmLabel: 'Sign out')),
      ),
    );
    await _open(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await _open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await _open(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(results, <bool>[true, false, false]);
  });

  testWidgets('a sheet the user must answer ignores the barrier', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          barrierDismissible: false,
          swipeDismissible: false,
          builder: (_) => const PrismSheetBody(title: 'Required', showCloseButton: false, showHandle: false),
        ),
      ),
    );
    await _open(tester);
    expect(find.byTooltip('Close'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
  });

  testWidgets('a zero-size viewport does not give the sheet a negative height', (tester) async {
    await tester.binding.setSurfaceSize(Size.zero);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox.shrink(),
      ),
    );

    const Key bodyKey = Key('sheet-body');
    showPrismSheet<void>(navigatorKey.currentContext!, builder: (_) => const SizedBox.shrink(key: bodyKey));
    await tester.pump();
    expect(find.byKey(bodyKey, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a keyboard taller than the viewport does not give the sheet a negative height', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.reset);
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox.shrink(),
      ),
    );

    const Key bodyKey = Key('sheet-body');
    showPrismSheet<void>(navigatorKey.currentContext!, builder: (_) => const SizedBox.shrink(key: bodyKey));
    await tester.pump();
    expect(find.byKey(bodyKey, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a keyboard that fits keeps the sheet above it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    const Key bodyKey = Key('sheet-body');
    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const SizedBox(key: bodyKey, height: 80))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(bodyKey)).bottom, lessThanOrEqualTo(500));
  });

  testWidgets('a partial keyboard inset keeps the last action above the home indicator', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (ctx) => PrismSheetBody(
            title: 'Sort by',
            actions: <Widget>[PrismButton(label: 'Done', onPressed: () {})],
            child: const Text('Body'),
          ),
        ),
      ),
    );
    await _open(tester);
    final Rect buttonRest = tester.getRect(find.byType(PrismButton));
    // Expect single 48px safe area + 12px actionsPadding.bottom = 60px from bottom (740), NOT double 108px (692)!
    expect(buttonRest.bottom, closeTo(800 - 48 - PrismBottomSheet.actionsPadding.bottom, 2));

    tester.view.viewInsets = const FakeViewPadding(bottom: 10);
    tester.view.padding = const FakeViewPadding(bottom: 38);
    await tester.pumpAndSettle();
    final Rect buttonPartial = tester.getRect(find.byType(PrismButton));
    expect(buttonPartial.bottom, closeTo(800 - 48 - PrismBottomSheet.actionsPadding.bottom, 2));

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.view.padding = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    final Rect buttonWithKb = tester.getRect(find.byType(PrismButton));
    expect(buttonWithKb.bottom, closeTo(800 - 300 - PrismBottomSheet.actionsPadding.bottom, 2));
  });

  testWidgets('closing while the keyboard is open slides the sheet completely below the screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(top: 24);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app((context) => showPrismSheet<void>(context, builder: (_) => const PrismSheetBody(title: 'Keyboard close'))),
    );
    await _open(tester);
    Navigator.of(tester.element(find.text('Keyboard close'))).pop();
    await tester.pump();
    // Just before the 240 ms close finishes, the sheet top must have reached the bottom of the screen, not stopped
    // above the keyboard.
    await tester.pump(const Duration(milliseconds: 235));
    expect(tester.getTopLeft(find.text('Keyboard close')).dy, greaterThan(780));
    await tester.pumpAndSettle();
  });

  testWidgets('a short window with the keyboard up unpins actions so the body stays reachable', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          builder: (_) => PrismSheetBody(
            title: 'Short',
            actions: <Widget>[PrismButton(label: 'Save', expand: true, onPressed: () {})],
            child: Column(children: <Widget>[for (int i = 0; i < 15; i++) SizedBox(height: 40, child: Text('row $i'))]),
          ),
        ),
      ),
    );
    await _open(tester);
    final SheetContentScaffold scaffold = tester.widget<SheetContentScaffold>(find.byType(SheetContentScaffold));
    // 640 - 300 = 340 < 400: actions must scroll with the body (bottomBar == null) rather than staying pinned!
    expect(scaffold.bottomBar, isNull);
  });

  testWidgets('a childScrolls sheet without actions still clears the home indicator', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        (context) => showPrismSheet<void>(
          context,
          initialDetent: PrismSheetDetent.large,
          builder: (_) => PrismSheetBody(
            title: 'Pick one',
            childScrolls: true,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
              children: <Widget>[
                for (int i = 0; i < 30; i++)
                  SizedBox(
                    height: 48,
                    child: Align(alignment: Alignment.bottomLeft, child: Text('Item $i')),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await _open(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Item 29')).bottom, lessThanOrEqualTo(800 - 34));
  });
}
