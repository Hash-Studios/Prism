import 'dart:async';
import 'dart:io' show Platform;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/notifications/fcm_token_service.dart';
import 'package:Prism/notifications/notification_pref_keys.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the one notification preferences sheet, shared by the inbox and Settings.
Future<void> showNotificationSettingsSheet(BuildContext context, {String source = 'unknown'}) {
  return showPrismSheet<void>(
    context,
    routeName: 'notification_settings_sheet',
    builder: (_) => NotificationSettingsSheet(source: source),
  );
}

/// The operating system notification permission, behind one seam so the sheet can be tested.
class NotificationPermissionGateway {
  const NotificationPermissionGateway();

  FirebaseMessaging get messaging => FirebaseMessaging.instance;

  Future<bool> isGranted() async {
    final NotificationSettings settings = await messaging.getNotificationSettings();
    return _isAllowed(settings.authorizationStatus);
  }

  Future<bool> request() async {
    final NotificationSettings settings = await messaging.requestPermission();
    return _isAllowed(settings.authorizationStatus);
  }

  Future<void> openSystemSettings() async {
    if (Platform.isIOS) {
      await launchUrl(Uri.parse('app-settings:'));
      return;
    }
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.openAppNotificationSettings();
  }

  static bool _isAllowed(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional;
}

class NotificationSettingsSheet extends StatefulWidget {
  const NotificationSettingsSheet({
    super.key,
    this.permissions = const NotificationPermissionGateway(),
    this.source = 'unknown',
  });

  final NotificationPermissionGateway permissions;
  final String source;

  @override
  State<NotificationSettingsSheet> createState() => _NotificationSettingsSheetState();
}

enum _NotifToggle { wotd, drops, followers, posts, folders, topics, recommendations, streakReminders }

class _NotificationSettingsSheetState extends State<NotificationSettingsSheet> with WidgetsBindingObserver {
  final SettingsLocalDataSource _settingsLocal = getIt<SettingsLocalDataSource>();
  late bool _wotd = _settingsLocal.get<bool>(PersistenceKeys.notifWotd, defaultValue: true);
  late bool _drops = _readPref(NotificationPrefKeys.drops);
  late bool _followers = _readPref(NotificationPrefKeys.followers);
  late bool _posts = _readPref(NotificationPrefKeys.posts);
  late bool _recommendations = _readPref(NotificationPrefKeys.recommendations);
  late bool _streakReminders = _readPref(NotificationPrefKeys.streakReminders);
  late bool _folders = _readPref(NotificationPrefKeys.folders);
  late bool _topics = _readPref(NotificationPrefKeys.topics);

  late final Map<_NotifToggle, bool> _confirmed;
  final Map<_NotifToggle, bool> _desired = <_NotifToggle, bool>{};
  final Set<_NotifToggle> _inFlight = <_NotifToggle>{};

  bool? _permissionGranted;
  bool _permissionBannerTracked = false;

  bool _readPref(String key) => _settingsLocal.get<bool>(key, defaultValue: true);

  @override
  void initState() {
    super.initState();
    _confirmed = <_NotifToggle, bool>{
      _NotifToggle.wotd: _wotd,
      _NotifToggle.drops: _drops,
      _NotifToggle.followers: _followers,
      _NotifToggle.posts: _posts,
      _NotifToggle.folders: _folders,
      _NotifToggle.topics: _topics,
      _NotifToggle.recommendations: _recommendations,
      _NotifToggle.streakReminders: _streakReminders,
    };
    unawaited(analytics.track(NotificationInboxActionEvent(action: 'settings_opened', detail: widget.source)));
    WidgetsBinding.instance.addObserver(this);
    _refreshPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    bool granted;
    try {
      granted = await widget.permissions.isGranted();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _permissionGranted = granted);
    if (!granted && !_permissionBannerTracked) {
      _permissionBannerTracked = true;
      unawaited(analytics.track(const NotificationInboxActionEvent(action: 'permission_banner_shown', value: false)));
    }
  }

  /// Returns whether notifications may be delivered, asking the system once if they are off.
  Future<bool> _ensurePermission() async {
    final String permissionOffMessage = context.l10n.notifPermissionOff;
    if (_permissionGranted == true) return true;
    bool granted;
    try {
      granted = await widget.permissions.isGranted() || await widget.permissions.request();
    } catch (_) {
      return true;
    }
    unawaited(analytics.track(NotificationInboxActionEvent(action: 'permission_result', value: granted)));
    if (mounted) setState(() => _permissionGranted = granted);
    if (!granted) toasts.error(permissionOffMessage);
    return granted;
  }

  /// Applies a switch change at 0ms (after permission check when enabling). A guest can still turn a signed-in switch
  /// off on this device. Rapid toggles coalesce per switch with latest-intent-wins background sync.
  void _change(_NotifToggle toggle, bool value, {bool needsSignIn = false}) {
    if (value && needsSignIn && !app_state.prismUser.hasAccount) {
      analytics.track(
        const NotificationActionBlockedEvent(
          action: AnalyticsActionValue.notificationSettingsOpened,
          reason: AnalyticsReasonValue.notSignedIn,
        ),
      );
      toasts.error(context.l10n.notifSignInToChange);
      return;
    }
    if (!value || _permissionGranted == true) {
      _applyOptimistic(toggle, value);
      return;
    }
    unawaited(_checkPermissionAndApply(toggle, value));
  }

  Future<void> _checkPermissionAndApply(_NotifToggle toggle, bool value) async {
    if (!await _ensurePermission() || !mounted) return;
    _applyOptimistic(toggle, value);
  }

  void _setLocalValue(_NotifToggle toggle, bool value) {
    switch (toggle) {
      case _NotifToggle.wotd:
        _wotd = value;
      case _NotifToggle.drops:
        _drops = value;
      case _NotifToggle.followers:
        _followers = value;
        if (!value) _posts = false;
      case _NotifToggle.posts:
        _posts = value;
      case _NotifToggle.folders:
        _folders = value;
      case _NotifToggle.topics:
        _topics = value;
      case _NotifToggle.recommendations:
        _recommendations = value;
      case _NotifToggle.streakReminders:
        _streakReminders = value;
    }
  }

  String _prefKeyFor(_NotifToggle toggle) => switch (toggle) {
    _NotifToggle.wotd => PersistenceKeys.notifWotd,
    _NotifToggle.drops => NotificationPrefKeys.drops,
    _NotifToggle.followers => NotificationPrefKeys.followers,
    _NotifToggle.posts => NotificationPrefKeys.posts,
    _NotifToggle.folders => NotificationPrefKeys.folders,
    _NotifToggle.topics => NotificationPrefKeys.topics,
    _NotifToggle.recommendations => NotificationPrefKeys.recommendations,
    _NotifToggle.streakReminders => NotificationPrefKeys.streakReminders,
  };

  void _applyOptimistic(_NotifToggle toggle, bool value) {
    final String errorMessage = context.l10n.errorNetwork;
    setState(() => _setLocalValue(toggle, value));
    _desired[toggle] = value;
    if (toggle == _NotifToggle.followers && !value) {
      _desired.remove(_NotifToggle.posts);
    }
    unawaited(_drainToggle(toggle, errorMessage: errorMessage));
  }

  Future<void> _drainToggle(_NotifToggle toggle, {required String errorMessage}) async {
    if (!_inFlight.add(toggle)) return;
    try {
      while (_desired.containsKey(toggle)) {
        final bool target = _desired.remove(toggle)!;
        if (toggle == _NotifToggle.posts &&
            target &&
            (_desired[_NotifToggle.followers] ?? _confirmed[_NotifToggle.followers] ?? _followers) == false) {
          continue;
        }
        try {
          await _persistToggle(toggle, target);
          _confirmed[toggle] = target;
          if (toggle == _NotifToggle.followers && !target) {
            _confirmed[_NotifToggle.posts] = false;
          }
        } catch (_) {
          unawaited(
            analytics.track(NotificationInboxActionEvent(action: 'toggle_failed', detail: toggle.name, value: target)),
          );
          if (!_desired.containsKey(toggle)) {
            final bool reverted = _confirmed[toggle] ?? true;
            if (mounted) {
              setState(() {
                _setLocalValue(toggle, reverted);
                if (toggle == _NotifToggle.followers && reverted) {
                  _posts = _confirmed[_NotifToggle.posts] ?? true;
                }
              });
            }
            unawaited(_settingsLocal.set(_prefKeyFor(toggle), reverted).catchError((Object _) {}));
            toasts.error(errorMessage);
          }
        }
      }
    } finally {
      _inFlight.remove(toggle);
    }
  }

  Future<void> _persistToggle(_NotifToggle toggle, bool value) => switch (toggle) {
    _NotifToggle.wotd => _setWotd(value),
    _NotifToggle.drops => _setDrops(value),
    _NotifToggle.followers => _setFollowers(value),
    _NotifToggle.posts => _setPosts(value),
    _NotifToggle.folders => _setFolders(value),
    _NotifToggle.topics => _setTopics(value),
    _NotifToggle.recommendations => _setRecommendations(value),
    _NotifToggle.streakReminders => _setStreakReminders(value),
  };

  Widget _permissionBanner() {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(PrismRadius.md)),
      child: Padding(
        padding: const EdgeInsets.all(PrismSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.notifications_off_rounded, color: cs.onErrorContainer),
                const SizedBox(width: PrismSpace.sm),
                Expanded(
                  child: Text(
                    context.l10n.notifPermissionOffForApp,
                    style: PrismTextStyles.rowTitle(context).copyWith(color: cs.onErrorContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PrismSpace.sm),
            PrismButton(
              label: context.l10n.notifOpenSettings,
              size: PrismButtonSize.compact,
              expand: true,
              onPressed: () {
                unawaited(analytics.track(const NotificationInboxActionEvent(action: 'open_os_settings')));
                unawaited(widget.permissions.openSystemSettings());
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _toggle({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
    bool needsSignIn = false,
  }) {
    final bool needsSignInToTurnOn = needsSignIn && !app_state.prismUser.hasAccount && !value;
    return PrismSwitchRow(
      icon: icon,
      title: title,
      subtitle: needsSignInToTurnOn ? context.l10n.notifSignInToTurnOn : subtitle,
      value: value,
      onChanged: needsSignInToTurnOn ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      title: context.l10n.notifPreferences,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_permissionGranted == false) ...<Widget>[_permissionBanner(), const SizedBox(height: PrismSpace.sm)],
          // The switches stay at full contrast: the banner above says notifications are off, and turning a switch on
          // asks the system for permission. Dimmed rows read as disabled and fail contrast.
          PrismGroup(
            children: <Widget>[
              _toggle(
                icon: Icons.wb_sunny_rounded,
                title: context.l10n.notifSettingWotd,
                subtitle: context.l10n.notifSettingWotdDescription,
                value: _wotd,
                onChanged: (bool value) => _change(_NotifToggle.wotd, value),
              ),
              _toggle(
                icon: Icons.auto_awesome_rounded,
                title: context.l10n.notifSettingDrops,
                subtitle: context.l10n.notifSettingDropsDescription,
                value: _drops,
                onChanged: (bool value) => _change(_NotifToggle.drops, value),
              ),
              _toggle(
                icon: Icons.person_add_rounded,
                title: context.l10n.notifSettingFollowers,
                subtitle: context.l10n.notifSettingFollowersDescription,
                value: _followers,
                needsSignIn: true,
                onChanged: (bool value) => _change(_NotifToggle.followers, value, needsSignIn: true),
              ),
              _toggle(
                icon: Icons.photo_library_rounded,
                title: context.l10n.notifSettingPosts,
                subtitle: context.l10n.notifSettingPostsDescription,
                value: _posts,
                needsSignIn: true,
                onChanged: _followers ? (bool value) => _change(_NotifToggle.posts, value, needsSignIn: true) : null,
              ),
              _toggle(
                icon: Icons.folder_special_rounded,
                title: context.l10n.notifSettingFolders,
                subtitle: context.l10n.notifSettingFoldersDescription,
                value: _folders,
                needsSignIn: true,
                onChanged: (bool value) => _change(_NotifToggle.folders, value, needsSignIn: true),
              ),
              _toggle(
                icon: Icons.interests_rounded,
                title: context.l10n.notifSettingTopics,
                subtitle: context.l10n.notifSettingTopicsDescription,
                value: _topics,
                needsSignIn: !app_state.prismUser.loggedIn,
                onChanged: (bool value) =>
                    _change(_NotifToggle.topics, value, needsSignIn: !app_state.prismUser.loggedIn),
              ),
              _toggle(
                icon: Icons.lightbulb_rounded,
                title: context.l10n.notifSettingRecommendations,
                subtitle: context.l10n.notifSettingRecommendationsDescription,
                value: _recommendations,
                onChanged: (bool value) => _change(_NotifToggle.recommendations, value),
              ),
              _toggle(
                icon: Icons.local_fire_department_rounded,
                title: context.l10n.notifSettingStreaks,
                subtitle: context.l10n.notifSettingStreaksDescription,
                value: _streakReminders,
                needsSignIn: !app_state.prismUser.loggedIn,
                onChanged: (bool value) =>
                    _change(_NotifToggle.streakReminders, value, needsSignIn: !app_state.prismUser.loggedIn),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _setFollowers(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.followers, value);
    unawaited(FcmTokenService.instance.saveFollowerAlerts(userId: app_state.prismUser.id, enabled: value));
    analytics.track(
      NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.followers, value: value),
    );
    if (value) {
      final String? legacyUserTopic = userTopicFromId(app_state.prismUser.id);
      if (legacyUserTopic != null) {
        await unsubscribeFromTopicSafely(
          widget.permissions.messaging,
          legacyUserTopic,
          sourceTag: 'notification.settings.followers.enable.user_topic_cleanup',
        );
      }
      final String? followersTopic = followersTopicFromEmail(app_state.prismUser.email);
      if (followersTopic == null) return;
      await subscribeToTopicSafely(
        widget.permissions.messaging,
        followersTopic,
        sourceTag: 'notification.settings.followers.enable',
      );
    } else {
      await _settingsLocal.set(NotificationPrefKeys.posts, false);
      analytics.track(
        const NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.posts, value: false),
      );
      unawaited(FcmTokenService.instance.savePostAlerts(userId: app_state.prismUser.id, enabled: false));
    }
  }

  Future<void> _setPosts(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.posts, value);
    analytics.track(NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.posts, value: value));
    unawaited(FcmTokenService.instance.savePostAlerts(userId: app_state.prismUser.id, enabled: value));
  }

  Future<void> _setFolders(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.folders, value);
    analytics.track(NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.folders, value: value));
    unawaited(FcmTokenService.instance.saveFolderAlerts(userId: app_state.prismUser.id, enabled: value));
  }

  Future<void> _setTopics(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.topics, value);
    analytics.track(NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.topics, value: value));
    unawaited(FcmTokenService.instance.saveTopicAlerts(userId: app_state.prismUser.id, enabled: value));
  }

  Future<void> _setWotd(bool value) async {
    await _settingsLocal.set(PersistenceKeys.notifWotd, value);
    await setWotdTopics(
      widget.permissions.messaging,
      _settingsLocal,
      subscribed: value,
      sourceTag: value
          ? 'notification.settings.wall_of_the_day.enable'
          : 'notification.settings.wall_of_the_day.disable',
    );
    // The switch goes back when a step above throws.
    analytics.track(NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.wotd, value: value));
  }

  Future<void> _setDrops(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.drops, value);
    analytics.track(NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.drops, value: value));
    if (value) {
      await subscribeToTopicSafely(
        widget.permissions.messaging,
        'drops',
        sourceTag: 'notification.settings.drops.enable',
      );
    } else {
      await unsubscribeFromTopicSafely(
        widget.permissions.messaging,
        'drops',
        sourceTag: 'notification.settings.drops.disable',
      );
    }
  }

  Future<void> _setRecommendations(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.recommendations, value);
    analytics.track(
      NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.recommendations, value: value),
    );
    unawaited(FcmTokenService.instance.saveMarketingPushes(userId: app_state.prismUser.id, enabled: value));
    if (value) {
      await subscribeToTopicSafely(
        widget.permissions.messaging,
        'recommendations',
        sourceTag: 'notification.settings.recommendations.enable',
      );
    } else {
      await unsubscribeFromTopicSafely(
        widget.permissions.messaging,
        'recommendations',
        sourceTag: 'notification.settings.recommendations.disable',
      );
    }
  }

  Future<void> _setStreakReminders(bool value) async {
    await _settingsLocal.set(NotificationPrefKeys.streakReminders, value);
    analytics.track(
      NotificationPreferenceChangedEvent(preference: NotificationPreferenceValue.streakReminders, value: value),
    );
    await CoinsService.instance.setStreakReminderPreference(value, sourceTag: 'notification.settings.streak_reminders');
  }
}
