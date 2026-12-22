import 'package:Prism/core/analytics/providers/firebase_analytics_provider.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

class _LoggedEvent {
  const _LoggedEvent({required this.name, required this.parameters});

  final String name;
  final Map<String, Object>? parameters;
}

class _LoggedScreenView {
  const _LoggedScreenView({required this.screenName, required this.screenClass, required this.parameters});

  final String? screenName;
  final String? screenClass;
  final Map<String, Object>? parameters;
}

class _FakeFirebaseAnalytics extends Fake implements FirebaseAnalytics {
  final List<_LoggedEvent> events = <_LoggedEvent>[];
  final List<_LoggedScreenView> screenViews = <_LoggedScreenView>[];
  final List<MapEntry<String, String?>> userProperties = <MapEntry<String, String?>>[];
  final List<String?> userIds = <String?>[];

  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
    List<AnalyticsEventItem>? items,
    AnalyticsCallOptions? callOptions,
  }) async {
    events.add(_LoggedEvent(name: name, parameters: parameters));
  }

  @override
  Future<void> logScreenView({
    String? screenClass,
    String? screenName,
    Map<String, Object>? parameters,
    AnalyticsCallOptions? callOptions,
  }) async {
    screenViews.add(_LoggedScreenView(screenName: screenName, screenClass: screenClass, parameters: parameters));
  }

  @override
  Future<void> setUserProperty({
    required String name,
    required String? value,
    AnalyticsCallOptions? callOptions,
  }) async {
    userProperties.add(MapEntry<String, String?>(name, value));
  }

  @override
  Future<void> setUserId({String? id, AnalyticsCallOptions? callOptions}) async {
    userIds.add(id);
  }
}

void main() {
  group('FirebaseAnalyticsProvider', () {
    test('truncates string event parameter values to 100 chars while preserving numbers', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      await provider.logEvent(
        name: 'wallpaper_viewed',
        parameters: <String, Object>{'long_value': 'a' * 150, 'duration_ms': 4200, 'exact_100': 'b' * 100},
      );

      final Map<String, Object> params = fake.events.single.parameters!;
      expect((params['long_value']! as String).length, 100);
      expect(params['duration_ms'], 4200);
      expect(params['exact_100'], 'b' * 100);
    });

    test('caps event parameters at 25 entries and preserves priority context keys', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      final Map<String, Object> overflowParams = <String, Object>{
        for (int i = 0; i < 30; i++) 'extra_key_$i': 'v$i',
        'analytics_session_id': 'sess_1',
        'analytics_schema_version': 2,
        'screen_name': 'wallpaper_detail',
        'screen_class': 'WallpaperDetailRoute',
        'result': 'success',
        'source': 'home_feed',
        'duration_ms': 1234,
      };

      await provider.logEvent(name: 'wallpaper_set', parameters: overflowParams);

      final Map<String, Object> params = fake.events.single.parameters!;
      expect(params.length, 25);
      expect(params['analytics_session_id'], 'sess_1');
      expect(params['analytics_schema_version'], 2);
      expect(params['screen_name'], 'wallpaper_detail');
      expect(params['screen_class'], 'WallpaperDetailRoute');
      expect(params['result'], 'success');
      expect(params['source'], 'home_feed');
      expect(params['duration_ms'], 1234);
    });

    test('truncates event name and parameter names to 40 chars', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      await provider.logEvent(name: 'e' * 50, parameters: <String, Object>{'p' * 50: 'ok'});

      expect(fake.events.single.name.length, 40);
      expect(fake.events.single.parameters!.keys.single.length, 40);
    });

    test('enforces GA4 limits on logScreenView including reserved screen slots', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      final Map<String, Object> extraParams = <String, Object>{
        for (int i = 0; i < 30; i++) 'extra_$i': 'v$i',
        'analytics_session_id': 'sess_2',
        'analytics_schema_version': 2,
      };

      await provider.logScreenView(screenName: 's' * 140, screenClass: 'c' * 140, parameters: extraParams);

      final _LoggedScreenView view = fake.screenViews.single;
      expect(view.screenName!.length, 100);
      expect(view.screenClass!.length, 100);
      // 23 extra params + screen_name + screen_class = 25 total GA4 params.
      expect(view.parameters!.length, 23);
      expect(view.parameters!['analytics_session_id'], 'sess_2');
      expect(view.parameters!['analytics_schema_version'], 2);
    });

    test('truncates user property names to 24 chars and values to 36 chars', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      await provider.setUserProperty(name: 'n' * 30, value: 'v' * 50);
      await provider.setUserProperty(name: 'valid_prop');
      await provider.setUserProperty(name: '   ', value: 'ignored');

      expect(fake.userProperties, hasLength(2));
      expect(fake.userProperties[0].key.length, 24);
      expect(fake.userProperties[0].value!.length, 36);
      expect(fake.userProperties[1].key, 'valid_prop');
      expect(fake.userProperties[1].value, isNull);
    });

    test('setUserPropertyOnce sets once with GA4 truncation and deduplicates repeats', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      await provider.setUserPropertyOnce(name: 'install_cohort_week_extra_long', value: 'w' * 50);
      await provider.setUserPropertyOnce(name: 'install_cohort_week_extra_long', value: 'second_value');
      await provider.setUserPropertyOnce(name: 'install_source');
      await provider.setUserPropertyOnce(name: 'install_source', value: '   ');
      await provider.setUserPropertyOnce(name: 'install_source', value: 'organic');

      expect(fake.userProperties, hasLength(2));
      expect(fake.userProperties[0].key, 'install_cohort_week_extr');
      expect(fake.userProperties[0].value, 'w' * 36);
      expect(fake.userProperties[1].key, 'install_source');
      expect(fake.userProperties[1].value, 'organic');
    });

    test('forwards setUserId', () async {
      final _FakeFirebaseAnalytics fake = _FakeFirebaseAnalytics();
      final FirebaseAnalyticsProvider provider = FirebaseAnalyticsProvider(analytics: fake);

      await provider.setUserId('u_123');
      await provider.setUserId(null);

      expect(fake.userIds, <String?>['u_123', null]);
    });
  });
}
