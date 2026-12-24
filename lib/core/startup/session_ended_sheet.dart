import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/guest_browsing_policy.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';

/// Tells the user the session ended and offers the usual sign-in sheet. [onSignedIn] runs after a successful sign-in.
Future<void> showSessionEndedSheet(BuildContext context, {required VoidCallback onSignedIn}) async {
  StartupModalSlot.shown.value = true;
  StartupModalSlot.markPromptShown();
  final LifecycleDwellSession dwell = LifecycleDwellSession()
    ..attach()
    ..start();
  unawaited(analytics.track(SessionEndedShownEvent(guestAllowed: guestBrowsingAllowed)));
  bool? rawChoice;
  final bool signIn;
  final int durationMs;
  try {
    signIn = await showStartupChoiceSheet(
      context,
      routeName: 'session_ended_sheet',
      message: context.l10n.wallpaperSessionEnded,
      confirmLabel: context.l10n.wallpaperSignIn,
      dismissLabel: context.l10n.coreNotNow,
      onResult: (bool? result) => rawChoice = result,
    );
    durationMs = dwell.finish();
  } finally {
    dwell.dispose();
  }
  final SessionEndedActionValue action = switch (rawChoice) {
    true => SessionEndedActionValue.reSignIn,
    false when guestBrowsingAllowed => SessionEndedActionValue.continueGuest,
    _ => SessionEndedActionValue.dismissed,
  };
  unawaited(analytics.track(SessionEndedActionEvent(action: action, durationMs: durationMs)));
  if (signIn && context.mounted) googleSignInPopUp(context, onSignedIn, triggerSource: 'session_ended');
}
