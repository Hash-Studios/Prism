import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

void main() {
  final BufferedAppAnalytics outsideWidgetZone = BufferedAppAnalytics();
  testWidgets('first dispatch uses the caller test zone', (WidgetTester tester) async {
    final _RecordingAnalytics target = _RecordingAnalytics();
    outsideWidgetZone.attach(target);
    outsideWidgetZone.track(const OnboardingStartedEvent());
    await tester.pump();
    expect(target.events, hasLength(1));
    outsideWidgetZone.dispose();
  });

  test('failed dispatch is contained and later events retain order', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    final _FailingAnalytics target = _FailingAnalytics();
    buffer.attach(target);
    await buffer.track(const OnboardingStartedEvent());
    await buffer.track(const TermsAcceptedEvent());
    expect(target.events.map((AnalyticsEvent event) => event.eventName), <String>['terms_accepted']);
  });

  test('replacement restores identity, properties, and once-properties for captured facade', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    buffer.attach(_RecordingAnalytics());
    await buffer.setUserId('first');
    await buffer.setUserProperty(name: 'logged_in', value: '1');
    await buffer.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W51');
    await buffer.setUserPropertyOnce(name: 'install_cohort_week', value: '2026-W52');
    final _RecordingAnalytics replacement = _RecordingAnalytics();
    buffer.attach(replacement);
    await buffer.track(const TermsAcceptedEvent());
    expect(replacement.calls, <String>['identify:first', 'terms_accepted:first']);
    expect(replacement.userProperties, isNotEmpty);
    expect(replacement.onceUserProperties.single.key, 'install_cohort_week');
    expect(replacement.onceUserProperties.single.value, '2026-W51');
  });

  test('replays early events in identity order and captured references remain usable', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    await buffer.track(const OnboardingStartedEvent());
    await buffer.setUserId('first');
    await buffer.track(const TermsAcceptedEvent());
    await buffer.setUserId(null);
    await buffer.track(const BrowseAsGuestTappedEvent());
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.track(const OnboardingStartedEvent());
    await buffer.flush();
    expect(target.calls, <String>[
      'onboarding_started:guest',
      'identify:first',
      'terms_accepted:first',
      'identify:guest',
      'browse_as_guest_tapped:guest',
      'onboarding_started:guest',
    ]);
  });

  test('overflow drops oldest expiring events while preserving identity and newest events', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(capacity: 32);
    await buffer.setUserId('first');
    for (int i = 0; i < 40; i++) {
      await buffer.track(CategoryOpenedEvent(category: 'cat_$i', entry: 'home'));
    }
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    // 1 identity call + 31 newest events = 32 capacity.
    expect(target.events, hasLength(31));
    expect((target.events.first as CategoryOpenedEvent).category, 'cat_9');
    expect((target.events.last as CategoryOpenedEvent).category, 'cat_39');
    expect(
      target.calls.where((String call) => call.startsWith('category_opened')),
      everyElement('category_opened:first'),
    );
  });

  test('a buffer full of property writes keeps session boundaries in order around identity changes', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(capacity: 32);
    await buffer.setUserId('first');
    await buffer.setUserProperty(name: 'tier', value: 'free');
    await buffer.track(
      const AppSessionStartEvent(
        launchType: SessionLaunchTypeValue.cold,
        entrySource: SessionEntrySourceValue.launcher,
        sessionNumber: 1,
        daysSinceInstall: 0,
      ),
    );
    await buffer.setUserId('second');
    for (int i = 0; i < 80; i++) {
      await buffer.setUserProperty(name: 'tier', value: 'tier_$i');
    }
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    expect(target.calls, <String>['identify:first', 'app_session_start:first', 'identify:second']);
    expect(target.eventTiers, <String?>['free'], reason: 'the start keeps the tier set before it');
    expect(target.userProperties.last.value, 'tier_79');
  });

  test('a full buffer keeps the first value of a once-property', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(capacity: 32);
    for (int i = 0; i < 40; i++) {
      await buffer.setUserPropertyOnce(name: 'install_cohort_week', value: 'week_$i');
    }
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    expect(target.onceUserProperties.first.value, 'week_0');
  });

  test('expired startup events are dropped and identity survives', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(maxAge: Duration.zero);
    await buffer.setUserId('first');
    await buffer.track(const OnboardingStartedEvent());
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    expect(target.events, isEmpty);
    expect(target.userIds, <String?>['first']);
  });

  test('expired startup calls do not discard fresh events or screens', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(maxAge: const Duration(seconds: 1));
    await buffer.track(const OnboardingStartedEvent());
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await buffer.track(const TermsAcceptedEvent());
    await buffer.logScreenView(screenName: 'fresh_screen');
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    expect(target.events.map((AnalyticsEvent event) => event.eventName), <String>['terms_accepted']);
    expect(target.screens, <String>['fresh_screen']);
  });

  test('expired state replays before fresh events and later account changes', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics(maxAge: const Duration(seconds: 1));
    await buffer.setUserId('first');
    await buffer.setUserProperty(name: 'tier', value: 'free');
    await buffer.track(const OnboardingStartedEvent());
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await buffer.track(const TermsAcceptedEvent());
    await buffer.setUserId('second');
    await buffer.setUserProperty(name: 'tier', value: 'premium');
    await buffer.track(const BrowseAsGuestTappedEvent());
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.flush();
    expect(target.calls, <String>[
      'identify:first',
      'terms_accepted:first',
      'identify:second',
      'browse_as_guest_tapped:second',
    ]);
    expect(target.eventTiers, <String?>['free', 'premium']);
  });

  test('all property writes reach attached provider while replacement retention holds up to 64 properties', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    for (int i = 0; i < 70; i++) {
      await buffer.setUserProperty(name: 'property_$i', value: '$i');
    }
    expect(target.userProperties, hasLength(70));
    final _RecordingAnalytics replacement = _RecordingAnalytics();
    buffer.attach(replacement);
    await buffer.flush();
    expect(replacement.userProperties, hasLength(64));
    expect(replacement.userProperties.first.key, 'property_6');
    expect(replacement.userProperties.last.key, 'property_69');
  });

  test('retains all 25 Firebase user properties without eviction on replacement', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    buffer.attach(_RecordingAnalytics());
    for (int i = 0; i < 25; i++) {
      await buffer.setUserProperty(name: 'prop_$i', value: 'val_$i');
    }
    final _RecordingAnalytics replacement = _RecordingAnalytics();
    buffer.attach(replacement);
    await buffer.flush();
    expect(replacement.userProperties, hasLength(25));
  });

  test('signed in account changes reset before identifying and signout resets once', () async {
    final _RecordingAnalytics target = _RecordingAnalytics();
    final AnalyticsIdentitySync sync = AnalyticsIdentitySync(analytics: target);
    Future<void> identity(String userId) => sync.sync(
      loggedIn: userId.isNotEmpty,
      userId: userId,
      subscriptionTier: 'free',
      isPremium: false,
      sourceTag: 'test',
    );
    await identity('first');
    await identity('second');
    await identity('');
    await identity('');
    expect(target.userIds, <String?>['first', null, 'second', null]);
  });

  test('dispose cancels buffered startup data', () async {
    final BufferedAppAnalytics buffer = BufferedAppAnalytics();
    await buffer.track(const OnboardingStartedEvent());
    buffer.dispose();
    final _RecordingAnalytics target = _RecordingAnalytics();
    buffer.attach(target);
    await buffer.track(const TermsAcceptedEvent());
    expect(target.events, isEmpty);
  });
}

class _FailingAnalytics extends FakeAppAnalytics {
  @override
  Future<void> track(AnalyticsEvent event) {
    if (event is OnboardingStartedEvent) throw StateError('SDK unavailable');
    return super.track(event);
  }
}

class _RecordingAnalytics extends FakeAppAnalytics {
  final List<String> calls = <String>[];
  final List<String?> eventTiers = <String?>[];
  final List<String> screens = <String>[];
  String _identity = 'guest';
  String? _tier;

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object?>? parameters,
  }) async {
    screens.add(screenName);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    if (name == 'tier') _tier = value;
    await super.setUserProperty(name: name, value: value);
  }

  @override
  Future<void> setUserId(String? userId) async {
    _identity = userId ?? 'guest';
    calls.add('identify:$_identity');
    await super.setUserId(userId);
  }

  @override
  Future<void> track(AnalyticsEvent event) async {
    calls.add('${event.eventName}:$_identity');
    eventTiers.add(_tier);
    await super.track(event);
  }
}
