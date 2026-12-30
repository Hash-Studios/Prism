class Env {
  const Env._();

  /// Strips surrounding single or double quotes that Doppler can inject into
  /// dart-define values (e.g. `"https://..."` → `https://...`).
  static String normalize(String raw) {
    String value = raw.trim();
    while (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1).trim();
    }
    return value;
  }

  // Disposable demo-prism emulators only. Never accepted outside a debug build.
  static const bool localQa = bool.fromEnvironment('PRISM_LOCAL_QA');
  static const String localQaUser = String.fromEnvironment('PRISM_LOCAL_QA_USER', defaultValue: 'viewer');
  static const String localQaCertificate = String.fromEnvironment('PRISM_LOCAL_QA_CERTIFICATE');

  // Measurement-only flow driver for profile builds; see lib/core/debug/perf_autodrive.dart.
  static const bool perfAutodrive = bool.fromEnvironment('PRISM_PERF_AUTODRIVE');

  // Debug builds only: loads the AI style samples from http://localhost:8765. See docs/features/ai-wallpaper.md.
  static const bool aiStyleSamplesLocal = bool.fromEnvironment('AI_STYLE_SAMPLES_LOCAL');

  // Debug builds only: shows the Wrapped Home card outside its Remote Config window, for QA before 1 December.
  static const bool wrappedQaOpen = bool.fromEnvironment('WRAPPED_QA_OPEN');

  // Debug builds only: turns Prism Place on without Remote Config, for emulator QA.
  static const bool placeQaOpen = bool.fromEnvironment('PLACE_QA_OPEN');

  // Debug builds only: turns meta_ads_enabled on without Remote Config. Consent checks still apply.
  static const bool metaAdsQaOn = bool.fromEnvironment('META_ADS_QA_ON');

  // Set by tool/flutter_with_doppler.py only when the native Meta app ID and client token are both in the build.
  static const bool metaNativeConfigured = bool.fromEnvironment('META_NATIVE_CONFIGURED');

  // Debug and profile builds only: a local time, as yyyyMMddHHmm, that the seasonal themes read as now. 0 is off.
  // See docs/features/themes.md.
  static const int seasonDate = int.fromEnvironment('PRISM_SEASON_DATE');

  static const bool creatorStatsEmulator = bool.fromEnvironment('CREATOR_STATS_EMULATOR');
  static const String creatorStatsEmulatorHost = String.fromEnvironment(
    'CREATOR_STATS_EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );
  static const String creatorStatsEmulatorProject = String.fromEnvironment(
    'CREATOR_STATS_EMULATOR_PROJECT',
    defaultValue: 'demo-prism',
  );
  static const String creatorStatsEmulatorAccount = String.fromEnvironment(
    'CREATOR_STATS_EMULATOR_ACCOUNT',
    defaultValue: 'creator',
  );

  // GitHub
  static const String ghRepoWalls = String.fromEnvironment('GH_REPO_WALLS');
  static const String ghUsername = String.fromEnvironment('GH_USERNAME');
  static const String r2PreviewBaseUrl = String.fromEnvironment('R2_PREVIEW_BASE_URL');

  // RevenueCat
  static const String rcApiKey = String.fromEnvironment('RC_API_KEY');
  static const String rcAndroidApiKey = String.fromEnvironment('RC_ANDROID_API_KEY');
  static const String rcIosApiKey = String.fromEnvironment('RC_IOS_API_KEY');

  // AdMob
  static const String admobIosRewardedAdUnitId = String.fromEnvironment('ADMOB_IOS_REWARDED_AD_UNIT_ID');

  // Pexels
  static const String pexelsApiKey = String.fromEnvironment('PEXELS_API_KEY');

  // Meta (Instagram Stories sharing). Optional: empty hides the Instagram target.
  static const String metaAppId = String.fromEnvironment('META_APP_ID');

  // Sentry
  static const String sentryDsn = String.fromEnvironment('SENTRY_DSN');
  static const String sentryEnvironment = String.fromEnvironment('SENTRY_ENV');
  static const String sentryRelease = String.fromEnvironment('SENTRY_RELEASE');
  static const String sentryDist = String.fromEnvironment('SENTRY_DIST');
  static const String sentryEnabled = String.fromEnvironment('SENTRY_ENABLED', defaultValue: 'auto');

  // Mixpanel
  static const String mixpanelToken = String.fromEnvironment('MIXPANEL_TOKEN');
  static const String mixpanelEnabled = String.fromEnvironment('MIXPANEL_ENABLED', defaultValue: 'auto');

  // Persistence
  static const bool skipFirebaseInit = bool.fromEnvironment('SKIP_FIREBASE_INIT');

  /// Lets this build make nameless accounts (`docs/features/nameless-accounts.md`). Off until signing in can take such
  /// an account along: the provider in Firebase is one switch for every version that people have.
  static const bool namelessSession = bool.fromEnvironment('NAMELESS_SESSION');
}
