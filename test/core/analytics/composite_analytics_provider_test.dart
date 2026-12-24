import 'dart:async';

import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/analytics_event.dart';
import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:Prism/core/analytics/providers/composite_analytics_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/recording_analytics_provider.dart';

class _ThrowingProvider implements AnalyticsProvider {
  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) =>
      Future<void>.error(StateError('boom'));

  @override
  Future<void> setUserId(String? userId) => Future<void>.error(StateError('boom'));

  @override
  Future<void> setUserProperty({required String name, String? value}) => Future<void>.error(StateError('boom'));

  @override
  Future<void> setUserPropertyOnce({required String name, String? value}) => Future<void>.error(StateError('boom'));

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object> parameters = const <String, Object>{},
  }) => Future<void>.error(StateError('boom'));

  @override
  Future<void> flush() => Future<void>.error(StateError('boom'));
}

class _PendingProvider extends RecordingAnalyticsProvider {
  final gate = Completer<void>();

  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) =>
      gate.future;
}

class _NamedTestEvent extends AnalyticsEvent {
  const _NamedTestEvent(this.eventName);

  @override
  final String eventName;

  @override
  Map<String, Object?> toWireParameters() => const <String, Object?>{};
}

void main() {
  test('a pending provider does not delay delivery to the other providers', () async {
    final slow = _PendingProvider();
    final recording = RecordingAnalyticsProvider();
    final provider = CompositeAnalyticsProvider(<AnalyticsProvider>[slow, recording]);
    var completed = false;
    final pending = provider.logEvent(name: 'wallpaper_viewed').then((_) => completed = true);
    await Future<void>.delayed(Duration.zero);
    final delivered = recording.events.map((event) => event.name).toList();
    final completedBeforeRelease = completed;
    slow.gate.complete();
    await pending;
    expect(delivered, <String>['wallpaper_viewed']);
    expect(completedBeforeRelease, isFalse);
  });

  test('continues dispatching when a provider throws', () async {
    final RecordingAnalyticsProvider recording = RecordingAnalyticsProvider();
    final CompositeAnalyticsProvider provider = CompositeAnalyticsProvider(<AnalyticsProvider>[
      _ThrowingProvider(),
      recording,
    ], logProviderFailures: false);

    await provider.logEvent(name: 'coin_earned', parameters: <String, Object>{'amount': 5});

    expect(recording.events.single.name, 'coin_earned');
    expect(recording.events.single.parameters['amount'], 5);
  });

  test('fans out all analytics operations to each provider', () async {
    final RecordingAnalyticsProvider first = RecordingAnalyticsProvider();
    final RecordingAnalyticsProvider second = RecordingAnalyticsProvider();
    final CompositeAnalyticsProvider provider = CompositeAnalyticsProvider(<AnalyticsProvider>[
      first,
      second,
    ], logProviderFailures: false);

    await provider.logEvent(name: 'paywall_result', parameters: <String, Object>{'result': 'success'});
    await provider.setUserId('u_1');
    await provider.setUserProperty(name: 'subscription_tier', value: 'pro');
    await provider.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W51');
    await provider.logScreenView(
      screenName: 'home',
      screenClass: 'HomeRoute',
      parameters: <String, Object>{'from_push': 1},
    );
    await provider.flush();

    const List<String> expectedCalls = <String>[
      'log_event',
      'set_user_id',
      'set_user_property',
      'set_user_property_once',
      'log_screen_view',
      'flush',
    ];
    expect(first.calls, expectedCalls);
    expect(second.calls, expectedCalls);
    expect(first.userIds.single, 'u_1');
    expect(first.userProperties['subscription_tier'], 'pro');
    expect(first.onceUserProperties['install_cohort_week'], '2026-W51');
  });

  group('ProviderBackedAppAnalytics', () {
    test('uses dynamic sessionIdProvider when supplied and supports setUserPropertyOnce', () async {
      final RecordingAnalyticsProvider provider = RecordingAnalyticsProvider();
      String sessionId = 'session_1';
      final ProviderBackedAppAnalytics analytics = ProviderBackedAppAnalytics(
        provider: provider,
        sessionIdProvider: () => sessionId,
      );

      await analytics.track(const _NamedTestEvent('wallpaper_viewed'));
      sessionId = 'session_2';
      await analytics.logScreenView(screenName: 'HomeFeed');
      await analytics.setUserPropertyOnce(name: 'installCohortWeek', value: '2026-W51');
      await analytics.setUserPropertyOnce(name: '   ', value: 'ignored');

      expect(provider.events.single.parameters['analytics_session_id'], 'session_1');
      expect(provider.screenViews.single.parameters['analytics_session_id'], 'session_2');
      expect(provider.onceUserProperties, <String, String?>{'install_cohort_week': '2026-W51'});
    });

    test('auto-flushes after critical terminal events and skips auto-flush for routine events', () async {
      final RecordingAnalyticsProvider provider = RecordingAnalyticsProvider();
      final ProviderBackedAppAnalytics analytics = ProviderBackedAppAnalytics(provider: provider);

      await analytics.track(const _NamedTestEvent('wallpaper_viewed'));
      expect(provider.calls.where((String call) => call == 'flush'), isEmpty);

      for (final String criticalName in const <String>[
        'purchase_verified',
        'subscription_conversion',
        'account_delete_completed',
        'app_session_end',
      ]) {
        await analytics.track(_NamedTestEvent(criticalName));
      }
      await Future<void>.delayed(Duration.zero);

      expect(provider.calls.where((String call) => call == 'flush'), hasLength(4));
    });
  });
}
