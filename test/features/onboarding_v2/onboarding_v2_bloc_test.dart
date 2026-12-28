import 'dart:async';

import 'package:Prism/auth/badge_model.dart';
import 'package:Prism/auth/transaction_model.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/data/repo/onboarding_v2_repo.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/complete_onboarding_v2_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/fetch_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/follow_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/save_interests_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/taste_quiz/domain/repositories/taste_quiz_repository.dart';
import 'package:Prism/l10n/generated/app_localizations.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/logger/app_logger.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';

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

PrismUsersV2 _user({required String id, required bool loggedIn, bool premium = false}) {
  final now = DateTime.now().toUtc().toIso8601String();
  return PrismUsersV2(
    username: '',
    email: 'resume@example.com',
    id: id,
    createdAt: now,
    premium: premium,
    lastLoginAt: now,
    links: const <String, String>{},
    followers: const <String>[],
    following: const <String>[],
    profilePhoto: '',
    bio: '',
    loggedIn: loggedIn,
    badges: <Badge>[],
    subPrisms: const <String>[],
    coins: 0,
    transactions: <PrismTransaction>[],
    name: '',
    coverPhoto: '',
  );
}

OnboardingStarterCreatorEntity _creator(int i) => OnboardingStarterCreatorEntity(
  userId: 'creator-$i',
  email: 'creator-$i',
  name: 'Creator $i',
  photoUrl: '',
  previewUrls: const <String>[],
  rank: i,
  followerCount: 0,
);

AiGenerationRecord _aiRecord() => AiGenerationRecord(
  id: 'gen-1',
  userId: 'u1',
  createdAt: DateTime.utc(2026),
  prompt: 'prompt',
  stylePreset: AiStylePreset.nature,
  qualityTier: AiQualityTier.fast,
  provider: 'p',
  model: 'm',
  seed: 1,
  width: 1,
  height: 1,
  imageUrl: 'https://example.com/full.jpg',
  watermarkedImageUrl: 'https://example.com/thumb.jpg',
  chargeMode: AiChargeMode.freeTrial,
  coinsSpent: 0,
  status: 'done',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
  late FakeAppAnalytics analytics;
  late Completer<OnboardingWallpaperVm?> pendingWallpaperLoad;
  late Completer<AppLocalizationsEn> pendingLocalizations;
  late Completer<void> localizationsLoadStarted;

  setUpAll(() {
    registerFallbackValue(const <String>[]);
    registerFallbackValue(const SaveInterestsParams(interests: <String>[]));
    registerFallbackValue(const FollowStarterPackParams(creators: <OnboardingStarterCreatorEntity>[]));
    registerFallbackValue(const NoParams());
    registerFallbackValue(AiStylePreset.nature);
    registerFallbackValue(AiQualityTier.fast);
    registerFallbackValue(AiChargeMode.freeTrial);
  });

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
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
    pendingLocalizations = Completer<AppLocalizationsEn>();
    localizationsLoadStarted = Completer<void>();

    // Empty remote config and cache make PersonalizedInterestsCatalog fall back to the built-in
    // catalog, which is non-empty, so _onStarted never calls categoryFeedRepository.getCategories().
    when(() => remoteConfig.getString(any())).thenReturn('');
    when(() => settingsLocalDataSource.isOpen).thenReturn(false);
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
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: false)));
  });

  tearDown(() {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  OnboardingV2Bloc buildBloc({
    bool includeRemoteConfig = true,
    Future<void>? remoteConfigSettled,
    Future<AppLocalizationsEn> Function()? loadLocalizations,
    Future<String> Function(String)? acquireGeneratedImage,
    Future<void> Function()? preloadHome,
    // Every step, so the steps outside the default flow keep their tests.
    List<OnboardingV2Step> steps = OnboardingV2Step.values,
  }) => OnboardingV2Bloc(
    fetchStarterPackUseCase,
    saveInterestsUseCase,
    followStarterPackUseCase,
    completeOnboardingUseCase,
    firstWallpaperService,
    categoryFeedRepository,
    onboardingRepository,
    settingsLocalDataSource,
    tasteQuizRepository,
    remoteConfig: includeRemoteConfig ? remoteConfig : null,
    remoteConfigSettled: remoteConfigSettled,
    aiRepository: aiRepository,
    acquireGeneratedImage: acquireGeneratedImage ?? (_) async => '/tmp/generated-wallpaper.jpg',
    loadLocalizations: loadLocalizations ?? () async => AppLocalizationsEn(),
    preloadHome: preloadHome ?? () async {},
    steps: steps,
  );

  Iterable<String> trackedNames() => analytics.events.map((event) => event.eventName);

  test('sign-in shows at once, and the interests wait for Remote Config', () async {
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started());
    addTearDown(bloc.close);
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.auth);
    expect(bloc.state.loadStatus, LoadStatus.loading);
    expect(trackedNames(), contains('onboarding_started'));
    verifyNever(() => remoteConfig.getString(any()));

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.loadStatus, LoadStatus.success);
    verify(() => remoteConfig.getString(app_constants.personalizedInterestsRemoteConfigKey)).called(1);
  });

  test('a sign-in that ends before Remote Config settles stays on the sign-in step until then', () async {
    when(
      () => fetchStarterPackUseCase(const NoParams()),
    ).thenAnswer((_) async => Result.success(<OnboardingStarterCreatorEntity>[_creator(2), _creator(1), _creator(0)]));
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started());
    addTearDown(bloc.close);
    await pumpEventQueue();

    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    bloc.add(const OnboardingV2Event.authCompleted());
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.auth);
    expect(bloc.state.isAuthLoading, isTrue);
    verifyNever(() => fetchStarterPackUseCase(const NoParams()));

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.interests);
    expect(bloc.state.isAuthLoading, isFalse);
    verify(() => fetchStarterPackUseCase(const NoParams())).called(1);
    expect(bloc.state.starterPackData.creators.map((c) => c.userId), <String>['creator-0', 'creator-1', 'creator-2']);
  });

  test('a guest leaves the sign-in step only after Remote Config settles', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started())
      ..add(const OnboardingV2Event.guestBrowseStarted());
    addTearDown(bloc.close);
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.auth);
    expect(bloc.state.isAuthLoading, isTrue);

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.interests);
    expect(bloc.state.isGuest, isTrue);
    expect(bloc.state.isAuthLoading, isFalse);
  });

  testWidgets('waiting for Remote Config does not use up the starter pack time limit', (tester) async {
    when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
    when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
      (_) => Future<Result<List<OnboardingStarterCreatorEntity>>>.delayed(
        const Duration(seconds: 2),
        () => Result.success(<OnboardingStarterCreatorEntity>[_creator(0)]),
      ),
    );
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final OnboardingV2Bloc bloc = buildBloc(
      remoteConfigSettled: Future<void>.delayed(const Duration(milliseconds: 1500)),
    )..add(const OnboardingV2Event.authCompleted());

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(bloc.state.step, OnboardingV2Step.starterPack);
    expect(bloc.state.starterPackData.creators.map((c) => c.userId), <String>['creator-0']);
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(bloc.close());
  });

  test('an account with nothing left to set up leaves sign-in only after Remote Config settles', () async {
    when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: true)));
    when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.authCompleted());
    addTearDown(bloc.close);
    await pumpEventQueue();

    expect(bloc.state.navRequest, isNull);
    expect(bloc.state.isAuthLoading, isTrue);

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
  });

  test('a link that arrives while a guest waits for Remote Config still opens', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.guestBrowseStarted());
    addTearDown(bloc.close);
    await pumpEventQueue();
    bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
    await pumpEventQueue();
    expect(bloc.state.navRequest, isNull);

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.navRequest, OnboardingV2NavRequest.openDashboardAsGuest);
  });

  test('finishing Remote Config during sign-in does not advance auth early', () async {
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started());
    addTearDown(bloc.close);
    await pumpEventQueue();

    bloc.add(const OnboardingV2Event.authLoadingChanged(isLoading: true));
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    await pumpEventQueue();

    settled.complete();
    await pumpEventQueue();

    expect(bloc.state.step, OnboardingV2Step.auth);
    verifyNever(() => onboardingRepository.fetchUserCompletionStatus(userId: any(named: 'userId')));
  });

  test('finishing Remote Config after authCompleted does not run authCompleted twice', () async {
    when(() => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user')).thenAnswer(
      (_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: true, completed: true)),
    );
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started());
    addTearDown(bloc.close);
    await pumpEventQueue();

    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    bloc.add(const OnboardingV2Event.authCompleted());
    await pumpEventQueue();

    settled.complete();
    await pumpEventQueue();

    verify(() => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user')).called(1);
  });

  test('closing onboarding while waiting for Remote Config skips the late load', () async {
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started());
    await pumpEventQueue();

    await bloc.close();
    settled.complete();
    await pumpEventQueue();

    verifyNever(() => remoteConfig.getString(any()));
  });

  test('closing onboarding while sign-in waits for Remote Config does not track the starter pack step', () async {
    when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.authCompleted());
    await pumpEventQueue();
    expect(bloc.state.isAuthLoading, isTrue);

    await bloc.close();
    settled.complete();
    await pumpEventQueue();

    expect(trackedNames(), <String>['onboarding_step_completed']);
    verifyNever(() => fetchStarterPackUseCase(const NoParams()));
  });

  test('duplicate authCompleted events run once and track one step completion', () async {
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started())
      ..add(const OnboardingV2Event.authCompleted())
      ..add(const OnboardingV2Event.authCompleted());
    addTearDown(bloc.close);
    await pumpEventQueue();

    settled.complete();
    await pumpEventQueue();

    verify(() => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user')).called(1);
    expect(trackedNames().where((name) => name == 'onboarding_step_completed'), hasLength(1));
  });

  test('guest browsing is ignored while sign-in is loading and does not run twice during the wait', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final OnboardingV2Bloc signInBloc = buildBloc()
      ..add(const OnboardingV2Event.started())
      ..add(const OnboardingV2Event.authLoadingChanged(isLoading: true))
      ..add(const OnboardingV2Event.guestBrowseStarted());
    addTearDown(signInBloc.close);
    await pumpEventQueue();

    expect(signInBloc.state.step, OnboardingV2Step.auth);
    expect(signInBloc.state.isGuest, isFalse);
    expect(signInBloc.state.isAuthLoading, isTrue);
    expect(trackedNames(), isNot(contains('onboarding_step_exited')));

    analytics.events.clear();
    final Completer<void> settled = Completer<void>();
    final OnboardingV2Bloc guestBloc = buildBloc(remoteConfigSettled: settled.future)
      ..add(const OnboardingV2Event.started())
      ..add(const OnboardingV2Event.guestBrowseStarted())
      ..add(const OnboardingV2Event.guestBrowseStarted());
    addTearDown(guestBloc.close);
    await pumpEventQueue();

    expect(guestBloc.state.step, OnboardingV2Step.auth);
    expect(guestBloc.state.isAuthLoading, isTrue);

    settled.complete();
    await pumpEventQueue();

    expect(guestBloc.state.step, OnboardingV2Step.interests);
    expect(guestBloc.state.isGuest, isTrue);
    expect(guestBloc.state.isAuthLoading, isFalse);
    expect(trackedNames().where((name) => name == 'onboarding_step_exited'), hasLength(1));
  });

  test(
    'authCompleted arriving while guest browse waits for Remote Config does not mix guest and signed-in state',
    () async {
      final Completer<void> settled = Completer<void>();
      final OnboardingV2Bloc bloc = buildBloc(remoteConfigSettled: settled.future)
        ..add(const OnboardingV2Event.started())
        ..add(const OnboardingV2Event.guestBrowseStarted());
      addTearDown(bloc.close);
      await pumpEventQueue();

      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.authCompleted());
      await pumpEventQueue();

      settled.complete();
      await pumpEventQueue();

      expect(bloc.state.step, OnboardingV2Step.interests);
      expect(bloc.state.isGuest, isTrue);
      expect(bloc.state.isAuthLoading, isFalse);
      verifyNever(() => onboardingRepository.fetchUserCompletionStatus(userId: any(named: 'userId')));
      expect(trackedNames().where((name) => name == 'onboarding_step_completed'), isEmpty);
    },
  );

  test(
    'authLoadingChanged(false) while waiting for Remote Config does not clear loading or allow a second guest browse',
    () async {
      final Completer<void> settled = Completer<void>();
      final OnboardingV2Bloc guestBloc = buildBloc(remoteConfigSettled: settled.future)
        ..add(const OnboardingV2Event.started())
        ..add(const OnboardingV2Event.guestBrowseStarted());
      addTearDown(guestBloc.close);
      await pumpEventQueue();

      guestBloc.add(const OnboardingV2Event.authLoadingChanged(isLoading: false));
      await pumpEventQueue();
      expect(guestBloc.state.isAuthLoading, isTrue);

      guestBloc.add(const OnboardingV2Event.guestBrowseStarted());
      settled.complete();
      await pumpEventQueue();
      expect(guestBloc.state.step, OnboardingV2Step.interests);
      expect(guestBloc.state.isGuest, isTrue);
      expect(guestBloc.state.isAuthLoading, isFalse);

      final Completer<void> authSettled = Completer<void>();
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      final OnboardingV2Bloc authBloc = buildBloc(remoteConfigSettled: authSettled.future)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(authBloc.close);
      await pumpEventQueue();

      authBloc.add(const OnboardingV2Event.authLoadingChanged(isLoading: false));
      await pumpEventQueue();
      expect(authBloc.state.isAuthLoading, isTrue);

      authSettled.complete();
      await pumpEventQueue();
      expect(authBloc.state.step, OnboardingV2Step.interests);
      expect(authBloc.state.isAuthLoading, isFalse);
    },
  );

  test('a failing remoteConfigSettled future does not leave auth loading stuck', () async {
    final Completer<void> guestSettled = Completer<void>();
    final OnboardingV2Bloc guestBloc = buildBloc(remoteConfigSettled: guestSettled.future)
      ..add(const OnboardingV2Event.guestBrowseStarted());
    addTearDown(guestBloc.close);
    await pumpEventQueue();
    expect(guestBloc.state.isAuthLoading, isTrue);

    guestSettled.completeError(StateError('rc failed'));
    await pumpEventQueue();
    expect(guestBloc.state.isAuthLoading, isFalse);
    expect(guestBloc.state.step, OnboardingV2Step.interests);
    expect(guestBloc.state.isGuest, isTrue);

    final Completer<void> authSettled = Completer<void>();
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final OnboardingV2Bloc authBloc = buildBloc(remoteConfigSettled: authSettled.future)
      ..add(const OnboardingV2Event.authCompleted());
    addTearDown(authBloc.close);
    await pumpEventQueue();
    expect(authBloc.state.isAuthLoading, isTrue);

    authSettled.completeError(StateError('rc failed'));
    await pumpEventQueue();
    expect(authBloc.state.isAuthLoading, isFalse);
    expect(authBloc.state.step, OnboardingV2Step.interests);
  });

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'starts with local interest defaults when Remote Config is unavailable',
    build: () => buildBloc(includeRemoteConfig: false),
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      expect(bloc.state.loadStatus, LoadStatus.success);
      expect(bloc.state.interestsData.available, isNotEmpty);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'a signed-in user who left onboarding mid-flow resumes past the auth step',
    setUp: () => app_state.prismUser = _user(id: 'resume-user', loggedIn: true),
    build: buildBloc,
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      // _onAuthCompleted moves a user with no saved interests/follows to the interests step.
      expect(bloc.state.step, OnboardingV2Step.interests);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'a logged-out user stays on the auth step after started',
    setUp: () => app_state.prismUser = _user(id: 'guest', loggedIn: false),
    build: buildBloc,
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      expect(bloc.state.step, OnboardingV2Step.auth);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'a signed-out user does not read creator profiles, which the rules refuse without sign-in',
    setUp: () => app_state.prismUser = _user(id: '', loggedIn: false),
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
    },
    verify: (bloc) {
      verifyNever(() => fetchStarterPackUseCase(const NoParams()));
      expect(bloc.state.starterPackData.creators, isEmpty);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'signing in loads the starter pack while the user picks interests',
    setUp: () {
      app_state.prismUser = _user(id: '', loggedIn: false);
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async => Result.success(<OnboardingStarterCreatorEntity>[_creator(2), _creator(1), _creator(0)]),
      );
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.authCompleted());
      await bloc.stream.firstWhere((s) => s.starterPackData.creators.isNotEmpty);
    },
    verify: (bloc) {
      expect(bloc.state.step, OnboardingV2Step.interests);
      expect(bloc.state.starterPackData.creators.map((c) => c.userId), <String>['creator-0', 'creator-1', 'creator-2']);
      verify(() => fetchStarterPackUseCase(const NoParams())).called(1);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'the first creators by rank start selected and toggling changes only the selection',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async => Result.success(List<OnboardingStarterCreatorEntity>.generate(5, (i) => _creator(4 - i))),
      );
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.starterPackData.creators.isNotEmpty);
      bloc.add(const OnboardingV2Event.creatorFollowToggled('creator-0'));
      bloc.add(const OnboardingV2Event.creatorFollowToggled('creator-4'));
    },
    verify: (bloc) {
      final pack = bloc.state.starterPackData;
      expect(pack.creators.map((c) => c.rank), <int>[0, 1, 2, 3, 4]);
      expect(pack.selectedEmails, <String>{'creator-1', 'creator-2', 'creator-4'});
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'an empty starter pack can be recovered by reloading it',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
      var fetchStarterPackUseCaseCalls = 0;
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async => Result.success(
          fetchStarterPackUseCaseCalls++ == 0
              ? <OnboardingStarterCreatorEntity>[]
              : <OnboardingStarterCreatorEntity>[_creator(2), _creator(1), _creator(0)],
        ),
      );
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) async => true);
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      final short = await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      expect(short.starterPackData.creators, isEmpty);
      expect(short.starterPackData.canContinue, isFalse);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await bloc.stream.firstWhere((state) => state.starterPackData.canContinue);
    },
    verify: (bloc) {
      expect(bloc.state.starterPackData.creators.map((creator) => creator.email), <String>[
        'creator-0',
        'creator-1',
        'creator-2',
      ]);
      expect(bloc.state.starterPackData.canContinue, isTrue);
      expect(bloc.state.starterPackData.selectedEmails.length, OnboardingV2Config.minFollows);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'records selected interests only after saving succeeds',
    setUp: () {
      when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: buildBloc,
    act: (bloc) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestToggled('Nature'));
      bloc.add(const OnboardingV2Event.interestToggled('Anime'));
      bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.interestsConfirmed());
    },
    verify: (_) {
      expect(trackedNames(), contains('onboarding_v2_interests_completed'));
      expect(
        analytics.events.singleWhere((e) => e.eventName == 'onboarding_v2_interests_completed').toWireParameters(),
        <String, Object?>{'selected_count': 3},
      );
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'does not record interests when saving fails',
    setUp: () {
      when(
        () => saveInterestsUseCase(any()),
      ).thenAnswer((_) async => Result.error(const ServerFailure('write failed')));
    },
    build: buildBloc,
    act: (bloc) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestToggled('Nature'));
      bloc.add(const OnboardingV2Event.interestToggled('Anime'));
      bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.interestsConfirmed());
    },
    verify: (_) => expect(trackedNames(), isNot(contains('onboarding_v2_interests_completed'))),
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'keeps the interests step when backing out while starter-pack localization is pending',
    build: () => buildBloc(
      loadLocalizations: () {
        if (!localizationsLoadStarted.isCompleted) localizationsLoadStarted.complete();
        return pendingLocalizations.future;
      },
    ),
    act: (bloc) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await localizationsLoadStarted.future;

      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      pendingLocalizations.complete(AppLocalizationsEn());
      await Future<void>.delayed(Duration.zero);
    },
    verify: (bloc) => expect(bloc.state.step, OnboardingV2Step.interests),
  );

  group('save failures', () {
    late Completer<Result<void>> pendingInterestsResult;
    late Completer<Result<void>> pendingStarterPackResult;

    Future<void> confirmInterests(OnboardingV2Bloc bloc) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestToggled('Nature'));
      bloc.add(const OnboardingV2Event.interestToggled('Anime'));
      bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.interestsConfirmed());
    }

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'ignores save confirmations that do not match the current step',
      setUp: () => when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async =>
            Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
      ),
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        await Future<void>.delayed(Duration.zero);
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.auth);
        expect(bloc.state.actionStatus, ActionStatus.idle);
        verifyNever(() => saveInterestsUseCase(any()));
        verifyNever(() => followStarterPackUseCase(any()));
      },
    );

    for (final code in <String?>[null, 'unavailable']) {
      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'an interests save failure with a user id remains retryable${code == null ? ' for a generic error' : ' for $code'}',
        setUp: () => when(
          () => saveInterestsUseCase(any()),
        ).thenAnswer((_) async => Result.error(ServerFailure('offline', code: code))),
        build: buildBloc,
        act: confirmInterests,
        verify: (bloc) {
          expect(bloc.state.step, OnboardingV2Step.interests);
          expect(bloc.state.actionStatus, ActionStatus.failure);
          expect(bloc.state.sessionInvalid, isFalse);
          expect(bloc.state.interestsData.selected, <String>['Nature', 'Anime', 'Minimal']);
          expect(bloc.state.navRequest, isNull);
          expect(trackedNames(), isNot(contains('onboarding_v2_interests_completed')));
        },
      );
    }

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a signed-in session with no user id marks the session invalid, whatever the error',
      setUp: () {
        app_state.prismUser = _user(id: '', loggedIn: true);
        when(
          () => saveInterestsUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('A document path must be a non-empty string')));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
      },
      verify: (bloc) {
        expect(bloc.state.actionStatus, ActionStatus.failure);
        expect(bloc.state.sessionInvalid, isTrue);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a starter-pack save failure with no user id marks the session invalid',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(
          () => followStarterPackUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('A document path must be a non-empty string')));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        app_state.prismUser = _user(id: '', loggedIn: true);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.starterPack);
        expect(bloc.state.actionStatus, ActionStatus.failure);
        expect(bloc.state.sessionInvalid, isTrue);
        expect(bloc.state.completionFailed, isFalse);
        expect(bloc.state.navRequest, isNull);
        expect(bloc.state.starterPackData.selectedEmails, <String>{
          for (var i = 0; i < OnboardingV2Config.minFollows; i++) 'creator-$i',
        });
        expect(trackedNames(), isNot(contains('onboarding_v2_starter_pack_completed')));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a generic starter-pack save failure with a user id remains retryable',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(
          () => followStarterPackUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.starterPack);
        expect(bloc.state.actionStatus, ActionStatus.failure);
        expect(bloc.state.sessionInvalid, isFalse);
        expect(bloc.state.completionFailed, isFalse);
        expect(bloc.state.navRequest, isNull);
        expect(bloc.state.starterPackData.selectedEmails, <String>{
          for (var i = 0; i < OnboardingV2Config.minFollows; i++) 'creator-$i',
        });
        expect(trackedNames(), isNot(contains('onboarding_v2_starter_pack_completed')));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a completion failure with no user id marks the session invalid without tracking completion',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: true)));
        when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
        when(
          () => completeOnboardingUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('A document path must be a non-empty string')));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        app_state.prismUser = _user(id: '', loggedIn: true);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.firstWallpaper);
        expect(bloc.state.actionStatus, ActionStatus.failure);
        expect(bloc.state.completionFailed, isTrue);
        expect(bloc.state.sessionInvalid, isTrue);
        expect(bloc.state.navRequest, isNull);
        expect(bloc.state.interestsData.selected, <String>['Nature', 'Anime', 'Minimal']);
        expect(trackedNames(), isNot(contains('onboarding_v2_completed')));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'ignores duplicate interest submissions while the first save is pending',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        pendingInterestsResult = Completer<Result<void>>();
        when(() => saveInterestsUseCase(any())).thenAnswer((_) => pendingInterestsResult.future);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await Future<void>.delayed(Duration.zero);
        verify(() => saveInterestsUseCase(any())).called(1);
        pendingInterestsResult.complete(Result.success(null));
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.success);
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.starterPack);
        expect(bloc.state.actionStatus, ActionStatus.success);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'keeps interest selection aligned with the pending save snapshot',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        pendingInterestsResult = Completer<Result<void>>();
        when(() => saveInterestsUseCase(any())).thenAnswer((_) => pendingInterestsResult.future);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        final submittedInterests = List<String>.of(bloc.state.interestsData.selected);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        await Future<void>.delayed(Duration.zero);
        expect(bloc.state.interestsData.selected, submittedInterests);
        final saveParams = verify(() => saveInterestsUseCase(captureAny())).captured.single as SaveInterestsParams;
        expect(saveParams.interests, submittedInterests);
        pendingInterestsResult.complete(Result.success(null));
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      },
      verify: (bloc) {
        expect(bloc.state.interestsData.selected, <String>['Nature', 'Anime', 'Minimal']);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'ignores duplicate starter-pack submissions while the first save is pending',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
        pendingStarterPackResult = Completer<Result<void>>();
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(() => followStarterPackUseCase(any())).thenAnswer((_) => pendingStarterPackResult.future);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        await Future<void>.delayed(Duration.zero);
        verify(() => followStarterPackUseCase(any())).called(1);
        pendingStarterPackResult.complete(Result.success(null));
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.aiGenerate);
        expect(bloc.state.navRequest, isNull);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'backing out and returning while a starter pack save is pending ignores its stale failure',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        pendingStarterPackResult = Completer<Result<void>>();
        when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(() => followStarterPackUseCase(any())).thenAnswer((_) => pendingStarterPackResult.future);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        pendingStarterPackResult.complete(Result.error(const ServerFailure('offline')));
        await Future<void>.delayed(Duration.zero);
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.interests);
        expect(bloc.state.actionStatus, ActionStatus.idle);
        expect(bloc.state.sessionInvalid, isFalse);
      },
      wait: const Duration(milliseconds: 10),
    );

    for (final code in <String>['permission-denied', 'not-found', 'unauthenticated']) {
      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        '$code on interests marks the session invalid',
        setUp: () => when(
          () => saveInterestsUseCase(any()),
        ).thenAnswer((_) async => Result.error(ServerFailure('refused', code: code))),
        build: buildBloc,
        act: confirmInterests,
        verify: (bloc) {
          expect(bloc.state.actionStatus, ActionStatus.failure);
          expect(bloc.state.sessionInvalid, isTrue);
        },
      );
    }

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'permission-denied on the starter pack marks the session invalid, and going back clears the failure',
      setUp: () {
        when(
          () => followStarterPackUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('refused', code: 'permission-denied')));
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
        await confirmInterests(bloc);
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        final failed = await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.failure);
        expect(failed.step, OnboardingV2Step.starterPack);
        expect(failed.sessionInvalid, isTrue);
        bloc.add(const OnboardingV2Event.stepBack());
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.interests);
        expect(bloc.state.actionStatus, ActionStatus.idle);
        expect(bloc.state.sessionInvalid, isFalse);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a completion that failed can be retried, and is recorded once',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => completeOnboardingUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        final failed = await bloc.stream.firstWhere((s) => s.completionFailed);
        expect(failed.actionStatus, ActionStatus.failure);
        expect(failed.sessionInvalid, isFalse);
        expect(failed.navRequest, isNull);
        expect(trackedNames(), isNot(contains('onboarding_v2_completed')));
        when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
        bloc.add(const OnboardingV2Event.completionRetried());
        await bloc.stream.firstWhere((s) => s.navRequest == OnboardingV2NavRequest.completeOnboarding);
      },
      verify: (_) {
        expect(
          analytics.events.singleWhere((event) => event.eventName == 'onboarding_v2_completed').toWireParameters(),
          containsPair('did_purchase', 0),
        );
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a completion that fails after step-back cannot clear a newer completion in flight',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: true)));
        when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
      },
      build: buildBloc,
      act: (bloc) async {
        final oldCompletion = Completer<Result<void>>();
        final newCompletion = Completer<Result<void>>();
        var completionCalls = 0;
        when(() => completeOnboardingUseCase(any())).thenAnswer((_) {
          completionCalls++;
          return completionCalls == 1 ? oldCompletion.future : newCompletion.future;
        });
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestToggled('Nature'));
        bloc.add(const OnboardingV2Event.interestToggled('Anime'));
        bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
        oldCompletion.complete(Result.error(const ServerFailure('old request failed')));
        await Future<void>.delayed(Duration.zero);
        expect(completionCalls, 2);
        expect(bloc.state.actionStatus, ActionStatus.inProgress);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await Future<void>.delayed(Duration.zero);
        expect(completionCalls, 2);
        newCompletion.complete(Result.success(null));
        await bloc.stream.firstWhere((s) => s.navRequest == OnboardingV2NavRequest.completeOnboarding);
      },
      verify: (bloc) {
        expect(bloc.state.actionStatus, ActionStatus.success);
        expect(
          analytics.events.singleWhere((event) => event.eventName == 'onboarding_v2_completed').toWireParameters(),
          containsPair('did_purchase', 0),
        );
      },
    );
  });

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'a late initial load cannot replace a wallpaper generated after the user skips ahead',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      pendingWallpaperLoad = Completer<OnboardingWallpaperVm?>();
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) => pendingWallpaperLoad.future);
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) async => _aiRecord());
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.authCompleted());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.aiGenerate);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
      bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.firstWallpaper);
      pendingWallpaperLoad.complete(null);
      await bloc.stream.firstWhere((state) => state.loadStatus == LoadStatus.success);
    },
    verify: (bloc) {
      expect(bloc.state.wallpaperData.wallpaper?.fullUrl, '/tmp/generated-wallpaper.jpg');
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'records starter-pack follows after the follow write succeeds',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
      when(() => followStarterPackUseCase(any())).thenAnswer((_) async => Result.success(null));
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async =>
            Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
      );
    },
    build: buildBloc,
    act: (bloc) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackConfirmed());
    },
    verify: (_) {
      final event = analytics.events.singleWhere((e) => e.eventName == 'onboarding_v2_starter_pack_completed');
      expect(event.toWireParameters(), <String, Object?>{'followed_count': OnboardingV2Config.minFollows});
      final followed = verify(() => followStarterPackUseCase(captureAny())).captured.single as FollowStarterPackParams;
      expect(followed.creators.map((c) => c.email), <String>[
        for (var i = 0; i < OnboardingV2Config.minFollows; i++) 'creator-$i',
      ]);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'reloading an empty starter pack refreshes Remote Config and preselects the new creators',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) async => true);
      var calls = 0;
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async => Result.success(
          List<OnboardingStarterCreatorEntity>.generate(calls++ == 0 ? 0 : OnboardingV2Config.minFollows + 1, _creator),
        ),
      );
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      final short = await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      expect(short.starterPackData.canContinue, isFalse);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await bloc.stream.firstWhere((s) => s.starterPackData.creators.isNotEmpty);
    },
    verify: (bloc) {
      verify(() => remoteConfig.fetchAndActivate()).called(1);
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.starterPackData.canContinue, isTrue);
      expect(bloc.state.starterPackData.selectedEmails, <String>{
        for (var i = 0; i < OnboardingV2Config.minFollows; i++) 'creator-$i',
      });
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'a failed Remote Config fetch still reloads the starter pack',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) async => throw Exception('throttled'));
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.idle);
    },
    verify: (bloc) {
      verify(() => fetchStarterPackUseCase(const NoParams())).called(2);
      expect(bloc.state.step, OnboardingV2Step.starterPack);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'double reload requests fetch the starter pack once',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) async => true);
    },
    build: buildBloc,
    act: (bloc) async {
      final pendingFetch = Completer<bool>();
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) => pendingFetch.future);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await bloc.stream.firstWhere((state) => state.actionStatus == ActionStatus.inProgress);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.actionStatus, ActionStatus.inProgress);
      pendingFetch.complete(true);
      await bloc.stream.firstWhere((state) => state.actionStatus == ActionStatus.idle);
    },
    verify: (_) {
      verify(() => remoteConfig.fetchAndActivate()).called(1);
      verify(() => fetchStarterPackUseCase(const NoParams())).called(2);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'back navigation cancels a pending starter-pack reload result',
    setUp: () {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: buildBloc,
    act: (bloc) async {
      final pendingFetch = Completer<bool>();
      when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) => pendingFetch.future);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      bloc.add(const OnboardingV2Event.interestToggled('Nature'));
      bloc.add(const OnboardingV2Event.interestToggled('Anime'));
      bloc.add(const OnboardingV2Event.interestToggled('Minimal'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.interestsConfirmed());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      final originalPack = bloc.state.starterPackData;
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await bloc.stream.firstWhere((state) => state.actionStatus == ActionStatus.inProgress);
      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      pendingFetch.complete(true);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.starterPackData, originalPack);
    },
    verify: (bloc) {
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.step, OnboardingV2Step.interests);
    },
  );

  testWidgets('a starter-pack reload times out and can be retried', (tester) async {
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
    final pendingFetch = Completer<bool>();
    var remoteConfigCalls = 0;
    when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) {
      remoteConfigCalls++;
      return remoteConfigCalls == 1 ? pendingFetch.future : Future<bool>.value(true);
    });
    var packCalls = 0;
    when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
      (_) async => Result.success(
        List<OnboardingStarterCreatorEntity>.generate(packCalls++ == 0 ? 0 : OnboardingV2Config.minFollows, _creator),
      ),
    );

    final bloc = buildBloc();
    try {
      bloc.add(const OnboardingV2Event.started());
      await tester.pump();
      expect(bloc.state.step, OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await tester.pump();
      expect(bloc.state.actionStatus, ActionStatus.inProgress);

      await tester.pump(const Duration(seconds: 30));
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.starterPackData.creators, isEmpty);
      expect(bloc.state.starterPackData.canContinue, isFalse);

      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await tester.pump();
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.starterPackData.canContinue, isTrue);
      pendingFetch.complete(true);
      await tester.pump();

      expect(bloc.state.starterPackData.canContinue, isTrue);
      expect(packCalls, 2);
    } finally {
      if (!pendingFetch.isCompleted) pendingFetch.complete(true);
      await tester.pump();
      await tester.runAsync(bloc.close);
    }
  });

  testWidgets('starter-pack enrichment times out and a late result cannot overwrite a retry', (tester) async {
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false)));
    when(() => remoteConfig.fetchAndActivate()).thenAnswer((_) async => true);
    final pendingPack = Completer<Result<List<OnboardingStarterCreatorEntity>>>();
    var packCalls = 0;
    when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer((_) {
      packCalls++;
      if (packCalls == 2) return pendingPack.future;
      return Future.value(
        Result.success(
          List<OnboardingStarterCreatorEntity>.generate(packCalls == 1 ? 1 : OnboardingV2Config.minFollows, _creator),
        ),
      );
    });

    final bloc = buildBloc();
    try {
      bloc.add(const OnboardingV2Event.started());
      await tester.pump();
      expect(bloc.state.step, OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await tester.pump();
      expect(bloc.state.actionStatus, ActionStatus.inProgress);
      expect(packCalls, 2);

      await tester.pump(const Duration(seconds: 30));
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.starterPackData.creators, hasLength(1));

      bloc.add(const OnboardingV2Event.starterPackReloadRequested());
      await tester.pump();
      expect(bloc.state.actionStatus, ActionStatus.idle);
      expect(bloc.state.starterPackData.canContinue, isTrue);
      final recoveredPack = bloc.state.starterPackData;
      pendingPack.complete(Result.success(<OnboardingStarterCreatorEntity>[_creator(9)]));
      await tester.pump();

      expect(bloc.state.starterPackData, recoveredPack);
      expect(packCalls, 3);
    } finally {
      if (!pendingPack.isCompleted) pendingPack.complete(Result.success(<OnboardingStarterCreatorEntity>[]));
      await tester.pump();
      await tester.runAsync(bloc.close);
    }
  });

  group('AI prompt for the interests', () {
    Future<OnboardingV2State> confirmStarterPackWith(OnboardingV2Bloc bloc, List<String> interests) async {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      for (final interest in interests) {
        bloc.add(OnboardingV2Event.interestToggled(interest));
      }
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.interestsConfirmed());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackConfirmed());
      return bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
    }

    setUp(() {
      when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
      when(() => followStarterPackUseCase(any())).thenAnswer((_) async => Result.success(null));
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async =>
            Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
      );
    });

    test('an anime interest gets an anime style with a prompt from its pool', () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final nonEnglishLocale = AppLocalizations.supportedLocales.firstWhere((locale) => locale.languageCode != 'en');
      binding.platformDispatcher.localesTestValue = <Locale>[nonEnglishLocale];
      addTearDown(binding.platformDispatcher.clearLocalesTestValue);

      final bloc = buildBloc();
      addTearDown(bloc.close);

      final state = await confirmStarterPackWith(bloc, <String>['Anime', 'Space', 'Tech']);

      expect(state.aiData.stylePreset, AiStylePreset.anime);
      expect(
        OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), AiStylePreset.anime),
        contains(state.aiData.prompt),
      );
    });

    for (final (category, style) in <(String, AiStylePreset)>[
      ('Space', AiStylePreset.space),
      ('Galaxy', AiStylePreset.space),
      ('Vintage', AiStylePreset.oilPainting),
      ('3D Render', AiStylePreset.render3d),
    ]) {
      test('$category uses its matching style before later selected categories', () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);

        final state = await confirmStarterPackWith(bloc, <String>[category, 'Anime', 'Nature']);

        expect(state.aiData.stylePreset, style);
        expect(OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), style), contains(state.aiData.prompt));
      });
    }

    test('a very short interest name does not match a keyword by accident', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      final state = await confirmStarterPackWith(bloc, <String>['a', 'Cooking', 'Sports']);

      expect(OnboardingV2Config.aiOnboardingStyles, contains(state.aiData.stylePreset));
      expect(
        OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), state.aiData.stylePreset),
        contains(state.aiData.prompt),
      );
    });

    test('every style the interest map can return has prompts', () {
      for (final style in OnboardingV2Config.aiInterestStyleMap.values.toSet()) {
        expect(
          OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), style),
          isNotEmpty,
          reason: '$style has no prompts',
        );
      }
    });
  });

  group('AI generation', () {
    setUp(() {
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) async => _aiRecord());
    });

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a generated image becomes the first wallpaper',
      build: buildBloc,
      act: (bloc) => bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920')),
      wait: Duration.zero,
      verify: (bloc) {
        expect(bloc.state.aiData.status, AiGenerateStatus.success);
        expect(bloc.state.wallpaperData.wallpaper?.fullUrl, '/tmp/generated-wallpaper.jpg');
        expect(bloc.state.wallpaperData.wallpaper?.thumbnailUrl, 'https://example.com/thumb.jpg');
        expect(bloc.state.wallpaperData.wallpaper?.aiStyle, AiStylePreset.abstract);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a failed retry keeps the generated wallpaper style provenance',
      setUp: () {
        var attempts = 0;
        when(
          () => aiRepository.generate(
            prompt: any(named: 'prompt'),
            stylePreset: any(named: 'stylePreset'),
            qualityTier: any(named: 'qualityTier'),
            targetSize: any(named: 'targetSize'),
            chargeMode: any(named: 'chargeMode'),
            coinsSpent: any(named: 'coinsSpent'),
          ),
        ).thenAnswer((_) async {
          if (attempts++ == 0) return _aiRecord();
          throw Exception('offline on retry');
        });
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
        await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
        bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
        await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.failure);
      },
      wait: Duration.zero,
      verify: (bloc) {
        expect(bloc.state.wallpaperData.wallpaper?.fullUrl, '/tmp/generated-wallpaper.jpg');
        expect(bloc.state.wallpaperData.wallpaper?.aiStyle, AiStylePreset.abstract);
        expect(bloc.state.aiData.status, AiGenerateStatus.failure);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a failed generation is reported and leaves the wallpaper alone',
      setUp: () => when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenThrow(Exception('offline')),
      build: buildBloc,
      act: (bloc) => bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920')),
      wait: Duration.zero,
      verify: (bloc) {
        expect(bloc.state.aiData.status, AiGenerateStatus.failure);
        expect(bloc.state.wallpaperData.wallpaper, isNull);
      },
    );
  });

  group('AI generation outage', () {
    late List<Object> outcomes;

    setUp(() {
      InMemoryLogSink.instance.clear();
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) async {
        final Object outcome = outcomes.removeAt(0);
        if (outcome is AiGenerationRecord) return outcome;
        throw outcome;
      });
    });

    List<AppLogLevel> generationFailureLogs() => InMemoryLogSink.instance.records
        .where((AppLogRecord record) => record.message.startsWith('AI onboarding generation failed'))
        .map((AppLogRecord record) => record.level)
        .toList();

    test('a fal outage leaves a retryable failure, is not reported as a crash, and the retry succeeds', () async {
      outcomes = <Object>[
        AiGenerationApiException(message: 'fal generation failed', code: 'provider_error', statusCode: 502),
        _aiRecord(),
      ];
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.failure);
      expect(generationFailureLogs(), <AppLogLevel>[AppLogLevel.warn]);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
      expect(bloc.state.wallpaperData.wallpaper?.fullUrl, '/tmp/generated-wallpaper.jpg');
    });

    test('an incomplete provider response is reported as an error and leaves a retryable failure', () async {
      outcomes = <Object>[
        AiGenerationApiException(message: 'incomplete response', code: 'invalid_response', statusCode: 502),
      ];
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.failure);

      expect(generationFailureLogs(), <AppLogLevel>[AppLogLevel.error]);
      expect(bloc.state.aiData.status, AiGenerateStatus.failure);
    });

    test('an unexpected generation error is still reported as an error', () async {
      outcomes = <Object>[StateError('bad response')];
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.failure);

      expect(generationFailureLogs(), <AppLogLevel>[AppLogLevel.error]);
    });
  });

  group('aiStyleSelected', () {
    setUp(() {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) async => _aiRecord());
    });

    Future<void> reachAiGenerate(OnboardingV2Bloc bloc, {String? interest}) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      if (interest != null) {
        bloc.add(OnboardingV2Event.interestToggled(interest));
        await bloc.stream.firstWhere((state) => state.interestsData.selected.contains(interest));
      }
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
    }

    List<Map<String, Object?>> pickedStyles() =>
        analytics.events.where((e) => e.eventName == 'ai_style_picked').map((e) => e.toWireParameters()).toList();

    test('a new style replaces the prompt and tracks the pick', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);

      // Move off anime first so the synthwave pick is always a change, whatever style the step started with.
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      final state = await bloc.stream.firstWhere((s) => s.aiData.stylePreset == AiStylePreset.synthwave);

      expect(state.aiData.status, AiGenerateStatus.idle);
      expect(
        OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), AiStylePreset.synthwave),
        contains(state.aiData.prompt),
      );
      expect(pickedStyles().last, <String, Object?>{'style': 'synthwave', 'source': 'onboarding'});
    });

    test('picking the current style tracks the pick but emits nothing', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.aiData.stylePreset, AiStylePreset.synthwave);

      final emitted = <OnboardingV2State>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);
      final before = bloc.state.aiData;
      final trackedBefore = pickedStyles().length;

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isEmpty);
      expect(bloc.state.aiData, before);
      expect(pickedStyles().length, trackedBefore + 1);
      expect(pickedStyles().last, <String, Object?>{'style': 'synthwave', 'source': 'onboarding'});
    });

    test('while generating, a style pick changes nothing and is not tracked', () async {
      final pending = Completer<AiGenerationRecord>();
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) => pending.future);
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((s) => s.aiData.status == AiGenerateStatus.loading);
      final before = bloc.state.aiData;
      final trackedBefore = pickedStyles().length;
      final emitted = <OnboardingV2State>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isEmpty);
      expect(bloc.state.aiData, before);
      expect(bloc.state.aiData.status, AiGenerateStatus.loading);
      expect(pickedStyles().length, trackedBefore);
    });

    test('a style lookup that finishes after a failed generation cannot change the trial style', () async {
      final pendingLocalizations = Completer<AppLocalizationsEn>();
      final localizationLoadStarted = Completer<void>();
      var holdLocalizations = false;
      final bloc = buildBloc(
        loadLocalizations: () {
          if (!holdLocalizations) return Future.value(AppLocalizationsEn());
          if (!localizationLoadStarted.isCompleted) localizationLoadStarted.complete();
          return pendingLocalizations.future;
        },
      );
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      if (bloc.state.aiData.stylePreset != AiStylePreset.abstract) {
        bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.abstract));
        await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.abstract);
      }
      holdLocalizations = true;

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await localizationLoadStarted.future;
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenThrow(Exception('offline'));

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.failure);
      final AiStylePreset attemptedStyle = bloc.state.aiData.stylePreset;
      pendingLocalizations.complete(AppLocalizationsEn());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.aiData.stylePreset, attemptedStyle);
      expect(bloc.state.aiData.status, AiGenerateStatus.failure);
    });

    test('the latest style selection wins when localization lookups finish out of order', () async {
      final pendingLocalizations = <Completer<AppLocalizationsEn>>[];
      final localizationLoadsStarted = Completer<void>();
      var holdLocalizations = false;
      final bloc = buildBloc(
        loadLocalizations: () {
          if (!holdLocalizations) return Future.value(AppLocalizationsEn());
          final completer = Completer<AppLocalizationsEn>();
          pendingLocalizations.add(completer);
          if (pendingLocalizations.length == 2) localizationLoadsStarted.complete();
          return completer.future;
        },
      );
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      if (bloc.state.aiData.stylePreset != AiStylePreset.abstract) {
        bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.abstract));
        await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.abstract);
      }
      holdLocalizations = true;

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await localizationLoadsStarted.future;
      expect(pendingLocalizations, hasLength(2));

      pendingLocalizations[1].complete(AppLocalizationsEn());
      await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.synthwave);
      pendingLocalizations[0].complete(AppLocalizationsEn());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.aiData.stylePreset, AiStylePreset.synthwave);
      expect(
        OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), AiStylePreset.synthwave),
        contains(bloc.state.aiData.prompt),
      );
    });

    test('duplicate generation requests start only one free trial', () async {
      final pending = Completer<AiGenerationRecord>();
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) => pending.future);
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.loading);
      await Future<void>.delayed(Duration.zero);
      verify(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: AiChargeMode.freeTrial,
          coinsSpent: 0,
        ),
      ).called(1);
      pending.complete(_aiRecord());
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
    });

    test('back and re-entry preserve a pending trial and prevent a second generation', () async {
      final pending = Completer<AiGenerationRecord>();
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) => pending.future);
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc, interest: 'Nature');
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.anime);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.loading);
      final requestedAiData = bloc.state.aiData;

      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.aiGenerate);
      final reenteredAiData = bloc.state.aiData;
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await Future<void>.delayed(Duration.zero);
      pending.complete(_aiRecord());
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);

      expect(reenteredAiData, requestedAiData);
      expect(bloc.state.aiData.stylePreset, AiStylePreset.anime);
      expect(bloc.state.wallpaperData.wallpaper?.aiStyle, AiStylePreset.anime);
      verify(
        () => aiRepository.generate(
          prompt: requestedAiData.prompt,
          stylePreset: AiStylePreset.anime,
          qualityTier: AiQualityTier.fast,
          targetSize: '1080x1920',
          chargeMode: AiChargeMode.freeTrial,
          coinsSpent: 0,
        ),
      ).called(1);
      verifyNoMoreInteractions(aiRepository);
    });

    test('back and re-entry preserve the successful trial and its locked style', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc, interest: 'Nature');
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.anime);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
      final generatedAiData = bloc.state.aiData;

      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.aiGenerate);
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.aiData, generatedAiData);
      expect(bloc.state.aiData.status, AiGenerateStatus.success);
      expect(bloc.state.aiData.stylePreset, AiStylePreset.anime);
      expect(bloc.state.wallpaperData.wallpaper?.aiStyle, AiStylePreset.anime);
    });

    test('confirming the interests again after Back keeps the finished AI wallpaper for the last step', () async {
      when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer(
        (_) => Future<OnboardingWallpaperVm?>.value(
          const OnboardingWallpaperVm(
            fullUrl: 'https://example.com/wall.jpg',
            thumbnailUrl: 'https://example.com/thumb.jpg',
            sourceCategory: 'Nature',
          ),
        ),
      );

      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.interests);
      for (final interest in <String>['Nature', 'Anime', 'Minimal']) {
        bloc.add(OnboardingV2Event.interestToggled(interest));
      }
      bloc.add(const OnboardingV2Event.interestsConfirmed());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.aiGenerate);
      bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
      final last = await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.firstWallpaper);

      expect(last.wallpaperData.wallpaper?.fullUrl, '/tmp/generated-wallpaper.jpg');
    });

    test('re-entry localization cannot replace a trial completed while the lookup was pending', () async {
      final pendingLocalizations = Completer<AppLocalizationsEn>();
      final localizationLoadStarted = Completer<void>();
      var holdLocalizations = false;
      final bloc = buildBloc(
        loadLocalizations: () {
          if (!holdLocalizations) return Future.value(AppLocalizationsEn());
          localizationLoadStarted.complete();
          return pendingLocalizations.future;
        },
      );
      addTearDown(bloc.close);
      await reachAiGenerate(bloc, interest: 'Nature');
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      await bloc.stream.firstWhere((state) => state.aiData.stylePreset == AiStylePreset.anime);
      holdLocalizations = true;

      bloc.add(const OnboardingV2Event.stepBack());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.starterPack);
      bloc.add(const OnboardingV2Event.starterPackSkipped());
      await localizationLoadStarted.future;
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.success);
      final generatedAiData = bloc.state.aiData;
      pendingLocalizations.complete(AppLocalizationsEn());
      await bloc.stream.firstWhere((state) => state.step == OnboardingV2Step.aiGenerate);

      expect(bloc.state.aiData, generatedAiData);
      expect(bloc.state.aiData.status, AiGenerateStatus.success);
      expect(bloc.state.aiData.stylePreset, AiStylePreset.anime);
      expect(bloc.state.wallpaperData.wallpaper?.aiStyle, AiStylePreset.anime);
    });

    test('closing during generation prevents the later image download and completion', () async {
      final pending = Completer<AiGenerationRecord>();
      final downloadedUrls = <String>[];
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) => pending.future);
      final bloc = buildBloc(
        acquireGeneratedImage: (url) async {
          downloadedUrls.add(url);
          return '/tmp/generated-wallpaper.jpg';
        },
      );
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.loading);

      await bloc.close();
      pending.complete(_aiRecord());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.isClosed, isTrue);
      expect(bloc.state.aiData.status, AiGenerateStatus.loading);
      expect(bloc.state.wallpaperData.wallpaper, isNull);
      expect(downloadedUrls, isEmpty);
    });

    test('closing during generation safely ignores a later provider failure', () async {
      final pending = Completer<AiGenerationRecord>();
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenAnswer((_) => pending.future);
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((state) => state.aiData.status == AiGenerateStatus.loading);

      await bloc.close();
      pending.completeError(
        AiGenerationApiException(message: 'fal generation failed', code: 'provider_error', statusCode: 502),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.isClosed, isTrue);
      expect(bloc.state.aiData.status, AiGenerateStatus.loading);
      expect(bloc.state.wallpaperData.wallpaper, isNull);
    });

    test('after success, a style pick changes nothing', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);

      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((s) => s.aiData.status == AiGenerateStatus.success);
      final before = bloc.state.aiData;
      final trackedBefore = pickedStyles().length;
      final emitted = <OnboardingV2State>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isEmpty);
      expect(bloc.state.aiData, before);
      expect(bloc.state.aiData.status, AiGenerateStatus.success);
      expect(pickedStyles().length, trackedBefore);
    });

    test('after failure, a new style is accepted and the status goes back to idle', () async {
      when(
        () => aiRepository.generate(
          prompt: any(named: 'prompt'),
          stylePreset: any(named: 'stylePreset'),
          qualityTier: any(named: 'qualityTier'),
          targetSize: any(named: 'targetSize'),
          chargeMode: any(named: 'chargeMode'),
          coinsSpent: any(named: 'coinsSpent'),
        ),
      ).thenThrow(Exception('offline'));
      final bloc = buildBloc();
      addTearDown(bloc.close);
      await reachAiGenerate(bloc);

      // Pick anime first, so the failed run and the synthwave pick below use different styles.
      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.anime));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
      await bloc.stream.firstWhere((s) => s.aiData.status == AiGenerateStatus.failure);

      bloc.add(const OnboardingV2Event.aiStyleSelected(style: AiStylePreset.synthwave));
      final state = await bloc.stream.firstWhere((s) => s.aiData.stylePreset == AiStylePreset.synthwave);

      expect(state.aiData.status, AiGenerateStatus.idle);
      expect(
        OnboardingV2Config.aiOnboardingPrompts(AppLocalizationsEn(), AiStylePreset.synthwave),
        contains(state.aiData.prompt),
      );
    });
  });

  test('stepping back walks the steps in reverse and then exits instead of showing auth', () async {
    app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
    final bloc = buildBloc();
    addTearDown(bloc.close);
    final requests = <OnboardingV2NavRequest>[];
    final sub = bloc.stream.listen((s) {
      if (s.navRequest != null) requests.add(s.navRequest!);
    });
    addTearDown(sub.cancel);

    bloc.add(const OnboardingV2Event.started());
    await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
    bloc.add(const OnboardingV2Event.interestsSkipped());
    await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
    bloc.add(const OnboardingV2Event.starterPackSkipped());
    await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);

    bloc.add(const OnboardingV2Event.stepBack());
    await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
    bloc.add(const OnboardingV2Event.stepBack());
    await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
    bloc.add(const OnboardingV2Event.stepBack());
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.step, OnboardingV2Step.interests);
    expect(requests, <OnboardingV2NavRequest>[OnboardingV2NavRequest.exitApp]);
  });

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'records first-wallpaper exposure on entry and action outcome after the platform call',
    setUp: () {
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer(
        (_) async => const OnboardingWallpaperVm(
          fullUrl: 'https://example.com/wall.jpg',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          sourceCategory: 'Nature',
        ),
      );
      when(
        () => firstWallpaperService.performAction(
          any(),
          wallpaperId: any(named: 'wallpaperId'),
          wallpaperSource: any(named: 'wallpaperSource'),
        ),
      ).thenAnswer((_) async => const FirstWallpaperResult(success: false, errorCode: 'PHOTO_PERMISSION_DENIED'));
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
      bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
      bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
    },
    wait: Duration.zero,
    verify: (_) {
      expect(
        trackedNames(),
        containsAll(<String>['onboarding_v2_first_wallpaper_shown', 'onboarding_v2_first_wallpaper_action']),
      );
      final action = analytics.events.singleWhere((e) => e.eventName == 'onboarding_v2_first_wallpaper_action');
      expect(action.toWireParameters()['result'], 'failure');
      expect(trackedNames(), isNot(contains('onboarding_step_completed')));
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'records onboarding completion once, only after persistence succeeds',
    setUp: () {
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: buildBloc,
    act: (bloc) {
      bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
      bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
    },
    verify: (_) {
      final completion = analytics.events.where((e) => e.eventName == 'onboarding_v2_completed').toList();
      expect(completion, hasLength(1));
      expect(completion.single.toWireParameters()['did_purchase'], 0);
      expect(completion.single.toWireParameters()['total_elapsed_ms'], isA<int>());
      verify(() => completeOnboardingUseCase(any())).called(1);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'an account with interests and follows goes Home with no more steps',
    setUp: () {
      app_state.prismUser = _user(id: 'settled-user', loggedIn: true);
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'settled-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: true)));
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: buildBloc,
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      expect(bloc.state.step, OnboardingV2Step.auth);
      expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
      final event = analytics.events.singleWhere((e) => e.eventName == 'onboarding_v2_completed');
      expect(event.toWireParameters()['did_purchase'], 0);
      verify(() => settingsLocalDataSource.set('first_wallpaper_paywall_due', true)).called(1);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'the creators that Prism followed for a new account do not end the setup',
    setUp: () {
      app_state.prismUser = _user(id: 'new-user', loggedIn: true);
      when(() => settingsLocalDataSource.isOpen).thenReturn(true);
      when(
        () => settingsLocalDataSource.get<String>(StarterFollows.keyFor('new-user'), defaultValue: ''),
      ).thenReturn('new-user|a,b,c|done');
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'new-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: true)));
    },
    build: () => buildBloc(steps: onboardingSteps),
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      expect(bloc.state.step, OnboardingV2Step.firstWallpaper);
      expect(bloc.state.navRequest, isNull);
    },
  );

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'an empty starter follows record does not block completion for an account with real follows',
    setUp: () {
      app_state.prismUser = _user(id: 'new-user', loggedIn: true);
      when(() => settingsLocalDataSource.isOpen).thenReturn(true);
      when(
        () => settingsLocalDataSource.get<String>(StarterFollows.keyFor('new-user'), defaultValue: ''),
      ).thenReturn('new-user||');
      when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'new-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: true)));
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: () => buildBloc(steps: onboardingSteps),
    act: (bloc) => bloc.add(const OnboardingV2Event.started()),
    verify: (bloc) {
      expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
    },
  );

  group('returning user', () {
    setUp(() {
      app_state.prismUser = _user(id: 'returning', loggedIn: true);
      when(() => onboardingRepository.fetchUserCompletionStatus(userId: 'returning')).thenAnswer(
        (_) async =>
            Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: false, completed: true)),
      );
    });

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a user the server marks completed skips every step',
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.navRequest != null);
      },
      verify: (bloc) {
        expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
        expect(bloc.state.step, OnboardingV2Step.auth);
        verify(() => settingsLocalDataSource.set('onboarded_v2_new', true)).called(1);
        verifyNever(() => settingsLocalDataSource.set('first_wallpaper_paywall_due', any()));
        verifyNever(() => completeOnboardingUseCase(any()));
        expect(trackedNames(), isNot(contains('onboarding_v2_completed')));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a returning user clears any stale first-wallpaper paywall flag left on the device',
      setUp: () {
        when(() => settingsLocalDataSource.isOpen).thenReturn(true);
        when(
          () => settingsLocalDataSource.get<bool>('first_wallpaper_paywall_due', defaultValue: false),
        ).thenReturn(true);
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.navRequest != null);
      },
      verify: (_) {
        verify(() => settingsLocalDataSource.set('first_wallpaper_paywall_due', false)).called(1);
      },
    );
  });

  blocTest<OnboardingV2Bloc, OnboardingV2State>(
    'never re-arms the first-wallpaper paywall once it already showed during this onboarding',
    setUp: () {
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    },
    build: buildBloc,
    act: (bloc) async {
      bloc.markFirstWallpaperPaywallShown();
      bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
      await bloc.stream.firstWhere((s) => s.navRequest != null);
    },
    verify: (_) {
      verifyNever(() => settingsLocalDataSource.set('first_wallpaper_paywall_due', true));
    },
  );

  group('starter pack and interests skipping', () {
    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a starter pack with fewer creators than the minimum can continue once all are picked',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(
          () => fetchStarterPackUseCase(const NoParams()),
        ).thenAnswer((_) async => Result.success(<OnboardingStarterCreatorEntity>[_creator(0), _creator(1)]));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.starterPackData.creators.isNotEmpty);
      },
      verify: (bloc) {
        expect(bloc.state.starterPackData.requiredCount, 2);
        expect(bloc.state.starterPackData.canContinue, isTrue);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'an empty starter pack cannot continue but can be skipped to the AI step',
      setUp: () => app_state.prismUser = _user(id: 'resume-user', loggedIn: true),
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        expect(bloc.state.starterPackData.canContinue, isFalse);
        bloc.add(const OnboardingV2Event.starterPackSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.aiGenerate);
        verifyNever(() => followStarterPackUseCase(any()));
        verifyNever(() => saveInterestsUseCase(any()));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'skipping interests when the follows are already done goes to the AI step with a prompt',
      setUp: () {
        app_state.prismUser = _user(id: 'follower', loggedIn: true);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'follower'),
        ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: true)));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestsSkipped());
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.aiGenerate);
        expect(bloc.state.aiData.prompt, isNotEmpty);
      },
    );

    test('interests need min(3, available) picks and an empty list never continues', () {
      const base = OnboardingInterestsData(available: <String>['a', 'b'], selected: <String>[], categoryImages: {});
      expect(base.requiredCount, 2);
      expect(base.canContinue, isFalse);
      expect(base.copyWith(selected: <String>['a', 'b']).canContinue, isTrue);
      expect(OnboardingInterestsData.initial().canContinue, isFalse);
    });

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'retrying a failed load fetches the catalogue again',
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
        bloc.add(const OnboardingV2Event.loadRetried());
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.loading);
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
      },
      verify: (_) => verify(() => firstWallpaperService.recommendForOnboarding(any())).called(2),
    );
  });

  group('back navigation', () {
    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'back on the auth step asks the shell to exit the app',
      build: buildBloc,
      act: (bloc) => bloc.add(const OnboardingV2Event.stepBack()),
      expect: () => <Matcher>[
        isA<OnboardingV2State>().having((s) => s.navRequest, 'navRequest', OnboardingV2NavRequest.exitApp),
        isA<OnboardingV2State>().having((s) => s.navRequest, 'navRequest', isNull),
      ],
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a signed-in user on the first step never goes back to auth',
      setUp: () => app_state.prismUser = _user(id: 'resume-user', loggedIn: true),
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.stepBack());
      },
      verify: (bloc) => expect(bloc.state.step, OnboardingV2Step.interests),
    );
  });

  group('default steps', () {
    const starter = OnboardingWallpaperVm(
      fullUrl: '/tmp/starter-sunset.jpg',
      thumbnailUrl: '',
      sourceCategory: '',
      wallpaperId: 'starter-sunset',
      wallpaperSource: WallpaperSource.prism,
    );
    const suggested = OnboardingWallpaperVm(
      fullUrl: 'https://example.com/wall.jpg',
      thumbnailUrl: 'https://example.com/thumb.jpg',
      sourceCategory: 'Nature',
    );

    OnboardingV2Bloc defaultBloc() => buildBloc(steps: onboardingSteps);

    setUp(() {
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
      when(() => firstWallpaperService.starterWallpaper()).thenAnswer((_) async => starter);
    });

    Future<void> openInterests(OnboardingV2Bloc bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
    }

    Future<void> confirmInterests(OnboardingV2Bloc bloc) async {
      await openInterests(bloc);
      for (final interest in <String>['Nature', 'Anime', 'Minimal']) {
        bloc.add(OnboardingV2Event.interestToggled(interest));
      }
      bloc.add(const OnboardingV2Event.interestsConfirmed());
    }

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'interests lead straight to the first wallpaper, then Home',
      setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
      build: defaultBloc,
      act: (bloc) async {
        await confirmInterests(bloc);
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        expect(bloc.state.wallpaperData.wallpaper, suggested);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await bloc.stream.firstWhere((s) => s.navRequest != null);
      },
      verify: (bloc) {
        expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
        verifyNever(() => tasteQuizRepository.loadPlan(any()));
        verifyNever(() => fetchStarterPackUseCase(const NoParams()));
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'a starter wallpaper stands in when nothing loaded',
      build: defaultBloc,
      act: (bloc) async {
        await openInterests(bloc);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
      },
      verify: (bloc) => expect(bloc.state.wallpaperData.wallpaper, starter),
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'back from the first wallpaper returns to interests',
      build: defaultBloc,
      act: (bloc) async {
        await confirmInterests(bloc);
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.stepBack());
      },
      verify: (bloc) => expect(bloc.state.step, OnboardingV2Step.interests),
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'saved interests without follows resume at the first wallpaper',
      setUp: () => when(
        () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
      ).thenAnswer((_) async => Result.success(const OnboardingUserStatus(hasInterests: true, hasFollows: false))),
      build: defaultBloc,
      act: (bloc) => bloc.add(const OnboardingV2Event.started()),
      verify: (bloc) => expect(bloc.state.step, OnboardingV2Step.firstWallpaper),
    );

    for (final (errorCode, expected) in <(String, OnboardingWallpaperVm)>[
      (FirstWallpaperService.originalUnavailable, starter),
      ('load_failed', suggested),
    ]) {
      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'after $errorCode the step offers ${expected == starter ? 'the starter wallpaper' : 'the same wallpaper'}',
        setUp: () {
          when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested);
          when(
            () => firstWallpaperService.performAction(
              any(),
              wallpaperId: any(named: 'wallpaperId'),
              wallpaperSource: any(named: 'wallpaperSource'),
            ),
          ).thenAnswer((_) async => FirstWallpaperResult(success: false, errorCode: errorCode));
        },
        build: defaultBloc,
        act: (bloc) async {
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
          bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
          await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.failure);
        },
        verify: (bloc) {
          expect(bloc.state.wallpaperData.wallpaper, expected);
          expect(bloc.state.wallpaperData.errorCode, errorCode);
        },
      );
    }

    group('with a link waiting', () {
      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'sign-in goes Home with no other step, so the link opens',
        setUp: () => app_state.prismUser = _user(id: '', loggedIn: false),
        build: defaultBloc,
        act: (bloc) async {
          bloc.add(const OnboardingV2Event.started());
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
          expect(bloc.state.navRequest, isNull);
          app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
          bloc.add(const OnboardingV2Event.authCompleted());
          await bloc.stream.firstWhere((s) => s.navRequest != null);
        },
        verify: (bloc) {
          expect(bloc.state.step, OnboardingV2Step.auth);
          expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
        },
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'guest entry opens the dashboard with no other step',
        setUp: () {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          app_state.prismUser = _user(id: '', loggedIn: false);
        },
        tearDown: () => debugDefaultTargetPlatformOverride = null,
        build: defaultBloc,
        act: (bloc) async {
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          bloc.add(const OnboardingV2Event.guestBrowseStarted());
          await bloc.stream.firstWhere((s) => s.navRequest != null);
        },
        verify: (bloc) => expect(bloc.state.navRequest, OnboardingV2NavRequest.openDashboardAsGuest),
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link tapped during a later step ends onboarding at once',
        build: defaultBloc,
        act: (bloc) async {
          await openInterests(bloc);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await bloc.stream.firstWhere((s) => s.navRequest != null);
        },
        verify: (bloc) => expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding),
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link tapped while the interests save ends onboarding after the save',
        build: defaultBloc,
        act: (bloc) async {
          final save = Completer<Result<void>>();
          final stuckRecommend = Completer<OnboardingWallpaperVm?>();
          when(() => saveInterestsUseCase(any())).thenAnswer((_) => save.future);
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
          when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) => stuckRecommend.future);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
          verifyNever(() => completeOnboardingUseCase(any()));
          save.complete(Result.success(null));
          await bloc.stream.firstWhere((s) => s.navRequest != null);
        },
        verify: (bloc) {
          expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
          verify(() => completeOnboardingUseCase(any())).called(1);
        },
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link tapped while the interests save ends onboarding when the save fails',
        build: defaultBloc,
        act: (bloc) async {
          final save = Completer<Result<void>>();
          when(() => saveInterestsUseCase(any())).thenAnswer((_) => save.future);
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
          save.complete(Result.error(const ServerFailure('offline', code: 'unavailable')));
          await pumpEventQueue();
        },
        verify: (bloc) => expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding),
      );

      for (final (String code, bool opens) in <(String, bool)>[('unavailable', true), ('permission-denied', false)]) {
        blocTest<OnboardingV2Bloc, OnboardingV2State>(
          'with no server the link ${opens ? 'opens' : 'waits for sign-in'} ($code)',
          setUp: () => when(
            () => completeOnboardingUseCase(any()),
          ).thenAnswer((_) async => Result.error(ServerFailure('no server', code: code))),
          build: defaultBloc,
          act: (bloc) async {
            await openInterests(bloc);
            bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
            await pumpEventQueue();
          },
          verify: (bloc) {
            expect(bloc.state.navRequest, opens ? OnboardingV2NavRequest.completeOnboarding : isNull);
            expect(bloc.state.sessionInvalid, !opens);
            expect(bloc.state.completionFailed, !opens);
            verify(() => settingsLocalDataSource.set('onboarded_v2_new', true)).called(1);
          },
        );
      }

      test('a link that opens with no server shows no error first and counts one completion', () async {
        when(
          () => completeOnboardingUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('no server', code: 'unavailable')));
        final bloc = defaultBloc();
        addTearDown(bloc.close);
        await openInterests(bloc);
        final states = <OnboardingV2State>[];
        final subscription = bloc.stream.listen(states.add);
        addTearDown(subscription.cancel);
        bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
        await pumpEventQueue();
        expect(states.last.navRequest, OnboardingV2NavRequest.completeOnboarding);
        // The shell shows an error toast for every state that failed.
        expect(states.map((s) => s.actionStatus), isNot(contains(ActionStatus.failure)));
        expect(trackedNames().where((name) => name == 'onboarding_v2_completed'), hasLength(1));
      });

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a phone that could not store the end of onboarding offers a retry, not the link',
        setUp: () {
          when(() => settingsLocalDataSource.set('onboarded_v2_new', true)).thenThrow(StateError('disk full'));
          when(
            () => completeOnboardingUseCase(any()),
          ).thenAnswer((_) async => Result.error(const ServerFailure('disk full')));
        },
        build: defaultBloc,
        act: (bloc) async {
          await openInterests(bloc);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
        },
        verify: (bloc) {
          expect(bloc.state.navRequest, isNull);
          expect(bloc.state.completionFailed, isTrue);
        },
      );

      for (final bool waiting in <bool>[true, false]) {
        blocTest<OnboardingV2Bloc, OnboardingV2State>(
          'offline, saving the interests ${waiting ? 'lets the link open' : 'ends in a retry with no link'}',
          setUp: () => onboardingWriteWait = const Duration(milliseconds: 20),
          tearDown: () => onboardingWriteWait = const Duration(seconds: 8),
          build: defaultBloc,
          act: (bloc) async {
            when(() => saveInterestsUseCase(any())).thenAnswer((_) => Completer<Result<void>>().future);
            when(() => completeOnboardingUseCase(any())).thenAnswer((_) => Completer<Result<void>>().future);
            await confirmInterests(bloc);
            await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
            if (waiting) bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          },
          wait: const Duration(milliseconds: 200),
          verify: (bloc) {
            expect(bloc.state.navRequest, waiting ? OnboardingV2NavRequest.completeOnboarding : isNull);
            expect(bloc.state.actionStatus, waiting ? ActionStatus.success : ActionStatus.failure);
            expect(bloc.state.step, OnboardingV2Step.interests);
          },
        );
      }

      for (final OnboardingV2Step step in <OnboardingV2Step>[
        OnboardingV2Step.interests,
        OnboardingV2Step.starterPack,
      ]) {
        testWidgets('offline, a link waits for one limit only and shows no error (${step.name})', (tester) async {
          final bool follows = step == OnboardingV2Step.starterPack;
          Future<Result<void>> noAnswer(Invocation _) => Completer<Result<void>>().future;
          when(() => saveInterestsUseCase(any())).thenAnswer(noAnswer);
          when(() => followStarterPackUseCase(any())).thenAnswer(noAnswer);
          when(() => completeOnboardingUseCase(any())).thenAnswer(noAnswer);
          when(
            () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
          ).thenAnswer((_) async => Result.success(OnboardingUserStatus(hasInterests: follows, hasFollows: false)));
          when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
            (_) async => Result.success(<OnboardingStarterCreatorEntity>[_creator(0), _creator(1), _creator(2)]),
          );
          final bloc = buildBloc();
          final states = <OnboardingV2State>[];
          final subscription = bloc.stream.listen(states.add);
          bloc.add(const OnboardingV2Event.started());
          await tester.pump(const Duration(milliseconds: 1));
          expect(bloc.state.step, step);
          for (final interest in <String>['Nature', 'Anime', 'Minimal']) {
            bloc.add(OnboardingV2Event.interestToggled(interest));
          }
          bloc.add(
            follows ? const OnboardingV2Event.starterPackConfirmed() : const OnboardingV2Event.interestsConfirmed(),
          );
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await tester.pump(const Duration(seconds: 7));
          expect(bloc.state.actionStatus, ActionStatus.inProgress);
          expect(bloc.state.navRequest, isNull);

          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(milliseconds: 1));
          expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
          expect(states.map((s) => s.actionStatus), isNot(contains(ActionStatus.failure)));
          verify(() => completeOnboardingUseCase(any())).called(1);
          expect(trackedNames().where((name) => name == 'onboarding_v2_completed'), hasLength(1));
          unawaited(subscription.cancel());
          unawaited(bloc.close());
        });
      }

      for (final bool waiting in <bool>[true, false]) {
        blocTest<OnboardingV2Bloc, OnboardingV2State>(
          'offline, a write that never answers ${waiting ? 'lets the link open' : 'ends in a retry with no link'}',
          setUp: () {
            onboardingWriteWait = const Duration(milliseconds: 20);
            when(() => completeOnboardingUseCase(any())).thenAnswer((_) => Completer<Result<void>>().future);
          },
          tearDown: () => onboardingWriteWait = const Duration(seconds: 8),
          build: defaultBloc,
          act: (bloc) async {
            await openInterests(bloc);
            bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
            await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
            // The link can also go away while the write runs.
            if (!waiting) bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: false));
          },
          wait: const Duration(milliseconds: 200),
          verify: (bloc) {
            expect(bloc.state.navRequest, waiting ? OnboardingV2NavRequest.completeOnboarding : isNull);
            expect(bloc.state.completionFailed, !waiting);
          },
        );
      }

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a save that fails because the session ended asks for sign-in first, not the link',
        build: defaultBloc,
        act: (bloc) async {
          final save = Completer<Result<void>>();
          when(() => saveInterestsUseCase(any())).thenAnswer((_) => save.future);
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.inProgress);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
          save.complete(Result.error(const ServerFailure('refused', code: 'permission-denied')));
          await pumpEventQueue();
        },
        verify: (bloc) {
          expect(bloc.state.sessionInvalid, isTrue);
          expect(bloc.state.navRequest, isNull);
          verifyNever(() => completeOnboardingUseCase(any()));
        },
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link arriving while the replacement wallpaper loads ends onboarding',
        setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
        build: defaultBloc,
        act: (bloc) async {
          when(
            () => firstWallpaperService.performAction(
              any(),
              wallpaperId: any(named: 'wallpaperId'),
              wallpaperSource: any(named: 'wallpaperSource'),
            ),
          ).thenAnswer(
            (_) async =>
                const FirstWallpaperResult(success: false, errorCode: FirstWallpaperService.originalUnavailable),
          );
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
          final starterLoad = Completer<OnboardingWallpaperVm?>();
          when(() => firstWallpaperService.starterWallpaper()).thenAnswer((_) => starterLoad.future);
          bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
          await pumpEventQueue();
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
          expect(bloc.state.navRequest, isNull);
          starterLoad.complete(starter);
          await pumpEventQueue();
        },
        verify: (bloc) => expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding),
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link tapped after going back from a wallpaper that was set ends onboarding',
        setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
        build: defaultBloc,
        act: (bloc) async {
          when(
            () => firstWallpaperService.performAction(
              any(),
              wallpaperId: any(named: 'wallpaperId'),
              wallpaperSource: any(named: 'wallpaperSource'),
            ),
          ).thenAnswer((_) async => const FirstWallpaperResult(success: true));
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
          bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
          await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);
          bloc.add(const OnboardingV2Event.stepBack());
          await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
        },
        verify: (bloc) => expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding),
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link arriving while the starter wallpaper loads ends onboarding instead of opening F4',
        build: defaultBloc,
        act: (bloc) async {
          final starterLoad = Completer<OnboardingWallpaperVm?>();
          when(() => firstWallpaperService.starterWallpaper()).thenAnswer((_) => starterLoad.future);
          await openInterests(bloc);
          bloc.add(const OnboardingV2Event.interestsSkipped());
          await pumpEventQueue();
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await bloc.stream.firstWhere((s) => s.navRequest == OnboardingV2NavRequest.completeOnboarding);
          starterLoad.complete(starter);
          await pumpEventQueue();
        },
        verify: (bloc) {
          expect(bloc.state.step, OnboardingV2Step.interests);
          expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
        },
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'a link arriving while setting the first wallpaper ends onboarding when setting fails',
        setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
        build: defaultBloc,
        act: (bloc) async {
          final action = Completer<FirstWallpaperResult>();
          when(
            () => firstWallpaperService.performAction(
              any(),
              wallpaperId: any(named: 'wallpaperId'),
              wallpaperSource: any(named: 'wallpaperSource'),
            ),
          ).thenAnswer((_) => action.future);
          await confirmInterests(bloc);
          await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
          bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
          await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.loading);
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          await pumpEventQueue();
          verifyNever(() => completeOnboardingUseCase(any()));
          action.complete(
            const FirstWallpaperResult(success: false, errorCode: FirstWallpaperService.originalUnavailable),
          );
          await bloc.stream.firstWhere((s) => s.navRequest != null);
        },
        verify: (bloc) {
          expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
          verify(() => completeOnboardingUseCase(any())).called(1);
        },
      );

      blocTest<OnboardingV2Bloc, OnboardingV2State>(
        'double-tapping guest entry with a waiting link completes onboarding once',
        setUp: () {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          app_state.prismUser = _user(id: '', loggedIn: false);
        },
        tearDown: () => debugDefaultTargetPlatformOverride = null,
        build: defaultBloc,
        act: (bloc) async {
          bloc.add(const OnboardingV2Event.linkWaitingChanged(waiting: true));
          bloc.add(const OnboardingV2Event.guestBrowseStarted());
          bloc.add(const OnboardingV2Event.guestBrowseStarted());
          await bloc.stream.firstWhere((s) => s.navRequest != null);
          await pumpEventQueue();
        },
        verify: (_) {
          expect(analytics.events.where((e) => e.eventName == 'onboarding_v2_completed'), hasLength(1));
        },
      );
    });

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'initial load finishing during auth completion does not dispatch a duplicate auth check',
      setUp: () => app_state.prismUser = _user(id: '', loggedIn: false),
      build: defaultBloc,
      act: (bloc) async {
        final loadWall = Completer<OnboardingWallpaperVm?>();
        final authStatus = Completer<Result<OnboardingUserStatus>>();
        when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) => loadWall.future);
        when(
          () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
        ).thenAnswer((_) => authStatus.future);
        bloc.add(const OnboardingV2Event.started());
        await pumpEventQueue();
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        bloc.add(const OnboardingV2Event.authCompleted());
        await bloc.stream.firstWhere((s) => s.isAuthLoading);
        loadWall.complete(suggested);
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
        authStatus.complete(Result.success(const OnboardingUserStatus(hasInterests: false, hasFollows: false)));
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
      },
      verify: (_) {
        verify(() => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user')).called(1);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'double-tapping first wallpaper action runs performAction once',
      setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
      build: defaultBloc,
      act: (bloc) async {
        final action = Completer<FirstWallpaperResult>();
        when(
          () => firstWallpaperService.performAction(
            any(),
            wallpaperId: any(named: 'wallpaperId'),
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).thenAnswer((_) => action.future);
        await confirmInterests(bloc);
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.loading);
        action.complete(const FirstWallpaperResult(success: true, target: WallpaperTarget.both));
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);
      },
      verify: (_) {
        verify(
          () => firstWallpaperService.performAction(
            any(),
            wallpaperId: any(named: 'wallpaperId'),
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).called(1);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'backing out while first wallpaper action is in flight resets status and ignores the late result',
      setUp: () => when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested),
      build: defaultBloc,
      act: (bloc) async {
        final action = Completer<FirstWallpaperResult>();
        when(
          () => firstWallpaperService.performAction(
            any(),
            wallpaperId: any(named: 'wallpaperId'),
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).thenAnswer((_) => action.future);
        await confirmInterests(bloc);
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.loading);
        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        action.complete(const FirstWallpaperResult(success: true, target: WallpaperTarget.both));
        await pumpEventQueue();
      },
      verify: (bloc) {
        expect(bloc.state.step, OnboardingV2Step.interests);
        expect(bloc.state.wallpaperData.status, FirstWallpaperStatus.idle);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'local flag write failure during completion does not trap the user in progress',
      setUp: () {
        when(() => settingsLocalDataSource.set('onboarded_v2_new', true)).thenThrow(StateError('disk full'));
      },
      build: defaultBloc,
      act: (bloc) async {
        await openInterests(bloc);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await bloc.stream.firstWhere((s) => s.navRequest != null);
      },
      verify: (bloc) {
        expect(bloc.state.actionStatus, ActionStatus.success);
        expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'the wallpaper can be set again after a failed finish, Back and Skip',
      setUp: () {
        when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer((_) async => suggested);
        when(
          () => firstWallpaperService.performAction(
            any(),
            wallpaperId: any(named: 'wallpaperId'),
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).thenAnswer((_) async => const FirstWallpaperResult(success: true, target: WallpaperTarget.both));
        when(
          () => completeOnboardingUseCase(any()),
        ).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
      },
      build: defaultBloc,
      act: (bloc) async {
        await openInterests(bloc);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);
        bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
        await bloc.stream.firstWhere((s) => s.completionFailed);
        bloc.add(const OnboardingV2Event.stepBack());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);
      },
      verify: (_) => verify(
        () => firstWallpaperService.performAction(
          any(),
          wallpaperId: any(named: 'wallpaperId'),
          wallpaperSource: any(named: 'wallpaperSource'),
        ),
      ).called(2),
    );
  });

  group('analytics funnel', () {
    int stepCompletions(String step) => analytics.events
        .where((e) => e.eventName == 'onboarding_step_completed' && e.toWireParameters()['step'] == step)
        .length;

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'starting onboarding records onboarding_started once',
      build: buildBloc,
      act: (bloc) => bloc.add(const OnboardingV2Event.started()),
      verify: (_) => expect(trackedNames().where((n) => n == 'onboarding_started'), hasLength(1)),
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'each finished step records onboarding_step_completed with its name',
      setUp: () {
        app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
        when(() => saveInterestsUseCase(any())).thenAnswer((_) async => Result.success(null));
        when(() => followStarterPackUseCase(any())).thenAnswer((_) async => Result.success(null));
        when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
          (_) async =>
              Result.success(List<OnboardingStarterCreatorEntity>.generate(OnboardingV2Config.minFollows, _creator)),
        );
        when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer(
          (_) async => const OnboardingWallpaperVm(
            fullUrl: 'https://example.com/wall.jpg',
            thumbnailUrl: 'https://example.com/thumb.jpg',
            sourceCategory: 'Nature',
          ),
        );
        when(
          () => firstWallpaperService.performAction(
            any(),
            wallpaperId: any(named: 'wallpaperId'),
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).thenAnswer((_) async => const FirstWallpaperResult(success: true, target: WallpaperTarget.both));
        when(
          () => aiRepository.generate(
            prompt: any(named: 'prompt'),
            stylePreset: any(named: 'stylePreset'),
            qualityTier: any(named: 'qualityTier'),
            targetSize: any(named: 'targetSize'),
            chargeMode: any(named: 'chargeMode'),
            coinsSpent: any(named: 'coinsSpent'),
          ),
        ).thenAnswer((_) async => _aiRecord());
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        for (final interest in <String>['Nature', 'Anime', 'Minimal']) {
          bloc.add(OnboardingV2Event.interestToggled(interest));
        }
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackConfirmed());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationRequested(targetSize: '1080x1920'));
        await bloc.stream.firstWhere((s) => s.aiData.status == AiGenerateStatus.success);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
        bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
        await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);
      },
      verify: (_) {
        for (final step in <String>['auth', 'interests', 'starter_pack', 'ai_generate', 'first_wallpaper']) {
          expect(stepCompletions(step), 1, reason: step);
        }
      },
    );

    blocTest<OnboardingV2Bloc, OnboardingV2State>(
      'skipping the AI step does not count it as completed',
      setUp: () => app_state.prismUser = _user(id: 'resume-user', loggedIn: true),
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.interests);
        bloc.add(const OnboardingV2Event.interestsSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.starterPack);
        bloc.add(const OnboardingV2Event.starterPackSkipped());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.aiGenerate);
        bloc.add(const OnboardingV2Event.aiGenerationStepContinued());
        await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.firstWallpaper);
      },
      verify: (_) {
        expect(stepCompletions('ai_generate'), 0);
        expect(stepCompletions('interests'), 0);
      },
    );
  });

  group('first wallpaper outcome', () {
    setUp(() {
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer(
        (_) async => const OnboardingWallpaperVm(
          fullUrl: 'https://example.com/wall.jpg',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          sourceCategory: 'Nature',
        ),
      );
    });

    Future<void> request(OnboardingV2Bloc bloc) async {
      bloc.add(const OnboardingV2Event.started());
      await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
      bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
    }

    test('a stalled recommendation does not block onboarding from loading', () async {
      when(
        () => firstWallpaperService.recommendForOnboarding(any()),
      ).thenAnswer((_) => Completer<OnboardingWallpaperVm?>().future);
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const OnboardingV2Event.started());
      final loaded = await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);

      expect(loaded.wallpaperData.wallpaper, isNull);
    });

    test('a success keeps the screen that was set so the toast can name it', () async {
      when(
        () => firstWallpaperService.performAction(
          any(),
          wallpaperId: any(named: 'wallpaperId'),
          wallpaperSource: any(named: 'wallpaperSource'),
        ),
      ).thenAnswer((_) async => const FirstWallpaperResult(success: true, target: WallpaperTarget.home));
      final bloc = buildBloc();
      addTearDown(bloc.close);

      await request(bloc);
      final state = await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);

      expect(state.wallpaperData.target, WallpaperTarget.home);
      expect(state.wallpaperData.errorCode, isNull);
    });

    test('a recommended wallpaper passes its identity and source to the action', () async {
      when(() => firstWallpaperService.recommendForOnboarding(any())).thenAnswer(
        (_) async => const OnboardingWallpaperVm(
          fullUrl: 'https://example.com/wall.jpg',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          sourceCategory: 'Nature',
          wallpaperId: 'wall-123',
          wallpaperSource: WallpaperSource.pexels,
        ),
      );
      when(
        () => firstWallpaperService.performAction(
          any(),
          wallpaperId: any(named: 'wallpaperId'),
          wallpaperSource: any(named: 'wallpaperSource'),
        ),
      ).thenAnswer((_) async => const FirstWallpaperResult(success: true, target: WallpaperTarget.home));
      final bloc = buildBloc();
      addTearDown(bloc.close);

      await request(bloc);
      await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.success);

      verify(
        () => firstWallpaperService.performAction(
          'https://example.com/wall.jpg',
          wallpaperId: 'wall-123',
          wallpaperSource: WallpaperSource.pexels,
        ),
      ).called(1);
    });

    test('a failure keeps the error code and trying again clears it', () async {
      when(
        () => firstWallpaperService.performAction(
          any(),
          wallpaperId: any(named: 'wallpaperId'),
          wallpaperSource: any(named: 'wallpaperSource'),
        ),
      ).thenAnswer((_) async => const FirstWallpaperResult(success: false, errorCode: 'PHOTO_PERMISSION_DENIED'));
      final bloc = buildBloc();
      addTearDown(bloc.close);

      await request(bloc);
      final failed = await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.failure);
      expect(failed.wallpaperData.errorCode, 'PHOTO_PERMISSION_DENIED');

      bloc.add(const OnboardingV2Event.firstWallpaperActionRequested());
      final loading = await bloc.stream.firstWhere((s) => s.wallpaperData.status == FirstWallpaperStatus.loading);
      expect(loading.wallpaperData.errorCode, isNull);
    });
  });

  for (final TargetPlatform platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
    group('guest path on ${platform.name}', () {
      setUp(() => debugDefaultTargetPlatformOverride = platform);
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      Future<void> startAsGuest(OnboardingV2Bloc bloc) async {
        bloc.add(const OnboardingV2Event.started());
        await bloc.stream.firstWhere((s) => s.loadStatus == LoadStatus.success);
        bloc.add(const OnboardingV2Event.guestBrowseStarted());
        await bloc.stream.firstWhere((s) => s.isGuest);
      }

      void pickThree(OnboardingV2Bloc bloc) {
        for (final interest in <String>['Nature', 'Anime', 'Minimal']) {
          bloc.add(OnboardingV2Event.interestToggled(interest));
        }
      }

      test('browsing without an account opens the interests step', () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);

        await startAsGuest(bloc);

        expect(bloc.state.step, OnboardingV2Step.interests);
        expect(bloc.state.isGuest, isTrue);
      });

      test('confirming stores the picks on the device only and opens the dashboard', () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);
        await startAsGuest(bloc);

        pickThree(bloc);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        final done = await bloc.stream.firstWhere((s) => s.navRequest != null);

        expect(done.navRequest, OnboardingV2NavRequest.openDashboardAsGuest);
        verify(() => settingsLocalDataSource.set('onboarding_v2_interests', 'Nature,Anime,Minimal')).called(1);
        verify(() => settingsLocalDataSource.set('onboarded_v2_new', true)).called(1);
        verifyNever(() => saveInterestsUseCase(any()));
        verifyNever(() => completeOnboardingUseCase(any()));
        expect(trackedNames(), containsAll(<String>['onboarding_v2_interests_completed', 'onboarding_step_completed']));
      });

      test('skipping opens the dashboard without storing interests', () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);
        await startAsGuest(bloc);

        bloc.add(const OnboardingV2Event.interestsSkipped());
        final done = await bloc.stream.firstWhere((s) => s.navRequest != null);

        expect(done.navRequest, OnboardingV2NavRequest.openDashboardAsGuest);
        verify(() => settingsLocalDataSource.set('onboarded_v2_new', true)).called(1);
        verifyNever(() => settingsLocalDataSource.set('onboarding_v2_interests', any()));
        verify(() => settingsLocalDataSource.set('first_wallpaper_paywall_due', true)).called(1);
      });

      test('a failed local write reports the failure and stays on the step', () async {
        when(() => settingsLocalDataSource.set('onboarding_v2_interests', any())).thenThrow(StateError('disk full'));
        final bloc = buildBloc();
        addTearDown(bloc.close);
        await startAsGuest(bloc);

        pickThree(bloc);
        bloc.add(const OnboardingV2Event.interestsConfirmed());
        final failed = await bloc.stream.firstWhere((s) => s.actionStatus == ActionStatus.failure);

        expect(failed.step, OnboardingV2Step.interests);
        expect(failed.navRequest, isNull);
        verifyNever(() => settingsLocalDataSource.set('onboarded_v2_new', true));
      });

      test('back returns a guest to the sign-in step and ends the guest path', () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);
        await startAsGuest(bloc);

        bloc.add(const OnboardingV2Event.stepBack());
        final back = await bloc.stream.firstWhere((s) => s.step == OnboardingV2Step.auth);

        expect(back.isGuest, isFalse);
        expect(back.navRequest, isNull);
      });
    });
  }

  group('Home loads during the last steps', () {
    late int loads;

    setUp(() {
      loads = 0;
      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) async => Result.success(null));
    });

    void resume({required bool isSetUp}) => when(
      () => onboardingRepository.fetchUserCompletionStatus(userId: 'resume-user'),
    ).thenAnswer((_) async => Result.success(OnboardingUserStatus(hasInterests: isSetUp, hasFollows: isSetUp)));

    test('a new account loads it after the interests are saved, on the first wallpaper step', () async {
      resume(isSetUp: false);
      final Completer<Result<void>> interests = Completer<Result<void>>();
      when(() => saveInterestsUseCase(any())).thenAnswer((_) => interests.future);
      final OnboardingV2Bloc bloc = buildBloc(steps: onboardingSteps, preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.started());
      addTearDown(bloc.close);
      await pumpEventQueue();
      expect(bloc.state.step, OnboardingV2Step.interests);
      for (final String name in <String>['Nature', 'Anime', 'Minimal']) {
        bloc.add(OnboardingV2Event.interestToggled(name));
      }
      await pumpEventQueue();
      bloc.add(const OnboardingV2Event.interestsConfirmed());
      await pumpEventQueue();
      expect(loads, 0);

      interests.complete(Result.success(null));
      await pumpEventQueue();
      expect(bloc.state.step, OnboardingV2Step.firstWallpaper);
      expect(loads, 1);
    });

    test('once the follows are saved, when the creators step is in the flow', () async {
      resume(isSetUp: false);
      when(() => fetchStarterPackUseCase(const NoParams())).thenAnswer(
        (_) async => Result.success(<OnboardingStarterCreatorEntity>[_creator(0), _creator(1), _creator(2)]),
      );
      final Completer<Result<void>> follows = Completer<Result<void>>();
      when(() => followStarterPackUseCase(any())).thenAnswer((_) => follows.future);
      final OnboardingV2Bloc bloc = buildBloc(preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(bloc.close);
      await pumpEventQueue();
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await pumpEventQueue();
      expect(bloc.state.step, OnboardingV2Step.starterPack);

      bloc.add(const OnboardingV2Event.starterPackConfirmed());
      await pumpEventQueue();
      expect(loads, 0);

      follows.complete(Result.success(null));
      await pumpEventQueue();
      expect(bloc.state.step, OnboardingV2Step.aiGenerate);
      expect(loads, 1);
    });

    test('while the last save runs, when nothing is left to set up', () async {
      resume(isSetUp: true);
      final Completer<Result<void>> completion = Completer<Result<void>>();
      when(() => completeOnboardingUseCase(any())).thenAnswer((_) => completion.future);
      final OnboardingV2Bloc bloc = buildBloc(steps: onboardingSteps, preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(bloc.close);
      await pumpEventQueue();
      expect(bloc.state.navRequest, isNull);
      expect(loads, 1);

      completion.complete(Result.success(null));
      await pumpEventQueue();
      expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
    });

    test('again when the first wallpaper step ends, in case it changed what Home shows', () async {
      resume(isSetUp: false);
      final OnboardingV2Bloc bloc = buildBloc(steps: onboardingSteps, preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(bloc.close);
      await pumpEventQueue();
      bloc.add(const OnboardingV2Event.interestsSkipped());
      await pumpEventQueue();
      expect(bloc.state.step, OnboardingV2Step.firstWallpaper);
      expect(loads, 1);

      bloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
      await pumpEventQueue();
      expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
      expect(loads, 2);
    });

    for (final (String name, Future<void> Function() preload) in <(String, Future<void> Function())>[
      ('throws', () => throw StateError('no feed')),
      ('fails later', () => Future<void>.error(StateError('no feed'))),
      ('never ends', () => Completer<void>().future),
    ]) {
      test('and a load that $name does not stop onboarding', () async {
        resume(isSetUp: true);
        final OnboardingV2Bloc bloc = buildBloc(preloadHome: preload)..add(const OnboardingV2Event.authCompleted());
        await pumpEventQueue();

        expect(bloc.state.navRequest, OnboardingV2NavRequest.completeOnboarding);
        await bloc.close();
      });
    }

    test('does not preload Home when the signed-in session has no user id or was signed out', () async {
      app_state.prismUser = _user(id: '', loggedIn: true);
      final OnboardingV2Bloc brokenSessionBloc = buildBloc(steps: onboardingSteps, preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(brokenSessionBloc.close);
      await pumpEventQueue();
      brokenSessionBloc.add(const OnboardingV2Event.interestsSkipped());
      await pumpEventQueue();
      expect(brokenSessionBloc.state.step, OnboardingV2Step.firstWallpaper);
      expect(loads, 0);

      brokenSessionBloc.add(const OnboardingV2Event.firstWallpaperStepContinued());
      await pumpEventQueue();
      expect(loads, 0);

      app_state.prismUser = _user(id: 'resume-user', loggedIn: true);
      resume(isSetUp: false);
      final OnboardingV2Bloc signedOutBloc = buildBloc(steps: onboardingSteps, preloadHome: () async => loads++)
        ..add(const OnboardingV2Event.authCompleted());
      addTearDown(signedOutBloc.close);
      await pumpEventQueue();
      app_state.prismUser = _user(id: '', loggedIn: false);
      signedOutBloc.add(const OnboardingV2Event.interestsSkipped());
      await pumpEventQueue();
      expect(signedOutBloc.state.step, OnboardingV2Step.firstWallpaper);
      expect(loads, 0);
    });
  });
}
