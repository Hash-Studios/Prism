/// Analytics user properties synced to Firebase Analytics (hard limit: 25 properties, name <= 24 chars, value <= 36
/// chars) and Mixpanel (super properties + People).
enum AnalyticsUserProperty {
  // Identity & Billing (5)
  loggedIn,
  isPremium,
  subscriptionTier,
  trialStatus,
  hasEverPurchased,

  // Acquisition & Cohort (5)
  installCohortWeek,
  installSource,
  daysSinceInstallBucket,
  authProvider,
  appLocale,

  // Engagement & Churn (6)
  userSegment,
  sessionCountBucket,
  streakBucket,
  rankId,
  coinBalanceBucket,
  wallsUsedBucket,

  // Creator & Social (3)
  isCreator,
  followingBucket,
  followersBucket,

  // Personalization & UX (5)
  topInterest,
  themeMode,
  gridDensity,
  lowDataMode,
  pushPermStatus,

  // Retention Adoption (1)
  autoRotateEnabled,
}

extension AnalyticsUserPropertyX on AnalyticsUserProperty {
  String get wireName => switch (this) {
    AnalyticsUserProperty.loggedIn => 'logged_in',
    AnalyticsUserProperty.isPremium => 'is_premium',
    AnalyticsUserProperty.subscriptionTier => 'subscription_tier',
    AnalyticsUserProperty.trialStatus => 'trial_status',
    AnalyticsUserProperty.hasEverPurchased => 'has_ever_purchased',
    AnalyticsUserProperty.installCohortWeek => 'install_cohort_week',
    AnalyticsUserProperty.installSource => 'install_source',
    AnalyticsUserProperty.daysSinceInstallBucket => 'days_since_install_bkt',
    AnalyticsUserProperty.authProvider => 'auth_provider',
    AnalyticsUserProperty.appLocale => 'app_locale',
    AnalyticsUserProperty.userSegment => 'user_segment',
    AnalyticsUserProperty.sessionCountBucket => 'session_count_bucket',
    AnalyticsUserProperty.streakBucket => 'streak_bucket',
    AnalyticsUserProperty.rankId => 'rank_id',
    AnalyticsUserProperty.coinBalanceBucket => 'coin_balance_bucket',
    AnalyticsUserProperty.wallsUsedBucket => 'walls_used_bucket',
    AnalyticsUserProperty.isCreator => 'is_creator',
    AnalyticsUserProperty.followingBucket => 'following_bucket',
    AnalyticsUserProperty.followersBucket => 'followers_bucket',
    AnalyticsUserProperty.topInterest => 'top_interest',
    AnalyticsUserProperty.themeMode => 'theme_mode',
    AnalyticsUserProperty.gridDensity => 'grid_density',
    AnalyticsUserProperty.lowDataMode => 'low_data_mode',
    AnalyticsUserProperty.pushPermStatus => 'push_perm_status',
    AnalyticsUserProperty.autoRotateEnabled => 'auto_rotate_enabled',
  };
}
