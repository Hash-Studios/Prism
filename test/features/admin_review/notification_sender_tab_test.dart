import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/notification_sender_tab.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/profile_user_fixture.dart';

class _GatedNotificationFirestoreClient extends FakeFirestoreClient {
  Completer<void>? addGate;
  Object? addError;

  final List<String> attemptedIds = <String>[];

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) async {
    attemptedIds.add(id);
    final Completer<void>? gate = addGate;
    if (gate != null) await gate.future;
    final Object? error = addError;
    if (error != null) throw error;
    return super.setDoc(collection, id, data, merge: merge, sourceTag: sourceTag);
  }
}

void main() {
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late _GatedNotificationFirestoreClient firestore;

  Widget app() => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (BuildContext context, Widget? child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
    home: const Scaffold(body: NotificationSenderTab()),
  );

  List<String> mockToasts(WidgetTester tester) {
    final List<String> messages = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
      if (call.method == 'showToast' && call.arguments is Map) {
        final Object? msg = (call.arguments as Map<Object?, Object?>)['msg'];
        if (msg is String) messages.add(msg);
      }
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    return messages;
  }

  Future<void> pumpTab(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2200);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  setUp(() async {
    await getIt.reset();
    firestore = _GatedNotificationFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
    app_state.prismUser = profileUser();
  });

  tearDown(() async {
    await getIt.reset();
  });

  testWidgets('broadcast send confirms, clears form immediately while addDoc is in-flight, and writes payload', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final Completer<void> gate = Completer<void>();
    firestore.addGate = gate;

    await pumpTab(tester);

    await tester.enterText(find.byType(TextField).at(0), 'New Drop');
    await tester.enterText(find.byType(TextField).at(1), 'Fresh wallpapers are live.');
    await tester.pump();

    await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
    await tester.pumpAndSettle();

    // Confirmation dialog is still shown for broadcast audiences.
    expect(find.text('Send to all users?'), findsOneWidget);
    await tester.tap(find.widgetWithText(PrismButton, 'Send notification').last);
    await tester.pumpAndSettle();

    // Cleared and queued toast shown BEFORE addDoc resolves.
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, isEmpty);
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller?.text, isEmpty);
    expect(toastMessages, contains('Notification queued. The Cloud Function will send it shortly.'));
    expect(firestore.writes, isEmpty);

    gate.complete();
    await tester.pumpAndSettle();

    expect(firestore.writes, hasLength(1));
    final write = firestore.writes.single;
    expect(write.collection, FirebaseCollections.notificationRequests);
    expect(write.data?['title'], 'New Drop');
    expect(write.data?['body'], 'Fresh wallpapers are live.');
    expect(write.data?['modifier'], 'all');
    expect(write.data?['route'], 'announcement');
    expect(write.data?['requestedBy'], 'user@example.com');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('restores form snapshot and shows error toast when addDoc fails while form is empty', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final Completer<void> gate = Completer<void>();
    firestore
      ..addGate = gate
      ..addError = StateError('write failed');

    await pumpTab(tester);

    await tester.enterText(find.byType(TextField).at(0), 'Direct Ping');
    await tester.enterText(find.byType(TextField).at(1), 'Your upload is live.');
    await tester.enterText(find.byType(TextField).at(2), 'https://img.test/hero.png');
    await tester.tap(find.text('Specific user (email)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(3), 'creator@prism.test');
    await tester.tap(find.text('Wall of the Day'));
    await tester.pump();

    await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
    await tester.pump();

    // Instantly cleared and audience reset to All users.
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, isEmpty);
    expect(find.byType(TextField), findsNWidgets(3));

    gate.complete();
    await tester.pumpAndSettle();

    // Error toast shown and entire snapshot restored for 1-tap retry.
    expect(toastMessages, contains('Could not queue the notification. Try again.'));
    expect(find.byType(TextField), findsNWidgets(4));
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Direct Ping');
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller?.text, 'Your upload is live.');
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).controller?.text, 'https://img.test/hero.png');
    expect(tester.widget<TextField>(find.byType(TextField).at(3)).controller?.text, 'creator@prism.test');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('does not overwrite a new draft if the user already started typing before addDoc fails', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final Completer<void> gate = Completer<void>();
    firestore
      ..addGate = gate
      ..addError = StateError('write failed');

    await pumpTab(tester);

    await tester.tap(find.text('Specific user (email)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'First Title');
    await tester.enterText(find.byType(TextField).at(1), 'First Body');
    await tester.enterText(find.byType(TextField).at(3), 'user@prism.test');
    await tester.pump();

    await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
    await tester.pump();

    // Admin starts drafting a new notification while the first write is still in-flight.
    await tester.enterText(find.byType(TextField).at(0), 'Second Title');
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();

    expect(toastMessages, contains('Could not queue the notification. Try again.'));
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Second Title');
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller?.text, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('does not overwrite audience and route edits in an otherwise empty draft', (tester) async {
    mockToasts(tester);
    final gate = Completer<void>();
    firestore
      ..addGate = gate
      ..addError = StateError('write failed');
    await pumpTab(tester);
    await tester.tap(find.text('Specific user (email)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'First Title');
    await tester.enterText(find.byType(TextField).at(1), 'First Body');
    await tester.enterText(find.byType(TextField).at(3), 'user@prism.test');
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismChip, 'Premium users'));
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismChip, 'Followers screen'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<PrismChip>(find.widgetWithText(PrismChip, 'Premium users')).selected, isTrue);
    expect(tester.widget<PrismChip>(find.widgetWithText(PrismChip, 'Followers screen')).selected, isTrue);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  group('Retry from the error toast', () {
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();

    Future<void> pumpWithOverlay(WidgetTester tester) async {
      toasts.overlayResolver = () => navigator.currentState?.overlay;
      addTearDown(() => toasts.overlayResolver = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 2200);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: const Scaffold(body: NotificationSenderTab()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> sendDirect(WidgetTester tester, String title) async {
      await tester.tap(find.text('Specific user (email)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), title);
      await tester.enterText(find.byType(TextField).at(1), 'Body of $title');
      await tester.enterText(find.byType(TextField).at(3), 'user@prism.test');
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
      await tester.pump();
    }

    testWidgets('Retry resends the failed notification with the same request ID and keeps the new draft', (
      WidgetTester tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await sendDirect(tester, 'First Title');
      await tester.enterText(find.byType(TextField).at(0), 'Second Title');
      await tester.pump();

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Could not queue the notification. Try again.'), findsOneWidget);
      expect(firestore.writes, isEmpty);

      firestore
        ..addGate = null
        ..addError = null;
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(firestore.attemptedIds, hasLength(2));
      expect(firestore.attemptedIds.toSet(), hasLength(1));
      expect(firestore.writes, hasLength(1));
      expect(firestore.writes.single.id, firestore.attemptedIds.first);
      expect(firestore.writes.single.data?['title'], 'First Title');
      expect(firestore.writes.single.data?['modifier'], 'user@prism.test');
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Second Title');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Retry after the draft was restored clears the unedited form once it saves', (
      WidgetTester tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await sendDirect(tester, 'Only Title');
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Only Title');

      firestore
        ..addGate = null
        ..addError = null;
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(firestore.writes, hasLength(1));
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('sending the restored, unedited draft again reuses the failed request ID', (WidgetTester tester) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await sendDirect(tester, 'Only Title');
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Only Title');

      firestore
        ..addGate = null
        ..addError = null;
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
      await tester.pumpAndSettle();

      expect(firestore.attemptedIds, hasLength(2));
      expect(firestore.attemptedIds.toSet(), hasLength(1));
      expect(firestore.writes, hasLength(1));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a restored draft typed away and back still reuses the failed request ID', (WidgetTester tester) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await sendDirect(tester, 'Only Title');
      gate.complete();
      await tester.pump();
      await tester.pump();

      firestore
        ..addGate = null
        ..addError = null;
      await tester.enterText(find.byType(TextField).at(0), 'Only Titl');
      await tester.enterText(find.byType(TextField).at(0), 'Only Title');
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
      await tester.pumpAndSettle();

      expect(firestore.attemptedIds, hasLength(2));
      expect(firestore.attemptedIds.toSet(), hasLength(1));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Retry shows the queued toast right away, like Send', (WidgetTester tester) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await sendDirect(tester, 'Only Title');
      gate.complete();
      await tester.pump();
      await tester.pump();

      firestore
        ..addGate = Completer<void>()
        ..addError = null;
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pump();

      expect(find.text('Notification queued. The Cloud Function will send it shortly.'), findsOneWidget);
      expect(firestore.writes, isEmpty);
      firestore.addGate!.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a Retry that saves during confirmation keeps the payload and processing metadata', (
      WidgetTester tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      firestore
        ..addGate = gate
        ..addError = StateError('write failed');
      await pumpWithOverlay(tester);

      await tester.enterText(find.byType(TextField).at(0), 'Broadcast');
      await tester.enterText(find.byType(TextField).at(1), 'Body of Broadcast');
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification').last);
      await tester.pump();
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'Broadcast');

      // Retry is in flight while the admin also sends the restored draft and the confirm dialog opens.
      final Completer<void> retryGate = Completer<void>();
      firestore
        ..addGate = retryGate
        ..addError = null;
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
      await tester.pumpAndSettle();
      expect(find.text('Send to all users?'), findsOneWidget);

      retryGate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, isEmpty);
      final request = firestore.docs[FirebaseCollections.notificationRequests]!.values.single;
      final processedAt = DateTime.utc(2026, 12, 12);
      request.addAll({'processed': true, 'processedAt': processedAt, 'fcmTopic': 'all'});
      firestore.addGate = null;
      // Let the queued toast leave so it does not cover the dialog's button.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Send notification').last);
      await tester.pumpAndSettle();

      expect(find.text('Send to all users?'), findsNothing);
      expect(firestore.attemptedIds, hasLength(3));
      expect(firestore.writes.map((w) => w.data?['title']), everyElement('Broadcast'));
      expect(firestore.attemptedIds.toSet(), hasLength(1));
      final saved = firestore.docs[FirebaseCollections.notificationRequests]!.values.single;
      expect(saved['processed'], isTrue);
      expect(saved['processedAt'], processedAt);
      expect(saved['fcmTopic'], 'all');
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
