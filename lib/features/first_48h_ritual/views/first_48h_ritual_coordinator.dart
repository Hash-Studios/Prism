import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/system_accent_channel.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/platform/widget_channel.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/startup/app_launch_clock.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/android_widget_pin_channel.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_schedule.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_reveal_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_teaser_card.dart';
import 'package:Prism/features/ios_widgets/views/widget_guide_sheet.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/theme_mode/theme_mode.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Orchestrates the calm sequential post-first-save ritual:
/// 1. Persists Day-0 first save + prepares Tomorrow's 9:00 AM drop.
/// 2. Shows ONE OS-native setup lock-in card (once per install).
/// 3. Shows "Tomorrow's 9 AM Drop" teaser with earned notification opt-in (zero ATT prompts during Days 0-2).
abstract final class First48hRitualCoordinator {
  @visibleForTesting
  static Future<RitualPushStatus> Function()? requestNotificationPermissionOverride;

  /// The claim that runs now. A reveal that was closed and opened again waits for it and never sends a second one.
  static final Expando<Future<RitualClaimResult>> _runningClaims = Expando<Future<RitualClaimResult>>();

  /// Runs the post-first-save setup card -> 9 AM drop teaser sequence when [First48hRitualConfig.enabled] is true.
  ///
  /// Returns `true` when the ritual handled the post-save flow, or `false` when the flag is off.
  static Future<bool> onFirstWallpaperSaved(
    BuildContext context, {
    required int timeFromLaunchMs,
    required String applyTarget,
    String? savedWallpaperId,
    List<String> fallbackTags = const <String>[],
    AndroidWidgetPinChannel widgetPinChannel = const AndroidWidgetPinChannel(),
    bool Function()? canStart,
  }) async {
    if (!First48hRitualConfig.enabled || !context.mounted) return false;
    if (!getIt.isRegistered<First48hRitualCubit>()) return false;

    final First48hRitualCubit cubit = getIt<First48hRitualCubit>();
    final AppLocalizations l10n = context.l10n;
    await cubit.recordFirstSaveCompleted(
      timeFromLaunchMs: timeFromLaunchMs,
      matchIndex: 1,
      applyTarget: applyTarget,
      fallbackStyleLabel: l10n.ritual48hDefaultStyleLabel,
      savedWallpaperId: savedWallpaperId,
      fallbackTags: fallbackTags,
      canStart: canStart,
    );
    if (!context.mounted) return true;

    final bool canPinWidget = await widgetPinChannel.canPinWotdWidget();
    // Without a first save, the ritual did not start or a sign-out reset it, so there is nothing to show.
    if (!context.mounted || cubit.state.firstSaveAtUtc == null) return true;

    final RitualSetupHookType primaryHook = RitualSetupHookSelector.selectPrimary(
      platform: defaultTargetPlatform,
      androidPinWidgetSupported: canPinWidget,
      hasDayNightContrast: cubit.state.hasDayNightContrast,
      hookMode: First48hRitualConfig.setupHookMode,
    );

    if (!cubit.state.setupHookCompleted && cubit.state.setupHookDismissedCount == 0) {
      await cubit.markSetupHookOffered(primaryHook);
      if (!context.mounted) return true;
      RitualSetupHookType alternateOf(RitualSetupHookType current) =>
          RitualSetupHookSelector.selectAlternate(primary: current, androidPinWidgetSupported: canPinWidget);
      RitualSetupHookType shownHook = primaryHook;
      final RitualSetupHookType? accepted = await showRitualSetupSheet(
        context,
        initialHook: primaryHook,
        alternateOf: alternateOf,
        onSwitchAlternate: (RitualSetupHookType from) {
          cubit.switchSetupHookAlt(from);
          shownHook = alternateOf(from);
        },
      );
      if (accepted == null) {
        await cubit.dismissSetupHook(shownHook);
      } else if (context.mounted) {
        await _executeSetupHook(context, hook: accepted, cubit: cubit, widgetPinChannel: widgetPinChannel);
      }
    }

    if (!context.mounted) return true;
    final RitualDropPreview? drop = cubit.state.day1Drop;
    if (drop != null) {
      await cubit.markTeaserShown();
      if (!context.mounted) return true;
      final bool optedIn = await showRitualTeaserSheet(
        context,
        drop: drop,
        onRemindTap: () async {
          final RitualPushStatus status = await requestRitualNotificationPermission();
          await cubit.recordPushOptInResult(status);
          if (status.isEnabled && context.mounted) {
            toasts.success(context.l10n.ritual48hTeaserReminderScheduled);
          }
        },
      );
      if (!optedIn) {
        await cubit.dismissTeaserToFeed();
      }
    }

    return true;
  }

  static bool _starting = false;

  /// Starts the ritual after the first wallpaper that the user saves or sets outside onboarding, which usually ends
  /// before that. True when the ritual took this moment, so the caller opens nothing else.
  static Future<bool> startAfterSave(
    BuildContext context, {
    required String applyTarget,
    required String? savedWallpaperId,
  }) async {
    if (!First48hRitualConfig.enabled || !getIt.isRegistered<First48hRitualCubit>()) return false;
    if (_starting || !getIt<First48hRitualCubit>().startsWithNextSave) return false;
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false || StartupModalSlot.isHeld) return false;
    final String ownerId = app_state.prismUser.id;
    _starting = true;
    try {
      final String interests = getIt.isRegistered<SettingsLocalDataSource>()
          ? getIt<SettingsLocalDataSource>().get<String>(OnboardingV2Keys.selectedInterests, defaultValue: '')
          : '';
      await StartupModalSlot.holdWhile(
        () => onFirstWallpaperSaved(
          context,
          timeFromLaunchMs: AppLaunchClock.elapsedMs,
          applyTarget: applyTarget,
          savedWallpaperId: savedWallpaperId,
          fallbackTags: interests.split(','),
          canStart: () =>
              context.mounted && ModalRoute.of(context)?.isCurrent != false && app_state.prismUser.id == ownerId,
        ),
        markShown: false,
      );
    } catch (error, stackTrace) {
      logger.w('The ritual after the first save failed.', tag: 'Ritual48h', error: error, stackTrace: stackTrace);
    } finally {
      _starting = false;
    }
    return true;
  }

  /// Opens the Day-1 or Day-2 morning reveal sheet and wires claiming to Prism's server-owned free daily save flow.
  static Future<bool> openReveal(
    BuildContext context, {
    required First48hRitualCubit cubit,
    required String entrySource,
  }) async {
    if (!First48hRitualConfig.enabled || !context.mounted) return false;
    final RitualDropPreview? drop = cubit.state.activeDrop;
    if (drop == null) return false;
    cubit.markRevealOpened(entrySource: entrySource);
    final int streakDays = (CoinsService.instance.streakNotifier.value.count) + 1;
    final AppLocalizations l10n = context.l10n;

    return showRitualRevealSheet(
      context,
      drop: drop,
      streakDay: streakDays < 2 ? 2 : streakDays,
      onClaim: (RitualDropPreview shown) =>
          _claimOnce(context, cubit: cubit, drop: shown, streakDays: streakDays, l10n: l10n),
      onMoreLikeThis: () {
        if (context.mounted) {
          unawaited(context.router.push(const WotdArchiveRoute()));
        }
      },
    );
  }

  /// Requests OS notification permission ONLY on explicit user tap, with zero ATT calls during Days 0-2.
  static Future<RitualPushStatus> requestRitualNotificationPermission() async {
    if (requestNotificationPermissionOverride case final Future<RitualPushStatus> Function() override) {
      return override();
    }
    try {
      final FirebaseMessaging messaging = FirebaseMessaging.instance;
      final NotificationSettings settings = await messaging.requestPermission();
      final RitualPushStatus status = switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized => RitualPushStatus.granted,
        AuthorizationStatus.provisional => RitualPushStatus.provisional,
        _ => RitualPushStatus.denied,
      };
      if (status.isEnabled && getIt.isRegistered<SettingsLocalDataSource>()) {
        final SettingsLocalDataSource local = getIt<SettingsLocalDataSource>();
        if (local.isOpen && local.get<bool>(PersistenceKeys.notifWotd, defaultValue: true)) {
          unawaited(setWotdTopics(messaging, local, subscribed: true, sourceTag: 'ritual_48h.teaser_optin'));
        }
      }
      return status;
    } catch (error, stackTrace) {
      logger.w(
        'Ritual notification permission request failed.',
        tag: 'Ritual48h',
        error: error,
        stackTrace: stackTrace,
      );
      return RitualPushStatus.denied;
    }
  }

  /// Runs the accepted hook and waits until the user leaves the screen it opened.
  static Future<void> _executeSetupHook(
    BuildContext context, {
    required RitualSetupHookType hook,
    required First48hRitualCubit cubit,
    required AndroidWidgetPinChannel widgetPinChannel,
  }) async {
    switch (hook) {
      case RitualSetupHookType.androidPinWidget:
        final bool pinned = await widgetPinChannel.requestPinWotdWidget();
        unawaited(WidgetChannel.reloadWallOfTheDay());
        await cubit.completeSetupHook(hook, outcome: pinned ? 'pin_confirmed' : 'accepted');
        if (pinned && context.mounted) {
          toasts.success(context.l10n.ritual48hWidgetPinnedFeedback);
        }
      case RitualSetupHookType.androidMatchAccent:
        await _applySystemAccent(context);
        await cubit.completeSetupHook(hook, outcome: 'accepted');
        if (context.mounted) {
          toasts.success(context.l10n.ritual48hAccentMatchedFeedback);
        }
      case RitualSetupHookType.androidAutoRotate:
        await cubit.completeSetupHook(hook, outcome: 'accepted');
        if (context.mounted) {
          await context.router.push(AutoRotateRoute());
        }
      case RitualSetupHookType.iosWidget:
        await cubit.completeSetupHook(hook, outcome: 'accepted');
        if (context.mounted) {
          await showWidgetGuideSheet(context, source: WidgetGuideSourceValue.wallOfTheDay);
        }
      case RitualSetupHookType.iosShortcut:
        await cubit.completeSetupHook(hook, outcome: 'shortcut_opened');
        if (context.mounted) {
          await context.router.push(IosShortcutsGuideRoute(source: 'first_48h_ritual'));
        }
    }
  }

  static Future<void> _applySystemAccent(BuildContext context) async {
    try {
      final SystemAccent? accent = await const SystemAccentChannel().read();
      if (accent == null || !context.mounted) return;
      context.read<ThemeBloc>().add(
        ThemeEvent.accentsChanged(
          lightAccentColorValue: accent.light.toARGB32(),
          darkAccentColorValue: accent.dark.toARGB32(),
        ),
      );
    } catch (error, stackTrace) {
      logger.w(
        'Could not apply system accent from ritual setup card.',
        tag: 'Ritual48h',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<RitualClaimResult> _claimOnce(
    BuildContext context, {
    required First48hRitualCubit cubit,
    required RitualDropPreview drop,
    required int streakDays,
    required AppLocalizations l10n,
  }) async {
    final First48hRitualState state = cubit.state;
    final RitualDropPreview? active = state.isDropUnlocked ? state.activeDrop : null;
    if (active != drop) {
      // An earlier reveal of the same day claimed or swapped this drop after this one opened.
      final bool claimed = (drop.ritualDay == 1 ? state.day1ClaimedAtUtc : state.day2ClaimedAtUtc) != null;
      final RitualDropPreview? replacement = active?.ritualDay == drop.ritualDay ? active : null;
      if (replacement != null) toasts.info(l10n.onboardingFirstWallpaperSwapped);
      return (claimed: claimed, replacement: replacement);
    }
    return _runningClaims[cubit] ??= _claimDropViaServerFlow(
      context,
      cubit: cubit,
      drop: drop,
      streakDays: streakDays,
      l10n: l10n,
    ).whenComplete(() => _runningClaims[cubit] = null);
  }

  static Future<RitualClaimResult> _claimDropViaServerFlow(
    BuildContext context, {
    required First48hRitualCubit cubit,
    required RitualDropPreview drop,
    required int streakDays,
    required AppLocalizations l10n,
  }) async {
    // A Prism wall can arrive with only a thumbnail: the server finds the original by its id.
    final bool canResolve =
        drop.fullUrl.isNotEmpty || (drop.wallpaperSource == WallpaperSource.prism && drop.wallpaperId.isNotEmpty);
    if (!getIt.isRegistered<FirstWallpaperService>() || !canResolve) return ritualClaimFailed;
    final FirstWallpaperResult result = await getIt<FirstWallpaperService>().performAction(
      drop.fullUrl,
      wallpaperId: drop.wallpaperId,
      wallpaperSource: drop.wallpaperSource,
    );
    if (!result.success) {
      if (!result.wallNotFree) return ritualClaimFailed;
      final RitualDropPreview? replacement = await cubit.replaceRefusedDrop(
        drop,
        fallbackStyleLabel: l10n.ritual48hDefaultStyleLabel,
      );
      if (replacement != null) toasts.info(l10n.onboardingFirstWallpaperSwapped);
      return (claimed: false, replacement: replacement);
    }
    final int graceLeft = CoinsService.instance.graceDownloadsLeft;
    final String bucket = CoinsService.instance.freeSavesLeft > graceLeft
        ? 'daily_free'
        : graceLeft > 0
        ? 'welcome'
        : 'coins';
    try {
      await cubit.claimCurrentDrop(
        saveBucket: bucket,
        streakLength: streakDays,
        fallbackStyleLabel: l10n.ritual48hDefaultStyleLabel,
      );
    } catch (error, stackTrace) {
      // The wallpaper is saved already, so the claim still counts. Otherwise the next tap saves it a second time.
      logger.w('Could not store the ritual claim.', tag: 'Ritual48h', error: error, stackTrace: stackTrace);
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      final String message = switch (result.target) {
        WallpaperTarget.home => l10n.onboardingFirstWallpaperSetHome,
        WallpaperTarget.lock => l10n.onboardingFirstWallpaperSetLock,
        WallpaperTarget.both => l10n.onboardingFirstWallpaperSetHomeLock,
        null => l10n.onboardingFirstWallpaperSet,
      };
      toasts.success(message);
    } else {
      toasts.success(l10n.onboardingFirstWallpaperSavedPhotos);
    }
    return (claimed: true, replacement: null);
  }

  /// True when the Day-0 Save-4 calm banner should appear for this user.
  static bool shouldShowSave4Banner() {
    if (!First48hRitualConfig.enabled || !getIt.isRegistered<First48hRitualCubit>()) return false;
    final First48hRitualState state = getIt<First48hRitualCubit>().state;
    return state.ritualDay == 0 &&
        state.firstSaveAtUtc != null &&
        !app_state.prismUser.premium &&
        CoinsService.instance.freeSavesLeft <= 0;
  }
}
