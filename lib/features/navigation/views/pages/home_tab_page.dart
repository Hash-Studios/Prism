import 'dart:async';
import 'dart:convert';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/notifications_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/popup/changelog_pop_up.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/data/favourites_sync_service.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/navigation/views/widgets/offline_banner.dart';
import 'package:Prism/features/navigation/views/widgets/personalized_feed_settings_bottom_sheet.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/views/pages/personalized_feed_screen.dart';
import 'package:Prism/features/quests/views/quest_destination.dart';
import 'package:Prism/features/theme_mode/data/seasonal_announcement.dart';
import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/theme_mode/views/widgets/diwali_decor.dart';
import 'package:Prism/features/theme_mode/views/widgets/spooky_decor.dart';
import 'package:Prism/features/theme_mode/views/widgets/winter_decor.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/usecases/fetch_wall_of_the_day_usecase.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/fcm_token_service.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:quick_actions/quick_actions.dart';

final DateTime _appSessionStartedAt = DateTime.now();

const int _homeTabIndex = 0;
const int _collectionTabIndex = 3;
const String _wallOfTheDayShortcut = 'Wall_of_the_Day';

@visibleForTesting
int? quickActionTabIndex(String shortcutType) => switch (shortcutType) {
  'Personalized_Feed' => _homeTabIndex,
  'Collections' => _collectionTabIndex,
  _ => null,
};

@visibleForTesting
List<ShortcutItem> prismShortcutItems({required bool android, required AppLocalizations l10n}) => <ShortcutItem>[
  ShortcutItem(
    type: 'Personalized_Feed',
    localizedTitle: l10n.wallpaperFeedTabForYou,
    icon: android ? '@drawable/ic_feed' : null,
  ),
  ShortcutItem(
    type: 'Collections',
    localizedTitle: l10n.wallpaperNavCollections,
    icon: android ? '@drawable/ic_collections' : null,
  ),
  ShortcutItem(
    type: 'Downloads',
    localizedTitle: l10n.wallpaperDownloadsTitle,
    icon: android ? '@drawable/ic_downloads' : null,
  ),
  ShortcutItem(
    type: _wallOfTheDayShortcut,
    localizedTitle: l10n.wallpaperShortcutsSourceWotd,
    icon: android ? '@drawable/ic_tile_wotd' : null,
  ),
];

@visibleForTesting
WallpaperDetailRoute wallOfTheDayRoute(WallOfTheDayEntity entity) {
  final WallpaperSource source = entity.source == WallpaperSource.unknown ? WallpaperSource.prism : entity.source;
  return WallpaperDetailRoute(
    wallId: entity.wallId,
    source: source,
    thumbnailUrl: WallpaperDisplaySource.forWall(
      id: entity.wallId,
      source: source,
      thumbnail: entity.thumbnailUrl,
      fullUrl: entity.url,
    ).placeholder,
  );
}

@RoutePage()
class HomeTabPage extends StatefulWidget {
  const HomeTabPage({super.key});

  @override
  State<HomeTabPage> createState() => _HomeTabPageState();
}

@visibleForTesting
class HomeTabTickerMode extends StatelessWidget {
  const HomeTabTickerMode({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool enabled = TabsRouterScope.of(context, watch: true)?.controller.activeIndex == _homeTabIndex;
    return TickerMode(
      enabled: enabled,
      child: JankVisitScope(screen: JankScreenValue.homeFeed, active: enabled, child: child),
    );
  }
}

class _HomeTabPageState extends State<HomeTabPage> {
  static const Duration _favouritesSyncDelay = Duration(seconds: 3);

  final DateTime _sessionStartedAt = _appSessionStartedAt;
  final SettingsLocalDataSource _settingsLocal = getIt<SettingsLocalDataSource>();
  bool _isOnline = true;
  bool _hasHandledQuickActionInvocation = false;
  bool _shortcutUpdateInFlight = false;
  bool _openingWallOfTheDay = false;
  String? _shortcutLocale;
  Timer? _favouritesSyncTimer;
  StreamSubscription<String>? _fcmTokenSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  StreamSubscription<FavouritesSyncUpdate>? _favouritesSubscription;

  Future<void> _ensureDefaultTopicSubscriptions() {
    final user = app_state.prismUser;
    return syncPushTopics(
      FirebaseMessaging.instance,
      _settingsLocal,
      userId: user.loggedIn ? user.id : '',
      email: user.email,
      premium: user.premium,
      following: user.following,
    );
  }

  void _showChangelogCheck() {
    final String? lastSeen = _settingsLocal.get<Object?>('lastSeenVersion') as String?;
    if (lastSeen != null && lastSeen != currentAppVersion) showChangelog(context, () {});
    unawaited(_checkSeasonalAnnouncement());
  }

  Future<void> _checkSeasonalAnnouncement() async {
    try {
      await checkSeasonalAnnouncementOnAppUpdate(
        currentVersion: currentAppVersion,
        currentBuild: currentAppVersionCode,
        settings: _settingsLocal,
        announce: _announceSeasonalTheme,
      );
    } catch (error, stackTrace) {
      logger.w('Failed to check the seasonal theme announcement.', error: error, stackTrace: stackTrace);
    }
  }

  Future<bool> _announceSeasonalTheme(SeasonalTheme season) async {
    final AppLocalizations l10n = context.l10n;
    final bool announced = await announceSeasonalTheme(
      season: season,
      now: seasonNow(),
      l10n: l10n,
      settings: _settingsLocal,
      inbox: getIt<NotificationsLocalDataSource>(),
      showPush: (String title, String body) => FlutterLocalNotificationsPlugin().show(
        id: season.announcementId.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'recommendations',
            l10n.notifChannelRecommendations,
            channelDescription: l10n.notifChannelRecommendationsDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        payload: jsonEncode(<String, String>{'route': '/theme', 'seasonal_announcement': season.name}),
      ),
    );
    if (announced && mounted) {
      context.read<InAppNotificationsBloc>().add(const InAppNotificationsEvent.localReloadRequested());
    }
    return announced;
  }

  void _trackQuickActionInvocation(String shortcutType) {
    final AnalyticsActionValue action;
    switch (shortcutType) {
      case 'Personalized_Feed':
        action = AnalyticsActionValue.quickActionFollowFeed;
      case 'Collections':
        action = AnalyticsActionValue.quickActionCollections;
      case 'Downloads':
        action = AnalyticsActionValue.quickActionDownloads;
      case _wallOfTheDayShortcut:
        action = AnalyticsActionValue.quickActionWallOfTheDay;
      default:
        action = AnalyticsActionValue.quickActionUnknown;
    }
    analytics.track(
      QuickActionInvokedEvent(
        action: action,
        launchState: _hasHandledQuickActionInvocation ? LaunchStateValue.foreground : LaunchStateValue.initialLaunch,
      ),
    );
    _hasHandledQuickActionInvocation = true;
  }

  void _openQuickAction(String shortcutType) {
    if (!mounted) return;
    if (shortcutType == 'Downloads') {
      context.router.push(const DownloadRoute());
      return;
    }
    if (shortcutType == _wallOfTheDayShortcut) {
      unawaited(_openWallOfTheDay());
      return;
    }
    final int? tabIndex = quickActionTabIndex(shortcutType);
    if (tabIndex == null) return;
    // The shortcut is labelled For you, so it opens that tab, not the remembered one.
    if (tabIndex == _homeTabIndex) {
      cancelTrendingRequest();
      unawaited(getIt<LayoutPrefsStore>().setFeedTab(HomeFeedChip.forYou));
    }
    context.router.root.popUntilRouteWithName(DashboardRoute.name);
    context.tabsRouter.setActiveIndex(tabIndex);
  }

  Future<void> _openWallOfTheDay() async {
    if (!mounted || _openingWallOfTheDay) return;
    _openingWallOfTheDay = true;
    try {
      final Result<WallOfTheDayEntity?> result = await getIt<FetchWallOfTheDayUseCase>()(const NoParams());
      if (!mounted) return;
      final WallOfTheDayEntity? entity = result.data;
      if (entity == null) {
        final AppLocalizations l10n = context.l10n;
        if (result.isSuccess) {
          toasts.info(l10n.wallpaperWotdNoneNow);
        } else {
          toasts.error(
            l10n.wallpaperWotdLoadError,
            action: (label: l10n.wallpaperTryAgain, onPressed: () => unawaited(_openWallOfTheDay())),
          );
        }
        return;
      }
      context.router.root.popUntilRouteWithName(DashboardRoute.name);
      unawaited(context.router.push(wallOfTheDayRoute(entity)));
    } finally {
      _openingWallOfTheDay = false;
    }
  }

  /// The stream does not replay its last value, so an offline result from before Home opened must be read here.
  /// The service answers from its cache or joins the running probe.
  Future<void> _readConnection() async {
    final bool isOnline = await getIt<ConnectivityService>().hasConnection();
    if (!mounted || isOnline == _isOnline) return;
    setState(() => _isOnline = isOnline);
  }

  @override
  void initState() {
    super.initState();
    const QuickActions quickActions = QuickActions();
    quickActions.initialize((String shortcutType) {
      _trackQuickActionInvocation(shortcutType);
      _openQuickAction(shortcutType);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showChangelogCheck();
    });
    _startFavouritesSync();
    _connectivitySubscription = getIt<ConnectivityService>().onConnectionChange.listen((bool isOnline) {
      if (mounted && isOnline != _isOnline) setState(() => _isOnline = isOnline);
    });
    unawaited(_readConnection());
    unawaited(_startMessaging());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_reconcileShortcutItems());
  }

  Future<void> _reconcileShortcutItems() async {
    if (_shortcutUpdateInFlight) return;
    _shortcutUpdateInFlight = true;
    try {
      while (mounted) {
        final AppLocalizations l10n = context.l10n;
        final String locale = l10n.localeName;
        if (_shortcutLocale == locale) return;

        _shortcutLocale = null;
        try {
          await const QuickActions().setShortcutItems(
            prismShortcutItems(android: defaultTargetPlatform == TargetPlatform.android, l10n: l10n),
          );
        } catch (error, stackTrace) {
          logger.w('Failed to update localized quick actions.', error: error, stackTrace: stackTrace);
          if (!mounted || context.l10n.localeName == locale) return;
          continue;
        }

        if (!mounted) return;
        if (context.l10n.localeName == locale) _shortcutLocale = locale;
      }
    } finally {
      _shortcutUpdateInFlight = false;
    }
  }

  /// Push setup needs a Firebase app. Startup continues without one when initialisation fails.
  Future<void> _startMessaging() async {
    if (!await FirebaseInit.readyFuture || !mounted) return;
    unawaited(_ensureDefaultTopicSubscriptions());
    // On iOS the FCM token can arrive after launch, once APNs answers. Sync again then.
    _fcmTokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(
      (_) => unawaited(_ensureDefaultTopicSubscriptions()),
    );
    // post_sign_in stores the token only at sign-in. Keep it current for users who stay signed in.
    final user = app_state.prismUser;
    if (user.loggedIn) {
      unawaited(FcmTokenService.instance.syncToken(userId: user.id));
      FcmTokenService.instance.listenForTokenRefresh(userId: user.id);
    }
  }

  void _startFavouritesSync() {
    final FavouritesSyncService sync = getIt<FavouritesSyncService>();
    _favouritesSubscription = sync.listen((FavouritesSyncUpdate update) {
      if (!mounted) return;
      context.read<FavouriteWallsBloc>().add(FavouriteWallsEvent.synced(userId: update.userId, items: update.items));
    });
    if (!app_state.prismUser.loggedIn) return;
    // Local snapshot already paints heart icons immediately; defer remote sync past first-paint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !app_state.prismUser.loggedIn) return;
      _favouritesSyncTimer?.cancel();
      _favouritesSyncTimer = Timer(_favouritesSyncDelay, () {
        _favouritesSyncTimer = null;
        if (!mounted) return;
        final user = app_state.prismUser;
        if (user.loggedIn) {
          unawaited(sync.start(user.id));
          unawaited(restoreAccountHistory(user.id));
        }
      });
    });
  }

  @override
  void dispose() {
    _favouritesSyncTimer?.cancel();
    _favouritesSyncTimer = null;
    unawaited(_fcmTokenSubscription?.cancel());
    unawaited(_favouritesSubscription?.cancel());
    unawaited(_connectivitySubscription?.cancel());
    super.dispose();
  }

  void _openFeedSettings() {
    unawaited(openPersonalizedFeedSettingsBottomSheet(context));
  }

  @override
  Widget build(BuildContext context) {
    return HomeTabTickerMode(
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: Stack(
          children: <Widget>[
            WinterSnowfall(
              headerHeight: PersonalizedFeedScreen.headerHeight(context),
              child: PersonalizedFeedScreen(onTuneTap: _openFeedSettings, sessionStartedAt: _sessionStartedAt),
            ),
            Padding(
              padding: EdgeInsets.only(top: PersonalizedFeedScreen.headerHeight(context)),
              child: ConnectivityWidget(offline: !_isOnline),
            ),
            const Positioned(top: 0, right: 0, child: SpookyWeb(right: true, size: 84)),
            Positioned(top: MediaQuery.paddingOf(context).top, right: 56, child: const DiwaliFireworks(size: 84)),
            Positioned(top: PersonalizedFeedScreen.headerHeight(context), right: 72, child: const SpookySpider()),
          ],
        ),
      ),
    );
  }
}
