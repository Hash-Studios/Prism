// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/auth_navigation_continuation.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_startup_gate.dart';
import 'package:Prism/core/router/route_guards.dart';
import 'package:Prism/core/startup/app_launch_clock.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_pickers.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/android_widget_pin_channel.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/features/ios_widgets/views/widget_guide_sheet.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/onboarding_v2/src/utils/waiting_link.dart';
import 'package:Prism/features/onboarding_v2/src/views/onboarding_v2_shell.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/creator_card.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_copy.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_primary_button.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_progress_indicator.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_skip_button.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/welcome_background.dart';
import 'package:Prism/features/startup/services/notification_permission_prompt_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_design/prism_design.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../support/app_fonts.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

class _MockOnboardingBloc extends MockBloc<OnboardingV2Event, OnboardingV2State> implements OnboardingV2Bloc {}

class _ShellRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(path: '/', page: OnboardingV2ShellRoute.page),
    AutoRoute(
      path: '/splash',
      page: PageInfo(SplashWidgetRoute.name, builder: (_) => const Text('Home comes next')),
    ),
    AutoRoute(
      path: '/auto-rotate',
      page: PageInfo(AutoRotateRoute.name, builder: (_) => const Text('Auto-rotate screen')),
    ),
    AutoRoute(
      path: '/ios-shortcuts',
      page: PageInfo(IosShortcutsGuideRoute.name, builder: (_) => const Text('Shortcuts screen')),
    ),
  ];
}

class _MockDropProvider extends Mock implements RitualDropCandidateProvider {}

class _MockStackRouter extends Mock implements StackRouter {}

class _PushedOnboardingRouter extends RootStackRouter {
  @override
  List<AutoRouteGuard> get guards => const <AutoRouteGuard>[PlatformAccountGuard()];

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/dashboard',
      initial: true,
      page: PageInfo(DashboardRoute.name, builder: (_) => const Text('Dashboard screen')),
    ),
    AutoRoute(
      path: '/shop',
      page: PageInfo(ShopRoute.name, builder: (_) => const Text('Shop screen')),
    ),
    AutoRoute(
      path: '/onboarding/v2',
      page: PageInfo(OnboardingV2ShellRoute.name, builder: (_) => const OnboardingV2Shell()),
    ),
  ];
}

class _FailingSetLocalStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) => Future<void>.error(StateError('disk full'));
}

class _FakeUrlLauncher extends UrlLauncherPlatform {
  final List<String> launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

const MethodChannel _hapticsChannel = MethodChannel('prism/haptics');
const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockOnboardingBloc bloc;
  late StreamController<OnboardingV2State> states;
  late FakeAppAnalytics analytics;
  late SettingsLocalDataSource settings;
  late _FakeUrlLauncher urlLauncher;
  late UrlLauncherPlatform originalUrlLauncher;
  final List<String> toasts = <String>[];

  setUpAll(() {
    registerFallbackValue(const OnboardingV2Event.started());
    registerFallbackValue(DateTime.utc(2026));
  });

  setUp(() {
    toasts.clear();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    PrismHaptics.enabled = false;
    IosWallpaperGuideSession.shown = false;
    originalUrlLauncher = UrlLauncherPlatform.instance;
    urlLauncher = _FakeUrlLauncher();
    UrlLauncherPlatform.instance = urlLauncher;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _hapticsChannel,
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, (
      call,
    ) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    bloc = _MockOnboardingBloc();
    states = StreamController<OnboardingV2State>.broadcast();
    when(() => bloc.close()).thenAnswer((_) async {});
    getIt.registerSingleton<OnboardingV2Bloc>(bloc);
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
  });

  tearDown(() async {
    UrlLauncherPlatform.instance = originalUrlLauncher;
    DeepLinkStartupGate.waitingLink.value = null;
    AnalyticsRuntime.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_hapticsChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
    await states.close();
    await getIt.reset();
  });

  Future<void> pumpShell(
    WidgetTester tester,
    OnboardingV2State initial, {
    Locale locale = const Locale('en'),
    Future<WaitingLink?> Function(DeepLinkActionEntity? action)? resolveLink,
    Size size = const Size(393, 852),
    FakeViewPadding padding = FakeViewPadding.zero,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
    addTearDown(tester.view.reset);
    whenListen(bloc, states.stream, initialState: initial);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: OnboardingV2Shell(resolveLink: resolveLink),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  OnboardingV2State wallpaperStep({
    FirstWallpaperStatus status = FirstWallpaperStatus.loading,
    String? errorCode,
    WallpaperTarget? target,
    OnboardingWallpaperVm? wallpaper = const OnboardingWallpaperVm(
      fullUrl: '/tmp/starter-sunset.jpg',
      thumbnailUrl: '',
      sourceCategory: '',
      wallpaperId: 'starter-sunset',
      wallpaperSource: WallpaperSource.prism,
    ),
  }) => OnboardingV2State.initial().copyWith(
    step: OnboardingV2Step.firstWallpaper,
    wallpaperData: OnboardingWallpaperData(wallpaper: wallpaper, status: status, errorCode: errorCode, target: target),
  );

  Future<void> emit(WidgetTester tester, OnboardingV2State state) async {
    states.add(state);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Lets the toast timer run out so no timer outlives the test.
  Future<void> settleToasts(WidgetTester tester) => tester.pump(const Duration(seconds: 2));

  group('sign-in step', () {
    testWidgets('names the Terms and the Privacy policy and opens both links', (tester) async {
      await pumpShell(tester, OnboardingV2State.initial());

      final row = tester.widget<RichText>(
        find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith('By continuing')),
      );
      expect(row.text.toPlainText(), 'By continuing you agree to the Terms and Privacy policy');
      final spans = <TextSpan>[];
      row.text.visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      (spans.singleWhere((s) => s.text == 'Terms').recognizer! as TapGestureRecognizer).onTap!();
      (spans.singleWhere((s) => s.text == 'Privacy policy').recognizer! as TapGestureRecognizer).onTap!();
      await tester.pump();

      expect(urlLauncher.launched, <String>[OnboardingV2Config.termsUrl, OnboardingV2Config.privacyUrl]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the first button records the agreement once', (tester) async {
      await pumpShell(tester, OnboardingV2State.initial());
      expect(settings.get<bool>(OnboardingV2Config.termsAcceptedKey, defaultValue: false), isFalse);

      await tester.tap(find.text('Browse without an account'));
      await tester.tap(find.text('Browse without an account'));
      await tester.pump();

      expect(analytics.events.where((e) => e.eventName == 'terms_accepted'), hasLength(1));
      expect(analytics.events.first.eventName, 'terms_accepted');
      expect(settings.get<bool>(OnboardingV2Config.termsAcceptedKey, defaultValue: false), isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a failed settings write still records terms_accepted only once without throwing', (tester) async {
      await getIt.unregister<SettingsLocalDataSource>();
      final _FailingSetLocalStore failingStore = _FailingSetLocalStore();
      settings = SettingsLocalDataSource(failingStore);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      await pumpShell(tester, OnboardingV2State.initial());

      await tester.tap(find.text('Browse without an account'));
      await tester.tap(find.text('Browse without an account'));
      await tester.pump();

      expect(analytics.events.where((e) => e.eventName == 'terms_accepted'), hasLength(1));
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a phone that already accepted the terms does not record terms_accepted again', (tester) async {
      await settings.set(OnboardingV2Config.termsAcceptedKey, true);
      await pumpShell(tester, OnboardingV2State.initial());

      await tester.tap(find.text('Browse without an account'));
      await tester.pump();

      expect(analytics.events.where((e) => e.eventName == 'terms_accepted'), isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Android starts the guest path', (tester) async {
      await pumpShell(tester, OnboardingV2State.initial());

      await tester.tap(find.text('Browse without an account'));
      await tester.pump();

      verify(() => bloc.add(const OnboardingV2Event.guestBrowseStarted())).called(1);
      expect(analytics.events.map((e) => e.eventName), contains('browse_as_guest_tapped'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  for (final bool pushed in <bool>[true, false]) {
    testWidgets(
      'Back on the welcome page ${pushed ? 'returns to the page under it' : 'leaves the app when it is first'}',
      (tester) async {
        final List<String> platformCalls = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          platformCalls.add(call.method);
          return null;
        });
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final _MockStackRouter router = _MockStackRouter();
        when(router.canPop).thenReturn(pushed);
        final OnboardingV2State initial = OnboardingV2State.initial();
        whenListen(bloc, states.stream, initialState: initial);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StackRouterScope(controller: router, stateHash: 0, child: const OnboardingV2Shell()),
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        await emit(tester, initial.copyWith(navRequest: OnboardingV2NavRequest.exitApp));

        if (pushed) {
          verify(() => router.pop()).called(1);
        } else {
          verifyNever(() => router.pop());
        }
        expect(platformCalls.contains('SystemNavigator.pop'), !pushed);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'system Back on a pushed welcome page pops once, does not exit the app, and cancels pending auth navigation',
    (tester) async {
      final List<String> platformCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      app_state.prismUser = app_constants.createGuestPrismUser();
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

      final OnboardingV2State initial = OnboardingV2State.initial();
      int stepBackCalls = 0;
      whenListen(bloc, states.stream, initialState: initial);
      when(() => bloc.add(const OnboardingV2Event.stepBack())).thenAnswer((_) {
        stepBackCalls++;
        // Matches real OnboardingV2Bloc._onStepBack: emits exitApp and resets navRequest to null.
        states.add(initial.copyWith(navRequest: OnboardingV2NavRequest.exitApp));
        states.add(initial.copyWith(navRequest: null));
      });

      final _PushedOnboardingRouter router = _PushedOnboardingRouter();
      final AuthNavigationContinuation continuation = AuthNavigationContinuation.of(router)..markBootstrapCompleted();
      addTearDown(() {
        continuation.dispose();
        router.dispose();
      });

      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dashboard screen'), findsOneWidget);

      unawaited(router.pushPath('/shop'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(router.current.name, OnboardingV2ShellRoute.name);
      final Future<bool> pendingOutcome = continuation.pendingNavigation!;

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(stepBackCalls, 1);
      expect(router.current.name, DashboardRoute.name);
      expect(find.text('Dashboard screen'), findsOneWidget);
      expect(platformCalls, isNot(contains('SystemNavigator.pop')));
      expect(await pendingOutcome, isFalse);
      expect(continuation.pendingNavigation, isNull);

      // A later unrelated sign-in must not reopen the cancelled Shop destination.
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'u1'
        ..loggedIn = true;
      await tester.pumpAndSettle();
      expect(router.current.name, DashboardRoute.name);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  group('AI step copy', () {
    testWidgets('no longer tells the user to tap a button that does not exist', (tester) async {
      final initial = OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate);
      await pumpShell(tester, initial);

      await emit(
        tester,
        initial.copyWith(
          aiData: initial.aiData.copyWith(status: AiGenerateStatus.success, imageUrl: '', thumbnailUrl: ''),
        ),
      );

      expect(find.text('looking good! opening your wallpaper'), findsOneWidget);
      expect(find.textContaining('use this wallpaper'), findsNothing);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('generated wallpaper category', () {
    testWidgets('keeps a generated style localized when a retry fails and the prior wallpaper remains', (tester) async {
      final state = wallpaperStep().copyWith(
        wallpaperData: const OnboardingWallpaperData(
          status: FirstWallpaperStatus.failure,
          wallpaper: OnboardingWallpaperVm(
            fullUrl: 'generated-image',
            thumbnailUrl: '',
            sourceCategory: 'Abstract',
            aiStyle: AiStylePreset.abstract,
          ),
        ),
        aiData: OnboardingAiData.initial().copyWith(
          status: AiGenerateStatus.failure,
          imageUrl: null,
          stylePreset: AiStylePreset.abstract,
        ),
      );
      await pumpShell(tester, state, locale: const Locale('de'));

      expect(
        find.text('Wir haben dieses Hintergrundbild passend zu deinem Interesse an Abstrakt ausgewählt.'),
        findsOneWidget,
      );
      expect(find.textContaining('Abstract'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('localizes the generated style on F4', (tester) async {
      final state = wallpaperStep().copyWith(
        wallpaperData: const OnboardingWallpaperData(
          status: FirstWallpaperStatus.idle,
          wallpaper: OnboardingWallpaperVm(
            fullUrl: 'generated-image',
            thumbnailUrl: '',
            sourceCategory: 'Abstract',
            aiStyle: AiStylePreset.abstract,
          ),
        ),
        aiData: OnboardingAiData.initial().copyWith(
          status: AiGenerateStatus.success,
          imageUrl: 'generated-image',
          stylePreset: AiStylePreset.abstract,
        ),
      );
      final displayedWallpaper = state.wallpaperData.wallpaper;
      await pumpShell(tester, state, locale: const Locale('de'));

      expect(
        find.text('Wir haben dieses Hintergrundbild passend zu deinem Interesse an Abstrakt ausgewählt.'),
        findsOneWidget,
      );
      expect(find.textContaining('Abstract'), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('hi'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OnboardingV2Shell(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('आपकी एब्स्ट्रैक्ट में रुचि के आधार पर हमने यह वॉलपेपर चुना है'), findsOneWidget);
      expect(find.textContaining('Abstract'), findsNothing);
      expect(identical(bloc.state.wallpaperData.wallpaper, displayedWallpaper), isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('preserves the displayed wallpaper category when it is not the generated image', (tester) async {
      final state = wallpaperStep().copyWith(
        wallpaperData: const OnboardingWallpaperData(
          status: FirstWallpaperStatus.idle,
          wallpaper: OnboardingWallpaperVm(
            fullUrl: 'recommended-image',
            thumbnailUrl: '',
            sourceCategory: 'Creator picks',
          ),
        ),
        aiData: OnboardingAiData.initial().copyWith(
          status: AiGenerateStatus.success,
          imageUrl: 'different-generated-image',
          stylePreset: AiStylePreset.abstract,
        ),
      );
      await pumpShell(tester, state, locale: const Locale('de'));

      expect(
        find.text('Wir haben dieses Hintergrundbild passend zu deinem Interesse an Creator picks ausgewählt.'),
        findsOneWidget,
      );
      expect(find.textContaining('Abstract'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('first wallpaper failure', () {
    testWidgets('Android shows a message with Try again and the button works again', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.failure, errorCode: 'image-too-large'));

      expect(find.text("Couldn't set your wallpaper. Try again or skip."), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperActionRequested())).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS says it could not save and offers Try again', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.failure));

      expect(find.text("Couldn't save your wallpaper. Try again or skip."), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS with Photos access off points to Settings', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.failure, errorCode: photosPermissionDeniedCode));

      expect(find.text('Allow Prism to add photos in Settings to save wallpapers.'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);

      expect(find.text('Save to photos'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Open settings'), findsNothing);
      await tester.tap(find.text('Continue'));
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a refused wallpaper says that another one took its place', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(
        tester,
        wallpaperStep(status: FirstWallpaperStatus.failure, errorCode: FirstWallpaperService.originalUnavailable),
      );

      expect(toasts, <String>["That wallpaper isn't available. Here is one you can use."]);
      expect(find.text('Try again'), findsNothing);
      await tester.tap(find.text('Set as wallpaper'));
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperActionRequested())).called(1);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('with no wallpaper at all the button says Continue, not Set', (tester) async {
      await pumpShell(tester, wallpaperStep(status: FirstWallpaperStatus.idle, wallpaper: null));

      expect(find.text('Set as wallpaper'), findsNothing);
      expect(find.text('Continue'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a failure on another step shows nothing', (tester) async {
      await pumpShell(tester, OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate));

      await emit(
        tester,
        OnboardingV2State.initial().copyWith(
          step: OnboardingV2Step.aiGenerate,
          wallpaperData: const OnboardingWallpaperData(status: FirstWallpaperStatus.failure),
        ),
      );

      expect(find.byType(SnackBar), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('first wallpaper success', () {
    testWidgets('Android names the home and lock screens and moves on', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.success, target: WallpaperTarget.both));
      await tester.pump(const Duration(milliseconds: 50));

      expect(toasts, <String>['Wallpaper set on your home and lock screens.']);
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Android names the single screen when the device cannot set both', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.success, target: WallpaperTarget.home));

      expect(toasts, <String>['Wallpaper set on your home screen.']);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final bool linkWaiting in <bool>[false, true]) {
      testWidgets('the paywall ${linkWaiting ? 'waits for a link' : 'opens before the next step'}', (tester) async {
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..loggedIn = true
          ..id = 'new-user';
        final paywall = Completer<PaywallResultValue>();
        final List<String> sources = <String>[];
        FirstWallpaperPaywall.presentOverride = (_, source) {
          sources.add(source);
          return paywall.future;
        };
        addTearDown(() {
          FirstWallpaperPaywall.presentOverride = null;
          app_state.prismUser = app_constants.createGuestPrismUser();
        });
        await pumpShell(tester, wallpaperStep());
        final success = wallpaperStep(status: FirstWallpaperStatus.success).copyWith(linkWaiting: linkWaiting);
        when(() => bloc.state).thenReturn(success);
        await emit(tester, success);

        expect(sources, linkWaiting ? isEmpty : <String>['onboarding_first_wallpaper']);
        if (!linkWaiting) {
          verifyNever(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued()));
          paywall.complete(PaywallResultValue.cancelled);
          await tester.pump();
        }
        verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
        expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), linkWaiting);
        await settleToasts(tester);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('going back during the paywall load cancels advancing onboarding', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'new-user';
      final paywall = Completer<PaywallResultValue>();
      FirstWallpaperPaywall.presentOverride = (_, _) => paywall.future;
      addTearDown(() {
        FirstWallpaperPaywall.presentOverride = null;
        app_state.prismUser = app_constants.createGuestPrismUser();
        if (!paywall.isCompleted) paywall.complete(PaywallResultValue.notPresented);
      });
      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);

      final backToInterests = success.copyWith(step: OnboardingV2Step.interests);
      when(() => bloc.state).thenReturn(backToInterests);
      await emit(tester, backToInterests);

      paywall.complete(PaywallResultValue.notPresented);
      await tester.pump();
      verifyNever(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued()));
      expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('returning to firstWallpaper after the paywall already showed does not open it twice', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'new-user';
      final List<String> sources = <String>[];
      FirstWallpaperPaywall.presentOverride = (_, source) async {
        sources.add(source);
        return PaywallResultValue.cancelled;
      };
      addTearDown(() {
        FirstWallpaperPaywall.presentOverride = null;
        app_state.prismUser = app_constants.createGuestPrismUser();
      });
      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);
      expect(sources, <String>['onboarding_first_wallpaper']);

      final retryIdle = wallpaperStep(status: FirstWallpaperStatus.idle);
      when(() => bloc.state).thenReturn(retryIdle);
      await emit(tester, retryIdle);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);

      expect(sources, <String>['onboarding_first_wallpaper']);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the ritual opens the widget guide after its sheet closes, then goes on without the paywall', (
      tester,
    ) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'new-user';
      IosWallpaperGuideSession.shown = true;
      First48hRitualConfig.enabledOverride = true;
      final List<String> paywalls = <String>[];
      FirstWallpaperPaywall.presentOverride = (_, source) async {
        paywalls.add(source);
        return PaywallResultValue.cancelled;
      };
      addTearDown(() {
        First48hRitualConfig.resetOverrides();
        FirstWallpaperPaywall.presentOverride = null;
        app_state.prismUser = app_constants.createGuestPrismUser();
      });
      final drops = _MockDropProvider();
      when(
        () => drops.prepareDrop(
          ritualDay: any(named: 'ritualDay'),
          unlockAtUtc: any(named: 'unlockAtUtc'),
          tasteTags: any(named: 'tasteTags'),
          fallbackStyleLabel: any(named: 'fallbackStyleLabel'),
          excludeWallpaperIds: any(named: 'excludeWallpaperIds'),
        ),
      ).thenAnswer((_) async => null);
      final ritual = First48hRitualCubit(First48hRitualStore(settings), drops);
      addTearDown(ritual.close);
      getIt.registerSingleton<First48hRitualCubit>(ritual);

      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);
      expect(find.byType(RitualSetupCard), findsOneWidget);

      await tester.tap(find.text('Show me how'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RitualSetupCard), findsNothing);
      expect(find.byType(WidgetGuideSheet), findsOneWidget);
      expect(ritual.state.setupHookType, RitualSetupHookType.iosWidget);
      expect(ritual.state.setupHookCompleted, isTrue);
      verifyNever(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued()));

      Navigator.of(tester.element(find.byType(WidgetGuideSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
      expect(paywalls, isEmpty);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    late List<String> paywalls;

    /// Signs in and turns the ritual on, with no drop to show. [paywalls] records each paywall that opens.
    First48hRitualCubit startRitual({SettingsLocalDataSource? store}) {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'new-user';
      IosWallpaperGuideSession.shown = true;
      First48hRitualConfig.enabledOverride = true;
      paywalls = <String>[];
      FirstWallpaperPaywall.presentOverride = (_, source) async {
        paywalls.add(source);
        return PaywallResultValue.cancelled;
      };
      final drops = _MockDropProvider();
      when(
        () => drops.prepareDrop(
          ritualDay: any(named: 'ritualDay'),
          unlockAtUtc: any(named: 'unlockAtUtc'),
          tasteTags: any(named: 'tasteTags'),
          fallbackStyleLabel: any(named: 'fallbackStyleLabel'),
          excludeWallpaperIds: any(named: 'excludeWallpaperIds'),
        ),
      ).thenAnswer((_) async => null);
      final ritual = First48hRitualCubit(First48hRitualStore(store ?? settings), drops);
      getIt.registerSingleton<First48hRitualCubit>(ritual);
      addTearDown(() async {
        await ritual.close();
        First48hRitualConfig.resetOverrides();
        FirstWallpaperPaywall.presentOverride = null;
        app_state.prismUser = app_constants.createGuestPrismUser();
      });
      return ritual;
    }

    for (final (TargetPlatform platform, String hookMode, String cta, String screen) in const [
      (TargetPlatform.android, 'autorotate_first', 'Set up Auto-rotate', 'Auto-rotate screen'),
      (TargetPlatform.iOS, 'autorotate_first', 'Add Shortcut', 'Shortcuts screen'),
    ]) {
      testWidgets('the ritual opens the $screen and goes on only after Back', (tester) async {
        final ritual = startRitual();
        First48hRitualConfig.setupHookModeOverride = hookMode;
        AndroidWidgetPinChannel.canPinOverride = () async => false;
        addTearDown(() => AndroidWidgetPinChannel.canPinOverride = null);
        final initial = wallpaperStep();
        when(() => bloc.state).thenReturn(initial);
        whenListen(bloc, states.stream, initialState: initial);
        final router = _ShellRouter();
        await tester.pumpWidget(
          MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router.config(),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        final success = wallpaperStep(status: FirstWallpaperStatus.success);
        when(() => bloc.state).thenReturn(success);
        await emit(tester, success);

        await tester.tap(find.text(cta));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(screen), findsOneWidget);
        expect(ritual.state.setupHookCompleted, isTrue);
        verifyNever(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued()));

        await router.maybePop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(screen), findsNothing);
        expect(find.byType(OnboardingV2Shell), findsOneWidget);
        verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
        expect(paywalls, isEmpty);
        await settleToasts(tester);
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('onboarding goes on when the ritual cannot store its state', (tester) async {
      startRitual(store: SettingsLocalDataSource(_FailingSetLocalStore()));
      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);

      expect(tester.takeException(), isNull);
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
      expect(paywalls, isEmpty);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the ritual records the setup card that was dismissed, and the time since launch', (tester) async {
      AppLaunchClock.start();
      final ritual = startRitual();
      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);

      await tester.tap(find.text('Set up Day & Night pair'));
      await tester.pump();
      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(ritual.state.setupHookType, RitualSetupHookType.iosShortcut);
      expect(analytics.events.whereType<RitualFirstSaveCompletedEvent>().single.timeFromLaunchMs, greaterThan(0));
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('each setup card link names the card that it opens, and the last card is recorded', (tester) async {
      final ritual = startRitual();
      AndroidWidgetPinChannel.canPinOverride = () async => true;
      addTearDown(() => AndroidWidgetPinChannel.canPinOverride = null);
      await pumpShell(tester, wallpaperStep());
      final success = wallpaperStep(status: FirstWallpaperStatus.success);
      when(() => bloc.state).thenReturn(success);
      await emit(tester, success);

      await tester.tap(find.text('Or turn on Auto-rotate'));
      await tester.pump();
      expect(find.text('Or match your accent'), findsNothing);
      await tester.tap(find.text('Or add the widget'));
      await tester.pump();
      expect(find.text('Fresh wallpaper on your Home Screen'), findsOneWidget);
      await tester.tap(find.text('Or turn on Auto-rotate'));
      await tester.pump();
      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(ritual.state.setupHookType, RitualSetupHookType.androidAutoRotate);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS shows the set-wallpaper guide before it moves on', (tester) async {
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.success));

      expect(toasts, <String>['Saved to Photos!']);
      expect(find.byType(IosWallpaperGuideSheet), findsOneWidget);
      verifyNever(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued()));

      Navigator.of(tester.element(find.byType(IosWallpaperGuideSheet))).pop();
      await tester.pumpAndSettle();

      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS moves on at once when the guide already showed in this session', (tester) async {
      IosWallpaperGuideSession.shown = true;
      await pumpShell(tester, wallpaperStep());

      await emit(tester, wallpaperStep(status: FirstWallpaperStatus.success));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(IosWallpaperGuideSheet), findsNothing);
      verify(() => bloc.add(const OnboardingV2Event.firstWallpaperStepContinued())).called(1);
      await settleToasts(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  for (final Locale locale in AppLocalizations.supportedLocales) {
    testWidgets('on a 360 by 800 phone the hint stays above the navigation bar in $locale', (tester) async {
      const Size size = Size(360, 800);
      const FakeViewPadding padding = FakeViewPadding(top: 64, bottom: 24);
      await tester.runAsync(loadAppFontsForTest);
      final OnboardingV2State interests = OnboardingV2State.initial().copyWith(
        step: OnboardingV2Step.interests,
        loadStatus: LoadStatus.success,
        interestsData: const OnboardingInterestsData(
          available: <String>['Space', 'Nature', 'Anime', 'Cars'],
          selected: <String>[],
          categoryImages: <String, String>{},
        ),
      );
      await pumpShell(tester, interests, locale: locale, size: size, padding: padding);
      await tester.pump(const Duration(seconds: 1));

      final Rect hint = tester.getRect(find.byType(OnboardingHelperText));
      expect(hint.bottom, lessThanOrEqualTo(size.height - padding.bottom));
      expect(hint.top, greaterThanOrEqualTo(tester.getRect(find.byType(OnboardingPrimaryButton)).bottom));
      final RenderParagraph helperParagraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byType(OnboardingHelperText), matching: find.byType(RichText)),
      );
      final TextPainter helperPainter = TextPainter(
        text: helperParagraph.text,
        textAlign: helperParagraph.textAlign,
        textDirection: helperParagraph.textDirection,
        textScaler: helperParagraph.textScaler,
      )..layout(maxWidth: helperParagraph.constraints.maxWidth);
      addTearDown(helperPainter.dispose);
      expect(helperPainter.height, lessThanOrEqualTo(helperParagraph.size.height + 0.5));

      final String promptText = OnboardingV2Config.aiOnboardingPrompts(
        lookupAppLocalizations(locale),
        AiStylePreset.abstract,
      ).first;
      await emit(
        tester,
        OnboardingV2State.initial().copyWith(
          step: OnboardingV2Step.aiGenerate,
          aiData: OnboardingAiData(
            prompt: promptText,
            stylePreset: AiStylePreset.abstract,
            status: AiGenerateStatus.idle,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final Finder prompt = find.ancestor(of: find.text(promptText), matching: find.byType(Container));
      expect(tester.getRect(prompt.first).bottom, lessThanOrEqualTo(tester.getRect(find.byType(AiStylePicker)).top));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a selected starter pack creator card does not overflow at 1.3x text in hi', (tester) async {
    await tester.runAsync(loadAppFontsForTest);
    final OnboardingV2State starterPack = OnboardingV2State.initial().copyWith(
      step: OnboardingV2Step.starterPack,
      steps: OnboardingV2Step.values,
      loadStatus: LoadStatus.success,
      starterPackData: const OnboardingStarterPackData(
        creators: <OnboardingStarterCreatorEntity>[
          OnboardingStarterCreatorEntity(
            userId: 'u0',
            email: 'creator@example.com',
            name: 'Creator Name',
            photoUrl: '',
            previewUrls: <String>[],
            rank: 0,
            followerCount: 12345,
          ),
        ],
        selectedEmails: <String>{'u0'},
      ),
    );
    await pumpShell(tester, starterPack, locale: const Locale('hi'), size: const Size(320, 700), textScale: 1.3);

    expect(tester.takeException(), isNull);
    final Finder previewRow = find.descendant(of: find.byType(CreatorCard), matching: find.byType(Row)).last;
    expect(tester.getRect(previewRow).height, greaterThan(0));
  });

  testWidgets('skip does not overlap the progress dots at 1.3x text in de', (tester) async {
    await tester.runAsync(loadAppFontsForTest);
    final OnboardingV2State interests = OnboardingV2State.initial().copyWith(
      step: OnboardingV2Step.interests,
      steps: OnboardingV2Step.values,
      loadStatus: LoadStatus.success,
      interestsData: const OnboardingInterestsData(
        available: <String>['Space', 'Nature', 'Anime', 'Cars'],
        selected: <String>[],
        categoryImages: <String, String>{},
      ),
    );
    await pumpShell(tester, interests, locale: const Locale('de'), size: const Size(360, 700), textScale: 1.3);

    final Rect progress = tester.getRect(find.byType(OnboardingProgressIndicator));
    final Rect skip = tester.getRect(
      find.descendant(of: find.byType(OnboardingSkipButton), matching: find.byType(Text)),
    );
    expect(skip.left, greaterThanOrEqualTo(progress.right));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished AI wallpaper stays on screen for a moment before the next step', (tester) async {
    final aiStep = OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate);
    when(() => bloc.state).thenReturn(aiStep);
    await pumpShell(tester, aiStep);
    await emit(tester, aiStep.copyWith(aiData: aiStep.aiData.copyWith(status: AiGenerateStatus.success)));

    verifyNever(() => bloc.add(const OnboardingV2Event.aiGenerationStepContinued()));
    await tester.pump(const Duration(seconds: 1));
    verify(() => bloc.add(const OnboardingV2Event.aiGenerationStepContinued())).called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('disposing the shell during the AI hold cancels the timer cleanly', (tester) async {
    final aiStep = OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate);
    await pumpShell(tester, aiStep);
    await emit(tester, aiStep.copyWith(aiData: aiStep.aiData.copyWith(status: AiGenerateStatus.success)));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    verifyNever(() => bloc.add(const OnboardingV2Event.aiGenerationStepContinued()));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('tapping the CTA during the AI hold does not start a second generation', (tester) async {
    final aiStep = OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate);
    final succeeded = aiStep.copyWith(aiData: aiStep.aiData.copyWith(status: AiGenerateStatus.success));
    await pumpShell(tester, aiStep);
    when(() => bloc.state).thenReturn(succeeded);
    await emit(tester, succeeded);

    await tester.tap(find.text('Generate my wallpaper'));
    await tester.pump();
    verifyNever(
      () => bloc.add(
        any(that: isA<OnboardingV2Event>().having((e) => e.toString(), 'event', contains('aiGenerationRequested'))),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the button goes on with the picture after Back to a finished AI step', (tester) async {
    final done = OnboardingV2State.initial().copyWith(
      step: OnboardingV2Step.aiGenerate,
      aiData: OnboardingAiData.initial().copyWith(status: AiGenerateStatus.success),
    );
    await pumpShell(tester, done);
    when(() => bloc.state).thenReturn(done);

    await tester.tap(find.text('Generate my wallpaper'));
    await tester.pump();
    verify(() => bloc.add(const OnboardingV2Event.aiGenerationStepContinued())).called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('leaving and re-entering AI step cancels the previous hold timer', (tester) async {
    final aiStep = OnboardingV2State.initial().copyWith(step: OnboardingV2Step.aiGenerate);
    final succeeded = aiStep.copyWith(aiData: aiStep.aiData.copyWith(status: AiGenerateStatus.success));
    await pumpShell(tester, aiStep);
    when(() => bloc.state).thenReturn(succeeded);
    await emit(tester, succeeded);

    final interests = succeeded.copyWith(step: OnboardingV2Step.interests);
    when(() => bloc.state).thenReturn(interests);
    await emit(tester, interests);
    when(() => bloc.state).thenReturn(succeeded);
    await emit(tester, succeeded);

    await tester.pump(const Duration(seconds: 2));
    verifyNever(() => bloc.add(const OnboardingV2Event.aiGenerationStepContinued()));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('a link that waits', () {
    const wall = ShareLinkIntent(
      wallId: 'wall1',
      source: WallpaperSource.prism,
      wallpaperUrl: '',
      thumbnailUrl: 'https://evil.example/fake-sign-in.jpg',
      rawUri: 'https://prismwalls.com/share?id=wall1',
    );
    const profile = UserLinkIntent(profileIdentifier: 'ana', rawUri: 'https://prismwalls.com/user/ana');
    const folder = PageLinkIntent(path: '/folder/abc123', rawUri: 'https://prismwalls.com/folder/abc123');
    const invite = ReferLinkIntent(inviterId: 'u1', rawUri: 'https://prismwalls.com/refer/u1');
    const settingsPage = PageLinkIntent(path: '/settings', rawUri: 'prism://settings');

    for (final (action, message, skips) in <(DeepLinkActionEntity, String?, bool)>[
      (wall, 'Your shared wallpaper is ready. Sign in to set it.', true),
      (profile, 'We kept your link. The profile opens next.', true),
      (folder, 'We kept your link. The folder opens next.', true),
      (invite, 'Referral saved. Sign in to claim +100 coins.', false),
      (settingsPage, null, false),
    ]) {
      testWidgets('${action.rawUri} shows ${message ?? 'nothing'}', (tester) async {
        DeepLinkStartupGate.waitingLink.value = action;
        await pumpShell(tester, OnboardingV2State.initial());

        expect(find.byIcon(PrismIcons.wallpaper), action == wall ? findsOneWidget : findsNothing);
        if (message != null) expect(find.text(message), findsOneWidget);
        void told() => bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
        skips ? verify(told).called(1) : verifyNever(told);
        // The image in a link is not trusted unless Prism's own hosts serve it.
        expect(tester.widget<WelcomeBackground>(find.byType(WelcomeBackground)).wallpaperUrl, isEmpty);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('a link that arrives on the welcome page shows, and goes when it opened', (tester) async {
      await pumpShell(tester, OnboardingV2State.initial());
      expect(find.byIcon(PrismIcons.wallpaper), findsNothing);

      DeepLinkStartupGate.waitingLink.value = wall;
      await tester.pumpAndSettle();
      expect(find.byIcon(PrismIcons.wallpaper), findsOneWidget);
      verify(() => bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true))).called(1);

      // Even if the bloc has not yet reflected linkWaiting == true in state, clearing still dispatches waiting: false.
      DeepLinkStartupGate.waitingLink.value = null;
      await tester.pumpAndSettle();
      expect(find.byIcon(PrismIcons.wallpaper), findsNothing);
      verify(() => bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: false))).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a short link that resolves late shows the banner, and a stale resolution after clear is ignored', (
      tester,
    ) async {
      const shortLink = ShortCodeIntent(code: 'abc123', rawUri: 'https://prismwalls.com/l/abc123');
      final firstResolve = Completer<WaitingLink?>();
      final secondResolve = Completer<WaitingLink?>();
      var calls = 0;
      await pumpShell(
        tester,
        OnboardingV2State.initial(),
        resolveLink: (action) {
          if (action == null) return Future<WaitingLink?>.value();
          calls++;
          return calls == 1 ? firstResolve.future : secondResolve.future;
        },
      );

      // First short link is cleared before its HTTP call completes.
      DeepLinkStartupGate.waitingLink.value = shortLink;
      await tester.pump();
      DeepLinkStartupGate.waitingLink.value = null;
      await tester.pump();
      firstResolve.complete(const WaitingLink(WaitingLinkKind.wallpaper));
      await tester.pumpAndSettle();
      expect(find.byIcon(PrismIcons.wallpaper), findsNothing);
      verifyNever(() => bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true)));

      // Second short link resolves while still active.
      DeepLinkStartupGate.waitingLink.value = shortLink;
      await tester.pump();
      secondResolve.complete(const WaitingLink(WaitingLinkKind.profile));
      await tester.pumpAndSettle();
      expect(find.byIcon(PrismIcons.person), findsOneWidget);
      verify(() => bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true))).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  for (final (status, asks) in <(FirstWallpaperStatus, bool)>[
    (FirstWallpaperStatus.success, true),
    (FirstWallpaperStatus.idle, false),
  ]) {
    testWidgets('onboarding that ends with the wallpaper ${status.name} ${asks ? 'asks' : 'does not ask'} on Home', (
      tester,
    ) async {
      final question = NotificationPermissionPromptService.instance.homeHeldOn;
      var held = false;
      void onHeld() => held = held || question.value != null;
      question.addListener(onHeld);
      addTearDown(() {
        question.removeListener(onHeld);
        question.value = null;
      });
      final last = wallpaperStep(status: status);
      final ended = last.copyWith(navRequest: OnboardingV2NavRequest.completeOnboarding);
      whenListen(bloc, states.stream, initialState: last);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: _ShellRouter().config(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      states.add(ended);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Home comes next'), findsOneWidget);
      expect(held, asks);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('after the onboarding paywall opens, Home holds back the daily sheet without asking for notifications', (
    tester,
  ) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'new-user';
    FirstWallpaperPaywall.presentOverride = (_, _) async => PaywallResultValue.cancelled;
    final question = NotificationPermissionPromptService.instance.homeHeldOn;
    question.value = null;
    addTearDown(() {
      FirstWallpaperPaywall.presentOverride = null;
      app_state.prismUser = app_constants.createGuestPrismUser();
      question.value = null;
    });
    final initial = wallpaperStep();
    when(() => bloc.state).thenReturn(initial);
    whenListen(bloc, states.stream, initialState: initial);
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: _ShellRouter().config(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final success = wallpaperStep(status: FirstWallpaperStatus.success);
    when(() => bloc.state).thenReturn(success);
    states.add(success);
    await tester.pump();
    await tester.pump();

    final ended = success.copyWith(navRequest: OnboardingV2NavRequest.completeOnboarding);
    when(() => bloc.state).thenReturn(ended);
    states.add(ended);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Home comes next'), findsOneWidget);
    expect(question.value, isNotNull);
    await settleToasts(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
