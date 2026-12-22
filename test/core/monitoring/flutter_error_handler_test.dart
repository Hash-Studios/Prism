import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/monitoring/flutter_error_handler.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

void main() {
  late FlutterExceptionHandler? originalFlutterErrorHandler;
  late AppAnalytics originalAnalytics;

  setUp(() {
    originalFlutterErrorHandler = FlutterError.onError;
    originalAnalytics = AnalyticsRuntime.instance;
  });

  tearDown(() {
    FlutterError.onError = originalFlutterErrorHandler;
    AnalyticsRuntime.instance = originalAnalytics;
  });

  test('installed framework handler reports a nonfatal typed error event with error_type', () {
    final recorder = FakeAppAnalytics();
    AnalyticsRuntime.instance = recorder;
    installFlutterFrameworkErrorHandler();

    FlutterError.reportError(
      FlutterErrorDetails(
        exception: StateError('framework failure'),
        stack: StackTrace.current,
        library: 'test library',
      ),
    );

    expect(recorder.events, hasLength(1));
    expect(recorder.events.single, isA<AppErrorEvent>());
    expect(recorder.events.single.eventName, 'app_error');
    expect(recorder.events.single.toWireParameters(), <String, Object?>{
      'error_source': 'flutter_framework',
      'error_type': 'state_error',
    });
  });

  test('installed framework handler includes active screen_name when route observer is active', () {
    final recorder = FakeAppAnalytics();
    AnalyticsRuntime.instance = recorder;
    final observer = AnalyticsRouteObserver(
      onScreenView: ({required String screenName, String? screenClass, Map<String, Object?>? parameters}) async {},
      observeLifecycle: false,
      registerAsActive: true,
    );
    addTearDown(observer.dispose);
    observer.trackSyntheticScreen(screenName: 'dashboard_home');
    installFlutterFrameworkErrorHandler();

    FlutterError.reportError(
      FlutterErrorDetails(
        exception: FormatException('bad payload'),
        stack: StackTrace.current,
        library: 'test library',
      ),
    );

    expect(recorder.events, hasLength(1));
    expect(recorder.events.single.toWireParameters(), <String, Object?>{
      'error_source': 'flutter_framework',
      'error_type': 'format_error',
      'screen_name': 'dashboard_home',
    });
  });
}
