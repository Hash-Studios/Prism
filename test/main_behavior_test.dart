import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/monitoring/sentry_config.dart';
import 'package:Prism/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class _Counter extends StatefulWidget {
  const _Counter({required this.onDispose});
  final VoidCallback onDispose;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      TextButton(onPressed: () => setState(() => count++), child: Text('Count $count')),
      TextButton(onPressed: () => RestartWidget.restartApp(context), child: const Text('Restart')),
    ],
  );
}

/// Runs the UTC midnight watch for its lifetime, as the root app widget does.
class _DayWatcher extends StatefulWidget {
  const _DayWatcher();

  @override
  State<_DayWatcher> createState() => _DayWatcherState();
}

class _DayWatcherState extends State<_DayWatcher> {
  @override
  void initState() {
    super.initState();
    CoinsService.instance.startDayBoundaryWatch();
  }

  @override
  void dispose() {
    CoinsService.instance.stopDayBoundaryWatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => RestartWidget.restartApp(context), child: const Text('Restart'));
}

void main() {
  testWidgets('the UTC midnight watch survives an app restart and stops with the app', (tester) async {
    final CoinsService coins = CoinsService.instance;
    DateTime now = DateTime.utc(2026, 12, 28, 23, 59);
    coins.clock = () => now;
    addTearDown(() => coins.clock = DateTime.now);
    coins.refreshDayBoundary();
    await tester.pumpWidget(const MaterialApp(home: RestartWidget(child: _DayWatcher())));
    await tester.tap(find.text('Restart'));
    await tester.pump();

    final int before = coins.sessionRevisionNotifier.value;
    now = DateTime.utc(2026, 12, 29, 0, 0, 1);
    await tester.pump(const Duration(seconds: 61));
    expect(coins.sessionRevisionNotifier.value, before + 1);

    // A timer still pending after this fails the test.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('restart discards descendant state and disposes the old subtree on every restart', (tester) async {
    int disposals = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RestartWidget(child: _Counter(onDispose: () => disposals++)),
      ),
    );

    for (int restart = 1; restart <= 2; restart++) {
      await tester.tap(find.text('Count 0'));
      await tester.pump();
      expect(find.text('Count 1'), findsOneWidget);
      await tester.tap(find.text('Restart'));
      await tester.pump();
      expect(find.text('Count 0'), findsOneWidget);
      expect(find.text('Count 1'), findsNothing);
      expect(disposals, restart);
    }
  });

  test('configureSentryOptions applies wire-diet sampling and breadcrumb limits', () {
    final SentryFlutterOptions options = SentryFlutterOptions();
    const SentryConfig config = SentryConfig(
      dsn: 'https://key@example.ingest.sentry.io/123',
      environment: 'production',
      release: 'Prism@3.14.0+353',
      dist: '353',
      enabled: true,
    );

    configureSentryOptions(options, config);

    expect(options.dsn, config.dsn);
    expect(options.environment, 'production');
    expect(options.release, 'Prism@3.14.0+353');
    expect(options.dist, '353');
    expect(options.sendDefaultPii, isFalse);
    expect(options.tracesSampleRate, 0.02);
    expect(options.reportPackages, isFalse);
    expect(options.maxBreadcrumbs, 30);
    expect(options.enableAutoSessionTracking, isFalse);
    expect(options.replay.sessionSampleRate, 0.0);
    expect(options.replay.onErrorSampleRate, 0.0);
  });

  test('ensureAdsSdkInitialized skips UMP and AdMob for premium users and runs for free users', () async {
    int consentCalls = 0;
    int initCalls = 0;

    await ensureAdsSdkInitialized(
      isPremium: true,
      ensureConsent: () async {
        consentCalls++;
        return true;
      },
      initializeAds: () async {
        initCalls++;
      },
    );
    expect(consentCalls, 0);
    expect(initCalls, 0);

    await ensureAdsSdkInitialized(
      isPremium: false,
      ensureConsent: () async {
        consentCalls++;
        return false;
      },
      initializeAds: () async {
        initCalls++;
      },
    );
    expect(consentCalls, 1);
    expect(initCalls, 0);

    await ensureAdsSdkInitialized(
      isPremium: false,
      ensureConsent: () async {
        consentCalls++;
        return true;
      },
      initializeAds: () async {
        initCalls++;
      },
    );
    expect(consentCalls, 2);
    expect(initCalls, 1);
  });

  test('the ad consent form waits for onboarding on a first run only', () async {
    final Completer<bool> onboarding = Completer<bool>();
    int starts = 0;
    Future<void> run({required bool onboarded, required Future<bool> finished}) => startAdsAfterOnboarding(
      onboarded: onboarded,
      onboardingFinished: () => finished,
      startAds: () async => starts++,
    );

    final Future<void> firstRun = run(onboarded: false, finished: onboarding.future);
    await pumpEventQueue();
    expect(starts, 0);
    onboarding.complete(true);
    await firstRun;
    expect(starts, 1);

    await run(onboarded: true, finished: Completer<bool>().future);
    expect(starts, 2);

    await run(onboarded: false, finished: Future<bool>.value(false));
    expect(starts, 2);
  });

  test('nothing in the app starts the consent form without the onboarding wait', () {
    final String source = File('lib/main.dart').readAsStringSync();
    // The declaration, and the one call that startAdsAfterOnboarding runs.
    expect('ensureAdsSdkInitialized('.allMatches(source), hasLength(2));
    expect(source, contains('startAds: () => ensureAdsSdkInitialized('));
  });

  test('startup marks a stored guest entitlement as due before it wipes the stored premium', () {
    final String source = File('lib/main.dart').readAsStringSync();
    final int mark = source.indexOf(
      'if (hadStoredPremium) await PurchasesService.instance.keepCheckingGuestEntitlement()',
    );
    final int wipe = source.indexOf('..premium = false');
    expect(mark, isNonNegative);
    expect(wipe, greaterThan(mark));
  });

  test('startup asks RevenueCat about a guest whose entitlement check is due', () {
    final String source = File('lib/main.dart').readAsStringSync();
    expect(
      source,
      contains('if (value || hadStoredPremium || PurchasesService.instance.guestEntitlementCheckDue()) {'),
    );
  });

  test('startAdsAfterOnboarding defers past first-paint and skips when cancelled', () async {
    expect(adsStartupDelay, const Duration(seconds: 9));
    final List<Duration> waited = <Duration>[];
    int starts = 0;

    await startAdsAfterOnboarding(
      onboarded: true,
      onboardingFinished: () async => true,
      delay: adsStartupDelay,
      wait: (Duration d) async {
        waited.add(d);
        return false;
      },
      startAds: () async => starts++,
    );
    expect(waited, <Duration>[const Duration(seconds: 9)]);
    expect(starts, 0);

    await startAdsAfterOnboarding(
      onboarded: true,
      onboardingFinished: () async => true,
      delay: adsStartupDelay,
      wait: (Duration d) async {
        waited.add(d);
        return true;
      },
      startAds: () async => starts++,
    );
    expect(waited, <Duration>[const Duration(seconds: 9), const Duration(seconds: 9)]);
    expect(starts, 1);
  });

  test('shouldTriggerResumeThrottledTask blocks early resumes after boot and allows after throttle window', () {
    final DateTime boot = DateTime(2026, 12, 11, 10);

    // 35 seconds after boot must not trigger either 5m or 10m resume throttles.
    final DateTime earlyResume = boot.add(const Duration(seconds: 35));
    expect(
      shouldTriggerResumeThrottledTask(lastRun: boot, now: earlyResume, throttle: const Duration(minutes: 10)),
      isFalse,
    );
    expect(
      shouldTriggerResumeThrottledTask(lastRun: boot, now: earlyResume, throttle: const Duration(minutes: 5)),
      isFalse,
    );

    // Just before / at threshold.
    expect(
      shouldTriggerResumeThrottledTask(
        lastRun: boot,
        now: boot.add(const Duration(minutes: 4, seconds: 59)),
        throttle: const Duration(minutes: 5),
      ),
      isFalse,
    );
    expect(
      shouldTriggerResumeThrottledTask(
        lastRun: boot,
        now: boot.add(const Duration(minutes: 5)),
        throttle: const Duration(minutes: 5),
      ),
      isTrue,
    );
    expect(
      shouldTriggerResumeThrottledTask(
        lastRun: boot,
        now: boot.add(const Duration(minutes: 10)),
        throttle: const Duration(minutes: 10),
      ),
      isTrue,
    );

    // Backward clock jump never triggers early.
    expect(
      shouldTriggerResumeThrottledTask(
        lastRun: boot,
        now: boot.subtract(const Duration(minutes: 1)),
        throttle: const Duration(minutes: 5),
      ),
      isFalse,
    );
  });
}
