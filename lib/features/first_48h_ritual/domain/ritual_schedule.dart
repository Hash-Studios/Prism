import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:flutter/foundation.dart';

/// Pure timezone-aware schedule math and platform hook selection for the First-48-Hours Screen Ritual.
abstract final class RitualSchedule {
  /// Grace window for minor client clock skew when checking whether a drop is unlocked.
  static const Duration defaultClockSkewGrace = Duration(minutes: 5);

  /// Hard ATT suppression window across Days 0, 1, and 2 (72 hours from ritual start).
  static const Duration noAttWindow = Duration(hours: 72);

  /// Computes the next local drop unlock timestamp at [dropLocalHour]:00 local time, guaranteeing at least
  /// [minLeadHours] between [referenceLocal] and unlock.
  ///
  /// Example: if a user installs at 8:30 AM local time with [dropLocalHour] = 9 and [minLeadHours] = 6,
  /// today's 9:00 AM is only 30 minutes away (< 6 hours), so the drop targets tomorrow at 9:00 AM local time.
  /// If a user installs at 2:00 AM local time, today's 9:00 AM is 7 hours away (>= 6 hours), so it unlocks at 9:00 AM
  /// the same morning.
  static DateTime computeNextDropUnlockLocal({
    required DateTime referenceLocal,
    int dropLocalHour = 9,
    int minLeadHours = 6,
  }) {
    final DateTime local = referenceLocal.isUtc ? referenceLocal.toLocal() : referenceLocal;
    final int minLeadSeconds = minLeadHours * Duration.secondsPerHour;
    DateTime candidate = DateTime(local.year, local.month, local.day, dropLocalHour);
    while (candidate.difference(local).inSeconds < minLeadSeconds) {
      candidate = DateTime(candidate.year, candidate.month, candidate.day + 1, dropLocalHour);
    }
    return candidate;
  }

  /// True once [now] has reached [unlockAtUtc] (minus [clockSkewGrace]).
  static bool isUnlockReady({
    required DateTime now,
    required DateTime unlockAtUtc,
    Duration clockSkewGrace = defaultClockSkewGrace,
  }) => !now.toUtc().isBefore(unlockAtUtc.toUtc().subtract(clockSkewGrace));

  /// True when the user missed Day 1 completely and returned on a later local calendar day.
  static bool isMissedDay1({required DateTime now, required DateTime day1UnlockAtUtc}) {
    final DateTime localNow = now.isUtc ? now.toLocal() : now;
    final DateTime localUnlock = day1UnlockAtUtc.toLocal();
    final DateTime todayDate = DateTime(localNow.year, localNow.month, localNow.day);
    final DateTime unlockDate = DateTime(localUnlock.year, localUnlock.month, localUnlock.day);
    return todayDate.isAfter(unlockDate);
  }

  /// Rounded whole hours from [from] until [unlockAtUtc], clamped at 0.
  static int leadTimeHours({required DateTime from, required DateTime unlockAtUtc}) {
    final int minutes = unlockAtUtc.toUtc().difference(from.toUtc()).inMinutes;
    if (minutes <= 0) return 0;
    return (minutes / 60).round();
  }

  /// Compact countdown label for the Home feed strip (for example `14h 20m` or `45m`).
  static String formatTimeUntil({required DateTime now, required DateTime unlockAtUtc}) {
    final Duration remaining = unlockAtUtc.toUtc().difference(now.toUtc());
    if (remaining <= Duration.zero) return '0m';
    final int totalMinutes = (remaining.inSeconds / 60).ceil();
    final int hours = totalMinutes ~/ 60;
    final int minutes = totalMinutes % 60;
    if (hours <= 0) return '${minutes}m';
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }

  /// When the no-ATT window ends, or null outside it. It starts with the install, so the prompt also waits before the
  /// first save, and ends after [noAttWindow] even when the user never claims a drop, because ads wait for the answer.
  /// A start more than [noAttWindow] ahead of [now] comes from a wrong phone clock and does not hold.
  static DateTime? noAttWindowEnd({
    required First48hRitualState state,
    required DateTime now,
    DateTime? installedAtUtc,
  }) {
    final DateTime? start =
        installedAtUtc ?? (state.stage == RitualStage.notStarted ? null : state.startedAtUtc ?? state.firstSaveAtUtc);
    if (start == null || !isWithinNewInstall(installedAtUtc: start, now: now)) return null;
    final DateTime end = start.toUtc().add(noAttWindow);
    final DateTime longest = now.toUtc().add(noAttWindow);
    return end.isAfter(longest) ? longest : end;
  }

  /// True in the first [noAttWindow] after the install.
  static bool isWithinNewInstall({required DateTime installedAtUtc, required DateTime now}) =>
      now.toUtc().difference(installedAtUtc.toUtc()).abs() < noAttWindow;
}

/// Selects the single platform-native setup lock-in card for Day 0 (and the optional single Day-2 re-offer).
abstract final class RitualSetupHookSelector {
  /// Returns the single primary hook for [platform] and device capabilities.
  static RitualSetupHookType selectPrimary({
    required TargetPlatform platform,
    required bool androidPinWidgetSupported,
    required bool hasDayNightContrast,
    String hookMode = 'platform_default',
  }) {
    if (platform == TargetPlatform.android) {
      return switch (hookMode) {
        'accent_first' => RitualSetupHookType.androidMatchAccent,
        'autorotate_first' => RitualSetupHookType.androidAutoRotate,
        _ => androidPinWidgetSupported ? RitualSetupHookType.androidPinWidget : RitualSetupHookType.androidMatchAccent,
      };
    }
    return switch (hookMode) {
      'autorotate_first' => RitualSetupHookType.iosShortcut,
      'widget_first' => RitualSetupHookType.iosWidget,
      _ => hasDayNightContrast ? RitualSetupHookType.iosShortcut : RitualSetupHookType.iosWidget,
    };
  }

  /// Returns the quiet secondary alternate hook offered as a text link under [primary].
  static RitualSetupHookType selectAlternate({
    required RitualSetupHookType primary,
    required bool androidPinWidgetSupported,
  }) => switch (primary) {
    RitualSetupHookType.androidPinWidget => RitualSetupHookType.androidAutoRotate,
    RitualSetupHookType.androidMatchAccent => RitualSetupHookType.androidAutoRotate,
    RitualSetupHookType.androidAutoRotate =>
      androidPinWidgetSupported ? RitualSetupHookType.androidPinWidget : RitualSetupHookType.androidMatchAccent,
    RitualSetupHookType.iosWidget => RitualSetupHookType.iosShortcut,
    RitualSetupHookType.iosShortcut => RitualSetupHookType.iosWidget,
  };
}
