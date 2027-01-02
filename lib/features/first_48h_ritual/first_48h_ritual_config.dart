import 'package:Prism/core/startup/firebase_init.dart';
import 'package:flutter/foundation.dart';

/// Remote Config flags for the First-48-Hours Screen Ritual.
///
/// The master switch [enabledKey] defaults to `false` everywhere until explicitly enabled in Remote Config
/// (or overridden in tests), so existing onboarding and post-set flows stay unchanged by default.
abstract final class First48hRitualConfig {
  static const String enabledKey = 'ritual_48h_enabled';
  static const String quizRoundsKey = 'ritual_quiz_rounds';
  static const String setupHookModeKey = 'ritual_setup_hook_mode';
  static const String teaserMinLeadHoursKey = 'ritual_teaser_min_lead_hours';
  static const String dropLocalHourKey = 'ritual_drop_local_hour';
  static const String day2BackupPromptKey = 'ritual_day2_backup_prompt';

  static const int defaultQuizRounds = 3;
  static const String defaultSetupHookMode = 'platform_default';
  static const int defaultTeaserMinLeadHours = 6;
  static const int defaultDropLocalHour = 9;
  static const bool defaultDay2BackupPrompt = true;

  @visibleForTesting
  static bool? enabledOverride;

  @visibleForTesting
  static int? quizRoundsOverride;

  @visibleForTesting
  static String? setupHookModeOverride;

  @visibleForTesting
  static int? teaserMinLeadHoursOverride;

  @visibleForTesting
  static int? dropLocalHourOverride;

  @visibleForTesting
  static bool? day2BackupPromptOverride;

  @visibleForTesting
  static void resetOverrides() {
    enabledOverride = null;
    quizRoundsOverride = null;
    setupHookModeOverride = null;
    teaserMinLeadHoursOverride = null;
    dropLocalHourOverride = null;
    day2BackupPromptOverride = null;
  }

  static bool get enabled {
    if (enabledOverride case final bool value) return value;
    final String raw = FirebaseInit.remoteConfigIfInitialized?.getString(enabledKey).trim().toLowerCase() ?? '';
    return raw == 'true' || raw == '1';
  }

  static int get quizRounds {
    if (quizRoundsOverride case final int value) return value.clamp(2, 4);
    final int? parsed = int.tryParse(FirebaseInit.remoteConfigIfInitialized?.getString(quizRoundsKey).trim() ?? '');
    return (parsed ?? defaultQuizRounds).clamp(2, 4);
  }

  static String get setupHookMode {
    if (setupHookModeOverride case final String value) return value;
    final String raw = FirebaseInit.remoteConfigIfInitialized?.getString(setupHookModeKey).trim().toLowerCase() ?? '';
    return switch (raw) {
      'widget_first' || 'autorotate_first' || 'accent_first' || 'platform_default' => raw,
      _ => defaultSetupHookMode,
    };
  }

  static int get teaserMinLeadHours {
    if (teaserMinLeadHoursOverride case final int value) return value.clamp(1, 18);
    final int? parsed = int.tryParse(
      FirebaseInit.remoteConfigIfInitialized?.getString(teaserMinLeadHoursKey).trim() ?? '',
    );
    return (parsed ?? defaultTeaserMinLeadHours).clamp(1, 18);
  }

  static int get dropLocalHour {
    if (dropLocalHourOverride case final int value) return value.clamp(6, 12);
    final int? parsed = int.tryParse(FirebaseInit.remoteConfigIfInitialized?.getString(dropLocalHourKey).trim() ?? '');
    return (parsed ?? defaultDropLocalHour).clamp(6, 12);
  }

  static bool get day2BackupPrompt {
    if (day2BackupPromptOverride case final bool value) return value;
    final String raw =
        FirebaseInit.remoteConfigIfInitialized?.getString(day2BackupPromptKey).trim().toLowerCase() ?? '';
    return switch (raw) {
      'true' || '1' => true,
      'false' || '0' => false,
      _ => defaultDay2BackupPrompt,
    };
  }
}
