import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:flutter/material.dart';

String? _pendingSignInTriggerSource;
String? _pendingSignInTitle;

@visibleForTesting
Future<bool> Function(BuildContext context) signedInActionSignIn = (context) =>
    googleSignInPopUp(context, () {}, triggerSource: _pendingSignInTriggerSource, title: _pendingSignInTitle);

/// How long a tap waits for a nameless session before it asks for sign-in.
const Duration _namelessWait = Duration(seconds: 6);
bool _waitingForNameless = false;

/// For anything that is private to the person: saving, setting, favourites, private folders, coins, Pro. Makes a nameless
/// session when there is none, and opens the sign-in sheet only when that fails. [title] names what the user wanted, such
/// as saving a wallpaper. What other people see needs [requireAccountAction].
Future<bool> requireSignedInAction(BuildContext context, {String? triggerSource, String? title}) async {
  if (!context.mounted) return false;
  if (app_state.prismUser.loggedIn) return true;
  if (NamelessSession.canStart) {
    // A second tap during the wait must not open a second sheet.
    if (_waitingForNameless) return false;
    _waitingForNameless = true;
    final bool ready;
    try {
      ready = await NamelessSession.ensure(source: 'action').timeout(_namelessWait, onTimeout: () => false);
    } finally {
      _waitingForNameless = false;
    }
    if (ready || !context.mounted) return ready && context.mounted;
  }
  return _openSignIn(context, triggerSource: triggerSource, title: title, done: () => app_state.prismUser.loggedIn);
}

/// For what other people see, and for what moves coins between people: uploads, comments, follows, shared and public
/// folders, votes, tips, invites and reports. A nameless session is not enough, because anyone can make many of them.
/// `functions/src/__tests__/callerAccess.test.ts` has the same split for the server.
Future<bool> requireAccountAction(BuildContext context, {String? triggerSource, String? title}) async {
  if (!context.mounted) return false;
  if (app_state.prismUser.hasAccount) return true;
  return _openSignIn(context, triggerSource: triggerSource, title: title, done: () => app_state.prismUser.hasAccount);
}

Future<bool> _openSignIn(
  BuildContext context, {
  required String? triggerSource,
  required String? title,
  required bool Function() done,
}) async {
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
  return signedIn && context.mounted && done();
}
