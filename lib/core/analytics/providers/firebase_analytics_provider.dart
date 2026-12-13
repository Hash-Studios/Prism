import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:firebase_analytics/firebase_analytics.dart';

class FirebaseAnalyticsProvider implements AnalyticsProvider {
  FirebaseAnalyticsProvider({FirebaseAnalytics? analytics}) : _analytics = analytics ?? FirebaseAnalytics.instance;

  final FirebaseAnalytics _analytics;

  /// iOS Info.plist denies ad storage, ad user data and ad personalization by default, so Analytics reads no
  /// advertising identifier. Firebase keeps a granted value across launches, so set it on every final ATT answer.
  static Future<void> setAdConsent({required bool granted}) => FirebaseAnalytics.instance.setConsent(
    adStorageConsentGranted: granted,
    adUserDataConsentGranted: granted,
    adPersonalizationSignalsConsentGranted: granted,
  );

  /// This install's Analytics id, or null when Analytics has none yet. RevenueCat stores it to join its events.
  static Future<String?> appInstanceId() => FirebaseAnalytics.instance.appInstanceId;

  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) {
    return _analytics.logEvent(name: name, parameters: parameters.isEmpty ? null : parameters);
  }

  @override
  Future<void> setUserId(String? userId) {
    return _analytics.setUserId(id: userId);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) {
    return _analytics.setUserProperty(name: name, value: value);
  }

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object> parameters = const <String, Object>{},
  }) {
    return _analytics.logScreenView(
      screenName: screenName,
      screenClass: screenClass,
      parameters: parameters.isEmpty ? null : parameters,
    );
  }

  @override
  Future<void> flush() {
    return Future<void>.value();
  }
}
