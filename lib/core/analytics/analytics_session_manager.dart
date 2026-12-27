import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:flutter/widgets.dart';

/// Manages analytics session lifecycle, rotating session IDs after [idleTimeout] in background (matching Firebase
/// Analytics), active foreground duration, session engagement counters, bounce detection, and `app_session_start` /
/// `app_session_end` emission.
class AnalyticsSessionManager {
  AnalyticsSessionManager({
    AppAnalytics Function()? analytics,
    SettingsLocalDataSource? Function()? settings,
    String? Function()? currentScreenName,
    DateTime Function()? clock,
    String Function()? idGenerator,
    AppLifecycleState? Function()? lifecycleStateProvider,
    this.idleTimeout = defaultIdleTimeout,
    this.entrySourceWindow = defaultEntrySourceWindow,
    this.coldStartEmitTimeout = defaultColdStartEmitTimeout,
    this.rotatedStartEmitTimeout = defaultRotatedStartEmitTimeout,
  }) : _analytics = analytics ?? (() => AnalyticsRuntime.instance),
       _settings = settings ?? _defaultSettings,
       _currentScreenName = currentScreenName,
       _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? AnalyticsCorrelation.newId,
       _lifecycleStateProvider = lifecycleStateProvider ?? _defaultLifecycleState,
       _dwell = DwellTracker(clock: clock) {
    _currentSessionId = _idGenerator();
  }

  static const Duration defaultIdleTimeout = Duration(minutes: 30);
  static const Duration defaultEntrySourceWindow = Duration(seconds: 5);
  static const Duration defaultColdStartEmitTimeout = Duration(seconds: 6);
  static const Duration defaultRotatedStartEmitTimeout = Duration(seconds: 2);
  static const int bounceDurationThresholdMs = 10000;
  static const String sessionCountKey = 'analytics.session_count';
  static const String firstLaunchAtKey = 'analytics.first_launch_at';
  static const String lastSessionAtKey = 'analytics.last_session_at';

  static final AnalyticsSessionManager instance = AnalyticsSessionManager(
    currentScreenName: () => AnalyticsRouteObserver.activeScreenName,
  );

  static SettingsLocalDataSource? _defaultSettings() {
    if (!getIt.isRegistered<SettingsLocalDataSource>()) {
      return null;
    }
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    return settings.isOpen ? settings : null;
  }

  static AppLifecycleState? _defaultLifecycleState() {
    try {
      return WidgetsBinding.instance.lifecycleState;
    } catch (_) {
      return null;
    }
  }

  final AppAnalytics Function() _analytics;
  final SettingsLocalDataSource? Function() _settings;
  final String? Function()? _currentScreenName;
  final DateTime Function() _clock;
  final String Function() _idGenerator;
  final AppLifecycleState? Function() _lifecycleStateProvider;
  final Duration idleTimeout;
  final Duration entrySourceWindow;
  final Duration coldStartEmitTimeout;
  final Duration rotatedStartEmitTimeout;
  final DwellTracker _dwell;

  late String _currentSessionId;
  bool _attached = false;
  bool _prepared = false;
  bool _coldStartEmitted = false;
  bool _inBackground = false;
  DateTime? _pausedAt;
  DateTime? _firstLaunchAtUtc;
  DateTime? _previousSessionAt;
  int _sessionNumber = 0;
  int? _daysSinceLastSession;
  int _coldDaysSinceInstall = 0;
  int _endSequence = 0;
  int _lastEmittedDurationMs = 0;
  Timer? _coldStartTimer;
  void Function()? _pendingRotatedStart;
  Timer? _rotatedStartTimer;

  SessionEntrySourceValue? _pendingEntrySource;
  DateTime? _pendingEntrySourceAt;
  String? _lastScreenName;

  int _screensViewed = 0;
  int _wallpapersViewed = 0;
  int _wallpapersUsed = 0;
  int _searchesCount = 0;
  int _aiGenerationsCount = 0;
  bool _hadError = false;

  String get currentSessionId => _currentSessionId;

  int get sessionNumber => _sessionNumber;

  DateTime? get firstLaunchAtUtc => _firstLaunchAtUtc;

  int? get daysSinceLastSession => _daysSinceLastSession;

  /// When the user last left Prism before this session. Null in the first session.
  DateTime? get previousSessionAt => _previousSessionAt;

  bool get isInBackground => _inBackground;

  int get activeDurationMs => _dwell.elapsedMs;

  int get screensViewed => _screensViewed;

  int get wallpapersViewed => _wallpapersViewed;

  int get wallpapersUsed => _wallpapersUsed;

  int get searchesCount => _searchesCount;

  int get aiGenerationsCount => _aiGenerationsCount;

  bool get hadError => _hadError;

  String? get currentScreenName {
    final String? observed = _currentScreenName?.call()?.trim();
    if (observed != null && observed.isNotEmpty) {
      return observed;
    }
    return _lastScreenName;
  }

  /// Attaches event and screen-view listeners so session counters update automatically.
  void attach() {
    if (_attached) {
      return;
    }
    _attached = true;
    AnalyticsRuntime.trackListeners.add(onTracked);
    AnalyticsRouteObserver.screenViewListeners.add(recordScreenView);
  }

  void detach() {
    if (!_attached) {
      return;
    }
    _attached = false;
    _coldStartTimer?.cancel();
    _coldStartTimer = null;
    _emitPendingRotatedStart();
    AnalyticsRuntime.trackListeners.remove(onTracked);
    AnalyticsRouteObserver.screenViewListeners.remove(recordScreenView);
  }

  /// Records the launch or resume entry source when a cold session start is still pending or while the app is
  /// resuming from background. Ignored during steady-state foreground use so a push/deep-link tap never leaks into a
  /// later rotated session.
  void setEntrySource(SessionEntrySourceValue source) {
    final bool canApply = !_coldStartEmitted || _inBackground || _pendingRotatedStart != null;
    if (!canApply) {
      return;
    }
    _pendingEntrySource = source;
    _pendingEntrySourceAt = _clock().toUtc();
  }

  /// Prepares session state before the first frame (incrementing session number and starting the foreground clock if
  /// foregrounded) without emitting `app_session_start` yet so late-arriving deep links, share-ins, and launch pushes
  /// can stamp the true `entry_source`.
  ///
  /// Call [emitColdSessionStart] once launch intents finish resolving; a fallback timer of [coldStartEmitTimeout]
  /// guarantees emission even if [emitColdSessionStart] is never called.
  void prepareColdSession({bool scheduleFallbackEmit = true}) {
    if (_prepared) {
      return;
    }
    _prepared = true;
    _inBackground = false;
    _pausedAt = null;
    _endSequence = 0;
    _lastEmittedDurationMs = 0;

    final DateTime nowUtc = _clock().toUtc();
    final SettingsLocalDataSource? settings = _settings();

    final DateTime? previousSessionAt = _previousSessionAt = _readLastSessionAt(settings);
    final ({int sessionNumber, DateTime firstLaunchAt}) state = _readOrAdvanceSessionState(settings, nowUtc);
    _sessionNumber = state.sessionNumber;
    _firstLaunchAtUtc = state.firstLaunchAt;

    _coldDaysSinceInstall = math.max(0, nowUtc.difference(_firstLaunchAtUtc!).inDays);
    _daysSinceLastSession = previousSessionAt == null ? null : math.max(0, nowUtc.difference(previousSessionAt).inDays);

    _persistLastSessionAt(settings, nowUtc);
    _resetCounters();
    _startDwellIfForeground();

    if (scheduleFallbackEmit && coldStartEmitTimeout > Duration.zero) {
      _coldStartTimer?.cancel();
      _coldStartTimer = Timer(coldStartEmitTimeout, emitColdSessionStart);
    }
  }

  /// Emits `app_session_start` for the cold session once, using the resolved [entrySource] or any non-expired
  /// pending source set via [setEntrySource].
  void emitColdSessionStart({SessionEntrySourceValue? entrySource}) {
    if (!_prepared) {
      prepareColdSession(scheduleFallbackEmit: false);
    }
    if (_coldStartEmitted) {
      return;
    }
    _coldStartEmitted = true;
    _coldStartTimer?.cancel();
    _coldStartTimer = null;

    final SessionEntrySourceValue launchEntrySource = entrySource ?? _consumePendingEntrySource();
    unawaited(
      _analytics().track(
        AppSessionStartEvent(
          launchType: SessionLaunchTypeValue.cold,
          entrySource: launchEntrySource,
          sessionNumber: _sessionNumber,
          daysSinceInstall: _coldDaysSinceInstall,
          daysSinceLastSession: _daysSinceLastSession,
        ),
      ),
    );
  }

  /// Convenience helper that prepares and immediately emits `app_session_start`.
  void startColdSession({SessionEntrySourceValue? entrySource}) {
    prepareColdSession(scheduleFallbackEmit: false);
    emitColdSessionStart(entrySource: entrySource);
  }

  /// Handles foreground/background transitions, pausing foreground dwell, emitting `app_session_end` once per
  /// backgrounding (with monotonic `end_sequence` and per-segment `segment_duration_ms`), and rotating the session
  /// after [idleTimeout] in background.
  ///
  /// [resumeIntents] completes once the intents that arrived with a resume are read. A rotated `app_session_start`
  /// waits for it, up to [rotatedStartEmitTimeout], so a late share-in can still stamp `entry_source`.
  void onLifecycleChanged(AppLifecycleState state, {Future<void>? resumeIntents}) {
    switch (state) {
      case AppLifecycleState.inactive:
        _dwell.pause();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _dwell.pause();
        if (!_prepared || _inBackground) {
          return;
        }
        if (!_coldStartEmitted) {
          emitColdSessionStart();
        }
        _emitPendingRotatedStart();
        _inBackground = true;
        final DateTime nowUtc = _clock().toUtc();
        _pausedAt = nowUtc;
        _persistLastSessionAt(_settings(), nowUtc);

        final int durationMs = _dwell.elapsedMs;
        final int segmentDurationMs = math.max(0, durationMs - _lastEmittedDurationMs);
        _lastEmittedDurationMs = durationMs;
        _endSequence += 1;

        final bool isBounce =
            durationMs < bounceDurationThresholdMs &&
            _wallpapersUsed == 0 &&
            _wallpapersViewed == 0 &&
            _searchesCount == 0 &&
            _aiGenerationsCount == 0;
        final SessionExitReasonValue exitReason = state == AppLifecycleState.detached
            ? SessionExitReasonValue.detached
            : SessionExitReasonValue.background;

        // ProviderBackedAppAnalytics auto-flushes on `app_session_end`, avoiding a duplicate flush call.
        unawaited(
          _analytics().track(
            AppSessionEndEvent(
              durationMs: durationMs,
              segmentDurationMs: segmentDurationMs,
              endSequence: _endSequence,
              screensViewed: _screensViewed,
              wallpapersViewed: _wallpapersViewed,
              wallpapersUsed: _wallpapersUsed,
              searchesCount: _searchesCount,
              aiGenerationsCount: _aiGenerationsCount,
              hadError: _hadError,
              isBounce: isBounce,
              exitScreen: currentScreenName,
              exitReason: exitReason,
            ),
          ),
        );
      case AppLifecycleState.resumed:
        if (!_prepared) {
          return;
        }
        if (!_inBackground) {
          _dwell.resume();
          return;
        }
        _inBackground = false;
        final DateTime nowUtc = _clock().toUtc();
        final DateTime? pausedAt = _pausedAt;
        _pausedAt = null;
        if (pausedAt != null && nowUtc.difference(pausedAt) >= idleTimeout) {
          _rotateSession(nowUtc: nowUtc, previousSessionAt: pausedAt, resumeIntents: resumeIntents);
        } else {
          // Discard any short-background entry source so it cannot leak into a later rotation.
          _clearPendingEntrySource();
          if (!_dwell.isRunning && _dwell.elapsedMs == 0) {
            _dwell.start();
          } else {
            _dwell.resume();
          }
        }
    }
  }

  /// Records a normalized screen view for the active session and updates [currentScreenName].
  void recordScreenView(String screenName) {
    final String trimmed = screenName.trim();
    if (trimmed.isEmpty) {
      return;
    }
    _screensViewed += 1;
    _lastScreenName = trimmed;
    if (trimmed == 'wallpaper_detail_route' || trimmed == 'wallpaper_detail') {
      _wallpapersViewed += 1;
    }
  }

  @visibleForTesting
  void onTracked(AnalyticsEvent event) {
    switch (event) {
      case SetWallEvent(result: BinaryResultValue.success):
      case SetWallPairEvent(result: 'success'):
      case DownloadWallpaperEvent():
      case OnboardingV2FirstWallpaperActionEvent(result: BinaryResultValue.success):
        _wallpapersUsed += 1;
      case SearchSubmittedEvent():
        _searchesCount += 1;
      case AiGenerateStartedEvent():
        _aiGenerationsCount += 1;
      case AppErrorEvent():
        _hadError = true;
      default:
        break;
    }
  }

  void _rotateSession({
    required DateTime nowUtc,
    required DateTime previousSessionAt,
    required Future<void>? resumeIntents,
  }) {
    _currentSessionId = _idGenerator();
    _sessionNumber += 1;
    _previousSessionAt = previousSessionAt;
    _endSequence = 0;
    _lastEmittedDurationMs = 0;

    final SettingsLocalDataSource? settings = _settings();
    if (settings != null) {
      unawaited(settings.set(sessionCountKey, _sessionNumber).catchError((Object _) {}));
    }
    _persistLastSessionAt(settings, nowUtc);

    final DateTime firstLaunchAt = _firstLaunchAtUtc ?? nowUtc;
    final int daysSinceInstall = math.max(0, nowUtc.difference(firstLaunchAt).inDays);
    _daysSinceLastSession = math.max(0, nowUtc.difference(previousSessionAt).inDays);

    _resetCounters();
    // If a screen is already visible when returning after idle rotation, count it as the session's first screen.
    if (currentScreenName != null) {
      _screensViewed = 1;
    }
    _dwell.start();

    void emitStart() {
      unawaited(
        _analytics().track(
          AppSessionStartEvent(
            launchType: SessionLaunchTypeValue.resumeRotated,
            entrySource: _consumePendingEntrySource(),
            sessionNumber: _sessionNumber,
            daysSinceInstall: daysSinceInstall,
            daysSinceLastSession: _daysSinceLastSession,
          ),
        ),
      );
    }

    final DateTime? sourceAt = _pendingEntrySourceAt;
    if (sourceAt != null && nowUtc.difference(sourceAt) > entrySourceWindow) {
      _clearPendingEntrySource();
    }
    if (resumeIntents == null || _pendingEntrySource != null) {
      emitStart();
      return;
    }
    _pendingRotatedStart = emitStart;
    _rotatedStartTimer = Timer(rotatedStartEmitTimeout, _emitPendingRotatedStart);
    void resolved() {
      if (identical(_pendingRotatedStart, emitStart)) _emitPendingRotatedStart();
    }

    unawaited(resumeIntents.then((_) => resolved(), onError: (Object _) => resolved()));
  }

  void _emitPendingRotatedStart() {
    _rotatedStartTimer?.cancel();
    _rotatedStartTimer = null;
    final void Function()? emit = _pendingRotatedStart;
    _pendingRotatedStart = null;
    emit?.call();
  }

  void _startDwellIfForeground() {
    final AppLifecycleState? lifecycle = _lifecycleStateProvider();
    if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.detached) {
      _inBackground = true;
      _pausedAt = _clock().toUtc();
      _dwell.reset();
      return;
    }
    _dwell.start();
    if (lifecycle == AppLifecycleState.inactive) {
      _dwell.pause();
    }
  }

  SessionEntrySourceValue _consumePendingEntrySource() {
    final SessionEntrySourceValue? pending = _pendingEntrySource;
    final DateTime? recordedAt = _pendingEntrySourceAt;
    _clearPendingEntrySource();
    if (pending == null || recordedAt == null) {
      return SessionEntrySourceValue.launcher;
    }
    if (_clock().toUtc().difference(recordedAt) > entrySourceWindow) {
      return SessionEntrySourceValue.launcher;
    }
    return pending;
  }

  void _clearPendingEntrySource() {
    _pendingEntrySource = null;
    _pendingEntrySourceAt = null;
  }

  ({int sessionNumber, DateTime firstLaunchAt}) _readOrAdvanceSessionState(
    SettingsLocalDataSource? settings,
    DateTime nowUtc,
  ) {
    if (settings == null) {
      return (sessionNumber: 1, firstLaunchAt: nowUtc);
    }
    // Keep analytics session count separate from AppSessionTracker (process launches) while seeding from it on first
    // migration so existing users keep their historical count and install timestamp.
    final int existingAnalyticsCount = settings.get<int>(sessionCountKey, defaultValue: 0);
    final int baseCount = existingAnalyticsCount > 0
        ? existingAnalyticsCount
        : settings.get<int>(AppSessionTracker.sessionCountKey, defaultValue: 0);
    final int next = baseCount + 1;
    unawaited(settings.set(sessionCountKey, next).catchError((Object _) {}));

    final String rawFirstLaunch = settings.get<String>(firstLaunchAtKey, defaultValue: '');
    final String legacyFirstLaunch = rawFirstLaunch.isNotEmpty
        ? rawFirstLaunch
        : settings.get<String>(AppSessionTracker.firstLaunchKey, defaultValue: '');
    DateTime? firstLaunch = DateTime.tryParse(legacyFirstLaunch)?.toUtc();
    if (firstLaunch == null) {
      firstLaunch = nowUtc;
    }
    if (rawFirstLaunch.isEmpty) {
      unawaited(settings.set(firstLaunchAtKey, firstLaunch.toIso8601String()).catchError((Object _) {}));
    }
    return (sessionNumber: next, firstLaunchAt: firstLaunch);
  }

  DateTime? _readLastSessionAt(SettingsLocalDataSource? settings) {
    if (settings == null) {
      return null;
    }
    final String raw = settings.get<String>(lastSessionAtKey, defaultValue: '');
    if (raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw)?.toUtc();
  }

  void _persistLastSessionAt(SettingsLocalDataSource? settings, DateTime timestampUtc) {
    if (settings == null) {
      return;
    }
    unawaited(settings.set(lastSessionAtKey, timestampUtc.toIso8601String()).catchError((Object _) {}));
  }

  void _resetCounters() {
    _screensViewed = 0;
    _wallpapersViewed = 0;
    _wallpapersUsed = 0;
    _searchesCount = 0;
    _aiGenerationsCount = 0;
    _hadError = false;
  }
}
