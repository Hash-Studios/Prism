import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/public_profile/views/widgets/gift_pass_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/test_firebase_auth.dart';

void main() {
  final backend = CoinsTestBackend();
  late FakeAppAnalytics analytics;
  late List<String> messages;

  final List<String> haptics = <String>[];
  void recordHaptics() {
    haptics.clear();
    PrismHaptics.enabled = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('prism/haptics'),
      (call) async {
        haptics.add(call.arguments as String);
        return null;
      },
    );
  }

  setUp(() async {
    await backend.install();
    recordHaptics();
    CoinsService.instance.balanceNotifier.value = 100;
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    messages = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async {
        if (call.method == 'showToast') messages.add((call.arguments as Map)['msg'] as String);
        return true;
      },
    );
  });
  tearDown(() async {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Gift to Ana'),
              onPressed: () => showPrismSheet<void>(
                context,
                builder: (_) => const GiftPassSheet(recipientUid: 'ana', recipientName: 'Ana'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Gift to Ana'));
    await tester.pumpAndSettle();
  }

  testWidgets('insufficient balance disables sending, then a balance update enables it', (tester) async {
    CoinsService.instance.balanceNotifier.value = CoinPolicy.giftPremiumPass - 1;
    await open(tester);
    PrismButton send() => tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Send gift'));
    expect(send().onPressed, isNull);
    expect(find.text('Earn coins'), findsOneWidget);
    CoinsService.instance.balanceNotifier.value = CoinPolicy.giftPremiumPass;
    await tester.pump();
    expect(send().onPressed, isNotNull);
    expect(find.text('Earn coins'), findsNothing);
  });

  testWidgets('a new account sees when gifts open and cannot tap Send gift', (tester) async {
    TestFirebaseAuth.instance.createdAt = DateTime.now().subtract(const Duration(days: 6, hours: 23));
    CoinsService.instance.balanceNotifier.value = CoinPolicy.giftPremiumPass - 1;
    await open(tester);

    expect(find.textContaining('Gifts open when your account is 7 days old. For you, that is '), findsOneWidget);
    expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Send gift')).onPressed, isNull);
    expect(find.text('Earn coins'), findsNothing);
  });

  testWidgets('a sheet left open turns the button on when gifts open', (WidgetTester tester) async {
    TestFirebaseAuth.instance.createdAt = DateTime.now().subtract(const Duration(days: 7) - const Duration(seconds: 2));
    await open(tester);
    PrismButton send() => tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Send gift'));
    expect(send().onPressed, isNull);

    // The account age uses the real clock, and the sheet's timer uses the test clock.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await tester.pump(const Duration(seconds: 3));
    expect(send().onPressed, isNotNull);
    expect(find.textContaining('For you, that is'), findsNothing);
  });

  for (final (String name, Duration age) in <(String, Duration)>[
    ('a 7 day old account', const Duration(days: 7)),
    ('a device clock from before the account existed', const Duration(days: -30)),
  ]) {
    testWidgets('$name can tap Send gift', (tester) async {
      TestFirebaseAuth.instance.createdAt = DateTime.now().subtract(age);
      await open(tester);

      expect(find.textContaining('Gifts open'), findsNothing);
      expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Send gift')).onPressed, isNotNull);
    });
  }

  for (final refusal in <String, String>{
    'gift_daily_limit': 'Gift limit reached for now. Try again tomorrow.',
    'gift_recipient_premium': 'Ana already has Pro.',
    'gift_sender_too_new': 'Gifts open when your account is 7 days old.',
    'gift_blocked': "You can't send a gift to this account.",
  }.entries) {
    testWidgets('server refusal ${refusal.key} closes the sheet and reports the reason', (tester) async {
      backend.onCall = (_, _) async => <String, Object?>{
        'success': false,
        'changed': false,
        'currentBalance': 100,
        'reason': refusal.key,
      };
      await open(tester);
      await tester.tap(find.text('Send gift'));
      await tester.pumpAndSettle();
      expect(find.byType(GiftPassSheet), findsNothing);
      expect(messages.single, refusal.value);
      expect(analytics.events.where((event) => event.eventName == 'gift_sent'), isEmpty);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a pending gift prevents dismissal and success records the recipient', (tester) async {
    final response = Completer<Map<String, Object?>>();
    backend.callStarted = Completer<void>();
    final calls = <Map<String, dynamic>>[];
    backend.onCall = (_, params) {
      calls.add(params);
      return response.future;
    };
    await open(tester);
    await tester.tap(find.text('Send gift'));
    await tester.pump();
    expect(tester.widget<PrismButton>(find.byType(PrismButton)).loading, isTrue);
    expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
    await tester.runAsync(() => backend.callStarted!.future);
    response.complete(<String, Object?>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 50,
      'delta': -50,
      'reason': 'ok',
    });
    await tester.pumpAndSettle();
    expect(calls.single['recipientUid'], 'ana');
    expect(find.byType(GiftPassSheet), findsNothing);
    expect(
      analytics.events.where((event) => event.eventName == 'gift_sent').single.toWireParameters(),
      containsPair('recipient_uid', 'ana'),
    );
    final outcome = analytics.events.map((e) => e.toWireParameters()).where((p) => p['action'] == 'outcome').single;
    expect(outcome['outcome'], 'sent');
    expect(outcome['duration_ms'], isA<int>());
    expect(messages.single, contains('Ana'));
    // One tap from the button and one success from the toast, never a second success.
    expect(haptics, <String>['tap', 'success']);
    await tester.pump(const Duration(seconds: 1));
  });
}
