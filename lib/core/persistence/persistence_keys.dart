class PersistenceKeys {
  const PersistenceKeys._();

  static const String schemaVersion = 'schema.version';
  static const String schemaMigratedAtUtc = 'schema.migrated_at_utc';
  static const String untrackedCacheFilesDeleted = 'cache.untracked_files_deleted';

  static const String sessionCurrentUser = 'session.current_user';

  static const String settingsPrefix = 'settings.';

  static String settings(String key) => '$settingsPrefix$key';

  static const String notificationsItems = 'notifications.items';
  static const String notificationsLastFetchUtc = 'notifications.last_fetch_utc';

  static const String cacheIconsAppsPayload = 'cache.icons.apps.payload';
  static const String cacheIconsAppsUpdatedAtUtc = 'cache.icons.apps.updated_at_utc';

  static const String cacheFeedPrefix = 'cache.feed.';

  static String cacheFeed(String source, String scope) => '$cacheFeedPrefix$source.$scope';

  static const String favoritesWallPrefix = 'favorites.walls.';
  static const String favoritesSetupPrefix = 'favorites.setups.';

  /// Set-based favorites keys (v3+): store the full set of favorited IDs as a
  /// JSON list under a single key per user scope.
  static String favoritesWallSet(String userId) => '${favoritesWallPrefix}__set.$userId';

  // Notification preferences
  static const String notifWotd = 'notif.wotd';
  static const String notifChannelsKey = 'notif.channels_key';

  static const String wotdWidgetCardDismissed = 'ios_widgets.wotd_card_dismissed';

  // Auto-rotate wallpapers (Android, Pro). Read through SettingsLocalDataSource.
  static const String autoRotateEnabled = 'autoRotate.enabled';
  static const String autoRotateIntervalMinutes = 'autoRotate.intervalMinutes';
  static const String autoRotateTarget = 'autoRotate.target';
  static const String autoRotateShuffle = 'autoRotate.shuffle';
  static const String autoRotateChargingOnly = 'autoRotate.chargingOnly';
  static const String autoRotateBatteryTipShown = 'autoRotate.batteryTipShown';

  // Default target when the user taps Set: 'ask' | 'home' | 'lock' | 'both'.
  static const String defaultApplyTarget = 'wallpaper.defaultApplyTarget';

  // The target the user last picked on the Set screen: 'home' | 'lock' | 'both'.
  static const String lastApplyTarget = 'wallpaper.lastApplyTarget';

  // Icon style the home screen preview showed last: a PreviewIconStyle name.
  static const String previewIconStyle = 'wallpaper.previewIconStyle';

  // JSON list of applied wallpapers, newest first. Owned by wallpaper_history.
  static const String wallpaperHistoryItems = 'wallpaper.history.items';

  // The highest follow-up chip price the user confirmed.
  static const String aiFollowUpConfirmedCost = 'ai.followUpConfirmedCost';
  static const String photoWallPendingJob = 'ai.photoWallPendingJob';

  // Recently viewed walls on this device, newest first, and the Save viewing history setting.
  static const String viewedHistoryItems = 'history.viewed.items';
  static const String viewedHistoryEnabled = 'history.viewed.enabled';

  // Local copy of usersv2/{uid}/history, and the account it was last restored for on this device.
  static const String syncedHistoryItems = 'history.synced.items';
  static const String syncedHistoryRestoredFor = 'history.synced.restored_for';

  // JSON list of recent search queries, newest first.
  static const String recentSearches = 'search.recent';

  // True once the user saw that photo search sends a small copy of the photo to Google Cloud Vision.
  static const String photoSearchPrivacySeen = 'search.photo_privacy_seen';

  // Notification ids the user deleted, so a remote sync does not restore them.
  static const String notificationsDeletedIds = 'notifications.deleted_ids';

  // Last time this install wrote lastAppOpenAt, and the push tap waiting for a next-day return.
  static const String appOpenStampedAtUtc = 'retention.appOpenStampedAtUtc';
  static const String pushReturnPending = 'retention.pushReturnPending';
  static const String notificationInstallId = 'retention.notificationInstallId';
  static const String notificationSignalUserId = 'retention.notificationSignalUserId';

  // Last obsoleteVersion Remote Config reported, so a returning user can route home before bootstrap ends.
  static const String obsoleteAppVersion = 'startup.obsoleteAppVersion';

  // Download quality: 'original' | 'compressed'
  static const String downloadQuality = 'downloadQuality';

  // Quick tile configuration, written as raw strings so native TileServices
  // can read them directly from SharedPreferences without the Flutter codec.
  static const String quickTileCategoryName = 'quick_tile.category.name';
  static const String quickTileCategorySource = 'quick_tile.category.source';
  static const String quickTileCategoryTarget = 'quick_tile.category.target';
  static const String quickTilePexelsApiKey = 'quick_tile.pexels.api_key';

  static const String quickTileWotdTarget = 'quick_tile.wotd.target';
  // Pre-cached WOTD wallpaper URL written by Flutter when WOTD loads.
  static const String quickTileWotdUrl = 'quick_tile.wotd.url';

  static const String quickTileFavsTarget = 'quick_tile.favs.target';
  // JSON-encoded list of full-resolution URLs from the user's favourites.
  static const String quickTileFavWallUrls = 'quick_tile.favs.wall_urls';

  // JSON list of {id, url} for the user's favourites, newest first. Written as a raw string so the iOS
  // Shortcuts intent reads it from UserDefaults as `flutter.shortcuts.favourites`.
  static const String shortcutsFavourites = 'shortcuts.favourites';
  // JSON snapshot of the user's folders and their newest walls, read by the iOS intent.
  static const String shortcutsFolders = 'shortcuts.folders';
  // The folder id the "Rotation folder" source shuffles.
  static const String shortcutsRotationFolder = 'shortcuts.rotation_folder';
  // The iOS intent writes it. Prism only removes it.
  static const String shortcutsShuffleBags = 'shortcuts.shuffle_bags';

  // First-48-Hours Screen Ritual persisted JSON state.
  static const String first48hRitualState = 'ritual48h.state';
}
