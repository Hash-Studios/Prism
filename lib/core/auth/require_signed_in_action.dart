import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:flutter/material.dart';

String? _pendingSignInTriggerSource;
String? _pendingSignInTitle;

@visibleForTesting
Future<bool> Function(BuildContext context) signedInActionSignIn = (context) =>
    googleSignInPopUp(context, () {}, triggerSource: _pendingSignInTriggerSource, title: _pendingSignInTitle);

/// Opens the sign-in sheet when nobody is signed in. [title] names what the user wanted, such as saving a wallpaper.
Future<bool> requireSignedInAction(BuildContext context, {String? triggerSource, String? title}) async {
  if (!context.mounted) return false;
  if (app_state.prismUser.loggedIn) return true;
  final String? previousTrigger = _pendingSignInTriggerSource;
  final String? previousTitle = _pendingSignInTitle;
  _pendingSignInTriggerSource = triggerSource;
  _pendingSignInTitle = title;
  final bool signedIn;
  try {
    signedIn = await signedInActionSignIn(context);
  } finally {
    _pendingSignInTriggerSource = previousTrigger;
    _pendingSignInTitle = previousTitle;
  }
  return signedIn && context.mounted && app_state.prismUser.loggedIn;
}
