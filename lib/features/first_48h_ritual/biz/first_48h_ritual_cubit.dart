import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_schedule.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/logger/logger.dart';
import 'package:bloc/bloc.dart';
import 'package:injectable/injectable.dart';

/// Persisted state machine controller for the First-48-Hours Screen Ritual.
///
/// All transitions are no-ops unless [First48hRitualConfig.enabled] is true.
@lazySingleton
class First48hRitualCubit extends Cubit<First48hRitualState> {
  First48hRitualCubit(
    this._store,
    this._dropProvider, {
    @ignoreParam DateTime Function()? clock,
    @ignoreParam DateTime? Function()? installedAt,
  }) : _clock = clock ?? DateTime.now,
       _installedAt = installedAt ?? (() => AnalyticsSessionManager.instance.firstLaunchAtUtc),
       super(_store.read()) {
    _stored = state;
  }

  final First48hRitualStore _store;
  final RitualDropCandidateProvider _dropProvider;
  final DateTime Function() _clock;
  final DateTime? Function() _installedAt;

  bool _preparingDrop = false;

  /// Counts [reset] calls, so work that started before a reset does not write its result after it.
  int _resets = 0;

  /// Walls that the server refused as locked or paid since the app started. No later drop offers them.
  final Set<String> _refusedWallpaperIds = <String>{};

  /// The last state that reached the phone. It differs from [state] after a failed write.
  late First48hRitualState _stored;

  DateTime _now() => _clock();

  /// ATT stays suppressed until this time (Days 0 to 2). Null when Prism may ask.
  DateTime? get attHoldUntil => First48hRitualConfig.enabled
      ? RitualSchedule.noAttWindowEnd(state: state, now: _now(), installedAtUtc: _installedAt())
      : null;

  bool get shouldSuppressAtt => attHoldUntil != null;

  /// True when the next wallpaper that the user saves or sets starts the ritual. Only for a new install: someone who
  /// has used Prism for months is not in their first 48 hours.
  bool get startsWithNextSave {
    final DateTime? installedAt = _installedAt();
    return First48hRitualConfig.enabled &&
        state.firstSaveAtUtc == null &&
        installedAt != null &&
        RitualSchedule.isWithinNewInstall(installedAtUtc: installedAt, now: _now());
  }

  /// False after a sign-out reset the ritual under an open card. Its answer must not count for the next account.
  bool get _hasFirstSave => First48hRitualConfig.enabled && state.firstSaveAtUtc != null;

  /// True when the single allowed Day-2 setup hook re-offer may be presented (user skipped on Day 0).
  bool get shouldOfferDay2SetupReoffer =>
      First48hRitualConfig.enabled &&
      !state.setupHookCompleted &&
      state.setupHookDismissedCount == 1 &&
      (state.stage == RitualStage.day2Unlocked || state.stage == RitualStage.ritualComplete);

  /// True when an anonymous user has reached Day-2 completion and should see the soft backup card.
  bool shouldShowDay2BackupCard({required bool isAnonymous}) =>
      First48hRitualConfig.enabled &&
      First48hRitualConfig.day2BackupPrompt &&
      isAnonymous &&
      !state.day2BackupPromptDismissed &&
      state.stage == RitualStage.ritualComplete &&
      state.day2ClaimedAtUtc != null;

  Future<void> _commit(First48hRitualState next) async {
    emit(next);
    await _store.write(next);
    _stored = next;
  }

  /// Starts the ritual from cold install (`notStarted` -> `quizInProgress`).
  Future<void> startRitual({String source = 'cold_start'}) async {
    if (!First48hRitualConfig.enabled) return;
    if (state.stage != RitualStage.notStarted) return;
    final DateTime nowUtc = _now().toUtc();
    unawaited(analytics.track(RitualQuizStartedEvent(source: source)));
    await _commit(state.copyWith(stage: RitualStage.quizInProgress, startedAtUtc: nowUtc));
  }

  /// Records Taste Quiz completion and advances to `firstPreviewReady`.
  Future<void> completeQuiz({
    required List<String> tasteTags,
    required bool hasDayNightContrast,
    required int durationMs,
    String styleLabel = '',
  }) async {
    if (!First48hRitualConfig.enabled) return;
    final List<String> cleaned = tasteTags
        .map((String t) => t.trim())
        .where((String t) => t.isNotEmpty)
        .toList(growable: false);
    final DateTime nowUtc = _now().toUtc();
    unawaited(
      analytics.track(
        RitualQuizCompletedEvent(
          durationMs: durationMs,
          tasteTags: cleaned.join(','),
          hasDayNightContrast: hasDayNightContrast,
        ),
      ),
    );
    await _commit(
      state.copyWith(
        stage: RitualStage.firstPreviewReady,
        startedAtUtc: state.startedAtUtc ?? nowUtc,
        tasteTags: cleaned,
        hasDayNightContrast: hasDayNightContrast,
        styleLabel: styleLabel.trim(),
        quizSkipped: false,
      ),
    );
  }

  /// Records `"Browse all"` skip during the Taste Quiz.
  Future<void> skipQuiz({required int atRound}) async {
    if (!First48hRitualConfig.enabled) return;
    final DateTime nowUtc = _now().toUtc();
    unawaited(analytics.track(RitualQuizSkippedEvent(atRound: atRound)));
    await _commit(
      state.copyWith(
        stage: RitualStage.firstPreviewReady,
        startedAtUtc: state.startedAtUtc ?? nowUtc,
        quizSkipped: true,
      ),
    );
  }

  /// Tracks when the first Live Phone Preview renders on Day 0.
  void recordFirstPreviewViewed({required int timeFromLaunchMs, required String previewMode}) {
    if (!First48hRitualConfig.enabled) return;
    unawaited(
      analytics.track(RitualFirstPreviewViewedEvent(timeFromLaunchMs: timeFromLaunchMs, previewMode: previewMode)),
    );
  }

  /// Records Day-0 save #1 and prepares Tomorrow's 9:00 AM drop with lead-time protection.
  ///
  /// The drop can take seconds to load. When [canStart] is false after that, nothing is stored and the next save counts.
  Future<void> recordFirstSaveCompleted({
    required int timeFromLaunchMs,
    required int matchIndex,
    required String applyTarget,
    required String fallbackStyleLabel,
    String saveBucket = 'welcome_1',
    String? savedWallpaperId,
    List<String> fallbackTags = const <String>[],
    RitualDropPreview? preparedDrop,
    bool Function()? canStart,
  }) async {
    if (!First48hRitualConfig.enabled) return;
    if (state.firstSaveAtUtc != null) return;
    final DateTime nowLocal = _now();
    final DateTime nowUtc = nowLocal.toUtc();
    final List<String> mergedTags = state.tasteTags.isNotEmpty
        ? state.tasteTags
        : fallbackTags.map((String t) => t.trim()).where((String t) => t.isNotEmpty).toList(growable: false);
    final DateTime unlockLocal = RitualSchedule.computeNextDropUnlockLocal(
      referenceLocal: nowLocal,
      dropLocalHour: First48hRitualConfig.dropLocalHour,
      minLeadHours: First48hRitualConfig.teaserMinLeadHours,
    );
    final int resets = _resets;
    final RitualDropPreview? drop =
        preparedDrop ??
        await _dropProvider.prepareDrop(
          ritualDay: 1,
          unlockAtUtc: unlockLocal.toUtc(),
          tasteTags: mergedTags,
          fallbackStyleLabel: fallbackStyleLabel,
          excludeWallpaperIds: savedWallpaperId == null ? const <String>{} : <String>{savedWallpaperId},
        );
    if (resets != _resets || !First48hRitualConfig.enabled || canStart?.call() == false) return;
    // Another save can have finished while this drop loaded.
    if (state.firstSaveAtUtc != null) return;
    unawaited(
      analytics.track(
        RitualFirstSaveCompletedEvent(
          timeFromLaunchMs: timeFromLaunchMs,
          matchIndex: matchIndex,
          applyTarget: applyTarget,
          saveBucket: saveBucket,
        ),
      ),
    );
    await _commit(
      state.copyWith(
        stage: RitualStage.firstSaveCompleted,
        startedAtUtc: state.startedAtUtc ?? nowUtc,
        firstSaveAtUtc: nowUtc,
        firstSavedWallpaperId: savedWallpaperId,
        nextUnlockAtUtc: unlockLocal.toUtc(),
        tasteTags: mergedTags,
        styleLabel: drop?.styleLabel ?? state.styleLabel,
        day1Drop: drop,
      ),
    );
  }

  /// Marks the platform-native setup card as presented.
  Future<void> markSetupHookOffered(RitualSetupHookType hookType) async {
    if (!_hasFirstSave) return;
    unawaited(analytics.track(RitualSetupCardShownEvent(hookType: hookType.wireValue, ritualDay: state.ritualDay)));
    final RitualStage nextStage = state.stage == RitualStage.firstSaveCompleted
        ? RitualStage.setupHookOffered
        : state.stage;
    await _commit(state.copyWith(stage: nextStage, setupHookType: hookType));
  }

  /// Records acceptance of the platform-native setup hook (`accepted`, `pin_confirmed`, `shortcut_opened`).
  Future<void> completeSetupHook(RitualSetupHookType hookType, {required String outcome}) async {
    if (!_hasFirstSave) return;
    unawaited(
      analytics.track(
        RitualSetupCardActionEvent(hookType: hookType.wireValue, outcome: outcome, ritualDay: state.ritualDay),
      ),
    );
    final RitualStage nextStage =
        state.stage == RitualStage.setupHookOffered || state.stage == RitualStage.firstSaveCompleted
        ? RitualStage.teaserShown
        : state.stage;
    await _commit(state.copyWith(stage: nextStage, setupHookCompleted: true, setupHookType: hookType));
  }

  /// Records neutral `"Not now"` dismissal of the setup hook card.
  Future<void> dismissSetupHook(RitualSetupHookType hookType) async {
    if (!_hasFirstSave) return;
    unawaited(
      analytics.track(
        RitualSetupCardActionEvent(hookType: hookType.wireValue, outcome: 'dismissed', ritualDay: state.ritualDay),
      ),
    );
    final RitualStage nextStage =
        state.stage == RitualStage.setupHookOffered || state.stage == RitualStage.firstSaveCompleted
        ? RitualStage.teaserShown
        : state.stage;
    await _commit(
      state.copyWith(
        stage: nextStage,
        setupHookDismissedCount: state.setupHookDismissedCount + 1,
        setupHookType: hookType,
      ),
    );
  }

  /// Tracks switching from the primary setup hook to the quiet secondary alternate.
  void switchSetupHookAlt(RitualSetupHookType fromHook) {
    if (!First48hRitualConfig.enabled) return;
    unawaited(
      analytics.track(
        RitualSetupCardActionEvent(hookType: fromHook.wireValue, outcome: 'switched_alt', ritualDay: state.ritualDay),
      ),
    );
  }

  /// Marks "Tomorrow's 9 AM Drop" teaser as shown.
  Future<void> markTeaserShown() async {
    if (!_hasFirstSave) return;
    final RitualDropPreview? drop = state.day1Drop;
    final int leadHours = drop == null
        ? First48hRitualConfig.teaserMinLeadHours
        : RitualSchedule.leadTimeHours(from: _now(), unlockAtUtc: drop.unlockAtUtc);
    unawaited(
      analytics.track(
        RitualTeaserShownEvent(leadTimeHours: leadHours, styleLabel: drop?.styleLabel ?? state.styleLabel),
      ),
    );
    final RitualStage nextStage =
        state.stage == RitualStage.firstSaveCompleted || state.stage == RitualStage.setupHookOffered
        ? RitualStage.teaserShown
        : state.stage;
    await _commit(state.copyWith(stage: nextStage));
  }

  /// Records the OS notification permission result after an explicit tap on `"Remind me at 9:00 AM"`.
  Future<void> recordPushOptInResult(RitualPushStatus status) async {
    if (!_hasFirstSave) return;
    unawaited(analytics.track(RitualPushOptinTappedEvent(osPermissionResult: status.wireValue)));
    await _commit(state.copyWith(pushStatus: status, teaserDismissedToFeed: true));
  }

  /// Collapses the teaser into a compact strip at the top of the Home feed without prompting notifications.
  Future<void> dismissTeaserToFeed() async {
    if (!_hasFirstSave) return;
    final RitualPushStatus nextPush = state.pushStatus == RitualPushStatus.unknown
        ? RitualPushStatus.dismissed
        : state.pushStatus;
    await _commit(
      state.copyWith(
        stage: state.stage == RitualStage.setupHookOffered || state.stage == RitualStage.firstSaveCompleted
            ? RitualStage.teaserShown
            : state.stage,
        pushStatus: nextPush,
        teaserDismissedToFeed: true,
      ),
    );
  }

  /// Checks wall-clock time and unlocks Day-1 or Day-2 drops when 9:00 AM local time arrives.
  ///
  /// Gracefully recovers a missed Day 1 by unlocking immediately on Day 2+ without streak guilt.
  Future<void> refreshSchedule() async {
    if (!First48hRitualConfig.enabled) return;
    await _storeAgain();
    await _prepareMissingDrop();
    final DateTime now = _now();

    if (state.stage == RitualStage.teaserShown ||
        state.stage == RitualStage.setupHookOffered ||
        state.stage == RitualStage.firstSaveCompleted) {
      final RitualDropPreview? day1 = state.day1Drop;
      if (day1 != null && RitualSchedule.isUnlockReady(now: now, unlockAtUtc: day1.unlockAtUtc)) {
        final bool missed = RitualSchedule.isMissedDay1(now: now, day1UnlockAtUtc: day1.unlockAtUtc);
        await _commit(state.copyWith(stage: RitualStage.day1Unlocked, missedDay1Recovered: missed));
      }
      return;
    }

    if (state.stage == RitualStage.day1Claimed) {
      final RitualDropPreview? day2 = state.day2Drop;
      if (day2 != null && RitualSchedule.isUnlockReady(now: now, unlockAtUtc: day2.unlockAtUtc)) {
        await _commit(state.copyWith(stage: RitualStage.day2Unlocked));
      }
    }
  }

  /// Tries again to store a state that the phone could not store, so a restart does not offer a claimed drop again.
  Future<void> _storeAgain() async {
    if (state == _stored) return;
    try {
      await _commit(state);
    } catch (error, stackTrace) {
      logger.w('Could not store the ritual state again.', tag: 'Ritual48h', error: error, stackTrace: stackTrace);
    }
  }

  /// Tries again to find the waiting drop when no wallpaper was available after the save or claim that scheduled it.
  Future<void> _prepareMissingDrop() async {
    if (_preparingDrop) return;
    final First48hRitualState before = state;
    final int ritualDay = before.stage == RitualStage.day1Claimed ? 2 : 1;
    final bool missing = switch (before.stage) {
      RitualStage.firstSaveCompleted ||
      RitualStage.setupHookOffered ||
      RitualStage.teaserShown => before.day1Drop == null,
      RitualStage.day1Claimed => before.day2Drop == null,
      _ => false,
    };
    final DateTime? unlockAtUtc = before.nextUnlockAtUtc;
    if (!missing || unlockAtUtc == null) return;
    _preparingDrop = true;
    try {
      final RitualDropPreview? drop = await _dropProvider.prepareDrop(
        ritualDay: ritualDay,
        unlockAtUtc: unlockAtUtc,
        tasteTags: before.tasteTags,
        fallbackStyleLabel: before.styleLabel,
        excludeWallpaperIds: _usedWallpaperIds(before),
      );
      // While the drop loaded, the flag may have turned off or an account clean-up may have reset the ritual.
      if (drop == null || isClosed || !First48hRitualConfig.enabled) return;
      if (state.firstSaveAtUtc != before.firstSaveAtUtc) return;
      if (ritualDay == 1 && state.day1Drop == null) {
        await _commit(state.copyWith(day1Drop: drop));
      } else if (ritualDay == 2 && state.stage == RitualStage.day1Claimed && state.day2Drop == null) {
        await _commit(state.copyWith(day2Drop: drop));
      }
    } finally {
      _preparingDrop = false;
    }
  }

  Set<String> _usedWallpaperIds(First48hRitualState from) => <String>{
    ?from.firstSavedWallpaperId,
    ?from.day1Drop?.wallpaperId,
    ..._refusedWallpaperIds,
  };

  /// Puts another free wallpaper in the place of the unlocked [refused] drop, which the server refused as locked or
  /// paid. The day and the unlock time stay. Null when nothing changed, and then the user can try again.
  Future<RitualDropPreview?> replaceRefusedDrop(RitualDropPreview refused, {required String fallbackStyleLabel}) async {
    bool isCurrent() =>
        First48hRitualConfig.enabled && !isClosed && state.isDropUnlocked && state.activeDrop == refused;
    if (!isCurrent()) return null;
    _refusedWallpaperIds.add(refused.wallpaperId);
    final RitualDropPreview? drop = await _dropProvider.prepareDrop(
      ritualDay: refused.ritualDay,
      unlockAtUtc: refused.unlockAtUtc,
      tasteTags: state.tasteTags,
      fallbackStyleLabel: fallbackStyleLabel,
      excludeWallpaperIds: _usedWallpaperIds(state),
    );
    if (drop == null || !isCurrent()) return null;
    try {
      await _commit(
        state.stage == RitualStage.day2Unlocked ? state.copyWith(day2Drop: drop) : state.copyWith(day1Drop: drop),
      );
    } catch (error, stackTrace) {
      // [refreshSchedule] stores it again.
      logger.w('Could not store the replaced drop.', tag: 'Ritual48h', error: error, stackTrace: stackTrace);
    }
    // A sign-out may have reset the ritual during the write.
    return state.activeDrop == drop ? drop : null;
  }

  /// Tracks opening the Day-1 or Day-2 reveal surface.
  void markRevealOpened({required String entrySource}) {
    if (!First48hRitualConfig.enabled) return;
    unawaited(analytics.track(RitualRevealOpenedEvent(ritualDay: state.ritualDay, entrySource: entrySource)));
  }

  /// Completes a Day-1 or Day-2 drop claim after the server-owned save/set flow succeeds.
  Future<void> claimCurrentDrop({
    required String saveBucket,
    required int streakLength,
    required String fallbackStyleLabel,
    RitualDropPreview? preparedDay2Drop,
  }) async {
    if (!First48hRitualConfig.enabled) return;
    final DateTime nowLocal = _now();
    final DateTime nowUtc = nowLocal.toUtc();

    if (state.stage == RitualStage.day1Unlocked) {
      unawaited(
        analytics.track(RitualRevealClaimedEvent(ritualDay: 1, saveBucket: saveBucket, streakLength: streakLength)),
      );
      final DateTime day2UnlockLocal = RitualSchedule.computeNextDropUnlockLocal(
        referenceLocal: nowLocal,
        dropLocalHour: First48hRitualConfig.dropLocalHour,
        minLeadHours: First48hRitualConfig.teaserMinLeadHours,
      );
      final RitualDropPreview? day2Drop =
          preparedDay2Drop ??
          await _dropProvider.prepareDrop(
            ritualDay: 2,
            unlockAtUtc: day2UnlockLocal.toUtc(),
            tasteTags: state.tasteTags,
            fallbackStyleLabel: fallbackStyleLabel,
            excludeWallpaperIds: _usedWallpaperIds(state),
          );
      // An account clean-up may have reset the ritual while the next drop loaded.
      if (state.stage != RitualStage.day1Unlocked) return;
      await _commit(
        state.copyWith(
          stage: RitualStage.day1Claimed,
          day1ClaimedAtUtc: nowUtc,
          nextUnlockAtUtc: day2UnlockLocal.toUtc(),
          day2Drop: day2Drop,
        ),
      );
      return;
    }

    if (state.stage == RitualStage.day2Unlocked) {
      unawaited(
        analytics.track(RitualRevealClaimedEvent(ritualDay: 2, saveBucket: saveBucket, streakLength: streakLength)),
      );
      await _commit(
        state.copyWith(stage: RitualStage.ritualComplete, day2ClaimedAtUtc: nowUtc, completedAtUtc: nowUtc),
      );
    }
  }

  /// Tracks the calm Save-4 safety-net banner when a Day-0 user exhausts their 3 welcome saves.
  void recordSave4NudgeShown() {
    if (!First48hRitualConfig.enabled) return;
    unawaited(analytics.track(RitualSave4NudgeShownEvent(pushAlreadyEnabled: state.pushStatus.isEnabled)));
  }

  /// Records an interaction on the Day-2 anonymous backup card (`signed_in_apple`, `signed_in_google`, `dismissed`).
  Future<void> recordDay2BackupAction(String outcome) async {
    if (!First48hRitualConfig.enabled) return;
    unawaited(analytics.track(RitualDay2BackupActionEvent(outcome: outcome)));
    await _commit(state.copyWith(day2BackupPromptDismissed: true));
  }

  /// Resets stored ritual state (used on account cleanup or tests).
  Future<void> reset() async {
    // The state goes first: a drop that arrives while the store clears then sees the reset and is not written back.
    _resets++;
    emit(First48hRitualState.initial());
    _refusedWallpaperIds.clear();
    await _store.clear();
    _stored = state;
  }
}
