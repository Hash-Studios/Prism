import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/analytics_event.dart';

class FakeAppAnalytics implements AppAnalytics {
  final List<AnalyticsEvent> events = <AnalyticsEvent>[];
  final List<String?> userIds = <String?>[];
  final List<MapEntry<String, String?>> userProperties = <MapEntry<String, String?>>[];
  final List<MapEntry<String, String?>> onceUserProperties = <MapEntry<String, String?>>[];

  @override
  Future<void> flush() async {}

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object?>? parameters,
  }) async {}

  @override
  Future<void> setUserId(String? userId) async {
    userIds.add(userId);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    userProperties.add(MapEntry<String, String?>(name, value));
  }

  @override
  Future<void> setUserPropertyOnce({required String name, String? value}) async {
    onceUserProperties.add(MapEntry<String, String?>(name, value));
  }

  @override
  Future<void> track(AnalyticsEvent event) async {
    events.add(event);
  }
}
