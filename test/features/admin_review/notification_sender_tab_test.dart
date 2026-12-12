import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/notification_sender_tab.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/profile_user_fixture.dart';

class _GatedNotificationFirestoreClient extends FakeFirestoreClient {
  Completer<void>? addGate;
  Object? addError;

  @override
  Future<String> addDoc(String collection, Map<String, dynamic> data, {required String sourceTag}) async {
    final Completer<void>? gate = addGate;
    if (gate != null) await gate.future;
    final Object? error = addError;
    if (error != null) throw error;
    return super.addDoc(collection, data, sourceTag: sourceTag);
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
}
