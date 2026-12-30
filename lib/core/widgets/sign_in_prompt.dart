import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Centered "sign in required" placeholder for screens that need an
/// authenticated user, although browsing without an account is otherwise
/// allowed. Some reads/writes still require Firebase auth per firestore.rules
/// (e.g. coin callables, usersV2 reads).
class SignInPrompt extends StatelessWidget {
  const SignInPrompt({required this.feature, this.onSignInTapped, this.needsAccount = false, super.key});

  /// Human-readable feature name, e.g. "streaks", "profiles", "search".
  final String feature;

  /// True when a nameless session is not enough (`requireAccountAction`).
  final bool needsAccount;

  /// Optional callback fired right before opening the sign-in flow.
  final VoidCallback? onSignInTapped;

  /// The page that shows this prompt picks it from `prismUser.loggedIn` in its own build, so that page has to build
  /// again. Rebuilds every widget up to the page's navigator, which keeps the person where they signed in.
  static void _rebuildPage(BuildContext context) {
    context.visitAncestorElements((Element ancestor) {
      if (ancestor.widget is Navigator) return false;
      ancestor.markNeedsBuild();
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return GlintState(
      kind: GlintStateKind.empty,
      title: context.l10n.coreSignInFeatureTitle(feature),
      body: context.l10n.coreSignInFeatureBody,
      actionLabel: context.l10n.coreSignInPromptAction,
      // GlintState's PrismButton plays the tap haptic.
      onAction: () async {
        onSignInTapped?.call();
        final bool signedIn = await (needsAccount ? requireAccountAction(context) : requireSignedInAction(context));
        if (signedIn && context.mounted) _rebuildPage(context);
      },
    );
  }
}
