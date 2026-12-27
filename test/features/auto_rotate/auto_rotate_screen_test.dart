import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/auto_rotate/domain/entities/auto_rotate_config.dart';
import 'package:Prism/features/auto_rotate/views/pages/auto_rotate_screen.dart';
import 'package:Prism/features/auto_rotate/views/widgets/auto_rotate_session_listener.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/session/biz/bloc/session_bloc.j.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/startup/domain/entities/startup_config_entity.dart';
import 'package:Prism/features/startup/domain/repositories/startup_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';

class _MockAutoRotateBloc extends MockBloc<AutoRotateEvent, AutoRotateState> implements AutoRotateBloc {
  @override
  bool ownsNotices(AutoRotateState state) => true;
}

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

class _MockFoldersBloc extends MockBloc<FoldersEvent, FoldersState> implements FoldersBloc {}

class _MockSessionBloc extends MockBloc<SessionEvent, SessionState> implements SessionBloc {}

class _MockStartupRepository extends Mock implements StartupRepository {}

void main() {
  late _MockAutoRotateBloc autoRotateBloc;
  late _MockFavouriteWallsBloc favouriteWallsBloc;
  late _MockFoldersBloc foldersBloc;
  late _MockSessionBloc sessionBloc;
  late _MockStartupRepository startupRepository;

  setUpAll(() {
    registerFallbackValue(const AutoRotateEvent.started(favouriteUrls: <String>[], isPro: false));
  });

  setUp(() async {
    await getIt.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    AnalyticsRuntime.instance = FakeAppAnalytics();
    autoRotateBloc = _MockAutoRotateBloc();
    favouriteWallsBloc = _MockFavouriteWallsBloc();
    foldersBloc = _MockFoldersBloc();
    whenListen(foldersBloc, const Stream<FoldersState>.empty(), initialState: FoldersState.initial());
    sessionBloc = _MockSessionBloc();
    startupRepository = _MockStartupRepository();
    when(() => favouriteWallsBloc.state).thenReturn(FavouriteWallsState.initial().copyWith(status: LoadStatus.success));
    when(() => sessionBloc.state).thenReturn(SessionState.initial().copyWith(status: LoadStatus.success));
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    when(() => startupRepository.currentConfig).thenReturn(
      const StartupConfigEntity(
        topImageLink: '',
        bannerText: '',
        bannerTextOn: false,
        bannerUrl: '',
        obsoleteAppVersion: '',
        verifiedUsers: <String>[],
        premiumCollections: <String>[],
        aiEnabled: false,
        aiRolloutPercent: 0,
        aiSubmitEnabled: false,
        aiVariationsEnabled: false,
        useRcPaywalls: false,
        onboardingV2Enabled: false,
      ),
    );
    getIt.registerSingleton<StartupRepository>(startupRepository);
    getIt.registerFactory<AutoRotateBloc>(() => autoRotateBloc);
  });

  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  Future<void> pumpScreen(WidgetTester tester) => tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<AutoRotateBloc>.value(value: autoRotateBloc),
        BlocProvider<FavouriteWallsBloc>.value(value: favouriteWallsBloc),
        BlocProvider<SessionBloc>.value(value: sessionBloc),
        BlocProvider<FoldersBloc>.value(value: foldersBloc),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AutoRotateSessionListener(child: child ?? const SizedBox.shrink()),
        home: const AutoRotateScreen(),
      ),
    ),
  );

  testWidgets('shows a distinct retry state when favourites fail to load', (tester) async {
    when(() => favouriteWallsBloc.state).thenReturn(FavouriteWallsState.initial().copyWith(status: LoadStatus.failure));

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Could not load auto-rotate settings.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.started(favouriteUrls: <String>[], isPro: false)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final bool covered in <bool>[false, true]) {
    testWidgets(
      covered
          ? 'a failed restart shows its toast when another page covers the screen'
          : 'a failed restart shows its error on the screen and no toast',
      (tester) async {
        final AutoRotateState on = AutoRotateState.initial().copyWith(loaded: true, isPro: true);
        final StreamController<AutoRotateState> states = StreamController<AutoRotateState>();
        whenListen(autoRotateBloc, states.stream, initialState: on);
        await pumpScreen(tester);
        toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
        addTearDown(() => toasts.overlayResolver = null);
        await tester.pump();
        if (covered) {
          unawaited(
            tester
                .state<NavigatorState>(find.byType(Navigator).first)
                .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Another page')))),
          );
          await tester.pumpAndSettle();
        }

        final AutoRotateState failed = on.copyWith(
          startFailed: true,
          sourceStop: (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'),
        );
        when(() => autoRotateBloc.state).thenReturn(failed);
        states.add(failed);
        await tester.pump();
        await tester.pump();

        expect(
          find.textContaining('Auto-rotate is off because it could not change'),
          covered ? findsOneWidget : findsNothing,
        );
        if (!covered) expect(find.text('Could not start wallpaper rotation.'), findsOneWidget);
        verify(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged())).called(1);
        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox());
        await states.close();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('a failed restart stays silent on the first screen after a second instance pops', (tester) async {
    final AutoRotateState on = AutoRotateState.initial().copyWith(loaded: true, isPro: true);
    final StreamController<AutoRotateState> states = StreamController<AutoRotateState>.broadcast();
    whenListen(autoRotateBloc, states.stream, initialState: on);
    await pumpScreen(tester);
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
    addTearDown(() => toasts.overlayResolver = null);
    await tester.pump();

    final NavigatorState navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const AutoRotateScreen())));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    final AutoRotateState failed = on.copyWith(
      startFailed: true,
      sourceStop: (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'),
    );
    when(() => autoRotateBloc.state).thenReturn(failed);
    states.add(failed);
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Auto-rotate is off because it could not change'), findsNothing);
    expect(find.text('Could not start wallpaper rotation.'), findsOneWidget);
    verify(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged())).called(1);
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpWidget(const SizedBox());
    await states.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (String name, AutoRotateState initial, bool initFails) in <(String, AutoRotateState, bool)>[
    ('Pro prompt', AutoRotateState.initial().copyWith(loaded: true, isPro: false), false),
    ('loading state', AutoRotateState.initial().copyWith(loaded: false, isPro: true), false),
    ('load error', AutoRotateState.initial().copyWith(loaded: true, isPro: true), true),
  ]) {
    testWidgets('a failed restart shows its toast when the screen shows the $name', (tester) async {
      if (initFails) {
        when(
          () => favouriteWallsBloc.state,
        ).thenReturn(FavouriteWallsState.initial().copyWith(status: LoadStatus.failure));
      }
      final StreamController<AutoRotateState> states = StreamController<AutoRotateState>.broadcast();
      whenListen(autoRotateBloc, states.stream, initialState: initial);
      await pumpScreen(tester);
      toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
      addTearDown(() => toasts.overlayResolver = null);
      await tester.pump();

      final AutoRotateState failed = initial.copyWith(
        startFailed: true,
        sourceStop: (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'),
      );
      when(() => autoRotateBloc.state).thenReturn(failed);
      states.add(failed);
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Auto-rotate is off because it could not change'), findsOneWidget);
      verify(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged())).called(1);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpWidget(const SizedBox());
      await states.close();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('does not start Android rotation on unsupported platforms', (tester) async {
    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Change wallpapers with Shortcuts'), findsOneWidget);
    expect(find.text('Set up Shortcuts'), findsOneWidget);
    verifyNever(() => autoRotateBloc.add(any()));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('keeps a failed native stop visible and retries it for a non-Pro user', (tester) async {
    when(() => autoRotateBloc.state).thenReturn(
      AutoRotateState.initial().copyWith(loaded: true, isPro: false, status: const AutoRotateStatus(isRunning: true)),
    );

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Could not stop wallpaper rotation.'), findsOneWidget);
    await tester.tap(find.text('Try again'));

    verify(() => autoRotateBloc.add(const AutoRotateEvent.toggled(false))).called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('refreshes session after the paywall returns dismissed', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'signed-in';
    final StreamController<SessionState> sessionStates = StreamController<SessionState>.broadcast();
    addTearDown(sessionStates.close);
    const SessionEntity freeSession = SessionEntity(
      userId: 'signed-in',
      loggedIn: true,
      premium: false,
      subscriptionTier: 'free',
    );
    whenListen(
      sessionBloc,
      sessionStates.stream,
      initialState: const SessionState(status: LoadStatus.success, session: freeSession),
    );
    when(
      () => favouriteWallsBloc.state,
    ).thenReturn(FavouriteWallsState.initial().copyWith(status: LoadStatus.success, userId: 'signed-in'));
    final StreamController<AutoRotateState> autoRotateStates = StreamController<AutoRotateState>.broadcast();
    addTearDown(autoRotateStates.close);
    final AutoRotateState freeState = AutoRotateState.initial().copyWith(loaded: true, isPro: false);
    whenListen(autoRotateBloc, autoRotateStates.stream, initialState: freeState);

    await pumpScreen(tester);
    await tester.pump();
    await tester.tap(find.text('See Prism Pro'));
    await tester.pump();

    verify(() => sessionBloc.add(const SessionEvent.started())).called(1);

    const SessionEntity premiumSession = SessionEntity(
      userId: 'signed-in',
      loggedIn: true,
      premium: true,
      subscriptionTier: 'pro',
    );
    sessionStates.add(const SessionState(status: LoadStatus.success, session: premiumSession));
    await tester.pump();
    verify(
      () => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'signed-in')),
    ).called(1);
    autoRotateStates.add(freeState.copyWith(isPro: true, favouriteCount: 2));
    await tester.pump();

    expect(find.text('Auto-rotate'), findsWidgets);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('does not send favourites across an account change while loading', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..loggedIn = true
      ..premium = true
      ..id = 'account-a';
    final StreamController<SessionState> sessionStates = StreamController<SessionState>.broadcast();
    addTearDown(sessionStates.close);
    final StreamController<FavouriteWallsState> favouriteStates = StreamController<FavouriteWallsState>.broadcast();
    addTearDown(favouriteStates.close);
    const SessionEntity accountA = SessionEntity(
      userId: 'account-a',
      loggedIn: true,
      premium: true,
      subscriptionTier: 'pro',
    );
    const SessionEntity accountB = SessionEntity(
      userId: 'account-b',
      loggedIn: true,
      premium: false,
      subscriptionTier: 'free',
    );
    whenListen(
      sessionBloc,
      sessionStates.stream,
      initialState: const SessionState(status: LoadStatus.success, session: accountA),
    );
    whenListen(
      favouriteWallsBloc,
      favouriteStates.stream,
      initialState: FavouriteWallsState.initial().copyWith(status: LoadStatus.loading, userId: 'account-a'),
    );

    await pumpScreen(tester);
    await tester.pump();
    sessionStates.add(const SessionState(status: LoadStatus.success, session: accountB));
    favouriteStates.add(FavouriteWallsState.initial().copyWith(status: LoadStatus.success, userId: 'account-a'));
    await tester.pump();

    expect(find.text('Could not load auto-rotate settings.'), findsOneWidget);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.started(favouriteUrls: <String>[], isPro: true)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('retries a failed manual wallpaper change without stopping rotation', (tester) async {
    when(() => autoRotateBloc.state).thenReturn(
      AutoRotateState.initial().copyWith(
        loaded: true,
        isPro: true,
        favouriteCount: 2,
        config: const AutoRotateConfig(enabled: true),
        status: const AutoRotateStatus(isRunning: true, lastError: 'apply_failed'),
      ),
    );

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Could not change wallpaper.'), findsOneWidget);
    await tester.tap(find.text('Change now'));

    verify(() => autoRotateBloc.add(const AutoRotateEvent.rotateNowPressed())).called(1);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.toggled(false)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('disposal leaves the shared AutoRotateBloc open', (tester) async {
    await pumpScreen(tester);
    await tester.pump();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SizedBox.shrink(),
      ),
    );

    verifyNever(() => autoRotateBloc.close());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('does not dispatch after disposal while waiting for the session', (tester) async {
    final StreamController<SessionState> sessionStates = StreamController<SessionState>.broadcast();
    addTearDown(sessionStates.close);
    whenListen(sessionBloc, sessionStates.stream, initialState: SessionState.initial());

    await pumpScreen(tester);
    await tester.pump();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SizedBox.shrink(),
      ),
    );
    sessionStates.add(SessionState.initial().copyWith(status: LoadStatus.success));
    await tester.pump();

    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.started(favouriteUrls: <String>[], isPro: false)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('shows the controls page with its sections', (tester) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(() => autoRotateBloc.state).thenReturn(
      AutoRotateState.initial().copyWith(
        loaded: true,
        isPro: true,
        favouriteCount: 3,
        config: const AutoRotateConfig(enabled: true),
      ),
    );

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Auto-rotate'), findsWidgets);
    expect(find.text('3 wallpapers from favourites in the mix'), findsOneWidget);
    expect(find.text('Every hour'), findsOneWidget);
    expect(find.text('Home screen'), findsOneWidget);
    expect(find.text('Shuffle'), findsOneWidget);
    expect(find.text('Only while charging'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Change now'), 200);
    expect(find.text('Change now'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('controls', () {
    AutoRotateState proState({
      AutoRotateConfig config = const AutoRotateConfig(enabled: true),
      AutoRotateStatus status = const AutoRotateStatus(isRunning: true),
      int favouriteCount = 3,
      int downloadCount = 0,
      bool starting = false,
      bool sourcesCapped = false,
      bool showBatteryTip = false,
    }) => AutoRotateState.initial().copyWith(
      loaded: true,
      isPro: true,
      config: config,
      status: status,
      favouriteCount: favouriteCount,
      downloadCount: downloadCount,
      starting: starting,
      sourcesCapped: sourcesCapped,
      showBatteryTip: showBatteryTip,
    );

    Future<void> pumpControls(WidgetTester tester, AutoRotateState state) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      when(() => autoRotateBloc.state).thenReturn(state);
      await pumpScreen(tester);
      await tester.pump();
    }

    testWidgets('shows a preparing row and a switch that stays on while starting', (tester) async {
      await pumpControls(
        tester,
        proState(config: const AutoRotateConfig(), status: const AutoRotateStatus(), starting: true),
      );

      expect(find.text('Preparing 3 wallpapers'), findsOneWidget);
      expect(tester.widget<PrismSwitchRow>(find.widgetWithText(PrismSwitchRow, 'Auto-rotate')).value, isTrue);
      expect(tester.widget<PrismSwitchRow>(find.widgetWithText(PrismSwitchRow, 'Auto-rotate')).onChanged, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('shows cached of total and the cap note', (tester) async {
      await pumpControls(
        tester,
        proState(
          favouriteCount: 100,
          sourcesCapped: true,
          status: const AutoRotateStatus(isRunning: true, cachedCount: 40, totalCount: 100),
        ),
      );

      expect(find.text('Downloaded 40 of 100 wallpapers'), findsOneWidget);
      expect(find.textContaining('Using your first 100'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('lets the user switch the source and the charging option', (tester) async {
      await pumpControls(tester, proState());

      await tester.tap(find.text('Downloads'));
      await tester.tap(find.text('Only while charging'));

      verify(() => autoRotateBloc.add(const AutoRotateEvent.sourceChanged(AutoRotateSource.downloads))).called(1);
      verify(() => autoRotateBloc.add(const AutoRotateEvent.chargingOnlyChanged(true))).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('has no active hours control', (tester) async {
      await pumpControls(tester, proState());

      expect(find.text('Active hours'), findsNothing);
      expect(find.text('From'), findsNothing);
      expect(find.text('Until'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('keeps the controls with a notice when the source has too few wallpapers', (tester) async {
      await pumpControls(
        tester,
        proState(config: const AutoRotateConfig(), status: const AutoRotateStatus(), favouriteCount: 1),
      );

      expect(find.text('Favourite at least 2 wallpapers to rotate them.'), findsOneWidget);
      expect(find.text('Downloads'), findsOneWidget);
      expect(tester.widget<PrismSwitchRow>(find.widgetWithText(PrismSwitchRow, 'Auto-rotate')).onChanged, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('shows the battery tip once and lets the user dismiss it', (tester) async {
      await pumpControls(tester, proState(showBatteryTip: true));

      expect(find.textContaining('set battery use for Prism to Unrestricted'), findsOneWidget);
      await tester.tap(find.text('Got it'));

      verify(() => autoRotateBloc.add(const AutoRotateEvent.batteryTipDismissed())).called(1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
