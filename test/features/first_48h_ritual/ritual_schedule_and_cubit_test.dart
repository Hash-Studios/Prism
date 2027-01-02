import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_schedule.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

class _MockFirstWallpaperService extends Mock implements FirstWallpaperService {}

class _MockWallOfTheDayRepository extends Mock implements WallOfTheDayRepository {}

class _FakeDropProvider extends RitualDropCandidateProvider {
  _FakeDropProvider() : super(_MockFirstWallpaperService(), _MockWallOfTheDayRepository());

  bool available = true;
  String? wallpaperId;

  /// Holds [prepareDrop] open, so a test can change the ritual while a drop loads.
  Completer<void>? gate;

  /// Completes when a held [prepareDrop] starts.
  Completer<void> started = Completer<void>();
  Set<String> lastExcluded = const <String>{};

  @override
  Future<RitualDropPreview?> prepareDrop({
    required int ritualDay,
    required DateTime unlockAtUtc,
    required List<String> tasteTags,
    required String fallbackStyleLabel,
    Set<String> excludeWallpaperIds = const <String>{},
  }) async {
    lastExcluded = excludeWallpaperIds;
    if (gate case final Completer<void> held) {
      started.complete();
      await held.future;
    }
    if (!available) return null;
    return RitualDropPreview(
      dropId: 'drop_day_$ritualDay',
      wallpaperId: wallpaperId ?? 'wall_day_$ritualDay',
      wallpaperSource: WallpaperSource.prism,
      fullUrl: 'https://example.com/wall_$ritualDay.jpg',
      thumbnailUrl: 'https://example.com/thumb_$ritualDay.jpg',
      styleLabel: RitualDropCandidateProvider.deriveStyleLabel(tasteTags, fallback: fallbackStyleLabel),
      paletteArgb: RitualDropCandidateProvider.derivePalette(tasteTags),
      unlockAtUtc: unlockAtUtc.toUtc(),
      ritualDay: ritualDay,
    );
  }
}

/// Removes the value at once, then takes time to finish, as a write to disk does.
class _SlowDeleteStore extends InMemoryLocalStore {
  final Completer<void> flushed = Completer<void>();

  @override
  Future<void> delete(String key) async {
    data.remove(key);
    await flushed.future;
  }
}

/// Writes the value at once, then takes time to finish.
class _SlowSetStore extends InMemoryLocalStore {
  Completer<void>? flushed;

  @override
  Future<void> set(String key, Object? value) async {
    data[key] = value;
    await flushed?.future;
  }
}

class _FillingStore extends InMemoryLocalStore {
  bool full = false;

  @override
  Future<void> set(String key, Object? value) =>
      full ? Future<void>.error(StateError('disk full')) : super.set(key, value);
}

void main() {
  late InMemoryLocalStore localStore;
  late SettingsLocalDataSource settings;
  late First48hRitualStore ritualStore;
  late FakeAppAnalytics fakeAnalytics;
  late DateTime currentClock;

  First48hRitualCubit createCubit({_FakeDropProvider? drops}) =>
      First48hRitualCubit(ritualStore, drops ?? _FakeDropProvider(), clock: () => currentClock);

  setUp(() async {
    localStore = InMemoryLocalStore();
    await localStore.init();
    settings = SettingsLocalDataSource(localStore);
    ritualStore = First48hRitualStore(settings);
    fakeAnalytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = fakeAnalytics;
    currentClock = DateTime(2026, 12, 1, 14, 0);
    First48hRitualConfig.resetOverrides();
  });

  tearDown(() {
    First48hRitualConfig.resetOverrides();
    AnalyticsRuntime.reset();
  });

  group('RitualSchedule', () {
    test('afternoon install schedules next calendar morning at 9:00 AM local', () {
      final DateTime unlock = RitualSchedule.computeNextDropUnlockLocal(referenceLocal: DateTime(2026, 12, 1, 14, 30));
      expect(unlock, DateTime(2026, 12, 2, 9, 0));
    });

    test('early morning install at 2:00 AM satisfies 6-hour minimum lead time for same day 9:00 AM', () {
      final DateTime unlock = RitualSchedule.computeNextDropUnlockLocal(referenceLocal: DateTime(2026, 12, 1, 2, 0));
      expect(unlock, DateTime(2026, 12, 1, 9, 0));
    });

    test('exact 6-hour lead time at 3:00 AM unlocks same day at 9:00 AM', () {
      final DateTime unlock = RitualSchedule.computeNextDropUnlockLocal(referenceLocal: DateTime(2026, 12, 1, 3, 0));
      expect(unlock, DateTime(2026, 12, 1, 9, 0));
    });

    test('late-night / pre-dawn install at 3:30 AM skips same-day 9 AM and targets next morning', () {
      final DateTime unlock = RitualSchedule.computeNextDropUnlockLocal(referenceLocal: DateTime(2026, 12, 1, 3, 30));
      expect(unlock, DateTime(2026, 12, 2, 9, 0));
    });

    test('install at 8:30 AM (30 mins before 9 AM) skips today and targets tomorrow 9:00 AM', () {
      final DateTime unlock = RitualSchedule.computeNextDropUnlockLocal(referenceLocal: DateTime(2026, 12, 1, 8, 30));
      expect(unlock, DateTime(2026, 12, 2, 9, 0));
    });

    test('clock skew grace window allows unlock within 5 minutes before 9:00 AM', () {
      final DateTime unlockUtc = DateTime(2026, 12, 2, 9, 0).toUtc();
      expect(RitualSchedule.isUnlockReady(now: DateTime(2026, 12, 2, 8, 54), unlockAtUtc: unlockUtc), isFalse);
      expect(RitualSchedule.isUnlockReady(now: DateTime(2026, 12, 2, 8, 55), unlockAtUtc: unlockUtc), isTrue);
    });

    test('detects missed Day 1 when returning on a later local calendar day', () {
      final DateTime day1UnlockUtc = DateTime(2026, 12, 2, 9, 0).toUtc();
      expect(RitualSchedule.isMissedDay1(now: DateTime(2026, 12, 2, 20, 0), day1UnlockAtUtc: day1UnlockUtc), isFalse);
      expect(RitualSchedule.isMissedDay1(now: DateTime(2026, 12, 3, 10, 0), day1UnlockAtUtc: day1UnlockUtc), isTrue);
    });
  });

  group('RitualSetupHookSelector', () {
    test('Android selects 1-tap WOTD widget pin when launcher supports pinning', () {
      final RitualSetupHookType hook = RitualSetupHookSelector.selectPrimary(
        platform: TargetPlatform.android,
        androidPinWidgetSupported: true,
        hasDayNightContrast: false,
      );
      expect(hook, RitualSetupHookType.androidPinWidget);
      expect(
        RitualSetupHookSelector.selectAlternate(primary: hook, androidPinWidgetSupported: true),
        RitualSetupHookType.androidAutoRotate,
      );
    });

    test('Android falls back to Match Accent when launcher does not support widget pinning', () {
      final RitualSetupHookType hook = RitualSetupHookSelector.selectPrimary(
        platform: TargetPlatform.android,
        androidPinWidgetSupported: false,
        hasDayNightContrast: false,
      );
      expect(hook, RitualSetupHookType.androidMatchAccent);
      expect(
        RitualSetupHookSelector.selectAlternate(primary: hook, androidPinWidgetSupported: false),
        RitualSetupHookType.androidAutoRotate,
      );
    });

    test('iOS selects WOTD widget by default and Shortcuts when user has light+dark contrast', () {
      final RitualSetupHookType defaultHook = RitualSetupHookSelector.selectPrimary(
        platform: TargetPlatform.iOS,
        androidPinWidgetSupported: false,
        hasDayNightContrast: false,
      );
      expect(defaultHook, RitualSetupHookType.iosWidget);
      expect(
        RitualSetupHookSelector.selectAlternate(primary: defaultHook, androidPinWidgetSupported: false),
        RitualSetupHookType.iosShortcut,
      );

      final RitualSetupHookType contrastHook = RitualSetupHookSelector.selectPrimary(
        platform: TargetPlatform.iOS,
        androidPinWidgetSupported: false,
        hasDayNightContrast: true,
      );
      expect(contrastHook, RitualSetupHookType.iosShortcut);
      expect(
        RitualSetupHookSelector.selectAlternate(primary: contrastHook, androidPinWidgetSupported: false),
        RitualSetupHookType.iosWidget,
      );
    });

    test('Remote Config hookMode overrides platform default cleanly', () {
      expect(
        RitualSetupHookSelector.selectPrimary(
          platform: TargetPlatform.android,
          androidPinWidgetSupported: true,
          hasDayNightContrast: false,
          hookMode: 'accent_first',
        ),
        RitualSetupHookType.androidMatchAccent,
      );
      expect(
        RitualSetupHookSelector.selectPrimary(
          platform: TargetPlatform.android,
          androidPinWidgetSupported: true,
          hasDayNightContrast: false,
          hookMode: 'autorotate_first',
        ),
        RitualSetupHookType.androidAutoRotate,
      );
      expect(
        RitualSetupHookSelector.selectPrimary(
          platform: TargetPlatform.iOS,
          androidPinWidgetSupported: false,
          hasDayNightContrast: true,
          hookMode: 'widget_first',
        ),
        RitualSetupHookType.iosWidget,
      );
    });
  });

  group('First48hRitualCubit', () {
    test('Remote Config flag defaults to false and makes all ritual actions no-ops', () async {
      expect(First48hRitualConfig.enabled, isFalse);
      final First48hRitualCubit cubit = createCubit();
      await cubit.startRitual();
      await cubit.completeQuiz(
        tasteTags: const <String>['dark', 'minimal'],
        hasDayNightContrast: false,
        durationMs: 5000,
      );
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 12000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
      );
      expect(cubit.state.stage, RitualStage.notStarted);
      expect(cubit.shouldSuppressAtt, isFalse);
      expect(fakeAnalytics.events, isEmpty);
      await cubit.close();
    });

    test('runs complete Day-0 -> Day-1 -> Day-2 state machine and persists across restarts', () async {
      First48hRitualConfig.enabledOverride = true;
      final First48hRitualCubit cubit = createCubit();

      await cubit.startRitual();
      expect(cubit.state.stage, RitualStage.quizInProgress);
      expect(cubit.shouldSuppressAtt, isTrue);

      await cubit.completeQuiz(
        tasteTags: const <String>['dark', 'minimal'],
        hasDayNightContrast: false,
        durationMs: 9200,
      );
      expect(cubit.state.stage, RitualStage.firstPreviewReady);

      cubit.recordFirstPreviewViewed(timeFromLaunchMs: 14000, previewMode: 'lock');

      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 31000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
      );
      expect(cubit.state.stage, RitualStage.firstSaveCompleted);
      expect(cubit.state.day1Drop, isNotNull);
      expect(cubit.state.day1Drop!.unlockAtUtc.toLocal(), DateTime(2026, 12, 2, 9, 0));
      expect(cubit.state.styleLabel, 'Dark Minimal');

      await cubit.markSetupHookOffered(RitualSetupHookType.androidPinWidget);
      expect(cubit.state.stage, RitualStage.setupHookOffered);

      await cubit.completeSetupHook(RitualSetupHookType.androidPinWidget, outcome: 'pin_confirmed');
      expect(cubit.state.stage, RitualStage.teaserShown);
      expect(cubit.state.setupHookCompleted, isTrue);

      await cubit.markTeaserShown();
      await cubit.recordPushOptInResult(RitualPushStatus.granted);
      expect(cubit.state.pushStatus, RitualPushStatus.granted);

      // Re-create cubit from persisted store before Day-1 unlock.
      await cubit.close();
      final First48hRitualCubit restored = createCubit();
      expect(restored.state.stage, RitualStage.teaserShown);
      expect(restored.state.day1Drop?.dropId, 'drop_day_1');

      // Advance clock to Day 1 at 9:00 AM local.
      currentClock = DateTime(2026, 12, 2, 9, 0);
      await restored.refreshSchedule();
      expect(restored.state.stage, RitualStage.day1Unlocked);
      expect(restored.state.missedDay1Recovered, isFalse);

      restored.markRevealOpened(entrySource: 'push');
      await restored.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');
      expect(restored.state.stage, RitualStage.day1Claimed);
      expect(restored.state.day2Drop, isNotNull);
      expect(restored.state.day2Drop!.unlockAtUtc.toLocal(), DateTime(2026, 12, 3, 9, 0));

      // Advance clock to Day 2 at 9:00 AM local.
      currentClock = DateTime(2026, 12, 3, 9, 0);
      await restored.refreshSchedule();
      expect(restored.state.stage, RitualStage.day2Unlocked);

      await restored.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 3, fallbackStyleLabel: 'Curated');
      expect(restored.state.stage, RitualStage.ritualComplete);
      expect(restored.shouldShowDay2BackupCard(isAnonymous: true), isTrue);
      expect(restored.shouldShowDay2BackupCard(isAnonymous: false), isFalse);

      await restored.recordDay2BackupAction('dismissed');
      expect(restored.shouldShowDay2BackupCard(isAnonymous: true), isFalse);

      // After 72 hours post-start and ritual complete, ATT suppression ends.
      currentClock = DateTime(2026, 12, 5, 15, 0);
      expect(restored.shouldSuppressAtt, isFalse);

      expect(fakeAnalytics.events.whereType<RitualQuizStartedEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RitualQuizCompletedEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RitualFirstSaveCompletedEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RitualSetupCardActionEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RitualPushOptinTappedEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RitualRevealClaimedEvent>(), hasLength(2));
      expect(fakeAnalytics.events.whereType<RitualDay2BackupActionEvent>(), hasLength(1));

      await restored.close();
    });

    test('missed Day 1 gracefully recovers on Day 2 without blocking unlock', () async {
      First48hRitualConfig.enabledOverride = true;
      final First48hRitualCubit cubit = createCubit();

      await cubit.skipQuiz(atRound: 1);
      expect(cubit.state.quizSkipped, isTrue);

      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 40000,
        matchIndex: 1,
        applyTarget: 'photos',
        fallbackStyleLabel: 'Curated',
        fallbackTags: const <String>['nature'],
      );
      await cubit.dismissSetupHook(RitualSetupHookType.iosWidget);
      await cubit.dismissTeaserToFeed();
      expect(cubit.state.stage, RitualStage.teaserShown);
      expect(cubit.state.setupHookDismissedCount, 1);

      // User completely skips Dec 2 and returns Dec 3 at 11:00 AM.
      currentClock = DateTime(2026, 12, 3, 11, 0);
      await cubit.refreshSchedule();
      expect(cubit.state.stage, RitualStage.day1Unlocked);
      expect(cubit.state.missedDay1Recovered, isTrue);
      await cubit.close();
    });

    test('Day-2 setup re-offer is allowed at most once when skipped on Day 0', () async {
      First48hRitualConfig.enabledOverride = true;
      final First48hRitualCubit cubit = createCubit();
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
      );
      await cubit.dismissSetupHook(RitualSetupHookType.androidPinWidget);
      currentClock = DateTime(2026, 12, 2, 9, 0);
      await cubit.refreshSchedule();
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');
      currentClock = DateTime(2026, 12, 3, 9, 0);
      await cubit.refreshSchedule();

      expect(cubit.shouldOfferDay2SetupReoffer, isTrue);
      await cubit.dismissSetupHook(RitualSetupHookType.androidPinWidget);
      expect(cubit.shouldOfferDay2SetupReoffer, isFalse);
      await cubit.close();
    });

    test('the ATT hold ends after 72 hours when the user never claims a drop', () async {
      First48hRitualConfig.enabledOverride = true;
      final First48hRitualCubit cubit = createCubit();
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'photos',
        fallbackStyleLabel: 'Curated',
      );
      await cubit.markTeaserShown();

      currentClock = DateTime(2026, 12, 4, 13, 59);
      expect(cubit.shouldSuppressAtt, isTrue);
      currentClock = DateTime(2026, 12, 4, 14, 0);
      expect(cubit.state.isActive, isTrue);
      expect(cubit.shouldSuppressAtt, isFalse);
      await cubit.close();
    });

    test('a drop that could not be prepared is prepared later and keeps its unlock time', () async {
      First48hRitualConfig.enabledOverride = true;
      final _FakeDropProvider drops = _FakeDropProvider()..available = false;
      final First48hRitualCubit cubit = createCubit(drops: drops);
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
      );
      await cubit.dismissSetupHook(RitualSetupHookType.androidPinWidget);
      expect(cubit.state.firstSaveAtUtc, isNotNull);
      expect(cubit.state.day1Drop, isNull);

      currentClock = DateTime(2026, 12, 2, 10, 0);
      await cubit.refreshSchedule();
      expect(cubit.state.stage, RitualStage.teaserShown);

      drops.available = true;
      await cubit.refreshSchedule();
      expect(cubit.state.day1Drop!.unlockAtUtc.toLocal(), DateTime(2026, 12, 2, 9, 0));
      expect(cubit.state.stage, RitualStage.day1Unlocked);

      drops.available = false;
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');
      expect(cubit.state.stage, RitualStage.day1Claimed);
      expect(cubit.state.day2Drop, isNull);

      drops.available = true;
      await cubit.refreshSchedule();
      expect(cubit.state.day2Drop!.ritualDay, 2);
      expect(cubit.state.day2Drop!.unlockAtUtc.toLocal(), DateTime(2026, 12, 3, 9, 0));
      await cubit.close();
    });

    group('on a new install', () {
      late DateTime installedAt;

      First48hRitualCubit installedCubit() => First48hRitualCubit(
        ritualStore,
        _FakeDropProvider(),
        clock: () => currentClock,
        installedAt: () => installedAt,
      );

      setUp(() {
        First48hRitualConfig.enabledOverride = true;
        installedAt = currentClock;
      });

      test('ATT waits from the first launch, before the first save, until 72 hours after the install', () async {
        final First48hRitualCubit cubit = installedCubit();
        expect(cubit.state.stage, RitualStage.notStarted);
        expect(cubit.attHoldUntil, installedAt.toUtc().add(const Duration(hours: 72)));

        // A late first save does not make the wait longer.
        currentClock = installedAt.add(const Duration(hours: 71));
        await cubit.startRitual();
        expect(cubit.attHoldUntil, installedAt.toUtc().add(const Duration(hours: 72)));
        currentClock = installedAt.add(const Duration(hours: 72));
        expect(cubit.attHoldUntil, isNull);

        currentClock = installedAt;
        First48hRitualConfig.enabledOverride = false;
        expect(cubit.attHoldUntil, isNull);
        await cubit.close();
      });

      test('only the first save within 72 hours of the install starts the ritual', () async {
        final First48hRitualCubit cubit = installedCubit();
        expect(cubit.startsWithNextSave, isTrue);
        First48hRitualConfig.enabledOverride = false;
        expect(cubit.startsWithNextSave, isFalse);
        First48hRitualConfig.enabledOverride = true;

        installedAt = currentClock.subtract(const Duration(days: 90));
        expect(cubit.startsWithNextSave, isFalse, reason: 'an update must not start it for a long-time user');

        installedAt = currentClock;
        await cubit.recordFirstSaveCompleted(
          timeFromLaunchMs: 1,
          matchIndex: 1,
          applyTarget: 'photos',
          fallbackStyleLabel: 'Curated',
        );
        expect(cubit.startsWithNextSave, isFalse);
        await cubit.close();
      });
    });

    test('the ATT hold ends when the phone clock was far ahead at the start', () async {
      First48hRitualConfig.enabledOverride = true;
      currentClock = DateTime(2027, 12, 1, 14);
      final First48hRitualCubit cubit = createCubit();
      await cubit.startRitual();
      expect(cubit.shouldSuppressAtt, isTrue);

      currentClock = DateTime(2026, 12, 1, 14);
      expect(cubit.shouldSuppressAtt, isFalse);
      await cubit.close();
    });

    Future<First48hRitualCubit> cubitWithoutDrop(_FakeDropProvider drops) async {
      First48hRitualConfig.enabledOverride = true;
      drops.available = false;
      final First48hRitualCubit cubit = createCubit(drops: drops);
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
        savedWallpaperId: 'saved-wall',
      );
      await cubit.dismissSetupHook(RitualSetupHookType.androidPinWidget);
      drops.available = true;
      return cubit;
    }

    test('a reset stays complete when a retried drop arrives during the clean-up', () async {
      final _SlowDeleteStore slowStore = _SlowDeleteStore();
      ritualStore = First48hRitualStore(SettingsLocalDataSource(slowStore));
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      drops.gate = Completer<void>();
      final Future<void> refresh = cubit.refreshSchedule();
      await drops.started.future;
      final Future<void> reset = cubit.reset();
      drops.gate!.complete();
      await refresh;
      slowStore.flushed.complete();
      await reset;

      expect(cubit.state, First48hRitualState.initial());
      expect(ritualStore.read(), First48hRitualState.initial());
      await cubit.close();
    });

    test('a retried drop is not stored after the flag turns off', () async {
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      final First48hRitualState before = cubit.state;
      drops.gate = Completer<void>();
      final Future<void> refresh = cubit.refreshSchedule();
      await drops.started.future;
      First48hRitualConfig.enabledOverride = false;
      drops.gate!.complete();
      await refresh;

      expect(cubit.state, before);
      expect(ritualStore.read(), before);
      await cubit.close();
    });

    test('a retried drop is never the wallpaper that the user saved first, also after a restart', () async {
      final First48hRitualCubit first = await cubitWithoutDrop(_FakeDropProvider());
      await first.close();

      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = createCubit(drops: drops);
      await cubit.refreshSchedule();

      expect(cubit.state.day1Drop, isNotNull);
      expect(drops.lastExcluded, contains('saved-wall'));
      await cubit.close();
    });

    test('a retried drop keeps the unlock time from the first save after Remote Config changes', () async {
      currentClock = DateTime(2026, 12, 1, 2);
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      First48hRitualConfig.teaserMinLeadHoursOverride = 18;
      await cubit.refreshSchedule();

      expect(cubit.state.day1Drop!.unlockAtUtc.toLocal(), DateTime(2026, 12, 1, 9));
      await cubit.close();
    });

    test('the Day 2 drop is neither the first saved wallpaper nor the Day 1 drop', () async {
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');

      expect(drops.lastExcluded, <String>{'saved-wall', 'wall_day_1'});
      await cubit.close();
    });

    test('a claim that the phone could not store is stored later, so a restart does not offer it again', () async {
      final _FillingStore store = _FillingStore();
      ritualStore = First48hRitualStore(SettingsLocalDataSource(store));
      final First48hRitualCubit cubit = await cubitWithoutDrop(_FakeDropProvider());
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      store.full = true;
      await expectLater(
        cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated'),
        throwsStateError,
      );
      // The phone is still full, and the refresh must not fail.
      await cubit.refreshSchedule();
      store.full = false;
      await cubit.refreshSchedule();
      await cubit.close();

      final First48hRitualCubit restarted = createCubit();
      expect(restarted.state.stage, RitualStage.day1Claimed);
      expect(restarted.state.nextUnlockAtUtc?.toLocal(), DateTime(2026, 12, 3, 9));
      expect(restarted.state, cubit.state);
      expect(restarted.state.copyWith(nextUnlockAtUtc: currentClock), isNot(cubit.state));
      await restarted.close();
    });

    test('a refused drop is replaced for the same day, and its wallpaper is never offered again', () async {
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      final RitualDropPreview refused = cubit.state.day1Drop!;

      drops.wallpaperId = 'second';
      final RitualDropPreview? second = await cubit.replaceRefusedDrop(refused, fallbackStyleLabel: 'Curated');
      expect(second?.wallpaperId, 'second');
      expect(second?.unlockAtUtc, refused.unlockAtUtc);
      expect(cubit.state.stage, RitualStage.day1Unlocked);
      expect(ritualStore.read().day1Drop, second);
      expect(drops.lastExcluded, <String>{'saved-wall', 'wall_day_1'});

      // The old drop is gone, so a late answer about it changes nothing.
      expect(await cubit.replaceRefusedDrop(refused, fallbackStyleLabel: 'Curated'), isNull);

      drops.available = false;
      expect(await cubit.replaceRefusedDrop(second!, fallbackStyleLabel: 'Curated'), isNull);
      expect(cubit.state.day1Drop, second);

      drops
        ..available = true
        ..wallpaperId = null;
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');
      expect(drops.lastExcluded, <String>{'saved-wall', 'wall_day_1', 'second'});

      currentClock = DateTime(2026, 12, 3, 10);
      await cubit.refreshSchedule();
      expect(cubit.state.stage, RitualStage.day2Unlocked);
      drops.wallpaperId = 'third';
      await cubit.replaceRefusedDrop(cubit.state.day2Drop!, fallbackStyleLabel: 'Curated');
      expect(cubit.state.day2Drop!.wallpaperId, 'third');
      expect(cubit.state.day1Drop, second);
      await cubit.close();
    });

    test('a reset while a refused drop is replaced does not bring the ritual back', () async {
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      drops.gate = Completer<void>();
      final Future<RitualDropPreview?> replaced = cubit.replaceRefusedDrop(
        cubit.state.day1Drop!,
        fallbackStyleLabel: 'Curated',
      );
      await drops.started.future;
      await cubit.reset();
      drops.gate!.complete();

      expect(await replaced, isNull);
      expect(cubit.state, First48hRitualState.initial());
      expect(ritualStore.read(), First48hRitualState.initial());
      await cubit.close();
    });

    test('a reset while the replaced drop is stored offers no drop', () async {
      final _SlowSetStore slow = _SlowSetStore();
      ritualStore = First48hRitualStore(SettingsLocalDataSource(slow));
      final First48hRitualCubit cubit = await cubitWithoutDrop(_FakeDropProvider());
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      slow.flushed = Completer<void>();
      final RitualDropPreview refused = cubit.state.day1Drop!;
      final Future<RitualDropPreview?> replaced = cubit.replaceRefusedDrop(refused, fallbackStyleLabel: 'Curated');
      await pumpEventQueue();
      await cubit.reset();
      slow.flushed!.complete();

      expect(await replaced, isNull);
      expect(cubit.state, First48hRitualState.initial());
      await cubit.close();
    });

    test('a refused drop stays when the flag turns off while the next one loads', () async {
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      final First48hRitualState before = cubit.state;
      drops
        ..gate = Completer<void>()
        ..wallpaperId = 'second';
      final Future<RitualDropPreview?> replaced = cubit.replaceRefusedDrop(
        before.day1Drop!,
        fallbackStyleLabel: 'Curated',
      );
      await drops.started.future;
      First48hRitualConfig.enabledOverride = false;
      drops.gate!.complete();

      expect(await replaced, isNull);
      expect(cubit.state, before);
      await cubit.close();
    });

    test('a slow first save does not overwrite one that finished while its drop loaded', () async {
      First48hRitualConfig.enabledOverride = true;
      final _FakeDropProvider drops = _FakeDropProvider()..gate = Completer<void>();
      final First48hRitualCubit cubit = createCubit(drops: drops);
      Future<void> save(String wallpaperId) => cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
        savedWallpaperId: wallpaperId,
      );
      final Future<void> slow = save('slow');
      await drops.started.future;
      final Completer<void> gate = drops.gate!;
      drops.gate = null;
      await save('fast');
      final First48hRitualState recorded = cubit.state;
      gate.complete();
      await slow;

      expect(recorded.firstSavedWallpaperId, 'fast');
      expect(cubit.state, recorded);
      expect(fakeAnalytics.events.whereType<RitualFirstSaveCompletedEvent>(), hasLength(1));
      await cubit.close();
    });

    test('a reset while the first drop loads does not bring the ritual back', () async {
      First48hRitualConfig.enabledOverride = true;
      final _FakeDropProvider drops = _FakeDropProvider()..gate = Completer<void>();
      final First48hRitualCubit cubit = createCubit(drops: drops);
      final Future<void> saved = cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 25000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
        savedWallpaperId: 'saved-wall',
      );
      await drops.started.future;
      await cubit.reset();
      drops.gate!.complete();
      await saved;

      expect(cubit.state, First48hRitualState.initial());
      expect(ritualStore.read(), First48hRitualState.initial());
      await cubit.close();
    });

    test('a reset during a claim does not bring the ritual back', () async {
      First48hRitualConfig.enabledOverride = true;
      final _FakeDropProvider drops = _FakeDropProvider();
      final First48hRitualCubit cubit = await cubitWithoutDrop(drops);
      currentClock = DateTime(2026, 12, 2, 10);
      await cubit.refreshSchedule();
      expect(cubit.state.stage, RitualStage.day1Unlocked);

      drops.gate = Completer<void>();
      final Future<void> claim = cubit.claimCurrentDrop(
        saveBucket: 'daily_free',
        streakLength: 2,
        fallbackStyleLabel: 'Curated',
      );
      await cubit.reset();
      drops.gate!.complete();
      await claim;

      expect(cubit.state, First48hRitualState.initial());
      expect(ritualStore.read(), First48hRitualState.initial());
      await cubit.close();
    });

    test('store recovers cleanly from corrupt JSON', () async {
      await settings.set(PersistenceKeys.first48hRitualState, '{not valid json');
      expect(ritualStore.read().stage, RitualStage.notStarted);
    });
  });
}
