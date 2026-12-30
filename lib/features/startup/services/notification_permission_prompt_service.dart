import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/router/deep_link_startup_gate.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/notification_pref_keys.dart';
import 'package:Prism/notifications/notification_signals.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class NotificationPermissionPromptService {
  NotificationPermissionPromptService._();

  static final NotificationPermissionPromptService instance = NotificationPermissionPromptService._();

  static const String _legacyPromptedPrefKey = 'notificationPermissionPromptedV1';
  static const String _promptedPrefKey = 'notificationPermissionPromptedV2';
  static const String _declinedAtPrefKey = 'notificationPermissionNotNowAt';

  /// How many wallpapers someone opens in a session, without setting or saving one, before Prism asks.
  static const int browsedWallpapers = 3;

  /// After "Not now", browsing does not ask again for this long. A set or a save still can.
  static const Duration declinedGap = Duration(days: 14);

  /// Another prompt, such as the daily sheet, keeps this one away for a while.
  static const Duration promptGap = Duration(minutes: 2);
  SettingsLocalDataSource? get _settingsOrNull =>
      getIt.isRegistered<SettingsLocalDataSource>() ? getIt<SettingsLocalDataSource>() : null;

  /// Android reports denied until POST_NOTIFICATIONS is granted, even before the first ask.
  /// iOS provisional access delivers quietly with no banner, so it can still ask for full access.
  @visibleForTesting
  static bool canAsk(AuthorizationStatus status, TargetPlatform platform) =>
      status == AuthorizationStatus.notDetermined ||
      (status == AuthorizationStatus.denied && platform == TargetPlatform.android) ||
      (status == AuthorizationStatus.provisional && platform == TargetPlatform.iOS);

  /// V1 asked iOS only for provisional access. iOS checks again once to ask for full access.
  @visibleForTesting
  static bool alreadyPrompted({required bool v1, required bool v2, required TargetPlatform platform}) =>
      v2 || (v1 && platform != TargetPlatform.iOS);

  /// Asks in one line before the system prompt, and runs [requestPermission] only when the user taps Turn on. It
  /// returns null without asking when another startup sheet already showed in this session, or the user taps Not now.
  /// Neither case marks the prompt as done, so a later session can ask again.
  @visibleForTesting
  static Future<T?> requestAfterSoftPrompt<T>(
    BuildContext context, {
    required Future<T> Function() requestPermission,
    VoidCallback? onDismissed,
  }) async {
    if (!StartupModalSlot.tryClaim()) return null;
    final bool turnOn = await instance.askFirst(context);
    if (!turnOn) {
      onDismissed?.call();
      return null;
    }
    return requestPermission();
  }

  /// The day the question after onboarding took Home in this session. The daily sheet stays closed on that day. It is a
  /// day, not a flag, because the app can stay alive for several days.
  final ValueNotifier<DateTime?> homeHeldOn = ValueNotifier<DateTime?>(null);

  bool holdsHome(DateTime now) => DateUtils.isSameDay(homeHeldOn.value, now);

  bool _askingOnHome = false;
  bool _prompting = false;

  /// Asks on Home, first after the person set a wallpaper in onboarding. Holds Home before it builds, so the
  /// daily sheet cannot come first, and lets go when no sheet showed. A link or a paywall goes first.
  Future<void> askOnHome(
    BuildContext? Function() navigatorContext, {
    required String sourceTag,
    bool Function() canShow = _homeIsFree,
  }) async {
    if (_askingOnHome || _prompting) return;
    _askingOnHome = true;
    final DateTime? previousHold = homeHeldOn.value;
    homeHeldOn.value = DateTime.now();
    try {
      if (!await DeepLinkStartupGate.whenStartupEnds()) return;
      await WidgetsBinding.instance.endOfFrame;
      final BuildContext? context = navigatorContext();
      if (context == null || !context.mounted) return;
      _askingOnHome = false;
      await maybePromptAfterValueAction(context, sourceTag: sourceTag, canShow: canShow);
    } catch (error, stackTrace) {
      logger.w('The notification question after onboarding failed.', tag: 'Push', error: error, stackTrace: stackTrace);
    } finally {
      _askingOnHome = false;
      if (!StartupModalSlot.shown.value) homeHeldOn.value = previousHold;
    }
  }

  /// Asks someone back on Home who looks around but sets and saves nothing. Without this, most new people were never
  /// asked. Call it when a wallpaper page closes.
  Future<void> askAfterBrowsing(
    BuildContext? Function() navigatorContext, {
    @visibleForTesting int? wallpapersViewed,
  }) async {
    final int viewed = wallpapersViewed ?? AnalyticsSessionManager.instance.wallpapersViewed;
    if (_askingOnHome || _prompting || viewed < browsedWallpapers) return;
    final SettingsLocalDataSource? settings = _settingsOrNull;
    if (settings == null || !settings.isOpen || StartupModalSlot.shown.value) return;
    if (alreadyPrompted(
      v1: settings.get<bool>(_legacyPromptedPrefKey, defaultValue: false),
      v2: settings.get<bool>(_promptedPrefKey, defaultValue: false),
      platform: defaultTargetPlatform,
    )) {
      return;
    }
    final DateTime now = DateTime.now();
    final int declinedAt = settings.get<int>(_declinedAtPrefKey, defaultValue: 0);
    if (declinedAt > 0 && now.difference(DateTime.fromMillisecondsSinceEpoch(declinedAt)) < declinedGap) return;
    if (!_homeIsQuiet()) return;
    await askOnHome(navigatorContext, sourceTag: 'notifications.permission_after_browsing', canShow: _homeIsQuiet);
  }

  /// Free, and no other prompt showed in the last [promptGap].
  static bool _homeIsQuiet() {
    final DateTime? lastPrompt = StartupModalSlot.lastPromptAt.value;
    return _homeIsFree() && (lastPrompt == null || DateTime.now().difference(lastPrompt) >= promptGap);
  }

  static bool _homeIsFree() =>
      DeepLinkStartupGate.isStartupOver &&
      DeepLinkStartupGate.isHomeOnTop &&
      !DailyMomentPresentationGate.instance.deepLinkActive &&
      !DailyMomentPresentationGate.instance.purchaseActive &&
      !PaywallOrchestrator.instance.presenting.value &&
      !StartupModalSlot.isHeld &&
      openPrismSheetCount == 0;

  /// [canShow] is read right before the sheet, because the checks before it can take seconds.
  Future<void> maybePromptAfterValueAction(
    BuildContext context, {
    required String sourceTag,
    bool Function()? canShow,
  }) async {
    final SettingsLocalDataSource? settings = _settingsOrNull;
    if (_prompting || settings == null || !settings.isOpen || !context.mounted) {
      return;
    }
    if (alreadyPrompted(
      v1: settings.get<bool>(_legacyPromptedPrefKey, defaultValue: false),
      v2: settings.get<bool>(_promptedPrefKey, defaultValue: false),
      platform: defaultTargetPlatform,
    )) {
      return;
    }
    _prompting = true;
    late final FirebaseMessaging messaging;
    try {
      messaging = FirebaseMessaging.instance;
      final NotificationSettings current = await messaging.getNotificationSettings().timeout(fcmCallTimeout);
      if (current.authorizationStatus == AuthorizationStatus.authorized) {
        await settings.set(_promptedPrefKey, true);
        // The caller (a download or a set) never waits for FCM; the result event follows the topic calls.
        unawaited(
          _subscribeAfterPermissionGrant(messaging, settings, sourceTag: '$sourceTag.already_granted').then(
            (bool subscribedToWotd) => analytics.track(
              TomorrowHookPermissionResultEvent(
                result: EventResultValue.success,
                subscribedToWotd: subscribedToWotd,
                sourceTag: sourceTag,
              ),
            ),
          ),
        );
        unawaited(NotificationSignals.instance.onPermission(true));
        return;
      }

      if (!canAsk(current.authorizationStatus, defaultTargetPlatform)) {
        await settings.set(_promptedPrefKey, true);
        await analytics.track(
          TomorrowHookPermissionResultEvent(
            result: EventResultValue.failure,
            reason: AnalyticsReasonValue.userCancelled,
            subscribedToWotd: false,
            sourceTag: sourceTag,
          ),
        );
        unawaited(NotificationSignals.instance.onPermission(false));
        return;
      }

      if (!context.mounted || canShow?.call() == false) {
        return;
      }
      // Tracking goes first: iOS drops a tracking request made while another system prompt is open.
      if (!await AdConsent.instance.requestTracking() || !context.mounted || canShow?.call() == false) {
        return;
      }
    } finally {
      _prompting = false;
    }
    bool softPromptDismissed = false;
    final NotificationSettings? requested = await requestAfterSoftPrompt(
      context,
      requestPermission: messaging.requestPermission,
      onDismissed: () => softPromptDismissed = true,
    );
    if (requested == null) {
      if (softPromptDismissed) {
        await settings.set(_declinedAtPrefKey, DateTime.now().millisecondsSinceEpoch);
        await analytics.track(
          TomorrowHookPermissionResultEvent(
            result: EventResultValue.cancelled,
            reason: AnalyticsReasonValue.userCancelled,
            subscribedToWotd: false,
            sourceTag: sourceTag,
          ),
        );
      }
      return;
    }
    await settings.set(_promptedPrefKey, true);

    final AuthorizationStatus status = requested.authorizationStatus;
    final bool granted = status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional;
    if (granted) {
      unawaited(
        _subscribeAfterPermissionGrant(messaging, settings, sourceTag: '$sourceTag.value_action_prompt').then(
          (bool subscribedToWotd) => analytics.track(
            TomorrowHookPermissionResultEvent(
              result: EventResultValue.success,
              subscribedToWotd: subscribedToWotd,
              sourceTag: sourceTag,
            ),
          ),
        ),
      );
    } else {
      await analytics.track(
        TomorrowHookPermissionResultEvent(
          result: EventResultValue.failure,
          reason: _reasonFromAuthorizationStatus(status),
          subscribedToWotd: false,
          sourceTag: sourceTag,
        ),
      );
    }
    unawaited(NotificationSignals.instance.onPermission(granted));
  }

  /// Explains the benefit before the system dialog. Resolves true when the user agrees to be asked.
  @visibleForTesting
  Future<bool> askFirst(BuildContext context) async {
    final bool? turnOn = await showPrismSheet<bool>(
      context,
      routeName: 'notification_permission_sheet',
      useRootNavigator: true,
      builder: (sheetContext) => PrismSheetBody(
        mood: GlintMood.surprised,
        centered: true,
        title: sheetContext.l10n.wallpaperNotificationPromptTitle,
        message: sheetContext.l10n.wallpaperNotificationPromptBody,
        actions: <Widget>[
          PrismButton(
            label: sheetContext.l10n.wallpaperTurnOnNotifications,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          PrismButton(
            label: sheetContext.l10n.wallpaperNotNow,
            variant: PrismButtonVariant.ghost,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    return turnOn ?? false;
  }

  Future<bool> _subscribeAfterPermissionGrant(
    FirebaseMessaging messaging,
    SettingsLocalDataSource settings, {
    required String sourceTag,
  }) async {
    bool subscribedToWotd = false;
    final bool wantsWotd = settings.get<bool>(PersistenceKeys.notifWotd, defaultValue: true);
    if (wantsWotd) {
      subscribedToWotd = await setWotdTopics(messaging, settings, subscribed: true, sourceTag: '$sourceTag.wotd');
    }

    if (settings.get<bool>(NotificationPrefKeys.drops, defaultValue: true)) {
      await subscribeToTopicSafely(messaging, 'drops', sourceTag: '$sourceTag.drops');
    }

    if (app_state.prismUser.loggedIn) {
      final String? legacyUserTopic = userTopicFromId(app_state.prismUser.id);
      if (legacyUserTopic != null) {
        await unsubscribeFromTopicSafely(messaging, legacyUserTopic, sourceTag: '$sourceTag.user_topic_cleanup');
      }
      final String? followersTopic = followersTopicFromEmail(app_state.prismUser.email);
      if (followersTopic != null) {
        final bool subscribed = await subscribeToTopicSafely(
          messaging,
          followersTopic,
          sourceTag: '$sourceTag.followers_topic',
        );
        if (!subscribed) {
          logger.w(
            'Deferred permission: followers topic subscribe skipped.',
            tag: 'Push',
            fields: <String, Object?>{'topic': followersTopic},
          );
        }
      }
    }

    return subscribedToWotd;
  }

  AnalyticsReasonValue _reasonFromAuthorizationStatus(AuthorizationStatus status) =>
      status == AuthorizationStatus.denied ? AnalyticsReasonValue.userCancelled : AnalyticsReasonValue.unknown;
}
