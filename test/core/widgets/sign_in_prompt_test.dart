import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Sign in plays one tap haptic and opens the sign-in sheet', (tester) async {
    final bool wasEnabled = PrismHaptics.enabled;
    PrismHaptics.enabled = true;
    final List<Object?> haptics = <Object?>[];
    const MethodChannel hapticsChannel = MethodChannel('prism/haptics');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(hapticsChannel, (MethodCall call) async {
      haptics.add(call.arguments);
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(hapticsChannel, null);
      PrismHaptics.enabled = wasEnabled;
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SignInPrompt(feature: 'streaks')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(haptics, <Object?>['tap'], reason: "GlintState's PrismButton owns the tap haptic");
    expect(find.text('Sign in to Prism'), findsOneWidget);
  });

  for (final bool signsIn in <bool>[true, false]) {
    testWidgets('${signsIn ? 'signing in shows' : 'cancelling keeps the prompt on'} the page the person was on', (
      tester,
    ) async {
      app_state.prismUser = createGuestPrismUser();
      final original = signedInActionSignIn;
      signedInActionSignIn = (_) async => app_state.prismUser.loggedIn = signsIn;
      addTearDown(() {
        signedInActionSignIn = original;
        app_state.prismUser = createGuestPrismUser();
      });
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Text('home'),
        ),
      );
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => const _RewardsLikePage()));
      // Glint never stops moving, so the page never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('rewards'), findsNothing);

      await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('rewards'), signsIn ? findsOneWidget : findsNothing);
      expect(find.byType(SignInPrompt), signsIn ? findsNothing : findsOneWidget);
      expect(find.text('home'), findsNothing);
    });
  }
}

/// Picks its body from the session in its own build, like the Rewards page.
class _RewardsLikePage extends StatelessWidget {
  const _RewardsLikePage();

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: app_state.prismUser.loggedIn ? const Text('rewards') : const SignInPrompt(feature: 'rewards'));
}
