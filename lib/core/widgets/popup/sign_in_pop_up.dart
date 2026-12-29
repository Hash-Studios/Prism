import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/auth/post_sign_in.dart';
import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/state/auth_runtime.dart';
import 'package:Prism/core/widgets/popup/reviewer_sign_in_sheet.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/session/data/report_problem_service.dart' show supportEmail;
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/jam_icons_icons.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Opens the sign-in sheet. [func] runs after a successful sign-in. Completes with true after [func] ran, and with
/// false when the user leaves the sheet or sign-in does not finish. [title] names what the user wanted to do.
Future<bool> googleSignInPopUp(BuildContext context, VoidCallback func, {String? triggerSource, String? title}) {
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  final AppLocalizations l10n = context.l10n;
  final Completer<bool> signedIn = Completer<bool>();
  final String normalizedTrigger = triggerSource?.trim() ?? '';
  final String resolvedSource = normalizedTrigger.isNotEmpty
      ? normalizedTrigger
      : (AnalyticsRouteObserver.activeScreenName ?? 'unknown');
  final LifecycleDwellSession dwell = LifecycleDwellSession()
    ..attach()
    ..start();
  bool loaderVisible = false;
  bool started = false;
  AuthMethodValue? chosenMethod;

  unawaited(analytics.track(SignInPromptShownEvent(triggerSource: resolvedSource)));

  void finish(bool value, SignInPromptResultValue result) {
    if (!signedIn.isCompleted) {
      final int durationMs = dwell.finish();
      dwell.dispose();
      unawaited(
        analytics.track(
          SignInPromptResultEvent(
            triggerSource: resolvedSource,
            result: result,
            authMethod: chosenMethod,
            durationMs: durationMs,
          ),
        ),
      );
      signedIn.complete(value);
    }
  }

  void closeLoaderIfVisible() {
    if (!loaderVisible || !navigator.mounted) {
      return;
    }
    navigator.pop();
    loaderVisible = false;
  }

  void runSignIn(
    Future<SignInOutcome> Function() signIn, {
    AuthMethodValue? method,
    String Function(Object)? errorMessage,
  }) {
    started = true;
    chosenMethod = method;
    navigator.pop();
    loaderVisible = true;
    showPrismSheet<void>(
      navigator.context,
      routeName: 'sign_in_loading_sheet',
      useRootNavigator: true,
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      barrierDismissible: false,
      swipeDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: PrismSheetBody(
          showHandle: false,
          showCloseButton: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: PrismSpace.xxl),
            child: GlintState(kind: GlintStateKind.loading, title: l10n.coreSigningIn),
          ),
        ),
      ),
    );
    signIn()
        .then((outcome) {
          if (!navigator.mounted) {
            finish(false, SignInPromptResultValue.cancelled);
            return;
          }
          closeLoaderIfVisible();
          if (outcome == SignInOutcome.cancelled) {
            finish(false, SignInPromptResultValue.cancelled);
            return;
          }
          PrismHaptics.success();
          app_state.prismUser.loggedIn = true;
          app_state.persistPrismUser();
          func();
          finish(true, SignInPromptResultValue.signedIn);
        })
        .catchError((Object e) {
          finish(false, SignInPromptResultValue.failed);
          if (!navigator.mounted) {
            return;
          }
          logger.d(e.toString());
          closeLoaderIfVisible();
          toasts.error(errorMessage?.call(e) ?? l10n.coreSomethingWentWrong);
        });
  }

  Future<void> signInAsReviewer() async {
    final ReviewerCredentials? credentials = await showReviewerSignInSheet(navigator.context);
    if (credentials == null || !navigator.mounted || signedIn.isCompleted) return;
    runSignIn(
      () => globalGoogleAuth.signInAsReviewer(email: credentials.email, password: credentials.password),
      errorMessage: (error) => reviewerSignInErrorMessage(error, l10n),
    );
  }

  showPrismSheet<void>(
    context,
    routeName: 'sign_in_sheet',
    useRootNavigator: true,
    builder: (_) => PrismSheetBody(
      mood: GlintMood.happy,
      centered: true,
      title: title ?? l10n.coreSignInPopupTitle,
      message: l10n.coreSignInPopupBody,
      actions: <Widget>[
        if (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS)
          _AppleButton(
            l10n: l10n,
            onPressed: () => runSignIn(
              globalAppleAuth.signInWithApple,
              method: AuthMethodValue.apple,
              errorMessage: (error) => appleSignInErrorMessage(error, l10n),
            ),
          ),
        PrismButton(
          label: l10n.coreContinueWithGoogle,
          icon: JamIcons.google,
          variant: PrismButtonVariant.tonal,
          expand: true,
          onPressed: () => runSignIn(
            globalGoogleAuth.signInWithGoogle,
            method: AuthMethodValue.google,
            errorMessage: (error) => googleSignInErrorMessage(error, l10n),
          ),
        ),
        PrismButton(
          label: l10n.coreCancelSignIn,
          variant: PrismButtonVariant.ghost,
          expand: true,
          onPressed: () => navigator.pop(),
        ),
      ],
      child: defaultTargetPlatform == TargetPlatform.android
          ? Builder(
              // Touch and hold opens the Google Play reviewer sign-in. Nothing on the screen shows it.
              builder: (context) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onLongPress: () => unawaited(signInAsReviewer()),
                child: Text(
                  l10n.coreAppleAccountOnAndroid(supportEmail),
                  textAlign: TextAlign.center,
                  style: PrismTextStyles.caption(context),
                ),
              ),
            )
          : null,
    ),
  ).then(
    (_) {
      if (!started) finish(false, SignInPromptResultValue.dismissed);
    },
    onError: (Object _) {
      if (!started) finish(false, SignInPromptResultValue.dismissed);
    },
  );
  return signedIn.future;
}

/// "Continue with Apple" in Apple's own colours: black on light themes, white on dark themes.
class _AppleButton extends StatelessWidget {
  const _AppleButton({required this.l10n, required this.onPressed});

  final AppLocalizations l10n;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color bg = dark ? Colors.white : Colors.black;
    final Color fg = dark ? Colors.black : Colors.white;
    return PressScale(
      child: FilledButton.icon(
        onPressed: () {
          PrismHaptics.tap();
          onPressed();
        },
        icon: const Icon(Icons.apple, size: 22),
        label: Text(l10n.coreContinueWithApple),
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          minimumSize: const Size(double.infinity, 52),
          textStyle: PrismTextStyles.button,
          splashFactory: NoSplash.splashFactory,
        ),
      ),
    );
  }
}
