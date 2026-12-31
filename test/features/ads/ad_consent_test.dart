import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/ritual_probe.dart';

void main() {
  setUp(AnalyticsRuntime.reset);
  tearDown(AnalyticsRuntime.reset);

  test('asks for an update, shows the form if required, then reports canRequestAds', () async {
    final steps = <String>[];
    final consent = AdConsent(
      requestInfoUpdate: () async => steps.add('update'),
      showFormIfRequired: () async => steps.add('form'),
      canRequestAds: () async {
        steps.add('can');
        return true;
      },
    );

    expect(await consent.ensure(), isTrue);
    expect(steps, <String>['update', 'form', 'can']);
  });

  test('runs once per session while consent is granted', () async {
    var updates = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async => updates++,
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
    );

    await consent.ensure();
    await consent.ensure();

    expect(updates, 1);
  });

  test('a failed update falls back to the stored consent and never throws', () async {
    final consent = AdConsent(
      requestInfoUpdate: () async => throw StateError('offline'),
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
    );

    expect(await consent.ensure(), isTrue);
  });

  test('a refusal is retried on the next call', () async {
    var updates = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async => updates++,
      showFormIfRequired: () async {},
      canRequestAds: () async => updates > 1,
    );

    expect(await consent.ensure(), isFalse);
    await pumpEventQueue();
    expect(await consent.ensure(), isTrue);
    expect(updates, 2);
  });

  test('an update that never answers is cut off by the timeout', () async {
    final consent = AdConsent(
      requestInfoUpdate: () => Completer<void>().future,
      showFormIfRequired: () async {},
      canRequestAds: () async => false,
      updateTimeout: const Duration(milliseconds: 10),
    );

    expect(await consent.ensure(), isFalse);
  });

  group('privacy options', () {
    test('privacyOptionsRequired reports what the consent form says', () async {
      final required = AdConsent(privacyOptionsRequired: () async => true);
      final notRequired = AdConsent(privacyOptionsRequired: () async => false);

      expect(await required.privacyOptionsRequired(), isTrue);
      expect(await notRequired.privacyOptionsRequired(), isFalse);
    });

    test('privacyOptionsRequired is false when the status cannot be read', () async {
      final consent = AdConsent(privacyOptionsRequired: () async => throw StateError('no plugin'));

      expect(await consent.privacyOptionsRequired(), isFalse);
    });

    test('showPrivacyOptions opens the form', () async {
      var opened = 0;
      final consent = AdConsent(showPrivacyOptions: () async => opened++);

      await consent.showPrivacyOptions();

      expect(opened, 1);
    });

    test('showPrivacyOptions never throws', () async {
      final consent = AdConsent(showPrivacyOptions: () async => throw StateError('form failed'));

      await consent.showPrivacyOptions();
    });
  });

  test('privacy options wait for a final tracking answer', () async {
    final answer = Completer<bool>();
    var opened = 0;
    final consent = AdConsent(requestTracking: () => answer.future, showPrivacyOptions: () async => opened++);

    final opening = consent.showPrivacyOptions();
    await pumpEventQueue();
    expect(opened, 0);
    answer.complete(false);
    await opening;
    expect(opened, 1);
    expect(consent.nonPersonalizedAds, isTrue);
  });

  test('privacy options do not open without a final tracking answer', () async {
    var opened = 0;
    final consent = AdConsent(
      requestTracking: () async => throw StateError('notDetermined'),
      showPrivacyOptions: () async => opened++,
    );

    await consent.showPrivacyOptions();
    expect(opened, 0);
    expect(consent.privacyOptionsOpen, isFalse);
  });

  testWidgets('a late timed-out tracking answer cannot overwrite a newer denial', (tester) async {
    final lateAnswer = Completer<bool>();
    var attempts = 0;
    final consent = AdConsent(requestTracking: () => attempts++ == 0 ? lateAnswer.future : Future<bool>.value(false));

    bool? firstResult;
    unawaited(consent.requestTracking().then((value) => firstResult = value));
    await tester.pump();
    await tester.pump(const Duration(seconds: 13));
    expect(firstResult, isFalse);
    expect(await consent.requestTracking(), isTrue);
    expect(consent.nonPersonalizedAds, isTrue);

    lateAnswer.complete(true);
    await tester.pump();
    expect(consent.nonPersonalizedAds, isTrue);
  });

  test('ads wait for the tracking answer, and tracking is asked only once', () async {
    final steps = <String>[];
    final answer = Completer<bool>();
    final consent = AdConsent(
      requestInfoUpdate: () async => steps.add('update'),
      showFormIfRequired: () async => steps.add('form'),
      canRequestAds: () async {
        steps.add('can');
        return true;
      },
      requestTracking: () {
        steps.add('tracking');
        return answer.future;
      },
    );

    final ensured = consent.ensure();
    final shown = consent.canShow();
    await pumpEventQueue();
    expect(steps, isNot(contains('can')));

    answer.complete(true);
    expect(await ensured, isTrue);
    expect(await shown, isTrue);
    expect(steps.where((step) => step == 'tracking'), hasLength(1));
  });

  test('a hold stops the tracking request and the ads, and the next call checks again', () async {
    final DateTime until = DateTime.utc(2027, 1, 3);
    DateTime? hold = until;
    int asked = 0;
    final List<DateTime> held = <DateTime>[];
    final consent = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      requestTracking: () async {
        asked++;
        return true;
      },
      trackingHoldUntil: () async => hold,
      holdTracking: (DateTime value) async {
        held.add(value);
        return null;
      },
    );

    expect(await consent.ensure(), isFalse);
    expect(await consent.trackingAnswer(), isNull);
    expect(asked, 0);
    expect(held, everyElement(until));
    expect(held, isNotEmpty);

    hold = null;
    await pumpEventQueue();
    expect(await consent.ensure(), isTrue);
    expect(asked, 1);
  });

  group('on a new iOS install', () {
    const MethodChannel channel = MethodChannel('prism/tracking');
    final DateTime installedAt = DateTime.now().toUtc();
    late List<MethodCall> calls;
    late Completer<void> remoteConfig;

    AdConsent newInstall() => AdConsent(
      trackingHoldUntil: () =>
          AdConsent.ritualHoldUntil(installedAt: installedAt, remoteConfigSettled: remoteConfig.future),
    );

    setUp(() {
      final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      calls = <MethodCall>[];
      remoteConfig = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'request' ? 'denied' : null;
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
    });

    test('nothing asks until Remote Config is known, then the ritual holds the prompt', () async {
      registerRitualProbe(SettingsLocalDataSource(InMemoryLocalStore()));
      First48hRitualConfig.enabledOverride = false;
      final Future<bool> asked = newInstall().requestTracking();
      await pumpEventQueue();
      expect(calls, isEmpty);

      First48hRitualConfig.enabledOverride = true;
      remoteConfig.complete();
      expect(await asked, isFalse);
      expect(calls.single.method, 'hold');
      final int untilMs = (calls.single.arguments as Map<Object?, Object?>)['untilMs']! as int;
      final int expected = installedAt.add(const Duration(hours: 72)).millisecondsSinceEpoch;
      expect(untilMs, closeTo(expected, 60000));
    });

    test('a hold keeps the answer that iOS already has', () async {
      // The prompt showed on the first launch, because Remote Config was late.
      registerRitualProbe(SettingsLocalDataSource(InMemoryLocalStore()));
      remoteConfig.complete();
      for (final (String? stored, bool? answer) in <(String?, bool?)>[
        ('authorized', true),
        ('denied', false),
        ('restricted', false),
        (null, null),
      ]) {
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call);
          return stored;
        });
        final AdConsent consent = AdConsent(
          trackingHoldUntil: () =>
              AdConsent.ritualHoldUntil(installedAt: installedAt, remoteConfigSettled: remoteConfig.future),
          requestInfoUpdate: () async {},
          showFormIfRequired: () async {},
          canRequestAds: () async => true,
          privacyOptionsRequired: () async => true,
          allowAdIdentifiers: ({required bool allowed}) async {},
        );

        expect(await consent.trackingAnswer(), answer, reason: '$stored');
        expect(await consent.ensure(), answer != null, reason: '$stored');
        expect(await consent.privacyOptionsRequired(), answer != null, reason: '$stored');
        expect(consent.nonPersonalizedAds, answer != true, reason: '$stored');
      }
      expect(calls.map((call) => call.method), everyElement('hold'));
    });

    test('with the ritual off, the prompt shows', () async {
      remoteConfig.complete();
      expect(await newInstall().requestTracking(), isTrue);
      expect(calls.single.method, 'request');
    });

    test('with the ritual off, the prompt shows also when the ritual is registered, as in the app', () async {
      registerRitualProbe(SettingsLocalDataSource(InMemoryLocalStore()));
      First48hRitualConfig.enabledOverride = false;
      remoteConfig.complete();
      expect(await newInstall().requestTracking(), isTrue);
      expect(calls.single.method, 'request');
    });
  });

  testWidgets('the prompt shows after 8 seconds when Remote Config never answers', (tester) async {
    const MethodChannel channel = MethodChannel('prism/tracking');
    final List<String> calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 'denied';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final consent = AdConsent(
      trackingHoldUntil: () =>
          AdConsent.ritualHoldUntil(installedAt: DateTime.now(), remoteConfigSettled: Completer<void>().future),
      allowAdIdentifiers: ({required bool allowed}) async {},
    );

    bool? answered;
    unawaited(consent.requestTracking().then((value) => answered = value));
    await tester.pump(const Duration(seconds: 7));
    expect(calls, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(calls, <String>['request']);
    expect(answered, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('a failed tracking request refuses ads and can be retried', () async {
    var attempts = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      requestTracking: () async {
        if (attempts++ == 0) throw StateError('no channel');
        return true;
      },
    );

    expect(await consent.ensure(), isFalse);
    await pumpEventQueue();
    expect(await consent.ensure(), isTrue);
    expect(await consent.canShow(), isTrue);
    expect(attempts, 2);
  });

  testWidgets('pending tracking times out and a later request can succeed', (tester) async {
    final firstAttempt = Completer<bool>();
    var attempts = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      requestTracking: () {
        attempts++;
        return attempts == 1 ? firstAttempt.future : Future<bool>.value(true);
      },
    );

    bool? ensuredResult;
    bool? shownResult;
    unawaited(consent.ensure().then((value) => ensuredResult = value));
    unawaited(consent.canShow().then((value) => shownResult = value));
    await tester.pump();
    await tester.pump(const Duration(seconds: 13));

    expect(ensuredResult, isFalse);
    expect(shownResult, isFalse);
    firstAttempt.complete(true);
    await tester.pump();
    expect(await consent.ensure(), isTrue);
    expect(await consent.canShow(), isTrue);
    expect(attempts, 2);
  });

  testWidgets('an unresolved tracking status is retryable on iOS', (tester) async {
    const channel = MethodChannel('prism/tracking');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final statuses = <Object?>['notDetermined', 'authorized', null, 'authorized', 'unknown', 'authorized'];
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async => statuses[attempts++]);

      for (final status in <Object?>['notDetermined', null, 'unknown']) {
        final consent = AdConsent(
          requestInfoUpdate: () async {},
          showFormIfRequired: () async {},
          canRequestAds: () async => true,
        );

        expect(await consent.ensure(), isFalse, reason: 'status: $status');
        await tester.pump();
        expect(await consent.ensure(), isTrue, reason: 'retry after $status');
      }
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('denied and restricted tracking statuses are terminal on iOS', (tester) async {
    const channel = MethodChannel('prism/tracking');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      for (final status in <String>['denied', 'restricted']) {
        messenger.setMockMethodCallHandler(channel, (call) async => status);
        final consent = AdConsent(
          requestInfoUpdate: () async {},
          showFormIfRequired: () async {},
          canRequestAds: () async => true,
        );

        expect(await consent.ensure(), isTrue, reason: 'status: $status');
      }
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('missing tracking plugin refuses ads promptly and can be retried', (tester) async {
    const channel = MethodChannel('prism/tracking');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      messenger.setMockMethodCallHandler(channel, (_) async => throw MissingPluginException());
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
      );

      expect(await consent.ensure(), isFalse);
      messenger.setMockMethodCallHandler(channel, (call) async => 'authorized');
      await tester.pump();
      expect(await consent.ensure(), isTrue);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('UMP form does not start while tracking is pending', () async {
    final steps = <String>[];
    final tracking = Completer<bool>();
    final consent = AdConsent(
      requestInfoUpdate: () async => steps.add('update'),
      showFormIfRequired: () async => steps.add('form'),
      canRequestAds: () async => true,
      requestTracking: () {
        steps.add('tracking');
        return tracking.future;
      },
    );

    final ensured = consent.ensure();
    await pumpEventQueue();

    expect(steps, <String>['tracking']);
    tracking.complete(true);
    expect(await ensured, isTrue);
    expect(steps, <String>['tracking', 'update', 'form']);
  });

  test('an ensure started before privacy options cannot return true afterward', () async {
    final update = Completer<void>();
    final consent = AdConsent(
      requestInfoUpdate: () => update.future,
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      showPrivacyOptions: () async {},
    );

    final ensured = consent.ensure();
    await pumpEventQueue();
    await consent.showPrivacyOptions();
    update.complete();

    expect(await ensured, isFalse);
  });

  test('an ads query overlapping privacy options cannot return true afterward', () async {
    final adsQuery = Completer<bool>();
    var queries = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () {
        queries++;
        return queries == 1 ? adsQuery.future : Future<bool>.value(true);
      },
      showPrivacyOptions: () async {},
    );

    final ensured = consent.ensure();
    await pumpEventQueue();
    await consent.showPrivacyOptions();
    adsQuery.complete(true);

    expect(await ensured, isFalse);
    await pumpEventQueue();
    expect(await consent.ensure(), isTrue);
    expect(queries, 2);
  });

  test('ensure refuses to run while privacy options are open', () async {
    final privacyForm = Completer<void>();
    var updates = 0;
    final consent = AdConsent(
      requestInfoUpdate: () async => updates++,
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      showPrivacyOptions: () => privacyForm.future,
    );

    final opening = consent.showPrivacyOptions();
    expect(await consent.ensure(), isFalse);
    expect(updates, 0);
    privacyForm.complete();
    await opening;
  });

  group('before a final ATT answer', () {
    AdConsent build(List<String> steps, Completer<bool> answer) => AdConsent(
      requestInfoUpdate: () async => steps.add('ump-update'),
      showFormIfRequired: () async => steps.add('ump-form'),
      canRequestAds: () async {
        steps.add('can-request-ads');
        return true;
      },
      requestTracking: () {
        steps.add('tracking');
        return answer.future;
      },
      allowAdIdentifiers: ({required bool allowed}) async => steps.add('ad-identifiers:$allowed'),
    );

    test('no UMP call, no ad request check and no advertising identifier', () async {
      final steps = <String>[];
      final answer = Completer<bool>();
      final consent = build(steps, answer);

      final ensured = consent.ensure();
      final shown = consent.canShow();
      await pumpEventQueue();

      expect(steps, <String>['tracking']);
      expect(consent.nonPersonalizedAds, isTrue);

      answer.complete(false);
      expect(await ensured, isTrue);
      expect(await shown, isTrue);
      await pumpEventQueue();
      expect(steps.first, 'tracking');
      expect(steps.where((step) => step.startsWith('ad-identifiers')), <String>[
        'ad-identifiers:false',
      ], reason: 'a denial sets the advertising identifier consent back to denied');
    });

    test('allowing tracking allows the advertising identifier once, after the answer', () async {
      final steps = <String>[];
      final answer = Completer<bool>();
      final consent = build(steps, answer);

      final ensured = consent.ensure();
      await pumpEventQueue();
      expect(steps, <String>['tracking']);

      answer.complete(true);
      expect(await ensured, isTrue);
      await consent.canShow();
      await pumpEventQueue();
      expect(steps.where((step) => step.startsWith('ad-identifiers')), <String>['ad-identifiers:true']);
      expect(steps.indexOf('ad-identifiers:true'), greaterThan(steps.indexOf('tracking')));
    });

    test('a timed-out answer refuses ads and allows no advertising identifier', () async {
      final steps = <String>[];
      final consent = AdConsent(
        requestInfoUpdate: () async => steps.add('ump-update'),
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
        requestTracking: () => Completer<bool>().future,
        allowAdIdentifiers: ({required bool allowed}) async => steps.add('ad-identifiers'),
        trackingTimeout: const Duration(milliseconds: 10),
      );

      expect(await consent.ensure(), isFalse);
      expect(await consent.canShow(), isFalse);
      expect(steps, isEmpty);
    });

    test('on iOS the privacy options status is read only after the answer', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final steps = <String>[];
      final answer = Completer<bool>();
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
        privacyOptionsRequired: () async {
          steps.add('ump-privacy-status');
          return true;
        },
        requestTracking: () {
          steps.add('tracking');
          return answer.future;
        },
        allowAdIdentifiers: ({required bool allowed}) async {},
      );

      expect(await consent.privacyOptionsRequired(), isFalse);
      expect(steps, isEmpty, reason: 'reading the status never asks for ATT and never reads UMP first');

      final ensured = consent.ensure();
      answer.complete(false);
      await ensured;
      expect(await consent.privacyOptionsRequired(), isTrue);
      expect(steps, <String>['tracking', 'ump-privacy-status']);
    });

    test('a failure to allow the advertising identifier does not block ads', () async {
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
        requestTracking: () async => true,
        allowAdIdentifiers: ({required bool allowed}) async => throw StateError('Firebase not ready'),
      );

      expect(await consent.ensure(), isTrue);
      expect(consent.nonPersonalizedAds, isFalse);
    });
  });

  test('ads stay non-personalized until a final tracking answer', () async {
    final answer = Completer<bool>();
    var canRequestAsked = false;
    final consent = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async {
        canRequestAsked = true;
        return true;
      },
      requestTracking: () => answer.future,
    );

    expect(consent.nonPersonalizedAds, isTrue);
    final ensured = consent.ensure();
    await pumpEventQueue();
    expect(canRequestAsked, isFalse);

    answer.complete(true);
    expect(await ensured, isTrue);
    expect(consent.nonPersonalizedAds, isFalse);
  });

  testWidgets('denied or restricted tracking gives non-personalized ads on iOS', (tester) async {
    const channel = MethodChannel('prism/tracking');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      for (final status in <String>['denied', 'restricted']) {
        messenger.setMockMethodCallHandler(channel, (call) async => status);
        final consent = AdConsent(
          requestInfoUpdate: () async {},
          showFormIfRequired: () async {},
          canRequestAds: () async => true,
        );

        expect(await consent.ensure(), isTrue, reason: 'status: $status');
        expect(consent.nonPersonalizedAds, isTrue, reason: 'status: $status');
      }

      messenger.setMockMethodCallHandler(channel, (call) async => 'authorized');
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
      );

      expect(await consent.ensure(), isTrue);
      expect(consent.nonPersonalizedAds, isFalse);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Android asks no tracking prompt and keeps personalized ads', (tester) async {
    const channel = MethodChannel('prism/tracking');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return 'authorized';
      });
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
      );

      expect(await consent.ensure(), isTrue);
      expect(consent.nonPersonalizedAds, isFalse);
      expect(calls, isEmpty);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  group('analytics', () {
    late FakeAppAnalytics fakeAnalytics;

    setUp(() {
      fakeAnalytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = fakeAnalytics;
    });

    Future<List<String>> statuses(bool canRequest) async {
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => canRequest,
      );
      await consent.ensure();
      await pumpEventQueue();
      return fakeAnalytics.events.whereType<AdConsentResultEvent>().map((e) => e.status).toList();
    }

    test('a granted consent is reported as can_request', () async {
      expect(await statuses(true), <String>['can_request']);
    });

    test('a refused consent is reported as refused', () async {
      expect(await statuses(false), <String>['refused']);
    });
  });

  group('Meta attribution inputs', () {
    test('consentNotRequired follows the privacy options status, not consentStatus, after a fresh update', () async {
      for (final (ConsentStatus status, PrivacyOptionsRequirementStatus options, bool expected)
          in <(ConsentStatus, PrivacyOptionsRequirementStatus, bool)>[
            // Outside the regulated regions, with no message.
            (ConsentStatus.notRequired, PrivacyOptionsRequirementStatus.notRequired, true),
            // Outside the regulated regions on iOS with an IDFA explainer message: the device test in India.
            (ConsentStatus.obtained, PrivacyOptionsRequirementStatus.notRequired, true),
            (ConsentStatus.required, PrivacyOptionsRequirementStatus.notRequired, true),
            // GDPR (EEA, UK, Switzerland) and US state messages need a privacy options entry point.
            (ConsentStatus.obtained, PrivacyOptionsRequirementStatus.required, false),
            (ConsentStatus.required, PrivacyOptionsRequirementStatus.required, false),
            (ConsentStatus.notRequired, PrivacyOptionsRequirementStatus.required, false),
            (ConsentStatus.unknown, PrivacyOptionsRequirementStatus.unknown, false),
            // An unknown consent status is not a fresh answer, whatever the privacy options say.
            (ConsentStatus.unknown, PrivacyOptionsRequirementStatus.notRequired, false),
            (ConsentStatus.obtained, PrivacyOptionsRequirementStatus.unknown, false),
          ]) {
        final steps = <String>[];
        final consent = AdConsent(
          requestInfoUpdate: () async => steps.add('update'),
          showFormIfRequired: () async => steps.add('form'),
          consentStatus: () async => status,
          privacyOptionsStatus: () async {
            steps.add('options');
            return options;
          },
        );
        expect(await consent.consentNotRequired(), expected, reason: '${status.name}/${options.name}');
        expect(steps, <String>['update', 'options'], reason: 'never shows a form');
        expect(consent.umpSummary, '${status.name}/${options.name}');
      }
    });

    test('umpSummary names the step that failed', () async {
      for (final (Object error, String summary) in <(Object, String)>[
        (
          const UmpUpdateException(4, 'Publisher misconfiguration for ca-app-pub-0000000000000000~0'),
          'update_failed:code_4',
        ),
        (const UmpUpdateException(3, 'The Internet connection appears to be offline.'), 'update_failed:code_3'),
        (StateError('offline'), 'update_failed:StateError'),
      ]) {
        final failing = AdConsent(requestInfoUpdate: () async => throw error);
        expect(await failing.consentNotRequired(), isFalse);
        expect(
          failing.umpSummary,
          summary,
          reason: 'the code names the cause; the message, which can hold IDs, stays out',
        );
      }

      final hung = AdConsent(
        requestInfoUpdate: () => Completer<void>().future,
        updateTimeout: const Duration(milliseconds: 10),
      );
      expect(await hung.consentNotRequired(), isFalse);
      expect(hung.umpSummary, 'update_failed:timeout');

      final broken = AdConsent(
        requestInfoUpdate: () async {},
        consentStatus: () async => ConsentStatus.obtained,
        privacyOptionsStatus: () async => throw StateError('no ump'),
      );
      expect(await broken.consentNotRequired(), isFalse);
      expect(broken.umpSummary, 'read_failed');
    });

    test('consentNotRequired is false when the update fails or times out, even with a stored notRequired', () async {
      final offline = AdConsent(
        requestInfoUpdate: () async => throw StateError('offline'),
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
      );
      expect(await offline.consentNotRequired(), isFalse);

      final hung = AdConsent(
        requestInfoUpdate: () => Completer<void>().future,
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
        updateTimeout: const Duration(milliseconds: 10),
      );
      expect(await hung.consentNotRequired(), isFalse);
    });

    test('consentNotRequired is false while privacy options are open or open meanwhile', () async {
      final form = Completer<void>();
      final whileOpen = AdConsent(
        requestInfoUpdate: () async {},
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
        showPrivacyOptions: () => form.future,
      );
      final opening = whileOpen.showPrivacyOptions();
      expect(await whileOpen.consentNotRequired(), isFalse);
      form.complete();
      await opening;

      final update = Completer<void>();
      final meanwhile = AdConsent(
        requestInfoUpdate: () => update.future,
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
        showPrivacyOptions: () async {},
      );
      final result = meanwhile.consentNotRequired();
      await pumpEventQueue();
      await meanwhile.showPrivacyOptions();
      update.complete();
      expect(await result, isFalse);
    });

    test('ads and the Meta check share one consent info update and show the form only for ads', () async {
      final update = Completer<void>();
      var updates = 0;
      var forms = 0;
      final consent = AdConsent(
        requestInfoUpdate: () {
          updates++;
          return update.future;
        },
        showFormIfRequired: () async => forms++,
        canRequestAds: () async => true,
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
      );

      final ensured = consent.ensure();
      final notRequired = consent.consentNotRequired();
      await pumpEventQueue();
      update.complete();

      expect(await notRequired, isTrue);
      expect(await ensured, isTrue);
      expect(updates, 1);
      expect(forms, 1);

      // A premium user who never runs the ads flow gets no form from the Meta check.
      final premium = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async => fail('no form for the Meta check'),
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
      );
      expect(await premium.consentNotRequired(), isTrue);
    });

    test('sequential ensure and consentNotRequired reuse cached UMP update per generation', () async {
      int updates = 0;
      final consent = AdConsent(
        requestInfoUpdate: () async => updates++,
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
        showPrivacyOptions: () async {},
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
      );

      expect(await consent.ensure(), isTrue);
      expect(await consent.consentNotRequired(), isTrue);
      expect(updates, 1, reason: 'MetaAttribution.start() reuses UMP update from ensure() in the same generation');

      // Reopening privacy options bumps generation and refreshes UMP on the next check.
      await consent.showPrivacyOptions();
      expect(await consent.consentNotRequired(), isTrue);
      expect(updates, 2);
      expect(await consent.ensure(), isTrue);
      expect(updates, 2, reason: 'ensure() reuses UMP update from consentNotRequired() in the new generation');
    });

    test('umpSummary does not report an allowed answer for a check the privacy options stopped', () async {
      final Completer<PrivacyOptionsRequirementStatus> read = Completer<PrivacyOptionsRequirementStatus>();
      final consent = AdConsent(
        requestInfoUpdate: () async {},
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () => read.future,
        showPrivacyOptions: () async {},
      );
      final Future<bool> result = consent.consentNotRequired();
      await Future<void>.delayed(Duration.zero);
      await consent.showPrivacyOptions();
      read.complete(PrivacyOptionsRequirementStatus.notRequired);
      expect(await result, isFalse);
      expect(consent.umpSummary, 'not_checked', reason: 'notRequired/notRequired next to a refused gate misleads');
    });

    test('consentNotRequired is false on a read error', () async {
      final broken = AdConsent(requestInfoUpdate: () async {}, consentStatus: () async => throw StateError('no ump'));
      expect(await broken.consentNotRequired(), isFalse);
    });

    test('consentNotRequired and trackingAnswer wait for a final ATT answer on iOS', () async {
      final consent = AdConsent(
        requestTracking: () async => throw StateError('notDetermined'),
        requestInfoUpdate: () async => fail('UMP must wait for ATT'),
        consentStatus: () async => ConsentStatus.notRequired,
        privacyOptionsStatus: () async => PrivacyOptionsRequirementStatus.notRequired,
        trackingTimeout: const Duration(milliseconds: 10),
      );
      expect(await consent.trackingAnswer(), isNull);
      expect(await consent.consentNotRequired(), isFalse);
    });

    test('trackingAnswer reports the final ATT answer', () async {
      final allowed = AdConsent(
        requestTracking: () async => true,
        allowAdIdentifiers: ({required bool allowed}) async {},
      );
      final denied = AdConsent(
        requestTracking: () async => false,
        allowAdIdentifiers: ({required bool allowed}) async {},
      );
      expect(await allowed.trackingAnswer(), isTrue);
      expect(await denied.trackingAnswer(), isFalse);
    });

    test('adIdAllowed is false on any error', () async {
      expect(await AdConsent(adIdAllowed: () async => true).adIdAllowed(), isTrue);
      expect(await AdConsent(adIdAllowed: () async => throw PlatformException(code: 'gms')).adIdAllowed(), isFalse);
    });
  });
}
