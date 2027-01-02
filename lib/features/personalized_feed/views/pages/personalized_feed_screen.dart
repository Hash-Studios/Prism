import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/home/feed_scroll.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/views/widgets/experimental_inline_ad.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/creator_directory/views/widgets/creators_section.dart';
import 'package:Prism/features/editors_choice/views/widgets/editors_choice_row.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_home_strip.dart';
import 'package:Prism/features/followed_topics/views/widgets/following_topics_row.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/layout_prefs/views/widgets/pinch_density.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/views/widgets/mood_chip_row.dart';
import 'package:Prism/features/moods/views/widgets/mood_row.dart';
import 'package:Prism/features/navigation/views/widgets/prism_top_app_bar.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/following_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/popular_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_carousel.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_loading_more.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/features/personalized_feed/views/widgets/home_feed_tab_bar.dart';
import 'package:Prism/features/personalized_feed/views/widgets/paged_chip_sliver.dart';
import 'package:Prism/features/personalized_feed/views/widgets/prefetch_tiles.dart';
import 'package:Prism/features/personalized_feed/views/widgets/trending_chip_sliver.dart';
import 'package:Prism/features/prism_feed/biz/bloc/latest_feed_bloc.j.dart';
import 'package:Prism/features/prism_feed/biz/bloc/paged_feed_bloc.j.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/trending/biz/bloc/trending_bloc.j.dart';
import 'package:Prism/features/wallpaper_history/data/history_owner.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/features/wallpaper_history/views/widgets/pick_up_row.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/views/widgets/weekly_challenge_card.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Grid rows after which a mood row sits in the For you grid. The first mood row follows the fourth row, the second the
/// twelfth.
const List<int> _moodRowGridRows = <int>[4, 12];

/// How long a tab change takes. Both contents slide together, but the old one fades out over the first 40 % and the new
/// one fades in over the last 70 %, so the two grids never show through each other. Long enough that the direction
/// reads: a strong ease-out over a shorter span finishes in a frame or two.
const Duration _tabSwitchDuration = Duration(milliseconds: 320);

/// How far the old and the new tab's content move sideways during a tab change.
const double _tabShift = 96;

/// Grid rows before the "Pick up where you left off" row.
const int _pickUpGridRows = 2;

/// Grid rows before the Editors' Choice row: between the two mood rows, ahead of the creators row.
const int _editorsChoiceGridRows = 6;

@visibleForTesting
int? forYouAdIndex(int itemCount, int columns) {
  if (columns <= 0) return null;
  final int index = 14 * columns;
  return itemCount >= index + columns ? index : null;
}

/// Splits the For you grid into chunks. Each chunk is a range of tiles, and [rowAfter] is the mood row that follows it.
@visibleForTesting
List<(int start, int end, MoodList? rowAfter)> forYouChunks(int itemCount, int columns, List<MoodList> rowMoods) {
  final List<(int start, int end, MoodList? rowAfter)> chunks = <(int start, int end, MoodList? rowAfter)>[];
  int start = 0;
  for (int i = 0; i < rowMoods.length && i < _moodRowGridRows.length; i++) {
    final int split = _moodRowGridRows[i] * columns;
    if (itemCount < split) break;
    chunks.add((start, split, rowMoods[i]));
    start = split;
  }
  if (start < itemCount || chunks.isEmpty) chunks.add((start, itemCount, null));
  return chunks;
}

class PersonalizedFeedScreen extends StatefulWidget {
  const PersonalizedFeedScreen({super.key, this.onTuneTap, this.sessionStartedAt, this.dwellClock});

  final VoidCallback? onTuneTap;
  final DateTime? sessionStartedAt;

  /// Optional clock override for deterministic `feed_chip_dwell` tests.
  final DateTime Function()? dwellClock;

  /// Height of the status bar strip, the top bar and the tabs together, for things that sit under the header.
  static double headerHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + PrismTopAppBar.height + HomeFeedTabBar.height;

  @override
  State<PersonalizedFeedScreen> createState() => _PersonalizedFeedScreenState();
}

class _PersonalizedFeedScreenState extends State<PersonalizedFeedScreen>
    with AutomaticKeepAliveClientMixin, TickerProviderStateMixin {
  static const int _carouselPreviewCount = PrismFeedLayout.carouselPreviewCount;

  late final PersonalizedFeedBloc _bloc;
  final LayoutPrefsStore? _layout = getIt.isRegistered<LayoutPrefsStore>() ? getIt<LayoutPrefsStore>() : null;
  late final DateTime _sessionStart = widget.sessionStartedAt ?? DateTime.now();
  Listenable? _historyListenable;
  ValueNotifier<String>? _historyOwner;
  StreamSubscription<PrismUsersV2>? _historyOwnerSub;
  late final TrendingBloc _trending;
  // Built in didChangeDependencies, so a tab tap (TabBar animates with the controller's own duration) follows reduce
  // motion. Rebuilt when that setting changes.
  TabController? _tabsOrNull;
  TabController get _tabs => _tabsOrNull!;
  final _FeedScrollController _scrollController = _FeedScrollController();

  /// Where the user left each tab. A tab without an entry opens at the top.
  final Map<HomeFeedChip, double> _tabOffsets = <HomeFeedChip, double>{};
  final GlobalKey _headerKey = GlobalKey();
  int _restoreGeneration = 0;
  bool _notifyingRestore = false;
  int? _lastCrossAxisCount;
  String _lastUserId = app_state.prismUser.id;
  LatestFeedBloc? _latest;
  FollowingFeedBloc? _following;
  String? _followingUserId;
  PopularFeedBloc? _popular;
  late final MoodsCubit _moods;
  final Set<String> _knownItemIds = <String>{};
  WallpaperImpressionSession _impressions = WallpaperImpressionSession();
  late final LifecycleDwellSession _chipDwell = LifecycleDwellSession(
    clock: widget.dwellClock,
    onLifecycle: _onChipDwellLifecycle,
  );
  final Map<HomeFeedChip, ScrollMilestoneTracker> _scrollMilestones = <HomeFeedChip, ScrollMilestoneTracker>{
    for (final HomeFeedChip chip in HomeFeedChip.values) chip: ScrollMilestoneTracker(),
  };
  int _chipItemsOpened = 0;
  int? _chipTtfoMs;
  bool _isChipVisible = false;
  int _refreshVersion = 0;
  int _moodRowsRevision = 0;
  final WeeklyChallengesCubit _challenge = getIt<WeeklyChallengesCubit>();
  int _moodLoadVersion = 0;
  bool _moodsReady = false;

  // Memoized For-You feed slices: recomputed only when source lists, AI filter, or boost expiry changes.
  List<FeedItemEntity>? _memoRawItems;
  List<PrismWallpaper>? _memoWeekWalls;
  bool? _memoShowAi;
  DateTime? _memoNextBoostExpiry;
  List<FeedItemEntity> _memoFilteredItems = const <FeedItemEntity>[];
  List<PrismWallpaper> _memoBoostedWalls = const <PrismWallpaper>[];
  List<PrismFeedItem> _memoPreviewWalls = const <PrismFeedItem>[];
  List<FeedItemEntity> _memoVisibleItems = const <FeedItemEntity>[];

  /// The chip whose content shows.
  late HomeFeedChip _shownChip = _bloc.state.chip;

  /// 0 when a tab change starts, 1 at rest. The new content slides in from the new tab's side and fades in, while a
  /// picture of the old content slides away from it and fades out on top.
  late final AnimationController _tabSwitch = AnimationController(vsync: this, duration: _tabSwitchDuration, value: 1)
    ..addStatusListener(_onTabSwitchStatus);
  late final CurvedAnimation _tabSwitchCurve = CurvedAnimation(parent: _tabSwitch, curve: Curves.easeOutCubic);
  late final CurvedAnimation _incomingFade = CurvedAnimation(
    parent: _tabSwitch,
    curve: const Interval(0.3, 1, curve: PrismCurves.enter),
  );
  late final CurvedAnimation _outgoingFade = CurvedAnimation(
    parent: _tabSwitch,
    curve: const Interval(0, 0.4, curve: Curves.easeOut),
  );

  /// +1 when the new tab is to the right of the old one, -1 when it is to the left.
  double _tabDirection = 1;
  _ContentSnapshot? _outgoing;
  final GlobalKey _contentKey = GlobalKey();
  final GlobalKey _contentStackKey = GlobalKey();

  /// Stops the carousel's tickers, which also turns its auto-advance off. On while a finger is down, and for one frame
  /// after a tab change. When it goes off, the auto-advance starts a fresh countdown, so the carousel waits a full
  /// interval (5 s) after any touch or tab change.
  final ValueNotifier<bool> _carouselHeld = ValueNotifier<bool>(false);
  int _pointersDown = 0;

  bool get _showAi =>
      !getIt.isRegistered<SettingsLocalDataSource>() || AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _bloc = getIt<PersonalizedFeedBloc>();
    _bloc.onScreenKeys = _onScreenKeys;
    _trending = getIt<TrendingBloc>()..add(const TrendingEvent.started());
    _moods = getIt<MoodsCubit>();
    unawaited(_loadHomeMoods());
    personalizedFeedSettingsRevision.addListener(_onFeedSettingsChanged);
    final List<Listenable> historyListenables = <Listenable>[
      if (getIt.isRegistered<RecentlyViewedStore>()) getIt<RecentlyViewedStore>(),
      if (getIt.isRegistered<SyncedHistoryStore>()) getIt<SyncedHistoryStore>(),
    ];
    if (historyListenables.isNotEmpty && getIt.isRegistered<SessionRepository>()) {
      final ValueNotifier<String> historyOwner = ValueNotifier<String>(currentHistoryOwner());
      _historyOwner = historyOwner;
      _historyOwnerSub = getIt<SessionRepository>().watchCurrentUser().listen((_) {
        historyOwner.value = currentHistoryOwner();
      });
      historyListenables.add(historyOwner);
    }
    _historyListenable = historyListenables.isEmpty ? null : Listenable.merge(historyListenables);
    _chipDwell.attach();
    _bloc.add(const PersonalizedFeedEvent.started());
  }

  void _onChipDwellLifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_isChipVisible) return;
        if (_chipDwell.tracker.isActive) {
          _chipDwell.resume();
        } else {
          _chipItemsOpened = 0;
          _chipTtfoMs = null;
          _chipDwell.start();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _flushChipDwell(_shownChip);
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _chipDwell.pause();
    }
  }

  void _syncChipDwellVisibility(BuildContext context) {
    final bool visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _isChipVisible = visible;
    _chipDwell.setVisible(visible);
    if (visible && _chipDwell.isResumed && !_chipDwell.tracker.isActive) {
      _chipItemsOpened = 0;
      _chipTtfoMs = null;
      _chipDwell.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncChipDwellVisibility(context);
    final Duration duration = context.motion(PrismDurations.fast);
    final TabController? old = _tabsOrNull;
    if (old != null && context.reduceMotion && _tabSwitch.isAnimating) {
      _tabSwitch.value = 1;
      _outgoing?.image.dispose();
      _outgoing = null;
    }
    if (old != null && old.animationDuration == duration) return;
    _tabsOrNull = TabController(
      length: HomeFeedChip.values.length,
      vsync: this,
      initialIndex: old?.index ?? _bloc.state.chip.index,
      animationDuration: duration,
    );
    // The TabBar still listens to the old controller until this frame rebuilds it.
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _onFeedSettingsChanged() {
    if (mounted) {
      _tabOffsets.clear();
      _reloadMoodRows(resetImpressions: true);
      _bloc.add(const PersonalizedFeedEvent.settingsChanged());
      _trending.add(const TrendingEvent.refreshRequested());
      _latest?.add(const PagedFeedEvent.refreshRequested());
      _following?.add(const PagedFeedEvent.refreshRequested());
      _popular?.add(const PagedFeedEvent.refreshRequested());
    }
  }

  void _reloadMoodRows({bool resetImpressions = false}) {
    if (!mounted) return;
    setState(() {
      if (resetImpressions) _impressions = WallpaperImpressionSession();
      _moodRowsRevision++;
    });
    unawaited(_challenge.loadOpen());
  }

  Future<bool> _loadHomeMoods() async {
    final int request = ++_moodLoadVersion;
    await _moods.load(surface: AnalyticsSurfaceValue.homeWallpaperGrid, sourceContext: 'home_moods_list_load');
    if (!mounted || request != _moodLoadVersion) return false;
    setState(() => _moodsReady = true);
    return true;
  }

  @override
  void dispose() {
    _flushChipDwell(_shownChip);
    _chipDwell.dispose();
    unawaited(_historyOwnerSub?.cancel());
    _historyOwner?.dispose();
    personalizedFeedSettingsRevision.removeListener(_onFeedSettingsChanged);
    _scrollController.dispose();
    _outgoing?.image.dispose();
    _tabSwitchCurve.dispose();
    _incomingFade.dispose();
    _outgoingFade.dispose();
    _tabSwitch.dispose();
    _carouselHeld.dispose();
    _tabs.dispose();
    unawaited(_bloc.close());
    unawaited(_trending.close());
    unawaited(_challenge.close());
    unawaited(_latest?.close());
    unawaited(_following?.close());
    unawaited(_popular?.close());
    super.dispose();
  }

  /// The list behind a chip that pages through wallpapers. It loads the first time its chip is shown.
  PagedFeedBloc? _chipBloc(HomeFeedChip chip) => switch (chip) {
    HomeFeedChip.forYou || HomeFeedChip.trending => null,
    HomeFeedChip.latest => _latest ??= getIt<LatestFeedBloc>()..add(const PagedFeedEvent.started()),
    HomeFeedChip.following => _ensureFollowingBloc(),
    HomeFeedChip.popular => _popular ??= getIt<PopularFeedBloc>()..add(const PagedFeedEvent.started()),
  };

  PagedFeedBloc _ensureFollowingBloc() {
    final String userId = app_state.prismUser.id;
    if (_following == null || _followingUserId != userId) {
      unawaited(_following?.close());
      _followingUserId = userId;
      _following = getIt<FollowingFeedBloc>()..add(const PagedFeedEvent.started());
    }
    return _following!;
  }

  AnalyticsSurfaceValue _surfaceForChip(HomeFeedChip chip) => switch (chip) {
    HomeFeedChip.forYou => AnalyticsSurfaceValue.homeWallpaperGrid,
    HomeFeedChip.following => AnalyticsSurfaceValue.homeFollowingGrid,
    HomeFeedChip.trending => AnalyticsSurfaceValue.homeTrendingGrid,
    HomeFeedChip.latest => AnalyticsSurfaceValue.homeLatestGrid,
    HomeFeedChip.popular => AnalyticsSurfaceValue.homePopularGrid,
  };

  ScrollListNameValue _listNameForChip(HomeFeedChip chip) =>
      chip == HomeFeedChip.trending ? ScrollListNameValue.trendingGrid : ScrollListNameValue.homeFeedGrid;

  int _visibleItemCountForChip(HomeFeedChip chip) => switch (chip) {
    HomeFeedChip.forYou => _memoVisibleItems.length,
    HomeFeedChip.trending => TrendingChipSliver.visibleWalls(_trending.state, showAi: _showAi).length,
    HomeFeedChip.latest => _visiblePagedCount(_latest),
    HomeFeedChip.following => _visiblePagedCount(_following),
    HomeFeedChip.popular => _visiblePagedCount(_popular),
  };

  int _visiblePagedCount(PagedFeedBloc? bloc) =>
      bloc == null ? 0 : AiContentFilter.filterFeedItems(bloc.state.items, showAi: _showAi).length;

  void _recordFeedItemOpened() {
    _chipTtfoMs ??= _chipDwell.elapsedMs;
    _chipItemsOpened++;
  }

  void _flushChipDwell(HomeFeedChip chip) {
    if (!_chipDwell.tracker.isActive) return;
    final int durationMs = _chipDwell.finish();
    final int itemsOpened = _chipItemsOpened;
    final int? ttfoMs = _chipTtfoMs;
    _chipItemsOpened = 0;
    _chipTtfoMs = null;
    if (durationMs <= 0 && itemsOpened == 0) return;
    unawaited(
      analytics.track(
        FeedChipDwellEvent(chip: chip, durationMs: durationMs, itemsOpened: itemsOpened, timeToFirstOpenMs: ttfoMs),
      ),
    );
  }

  /// Shows the new tab at once, where the user left it. With motion on, a picture of the old content slides away from
  /// the new tab and fades out over the new content, which slides in from the new tab's side and fades in.
  void _switchTab(HomeFeedChip to) {
    if (to != _shownChip) {
      _flushChipDwell(_shownChip);
      if (_isChipVisible && _chipDwell.isResumed) {
        _chipDwell.start();
      }
    }
    final double direction = to.index >= _shownChip.index ? 1 : -1;
    _outgoing?.image.dispose();
    _outgoing = null;
    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      _tabSwitch.value = 1;
      _showChip(to);
      return;
    }
    final RenderObject? content = _contentKey.currentContext?.findRenderObject();
    final RenderObject? stack = _contentStackKey.currentContext?.findRenderObject();
    if (content is _RenderSliverSnapshot && stack is RenderBox) {
      _outgoing = content.capture(stack, View.of(context).devicePixelRatio);
    }
    _tabDirection = Directionality.of(context) == TextDirection.rtl ? -direction : direction;
    _showChip(to);
    _tabSwitch.forward(from: 0);
  }

  void _onTabSwitchStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _outgoing == null || !mounted) return;
    setState(() {
      _outgoing!.image.dispose();
      _outgoing = null;
    });
  }

  void _onPointerDown(PointerDownEvent _) {
    _pointersDown++;
    _carouselHeld.value = true;
  }

  void _onPointerUp(PointerEvent _) {
    _pointersDown = math.max(0, _pointersDown - 1);
    if (_pointersDown != 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pointersDown == 0) _carouselHeld.value = false;
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Holds the carousel for one frame, which restarts its countdown.
  void _restartCarouselCountdown() {
    if (_carouselHeld.value) return;
    _carouselHeld.value = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pointersDown == 0) _carouselHeld.value = false;
    });
  }

  void _syncUserOffsets() {
    final String userId = app_state.prismUser.id;
    if (userId == _lastUserId) return;
    _lastUserId = userId;
    _tabOffsets.clear();
  }

  void _showChip(HomeFeedChip chip) {
    _syncUserOffsets();
    if (_showsSignIn(chip)) _tabOffsets.remove(chip);
    if (_scrollController.hasClients && _scrollController.position.hasContentDimensions) {
      final ScrollPosition position = _scrollController.position;
      if (!_showsSignIn(_shownChip)) {
        _tabOffsets[_shownChip] = position.pixels.clamp(position.minScrollExtent, position.maxScrollExtent);
      }
      final double offset = _showsSignIn(chip) ? 0 : (_tabOffsets[chip] ?? 0);
      if (offset > 0 || position.pixels != 0 || position.isScrollingNotifier.value) {
        _restoreOffset(position, offset);
      }
    }
    setState(() => _shownChip = chip);
  }

  /// Moves to [offset] in the content that the next layout shows. A jump would measure it against the old tab.
  void _restoreOffset(ScrollPosition position, double offset) {
    if (position is _FeedScrollPosition) {
      position.restoreTo(offset);
    } else {
      position
        ..jumpTo(position.pixels)
        ..correctPixels(offset);
    }
    final RenderObject? header = _headerKey.currentContext?.findRenderObject();
    if (header is _RenderSliverHeaderReveal) header.revealOnNextLayout();
    final int generation = ++_restoreGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _restoreGeneration || !_scrollController.hasClients) return;
      _notifyingRestore = true;
      try {
        // Not an update: the bottom bar would take the new offset for a scroll down and hide.
        _scrollController.position
          ..didStartScroll()
          ..didEndScroll();
      } finally {
        _notifyingRestore = false;
      }
    });
  }

  bool _showsSignIn(HomeFeedChip chip) => chip == HomeFeedChip.following && !app_state.prismUser.loggedIn;

  static bool _isOnlyStarters(List<FeedItemEntity> rawItems, List<FeedItemEntity> visibleItems) =>
      visibleItems.isEmpty && rawItems.isNotEmpty && rawItems.every(BundledWallpapers.isStarter);

  void _maybeFetchMore(ScrollMetrics metrics) {
    if (metrics.maxScrollExtent <= 0 || !isNearFeedEnd(metrics)) {
      return;
    }
    final HomeFeedChip chip = _shownChip;
    if (chip == HomeFeedChip.forYou) {
      final state = _bloc.state;
      if (!state.isFetchingMore &&
          state.hasMore &&
          state.status != LoadStatus.loading &&
          state.actionStatus != ActionStatus.failure &&
          !_isOnlyStarters(state.items, _memoVisibleItems)) {
        _bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
      }
      return;
    }
    if (chip == HomeFeedChip.trending || _showsSignIn(chip)) {
      return;
    }
    final PagedFeedBloc bloc = _chipBloc(chip)!;
    final PagedFeedState state = bloc.state;
    if (!state.isFetchingMore &&
        state.hasMore &&
        state.status != LoadStatus.loading &&
        state.actionStatus != ActionStatus.failure) {
      bloc.add(const PagedFeedEvent.fetchMoreRequested());
    }
  }

  /// Reloads the shown list and completes when the new items arrive, so the pull-to-refresh spinner lasts as long as
  /// the load.
  Future<void> _refresh({bool fromPull = false}) async {
    final int refreshVersion = ++_refreshVersion;
    final WallpaperImpressionSession impressions = _impressions;
    final HomeFeedChip chip = _bloc.state.chip;
    _scrollMilestones[chip]!.reset();
    if (fromPull) {
      unawaited(
        analytics.track(
          FeedPullRefreshEvent(
            surface: _surfaceForChip(chip),
            chip: chip,
            sourceContext: 'home_chip_${chip.name}_refresh',
          ),
        ),
      );
    }
    if (chip == HomeFeedChip.trending) {
      final Future<TrendingState> settled = _trending.stream.firstWhere((s) => s.status != LoadStatus.loading);
      _trending.add(const TrendingEvent.refreshRequested());
      final TrendingState result = await settled.timeout(const Duration(seconds: 30), onTimeout: () => _trending.state);
      if (mounted &&
          refreshVersion == _refreshVersion &&
          identical(impressions, _impressions) &&
          _bloc.state.chip == chip &&
          result.status == LoadStatus.success) {
        setState(() => _impressions = WallpaperImpressionSession());
      }
      return;
    }
    if (chip != HomeFeedChip.forYou) {
      if (_showsSignIn(chip)) {
        return;
      }
      final PagedFeedBloc bloc = _chipBloc(chip)!;
      final Future<PagedFeedState> settled = bloc.stream.firstWhere((s) => s.status != LoadStatus.loading);
      bloc.add(const PagedFeedEvent.refreshRequested());
      final PagedFeedState result = await settled.timeout(const Duration(seconds: 30), onTimeout: () => bloc.state);
      if (mounted &&
          refreshVersion == _refreshVersion &&
          identical(impressions, _impressions) &&
          _bloc.state.chip == chip &&
          result.status == LoadStatus.success &&
          result.actionStatus == ActionStatus.success) {
        setState(() => _impressions = WallpaperImpressionSession());
      }
      return;
    }
    final Future<PersonalizedFeedState> settled = _bloc.stream.firstWhere((s) => s.status != LoadStatus.loading);
    _bloc.add(const PersonalizedFeedEvent.refreshRequested());
    // The trending list holds the boosted walls of the carousel.
    _trending.add(const TrendingEvent.started());
    final Future<bool> moodsRefreshed = _loadHomeMoods();
    unawaited(
      moodsRefreshed.then((loaded) {
        if (loaded) _reloadMoodRows();
      }),
    );
    final PersonalizedFeedState result = await settled.timeout(
      const Duration(seconds: 30),
      onTimeout: () => _bloc.state,
    );
    if (mounted &&
        refreshVersion == _refreshVersion &&
        identical(impressions, _impressions) &&
        _bloc.state.chip == chip) {
      if (result.refreshFailed) {
        toasts.error(context.l10n.wallpaperFeedRefreshError);
      } else if (result.status == LoadStatus.success && !result.isRefreshing) {
        setState(() => _impressions = WallpaperImpressionSession());
      }
    }
  }

  void _lessLikeThis(FeedItemEntity item) {
    final int index = _bloc.state.items.indexOf(item);
    _bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(item));
    toasts.success(
      context.l10n.wallpaperGotItFewerLikeThis,
      action: (
        label: context.l10n.wallpaperFewerLikeThisUndo,
        onPressed: () => _bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(item, index: index)),
      ),
    );
  }

  /// Starts loading the images of a new page below the first screen, so they are ready when the user scrolls to them.
  void _prefetchNewTiles(BuildContext context, PersonalizedFeedState state, int tileMemCacheHeight) {
    final bool firstBatch = _knownItemIds.isEmpty;
    final List<FeedItemEntity> added = state.items.where((item) => _knownItemIds.add(item.id)).toList();
    // The first page is on screen already up to the first screen of tiles. Later pages append below it.
    prefetchTileImages(
      context,
      added,
      memCacheHeight: tileMemCacheHeight,
      skip: firstBatch ? visibleTileCount(context, PrismWallGrid.columns(context)) : 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final MediaQueryData media = MediaQuery.of(context);
        if (media.size.isEmpty &&
            (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight || constraints.biggest.isEmpty)) {
          return const SizedBox.shrink();
        }
        return MediaQuery(
          data: media.size.isEmpty ? media.copyWith(size: constraints.biggest) : media,
          child: Builder(builder: _buildFeed),
        );
      },
    );
  }

  Widget _buildFeed(BuildContext context) {
    _syncUserOffsets();
    final int crossAxisCount = PrismWallGrid.columns(context);
    if (_lastCrossAxisCount != null && _lastCrossAxisCount != crossAxisCount) {
      final double ratio = _lastCrossAxisCount! / crossAxisCount;
      final double factor = ratio * ratio;
      _tabOffsets.updateAll((_, double offset) => offset * factor);
    }
    _lastCrossAxisCount = crossAxisCount;
    final int tileMemCacheHeight = gridTileDecodeHeight(context, crossAxisCount: crossAxisCount);
    final ColorScheme cs = Theme.of(context).colorScheme;
    return BlocProvider.value(
      value: _bloc,
      child: MultiBlocListener(
        listeners: [
          // The fresh page replaced the cached one with a different first wallpaper: start at the top.
          BlocListener<PersonalizedFeedBloc, PersonalizedFeedState>(
            listenWhen: (prev, curr) =>
                prev.isRefreshing && !curr.isRefreshing && prev.items.firstOrNull?.id != curr.items.firstOrNull?.id,
            listener: (context, state) {
              _scrollMilestones[HomeFeedChip.forYou]!.reset();
              if (_shownChip != HomeFeedChip.forYou) {
                _tabOffsets.remove(HomeFeedChip.forYou);
              } else if (_scrollController.hasClients && _scrollController.offset > 0) {
                _scrollController.jumpTo(0);
              }
            },
          ),
          BlocListener<PersonalizedFeedBloc, PersonalizedFeedState>(
            listenWhen: (prev, curr) => prev.chip != curr.chip,
            listener: (context, state) {
              if (_tabs.index != state.chip.index) {
                if (context.reduceMotion) {
                  _tabs.index = state.chip.index;
                } else {
                  _tabs.animateTo(state.chip.index, duration: PrismDurations.fast, curve: PrismCurves.move);
                }
              }
              _restartCarouselCountdown();
              if (!_showsSignIn(state.chip)) _chipBloc(state.chip);
              _switchTab(state.chip);
              // The quest is daily and the screen outlives a day, so every visit reports it.
              if (state.chip == HomeFeedChip.trending) {
                CoinsService.instance.reportQuestEvent(QuestEvent.viewTrending);
              }
            },
          ),
          BlocListener<PersonalizedFeedBloc, PersonalizedFeedState>(
            listenWhen: (prev, curr) => !identical(prev.items, curr.items),
            listener: (context, state) => _prefetchNewTiles(context, state, tileMemCacheHeight),
          ),
        ],
        child: BlocBuilder<PersonalizedFeedBloc, PersonalizedFeedState>(
          buildWhen: (prev, curr) =>
              prev.status != curr.status ||
              !identical(prev.items, curr.items) ||
              prev.actionStatus != curr.actionStatus ||
              prev.isFetchingMore != curr.isFetchingMore ||
              prev.hasMore != curr.hasMore ||
              prev.chip != curr.chip ||
              prev.isRefreshing != curr.isRefreshing ||
              prev.liveDrop != curr.liveDrop,
          builder: (context, state) {
            // The scroll view starts under the status bar, so the floating header slides in right below the strip and
            // never under it.
            return Listener(
              onPointerDown: _onPointerDown,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerUp,
              child: Column(
                children: <Widget>[
                  ColoredBox(
                    color: cs.surface,
                    child: SizedBox(width: double.infinity, height: MediaQuery.paddingOf(context).top),
                  ),
                  Expanded(
                    child: Stack(
                      key: _contentStackKey,
                      fit: StackFit.expand,
                      children: <Widget>[
                        PrismRefresh(
                          edgeOffset: PrismTopAppBar.height + HomeFeedTabBar.height,
                          onRefresh: () => _refresh(fromPull: true),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notification) {
                              if (notification.depth == 0) {
                                final HomeFeedChip activeChip = _shownChip;
                                if (!_notifyingRestore) {
                                  _scrollMilestones[activeChip]!.onScroll(
                                    metrics: notification.metrics,
                                    itemCount: _visibleItemCountForChip(activeChip),
                                    onMilestoneReached: (depth, {required int itemCount}) async {
                                      await analytics.track(
                                        ScrollMilestoneReachedEvent(
                                          surface: _surfaceForChip(activeChip),
                                          listName: _listNameForChip(activeChip),
                                          depth: depth,
                                          sourceContext: 'home_chip_${activeChip.name}_scroll',
                                          itemCount: itemCount,
                                        ),
                                      );
                                    },
                                  );
                                }
                                if (notification is! ScrollStartNotification) _maybeFetchMore(notification.metrics);
                              }
                              return false;
                            },
                            child: WallpaperImpressionScope(
                              session: _impressions,
                              child: PinchDensity(
                                store: _layout,
                                controller: _scrollController,
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: LowDataMode.enabled,
                                  builder: (context, _, _) => CustomScrollView(
                                    controller: _scrollController,
                                    scrollCacheExtent: gridScrollCacheExtent(),
                                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                                    slivers: [
                                      _SliverHeaderReveal(
                                        key: _headerKey,
                                        sliver: SliverAppBar(
                                          primary: false,
                                          floating: true,
                                          snap: true,
                                          automaticallyImplyLeading: false,
                                          centerTitle: false,
                                          toolbarHeight: PrismTopAppBar.height,
                                          titleSpacing: 0,
                                          backgroundColor: cs.surface,
                                          surfaceTintColor: Colors.transparent,
                                          elevation: 0,
                                          scrolledUnderElevation: 0,
                                          title: const PrismTopAppBar(),
                                          bottom: HomeFeedTabBar(
                                            controller: _tabs,
                                            selected: state.chip,
                                            onSelected: (chip) {
                                              setState(() => _impressions = WallpaperImpressionSession());
                                              _bloc.add(PersonalizedFeedEvent.chipSelected(chip));
                                            },
                                            onTuneTap: widget.onTuneTap,
                                            isRefreshing: state.isRefreshing,
                                          ),
                                        ),
                                      ),
                                      AnimatedBuilder(
                                        animation: _tabSwitchCurve,
                                        builder: (context, sliver) => _SliverShift(
                                          dx: _tabShift * _tabDirection * (1 - _tabSwitchCurve.value),
                                          sliver: sliver!,
                                        ),
                                        child: SliverFadeTransition(
                                          opacity: _incomingFade,
                                          sliver: _SliverSnapshot(
                                            key: _contentKey,
                                            sliver: SliverMainAxisGroup(
                                              slivers: _contentSlivers(
                                                context,
                                                state,
                                                _shownChip,
                                                crossAxisCount,
                                                tileMemCacheHeight,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.bottomBarClearance)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_outgoing case final _ContentSnapshot outgoing) _outgoingContent(outgoing),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The picture of the old tab's content, where it was, under the header. It slides away from the new tab and fades.
  Widget _outgoingContent(_ContentSnapshot outgoing) {
    const double header = PrismTopAppBar.height + HomeFeedTabBar.height;
    return Positioned.fill(
      top: header,
      child: IgnorePointer(
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _tabSwitchCurve,
            builder: (context, image) => Stack(
              children: <Widget>[
                Positioned(
                  left: outgoing.offset.dx,
                  top: outgoing.offset.dy - header,
                  width: outgoing.size.width,
                  height: outgoing.size.height,
                  child: Transform.translate(
                    key: const ValueKey<String>('home-tab-outgoing'),
                    offset: Offset(-_tabShift * _tabDirection * _tabSwitchCurve.value, 0),
                    child: Opacity(opacity: 1 - _outgoingFade.value, child: image),
                  ),
                ),
              ],
            ),
            child: RawImage(
              image: outgoing.image,
              width: outgoing.size.width,
              height: outgoing.size.height,
              scale: outgoing.pixelRatio,
              fit: BoxFit.fill,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _contentSlivers(
    BuildContext context,
    PersonalizedFeedState state,
    HomeFeedChip chip,
    int crossAxisCount,
    int tileMemCacheHeight,
  ) {
    switch (chip) {
      case HomeFeedChip.forYou:
        return <Widget>[
          BlocBuilder<MoodsCubit, List<MoodList>>(
            bloc: _moods,
            builder: (context, moods) => BlocSelector<TrendingBloc, TrendingState, List<PrismWallpaper>>(
              bloc: _trending,
              selector: (trending) => trending.walls,
              builder: (context, weekWalls) => _forYouSliver(
                context,
                state,
                weekWalls,
                _moodsReady ? moods : const <MoodList>[],
                crossAxisCount,
                tileMemCacheHeight,
              ),
            ),
          ),
        ];
      case HomeFeedChip.latest:
        return <Widget>[
          PagedChipSliver(
            bloc: _chipBloc(HomeFeedChip.latest)!,
            showAi: _showAi,
            failureTitle: context.l10n.wallpaperFeedLatestLoadError,
            emptyTitle: context.l10n.accountNoWallpapersYet,
            emptyBody: context.l10n.wallpaperFeedPullToRefresh,
            crossAxisCount: crossAxisCount,
            tileMemCacheHeight: tileMemCacheHeight,
            onTileOpened: _recordFeedItemOpened,
            chip: HomeFeedChip.latest,
          ),
        ];
      case HomeFeedChip.following:
        if (_showsSignIn(HomeFeedChip.following)) {
          return <Widget>[
            SliverToBoxAdapter(
              child: SignInPrompt(
                feature: context.l10n.accountFollowing,
                onSignInTapped: () => unawaited(
                  analytics.track(
                    const FeedEmptyCtaTappedEvent(
                      surface: AnalyticsSurfaceValue.homeFollowingGrid,
                      cta: 'guest_sign_in',
                      chip: HomeFeedChip.following,
                    ),
                  ),
                ),
              ),
            ),
          ];
        }
        return <Widget>[
          PagedChipSliver(
            bloc: _chipBloc(HomeFeedChip.following)!,
            showAi: _showAi,
            failureTitle: context.l10n.wallpaperFeedFollowingLoadError,
            emptyTitle: context.l10n.wallpaperFeedFollowingEmptyTitle,
            emptyActionLabel: context.l10n.accountFindCreators,
            onEmptyAction: () {
              unawaited(
                analytics.track(
                  const FeedEmptyCtaTappedEvent(
                    surface: AnalyticsSurfaceValue.homeFollowingGrid,
                    cta: 'find_creators',
                    chip: HomeFeedChip.following,
                  ),
                ),
              );
              unawaited(context.router.push(const UserSearchRoute()));
            },
            crossAxisCount: crossAxisCount,
            tileMemCacheHeight: tileMemCacheHeight,
            onTileOpened: _recordFeedItemOpened,
            chip: HomeFeedChip.following,
          ),
        ];
      case HomeFeedChip.trending:
        return <Widget>[
          TrendingChipSliver(
            bloc: _trending,
            crossAxisCount: crossAxisCount,
            tileMemCacheHeight: tileMemCacheHeight,
            showAi: _showAi,
            onTileOpened: _recordFeedItemOpened,
          ),
        ];
      case HomeFeedChip.popular:
        return <Widget>[
          PagedChipSliver(
            bloc: _chipBloc(HomeFeedChip.popular)!,
            showAi: _showAi,
            failureTitle: context.l10n.wallpaperFeedPopularLoadError,
            emptyTitle: context.l10n.wallpaperFeedPopularEmptyTitle,
            emptyBody: context.l10n.wallpaperFeedPullToRefresh,
            crossAxisCount: crossAxisCount,
            tileMemCacheHeight: tileMemCacheHeight,
            onTileOpened: _recordFeedItemOpened,
            chip: HomeFeedChip.popular,
          ),
        ];
    }
  }

  void _updateForYouSlices(List<FeedItemEntity> rawItems, List<PrismWallpaper> weekWalls, bool showAi, DateTime now) {
    final bool sameInputs =
        identical(rawItems, _memoRawItems) &&
        identical(weekWalls, _memoWeekWalls) &&
        showAi == _memoShowAi &&
        (_memoNextBoostExpiry == null || now.isBefore(_memoNextBoostExpiry!));
    if (sameInputs) return;

    final List<FeedItemEntity> filteredItems = AiContentFilter.filterFeedItems(rawItems, showAi: showAi);
    DateTime? nextExpiry;
    final List<PrismWallpaper> boostedWalls = <PrismWallpaper>[];
    for (final PrismWallpaper wall in weekWalls) {
      final DateTime? until = wall.boostedUntil;
      if (until != null && until.isAfter(now)) {
        if (nextExpiry == null || until.isBefore(nextExpiry)) nextExpiry = until;
        if (showAi || !AiContentFilter.isAi(wall)) boostedWalls.add(wall);
      }
    }
    final List<PrismWallpaper> frozenBoosted = List<PrismWallpaper>.unmodifiable(boostedWalls);
    final Set<String> boostedIds = <String>{for (final PrismWallpaper wall in frozenBoosted) wall.id};
    final List<PrismFeedItem> previewWalls = filteredItems
        .whereType<PrismFeedItem>()
        .where((item) => !boostedIds.contains(item.id))
        .take(_carouselPreviewCount)
        .toList(growable: false);
    final Set<String> shownInCarousel = <String>{...boostedIds, for (final PrismFeedItem item in previewWalls) item.id};
    final List<FeedItemEntity> visibleItems = filteredItems
        .where((item) => item is! PrismFeedItem || !shownInCarousel.contains(item.id))
        .toList(growable: false);

    _memoRawItems = rawItems;
    _memoWeekWalls = weekWalls;
    _memoShowAi = showAi;
    _memoNextBoostExpiry = nextExpiry;
    _memoFilteredItems = filteredItems;
    _memoBoostedWalls = frozenBoosted;
    _memoPreviewWalls = previewWalls;
    _memoVisibleItems = visibleItems;
  }

  /// Canonical keys of the For you walls on screen, or above the fold, so the fresh page appends below them without
  /// moving anything visible or keeping the off-screen cache extent.
  Set<String> _onScreenKeys() {
    if (!mounted || _shownChip != HomeFeedChip.forYou) return const <String>{};
    final BuildContext? content = _contentKey.currentContext;
    final RenderObject? stack = _contentStackKey.currentContext?.findRenderObject();
    if (content == null || stack is! RenderBox || !stack.attached || !stack.hasSize) return const <String>{};
    // Half a pixel less: the row right below the screen starts at this edge, give or take a rounding error.
    final double viewportBottom = stack.localToGlobal(Offset(0, stack.size.height)).dy - 0.5;
    int lastVisibleGridIndex = -1;
    bool carouselShown = false;
    void visit(Element element) {
      final Widget widget = element.widget;
      if (widget is FeedWallTile) {
        final RenderObject? box = element.findRenderObject();
        if (box is RenderBox &&
            box.attached &&
            box.hasSize &&
            !box.size.isEmpty &&
            box.localToGlobal(Offset.zero).dy < viewportBottom &&
            widget.index > lastVisibleGridIndex) {
          lastVisibleGridIndex = widget.index;
        }
        return;
      }
      if (widget is FeedCarousel) {
        final RenderObject? box = element.findRenderObject();
        if (box is RenderBox &&
            box.attached &&
            box.hasSize &&
            !box.size.isEmpty &&
            box.localToGlobal(Offset.zero).dy < viewportBottom) {
          carouselShown = true;
        }
        return;
      }
      if (widget is MoodRow ||
          widget is MoodChipRow ||
          widget is FollowingTopicsRow ||
          widget is EditorsChoiceRow ||
          widget is CreatorsSection ||
          widget is _PickUpRowSlot) {
        return;
      }
      element.visitChildren(visit);
    }

    content.visitChildElements(visit);
    if (!carouselShown && lastVisibleGridIndex < 0) return const <String>{};
    final Set<String> boostedIds = <String>{for (final PrismWallpaper wall in _memoBoostedWalls) wall.id};
    return <String>{
      for (final PrismFeedItem item in _memoPreviewWalls) item.canonicalKey,
      for (final FeedItemEntity item in _memoFilteredItems)
        if (item is PrismFeedItem && boostedIds.contains(item.id)) item.canonicalKey,
      for (int i = 0; i <= lastVisibleGridIndex && i < _memoVisibleItems.length; i++) _memoVisibleItems[i].canonicalKey,
    };
  }

  /// The For you tab: the carousel, then the grid. Active boosted walls follow the Wall of the Day in the carousel and
  /// are left out of the grid, so a wall shows once.
  Widget _forYouSliver(
    BuildContext context,
    PersonalizedFeedState state,
    List<PrismWallpaper> weekWalls,
    List<MoodList> moods,
    int crossAxisCount,
    int tileMemCacheHeight,
  ) {
    _updateForYouSlices(state.items, weekWalls, _showAi, DateTime.now());
    final PersonalizedFeedState visibleState = identical(_memoFilteredItems, state.items)
        ? state
        : state.copyWith(items: _memoFilteredItems);
    final List<PrismWallpaper> boostedWalls = _memoBoostedWalls;
    final List<PrismFeedItem> previewWalls = _memoPreviewWalls;
    final List<FeedItemEntity> visibleItems = _memoVisibleItems;
    final bool onlyStarters = _isOnlyStarters(state.items, visibleItems);
    final bool loadingFirstPage =
        state.items.isEmpty && (state.status == LoadStatus.initial || state.status == LoadStatus.loading);
    if (visibleItems.isNotEmpty) PerformanceProbe.markOnce('home.grid_first_paint');
    return SliverMainAxisGroup(
      slivers: <Widget>[
        if (!loadingFirstPage && First48hRitualConfig.enabled) const SliverToBoxAdapter(child: RitualHomeStrip()),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: PrismFeedLayout.gridSpacing),
          sliver: SliverToBoxAdapter(
            child: loadingFirstPage
                ? const _CarouselSkeleton()
                : ValueListenableBuilder<bool>(
                    valueListenable: _carouselHeld,
                    // FeedCarousel turns pages only while its tickers run. A drag needs no ticker, and its snap starts
                    // after the finger lifts, so a swipe on the carousel still works.
                    builder: (context, held, carousel) => TickerMode(enabled: !held, child: carousel!),
                    child: FeedCarousel(
                      boostedWalls: boostedWalls,
                      liveDrop: state.liveDrop,
                      previewWalls: previewWalls,
                      onWallShown: (wall) => _bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[wall.canonicalKey])),
                      onItemOpened: _recordFeedItemOpened,
                    ),
                  ),
          ),
        ),
        if (!loadingFirstPage)
          SliverToBoxAdapter(
            // The challenge chip leads the mood row. With no open challenge and no moods the row stays out.
            child: BlocBuilder<WeeklyChallengesCubit, WeeklyChallengesState>(
              bloc: _challenge,
              builder: (context, challenge) => MoodChipRow(
                moods: moods,
                leading: challenge.current == null
                    ? null
                    : WeeklyChallengeCard(key: ValueKey('challenge-$_moodRowsRevision'), cubit: _challenge),
              ),
            ),
          ),
        if (!loadingFirstPage) const SliverToBoxAdapter(child: FollowingTopicsRow()),
        ..._forYouGridSlivers(
          context,
          visibleState,
          visibleItems,
          moods,
          crossAxisCount,
          tileMemCacheHeight,
          onlyStarters: onlyStarters,
        ),
      ],
    );
  }

  List<Widget> _forYouGridSlivers(
    BuildContext context,
    PersonalizedFeedState state,
    List<FeedItemEntity> visibleItems,
    List<MoodList> moods,
    int crossAxisCount,
    int tileMemCacheHeight, {
    required bool onlyStarters,
  }) {
    // On a first start with no connection, the bundled starters are the whole feed. The carousel shows them, so the grid
    // has nothing and must say what happens.
    if (state.items.isEmpty || onlyStarters) {
      if (state.status == LoadStatus.initial ||
          state.status == LoadStatus.loading ||
          (onlyStarters && (state.isRefreshing || state.isFetchingMore))) {
        return const <Widget>[SliverToBoxAdapter(child: LoadingCards(useFeedLayout: true))];
      }
      if (state.status == LoadStatus.failure || onlyStarters) {
        return <Widget>[
          SliverToBoxAdapter(
            child: GlintState(
              kind: GlintStateKind.error,
              // Small, so the button stays clear of the bottom bar on a small phone.
              glintSize: 64,
              title: context.l10n.wallpaperFeedLoadError,
              body: context.l10n.wallpaperCheckConnection,
              actionLabel: context.l10n.wallpaperTryAgain,
              onAction: () {
                unawaited(
                  analytics.track(
                    const FeedEmptyCtaTappedEvent(
                      surface: AnalyticsSurfaceValue.homeWallpaperGrid,
                      cta: 'retry',
                      chip: HomeFeedChip.forYou,
                    ),
                  ),
                );
                unawaited(_refresh());
              },
            ),
          ),
        ];
      }
    }
    final List<MoodList> rowMoods = rowMoodsFor(moods, DateTime.now());
    final List<(int start, int end, MoodList? rowAfter)> chunks = forYouChunks(
      visibleItems.length,
      crossAxisCount,
      rowMoods,
    );
    Widget grid(int start, int end) {
      final gridItems = start == 0 && end == visibleItems.length ? null : visibleItems.sublist(start, end);
      return SliverPadding(
        padding: PrismFeedLayout.gridPadding,
        sliver: SliverGrid(
          gridDelegate: PrismWallGrid.delegate(
            context,
            footerHeight: favouriteFooterHeight,
            columns: crossAxisCount,
            spacing: PrismFeedLayout.gridSpacing,
          ),
          delegate: SliverChildBuilderDelegate((context, index) {
            final FeedItemEntity item = visibleItems[start + index];
            return KeyedSubtree(
              key: ValueKey<String>(item.id),
              child: FeedWallTile(
                item: item,
                index: start + index,
                crossAxisCount: crossAxisCount,
                memCacheHeight: tileMemCacheHeight,
                onShowLessLikeThis: () => _lessLikeThis(item),
                onVisible: () => _bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[item.canonicalKey])),
                onOpened: _recordFeedItemOpened,
                feed: visibleItems,
                gridItems: gridItems,
              ),
            );
          }, childCount: end - start),
        ),
      );
    }

    // The pick-up row sits after the second grid row, so the feed still starts on the first screen.
    // Driven by its own ListenableBuilder so tapping a wallpaper never rebuilds the entire Home feed.
    final Listenable? historyListenable = _historyListenable;
    final int? pickUpAt = historyListenable == null || visibleItems.isEmpty
        ? null
        : math.min(_pickUpGridRows * crossAxisCount, chunks.first.$2);
    // Leave two wallpaper rows after the second mood row and content after the ad.
    final int? adAt = forYouAdIndex(visibleItems.length, crossAxisCount);
    List<Widget> gridWithAd(int start, int end) => <Widget>[
      if (adAt != null && start < adAt && adAt < end) ...<Widget>[
        grid(start, adAt),
        const DeferredAdSliver(child: ExperimentalInlineAd(format: AdExperimentFormat.native, active: true)),
        grid(adAt, end),
      ] else
        grid(start, end),
    ];
    // The creators row sits four wallpaper rows into the second chunk. With one chunk it goes after the whole chunk.
    final int creatorsAt = chunks.length > 1
        ? math.min(chunks[1].$1 + 4 * crossAxisCount, chunks[1].$2)
        : chunks.first.$2;
    final int? editorsChoiceAt = visibleItems.isEmpty
        ? null
        : math.min(_editorsChoiceGridRows * crossAxisCount, visibleItems.length);
    // Rows inside the grid, in tile order. A row at the end of a chunk sits before that chunk's mood row.
    final List<(int at, Widget row)> gridRows = <(int at, Widget row)>[
      if (pickUpAt != null)
        (
          pickUpAt,
          SliverToBoxAdapter(
            child: _PickUpRowSlot(
              sessionStart: _sessionStart,
              hasTilesAfter: pickUpAt < chunks.first.$2,
              listenable: historyListenable!,
              onItemOpened: _recordFeedItemOpened,
            ),
          ),
        ),
      if (editorsChoiceAt != null)
        (
          editorsChoiceAt,
          SliverToBoxAdapter(
            child: EditorsChoiceRow(
              key: ValueKey<String>('editors-choice-$_moodRowsRevision'),
              onItemOpened: _recordFeedItemOpened,
            ),
          ),
        ),
      (
        creatorsAt,
        SliverToBoxAdapter(
          child: CreatorsSection(source: 'home', refreshRevision: _moodRowsRevision),
        ),
      ),
    ];
    List<Widget> chunkWithRows(int start, int end) {
      final List<Widget> slivers = <Widget>[];
      int cursor = start;
      for (final (int at, Widget row) in gridRows) {
        if (at < start || at > end || (at == start && start > 0)) continue;
        if (cursor < at) slivers.addAll(gridWithAd(cursor, at));
        slivers.add(row);
        cursor = at;
      }
      if (cursor < end) slivers.addAll(gridWithAd(cursor, end));
      return slivers;
    }

    return <Widget>[
      for (int i = 0; i < chunks.length; i++) ...<Widget>[
        ...chunkWithRows(chunks[i].$1, chunks[i].$2),
        if (chunks[i].$3 case final MoodList rowAfter)
          SliverToBoxAdapter(
            child: MoodRow(
              key: ValueKey<String>('mood-row-${rowAfter.mood.id}-$_moodRowsRevision'),
              list: rowAfter,
              slot: i,
              onItemOpened: _recordFeedItemOpened,
            ),
          ),
      ],
      SliverToBoxAdapter(child: _bottomState(context, state, crossAxisCount)),
    ];
  }

  Widget _bottomState(BuildContext context, PersonalizedFeedState state, int columns) {
    if (state.items.isEmpty) {
      // The repository drops AI walls before the page gets here, so the setting is the only sign of them.
      if (!_showAi) return const AiHiddenFeedState(chip: HomeFeedChip.forYou);
      return GlintState(
        kind: GlintStateKind.empty,
        title: context.l10n.wallpaperFeedEmptyTitle,
        body: context.l10n.wallpaperFeedEmptyBody,
        actionLabel: widget.onTuneTap == null ? null : context.l10n.wallpaperFeedTuneTitle,
        onAction: widget.onTuneTap == null
            ? null
            : () {
                unawaited(
                  analytics.track(
                    const FeedEmptyCtaTappedEvent(
                      surface: AnalyticsSurfaceValue.homeWallpaperGrid,
                      cta: 'tune_feed',
                      chip: HomeFeedChip.forYou,
                    ),
                  ),
                );
                widget.onTuneTap!.call();
              },
      );
    }

    if (state.actionStatus == ActionStatus.failure && !state.isFetchingMore) {
      return Padding(
        padding: const EdgeInsets.all(PrismSpace.md),
        child: Center(
          child: PrismButton(
            label: context.l10n.wallpaperFeedLoadMoreError,
            variant: PrismButtonVariant.ghost,
            size: PrismButtonSize.compact,
            onPressed: () {
              unawaited(
                analytics.track(
                  const FeedEmptyCtaTappedEvent(
                    surface: AnalyticsSurfaceValue.homeWallpaperGrid,
                    cta: 'load_more_retry',
                    chip: HomeFeedChip.forYou,
                  ),
                ),
              );
              context.read<PersonalizedFeedBloc>().add(const PersonalizedFeedEvent.fetchMoreRequested());
            },
          ),
        ),
      );
    }

    if (state.isFetchingMore) {
      return FeedLoadingMore(columns: columns);
    }

    if (state.hasMore) {
      return const SizedBox(height: PrismFeedLayout.endOfPageSpacerHeight);
    }

    return GlintState(
      kind: GlintStateKind.nothingNew,
      glintSize: 64,
      title: context.l10n.wallpaperFeedCaughtUpTitle,
      body: context.l10n.wallpaperFeedCaughtUpBody,
      padding: EdgeInsets.fromLTRB(PrismSpace.xl, PrismSpace.xl, PrismSpace.xl, 0),
    );
  }
}

/// Isolates "Pick up where you left off" from the outer feed so history updates never rebuild the Home grid.
class _PickUpRowSlot extends StatelessWidget {
  const _PickUpRowSlot({
    required this.sessionStart,
    required this.hasTilesAfter,
    required this.listenable,
    this.onItemOpened,
  });

  final DateTime sessionStart;
  final bool hasTilesAfter;
  final Listenable listenable;
  final VoidCallback? onItemOpened;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final List<HistoryWall> pickUp = pickUpWallsForSession(now: sessionStart);
        if (pickUp.isEmpty) {
          return hasTilesAfter ? const SizedBox(height: PrismFeedLayout.gridSpacing) : const SizedBox.shrink();
        }
        return PickUpRow(walls: pickUp, onItemOpened: onItemOpened);
      },
    );
  }
}

/// A block where the carousel will be, so the page does not jump when the first walls arrive.
class _CarouselSkeleton extends StatelessWidget {
  const _CarouselSkeleton();

  @override
  Widget build(BuildContext context) {
    return PrismSkeleton(
      child: Padding(
        padding: PrismFeedLayout.gridPadding,
        child: PrismBone(height: feedCarouselCardHeight(context), radius: PrismRadius.lg),
      ),
    );
  }
}

/// Paints its sliver [dy] lower, so new content can rise into place. Layout does not move.
class _SliverShift extends SingleChildRenderObjectWidget {
  const _SliverShift({required this.dx, required Widget sliver}) : super(child: sliver);

  final double dx;

  @override
  _RenderSliverShift createRenderObject(BuildContext context) => _RenderSliverShift(dx);

  @override
  void updateRenderObject(BuildContext context, _RenderSliverShift renderObject) => renderObject.dx = dx;
}

/// Moves its sliver sideways by [dx] for paint and hit tests. Layout does not change.
class _RenderSliverShift extends RenderProxySliver {
  _RenderSliverShift(this._dx);

  double _dx;
  double get dx => _dx;

  set dx(double value) {
    if (value == _dx) return;
    _dx = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) => super.paint(context, offset.translate(_dx, 0));

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) => transform.translateByDouble(_dx, 0, 0, 1);

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => super.hitTestChildren(result, mainAxisPosition: mainAxisPosition, crossAxisPosition: crossAxisPosition - _dx);
}

class _FeedScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _FeedScrollPosition(
        physics: physics,
        context: context,
        initialPixels: initialScrollOffset,
        keepScrollOffset: keepScrollOffset,
        oldPosition: oldPosition,
        debugLabel: debugLabel,
      );
}

class _FeedScrollPosition extends ScrollPositionWithSingleContext {
  _FeedScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  bool _clampNextDimensions = false;

  /// Stops any active scroll and moves to [offset] on the next layout, clamped to the new tab's bounds before paint.
  void restoreTo(double offset) {
    if (!hasPixels) return;
    goIdle();
    _clampNextDimensions = true;
    // Flag the position as corrected so applyContentDimensions runs even when the new tab has the same scroll extent,
    // then write [offset] directly to avoid float drift from `pixels + (offset - pixels)`.
    correctBy(0);
    correctPixels(offset);
  }

  @override
  bool correctForNewDimensions(ScrollMetrics oldPosition, ScrollMetrics newPosition) {
    if (_clampNextDimensions) {
      final double clamped = pixels.clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
      if (clamped != pixels) {
        correctPixels(clamped);
        return false;
      }
      return true;
    }
    return super.correctForNewDimensions(oldPosition, newPosition);
  }

  @override
  void applyNewDimensions() {
    _clampNextDimensions = false;
    super.applyNewDimensions();
  }
}

/// Keeps a floating header on screen when a tab change moves the list down. The header takes the new offset for a
/// scroll down and would hide, together with the tab the user just tapped.
class _SliverHeaderReveal extends SingleChildRenderObjectWidget {
  const _SliverHeaderReveal({super.key, required Widget sliver}) : super(child: sliver);

  @override
  _RenderSliverHeaderReveal createRenderObject(BuildContext context) => _RenderSliverHeaderReveal();
}

class _RenderSliverHeaderReveal extends RenderProxySliver {
  bool _reveal = false;

  void revealOnNextLayout() {
    _reveal = true;
    markNeedsLayout();
  }

  static void _stopSnap(RenderObject node) {
    if (node is RenderSliverFloatingPersistentHeader) {
      node.maybeStopSnapAnimation(ScrollDirection.forward);
      return;
    }
    node.visitChildren(_stopSnap);
  }

  @override
  void performLayout() {
    if (_reveal) {
      _reveal = false;
      final RenderSliver? header = child;
      if (header != null) {
        _stopSnap(header);
        // A floating header shows again only on a scroll towards the top, so lay it out as one: from its own height
        // further down to here.
        final double? height = header.geometry?.scrollExtent;
        if (height != null && height > 0) {
          header
            ..layout(constraints.copyWith(scrollOffset: constraints.scrollOffset + height), parentUsesSize: true)
            ..layout(constraints.copyWith(userScrollDirection: ScrollDirection.forward), parentUsesSize: true);
        }
      }
    }
    super.performLayout();
  }
}

/// The old tab's content as a picture, and where it showed in the content stack.
typedef _ContentSnapshot = ({ui.Image image, Offset offset, Size size, double pixelRatio});

/// Paints the tab content in its own layer, so a tab change can take a picture of it and only moves that layer.
class _SliverSnapshot extends SingleChildRenderObjectWidget {
  const _SliverSnapshot({super.key, required Widget sliver}) : super(child: sliver);

  @override
  _RenderSliverSnapshot createRenderObject(BuildContext context) => _RenderSliverSnapshot();
}

class _RenderSliverSnapshot extends RenderProxySliver {
  @override
  bool get isRepaintBoundary => true;

  /// The visible part of the content as last painted, or null when nothing of it shows.
  _ContentSnapshot? capture(RenderBox ancestor, double pixelRatio) {
    final ContainerLayer? painted = layer;
    final SliverGeometry? shown = geometry;
    if (!attached || painted is! OffsetLayer || shown == null || shown.paintExtent <= 0) return null;
    final Size size = Size(constraints.crossAxisExtent, shown.paintExtent);
    return (
      image: painted.toImageSync(Offset.zero & size, pixelRatio: pixelRatio),
      offset: MatrixUtils.transformPoint(getTransformTo(ancestor), Offset.zero),
      size: size,
      pixelRatio: pixelRatio,
    );
  }
}
