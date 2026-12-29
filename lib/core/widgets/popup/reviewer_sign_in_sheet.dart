import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:flutter/material.dart';

typedef ReviewerCredentials = ({String email, String password});

// English in every language: the steps in Play Console name these words, and nobody else is told how to open the sheet.
const String _title = 'Reviewer sign in';
const String _email = 'Email';
const String _password = 'Password';
const String _submit = 'Sign in';

/// Asks a Google Play reviewer for the email and password in Play Console's sign-in details. Completes with null when
/// the reviewer closes it. See docs/features/onboarding.md.
Future<ReviewerCredentials?> showReviewerSignInSheet(BuildContext context) => showPrismSheet<ReviewerCredentials>(
  context,
  routeName: 'reviewer_sign_in_sheet',
  useRootNavigator: true,
  builder: (_) => const _ReviewerSignInSheet(),
);

class _ReviewerSignInSheet extends StatefulWidget {
  const _ReviewerSignInSheet();

  @override
  State<_ReviewerSignInSheet> createState() => _ReviewerSignInSheetState();
}

class _ReviewerSignInSheetState extends State<_ReviewerSignInSheet> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _filled => _emailController.text.trim().isNotEmpty && _passwordController.text.isNotEmpty;

  void _send() {
    if (!_filled) return;
    Navigator.of(context).pop((email: _emailController.text.trim(), password: _passwordController.text));
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      title: _title,
      actions: <Widget>[PrismButton(label: _submit, expand: true, onPressed: _filled ? _send : null)],
      child: Column(
        children: <Widget>[
          PrismTextField(
            controller: _emailController,
            label: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: PrismSpace.md),
          PrismTextField(
            controller: _passwordController,
            label: _password,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _send(),
          ),
        ],
      ),
    );
  }
}
