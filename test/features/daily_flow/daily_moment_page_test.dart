import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/daily_flow/views/daily_moment_page.dart';
import 'package:Prism/features/daily_flow/views/daily_next_up.dart';
import 'package:Prism/features/rewards/views/widgets/streak_rescue_card.dart';
import 'package:Prism/features/streak/data/streak_rescue_service.dart';
import 'package:Prism/l10n/generated/app_localizations_hi.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/covered_dwell.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_daily_moment_repository.dart';
import '../../support/in_memory_local_store.dart';

void main() {
  setUp(() => AnalyticsRuntime.instance = FakeAppAnalytics());
  tearDown(AnalyticsRuntime.reset);

  for (final bool hasStreakReceipt in <bool>[true, false]) {
    testWidgets('base deep link records its selected step once per open with streak receipt $hasStreakReceipt', (
      tester,
    ) async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      final repository = FakeDailyMomentRepository();
      if (!hasStreakReceipt) repository.pendingReceipt = null;

      Widget content() => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(body: DailyMomentContent(repository: repository, deepLink: true)),
        ),
      );

      for (var open = 1; open <= 2; open++) {
        await tester.pumpWidget(content());
        await tester.pump();
        await tester.pump();
        expect(
          analytics.events
              .where((event) => event.eventName == 'daily_moment_deep_link_opened')
              .map((event) => event.toWireParameters()),
          <Map<String, Object?>>[
            for (var index = 0; index < open; index++) {'step': hasStreakReceipt && index == 0 ? 'streak' : 'chest'},
          ],
        );

        await tester.pumpWidget(content());
        repository.balance = 150;
        await tester.pump();
        await tester.tap(find.text(hasStreakReceipt && open == 1 ? 'Continue' : 'Open for 20 coins'));
        await tester.pump();
        await tester.pump();
        expect(analytics.events.where((event) => event.eventName == 'daily_moment_deep_link_opened'), hasLength(open));
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  testWidgets('explicit deep link records its requested step once', (tester) async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: DailyMomentContent(
              repository: FakeDailyMomentRepository(),
              deepLink: true,
              requestedStep: DailyMomentStep.spin,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      analytics.events.where((event) => event.eventName == 'daily_moment_deep_link_opened').single.toWireParameters(),
      <String, Object?>{'step': 'spin'},
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('full paid action wraps at three times text size with reduced motion', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = FakeDailyMomentRepository();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(3), disableAnimations: true),
          child: Scaffold(
            body: DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    final action = find.text('Open for 20 coins');
    expect(action, findsOneWidget);
    expect(tester.getSize(action).height, greaterThan(60));
    expect(repository.calls, <String>['refresh']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final failChest in [false, true]) {
    testWidgets('all daily actions stay visible at 3x text with chest failure $failChest', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeDailyMomentRepository();
      if (failChest) repository.pendingChest = Completer<DailyChestResult>()..complete(const ChestFailed('offline'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(3), disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(body: DailyMomentContent(repository: repository)),
        ),
      );
      await tester.pump();
      repository.balance = 120;
      await tester.pump();
      await tester.pump();
      expect(find.text('Balance: 120 coins'), findsOneWidget);
      final labels = failChest
          ? ['Continue', 'Open for 20 coins', 'Try again']
          : ['Continue', 'Open for 20 coins', 'Continue', 'Take free spin', 'Continue', 'Done'];
      for (var index = 0; index < labels.length; index++) {
        final label = find.text(labels[index]);
        expect(label, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(label);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.overflow, TextOverflow.visible);
        expect(paragraph.maxLines, isNull);
        expect(tester.takeException(), isNull);
        if (index < labels.length - 1) {
          // The action sits in the content, so at 3x text it can be below the fold.
          await tester.ensureVisible(label);
          await tester.tap(label);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the hero is a cover mosaic carrying Glint, not a bare halo', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(body: DailyMomentContent(repository: FakeDailyMomentRepository())),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(CoverMosaic), findsOneWidget);
    expect(find.byType(GlintHalo), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('time under a sheet counts for neither the daily moment nor its step', (tester) async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final Stopwatch total = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DailyMomentContent(repository: FakeDailyMomentRepository(), requestedStep: DailyMomentStep.chest),
        ),
      ),
    );
    await tester.pump();
    final int covered = await coverWithSheet(tester, find.byType(DailyMomentContent));
    await tester.pumpWidget(const SizedBox.shrink());
    final int step = analytics.events.whereType<DailyMomentStepDwellEvent>().last.durationMs;
    expectDwellExcludes(step, coveredMs: covered, total: total);
    final int? session = analytics.events.whereType<DailyMomentStoppedEarlyEvent>().single.durationMs;
    expectDwellExcludes(session, coveredMs: covered, total: total);
  });

  Future<void> pumpMoment(WidgetTester tester, DailyMomentContent content) async {
    tester.view.physicalSize = const Size(393, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(393, 1200), disableAnimations: true),
          child: Scaffold(body: content),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  StreakClaimResult brokenClaim(int previous) => StreakClaimResult.fromPayload(<String, dynamic>{
    'claimed': true,
    'totalReward': 3,
    'streakCount': 1,
    'previousStreakCount': previous,
    'streakBroken': true,
  });

  testWidgets('a broken long streak says so and can be restored in the moment', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'account';
    CoinsService.instance.balanceNotifier.value = kStreakRescueCost;
    addTearDown(() {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    int calls = 0;
    final repository = FakeDailyMomentRepository()..pendingReceipt = brokenClaim(23);
    await pumpMoment(
      tester,
      DailyMomentContent(
        repository: repository,
        rescueService: StreakRescueService(
          settings: SettingsLocalDataSource(InMemoryLocalStore()),
          refreshBalance: () async {},
          call: (_) async {
            calls++;
            return <String, dynamic>{'success': true, 'streakCount': 24};
          },
        ),
      ),
    );
    expect(find.text('Your streak reset'), findsOneWidget);
    expect(find.text('You were on 23 days. Start again today, +3 coins.'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await tester.pump();
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Your streak is back'), findsOneWidget);
    expect(find.text('You are on 24 days again.'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a broken short streak says so without an offer the server refuses', (tester) async {
    await pumpMoment(
      tester,
      DailyMomentContent(repository: FakeDailyMomentRepository()..pendingReceipt = brokenClaim(6)),
    );
    expect(find.text('Your streak reset'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
    expect(find.text('Buy coins'), findsNothing);
    expect(find.text('Earn coins'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a paid chest says when it becomes free, and a short balance offers coins', (tester) async {
    final repository = FakeDailyMomentRepository();
    await pumpMoment(tester, DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest));
    expect(find.text('20 coins, or free after 2 more quests'), findsOneWidget);
    expect(find.text('Open for 20 coins'), findsOneWidget);
    repository.balance = 4;
    await tester.pump();
    await tester.pump();
    expect(find.text('You have 4. You need 20.\n20 coins, or free after 2 more quests'), findsOneWidget);
    expect(find.text('Get coins'), findsOneWidget);
    expect(find.text('Open for 20 coins'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Get coins after a UTC rollover loads the new chest first', (tester) async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 23, 59)
      ..balance = 4;
    await pumpMoment(tester, DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest));
    repository
      ..clock = DateTime.utc(2026, 12, 25)
      ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 20)
      ..pendingRefresh = Completer<void>();
    await tester.tap(find.text('Get coins'));
    await tester.tap(find.text('Get coins'));
    repository.pendingRefresh!.complete();
    await tester.pump();
    await tester.pump();
    expect(repository.calls, <String>['refresh', 'refresh']);
    expect(analytics.events.whereType<DailyMomentActionEvent>().map((event) => event.action), <String>[
      'get_coins_tapped',
    ]);
    expect(find.text('Open free chest'), findsOneWidget);
    expect(find.text('Get coins'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a second Get coins tap never offers coins for a chest that just became free', (tester) async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 23, 59)
      ..balance = 4;
    await pumpMoment(tester, DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest));
    repository
      ..clock = DateTime.utc(2026, 12, 25)
      ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 20);
    // The refresh lands between the taps, before the button rebuilds.
    await tester.tap(find.text('Get coins'));
    await tester.tap(find.text('Get coins'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Open free chest'), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(DailyMomentContent)))!.isCurrent, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the countdowns follow the clock while the last page stays open', (tester) async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 20)
      ..pendingReceipt = null
      ..chest = const DailyChestStatus(opened: true, questsLeft: 2, price: 20)
      ..freeSpinAvailable = false;
    await pumpMoment(tester, DailyMomentContent(repository: repository));
    await tester.pump();
    expect(find.text('Next daily chest in 4h 0m'), findsOneWidget);
    repository.clock = DateTime.utc(2026, 12, 24, 20, 10);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Next daily chest in 3h 50m'), findsOneWidget);
    repository.clock = DateTime.utc(2026, 12, 24, 21);
    for (final state in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(find.text('Next daily chest in 3h 0m'), findsOneWidget);
    repository
      ..clock = DateTime.utc(2026, 12, 25, 0, 1)
      ..chest = null;
    await tester.pump(const Duration(minutes: 1));
    expect(find.textContaining('Next daily chest in'), findsNothing);
    expect(find.text('Next Wall of the Day in 3h 29m'), findsOneWidget);
    repository.clock = DateTime.utc(2026, 12, 25, 3, 31);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Next Wall of the Day in 23h 59m'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a last page reached after the reset does not count down past the chest that is ready', (tester) async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 23, 59)
      ..freeSpinAvailable = false;
    await pumpMoment(tester, DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest));
    await tester.tap(find.text('Open for 20 coins'));
    await tester.pump();
    await tester.pump();
    repository.clock = DateTime.utc(2026, 12, 25);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Next Wall of the Day in'), findsOneWidget);
    expect(find.textContaining('Next daily chest in'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the last page says what comes next', (tester) async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 20)
      ..pendingReceipt = null
      ..chest = const DailyChestStatus(opened: true, questsLeft: 2, price: 20)
      ..freeSpinAvailable = false
      ..newWalls = 5;
    await pumpMoment(tester, DailyMomentContent(repository: repository));
    await tester.pump();
    expect(find.text('Today is complete'), findsOneWidget);
    expect(find.text('Next daily chest in 4h 0m'), findsOneWidget);
    expect(find.text('Next Wall of the Day in 7h 30m'), findsOneWidget);
    expect(find.text('5 new walls since your last visit'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the streak done leaves the rest for a later visit', (tester) async {
    final repository = FakeDailyMomentRepository();
    await pumpMoment(tester, DailyMomentContent(repository: repository));
    expect(repository.unfinished, <String>['account']);
    expect(repository.shownCount, 1);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Open for 20 coins'), findsOneWidget);
    expect(repository.shownCount, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('the next Wall of the Day is the next 03:30 UTC', () {
    expect(nextWallOfTheDay(DateTime.utc(2026, 12, 25, 3, 29)), DateTime.utc(2026, 12, 25, 3, 30));
    expect(nextWallOfTheDay(DateTime.utc(2026, 12, 25, 3, 30)), DateTime.utc(2026, 12, 26, 3, 30));
    expect(nextWallOfTheDay(DateTime.utc(2026, 12, 31, 20)), DateTime.utc(2027, 1, 1, 3, 30));
  });

  testWidgets('streak rescue ignores double tap, dispose mid-call, and account switch mid-call', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'account';
    CoinsService.instance.balanceNotifier.value = kStreakRescueCost;
    addTearDown(() {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });

    // Double tap and dispose mid-call.
    int calls = 0;
    Completer<Map<String, dynamic>> pending = Completer<Map<String, dynamic>>();
    final repository = FakeDailyMomentRepository()..pendingReceipt = brokenClaim(14);
    await pumpMoment(
      tester,
      DailyMomentContent(
        repository: repository,
        rescueService: StreakRescueService(
          settings: SettingsLocalDataSource(InMemoryLocalStore()),
          refreshBalance: () async {},
          call: (_) {
            calls++;
            return pending.future;
          },
        ),
      ),
    );
    await tester.tap(find.text('Restore'));
    await tester.pump();
    await tester.tap(find.byType(StreakRescueCard));
    await tester.pump();
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(<String, dynamic>{'success': true, 'streakCount': 15});
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Account switch while restore is in flight does not apply stale outcome or mark the new account.
    pending = Completer<Map<String, dynamic>>();
    final repo2 = FakeDailyMomentRepository()..pendingReceipt = brokenClaim(14);
    await pumpMoment(
      tester,
      DailyMomentContent(
        repository: repo2,
        rescueService: StreakRescueService(
          settings: SettingsLocalDataSource(InMemoryLocalStore()),
          refreshBalance: () async {},
          call: (_) => pending.future,
        ),
      ),
    );
    await tester.tap(find.text('Restore'));
    await tester.pump();
    repo2.accountId = 'other';
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'other';
    await tester.pump();
    pending.complete(<String, dynamic>{'success': false, 'insufficientBalance': true});
    await tester.pump();
    await tester.pump();
    expect(find.text('This reward is no longer available today.'), findsOneWidget);
    expect(repo2.shownAccounts, everyElement('account'));
    expect(repo2.unfinished, everyElement('account'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a throwing restore clears busy state so buttons work again', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'account';
    CoinsService.instance.balanceNotifier.value = kStreakRescueCost;
    addTearDown(() {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    await pumpMoment(
      tester,
      DailyMomentContent(
        repository: FakeDailyMomentRepository()..pendingReceipt = brokenClaim(14),
        rescueService: _ThrowingRescue(),
      ),
    );
    await tester.tap(find.text('Restore'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Restore'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Open for 20 coins'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a day that ends right after the streak keeps its later visit, and analytics fire once per step', (
    tester,
  ) async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final repository = FakeDailyMomentRepository()
      ..pendingReceipt = brokenClaim(10)
      ..chest = const DailyChestStatus(opened: true, questsLeft: 0, price: 20)
      ..freeSpinAvailable = false;
    await pumpMoment(tester, DailyMomentContent(repository: repository));
    expect(repository.shownCount, 1);
    expect(repository.unfinished, <String>['account']);
    expect(analytics.events.whereType<StreakRescueOfferedEvent>(), hasLength(1));
    expect(analytics.events.whereType<DailyMomentStepDoneEvent>(), hasLength(1));

    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Today is complete'), findsOneWidget);
    expect(repository.shownCount, 1, reason: 'the next chest can come the same local day');
    expect(analytics.events.whereType<StreakRescueOfferedEvent>(), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('paid chest with zero quests left never says free after 0 more quests', (tester) async {
    final repository = FakeDailyMomentRepository()
      ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 20)
      ..serverBalance = 4
      ..pendingChest = (Completer<DailyChestResult>()
        ..complete(const ChestRefused(ChestRefusal.insufficientBalance, price: 20)));
    await pumpMoment(tester, DailyMomentContent(repository: repository, requestedStep: DailyMomentStep.chest));
    await tester.tap(find.text('Open free chest'));
    await tester.pump();
    await tester.pump();
    expect(find.text('You have 4. You need 20.'), findsOneWidget);
    expect(find.textContaining('0 more quests'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('DailyNextUp handles offline count failure and fits at 320 px and 3x text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final offlineRepo = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 20)
      ..chest = const DailyChestStatus(opened: true, questsLeft: 0, price: 20)
      ..failNewWalls = true;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 900), textScaler: TextScaler.linear(3), disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              child: DailyNextUp(repository: offlineRepo, onSeeNewWalls: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Next daily chest in 4h 0m'), findsOneWidget);
    expect(find.text('Next Wall of the Day in 7h 30m'), findsOneWidget);
    expect(find.text('See new walls'), findsNothing);

    final onlineRepo = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 12, 24, 20)
      ..newWalls = 12;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 900), textScaler: TextScaler.linear(3), disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              child: DailyNextUp(key: const ValueKey<String>('online'), repository: onlineRepo, onSeeNewWalls: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('12 new walls since your last visit'), findsOneWidget);
    expect(find.text('See new walls'), findsOneWidget);
  });

  test('Hindi daily next-up strings use masculine wallpaper grammar and plural zero form', () {
    final AppLocalizationsHi hi = AppLocalizationsHi();
    expect(hi.dailyMomentNextWotd('4h 0m'), 'दिन का अगला वॉलपेपर 4h 0m में');
    expect(hi.dailyMomentNewWalls(0), 'आपकी पिछली विज़िट के बाद 0 नए वॉलपेपर');
    expect(hi.dailyMomentNewWalls(1), 'आपकी पिछली विज़िट के बाद 1 नया वॉलपेपर');
  });
}

class _ThrowingRescue extends StreakRescueService {
  _ThrowingRescue() : super(call: (_) async => <String, dynamic>{});

  @override
  Future<StreakRescueResult> restore() async => throw StateError('boom');
}
