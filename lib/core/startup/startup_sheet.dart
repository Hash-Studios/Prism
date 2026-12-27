import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Tracks whether this session already showed a sheet that Prism opened on its own, such as the notification
/// pre-prompt or the session ended sheet. A feature that wants to open one checks [shown] first, so a user never gets
/// two in a row.
// ignore: avoid_classes_with_only_static_members
abstract final class StartupModalSlot {
  static final ValueNotifier<bool> shown = ValueNotifier<bool>(false);

  /// When Prism last showed a prompt on its own. Feature hints wait 10 minutes after it.
  static final ValueNotifier<DateTime?> lastPromptAt = ValueNotifier<DateTime?>(null);

  static int _holds = 0;

  /// True while another sheet or paywall is holding the slot open.
  static bool get isHeld => _holds > 0;

  /// Takes the slot. Returns false when another startup sheet already has it.
  static bool tryClaim() {
    if (shown.value || _holds > 0) return false;
    shown.value = true;
    markPromptShown();
    return true;
  }

  /// Keeps other prompts out while [show] is open, then frees the slot. The daily and badge sheets use it. The daily
  /// one opens most days, so keeping the slot for the whole session would block the rating and notification prompts.
  static Future<void> holdWhile(Future<void> Function() show, {bool markShown = true}) async {
    _holds++;
    if (markShown) markPromptShown();
    try {
      await show();
    } finally {
      if (_holds > 0) _holds--;
    }
  }

  /// True in the first session until the user opens a wallpaper. The reward and badge sheets wait for it.
  static bool get waitsForFirstWallpaper {
    final AnalyticsSessionManager session = AnalyticsSessionManager.instance;
    return session.sessionNumber == 1 && session.wallpapersViewed == 0;
  }

  /// Records a prompt that does not take the slot, such as What's new.
  static void markPromptShown() => lastPromptAt.value = DateTime.now();

  @visibleForTesting
  static void reset() {
    shown.value = false;
    _holds = 0;
    lastPromptAt.value = null;
  }
}

/// A one-line question in a bottom sheet. Resolves to true only when the user taps [confirmLabel].
Future<bool> showStartupChoiceSheet(
  BuildContext context, {
  required String message,
  required String confirmLabel,
  required String dismissLabel,
  String? routeName,
  void Function(bool? rawResult)? onResult,
}) async {
  final bool? confirmed = await showPrismSheet<bool>(
    context,
    routeName: routeName,
    builder: (BuildContext sheetContext) => PrismSheetBody(
      actions: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: PrismButton(
                label: dismissLabel,
                variant: PrismButtonVariant.ghost,
                maxLines: 2,
                expand: true,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ),
            const SizedBox(width: PrismSpace.sm),
            Expanded(
              child: PrismButton(
                label: confirmLabel,
                maxLines: 2,
                expand: true,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
            ),
          ],
        ),
      ],
      child: Text(message, style: PrismTextStyles.cardTitle(sheetContext)),
    ),
  );
  onResult?.call(confirmed);
  return confirmed ?? false;
}
