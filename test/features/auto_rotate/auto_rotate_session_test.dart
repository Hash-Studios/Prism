import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/auto_rotate/domain/entities/auto_rotate_config.dart';
import 'package:Prism/features/auto_rotate/domain/repositories/auto_rotate_repository.dart';
import 'package:Prism/features/auto_rotate/views/widgets/auto_rotate_session_listener.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/session/biz/bloc/session_bloc.j.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/main.dart' as app;
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/profile_user_fixture.dart';

class _MockAutoRotateBloc extends MockBloc<AutoRotateEvent, AutoRotateState> implements AutoRotateBloc {
  @override
  bool ownsNotices(AutoRotateState state) => true;
}

class _MockSessionBloc extends MockBloc<SessionEvent, SessionState> implements SessionBloc {}

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

class _MockFoldersBloc extends MockBloc<FoldersEvent, FoldersState> implements FoldersBloc {}

class _FakeAutoRotateRepository implements AutoRotateRepository {
  _FakeAutoRotateRepository({this.config = const AutoRotateConfig()});

  AutoRotateConfig config;
  bool running = false;
  bool nextStopResult = true;
  int stops = 0;

  String? lastError;

  @override
  Future<AutoRotateConfig> loadConfig({String? ownerId}) async => config;

  @override
  Future<void> saveConfig(AutoRotateConfig config, {String? ownerId}) async => this.config = config;

  @override
  Future<bool> start(AutoRotateConfig config, List<String> imageUrls) async {
    running = true;
    return true;
  }

  @override
  Future<bool> stop() async {
    stops++;
    if (nextStopResult) running = false;
    return nextStopResult;
  }

  @override
  Future<AutoRotateStatus> status() async => AutoRotateStatus(isRunning: running, lastError: lastError);

  @override
  Future<bool> rotateNow() async => true;

  @override
  Future<List<String>> resolveSources(List<String> imageUrls) async => imageUrls;

  @override
  Future<List<String>?> loadAppliedSources() async => null;

  @override
  Future<List<String>> listDownloads() async => const <String>[];

  @override
  Future<List<String>?> loadRemoteUrls(AutoRotateSource source, {String? category}) async => const <String>[];

  @override
  Future<({bool found, List<String> urls})?> loadFolderUrls(String folderId, {required String userId}) async =>
      (found: false, urls: const <String>[]);

  @override
  Future<Set<WallpaperTarget>> supportedTargets() async => WallpaperTarget.values.toSet();

  @override
  Future<bool> consumeBatteryTip() async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.resetSession();
  });
  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.resetSession();
    AnalyticsRuntime.reset();
  });

  testWidgets('first confirmed non-Pro session revokes rotation even with stale guest premium', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<SessionState> states = StreamController<SessionState>();
    final SessionState initial = SessionState.initial();
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, states.stream, initialState: initial);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    states.add(
      const SessionState(
        status: LoadStatus.success,
        session: SessionEntity(userId: '', loggedIn: false, premium: true, subscriptionTier: 'pro'),
      ),
    );
    await tester.pump();

    verify(() => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''))).called(1);
    await states.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('an already-successful initial snapshot still syncs entitlement', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    const SessionState initial = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: initial);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();

    verify(
      () => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a')),
    ).called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('late pass restore updates the signed-in owner entitlement', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final DateTime passUntil = DateTime.now().add(const Duration(days: 7));
    const SessionState session = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: false, subscriptionTier: 'free'),
    );
    app_state.prismUser = profileUser(id: 'account-a');
    CoinsService.instance.setPassesForTest(Passes.empty);
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: session);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();
    CoinsService.instance.setPassesForTest(Passes(autoRotatePassUntil: passUntil));
    await tester.pump();

    verify(
      () => autoRotateBloc.add(
        AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a', passUntil: passUntil),
      ),
    ).called(1);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('does not grant another account’s pass to the current session', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final DateTime passUntil = DateTime.now().add(const Duration(days: 7));
    const SessionState session = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: false, subscriptionTier: 'free'),
    );
    app_state.prismUser = profileUser(id: 'account-b');
    CoinsService.instance.setPassesForTest(Passes(autoRotatePassUntil: passUntil));
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: session);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();
    verify(
      () => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'account-a')),
    ).called(1);
    CoinsService.instance.setPassesForTest(Passes.empty);
    await tester.pump();

    verifyNever(
      () => autoRotateBloc.add(
        AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a', passUntil: passUntil),
      ),
    );
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('does not grant a guest pass and removes its pass listener on disposal', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final DateTime passUntil = DateTime.now().add(const Duration(days: 7));
    const SessionState guestSession = SessionState(status: LoadStatus.success, session: SessionEntity.guest);
    CoinsService.instance.setPassesForTest(Passes.empty);
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: guestSession);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();
    CoinsService.instance.passesNotifier.value = Passes(autoRotatePassUntil: passUntil);
    await tester.pump();
    verify(() => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''))).called(1);
    verifyNever(
      () => autoRotateBloc.add(AutoRotateEvent.entitlementChanged(isPro: true, userId: '', passUntil: passUntil)),
    );

    await tester.pumpWidget(const SizedBox());
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.resetSession();
    CoinsService.instance.passesNotifier.value = Passes(autoRotatePassUntil: passUntil);
    await tester.pump();
    verifyNever(
      () => autoRotateBloc.add(AutoRotateEvent.entitlementChanged(isPro: true, userId: '', passUntil: passUntil)),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('does not send auto-rotate events off Android', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    const SessionState initial = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: initial);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();

    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('sign-out revokes rotation even when the prior entitlement still says premium', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<SessionState> states = StreamController<SessionState>();
    const SessionState initial = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, states.stream, initialState: initial);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();
    states.add(
      const SessionState(
        status: LoadStatus.success,
        session: SessionEntity(userId: '', loggedIn: false, premium: true, subscriptionTier: 'pro'),
      ),
    );
    await tester.pump();

    verify(() => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''))).called(1);
    await states.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('confirmed account switch sends the new identity to the shared bloc', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<SessionState> states = StreamController<SessionState>();
    const SessionState initial = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, states.stream, initialState: initial);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pump();
    states.add(
      const SessionState(
        status: LoadStatus.success,
        session: SessionEntity(userId: 'account-b', loggedIn: true, premium: true, subscriptionTier: 'pro'),
      ),
    );
    await tester.pump();

    verify(
      () => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b')),
    ).called(1);
    await states.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('loading and failed sessions do not revoke rotation', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<SessionState> states = StreamController<SessionState>();
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, states.stream, initialState: SessionState.initial());
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial(),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    states
      ..add(const SessionState(status: LoadStatus.loading, session: SessionEntity.guest))
      ..add(const SessionState(status: LoadStatus.failure, session: SessionEntity.guest));
    await tester.pump();

    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: '')));
    await states.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('favorites from the active account reach auto-rotate outside its screen', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<FavouriteWallsState> favourites = StreamController<FavouriteWallsState>();
    const SessionState session = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: session);
    whenListen(favouriteWallsBloc, favourites.stream, initialState: FavouriteWallsState.initial());

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    favourites.add(
      const FavouriteWallsState(
        status: LoadStatus.success,
        actionStatus: ActionStatus.success,
        userId: 'account-a',
        items: <FavouriteWallEntity>[
          LegacyFavouriteWall(
            id: 'wall-a',
            source: WallpaperSource.prism,
            legacyPayload: <String, Object?>{'wallpaper_url': 'https://example.test/a.jpg'},
          ),
        ],
      ),
    );
    await tester.pump();

    verify(
      () => autoRotateBloc.add(const AutoRotateEvent.favouritesChanged(<String>['https://example.test/a.jpg'])),
    ).called(1);
    await favourites.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('favorites from a prior account are ignored', (tester) async {
    final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<FavouriteWallsState> favourites = StreamController<FavouriteWallsState>();
    const SessionState session = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-b', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
    whenListen(autoRotateBloc, const Stream<AutoRotateState>.empty(), initialState: AutoRotateState.initial());
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: session);
    whenListen(favouriteWallsBloc, favourites.stream, initialState: FavouriteWallsState.initial());

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    favourites.add(
      const FavouriteWallsState(
        status: LoadStatus.success,
        actionStatus: ActionStatus.success,
        userId: 'account-a',
        items: <FavouriteWallEntity>[
          LegacyFavouriteWall(
            id: 'wall-a',
            source: WallpaperSource.prism,
            legacyPayload: <String, Object?>{'wallpaper_url': 'https://example.test/a.jpg'},
          ),
        ],
      ),
    );
    await tester.pump();

    verifyNever(
      () => autoRotateBloc.add(const AutoRotateEvent.favouritesChanged(<String>['https://example.test/a.jpg'])),
    );
    await favourites.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('session revocation survives app subtree restart without replacing the shared bloc', (tester) async {
    final _FakeAutoRotateRepository repository = _FakeAutoRotateRepository(
      config: const AutoRotateConfig(enabled: true),
    );
    final AutoRotateBloc bloc = AutoRotateBloc(repository);
    AutoRotateBloc? beforeRestart;
    await tester.pumpWidget(
      BlocProvider<AutoRotateBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: app.RestartWidget(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    beforeRestart = context.read<AutoRotateBloc>();
                    app.RestartWidget.restartApp(context);
                  },
                  child: const Text('restart'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    bloc.add(
      const AutoRotateEvent.started(favouriteUrls: <String>['https://a.test/1', 'https://a.test/2'], isPro: true),
    );
    await tester.pumpAndSettle();
    expect(bloc.state.status.isRunning, isTrue);
    bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''));
    await tester.pumpAndSettle();
    expect(bloc.state.loaded, isTrue);
    expect(bloc.state.config.enabled, isFalse);
    expect(bloc.state.status.isRunning, isFalse);

    expect(repository.stops, 1);
    expect(repository.config.enabled, isFalse);
    await tester.tap(find.text('restart'));
    await tester.pumpAndSettle();

    expect(tester.element(find.text('restart')).read<AutoRotateBloc>(), same(bloc));
    expect(bloc.isClosed, isFalse);
    expect(beforeRestart, same(bloc));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(bloc.close);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a pro lapse above MaterialApp still shows the localized reason', (tester) async {
    await _expectAutoRotateToast(tester, aboveMaterialApp: true);
  });

  testWidgets('a pro lapse under MaterialApp shows the localized reason', (tester) async {
    await _expectAutoRotateToast(tester);
  });

  testWidgets('a pro lapse in the app builder uses the app locale over the device locale', (tester) async {
    await _expectAutoRotateToast(
      tester,
      locale: const Locale('es'),
      deviceLocales: const <Locale>[Locale('de')],
      expectedLocale: const Locale('es'),
    );
  });

  testWidgets('a pro lapse above MaterialApp uses the first supported preferred device locale', (tester) async {
    await _expectAutoRotateToast(
      tester,
      aboveMaterialApp: true,
      locale: const Locale('de'),
      deviceLocales: const <Locale>[Locale('fr'), Locale('es', 'MX')],
      expectedLocale: const Locale('es'),
    );
  });

  testWidgets('a pro lapse above MaterialApp falls back to English for unsupported device locales', (tester) async {
    await _expectAutoRotateToast(
      tester,
      aboveMaterialApp: true,
      locale: const Locale('es'),
      deviceLocales: const <Locale>[Locale('fr'), Locale('ja')],
    );
  });

  for (final AutoRotateStopReason reason in AutoRotateStopReason.values) {
    testWidgets('a ${reason.name} stop in the app builder shows the folder name and acknowledges once', (tester) async {
      await _expectAutoRotateToast(
        tester,
        locale: const Locale('es'),
        deviceLocales: const <Locale>[Locale('de')],
        expectedLocale: const Locale('es'),
        folderStop: (reason: reason, folderName: 'Calm'),
      );
    });
  }

  testWidgets('a category too-few stop shows the English toast once and acknowledges', (tester) async {
    await _expectAutoRotateToast(
      tester,
      sourceStop: (tooFew: true, source: AutoRotateSource.category, categoryName: 'Nature'),
      expectedText: 'Auto-rotate is off: fewer than 2 wallpapers in Nature can rotate.',
    );
  });

  testWidgets('a history too-few stop shows the English toast once and acknowledges', (tester) async {
    await _expectAutoRotateToast(
      tester,
      sourceStop: (tooFew: true, source: AutoRotateSource.history, categoryName: 'Nature'),
      expectedText: 'Auto-rotate is off: fewer than 2 wallpapers in History can rotate.',
    );
  });

  testWidgets('a worker error stop shows the English toast once and acknowledges', (tester) async {
    await _expectAutoRotateToast(
      tester,
      sourceStop: (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'),
      expectedText: 'Auto-rotate is off because it could not change your wallpaper. Turn it on to try again.',
    );
  });

  for (final (String name, AutoRotateConfig config, String text) in <(String, AutoRotateConfig, String)>[
    ('worker error', const AutoRotateConfig(enabled: true), 'Auto-rotate is off because it could not change'),
    (
      'folder',
      const AutoRotateConfig(enabled: true, source: AutoRotateSource.folder, folderId: 'folder-1', folderName: 'Calm'),
      'Auto-rotate is off because the folder Calm was deleted.',
    ),
  ]) {
    for (final bool switches in <bool>[false, true]) {
      testWidgets('a published $name stop ${switches ? 'never shows after an account switch' : 'shows'}', (
        tester,
      ) async {
        final _FakeAutoRotateRepository repository = _FakeAutoRotateRepository(config: config)..lastError = 'boom';
        final AutoRotateBloc bloc = AutoRotateBloc(repository);
        final _MockSessionBloc sessionBloc = _MockSessionBloc();
        whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: SessionState.initial());
        final _MockFavouriteWallsBloc favourites = _MockFavouriteWallsBloc();
        whenListen(favourites, const Stream<FavouriteWallsState>.empty(), initialState: FavouriteWallsState.initial());
        await tester.pumpWidget(_listenerTree(bloc, sessionBloc, favourites));
        toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
        addTearDown(() => toasts.overlayResolver = null);
        bool published = false;
        final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen((AutoRotateState state) {
          if (published || (state.sourceStop == null && state.folderStop == null)) return;
          published = true;
          // The other account arrives after the notice is out and before its toast.
          if (switches) bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
        });

        bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
        for (int i = 0; i < 6; i++) {
          await tester.pump();
        }

        expect(published, isTrue);
        expect(find.textContaining(text), switches ? findsNothing : findsOneWidget);
        expect(bloc.state.sourceStop, isNull);
        expect(bloc.state.folderStop, isNull);
        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(subscription.cancel);
        await tester.runAsync(bloc.close);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }
  }

  for (final (String name, AutoRotateConfig config, bool isPro, String text)
      in <(String, AutoRotateConfig, bool, String)>[
        ('worker error', const AutoRotateConfig(enabled: true), true, 'Auto-rotate is off because it could not change'),
        (
          'folder',
          const AutoRotateConfig(
            enabled: true,
            source: AutoRotateSource.folder,
            folderId: 'folder-1',
            folderName: 'Calm',
          ),
          true,
          'Auto-rotate is off because the folder Calm was deleted.',
        ),
        (
          'pro lapse',
          const AutoRotateConfig(enabled: true),
          false,
          'Auto-rotate is off because your Prism Pro plan or pass ended.',
        ),
      ]) {
    testWidgets('a published $name notice never shows after switching A to B and back to A', (tester) async {
      final _FakeAutoRotateRepository repository = _FakeAutoRotateRepository(config: config)
        ..running = !isPro
        ..lastError = isPro ? 'boom' : null;
      final AutoRotateBloc bloc = AutoRotateBloc(repository);
      final _MockSessionBloc sessionBloc = _MockSessionBloc();
      whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: SessionState.initial());
      final _MockFavouriteWallsBloc favourites = _MockFavouriteWallsBloc();
      whenListen(favourites, const Stream<FavouriteWallsState>.empty(), initialState: FavouriteWallsState.initial());
      await tester.pumpWidget(_listenerTree(bloc, sessionBloc, favourites));
      toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
      addTearDown(() => toasts.overlayResolver = null);
      bool published = false;
      final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen((AutoRotateState state) {
        if (published || (state.sourceStop == null && state.folderStop == null && !state.proLapsed)) return;
        published = true;
        bloc
          ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'))
          ..add(AutoRotateEvent.entitlementChanged(isPro: isPro, userId: 'account-a'));
      });

      bloc.add(AutoRotateEvent.entitlementChanged(isPro: isPro, userId: 'account-a'));
      for (int i = 0; i < 6; i++) {
        await tester.pump();
      }

      expect(published, isTrue);
      expect(find.textContaining(text), findsNothing);
      expect(bloc.state.sourceStop, isNull);
      expect(bloc.state.folderStop, isNull);
      expect(bloc.state.proLapsed, isFalse);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(subscription.cancel);
      await tester.runAsync(bloc.close);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('after suppressing an old account notice, the new account own notice still shows', (tester) async {
    final _FakeAutoRotateRepository repository = _FakeAutoRotateRepository(
      config: const AutoRotateConfig(enabled: true),
    )..lastError = 'boom';
    final AutoRotateBloc bloc = AutoRotateBloc(repository);
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: SessionState.initial());
    final _MockFavouriteWallsBloc favourites = _MockFavouriteWallsBloc();
    whenListen(favourites, const Stream<FavouriteWallsState>.empty(), initialState: FavouriteWallsState.initial());
    await tester.pumpWidget(_listenerTree(bloc, sessionBloc, favourites));
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
    addTearDown(() => toasts.overlayResolver = null);
    bool switched = false;
    final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen((AutoRotateState state) {
      if (switched || state.sourceStop == null) return;
      switched = true;
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
    });

    bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
    for (int i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(switched, isTrue);
    expect(find.textContaining('Auto-rotate is off because it could not change'), findsNothing);

    repository
      ..config = const AutoRotateConfig(enabled: true)
      ..lastError = 'boom';
    bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
    for (int i = 0; i < 6; i++) {
      await tester.pump();
    }

    expect(find.textContaining('Auto-rotate is off because it could not change'), findsOneWidget);
    expect(bloc.state.sourceStop, isNull);
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(subscription.cancel);
    await tester.runAsync(bloc.close);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('resume retries a failed signed-out stop without RevenueCat refresh', (tester) async {
    final _FakeAutoRotateRepository repository = _FakeAutoRotateRepository(
      config: const AutoRotateConfig(enabled: true),
    );
    final AutoRotateBloc autoRotateBloc = AutoRotateBloc(repository);
    final _MockSessionBloc sessionBloc = _MockSessionBloc();
    final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
    final StreamController<SessionState> sessions = StreamController<SessionState>();
    const SessionState proSession = SessionState(
      status: LoadStatus.success,
      session: SessionEntity(userId: 'account-a', loggedIn: true, premium: true, subscriptionTier: 'pro'),
    );
    whenListen(sessionBloc, sessions.stream, initialState: proSession);
    whenListen(
      favouriteWallsBloc,
      const Stream<FavouriteWallsState>.empty(),
      initialState: const FavouriteWallsState(
        status: LoadStatus.success,
        actionStatus: ActionStatus.success,
        userId: 'account-a',
        items: <FavouriteWallEntity>[
          LegacyFavouriteWall(
            id: 'wall-a',
            source: WallpaperSource.prism,
            legacyPayload: <String, Object?>{'wallpaper_url': 'https://example.test/a.jpg'},
          ),
          LegacyFavouriteWall(
            id: 'wall-b',
            source: WallpaperSource.prism,
            legacyPayload: <String, Object?>{'wallpaper_url': 'https://example.test/b.jpg'},
          ),
        ],
      ),
    );

    await tester.pumpWidget(_listenerTree(autoRotateBloc, sessionBloc, favouriteWallsBloc));
    await tester.pumpAndSettle();
    expect(autoRotateBloc.state.status.isRunning, isTrue);

    repository.nextStopResult = false;
    sessions.add(const SessionState(status: LoadStatus.success, session: SessionEntity.guest));
    await tester.pumpAndSettle();
    expect(repository.stops, 1);
    expect(autoRotateBloc.state.status.isRunning, isTrue);
    expect(autoRotateBloc.state.config.enabled, isFalse);

    repository.nextStopResult = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(repository.stops, 2);
    expect(autoRotateBloc.state.status.isRunning, isFalse);
    expect(autoRotateBloc.state.config.enabled, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(autoRotateBloc.close);
    await sessions.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

Future<void> _expectAutoRotateToast(
  WidgetTester tester, {
  bool aboveMaterialApp = false,
  Locale? locale,
  List<Locale>? deviceLocales,
  Locale expectedLocale = const Locale('en'),
  AutoRotateFolderStop? folderStop,
  AutoRotateSourceStop? sourceStop,
  String? expectedText,
}) async {
  if (deviceLocales != null) {
    tester.platformDispatcher.localesTestValue = deviceLocales;
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  }
  final _MockAutoRotateBloc autoRotateBloc = _MockAutoRotateBloc();
  final _MockSessionBloc sessionBloc = _MockSessionBloc();
  final _MockFavouriteWallsBloc favouriteWallsBloc = _MockFavouriteWallsBloc();
  final _MockFoldersBloc foldersBloc = _MockFoldersBloc();
  final StreamController<AutoRotateState> states = StreamController<AutoRotateState>();
  when(() => autoRotateBloc.state).thenReturn(AutoRotateState.initial());
  when(() => sessionBloc.state).thenReturn(SessionState.initial());
  when(() => favouriteWallsBloc.state).thenReturn(FavouriteWallsState.initial());
  when(() => foldersBloc.state).thenReturn(FoldersState.initial());
  whenListen(autoRotateBloc, states.stream, initialState: AutoRotateState.initial());
  whenListen(sessionBloc, const Stream<SessionState>.empty(), initialState: SessionState.initial());
  whenListen(
    favouriteWallsBloc,
    const Stream<FavouriteWallsState>.empty(),
    initialState: FavouriteWallsState.initial(),
  );
  whenListen(foldersBloc, const Stream<FoldersState>.empty(), initialState: FoldersState.initial());
  addTearDown(() async {
    toasts.overlayResolver = null;
    await states.close();
  });

  final Widget app = MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: aboveMaterialApp
        ? null
        : (context, child) => AutoRotateSessionListener(child: child ?? const SizedBox.shrink()),
    home: const SizedBox.shrink(),
  );
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<AutoRotateBloc>.value(value: autoRotateBloc),
        BlocProvider<SessionBloc>.value(value: sessionBloc),
        BlocProvider<FavouriteWallsBloc>.value(value: favouriteWallsBloc),
        BlocProvider<FoldersBloc>.value(value: foldersBloc),
      ],
      child: aboveMaterialApp ? AutoRotateSessionListener(child: app) : app,
    ),
  );
  toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);

  final AutoRotateState announced = AutoRotateState.initial().copyWith(
    proLapsed: folderStop == null && sourceStop == null,
    folderStop: folderStop,
    sourceStop: sourceStop,
  );
  when(() => autoRotateBloc.state).thenReturn(announced);
  states.add(announced);
  await tester.pump();
  await tester.pump();

  final AppLocalizations messages = lookupAppLocalizations(expectedLocale);
  final String text =
      expectedText ??
      (folderStop == null
          ? messages.wallpaperAutoRotateOffEnded
          : switch (folderStop.reason) {
              AutoRotateStopReason.folderDeleted => messages.wallpaperAutoRotateStoppedFolderDeleted(
                folderStop.folderName,
              ),
              AutoRotateStopReason.folderEmpty => messages.wallpaperAutoRotateStoppedFolderEmpty(folderStop.folderName),
            });
  expect(find.text(text), findsOneWidget);

  states.add(announced.copyWith(favouriteCount: 1));
  await tester.pump();
  expect(find.text(text), findsOneWidget);
  if (sourceStop != null) {
    verify(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged())).called(1);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.proLapseAcknowledged()));
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.folderStopAcknowledged()));
  } else if (folderStop == null) {
    verify(() => autoRotateBloc.add(const AutoRotateEvent.proLapseAcknowledged())).called(1);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.folderStopAcknowledged()));
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged()));
  } else {
    verify(() => autoRotateBloc.add(const AutoRotateEvent.folderStopAcknowledged())).called(1);
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.proLapseAcknowledged()));
    verifyNever(() => autoRotateBloc.add(const AutoRotateEvent.sourceStopAcknowledged()));
  }

  // Let the toast release its overlay entry before the next test replaces the app.
  await tester.pump(const Duration(seconds: 20));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpWidget(const SizedBox.shrink());
}

Widget _listenerTree(AutoRotateBloc autoRotateBloc, SessionBloc sessionBloc, FavouriteWallsBloc favouriteWallsBloc) {
  final _MockFoldersBloc foldersBloc = _MockFoldersBloc();
  whenListen(foldersBloc, const Stream<FoldersState>.empty(), initialState: FoldersState.initial());
  return MultiBlocProvider(
    providers: [
      BlocProvider<AutoRotateBloc>.value(value: autoRotateBloc),
      BlocProvider<SessionBloc>.value(value: sessionBloc),
      BlocProvider<FavouriteWallsBloc>.value(value: favouriteWallsBloc),
      BlocProvider<FoldersBloc>.value(value: foldersBloc),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AutoRotateSessionListener(child: SizedBox()),
    ),
  );
}
