import 'package:Prism/core/analytics/providers/mixpanel_analytics_provider.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

class _TrackCall {
  const _TrackCall(this.eventName, this.properties);

  final String eventName;
  final Map<String, Object>? properties;
}

class _FakeMixpanelClient implements MixpanelClient {
  final List<_TrackCall> tracks = <_TrackCall>[];
  final List<String> identifiedUsers = <String>[];
  int resetCount = 0;
  int registerSuperPropertyCalls = 0;
  int registerSuperPropertyOnceCalls = 0;
  int unregisterSuperPropertyCalls = 0;
  int setUserPropertyCalls = 0;
  int setUserPropertyOnceCalls = 0;
  int unsetUserPropertyCalls = 0;
  int flushCalls = 0;
  final Map<String, Object> superProperties = <String, Object>{};
  final Map<String, Object> onceSuperProperties = <String, Object>{};
  final List<String> unregisteredSuperProperties = <String>[];
  final Map<String, Object> userProperties = <String, Object>{};
  final Map<String, Object> onceUserProperties = <String, Object>{};
  final List<String> unsetUserProperties = <String>[];

  @override
  Future<void> identify(String userId) async {
    identifiedUsers.add(userId);
  }

  @override
  Future<void> reset() async {
    resetCount += 1;
    superProperties.clear();
    onceSuperProperties.clear();
  }

  @override
  Future<void> registerSuperProperty({required String name, required Object value}) async {
    registerSuperPropertyCalls += 1;
    superProperties[name] = value;
  }

  @override
  Future<void> registerSuperPropertyOnce({required String name, required Object value}) async {
    registerSuperPropertyOnceCalls += 1;
    onceSuperProperties.putIfAbsent(name, () => value);
  }

  @override
  Future<void> unregisterSuperProperty({required String name}) async {
    unregisterSuperPropertyCalls += 1;
    superProperties.remove(name);
    unregisteredSuperProperties.add(name);
  }

  @override
  Future<void> setUserProperty({required String name, required Object value}) async {
    setUserPropertyCalls += 1;
    userProperties[name] = value;
  }

  @override
  Future<void> setUserPropertyOnce({required String name, required Object value}) async {
    setUserPropertyOnceCalls += 1;
    onceUserProperties.putIfAbsent(name, () => value);
  }

  @override
  Future<void> unsetUserProperty({required String name}) async {
    unsetUserPropertyCalls += 1;
    userProperties.remove(name);
    unsetUserProperties.add(name);
  }

  @override
  Future<void> flush() async {
    flushCalls += 1;
  }

  @override
  Future<void> track(String eventName, {Map<String, Object>? properties}) async {
    tracks.add(_TrackCall(eventName, properties));
  }
}

void main() {
  group('MixpanelAnalyticsProvider', () {
    test('cold guest preserves anonymous identity and clears persisted signed identity once', () async {
      final _FakeMixpanelClient anonymous = _FakeMixpanelClient();
      await MixpanelAnalyticsProvider.forClient(anonymous).setUserId(null);
      expect(anonymous.resetCount, 0);
      final _FakeMixpanelClient signed = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(signed, hasIdentifiedUser: true);
      await provider.setUserId(null);
      await provider.setUserId(null);
      expect(signed.resetCount, 1);
    });

    test('signed startup retains identity until logout', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'same_user',
      );
      await provider.setUserId('same_user');
      expect(client.resetCount, 0);
      await provider.setUserId(null);
      expect(client.resetCount, 1);
    });

    test('cold account switch resets persisted account before identification', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'account_a',
      );
      await provider.setUserId('account_b');
      expect(client.resetCount, 1);
      expect(client.identifiedUsers, <String>['account_b']);
    });

    test('tracks raw event payloads', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.logEvent(name: 'coin_earned', parameters: <String, Object>{'amount': 20});

      expect(client.tracks, hasLength(1));
      expect(client.tracks.single.eventName, 'coin_earned');
      expect(client.tracks.single.properties, <String, Object>{'amount': 20});
    });

    test('tracks screen views as screen_view events', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.logScreenView(
        screenName: 'home',
        screenClass: 'HomeRoute',
        parameters: <String, Object>{'source': 'deeplink'},
      );

      expect(client.tracks.single.eventName, 'screen_view');
      expect(client.tracks.single.properties, <String, Object>{
        'screen_name': 'home',
        'screen_class': 'HomeRoute',
        'source': 'deeplink',
      });
    });

    test('identify/reset routing is based on user id', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.setUserId('user_123');
      await provider.setUserId('   ');
      await provider.setUserId(null);

      expect(client.identifiedUsers, <String>['user_123']);
      expect(client.resetCount, 1);
    });

    test(
      'anonymous users register only core super properties and flush all properties to People on identify',
      () async {
        final _FakeMixpanelClient client = _FakeMixpanelClient();
        final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

        await provider.setUserProperty(name: 'logged_in', value: '0');
        await provider.setUserProperty(name: 'theme_mode', value: 'dark');
        await provider.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W51');
        await provider.setUserProperty(name: ' ', value: 'ignored');

        expect(client.superProperties, <String, Object>{'logged_in': '0'});
        expect(client.onceSuperProperties, isEmpty);
        expect(client.setUserPropertyCalls, 0);
        expect(client.setUserPropertyOnceCalls, 0);

        // Identifying flushes all cached properties (including non-super properties) to People.
        await provider.setUserId('user_123');

        expect(client.userProperties, <String, Object>{'logged_in': '0', 'theme_mode': 'dark'});
        expect(client.onceUserProperties, <String, Object>{'install_cohort_week': '2026-W51'});
        expect(client.setUserPropertyCalls, 2);
        expect(client.setUserPropertyOnceCalls, 1);

        // Repeating already-flushed properties is deduplicated.
        await provider.setUserProperty(name: 'theme_mode', value: 'dark');
        await provider.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W52');
        expect(client.setUserPropertyCalls, 2);
        expect(client.setUserPropertyOnceCalls, 1);
      },
    );

    test('guest restart with cached once-only super properties never overwrites People via set on identify', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        initialUserProperties: const <String, String>{
          'theme_mode': 'dark',
          'install_cohort_week': '2026-W51',
          'install_source': 'google_play',
        },
        initialOnceUserProperties: const <String, String>{
          'install_cohort_week': '2026-W51',
          'install_source': 'google_play',
        },
      );

      await provider.setUserId('existing_user');

      expect(client.userProperties, <String, Object>{'theme_mode': 'dark'});
      expect(client.userProperties.containsKey('install_cohort_week'), isFalse);
      expect(client.userProperties.containsKey('install_source'), isFalse);
      expect(client.onceUserProperties, <String, Object>{
        'install_cohort_week': '2026-W51',
        'install_source': 'google_play',
      });
    });

    test('null or empty value unsets People property and only unregisters core super properties', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
        initialUserProperties: const <String, String>{'trial_status': 'active', 'subscription_tier': 'pro'},
      );

      await provider.setUserProperty(name: 'trial_status');
      expect(client.unregisteredSuperProperties, isEmpty);
      expect(client.unsetUserProperties, <String>['trial_status']);

      await provider.setUserProperty(name: 'subscription_tier');
      expect(client.unregisteredSuperProperties, <String>['subscription_tier']);
      expect(client.unsetUserProperties, <String>['trial_status', 'subscription_tier']);

      // Repeated null/empty clear is deduplicated.
      await provider.setUserProperty(name: 'trial_status', value: '');
      expect(client.unregisterSuperPropertyCalls, 1);
      expect(client.unsetUserPropertyCalls, 2);

      // Re-setting the previous value after clearing dispatches again (People only for non-core).
      await provider.setUserProperty(name: 'trial_status', value: 'active');
      expect(client.registerSuperPropertyCalls, 0);
      expect(client.setUserPropertyCalls, 1);
      expect(client.userProperties['trial_status'], 'active');
    });

    test('clearing property while anonymous removes cached value without touching People', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.setUserProperty(name: 'subscription_tier', value: 'pro');
      await provider.setUserProperty(name: 'trial_status', value: 'active');
      await provider.setUserProperty(name: 'subscription_tier', value: '');
      await provider.setUserProperty(name: 'trial_status', value: '');

      expect(client.superProperties.containsKey('subscription_tier'), isFalse);
      expect(client.unregisteredSuperProperties, <String>['subscription_tier']);
      expect(client.unsetUserPropertyCalls, 0);

      // Cleared properties are not flushed to People when later identified.
      await provider.setUserId('user_1');
      expect(client.userProperties.containsKey('subscription_tier'), isFalse);
      expect(client.userProperties.containsKey('trial_status'), isFalse);
    });

    test('setUserPropertyOnce writes to People setOnce without bloating super properties for non-core keys', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
      );

      await provider.setUserPropertyOnce(name: 'install_source', value: 'organic');
      await provider.setUserPropertyOnce(name: 'install_source', value: 'paid');
      await provider.setUserPropertyOnce(name: 'empty_val', value: '');
      await provider.setUserPropertyOnce(name: 'null_val');

      expect(client.registerSuperPropertyOnceCalls, 0);
      expect(client.setUserPropertyOnceCalls, 1);
      expect(client.onceSuperProperties, isEmpty);
      expect(client.onceUserProperties, <String, Object>{'install_source': 'organic'});
    });

    test('persisted unset markers and People cache skip redundant cold-start /engage writes', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final _FakeMixpanelClient firstLaunch = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider first = MixpanelAnalyticsProvider.forClient(
        firstLaunch,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
        settings: settings,
      );

      await first.setUserProperty(name: 'theme_mode', value: 'dark');
      await first.setUserProperty(name: 'has_ever_purchased');
      await first.setUserProperty(name: 'is_creator', value: '');
      await first.setUserPropertyOnce(name: 'install_source', value: 'google_play');
      expect(firstLaunch.setUserPropertyCalls, 1);
      expect(firstLaunch.unsetUserPropertyCalls, 2);
      expect(firstLaunch.setUserPropertyOnceCalls, 1);
      expect(firstLaunch.registerSuperPropertyCalls, 0);

      // Cold restart for the same user loads persisted cache and skips all redundant People calls.
      final _FakeMixpanelClient secondLaunch = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider second = MixpanelAnalyticsProvider.forClient(
        secondLaunch,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
        settings: settings,
      );

      await second.setUserProperty(name: 'theme_mode', value: 'dark');
      await second.setUserProperty(name: 'has_ever_purchased');
      await second.setUserProperty(name: 'is_creator', value: '');
      await second.setUserPropertyOnce(name: 'install_source', value: 'google_play');
      expect(secondLaunch.setUserPropertyCalls, 0);
      expect(secondLaunch.unsetUserPropertyCalls, 0);
      expect(secondLaunch.setUserPropertyOnceCalls, 0);

      // Re-setting a previously unset property sends again and removes it from persisted unset markers.
      await second.setUserProperty(name: 'has_ever_purchased', value: '1');
      expect(secondLaunch.setUserPropertyCalls, 1);

      // A different user ignores user_a's persisted cache.
      final _FakeMixpanelClient otherUserLaunch = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider otherUser = MixpanelAnalyticsProvider.forClient(
        otherUserLaunch,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_b',
        settings: settings,
      );
      await otherUser.setUserProperty(name: 'is_creator');
      expect(otherUserLaunch.unsetUserPropertyCalls, 1);

      // Logging out clears persisted cache.
      await second.setUserId(null);
      expect(settings.get<String>(MixpanelAnalyticsProvider.peopleCacheKey, defaultValue: ''), isEmpty);
    });

    test('flush is a no-op until new events or writes are queued', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.flush();
      expect(client.flushCalls, 0);

      await provider.logEvent(name: 'app_session_end');
      await provider.flush();
      await provider.flush();
      expect(client.flushCalls, 1);
    });

    test('deduplicates unchanged user properties and re-sends on value or identity changes', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
        initialUserProperties: const <String, String>{'subscription_tier': 'free', 'logged_in': '1'},
      );

      // Seeded cold-start properties skip redundant /engage + registerSuperProperties calls.
      await provider.setUserProperty(name: 'subscription_tier', value: 'free');
      await provider.setUserProperty(name: 'logged_in', value: '1');
      expect(client.registerSuperPropertyCalls, 0);
      expect(client.setUserPropertyCalls, 0);

      // Re-identifying the same user keeps the cache intact.
      await provider.setUserId('user_a');
      await provider.setUserProperty(name: 'subscription_tier', value: 'free');
      expect(client.setUserPropertyCalls, 0);

      // Changing a property sends once and deduplicates subsequent repeats.
      await provider.setUserProperty(name: 'subscription_tier', value: 'pro');
      await provider.setUserProperty(name: 'subscription_tier', value: 'pro');
      expect(client.registerSuperPropertyCalls, 1);
      expect(client.setUserPropertyCalls, 1);
      expect(client.userProperties['subscription_tier'], 'pro');

      // Account switch clears cached properties so the new user gets updated.
      await provider.setUserId('user_b');
      await provider.setUserProperty(name: 'subscription_tier', value: 'pro');
      expect(client.registerSuperPropertyCalls, 2);
      expect(client.setUserPropertyCalls, 2);

      // Logout resets Mixpanel and clears cached properties; anonymous writes only touch super properties.
      await provider.setUserId(null);
      await provider.setUserProperty(name: 'logged_in', value: '0');
      expect(client.registerSuperPropertyCalls, 3);
      expect(client.setUserPropertyCalls, 2);

      // Anonymous -> identified flushes cached anonymous properties to People.
      await provider.setUserId('user_c');
      expect(client.setUserPropertyCalls, 3);
      expect(client.userProperties['logged_in'], '0');
    });
  });
}
