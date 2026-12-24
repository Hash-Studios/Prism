import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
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
  SettingsLocalDataSource get _settings => getIt<SettingsLocalDataSource>();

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
    VoidCallback? onShown,
    VoidCallback? onDismissed,
  }) async {
    if (!StartupModalSlot.tryClaim()) return null;
    final bool turnOn = await instance.askFirst(context);
    onShown?.call();
    if (!turnOn) {
      onDismissed?.call();
      return null;
    }
    return requestPermission();
  }

  /// The day the question after onboarding took Home in this session. The daily sheet stays closed on that day. It is a
  /// day, not a flag, because the app can stay alive for several days.
  final ValueNotifier<DateTime?> homeHeldOn = ValueNotifier<DateTime?>(null);
  int _firstHomeToken = 0;

  bool holdsHome(DateTime now) => DateUtils.isSameDay(homeHeldOn.value, now);

  /// Drops any waiting first-Home ask and releases its hold, for example on sign-out or when onboarding starts again.
  void cancelFirstHomePrompt() {
    _firstHomeToken++;
    homeHeldOn.value = null;
  }

  /// Asks once on the first Home after the person set a wallpaper in onboarding. Holds Home before it builds, so the
  /// daily sheet cannot come first, and lets go when there is nothing to ask. A link or paywall goes first.
  Future<void> askOnFirstHome(BuildContext? Function() navigatorContext, {required String sourceTag}) async {
    final int token = ++_firstHomeToken;
    final bool startedSignedIn = app_state.prismUser.loggedIn;
    final String startedUserId = app_state.prismUser.id;
    homeHeldOn.value = DateTime.now();
    bool asked = false;
    bool canStillAsk() {
      if (token != _firstHomeToken || !DeepLinkStartupGate.isStartupOver) return false;
      if (startedSignedIn && (!app_state.prismUser.loggedIn || app_state.prismUser.id != startedUserId)) return false;
      final DailyMomentPresentationGate gate = DailyMomentPresentationGate.instance;
      return !gate.deepLinkActive && !gate.purchaseActive;
    }

    try {
      if (!await DeepLinkStartupGate.whenStartupEnds() || token != _firstHomeToken) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!canStillAsk()) return;
      final BuildContext? context = navigatorContext();
      if (context == null || !context.mounted) return;
      asked =
          await _maybePromptAfterValueAction(
            context,
            sourceTag: sourceTag,
            canShowSoftPrompt: canStillAsk,
            onSoftPromptShown: () => asked = true,
          ) ||
          asked;
    } catch (error, stackTrace) {
      logger.w('The notification question after onboarding failed.', tag: 'Push', error: error, stackTrace: stackTrace);
    } finally {
      if (!asked && token == _firstHomeToken) homeHeldOn.value = null;
    }
  }

  /// Returns true when the soft prompt showed.
  Future<bool> maybePromptAfterValueAction(BuildContext context, {required String sourceTag}) =>
      _maybePromptAfterValueAction(context, sourceTag: sourceTag);

  Future<bool> _maybePromptAfterValueAction(
    BuildContext context, {
    required String sourceTag,
    bool Function()? canShowSoftPrompt,
    VoidCallback? onSoftPromptShown,
  }) async {
    if (!_settings.isOpen || !context.mounted) {
      return false;
    }
    if (alreadyPrompted(
      v1: _settings.get<bool>(_legacyPromptedPrefKey, defaultValue: false),
      v2: _settings.get<bool>(_promptedPrefKey, defaultValue: false),
      platform: defaultTargetPlatform,
    )) {
      return false;
    }

    final FirebaseMessaging messaging = FirebaseMessaging.instance;
    final NotificationSettings current = await messaging.getNotificationSettings().timeout(fcmCallTimeout);
    if (current.authorizationStatus == AuthorizationStatus.authorized) {
      await _settings.set(_promptedPrefKey, true);
      // The caller (a download or a set) never waits for FCM; the result event follows the topic calls.
      unawaited(
        _subscribeAfterPermissionGrant(messaging, sourceTag: '$sourceTag.already_granted').then(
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
      return false;
    }

    if (!canAsk(current.authorizationStatus, defaultTargetPlatform)) {
      await _settings.set(_promptedPrefKey, true);
      await analytics.track(
        TomorrowHookPermissionResultEvent(
          result: EventResultValue.failure,
          reason: AnalyticsReasonValue.userCancelled,
          subscribedToWotd: false,
          sourceTag: sourceTag,
        ),
      );
      unawaited(NotificationSignals.instance.onPermission(false));
      return false;
    }

    // Tracking goes first: iOS drops a tracking request made while another system prompt is open.
    if (!await AdConsent.instance.requestTracking() ||
        !context.mounted ||
        DailyMomentPresentationGate.instance.purchaseActive ||
        !(canShowSoftPrompt?.call() ?? true)) {
      return false;
    }
    bool softPromptDismissed = false;
    final NotificationSettings? requested = await requestAfterSoftPrompt(
      context,
      requestPermission: messaging.requestPermission,
      onShown: onSoftPromptShown,
      onDismissed: () => softPromptDismissed = true,
    );
    if (requested == null) {
      if (softPromptDismissed) {
        await analytics.track(
          TomorrowHookPermissionResultEvent(
            result: EventResultValue.cancelled,
            reason: AnalyticsReasonValue.userCancelled,
            subscribedToWotd: false,
            sourceTag: sourceTag,
          ),
        );
      }
      return softPromptDismissed;
    }
    await _settings.set(_promptedPrefKey, true);

    final AuthorizationStatus status = requested.authorizationStatus;
    final bool granted = status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional;
    if (granted) {
      unawaited(
        _subscribeAfterPermissionGrant(messaging, sourceTag: '$sourceTag.value_action_prompt').then(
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
    return true;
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
        title: context.l10n.wallpaperNotificationPromptTitle,
        message: context.l10n.wallpaperNotificationPromptBody,
        actions: <Widget>[
          PrismButton(
            label: context.l10n.wallpaperTurnOnNotifications,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          PrismButton(
            label: context.l10n.wallpaperNotNow,
            variant: PrismButtonVariant.ghost,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    return turnOn ?? false;
  }

  Future<bool> _subscribeAfterPermissionGrant(FirebaseMessaging messaging, {required String sourceTag}) async {
    bool subscribedToWotd = false;
    final bool wantsWotd = _settings.get<bool>(PersistenceKeys.notifWotd, defaultValue: true);
    if (wantsWotd) {
      subscribedToWotd = await setWotdTopics(messaging, _settings, subscribed: true, sourceTag: '$sourceTag.wotd');
    }

    if (_settings.get<bool>(NotificationPrefKeys.drops, defaultValue: true)) {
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
