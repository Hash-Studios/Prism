import 'dart:async';

import 'package:Prism/core/analytics/analytics_audience_sync.dart';
import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/providers/mixpanel_analytics_provider.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

void main() {
  group('pure audience bucket helpers', () {
    test('daysSinceInstallBucket maps boundaries cleanly', () {
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(-1), 'd0');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(0), 'd0');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(1), 'd1_3');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(3), 'd1_3');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(7), 'd4_7');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(14), 'd8_14');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(30), 'd15_30');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(90), 'd31_90');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(180), 'd91_180');
      expect(AnalyticsAudienceSync.daysSinceInstallBucket(181), 'd180_plus');
    });

    test('sessionCountBucket, streakBucket, coinBalanceBucket, wallsUsedBucket, social buckets map boundaries', () {
      expect(AnalyticsAudienceSync.sessionCountBucket(0), '1');
      expect(AnalyticsAudienceSync.sessionCountBucket(1), '1');
      expect(AnalyticsAudienceSync.sessionCountBucket(3), '2_3');
      expect(AnalyticsAudienceSync.sessionCountBucket(10), '4_10');
      expect(AnalyticsAudienceSync.sessionCountBucket(25), '11_25');
      expect(AnalyticsAudienceSync.sessionCountBucket(50), '26_50');
      expect(AnalyticsAudienceSync.sessionCountBucket(100), '51_100');
      expect(AnalyticsAudienceSync.sessionCountBucket(101), '100_plus');

      expect(AnalyticsAudienceSync.streakBucket(0), '0');
      expect(AnalyticsAudienceSync.streakBucket(2), '1_2');
      expect(AnalyticsAudienceSync.streakBucket(6), '3_6');
      expect(AnalyticsAudienceSync.streakBucket(13), '7_13');
      expect(AnalyticsAudienceSync.streakBucket(29), '14_29');
      expect(AnalyticsAudienceSync.streakBucket(89), '30_89');
      expect(AnalyticsAudienceSync.streakBucket(90), '90_plus');

      expect(AnalyticsAudienceSync.coinBalanceBucket(0), '0');
      expect(AnalyticsAudienceSync.coinBalanceBucket(49), '1_49');
      expect(AnalyticsAudienceSync.coinBalanceBucket(199), '50_199');
      expect(AnalyticsAudienceSync.coinBalanceBucket(499), '200_499');
      expect(AnalyticsAudienceSync.coinBalanceBucket(1999), '500_1999');
      expect(AnalyticsAudienceSync.coinBalanceBucket(2000), '2000_plus');

      expect(AnalyticsAudienceSync.wallsUsedBucket(0), '0');
      expect(AnalyticsAudienceSync.wallsUsedBucket(1), '1');
      expect(AnalyticsAudienceSync.wallsUsedBucket(5), '2_5');
      expect(AnalyticsAudienceSync.wallsUsedBucket(15), '6_15');
      expect(AnalyticsAudienceSync.wallsUsedBucket(50), '16_50');
      expect(AnalyticsAudienceSync.wallsUsedBucket(100), '51_100');
      expect(AnalyticsAudienceSync.wallsUsedBucket(101), '100_plus');

      expect(AnalyticsAudienceSync.followingBucket(0), '0');
      expect(AnalyticsAudienceSync.followingBucket(5), '1_5');
      expect(AnalyticsAudienceSync.followingBucket(20), '6_20');
      expect(AnalyticsAudienceSync.followingBucket(50), '21_50');
      expect(AnalyticsAudienceSync.followingBucket(51), '50_plus');

      expect(AnalyticsAudienceSync.followersBucket(0), '0');
      expect(AnalyticsAudienceSync.followersBucket(10), '1_10');
      expect(AnalyticsAudienceSync.followersBucket(50), '11_50');
      expect(AnalyticsAudienceSync.followersBucket(250), '51_250');
      expect(AnalyticsAudienceSync.followersBucket(1000), '251_1000');
      expect(AnalyticsAudienceSync.followersBucket(1001), '1000_plus');
    });

    test('normalizeInterest maps only fixed catalog categories and falls back to none', () {
      expect(AnalyticsAudienceSync.normalizeInterest('3D Render'), '3d_render');
      expect(AnalyticsAudienceSync.normalizeInterest('Cyberpunk'), 'cyberpunk');
      expect(AnalyticsAudienceSync.normalizeInterest('AI Art'), 'ai_art');
      expect(AnalyticsAudienceSync.normalizeInterest('john_doe_personal_tag'), 'none');
      expect(AnalyticsAudienceSync.normalizeInterest(''), 'none');
      expect(AnalyticsAudienceSync.normalizeInterest(null), 'none');
      expect(
        AnalyticsAudienceSync.pickTopCatalogInterest(<String>['random_uploader_tag', 'Minimal', 'Nature']),
        'minimal',
      );
      expect(AnalyticsAudienceSync.pickTopCatalogInterest(<String>['unknown_1', 'unknown_2']), 'none');
    });

    test('isoWeekCohort handles ISO week year boundaries and week 53', () {
      expect(AnalyticsAudienceSync.isoWeekCohort(DateTime.utc(2020, 12, 31)), '2020-W53');
      expect(AnalyticsAudienceSync.isoWeekCohort(DateTime.utc(2021)), '2020-W53');
      expect(AnalyticsAudienceSync.isoWeekCohort(DateTime.utc(2021, 1, 4)), '2021-W01');
      expect(AnalyticsAudienceSync.isoWeekCohort(DateTime.utc(2025, 12, 29)), '2026-W01');
      expect(AnalyticsAudienceSync.isoWeekCohort(DateTime.utc(2026, 12, 22)), '2026-W52');
    });

    test('deriveUserSegment ranks pro_subscriber above creator and does not gate creator on wallsUsed', () {
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 30,
          sessionCount: 5,
          wallsUsed: 3,
          streakDays: 0,
          isPremium: false,
          isCreator: false,
          daysSinceLastSession: 14,
        ),
        'resurrected',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 2,
          sessionCount: 1,
          wallsUsed: 0,
          streakDays: 0,
          isPremium: false,
          isCreator: false,
        ),
        'new_unactivated',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 2,
          sessionCount: 2,
          wallsUsed: 1,
          streakDays: 1,
          isPremium: false,
          isCreator: false,
        ),
        'new_activated',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 20,
          sessionCount: 10,
          wallsUsed: 0,
          streakDays: 2,
          isPremium: true,
          isCreator: true,
        ),
        'pro_subscriber',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 20,
          sessionCount: 2,
          wallsUsed: 0,
          streakDays: 0,
          isPremium: false,
          isCreator: true,
        ),
        'creator',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 20,
          sessionCount: 20,
          wallsUsed: 10,
          streakDays: 2,
          isPremium: false,
          isCreator: false,
        ),
        'power',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 20,
          sessionCount: 5,
          wallsUsed: 1,
          streakDays: 1,
          isPremium: false,
          isCreator: false,
        ),
        'engaged',
      );
      expect(
        AnalyticsAudienceSync.deriveUserSegment(
          daysSinceInstall: 20,
          sessionCount: 2,
          wallsUsed: 1,
          streakDays: 0,
          isPremium: false,
          isCreator: false,
        ),
        'casual',
      );
    });
  });

  group('AnalyticsAudienceSync', () {
    late FakeAppAnalytics analytics;
    late SettingsLocalDataSource settings;
    late AnalyticsAudienceSync syncer;

    setUp(() {
      analytics = FakeAppAnalytics();
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      syncer = AnalyticsAudienceSync(analytics: () => analytics, settings: () => settings);
    });

    test('owns the 22 non-identity properties without touching logged_in/is_premium/subscription_tier', () async {
      await syncer.sync(
        ownerId: 'user_1',
        isPremium: true,
        trialStatus: 'converted',
        hasEverPurchased: false,
        firstLaunchAt: DateTime.utc(2026, 12, 22),
        installSource: 'google_play',
        daysSinceInstall: 15,
        authProvider: 'google',
        appLocale: 'en_US',
        sessionCount: 12,
        streakDays: 7,
        rankId: 'gold',
        coinBalance: 350,
        wallsUsed: 8,
        isCreator: true,
        followingCount: 12,
        followersCount: 120,
        topInterest: 'Cyberpunk',
        themeMode: 'dark',
        gridDensity: 'comfortable',
        lowDataMode: false,
        pushPermStatus: 'granted',
        autoRotateEnabled: true,
      );

      final Map<String, String?> sentRegular = <String, String?>{
        for (final MapEntry<String, String?> entry in analytics.userProperties) entry.key: entry.value,
      };
      final Map<String, String?> sentOnce = <String, String?>{
        for (final MapEntry<String, String?> entry in analytics.onceUserProperties) entry.key: entry.value,
      };

      // 22 properties owned by AnalyticsAudienceSync + 3 owned by AnalyticsIdentitySync = 25 total.
      expect(sentRegular.length + sentOnce.length, 22);
      expect(sentRegular.containsKey('logged_in'), isFalse);
      expect(sentRegular.containsKey('is_premium'), isFalse);
      expect(sentRegular.containsKey('subscription_tier'), isFalse);
      expect(sentOnce['install_cohort_week'], '2026-W52');
      expect(sentOnce['install_source'], 'google_play');
      expect(sentRegular['user_segment'], 'pro_subscriber');
      expect(sentRegular['top_interest'], 'cyberpunk');
      expect(sentRegular['has_ever_purchased'], '0');

      final int regularCountBefore = analytics.userProperties.length;
      final int onceCountBefore = analytics.onceUserProperties.length;

      // Syncing unchanged values again is a total no-op.
      await syncer.sync(
        ownerId: 'user_1',
        isPremium: true,
        trialStatus: 'converted',
        hasEverPurchased: false,
        firstLaunchAt: DateTime.utc(2027, 1, 10),
        installSource: 'sideload',
        daysSinceInstall: 15,
        authProvider: 'google',
        appLocale: 'en_US',
        sessionCount: 12,
        streakDays: 7,
        rankId: 'gold',
        coinBalance: 350,
        wallsUsed: 8,
        isCreator: true,
        followingCount: 12,
        followersCount: 120,
        topInterest: 'Cyberpunk',
        themeMode: 'dark',
        gridDensity: 'comfortable',
        lowDataMode: false,
        pushPermStatus: 'granted',
        autoRotateEnabled: true,
      );

      expect(analytics.userProperties.length, regularCountBefore);
      expect(analytics.onceUserProperties.length, onceCountBefore);
    });

    test('scopes lifetime_walls_used, has_ever_purchased, and is_creator per account owner', () async {
      await syncer.sync(ownerId: 'user_a', hasEverPurchased: false, isCreator: false);
      syncer.onTracked(const SetWallEvent(wallpaperTarget: WallpaperTarget.both, result: BinaryResultValue.success));
      syncer.onTracked(const PurchaseVerifiedEvent(source: 'paywall', productId: 'pro_yearly', restored: false));
      syncer.onTracked(const UploadWallpaperEvent(assetId: 'a1', link: 'https://example.com/1.png'));
      await pumpEventQueue();

      expect(syncer.lifetimeWallsUsedFor(ownerId: 'user_a'), 1);
      expect(syncer.hasEverPurchasedFor(ownerId: 'user_a'), isTrue);
      expect(syncer.isCreatorFor(ownerId: 'user_a'), isTrue);

      // Account B starts clean and does not inherit Account A's counts or flags.
      expect(syncer.lifetimeWallsUsedFor(ownerId: 'user_b'), 0);
      expect(syncer.hasEverPurchasedFor(ownerId: 'user_b'), isFalse);
      expect(syncer.isCreatorFor(ownerId: 'user_b'), isFalse);

      await syncer.sync(ownerId: 'user_b', hasEverPurchased: false, isCreator: false, daysSinceInstall: 0);
      final Map<String, String?> lastForB = <String, String?>{
        for (final MapEntry<String, String?> e in analytics.userProperties) e.key: e.value,
      };
      expect(lastForB['has_ever_purchased'], '0');
      expect(lastForB['is_creator'], '0');
      expect(lastForB['walls_used_bucket'], '0');
    });

    test('a failed walls-used write does not lose the next increment', () async {
      final _FailingWriteSettings failing = _FailingWriteSettings();
      final AnalyticsAudienceSync syncer = AnalyticsAudienceSync(
        analytics: () => FakeAppAnalytics(),
        settings: () => failing,
        ownerIdProvider: () => 'user_1',
      );
      const DownloadWallpaperEvent used = DownloadWallpaperEvent(link: 'https://example.com/a.jpg');
      syncer.onTracked(used);
      await pumpEventQueue();
      failing.fails = true;
      syncer.onTracked(used);
      await pumpEventQueue();
      syncer.onTracked(used);
      await pumpEventQueue();
      expect(syncer.lifetimeWallsUsed, 3);
    });

    test('an account with no purchase record clears the previous account value', () async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final AnalyticsAudienceSync syncer = AnalyticsAudienceSync(analytics: () => analytics, settings: () => settings);
      await syncer.sync(ownerId: 'a', hasEverPurchased: true, clearHasEverPurchasedWhenUnknown: true);
      await syncer.sync(ownerId: 'b', clearHasEverPurchasedWhenUnknown: true);
      await syncer.sync(ownerId: 'a', clearHasEverPurchasedWhenUnknown: true);
      expect(
        analytics.userProperties
            .where((MapEntry<String, String?> entry) => entry.key == 'has_ever_purchased')
            .map((MapEntry<String, String?> entry) => entry.value),
        <String?>['1', null, '1'],
      );
    });

    test('overlapping syncs write in call order, across accounts and within one', () async {
      final _GatedAnalytics analytics = _GatedAnalytics();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final AnalyticsAudienceSync syncer = AnalyticsAudienceSync(analytics: () => analytics, settings: () => settings);
      final List<Future<void>> syncs = <Future<void>>[
        syncer.sync(ownerId: 'a', trialStatus: 'none', coinBalance: 10, clearHasEverPurchasedWhenUnknown: true),
        syncer.sync(ownerId: 'b', trialStatus: 'none', coinBalance: 40, hasEverPurchased: true),
        syncer.sync(ownerId: 'b', trialStatus: 'none', coinBalance: 100),
      ];
      analytics.gate.complete();
      await Future.wait(syncs);
      String? last(String name) =>
          analytics.userProperties.lastWhere((MapEntry<String, String?> entry) => entry.key == name).value;
      expect(last('has_ever_purchased'), '1');
      expect(last('coin_balance_bucket'), '50_199');
    });

    test('a purchase and an upload survive a failed settings write', () async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      final _FailingWriteSettings failing = _FailingWriteSettings()..fails = true;
      final AnalyticsAudienceSync syncer = AnalyticsAudienceSync(analytics: () => analytics, settings: () => failing);
      await syncer.sync(ownerId: 'a', hasEverPurchased: true, isCreator: true);
      await syncer.sync(ownerId: 'a', clearHasEverPurchasedWhenUnknown: true, clearIsCreatorWhenUnknown: true);
      expect(analytics.userProperties.map((MapEntry<String, String?> entry) => entry.value), isNot(contains(null)));

      failing.fails = false;
      await syncer.sync(ownerId: 'a');
      await pumpEventQueue();
      final AnalyticsAudienceSync restarted = AnalyticsAudienceSync(
        analytics: () => analytics,
        settings: () => failing,
      );
      expect(restarted.hasEverPurchasedFor(ownerId: 'a'), isTrue);
      expect(restarted.isCreatorFor(ownerId: 'a'), isTrue);
    });

    test('an identity change re-sends the push permission, which most syncs do not read', () async {
      await syncer.sync(ownerId: 'a', pushPermStatus: 'granted');
      syncer.invalidate();
      await syncer.sync(ownerId: 'b', themeMode: 'dark');
      expect(
        analytics.userProperties
            .where((MapEntry<String, String?> entry) => entry.key == 'push_perm_status')
            .map((MapEntry<String, String?> entry) => entry.value),
        <String?>['granted', 'granted'],
      );
    });

    test('truncates long property values without splitting UTF-16 surrogate pairs', () async {
      final String valueWithEmojiAtBoundary = '${'a' * 35}🔥suffix';
      await syncer.sync(rankId: valueWithEmojiAtBoundary);
      final String sent = analytics.userProperties.single.value!;
      expect(sent.length, 35);
      expect(sent, 'a' * 35);
    });

    test('invalidate re-sends all properties to Mixpanel after identity reset on sign-out and sign-in', () async {
      final _SpyMixpanelClient client = _SpyMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);
      final ProviderBackedAppAnalytics backed = ProviderBackedAppAnalytics(provider: provider);
      final AnalyticsIdentitySync identitySync = AnalyticsIdentitySync(analytics: backed);
      final AnalyticsAudienceSync audienceSync = AnalyticsAudienceSync(
        analytics: () => backed,
        settings: () => settings,
      );
      AnalyticsIdentitySync.onIdentityChanged = audienceSync.invalidate;
      addTearDown(() => AnalyticsIdentitySync.onIdentityChanged = null);

      await identitySync.sync(
        loggedIn: true,
        userId: 'user_a',
        subscriptionTier: 'pro',
        isPremium: true,
        sourceTag: 'test_sign_in_a',
      );
      await audienceSync.sync(
        ownerId: 'user_a',
        firstLaunchAt: DateTime.utc(2026, 12, 22),
        installSource: 'google_play',
        themeMode: 'dark',
        appLocale: 'en_US',
      );

      expect(client.peopleProperties['theme_mode'], 'dark');
      expect(client.peopleProperties['app_locale'], 'en_US');
      expect(client.peopleOnceProperties['install_cohort_week'], '2026-W52');
      expect(client.superProperties.keys, unorderedEquals(<String>['logged_in', 'is_premium', 'subscription_tier']));
      expect(client.onceSuperProperties, isEmpty);

      // Sign out resets Mixpanel and invalidates audience sync, so the next account gets every property again.
      await identitySync.sync(
        loggedIn: false,
        userId: '',
        subscriptionTier: 'free',
        isPremium: false,
        sourceTag: 'test_sign_out',
      );
      client.peopleProperties.clear();
      client.peopleOnceProperties.clear();

      await identitySync.sync(
        loggedIn: true,
        userId: 'user_b',
        subscriptionTier: 'free',
        isPremium: false,
        sourceTag: 'test_sign_in_b',
      );
      await audienceSync.sync(
        ownerId: 'user_b',
        firstLaunchAt: DateTime.utc(2026, 12, 22),
        installSource: 'google_play',
        themeMode: 'dark',
        appLocale: 'en_US',
      );
      expect(client.peopleProperties['theme_mode'], 'dark');
      expect(client.peopleProperties['app_locale'], 'en_US');
      expect(client.peopleOnceProperties['install_cohort_week'], '2026-W52');
      expect(client.superProperties['logged_in'], '1');
    });
  });
}

/// Holds the first property write until [gate] opens.
class _GatedAnalytics extends FakeAppAnalytics {
  final Completer<void> gate = Completer<void>();
  bool _held = false;

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    await super.setUserProperty(name: name, value: value);
    if (_held) return;
    _held = true;
    await gate.future;
  }
}

class _FailingWriteSettings extends SettingsLocalDataSource {
  _FailingWriteSettings() : super(InMemoryLocalStore());

  bool fails = false;

  @override
  Future<void> set(String key, Object? value) async {
    if (fails) throw StateError('write failed');
    await super.set(key, value);
  }
}

class _SpyMixpanelClient implements MixpanelClient {
  final Map<String, Object> superProperties = <String, Object>{};
  final Map<String, Object> onceSuperProperties = <String, Object>{};
  final Map<String, Object> peopleProperties = <String, Object>{};
  final Map<String, Object> peopleOnceProperties = <String, Object>{};

  @override
  Future<void> flush() async {}

  @override
  Future<void> identify(String userId) async {}

  @override
  Future<void> registerSuperProperty({required String name, required Object value}) async {
    superProperties[name] = value;
  }

  @override
  Future<void> registerSuperPropertyOnce({required String name, required Object value}) async {
    onceSuperProperties.putIfAbsent(name, () => value);
  }

  @override
  Future<void> reset() async {
    superProperties.clear();
    onceSuperProperties.clear();
  }

  @override
  Future<void> setUserProperty({required String name, required Object value}) async {
    peopleProperties[name] = value;
  }

  @override
  Future<void> setUserPropertyOnce({required String name, required Object value}) async {
    peopleOnceProperties.putIfAbsent(name, () => value);
  }

  @override
  Future<void> track(String eventName, {Map<String, Object>? properties}) async {}

  @override
  Future<void> unregisterSuperProperty({required String name}) async {
    superProperties.remove(name);
  }

  @override
  Future<void> unsetUserProperty({required String name}) async {
    peopleProperties.remove(name);
  }
}
