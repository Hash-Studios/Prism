import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/views/pages/f0_auth_page.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_terms_row.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockOnboardingBloc extends MockBloc<OnboardingV2Event, OnboardingV2State> implements OnboardingV2Bloc {}

void main() {
  late _MockOnboardingBloc bloc;
  late TapGestureRecognizer legalTap;
  late TapGestureRecognizer privacyTap;
  int google = 0;
  int apple = 0;
  int browse = 0;
  int reviewer = 0;
  int agreed = 0;

  setUp(() {
    bloc = _MockOnboardingBloc();
    legalTap = TapGestureRecognizer();
    privacyTap = TapGestureRecognizer();
    google = apple = browse = reviewer = agreed = 0;
    when(() => bloc.state).thenReturn(OnboardingV2State.initial());
  });

  tearDown(() {
    legalTap.dispose();
    privacyTap.dispose();
  });

  Future<void> pumpWelcome(WidgetTester tester, {bool loading = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(() => bloc.state).thenReturn(OnboardingV2State.initial().copyWith(isAuthLoading: loading));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: prismLightThemes.first.theme,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return BlocProvider<OnboardingV2Bloc>.value(
                value: bloc,
                child: F0AuthPage(
                  onTermsAgreed: () => agreed++,
                  legalTap: legalTap,
                  privacyTap: privacyTap,
                  onGoogle: () => google++,
                  onApple: () => apple++,
                  onBrowse: () => browse++,
                  onReviewer: () => reviewer++,
                ),
              );
            },
          ),
        ),
      ),
    );
    // The staggered entrance starts on a timer, then animates on the next frames.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the welcome step shows the pitch and the terms row', (tester) async {
    await pumpWelcome(tester);

    expect(find.text('Your screen, reimagined.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsNothing);
    expect(find.text('Browse without an account'), findsOneWidget);
    expect(find.text('By continuing you agree to the Terms and Privacy policy', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
  });

  testWidgets('the first tap on a button agrees to the terms and goes on', (tester) async {
    await pumpWelcome(tester);

    await tester.tap(find.text('Continue with Google'));

    expect((agreed, google), (1, 1));
  });

  testWidgets('a screen reader reaches and activates both links', (tester) async {
    int legalTaps = 0;
    int privacyTaps = 0;
    legalTap.onTap = () => legalTaps++;
    privacyTap.onTap = () => privacyTaps++;
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pumpWelcome(tester);

    for (final String link in <String>['Terms', 'Privacy policy']) {
      final SemanticsFinder node = find.semantics.byLabel(link);
      expect(node, findsOne, reason: link);
      tester.semantics.tap(node);
    }
    expect((legalTaps, privacyTaps), (1, 1));
    semantics.dispose();
  });

  testWidgets('welcome page fits all locales at 320x568 with 2x text without overflow', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      for (final Locale locale in AppLocalizations.supportedLocales) {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: prismLightThemes.first.theme,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: BlocProvider<OnboardingV2Bloc>.value(
                  value: bloc,
                  child: F0AuthPage(
                    onTermsAgreed: () => agreed++,
                    legalTap: legalTap,
                    privacyTap: privacyTap,
                    onGoogle: () => google++,
                    onApple: () => apple++,
                    onBrowse: () => browse++,
                    onReviewer: () => reviewer++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        expect(tester.takeException(), isNull, reason: 'locale $locale');
        expect(find.byType(OnboardingTermsRow), findsOneWidget, reason: 'locale $locale');
      }
    } finally {
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('only a hold on the headline opens the reviewer sign-in', (tester) async {
    const String headline = 'Your screen, reimagined.';
    await pumpWelcome(tester);
    expect(find.textContaining('eviewer'), findsNothing);
    await tester.tap(find.text(headline));
    await tester.tap(find.text('Continue with Google'));
    expect((reviewer, google), (0, 1));

    await tester.longPress(find.text(headline));
    expect((reviewer, google), (1, 1));
  });

  testWidgets('iOS adds Apple and guest browsing, and both agree to the terms', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pumpWelcome(tester);
      expect(find.text('Continue with Apple'), findsOneWidget);

      await tester.tap(find.text('Continue with Apple'));
      await tester.tap(find.text('Browse without an account'));

      expect((apple, browse, agreed), (1, 1, 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final TargetPlatform platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('the terms come before every button on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await pumpWelcome(tester);

        final double termsBottom = tester.getBottomLeft(find.byType(OnboardingTermsRow)).dy;
        for (final String label in <String>[
          if (platform == TargetPlatform.iOS) 'Continue with Apple',
          'Continue with Google',
          'Browse without an account',
        ]) {
          expect(termsBottom, lessThanOrEqualTo(tester.getTopLeft(find.text(label)).dy), reason: label);
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('Android offers guest browsing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await pumpWelcome(tester);
      expect(find.text('Continue with Apple'), findsNothing);

      await tester.tap(find.text('Browse without an account'));

      expect(browse, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a running sign-in puts a spinner in the button and blocks a second tap', (tester) async {
    await pumpWelcome(tester, loading: true);

    expect(find.byType(PrismSpinner), findsOneWidget);
    await tester.tap(find.byType(PrismSpinner));
    expect(google, 0);
  });

  testWidgets('a running sign-in also blocks guest browsing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pumpWelcome(tester, loading: true);

      final Finder guest = find.text('Browse without an account');
      final Rect atRest = tester.getRect(guest);
      final TestGesture press = await tester.startGesture(tester.getCenter(guest));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getRect(guest), atRest);
      await press.up();

      expect(browse, 0);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
