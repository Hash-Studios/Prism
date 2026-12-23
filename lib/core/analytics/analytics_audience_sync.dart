import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:flutter/foundation.dart';

/// Computes and syncs bucketed audience user properties (the 22 non-identity properties paired with
/// `AnalyticsIdentitySync`'s 3 identity/billing properties = 25 Firebase user property slots) with local
/// deduplication, account-scoped persistence, and one-time acquisition traits.
class AnalyticsAudienceSync {
  AnalyticsAudienceSync({
    AppAnalytics Function()? analytics,
    SettingsLocalDataSource? Function()? settings,
    String Function()? ownerIdProvider,
    Future<void> Function({required String name, String? value})? setPropertyOnce,
  }) : _analytics = analytics ?? (() => AnalyticsRuntime.instance),
       _settings = settings ?? _defaultSettings,
       _ownerIdProvider = ownerIdProvider,
       _setPropertyOnceOverride = setPropertyOnce;

  static const int maxPropertyValueLength = 36;
  static const String installCohortWeekKey = 'analytics.install_cohort_week';
  static const String installSourceKey = 'analytics.install_source';
  static const String _lifetimeWallsUsedPrefix = 'analytics.lifetime_walls_used.';
  static const String _hasEverPurchasedPrefix = 'analytics.has_ever_purchased.';
  static const String _isCreatorPrefix = 'analytics.is_creator.';

  static final AnalyticsAudienceSync instance = AnalyticsAudienceSync();

  /// Fixed low-cardinality set of known interest/category wire slugs derived from Prism's category catalog so
  /// `top_interest` never leaks arbitrary uploader tags or free text.
  static final Map<String, String> _knownInterestSlugs = _buildKnownInterestSlugs();

  static Map<String, String> _buildKnownInterestSlugs() {
    const List<String> extraCategories = <String>[
      'Aesthetic',
      'Forest',
      'Vehicles',
      'Animals',
      'Fantasy',
      'Scenery',
      'Aerial',
      'Artistic',
      'Clouds',
      'Textures',
      'City',
      'Birds',
      'Warriors',
      'Illustration',
      'Portraits',
      'Under the Sea',
      'Quotes',
      'Robots',
      'Spiritual',
      'Fashion',
      'Kawaii',
      'Sports',
      'Comic',
      'Tech',
      'Desktop',
      'Food',
      'Music',
    ];
    final Map<String, String> map = <String, String>{};
    for (final String category in <String>[...prismClassifierCategories, ...extraCategories]) {
      final String slug = _toSlug(category);
      if (slug.isNotEmpty) {
        map[category.toLowerCase()] = slug;
        map[slug] = slug;
      }
    }
    map['3d renders'] = '3d_render';
    map['gradients'] = 'gradient';
    return map;
  }

  static SettingsLocalDataSource? _defaultSettings() {
    if (!getIt.isRegistered<SettingsLocalDataSource>()) {
      return null;
    }
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    return settings.isOpen ? settings : null;
  }

  final AppAnalytics Function() _analytics;
  final SettingsLocalDataSource? Function() _settings;
  final String Function()? _ownerIdProvider;
  final Future<void> Function({required String name, String? value})? _setPropertyOnceOverride;

  final Map<String, String?> _lastSent = <String, String?>{};
  final Map<String, String> _onceSent = <String, String>{};
  final Map<String, int> _inMemoryWallsUsedByOwner = <String, int>{};
  AppAnalytics? _lastAnalytics;
  String _activeOwner = 'guest';
  bool _attached = false;

  /// The last known device push permission. Most syncs do not read it, but an identity change must send it again.
  String? _pushPermStatus;

  /// Goes up on every identity change. A sync that started for an earlier identity stops writing.
  int _identityGeneration = 0;

  String get _currentOwner => _normalizeOwner(_ownerIdProvider?.call() ?? _activeOwner);

  String _wallsUsedKeyFor(String owner) => '$_lifetimeWallsUsedPrefix$owner';

  String _hasEverPurchasedKeyFor(String owner) => '$_hasEverPurchasedPrefix$owner';

  String _isCreatorKeyFor(String owner) => '$_isCreatorPrefix$owner';

  int lifetimeWallsUsedFor({String? ownerId}) {
    final String owner = _normalizeOwner(ownerId ?? _currentOwner);
    final SettingsLocalDataSource? settings = _settings();
    final int fallback = _inMemoryWallsUsedByOwner[owner] ?? 0;
    if (settings == null) {
      return fallback;
    }
    // A failed write leaves an older count in storage, so the larger of the two is the true lifetime count.
    return math.max(fallback, settings.get<int>(_wallsUsedKeyFor(owner), defaultValue: fallback));
  }

  int get lifetimeWallsUsed => lifetimeWallsUsedFor();

  bool hasEverPurchasedFor({String? ownerId}) {
    final String owner = _normalizeOwner(ownerId ?? _currentOwner);
    return _settings()?.get<bool>(_hasEverPurchasedKeyFor(owner), defaultValue: false) ?? false;
  }

  bool isCreatorFor({String? ownerId}) {
    final String owner = _normalizeOwner(ownerId ?? _currentOwner);
    return _settings()?.get<bool>(_isCreatorKeyFor(owner), defaultValue: false) ?? false;
  }

  /// Attaches a track listener to update account-scoped lifetime `walls_used`, `has_ever_purchased`, and `is_creator`
  /// signals directly from verified user actions.
  void attach() {
    if (_attached) {
      return;
    }
    _attached = true;
    AnalyticsRuntime.trackListeners.add(onTracked);
  }

  void detach() {
    if (!_attached) {
      return;
    }
    _attached = false;
    AnalyticsRuntime.trackListeners.remove(onTracked);
  }

  /// Clears deduplication caches so the next [sync] re-sends every property (required after Mixpanel `reset()` on
  /// sign-out or account switch).
  void invalidate() {
    _identityGeneration++;
    _lastSent.clear();
    _onceSent.clear();
  }

  @visibleForTesting
  void resetCache() {
    invalidate();
    _lastAnalytics = null;
    _activeOwner = 'guest';
    _pushPermStatus = null;
    _inMemoryWallsUsedByOwner.clear();
  }

  /// Syncs supplied audience properties (all 22 non-identity properties; `logged_in`, `is_premium`, and
  /// `subscription_tier` are owned exclusively by `AnalyticsIdentitySync` and accepted here only as read-only inputs
  /// for deriving `user_segment`).
  Future<void> sync({
    String? ownerId,
    bool? isPremium,
    String? trialStatus,
    bool? hasEverPurchased,
    bool clearHasEverPurchasedWhenUnknown = false,
    DateTime? firstLaunchAt,
    String? installSource,
    int? daysSinceInstall,
    int? daysSinceLastSession,
    String? authProvider,
    String? appLocale,
    String? userSegment,
    int? sessionCount,
    int? streakDays,
    String? rankId,
    int? coinBalance,
    int? wallsUsed,
    bool? isCreator,
    bool clearIsCreatorWhenUnknown = false,
    int? followingCount,
    int? followersCount,
    String? topInterest,
    bool syncTopInterest = false,
    String? themeMode,
    String? gridDensity,
    bool? lowDataMode,
    String? pushPermStatus,
    bool? autoRotateEnabled,
  }) async {
    final AppAnalytics analytics = _analytics();
    final SettingsLocalDataSource? settings = _settings();
    _resetIfAnalyticsChanged(analytics);
    _pushPermStatus = pushPermStatus ?? _pushPermStatus;

    if (ownerId != null) {
      final String next = _normalizeOwner(ownerId);
      if (next != _activeOwner) _identityGeneration++;
      _activeOwner = next;
    }
    final String owner = _currentOwner;
    final int generation = _identityGeneration;
    Future<void> set(AnalyticsUserProperty property, String? value) async {
      if (generation == _identityGeneration) await _setProperty(analytics, property, value);
    }

    // Billing & Trial (2 owned here; logged_in / is_premium / subscription_tier are owned by AnalyticsIdentitySync)
    if (trialStatus != null) {
      await set(AnalyticsUserProperty.trialStatus, trialStatus);
    }

    final bool persistedEverPurchased = hasEverPurchasedFor(ownerId: owner);
    final bool? effectiveEverPurchased = (hasEverPurchased == true || persistedEverPurchased) ? true : hasEverPurchased;
    if (effectiveEverPurchased == true && !persistedEverPurchased && settings != null) {
      unawaited(settings.set(_hasEverPurchasedKeyFor(owner), true).catchError((Object _) {}));
    }
    if (effectiveEverPurchased != null) {
      await set(AnalyticsUserProperty.hasEverPurchased, _boolWire(effectiveEverPurchased));
    } else if (clearHasEverPurchasedWhenUnknown) {
      await set(AnalyticsUserProperty.hasEverPurchased, null);
    }

    // Acquisition & Cohort (5)
    final String? cohortCandidate = firstLaunchAt == null ? null : isoWeekCohort(firstLaunchAt);
    await _setPropertyOnce(
      analytics: analytics,
      settings: settings,
      property: AnalyticsUserProperty.installCohortWeek,
      storageKey: installCohortWeekKey,
      candidateValue: cohortCandidate,
    );
    await _setPropertyOnce(
      analytics: analytics,
      settings: settings,
      property: AnalyticsUserProperty.installSource,
      storageKey: installSourceKey,
      candidateValue: installSource,
    );
    if (daysSinceInstall != null) {
      await set(AnalyticsUserProperty.daysSinceInstallBucket, daysSinceInstallBucket(daysSinceInstall));
    }
    if (authProvider != null) {
      await set(AnalyticsUserProperty.authProvider, authProvider);
    }
    if (appLocale != null) {
      await set(AnalyticsUserProperty.appLocale, appLocale);
    }

    // Creator & Social (3)
    final bool persistedCreator = isCreatorFor(ownerId: owner);
    final bool? effectiveCreator = (isCreator == true || persistedCreator) ? true : isCreator;
    if (effectiveCreator == true && !persistedCreator && settings != null) {
      unawaited(settings.set(_isCreatorKeyFor(owner), true).catchError((Object _) {}));
    }
    if (effectiveCreator != null) {
      await set(AnalyticsUserProperty.isCreator, _boolWire(effectiveCreator));
    } else if (clearIsCreatorWhenUnknown) {
      await set(AnalyticsUserProperty.isCreator, null);
    }
    if (followingCount != null) {
      await set(AnalyticsUserProperty.followingBucket, followingBucket(followingCount));
    }
    if (followersCount != null) {
      await set(AnalyticsUserProperty.followersBucket, followersBucket(followersCount));
    }

    // Engagement & Churn (6)
    final int? effectiveWallsUsed =
        wallsUsed ?? (daysSinceInstall != null ? lifetimeWallsUsedFor(ownerId: owner) : null);
    final String? resolvedSegment =
        userSegment ??
        (daysSinceInstall != null && sessionCount != null && streakDays != null
            ? deriveUserSegment(
                daysSinceInstall: daysSinceInstall,
                sessionCount: sessionCount,
                wallsUsed: effectiveWallsUsed ?? 0,
                streakDays: streakDays,
                isPremium: isPremium ?? false,
                isCreator: effectiveCreator ?? false,
                daysSinceLastSession: daysSinceLastSession,
              )
            : null);
    if (resolvedSegment != null) {
      await set(AnalyticsUserProperty.userSegment, resolvedSegment);
    }
    if (sessionCount != null) {
      await set(AnalyticsUserProperty.sessionCountBucket, sessionCountBucket(sessionCount));
    }
    if (streakDays != null) {
      await set(AnalyticsUserProperty.streakBucket, streakBucket(streakDays));
    }
    if (rankId != null) {
      await set(AnalyticsUserProperty.rankId, rankId);
    }
    if (coinBalance != null) {
      await set(AnalyticsUserProperty.coinBalanceBucket, coinBalanceBucket(coinBalance));
    }
    if (effectiveWallsUsed != null) {
      await set(AnalyticsUserProperty.wallsUsedBucket, wallsUsedBucket(effectiveWallsUsed));
    }

    // Personalization & UX (5)
    if (syncTopInterest || topInterest != null) {
      await set(AnalyticsUserProperty.topInterest, normalizeInterest(topInterest));
    }
    if (themeMode != null) {
      await set(AnalyticsUserProperty.themeMode, themeMode);
    }
    if (gridDensity != null) {
      await set(AnalyticsUserProperty.gridDensity, gridDensity);
    }
    if (lowDataMode != null) {
      await set(AnalyticsUserProperty.lowDataMode, _boolWire(lowDataMode));
    }
    if (_pushPermStatus != null) {
      // Belongs to the device, not the account, so a sync that an identity change overtakes still sends it.
      await _setProperty(analytics, AnalyticsUserProperty.pushPermStatus, _pushPermStatus);
    }

    // Retention Adoption (1)
    if (autoRotateEnabled != null) {
      await set(AnalyticsUserProperty.autoRotateEnabled, _boolWire(autoRotateEnabled));
    }
  }

  @visibleForTesting
  void onTracked(AnalyticsEvent event) {
    final String owner = _currentOwner;
    final SettingsLocalDataSource? settings = _settings();
    final AppAnalytics analytics = _analytics();
    _resetIfAnalyticsChanged(analytics);

    switch (event) {
      case SetWallEvent(result: BinaryResultValue.success):
      case SetWallPairEvent(result: 'success'):
      case DownloadWallpaperEvent():
      case OnboardingV2FirstWallpaperActionEvent(result: BinaryResultValue.success):
        final int nextCount = lifetimeWallsUsedFor(ownerId: owner) + 1;
        _inMemoryWallsUsedByOwner[owner] = nextCount;
        if (settings != null) {
          unawaited(settings.set(_wallsUsedKeyFor(owner), nextCount).catchError((Object _) {}));
        }
        unawaited(_setProperty(analytics, AnalyticsUserProperty.wallsUsedBucket, wallsUsedBucket(nextCount)));
      case PurchaseVerifiedEvent(restored: false):
      case SubscriptionConversionEvent():
        if (settings != null) {
          unawaited(settings.set(_hasEverPurchasedKeyFor(owner), true).catchError((Object _) {}));
        }
        unawaited(_setProperty(analytics, AnalyticsUserProperty.hasEverPurchased, '1'));
      case UploadWallpaperEvent():
      case WallResubmittedEvent():
        if (settings != null) {
          unawaited(settings.set(_isCreatorKeyFor(owner), true).catchError((Object _) {}));
        }
        unawaited(_setProperty(analytics, AnalyticsUserProperty.isCreator, '1'));
      default:
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // Pure bucketing, catalog & cohort helpers (all outputs <= 36 chars)
  // ---------------------------------------------------------------------------

  /// Maps raw taste terms to Prism's fixed category catalog so `top_interest` stays low-cardinality and PII-free.
  static String normalizeInterest(String? raw) {
    if (raw == null) {
      return 'none';
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'none';
    }
    final String lower = trimmed.toLowerCase();
    final String? direct = _knownInterestSlugs[lower];
    if (direct != null) {
      return direct;
    }
    final String slug = _toSlug(trimmed);
    return _knownInterestSlugs[slug] ?? 'none';
  }

  /// Picks the first catalog-matched interest from a ranked list of taste terms, or `'none'`.
  static String pickTopCatalogInterest(Iterable<String> terms) {
    for (final String term in terms) {
      final String normalized = normalizeInterest(term);
      if (normalized != 'none') {
        return normalized;
      }
    }
    return 'none';
  }

  static String daysSinceInstallBucket(int days) {
    if (days <= 0) return 'd0';
    if (days <= 3) return 'd1_3';
    if (days <= 7) return 'd4_7';
    if (days <= 14) return 'd8_14';
    if (days <= 30) return 'd15_30';
    if (days <= 90) return 'd31_90';
    if (days <= 180) return 'd91_180';
    return 'd180_plus';
  }

  static String sessionCountBucket(int count) {
    if (count <= 1) return '1';
    if (count <= 3) return '2_3';
    if (count <= 10) return '4_10';
    if (count <= 25) return '11_25';
    if (count <= 50) return '26_50';
    if (count <= 100) return '51_100';
    return '100_plus';
  }

  static String streakBucket(int days) {
    if (days <= 0) return '0';
    if (days <= 2) return '1_2';
    if (days <= 6) return '3_6';
    if (days <= 13) return '7_13';
    if (days <= 29) return '14_29';
    if (days <= 89) return '30_89';
    return '90_plus';
  }

  static String coinBalanceBucket(int coins) {
    if (coins <= 0) return '0';
    if (coins <= 49) return '1_49';
    if (coins <= 199) return '50_199';
    if (coins <= 499) return '200_499';
    if (coins <= 1999) return '500_1999';
    return '2000_plus';
  }

  static String wallsUsedBucket(int count) {
    if (count <= 0) return '0';
    if (count == 1) return '1';
    if (count <= 5) return '2_5';
    if (count <= 15) return '6_15';
    if (count <= 50) return '16_50';
    if (count <= 100) return '51_100';
    return '100_plus';
  }

  static String followingBucket(int count) {
    if (count <= 0) return '0';
    if (count <= 5) return '1_5';
    if (count <= 20) return '6_20';
    if (count <= 50) return '21_50';
    return '50_plus';
  }

  static String followersBucket(int count) {
    if (count <= 0) return '0';
    if (count <= 10) return '1_10';
    if (count <= 50) return '11_50';
    if (count <= 250) return '51_250';
    if (count <= 1000) return '251_1000';
    return '1000_plus';
  }

  static String deriveUserSegment({
    required int daysSinceInstall,
    required int sessionCount,
    required int wallsUsed,
    required int streakDays,
    required bool isPremium,
    required bool isCreator,
    int? daysSinceLastSession,
  }) {
    if (daysSinceLastSession != null && daysSinceLastSession >= 14) {
      return 'resurrected';
    }
    if (daysSinceInstall <= 7) {
      return wallsUsed >= 1 ? 'new_activated' : 'new_unactivated';
    }
    if (isPremium) {
      return 'pro_subscriber';
    }
    if (isCreator) {
      return 'creator';
    }
    if (streakDays >= 7 || (sessionCount >= 20 && wallsUsed >= 10)) {
      return 'power';
    }
    if (sessionCount >= 4 || wallsUsed >= 2) {
      return 'engaged';
    }
    return 'casual';
  }

  /// Formats [date] as an ISO-8601 week cohort label in UTC (for example, `'2026-W52'`).
  static String isoWeekCohort(DateTime date) {
    final DateTime utc = date.toUtc();
    final DateTime dayUtc = DateTime.utc(utc.year, utc.month, utc.day);
    final DateTime thursday = dayUtc.add(Duration(days: DateTime.thursday - dayUtc.weekday));
    final int isoYear = thursday.year;
    final DateTime jan1 = DateTime.utc(isoYear);
    final int weekNumber = (thursday.difference(jan1).inDays ~/ 7) + 1;
    return '$isoYear-W${weekNumber.toString().padLeft(2, '0')}';
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  void _resetIfAnalyticsChanged(AppAnalytics analytics) {
    if (!identical(_lastAnalytics, analytics)) {
      invalidate();
      _lastAnalytics = analytics;
    }
  }

  Future<void> _setProperty(AppAnalytics analytics, AnalyticsUserProperty property, String? rawValue) async {
    final String wireName = property.wireName;
    final String? normalized = _normalizeValue(rawValue);
    if (_lastSent.containsKey(wireName) && _lastSent[wireName] == normalized) {
      return;
    }
    _lastSent[wireName] = normalized;
    await analytics.setUserProperty(name: wireName, value: normalized);
  }

  Future<void> _setPropertyOnce({
    required AppAnalytics analytics,
    required SettingsLocalDataSource? settings,
    required AnalyticsUserProperty property,
    required String storageKey,
    required String? candidateValue,
  }) async {
    final String? persisted = _normalizeValue(settings?.get<String?>(storageKey));
    final String? resolved = persisted ?? _normalizeValue(candidateValue);
    if (resolved == null) {
      return;
    }
    if (persisted == null && settings != null) {
      unawaited(settings.set(storageKey, resolved).catchError((Object _) {}));
    }
    final String wireName = property.wireName;
    if (_onceSent[wireName] == resolved) {
      return;
    }
    _onceSent[wireName] = resolved;
    final Future<void> Function({required String name, String? value})? override = _setPropertyOnceOverride;
    if (override != null) {
      await override(name: wireName, value: resolved);
      return;
    }
    await analytics.setUserPropertyOnce(name: wireName, value: resolved);
  }

  static String _normalizeOwner(String raw) {
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? 'guest' : trimmed;
  }

  static String _toSlug(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  }

  static String _boolWire(bool value) => value ? '1' : '0';

  static String? _normalizeValue(String? raw) {
    if (raw == null) {
      return null;
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.length <= maxPropertyValueLength) {
      return trimmed;
    }
    int end = maxPropertyValueLength;
    if (end > 0 && _isHighSurrogate(trimmed.codeUnitAt(end - 1))) {
      end -= 1;
    }
    return trimmed.substring(0, end);
  }

  static bool _isHighSurrogate(int codeUnit) => codeUnit >= 0xD800 && codeUnit <= 0xDBFF;
}
