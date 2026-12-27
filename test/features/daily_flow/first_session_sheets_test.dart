import 'package:Prism/auth/badge_model.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/persistence_runtime.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';

import 'package:Prism/features/badges/domain/repositories/badge_repository.dart';
import 'package:Prism/features/badges/views/widgets/badge_celebrate_host.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/features/daily_flow/views/daily_moment_page.dart';
import 'package:Prism/features/rewards/views/widgets/daily_claim_host.dart';
import 'package:Prism/features/rewards/views/widgets/daily_claim_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/in_memory_local_store.dart';

class _Badges implements BadgeRepository {
  final ValueNotifier<List<EarnedBadge>> queue = ValueNotifier<List<EarnedBadge>>(const <EarnedBadge>[
    EarnedBadge(id: 'creator', coins: 50),
  ]);

  @override
  ValueListenable<List<EarnedBadge>> get unseen => queue;

  @override
  Future<Result<List<Badge>>> check({bool force = false}) async => Result.success(<Badge>[]);

  @override
  void markSeen(String id) => queue.value = const <EarnedBadge>[];
}

/// The session manager is one per process, so one test walks the whole first session.
void main() {
  testWidgets('in the first session the reward and badge sheets wait until a wallpaper was opened', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    PersistenceRuntime.store = InMemoryLocalStore();
    backend.onCall = (_, _) async => <String, Object>{
      ...CoinsTestBackend.claimPayload,
      'todayLocalKey': DateTime.now().toUtc().toIso8601String().substring(0, 10),
      'timezoneOffsetMinutes': 0,
    };
    final _Badges badges = _Badges();
    getIt.registerSingleton<BadgeRepository>(badges);
    final DailyMomentPresentationGate gate = DailyMomentPresentationGate.instance
      ..bootstrapReady = true
      ..launchIntentsReady = true;
    addTearDown(() async {
      gate
        ..bootstrapReady = false
        ..launchIntentsReady = false;
      DailyMomentConfig.enabledOverride = null;
      StartupModalSlot.reset();
      app_state.prismUser = app_constants.createGuestPrismUser();
      CoinsService.instance.resetSession();
      await getIt.reset();
    });
    final AnalyticsSessionManager session = AnalyticsSessionManager.instance
      ..prepareColdSession(scheduleFallbackEmit: false);
    expect(session.sessionNumber, 1);
    await CoinsService.instance.claimDailyLoginAndStreakIfEligible();

    Future<void> pumpHome() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DailyClaimSheetHost(
            onSeeRewards: () {},
            child: BadgeCelebrateHost(
              onSeeRewards: () {},
              child: const Scaffold(body: Text('home')),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
    }

    for (final bool moment in <bool>[true, false]) {
      DailyMomentConfig.enabledOverride = moment;
      await pumpHome();
      expect(find.byType(DailyMomentContent), findsNothing);
      expect(find.byType(DailyClaimSheet), findsNothing);
      expect(find.text('Creator'), findsNothing);
    }

    // Returning from a pushed wallpaper route must show the waiting sheets on the same mounted Home route.
    final NavigatorState navigator = Navigator.of(tester.element(find.text('home')));
    navigator.push<void>(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('wallpaper'))));
    await tester.pumpAndSettle();
    session.recordScreenView('wallpaper_detail');
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(DailyClaimSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(DailyClaimSheet))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Creator'), findsOneWidget);
    Navigator.of(tester.element(find.text('Creator'))).pop();
    await tester.pump(const Duration(seconds: 1));

    DailyMomentConfig.enabledOverride = true;
    await pumpHome();
    expect(find.byType(DailyMomentContent), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
