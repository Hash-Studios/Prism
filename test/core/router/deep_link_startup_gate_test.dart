import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_navigation.dart';
import 'package:Prism/core/router/deep_link_startup_gate.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/stub_app_router.dart';

void main() {
  late StubAppRouter router;
  late DeepLinkStartupGate gate;

  Future<void> pumpRouter(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router.config(),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    app_state.prismUser = createGuestPrismUser()..loggedIn = true;
    router = StubAppRouter();
    gate = DeepLinkStartupGate(router: router);
  });

  tearDown(() {
    gate.dispose();
    app_state.prismUser = createGuestPrismUser();
  });

  testWidgets('navigation waits for onboarding and its replacement splash to leave the stack', (tester) async {
    await pumpRouter(tester);
    unawaited(router.replaceAll([OnboardingV2ShellRoute()]));
    await tester.pumpAndSettle();
    gate.markBootstrapCompleted();
    var ready = false;
    unawaited(gate.whenReady().then((value) => ready = value));

    await tester.pump(const Duration(minutes: 10));
    expect(ready, isFalse);
    unawaited(router.replaceAll([const SplashWidgetRoute()]));
    await tester.pumpAndSettle();
    expect(ready, isFalse);

    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    expect(ready, isTrue);
    expect(await gate.whenReady(), isTrue);
  });

  testWidgets('bootstrap readiness permits referral storage while onboarding is still visible', (tester) async {
    await pumpRouter(tester);
    unawaited(router.replaceAll([OnboardingV2ShellRoute()]));
    await tester.pumpAndSettle();
    var bootstrapped = false;
    var ready = false;
    unawaited(gate.whenBootstrapped().then((value) => bootstrapped = value));
    unawaited(gate.whenReady().then((value) => ready = value));
    await tester.pump();
    expect(bootstrapped, isFalse);

    gate.markBootstrapCompleted();
    await tester.pump();
    expect(bootstrapped, isTrue);
    expect(ready, isFalse);
    expect(await gate.whenBootstrapped(), isTrue);
  });

  testWidgets('whenStartupEnds waits for onboarding, and completes at once when no gate runs', (tester) async {
    await pumpRouter(tester);
    gate.markBootstrapCompleted();
    unawaited(router.replaceAll([OnboardingV2ShellRoute()]));
    await tester.pumpAndSettle();
    var ended = false;
    unawaited(DeepLinkStartupGate.whenStartupEnds().then((value) => ended = value));
    await tester.pump();
    expect(ended, isFalse);

    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    expect(ended, isTrue);

    gate.dispose();
    expect(await DeepLinkStartupGate.whenStartupEnds(), isTrue);
    gate = DeepLinkStartupGate(router: router);
  });

  testWidgets('a saved invite is confirmed after onboarding, not over it', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    addTearDown(getIt.reset);
    final toasts = <String>[];
    const channel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await pumpRouter(tester);
    gate.markBootstrapCompleted();
    unawaited(router.replaceAll([OnboardingV2ShellRoute()]));
    await tester.pumpAndSettle();

    await acceptReferralLink('inviter1');
    await tester.pumpAndSettle();
    expect(toasts, isEmpty);

    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    expect(toasts.single, startsWith('Referral saved.'));
    await tester.pump(const Duration(seconds: 2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a browsable router still waits for successful bootstrap', (tester) async {
    await pumpRouter(tester);
    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    var ready = false;
    unawaited(gate.whenReady().then((value) => ready = value));
    await tester.pump();
    expect(ready, isFalse);

    gate.markBootstrapCompleted();
    await tester.pump();
    expect(ready, isTrue);
  });

  testWidgets('dispose resolves all waiting gates false and later router changes cannot reopen them', (tester) async {
    await pumpRouter(tester);
    final bootstrap = gate.whenBootstrapped();
    final navigation = gate.whenReady();
    gate.dispose();
    expect(await bootstrap, isFalse);
    expect(await navigation, isFalse);

    gate.markBootstrapCompleted();
    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    expect(await gate.whenBootstrapped(), isFalse);
    expect(await gate.whenReady(), isFalse);
  });

  testWidgets('creating a replacement gate before disposing the old one clears stale waitingLink and isolates state', (
    tester,
  ) async {
    await pumpRouter(tester);
    final oldGate = gate;
    const oldLink = UserLinkIntent(profileIdentifier: 'old', rawUri: 'https://prismwalls.com/user/old');
    const newLink = UserLinkIntent(profileIdentifier: 'new', rawUri: 'https://prismwalls.com/user/new');
    DeepLinkStartupGate.waitingLink.value = oldLink;
    oldGate.markBootstrapCompleted();
    unawaited(router.replaceAll([const DashboardRoute()]));
    await tester.pumpAndSettle();
    expect(DailyMomentPresentationGate.instance.bootstrapReady, isTrue);

    // Simulate RestartWidget.restartApp: new gate mounts before old gate disposes.
    final nextRouter = StubAppRouter();
    final nextGate = DeepLinkStartupGate(router: nextRouter);
    gate = nextGate;
    expect(DeepLinkStartupGate.waitingLink.value, isNull);
    DeepLinkStartupGate.waitingLink.value = newLink;
    DailyMomentPresentationGate.instance.bootstrapReady = false;

    // Schedule a router change microtask on the old gate, then dispose the old gate.
    unawaited(router.replaceAll([const DashboardRoute()]));
    oldGate.dispose();
    await tester.pump();

    expect(DeepLinkStartupGate.waitingLink.value, same(newLink));
    expect(DailyMomentPresentationGate.instance.bootstrapReady, isFalse);

    // Disposing the active gate clears waitingLink.
    nextGate.dispose();
    expect(DeepLinkStartupGate.waitingLink.value, isNull);
    gate = DeepLinkStartupGate(router: router);
  });
}
