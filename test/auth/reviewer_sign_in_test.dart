// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/views/onboarding_v2_shell.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';

import '../support/fake_app_analytics.dart';
import '../support/in_memory_local_store.dart';
import '../support/test_firebase_auth.dart';

class _RefusingAuth extends TestFirebaseAuth {
  final List<(String, String)> attempts = <(String, String)>[];

  @override
  Future<UserCredentialPlatform> signInWithEmailAndPassword(String email, String password) {
    attempts.add((email, password));
    return Future<UserCredentialPlatform>.error(FirebaseAuthException(code: 'invalid-credential'));
  }
}

class _Google extends GoogleSignInPlatform {
  int prompts = 0;

  @override
  Future<void> init(InitParameters params) async {}
  @override
  bool supportsAuthenticate() => true;
  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) {
    prompts++;
    return Future<AuthenticationResults>.error(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockOnboardingBloc extends MockBloc<OnboardingV2Event, OnboardingV2State> implements OnboardingV2Bloc {}

const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final _RefusingAuth auth = _RefusingAuth();
  final _Google google = _Google();
  final List<String> toasts = <String>[];

  setUpAll(() async {
    registerFallbackValue(const OnboardingV2Event.started());
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    // Set once: the app's one GoogleAuth keeps the FirebaseAuth it finds first.
    FirebaseAuthPlatform.instance = auth;
    GoogleSignInPlatform.instance = google;
  });

  setUp(() {
    auth.attempts.clear();
    google.prompts = 0;
    toasts.clear();
    AnalyticsRuntime.instance = FakeAppAnalytics();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, (
      call,
    ) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
    await getIt.reset();
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  // Glint loops, so no pumpAndSettle.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> signIn(WidgetTester tester) async {
    expect(find.text('Reviewer sign in'), findsOneWidget);
    expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Sign in')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, ' reviewer@example.com ');
    await tester.enterText(find.byType(TextField).last, ' typed ');
    expect(tester.widget<TextField>(find.byType(TextField).last).obscureText, isTrue);
    // Off makes Android ignore the email keyboard, and its first page then has no @ key.
    expect(tester.widget<TextField>(find.byType(TextField).first).enableSuggestions, isTrue);
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await settle(tester);
  }

  Future<Future<bool>> openSheet(WidgetTester tester, VoidCallback onSignedIn) async {
    late Future<bool> signedIn;
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => signedIn = googleSignInPopUp(context, onSignedIn),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    return signedIn;
  }

  testWidgets('a hold on the note in the sign-in sheet signs in with a password and no Google prompt', (tester) async {
    int successes = 0;
    final Future<bool> signedIn = await openSheet(tester, () => successes++);
    expect(find.textContaining('eviewer'), findsNothing);

    await tester.longPress(find.textContaining('Joined with Apple?'));
    await settle(tester);
    await signIn(tester);

    expect(auth.attempts, <(String, String)>[('reviewer@example.com', ' typed ')]);
    expect(google.prompts, 0);
    expect(toasts, <String>['Wrong email or password.']);
    expect(await signedIn, isFalse);
    expect(successes, 0);
    expect(find.text('Signing in'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a second Sign in sends the password once and closes nothing else', (tester) async {
    final Future<bool> signedIn = await openSheet(tester, () {});
    await tester.longPress(find.textContaining('Joined with Apple?'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'reviewer@example.com');
    await tester.enterText(find.byType(TextField).last, 'typed');
    await tester.pump();
    // The keyboard's Done right after the button, before the sheet is gone.
    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    expect(auth.attempts, hasLength(1));
    expect(await signedIn, isFalse);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Signing in'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the reviewer can sign in on a small phone with the keyboard open', (tester) async {
    await openSheet(tester, () {});
    await tester.longPress(find.textContaining('Joined with Apple?'));
    await settle(tester);
    tester.view.physicalSize = const Size(320, 480);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await settle(tester);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField).first, 'reviewer@example.com');
    await tester.enterText(find.byType(TextField).last, 'typed');
    await tester.pump();
    final Finder submit = find.widgetWithText(PrismButton, 'Sign in');
    await tester.ensureVisible(submit);
    await tester.pump();
    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(480 - 240));
    await tester.tap(submit);
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(auth.attempts, hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a sign-in sheet that closed under the reviewer sheet starts no sign-in', (tester) async {
    final Future<bool> signedIn = await openSheet(tester, () {});
    await tester.longPress(find.textContaining('Joined with Apple?'));
    await settle(tester);
    final BuildContext reviewerSheet = tester.element(find.text('Reviewer sign in'));
    Navigator.of(reviewerSheet).removeRouteBelow(ModalRoute.of(reviewerSheet)!);
    await settle(tester);
    expect(await signedIn, isFalse);

    await tester.enterText(find.byType(TextField).first, 'reviewer@example.com');
    await tester.enterText(find.byType(TextField).last, 'typed');
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await settle(tester);

    expect(auth.attempts, isEmpty);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Signing in'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('closing the reviewer sheet returns to the sign-in sheet, and Google still works', (tester) async {
    final Future<bool> signedIn = await openSheet(tester, () {});
    await tester.longPress(find.textContaining('Joined with Apple?'));
    await settle(tester);
    Navigator.of(tester.element(find.text('Reviewer sign in'))).pop();
    await settle(tester);
    expect(find.text('Reviewer sign in'), findsNothing);

    await tester.tap(find.text('Continue with Google'));
    await settle(tester);

    expect(google.prompts, 1);
    expect(auth.attempts, isEmpty);
    expect(await signedIn, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('onboarding', () {
    late _MockOnboardingBloc bloc;

    Future<void> hold(WidgetTester tester) async {
      bloc = _MockOnboardingBloc();
      when(() => bloc.close()).thenAnswer((_) async {});
      whenListen(bloc, const Stream<OnboardingV2State>.empty(), initialState: OnboardingV2State.initial());
      getIt
        ..registerSingleton<OnboardingV2Bloc>(bloc)
        ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      await pump(tester, const OnboardingV2Shell());
      await tester.tapAt(tester.getTopLeft(find.byIcon(Icons.check_rounded)));
      await tester.pump();
      await tester.longPress(find.text('Your screen, reimagined.'));
      await settle(tester);
    }

    testWidgets('a hold on the headline signs in with a password and no Google prompt', (tester) async {
      await hold(tester);
      await signIn(tester);

      expect(auth.attempts, <(String, String)>[('reviewer@example.com', ' typed ')]);
      expect(google.prompts, 0);
      expect(toasts, <String>['Wrong email or password.']);
      verifyInOrder(<void Function()>[
        () => bloc.add(const OnboardingV2Event.authLoadingChanged(isLoading: true)),
        () => bloc.add(const OnboardingV2Event.authLoadingChanged(isLoading: false)),
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS has no reviewer sign-in', (tester) async {
      await hold(tester);
      expect(find.text('Reviewer sign in'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
