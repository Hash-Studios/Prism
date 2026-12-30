import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppLifecycleState;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/guest_browsing_policy.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_interests_catalog.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/onboarding_v2/src/data/repo/onboarding_v2_repo.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/complete_onboarding_v2_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/fetch_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/follow_starter_pack_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/save_interests_usecase.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/services/home_preload.dart';
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:Prism/features/taste_quiz/domain/entities/taste_quiz.dart';
import 'package:Prism/features/taste_quiz/domain/repositories/taste_quiz_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:bloc/bloc.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'onboarding_v2_bloc.j.freezed.dart';
part 'onboarding_v2_event.dart';
part 'onboarding_v2_state.dart';

const Duration _onboardingEnrichmentBudget = Duration(seconds: 3);

/// How long a save in onboarding may take. Offline, Firestore keeps the write and answers only after it reconnects, so
/// without a limit the step would wait forever.
@visibleForTesting
Duration onboardingWriteWait = const Duration(seconds: 8);

const String _noAnswerCode = 'deadline-exceeded';

Future<Result<void>> _withinWriteWait(Future<Result<void>> write, {Duration? wait}) => write.timeout(
  wait ?? onboardingWriteWait,
  onTimeout: () => Result.error(const ServerFailure('No answer from the server.', code: _noAnswerCode)),
);

@injectable
class OnboardingV2Bloc extends Bloc<OnboardingV2Event, OnboardingV2State> {
  OnboardingV2Bloc(
    this._fetchStarterPackUseCase,
    this._saveInterestsUseCase,
    this._followStarterPackUseCase,
    this._completeOnboardingUseCase,
    this._firstWallpaperService,
    this._categoryFeedRepository,
    this._onboardingRepository,
    this._settingsLocal,
    this._tasteQuizRepository, {
    @ignoreParam FirebaseRemoteConfig? remoteConfig,
    @ignoreParam Future<void>? remoteConfigSettled,
    @ignoreParam AiGenerationRepositoryImpl? aiRepository,
    @ignoreParam Future<String> Function(String)? acquireGeneratedImage,
    @ignoreParam Future<AppLocalizations> Function()? loadLocalizations,
    @ignoreParam Future<void> Function() preloadHome = preloadHome,
    @ignoreParam List<OnboardingV2Step> steps = onboardingSteps,
  }) : _aiRepositoryOverride = aiRepository,
       _acquireGeneratedImage = acquireGeneratedImage ?? _acquireGeneratedFile,
       _remoteConfigOverride = remoteConfig,
       _remoteConfigSettled = remoteConfigSettled,
       _loadLocalizations = loadLocalizations ?? loadDeviceAppLocalizations,
       _preloadHome = preloadHome,
       super(OnboardingV2State.initial().copyWith(steps: steps)) {
    on<_Started>(_onStarted);
    on<_LoadRetried>(_onLoadRetried);
    on<_LinkWaitingChanged>(_onLinkWaitingChanged);
    on<_AuthCompleted>(_onAuthCompleted);
    on<_GuestBrowseStarted>(_onGuestBrowseStarted);
    on<_AuthLoadingChanged>(_onAuthLoadingChanged);
    on<_InterestToggled>(_onInterestToggled);
    on<_InterestsConfirmed>(_onInterestsConfirmed);
    on<_InterestsSkipped>(_onInterestsSkipped);
    on<_CreatorFollowToggled>(_onCreatorFollowToggled);
    on<_StarterPackConfirmed>(_onStarterPackConfirmed);
    on<_StarterPackReloadRequested>(_onStarterPackReloadRequested);
    on<_StarterPackSkipped>(_onStarterPackSkipped);
    on<_TasteQuizFinished>(_onTasteQuizFinished);
    on<_FirstWallpaperActionRequested>(_onFirstWallpaperActionRequested);
    on<_FirstWallpaperActionCompleted>(_onFirstWallpaperActionCompleted);
    on<_FirstWallpaperStepContinued>(_onFirstWallpaperStepContinued);
    on<_StepBack>(_onStepBack);
    on<_CompletionRetried>(_onCompletionRetried);
    on<_AiGenerationRequested>(_onAiGenerationRequested);
    on<_AiGenerationCompleted>(_onAiGenerationCompleted);
    on<_AiGenerationStepContinued>(_onAiGenerationStepContinued);
    on<_AiStyleSelected>(_onAiStyleSelected);
  }

  final FetchStarterPackUseCase _fetchStarterPackUseCase;
  final SaveInterestsUseCase _saveInterestsUseCase;
  final FollowStarterPackUseCase _followStarterPackUseCase;
  final CompleteOnboardingV2UseCase _completeOnboardingUseCase;
  final FirstWallpaperService _firstWallpaperService;
  final CategoryFeedRepository _categoryFeedRepository;
  final OnboardingV2Repository _onboardingRepository;
  final SettingsLocalDataSource _settingsLocal;
  final TasteQuizRepository _tasteQuizRepository;
  final FirebaseRemoteConfig? _remoteConfigOverride;
  final Future<void>? _remoteConfigSettled;
  final Future<AppLocalizations> Function() _loadLocalizations;
  FirebaseRemoteConfig? get _remoteConfig => _remoteConfigOverride ?? FirebaseInit.remoteConfigIfInitialized;
  final AiGenerationRepositoryImpl? _aiRepositoryOverride;
  final Future<void> Function() _preloadHome;
  final Future<String> Function(String) _acquireGeneratedImage;
  static Future<String> _acquireGeneratedFile(String url) async =>
      (await WallpaperService.resolveToLocalFile(url)).path;

  // Built on first use: the default impl touches FirebaseAuth.instance on construction.
  late final AiGenerationRepositoryImpl _aiRepository = _aiRepositoryOverride ?? getIt<AiGenerationRepositoryImpl>();

  final math.Random _random = math.Random();

  static const String _stepAuth = 'auth';
  static const String _stepInterests = 'interests';
  static const String _stepTasteQuiz = 'taste_quiz';
  static const String _stepStarterPack = 'starter_pack';
  static const String _stepAiGenerate = 'ai_generate';
  static const String _stepFirstWallpaper = 'first_wallpaper';

  Stopwatch? _onboardingStopwatch;
  final DwellTracker _stepDwell = DwellTracker();
  OnboardingV2Step? _trackedStep;
  bool _backgroundAbandoned = false;
  bool _appActive = true;
  bool _completionInFlight = false;
  bool _completionTracked = false;
  bool _authCompletionInFlight = false;
  bool _guestBrowseInFlight = false;
  int _saveAttemptId = 0;
  int _completionAttemptId = 0;
  int _wallpaperActionAttemptId = 0;
  int _aiStyleSelectionAttemptId = 0;

  /// The quiz runs at most once per onboarding, so going back and forward never records the picks twice.
  bool _tasteQuizOffered = false;

  /// True once the first-wallpaper paywall opened during this onboarding run, so retrying completion never re-arms it.
  bool _firstWallpaperPaywallShown = false;

  void markFirstWallpaperPaywallShown() => _firstWallpaperPaywallShown = true;

  /// Pauses active per-step dwell and logs a background drop-off when the user backgrounds mid-onboarding.
  void onLifecycleStateChanged(AppLifecycleState lifecycleState) {
    _appActive = lifecycleState == AppLifecycleState.resumed;
    switch (lifecycleState) {
      case AppLifecycleState.resumed:
        _backgroundAbandoned = false;
        _stepDwell.resume();
      case AppLifecycleState.inactive:
        _stepDwell.pause();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        final bool wasActive = _stepDwell.isActive;
        _stepDwell.pause();
        final OnboardingV2Step? activeStep = _trackedStep;
        if (!_completionTracked && !_backgroundAbandoned && activeStep != null && wasActive) {
          _backgroundAbandoned = true;
          unawaited(
            analytics.track(
              OnboardingStepAbandonedEvent(
                stepId: _stepId(activeStep),
                stepIndex: activeStep.index,
                durationMs: _stepDwell.elapsedMs,
                reason: 'background',
                isGuest: state.isGuest,
              ),
            ),
          );
        }
    }
  }

  static String _stepId(OnboardingV2Step step) => switch (step) {
    OnboardingV2Step.auth => _stepAuth,
    OnboardingV2Step.interests => _stepInterests,
    OnboardingV2Step.tasteQuiz => _stepTasteQuiz,
    OnboardingV2Step.starterPack => _stepStarterPack,
    OnboardingV2Step.aiGenerate => _stepAiGenerate,
    OnboardingV2Step.firstWallpaper => _stepFirstWallpaper,
  };

  void _enterStep(OnboardingV2Step step, {bool? isGuest}) {
    if (_trackedStep == step && _stepDwell.isActive) return;
    _trackedStep = step;
    if (step == OnboardingV2Step.aiGenerate || step == OnboardingV2Step.firstWallpaper) _prepareHome();
    _backgroundAbandoned = false;
    _stepDwell.start();
    if (!_appActive) _stepDwell.pause();
    unawaited(
      analytics.track(
        OnboardingStepViewedEvent(stepId: _stepId(step), stepIndex: step.index, isGuest: isGuest ?? state.isGuest),
      ),
    );
    if (step == OnboardingV2Step.starterPack && state.starterPackData.creators.isEmpty) {
      unawaited(
        analytics.track(
          const OnboardingErrorShownEvent(stepId: _stepStarterPack, errorType: 'starter_pack_empty', isRetry: false),
        ),
      );
    }
  }

  /// Runs once the interests and the follows are saved, and again when onboarding ends, in case the last step changed
  /// what Home shows. A page that is ready or still loading is not loaded twice. A failure only means that Home loads
  /// its page itself.
  void _prepareHome() {
    if (state.isGuest || !app_state.prismUser.loggedIn || app_state.prismUser.id.trim().isEmpty) return;
    Future<void>.sync(_preloadHome).ignore();
  }

  int _finishStepDwell() {
    final int durationMs = _stepDwell.isActive ? _stepDwell.finish() : 0;
    _trackedStep = null;
    return durationMs;
  }

  Future<void> _onStarted(_Started event, Emitter<OnboardingV2State> emit) {
    unawaited(analytics.track(const OnboardingStartedEvent()));
    _enterStep(OnboardingV2Step.auth, isGuest: false);
    return _loadData(emit);
  }

  Future<void> _onLoadRetried(_LoadRetried event, Emitter<OnboardingV2State> emit) => _loadData(emit);

  /// Null once Remote Config has settled. On a new install the splash opens sign-in before that, so nobody leaves the
  /// sign-in step until then: every later step, and the paywall, can read Remote Config.
  Future<void>? get _remoteConfigPending => _remoteConfigSettled ?? StartupRepositoryImpl.bootstrapping;

  Future<void> _waitForRemoteConfig() async {
    final Future<void>? pending = _remoteConfigPending;
    if (pending != null) await pending.then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _loadData(Emitter<OnboardingV2State> emit) async {
    final wallpaperAtStart = state.wallpaperData;
    _onboardingStopwatch ??= Stopwatch()..start();
    emit(state.copyWith(loadStatus: LoadStatus.loading, navRequest: null));
    // The interests come from Remote Config.
    await _waitForRemoteConfig();
    if (emit.isDone) return;
    final catalog = await PersonalizedInterestsCatalog.load(
      remoteConfig: _remoteConfig,
      settingsLocal: _settingsLocal,
    ).timeout(_onboardingEnrichmentBudget, onTimeout: () => const []);
    List<String> availableCategories = catalog.map((e) => e.name).toList(growable: false);
    Map<String, String> categoryImages = <String, String>{for (final entry in catalog) entry.name: entry.imageUrl};
    if (availableCategories.isEmpty) {
      try {
        final categoriesResult = await _categoryFeedRepository.getCategories().timeout(_onboardingEnrichmentBudget);
        categoriesResult.fold(
          onSuccess: (cats) {
            final filtered = cats.where((c) => c.name != OnboardingV2Config.excludedCategory).toList(growable: false);
            availableCategories = filtered.map((c) => c.name).toList(growable: false);
            categoryImages = <String, String>{for (final entry in filtered) entry.name: entry.image};
          },
          onFailure: (_) {},
        );
      } on TimeoutException {
      } catch (error, stackTrace) {
        logger.w('Could not load onboarding categories; using local defaults.', error: error, stackTrace: stackTrace);
      }
    }

    final wallpaperVm = await _recommendFirstWallpaper();
    if (emit.isDone) return;

    final latest = state;
    final loadedWallpaper = latest.wallpaperData == wallpaperAtStart
        ? OnboardingWallpaperData(wallpaper: wallpaperVm, status: FirstWallpaperStatus.idle)
        : latest.wallpaperData;

    emit(
      latest.copyWith(
        loadStatus: LoadStatus.success,
        interestsData: latest.interestsData.copyWith(
          available: availableCategories.isEmpty
              ? const <String>['Nature', 'Abstract', 'Architecture', 'Minimal']
              : availableCategories,
          categoryImages: categoryImages,
        ),
        wallpaperData: loadedWallpaper,
      ),
    );
    // A signed-in user who left onboarding part way resumes after sign-in.
    if (!emit.isDone &&
        app_state.prismUser.hasAccount &&
        state.step == OnboardingV2Step.auth &&
        !state.isAuthLoading &&
        !state.completionFailed &&
        !_authCompletionInFlight &&
        !_completionInFlight &&
        !_completionTracked) {
      add(const OnboardingV2Event.authCompleted());
    }
  }

  Future<OnboardingWallpaperVm?> _recommendFirstWallpaper() async {
    try {
      return await _firstWallpaperService.recommendForOnboarding(<String>[]).timeout(_onboardingEnrichmentBudget);
    } on TimeoutException {
      return null;
    }
  }

  Future<void> _onAuthCompleted(_AuthCompleted event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.auth ||
        _authCompletionInFlight ||
        _guestBrowseInFlight ||
        _completionInFlight ||
        _completionTracked) {
      return;
    }
    _authCompletionInFlight = true;
    try {
      emit(state.copyWith(isAuthLoading: true, navRequest: null));
      _trackStepCompleted(_stepAuth, stepEnum: OnboardingV2Step.auth);

      final userId = app_state.prismUser.id;
      bool skipInterests = false;
      bool skipStarterPack = false;
      bool alreadyCompleted = false;

      if (!OnboardingV2Config.debugForceOnboarding && userId.isNotEmpty) {
        final statusResult = await _onboardingRepository.fetchUserCompletionStatus(userId: userId);
        if (emit.isDone) return;
        statusResult.fold(
          onSuccess: (status) {
            skipInterests = status.hasInterests;
            // Prism's own follows for a new account do not mean that the person set up anything.
            skipStarterPack = status.hasFollows && !StarterFollows.ranFor(_settingsLocal, userId);
            alreadyCompleted = status.completed;
          },
          onFailure: (_) {
            // Fall back to showing all steps on error
          },
        );
      }

      await _waitForRemoteConfig();
      if (emit.isDone) return;

      if (alreadyCompleted) {
        await _skipForReturningUser(emit);
        return;
      }

      // An account with interests and follows has nothing left to set up, and a waiting link goes before the other
      // steps.
      if (state.linkWaiting || (skipInterests && skipStarterPack)) {
        emit(
          state.copyWith(
            isAuthLoading: false,
            skipInterests: skipInterests,
            skipStarterPack: skipStarterPack,
            navRequest: null,
          ),
        );
        await _finishOnboarding(emit);
        return;
      }

      final bool showsStarterPack = !skipStarterPack && state.steps.contains(OnboardingV2Step.starterPack);
      if (skipInterests) {
        final starterPackData = showsStarterPack
            ? await _fetchStarterPack().timeout(
                _onboardingEnrichmentBudget,
                onTimeout: OnboardingStarterPackData.initial,
              )
            : state.starterPackData;
        if (emit.isDone) return;
        emit(
          state.copyWith(
            isAuthLoading: false,
            starterPackData: starterPackData,
            skipInterests: true,
            skipStarterPack: skipStarterPack,
            navRequest: null,
          ),
        );
        await _goToStepAfter(OnboardingV2Step.interests, emit, ++_saveAttemptId);
      } else {
        emit(
          state.copyWith(
            isAuthLoading: false,
            step: OnboardingV2Step.interests,
            skipInterests: false,
            skipStarterPack: skipStarterPack,
            navRequest: null,
          ),
        );
        _enterStep(OnboardingV2Step.interests);
        if (!showsStarterPack) return;
        final starterPackData = await _fetchStarterPack();
        if (!emit.isDone && state.starterPackData.creators.isEmpty) {
          emit(state.copyWith(starterPackData: starterPackData));
        }
      }
    } finally {
      _authCompletionInFlight = false;
    }
  }

  /// A link can also arrive while a signed-in person is on a later step. It opens at once unless a save is running: the
  /// save then ends onboarding itself.
  Future<void> _onLinkWaitingChanged(_LinkWaitingChanged event, Emitter<OnboardingV2State> emit) async {
    emit(state.copyWith(linkWaiting: event.waiting, navRequest: null));
    const Set<FirstWallpaperStatus> settled = <FirstWallpaperStatus>{
      FirstWallpaperStatus.idle,
      FirstWallpaperStatus.failure,
    };
    if (state.step == OnboardingV2Step.auth ||
        state.actionStatus == ActionStatus.inProgress ||
        // The step before keeps the result of a wallpaper that was set, and nothing runs for it any more.
        (state.step == OnboardingV2Step.firstWallpaper && !settled.contains(state.wallpaperData.status))) {
      return;
    }
    await _leaveForWaitingLink(emit);
  }

  /// Ends onboarding from the current step when a link waits. False when there is none, onboarding already ends, or the
  /// person has to sign in again first.
  Future<bool> _leaveForWaitingLink(Emitter<OnboardingV2State> emit, {Duration? writeWait}) async {
    if (!state.linkWaiting || state.sessionInvalid || _completionInFlight || _completionTracked) return false;
    _trackStepExited(_stepId(state.step), stepEnum: state.step, action: OnboardingStepActionValue.skip);
    await (state.isGuest ? _finishGuest(emit) : _finishOnboarding(emit, writeWait: writeWait));
    return true;
  }

  /// After a save with no answer, a waiting link opens with no error and no second wait: the last write would get no
  /// answer either. It is still sent.
  Future<void> _stepSaveFailed(Emitter<OnboardingV2State> emit, Failure failure) async {
    final Duration? writeWait = failure.code == _noAnswerCode ? Duration.zero : null;
    if (writeWait != null && await _leaveForWaitingLink(emit, writeWait: writeWait)) return;
    _emitSaveFailure(emit, failure);
    await _leaveForWaitingLink(emit, writeWait: writeWait);
  }

  /// The server already has `onboardingV2.completed`: restore the local flag and open Home.
  Future<void> _skipForReturningUser(Emitter<OnboardingV2State> emit) async {
    _completionTracked = true;
    _finishStepDwell();
    try {
      await _settingsLocal.set(OnboardingV2Keys.onboardedNew, true);
      await FirstWallpaperPaywall.disarm(_settingsLocal);
    } catch (error, stackTrace) {
      logger.w(
        'Could not store the onboarding flag for a returning user.',
        tag: 'OnboardingV2Bloc',
        error: error,
        stackTrace: stackTrace,
      );
    }
    emit(
      state.copyWith(
        isAuthLoading: false,
        skipInterests: true,
        skipStarterPack: true,
        navRequest: OnboardingV2NavRequest.completeOnboarding,
      ),
    );
  }

  void _onAuthLoadingChanged(_AuthLoadingChanged event, Emitter<OnboardingV2State> emit) {
    if (_authCompletionInFlight || _guestBrowseInFlight) return;
    emit(state.copyWith(isAuthLoading: event.isLoading, navRequest: null));
  }

  void _onInterestToggled(_InterestToggled event, Emitter<OnboardingV2State> emit) {
    if (state.actionStatus == ActionStatus.inProgress) return;
    final current = state.interestsData.selected;
    final updated = current.contains(event.categoryName)
        ? current.where((c) => c != event.categoryName).toList()
        : [...current, event.categoryName];
    emit(state.copyWith(interestsData: state.interestsData.copyWith(selected: updated), navRequest: null));
  }

  Future<void> _onGuestBrowseStarted(_GuestBrowseStarted event, Emitter<OnboardingV2State> emit) async {
    if (!guestBrowsingAllowed ||
        state.step != OnboardingV2Step.auth ||
        state.isAuthLoading ||
        _guestBrowseInFlight ||
        _authCompletionInFlight ||
        _completionInFlight ||
        _completionTracked) {
      return;
    }
    _guestBrowseInFlight = true;
    try {
      if (_trackedStep == OnboardingV2Step.auth) {
        _trackStepExited(_stepAuth, stepEnum: OnboardingV2Step.auth, action: OnboardingStepActionValue.skip);
      }
      if (_remoteConfigPending != null) {
        emit(state.copyWith(isAuthLoading: true, navRequest: null));
        await _waitForRemoteConfig();
        if (emit.isDone ||
            state.step != OnboardingV2Step.auth ||
            _authCompletionInFlight ||
            _completionInFlight ||
            _completionTracked) {
          return;
        }
      }
      if (state.linkWaiting) {
        emit(state.copyWith(isGuest: true, isAuthLoading: false, navRequest: null));
        await _finishGuest(emit);
        return;
      }
      emit(
        state.copyWith(
          isGuest: true,
          step: OnboardingV2Step.interests,
          actionStatus: ActionStatus.idle,
          isAuthLoading: false,
          navRequest: null,
        ),
      );
      _enterStep(OnboardingV2Step.interests, isGuest: true);
    } finally {
      _guestBrowseInFlight = false;
    }
  }

  /// A guest has no account to save to, so the picks stay on the device. Signing in later sends them to the server.
  Future<void> _confirmGuestInterests(Emitter<OnboardingV2State> emit) async {
    emit(state.copyWith(actionStatus: ActionStatus.inProgress, navRequest: null));
    final selectedInterests = state.interestsData.selected;
    try {
      await _settingsLocal.set(OnboardingV2Keys.selectedInterests, selectedInterests.join(','));
    } catch (error, stackTrace) {
      logger.w('Could not store the guest interests.', tag: 'OnboardingV2Bloc', error: error, stackTrace: stackTrace);
      unawaited(
        analytics.track(
          OnboardingErrorShownEvent(stepId: _stepInterests, errorType: analyticsErrorCode(error), isRetry: false),
        ),
      );
      emit(state.copyWith(actionStatus: ActionStatus.failure));
      await _leaveForWaitingLink(emit);
      return;
    }
    unawaited(analytics.track(OnboardingV2InterestsCompletedEvent(selectedCount: selectedInterests.length)));
    _trackStepCompleted(
      _stepInterests,
      stepEnum: OnboardingV2Step.interests,
      action: OnboardingStepActionValue.complete,
    );
    await _finishGuest(emit);
  }

  Future<void> _finishGuest(Emitter<OnboardingV2State> emit) async {
    if (_completionInFlight || _completionTracked) return;
    _completionInFlight = true;
    _completionTracked = true;
    try {
      _finishStepDwell();
      try {
        await _settingsLocal.set(OnboardingV2Keys.onboardedNew, true);
        await FirstWallpaperPaywall.arm(_settingsLocal);
      } catch (error, stackTrace) {
        logger.w(
          'Could not store the onboarding flag for a guest.',
          tag: 'OnboardingV2Bloc',
          error: error,
          stackTrace: stackTrace,
        );
      }
      // The picks are stored now, so the account that this makes takes them along.
      if (NamelessSession.canStart) unawaited(NamelessSession.ensure(source: 'welcome'));
      if (isClosed) return;
      unawaited(
        analytics.track(
          OnboardingV2CompletedEvent(
            didPurchase: false,
            totalElapsedMs: _onboardingStopwatch?.elapsedMilliseconds ?? 0,
            isGuest: true,
          ),
        ),
      );
      emit(state.copyWith(actionStatus: ActionStatus.success, navRequest: OnboardingV2NavRequest.openDashboardAsGuest));
    } finally {
      _completionInFlight = false;
    }
  }

  Future<void> _onInterestsConfirmed(_InterestsConfirmed event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.interests ||
        !state.interestsData.canContinue ||
        state.actionStatus == ActionStatus.inProgress ||
        _completionTracked) {
      return;
    }
    if (state.isGuest) {
      await _confirmGuestInterests(emit);
      return;
    }
    final attemptId = ++_saveAttemptId;
    emit(state.copyWith(actionStatus: ActionStatus.inProgress, navRequest: null));

    final selectedInterests = state.interestsData.selected;
    // Loads while the interests save, so the quiz rarely adds a wait. It gives up within its own budget.
    final Future<TasteQuizPlan?> quizPlan = _tasteQuizOffered || !state.steps.contains(OnboardingV2Step.tasteQuiz)
        ? Future<TasteQuizPlan?>.value()
        : _tasteQuizRepository.loadPlan(selectedInterests);
    final result = await _withinWriteWait(_saveInterestsUseCase(SaveInterestsParams(interests: selectedInterests)));
    if (attemptId != _saveAttemptId) return;

    if (result.isFailure) {
      await _stepSaveFailed(emit, result.failure!);
      return;
    }

    unawaited(analytics.track(OnboardingV2InterestsCompletedEvent(selectedCount: selectedInterests.length)));
    _trackStepCompleted(_stepInterests, stepEnum: OnboardingV2Step.interests);

    if (state.linkWaiting) {
      unawaited(quizPlan.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
      await _finishOnboarding(emit);
      return;
    }

    OnboardingWallpaperVm? refreshedWallpaper;
    try {
      refreshedWallpaper = await _firstWallpaperService
          .recommendForOnboarding(selectedInterests)
          .timeout(_onboardingEnrichmentBudget, onTimeout: () => null);
    } catch (error, stackTrace) {
      logger.w('Could not refresh the onboarding wallpaper.', error: error, stackTrace: stackTrace);
    }
    if (attemptId != _saveAttemptId || isClosed) return;
    final plan = await quizPlan;
    if (attemptId != _saveAttemptId || isClosed) return;
    final wallpaperData = OnboardingWallpaperData(
      // A finished AI picture stays: the AI step still shows it and goes on with it.
      wallpaper: state.aiData.status == AiGenerateStatus.success
          ? state.wallpaperData.wallpaper
          : refreshedWallpaper ?? state.wallpaperData.wallpaper,
      status: FirstWallpaperStatus.idle,
    );

    if (plan != null && !state.linkWaiting) {
      _tasteQuizOffered = true;
      emit(
        state.copyWith(
          actionStatus: ActionStatus.success,
          step: OnboardingV2Step.tasteQuiz,
          tasteQuizPlan: plan,
          wallpaperData: wallpaperData,
        ),
      );
      _enterStep(OnboardingV2Step.tasteQuiz);
      return;
    }
    emit(state.copyWith(wallpaperData: wallpaperData, navRequest: null));
    await _goToStepAfter(OnboardingV2Step.interests, emit, attemptId);
  }

  Future<void> _onTasteQuizFinished(_TasteQuizFinished event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.tasteQuiz || _completionInFlight || _completionTracked) return;
    if (event.completed) {
      _trackStepCompleted(_stepTasteQuiz, stepEnum: OnboardingV2Step.tasteQuiz);
    } else {
      _trackStepExited(_stepTasteQuiz, stepEnum: OnboardingV2Step.tasteQuiz, action: OnboardingStepActionValue.skip);
    }
    await _goToStepAfter(OnboardingV2Step.interests, emit, ++_saveAttemptId);
  }

  /// Steps this account does not see: the quiz opens by itself after interests, and saved interests or follows need no
  /// second pick.
  bool _isPassedOver(OnboardingV2Step step) =>
      step == OnboardingV2Step.tasteQuiz ||
      (step == OnboardingV2Step.interests && state.skipInterests) ||
      (step == OnboardingV2Step.starterPack && state.skipStarterPack);

  /// Moves on from [step], or ends onboarding when a link waits. The first wallpaper is always the last step.
  Future<void> _goToStepAfter(OnboardingV2Step step, Emitter<OnboardingV2State> emit, int attemptId) async {
    if (state.linkWaiting) {
      await _finishOnboarding(emit);
      return;
    }
    final OnboardingV2Step? nextStep = state.steps
        .skip(state.steps.indexOf(step) + 1)
        .where((next) => !_isPassedOver(next))
        .firstOrNull;
    if (nextStep == null) {
      await _finishOnboarding(emit);
      return;
    }
    final aiData = nextStep == OnboardingV2Step.aiGenerate
        ? await _promptForInterests(state.interestsData.selected)
        : state.aiData;
    // Nothing loaded: offer a wall that ships with the app, so the button always has something to set.
    final starter = nextStep == OnboardingV2Step.firstWallpaper && state.wallpaperData.wallpaper == null
        ? await _firstWallpaperService.starterWallpaper()
        : null;
    if (attemptId != _saveAttemptId || isClosed || _completionInFlight || _completionTracked) return;
    if (state.linkWaiting) {
      await _finishOnboarding(emit);
      return;
    }
    emit(
      state.copyWith(
        actionStatus: ActionStatus.success,
        step: nextStep,
        aiData: aiData,
        tasteQuizPlan: null,
        // The step starts clean, so a set that finished before the person went back does not block the button.
        wallpaperData: nextStep == OnboardingV2Step.firstWallpaper
            ? OnboardingWallpaperData(
                wallpaper: state.wallpaperData.wallpaper ?? starter,
                status: FirstWallpaperStatus.idle,
              )
            : state.wallpaperData,
        navRequest: null,
      ),
    );
    if (nextStep == OnboardingV2Step.firstWallpaper && state.wallpaperData.wallpaper != null) {
      unawaited(analytics.track(const OnboardingV2FirstWallpaperShownEvent()));
    }
    _enterStep(nextStep);
  }

  Future<void> _onInterestsSkipped(_InterestsSkipped event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.interests || _completionInFlight || _completionTracked) return;
    if (state.isGuest) {
      if (state.actionStatus == ActionStatus.inProgress) return;
      _trackStepExited(_stepInterests, stepEnum: OnboardingV2Step.interests, action: OnboardingStepActionValue.skip);
      await _finishGuest(emit);
      return;
    }
    _trackStepExited(_stepInterests, stepEnum: OnboardingV2Step.interests, action: OnboardingStepActionValue.skip);
    await _goToStepAfter(OnboardingV2Step.interests, emit, ++_saveAttemptId);
  }

  void _onCreatorFollowToggled(_CreatorFollowToggled event, Emitter<OnboardingV2State> emit) {
    if (state.actionStatus == ActionStatus.inProgress || state.completionFailed) return;
    final selected = {...state.starterPackData.selectedEmails};
    if (!selected.remove(event.creatorEmail)) selected.add(event.creatorEmail);

    emit(state.copyWith(navRequest: null, starterPackData: state.starterPackData.copyWith(selectedEmails: selected)));
  }

  Future<void> _onStarterPackConfirmed(_StarterPackConfirmed event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.starterPack ||
        !state.starterPackData.canContinue ||
        state.actionStatus == ActionStatus.inProgress) {
      return;
    }
    final attemptId = ++_saveAttemptId;
    emit(state.copyWith(actionStatus: ActionStatus.inProgress, navRequest: null));

    final selectedCreators = state.starterPackData.creators
        .where((c) => state.starterPackData.selectedEmails.contains(c.userId))
        .toList(growable: false);

    final result = await _withinWriteWait(
      _followStarterPackUseCase(FollowStarterPackParams(creators: selectedCreators)),
    );
    if (attemptId != _saveAttemptId) return;

    if (result.isFailure) {
      await _stepSaveFailed(emit, result.failure!);
      return;
    }

    unawaited(analytics.track(OnboardingV2StarterPackCompletedEvent(followedCount: selectedCreators.length)));
    _trackStepCompleted(_stepStarterPack, stepEnum: OnboardingV2Step.starterPack);

    await _goToStepAfter(OnboardingV2Step.starterPack, emit, ++_saveAttemptId);
  }

  Future<void> _onStarterPackSkipped(_StarterPackSkipped event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.starterPack || _completionInFlight || _completionTracked) return;
    _trackStepExited(_stepStarterPack, stepEnum: OnboardingV2Step.starterPack, action: OnboardingStepActionValue.skip);
    await _goToStepAfter(OnboardingV2Step.starterPack, emit, ++_saveAttemptId);
  }

  /// Loads the starter pack sorted by rank, with the top creators preselected. Call it only after sign-in: the
  /// rules refuse creator profile reads from a signed-out user.
  Future<OnboardingStarterPackData> _fetchStarterPack() async {
    final result = await _fetchStarterPackUseCase(const NoParams());
    final seenEmails = <String>{};
    final List<OnboardingStarterCreatorEntity> creators = result.fold(
      onSuccess: (entities) => [...entities]
        ..sort((a, b) => a.rank.compareTo(b.rank))
        ..removeWhere((creator) => !seenEmails.add(creator.userId)),
      onFailure: (_) => <OnboardingStarterCreatorEntity>[],
    );
    final autoSelectedEmails = creators.take(OnboardingV2Config.minFollows).map((c) => c.userId).toSet();
    return OnboardingStarterPackData(creators: creators, selectedEmails: autoSelectedEmails);
  }

  /// A starter pack with fewer than [OnboardingV2Config.minFollows] creators cannot continue.
  /// The pack comes from Remote Config, so fetch it again before reloading the creators.
  Future<void> _onStarterPackReloadRequested(_StarterPackReloadRequested event, Emitter<OnboardingV2State> emit) async {
    if (state.step != OnboardingV2Step.starterPack || state.actionStatus == ActionStatus.inProgress) return;
    final attemptId = ++_saveAttemptId;
    emit(state.copyWith(actionStatus: ActionStatus.inProgress, navRequest: null));
    try {
      final starterPackData = await _reloadStarterPack(attemptId).timeout(const Duration(seconds: 30));
      if (starterPackData == null || attemptId != _saveAttemptId) return;
      if (starterPackData.creators.isEmpty) {
        unawaited(
          analytics.track(
            const OnboardingErrorShownEvent(stepId: _stepStarterPack, errorType: 'starter_pack_empty', isRetry: true),
          ),
        );
      }
      emit(state.copyWith(actionStatus: ActionStatus.idle, starterPackData: starterPackData));
      await _leaveForWaitingLink(emit);
    } on TimeoutException catch (error) {
      logger.w('Starter pack reload timed out; keeping the current creators.', tag: 'OnboardingV2Bloc', error: error);
      if (attemptId != _saveAttemptId) return;
      _saveAttemptId++;
      if (state.starterPackData.creators.isEmpty) {
        unawaited(
          analytics.track(
            const OnboardingErrorShownEvent(stepId: _stepStarterPack, errorType: 'timeout', isRetry: true),
          ),
        );
      }
      emit(state.copyWith(actionStatus: ActionStatus.idle));
      await _leaveForWaitingLink(emit);
    }
  }

  Future<OnboardingStarterPackData?> _reloadStarterPack(int attemptId) async {
    try {
      await _remoteConfig?.fetchAndActivate();
    } catch (error) {
      logger.w('Starter pack Remote Config fetch failed; using cached values.', tag: 'OnboardingV2Bloc', error: error);
    }
    if (attemptId != _saveAttemptId || isClosed) return null;
    return _fetchStarterPack();
  }

  Future<void> _onFirstWallpaperActionRequested(
    _FirstWallpaperActionRequested event,
    Emitter<OnboardingV2State> emit,
  ) async {
    if (state.wallpaperData.status == FirstWallpaperStatus.loading ||
        state.wallpaperData.status == FirstWallpaperStatus.success ||
        state.actionStatus == ActionStatus.inProgress ||
        _completionInFlight ||
        _completionTracked) {
      return;
    }
    final wallpaperVm = state.wallpaperData.wallpaper;
    if (wallpaperVm == null) {
      add(const OnboardingV2Event.firstWallpaperStepContinued());
      return;
    }

    final int attemptId = ++_wallpaperActionAttemptId;
    emit(
      state.copyWith(
        navRequest: null,
        wallpaperData: state.wallpaperData.copyWith(status: FirstWallpaperStatus.loading, errorCode: null),
      ),
    );

    final actionStopwatch = Stopwatch()..start();
    final result = await _firstWallpaperService.performAction(
      wallpaperVm.fullUrl,
      wallpaperId: wallpaperVm.wallpaperId,
      wallpaperSource: wallpaperVm.wallpaperSource,
    );
    final elapsedMs = actionStopwatch.elapsedMilliseconds;

    if (!isClosed && attemptId == _wallpaperActionAttemptId) {
      add(
        OnboardingV2Event.firstWallpaperActionCompleted(
          success: result.success,
          elapsedMs: elapsedMs,
          errorCode: result.errorCode,
          target: result.target,
        ),
      );
    }
  }

  Future<void> _onFirstWallpaperActionCompleted(
    _FirstWallpaperActionCompleted event,
    Emitter<OnboardingV2State> emit,
  ) async {
    final int attemptId = _wallpaperActionAttemptId;
    unawaited(
      analytics.track(
        OnboardingV2FirstWallpaperActionEvent(
          result: event.success ? BinaryResultValue.success : BinaryResultValue.failure,
          elapsedMs: event.elapsedMs,
          platform: defaultTargetPlatform.name.toLowerCase(),
          errorCode: event.success ? null : event.errorCode,
        ),
      ),
    );
    if (event.success) {
      if (state.step == OnboardingV2Step.firstWallpaper && _trackedStep == OnboardingV2Step.firstWallpaper) {
        _trackStepCompleted(
          _stepFirstWallpaper,
          stepEnum: OnboardingV2Step.firstWallpaper,
          action: OnboardingStepActionValue.complete,
        );
      }
    } else if (state.step == OnboardingV2Step.firstWallpaper) {
      unawaited(
        analytics.track(
          OnboardingErrorShownEvent(
            stepId: _stepFirstWallpaper,
            errorType: event.errorCode ?? 'first_wallpaper_failed',
            isRetry: false,
          ),
        ),
      );
      if (state.linkWaiting) {
        emit(
          state.copyWith(
            wallpaperData: state.wallpaperData.copyWith(status: FirstWallpaperStatus.idle, errorCode: null),
          ),
        );
      }
      if (await _leaveForWaitingLink(emit)) return;
    }
    // The server refused this wall or could not be reached, so a retry fails the same way. Show one that ships with the
    // app instead.
    final starter = event.errorCode == FirstWallpaperService.originalUnavailable
        ? await _firstWallpaperService.starterWallpaper()
        : null;
    if (isClosed || attemptId != _wallpaperActionAttemptId) return;
    emit(
      state.copyWith(
        wallpaperData: state.wallpaperData.copyWith(
          wallpaper: starter ?? state.wallpaperData.wallpaper,
          status: event.success ? FirstWallpaperStatus.success : FirstWallpaperStatus.failure,
          errorCode: event.success ? null : event.errorCode,
          target: event.success ? event.target : null,
        ),
      ),
    );
    // A link can arrive while the starter wallpaper loads.
    if (!event.success) await _leaveForWaitingLink(emit);
  }

  Future<void> _onFirstWallpaperStepContinued(
    _FirstWallpaperStepContinued event,
    Emitter<OnboardingV2State> emit,
  ) async {
    if (_completionInFlight || _completionTracked) return;
    _wallpaperActionAttemptId++;
    if (state.step == OnboardingV2Step.firstWallpaper && state.wallpaperData.status != FirstWallpaperStatus.success) {
      _trackStepExited(
        _stepFirstWallpaper,
        stepEnum: OnboardingV2Step.firstWallpaper,
        action: OnboardingStepActionValue.skip,
      );
    }
    await _finishOnboarding(emit);
  }

  Future<void> _onCompletionRetried(_CompletionRetried event, Emitter<OnboardingV2State> emit) async {
    if (!state.completionFailed || state.actionStatus != ActionStatus.failure) return;
    await _finishOnboarding(emit);
  }

  Future<void> _finishOnboarding(Emitter<OnboardingV2State> emit, {Duration? writeWait}) async {
    if (_completionInFlight || _completionTracked) return;
    _completionInFlight = true;
    _prepareHome();
    final attemptId = ++_completionAttemptId;
    emit(
      state.copyWith(
        actionStatus: ActionStatus.inProgress,
        completionFailed: false,
        sessionInvalid: false,
        navRequest: null,
      ),
    );
    bool storedOnPhone = false;
    try {
      // The local flag goes first so a failed server write never traps the user in onboarding.
      try {
        await _settingsLocal.set(OnboardingV2Keys.onboardedNew, true);
        storedOnPhone = true;
        // With a wallpaper from onboarding, the paywall already had its turn.
        if (!_firstWallpaperPaywallShown && state.wallpaperData.status != FirstWallpaperStatus.success) {
          await FirstWallpaperPaywall.arm(_settingsLocal);
        }
      } catch (error, stackTrace) {
        logger.w(
          'Could not store the onboarding flag locally.',
          tag: 'OnboardingV2Bloc',
          error: error,
          stackTrace: stackTrace,
        );
      }
      final totalMs = _onboardingStopwatch?.elapsedMilliseconds ?? 0;
      final result = await _withinWriteWait(_completeOnboardingUseCase(const NoParams()), wait: writeWait);
      if (attemptId != _completionAttemptId || isClosed) return;
      result.fold(
        onSuccess: (_) {
          _trackCompleted(totalMs: totalMs);
          emit(
            state.copyWith(
              actionStatus: ActionStatus.success,
              completionFailed: false,
              navRequest: OnboardingV2NavRequest.completeOnboarding,
            ),
          );
        },
        onFailure: (failure) => _completionNotSaved(emit, failure, totalMs: totalMs, storedOnPhone: storedOnPhone),
      );
    } catch (error, stackTrace) {
      logger.w(
        'Onboarding completion threw unexpectedly.',
        tag: 'OnboardingV2Bloc',
        error: error,
        stackTrace: stackTrace,
      );
      if (attemptId != _completionAttemptId || isClosed) return;
      _completionNotSaved(
        emit,
        ServerFailure(error.toString()),
        totalMs: _onboardingStopwatch?.elapsedMilliseconds ?? 0,
        storedOnPhone: storedOnPhone,
      );
    } finally {
      if (attemptId == _completionAttemptId) _completionInFlight = false;
    }
  }

  /// A waiting link does not depend on the server when this phone stored that onboarding ended. Without a link, or when
  /// the person has to sign in again, the step offers a retry.
  void _completionNotSaved(
    Emitter<OnboardingV2State> emit,
    Failure failure, {
    required int totalMs,
    required bool storedOnPhone,
  }) {
    if (!state.linkWaiting || !storedOnPhone || _isSessionInvalid(failure)) {
      _emitSaveFailure(emit, failure, completionFailed: true);
      return;
    }
    // No failure state first: the shell would show its error while the link opens.
    logger.w('Onboarding ended without the server: ${failure.message}', tag: 'OnboardingV2Bloc');
    _trackCompleted(totalMs: totalMs);
    emit(
      state.copyWith(
        actionStatus: ActionStatus.success,
        completionFailed: false,
        navRequest: OnboardingV2NavRequest.completeOnboarding,
      ),
    );
  }

  // Firestore codes for a write to the user's own doc that a retry cannot fix.
  static const Set<String> _sessionInvalidCodes = <String>{'permission-denied', 'not-found', 'unauthenticated'};

  // A stored session can say loggedIn with no user id: every write then fails before it reaches Firestore.
  static bool _isSessionInvalid(Failure failure) =>
      _sessionInvalidCodes.contains(failure.code) || app_state.prismUser.id.isEmpty;

  void _emitSaveFailure(Emitter<OnboardingV2State> emit, Failure failure, {bool completionFailed = false}) {
    logger.w('Onboarding save failed: ${failure.message}', tag: 'OnboardingV2Bloc');
    unawaited(
      analytics.track(
        OnboardingErrorShownEvent(stepId: _stepId(state.step), errorType: analyticsErrorCode(failure), isRetry: false),
      ),
    );
    // ponytail: the follow batch also writes creator docs, so a deleted creator doc reads as an invalid session.
    emit(
      state.copyWith(
        actionStatus: ActionStatus.failure,
        sessionInvalid: _isSessionInvalid(failure),
        completionFailed: completionFailed,
        navRequest: null,
      ),
    );
  }

  void _trackCompleted({required int totalMs}) {
    _completionTracked = true;
    _finishStepDwell();
    unawaited(analytics.track(OnboardingV2CompletedEvent(didPurchase: false, totalElapsedMs: totalMs)));
  }

  void _onStepBack(_StepBack event, Emitter<OnboardingV2State> emit) {
    // A signed-in user never goes back to the sign-in step. A guest came from it, so back returns there.
    final int stepIndex = state.steps.indexOf(state.step);
    final OnboardingV2Step? prevStep = stepIndex <= 0
        ? null
        : state.steps
              .take(stepIndex)
              .where((step) => step == OnboardingV2Step.auth ? state.isGuest : !_isPassedOver(step))
              .lastOrNull;

    if (prevStep != null) {
      _trackStepExited(_stepId(state.step), stepEnum: state.step, action: OnboardingStepActionValue.back);
      // A save error belongs to the step that failed, not the one the user goes back to.
      final actionStatus = state.actionStatus == ActionStatus.failure || state.actionStatus == ActionStatus.inProgress
          ? ActionStatus.idle
          : state.actionStatus;
      _saveAttemptId++;
      _completionAttemptId++;
      _wallpaperActionAttemptId++;
      _completionInFlight = false;
      final bool nextGuest = state.isGuest && prevStep != OnboardingV2Step.auth;
      final wallpaperData = state.wallpaperData.status == FirstWallpaperStatus.loading
          ? state.wallpaperData.copyWith(status: FirstWallpaperStatus.idle, errorCode: null)
          : state.wallpaperData;
      emit(
        state.copyWith(
          step: prevStep,
          tasteQuizPlan: null,
          isGuest: nextGuest,
          actionStatus: actionStatus,
          wallpaperData: wallpaperData,
          sessionInvalid: false,
          completionFailed: false,
          navRequest: null,
        ),
      );
      _enterStep(prevStep, isGuest: nextGuest);
      return;
    }
    unawaited(
      analytics.track(
        OnboardingStepAbandonedEvent(
          stepId: _stepId(state.step),
          stepIndex: state.step.index,
          durationMs: _finishStepDwell(),
          reason: 'exit',
          isGuest: state.isGuest,
        ),
      ),
    );
    emit(state.copyWith(navRequest: OnboardingV2NavRequest.exitApp));
    emit(state.copyWith(navRequest: null));
  }

  Future<void> _onAiGenerationRequested(_AiGenerationRequested event, Emitter<OnboardingV2State> emit) async {
    if (state.aiData.status == AiGenerateStatus.loading) return;
    _aiStyleSelectionAttemptId++;
    emit(state.copyWith(aiData: state.aiData.copyWith(status: AiGenerateStatus.loading), navRequest: null));

    try {
      final record = await _aiRepository.generate(
        prompt: state.aiData.prompt,
        stylePreset: state.aiData.stylePreset,
        qualityTier: AiQualityTier.fast,
        targetSize: event.targetSize,
        chargeMode: AiChargeMode.freeTrial,
        coinsSpent: 0,
      );
      if (isClosed) return;
      final generatedPath = await _acquireGeneratedImage(record.imageUrl);
      if (!isClosed) {
        add(OnboardingV2Event.aiGenerationCompleted(imageUrl: generatedPath, thumbnailUrl: record.watermarkedImageUrl));
      }
    } catch (error, stackTrace) {
      if (error is AiGenerationApiException && error.isProviderFailure) {
        logger.w('AI onboarding generation failed: provider outage.', tag: 'OnboardingV2Bloc', error: error);
      } else {
        logger.e('AI onboarding generation failed.', tag: 'OnboardingV2Bloc', error: error, stackTrace: stackTrace);
      }
      if (!isClosed) {
        add(const OnboardingV2Event.aiGenerationCompleted(imageUrl: null, thumbnailUrl: null));
      }
    }
  }

  void _onAiGenerationCompleted(_AiGenerationCompleted event, Emitter<OnboardingV2State> emit) {
    final succeeded = event.imageUrl != null && event.imageUrl!.isNotEmpty;
    final updatedAiData = state.aiData.copyWith(
      status: succeeded ? AiGenerateStatus.success : AiGenerateStatus.failure,
      imageUrl: event.imageUrl,
      thumbnailUrl: event.thumbnailUrl,
    );

    if (succeeded) {
      // Pre-populate wallpaperData with the generated image so F4 displays it.
      final generatedVm = OnboardingWallpaperVm(
        fullUrl: event.imageUrl!,
        thumbnailUrl: event.thumbnailUrl ?? event.imageUrl!,
        sourceCategory: state.aiData.stylePreset.label,
        aiStyle: state.aiData.stylePreset,
      );
      emit(
        state.copyWith(
          aiData: updatedAiData,
          wallpaperData: OnboardingWallpaperData(wallpaper: generatedVm, status: FirstWallpaperStatus.idle),
        ),
      );
    } else {
      if (state.step == OnboardingV2Step.aiGenerate) {
        unawaited(
          analytics.track(
            const OnboardingErrorShownEvent(stepId: _stepAiGenerate, errorType: 'ai_generation_failed', isRetry: false),
          ),
        );
      }
      emit(state.copyWith(aiData: updatedAiData));
    }
  }

  Future<void> _onAiGenerationStepContinued(_AiGenerationStepContinued event, Emitter<OnboardingV2State> emit) async {
    if (state.step == OnboardingV2Step.firstWallpaper || _completionInFlight || _completionTracked) return;
    if (state.aiData.status == AiGenerateStatus.success) {
      _trackStepCompleted(_stepAiGenerate, stepEnum: OnboardingV2Step.aiGenerate);
    } else if (state.step == OnboardingV2Step.aiGenerate) {
      _trackStepExited(_stepAiGenerate, stepEnum: OnboardingV2Step.aiGenerate, action: OnboardingStepActionValue.skip);
    }
    await _goToStepAfter(OnboardingV2Step.aiGenerate, emit, ++_saveAttemptId);
  }

  /// A new style takes a prompt written for it. The trial runs once, so the style is fixed from the request on.
  Future<void> _onAiStyleSelected(_AiStyleSelected event, Emitter<OnboardingV2State> emit) async {
    bool locked() =>
        const <AiGenerateStatus>{AiGenerateStatus.loading, AiGenerateStatus.success}.contains(state.aiData.status);
    if (locked()) return;
    final int selectionAttemptId = ++_aiStyleSelectionAttemptId;
    unawaited(analytics.track(AiStylePickedEvent(style: event.style.apiValue, source: AiStylePickSource.onboarding)));
    if (event.style == state.aiData.stylePreset) return;
    final OnboardingAiData aiData = await _promptForStyle(event.style);
    if (locked() || selectionAttemptId != _aiStyleSelectionAttemptId) return;
    emit(state.copyWith(aiData: aiData, navRequest: null));
  }

  void _trackStepCompleted(
    String step, {
    OnboardingV2Step? stepEnum,
    OnboardingStepActionValue action = OnboardingStepActionValue.next,
  }) => unawaited(
    analytics.track(
      OnboardingStepCompletedEvent(
        step: step,
        stepIndex: stepEnum?.index,
        durationMs: _finishStepDwell(),
        action: action,
      ),
    ),
  );

  void _trackStepExited(
    String stepId, {
    required OnboardingV2Step stepEnum,
    required OnboardingStepActionValue action,
  }) => unawaited(
    analytics.track(
      OnboardingStepExitedEvent(
        stepId: stepId,
        stepIndex: stepEnum.index,
        action: action,
        durationMs: _finishStepDwell(),
      ),
    ),
  );

  /// Picks a style and prompt based on the user's selected interest categories.
  /// Falls back to a random style from the curated pool if no keyword matches.
  Future<OnboardingAiData> _promptForInterests(List<String> selectedInterests) async {
    bool locked() =>
        const <AiGenerateStatus>{AiGenerateStatus.loading, AiGenerateStatus.success}.contains(state.aiData.status);
    if (locked()) return state.aiData;
    AiStylePreset? matchedStyle;

    outer:
    for (final interest in selectedInterests) {
      final lower = interest.toLowerCase();
      for (final entry in OnboardingV2Config.aiInterestStyleMap.entries) {
        if (lower.contains(entry.key)) {
          matchedStyle = entry.value;
          break outer;
        }
      }
    }

    const styles = OnboardingV2Config.aiOnboardingStyles;
    final aiData = await _promptForStyle(matchedStyle ?? styles[_random.nextInt(styles.length)]);
    return locked() ? state.aiData : aiData;
  }

  Future<OnboardingAiData> _promptForStyle(AiStylePreset style) async {
    final AppLocalizations l10n = await _loadLocalizations();
    final prompts = OnboardingV2Config.aiOnboardingPrompts(l10n, style);
    final prompt = prompts.isNotEmpty
        ? prompts[_random.nextInt(prompts.length)]
        : OnboardingV2Config.aiOnboardingPromptFallback(l10n);
    return OnboardingAiData(prompt: prompt, stylePreset: style, status: AiGenerateStatus.idle);
  }
}
