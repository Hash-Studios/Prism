// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';

import '../support/fake_app_analytics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });
  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = createGuestPrismUser();
    NamelessSession.startForTesting = () async => false;
  });
  tearDown(() {
    NamelessSession.reset();
    AnalyticsRuntime.reset();
  });

  Future<void> open(WidgetTester tester, {String? title}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(requireSignedInAction(context, title: title)),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the sheet names what the user wanted', (tester) async {
    await open(tester, title: 'Sign in to save this wallpaper');
    expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
    expect(find.text('Sign in to Prism'), findsNothing);
  });

  testWidgets('without an action the sheet keeps its general title', (tester) async {
    await open(tester);
    expect(find.text('Sign in to Prism'), findsOneWidget);
    // The first run no longer shows the terms, so the sheet has to.
    expect(find.textContaining('By continuing you agree', findRichText: true), findsOneWidget);
  });

  testWidgets('Android tells people who joined with Apple where that account opens', (tester) async {
    await open(tester);
    expect(find.textContaining('Joined with Apple?'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iOS offers Apple sign-in, and a lost connection says so', (tester) async {
    final List<String> messages = <String>[];
    const MethodChannel channel = MethodChannel('PonnamKarthik/fluttertoast');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'showToast') messages.add((call.arguments as Map)['msg'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final SignInWithApplePlatform apple = SignInWithApplePlatform.instance;
    SignInWithApplePlatform.instance = _OfflineApple();
    addTearDown(() => SignInWithApplePlatform.instance = apple);

    await open(tester);
    expect(find.textContaining('Joined with Apple?'), findsNothing);
    await tester.tap(find.text('Continue with Apple'));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(messages, <String>['Apple sign-in failed. Check your connection and try again.']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

class _OfflineApple extends SignInWithApplePlatform {
  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) async => throw const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.unknown, message: '');
}
