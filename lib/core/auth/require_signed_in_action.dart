import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:flutter/material.dart';

String? _pendingSignInTriggerSource;

@visibleForTesting
Future<bool> Function(BuildContext context) signedInActionSignIn = (context) =>
    googleSignInPopUp(context, () {}, triggerSource: _pendingSignInTriggerSource);

Future<bool> requireSignedInAction(BuildContext context, {String? triggerSource}) async {
  if (!context.mounted) return false;
  if (app_state.prismUser.loggedIn) return true;
  final String? previousTrigger = _pendingSignInTriggerSource;
  _pendingSignInTriggerSource = triggerSource;
  final bool signedIn;
  try {
    signedIn = await signedInActionSignIn(context);
  } finally {
    _pendingSignInTriggerSource = previousTrigger;
  }
  return signedIn && context.mounted && app_state.prismUser.loggedIn;
}
