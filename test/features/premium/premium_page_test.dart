import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/creator_walls/domain/creator_walls_flag.dart';
import 'package:Prism/features/premium/views/pages/premium_page.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Store;

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _FakeSession extends Fake implements SessionRepository {
  _FakeSession(this.currentUser);

  @override
  PrismUsersV2 currentUser;

  final StreamController<PrismUsersV2> _users = StreamController<PrismUsersV2>.broadcast();

  @override
  Stream<PrismUsersV2> watchCurrentUser() async* {
    yield currentUser;
    yield* _users.stream;
  }

  @override
  Future<Result<SessionEntity>> replaceCurrentUser(PrismUsersV2 user) async {
    currentUser = user;
    _users.add(user);
    return Result.success(
      SessionEntity(
        userId: user.id,
        loggedIn: user.loggedIn,
        premium: user.premium,
        subscriptionTier: user.subscriptionTier,
      ),
    );
  }
}

void main() {
  late FakeAppAnalytics analytics;
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  const MethodChannel purchasesChannel = MethodChannel('purchases_flutter');

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    app_state.prismUser = profileUser();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      purchasesChannel,
      (_) async => throw PlatformException(code: 'plans-unavailable'),
    );
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    PurchasesService.instance.activeTrial.value = null;
    PurchasesService.instance.activePlan.value = null;
    CreatorWallsFlag.debugEnabled = null;
    app_state.prismUser = app_constants.createGuestPrismUser();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null);
    await getIt.reset();
  });

  // A phone screen: the actions follow the benefits, below the default 800x600 test view's fold. The test font is
  // wider than the app's, so the benefit rows wrap more; the extra 120 points keep the cover banner's page on screen.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(393, 972);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a wallpaper cover banner leads the page and View plans stays above the fold', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();
    expect(tester.widget<CoverMosaic>(find.byType(CoverMosaic)).seed, AppLocalizationsEn().premiumPageTitle);
    expect(
      tester.getBottomLeft(find.byType(CoverMosaic)).dy,
      lessThan(tester.getTopLeft(find.text(AppLocalizationsEn().premiumPageHeadline)).dy),
    );
    expect(find.text(AppLocalizationsEn().premiumPageViewPlans).hitTestable(), findsOneWidget);
  });

  testWidgets('opening Premium waits for the user to view plans', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();

    expect(find.text(AppLocalizationsEn().premiumPageTitle), findsOneWidget);
    expect(find.text(AppLocalizationsEn().premiumPageViewPlans), findsOneWidget);
    // On a short page the action follows the benefits in the content, not in a pinned bottom bar.
    expect(
      tester.getTopLeft(find.text(AppLocalizationsEn().premiumPageViewPlans)).dy - PrismSpace.xl,
      greaterThan(tester.getBottomLeft(find.text(AppLocalizationsEn().premiumBenefitAiClean)).dy),
    );
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar, isNull);
    expect(analytics.events.whereType<PaywallImpressionEvent>(), isEmpty);
  });

  testWidgets('Restore is silent while sign-in is pending or cancelled', (tester) async {
    phone(tester);
    app_state.prismUser = app_constants.createGuestPrismUser();
    final originalSignIn = signedInActionSignIn;
    final pending = Completer<bool>();
    signedInActionSignIn = (_) => pending.future;
    addTearDown(() => signedInActionSignIn = originalSignIn);
    final List<String> played = <String>[];
    const channel = MethodChannel('prism/haptics');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      played.add(call.arguments as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final previousHaptics = PrismHaptics.enabled;
    addTearDown(() => PrismHaptics.enabled = previousHaptics);
    PrismHaptics.enabled = true;
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );

    await tester.tap(find.text(AppLocalizationsEn().accountRestorePurchases));
    await tester.pump();
    expect(played, isEmpty);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(played, isEmpty);
  });

  testWidgets('Premium lists what Pro unlocks and offers to restore purchases', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();

    final AppLocalizationsEn l10n = AppLocalizationsEn();
    expect(find.text(l10n.premiumPageHeadline), findsOneWidget);
    for (final String benefit in <String>[
      l10n.premiumBenefitWalls,
      l10n.premiumBenefitFree,
      l10n.premiumBenefitSpin,
      l10n.premiumBenefitAutomation,
      l10n.premiumBenefitLiveStyles,
      l10n.premiumBenefitAiClean,
    ]) {
      expect(find.text(benefit), findsOneWidget);
    }
    expect(find.text(l10n.accountRestorePurchases), findsOneWidget);
  });

  testWidgets('unavailable native plans leave a persistent retry action', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.tap(find.text(AppLocalizationsEn().premiumPageViewPlans));
    await tester.pumpAndSettle();

    expect(find.text(AppLocalizationsEn().premiumPagePlansUnavailable), findsOneWidget);
    expect(find.text(AppLocalizationsEn().premiumPageTryAgain), findsOneWidget);
    expect(analytics.events.whereType<PaywallImpressionEvent>(), hasLength(1));
    expect(analytics.events.whereType<PaywallResultEvent>(), hasLength(1));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a RevenueCat call that never settles stops loading and offers a retry', (tester) async {
    phone(tester);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      purchasesChannel,
      (_) => Completer<Object?>().future,
    );
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.tap(find.text(AppLocalizationsEn().premiumPageViewPlans));
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();

    expect(find.text(AppLocalizationsEn().premiumPagePlansUnavailable), findsOneWidget);
    expect(find.text(AppLocalizationsEn().premiumPageTryAgain), findsOneWidget);
    expect(analytics.events.whereType<PaywallResultEvent>().single.result, PaywallResultValue.rcError);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('an active trial shows its end date and manage action instead of plans', (tester) async {
    PurchasesService.instance.activeTrial.value = ActiveTrial(
      productId: 'prism_pro_yearly',
      endsAt: DateTime.utc(2026, 11, 8, 10),
      willRenew: true,
    );
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();

    expect(find.text('Trial, ends Nov 8, 2026'), findsOneWidget);
    expect(find.text('Manage subscription'), findsOneWidget);
    expect(find.text('View plans'), findsNothing);
    expect(find.text('Auto-renew is off. You will not be charged when the trial ends.'), findsNothing);
  });

  testWidgets('a trial with auto-renew off says it will not charge', (tester) async {
    PurchasesService.instance.activeTrial.value = ActiveTrial(
      productId: 'prism_pro_yearly',
      endsAt: DateTime.utc(2026, 11, 8, 10),
      willRenew: false,
    );
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();

    expect(find.text('Trial, ends Nov 8, 2026'), findsOneWidget);
    expect(find.text('Auto-renew is off. You will not be charged when the trial ends.'), findsOneWidget);
  });

  testWidgets('a trial that starts while the page is open replaces View plans', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();
    expect(find.text('View plans'), findsOneWidget);

    PurchasesService.instance.activeTrial.value = ActiveTrial(
      productId: 'prism_pro_yearly',
      endsAt: DateTime.utc(2026, 11, 8, 10),
      willRenew: true,
    );
    await tester.pump();

    expect(find.text('View plans'), findsNothing);
    expect(find.text('Trial, ends Nov 8, 2026'), findsOneWidget);
  });

  group('a Pro member with no trial', () {
    Future<void> pumpPro(WidgetTester tester, ActivePlan? plan, {String tier = 'pro', bool loggedIn = true}) async {
      phone(tester);
      app_state.prismUser = profileUser(premium: true, loggedIn: loggedIn)..subscriptionTier = tier;
      PurchasesService.instance.activePlan.value = plan;
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PremiumPage(),
        ),
      );
      await tester.pump();
      expect(find.text('You have Prism Pro'), findsOneWidget);
      expect(find.text('View plans'), findsNothing);
    }

    ActivePlan yearly(Store store, {bool willRenew = true}) =>
        (period: PlanPeriod.annual, billingStore: store, endsAt: DateTime.utc(2099, 3, 4, 10), willRenew: willRenew);

    testWidgets('sees the plan, the renewal date and Manage', (tester) async {
      await pumpPro(tester, yearly(Store.playStore));
      expect(find.text('Yearly plan'), findsOneWidget);
      expect(find.text('Renews Mar 4, 2099'), findsOneWidget);
      expect(find.text('Manage subscription').hitTestable(), findsOneWidget);
      expect(find.text('Restore purchases'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('sees that a cancelled plan ends', (tester) async {
      await pumpPro(tester, yearly(Store.playStore, willRenew: false));
      expect(find.text('Ends Mar 4, 2099. It does not renew.'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final (TargetPlatform platform, Store store, String text) in <(TargetPlatform, Store, String)>[
      (TargetPlatform.android, Store.appStore, 'The App Store bills your Pro plan.'),
      (TargetPlatform.iOS, Store.playStore, 'Google Play bills your Pro plan.'),
    ]) {
      testWidgets('reads which store bills a ${store.name} plan instead of a dead Manage button', (tester) async {
        await pumpPro(tester, yearly(store));
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('Manage subscription'), findsNothing);
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('keeps Manage before RevenueCat answers', (tester) async {
      await pumpPro(tester, null);
      expect(find.text('Manage subscription'), findsOneWidget);
    });

    testWidgets('has nothing to manage with lifetime Pro', (tester) async {
      await pumpPro(tester, null, tier: 'lifetime');
      expect(find.text('Manage subscription'), findsNothing);
    });

    testWidgets('can still restore while signed out', (tester) async {
      await pumpPro(tester, yearly(Store.playStore), loggedIn: false);
      expect(find.text('Restore purchases'), findsOneWidget);
    });
  });

  testWidgets('a Pro plan found to be over brings View plans back while the page is open', (tester) async {
    phone(tester);
    final _FakeSession session = _FakeSession(profileUser(premium: true)..subscriptionTier = 'pro');
    getIt.registerSingleton<SessionRepository>(session);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();
    expect(find.text('You have Prism Pro'), findsOneWidget);

    // RevenueCat answers for the first time: no plan before, no plan now, and the stored Pro is gone.
    app_state.prismUser.premium = false;
    app_state.prismUser.subscriptionTier = 'free';
    await app_state.persistPrismUser();
    await tester.pump();
    await tester.pump();
    expect(find.text('You have Prism Pro'), findsNothing);
    expect(find.text('View plans'), findsOneWidget);
  });

  for (final TargetPlatform platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('every state fits a small phone at large text', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      CreatorWallsFlag.debugEnabled = true;
      ActivePlan plan(PlanPeriod period, Store? store) =>
          (period: period, billingStore: store, endsAt: DateTime.utc(2099, 3, 4, 10), willRenew: false);
      final ActiveTrial trial = ActiveTrial(productId: 'x', endsAt: DateTime.utc(2099, 3, 4, 10), willRenew: false);
      for (final (bool premium, ActivePlan? active, ActiveTrial? running) in <(bool, ActivePlan?, ActiveTrial?)>[
        (false, null, null),
        (true, null, null),
        (true, plan(PlanPeriod.lifetime, null), null),
        (true, plan(PlanPeriod.annual, Store.appStore), null),
        (true, plan(PlanPeriod.annual, Store.playStore), trial),
      ]) {
        app_state.prismUser = profileUser(premium: premium);
        PurchasesService.instance.activePlan.value = active;
        PurchasesService.instance.activeTrial.value = running;
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PremiumPage(),
          ),
        );
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('the Google Play trial rule shows only on Android', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.pump();
    expect(
      find.text(AppLocalizationsEn().premiumTrialPlayRule, skipOffstage: false),
      defaultTargetPlatform == TargetPlatform.android ? findsOneWidget : findsNothing,
    );
  }, variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.android, TargetPlatform.iOS}));

  for (final bool selling in <bool>[true, false]) {
    testWidgets('the creator wall note shows only with creator walls on: $selling', (tester) async {
      phone(tester);
      CreatorWallsFlag.debugEnabled = selling;
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PremiumPage(),
        ),
      );
      await tester.pump();
      expect(find.text('Walls that creators sell still cost coins'), selling ? findsOneWidget : findsNothing);
    });
  }
}
