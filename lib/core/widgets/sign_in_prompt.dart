import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/main.dart' as main;
import 'package:flutter/material.dart';

/// Centered "sign in required" placeholder for screens that need an
/// authenticated user even on iOS, where browsing without an account is
/// otherwise allowed (Guideline 5.1.1(v)). Some reads/writes still require
/// Firebase auth per firestore.rules (e.g. coin callables, usersV2 reads).
class SignInPrompt extends StatelessWidget {
  const SignInPrompt({required this.feature, this.onSignInTapped, super.key});

  /// Human-readable feature name, e.g. "streaks", "profiles", "search".
  final String feature;

  /// Optional callback fired right before opening the sign-in flow.
  final VoidCallback? onSignInTapped;

  @override
  Widget build(BuildContext context) {
    return GlintState(
      kind: GlintStateKind.empty,
      title: context.l10n.coreSignInFeatureTitle(feature),
      body: context.l10n.coreSignInFeatureBody,
      actionLabel: context.l10n.coreSignInPromptAction,
      // GlintState's PrismButton plays the tap haptic.
      onAction: () {
        onSignInTapped?.call();
        googleSignInPopUp(context, () => main.RestartWidget.restartApp(context));
      },
    );
  }
}
