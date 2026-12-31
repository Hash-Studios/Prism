import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/widgets/animated/press_scale.dart';
import 'package:Prism/core/widgets/prism_glass.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

class _Stripes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    for (double x = 0; x < size.width; x += 4) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 2, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_Stripes oldDelegate) => false;
}

void main() {
  Widget host({bool enabled = true, bool reduce = false, double scale = 0.96}) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: PressScale(enabled: enabled, scale: scale, child: const SizedBox(width: 100, height: 100)),
      ),
    ),
  );

  double scaleOf(WidgetTester tester) {
    final Finder transform = find.descendant(of: find.byType(PressScale), matching: find.byType(Transform));
    if (transform.evaluate().isEmpty) return 1;
    return tester.widget<Transform>(transform).transform.storage[0];
  }

  testWidgets('disabling before the first press frame cancels the shrink', (tester) async {
    await tester.pumpWidget(host());
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pumpWidget(host(enabled: false));
    await tester.pump(const Duration(milliseconds: 200));
    expect(scaleOf(tester), 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await finger.up();
  });

  for (final bool reduce in <bool>[false, true]) {
    testWidgets('a ${reduce ? 'reduced-motion' : 'disabled'} press is not revived by a scale update', (tester) async {
      await tester.pumpWidget(host(enabled: reduce, reduce: reduce));
      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pumpWidget(host(scale: 0.9));
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
      await finger.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
    });

    testWidgets('resetting a held press clears it before a later scale update (${reduce ? 'reduce' : 'disable'})', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(enabled: reduce, reduce: reduce));
      expect(scaleOf(tester), 1);
      await tester.pumpWidget(host(scale: 0.9));
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
      await finger.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
    });
  }

  testWidgets('a held press follows an updated scale', (tester) async {
    await tester.pumpWidget(host());
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 0.96);
    await tester.pumpWidget(host(scale: 0.9));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 0.9);
    await finger.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  testWidgets('an updated scale retargets a press that is still easing down', (tester) async {
    await tester.pumpWidget(host());
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(host(scale: 0.9));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 0.9);
    await finger.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  testWidgets('changing scale during release does not shrink again', (tester) async {
    await tester.pumpWidget(host());
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pumpAndSettle();
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(host(scale: 0.9));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  for (final bool spring in <bool>[false, true]) {
    testWidgets('reduce motion stops an active ${spring ? 'spring' : 'press ease'}', (tester) async {
      await tester.pumpWidget(host());
      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pump();
      await tester.pump(Duration(milliseconds: spring ? 100 : 16));
      if (spring) {
        await finger.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scaleOf(tester), lessThan(1));
      await tester.pumpWidget(host(reduce: true));
      expect(scaleOf(tester), 1);
      await tester.pump(const Duration(seconds: 1));
      expect(scaleOf(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      if (!spring) await finger.up();
    });

    testWidgets('disabling stops an active ${spring ? 'spring' : 'press ease'}', (tester) async {
      await tester.pumpWidget(host());
      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pump();
      await tester.pump(Duration(milliseconds: spring ? 100 : 16));
      if (spring) {
        await finger.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(host(enabled: false));
      expect(scaleOf(tester), 1);
      await tester.pump(const Duration(seconds: 1));
      expect(scaleOf(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      if (!spring) await finger.up();
    });

    testWidgets('disposing during ${spring ? 'spring' : 'press ease'} cancels the ticker', (tester) async {
      await tester.pumpWidget(host());
      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      if (spring) await finger.up();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
      if (!spring) await finger.up();
    });
  }

  testWidgets('release during press ease and rapid taps settle exactly at rest', (tester) async {
    await tester.pumpWidget(host());
    final Offset centre = tester.getCenter(find.byType(PressScale));
    for (int i = 0; i < 3; i++) {
      final TestGesture finger = await tester.startGesture(centre);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(scaleOf(tester), lessThan(1));
      await finger.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pointer cancellation springs exactly back to rest', (tester) async {
    await tester.pumpWidget(host());
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(scaleOf(tester), lessThan(1));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settles a held press when reduce motion changes', (tester) async {
    Widget host(bool reduce) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: PressScale(child: SizedBox(width: 100, height: 100))),
      ),
    );
    await tester.pumpWidget(host(false));
    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final Finder transform = find.descendant(of: find.byType(PressScale), matching: find.byType(Transform));
    expect(tester.widget<Transform>(transform).transform.storage[0], lessThan(1));

    await tester.pumpWidget(host(true));
    expect(tester.widget<Transform>(transform).transform.storage[0], 1);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<Transform>(transform).transform.storage[0], 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('scales down on press, returns after release, and keeps child taps', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: PressScale(
            child: GestureDetector(
              onTap: () => taps++,
              child: const SizedBox(width: 100, height: 100, child: ColoredBox(color: Colors.red)),
            ),
          ),
        ),
      ),
    );
    double scale() => scaleOf(tester);

    expect(scale(), 1);
    final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(scale(), lessThan(1));
    await g.up();
    await tester.pumpAndSettle();
    expect(scale(), 1);
    expect(taps, 1);
  });

  testWidgets('lets go of the press once the finger drags past the touch slop', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: PressScale(child: SizedBox(width: 100, height: 100))),
      ),
    );
    double scale() => scaleOf(tester);

    final TestGesture held = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(scale(), lessThan(1), reason: 'a held press without movement stays shrunk');
    await held.moveBy(const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(scale(), 1);
    await held.up();
  });

  testWidgets('presses down at once and springs back past rest after release', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(child: PressScale(child: SizedBox(width: 100, height: 100))),
      ),
    );
    final Finder transform = find.descendant(of: find.byType(PressScale), matching: find.byType(Transform));

    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(tester.widget<Transform>(transform).transform.storage[0], lessThan(0.975));
    await tester.pump(const Duration(milliseconds: 100));
    await finger.up();
    await tester.pump();
    double peak = 0;
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final double now = tester.widget<Transform>(transform).transform.storage[0];
      if (now > peak) peak = now;
    }
    expect(peak, greaterThan(1), reason: 'the expressive spring overshoots rest a little');
    expect(peak, lessThan(1.03));
    await tester.pumpAndSettle();
    expect(tester.widget<Transform>(transform).transform.storage[0], 1);
  });

  testWidgets('a new press mid-spring starts from the current scale, not from rest', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: PressScale(child: SizedBox(width: 100, height: 100))),
      ),
    );
    final Finder transform = find.descendant(of: find.byType(PressScale), matching: find.byType(Transform));
    double scale() => tester.widget<Transform>(transform).transform.storage[0];

    final TestGesture first = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await first.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final double mid = scale();
    expect(mid, lessThan(1));
    expect(mid, greaterThan(PrismLook.pressScale));

    final TestGesture second = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(scale(), lessThan(mid));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      scale(),
      closeTo(PrismLook.pressScale, 0.001),
      reason: 'the second press is not reset to 1 by the first spring',
    );
    await second.up();
    await tester.pumpAndSettle();
    expect(scale(), 1);
  });

  testWidgets('does not scale at all with reduce motion', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: PressScale(child: SizedBox(width: 100, height: 100))),
        ),
      ),
    );
    final Finder transform = find.descendant(of: find.byType(PressScale), matching: find.byType(Transform));
    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(transform, findsNothing);
    expect(scaleOf(tester), 1);
    await finger.up();
    await tester.pumpAndSettle();
    expect(transform, findsNothing);
    expect(scaleOf(tester), 1);
  });

  testWidgets('a glass pill inside keeps its blurred backdrop while it is pressed', (tester) async {
    final GlobalKey boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Stack(
            children: <Widget>[
              Positioned.fill(child: CustomPaint(painter: _Stripes())),
              const Center(
                child: SizedBox(
                  width: 200,
                  height: 80,
                  child: PressScale(child: PrismGlass(borderRadius: 24, child: SizedBox.expand())),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Future<int> stripeContrast() async {
      final RenderRepaintBoundary render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image image = (await tester.runAsync(() => render.toImage()))!;
      final ByteData pixels = (await tester.runAsync<ByteData?>(() => image.toByteData()))!;
      final Offset centre = tester.getCenter(find.byType(PrismGlass));
      final int y = centre.dy.toInt();
      int lowest = 255;
      int highest = 0;
      for (int x = centre.dx.toInt() - 30; x < centre.dx.toInt() + 30; x++) {
        final int red = pixels.getUint8((y * image.width + x) * 4);
        if (red < lowest) lowest = red;
        if (red > highest) highest = red;
      }
      return highest - lowest;
    }

    expect(await stripeContrast(), lessThan(60), reason: 'the glass blurs the stripes behind it');

    final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PrismGlass)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(await stripeContrast(), lessThan(60), reason: 'it still blurs them while pressed');
    await finger.up();
    await tester.pump();
    double peak = 0;
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final double now = scaleOf(tester);
      if (now > peak) peak = now;
    }
    expect(peak, greaterThan(1));
    expect(await stripeContrast(), lessThan(60), reason: 'the overshoot keeps the backdrop blurred');
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  testWidgets(
    'idle PressScale allocates zero Transform or AnimatedBuilder widgets and preserves child state on press',
    (tester) async {
      int childInitCount = 0;
      int taps = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: PressScale(
              child: _InitCounter(
                onInit: () => childInitCount++,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          ),
        ),
      );

      expect(childInitCount, 1);
      expect(find.descendant(of: find.byType(PressScale), matching: find.byType(AnimatedBuilder)), findsNothing);
      expect(find.descendant(of: find.byType(PressScale), matching: find.byType(Transform)), findsNothing);

      final TestGesture finger = await tester.startGesture(tester.getCenter(find.byType(PressScale)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(childInitCount, 1, reason: 'lazy controller creation must reparent child without remounting it');
      expect(scaleOf(tester), lessThan(1));

      await finger.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(scaleOf(tester), 1);
    },
  );
}

class _InitCounter extends StatefulWidget {
  const _InitCounter({required this.onInit, required this.child});
  final VoidCallback onInit;
  final Widget child;

  @override
  State<_InitCounter> createState() => _InitCounterState();
}

class _InitCounterState extends State<_InitCounter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
