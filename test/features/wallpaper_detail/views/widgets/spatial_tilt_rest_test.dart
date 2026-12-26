import 'dart:async';
import 'dart:convert';

import 'package:Prism/features/wallpaper_detail/views/widgets/spatial_tilt_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final MemoryImage _picture = MemoryImage(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='),
);

Widget _app({required Stream<Object?> Function() tiltSource, bool reduceMotion = false}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: SpatialTiltView(image: _picture, mapUrl: 'https://x/m.png', mapProvider: _picture, tiltSource: tiltSource),
  );
}

Future<void> _waitForPaint(WidgetTester tester) async {
  final Finder painted = find.descendant(of: find.byType(SpatialTiltView), matching: find.byType(CustomPaint));
  final Stopwatch elapsed = Stopwatch()..start();
  while (painted.evaluate().isEmpty && elapsed.elapsed < const Duration(seconds: 10)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(painted, findsOneWidget);
}

// In its own file: the view keeps its shader in a static, and a load that starts on the fake clock never ends.
void main() {
  testWidgets('a phone at rest stops drawing, and a small tilt draws again', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final StreamController<Object?> sensor = StreamController<Object?>.broadcast();
    addTearDown(sensor.close);
    await tester.runAsync(() => tester.pumpWidget(_app(tiltSource: () => sensor.stream)));
    await _waitForPaint(tester);

    Future<int> framesFor(double roll, {required int events, double jitter = 0}) async {
      int frames = 0;
      for (int i = 0; i < events; i++) {
        final double noise = i.isEven ? jitter : -jitter;
        sensor.add(<double>[0, roll + noise]);
        await tester.idle();
        if (tester.binding.hasScheduledFrame) frames++;
        await tester.pump();
      }
      return frames;
    }

    await framesFor(0, events: 1);
    final int jitter = await framesFor(0, events: 120, jitter: 0.0005);
    final int moving = await framesFor(0.1, events: 60);
    final int resting = await framesFor(0.1, events: 480);
    final int settled = await framesFor(0.1, events: 120);
    final int tilting = await framesFor(0.12, events: 10);
    printOnFailure(
      'jitter $jitter of 120, moving $moving of 60, resting $resting of 480, '
      'settled $settled of 120, tilting $tilting of 10',
    );
    expect(jitter, 0);
    expect(moving, greaterThan(10));
    // The rest pose still drifts to the middle, but far fewer events draw.
    expect(resting, lessThan(120));
    expect(settled, 0);
    expect(tilting, greaterThan(3));
  });

  testWidgets('switching from drag settle back to sensor stops the settle animation', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final StreamController<Object?> sensor = StreamController<Object?>.broadcast();
    addTearDown(sensor.close);
    await tester.runAsync(
      () => tester.pumpWidget(_app(tiltSource: () => Stream<Object?>.error(PlatformException(code: 'NO_SENSOR')))),
    );
    await _waitForPaint(tester);
    expect(find.text('Drag to tilt'), findsOneWidget);

    await tester.drag(find.byType(SpatialTiltView), const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(_app(tiltSource: () => sensor.stream));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('resuming sensor after drag reset does not jump from stale eased tilt', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final StreamController<Object?> sensor = StreamController<Object?>.broadcast();
    addTearDown(sensor.close);
    Stream<Object?> source() => sensor.stream;
    await tester.runAsync(() => tester.pumpWidget(_app(tiltSource: source)));
    await _waitForPaint(tester);

    for (int i = 0; i < 10; i++) {
      final double roll = i == 0 ? 0.0 : 0.2;
      sensor.add(<double>[0, roll]);
      await tester.idle();
      await tester.pump();
    }

    await tester.pumpWidget(_app(tiltSource: source, reduceMotion: true));
    await tester.pump();
    await tester.drag(find.byType(SpatialTiltView), const Offset(200, 0));
    await tester.pump();

    await tester.pumpWidget(_app(tiltSource: source));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    sensor.add(<double>[0, 0]);
    await tester.idle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
