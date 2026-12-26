import 'dart:async';
import 'dart:convert';

import 'package:Prism/features/wallpaper_detail/views/widgets/spatial_tilt_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final MemoryImage _picture = MemoryImage(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='),
);

// In its own file: the view keeps its shader in a static, and a load that starts on the fake clock never ends.
void main() {
  testWidgets('a phone at rest stops drawing, and a small tilt draws again', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final StreamController<Object?> sensor = StreamController<Object?>.broadcast();
    addTearDown(sensor.close);
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SpatialTiltView(
            image: _picture,
            mapUrl: 'https://x/m.png',
            mapProvider: _picture,
            tiltSource: () => sensor.stream,
          ),
        ),
      ),
    );
    final Finder painted = find.descendant(of: find.byType(SpatialTiltView), matching: find.byType(CustomPaint));
    for (int i = 0; i < 100 && painted.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(painted, findsOneWidget);

    Future<int> framesFor(double roll, {required int events}) async {
      int frames = 0;
      for (int i = 0; i < events; i++) {
        sensor.add(<double>[0, roll]);
        await tester.idle();
        if (tester.binding.hasScheduledFrame) frames++;
        await tester.pump();
      }
      return frames;
    }

    await framesFor(0, events: 1);
    final int moving = await framesFor(0.1, events: 60);
    final int resting = await framesFor(0.1, events: 480);
    final int tilting = await framesFor(0.12, events: 10);
    printOnFailure('moving $moving of 60, resting $resting of 480, tilting $tilting of 10');
    expect(moving, greaterThan(10));
    // The rest pose still drifts to the middle, but far fewer events draw.
    expect(resting, lessThan(120));
    expect(tilting, greaterThan(3));
  });
}
