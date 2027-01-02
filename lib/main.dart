import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/post_sign_in.dart' show retryInitialUsername;
import 'package:Prism/core/analytics/analytics_audience_sync.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/first_wallpaper_conversion.dart';
import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:Prism/core/analytics/providers/composite_analytics_provider.dart';
import 'package:Prism/core/analytics/providers/firebase_analytics_provider.dart';
import 'package:Prism/core/analytics/providers/mixpanel_analytics_provider.dart';
import 'package:Prism/core/analytics/providers/noop_analytics_provider.dart';
import 'package:Prism/core/auth/authenticated_user.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/debug/bloc_debug_observer.dart';
import 'package:Prism/core/debug/creator_stats_emulator.dart';
import 'package:Prism/core/debug/debug_flags.dart';
import 'package:Prism/core/debug/local_qa_adapters.dart';
import 'package:Prism/core/debug/local_qa_runtime.dart';
import 'package:Prism/core/debug/log_toast_overlay.dart';
import 'package:Prism/core/debug/perf_autodrive.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/monitoring/error_reporter.dart';
import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/core/monitoring/flutter_error_handler.dart';
import 'package:Prism/core/monitoring/monitoring_runtime.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/monitoring/sentry_config.dart';
import 'package:Prism/core/monitoring/sentry_user_scope.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/bootstrap/persistence_bootstrap.dart';
import 'package:Prism/core/persistence/data_sources/cache_maintenance_service.dart';
import 'package:Prism/core/persistence/data_sources/notifications_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_runtime.dart';
import 'package:Prism/core/platform/install_source.dart';
import 'package:Prism/core/platform/launch_night_mode.dart';
import 'package:Prism/core/platform/review_live_activity_sync.dart';
import 'package:Prism/core/platform/streak_widget_sync.dart';
import 'package:Prism/core/platform/system_color_schemes.dart';
import 'package:Prism/core/purchases/meta_attribution.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/auth_navigation_continuation.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_dispatcher.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/core/router/deep_link_startup_gate.dart';
import 'package:Prism/core/router/install_referrer_link.dart';
import 'package:Prism/core/router/launch_link_buffer.dart';
import 'package:Prism/core/router/not_found_page.dart';
import 'package:Prism/core/router/notification_route_mapper.dart';
import 'package:Prism/core/router/short_link_retry.dart';
import 'package:Prism/core/startup/app_launch_clock.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/startup/notification_channels.dart';
import 'package:Prism/core/startup/session_end_watcher.dart';
import 'package:Prism/core/startup/session_ended_navigation.dart';
import 'package:Prism/core/startup/session_ended_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/state/auth_runtime.dart';
import 'package:Prism/core/updates/ota_update_controller.dart';
import 'package:Prism/core/utils/edge_to_edge_overlay_style.dart';
import 'package:Prism/core/utils/orientation_policy.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/data/notifications/notification_tombstones.dart';
import 'package:Prism/data/notifications/notifications.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/features/ads/ads.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/ad_sdk.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/auto_rotate/views/widgets/auto_rotate_session_listener.dart';
import 'package:Prism/features/badges/domain/repositories/badge_repository.dart';
import 'package:Prism/features/category_feed/category_feed.dart';
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/features/day_night/biz/bloc/day_night_bloc.j.dart';
import 'package:Prism/features/day_night/views/widgets/day_night_session_listener.dart';
import 'package:Prism/features/favourite_walls/favourite_walls.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_quick_tile_listener.dart';
import 'package:Prism/features/folders/folders.dart';
import 'package:Prism/features/folders/views/widgets/folder_write_failure_listener.dart';
import 'package:Prism/features/hints/data/feature_hints.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/ios_shortcuts/views/widgets/shortcuts_favourites_listener.dart';
import 'package:Prism/features/ios_shortcuts/views/widgets/shortcuts_folders_listener.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/layout_prefs/views/layout_prefs_scope.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/quick_tiles/data/quick_tile_defaults.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/session.dart';
import 'package:Prism/features/session/views/widgets/shake_to_report_listener.dart';
import 'package:Prism/features/share_in/data/shared_inbox.dart';
import 'package:Prism/features/startup/services/resume_refresh_policy.dart';
import 'package:Prism/features/startup/startup.dart';
import 'package:Prism/features/theme_mode/data/theme_mode_migration.dart';
import 'package:Prism/features/theme_mode/domain/entities/theme_preferences.dart';
import 'package:Prism/features/theme_mode/domain/repositories/theme_repository.dart';
import 'package:Prism/features/theme_mode/theme_mode.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/views/widgets/wotd_quick_tile_listener.dart';
import 'package:Prism/firebase_options.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/local_notification.dart';
import 'package:Prism/notifications/notification_signals.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:Prism/theme/theme.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

late LocalNotification localNotification;
final LaunchLinkBuffer _launchLinks = LaunchLinkBuffer();
const double _sentryReplaySessionSampleRate = 0.0;
const double _sentryReplayOnErrorSampleRate = 0.0;
const double _sentryTracesSampleRate = 0.02;
const int _sentryMaxBreadcrumbs = 30;

@visibleForTesting
void configureSentryOptions(SentryFlutterOptions options, SentryConfig config) {
  options.dsn = config.dsn;
  options.environment = config.environment;
  if (config.release.isNotEmpty) {
    options.release = config.release;
  }
  if (config.dist.isNotEmpty) {
    options.dist = config.dist;
  }
  options.sendDefaultPii = false;
  options.tracesSampleRate = _sentryTracesSampleRate;
  options.reportPackages = false;
  options.maxBreadcrumbs = _sentryMaxBreadcrumbs;
  options.attachStacktrace = true;
  options.enableAutoNativeBreadcrumbs = true;
  options.enableAutoSessionTracking = false;
  options.replay.sessionSampleRate = _sentryReplaySessionSampleRate;
  options.replay.onErrorSampleRate = _sentryReplayOnErrorSampleRate;
  options.privacy.maskAllText = true;
  options.privacy.maskAllImages = true;
  // Sentry turns on debug in debug builds, and then the iOS hang tracker
  // symbolicates with every thread suspended and can deadlock the app on
  // launch (getsentry/sentry-cocoa#5609). Release builds keep it.
  options.enableAppHangTracking = !kDebugMode;
  applyNetworkNoiseFilters(options);
}

@visibleForTesting
Future<void> ensureAdsSdkInitialized({
  required bool isPremium,
  Future<bool> Function()? ensureConsent,
  Future<void> Function()? initializeAds,
}) async {
  if (isPremium) return;
  final bool canRequestAds = await (ensureConsent ?? AdConsent.instance.ensure)();
  if (canRequestAds) {
    unawaited((initializeAds ?? initializeMobileAds)());
  }
}

/// Post-first-paint delay before running eager UMP/MobileAds initialization so GMA never competes with home feed
/// first-paint on slow connections. Tapping a rewarded-ad CTA initializes on demand immediately.
@visibleForTesting
const Duration adsStartupDelay = Duration(seconds: 9);

/// Starts Google's consent form and the ads SDK. On a first run it waits for [onboardingFinished], so the form does not
/// cover onboarding. App Tracking Transparency keeps its own timing: docs/development/app-review-att.md.
@visibleForTesting
Future<void> startAdsAfterOnboarding({
  required bool onboarded,
  required Future<bool> Function() onboardingFinished,
  required Future<void> Function() startAds,
  Duration delay = Duration.zero,
  Future<bool> Function(Duration)? wait,
}) async {
  if (!onboarded && !await onboardingFinished()) return;
  if (delay > Duration.zero) {
    final bool proceed = wait != null ? await wait(delay) : await Future<bool>.delayed(delay, () => true);
    if (!proceed) return;
  }
  await startAds();
}

@visibleForTesting
bool shouldTriggerResumeThrottledTask({required DateTime lastRun, required DateTime now, required Duration throttle}) =>
    !now.isBefore(lastRun) && now.difference(lastRun) >= throttle;

@visibleForTesting
Future<void> runAppWithRuntimeVersion(Future<void> versionReady, Widget app) async {
  await versionReady;
  PerformanceProbe.mark('startup.run_app');
  if (!kReleaseMode) {
    PerformanceProbe.startFrameStats();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PerformanceProbe.mark('startup.first_frame');
    });
  }
  runApp(app);
}

@visibleForTesting
Future<void> prepareStartupSystemColors() async {
  final Future<void> systemColors = getIt<SystemColorSchemesSource>().refresh().then((_) {
    PerformanceProbe.mark('startup.system_colors_ready');
  });
  final themes = getIt<ThemeRepository>().readSync();
  if (themes.light.themeId == prismMaterialYouLightThemeId || themes.dark.themeId == prismMaterialYouDarkThemeId) {
    await systemColors;
  }
}

/// Top-level FCM background message handler.
/// Must be a top-level function annotated with @pragma('vm:entry-point').
/// Avoid any UI work here — only lightweight processing.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (CreatorStatsEmulator.enabled) return;
  // Firebase.initializeApp() is already called before main() is reached, but
  // in the background isolate we may need to re-initialise.  The guard inside
  // Firebase.initializeApp makes this safe to call multiple times.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final String route = message.data['route']?.toString() ?? '';
  logger.d('Background push received: $route', tag: 'Push');
}

int _to8BitChannel(double value) {
  final channel = (value * 255).round();
  if (channel < 0) return 0;
  if (channel > 255) return 255;
  return channel;
}

final RegExp _hexColorRegex = RegExp('0x[0-9a-fA-F]+');
final RegExp _intColorRegex = RegExp(r'^-?\d+$');
final RegExp _alphaColorRegex = RegExp(r'alpha:\s*([0-9]*\.?[0-9]+)');
final RegExp _redColorRegex = RegExp(r'red:\s*([0-9]*\.?[0-9]+)');
final RegExp _greenColorRegex = RegExp(r'green:\s*([0-9]*\.?[0-9]+)');
final RegExp _blueColorRegex = RegExp(r'blue:\s*([0-9]*\.?[0-9]+)');

/// Initializes `intl` date symbols for English and the active device locale only (instead of all ~200+ locales).
@visibleForTesting
Future<void> initializeStartupDateFormatting([List<Locale>? deviceLocales]) async {
  final List<Locale> preferred = deviceLocales ?? PlatformDispatcher.instance.locales;
  final Set<String> tags = <String>{'en'};
  if (preferred.isNotEmpty) {
    final Locale resolved = basicLocaleListResolution(preferred, AppLocalizations.supportedLocales);
    final String resolvedTag = resolved.toLanguageTag().replaceAll('-', '_');
    if (resolvedTag.isNotEmpty) tags.add(resolvedTag);
    if (resolved.languageCode.isNotEmpty) tags.add(resolved.languageCode);
    final Locale primary = preferred.first;
    final String primaryTag = primary.toLanguageTag().replaceAll('-', '_');
    if (primaryTag.isNotEmpty) tags.add(primaryTag);
  }
  await Future.wait(<Future<void>>[
    initializeDateFormatting('en'),
    for (final String tag in tags)
      if (tag != 'en') initializeDateFormatting(tag).catchError((Object _) {}),
  ]);
}

int _colorValueFromPrefs(dynamic rawValue, {required int fallback}) {
  if (rawValue == null) return fallback;

  if (rawValue is int) return rawValue;
  if (rawValue is Color) return rawValue.toARGB32();

  final raw = rawValue.toString().trim();

  final hexMatch = _hexColorRegex.firstMatch(raw);
  if (hexMatch != null) {
    return int.tryParse(hexMatch.group(0)!) ?? fallback;
  }

  if (_intColorRegex.hasMatch(raw)) {
    return int.tryParse(raw) ?? fallback;
  }

  final alpha = _alphaColorRegex.firstMatch(raw);
  final red = _redColorRegex.firstMatch(raw);
  final green = _greenColorRegex.firstMatch(raw);
  final blue = _blueColorRegex.firstMatch(raw);

  if (alpha != null && red != null && green != null && blue != null) {
    final a = _to8BitChannel(double.tryParse(alpha.group(1)!) ?? 1.0);
    final r = _to8BitChannel(double.tryParse(red.group(1)!) ?? 0.0);
    final g = _to8BitChannel(double.tryParse(green.group(1)!) ?? 0.0);
    final b = _to8BitChannel(double.tryParse(blue.group(1)!) ?? 0.0);
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  return fallback;
}

Future<void> main() async {
  AppLaunchClock.start();
  await runZonedGuarded<Future<void>>(
    () async {
      if (Env.localQa) {
        LocalQaRuntime.installNetworkPolicy();
        LocalQaWidgetsBinding();
      } else {
        WidgetsFlutterBinding.ensureInitialized();
      }
      if (defaultTargetPlatform == TargetPlatform.android) _launchLinks.install();
      PerformanceProbe.mark('startup.binding_ready');
      if (!kReleaseMode) {
        HttpsCallable.perfSink = (String name, int ms, bool ok) =>
            PerformanceProbe.emit(kind: 'callable', name: name, durationMs: ms, success: ok);
      }
      final Future<void> appVersionReady = app_state.initializeRuntimeAppVersion().catchError((Object e, StackTrace s) {
        logger.w(
          'Unable to read runtime app version; falling back to static constants.',
          tag: 'AppVersion',
          error: e,
          stackTrace: s,
        );
      });
      // Overlap intl date-symbol loading with Firebase init, persistence bootstrap, and Sentry init.
      final Future<void> dateFormattingReady = initializeStartupDateFormatting();
      if (kDebugMode) Bloc.observer = const BlocDebugObserver();
      localNotification = LocalNotification();

      PlatformDispatcher.instance.onError = (Object error, StackTrace stackTrace) {
        logger.e('Uncaught platform error', tag: 'PlatformError', error: error, stackTrace: stackTrace);
        unawaited(
          analytics.track(
            AppErrorEvent(
              errorSource: 'platform_dispatcher',
              errorType: analyticsErrorCode(error),
              screenName: AnalyticsRouteObserver.activeScreenName,
            ),
          ),
        );
        return true;
      };
      installFlutterFrameworkErrorHandler();

      const skipFirebaseInit = Env.skipFirebaseInit;
      final SentryConfig sentryConfig = _resolveSentryConfig();
      MonitoringRuntime.config = sentryConfig;

      // Start Firebase early so it can initialize while persistence and monitoring run.
      // StartupRepositoryImpl.bootstrap() also awaits this future before accessing Remote Config.
      if (CreatorStatsEmulator.enabled) {
        await CreatorStatsEmulator.connect();
        // Keep Remote Config, economy remote config and FCM gates closed. The
        // three emulated services are already connected before DI or runApp.
        FirebaseInit.setFuture(Future<bool>.value(false));
      } else if (Env.localQa) {
        // Await directly: failure must stop QA before DI or the real router starts.
        await LocalQaRuntime.initializeFirebase();
        FirebaseInit.setFuture(Future<bool>.value(true));
      } else if (!skipFirebaseInit) {
        FirebaseInit.setFuture(
          PerformanceProbe.measure(
            'startup',
            'firebase_init',
            () => Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform).then((_) => true),
          ).catchError((Object e, StackTrace s) {
            logger.w(
              'Firebase initialization failed; continuing without Firebase-backed startup features.',
              error: e,
              stackTrace: s,
            );
            return false;
          }),
        );
        // Register FCM as soon as Firebase is ready (no-op if init failed).
        unawaited(
          FirebaseInit.readyFuture.then((initialized) {
            if (initialized) {
              FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
            }
            unawaited(
              MonitoringRuntime.reporter.addBreadcrumb(
                message: 'Startup stage reached',
                category: 'app.startup.stage',
                data: <String, Object?>{'stage': 'firebase_init_completed', 'firebase_initialized': initialized},
              ),
            );
          }),
        );
      } else {
        FirebaseInit.setFuture(Future<bool>.value(false));
        logger.w('Skipping Firebase initialization for this run (SKIP_FIREBASE_INIT=true).');
      }

      // Only truly-blocking tasks remain on the critical path.
      await PerformanceProbe.measure(
        'startup',
        'persistence_and_monitoring',
        () => Future.wait(<Future<Object?>>[
          dateFormattingReady,
          if (Env.localQa) LocalQaRuntime.initializePersistence() else PersistenceBootstrap.initialize(),
          if (!Env.localQa) _initializeMonitoring(sentryConfig),
        ]),
      );

      // Defer MobileAds and Analytics to after first frame. Resolves firebaseInitialized
      // lazily once Firebase background init completes.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (CreatorStatsEmulator.enabled || Env.localQa) return;
        unawaited(AdConsent.instance.requestTracking());
        unawaited(PurchasesService.instance.configureEarly());
        unawaited(MetaAttribution.instance.start());
        unawaited(deleteUntrackedCacheFilesOnce(SettingsLocalDataSource(PersistenceRuntime.store)));
        unawaited(
          FirebaseInit.readyFuture.then(
            (firebaseInitialized) => _deferredStartup(firebaseInitialized: firebaseInitialized),
          ),
        );
      });

      await MonitoringRuntime.reporter.addBreadcrumb(
        message: 'Startup stage reached',
        category: 'app.startup.stage',
        data: <String, Object?>{'stage': 'persistence_initialized'},
      );
      DebugFlags.instance.loadFromStore();
      logger.d('Persistence initialized');

      // DI is not configured yet, so read the settings store directly.
      final settings = SettingsLocalDataSource(PersistenceRuntime.store);
      final String? migratedThemeMode = initialThemeModeToStore(
        storedMode: settings.get<Object?>('themeMode'),
        hasLegacyMarker: settings.get<Object?>('WHcategories') != null,
      );
      if (migratedThemeMode != null) await settings.set('themeMode', migratedThemeMode);
      final themeMode = settings.get<String>('themeMode', defaultValue: 'System');
      PrismHaptics.enabled = settings.get<bool>(PrismHaptics.settingsKey, defaultValue: true);
      final categories = settings.get<int>('WHcategories', defaultValue: 100);
      // App Store review: no sketchy content on iOS, regardless of the stored pref.
      final purity = defaultTargetPlatform == TargetPlatform.iOS
          ? 100
          : settings.get<int>('WHpurity', defaultValue: 100);

      // Accents saved by old builds are strings; rewrite them as ints so the theme repository can read them.
      await Future.wait(<Future<void>>[
        _setIfChanged(
          settings,
          'lightAccent',
          _colorValueFromPrefs(settings.get<Object?>('lightAccent'), fallback: prismDefaultAccentValue),
        ),
        _setIfChanged(
          settings,
          'darkAccent',
          _colorValueFromPrefs(settings.get<Object?>('darkAccent'), fallback: prismDefaultAccentValue),
        ),
        _setIfChanged(settings, 'optimisedWallpapers', settings.get<bool>('optimisedWallpapers', defaultValue: false)),
        _setIfChanged(settings, 'WHcategories', categories == 100 ? 100 : 110),
        _setIfChanged(settings, 'WHpurity', purity == 100 ? 100 : 110),
      ]);
      if (defaultTargetPlatform == TargetPlatform.android) {
        unawaited(QuickTileDefaults.mirrorWallhavenCategories(settings));
      }

      PerformanceProbe.mark('startup.before_di');
      if (CreatorStatsEmulator.enabled) await CreatorStatsEmulator.signIn();
      configureDependencies();
      // Before the first frame, so onboarding in this launch can't make a new install look existing, and no
      // wallpaper use is missed. Analytics buffers the event until its providers are set up.
      AnalyticsRuntime.sessionIdProvider = () => AnalyticsSessionManager.instance.currentSessionId;
      AnalyticsIdentitySync.onIdentityChanged = AnalyticsAudienceSync.instance.invalidate;
      FirstWallpaperConversion.instance
        ..markExistingInstall()
        ..attach();
      AnalyticsSessionManager.instance
        ..attach()
        ..prepareColdSession();
      AnalyticsAudienceSync.instance.attach();
      if (CreatorStatsEmulator.enabled) await CreatorStatsEmulator.installFirestore();
      if (Env.localQa) await LocalQaRuntime.installDependenciesAndSession();
      PerformanceProbe.mark('startup.di_ready');
      unawaited(appVersionReady.then((_) => getIt<OtaUpdateController>().recordLaunch()));
      // The session repository has loaded persisted identity; set private notification stores before runApp reads them.
      final persistedUser = app_state.prismUser;
      final notificationOwner = persistedUser.loggedIn && persistedUser.id.trim().isNotEmpty
          ? persistedUser.id
          : 'guest';
      getIt<NotificationsLocalDataSource>().setOwner(notificationOwner);
      getIt<NotificationTombstones>().setOwner(notificationOwner);
      getIt<PersonalizedFeedRepository>().warmCache();
      // A Material You theme needs the system colours for its first frame, or it opens on the fallback theme and then
      // recolours. Other themes do not wait: the channel answers only when the Android main thread is free (#533).
      await prepareStartupSystemColors();
      unawaited(
        Future.wait(<Future<void>>[
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
          applyAllowedOrientations(),
        ]).catchError((Object e, StackTrace s) {
          logger.w('Unable to apply system UI mode or orientations.', error: e, stackTrace: s);
          return <void>[];
        }),
      );
      final bool lightChrome =
          themeMode == 'Light' ||
          (themeMode == 'System' && PlatformDispatcher.instance.platformBrightness == Brightness.light);
      applyEdgeToEdgeOverlayStyle(statusBarIconBrightness: lightChrome ? Brightness.dark : Brightness.light);

      await runAppWithRuntimeVersion(
        Future<void>.value(),
        LogToastOverlay(
          child: BlocProvider<AutoRotateBloc>(
            create: (_) => getIt<AutoRotateBloc>(),
            child: RestartWidget(
              child: MultiBlocProvider(
                providers: [
                  BlocProvider<AdsBloc>(create: (_) => getIt<AdsBloc>()),
                  BlocProvider<CategoryFeedBloc>(create: (_) => getIt<CategoryFeedBloc>()),
                  BlocProvider<DayNightBloc>(create: (_) => getIt<DayNightBloc>()),
                  BlocProvider<FavouriteWallsBloc>(create: (_) => getIt<FavouriteWallsBloc>()),
                  BlocProvider<FoldersBloc>(create: (_) => getIt<FoldersBloc>()),
                  BlocProvider<SessionBloc>(create: (_) => getIt<SessionBloc>()..add(const SessionEvent.started())),
                  BlocProvider<StartupBloc>(create: (_) => getIt<StartupBloc>()..add(const StartupEvent.started())),
                  BlocProvider<ThemeBloc>(create: (_) => getIt<ThemeBloc>()..add(const ThemeEvent.started())),
                  BlocProvider<WotdBloc>(create: (_) => getIt<WotdBloc>()..add(const WotdEvent.started())),
                ],
                child: _MyApp(),
              ),
            ),
          ),
        ),
      );
    },
    (obj, stacktrace) {
      logger.e('Uncaught zone error', tag: 'ZoneError', error: obj, stackTrace: stacktrace);
      unawaited(
        analytics.track(
          AppErrorEvent(
            errorSource: 'zone',
            errorType: analyticsErrorCode(obj),
            screenName: AnalyticsRouteObserver.activeScreenName,
          ),
        ),
      );
    },
  );
}

Future<void> _setIfChanged(SettingsLocalDataSource settings, String key, Object value) {
  if (settings.get<Object?>(key) == value) return Future<void>.value();
  return settings.set(key, value);
}

Future<void> _deferredStartup({required bool firebaseInitialized}) async {
  await _configureAnalyticsRuntime(firebaseInitialized: firebaseInitialized);
}

SentryConfig _resolveSentryConfig() {
  const String fallbackEnvironment = kReleaseMode ? 'production' : 'staging';
  final String fallbackRelease = 'Prism@${app_state.currentAppVersion}+${app_state.currentAppVersionCode}';
  return SentryConfig.fromEnvironment(
    fallbackEnvironment: fallbackEnvironment,
    fallbackRelease: fallbackRelease,
    fallbackDist: app_state.currentAppVersionCode,
  );
}

Future<void> _initializeMonitoring(SentryConfig config) async {
  if (CreatorStatsEmulator.enabled || !config.enabled) {
    MonitoringRuntime.reset();
    return;
  }

  try {
    await SentryFlutter.init((options) => configureSentryOptions(options, config));
    MonitoringRuntime.reporter = const SentryErrorReporter();
    await MonitoringRuntime.reporter.addBreadcrumb(
      message: 'Sentry initialized',
      category: 'app.startup',
      data: <String, Object?>{
        'environment': config.environment,
        if (config.release.isNotEmpty) 'release': config.release,
        if (config.dist.isNotEmpty) 'dist': config.dist,
      },
    );
  } catch (error, stackTrace) {
    MonitoringRuntime.reset();
    logger.w(
      'Sentry initialization failed; continuing without remote error reporting.',
      tag: 'Sentry',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

Future<void> _configureAnalyticsRuntime({required bool firebaseInitialized}) async {
  final bool mixpanelEnabled = _isMixpanelEnabled();
  logger.i(
    'Analytics startup configuration resolved.',
    tag: 'Analytics',
    fields: <String, Object?>{
      'replay_backend': 'sentry',
      'sentry_replay_session_sample_rate': _sentryReplaySessionSampleRate,
      'sentry_replay_on_error_sample_rate': _sentryReplayOnErrorSampleRate,
      'mixpanel_enabled': mixpanelEnabled,
      'mixpanel_token_present': Env.normalize(Env.mixpanelToken).isNotEmpty,
    },
  );

  final List<AnalyticsProvider> providers = <AnalyticsProvider>[];

  final AnalyticsProvider? mixpanelProvider = await _buildMixpanelProvider(enabled: mixpanelEnabled);
  if (mixpanelProvider != null) {
    providers.add(mixpanelProvider);
  }

  if (firebaseInitialized) {
    providers.add(FirebaseAnalyticsProvider());
  }

  if (providers.isEmpty) {
    providers.add(const NoopAnalyticsProvider());
  }

  AnalyticsRuntime.instance = ProviderBackedAppAnalytics(
    provider: CompositeAnalyticsProvider(providers),
    sessionIdProvider: () => AnalyticsSessionManager.instance.currentSessionId,
  );
  // Starts listening for feature use, so a hint retires once its feature is used.
  FeatureHints.instance.attach();
}

Future<AnalyticsProvider?> _buildMixpanelProvider({required bool enabled}) async {
  if (!enabled) {
    logger.i(
      'Mixpanel analytics disabled by configuration.',
      tag: 'Analytics',
      fields: <String, Object?>{
        'mixpanel_enabled': Env.normalize(Env.mixpanelEnabled).toLowerCase(),
        'mixpanel_token_present': Env.normalize(Env.mixpanelToken).isNotEmpty,
      },
    );
    return null;
  }

  final String token = Env.normalize(Env.mixpanelToken);
  if (token.isEmpty) {
    logger.w('MIXPANEL_ENABLED is on but MIXPANEL_TOKEN is empty. Skipping Mixpanel provider.', tag: 'Analytics');
    return null;
  }

  try {
    return await MixpanelAnalyticsProvider.create(token: token);
  } catch (error, stackTrace) {
    logger.w(
      'Mixpanel initialization failed; continuing with available analytics providers.',
      tag: 'Analytics',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}

bool _isMixpanelEnabled() {
  final String rawValue = Env.normalize(Env.mixpanelEnabled).toLowerCase();
  if (rawValue.isEmpty || rawValue == 'auto') {
    return Env.normalize(Env.mixpanelToken).isNotEmpty;
  }

  return const <String>{'1', 'true', 'yes', 'on'}.contains(rawValue);
}

class _MyApp extends StatefulWidget {
  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends State<_MyApp> with WidgetsBindingObserver {
  late final AppRouter _appRouter;
  late final RouterConfig<UrlState> _routerConfig;
  late final OrientationPolicyObserver _orientationPolicyObserver;
  final AnalyticsIdentitySync _analyticsIdentitySync = AnalyticsIdentitySync();
  final DeepLinkParser _deepLinkParser = const DeepLinkParser();
  late final DeepLinkDispatcher _deepLinkDispatcher;
  final SharedInbox _sharedInbox = SharedInbox();
  late final AuthNavigationContinuation _authContinuation;
  final Map<String, (ShortCodeIntent, DeepLinkSourceValue)> _shortLinkRetries =
      <String, (ShortCodeIntent, DeepLinkSourceValue)>{};
  int _nextShortLinkRetry = 0;
  late final DeepLinkStartupGate _startupGate;
  late final ShortLinkRetryScheduler _shortLinkRetry;
  SessionEndWatcher? _sessionWatcher;
  bool _coinSyncInFlight = false;
  static const Duration _coinSyncCooldown = Duration(seconds: 30);
  DateTime? _lastCoinSyncAt;

  Future<bool> _restoreLoginStatus() async {
    if (Env.localQa) return LocalQaRuntime.validateSession();
    if (!await FirebaseInit.readyFuture) return app_state.prismUser.loggedIn;
    final bool value = await globalGoogleAuth.isSignedIn();
    final bool hadStoredPremium = app_state.prismUser.premium;
    bool userChanged = false;
    if (!value) {
      // Ensure stale profile data from previous sessions cannot make the app behave as logged in.
      final user = app_state.prismUser;
      userChanged =
          user.loggedIn ||
          user.premium ||
          user.subscriptionTier != 'free' ||
          user.id.isNotEmpty ||
          user.email.isNotEmpty ||
          user.username.isNotEmpty ||
          user.name.isNotEmpty ||
          user.bio.isNotEmpty ||
          user.profilePhoto != app_state.defaultProfilePhotoUrl ||
          (user.coverPhoto != null && user.coverPhoto!.isNotEmpty) ||
          user.followers.isNotEmpty ||
          user.following.isNotEmpty ||
          user.links.isNotEmpty;
      if (hadStoredPremium) await PurchasesService.instance.keepCheckingGuestEntitlement();
      if (userChanged) {
        user
          ..loggedIn = false
          ..premium = false
          ..subscriptionTier = 'free'
          ..id = ''
          ..email = ''
          ..username = ''
          ..name = ''
          ..bio = ''
          ..profilePhoto = app_state.defaultProfilePhotoUrl
          ..coverPhoto = ''
          ..followers = <String>[]
          ..following = <String>[]
          ..links = <String, String>{};
      }
      clearInAppNotificationSyncGateAll();
    } else if (!app_state.prismUser.loggedIn) {
      app_state.prismUser.loggedIn = true;
      userChanged = true;
    }
    StreakWidgetSync.start();
    if (value) {
      unawaited(ReviewLiveActivitySync.start());
      unawaited(StarterFollows.resume(app_state.prismUser.id));
      // Coins require auth, so coin sync only runs for signed-in users.
      unawaited(_syncCoinEconomy(sourceTag: 'startup_login_status'));
    }
    await Future.wait(<Future<void>>[
      _syncAnalyticsIdentityFromAppState(sourceTag: 'startup_login_status'),
      if (userChanged) app_state.persistPrismUser(),
      syncSentryUserScope(
        loggedIn: app_state.prismUser.loggedIn,
        id: app_state.prismUser.id,
        email: app_state.prismUser.email,
        username: app_state.prismUser.username,
      ),
    ]);
    // Defer anonymous guest RevenueCat network checks until paywall/restore/purchase tap unless the user is
    // signed in, or RevenueCat has not answered for a guest here yet or last answered Pro (iOS 5.1.1(v)).
    if (value || hadStoredPremium || PurchasesService.instance.guestEntitlementCheckDue()) {
      unawaited(
        PurchasesService.instance.checkAndPersistPremium().timeout(const Duration(seconds: 8)).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          logger.w('Premium check at startup failed.', tag: 'Startup', error: error, stackTrace: stackTrace);
          return app_state.prismUser.premium;
        }),
      );
    }
    return value;
  }

  Future<void> _syncAnalyticsIdentity({
    required bool loggedIn,
    required String userId,
    required String subscriptionTier,
    required bool isPremium,
    required String sourceTag,
  }) {
    return _analyticsIdentitySync.sync(
      loggedIn: loggedIn,
      userId: userId,
      subscriptionTier: subscriptionTier,
      isPremium: isPremium,
      sourceTag: sourceTag,
    );
  }

  void _onAnalyticsRuntimeChanged() {
    unawaited(_syncAnalyticsIdentityFromAppState(sourceTag: 'analytics_runtime_ready'));
  }

  Future<void> _syncAnalyticsIdentityFromAppState({required String sourceTag}) async {
    await _syncAnalyticsIdentity(
      loggedIn: app_state.prismUser.loggedIn,
      userId: app_state.prismUser.id,
      subscriptionTier: app_state.prismUser.subscriptionTier,
      isPremium: app_state.prismUser.premium,
      sourceTag: sourceTag,
    );
    await _syncAudienceFromAppState();
  }

  Future<void> _syncAnalyticsIdentityFromSession(SessionEntity session, {required String sourceTag}) async {
    await _syncAnalyticsIdentity(
      loggedIn: session.loggedIn,
      userId: session.userId,
      subscriptionTier: session.subscriptionTier,
      isPremium: session.premium,
      sourceTag: sourceTag,
    );
    if (!mounted) return;
    // The account can change during the await. The listener for the new session syncs that account.
    final SessionEntity current = context.read<SessionBloc>().state.session;
    if (current.loggedIn != session.loggedIn || current.userId != session.userId) return;
    await _syncAudienceFromAppState(
      loggedInOverride: current.loggedIn,
      userIdOverride: current.userId,
      isPremiumOverride: current.premium,
    );
  }

  Future<String?> _resolveInstallSource() async {
    if (kIsWeb) return 'web';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'app_store';
    if (defaultTargetPlatform != TargetPlatform.android) return 'other';
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      return info.installerStore == googlePlayInstaller ? 'google_play' : 'sideload';
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolvePushPermStatus() async {
    if (Env.localQa || CreatorStatsEmulator.enabled) return null;
    try {
      if (!await FirebaseInit.readyFuture) return null;
      final NotificationSettings settings = await FirebaseMessaging.instance.getNotificationSettings();
      return switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => 'granted',
        AuthorizationStatus.denied || AuthorizationStatus.deniedPermanently => 'denied',
        AuthorizationStatus.notDetermined => 'not_asked',
      };
    } catch (_) {
      return null;
    }
  }

  String _resolveTrialStatus() {
    if (PurchasesService.instance.activeTrial.value != null) {
      return 'active';
    }
    return app_state.prismUser.premium ? 'converted' : 'none';
  }

  String _resolveAuthProvider({required bool loggedIn}) {
    if (!loggedIn) return 'guest';
    if (!FirebaseInit.hasDefaultApp) return 'unknown';
    try {
      final List<UserInfo> providers = FirebaseAuth.instance.currentUser?.providerData ?? const <UserInfo>[];
      for (final UserInfo info in providers) {
        if (info.providerId == 'apple.com') return 'apple';
        if (info.providerId == 'google.com') return 'google';
      }
    } catch (_) {}
    return 'unknown';
  }

  String _resolveAppLocaleTag([List<Locale>? locales]) {
    final List<Locale> preferred = locales ?? PlatformDispatcher.instance.locales;
    if (preferred.isEmpty) return 'en';
    final Locale resolved = basicLocaleListResolution(preferred, AppLocalizations.supportedLocales);
    return resolved.toLanguageTag().replaceAll('-', '_');
  }

  Future<void> _syncAudienceFromAppState({
    bool? loggedInOverride,
    String? userIdOverride,
    bool? isPremiumOverride,
    List<Locale>? locales,
    bool includeInstallSource = false,
    bool includePushPermStatus = false,
  }) async {
    final String? installSource = includeInstallSource ? await _resolveInstallSource() : null;
    final String? pushPermStatus = includePushPermStatus ? await _resolvePushPermStatus() : null;

    // Read live state after awaits so an older call cannot overwrite a newer sign-in/sign-out transition.
    final bool loggedIn = loggedInOverride ?? app_state.prismUser.loggedIn;
    final String userId = userIdOverride ?? app_state.prismUser.id;
    final String ownerId = loggedIn && userId.trim().isNotEmpty ? userId.trim() : 'guest';
    final bool isPremium = isPremiumOverride ?? app_state.prismUser.premium;

    final DateTime? firstLaunchAt = AnalyticsSessionManager.instance.firstLaunchAtUtc;
    final int? daysSinceInstall = firstLaunchAt == null
        ? null
        : DateTime.now().toUtc().difference(firstLaunchAt).inDays.clamp(0, 100000);
    final int sessionNumber = AnalyticsSessionManager.instance.sessionNumber;
    final int? daysSinceLastSession = AnalyticsSessionManager.instance.daysSinceLastSession;

    String? topInterest;
    if (getIt.isRegistered<PersonalizedFeedRepository>()) {
      final List<String> terms = getIt<PersonalizedFeedRepository>().currentTasteProfile().topTerms(5);
      topInterest = AnalyticsAudienceSync.pickTopCatalogInterest(terms);
    }
    String? gridDensity;
    if (getIt.isRegistered<LayoutPrefsStore>()) {
      gridDensity = getIt<LayoutPrefsStore>().value.density.wireValue;
    }
    String? themeMode;
    bool? autoRotateEnabled;
    if (mounted) {
      themeMode = context.read<ThemeBloc>().state.mode.name;
      autoRotateEnabled = context.read<AutoRotateBloc>().state.config.enabled;
    }

    // Avoid sending zeroed startup/sign-in placeholders before the current user's economy finishes restoring.
    final bool economyAvailable = !loggedIn || CoinsService.instance.economyReadyUserId.value == ownerId;
    final int? streakDays = economyAvailable ? CoinsService.instance.streakNotifier.value.count : null;
    final int? coinBalance = economyAvailable ? CoinsService.instance.balanceNotifier.value : null;
    final String? rankId = economyAvailable ? CoinsService.instance.xpNotifier.value.rank.id : null;
    final bool knownPurchased =
        AnalyticsAudienceSync.instance.hasEverPurchasedFor(ownerId: ownerId) ||
        // A trial of the account that just signed out can still be active here, but the new owner is not premium.
        (isPremium &&
            (app_state.prismUser.subscriptionTier != 'free' || PurchasesService.instance.activeTrial.value != null));
    final bool? hasEverPurchased = knownPurchased ? true : null;
    final bool? isCreator = AnalyticsAudienceSync.instance.isCreatorFor(ownerId: ownerId) ? true : null;

    await AnalyticsAudienceSync.instance.sync(
      ownerId: ownerId,
      isPremium: isPremium,
      trialStatus: _resolveTrialStatus(),
      hasEverPurchased: hasEverPurchased,
      clearHasEverPurchasedWhenUnknown: true,
      firstLaunchAt: firstLaunchAt,
      installSource: installSource,
      daysSinceInstall: daysSinceInstall,
      daysSinceLastSession: daysSinceLastSession,
      authProvider: _resolveAuthProvider(loggedIn: loggedIn),
      appLocale: _resolveAppLocaleTag(locales),
      sessionCount: sessionNumber > 0 ? sessionNumber : null,
      streakDays: streakDays,
      rankId: rankId,
      coinBalance: coinBalance,
      isCreator: isCreator,
      clearIsCreatorWhenUnknown: true,
      followingCount: app_state.prismUser.following.length,
      followersCount: app_state.prismUser.followers.length,
      topInterest: topInterest,
      syncTopInterest: true,
      themeMode: themeMode,
      gridDensity: gridDensity,
      lowDataMode: LowDataMode.enabled.value,
      pushPermStatus: pushPermStatus,
      autoRotateEnabled: autoRotateEnabled,
    );
  }

  void _onLayoutPrefsChanged() {
    if (!getIt.isRegistered<LayoutPrefsStore>()) return;
    unawaited(AnalyticsAudienceSync.instance.sync(gridDensity: getIt<LayoutPrefsStore>().value.density.wireValue));
  }

  void _onLowDataModeChanged() {
    unawaited(AnalyticsAudienceSync.instance.sync(lowDataMode: LowDataMode.enabled.value));
  }

  void _onEconomyNotifierChanged() {
    final String currentUid = app_state.prismUser.id.trim();
    if (!app_state.prismUser.loggedIn ||
        currentUid.isEmpty ||
        CoinsService.instance.economyReadyUserId.value != currentUid) {
      return;
    }
    unawaited(_syncAudienceFromAppState());
  }

  void _onActiveTrialChanged() {
    unawaited(AnalyticsAudienceSync.instance.sync(trialStatus: _resolveTrialStatus()));
  }

  /// Minimum time between coin syncs triggered by app resume to reduce Firestore reads/writes.
  static const Duration _coinSyncResumeThrottle = Duration(minutes: 10);
  DateTime _lastCoinSyncResume = DateTime.now();

  /// Throttle getNotifs on resume to avoid repeated queries with 0 results.
  static const Duration _getNotifsResumeThrottle = Duration(minutes: 5);
  DateTime _lastGetNotifsResume = DateTime.now();
  static const Duration _wotdTopicsResumeThrottle = Duration(minutes: 15);
  DateTime? _lastWotdTopicsResume;
  Duration? _lastWotdTimeZoneOffset;
  DateTime? _lastWotdRefresh = DateTime.now();

  void _reloadInAppNotificationsFromCache() {
    if (!getIt.isRegistered<InAppNotificationsBloc>()) {
      return;
    }
    getIt<InAppNotificationsBloc>().add(const InAppNotificationsEvent.localReloadRequested());
  }

  Timer? _adsStartTimer;
  Completer<bool>? _adsDelayCompleter;

  Future<bool> _waitForAdsDelay(Duration delay) {
    _cancelAdsDelay();
    final Completer<bool> completer = Completer<bool>();
    _adsDelayCompleter = completer;
    _adsStartTimer = Timer(delay, () {
      _adsStartTimer = null;
      if (!completer.isCompleted) completer.complete(mounted);
    });
    return completer.future;
  }

  void _cancelAdsDelay() {
    _adsStartTimer?.cancel();
    _adsStartTimer = null;
    final Completer<bool>? completer = _adsDelayCompleter;
    _adsDelayCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete(false);
  }

  Future<void> _startAds({Duration delay = adsStartupDelay}) async {
    if (CreatorStatsEmulator.enabled || Env.localQa) return;
    await FirebaseInit.readyFuture;
    if (!mounted) return;
    await startAdsAfterOnboarding(
      onboarded: getIt<SettingsLocalDataSource>().get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false),
      onboardingFinished: _startupGate.whenReady,
      delay: delay,
      wait: _waitForAdsDelay,
      startAds: () => ensureAdsSdkInitialized(isPremium: app_state.prismUser.premium),
    );
  }

  Future<void> _syncCoinEconomy({required String sourceTag}) async {
    if (Env.localQa) return;
    if (_coinSyncInFlight) {
      return;
    }
    if (!app_state.prismUser.loggedIn || app_state.prismUser.id.trim().isEmpty) {
      return;
    }
    _coinSyncInFlight = true;
    try {
      final String? userId = await waitForAuthenticatedUserId();
      if (userId == null) return;
      final now = DateTime.now();
      if (_lastCoinSyncAt != null && now.difference(_lastCoinSyncAt!) < _coinSyncCooldown) return;
      unawaited(retryInitialUsername());
      await CoinsService.instance.bootstrapForCurrentUser();
      if (authenticatedUserId != userId) return;
      _lastCoinSyncAt = now;
      _lastCoinSyncResume = DateTime.now();
      // Skip redundant refreshBalance: bootstrap already reads usersv2 and applies balance locally.
      await CoinsService.instance.claimDailyLoginAndStreakIfEligible();
      await CoinsService.instance.processPendingReferralIfEligible();
      await getIt<BadgeRepository>().check();
      _lastCoinSyncResume = DateTime.now();
    } catch (error, stackTrace) {
      CoinsService.instance.logCoinError(sourceTag: 'coins.main.$sourceTag', error: error, stackTrace: stackTrace);
    } finally {
      _coinSyncInFlight = false;
    }
  }

  Future<void> _configureDisplayMode() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } on MissingPluginException catch (e, st) {
      logger.w('Display mode plugin unavailable on this platform/build.', error: e, stackTrace: st);
    } catch (e, st) {
      logger.w('Failed to set high refresh rate.', error: e, stackTrace: st);
    }
  }

  Future<void> _configureLocalNotificationChannels() async {
    try {
      final (AppLocalizations messages, _) = await (
        loadDeviceAppLocalizations(),
        app_state.runtimeAppVersionReady,
      ).wait;
      await createNotificationChannels(
        localNotification.flutterLocalNotificationsPlugin,
        messages,
        settings: getIt<SettingsLocalDataSource>(),
        appVersion: app_state.currentAppVersion,
      );
    } catch (e, st) {
      logger.w('Failed to configure local notification channels.', error: e, stackTrace: st);
    }
  }

  Future<DeepLink> _routerDeepLinkBuilder(PlatformDeepLink platformDeepLink) async {
    if (platformDeepLink.initial) {
      if (!_launchLinks.claimInitialLink(platformDeepLink.uri)) return DeepLink.defaultPath;
    } else {
      _launchLinks.markLinkReceived();
    }
    if (defaultTargetPlatform == TargetPlatform.iOS && _isShareIn(platformDeepLink.uri)) {
      AnalyticsSessionManager.instance.setEntrySource(SessionEntrySourceValue.shareIn);
      unawaited(_openPendingShare(arriving: platformDeepLink.uri));
      if (!_sharedInbox.claimLink(platformDeepLink.uri)) {
        return platformDeepLink.initial ? DeepLink.defaultPath : DeepLink.none;
      }
    } else {
      AnalyticsSessionManager.instance.setEntrySource(_entrySourceOf(platformDeepLink.uri));
    }
    unawaited(_deepLinkDispatcher.openUri(platformDeepLink.uri, source: DeepLinkSourceValue.appLinks));
    return platformDeepLink.initial ? DeepLink.defaultPath : DeepLink.none;
  }

  static bool _isShareIn(Uri uri) => SharedInbox.isShareLink(uri);

  /// Android opens a share as a link too, so the link decides, not the platform.
  static SessionEntrySourceValue _entrySourceOf(Uri uri) =>
      _isShareIn(uri) ? SessionEntrySourceValue.shareIn : SessionEntrySourceValue.deepLink;

  /// Opens the share the iOS Share Extension left in the App Group. The system can drop the URL it hands over while
  /// Prism starts, so Prism also takes the share itself at start, on resume and when a share URL arrives.
  Future<void> _openPendingShare({Uri? arriving}) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final Uri? link = await _sharedInbox.takePendingLink(arriving: arriving);
      if (link != null && mounted && _sharedInbox.claimLink(link)) {
        AnalyticsSessionManager.instance.setEntrySource(SessionEntrySourceValue.shareIn);
        unawaited(_deepLinkDispatcher.openUri(link, source: DeepLinkSourceValue.appLinks));
      }
    } catch (error) {
      logger.w('Pending share link unavailable (${error.runtimeType}).');
    }
  }

  Future<void> _handleSessionEnded() async {
    try {
      await handleSessionEndedNavigation(
        router: _appRouter,
        signOut: globalGoogleAuth.signOutGoogle,
        isMounted: () => mounted,
        showSessionEndedPrompt: () async {
          final BuildContext? context = _appRouter.navigatorKey.currentContext;
          if (context == null || !context.mounted) return;
          await showSessionEndedSheet(context, onSignedIn: () => RestartWidget.restartApp(context));
        },
      );
    } catch (error, stackTrace) {
      logger.w('Session ended handling failed.', tag: 'Session', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _watchSession() async {
    if (!await FirebaseInit.readyFuture || !mounted) return;
    _sessionWatcher = SessionEndWatcher(
      idTokenChanges: FirebaseAuth.instance.idTokenChanges(),
      isLoggedIn: () => app_state.prismUser.loggedIn,
      onSessionEnded: _handleSessionEnded,
    )..start();
  }

  Future<void> _handlePushTap(Map<String, dynamic> data) async {
    AnalyticsSessionManager.instance.setEntrySource(SessionEntrySourceValue.push);
    await _deepLinkDispatcher.openPush(data);
  }

  Future<void> _listenForPushMessages() async {
    if (Env.localQa) return;
    // Wait for Firebase to be ready before touching any Firebase APIs.
    final bool firebaseReady = await FirebaseInit.readyFuture;
    if (!firebaseReady) return;

    // Foreground messages and taps on background pushes. It calls the callbacks set in initState.
    localNotification.listenForPushMessages(localizations: loadDeviceAppLocalizations);

    // Launched from terminated state by tapping a notification.
    await localNotification.routeInitialMessage();
  }

  @override
  void initState() {
    super.initState();
    DailyMomentPresentationGate.instance.launchIntentsReady = false;
    WidgetsBinding.instance.addObserver(this);
    _orientationPolicyObserver = OrientationPolicyObserver();
    unawaited(_orientationPolicyObserver.start());
    AnalyticsRouteObserver.sharedTracker.reset();
    _appRouter = AppRouter();
    _routerConfig = _appRouter.config(
      deepLinkTransformer: (uri) async => transformAndRecordIncomingDeepLink(_deepLinkParser, uri),
      deepLinkBuilder: _routerDeepLinkBuilder,
      navigatorObservers: () => [
        ...AnalyticsRuntime.buildNavigatorObservers(),
        if (MonitoringRuntime.reporter.isEnabled)
          SentryNavigatorObserver(enableAutoTransactions: false, ignoreRoutes: <String>['/']),
      ],
    );
    if (!kReleaseMode && Env.perfAutodrive) PerfAutodrive.start(_appRouter);
    _authContinuation = AuthNavigationContinuation.of(_appRouter);
    _startupGate = DeepLinkStartupGate(router: _appRouter);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_startAds()));
    _deepLinkDispatcher = DeepLinkDispatcher(
      router: _appRouter,
      whenReady: _startupGate.whenReady,
      whenBootstrapped: _startupGate.whenBootstrapped,
      onRetryNeeded: (action, source) {
        final String ticket = '${_nextShortLinkRetry++}';
        _shortLinkRetries[ticket] = (action, source);
        _shortLinkRetry.schedule(ticket);
      },
    );
    _launchLinks.drain((Uri link) {
      AnalyticsSessionManager.instance.setEntrySource(_entrySourceOf(link));
      unawaited(_deepLinkDispatcher.openUri(link, source: DeepLinkSourceValue.appLinks));
    });
    unawaited(
      openInstallReferrerLink(
        settings: getIt<SettingsLocalDataSource>(),
        dispatcher: _deepLinkDispatcher,
        hasLaunchLink: () =>
            _launchLinks.hasLaunchLink(defaultRouteName: WidgetsBinding.instance.platformDispatcher.defaultRouteName),
      ),
    );
    _shortLinkRetry = ShortLinkRetryScheduler(
      onlineChanges: () => getIt<ConnectivityService>().onConnectionChange,
      hasConnection: () => getIt<ConnectivityService>().hasConnection(),
      retry: (String ticket) {
        final request = _shortLinkRetries.remove(ticket);
        if (request == null) return;
        unawaited(
          _deepLinkDispatcher
              .openAction(request.$1, source: request.$2, isRetry: true)
              .then(
                (result) => recordInstallReferrerRetry(
                  settings: getIt<SettingsLocalDataSource>(),
                  source: request.$2,
                  result: result,
                ),
              ),
        );
      },
    );
    NotificationRouteMapper.onMeasuredTap = NotificationSignals.instance.onTap;
    localNotification
      ..onPushTap = _handlePushTap
      ..onPushReceived = () =>
          unawaited(syncInAppNotificationsFromRemote(fromPush: true).then((_) => _reloadInAppNotificationsFromCache()));
    toasts.overlayResolver = () => _appRouter.navigatorKey.currentState?.overlay;
    PaywallOrchestrator.instance.navigatorContext = () => _appRouter.navigatorKey.currentContext;
    AnalyticsRuntime.changes.addListener(_onAnalyticsRuntimeChanged);
    if (getIt.isRegistered<LayoutPrefsStore>()) {
      getIt<LayoutPrefsStore>().addListener(_onLayoutPrefsChanged);
    }
    LowDataMode.enabled.addListener(_onLowDataModeChanged);
    CoinsService.instance.startDayBoundaryWatch();
    CoinsService.instance.economyReadyUserId.addListener(_onEconomyNotifierChanged);
    CoinsService.instance.balanceNotifier.addListener(_onEconomyNotifierChanged);
    CoinsService.instance.streakNotifier.addListener(_onEconomyNotifierChanged);
    CoinsService.instance.xpNotifier.addListener(_onEconomyNotifierChanged);
    PurchasesService.instance.activeTrial.addListener(_onActiveTrialChanged);
    unawaited(_syncAudienceFromAppState(includeInstallSource: true, includePushPermStatus: true));
    unawaited(_configureDisplayMode());
    unawaited(_configureLocalNotificationChannels());
    unawaited(SharedInbox().sweep().catchError((Object _) => 0));
    unawaited(_openPendingShare());
    unawaited(
      CoinsService.instance.restoreLocalEconomyForCurrentUser().catchError((Object error, StackTrace stackTrace) {
        CoinsService.instance.logCoinError(sourceTag: 'coins.main.local_restore', error: error, stackTrace: stackTrace);
      }),
    );
    unawaited(
      _restoreLoginStatus().catchError((Object error, StackTrace stackTrace) {
        logger.w('Restoring the login status failed.', tag: 'Startup', error: error, stackTrace: stackTrace);
        return false;
      }),
    );
    unawaited(
      Future.wait<void>(<Future<void>>[
        if (!CreatorStatsEmulator.enabled)
          localNotification.fetchNotificationData().catchError((Object error, StackTrace stackTrace) {
            logger.w('Reading the launch notification failed.', tag: 'Push', error: error, stackTrace: stackTrace);
          }),
        _listenForPushMessages().catchError((Object error, StackTrace stackTrace) {
          logger.w('Reading the launch push failed.', tag: 'Push', error: error, stackTrace: stackTrace);
        }),
      ]).whenComplete(() {
        // Run in post-frame callback so `routeInitialMessage`'s earlier post-frame callback calls `onPushTap` ->
        // `setEntrySource(push)` before `app_session_start` is emitted.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          AnalyticsSessionManager.instance.emitColdSessionStart();
          if (mounted) DailyMomentPresentationGate.instance.launchIntentsReady = true;
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }),
    );
    unawaited(_watchSession());
    unawaited(NotificationSignals.instance.onResumed());
    unawaited(syncLaunchNightMode(context.read<ThemeBloc>().state.mode));
  }

  Future<void> _refreshWotdTopics() async {
    if (Env.localQa) return;
    try {
      if (!await FirebaseInit.readyFuture) return;
      await refreshWotdTopics(FirebaseMessaging.instance, getIt<SettingsLocalDataSource>());
    } catch (error, stackTrace) {
      logger.w('Wall of the Day topic refresh failed.', tag: 'Push', error: error, stackTrace: stackTrace);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    FieldDiagnostics.onLifecycle(state);
    final bool readsShareInbox = state == AppLifecycleState.resumed && defaultTargetPlatform == TargetPlatform.iOS;
    AnalyticsSessionManager.instance.onLifecycleChanged(
      state,
      resumeIntents: readsShareInbox ? _openPendingShare() : null,
    );
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncAudienceFromAppState(includePushPermStatus: true));
      final now = DateTime.now();
      // The app can stay alive across days, so pick up a new Wall of the Day.
      if (shouldRefreshWotdOnResume(lastRefresh: _lastWotdRefresh, now: now)) {
        _lastWotdRefresh = now;
        context.read<WotdBloc>().add(const WotdEvent.started());
      }
      final Duration currentOffset = now.timeZoneOffset;
      if (_lastWotdTopicsResume == null ||
          _lastWotdTimeZoneOffset != currentOffset ||
          now.difference(_lastWotdTopicsResume!) >= _wotdTopicsResumeThrottle) {
        _lastWotdTopicsResume = now;
        _lastWotdTimeZoneOffset = currentOffset;
        unawaited(_refreshWotdTopics());
      }
      final ThemeState currentTheme = context.read<ThemeBloc>().state;
      if (currentTheme.light.themeId == prismMaterialYouLightThemeId ||
          currentTheme.dark.themeId == prismMaterialYouDarkThemeId) {
        unawaited(getIt<SystemColorSchemesSource>().refresh());
      }
      unawaited(NotificationSignals.instance.onResumed());
      unawaited(_shortLinkRetry.onResumed());
      if (!CreatorStatsEmulator.enabled && !Env.localQa) unawaited(MetaAttribution.instance.onResumed());
      if (shouldTriggerResumeThrottledTask(lastRun: _lastCoinSyncResume, now: now, throttle: _coinSyncResumeThrottle)) {
        _lastCoinSyncResume = now;
        unawaited(_syncCoinEconomy(sourceTag: 'app_resumed'));
      }
      if (shouldTriggerResumeThrottledTask(
        lastRun: _lastGetNotifsResume,
        now: now,
        throttle: _getNotifsResumeThrottle,
      )) {
        _lastGetNotifsResume = now;
        unawaited(syncInAppNotificationsFromRemote().then((_) => _reloadInAppNotificationsFromCache()));
      }
      return;
    }
    if (state == AppLifecycleState.paused) {
      // AnalyticsSessionManager already emits `app_session_end` above, which auto-flushes analytics.
      MetaAttribution.instance.onPaused();
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    super.didChangeLocales(locales);
    unawaited(initializeStartupDateFormatting(locales));
    unawaited(AnalyticsAudienceSync.instance.sync(appLocale: _resolveAppLocaleTag(locales)));
  }

  @override
  void dispose() {
    AnalyticsRuntime.changes.removeListener(_onAnalyticsRuntimeChanged);
    if (getIt.isRegistered<LayoutPrefsStore>()) {
      getIt<LayoutPrefsStore>().removeListener(_onLayoutPrefsChanged);
    }
    LowDataMode.enabled.removeListener(_onLowDataModeChanged);
    CoinsService.instance.stopDayBoundaryWatch();
    CoinsService.instance.economyReadyUserId.removeListener(_onEconomyNotifierChanged);
    CoinsService.instance.balanceNotifier.removeListener(_onEconomyNotifierChanged);
    CoinsService.instance.streakNotifier.removeListener(_onEconomyNotifierChanged);
    CoinsService.instance.xpNotifier.removeListener(_onEconomyNotifierChanged);
    PurchasesService.instance.activeTrial.removeListener(_onActiveTrialChanged);
    _deepLinkDispatcher.dispose();
    _authContinuation.dispose();
    _startupGate.dispose();
    _shortLinkRetry.dispose();
    _sessionWatcher?.dispose();
    _cancelAdsDelay();
    unawaited(analytics.flush());
    _orientationPolicyObserver.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<SessionBloc, SessionState>(
          listenWhen: (previous, current) =>
              previous.session.userId != current.session.userId ||
              previous.session.loggedIn != current.session.loggedIn ||
              previous.session.subscriptionTier != current.session.subscriptionTier ||
              previous.session.premium != current.session.premium,
          listener: (context, state) {
            unawaited(_syncAnalyticsIdentityFromSession(state.session, sourceTag: 'session_bloc'));
          },
        ),
        BlocListener<SessionBloc, SessionState>(
          listenWhen: (previous, current) => previous.session.premium && !current.session.premium,
          // Pro can lapse in the middle of onboarding, so this waits like a normal start.
          listener: (context, state) => unawaited(_startAds(delay: Duration.zero)),
        ),
        BlocListener<SessionBloc, SessionState>(
          listenWhen: (previous, current) =>
              previous.session.loggedIn &&
              (!current.session.loggedIn || previous.session.userId != current.session.userId),
          listener: (context, state) {
            _authContinuation.cancel();
            _deepLinkDispatcher.cancel();
            _shortLinkRetry.dispose();
            _shortLinkRetries.clear();
          },
        ),
        BlocListener<SessionBloc, SessionState>(
          listenWhen: (previous, current) =>
              previous.session.userId != current.session.userId ||
              previous.session.loggedIn != current.session.loggedIn,
          listener: (context, state) {
            final ownerId = state.session.loggedIn && state.session.userId.trim().isNotEmpty
                ? state.session.userId
                : 'guest';
            getIt<NotificationsLocalDataSource>().setOwner(ownerId);
            context.read<FoldersBloc>().add(const FoldersEvent.cleared());
            if (ownerId == 'guest') {
              context.read<FavouriteWallsBloc>().add(const FavouriteWallsEvent.started(userId: ''));
            }
            // The iOS Shortcuts folder snapshot syncs only from a loaded folder list, so load it on sign-in there.
            if (ownerId != 'guest' && defaultTargetPlatform == TargetPlatform.iOS) {
              context.read<FoldersBloc>().add(FoldersEvent.started(userId: state.session.userId));
            }
            getIt<NotificationTombstones>().setOwner(ownerId);
            clearInAppNotificationSyncGateAll();
            if (getIt.isRegistered<InAppNotificationsBloc>()) {
              getIt<InAppNotificationsBloc>().add(const InAppNotificationsEvent.localReloadRequested());
            }
          },
        ),
        BlocListener<ThemeBloc, ThemeState>(
          listenWhen: (previous, current) => previous.mode != current.mode,
          listener: (context, state) {
            unawaited(syncLaunchNightMode(state.mode));
            unawaited(AnalyticsAudienceSync.instance.sync(themeMode: state.mode.name));
          },
        ),
        BlocListener<AutoRotateBloc, AutoRotateState>(
          listenWhen: (previous, current) => previous.config.enabled != current.config.enabled,
          listener: (context, state) {
            unawaited(AnalyticsAudienceSync.instance.sync(autoRotateEnabled: state.config.enabled));
          },
        ),
        BlocListener<StartupBloc, StartupState>(
          listenWhen: (previous, current) =>
              previous.status != current.status || previous.isObsoleteVersion != current.isObsoleteVersion,
          listener: (context, state) {
            if (state.status != LoadStatus.success || state.isObsoleteVersion) {
              return;
            }
            _startupGate.markBootstrapCompleted();
            _authContinuation.markBootstrapCompleted();
          },
        ),
      ],
      child: WotdQuickTileListener(
        child: ShortcutsFavouritesListener(
          child: ShortcutsFoldersListener(
            child: FavouriteQuickTileListener(
              child: ListenableBuilder(
                listenable: DebugFlags.instance,
                builder: (context, _) {
                  // Subscribe only to visual theme fields so status/actionStatus/failure updates never rebuild
                  // the root MaterialApp.
                  context.select<
                    ThemeBloc,
                    ({ThemeSelection light, ThemeSelection dark, ThemeMode mode, SystemColorSchemes? system})
                  >(
                    (bloc) => (
                      light: bloc.state.light,
                      dark: bloc.state.dark,
                      mode: bloc.state.mode,
                      system: bloc.state.system,
                    ),
                  );
                  final ThemeState themeState = context.read<ThemeBloc>().state;
                  return MaterialApp.router(
                    debugShowCheckedModeBanner: false,
                    localizationsDelegates: AppLocalizations.localizationsDelegates,
                    supportedLocales: AppLocalizations.supportedLocales,
                    builder: (context, child) {
                      app_state.notchSize = MediaQuery.paddingOf(context).top;
                      final ThemeData theme = Theme.of(context);
                      return Theme(
                        data: theme.copyWith(snackBarTheme: prismSnackBarThemeFor(context, theme.snackBarTheme)),
                        // This builder is under MaterialApp's Localizations. The auto-rotate toasts read those messages,
                        // so the listener cannot sit above _MyApp.
                        child: LayoutPrefsScope(
                          prefs: getIt<LayoutPrefsStore>(),
                          child: AutoRotateSessionListener(
                            child: DayNightSessionListener(
                              child: FolderWriteFailureListener(
                                child: ShakeToReportListener(
                                  navigatorKey: _appRouter.navigatorKey,
                                  child: ObsoleteVersionGate(
                                    router: _appRouter,
                                    child: child ?? const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    routerConfig: _routerConfig,
                    showPerformanceOverlay: DebugFlags.instance.showPerformanceOverlay,
                    showSemanticsDebugger: DebugFlags.instance.showSemanticsDebugger,
                    theme: prismThemeFor(themeState, Brightness.light),
                    darkTheme: prismThemeFor(themeState, Brightness.dark),
                    themeMode: themeState.mode,
                    themeAnimationDuration: context.motion(PrismDurations.base),
                    themeAnimationCurve: PrismCurves.move,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RestartWidget extends StatefulWidget {
  const RestartWidget({this.child});
  final Widget? child;
  // ignore: unreachable_from_main
  static void restartApp(BuildContext context) {
    context.findAncestorStateOfType<_RestartWidgetState>()!.restartApp();
  }

  @override
  _RestartWidgetState createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key key = UniqueKey();

  void restartApp() {
    setState(() {
      key = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: key, child: widget.child!);
  }
}
