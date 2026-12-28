// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:Prism/auth/google_auth.dart' show WrongAccountException;
import 'package:Prism/core/account/delete_account_service.dart';
import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/core/router/not_found_page.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/original_access_prompt.dart';
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/deep_link_input/domain/deep_link_input_workflow.dart';
import 'package:Prism/features/deep_link_input/views/pages/deep_link_input_page.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/data/repo/onboarding_v2_repo.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/complete_onboarding_v2_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/fetch_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/follow_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/save_interests_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/taste_quiz/biz/bloc/taste_quiz_bloc.j.dart';
import 'package:Prism/features/taste_quiz/domain/entities/taste_quiz.dart';
import 'package:Prism/features/taste_quiz/domain/repositories/taste_quiz_repository.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart' hide Result;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mocktail/mocktail.dart';

import '../../features/taste_quiz/taste_quiz_fixtures.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_coin_gate_port.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';
import '../../support/test_firebase_auth.dart';

class _CustomUnknownError implements Exception {}

class _MockFetchStarterPackUseCase extends Mock implements FetchStarterPackUseCase {}

class _MockSaveInterestsUseCase extends Mock implements SaveInterestsUseCase {}

class _MockFollowStarterPackUseCase extends Mock implements FollowStarterPackUseCase {}

class _MockCompleteOnboardingV2UseCase extends Mock implements CompleteOnboardingV2UseCase {}

class _MockFirstWallpaperService extends Mock implements FirstWallpaperService {}

class _MockCategoryFeedRepository extends Mock implements CategoryFeedRepository {}

class _MockOnboardingV2Repository extends Mock implements OnboardingV2Repository {}

class _MockSettingsLocalDataSource extends Mock implements SettingsLocalDataSource {}

class _MockFirebaseRemoteConfig extends Mock implements FirebaseRemoteConfig {}

class _MockAiGenerationRepository extends Mock implements AiGenerationRepositoryImpl {}

class _MockTasteQuizRepository extends Mock implements TasteQuizRepository {}

class _TestImagePicker extends ImagePickerPlatform {
  Future<XFile?> Function() choose = () async => XFile('/picked/wallpaper.png');
  int calls = 0;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) {
    calls++;
    return choose();
  }
}

class _DeepLinkInputTestRouter extends AppRouter {
  _DeepLinkInputTestRouter(this.workflow, {this.throwOnReplace = false});

  final DeepLinkInputWorkflow workflow;
  final bool throwOnReplace;

  @override
  Future<T?> replace<T extends Object?>(PageRouteInfo route, {OnNavigationFailure? onFailure}) {
    if (throwOnReplace) {
      return Future<T?>.error(StateError('replace failed'));
    }
    return super.replace<T>(route, onFailure: onFailure);
  }

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo('InputHost', builder: (_) => DeepLinkInputPage(workflow: workflow)),
    ),
    for (final String name in <String>[EditWallRoute.name, WallpaperFilterRoute.name])
      AutoRoute(
        path: '/$name',
        page: PageInfo(name, builder: (_) => const Scaffold(body: Text('Destination'))),
      ),
  ];
}

class _NotFoundTestRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/not-found',
      page: PageInfo(NotFoundRoute.name, builder: (_) => const NotFoundPage()),
    ),
    RedirectRoute(path: '*', redirectTo: '/not-found'),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAppAnalytics recorder;

  setUpAll(() {
    registerFallbackValue(const <String>[]);
    registerFallbackValue(const NoParams());
  });

  setUp(() async {
    recorder = FakeAppAnalytics();
    AnalyticsRuntime.instance = recorder;
    await TestFirebaseAuth.instance.install('user-1');
    app_state.prismUser = profileUser(id: 'user-1');
  });

  tearDown(() {
    AnalyticsRuntime.reset();
  });

  group('analyticsErrorCode', () {
    test('normalizes Firebase, Platform, Firestore, Failure, and standard Dart errors without runtimeType', () {
      expect(analyticsErrorCode(FirebaseAuthException(code: 'user-not-found')), 'user_not_found');
      expect(analyticsErrorCode(FirebaseAuthException(code: '')), 'firebase_error');
      expect(
        analyticsErrorCode(FirebaseFunctionsException(code: 'deadline-exceeded', message: 'slow')),
        'deadline_exceeded',
      );
      expect(analyticsErrorCode(FirebaseException(plugin: 'storage', code: 'object-not-found')), 'object_not_found');
      expect(analyticsErrorCode(FirestoreError(message: 'boom', code: 'permission-denied')), 'permission_denied');
      expect(analyticsErrorCode(FirestoreError(message: 'boom', original: TimeoutException('slow'))), 'timeout');
      expect(analyticsErrorCode(const NetworkFailure('offline')), 'network_error');
      expect(analyticsErrorCode(const ServerFailure('500', code: 'rate-limited')), 'rate_limited');
      expect(analyticsErrorCode(const CacheFailure('miss')), 'cache_error');
      expect(analyticsErrorCode(const ValidationFailure('bad')), 'validation_error');
      expect(analyticsErrorCode(const UnknownFailure('?')), 'unknown');
      expect(analyticsErrorCode(PlatformException(code: 'NETWORK-ERROR')), 'network_error');
      expect(analyticsErrorCode(PlatformException(code: '')), 'platform_error');
      expect(analyticsErrorCode(TimeoutException('slow')), 'timeout');
      expect(analyticsErrorCode(const SocketException('closed')), 'socket_error');
      expect(analyticsErrorCode(const HttpException('bad gateway')), 'http_error');
      expect(analyticsErrorCode(const FormatException('bad json')), 'format_error');
      expect(analyticsErrorCode(FlutterError('widget error')), 'flutter_error');
      const Object rawValue = 1;
      TypeError? typeError;
      try {
        expect(rawValue as String, isEmpty);
      } on TypeError catch (error) {
        typeError = error;
      }
      expect(analyticsErrorCode(typeError!), 'type_error');
      expect(analyticsErrorCode(AssertionError('invariant')), 'assertion_error');
      expect(analyticsErrorCode(RangeError.range(5, 0, 3)), 'range_error');
      expect(analyticsErrorCode(ArgumentError('bad arg')), 'argument_error');
      expect(analyticsErrorCode(UnimplementedError('todo')), 'unimplemented_error');
      expect(analyticsErrorCode(UnsupportedError('nope')), 'unsupported_error');
      expect(analyticsErrorCode(StateError('bad state')), 'state_error');
      expect(analyticsErrorCode(_CustomUnknownError()), 'unknown');
    });
  });

  group('sanitizeNotFoundPath & NotFoundPage', () {
    test('keeps only safe top-level route segment and strips IDs or invite codes', () {
      expect(sanitizeNotFoundPath('/user/secret_user_123?ref=abc'), '/user');
      expect(sanitizeNotFoundPath('/refer/INVITE999'), '/refer');
      expect(sanitizeNotFoundPath('/user/%FF'), 'unknown');
      expect(sanitizeNotFoundPath('/99999/secret'), 'unknown');
      expect(sanitizeNotFoundPath(''), 'unknown');
      expect(sanitizeNotFoundPath(null), 'unknown');
    });

    testWidgets('transformAndRecordIncomingDeepLink handles malformed links and custom schemes without leaking', (
      tester,
    ) async {
      const DeepLinkParser parser = DeepLinkParser();

      final Uri malformed = transformAndRecordIncomingDeepLink(parser, Uri.parse('https://prismwalls.com/user/%FF'));
      expect(malformed.path, '/not-found');
      expect(malformed.queryParameters['_prism_invalid_link'], '1');

      final _NotFoundTestRouter router = _NotFoundTestRouter();
      addTearDown(router.dispose);
      final Uri customScheme = transformAndRecordIncomingDeepLink(parser, Uri.parse('prism://user/alice/extra'));
      expect(customScheme.path, '/user/alice/extra');

      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(deepLinkBuilder: (_) => DeepLink.path(customScheme.path)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await AnalyticsRuntime.instance.flush();

      final NotFoundViewedEvent event = recorder.events.whereType<NotFoundViewedEvent>().single;
      expect(event.path, '/user');
    });

    testWidgets('uses sanitized incoming path instead of /not-found when wildcard-redirected', (tester) async {
      final _NotFoundTestRouter router = _NotFoundTestRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(
            deepLinkBuilder: (_) {
              NotFoundPage.recordIncomingPath('/secret_area/user_999?invite=ABC');
              return const DeepLink.path('/secret_area/user_999?invite=ABC');
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await AnalyticsRuntime.instance.flush();

      final NotFoundViewedEvent event = recorder.events.whereType<NotFoundViewedEvent>().single;
      expect(event.path, '/secret_area');
    });
  });

  group('DeleteAccountService analytics', () {
    test('tracks account_delete_completed on success', () async {
      final DeleteAccountService service = DeleteAccountService(
        reauthenticate: () async {},
        deleteOnServer: () async {},
        signOut: () async => true,
        clearLocalData: (_) async {},
      );

      final bool deleted = await service.deleteAccount();

      expect(deleted, isTrue);
      final AccountDeleteCompletedEvent event = recorder.events.whereType<AccountDeleteCompletedEvent>().single;
      expect(event.eventName, 'account_delete_completed');
      expect(event.durationMs, greaterThanOrEqualTo(0));
    });

    test('tracks only account_delete_cancelled (no failure) on cancelled reauth', () async {
      final DeleteAccountService service = DeleteAccountService(
        reauthenticate: () async => throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        deleteOnServer: () async {},
        signOut: () async => true,
        clearLocalData: (_) async {},
      );

      await expectLater(service.deleteAccount(), throwsA(isA<GoogleSignInException>()));

      expect(recorder.events.whereType<AccountDeleteCancelledEvent>().single.stage, 'reauth');
      expect(recorder.events.whereType<AccountDeleteFailedEvent>(), isEmpty);
    });

    test('tracks wrong_account failure when WrongAccountException is thrown', () async {
      final DeleteAccountService service = DeleteAccountService(
        reauthenticate: () async =>
            throw const WrongAccountException(selectedEmail: 'other@example.com', expectedEmail: 'user@example.com'),
        deleteOnServer: () async {},
        signOut: () async => true,
        clearLocalData: (_) async {},
      );

      await expectLater(service.deleteAccount(), throwsA(isA<WrongAccountException>()));

      expect(
        recorder.events.whereType<AccountDeleteFailedEvent>().single.reason,
        AccountDeleteFailReasonValue.wrongAccount,
      );
    });

    test('tracks requires_recent_login failure when error contains requires-recent-login', () async {
      final DeleteAccountService service = DeleteAccountService(
        reauthenticate: () async {},
        deleteOnServer: () async => throw StateError('requires-recent-login'),
        signOut: () async => true,
        clearLocalData: (_) async {},
      );

      await expectLater(service.deleteAccount(), throwsStateError);

      expect(
        recorder.events.whereType<AccountDeleteFailedEvent>().single.reason,
        AccountDeleteFailReasonValue.requiresRecentLogin,
      );
    });
  });

  group('UsernameService analytics', () {
    test('tracks username_claim_result on success and failure with obfuscation-safe error_code', () async {
      final UsernameService ok = UsernameService(request: (_) async => <String, Object?>{'username': 'prism_user'});
      expect(await ok.claim('prism_user', initial: true), 'prism_user');

      final UsernameClaimResultEvent success = recorder.events.whereType<UsernameClaimResultEvent>().single;
      expect(success.result, BinaryResultValue.success);
      expect(success.initial, isTrue);
      expect(success.errorCode, isNull);

      final UsernameService failing = UsernameService(request: (_) async => throw StateError('taken'));
      await expectLater(failing.claim('taken'), throwsStateError);

      final UsernameClaimResultEvent failure = recorder.events.whereType<UsernameClaimResultEvent>().last;
      expect(failure.result, BinaryResultValue.failure);
      expect(failure.initial, isFalse);
      expect(failure.errorCode, 'state_error');
    });
  });

  group('CoinsService.logCoinError analytics', () {
    test('emits coin_operation_failed with sanitized error_code and skips recovered errors', () {
      CoinsService.instance.logCoinError(sourceTag: 'coins.retry', error: StateError('transient'), recovered: true);
      expect(recorder.events.whereType<CoinOperationFailedEvent>(), isEmpty);

      CoinsService.instance.logCoinError(sourceTag: 'coins.test', error: StateError('boom'));

      final CoinOperationFailedEvent event = recorder.events.whereType<CoinOperationFailedEvent>().single;
      expect(event.sourceTag, 'coins.test');
      expect(event.errorCode, 'state_error');
    });
  });

  group('InternetConnectivityService analytics', () {
    test('skips initial online probe and records foreground-only offline plus reconnect duration', () async {
      DateTime now = DateTime.utc(2026, 6, 1, 12);
      bool onlineResponse = true;
      final MockClient client = MockClient((http.Request _) async {
        if (!onlineResponse) throw StateError('offline');
        return http.Response('', 200);
      });
      final InternetConnectivityService service = InternetConnectivityService.forTesting(
        httpClient: client,
        clock: () => now,
        observeLifecycle: false,
      );
      addTearDown(service.dispose);

      expect(await service.checkConnection(force: true), isTrue);
      expect(recorder.events.whereType<ConnectivityChangedEvent>(), isEmpty);

      onlineResponse = false;
      now = now.add(const Duration(seconds: 5));
      expect(await service.checkConnection(force: true), isFalse);

      // Spend 4s offline in foreground, 60s in background (excluded), then 8s in foreground.
      now = now.add(const Duration(seconds: 4));
      service.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 60));
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      now = now.add(const Duration(seconds: 8));
      onlineResponse = true;
      expect(await service.checkConnection(force: true), isTrue);

      final List<ConnectivityChangedEvent> events = recorder.events.whereType<ConnectivityChangedEvent>().toList();
      expect(events, hasLength(2));
      expect(events[0].online, isFalse);
      expect(events[0].offlineDurationMs, isNull);
      expect(events[1].online, isTrue);
      expect(events[1].offlineDurationMs, 12000);
    });

    test('a drop reported while the app is inactive starts counting on resume', () async {
      DateTime now = DateTime.utc(2026, 6, 1, 12);
      final InternetConnectivityService service = InternetConnectivityService.forTesting(
        httpClient: MockClient((http.Request _) async => http.Response('', 200)),
        clock: () => now,
        observeLifecycle: false,
      );
      addTearDown(service.dispose);
      service.didChangeAppLifecycleState(AppLifecycleState.inactive);
      service.reportOffline();
      now = now.add(const Duration(seconds: 40));
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      now = now.add(const Duration(seconds: 3));
      await service.checkConnection(force: true);
      expect(recorder.events.whereType<ConnectivityChangedEvent>().last.offlineDurationMs, 3000);
    });
  });

  group('OnboardingV2Bloc analytics P0-1 / P1-3 / P2-6 / P2-12', () {
    late _MockFetchStarterPackUseCase fetchStarterPackUseCase;
    late _MockSaveInterestsUseCase saveInterestsUseCase;
    late _MockFollowStarterPackUseCase followStarterPackUseCase;
    late _MockCompleteOnboardingV2UseCase completeOnboardingUseCase;
    late _MockFirstWallpaperService firstWallpaperService;
    late _MockCategoryFeedRepository categoryFeedRepository;
    late _MockOnboardingV2Repository onboardingRepository;
    late _MockSettingsLocalDataSource settingsLocalDataSource;
    late _MockFirebaseRemoteConfig remoteConfig;
    late _MockAiGenerationRepository aiRepository;
    late _MockTasteQuizRepository tasteQuizRepository;

    OnboardingV2Bloc buildBloc() => OnboardingV2Bloc(
      fetchStarterPackUseCase,
      saveInterestsUseCase,
      followStarterPackUseCase,
      completeOnboardingUseCase,
      firstWallpaperService,
      categoryFeedRepository,
      onboardingRepository,
      settingsLocalDataSource,
      tasteQuizRepository,
      remoteConfig: remoteConfig,
      aiRepository: aiRepository,
      acquireGeneratedImage: (_) async => '/tmp/generated.jpg',
      loadLocalizations: () async => AppLocalizationsEn(),
      steps: OnboardingV2Step.values,
    );

    setUp(() {
      fetchStarterPackUseCase = _MockFetchStarterPackUseCase();
      saveInterestsUseCase = _MockSaveInterestsUseCase();
      followStarterPackUseCase = _MockFollowStarterPackUseCase();
      completeOnboardingUseCase = _MockCompleteOnboardingV2UseCase();
      firstWallpaperService = _MockFirstWallpaperService();
      categoryFeedRepository = _MockCategoryFeedRepository();
      onboardingRepository = _MockOnboardingV2Repository();
      settingsLocalDataSource = _MockSettingsLocalDataSource();
      remoteConfig = _MockFirebaseRemoteConfig();
      aiRepository = _MockAiGenerationRepository();
      tasteQuizRepository = _MockTasteQuizRepository();

      when(() => tasteQuizRepository.loadPlan(any())).thenAnswer((_) async => null);
      when(() => remoteConfig.getString(any())).thenReturn('');
      when(
        () => settingsLocalDataSource.get<String>(app_constants.personalizedInterestsLocalCacheKey, defaultValue: ''),
      ).thenReturn('');
      when(
        () => fetchStarterPackUseCase(const NoParams()),
      ).thenAnswer((_) async => Result.success(<OnboardingStarterCreatorEntity>[]));
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => null);
      when(() => firstWallpaperService.starterWallpaper()).thenAnswer((_) async => null);
      when(() => settingsLocalDataSource.set(any(), any())).thenAnswer((_) async {});
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: any(named: 'userId')),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: false)));
    });

    test(
      'skip and back emit onboarding_step_exited instead of onboarding_step_completed, and empty starter pack emits error',
      () async {
        final OnboardingV2Bloc bloc = buildBloc();
        addTearDown(bloc.close);

        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);

        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.starterPack);

        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);

        expect(
          recorder.events.whereType<OnboardingStepCompletedEvent>().map((OnboardingStepCompletedEvent e) => e.step),
          <String>['auth'],
        );
        final List<OnboardingStepExitedEvent> exited = recorder.events.whereType<OnboardingStepExitedEvent>().toList();
        expect(exited, hasLength(2));
        expect(exited[0].stepId, 'interests');
        expect(exited[0].action, OnboardingStepActionValue.skip);
        expect(exited[1].stepId, 'starter_pack');
        expect(exited[1].action, OnboardingStepActionValue.back);

        final OnboardingErrorShownEvent emptyPackError = recorder.events.whereType<OnboardingErrorShownEvent>().single;
        expect(emptyPackError.stepId, 'starter_pack');
        expect(emptyPackError.errorType, 'starter_pack_empty');
        expect(emptyPackError.isRetry, isFalse);

        // User retry tap does not emit a fake load_retry error.
        bloc.add(const OnboardingV2Event.loadRetried());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.loadStatus == LoadStatus.success);
        expect(
          recorder.events.whereType<OnboardingErrorShownEvent>().where(
            (OnboardingErrorShownEvent e) => e.errorType == 'load_retry',
          ),
          isEmpty,
        );
      },
    );

    test('backgrounding after stepBack exit does not emit a duplicate 0ms background abandon', () async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      final OnboardingV2Bloc bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.loadStatus == LoadStatus.success);

      final Future<OnboardingV2State> exitRequested = bloc.stream.firstWhere(
        (OnboardingV2State s) => s.navRequest == OnboardingV2NavRequest.exitApp,
      );
      bloc.add(const OnboardingV2Event.stepBack());
      await exitRequested;

      // SystemNavigator.pop() backgrounds the app right after exit abandon.
      bloc.onLifecycleStateChanged(AppLifecycleState.paused);

      final List<OnboardingStepAbandonedEvent> abandoned = recorder.events
          .whereType<OnboardingStepAbandonedEvent>()
          .toList();
      expect(abandoned, hasLength(1));
      expect(abandoned.single.reason, 'exit');
    });

    test('backgrounding after completing first_wallpaper does not emit a false 0ms abandon', () async {
      final OnboardingV2Bloc bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.aiGenerate);
      bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.firstWallpaper);

      bloc.add(const OnboardingV2Event.firstWallpaperActionCompleted(success: true, elapsedMs: 120));
      await bloc.stream.firstWhere((OnboardingV2State s) => s.wallpaperData.status == FirstWallpaperStatus.success);

      bloc.onLifecycleStateChanged(AppLifecycleState.paused);

      expect(recorder.events.whereType<OnboardingStepAbandonedEvent>(), isEmpty);
    });

    test('double-tapping interestsSkipped as guest completes onboarding only once', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      app_state.prismUser = app_constants.createGuestPrismUser();

      final Completer<void> saveGate = Completer<void>();
      when(() => settingsLocalDataSource.set(any(), any())).thenAnswer((_) => saveGate.future);

      final OnboardingV2Bloc bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.loadStatus == LoadStatus.success);
      bloc.add(const OnboardingV2Event.guestBrowseStarted());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);

      bloc.add(const OnboardingV2Event.interestsSkipped());
      bloc.add(const OnboardingV2Event.interestsSkipped());
      saveGate.complete();
      await bloc.stream.firstWhere(
        (OnboardingV2State s) => s.navRequest == OnboardingV2NavRequest.openDashboardAsGuest,
      );

      expect(recorder.events.whereType<OnboardingV2CompletedEvent>(), hasLength(1));
      final List<OnboardingStepExitedEvent> exited = recorder.events.whereType<OnboardingStepExitedEvent>().toList();
      expect(exited.map((OnboardingStepExitedEvent e) => e.stepId), <String>['auth', 'interests']);
      expect(exited.every((OnboardingStepExitedEvent e) => e.action == OnboardingStepActionValue.skip), isTrue);
    });

    test('Skip during a guest Continue save completes onboarding only once', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      final Completer<void> saveGate = Completer<void>();
      when(() => settingsLocalDataSource.set(any(), any())).thenAnswer((_) => saveGate.future);
      final OnboardingV2Bloc bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.loadStatus == LoadStatus.success);
      bloc.add(const OnboardingV2Event.guestBrowseStarted());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);
      for (final String interest in <String>['Nature', 'Space', 'Cars']) {
        bloc.add(OnboardingV2Event.interestToggled(interest));
      }
      final Future<OnboardingV2State> saving = bloc.stream.firstWhere(
        (OnboardingV2State s) => s.actionStatus == ActionStatus.inProgress,
      );
      bloc.add(const OnboardingV2Event.interestsConfirmed());
      await saving;
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await pumpEventQueue();
      saveGate.complete();
      await pumpEventQueue();

      expect(bloc.state.navRequest, OnboardingV2NavRequest.openDashboardAsGuest);
      expect(recorder.events.whereType<OnboardingV2CompletedEvent>(), hasLength(1));
    });

    test('failures of a step the user left are recorded but not reported as shown', () async {
      final OnboardingV2Bloc bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.firstWallpaperActionCompleted(success: false, elapsedMs: 5));
      bloc.add(const OnboardingV2Event.aiGenerationCompleted(imageUrl: null, thumbnailUrl: null));
      await pumpEventQueue();

      expect(recorder.events.whereType<OnboardingV2FirstWallpaperActionEvent>(), hasLength(1));
      expect(recorder.events.whereType<OnboardingErrorShownEvent>(), isEmpty);
    });

    test(
      'late first_wallpaper success after stepping back does not complete first_wallpaper or stop ai_generate',
      () async {
        final OnboardingV2Bloc bloc = buildBloc();
        addTearDown(bloc.close);

        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackSkipped());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.firstWallpaper);

        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((OnboardingV2State s) => s.step == OnboardingV2Step.aiGenerate);

        // Late completion arrives while the user is back on ai_generate.
        bloc.add(const OnboardingV2Event.firstWallpaperActionCompleted(success: true, elapsedMs: 120));
        await bloc.stream.firstWhere((OnboardingV2State s) => s.wallpaperData.status == FirstWallpaperStatus.success);

        expect(
          recorder.events.whereType<OnboardingStepCompletedEvent>().where(
            (OnboardingStepCompletedEvent e) => e.step == 'first_wallpaper',
          ),
          isEmpty,
        );

        // ai_generate's dwell timer must still be active when backgrounding.
        bloc.onLifecycleStateChanged(AppLifecycleState.paused);
        final OnboardingStepAbandonedEvent abandoned = recorder.events.whereType<OnboardingStepAbandonedEvent>().single;
        expect(abandoned.stepId, 'ai_generate');
        expect(abandoned.reason, 'background');
      },
    );
  });

  group('CoinGate & original_access_prompt analytics (B1)', () {
    test('CoinGate emits coin_gate_shown and a single coin_gate_choice with unified CoinSpendAction', () async {
      final FakeCoinGatePort port = FakeCoinGatePort(balance: 0);
      const CoinGateTags tags = CoinGateTags(
        spend: 'filter.spend',
        ad: 'filter.ad',
        insufficient: 'filter.insufficient',
      );

      final CoinGateResult result = await CoinGate(port).run(
        CoinGateSpec(
          action: CoinSpendAction.premiumFilter,
          tags: tags,
          upsellSource: 'upsell',
          upgradeSource: 'upgrade',
          precheckBalance: true,
          isMounted: () => true,
          perform: () async => true,
          choose: (_) async => CoinGateChoice.getCoins,
        ),
      );
      await AnalyticsRuntime.instance.flush();

      expect(result, CoinGateResult.cancelled);
      final CoinGateShownEvent shown = recorder.events.whereType<CoinGateShownEvent>().single;
      expect(shown.action, CoinSpendAction.premiumFilter);
      expect(shown.toWireParameters()['action'], 'premium_filter');
      expect(shown.phase, 'insufficient');
      expect(shown.cost, CoinSpendAction.premiumFilter.cost());
      expect(shown.balance, 0);
      expect(shown.canWatchAd, isTrue);

      final List<CoinGateChoiceEvent> choices = recorder.events.whereType<CoinGateChoiceEvent>().toList();
      expect(choices, hasLength(1));
      expect(choices.single.action, CoinSpendAction.premiumFilter);
      expect(choices.single.choice, CoinGateChoiceValue.getCoins);
      expect(choices.single.toWireParameters()['action'], 'premium_filter');
      expect(choices.single.toWireParameters()['choice'], 'get_coins');
      expect(choices.single.sourceTag, 'filter.insufficient');
      expect(choices.single.missing, CoinSpendAction.premiumFilter.cost());
    });

    test('coin gate events carry the price that the sheet shows', () async {
      CoinGatePrompt? shownPrompt;
      final FakeCoinGatePort port = FakeCoinGatePort(balance: 0);
      await CoinGate(port).run(
        CoinGateSpec(
          action: CoinSpendAction.wallpaperDownload,
          tags: const CoinGateTags(spend: 's', ad: 'a', insufficient: 'i'),
          upsellSource: 'upsell',
          upgradeSource: 'upgrade',
          precheckBalance: true,
          isMounted: () => true,
          perform: () async => true,
          resolvePrompt: (CoinGatePrompt prompt) => CoinGatePrompt(phase: prompt.phase, cost: 40, balance: 25),
          choose: (CoinGatePrompt prompt) async {
            shownPrompt = prompt;
            return CoinGateChoice.cancel;
          },
        ),
      );
      await AnalyticsRuntime.instance.flush();

      expect(shownPrompt?.cost, 40);
      expect(port.log, contains('nudge:i:40'));
      expect(recorder.events.whereType<CoinGateShownEvent>().single.cost, 40);
      final CoinGateChoiceEvent choice = recorder.events.whereType<CoinGateChoiceEvent>().single;
      expect(choice.cost, 40);
      expect(choice.missing, 15);
    });

    testWidgets('original_access_prompt Get coins emits unified CoinSpendAction and one get_coins choice', (
      tester,
    ) async {
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      addTearDown(getIt.reset);
      addTearDown(() => CoinsService.instance.balanceNotifier.value = 0);
      final AdConsent previousConsent = AdConsent.instance;
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
        requestTracking: () async => true,
        allowAdIdentifiers: ({required bool allowed}) async {},
      );
      addTearDown(() => AdConsent.instance = previousConsent);

      bool openedGetCoins = false;
      OriginalAccessQuote? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () async {
                  result = await quoteOriginalWithConsent(
                    context,
                    url: 'https://original.test/w1',
                    wallpaperId: 'w1',
                    wallpaperSource: WallpaperSource.prism,
                    action: OriginalAccessAction.edit,
                    label: 'Edit original',
                    quoteProvider: () async => const OriginalAccessQuote(10, 2),
                    onGetCoins: () => openedGetCoins = true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final Finder getCoinsButton = find.text(AppLocalizationsEn().economyGetCoins);
      expect(getCoinsButton, findsOneWidget);
      await tester.tap(getCoinsButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      await AnalyticsRuntime.instance.flush();

      expect(result, isNull);
      expect(openedGetCoins, isTrue);

      final CoinGateShownEvent shown = recorder.events.whereType<CoinGateShownEvent>().single;
      expect(shown.action, CoinSpendAction.wallpaperDownload);
      expect(shown.toWireParameters()['action'], 'wallpaper_download');
      expect(shown.phase, 'insufficient');
      expect(shown.cost, 10);
      expect(shown.balance, 2);

      final List<CoinGateChoiceEvent> choices = recorder.events.whereType<CoinGateChoiceEvent>().toList();
      expect(choices, hasLength(1));
      expect(choices.single.action, CoinSpendAction.wallpaperDownload);
      expect(choices.single.choice, CoinGateChoiceValue.getCoins);
      expect(choices.single.toWireParameters()['choice'], 'get_coins');
      expect(choices.single.sourceTag, 'original_access.edit');
      expect(choices.single.missing, 8);
    });
  });

  group('TasteQuizBloc taste_quiz_abandoned analytics (P1-5)', () {
    test('closing while playing logs taste_quiz_abandoned with rounds completed', () async {
      final TasteSignalStore store = TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore()));
      final TasteQuizBloc bloc = TasteQuizBloc(
        plan: quizPlan(),
        source: TasteQuizSource.onboarding,
        tasteSignals: store,
        feed: quizFeed(),
        clock: () => DateTime.utc(2026, 10, 28),
      );

      bloc.add(const TasteQuizEvent.picked(round: 0, side: QuizSide.left));
      bloc.add(const TasteQuizEvent.picked(round: 1, side: QuizSide.right));
      await Future<void>.delayed(Duration.zero);
      await bloc.close();
      await AnalyticsRuntime.instance.flush();

      final TasteQuizAbandonedEvent abandoned = recorder.events.whereType<TasteQuizAbandonedEvent>().single;
      expect(abandoned.source, TasteQuizSource.onboarding);
      expect(abandoned.roundsCompleted, 2);
      expect(abandoned.totalRounds, 6);
      expect(abandoned.phase, 'playing');
      expect(abandoned.durationMs, greaterThanOrEqualTo(0));
    });

    testWidgets('a pick that lands while the app is inactive keeps the next round paused', (tester) async {
      DateTime now = DateTime.utc(2026, 10, 28);
      final TasteQuizBloc bloc = TasteQuizBloc(
        plan: quizPlan(),
        source: TasteQuizSource.onboarding,
        tasteSignals: TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore())),
        feed: quizFeed(),
        clock: () => now,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      bloc.add(const TasteQuizEvent.picked(round: 0, side: QuizSide.left));
      await tester.pump();
      now = now.add(const Duration(seconds: 50));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      now = now.add(const Duration(seconds: 2));
      bloc.add(const TasteQuizEvent.picked(round: 1, side: QuizSide.left));
      await tester.pump();
      await tester.runAsync(bloc.close);

      expect(recorder.events.whereType<TasteQuizRoundPickedEvent>().last.durationMs, 2000);
    });

    test('closing after completing in tuning or finished does not emit a false taste_quiz_abandoned', () async {
      final TasteSignalStore store = TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore()));
      final TasteQuizBloc bloc = TasteQuizBloc(
        plan: quizPlan(),
        source: TasteQuizSource.onboarding,
        tasteSignals: store,
        feed: quizFeed(),
        clock: () => DateTime.utc(2026, 10, 28),
      );

      for (int round = 0; round < 6; round++) {
        bloc.add(TasteQuizEvent.picked(round: round, side: QuizSide.left));
      }
      await bloc.stream.firstWhere((TasteQuizState s) => s is TasteQuizTuning);
      await bloc.close();
      await AnalyticsRuntime.instance.flush();

      expect(recorder.events.whereType<TasteQuizCompletedEvent>(), hasLength(1));
      expect(recorder.events.whereType<TasteQuizAbandonedEvent>(), isEmpty);
    });
  });

  group('DeepLinkInputPage deep_link_input_* analytics (P1-7)', () {
    late ImagePickerPlatform previousPicker;
    late _TestImagePicker picker;

    setUp(() {
      previousPicker = ImagePickerPlatform.instance;
      picker = _TestImagePicker();
      ImagePickerPlatform.instance = picker;
    });

    tearDown(() {
      ImagePickerPlatform.instance = previousPicker;
    });

    Future<void> settleInputPage(WidgetTester tester) async {
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('picker cancel leaves page open and closing emits exactly one final cancelled result', (tester) async {
      picker.choose = () async => null;
      final _DeepLinkInputTestRouter router = _DeepLinkInputTestRouter(DeepLinkInputWorkflow.wallpaperFilter);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await settleInputPage(tester);

      await tester.tap(find.text(AppLocalizationsEn().deepLinkInputChooseImage));
      await settleInputPage(tester);
      await AnalyticsRuntime.instance.flush();

      expect(picker.calls, 1);
      expect(recorder.events.whereType<DeepLinkInputOpenedEvent>().single.workflow, 'wallpaperFilter');
      expect(recorder.events.whereType<DeepLinkInputSubmittedEvent>(), isEmpty);

      // Closing the page after a cancelled picker attempt logs exactly one final result.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await AnalyticsRuntime.instance.flush();

      final List<DeepLinkInputSubmittedEvent> submitted = recorder.events
          .whereType<DeepLinkInputSubmittedEvent>()
          .toList();
      expect(submitted, hasLength(1));
      expect(submitted.single.workflow, 'wallpaperFilter');
      expect(submitted.single.result, EventResultValue.cancelled);
      expect(submitted.single.cancelled, isTrue);
    });

    testWidgets('an accepted replacement emits one navigated result when the page leaves', (tester) async {
      picker.choose = () async => XFile('/picked/wallpaper.png');
      final _DeepLinkInputTestRouter router = _DeepLinkInputTestRouter(DeepLinkInputWorkflow.wallpaperFilter);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await settleInputPage(tester);
      await tester.tap(find.text(AppLocalizationsEn().deepLinkInputChooseImage));
      await settleInputPage(tester);
      await AnalyticsRuntime.instance.flush();

      expect(find.text('Destination'), findsOneWidget);
      final DeepLinkInputSubmittedEvent submitted = recorder.events.whereType<DeepLinkInputSubmittedEvent>().single;
      expect(submitted.result, EventResultValue.navigated);
      expect(submitted.cancelled, isFalse);
    });

    testWidgets('a failed router.replace shows the error and emits one failure result', (tester) async {
      picker.choose = () async => XFile('/picked/wallpaper.png');
      final _DeepLinkInputTestRouter router = _DeepLinkInputTestRouter(
        DeepLinkInputWorkflow.editWall,
        throwOnReplace: true,
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await settleInputPage(tester);

      await tester.tap(find.text(AppLocalizationsEn().deepLinkInputChooseImage));
      await settleInputPage(tester);
      expect(find.text(AppLocalizationsEn().deepLinkInputGalleryError), findsOneWidget);

      // Dispose the page after the failed replace() call.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await AnalyticsRuntime.instance.flush();

      final List<DeepLinkInputSubmittedEvent> submitted = recorder.events
          .whereType<DeepLinkInputSubmittedEvent>()
          .toList();
      expect(submitted, hasLength(1));
      expect(submitted.single.workflow, 'editWall');
      expect(submitted.single.result, EventResultValue.failure);
      expect(submitted.single.cancelled, isFalse);
    });
  });
}
