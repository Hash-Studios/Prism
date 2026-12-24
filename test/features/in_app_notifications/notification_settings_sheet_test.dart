import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/in_app_notifications/views/widgets/notification_settings_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsData;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firebase_messaging.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _RecordingMessaging extends FakeFirebaseMessaging {
  final List<String> subscribed = <String>[];
  final List<String> unsubscribed = <String>[];

  @override
  Future<String?> getAPNSToken() async => 'test-apns-token';

  @override
  Future<void> subscribeToTopic(String topic) async => subscribed.add(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) async => unsubscribed.add(topic);
}

class _FakePermissions extends NotificationPermissionGateway {
  _FakePermissions({required this.granted, this.grantsOnRequest = false});

  bool granted;
  final bool grantsOnRequest;
  int requests = 0;
  final _RecordingMessaging fakeMessaging = _RecordingMessaging();

  @override
  FirebaseMessaging get messaging => fakeMessaging;

  int settingsOpened = 0;

  Completer<bool>? pendingCheck;

  @override
  Future<bool> isGranted() async => pendingCheck?.future ?? granted;

  @override
  Future<bool> request() async {
    requests++;
    return granted = grantsOnRequest;
  }

  @override
  Future<void> openSystemSettings() async => settingsOpened++;
}

class _FailingTopicStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async {
    if (key.contains('wotdBucketTopic')) throw StateError('disk full');
    await super.set(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late SettingsLocalDataSource settings;
  final toasts = <String>[];
  late FakeFirestoreClient firestore;

  setUp(() async {
    toasts.clear();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    firestore = FakeFirestoreClient();
    PrismHaptics.enabled = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    await getIt.reset();
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<FirestoreClient>(firestore);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(toastChannel, null);
    AnalyticsRuntime.reset();
    PrismHaptics.enabled = true;
    await getIt.reset();
  });

  Future<void> pumpSheet(WidgetTester tester, _FakePermissions permissions, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showPrismSheet<void>(context, builder: (_) => NotificationSettingsSheet(permissions: permissions)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('one list: Wall of the Day is in, the dead Prism updates switch is out', (tester) async {
    await pumpSheet(tester, _FakePermissions(granted: true));

    expect(find.text('Wall of the Day'), findsOneWidget);
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('Recommendations'), findsOneWidget);
    expect(find.text('Streak reminders'), findsOneWidget);
    expect(find.text('Prism updates'), findsNothing);
    expect(find.text('Notifications are off for Prism.'), findsNothing);
  });

  testWidgets('a denied permission shows a banner that opens system settings', (tester) async {
    final permissions = _FakePermissions(granted: false);
    await pumpSheet(tester, permissions);

    expect(find.text('Notifications are off for Prism.'), findsOneWidget);
    // The rows stay at full contrast; the banner carries the off state.
    expect(find.ancestor(of: find.byType(PrismGroup), matching: find.byType(Opacity)), findsNothing);
    await tester.tap(find.text('Open settings'));
    expect(permissions.settingsOpened, 1);
  });

  testWidgets('turning a switch on asks for permission and keeps it off when refused', (tester) async {
    final permissions = _FakePermissions(granted: false);
    await settings.set('recommendationsSubscriber', false);
    await pumpSheet(tester, permissions);

    await tester.tap(find.text('Recommendations'));
    await tester.pump();

    expect(permissions.requests, 1);
    expect(settings.get<bool>('recommendationsSubscriber', defaultValue: false), isFalse);
    expect(toasts, isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('turning a switch on after the user grants permission saves it', (tester) async {
    final permissions = _FakePermissions(granted: false, grantsOnRequest: true);
    await settings.set('notif.wotd', false);
    await pumpSheet(tester, permissions);

    await tester.tap(find.text('Wall of the Day'));
    await tester.pump();
    await tester.pump();

    expect(permissions.requests, 1);
    expect(settings.get<bool>('notif.wotd', defaultValue: false), isTrue);
    expect(find.text('Notifications are off for Prism.'), findsNothing);
  });

  testWidgets('the Weekly Drops switch is on by default and leaves drop topics when turned off', (tester) async {
    final permissions = _FakePermissions(granted: true);
    await pumpSheet(tester, permissions);

    expect(find.text('Weekly Drops'), findsOneWidget);
    expect(settings.get<bool>('dropsSubscriber', defaultValue: true), isTrue);

    await tester.tap(find.text('Weekly Drops'));
    await tester.pump();
    await tester.pump();

    expect(settings.get<bool>('dropsSubscriber', defaultValue: true), isFalse);
    expect(permissions.fakeMessaging.unsubscribed, <String>['drops', 'drops_loc_v1']);

    await tester.tap(find.text('Weekly Drops'));
    await tester.pump();
    await tester.pump();

    expect(settings.get<bool>('dropsSubscriber', defaultValue: false), isTrue);
    expect(permissions.fakeMessaging.subscribed, <String>['drops_loc_v1']);
  });

  testWidgets('turning a switch off never asks for permission', (tester) async {
    final permissions = _FakePermissions(granted: false);
    await pumpSheet(tester, permissions);

    await tester.tap(find.text('Wall of the Day'));
    await tester.pump();
    await tester.pump();

    expect(permissions.requests, 0);
    expect(settings.get<bool>('notif.wotd', defaultValue: true), isFalse);
  });

  group('guests', () {
    testWidgets('see the switches that need an account as off, disabled, with a hint', (tester) async {
      await settings.set('followersSubscriber', false);
      await settings.set('postsSubscriber', false);
      await settings.set('streakReminderSubscriber', false);
      await pumpSheet(tester, _FakePermissions(granted: true));

      expect(find.text('Sign in to turn on'), findsNWidgets(3));
      final List<PrismSwitchRow> rows = tester.widgetList<PrismSwitchRow>(find.byType(PrismSwitchRow)).toList();
      expect(rows.where((PrismSwitchRow row) => row.onChanged == null), hasLength(3));

      await tester.tap(find.text('Followers'));
      await tester.pump();
      expect(settings.get<bool>('followersSubscriber', defaultValue: false), isFalse);
      expect(toasts, isEmpty);
    });

    testWidgets('can still turn a switch off on this device, and then see the hint', (tester) async {
      await pumpSheet(tester, _FakePermissions(granted: true));
      expect(find.text('Sign in to turn on'), findsNothing);

      await tester.tap(find.text('Streak reminders'));
      await tester.pump();
      await tester.pump();

      expect(settings.get<bool>('streakReminderSubscriber', defaultValue: true), isFalse);
      expect(toasts, isEmpty);
      expect(find.text('Sign in to turn on'), findsOneWidget);
    });

    testWidgets('keep Wall of the Day and Recommendations available', (tester) async {
      await settings.set('recommendationsSubscriber', false);
      await pumpSheet(tester, _FakePermissions(granted: true));

      await tester.tap(find.text('Recommendations'));
      await tester.pump();
      await tester.pump();

      expect(settings.get<bool>('recommendationsSubscriber', defaultValue: false), isTrue);
    });
  });

  group('signed-in users', () {
    setUp(() => app_state.prismUser = profileUser(id: 'uid1'));

    testWidgets('can turn the account switches on without a hint', (tester) async {
      await settings.set('followersSubscriber', false);
      await pumpSheet(tester, _FakePermissions(granted: true));

      expect(find.text('Sign in to turn on'), findsNothing);
      await tester.tap(find.text('Followers'));
      await tester.pump();
      await tester.pump();

      expect(settings.get<bool>('followersSubscriber', defaultValue: false), isTrue);
    });

    testWidgets('the Recommendations switch is saved as marketingPushes next to followerAlerts', (tester) async {
      await pumpSheet(tester, _FakePermissions(granted: true));

      await tester.tap(find.text('Recommendations'));
      await tester.pump();
      await tester.pump();

      expect(settings.get<bool>('recommendationsSubscriber', defaultValue: true), isFalse);
      final write = firestore.writes.singleWhere((w) => w.data?.containsKey('marketingPushes') ?? false);
      expect((write.collection, write.id), ('usersv2/uid1/private', 'session'));
      expect(write.data, <String, dynamic>{'marketingPushes': false});
    });

    testWidgets('every switch is announced by its own title, the first one too', (tester) async {
      await pumpSheet(tester, _FakePermissions(granted: true));

      const List<String> titles = <String>[
        'Wall of the Day',
        'Weekly Drops',
        'Followers',
        'Posts',
        'Folders you follow',
        'Topics you follow',
        'Recommendations',
        'Streak reminders',
      ];
      final List<Element> switches = find.byType(Switch).evaluate().toList();
      expect(switches, hasLength(titles.length));
      for (int i = 0; i < titles.length; i++) {
        final SemanticsData data = tester.getSemantics(find.byWidget(switches[i].widget)).getSemanticsData();
        expect(data.label, startsWith('${titles[i]}\n'), reason: 'switch $i');
        expect(data.flagsCollection.isToggled, isNot(Tristate.none), reason: 'switch $i');
      }
    });
  });

  testWidgets('the sheet title keeps the readable ink, not the titleMedium colour', (tester) async {
    final ThemeData theme = ThemeData.dark().copyWith(
      textTheme: ThemeData.dark().textTheme.copyWith(titleMedium: const TextStyle(color: Color(0xFF2F2F2F))),
    );
    await pumpSheet(tester, _FakePermissions(granted: true), theme: theme);

    final Color? color = tester.widget<Text>(find.text('Notification preferences')).style?.color;
    expect(color, theme.colorScheme.onSurface);
    expect(color, isNot(const Color(0xFF2F2F2F)));
  });

  testWidgets('toggling a switch flips at 0ms while persistence is slow and rolls back on permanent error', (
    tester,
  ) async {
    final Completer<void> firstSave = Completer<void>();
    final _ControlledLocalStore controlled = _ControlledLocalStore(
      onSet: (String key, Object? value) async {
        if (key == 'settings.dropsSubscriber' && value == false) {
          await firstSave.future;
          throw StateError('disk error');
        }
      },
    );
    settings = SettingsLocalDataSource(controlled);
    await getIt.reset();
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<FirestoreClient>(firestore);

    await pumpSheet(tester, _FakePermissions(granted: true));
    Switch dropsSwitch() => tester.widget<Switch>(
      find.descendant(
        of: find.ancestor(of: find.text('Weekly Drops'), matching: find.byType(PrismSwitchRow)),
        matching: find.byType(Switch),
      ),
    );
    expect(dropsSwitch().value, isTrue);

    await tester.tap(find.text('Weekly Drops'));
    await tester.pump();
    // Flipped immediately at 0ms before persistence completed!
    expect(dropsSwitch().value, isFalse);

    firstSave.complete();
    await tester.pumpAndSettle();
    // Rolled back on permanent error + showed toast!
    expect(dropsSwitch().value, isTrue);
    expect(toasts, isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a permission check that ends after the sheet closed shows no banner', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final permissions = _FakePermissions(granted: false)..pendingCheck = Completer<bool>();
    await pumpSheet(tester, permissions);
    await tester.pumpWidget(const SizedBox.shrink());
    permissions.pendingCheck!.complete(false);
    await tester.pump();

    expect(analytics.events.map((e) => e.toWireParameters()['action']), isNot(contains('permission_banner_shown')));
  });

  for (final bool fails in <bool>[true, false]) {
    testWidgets('a Wall of the Day change that ${fails ? 'fails' : 'works'} is tracked as that', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      if (fails) {
        getIt.unregister<SettingsLocalDataSource>();
        getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_FailingTopicStore()));
      }
      await pumpSheet(tester, _FakePermissions(granted: true));
      await tester.tap(find.text('Wall of the Day'));
      await tester.pumpAndSettle();

      expect(
        analytics.events.where((e) => e.eventName == 'notification_preference_changed'),
        fails ? isEmpty : hasLength(1),
      );
      expect(
        analytics.events.map((e) => e.toWireParameters()['action']),
        fails ? contains('toggle_failed') : isNot(contains('toggle_failed')),
      );
      await tester.pump(const Duration(seconds: 1));
    });
  }
}

class _ControlledLocalStore extends InMemoryLocalStore {
  _ControlledLocalStore({required this.onSet});

  final Future<void> Function(String key, Object? value) onSet;

  @override
  Future<void> set(String key, Object? value) async {
    await onSet(key, value);
    await super.set(key, value);
  }
}
