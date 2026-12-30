import 'dart:async';

import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/startup/domain/entities/startup_config_entity.dart';
import 'package:Prism/features/startup/domain/usecases/bootstrap_app_usecase.dart';
import 'package:Prism/features/startup/startup.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';

class _MockBootstrapAppUseCase extends Mock implements BootstrapAppUseCase {}

class _SplashRouter extends AppRouter {
  @override
  RouteType get defaultRouteType => const RouteType.material();

  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      path: '/',
      page: PageInfo(SplashWidgetRoute.name, builder: (_) => const SplashWidget()),
    ),
    AutoRoute(
      path: '/onboarding/v2',
      page: PageInfo(OnboardingV2ShellRoute.name, builder: (_) => const Text(OnboardingV2ShellRoute.name)),
    ),
    AutoRoute(
      path: '/dashboard',
      page: PageInfo(DashboardRoute.name, builder: (_) => const Text(DashboardRoute.name)),
    ),
  ];
}

class _CallbackOnboardingRouter extends AppRouter {
  _CallbackOnboardingRouter({required this.onOnboardingBuilt});

  final VoidCallback onOnboardingBuilt;

  @override
  RouteType get defaultRouteType => const RouteType.material();

  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      path: '/',
      page: PageInfo(SplashWidgetRoute.name, builder: (_) => const SplashWidget()),
    ),
    AutoRoute(
      path: '/onboarding/v2',
      page: PageInfo(
        OnboardingV2ShellRoute.name,
        builder: (_) {
          onOnboardingBuilt();
          return const Text(OnboardingV2ShellRoute.name);
        },
      ),
    ),
  ];
}

StartupConfigEntity _config(String obsoleteAppVersion) => StartupConfigEntity(
  topImageLink: 'top',
  bannerText: 'banner',
  bannerTextOn: true,
  bannerUrl: 'url',
  obsoleteAppVersion: obsoleteAppVersion,
  verifiedUsers: const <String>[],
  premiumCollections: const <String>[],
  aiEnabled: true,
  aiRolloutPercent: 100,
  aiSubmitEnabled: true,
  aiVariationsEnabled: true,
  useRcPaywalls: true,
  onboardingV2Enabled: true,
);

void main() {
  late InMemoryLocalStore store;
  late _MockBootstrapAppUseCase bootstrap;
  late Completer<Result<StartupConfigEntity>> bootstrapResult;
  late StartupBloc bloc;
  late _SplashRouter router;

  setUp(() {
    app_state.prismUser = createGuestPrismUser()..loggedIn = true;
    store = InMemoryLocalStore();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(store));
    bootstrap = _MockBootstrapAppUseCase();
    bootstrapResult = Completer<Result<StartupConfigEntity>>();
    when(() => bootstrap(const NoParams())).thenAnswer((_) => bootstrapResult.future);
    bloc = StartupBloc(bootstrap)..add(const StartupEvent.started(currentVersion: '3.0.0'));
    router = _SplashRouter();
  });

  tearDown(() async {
    app_state.prismUser = createGuestPrismUser();
    await bloc.close();
    await getIt.reset();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      BlocProvider<StartupBloc>.value(
        value: bloc,
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
          builder: (context, child) => ObsoleteVersionGate(router: router, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finishBootstrap(WidgetTester tester, Result<StartupConfigEntity> result) async {
    bootstrapResult.complete(result);
    await tester.runAsync(() => bloc.stream.first);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> storeOnboarded() => store.set(PersistenceKeys.settings(OnboardingV2Keys.onboardedNew), true);

  Future<void> storeObsoleteVersion(String version) =>
      store.set(PersistenceKeys.settings(PersistenceKeys.obsoleteAppVersion), version);

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('an onboarded guest reaches the dashboard before and after bootstrap on $platform', (tester) async {
      app_state.prismUser = createGuestPrismUser();
      await storeOnboarded();
      await storeObsoleteVersion('1.0.0');

      await pumpApp(tester);
      expect(find.text(DashboardRoute.name), findsOneWidget);

      await finishBootstrap(tester, Result.success(_config('1.0.0')));

      expect(find.text(OnboardingV2ShellRoute.name), findsNothing);
      expect(find.text(DashboardRoute.name), findsOneWidget);
    }, variant: TargetPlatformVariant({platform}));
  }

  testWidgets('a returning user with a safe stored version reaches the dashboard before bootstrap ends', (
    tester,
  ) async {
    await storeOnboarded();
    await storeObsoleteVersion('1.0.0');

    await pumpApp(tester);

    expect(bloc.state.config, isNull);
    expect(find.text(DashboardRoute.name), findsOneWidget);
  });

  testWidgets('a returning user with no stored version waits for bootstrap', (tester) async {
    await storeOnboarded();

    await pumpApp(tester);
    expect(find.text(DashboardRoute.name), findsNothing);

    await finishBootstrap(tester, Result.success(_config('1.0.0')));

    expect(find.text(DashboardRoute.name), findsOneWidget);
  });

  testWidgets('a stored version newer than this app does not skip bootstrap', (tester) async {
    await storeOnboarded();
    await storeObsoleteVersion('99.0.0');

    await pumpApp(tester);

    expect(find.text(DashboardRoute.name), findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a new install reaches onboarding before bootstrap ends on $platform', (tester) async {
      app_state.prismUser = createGuestPrismUser();

      await pumpApp(tester);

      expect(bloc.state.config, isNull);
      expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);

      await finishBootstrap(tester, Result.success(_config('1.0.0')));
      expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);
    }, variant: TargetPlatformVariant({platform}));
  }

  testWidgets('a new install that turns out to be obsolete still shows the update screen', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    await pumpApp(tester);
    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);

    await finishBootstrap(tester, Result.success(_config('99.0.0')));

    expect(find.byType(OldVersion), findsOneWidget);
    expect(find.text(OnboardingV2ShellRoute.name), findsNothing);
  });

  testWidgets('a signed-out user with a stored obsolete version waits for bootstrap', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    await storeObsoleteVersion('99.0.0');

    await pumpApp(tester);

    expect(find.text(OnboardingV2ShellRoute.name), findsNothing);
  });

  testWidgets('returning to splash after onboarding while bootstrap is still running waits before entering Home', (
    tester,
  ) async {
    app_state.prismUser = createGuestPrismUser();
    await pumpApp(tester);
    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);

    app_state.prismUser = createGuestPrismUser()..loggedIn = true;
    await storeOnboarded();
    unawaited(router.replaceAll([const SplashWidgetRoute()]));
    await tester.pumpAndSettle();

    expect(find.text(DashboardRoute.name), findsNothing);

    await finishBootstrap(tester, Result.success(_config('1.0.0')));
    expect(find.text(DashboardRoute.name), findsOneWidget);
  });

  testWidgets('returning to splash after onboarding shows the retry screen when bootstrap failed', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    await pumpApp(tester);
    await finishBootstrap(tester, Result.error(const ServerFailure('boom')));
    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);

    app_state.prismUser = createGuestPrismUser()..loggedIn = true;
    await storeOnboarded();
    unawaited(router.replaceAll([const SplashWidgetRoute()]));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('Prism could not start'), findsOneWidget);
    expect(find.text(DashboardRoute.name), findsNothing);
  });

  testWidgets('lazy StartupBloc starts bootstrap before onboarding builds', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    bool bootstrapCalledBeforeOnboarding = false;
    bool bootstrapStarted = false;
    final Completer<Result<StartupConfigEntity>> pending = Completer<Result<StartupConfigEntity>>();
    final _MockBootstrapAppUseCase lazyBootstrap = _MockBootstrapAppUseCase();
    when(() => lazyBootstrap(const NoParams())).thenAnswer((_) {
      bootstrapStarted = true;
      return pending.future;
    });
    final _CallbackOnboardingRouter lazyRouter = _CallbackOnboardingRouter(
      onOnboardingBuilt: () => bootstrapCalledBeforeOnboarding = bootstrapStarted,
    );

    await tester.pumpWidget(
      BlocProvider<StartupBloc>(
        create: (_) => StartupBloc(lazyBootstrap)..add(const StartupEvent.started(currentVersion: '3.0.0')),
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: lazyRouter.config(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);
    expect(bootstrapCalledBeforeOnboarding, isTrue);
  });

  testWidgets('a signed-in user who has not onboarded does not skip bootstrap', (tester) async {
    await storeObsoleteVersion('1.0.0');

    await pumpApp(tester);

    expect(find.text(DashboardRoute.name), findsNothing);
    expect(find.text(OnboardingV2ShellRoute.name), findsNothing);
  });

  testWidgets('bootstrap reporting an obsolete version after the fast path shows the update screen', (tester) async {
    await storeOnboarded();
    await storeObsoleteVersion('1.0.0');
    await pumpApp(tester);
    expect(find.text(DashboardRoute.name), findsOneWidget);

    await finishBootstrap(tester, Result.success(_config('99.0.0')));

    expect(find.byType(OldVersion), findsOneWidget);
    expect(find.text(DashboardRoute.name), findsNothing);
  });

  testWidgets('fast-path returning user navigates to dashboard on the first post-frame callback without double defer', (
    tester,
  ) async {
    await storeOnboarded();
    await storeObsoleteVersion('1.0.0');
    await tester.pumpWidget(
      BlocProvider<StartupBloc>.value(
        value: bloc,
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
          builder: (context, child) => ObsoleteVersionGate(router: router, child: child!),
        ),
      ),
    );
    // Single frame after router initial match: SplashWidget mounts and navigates on its first post-frame callback.
    await tester.pump();

    expect(router.topRoute.name, DashboardRoute.name);
  });

  testWidgets('an obsolete result before the scheduled fast-path navigation keeps the update screen', (tester) async {
    await storeOnboarded();
    await storeObsoleteVersion('1.0.0');
    await tester.pumpWidget(
      BlocProvider<StartupBloc>.value(
        value: bloc,
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
          builder: (context, child) => ObsoleteVersionGate(router: router, child: child!),
        ),
      ),
    );
    expect(router.topRoute.name, SplashWidgetRoute.name);

    await finishBootstrap(tester, Result.success(_config('99.0.0')));

    expect(find.byType(OldVersion), findsOneWidget);
    expect(find.text(DashboardRoute.name), findsNothing);
  });

  testWidgets('a failed bootstrap after the fast path leaves the user on the dashboard', (tester) async {
    await storeOnboarded();
    await storeObsoleteVersion('1.0.0');
    await pumpApp(tester);

    await finishBootstrap(tester, Result.error(const ServerFailure('boom')));

    expect(find.text(DashboardRoute.name), findsOneWidget);
  });

  testWidgets('a new install that gets a nameless session opens on the wallpapers', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    NamelessSession.startForTesting = () async {
      app_state.prismUser = createGuestPrismUser()
        ..id = 'phone'
        ..loggedIn = true
        ..nameless = true;
      return true;
    };
    addTearDown(NamelessSession.reset);

    await pumpApp(tester);

    expect(find.text(DashboardRoute.name), findsOneWidget);
    expect(store.get(PersistenceKeys.settings(OnboardingV2Keys.onboardedNew)), isTrue);
  });

  testWidgets('a new install that waits too long for a session gets the welcome page', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    NamelessSession.startForTesting = () => Completer<bool>().future;
    addTearDown(NamelessSession.reset);

    await pumpApp(tester);
    expect(find.text(OnboardingV2ShellRoute.name), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);
  });

  testWidgets('an obsolete result during the wait for a session keeps the update screen', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    final Completer<bool> session = Completer<bool>();
    NamelessSession.startForTesting = () => session.future;
    addTearDown(NamelessSession.reset);
    await pumpApp(tester);

    await finishBootstrap(tester, Result.success(_config('99.0.0')));
    expect(find.byType(OldVersion), findsOneWidget);
    session.complete(true);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byType(OldVersion), findsOneWidget);
    expect(router.topRoute.name, SplashWidgetRoute.name);
  });

  testWidgets('someone who signed out gets the welcome page, not a nameless session', (tester) async {
    app_state.prismUser = createGuestPrismUser();
    await store.set(PersistenceKeys.settings(OnboardingV2Keys.onboardedNew), false);
    NamelessSession.startForTesting = () async => fail('No session after sign-out');
    addTearDown(NamelessSession.reset);

    await pumpApp(tester);

    expect(find.text(OnboardingV2ShellRoute.name), findsOneWidget);
  });
}
