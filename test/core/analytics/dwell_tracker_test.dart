import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DwellTracker', () {
    test('tracks foreground elapsed time and excludes paused/background intervals', () {
      DateTime now = DateTime.utc(2026, 12, 22, 12);
      final DwellTracker tracker = DwellTracker(clock: () => now);

      expect(tracker.isRunning, isFalse);
      expect(tracker.elapsedMs, 0);

      tracker.start();
      expect(tracker.isRunning, isTrue);
      now = now.add(const Duration(milliseconds: 1250));
      expect(tracker.elapsedMs, 1250);

      tracker.pause();
      expect(tracker.isRunning, isFalse);
      now = now.add(const Duration(minutes: 5));
      expect(tracker.elapsedMs, 1250);

      // Repeated pause is a no-op.
      tracker.pause();
      expect(tracker.elapsedMs, 1250);

      tracker.resume();
      expect(tracker.isRunning, isTrue);
      now = now.add(const Duration(milliseconds: 750));
      expect(tracker.elapsedMs, 2000);

      // finish() returns total foreground ms and resets.
      expect(tracker.finish(), 2000);
      expect(tracker.isRunning, isFalse);
      expect(tracker.elapsedMs, 0);
      // Repeated finish returns 0.
      expect(tracker.finish(), 0);
    });

    test('ignores resume before start and clamps negative clock skew to zero', () {
      DateTime now = DateTime.utc(2026, 12, 22, 12);
      final DwellTracker tracker = DwellTracker(clock: () => now);

      tracker.resume();
      expect(tracker.isRunning, isFalse);

      tracker.start();
      now = now.subtract(const Duration(seconds: 10));
      expect(tracker.elapsedMs, 0);
      expect(tracker.finish(), 0);
    });

    test('handles all AppLifecycleState transitions', () {
      DateTime now = DateTime.utc(2026, 12, 22, 12);
      final DwellTracker tracker = DwellTracker(clock: () => now)..start();

      now = now.add(const Duration(seconds: 2));
      tracker.onLifecycleChanged(AppLifecycleState.inactive);
      now = now.add(const Duration(seconds: 10));
      tracker.onLifecycleChanged(AppLifecycleState.hidden);
      now = now.add(const Duration(seconds: 10));
      tracker.onLifecycleChanged(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 10));
      tracker.onLifecycleChanged(AppLifecycleState.detached);
      now = now.add(const Duration(seconds: 10));
      tracker.onLifecycleChanged(AppLifecycleState.resumed);
      now = now.add(const Duration(seconds: 3));

      expect(tracker.finish(), 5000);
    });
  });

  group('LifecycleDwellSession', () {
    testWidgets('automatically pauses on background lifecycle events and resumes on foreground', (
      WidgetTester tester,
    ) async {
      DateTime now = DateTime.utc(2026, 12, 22, 12);
      final LifecycleDwellSession session = LifecycleDwellSession(clock: () => now)
        ..attach()
        ..start();
      addTearDown(session.dispose);

      now = now.add(const Duration(milliseconds: 800));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      now = now.add(const Duration(milliseconds: 400));

      expect(session.finish(), 1200);
      session.dispose();
      expect(session.isAttached, isFalse);
    });
  });
}
