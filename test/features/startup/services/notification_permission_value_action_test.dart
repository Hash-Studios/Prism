import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_startup_gate.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/features/startup/services/notification_permission_prompt_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/notifications/notification_pref_keys.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:auto_route/auto_route.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/stub_app_router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/firebase_messaging');
  const trackingChannel = MethodChannel('prism/tracking');
  late SettingsLocalDataSource settings;
  late FakeAppAnalytics analytics;
  late AdConsent savedConsent;
  late AuthorizationStatus current;
  late AuthorizationStatus requested;
  late List<MethodCall> calls;
  bool hangTopics = false;
  bool hangSettings = false;
  bool throwOnRequestPermission = false;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    FirebaseInit.setFuture(Future<bool>.value(false));
  });

  setUp(() {
    savedConsent = AdConsent.instance;
    AdConsent.instance = AdConsent(requestTracking: () async => true);
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    app_state.prismUser = constants.createGuestPrismUser();
    StartupModalSlot.reset();
    current = AuthorizationStatus.notDetermined;
    requested = AuthorizationStatus.authorized;
    calls = <MethodCall>[];
    hangTopics = false;
    hangSettings = false;
    throwOnRequestPermission = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (hangTopics && call.method.contains('Topic')) return Completer<Object?>().future;
      if (hangSettings && call.method == 'Messaging#getNotificationSettings') return Completer<Object?>().future;
      if (throwOnRequestPermission && call.method == 'Messaging#requestPermission') {
        throw PlatformException(code: 'failed', message: 'permission error');
      }
      if (call.method == 'Messaging#getAPNSToken') {
        return <String, String>{'token': 'test-apns-token'};
      }
      if (call.method == 'Messaging#getNotificationSettings' || call.method == 'Messaging#requestPermission') {
        return <String, int>{
          'authorizationStatus': switch (call.method == 'Messaging#requestPermission' ? requested : current) {
            AuthorizationStatus.authorized => 1,
            AuthorizationStatus.denied => 0,
            AuthorizationStatus.notDetermined => -1,
            AuthorizationStatus.provisional => 2,
            AuthorizationStatus.deniedPermanently => 3,
          },
        };
      }
      return null;
    });
  });

  tearDown(() async {
    AdConsent.instance = savedConsent;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(trackingChannel, null);
    await getIt.reset();
    AnalyticsRuntime.reset();
    app_state.prismUser = constants.createGuestPrismUser();
    StartupModalSlot.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<BuildContext> host(WidgetTester tester) async {
    late BuildContext result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            result = context;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    return result;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  TomorrowHookPermissionResultEvent event() => analytics.events.whereType<TomorrowHookPermissionResultEvent>().single;

  void testOnIOS(String description, WidgetTesterCallback callback) {
    testWidgets(description, callback, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testOnIOS('the prompt returns at once while FCM topic calls never answer', (tester) async {
    current = AuthorizationStatus.authorized;
    hangTopics = true;
    final context = await host(tester);
    bool done = false;
    unawaited(
      NotificationPermissionPromptService.instance
          .maybePromptAfterValueAction(context, sourceTag: 'download')
          .then((_) => done = true),
    );
    await tester.pump();
    await tester.pump();

    expect(done, isTrue);
    await tester.pump(fcmCallTimeout * 6);
    expect(event().result, EventResultValue.success);
  });

  testOnIOS('already authorized subscribes opted-in topics and records completion once', (tester) async {
    current = AuthorizationStatus.authorized;
    app_state.prismUser = constants.createGuestPrismUser()
      ..loggedIn = true
      ..id = 'creator-123'
      ..email = 'creator@example.com';
    final context = await host(tester);
    await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(context, sourceTag: 'download');
    await settle(tester);

    expect(settings.get<bool>('notificationPermissionPromptedV2'), isTrue);
    expect(event().result, EventResultValue.success);
    expect(event().subscribedToWotd, isTrue);
    expect(event().sourceTag, 'download');
    final topics = calls
        .where((call) => call.method == 'Messaging#subscribeToTopic')
        .map((call) => (call.arguments as Map<Object?, Object?>)['topic']);
    expect(topics, containsAll(<String>['drops_loc_v1', 'creator_loc_v1']));
    expect(topics.any((topic) => topic.toString().contains('creator-123')), isFalse);
    final unsubscribed = calls
        .where((call) => call.method == 'Messaging#unsubscribeFromTopic')
        .map((call) => (call.arguments as Map<Object?, Object?>)['topic']);
    expect(unsubscribed, contains('u_creator-123'));
    expect(find.text('Turn on notifications'), findsNothing);
    final before = calls.length;
    await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(context, sourceTag: 'download');
    expect(calls.length, before);
    expect(analytics.events.whereType<TomorrowHookPermissionResultEvent>(), hasLength(1));
  });

  testOnIOS('authorized guest respects disabled topic preferences', (tester) async {
    current = AuthorizationStatus.authorized;
    await settings.set(PersistenceKeys.notifWotd, false);
    await settings.set(NotificationPrefKeys.drops, false);
    await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(
      await host(tester),
      sourceTag: 'save',
    );
    await settle(tester);
    expect(event().subscribedToWotd, isFalse);
    expect(event().result, EventResultValue.success);
    expect(calls.where((call) => call.method == 'Messaging#subscribeToTopic'), isEmpty);
  });

  testOnIOS('iOS denial is final and records cancellation without showing a prompt', (tester) async {
    current = AuthorizationStatus.denied;
    await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(
      await host(tester),
      sourceTag: 'save',
    );
    await settle(tester);
    expect(settings.get<bool>('notificationPermissionPromptedV2'), isTrue);
    expect(event().result, EventResultValue.failure);
    expect(event().reason, AnalyticsReasonValue.userCancelled);
    expect(calls.map((call) => call.method), <String>['Messaging#getNotificationSettings']);
    expect(find.text('Turn on notifications'), findsNothing);
  });

  for (final status in <AuthorizationStatus>[AuthorizationStatus.authorized, AuthorizationStatus.denied]) {
    testOnIOS('accepting soft prompt records system ${status.name} result', (tester) async {
      requested = status;
      final context = await host(tester);
      final result = NotificationPermissionPromptService.instance.maybePromptAfterValueAction(
        context,
        sourceTag: 'save',
      );
      await settle(tester);
      expect(find.text('Turn on notifications'), findsOneWidget);
      expect(settings.get<bool>('notificationPermissionPromptedV2', defaultValue: false), isFalse);
      await tester.tap(find.text('Turn on notifications'));
      await settle(tester);
      await result;
      expect(settings.get<bool>('notificationPermissionPromptedV2'), isTrue);
      expect(
        event().result,
        status == AuthorizationStatus.authorized ? EventResultValue.success : EventResultValue.failure,
      );
      expect(event().subscribedToWotd, status == AuthorizationStatus.authorized);
      expect(calls.where((call) => call.method == 'Messaging#requestPermission'), hasLength(1));
    });
  }

  for (final trackingStatus in <String>['authorized', 'denied', 'restricted']) {
    testOnIOS('push waits for the final ATT $trackingStatus answer', (tester) async {
      final tracking = Completer<String>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        trackingChannel,
        (_) => tracking.future,
      );
      AdConsent.instance = AdConsent();
      final context = await host(tester);
      final result = NotificationPermissionPromptService.instance.maybePromptAfterValueAction(
        context,
        sourceTag: 'save',
      );
      await settle(tester);
      expect(find.text('Turn on notifications'), findsNothing);
      expect(calls.where((call) => call.method == 'Messaging#requestPermission'), isEmpty);
      expect(settings.get<bool>('notificationPermissionPromptedV2', defaultValue: false), isFalse);

      tracking.complete(trackingStatus);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Turn on notifications'), findsOneWidget);
      expect(calls.where((call) => call.method == 'Messaging#requestPermission'), isEmpty);
      await tester.tap(find.text('Turn on notifications'));
      await settle(tester);
      await result;
      expect(settings.get<bool>('notificationPermissionPromptedV2'), isTrue);
      expect(calls.where((call) => call.method == 'Messaging#requestPermission'), hasLength(1));
      expect(AdConsent.instance.nonPersonalizedAds, trackingStatus != 'authorized');
    });
  }

  testOnIOS('a tracking answer that never comes asks no push prompt and stays eligible', (tester) async {
    AdConsent.instance = AdConsent(requestTracking: () async => throw StateError('no answer'));
    final context = await host(tester);
    await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(context, sourceTag: 'save');
    await settle(tester);
    expect(find.text('Turn on notifications'), findsNothing);
    expect(calls.where((call) => call.method == 'Messaging#requestPermission'), isEmpty);
    expect(settings.get<bool>('notificationPermissionPromptedV2', defaultValue: false), isFalse);

    AdConsent.instance = AdConsent(requestTracking: () async => true);
    final result = NotificationPermissionPromptService.instance.maybePromptAfterValueAction(context, sourceTag: 'save');
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Turn on notifications'), findsOneWidget);
    await tester.tap(find.text('Turn on notifications'));
    await settle(tester);
    await result;
    expect(calls.where((call) => call.method == 'Messaging#requestPermission'), hasLength(1));
  });

  testOnIOS('declining soft prompt leaves permission eligible for another session and tracks cancellation', (
    tester,
  ) async {
    final context = await host(tester);
    final result = NotificationPermissionPromptService.instance.maybePromptAfterValueAction(context, sourceTag: 'save');
    await settle(tester);
    await tester.tap(find.text('Not now'));
    await settle(tester);
    await result;
    expect(settings.get<bool>('notificationPermissionPromptedV2', defaultValue: false), isFalse);
    expect(event().result, EventResultValue.cancelled);
    expect(event().reason, AnalyticsReasonValue.userCancelled);
    expect(event().subscribedToWotd, isFalse);
    expect(event().sourceTag, 'save');
    expect(calls.where((call) => call.method == 'Messaging#requestPermission'), isEmpty);
  });

  group('on the first Home after onboarding', () {
    final service = NotificationPermissionPromptService.instance;

    /// One frame for Home to build, then the question.
    Future<void> arriveHome(WidgetTester tester) async {
      await settle(tester);
      await settle(tester);
    }

    setUp(() {
      service.homeHeldOn.value = null;
      DailyMomentPresentationGate.instance.deepLinkActive = false;
      DailyMomentPresentationGate.instance.purchaseActive = false;
    });
    tearDown(() {
      service.homeHeldOn.value = null;
      DailyMomentPresentationGate.instance.deepLinkActive = false;
      DailyMomentPresentationGate.instance.purchaseActive = false;
    });

    testOnIOS('asks, and keeps Home for that day only', (tester) async {
      final context = await host(tester);
      final asked = service.askOnHome(() => context, sourceTag: 'onboarding');
      expect(service.holdsHome(DateTime.now()), isTrue, reason: 'held before Home builds');
      await arriveHome(tester);
      expect(find.text('Get the Wall of the Day'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      await asked;

      expect(event().sourceTag, 'onboarding');
      expect(service.holdsHome(DateTime.now()), isTrue);
      expect(service.holdsHome(DateTime.now().add(const Duration(days: 1))), isFalse);
    });

    testOnIOS('a link that opens goes first', (tester) async {
      final context = await host(tester);
      DailyMomentPresentationGate.instance.deepLinkActive = true;
      unawaited(service.askOnHome(() => context, sourceTag: 'onboarding'));
      await arriveHome(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(service.holdsHome(DateTime.now()), isFalse);
    });

    group('after browsing', () {
      Future<void> browse(WidgetTester tester, BuildContext context, {int wallpapers = 3}) async {
        unawaited(service.askAfterBrowsing(() => context, wallpapersViewed: wallpapers));
        await arriveHome(tester);
      }

      testOnIOS('asks on Home after the third wallpaper, once', (tester) async {
        final context = await host(tester);
        await browse(tester, context, wallpapers: 2);
        expect(find.text('Get the Wall of the Day'), findsNothing);

        await browse(tester, context);
        expect(find.text('Get the Wall of the Day'), findsOneWidget);
        await tester.tap(find.text('Not now'));
        await settle(tester);
        expect(event().sourceTag, 'notifications.permission_after_browsing');
        expect(service.holdsHome(DateTime.now()), isTrue, reason: 'the daily sheet does not follow it');
      });

      testOnIOS('waits two weeks after Not now, while a set can still ask', (tester) async {
        final context = await host(tester);
        final int day = const Duration(days: 1).inMilliseconds;
        final int now = DateTime.now().millisecondsSinceEpoch;
        await settings.set('notificationPermissionNotNowAt', now - 13 * day);
        await browse(tester, context);
        expect(find.text('Get the Wall of the Day'), findsNothing);

        await settings.set('notificationPermissionNotNowAt', now - 15 * day);
        await browse(tester, context);
        expect(find.text('Get the Wall of the Day'), findsOneWidget);
        await tester.tap(find.text('Not now'));
        await settle(tester);
        StartupModalSlot.reset();

        await browse(tester, context);
        expect(find.text('Get the Wall of the Day'), findsNothing);
        unawaited(service.maybePromptAfterValueAction(context, sourceTag: 'set'));
        await arriveHome(tester);
        expect(find.text('Get the Wall of the Day'), findsOneWidget);
      });

      testOnIOS('does not follow another prompt at once', (tester) async {
        final context = await host(tester);
        StartupModalSlot.markPromptShown();
        await browse(tester, context);
        expect(find.text('Get the Wall of the Day'), findsNothing);
      });

      testOnIOS('does not follow a prompt that opened and closed while it was getting ready', (tester) async {
        final Completer<bool> tracking = Completer<bool>();
        AdConsent.instance = AdConsent(requestTracking: () => tracking.future);
        final context = await host(tester);
        await browse(tester, context);

        await StartupModalSlot.holdWhile(() async {});
        tracking.complete(true);
        await arriveHome(tester);

        expect(find.text('Get the Wall of the Day'), findsNothing);
      });

      testOnIOS('does not drop an existing Home hold when the user already answered', (tester) async {
        await settings.set('notificationPermissionPromptedV2', true);
        final DateTime existingHold = DateTime.now();
        service.homeHeldOn.value = existingHold;
        final context = await host(tester);

        await browse(tester, context);

        expect(find.text('Get the Wall of the Day'), findsNothing);
        expect(service.holdsHome(existingHold), isTrue);
      });

      testOnIOS('does not drop an existing Home hold when no sheet shows', (tester) async {
        final DateTime existingHold = DateTime.now();
        service.homeHeldOn.value = existingHold;
        DailyMomentPresentationGate.instance.deepLinkActive = true;
        final context = await host(tester);

        unawaited(service.askOnHome(() => context, sourceTag: 'notifications.permission_after_browsing'));
        await arriveHome(tester);

        expect(find.text('Get the Wall of the Day'), findsNothing);
        expect(service.holdsHome(existingHold), isTrue);
      });

      testOnIOS('does not open over an open Prism sheet', (tester) async {
        final context = await host(tester);
        unawaited(
          showPrismSheet<void>(
            context,
            builder: (_) => const PrismSheetBody(title: 'Other sheet', child: SizedBox(height: 40)),
          ),
        );
        await settle(tester);
        expect(find.text('Other sheet'), findsOneWidget);

        await browse(tester, context);

        expect(find.text('Get the Wall of the Day'), findsNothing);
        Navigator.of(context).pop();
        await settle(tester);
      });

      testOnIOS('does not run tracking when a link, paywall or held modal is active', (tester) async {
        int trackingCalls = 0;
        AdConsent.instance = AdConsent(
          requestTracking: () async {
            trackingCalls++;
            return true;
          },
        );
        final context = await host(tester);

        DailyMomentPresentationGate.instance.deepLinkActive = true;
        unawaited(service.askOnHome(() => context, sourceTag: 'onboarding'));
        await arriveHome(tester);
        expect(trackingCalls, 0);
        DailyMomentPresentationGate.instance.deepLinkActive = false;

        final Completer<void> held = Completer<void>();
        final Future<void> hold = StartupModalSlot.holdWhile(() => held.future, markShown: false);
        await browse(tester, context);
        expect(trackingCalls, 0);
        expect(find.text('Get the Wall of the Day'), findsNothing);
        held.complete();
        await hold;
      });

      testOnIOS('overlapping prompt calls do not duplicate settings or analytics', (tester) async {
        current = AuthorizationStatus.authorized;
        final Completer<Map<String, int>> pendingSettings = Completer<Map<String, int>>();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'Messaging#getNotificationSettings') return pendingSettings.future;
          if (call.method == 'Messaging#getAPNSToken') return <String, String>{'token': 'test-apns-token'};
          return null;
        });
        final context = await host(tester);

        unawaited(service.maybePromptAfterValueAction(context, sourceTag: 'set'));
        unawaited(service.askAfterBrowsing(() => context, wallpapersViewed: 3));
        await arriveHome(tester);
        pendingSettings.complete(<String, int>{'authorizationStatus': 1});
        await arriveHome(tester);

        expect(calls.where((c) => c.method == 'Messaging#getNotificationSettings'), hasLength(1));
        expect(analytics.events.whereType<TomorrowHookPermissionResultEvent>(), hasLength(1));
      });

      testOnIOS('does not throw when SettingsLocalDataSource is unregistered', (tester) async {
        final context = await host(tester);
        await getIt.unregister<SettingsLocalDataSource>();

        unawaited(service.askAfterBrowsing(() => context, wallpapersViewed: 3));
        await arriveHome(tester);

        expect(find.text('Get the Wall of the Day'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testOnIOS('sheet still builds cleanly after the caller widget unmounts', (tester) async {
        final ValueNotifier<bool> showCaller = ValueNotifier<bool>(true);
        final ValueNotifier<int> tick = ValueNotifier<int>(0);
        addTearDown(showCaller.dispose);
        addTearDown(tick.dispose);
        BuildContext? callerContext;
        await tester.pumpWidget(
          ValueListenableBuilder<int>(
            valueListenable: tick,
            builder: (_, int count, _) => MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ValueListenableBuilder<bool>(
                valueListenable: showCaller,
                builder: (_, bool visible, _) => visible
                    ? Builder(
                        builder: (BuildContext ctx) {
                          callerContext = ctx;
                          return Scaffold(body: Text('caller $count'));
                        },
                      )
                    : Scaffold(body: Text('home $count')),
              ),
            ),
          ),
        );

        final Future<bool> answer = service.askFirst(callerContext!);
        await settle(tester);
        expect(find.text('Get the Wall of the Day'), findsOneWidget);

        // Unmount the caller widget and force the root sheet to rebuild.
        showCaller.value = false;
        await tester.pump();
        tick.value++;
        await tester.pump();

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Not now'));
        await settle(tester);
        expect(await answer, isFalse);
      });

      testWidgets('asks Android guests on Home even when OS status starts denied', (tester) async {
        current = AuthorizationStatus.denied;
        requested = AuthorizationStatus.authorized;
        final context = await host(tester);

        final Future<void> asked = service.askAfterBrowsing(() => context, wallpapersViewed: 3);
        await arriveHome(tester);

        expect(find.text('Get the Wall of the Day'), findsOneWidget);
        await tester.tap(find.text('Turn on notifications'));
        await settle(tester);
        await asked;
        await tester.pump(const Duration(seconds: 4));
        expect(settings.get<bool>('notificationPermissionPromptedV2'), isTrue);
        expect(event().result, EventResultValue.success);
        expect(event().sourceTag, 'notifications.permission_after_browsing');
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    });

    testOnIOS('someone already asked is not asked again', (tester) async {
      await settings.set('notificationPermissionPromptedV2', true);
      final context = await host(tester);
      unawaited(service.askOnHome(() => context, sourceTag: 'onboarding'));
      await arriveHome(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(service.holdsHome(DateTime.now()), isFalse);
    });

    testOnIOS('another startup sheet that already showed counts as the one sheet of the session', (tester) async {
      StartupModalSlot.tryClaim();
      final context = await host(tester);
      unawaited(service.askOnHome(() => context, sourceTag: 'onboarding'));
      await arriveHome(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(service.holdsHome(DateTime.now()), isTrue);
    });

    testOnIOS('never opens while a paywall is active', (tester) async {
      final context = await host(tester);
      DailyMomentPresentationGate.instance.purchaseActive = true;
      unawaited(service.askOnHome(() => context, sourceTag: 'onboarding'));
      await arriveHome(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(StartupModalSlot.shown.value, isFalse);
      expect(service.holdsHome(DateTime.now()), isFalse);
    });

    testOnIOS('aborts when a paywall or link opens while tracking is waiting', (tester) async {
      for (final block in <void Function()>[
        () => DailyMomentPresentationGate.instance.purchaseActive = true,
        () => DailyMomentPresentationGate.instance.deepLinkActive = true,
      ]) {
        DailyMomentPresentationGate.instance.purchaseActive = false;
        DailyMomentPresentationGate.instance.deepLinkActive = false;
        StartupModalSlot.reset();
        final tracking = Completer<bool>();
        AdConsent.instance = AdConsent(requestTracking: () => tracking.future);
        final context = await host(tester);
        bool done = false;
        unawaited(service.askOnHome(() => context, sourceTag: 'onboarding').then((_) => done = true));
        await arriveHome(tester);
        block();
        tracking.complete(true);
        await settle(tester);

        expect(find.text('Get the Wall of the Day'), findsNothing);
        expect(done, isTrue);
        expect(StartupModalSlot.shown.value, isFalse);
        expect(service.holdsHome(DateTime.now()), isFalse);
      }
    });

    testOnIOS('keeps Home held when requestPermission fails after the soft prompt showed', (tester) async {
      throwOnRequestPermission = true;
      final context = await host(tester);
      final asked = service.askOnHome(() => context, sourceTag: 'onboarding');
      await arriveHome(tester);
      expect(find.text('Get the Wall of the Day'), findsOneWidget);
      await tester.tap(find.text('Turn on notifications'));
      await settle(tester);
      await asked;

      expect(service.holdsHome(DateTime.now()), isTrue);
    });

    testOnIOS('releases Home when FCM notification settings never answer', (tester) async {
      hangSettings = true;
      final context = await host(tester);
      bool done = false;
      unawaited(service.askOnHome(() => context, sourceTag: 'onboarding').then((_) => done = true));
      await arriveHome(tester);
      expect(service.holdsHome(DateTime.now()), isTrue);

      await tester.pump(fcmCallTimeout);
      await settle(tester);

      expect(done, isTrue);
      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(service.holdsHome(DateTime.now()), isFalse);
    });

    testOnIOS('does not open over a page that covers Home', (tester) async {
      // A guest is sent to sign-in instead of Downloads.
      app_state.prismUser = constants.createGuestPrismUser()
        ..loggedIn = true
        ..id = 'member';
      final router = StubAppRouter();
      final gate = DeepLinkStartupGate(router: router);
      addTearDown(gate.dispose);
      final tracking = Completer<bool>();
      AdConsent.instance = AdConsent(requestTracking: () => tracking.future);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pump();
      gate.markBootstrapCompleted();
      bool done = false;
      unawaited(
        service.askOnHome(() => router.navigatorKey.currentContext, sourceTag: 'onboarding').then((_) => done = true),
      );
      unawaited(router.replaceAll(<PageRouteInfo>[const DashboardRoute()]));
      await arriveHome(tester);
      unawaited(router.push(const DownloadRoute()));
      await arriveHome(tester);
      expect(DeepLinkStartupGate.isStartupOver, isTrue);
      tracking.complete(true);
      await settle(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(done, isTrue);
      expect(service.holdsHome(DateTime.now()), isFalse);
      expect(settings.get<bool>('notificationPermissionPromptedV2', defaultValue: false), isFalse);
    });

    testOnIOS('does not open over a sheet on Home', (tester) async {
      final router = StubAppRouter();
      final gate = DeepLinkStartupGate(router: router);
      addTearDown(gate.dispose);
      final tracking = Completer<bool>();
      AdConsent.instance = AdConsent(requestTracking: () => tracking.future);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pump();
      gate.markBootstrapCompleted();
      unawaited(service.askOnHome(() => router.navigatorKey.currentContext, sourceTag: 'onboarding'));
      unawaited(router.replaceAll(<PageRouteInfo>[const DashboardRoute()]));
      await arriveHome(tester);
      expect(DeepLinkStartupGate.isHomeOnTop, isTrue);
      unawaited(
        showModalBottomSheet<void>(
          context: router.navigatorKey.currentContext!,
          builder: (_) => const Text('wallpaper options'),
        ),
      );
      await settle(tester);
      expect(find.text('wallpaper options'), findsOneWidget);
      tracking.complete(true);
      await settle(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(service.holdsHome(DateTime.now()), isFalse);
      router.navigatorKey.currentState!.pop();
      await settle(tester);
      expect(DeepLinkStartupGate.isHomeOnTop, isTrue);
    });

    testOnIOS('opens on Home when the app router runs', (tester) async {
      final router = StubAppRouter();
      final gate = DeepLinkStartupGate(router: router);
      addTearDown(gate.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pump();
      gate.markBootstrapCompleted();
      final asked = service.askOnHome(() => router.navigatorKey.currentContext, sourceTag: 'onboarding');
      unawaited(router.replaceAll(<PageRouteInfo>[const DashboardRoute()]));
      await arriveHome(tester);
      expect(find.text('Get the Wall of the Day'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      await asked;
    });

    testOnIOS('does not open over onboarding when route leaves Home during tracking', (tester) async {
      final router = StubAppRouter();
      final gate = DeepLinkStartupGate(router: router);
      addTearDown(gate.dispose);
      final tracking = Completer<bool>();
      AdConsent.instance = AdConsent(requestTracking: () => tracking.future);
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await tester.pump();
      gate.markBootstrapCompleted();
      bool done = false;
      unawaited(
        service.askOnHome(() => router.navigatorKey.currentContext, sourceTag: 'onboarding').then((_) => done = true),
      );
      unawaited(router.replaceAll(<PageRouteInfo>[const DashboardRoute()]));
      await arriveHome(tester);

      // Session ends and routes back to onboarding while ATT is still open.
      unawaited(router.replaceAll(<PageRouteInfo>[OnboardingV2ShellRoute()]));
      await tester.pump();
      await tester.pump();
      tracking.complete(true);
      await settle(tester);

      expect(find.text('Get the Wall of the Day'), findsNothing);
      expect(done, isTrue);
      expect(StartupModalSlot.shown.value, isFalse);
      expect(service.holdsHome(DateTime.now()), isFalse);
    });
  });
}
