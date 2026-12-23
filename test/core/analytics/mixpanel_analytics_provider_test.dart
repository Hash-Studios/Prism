import 'package:Prism/core/analytics/providers/mixpanel_analytics_provider.dart';
import 'package:flutter_test/flutter_test.dart';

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
  Future<void> flush() async {}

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

    test('anonymous users only register super properties and flush to People on identify', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.setUserProperty(name: 'theme_mode', value: 'dark');
      await provider.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W51');
      await provider.setUserProperty(name: ' ', value: 'ignored');

      expect(client.superProperties, <String, Object>{'theme_mode': 'dark'});
      expect(client.onceSuperProperties, <String, Object>{'install_cohort_week': '2026-W51'});
      expect(client.setUserPropertyCalls, 0);
      expect(client.setUserPropertyOnceCalls, 0);

      // Identifying flushes cached properties to People.
      await provider.setUserId('user_123');

      expect(client.userProperties, <String, Object>{'theme_mode': 'dark'});
      expect(client.onceUserProperties, <String, Object>{'install_cohort_week': '2026-W51'});
      expect(client.setUserPropertyCalls, 1);
      expect(client.setUserPropertyOnceCalls, 1);

      // Repeating already-flushed properties is deduplicated.
      await provider.setUserProperty(name: 'theme_mode', value: 'dark');
      await provider.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W52');
      expect(client.setUserPropertyCalls, 1);
      expect(client.setUserPropertyOnceCalls, 1);
    });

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

    test('null or empty value clears super property and unsets People property when identified', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(
        client,
        hasIdentifiedUser: true,
        identifiedUserId: 'user_a',
        initialUserProperties: const <String, String>{'trial_status': 'active'},
      );

      await provider.setUserProperty(name: 'trial_status');
      expect(client.unregisteredSuperProperties, <String>['trial_status']);
      expect(client.unsetUserProperties, <String>['trial_status']);

      // Repeated null/empty clear is deduplicated.
      await provider.setUserProperty(name: 'trial_status', value: '');
      expect(client.unregisterSuperPropertyCalls, 1);
      expect(client.unsetUserPropertyCalls, 1);

      // Re-setting the previous value after clearing dispatches again.
      await provider.setUserProperty(name: 'trial_status', value: 'active');
      expect(client.registerSuperPropertyCalls, 1);
      expect(client.setUserPropertyCalls, 1);
      expect(client.userProperties['trial_status'], 'active');
    });

    test('clearing property while anonymous unregisters super property without touching People', () async {
      final _FakeMixpanelClient client = _FakeMixpanelClient();
      final MixpanelAnalyticsProvider provider = MixpanelAnalyticsProvider.forClient(client);

      await provider.setUserProperty(name: 'trial_status', value: 'active');
      await provider.setUserProperty(name: 'trial_status', value: '');

      expect(client.superProperties.containsKey('trial_status'), isFalse);
      expect(client.unregisteredSuperProperties, <String>['trial_status']);
      expect(client.unsetUserPropertyCalls, 0);

      // Cleared property is not flushed to People when later identified.
      await provider.setUserId('user_1');
      expect(client.userProperties.containsKey('trial_status'), isFalse);
    });

    test('setUserPropertyOnce registers super property once and People setOnce when identified', () async {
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

      expect(client.registerSuperPropertyOnceCalls, 1);
      expect(client.setUserPropertyOnceCalls, 1);
      expect(client.onceSuperProperties, <String, Object>{'install_source': 'organic'});
      expect(client.onceUserProperties, <String, Object>{'install_source': 'organic'});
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
