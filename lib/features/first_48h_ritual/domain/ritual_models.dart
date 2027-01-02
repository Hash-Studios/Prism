import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:flutter/foundation.dart';

/// Sequential stages of the First-48-Hours Screen Ritual.
enum RitualStage {
  notStarted,
  quizInProgress,
  firstPreviewReady,
  firstSaveCompleted,
  setupHookOffered,
  teaserShown,
  day1Unlocked,
  day1Claimed,
  day2Unlocked,
  ritualComplete,
}

/// Platform-native passive lock-in surfaces offered once right after the first save.
enum RitualSetupHookType {
  iosWidget('ios_widget'),
  iosShortcut('ios_shortcut'),
  androidPinWidget('android_pin_widget'),
  androidMatchAccent('android_match_accent'),
  androidAutoRotate('android_autorotate');

  const RitualSetupHookType(this.wireValue);

  final String wireValue;

  static RitualSetupHookType? fromWire(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final RitualSetupHookType value in values) {
      if (value.wireValue == raw || value.name == raw) return value;
    }
    return null;
  }
}

/// Outcome of the teaser notification opt-in prompt.
enum RitualPushStatus {
  unknown('unknown'),
  granted('granted'),
  provisional('provisional'),
  denied('denied'),
  dismissed('dismissed');

  const RitualPushStatus(this.wireValue);

  final String wireValue;

  bool get isEnabled => this == granted || this == provisional;

  static RitualPushStatus fromWire(String? raw) {
    if (raw == null || raw.isEmpty) return RitualPushStatus.unknown;
    for (final RitualPushStatus value in values) {
      if (value.wireValue == raw || value.name == raw) return value;
    }
    return RitualPushStatus.unknown;
  }
}

/// Metadata for a scheduled Day-1 or Day-2 9:00 AM drop reveal.
@immutable
class RitualDropPreview {
  const RitualDropPreview({
    required this.dropId,
    required this.wallpaperId,
    required this.wallpaperSource,
    required this.fullUrl,
    required this.thumbnailUrl,
    required this.styleLabel,
    required this.paletteArgb,
    required this.unlockAtUtc,
    required this.ritualDay,
  });

  final String dropId;
  final String wallpaperId;
  final WallpaperSource wallpaperSource;
  final String fullUrl;
  final String thumbnailUrl;
  final String styleLabel;

  /// Up to 4 dominant ARGB color integers extracted for the teaser swatch bar.
  final List<int> paletteArgb;
  final DateTime unlockAtUtc;

  /// 1 for Day-1 morning drop, 2 for Day-2 morning drop.
  final int ritualDay;

  Map<String, Object?> toJson() => <String, Object?>{
    'dropId': dropId,
    'wallpaperId': wallpaperId,
    'wallpaperSource': wallpaperSource.wireValue,
    'fullUrl': fullUrl,
    'thumbnailUrl': thumbnailUrl,
    'styleLabel': styleLabel,
    'paletteArgb': paletteArgb,
    'unlockAtUtc': unlockAtUtc.toUtc().toIso8601String(),
    'ritualDay': ritualDay,
  };

  static RitualDropPreview? fromJson(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final String dropId = raw['dropId'] is String ? (raw['dropId']! as String).trim() : '';
    final String wallpaperId = raw['wallpaperId'] is String ? (raw['wallpaperId']! as String).trim() : '';
    final String fullUrl = raw['fullUrl'] is String ? (raw['fullUrl']! as String).trim() : '';
    final String thumbnailUrl = raw['thumbnailUrl'] is String ? (raw['thumbnailUrl']! as String).trim() : '';
    final String styleLabel = raw['styleLabel'] is String ? (raw['styleLabel']! as String).trim() : '';
    final DateTime? unlockAtUtc = raw['unlockAtUtc'] is String
        ? DateTime.tryParse(raw['unlockAtUtc']! as String)
        : null;
    final int? ritualDay = raw['ritualDay'] is int ? raw['ritualDay']! as int : null;
    if (dropId.isEmpty || unlockAtUtc == null || ritualDay == null) return null;
    final List<int> palette = <int>[];
    final Object? rawPalette = raw['paletteArgb'];
    if (rawPalette is List<Object?>) {
      for (final Object? entry in rawPalette) {
        if (entry is int) palette.add(entry);
      }
    }
    return RitualDropPreview(
      dropId: dropId,
      wallpaperId: wallpaperId,
      wallpaperSource: WallpaperSourceX.fromWire(
        raw['wallpaperSource'] is String ? raw['wallpaperSource']! as String : null,
      ),
      fullUrl: fullUrl,
      thumbnailUrl: thumbnailUrl,
      styleLabel: styleLabel,
      paletteArgb: List<int>.unmodifiable(palette.take(4)),
      unlockAtUtc: unlockAtUtc.toUtc(),
      ritualDay: ritualDay,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RitualDropPreview &&
          other.dropId == dropId &&
          other.wallpaperId == wallpaperId &&
          other.wallpaperSource == wallpaperSource &&
          other.fullUrl == fullUrl &&
          other.thumbnailUrl == thumbnailUrl &&
          other.styleLabel == styleLabel &&
          listEquals(other.paletteArgb, paletteArgb) &&
          other.unlockAtUtc == unlockAtUtc &&
          other.ritualDay == ritualDay;

  @override
  int get hashCode => Object.hash(
    dropId,
    wallpaperId,
    wallpaperSource,
    fullUrl,
    thumbnailUrl,
    styleLabel,
    Object.hashAll(paletteArgb),
    unlockAtUtc,
    ritualDay,
  );
}

const Object _sentinel = Object();

/// Persisted state of the First-48-Hours Screen Ritual on this device.
@immutable
class First48hRitualState {
  const First48hRitualState({
    required this.stage,
    this.startedAtUtc,
    this.firstSaveAtUtc,
    this.firstSavedWallpaperId,
    this.nextUnlockAtUtc,
    this.tasteTags = const <String>[],
    this.hasDayNightContrast = false,
    this.styleLabel = '',
    this.quizSkipped = false,
    this.setupHookCompleted = false,
    this.setupHookDismissedCount = 0,
    this.setupHookType,
    this.pushStatus = RitualPushStatus.unknown,
    this.teaserDismissedToFeed = false,
    this.day1Drop,
    this.day1ClaimedAtUtc,
    this.day2Drop,
    this.day2ClaimedAtUtc,
    this.day2BackupPromptDismissed = false,
    this.completedAtUtc,
    this.missedDay1Recovered = false,
  });

  factory First48hRitualState.initial() => const First48hRitualState(stage: RitualStage.notStarted);

  final RitualStage stage;
  final DateTime? startedAtUtc;
  final DateTime? firstSaveAtUtc;

  /// The Day-0 wallpaper. A retried drop never offers it again.
  final String? firstSavedWallpaperId;

  /// The unlock time promised for the latest scheduled drop. It holds even while no wallpaper is available for it.
  final DateTime? nextUnlockAtUtc;
  final List<String> tasteTags;
  final bool hasDayNightContrast;
  final String styleLabel;
  final bool quizSkipped;
  final bool setupHookCompleted;
  final int setupHookDismissedCount;
  final RitualSetupHookType? setupHookType;
  final RitualPushStatus pushStatus;
  final bool teaserDismissedToFeed;
  final RitualDropPreview? day1Drop;
  final DateTime? day1ClaimedAtUtc;
  final RitualDropPreview? day2Drop;
  final DateTime? day2ClaimedAtUtc;
  final bool day2BackupPromptDismissed;
  final DateTime? completedAtUtc;
  final bool missedDay1Recovered;

  /// Current ritual day (0, 1, or 2) for analytics context.
  int get ritualDay => switch (stage) {
    RitualStage.notStarted ||
    RitualStage.quizInProgress ||
    RitualStage.firstPreviewReady ||
    RitualStage.firstSaveCompleted ||
    RitualStage.setupHookOffered ||
    RitualStage.teaserShown => 0,
    RitualStage.day1Unlocked || RitualStage.day1Claimed => 1,
    RitualStage.day2Unlocked || RitualStage.ritualComplete => 2,
  };

  /// The drop currently waiting for countdown or ready to reveal.
  RitualDropPreview? get activeDrop => switch (stage) {
    RitualStage.day2Unlocked => day2Drop ?? day1Drop,
    RitualStage.day1Claimed => day2Drop,
    RitualStage.day1Unlocked ||
    RitualStage.teaserShown ||
    RitualStage.setupHookOffered ||
    RitualStage.firstSaveCompleted => day1Drop,
    _ => null,
  };

  bool get isDropUnlocked => stage == RitualStage.day1Unlocked || stage == RitualStage.day2Unlocked;

  bool get isActive => stage != RitualStage.notStarted && stage != RitualStage.ritualComplete;

  First48hRitualState copyWith({
    RitualStage? stage,
    Object? startedAtUtc = _sentinel,
    Object? firstSaveAtUtc = _sentinel,
    String? firstSavedWallpaperId,
    DateTime? nextUnlockAtUtc,
    List<String>? tasteTags,
    bool? hasDayNightContrast,
    String? styleLabel,
    bool? quizSkipped,
    bool? setupHookCompleted,
    int? setupHookDismissedCount,
    Object? setupHookType = _sentinel,
    RitualPushStatus? pushStatus,
    bool? teaserDismissedToFeed,
    Object? day1Drop = _sentinel,
    Object? day1ClaimedAtUtc = _sentinel,
    Object? day2Drop = _sentinel,
    Object? day2ClaimedAtUtc = _sentinel,
    bool? day2BackupPromptDismissed,
    Object? completedAtUtc = _sentinel,
    bool? missedDay1Recovered,
  }) {
    return First48hRitualState(
      stage: stage ?? this.stage,
      startedAtUtc: identical(startedAtUtc, _sentinel) ? this.startedAtUtc : startedAtUtc as DateTime?,
      firstSaveAtUtc: identical(firstSaveAtUtc, _sentinel) ? this.firstSaveAtUtc : firstSaveAtUtc as DateTime?,
      firstSavedWallpaperId: firstSavedWallpaperId ?? this.firstSavedWallpaperId,
      nextUnlockAtUtc: nextUnlockAtUtc ?? this.nextUnlockAtUtc,
      tasteTags: tasteTags ?? this.tasteTags,
      hasDayNightContrast: hasDayNightContrast ?? this.hasDayNightContrast,
      styleLabel: styleLabel ?? this.styleLabel,
      quizSkipped: quizSkipped ?? this.quizSkipped,
      setupHookCompleted: setupHookCompleted ?? this.setupHookCompleted,
      setupHookDismissedCount: setupHookDismissedCount ?? this.setupHookDismissedCount,
      setupHookType: identical(setupHookType, _sentinel) ? this.setupHookType : setupHookType as RitualSetupHookType?,
      pushStatus: pushStatus ?? this.pushStatus,
      teaserDismissedToFeed: teaserDismissedToFeed ?? this.teaserDismissedToFeed,
      day1Drop: identical(day1Drop, _sentinel) ? this.day1Drop : day1Drop as RitualDropPreview?,
      day1ClaimedAtUtc: identical(day1ClaimedAtUtc, _sentinel) ? this.day1ClaimedAtUtc : day1ClaimedAtUtc as DateTime?,
      day2Drop: identical(day2Drop, _sentinel) ? this.day2Drop : day2Drop as RitualDropPreview?,
      day2ClaimedAtUtc: identical(day2ClaimedAtUtc, _sentinel) ? this.day2ClaimedAtUtc : day2ClaimedAtUtc as DateTime?,
      day2BackupPromptDismissed: day2BackupPromptDismissed ?? this.day2BackupPromptDismissed,
      completedAtUtc: identical(completedAtUtc, _sentinel) ? this.completedAtUtc : completedAtUtc as DateTime?,
      missedDay1Recovered: missedDay1Recovered ?? this.missedDay1Recovered,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'stage': stage.name,
    'startedAtUtc': startedAtUtc?.toUtc().toIso8601String(),
    'firstSaveAtUtc': firstSaveAtUtc?.toUtc().toIso8601String(),
    'firstSavedWallpaperId': firstSavedWallpaperId,
    'nextUnlockAtUtc': nextUnlockAtUtc?.toUtc().toIso8601String(),
    'tasteTags': tasteTags,
    'hasDayNightContrast': hasDayNightContrast,
    'styleLabel': styleLabel,
    'quizSkipped': quizSkipped,
    'setupHookCompleted': setupHookCompleted,
    'setupHookDismissedCount': setupHookDismissedCount,
    'setupHookType': setupHookType?.wireValue,
    'pushStatus': pushStatus.wireValue,
    'teaserDismissedToFeed': teaserDismissedToFeed,
    'day1Drop': day1Drop?.toJson(),
    'day1ClaimedAtUtc': day1ClaimedAtUtc?.toUtc().toIso8601String(),
    'day2Drop': day2Drop?.toJson(),
    'day2ClaimedAtUtc': day2ClaimedAtUtc?.toUtc().toIso8601String(),
    'day2BackupPromptDismissed': day2BackupPromptDismissed,
    'completedAtUtc': completedAtUtc?.toUtc().toIso8601String(),
    'missedDay1Recovered': missedDay1Recovered,
  };

  static First48hRitualState fromJson(Object? raw) {
    if (raw is! Map<Object?, Object?>) return First48hRitualState.initial();
    final RitualStage stage =
        RitualStage.values.asNameMap()[raw['stage'] is String ? raw['stage']! as String : ''] ?? RitualStage.notStarted;
    DateTime? parseDate(String key) {
      final Object? v = raw[key];
      return v is String ? DateTime.tryParse(v)?.toUtc() : null;
    }

    final List<String> tags = <String>[];
    final Object? rawTags = raw['tasteTags'];
    if (rawTags is List<Object?>) {
      for (final Object? entry in rawTags) {
        if (entry is String && entry.trim().isNotEmpty) tags.add(entry.trim());
      }
    }
    return First48hRitualState(
      stage: stage,
      startedAtUtc: parseDate('startedAtUtc'),
      firstSaveAtUtc: parseDate('firstSaveAtUtc'),
      firstSavedWallpaperId: raw['firstSavedWallpaperId'] is String ? raw['firstSavedWallpaperId']! as String : null,
      nextUnlockAtUtc: parseDate('nextUnlockAtUtc'),
      tasteTags: List<String>.unmodifiable(tags),
      hasDayNightContrast: raw['hasDayNightContrast'] == true,
      styleLabel: raw['styleLabel'] is String ? (raw['styleLabel']! as String).trim() : '',
      quizSkipped: raw['quizSkipped'] == true,
      setupHookCompleted: raw['setupHookCompleted'] == true,
      setupHookDismissedCount: raw['setupHookDismissedCount'] is int ? raw['setupHookDismissedCount']! as int : 0,
      setupHookType: RitualSetupHookType.fromWire(
        raw['setupHookType'] is String ? raw['setupHookType']! as String : null,
      ),
      pushStatus: RitualPushStatus.fromWire(raw['pushStatus'] is String ? raw['pushStatus']! as String : null),
      teaserDismissedToFeed: raw['teaserDismissedToFeed'] == true,
      day1Drop: RitualDropPreview.fromJson(raw['day1Drop']),
      day1ClaimedAtUtc: parseDate('day1ClaimedAtUtc'),
      day2Drop: RitualDropPreview.fromJson(raw['day2Drop']),
      day2ClaimedAtUtc: parseDate('day2ClaimedAtUtc'),
      day2BackupPromptDismissed: raw['day2BackupPromptDismissed'] == true,
      completedAtUtc: parseDate('completedAtUtc'),
      missedDay1Recovered: raw['missedDay1Recovered'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is First48hRitualState &&
          other.stage == stage &&
          other.startedAtUtc == startedAtUtc &&
          other.firstSaveAtUtc == firstSaveAtUtc &&
          other.firstSavedWallpaperId == firstSavedWallpaperId &&
          other.nextUnlockAtUtc == nextUnlockAtUtc &&
          listEquals(other.tasteTags, tasteTags) &&
          other.hasDayNightContrast == hasDayNightContrast &&
          other.styleLabel == styleLabel &&
          other.quizSkipped == quizSkipped &&
          other.setupHookCompleted == setupHookCompleted &&
          other.setupHookDismissedCount == setupHookDismissedCount &&
          other.setupHookType == setupHookType &&
          other.pushStatus == pushStatus &&
          other.teaserDismissedToFeed == teaserDismissedToFeed &&
          other.day1Drop == day1Drop &&
          other.day1ClaimedAtUtc == day1ClaimedAtUtc &&
          other.day2Drop == day2Drop &&
          other.day2ClaimedAtUtc == day2ClaimedAtUtc &&
          other.day2BackupPromptDismissed == day2BackupPromptDismissed &&
          other.completedAtUtc == completedAtUtc &&
          other.missedDay1Recovered == missedDay1Recovered;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    stage,
    startedAtUtc,
    firstSaveAtUtc,
    firstSavedWallpaperId,
    nextUnlockAtUtc,
    Object.hashAll(tasteTags),
    hasDayNightContrast,
    styleLabel,
    quizSkipped,
    setupHookCompleted,
    setupHookDismissedCount,
    setupHookType,
    pushStatus,
    teaserDismissedToFeed,
    day1Drop,
    day1ClaimedAtUtc,
    day2Drop,
    day2ClaimedAtUtc,
    day2BackupPromptDismissed,
    completedAtUtc,
    missedDay1Recovered,
  ]);
}
