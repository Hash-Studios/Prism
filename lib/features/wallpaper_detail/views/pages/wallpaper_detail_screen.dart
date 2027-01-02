import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min, sqrt;
import 'dart:ui' show lerpDouble;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/constants/admin_users.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/platform/system_accent_channel.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/edge_to_edge_overlay_style.dart';
import 'package:Prism/core/utils/format_utils.dart';
import 'package:Prism/core/utils/localized_relative_time.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/utils/theme_utils.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_desktop.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/animated/shake_once.dart';
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/cover_image.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/gesture_hint.dart';
import 'package:Prism/core/widgets/live_wall_video.dart';
import 'package:Prism/core/widgets/menu_button/edit_button.dart';
import 'package:Prism/core/widgets/menu_button/fav_wallpaper_button.dart';
import 'package:Prism/core/widgets/menu_button/original_access_prompt.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/menu_button/share_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/data/share/create_dynamic_link.dart';
import 'package:Prism/features/admin_review/views/pages/wall_metadata_history_page.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/ads/views/widgets/experimental_interstitial_return.dart';
import 'package:Prism/features/ai_wallpaper/domain/ai_rollout.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/creator_tips/views/widgets/tip_sheet.dart';
import 'package:Prism/features/creator_walls/creator_walls.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/favourite_counts_cubit.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_pin_toggle.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/folders/views/widgets/folder_sheet.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/home_fit/views/home_fit_views.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/live_photo/views/open_live_photo.dart';
import 'package:Prism/features/live_wallpaper/domain/repositories/live_wallpaper_repository.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/public_profile/domain/creator_label.dart';
import 'package:Prism/features/lock_screen_composer/domain/composed_save.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/startup/services/notification_permission_prompt_service.dart';
import 'package:Prism/features/theme_mode/biz/bloc/theme_bloc.j.dart';
import 'package:Prism/features/theme_mode/domain/custom_accent.dart';
import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/features/wall_comments/comments_config.dart';
import 'package:Prism/features/wall_comments/views/comments_button.dart';
import 'package:Prism/features/wall_comments/views/wall_comments_sheet.dart';
import 'package:Prism/features/wall_remix/wall_remix.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/biz/block_wall_creator.dart';
import 'package:Prism/features/wallpaper_detail/biz/tag_search_launcher.dart';
import 'package:Prism/features/wallpaper_detail/biz/wall_open_entry.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_detail_rules.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/data/wallpaper_tint_renderer.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/variant_group.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/wall_credit.dart';
import 'package:Prism/features/wallpaper_detail/domain/repositories/palette_repository.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/ai_generated_tag.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/boost_wall_row.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/depth_effect_row.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/desktop_version_sheet.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/editors_choice_label.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/live_wall_actions.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/lock_screen_try_on.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/make_it_live_button.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/spatial_scene_row.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/variant_dots.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wall_credit_row.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_action_bar.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_recommendations.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_tag_chips.dart';
import 'package:Prism/features/wallpaper_history/domain/recently_viewed_rules.dart';
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_upload/biz/variant_seed.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_metadata.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/wall_metadata_editor.dart';
import 'package:Prism/features/watch_set/views/watch_set_row.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' hide TextDirection;

@visibleForTesting
bool shouldRecordWallpaperSetStats(FeedItemEntity entity) =>
    entity.source == WallpaperSource.prism && !BundledWallpapers.isStarter(entity);

@RoutePage()
class WallpaperDetailScreen extends StatefulWidget implements AutoRouteWrapper {
  const WallpaperDetailScreen({
    super.key,
    this.entity,
    this.wallId,
    this.source,
    this.thumbnailUrl,
    this.analyticsSurface = AnalyticsSurfaceValue.wallpaperScreen,
    this.heroTag,
    this.localFile,
    this.aspectRatio,
    this.requestId,
    this.feed,
    this.desktopDownload = false,
    this.openFolderSheet = false,
    this.entry,
  }) : assert(entity != null || (wallId != null && source != null), 'Either entity or wallId+source must be provided');

  final FeedItemEntity? entity;
  final String? wallId;
  final WallpaperSource? source;
  final String? thumbnailUrl;
  final AnalyticsSurfaceValue analyticsSurface;
  final String? requestId;

  /// Set when opened from a grid tile, so the tile image flies into this screen.
  final String? heroTag;

  /// Set when opened from Downloads: shown instead of the network image, and the fallback if loading fails.
  final File? localFile;

  /// Width over height of the picture the opener already shows, such as a decoded Downloads tile. The card opens at
  /// this shape and keeps it, so it does not jump when the wallpaper loads. As on Pinterest, where a pin's size comes
  /// with the feed.
  final double? aspectRatio;

  /// The grid this wall was opened from. A sideways swipe on the card shows the next or previous wall in place.
  final WallpaperFeed? feed;

  /// Set from the Desktop category: Download saves the desktop version of a wall that has one.
  final bool desktopDownload;

  /// Set when a Prism link was shared to the app: Save to Folder opens once the wall loads.
  final bool openFolderSheet;

  /// Where the wall was opened from, when the router cannot tell: a link opens over any page.
  final WallOpenEntryValue? entry;

  /// Warms one colour variant's thumbnail so switching is instant without downloading full previews for every variant.
  /// Tests replace it.
  @visibleForTesting
  static Future<void> Function(BuildContext context, WallpaperDisplaySource display) precacheVariant =
      (BuildContext context, WallpaperDisplaySource display) =>
          precacheWallpaperDisplay(context, display, includeFull: false);

  // One bloc per route: a shared bloc showed the last wallpaper while the new one loaded.
  @override
  Widget wrappedRoute(BuildContext context) {
    final WallpaperFeed? feed = this.feed;
    final FeedItemEntity? entity = this.entity;
    final int start = feed == null || entity == null ? -1 : feed.indexOf(entity);
    if (feed != null && start >= 0) {
      return JankVisitScope(
        screen: JankScreenValue.wallDetail,
        child: ExperimentalInterstitialReturn(
          grid: feed.grid,
          child: _DetailImmersion(
            child: _FeedBrowser(screen: this, feed: feed, start: start),
          ),
        ),
      );
    }
    return JankVisitScope(
      screen: JankScreenValue.wallDetail,
      child: _DetailImmersion(
        child: BlocProvider<WallpaperDetailBloc>(
          key: ValueKey<(WallpaperSource, String)>((entity?.source ?? source!, entity?.id ?? wallId!)),
          create: (_) => getIt<WallpaperDetailBloc>(),
          child: this,
        ),
      ),
    );
  }

  @override
  State<WallpaperDetailScreen> createState() => _WallpaperDetailScreenState();
}

/// Lets the card of a wall opened from a feed drag the feed to its neighbours.
class _FeedStep extends InheritedWidget {
  const _FeedStep({
    required this.browser,
    required this.active,
    required this.hasPrevious,
    required this.hasNext,
    required this.swipeIndex,
    required super.child,
  });

  final _FeedBrowserState browser;

  /// The wall the feed rests on or settles to. A neighbour shown during a drag is not active and does not load.
  final bool active;
  final bool hasPrevious;
  final bool hasNext;
  final int swipeIndex;

  static _FeedStep? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_FeedStep>();

  void step(int delta) => browser._settle(browser._target + delta, 0);
  void dragStart() => browser._position.stop();
  void dragUpdate(double dx) => browser._dragUpdate(dx);
  void dragEnd(double velocity) => browser._dragEnd(velocity);

  @override
  bool updateShouldNotify(_FeedStep oldWidget) =>
      active != oldWidget.active ||
      hasPrevious != oldWidget.hasPrevious ||
      hasNext != oldWidget.hasNext ||
      swipeIndex != oldWidget.swipeIndex;
}

/// Immersive mode for one detail route: the wall fills the screen, and every control and the system bars hide. The walls
/// of a feed share it, so a swipe stays immersive. Back, leaving the route, sending the app to the background and an
/// error all turn it off, and the system bars come back with it.
class _DetailImmersion extends StatefulWidget {
  const _DetailImmersion({required this.child});

  final Widget child;

  @override
  State<_DetailImmersion> createState() => _DetailImmersionState();
}

class _DetailImmersionState extends State<_DetailImmersion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static int _nextOwnerId = 0;
  static int? _immersiveOwnerId;

  late final AnimationController _controller = AnimationController(vsync: this, duration: PrismDurations.base);
  late final Animation<double> _progress = CurvedAnimation(parent: _controller, curve: PrismCurves.enter);
  late final Animation<double> _controls = ReverseAnimation(_progress);
  bool _on = false;
  bool _restoreNeeded = false;
  int _stateGeneration = 0;
  int? _ownerId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A route pushed on top, such as a sheet, gets the system bars back.
    if (!(ModalRoute.isCurrentOf(context) ?? true)) _set(false, rebuild: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _set(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_immersiveOwnerId == _ownerId) _immersiveOwnerId = null;
    unawaited(_showBars(true));
    _controller.dispose();
    super.dispose();
  }

  void toggle(ImmersiveToggleSourceValue source) {
    _set(!_on);
    unawaited(analytics.track(DetailImmersiveToggledEvent(immersive: _on, source: source)));
  }

  void exit() => _set(false);

  void _set(bool on, {bool rebuild = true}) {
    if (on == _on) return;
    _on = on;
    _stateGeneration++;
    if (on) {
      _ownerId = ++_nextOwnerId;
      _immersiveOwnerId = _ownerId;
      _restoreNeeded = true;
    } else {
      if (_immersiveOwnerId == _ownerId) _immersiveOwnerId = null;
      _ownerId = null;
    }
    if (rebuild) setState(() {});
    _controller.duration = context.motion(PrismDurations.base);
    on ? _controller.forward() : _controller.reverse();
    unawaited(_showBars(!on));
  }

  Future<void> _showBars(bool show) async {
    if (!show && _immersiveOwnerId != _ownerId) return;
    if (show && _immersiveOwnerId != null && _immersiveOwnerId != _ownerId) return;
    if (show && !_restoreNeeded) return;
    final int generation = _stateGeneration;
    final int attempts = show ? 2 : 1;
    for (int attempt = 0; attempt < attempts; attempt++) {
      if (generation != _stateGeneration) return;
      if (!show && _immersiveOwnerId != _ownerId) return;
      if (show && _immersiveOwnerId != null && _immersiveOwnerId != _ownerId) return;
      try {
        await SystemChrome.setEnabledSystemUIMode(show ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
        if (show && generation == _stateGeneration) _restoreNeeded = false;
        return;
      } catch (error, stackTrace) {
        logger.w(
          'Unable to change the system UI mode${attempt + 1 == attempts ? '.' : ', retrying.'}',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_on,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) exit();
      },
      child: _Immersion(state: this, on: _on, child: widget.child),
    );
  }
}

class _Immersion extends InheritedWidget {
  const _Immersion({required this.state, required this.on, required super.child});

  final _DetailImmersionState state;
  final bool on;

  /// 0 shows the card and the controls, 1 is immersive.
  Animation<double> get progress => state._progress;

  /// The opacity of the controls: 1 shown, 0 hidden.
  Animation<double> get controls => state._controls;

  void toggle(ImmersiveToggleSourceValue source) => state.toggle(source);
  void exit() => state.exit();

  static _Immersion? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Immersion>();

  /// For callbacks: reads without rebuilding on a change.
  static _Immersion? read(BuildContext context) => context.getInheritedWidgetOfExactType<_Immersion>();

  @override
  bool updateShouldNotify(_Immersion oldWidget) => on != oldWidget.on;
}

/// The card area: a tap, a sideways drag of the feed and, when [zoomable], a pinch that zooms the wall and lets go
/// when the fingers lift. A touch that pinched or dragged is never a tap.
///
/// A surface that leaves the tree mid-drag gets no drag end, as the loading overlay does when its wall finishes loading,
/// so it settles the feed itself after the frame.
class _FeedDragSurface extends StatefulWidget {
  const _FeedDragSurface({required this.feed, this.onTap, this.zoomable = false, this.overlay, required this.child});

  final _FeedStep? feed;
  final VoidCallback? onTap;
  final bool zoomable;

  /// Drawn over [child]. It does not zoom, and it hides during a pinch, so the picture can be inspected bare.
  final Widget? overlay;
  final Widget child;

  @override
  State<_FeedDragSurface> createState() => _FeedDragSurfaceState();
}

class _FeedDragSurfaceState extends State<_FeedDragSurface> with SingleTickerProviderStateMixin {
  static const double _maxZoom = 4;

  bool _dragging = false;
  final Map<int, Offset> _touches = <int, Offset>{};

  /// This touch pinched or dragged, so lifting it is not a tap.
  bool _spent = false;

  /// The two fingers of a pinch, where they met, and the zoom when they landed.
  ({int a, int b, Offset focal, double span, double scale, Offset shift})? _pinch;
  double _scale = 1;
  Offset _shift = Offset.zero;
  late final AnimationController _release = AnimationController(vsync: this)..addListener(_onRelease);
  ({double scale, Offset shift}) _releaseFrom = (scale: 1, shift: Offset.zero);

  @override
  void didUpdateWidget(_FeedDragSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.zoomable && oldWidget.zoomable) {
      _pinch = null;
      _release.stop();
      _scale = 1;
      _shift = Offset.zero;
    }
  }

  @override
  void dispose() {
    final _FeedBrowserState? browser = widget.feed?.browser;
    if (_dragging && browser != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (browser.mounted) browser._dragEnd(0);
      });
    }
    _release.dispose();
    super.dispose();
  }

  void _onDown(PointerDownEvent event) {
    if (_touches.isEmpty) _spent = false;
    _touches[event.pointer] = event.localPosition;
    if (_touches.length < 2) return;
    _spent = true;
    // A second finger turns a swipe into a pinch, so the feed settles where it is.
    _endDrag();
    if (widget.zoomable && _pinch == null) _startPinch();
  }

  void _onMove(PointerMoveEvent event) {
    if (!_touches.containsKey(event.pointer)) return;
    _touches[event.pointer] = event.localPosition;
    final pinch = _pinch;
    final Offset? a = _touches[pinch?.a];
    final Offset? b = _touches[pinch?.b];
    if (pinch == null || a == null || b == null) return;
    final double scale = (pinch.scale * (a - b).distance / pinch.span).clamp(1.0, _maxZoom);
    // The point of the wall under the fingers when they landed stays under them.
    final Offset content = (pinch.focal - pinch.shift) / pinch.scale;
    setState(() {
      _scale = scale;
      _shift = (a + b) / 2 - content * scale;
    });
  }

  void _onUp(PointerEvent event) {
    _touches.remove(event.pointer);
    final pinch = _pinch;
    if (pinch != null && (event.pointer == pinch.a || event.pointer == pinch.b)) {
      _pinch = null;
      _letGo();
    }
  }

  void _startPinch() {
    final List<int> ids = _touches.keys.take(2).toList(growable: false);
    final Offset a = _touches[ids[0]]!;
    final Offset b = _touches[ids[1]]!;
    final double span = (a - b).distance;
    if (span < 1) return;
    _release.stop();
    _pinch = (a: ids[0], b: ids[1], focal: (a + b) / 2, span: span, scale: _scale, shift: _shift);
  }

  void _letGo() {
    if (_scale == 1 && _shift == Offset.zero) return;
    _releaseFrom = (scale: _scale, shift: _shift);
    final Duration duration = context.motion(PrismDurations.base);
    if (duration == Duration.zero) {
      setState(() {
        _scale = 1;
        _shift = Offset.zero;
      });
      return;
    }
    _release
      ..duration = duration
      ..forward(from: 0);
  }

  void _onRelease() {
    final double t = PrismCurves.enter.transform(_release.value);
    setState(() {
      _scale = lerpDouble(_releaseFrom.scale, 1, t)!;
      _shift = Offset.lerp(_releaseFrom.shift, Offset.zero, t)!;
    });
  }

  void _endDrag() {
    if (!_dragging) return;
    _dragging = false;
    widget.feed?.dragEnd(0);
  }

  @override
  Widget build(BuildContext context) {
    final _FeedStep? feed = widget.feed;
    final bool zoomed = _scale != 1 || _shift != Offset.zero;
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The card's own Semantics carries the tap and the feed steps.
        excludeFromSemantics: true,
        onTap: widget.onTap == null
            ? null
            : () {
                if (!_spent) widget.onTap!();
              },
        onHorizontalDragStart: feed == null
            ? null
            : (_) {
                _spent = true;
                if (_touches.length > 1) return;
                _dragging = true;
                feed.dragStart();
              },
        onHorizontalDragUpdate: feed == null
            ? null
            : (details) {
                if (_dragging) feed.dragUpdate(details.primaryDelta ?? 0);
              },
        onHorizontalDragEnd: feed == null
            ? null
            : (details) {
                if (!_dragging) return;
                _dragging = false;
                feed.dragEnd(details.primaryVelocity ?? 0);
              },
        onHorizontalDragCancel: feed == null ? null : _endDrag,
        // The same widgets with or without a zoom, so the picture never rebuilds from scratch.
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              clipBehavior: zoomed ? Clip.hardEdge : Clip.none,
              child: Transform(
                transform: Matrix4.translationValues(_shift.dx, _shift.dy, 0)..scaleByDouble(_scale, _scale, 1, 1),
                child: widget.child,
              ),
            ),
            if (widget.overlay case final Widget overlay)
              AnimatedOpacity(
                opacity: zoomed ? 0 : 1,
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                child: overlay,
              ),
          ],
        ),
      ),
    );
  }
}

/// Pages through a feed in place. Each wall gets its own bloc and screen, as a new route would.
class _FeedBrowser extends StatefulWidget {
  const _FeedBrowser({required this.screen, required this.feed, required this.start});

  final WallpaperDetailScreen screen;
  final WallpaperFeed feed;
  final int start;

  @override
  State<_FeedBrowser> createState() => _FeedBrowserState();
}

class _FeedBrowserState extends State<_FeedBrowser> with SingleTickerProviderStateMixin {
  /// A fling faster than this, in logical pixels a second, moves to the wall it points at.
  static const double _flingVelocity = 300;
  static const double _overshoot = 0.15;
  static final SpringDescription _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 500);

  late final AnimationController _position = AnimationController.unbounded(vsync: this, value: widget.start.toDouble())
    ..addListener(_onMove);
  late int _target = widget.start;
  int _swipeIndex = 0;
  late (int, int) _span = (widget.start, widget.start);
  double _width = 1;
  final Set<String> _prefetched = <String>{};

  List<WallpaperFeedTile> get _tiles => widget.feed.tiles;
  double get _sign => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _prefetchNeighbours(_target);
    });
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _prefetchNeighbours(int target) {
    if (!mounted || LowDataMode.enabled.value) return;
    final int length = _tiles.length;
    for (final int index in <int>[target - 1, target + 1, target + 2]) {
      if (index < 0 || index >= length) continue;
      final FeedItemEntity item = _tiles[index].item;
      if (!_prefetched.add('${item.source.name}:${item.id}')) continue;
      final WallpaperDisplaySource display = WallpaperDisplaySource.of(item);
      unawaited(WallpaperDetailScreen.precacheVariant(context, display).catchError((Object _) {}));
      final String thumb = item.thumbnailUrl.trim();
      if (thumb.isNotEmpty && getIt.isRegistered<PaletteRepository>()) {
        unawaited(getIt<PaletteRepository>().generatePalette(thumb).then<void>((_) {}, onError: (Object _) {}));
      }
      if (item.source == WallpaperSource.prism &&
          !BundledWallpapers.isStarter(item) &&
          getIt.isRegistered<FavouriteCountsCubit>()) {
        getIt<FavouriteCountsCubit>().request(item.id);
      }
    }
  }

  void _onMove() {
    final double position = _position.value;
    if (FieldDiagnostics.sampled) {
      JankSampler.instance.swiping(position != position.roundToDouble());
    }
    final int last = _tiles.length - 1;
    final (int, int) span = (position.floor().clamp(0, last), position.ceil().clamp(0, last));
    if (span != _span) setState(() => _span = span);
  }

  void _dragUpdate(double dx) {
    final double end = _tiles.length - 1.0;
    final double from = _position.value;
    final double move = -dx * _sign / _width;
    // Past either end the drag resists: the part of the move beyond the end counts at 0.35x, up to 0.15 of a page.
    final double inside = (from + move).clamp(0.0, end) - from.clamp(0.0, end);
    _position.value = (from + inside + (move - inside) * 0.35).clamp(-_overshoot, end + _overshoot);
  }

  void _dragEnd(double velocity) {
    final double walls = -velocity * _sign / _width;
    final double position = _position.value;
    final int target = velocity.abs() > _flingVelocity
        ? (walls > 0 ? position.ceil() : position.floor())
        : position.round();
    _settle(target, walls);
  }

  /// Moves to [target], at [velocity] walls a second, and makes it the active wall at once so it starts loading.
  void _settle(int target, double velocity) {
    final int next = target.clamp(0, _tiles.length - 1);
    if (next != _target) {
      final SwipeDirectionValue direction = next > _target ? SwipeDirectionValue.next : SwipeDirectionValue.prev;
      _swipeIndex++;
      final FeedItemEntity nextItem = _tiles[next].item;
      unawaited(
        analytics.track(
          WallpaperDetailSwipedEvent(
            direction: direction,
            swipeIndex: _swipeIndex,
            itemId: nextItem.id,
            provider: nextItem.source.name,
          ),
        ),
      );
      PrismHaptics.selection();
      setState(() => _target = next);
      _prefetchNeighbours(next);
    }
    if (context.reduceMotion) {
      _position.value = next.toDouble();
      return;
    }
    // A fast fling overshoots the target. Past either end there is no wall to show.
    _position.animateWith(
      ClampedSimulation(
        SpringSimulation(_spring, _position.value, next.toDouble(), velocity, snapToEnd: true),
        xMin: -_overshoot,
        xMax: _tiles.length - 1.0 + _overshoot,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<int> shown = <int>{_span.$1, _span.$2, _target}.toList()..sort();
    return PopScope(
      // A back swipe shows the grid as it is, so moving it under the finger would jump.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !Navigator.of(context).userGestureInProgress) widget.feed.reveal(_target);
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          _width = max(1, constraints.maxWidth);
          return Stack(children: [for (final int index in shown) _page(index)]);
        },
      ),
    );
  }

  Widget _page(int index) {
    final WallpaperFeedTile tile = _tiles[index];
    final WallpaperDetailScreen screen = widget.screen;
    final bool active = index == _target;
    final bool visible = active || index == _span.$1 || index == _span.$2;
    return Offstage(
      key: ValueKey<int>(index),
      offstage: !visible,
      child: AnimatedBuilder(
        animation: _position,
        builder: (context, child) =>
            FractionalTranslation(translation: Offset((index - _position.value) * _sign, 0), child: child),
        child: RepaintBoundary(
          child: TickerMode(
            enabled: active,
            child: HeroMode(
              enabled: active,
              child: ExcludeSemantics(
                excluding: !active,
                child: IgnorePointer(
                  ignoring: !active,
                  child: _FeedStep(
                    browser: this,
                    active: active,
                    hasPrevious: index > 0,
                    hasNext: index < _tiles.length - 1,
                    swipeIndex: _swipeIndex,
                    child: BlocProvider<WallpaperDetailBloc>(
                      create: (_) => getIt<WallpaperDetailBloc>(),
                      child: WallpaperDetailScreen(
                        entity: tile.item,
                        analyticsSurface: screen.analyticsSurface,
                        requestId: screen.requestId,
                        heroTag: tile.heroTag,
                        aspectRatio: index == widget.start ? screen.aspectRatio : null,
                        desktopDownload: screen.desktopDownload,
                        entry: screen.entry,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WallpaperDetailScreenState extends State<WallpaperDetailScreen> with SingleTickerProviderStateMixin {
  int _setAwardCoins = 0;
  String? _setAwardWall;
  String? _setAwardOwner;
  final Set<String> _shownSetReceipts = <String>{};

  /// The Set button in the action bar. On Android the phone preview opens its Set screen.
  final GlobalKey<SetWallpaperButtonState> _setButtonKey = GlobalKey<SetWallpaperButtonState>();
  final GlobalKey<LiveSetButtonState> _liveSetKey = GlobalKey<LiveSetButtonState>();

  /// The header Set and the Preview pill: a live wall with the live set button runs that flow instead.
  Future<void> _openSet(String entryPoint) async {
    if (_liveSetKey.currentState case final LiveSetButtonState live?) return live.run();
    await _setButtonKey.currentState?.openSetScreen(entryPoint: entryPoint);
  }

  final GlobalKey _cardHeroKey = GlobalKey();

  /// Creators the viewer has blocked. The Remix surfaces stay hidden while this is unknown.
  BlockedCreators _blockedCreators = const UnknownBlockedCreators();
  StreamSubscription<BlockedCreators>? _blockedCreatorSubscription;

  /// iOS only: builds Save to Photos for the phone preview.
  PreviewSaveAction? _saveAction;

  /// A priced creator wall the user has not unlocked. It has no Save or Set, so the header has none to show.
  bool _creatorLocked(WallpaperDetailLoaded state) {
    final FeedItemEntity entity = state.entity;
    return entity is PrismFeedItem &&
        _localFileFor(state) == null &&
        CreatorWallUnlocks.instance.accessFor(entity.wallpaper).locked;
  }

  /// A streak-only wall. The server refuses its original to everyone, so nothing here can save or set it. A copy that
  /// is already on the phone still works.
  bool _withheld(WallpaperDetailLoaded state) {
    final FeedItemEntity entity = state.entity;
    return entity is PrismFeedItem &&
        entity.wallpaper.isStreakExclusive &&
        _localFileFor(state) == null &&
        OriginalAccessService.requiresGrant(entity.fullUrl, entity.id, entity.source) &&
        !_savedOriginalOnPhone(entity);
  }

  /// The account, wall and index version whose saved original was looked for, and whether the file was there.
  (String, String, WallpaperSource, int)? _savedOriginalKey;
  bool _savedOriginalFound = false;

  /// The index still lists an original that the user deleted outside the app, so this looks for the file. False until
  /// the file is found.
  bool _savedOriginalOnPhone(FeedItemEntity entity) {
    if (!getIt.isRegistered<DownloadedWallIndex>()) {
      _savedOriginalKey = null;
      _savedOriginalFound = false;
      return false;
    }
    final DownloadedWallIndex index = getIt<DownloadedWallIndex>();
    if (!index.hasOriginal(id: entity.id, source: entity.source)) {
      _savedOriginalKey = null;
      _savedOriginalFound = false;
      return false;
    }
    final (String, String, WallpaperSource, int) key = (
      app_state.prismUser.id.trim(),
      entity.id,
      entity.source,
      DownloadedWallIndex.changes.value,
    );
    if (_savedOriginalKey != key) {
      _savedOriginalKey = key;
      _savedOriginalFound = false;
      unawaited(
        index.localFileForIdentity(id: entity.id, source: entity.source).then((File? file) {
          if (!mounted || file == null || _savedOriginalKey != key || app_state.prismUser.id.trim() != key.$1) {
            return;
          }
          setState(() => _savedOriginalFound = true);
        }, onError: (Object _, StackTrace _) {}),
      );
    }
    return _savedOriginalFound;
  }

  bool _noOriginal(WallpaperDetailLoaded state) => _creatorLocked(state) || _withheld(state);

  /// iOS only: builds the compact Save for the solid header.
  Widget Function()? _headerSave;
  static const double _sheetHPad = PrismSpace.md;

  /// The wallpaper is a card just under the status bar: a small side gap and large corners.
  static const double _cardInset = 0;
  static const double _cardRadius = PrismRadius.lg;

  /// Strong enough that white status icons keep 3:1 on a white wall.
  static const double _statusShadeAlpha = 0.65;

  /// A tall card stops at this share of the screen, so the actions and the next wallpapers show on the first screen.
  static const double _maxCardShare = 0.62;

  /// The widest a card gets for its height. On a phone the card spans the screen. On a tablet or in landscape it
  /// narrows and centres instead of cropping a tall wallpaper to a strip.
  static const double _widestCardAspect = 0.85;

  /// Back sits this far inside the solid header, centred in it.
  static const double _chromePad = PrismSpace.xxs;

  /// Back, the Preview pill and the chips on the card sit this far inside its corners.
  static const double _chromeInset = PrismSpace.sm;
  static const double _chromeSize = 44;

  /// The details disclosure button. Its tap target pads it to [kMinInteractiveDimension].
  static const double _toggleSize = 34;

  /// The solid bar under the status bar once the card scrolls away. Back stays where it was, centred in the bar.
  static const double _headerHeight = _chromeSize + 2 * _chromePad;

  /// A colour variation swatch, and the 44 point target around it that holds its selection ring.
  static const double _swatchSize = 36;
  static const double _swatchTarget = 44;

  /// "Set N times" shows from this count, so a small number never reads as a poor wallpaper.
  static const int _minSetCountShown = 5;
  static const int _minTippersShown = 3;

  /// Set once the first detail screen showed the "Tap to see it on your lock screen" hint.
  static const String _immersiveHintKey = 'wallpaper_detail.immersive_hint_shown';
  static const Duration _immersiveHintTime = Duration(seconds: 3);

  final ShakeController _shake = ShakeController();
  bool _immersive = false;
  bool _hintChecked = false;
  bool _hintVisible = false;
  Timer? _hintTimer;
  final ScrollController _scroll = ScrollController();

  /// Width over height of the full picture once it paints. The card's shape when the wallpaper has no size.
  double? _pictureAspect;

  /// A card shape learned after the card showed (on load, or from the picture) eases in over this, so it never snaps.
  late final AnimationController _shapeMorph = AnimationController(vsync: this, value: 1);
  Size? _morphFrom;
  Size? _cardTarget;
  Size? _deferredCardTarget;
  bool _morphPaused = false;
  Animation<double>? _routeAnimation;
  Animation<double>? _chromeOpacity;
  final Object _recommendationHeroScope = Object();

  /// Scroll offsets between which the card is under the status bar icons. Past the end the solid header is under
  /// them.
  double _imageStatusStart = double.infinity;
  double _imageStatusEnd = double.infinity;
  bool _imageBehindStatusBar = false;

  /// Set once the card scrolls up past back and the clock, which would otherwise sit on the actions. The solid
  /// header takes over and the clock hides. See [_headerOver].
  bool _headerShown = false;

  /// Set when the viewer opens the details, so the page scrolls to them once they build.
  bool _revealDetails = false;
  final GlobalKey _summaryKey = GlobalKey();
  bool _panelScrollInProgress = false;

  /// An upward release past this share of the screen, or faster than [_similarFling], from a drag that started at the
  /// top of the page snaps to "More like this".
  static const double _similarDrag = 0.18;
  static const double _similarFling = 500;
  static const double _thumbSize = 28;

  /// Marks where "More like this" starts in the scroll.
  final GlobalKey _similarKey = GlobalKey();

  /// Set by a drag that started at the top of the page, until its release.
  bool _swipeFromTop = false;

  /// Where the snap to "More like this" is going, from the release until the scroll stops.
  double? _snapTarget;

  /// Set while the similar walls fill the screen. "^" then shows to go back up to the wall.
  /// A notifier, so only "^" rebuilds as it shows and hides.
  final ValueNotifier<bool> _similarFocus = ValueNotifier<bool>(false);
  late final ScrollPhysics _similarPhysics = _SimilarSnapPhysics(onRelease: _onRelease);

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) {
      _pauseShapeMorph();
      return;
    }
    if (!mounted) return;
    final Size? deferredTarget = _deferredCardTarget;
    if (deferredTarget != null) {
      _deferredCardTarget = null;
      setState(() => _setCardTarget(deferredTarget));
    } else if (_morphPaused && _cardTarget != null) {
      final Size target = _cardTarget!;
      final Size shown = _cardShown;
      setState(() => _startShapeMorph(shown, target));
    }
  }

  void _pauseShapeMorph() {
    if (!_shapeMorph.isAnimating) return;
    _shapeMorph.stop(canceled: false);
    _morphPaused = true;
  }

  bool _imageUnderStatusBar(double offset) => offset > _imageStatusStart && offset < _imageStatusEnd;

  /// Whether the card's bottom edge has passed the bottom of back and the clock. Follows the card through its morph.
  bool _headerOver() => _scroll.hasClients && _scroll.offset > _headerOffset;

  /// The scroll offset past which the solid header takes over.
  double get _headerOffset =>
      max(0, _cardTopShown + _cardShown.height - _statusInset(context) - _chromeSize - _chromeInset);

  /// The swatches fade out as the card scrolls up and are gone when the solid header takes over, so the header's
  /// thumbnail never arrives over them, however fast the page moves. Follows the scroll, so it needs no reduce motion
  /// case.
  Widget _fadeBeforeHeader(Widget child) => AnimatedBuilder(
    animation: Listenable.merge(<Listenable>[_scroll, _shapeMorph]),
    child: child,
    builder: (context, child) {
      final double offset = _scroll.hasClients ? _scroll.offset : 0;
      final double headerAt = _headerOffset;
      final double opacity = headerAt <= 0
          ? (offset > 0 ? 0.0 : 1.0)
          : ((headerAt - offset) / min(_swatchTarget, headerAt)).clamp(0.0, 1.0);
      return IgnorePointer(
        ignoring: opacity == 0,
        child: Opacity(key: const ValueKey<String>('detail-swatches'), opacity: opacity, child: child),
      );
    },
  );

  /// Crossfades a row from what showed while Prism confirmed the wall to the real row. Both have the same height, so
  /// nothing under them moves.
  Widget _settle(bool pending, Widget child) => AnimatedSwitcher(
    duration: context.motion(PrismDurations.fast),
    switchInCurve: PrismCurves.enter,
    switchOutCurve: PrismCurves.exitReverse,
    layoutBuilder: (current, previous) => Stack(children: [...previous, if (current != null) current]),
    child: KeyedSubtree(key: ValueKey<bool>(pending), child: child),
  );

  void _loadMoreRecommendations() {
    context.read<WallpaperDetailBloc>().add(const LoadRecommendations());
  }

  /// The scroll offset that puts "More like this" just under the solid header, or null before it lays out.
  double? _similarOffset() {
    final RenderObject? marker = _similarKey.currentContext?.findRenderObject();
    if (marker is! RenderSliver || !_scroll.hasClients || !_scroll.position.hasContentDimensions) return null;
    final double top = marker.constraints.precedingScrollExtent - _statusInset(context) - _headerHeight;
    return top.clamp(0.0, _scroll.position.maxScrollExtent);
  }

  static bool _hasSimilar(RecommendationState similar) =>
      similar.status != RecommendationStatus.exhausted || similar.items.isNotEmpty;

  bool _similarInFocus() {
    final double? target = _similarOffset();
    return target != null && target > 0 && _scroll.offset >= target - 1;
  }

  /// Called with the release velocity of every fling or settle. A drag up from the top of the page that went far or
  /// fast enough snaps to the similar walls instead of coasting: this returns the offset to snap to, or null to coast.
  double? _onRelease(ScrollMetrics position, double velocity) {
    // A snap that is under way keeps its target when the scroll's dimensions change and the physics are asked again.
    // That can happen during layout, so this path has no side effects.
    if (_snapTarget != null) return _snapTarget;
    if (!_swipeFromTop) return null;
    _swipeFromTop = false;
    final WallpaperDetailState state = context.read<WallpaperDetailBloc>().state;
    if (state is! WallpaperDetailLoaded || !_hasSimilar(state.recommendations)) return null;
    final double? target = _similarOffset();
    final bool far = position.pixels > position.viewportDimension * _similarDrag;
    if (target == null || target <= position.pixels || velocity < 0 || !(far || velocity > _similarFling)) {
      return null;
    }
    PrismHaptics.selection();
    GestureHints.markSeen(GestureHint.swipeForSimilar);
    if (context.reduceMotion) {
      // After the release is handled, so the jump ends the fling it starts.
      scheduleMicrotask(() {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(target);
      });
      return null;
    }
    return _snapTarget = target;
  }

  /// "^": the reverse of the snap, back up to the wall.
  void _backToWall() {
    if (!_scroll.hasClients) return;
    unawaited(_scroll.animateOrJump(0, duration: context.motion(PrismDurations.slow), curve: PrismCurves.move));
  }

  void _onDiscoveryScroll() {
    if (_scroll.hasClients) {
      final imageBehindStatusBar = _imageUnderStatusBar(_scroll.offset);
      final headerShown = _headerOver();
      _similarFocus.value = _similarInFocus();
      if (imageBehindStatusBar != _imageBehindStatusBar || headerShown != _headerShown) {
        setState(() {
          _imageBehindStatusBar = imageBehindStatusBar;
          _headerShown = headerShown;
        });
      }
    }
    final state = context.read<WallpaperDetailBloc>().state;
    if (_scroll.hasClients &&
        _scroll.position.extentAfter < 600 &&
        state is WallpaperDetailLoaded &&
        !state.recommendations.loading &&
        !state.recommendations.failed &&
        state.recommendations.hasMore) {
      _loadMoreRecommendations();
    }
  }

  bool _openRecorded = false;
  late final ViewRecorder _views = ViewRecorder(_recordView);
  FeedItemEntity? _viewEntity;
  late final LifecycleDwellSession _dwellSession = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  FeedItemEntity? _dwellEntity;
  int _dwellSwipeIndex = 0;
  bool _didApply = false;
  bool _didDownload = false;
  bool _didFavourite = false;
  bool _didShare = false;
  bool _didEdit = false;
  String? _similarShownKey;
  Stopwatch? _imageLoadWatch;
  String? _imageLoadWallKey;
  bool _imageLoadReported = false;
  bool _imageLoadIsRetry = false;
  bool _pendingImageLoadRetry = false;

  /// A result that came while the wall was off screen, as for a feed neighbour during a drag. It is sent when the wall
  /// comes on screen, because the picture does not report twice.
  ({BinaryResultValue result, FeedItemEntity? entity})? _offScreenImageResult;
  bool _routeIsCurrent = true;
  bool _loaded = false;
  String? _favouriteLoadRequestedUserId;
  String? _offlinePreviewKey;
  Future<File?>? _offlinePreviewFuture;
  final Map<String, bool> _pickOverrides = <String, bool>{};
  final Set<String> _pendingPicks = <String>{};
  final Map<String, bool> _desiredPicks = <String, bool>{};
  EditorsChoiceCubit? _picks;

  void _recordTaste(TasteAction action, FeedItemEntity entity) {
    if (!getIt.isRegistered<TasteSignalStore>()) return;
    final TasteSignal signal = entity.when(
      prism: (_, w) => TasteSignal.forWallpaper(action, w.core, tags: w.tags, collections: w.collections),
      wallhaven: (_, w) => TasteSignal.forWallpaper(action, w.core, tags: w.tags),
      pexels: (_, w) => TasteSignal.forWallpaper(action, w.core),
    );
    unawaited(getIt<TasteSignalStore>().record(signal));
  }

  bool get _onScreen => _FeedStep.maybeOf(context)?.active ?? true;

  bool get _appIsResumed {
    final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  bool get _canDwell => mounted && _onScreen && _routeIsCurrent && _appIsResumed;

  void _resetDwellFlags() {
    _didApply = false;
    _didDownload = false;
    _didFavourite = false;
    _didShare = false;
    _didEdit = false;
  }

  Future<void> _recordView() async {
    final FeedItemEntity? entity = _viewEntity;
    final HistoryWall? wall = entity == null ? null : _historyWall(entity, HistoryAction.view);
    if (wall == null || !getIt.isRegistered<RecentlyViewedStore>()) return;
    try {
      await getIt<RecentlyViewedStore>().record(wall);
    } catch (error, stackTrace) {
      logger.w('Viewing history could not be saved', error: error, stackTrace: stackTrace);
    }
  }

  void _onDwellLifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_canDwell && _dwellEntity != null) {
          if (_dwellSession.tracker.isActive) {
            _dwellSession.resume();
          } else {
            _startDwellFor(_dwellEntity!);
          }
        }
      case AppLifecycleState.inactive:
        _dwellSession.pause();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _flushDwell();
    }
  }

  void _startDwellFor(FeedItemEntity entity) {
    if (!mounted || !_onScreen) return;
    final FeedItemEntity? current = _dwellEntity;
    if (current != null && (current.id != entity.id || current.source != entity.source)) {
      _flushDwell();
    }
    _dwellEntity = entity;
    if (!_routeIsCurrent || !_appIsResumed) return;
    if (!_dwellSession.tracker.isActive) {
      _dwellSwipeIndex = _FeedStep.maybeOf(context)?.swipeIndex ?? 0;
      _resetDwellFlags();
      _dwellSession.start();
    } else if (!_dwellSession.isRunning) {
      _dwellSession.resume();
    }
  }

  void _flushDwell() {
    final FeedItemEntity? entity = _dwellEntity;
    if (entity == null || !_dwellSession.tracker.isActive) return;
    final int durationMs = _dwellSession.finish();
    final bool didApply = _didApply;
    final bool didDownload = _didDownload;
    final bool didFavourite = _didFavourite;
    final bool didShare = _didShare;
    final bool didEdit = _didEdit;
    _resetDwellFlags();
    unawaited(
      analytics.track(
        WallpaperDetailDwellEvent(
          itemId: entity.id,
          provider: entity.source.name,
          source: widget.analyticsSurface.wireValue,
          swipeIndex: _dwellSwipeIndex,
          durationMs: durationMs,
          didApply: didApply,
          didDownload: didDownload,
          didFavourite: didFavourite,
          didShare: didShare,
          didEdit: didEdit,
        ),
      ),
    );
  }

  void _maybeTrackSimilarShown(WallpaperDetailLoaded state) {
    if (!mounted || !_onScreen || state.recommendations.items.isEmpty) return;
    final String key = '${state.entity.source.name}:${state.entity.id}';
    if (_similarShownKey == key) return;
    _similarShownKey = key;
    unawaited(
      analytics.track(
        SimilarWallsShownEvent(
          itemId: state.entity.id,
          provider: state.entity.source.name,
          itemCount: state.recommendations.items.length,
          kind: state.recommendations.kind.name,
        ),
      ),
    );
  }

  static String _imageLoadKey(String id, WallpaperSource source) => '${source.name}:$id';

  /// A feed neighbour loads its picture before it comes on screen, so its time starts here too.
  void _beginImageLoadTracking(String id, WallpaperSource source) {
    final String key = _imageLoadKey(id, source);
    if (_imageLoadWallKey == key) return;
    _imageLoadWallKey = key;
    _imageLoadReported = false;
    final bool retrying = _pendingImageLoadRetry;
    _imageLoadIsRetry = retrying;
    if (!retrying || _imageLoadWatch == null) {
      _imageLoadWatch = Stopwatch()..start();
    }
  }

  /// [entityOverride] is the wall the picture was built for. A colour variant that fades out can still finish loading,
  /// so a result for another wall than the tracked one is dropped.
  void _reportImageLoadResult({required BinaryResultValue result, FeedItemEntity? entityOverride}) {
    if (_imageLoadReported) return;
    if (!_onScreen) {
      _imageLoadWatch?.stop();
      _offScreenImageResult = (result: result, entity: entityOverride);
      return;
    }
    final FeedItemEntity? entity = entityOverride ?? _dwellEntity ?? _viewEntity ?? widget.entity;
    // Before the wall loads, a download or history link gives only its id and source.
    final String? id = entity?.id ?? widget.wallId;
    final WallpaperSource? source = entity?.source ?? widget.source;
    if (id == null || source == null) return;
    if (_imageLoadWallKey == null) _beginImageLoadTracking(id, source);
    if (_imageLoadWallKey != _imageLoadKey(id, source)) return;
    _imageLoadReported = true;
    _pendingImageLoadRetry = false;
    _imageLoadWatch?.stop();
    unawaited(
      analytics.track(
        WallpaperImageLoadResultEvent(
          itemId: id,
          provider: source.name,
          result: result,
          durationMs: _imageLoadWatch?.elapsedMilliseconds ?? 0,
          isRetry: _imageLoadIsRetry,
        ),
      ),
    );
  }

  void _observeLoaded(WallpaperDetailLoaded state) {
    _startDwellFor(state.entity);
    _maybeTrackSimilarShown(state);
    if (_openRecorded || !_onScreen) return;
    _openRecorded = true;
    _recordTaste(TasteAction.open, state.entity);
    _viewEntity = state.entity;
    _views.shown();
  }

  /// Zoom, set, save and download count as a view at once.
  void _actedOn(FeedItemEntity entity) {
    _viewEntity = entity;
    _views.acted();
  }

  HistoryWall? _historyWall(FeedItemEntity entity, HistoryAction action) => HistoryWall.tryCreate(
    id: entity.id,
    source: entity.source,
    thumbnailUrl: WallpaperDisplaySource.of(entity).thumbnail,
    action: action,
    at: DateTime.now(),
  );

  Future<void> _recordDownload(FeedItemEntity entity) async {
    final HistoryWall? wall = _historyWall(entity, HistoryAction.download);
    if (wall == null || !getIt.isRegistered<SyncedHistoryStore>()) return;
    try {
      await getIt<SyncedHistoryStore>().record(wall);
    } catch (error, stackTrace) {
      logger.w('Download history did not sync', error: error, stackTrace: stackTrace);
    }
  }

  String _getSourceContext(WallpaperDetailState? blocState) {
    final source = blocState is WallpaperDetailLoaded ? blocState.entity.source : widget.source;
    return '${source?.wireValue ?? 'unknown'}_wallpaper_screen';
  }

  void _trackAction(WallpaperDetailState? blocState, AnalyticsActionValue action) {
    final itemId = blocState is WallpaperDetailLoaded ? blocState.entity.id : null;
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: widget.analyticsSurface,
          action: action,
          sourceContext: _getSourceContext(blocState),
          itemType: ItemTypeValue.wallpaper,
          itemId: itemId,
          requestId: widget.requestId,
          provider: blocState is WallpaperDetailLoaded ? blocState.entity.source.name : widget.source?.name,
        ),
      ),
    );
  }

  void _handlePanelOpened(BuildContext context, WallpaperDetailLoaded state) {
    _revealDetails = true;
    context.read<WallpaperDetailBloc>().add(const OnPanelOpened());
    _trackAction(state, AnalyticsActionValue.panelOpened);
  }

  /// Scrolls the opened details up so the summary sits just under the solid header and the details fill the screen.
  void _scrollToDetails() {
    final BuildContext? summary = _summaryKey.currentContext;
    if (!mounted || summary == null) return;
    final double viewport = MediaQuery.sizeOf(context).height;
    if (viewport <= 0) return;
    unawaited(
      Scrollable.ensureVisible(
        summary,
        // About 0.1 of the screen: just under the solid header, not behind it.
        alignment: ((_statusInset(context) + _headerHeight) / viewport).clamp(0.0, 1.0),
        duration: context.motion(PrismDurations.base),
        curve: PrismCurves.move,
      ),
    );
  }

  void _handlePanelClosed(BuildContext context, WallpaperDetailLoaded state) {
    context.read<WallpaperDetailBloc>().add(const OnPanelClosed());
    _trackAction(state, AnalyticsActionValue.panelClosed);
  }

  void _handleAccentLongPress(BuildContext context, WallpaperDetailLoaded state) {
    context.read<WallpaperDetailBloc>().add(const ResetAccentColor());
    _trackAction(state, AnalyticsActionValue.paletteResetLongPressed);
    PrismHaptics.impact();
    _shake.shake();
  }

  void _handleColorSelected(BuildContext context, Color color) {
    context.read<WallpaperDetailBloc>().add(SelectAccentColor(color: color));
  }

  Future<void> _useAsAppAccent(BuildContext context, Color color) async {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    if (!accentReadsOn(color, Theme.of(context).colorScheme.surface)) {
      toasts.error(context.l10n.coreCustomAccentLowContrast);
      return;
    }
    await getIt<SettingsLocalDataSource>().set(SystemAccentChannel.settingsKey, false);
    if (!context.mounted) return;
    if (dark) {
      context.setPrismDarkAccent(color);
    } else {
      context.setPrismLightAccent(color);
    }
    analytics.track(AccentChangedEvent(color: color.rgbHex));
    toasts.success(context.l10n.wallpaperAppAccentUpdated);
  }

  bool _folderSheetOpened = false;

  @override
  void initState() {
    super.initState();
    _dwellSession.attach();
    _scroll.addListener(_onDiscoveryScroll);
    _watchBlockedCreators();
    CreatorWallUnlocks.instance.changes.addListener(_onUnlocksChanged);
    if (widget.localFile == null) {
      if (widget.entity case final PrismFeedItem item
          when item.wallpaper.isStreakExclusive &&
              OriginalAccessService.requiresGrant(item.fullUrl, item.id, item.source)) {
        _savedOriginalOnPhone(item);
      }
    }
  }

  /// The app's navigator, read here because a closed page has no way to it.
  NavigatorState? _navigator;

  /// The header and the phone preview pick their action outside the [CreatorWallGate]s.
  void _onUnlocksChanged() {
    if (mounted) setState(() {});
  }

  /// Keeps the view in step with the live block set.
  void _watchBlockedCreators() {
    try {
      final WallRemixRepository repository = getIt<WallRemixRepository>();
      _blockedCreators = repository.blockedCreators;
      _blockedCreatorSubscription = repository.watchBlockedCreators().listen((BlockedCreators blocked) {
        if (!mounted || blocked == _blockedCreators) return;
        setState(() => _blockedCreators = blocked);
      }, onError: (Object _) {});
    } catch (_) {
      // Keep the Remix action hidden.
    }
  }

  /// The Remix seed of [state]'s wall, or null when the viewer must not see the Remix action on it.
  AiRemixSeed? _remixSeedOf(WallpaperDetailLoaded state) {
    final FeedItemEntity entity = state.entity;
    final WallViewer? viewer = _remixViewer();
    if (viewer == null || entity is! PrismFeedItem) return null;
    return AiRemixSeed.of(
      entity.wallpaper,
      viewer: viewer,
      aiEnabled: aiRolloutEligible(
        aiEnabled: app_state.aiEnabled,
        rolloutPercent: app_state.aiRolloutPercent,
        loggedIn: app_state.prismUser.loggedIn && app_state.prismUser.id.trim().isNotEmpty,
        userId: app_state.prismUser.id,
      ),
    );
  }

  WallViewer? _remixViewer() {
    final BlockedCreators blockedCreators = _blockedCreators;
    if (blockedCreators is! KnownBlockedCreators) return null;
    return WallViewer(
      isPremium: app_state.prismUser.premium,
      premiumCollections: app_state.premiumCollections,
      blockedCreators: blockedCreators,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _navigator = Navigator.maybeOf(context, rootNavigator: true);
    final Animation<double>? animation = ModalRoute.of(context)?.animation;
    if (!identical(animation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = animation;
      _routeAnimation?.addStatusListener(_onRouteAnimationStatus);
      _chromeOpacity = animation?.drive(CurveTween(curve: const Interval(0.35, 1.0, curve: PrismCurves.enter)));
    }
    final bool immersive = _Immersion.maybeOf(context)?.on ?? false;
    if (immersive && !_immersive) {
      _hideHint();
      // The card grows from the top of the page, so the page scrolls back to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients || _scroll.offset <= 0) return;
        unawaited(_scroll.animateOrJump(0, duration: context.motion(PrismDurations.base), curve: PrismCurves.enter));
      });
    }
    _immersive = immersive;
    if ((_FeedStep.maybeOf(context)?.active ?? true) && _favouriteLoadRequestedUserId != app_state.prismUser.id) {
      _favouriteLoadRequestedUserId = app_state.prismUser.id;
      _loadFavouritesForPinMenu();
    }
    // A neighbour shown during a drag shows its tile picture and loads only when the feed settles on it.
    if (!_loaded && (_FeedStep.maybeOf(context)?.active ?? true)) {
      _loaded = true;
      _loadWallpaper(context);
    }
    final WallpaperDetailState state = context.read<WallpaperDetailBloc>().state;
    if (state is WallpaperDetailLoaded) {
      _viewEntity ??= state.entity;
      if (_onScreen) _observeLoaded(state);
    }
    if (_offScreenImageResult case (:final result, :final entity) when _onScreen) {
      _offScreenImageResult = null;
      _reportImageLoadResult(result: result, entityOverride: entity);
    }
    if (!_onScreen) {
      _flushDwell();
      _views.hidden();
    } else if (!_routeIsCurrent) {
      _dwellSession.pause();
    } else if (state is WallpaperDetailLoaded) {
      // A colour variant replaces the wall that opened the page.
      _viewEntity = state.entity;
      _startDwellFor(state.entity);
      _views.shown();
    }
  }

  @override
  void dispose() {
    if (_navigator case final NavigatorState navigator) {
      unawaited(
        NotificationPermissionPromptService.instance.askAfterBrowsing(
          () => navigator.mounted ? navigator.context : null,
        ),
      );
    }
    CreatorWallUnlocks.instance.changes.removeListener(_onUnlocksChanged);
    _flushDwell();
    _dwellSession.dispose();
    unawaited(_picks?.close());
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _shapeMorph.dispose();
    _hintTimer?.cancel();
    unawaited(_blockedCreatorSubscription?.cancel());
    _shake.dispose();
    _scroll.dispose();
    _similarFocus.dispose();
    _views.dispose();
    super.dispose();
  }

  void _loadWallpaper(BuildContext context) {
    final bloc = context.read<WallpaperDetailBloc>();
    final entity = widget.entity;
    final WallOpenOrigin origin = _openOrigin(context);
    if (entity != null) {
      bloc.add(LoadFromEntity(entity: entity, localFilePath: widget.localFile?.path, origin: origin));
    } else {
      bloc.add(
        LoadFromId(
          wallId: widget.wallId!,
          source: widget.source!,
          thumbnailUrl: widget.thumbnailUrl,
          localFilePath: widget.localFile?.path,
          origin: origin,
        ),
      );
    }
  }

  /// Diagnostics only: a router that cannot answer gives [WallOpenEntryValue.other] instead of breaking the load.
  WallOpenOrigin _openOrigin(BuildContext context) {
    WallOpenEntryValue? entry = widget.entry;
    if (entry == null) {
      try {
        final StackRouter? root = StackRouterScope.of(context)?.controller.root;
        final List<RouteData> stack = root?.stackData ?? const <RouteData>[];
        final int detail = stack.lastIndexWhere((RouteData route) => route.name == WallpaperDetailRoute.name);
        entry = wallOpenEntry(
          below: detail > 0 ? stack[detail - 1].name : null,
          activeTab: root?.innerRouterOf<TabsRouter>(DashboardRoute.name)?.current.name,
        );
      } catch (_) {
        return unknownWallOpenOrigin;
      }
    }
    final HomeFeedChip? homeTab = entry == WallOpenEntryValue.home && getIt.isRegistered<LayoutPrefsStore>()
        ? getIt<LayoutPrefsStore>().value.feedTab
        : null;
    return (entry: entry, homeTab: homeTab);
  }

  void _loadFavouritesForPinMenu() {
    final FavouriteWallsBloc? bloc = context.read<FavouriteWallsBloc?>();
    if (bloc == null || (bloc.state.status == LoadStatus.success && bloc.state.userId == app_state.prismUser.id)) {
      return;
    }
    unawaited(_loadFavourites());
  }

  Future<void> _loadFavourites() async {
    try {
      await context.favouriteWallsAdapter(listen: false).getDataBase();
    } catch (error, stackTrace) {
      logger.w('Unable to load favourites for the detail pin menu.', error: error, stackTrace: stackTrace);
    }
  }

  void _toggleImmersive() {
    _hideHint();
    _Immersion.read(context)?.toggle(ImmersiveToggleSourceValue.tap);
  }

  /// A tap on a wall with colour variants shows the next one. While the controls are hidden, a tap shows them again,
  /// so a variant wall never traps the user in immersive mode. A wall with no variants toggles immersive mode.
  void _onCardTap(WallpaperDetailLoaded state) {
    final VariantGroup? group = state.variants;
    if (group == null || (_Immersion.maybeOf(context)?.on ?? false)) {
      _toggleImmersive();
      return;
    }
    _selectVariant(state, (state.variantIndex + 1) % group.length, VariantSwitchSourceValue.tap);
  }

  void _selectVariant(WallpaperDetailLoaded state, int index, VariantSwitchSourceValue source) {
    final VariantGroup? group = state.variants;
    if (group == null || index == state.variantIndex) return;
    _hideHint();
    context.read<WallpaperDetailBloc>().add(SelectVariant(index: index));
    unawaited(
      analytics.track(
        WallpaperVariantSwitchedEvent(
          source: source,
          wallId: group.walls[index].id,
          variantIndex: index,
          variantCount: group.length,
        ),
      ),
    );
  }

  String? _warmedVariants;

  void _warmVariants(VariantGroup group) {
    if (LowDataMode.enabled.value || _warmedVariants == group.id) return;
    _warmedVariants = group.id;
    for (final PrismWallpaper wall in group.walls) {
      unawaited(
        WallpaperDetailScreen.precacheVariant(
          context,
          WallpaperDisplaySource.of(PrismFeedItem(id: wall.id, wallpaper: wall)),
        ).catchError((Object _) {}),
      );
    }
  }

  /// The wall on screen when its colour variants arrived. A variant can only be picked after that, so it is the wall
  /// this screen opened.
  String? _openedVariantId;

  /// The downloaded file this screen opened with, while that wall is on screen. Another colour variant never uses it.
  /// The live video of [entity], or null for a still wall.
  WallLive? _liveOf(FeedItemEntity entity) => switch (entity) {
    PrismFeedItem(:final wallpaper) => wallpaper.live,
    _ => null,
  };

  /// Asked once per screen, so rebuilds do not call the plugin again.
  Future<bool>? _liveVideoSupport;

  Future<bool> _probeLiveVideo() async {
    try {
      return (await getIt<LiveWallpaperRepository>().getCapabilities()).supportsVideo;
    } catch (_) {
      return false;
    }
  }

  File? _localFileFor(WallpaperDetailLoaded state) {
    final File? file = widget.localFile;
    if (file == null || state.variants == null) return file;
    _openedVariantId ??= state.entity.id;
    return state.entity.id == _openedVariantId ? file : null;
  }

  Future<void> _addVariant(BuildContext context, WallpaperDetailLoaded state, PrismWallpaper wall) async {
    final String? docId = wall.firestoreDocumentId;
    if (docId == null) return;
    unawaited(
      analytics.track(WallpaperVariantUploadStartedEvent(wallId: wall.id, variantCount: state.variants?.length ?? 1)),
    );
    final router = context.router;
    final AppLocalizations l10n = context.l10n;
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (error, stackTrace) {
      logger.w('Variant image could not be picked', error: error, stackTrace: stackTrace);
      if (mounted) toasts.error(l10n.coreSomethingWentWrong);
      return;
    }
    if (picked == null || !mounted) return;
    unawaited(
      router.push(
        UploadWallRoute(
          image: File(picked.path),
          variantSeed: VariantSeed(
            wallDocId: docId,
            thumbnailUrl: WallpaperDisplaySource.of(state.entity).thumbnail,
            title: wall.title,
          ),
        ),
      ),
    );
  }

  void _openDesktopUpload(BuildContext context, WallpaperDetailLoaded state, PrismWallpaper wall, bool replace) {
    final String? docId = wall.firestoreDocumentId;
    if (docId == null) return;
    unawaited(analytics.track(DesktopUploadStartedEvent(wallId: wall.id, replace: replace)));
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) => DesktopUploadScreen(
            wallDocId: docId,
            wallId: wall.id,
            phoneThumbUrl: WallpaperDisplaySource.of(state.entity).thumbnail,
            wallTitle: wall.title ?? '',
            replace: replace,
          ),
        ),
      ),
    );
  }

  /// Shows "Tap to see it on your lock screen" on the first wall the user ever opens, for a few seconds.
  ///
  /// A wall with colour variants does not get it: a tap there shows the next colour (see [_onCardTap]), so the hint
  /// waits for a wall without them. The variants load after the wall, so its group id counts too.
  void _maybeShowImmersiveHint(WallpaperDetailLoaded state) {
    final bool inGroup = state.entity.maybeWhen(prism: (_, wall) => wall.variantGroupId != null, orElse: () => false);
    if (_hintChecked || !mounted || inGroup || state.variants != null) return;
    _hintChecked = true;
    if (_Immersion.read(context) == null || !getIt.isRegistered<SettingsLocalDataSource>()) return;
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    if (settings.get<bool>(_immersiveHintKey, defaultValue: false)) return;
    unawaited(settings.set(_immersiveHintKey, true));
    unawaited(analytics.track(const DetailImmersiveHintShownEvent()));
    setState(() => _hintVisible = true);
    _hintTimer = Timer(_immersiveHintTime, _hideHint);
  }

  void _hideHint() {
    _hintTimer?.cancel();
    if (mounted && _hintVisible) setState(() => _hintVisible = false);
  }

  /// A control that fades out, and leaves the semantics tree, while the wall is immersive.
  Widget _hiddenWhenImmersive(Widget child) {
    final _Immersion? immersion = _Immersion.maybeOf(context);
    if (immersion == null) return child;
    return IgnorePointer(
      ignoring: immersion.on,
      child: ExcludeSemantics(
        excluding: immersion.on,
        child: FadeTransition(opacity: immersion.controls, child: child),
      ),
    );
  }

  /// Whether a card this wide spans the screen. It then also runs up behind the status bar, as the wall will on the
  /// phone. A narrower card (a tablet, a landscape phone) keeps its four corners and starts under the bar.
  bool _reachesEdges(double cardWidth) => cardWidth >= MediaQuery.sizeOf(context).width - 0.5;

  /// The top of a card of size [card] on the page.
  double _cardTop(Size card) => _reachesEdges(card.width) ? 0 : _statusInset(context);

  /// The height of the status bar. Back and the preview button start under it.
  double _statusInset(BuildContext context) => app_state.notchSize ?? MediaQuery.paddingOf(context).top;

  @override
  Widget build(BuildContext context) {
    return BlocListener<WallpaperDetailBloc, WallpaperDetailState>(
      listener: (context, state) {
        if (state is WallpaperDetailError && (_FeedStep.maybeOf(context)?.active ?? true)) {
          _Immersion.read(context)?.exit();
        }
        if (state is WallpaperDetailError &&
            widget.localFile?.existsSync() == true &&
            ModalRoute.of(context)?.isCurrent == true) {
          context.router.replace(DownloadWallpaperRoute(source: WallpaperSource.downloaded, file: widget.localFile!));
          return;
        }
        if (state is WallpaperDetailLoaded && !state.recommendations.started) {
          _loadMoreRecommendations();
        }
        if (state is WallpaperDetailLoaded) _observeLoaded(state);
        if (state is WallpaperDetailLoaded && widget.openFolderSheet && !_folderSheetOpened) {
          _folderSheetOpened = true;
          final FavouriteWallEntity wall = FavouriteWallEntity.fromFeedItem(state.entity);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(showFolderSheet(context, wall));
          });
        }
        if (state is WallpaperDetailLoaded && state.variants != null) _warmVariants(state.variants!);
        if (state is WallpaperDetailLoaded && !state.panelCollapsed && _revealDetails) {
          _revealDetails = false;
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToDetails());
        }
      },
      child: BlocBuilder<WallpaperDetailBloc, WallpaperDetailState>(
        builder: (context, state) {
          final entity = widget.entity;
          return switch (state) {
            // Keep the destination Hero mounted while Prism resolves its canonical access policy.
            WallpaperDetailInitial() || WallpaperDetailLoading() when entity != null => _buildLoadedState(
              context,
              WallpaperDetailLoaded(entity: entity),
              canonicalLoading: true,
            ),
            WallpaperDetailInitial() || WallpaperDetailLoading() => _buildLoadingState(state),
            WallpaperDetailLoaded() => _buildLoadedState(context, state),
            WallpaperDetailError() => _buildErrorState(state),
          };
        },
      ),
    );
  }

  Widget _buildLoadingState(WallpaperDetailState state) {
    if ((widget.wallId, widget.source) case (final String id, final WallpaperSource source)) {
      _beginImageLoadTracking(id, source);
    }
    final localFile = widget.localFile;
    final thumbnail = normalizeWallpaperThumbnailUrl(
      (state is WallpaperDetailLoading ? state.thumbnailUrl : widget.thumbnailUrl) ?? widget.entity?.thumbnailUrl ?? '',
    );
    final Size card = _cardSize(context, widget.entity?.wallpaperCore);
    _setCardTarget(card);
    final Widget image;
    if (localFile != null) {
      image = ProgressiveWallpaperImage(
        display: WallpaperDisplaySource(thumbnail: '', full: localFile.path),
        decodeBox: card,
        onPictureSize: _onPictureSize,
        onError: () => _reportImageLoadResult(result: BinaryResultValue.failure),
        errorBuilder: (_, _) =>
            GlintState(kind: GlintStateKind.error, title: context.l10n.wallpaperDownloadedWallpaperUnavailable),
      );
    } else if (thumbnail.isNotEmpty) {
      image = ProgressiveWallpaperImage(
        display: _routeDisplay(thumbnail),
        decodeBox: card,
        onPictureSize: _onPictureSize,
        onError: () => _reportImageLoadResult(result: BinaryResultValue.failure),
      );
    } else {
      image = GlintState(kind: GlintStateKind.loading, title: context.l10n.wallpaperLoadingWallpaper);
    }
    final Widget content = SafeArea(
      top: false,
      bottom: false,
      // Scrolls rather than overflowing a short or split-screen window.
      child: SingleChildScrollView(
        child: Column(
          children: [
            AnimatedBuilder(
              animation: _shapeMorph,
              child: _withHero(image),
              builder: (context, child) => Padding(
                padding: EdgeInsets.fromLTRB(_cardInset, _cardTopShown, _cardInset, 0),
                child: SizedBox.fromSize(size: _cardShown, child: child),
              ),
            ),
            _panelColumn(_buildPendingDetails()),
          ],
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _shapeMorph,
      child: content,
      builder: (context, child) => Scaffold(body: Stack(children: [child!, ..._pinnedChrome(state, _cardShown)])),
    );
  }

  /// Back and, once the wallpaper is ready, the clock. Both stay in the top corners of the card while the page
  /// scrolls under them, on a dark scrim that reads over any wallpaper. Once the card scrolls away ([header]), back
  /// becomes a plain button in the solid header and the clock hides, so neither sits on the actions. [headerAction]
  /// takes the clock's corner in the header.
  List<Widget> _pinnedChrome(
    WallpaperDetailState state,
    Size card, {
    VoidCallback? onClock,
    Widget? headerAction,
    Widget? headerThumb,
    bool header = false,
  }) {
    final EdgeInsets padding = MediaQuery.paddingOf(context);
    final double top = _statusInset(context) + _chromePad;
    // A narrowed card is centred, so its corners sit in from the side insets.
    final double centring = max(0.0, (_availableCardWidth(context) - card.width) / 2);
    final String backTooltip = MaterialLocalizations.of(context).backButtonTooltip;
    void back() {
      _trackAction(state, AnalyticsActionValue.backTapped);
      Navigator.pop(context);
    }

    return [
      PositionedDirectional(
        start: padding.left + _cardInset + centring + _chromePad,
        top: top,
        child: _hiddenWhenImmersive(
          // On the card Back sits deeper in the corner. It glides into the header as the header takes over.
          AnimatedPadding(
            padding: header
                ? EdgeInsets.zero
                : const EdgeInsetsDirectional.only(start: _chromeInset - _chromePad, top: _chromeInset - _chromePad),
            duration: context.motion(PrismDurations.fast),
            curve: PrismCurves.move,
            // The thumbnail rides in Back's row, a fixed gap after it, so the two never overlap while Back glides.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: context.motion(PrismDurations.fast),
                  switchInCurve: PrismCurves.enter,
                  switchOutCurve: PrismCurves.exitReverse,
                  child: header
                      ? SizedBox.square(
                          key: const ValueKey<String>('detail-header-back'),
                          dimension: _chromeSize,
                          child: OverflowBox(
                            maxWidth: kMinInteractiveDimension,
                            maxHeight: kMinInteractiveDimension,
                            child: PrismIconButton(
                              icon: PrismIcons.chevronLeft,
                              iconSize: 28,
                              tooltip: backTooltip,
                              onPressed: back,
                            ),
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey<String>('detail-card-back'),
                          child: _chromeButton(
                            icon: PrismIcons.chevronLeft,
                            iconSize: 28,
                            tooltip: backTooltip,
                            onPressed: back,
                          ),
                        ),
                ),
                // The wall, small, next to back once the card has scrolled away, so the similar walls keep their
                // source in view.
                if (headerThumb != null) ...[
                  const SizedBox(width: PrismSpace.xxs),
                  IgnorePointer(
                    ignoring: !header,
                    child: AnimatedScale(
                      scale: header ? 1 : 0.6,
                      duration: context.motion(PrismDurations.fast),
                      curve: PrismCurves.enter,
                      child: AnimatedOpacity(
                        key: const ValueKey<String>('detail-header-thumb'),
                        opacity: header ? 1 : 0,
                        duration: context.motion(PrismDurations.fast),
                        curve: PrismCurves.enter,
                        // "^" carries this action for a screen reader.
                        child: ExcludeSemantics(
                          child: GestureDetector(onTap: _backToWall, child: headerThumb),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      if (onClock != null)
        PositionedDirectional(
          end: padding.right + _cardInset + centring + _chromeInset,
          top: _statusInset(context) + _chromeInset,
          child: _hiddenWhenImmersive(
            IgnorePointer(
              ignoring: header,
              child: ExcludeSemantics(
                excluding: header,
                child: AnimatedOpacity(
                  key: const ValueKey<String>('detail-clock'),
                  opacity: header ? 0 : 1,
                  duration: context.motion(PrismDurations.fast),
                  curve: PrismCurves.enter,
                  child: Builder(
                    builder: (context) {
                      final double previewRoom = card.width - 2 * _chromeInset - _chromeSize - PrismSpace.xs;
                      final bool showLabel = previewRoom >= 72;
                      return _chromeButton(
                        icon: PrismIcons.smartphone,
                        iconSize: 18,
                        label: showLabel ? context.l10n.accountPreview : null,
                        tooltip: context.l10n.wallpaperPreviewOnScreen,
                        maxWidth: showLabel ? previewRoom : null,
                        onPressed: onClock,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      if (headerAction != null)
        PositionedDirectional(
          // Ends on the page margin, like Save in the action bar.
          end: padding.right + centring + _sheetHPad,
          top: top,
          height: _chromeSize,
          // Built only under the header, so the page never holds two primary actions.
          child: _hiddenWhenImmersive(
            IgnorePointer(
              ignoring: !header,
              child: ExcludeSemantics(
                excluding: !header,
                child: AnimatedSwitcher(
                  duration: context.motion(PrismDurations.fast),
                  switchInCurve: PrismCurves.enter,
                  switchOutCurve: PrismCurves.exitReverse,
                  child: header
                      ? Center(key: const ValueKey<String>('detail-header-action'), child: headerAction)
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// Chrome fades in smoothly with the route animation without locking out taps during entrance.
  Widget _landed(Widget child) {
    final Animation<double>? opacity = context.reduceMotion ? null : _chromeOpacity;
    if (opacity == null) return child;
    return FadeTransition(opacity: opacity, child: child);
  }

  /// The wall as a small rounded square for the solid header, or null with no picture to show.
  Widget? _headerThumb(WallpaperDetailState state) {
    final FeedItemEntity? entity = state is WallpaperDetailLoaded ? state.entity : widget.entity;
    final String thumbnail = entity == null ? '' : WallpaperDisplaySource.of(entity).thumbnail;
    final File? file = state is WallpaperDetailLoaded ? _localFileFor(state) : widget.localFile;
    final ImageProvider? picture = thumbnail.isNotEmpty
        ? CachedNetworkImageProvider(thumbnail, cacheManager: PrismImageCache.instance)
        : file != null
        ? FileImage(file)
        : null;
    if (picture == null) return null;
    final int decode = (_thumbSize * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(PrismRadius.sm)),
      child: Image(
        image: ResizeImage(picture, width: decode, policy: ResizeImagePolicy.fit),
        width: _thumbSize,
        height: _thumbSize,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.square(dimension: _thumbSize),
      ),
    );
  }

  Widget _chromeButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    double iconSize = 22,
    String? label,
    double? maxWidth,
  }) {
    final Color scrim = Theme.of(context).colorScheme.scrim.withValues(alpha: 0.55);
    if (label != null) {
      // A labelled pill says what it does. The tooltip keeps the longer name for a long press; a screen reader hears
      // it once, as the label.
      final Widget button = TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: iconSize),
        label: Text(label, semanticsLabel: tooltip, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: TextButton.styleFrom(
          backgroundColor: scrim,
          foregroundColor: PrismColors.onPrimary,
          textStyle: PrismTextStyles.rowTitle(context),
          minimumSize: const Size.square(_chromeSize),
          padding: const EdgeInsetsDirectional.only(start: PrismSpace.sm, end: PrismSpace.md),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const StadiumBorder(),
        ),
      );
      return PressScale(
        child: Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5,
            child: maxWidth == null
                ? button
                : ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: button,
                  ),
          ),
        ),
      );
    }
    return PressScale(
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: iconSize),
        color: PrismColors.onPrimary,
        style: IconButton.styleFrom(
          backgroundColor: scrim,
          minimumSize: const Size.square(_chromeSize),
          fixedSize: const Size.square(_chromeSize),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const CircleBorder(),
        ),
      ),
    );
  }

  /// The card. From a tile it is the Hero that flies in, and the route grows the page out of the tile with it.
  Widget _withHero(Widget image) {
    final Animation<double> immersion = _Immersion.maybeOf(context)?.progress ?? kAlwaysDismissedAnimation;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[immersion, _shapeMorph]),
      child: image,
      builder: (context, image) {
        // Immersive, the card loses its corners as it fills the screen.
        final double radius = lerpDouble(_cardRadius, 0, immersion.value)!;
        // A card that reaches the top of the screen is round at the bottom only.
        final Size? from = _morphFrom;
        final double topTo = _reachesEdges(_cardTarget?.width ?? 0) ? 0 : radius;
        final double topRadius = from == null
            ? topTo
            : lerpDouble(_reachesEdges(from.width) ? 0 : radius, topTo, PrismCurves.move.transform(_shapeMorph.value))!;
        if (widget.heroTag == null) {
          return ClipRRect(
            borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius), bottom: Radius.circular(radius)),
            child: image,
          );
        }
        return HeroMode(
          enabled: !context.reduceMotion,
          child: WallpaperDetailHero(
            key: _cardHeroKey,
            tag: widget.heroTag!,
            radius: radius,
            topRadius: topRadius,
            image: image!,
          ),
        );
      },
    );
  }

  /// The wall this route was opened for, before its entity loads.
  WallpaperDisplaySource _routeDisplay(String thumbnail) {
    final FeedItemEntity? entity = widget.entity;
    if (entity != null) return WallpaperDisplaySource.of(entity);

    final String? id = widget.wallId;
    final WallpaperSource source = widget.source ?? WallpaperSource.prism;
    if (id == null || id.isEmpty) return const WallpaperDisplaySource(thumbnail: '', full: '');
    final String safeThumbnail = source == WallpaperSource.prism && !isSafePrismThumbnailUrl(thumbnail)
        ? ''
        : thumbnail;
    return WallpaperDisplaySource.forWall(id: id, source: source, thumbnail: safeThumbnail);
  }

  Widget _buildErrorState(WallpaperDetailError state) {
    final theme = Theme.of(context);
    final thumbnailUrl = normalizeWallpaperThumbnailUrl(state.thumbnailUrl ?? '');
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (thumbnailUrl.isNotEmpty) ProgressiveWallpaperImage(display: _routeDisplay(thumbnailUrl)),
          Container(color: theme.primaryColor.withValues(alpha: thumbnailUrl.isEmpty ? 1 : 0.8)),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: GlintState(
                    kind: GlintStateKind.error,
                    title: context.l10n.wallpaperOpenError,
                    body: switch (state.failure) {
                      WallpaperDetailLoadFailure.notFound => context.l10n.wallpaperDetailNotFound,
                      WallpaperDetailLoadFailure.unavailable => context.l10n.wallpaperCheckConnection,
                    },
                    actionLabel: context.l10n.wallpaperTryAgain,
                    onAction: () {
                      _pendingImageLoadRetry = true;
                      _imageLoadWallKey = null;
                      _imageLoadIsRetry = true;
                      _imageLoadReported = false;
                      _imageLoadWatch = Stopwatch()..start();
                      _loadWallpaper(context);
                    },
                  ),
                ),
                PrismButton(
                  label: context.l10n.wallpaperGoBack,
                  variant: PrismButtonVariant.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(height: PrismSpace.md),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadedState(BuildContext context, WallpaperDetailLoaded state, {bool canonicalLoading = false}) {
    if (!canonicalLoading && !_hintChecked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowImmersiveHint(state));
    }
    final _FeedStep? feed = _FeedStep.maybeOf(context);
    final _Immersion? immersion = _Immersion.maybeOf(context);
    final bool immersive = immersion?.on ?? false;
    final Animation<double> progress = immersion?.progress ?? kAlwaysDismissedAnimation;
    final EdgeInsets safePadding = MediaQuery.paddingOf(context);
    final Size screen = MediaQuery.sizeOf(context);
    final theme = Theme.of(context);
    final Size card = _cardSize(context, state.entity.wallpaperCore);
    _setCardTarget(card);
    final double statusInset = _statusInset(context);
    // The page takes a little of the wall's colour once the palette arrives.
    final Color? accent = state.paletteLoading ? null : state.accent;
    final Color page = accent == null
        ? theme.scaffoldBackgroundColor
        : Color.alphaBlend(
            accent.withValues(alpha: theme.brightness == Brightness.dark ? 0.10 : 0.06),
            theme.scaffoldBackgroundColor,
          );
    return AnimatedBuilder(
      animation: _shapeMorph,
      builder: (context, child) {
        final Size shownCard = _cardShown;
        // The status-bar icons sit about half way down the inset. The card is under them from when its top edge
        // passes them until its bottom edge does. These thresholds follow the visible card through its morph.
        final double cardTop = _cardTopShown;
        _imageStatusStart = cardTop - statusInset / 2;
        _imageStatusEnd = cardTop + shownCard.height - statusInset / 2;
        _imageBehindStatusBar = _imageUnderStatusBar(_scroll.hasClients ? _scroll.offset : 0);
        _headerShown = _headerOver();
        final Brightness onPage = onColor(theme.scaffoldBackgroundColor) == Colors.black
            ? Brightness.dark
            : Brightness.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: edgeToEdgeOverlayStyle(
            // Over the wall the icons are white on a shade. No single colour reads on a wall that is light on one side
            // and dark on the other. The navigation bar always sits on the page.
            statusBarIconBrightness: _imageBehindStatusBar && !_headerShown ? Brightness.light : onPage,
            systemNavigationBarIconBrightness: onPage,
          ),
          child: child!,
        );
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: Stack(
          children: [
            Positioned.fill(
              child: _PageTint(key: const ValueKey<String>('detail-page-tint'), color: page),
            ),
            Positioned.fill(
              child: AbsorbPointer(
                absorbing: canonicalLoading,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (canonicalLoading) return false;
                    if (notification is ScrollStartNotification && notification.depth == 0) {
                      _swipeFromTop = notification.dragDetails != null && notification.metrics.pixels <= 1;
                    }
                    if ((notification is ScrollStartNotification || notification is ScrollEndNotification) &&
                        notification.depth == 0) {
                      _snapTarget = null;
                    }
                    if (notification is ScrollStartNotification) {
                      _panelScrollInProgress = true;
                    } else if (notification is ScrollEndNotification) {
                      _panelScrollInProgress = false;
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    key: PageStorageKey<Object>(_recommendationHeroScope),
                    controller: _scroll,
                    // Immersive, the wall is the whole page.
                    physics: immersive ? const NeverScrollableScrollPhysics() : _similarPhysics,
                    slivers: [
                      // Immersive, the card grows to the whole screen.
                      AnimatedBuilder(
                        animation: Listenable.merge(<Listenable>[progress, _shapeMorph]),
                        child: _buildImageBody(
                          context,
                          state.paletteLoading,
                          state,
                          canonicalLoading: canonicalLoading,
                        ),
                        builder: (context, body) => SliverPadding(
                          padding: EdgeInsets.lerp(
                            EdgeInsets.fromLTRB(
                              safePadding.left + _cardInset,
                              _cardTopShown,
                              safePadding.right + _cardInset,
                              0,
                            ),
                            EdgeInsets.zero,
                            progress.value,
                          )!,
                          sliver: SliverToBoxAdapter(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: SizedBox.fromSize(
                                size: Size.lerp(_cardShown, screen, progress.value),
                                child: body,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SliverIgnorePointer(
                        ignoring: immersive,
                        sliver: SliverFadeTransition(
                          opacity: immersion?.controls ?? kAlwaysCompleteAnimation,
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              if (!canonicalLoading)
                                if (state.variants case final VariantGroup group)
                                  SliverToBoxAdapter(
                                    child: SafeArea(
                                      top: false,
                                      bottom: false,
                                      child: _panelColumn(
                                        Padding(
                                          padding: const EdgeInsetsDirectional.only(
                                            start: _sheetHPad,
                                            end: _sheetHPad,
                                            top: PrismSpace.xs,
                                          ),
                                          child: FeatureHint(
                                            id: HintId.variantDots,
                                            child: VariantDots(
                                              group: group,
                                              selected: state.variantIndex,
                                              onSelect: (index) =>
                                                  _selectVariant(state, index, VariantSwitchSourceValue.dot),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              // Under the solid header its primary action moves up there, so the bar fades. It stays
                              // in the tree: the header's Set opens the Set screen through this bar's button.
                              SliverToBoxAdapter(
                                key: const ValueKey<String>('detail-actions-row'),
                                child: SafeArea(
                                  top: false,
                                  bottom: false,
                                  child: AnimatedBuilder(
                                    animation: _shapeMorph,
                                    // While Prism confirms the wall, its known favourite count shows among bones.
                                    child: _panelColumn(
                                      _settle(
                                        canonicalLoading,
                                        canonicalLoading
                                            ? _buildPendingActionBar(context, state)
                                            : _landed(_buildActionBar(context, state)),
                                      ),
                                    ),
                                    builder: (context, bar) => IgnorePointer(
                                      ignoring: _headerOver(),
                                      child: AnimatedOpacity(
                                        key: const ValueKey<String>('detail-action-bar'),
                                        opacity: _headerOver() ? 0 : 1,
                                        duration: context.motion(PrismDurations.fast),
                                        curve: PrismCurves.enter,
                                        child: bar,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SliverToBoxAdapter(
                                key: const ValueKey<String>('detail-swatches-row'),
                                child: SafeArea(
                                  top: false,
                                  bottom: false,
                                  child: _fadeBeforeHeader(
                                    _panelColumn(
                                      _settle(
                                        canonicalLoading,
                                        canonicalLoading
                                            ? _buildPendingColorBar(context, state.entity)
                                            : _buildColorBar(context, state),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Creator, source and title are known from the tile, so they show from the first frame.
                              SliverToBoxAdapter(
                                key: const ValueKey<String>('detail-summary-row'),
                                child: SafeArea(
                                  top: false,
                                  bottom: false,
                                  child: _panelColumn(_buildSummary(context, state)),
                                ),
                              ),
                              if (!canonicalLoading) ...[
                                if (!state.panelCollapsed)
                                  SliverToBoxAdapter(
                                    child: SafeArea(
                                      top: false,
                                      bottom: false,
                                      child: _panelColumn(
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            _buildMetadataRow(context, state.entity, state),
                                            ..._buildPanelExtras(context, state),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                SliverToBoxAdapter(key: _similarKey, child: const SizedBox.shrink()),
                                WallpaperRecommendations(
                                  state: state.recommendations,
                                  heroScope: _recommendationHeroScope,
                                  onLoadMore: _loadMoreRecommendations,
                                  onOpen: (item, hero, feed) {
                                    final int pos = state.recommendations.items.indexWhere(
                                      (w) => w.id == item.id && w.source == item.source,
                                    );
                                    unawaited(
                                      analytics.track(
                                        SimilarWallTappedEvent(
                                          sourceItemId: state.entity.id,
                                          itemId: item.id,
                                          provider: item.source.name,
                                          position: pos < 0 ? 0 : pos,
                                        ),
                                      ),
                                    );
                                    context.router.push(
                                      WallpaperDetailRoute(
                                        entity: item,
                                        thumbnailUrl: item.thumbnailUrl,
                                        heroTag: hero,
                                        feed: feed,
                                      ),
                                    );
                                  },
                                ),
                                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (canonicalLoading && feed != null)
              AnimatedBuilder(animation: _shapeMorph, builder: (context, _) => _feedSwipeOverlay(feed, _cardShown)),
            // It stays at the top while the wall scrolls under it, and goes when the icons leave the wall.
            AnimatedBuilder(
              animation: _shapeMorph,
              builder: (context, _) => Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: statusInset * 1.6,
                child: _hiddenWhenImmersive(
                  IgnorePointer(
                    child: AnimatedOpacity(
                      key: const ValueKey<String>('detail-status-shade'),
                      opacity: _imageBehindStatusBar && !_headerShown ? 1 : 0,
                      duration: context.motion(PrismDurations.fast),
                      curve: PrismCurves.enter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              theme.colorScheme.scrim.withValues(alpha: _statusShadeAlpha),
                              theme.colorScheme.scrim.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // A solid bar under the status bar once the card has scrolled away, so nothing draws over the actions.
            AnimatedBuilder(
              animation: _shapeMorph,
              builder: (context, _) => Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: statusInset + _headerHeight,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    key: const ValueKey<String>('detail-header'),
                    opacity: _headerOver() ? 1 : 0,
                    duration: context.motion(PrismDurations.fast),
                    curve: PrismCurves.enter,
                    child: _PageTint(
                      color: page,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: theme.colorScheme.onSurface.withValues(alpha: 0.08), width: 0.5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _shapeMorph,
              builder: (context, _) => _landed(
                Stack(
                  children: _pinnedChrome(
                    state,
                    _cardShown,
                    header: _headerOver(),
                    headerThumb: _headerThumb(state),
                    headerAction: canonicalLoading || _noOriginal(state)
                        ? null
                        : _headerSave?.call() ??
                              PrismButton(
                                label: context.l10n.wallpaperSet,
                                size: PrismButtonSize.compact,
                                onPressed: () => unawaited(_openSet('detail_header')),
                              ),
                    onClock: canonicalLoading
                        ? null
                        : () async {
                            PrismHaptics.tap();
                            // iOS opens a passive preview; its Save button has its own sign-in guard. A wall with
                            // nothing to set opens the same preview on Android.
                            final bool canSet = !hideSetWallpaperUi && !_noOriginal(state);
                            if (canSet && (!await requireSignedInAction(context) || !context.mounted)) {
                              return;
                            }
                            final entity = state.entity;
                            _actedOn(entity);
                            _trackAction(state, AnalyticsActionValue.clockOverlayOpened);
                            if (canSet) {
                              unawaited(_openSet('wallpaper_preview'));
                              return;
                            }
                            final display = WallpaperDisplaySource.of(entity);
                            pushClockPreview(
                              context,
                              link: _localFileFor(state)?.path ?? display.bestLink,
                              file: _localFileFor(state) != null,
                              wallpaperId: entity.id,
                              wallpaperSource: entity.source,
                              thumbnailUrl: display.thumbnail,
                              tint: state.tint,
                              saveAction: _saveAction,
                              spatialMapUrl: spatialOf(entity)?.mapUrl,
                              depthTier: depthTierOf(entity),
                              spatial: spatialOf(entity),
                              livePhotoAction: isDuoWallpaper(entity) || _liveOf(entity) != null || _noOriginal(state)
                                  ? null
                                  : (previewContext, preview) => _openLivePhoto(previewContext, state, preview),
                              duoReveal: isDuoWallpaper(entity),
                              allowDuo: isLandscapeWallpaper(entity.wallpaperCore),
                            );
                          },
                  ),
                ),
              ),
            ),
            // "^": while the similar walls fill the screen, one glass button goes back up to the wall.
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md,
              child: ValueListenableBuilder<bool>(
                valueListenable: _similarFocus,
                builder: (context, focus, _) => Center(
                  child: IgnorePointer(
                    ignoring: !focus,
                    child: ExcludeSemantics(
                      excluding: !focus,
                      child: AnimatedScale(
                        scale: focus ? 1 : 0.8,
                        duration: context.motion(PrismDurations.fast),
                        curve: PrismCurves.enter,
                        child: AnimatedOpacity(
                          key: const ValueKey<String>('detail-back-to-wall'),
                          opacity: focus ? 1 : 0,
                          duration: context.motion(PrismDurations.fast),
                          curve: PrismCurves.enter,
                          child: PrismIconButton(
                            icon: PrismIcons.keyboardArrowUp,
                            tooltip: context.l10n.navigationScrollToTop,
                            glass: true,
                            onPressed: _backToWall,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _feedSwipeOverlay(_FeedStep feed, Size card) {
    final EdgeInsets padding = MediaQuery.paddingOf(context);
    final double start = padding.left + _cardInset + max(0, (_availableCardWidth(context) - card.width) / 2);
    final Rect cardRect = Rect.fromLTWH(start, _cardTopShown, card.width, card.height);
    final Rect screen = Offset.zero & MediaQuery.sizeOf(context);
    final Animation<double> progress = _Immersion.maybeOf(context)?.progress ?? kAlwaysDismissedAnimation;
    // Over the card, or the whole screen while immersive. Positioned in its own Stack so it can follow the card.
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: progress,
        child: _cardSemantics(
          feed,
          child: _FeedDragSurface(feed: feed, onTap: _toggleImmersive, child: const SizedBox.expand()),
        ),
        builder: (context, child) => Stack(
          children: [Positioned.fromRect(rect: Rect.lerp(cardRect, screen, progress.value)!, child: child!)],
        ),
      ),
    );
  }

  /// What a screen reader hears on the card, with actions to hide or show the controls and to step through the feed.
  Widget _cardSemantics(_FeedStep? feed, {required Widget child, WallpaperDetailLoaded? state}) {
    final VariantGroup? variants = state?.variants;
    final _Immersion? immersion = _Immersion.maybeOf(context);
    final String? immersiveAction = immersion == null
        ? null
        : immersion.on
        ? context.l10n.wallpaperShowPreviewControls
        : context.l10n.wallpaperHidePreviewControls;
    void toggle() {
      _hideHint();
      immersion?.toggle(ImmersiveToggleSourceValue.semantics);
    }

    return Semantics(
      label: context.l10n.wallpaperImageSemanticLabel,
      hint: context.l10n.wallpaperImageSemanticHint,
      onTap: immersion == null ? null : toggle,
      onTapHint: immersiveAction,
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        if (immersiveAction != null) CustomSemanticsAction(label: immersiveAction): toggle,
        if (state != null && variants != null)
          CustomSemanticsAction(label: context.l10n.wallVariantNextHint): () =>
              _selectVariant(state, (state.variantIndex + 1) % variants.length, VariantSwitchSourceValue.tap),
        if (feed != null && feed.hasPrevious)
          CustomSemanticsAction(label: context.l10n.wallpaperPreviousInFeed): () => feed.step(-1),
        if (feed != null && feed.hasNext)
          CustomSemanticsAction(label: context.l10n.wallpaperNextInFeed): () => feed.step(1),
      },
      child: child,
    );
  }

  /// The rows under the card keep to the panel width on a tablet, as the details panel did.
  Widget _panelColumn(Widget child) => PrismMaxWidth(maxWidth: PrismLayout.panelWidth, child: child);

  double _availableCardWidth(BuildContext context) =>
      max(0.0, MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - 2 * _cardInset);

  /// Card size: the wallpaper's own shape across the width, up to [_maxCardShare] of the screen height. A taller
  /// wallpaper fills the card and crops at the top and bottom. The clock preview shows it whole.
  ///
  /// As on Pinterest, the shape comes before the pixels: the opener's [WallpaperDetailScreen.aspectRatio], then the
  /// size on the wallpaper it passed, then the size on the loaded wallpaper, then the painted picture, then 9:16.
  Size _cardSize(BuildContext context, WallpaperCore? core) {
    final viewport = MediaQuery.sizeOf(context);
    final ratio =
        _validAspect(widget.aspectRatio) ??
        _coreAspect(widget.entity?.wallpaperCore) ??
        _coreAspect(core) ??
        _pictureAspect ??
        9 / 16;
    final maxHeight = viewport.height * _maxCardShare;
    final cardWidth = min(
      min(_availableCardWidth(context), PrismLayout.panelWidth),
      maxHeight * max(ratio, _widestCardAspect),
    );
    // A card behind the status bar is that much taller, so the part under the bar costs the picture nothing.
    final double behindBar = _reachesEdges(cardWidth) ? _statusInset(context) : 0;
    return Size(cardWidth, min(cardWidth / ratio, maxHeight) + behindBar);
  }

  static double? _validAspect(double? ratio) => ratio != null && ratio.isFinite && ratio > 0 ? ratio : null;

  /// Width over height from the wallpaper's size or resolution, or null when it has neither.
  static double? _coreAspect(WallpaperCore? core) {
    final width = core?.width;
    final height = core?.height;
    if (width != null && height != null && width > 0 && height > 0) return width / height;
    final parts = core?.resolution?.toLowerCase().split('x');
    if (parts == null || parts.length != 2) return null;
    final double? w = double.tryParse(parts[0].trim());
    final double? h = double.tryParse(parts[1].trim());
    return w == null || h == null || h == 0 ? null : _validAspect(w / h);
  }

  void _onPictureSize(Size size, [FeedItemEntity? entity]) {
    if (!mounted || size.isEmpty) return;
    _reportImageLoadResult(result: BinaryResultValue.success, entityOverride: entity);
    final double aspect = size.width / size.height;
    final double? known = _pictureAspect;
    if (known != null && (known - aspect).abs() < 0.01) return;
    setState(() => _pictureAspect = aspect);
  }

  Size get _cardShown {
    final Size? from = _morphFrom;
    final Size target = _cardTarget!;
    final Size size = from == null ? target : Size.lerp(from, target, PrismCurves.move.transform(_shapeMorph.value))!;
    final double maxWidth = min(_availableCardWidth(context), PrismLayout.panelWidth);
    return Size(min(size.width, maxWidth), size.height);
  }

  /// The card's top offset as it currently renders, easing smoothly across narrow/edge-to-edge morphs and staying
  /// fixed while a new target is deferred during a Hero flight.
  double get _cardTopShown {
    final Size? from = _morphFrom;
    final Size target = _cardTarget!;
    if (from == null) return _cardTop(target);
    return lerpDouble(_cardTop(from), _cardTop(target), PrismCurves.move.transform(_shapeMorph.value))!;
  }

  void _setCardTarget(Size target) {
    final Size? previous = _cardTarget;
    if (previous == target) {
      // A target deferred earlier in this route animation is stale once the shown target is back.
      _deferredCardTarget = null;
      if (context.reduceMotion && _morphFrom != null) {
        _shapeMorph.stop(canceled: false);
        _morphFrom = null;
        _shapeMorph.value = 1;
      }
      return;
    }

    final AnimationStatus routeStatus = _routeAnimation?.status ?? AnimationStatus.completed;
    if (previous != null &&
        !context.reduceMotion &&
        (routeStatus == AnimationStatus.forward || routeStatus == AnimationStatus.reverse)) {
      _deferredCardTarget = target;
      _pauseShapeMorph();
      return;
    }

    final Size? shown = previous == null ? null : _cardShown;
    _startShapeMorph(shown, target);
  }

  void _startShapeMorph(Size? from, Size target) {
    _cardTarget = target;
    _deferredCardTarget = null;
    _morphPaused = false;
    if (from == null || context.reduceMotion) {
      _morphFrom = null;
      _shapeMorph.value = 1;
    } else {
      _morphFrom = from;
      _shapeMorph
        ..duration = PrismDurations.base
        ..forward(from: 0);
    }
  }

  /// Placeholders in the shape of the actions and summary while Prism confirms the wallpaper, so nothing jumps when
  /// they arrive.
  Widget _buildPendingDetails() {
    return Semantics(
      label: context.l10n.wallpaperLoadingWallpaper,
      child: ExcludeSemantics(
        child: PrismSkeleton(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_sheetHPad, PrismSpace.sm, _sheetHPad, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    PrismBone.circle(size: 26),
                    SizedBox(width: PrismSpace.lg),
                    PrismBone.circle(size: 26),
                    SizedBox(width: PrismSpace.lg),
                    PrismBone.circle(size: 26),
                    Spacer(),
                    PrismBone(width: 88, height: 46, radius: PrismRadius.md),
                  ],
                ),
                const SizedBox(height: PrismSpace.lg),
                Row(
                  children: [
                    for (int i = 0; i < 4; i++) ...[
                      const PrismBone.circle(size: _swatchSize),
                      const SizedBox(width: PrismSpace.xs),
                    ],
                  ],
                ),
                const SizedBox(height: PrismSpace.lg),
                const PrismBone(width: 120),
                const SizedBox(height: PrismSpace.xs),
                const PrismBone(width: 200, height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The action bar while Prism confirms the wall: the heart and its known count, and bones for the actions that wait
  /// on the wall's access. As tall as [WallpaperActionBar], so the rows under it stay put when it crossfades.
  Widget _buildPendingActionBar(BuildContext context, WallpaperDetailLoaded state) {
    final FeedItemEntity entity = state.entity;
    final Color muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);
    WallpaperBarAction icon(IconData icon) => WallpaperBarAction(
      label: '',
      child: SizedBox.square(dimension: 50, child: Icon(icon, size: 24, color: muted)),
    );
    // About the room Edit, Download and the button take, so the bar gets its second line on the same screens.
    final double end =
        (hideSetWallpaperUi ? 50 : 100) + 40 + MediaQuery.textScalerOf(context).scale(hideSetWallpaperUi ? 105 : 26);
    // The icons are known from the tile, so they show muted where the real ones land. Only Save waits.
    return Padding(
      key: const ValueKey<String>('detail-pending-actions'),
      padding: const EdgeInsetsDirectional.only(end: _sheetHPad - 8),
      child: WallpaperActionBar.layout(
        actions: [
          WallpaperBarAction(
            label: '',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 53, child: Icon(PrismIcons.favorite, size: 28, color: muted)),
                ..._favouriteCount(context, entity),
              ],
            ),
          ),
          if (_commentsWall(entity) != null) icon(PrismIcons.chatBubble),
          icon(PrismIcons.iosShare),
          if (_remixSeedOf(state) != null) icon(PrismIcons.autoAwesome),
        ],
        primary: WallpaperBarAction(
          label: '',
          child: SizedBox(
            width: end,
            height: 50,
            child: const Align(
              alignment: AlignmentDirectional.centerEnd,
              child: PrismSkeleton(child: PrismBone(width: 88, height: 40, radius: PrismRadius.md)),
            ),
          ),
        ),
      ),
    );
  }

  /// The swatches while Prism confirms the wall: the untouched wall is known, its palette is not yet.
  Widget _buildPendingColorBar(BuildContext context, FeedItemEntity entity) => Padding(
    padding: const EdgeInsetsDirectional.only(start: _sheetHPad - (_swatchTarget - _swatchSize) / 2),
    child: Row(
      children: [
        _buildColorSwatch(
          context: context,
          thumbnailUrl: WallpaperDisplaySource.of(entity).thumbnail,
          localFile: widget.localFile,
          color: null,
          isSelected: true,
          onTap: null,
          onLongPress: null,
        ),
        PrismSkeleton(
          child: Row(
            children: [
              for (int i = 0; i < 3; i++)
                const SizedBox.square(
                  dimension: _swatchTarget,
                  child: Center(child: PrismBone.circle(size: _swatchSize)),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  /// The published favourite total beside the heart, shown compact like the stats rows ("12.3K") and read as
  /// "12,345 favourites". An invalid or unknown total stays hidden.
  List<Widget> _favouriteCount(BuildContext context, FeedItemEntity entity) {
    final TextStyle countStyle = PrismTextStyles.rowTitle(context).copyWith(fontWeight: FontWeight.w500);
    final NumberFormat compactCount = NumberFormat.compact(locale: context.l10n.localeName)..maximumFractionDigits = 1;
    Widget count(int count) => count < 0
        ? const SizedBox.shrink()
        : Semantics(
            container: true,
            label: context.l10n.wallpaperFavouriteCount(count),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: PrismSpace.xxs),
                child: Text(compactCount.format(count), style: countStyle),
              ),
            ),
          );
    return entity.when(
      prism: (_, wall) => [PrismFavouriteCount(id: wall.id, builder: (_, total) => count(total))],
      wallhaven: (_, wall) => [if (wall.favorites ?? wall.core.favourites case final int total) count(total)],
      pexels: (_, _) => const <Widget>[],
    );
  }

  void _toggleDetails(BuildContext context, WallpaperDetailLoaded state) {
    if (_panelScrollInProgress || state.panelScrollInProgress) return;
    PrismHaptics.selection();
    _trackAction(state, AnalyticsActionValue.panelCollapseTapped);
    state.panelCollapsed ? _handlePanelOpened(context, state) : _handlePanelClosed(context, state);
  }

  /// Who made the wallpaper and where it is from, then its title and the details disclosure. A tap anywhere on it
  /// opens or closes the details.
  Widget _buildSummary(BuildContext context, WallpaperDetailLoaded state) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final FeedItemEntity entity = state.entity;
    final String name = WallCredit.of(entity).provenance == WallProvenance.studio
        ? WallCredit.studioName
        : entity.wallpaperCore.authorName?.trim() ?? '';
    final String? creator = name.isEmpty || name.contains('@') ? null : name;
    final String provider = entity.source == WallpaperSource.wallhaven
        ? context.l10n.wallpaperProviderWallhaven
        : entity.source.legacyProviderString;
    final String photo = entity.maybeWhen(prism: (_, wall) => wall.core.authorPhoto?.trim(), orElse: () => null) ?? '';
    final String title = entity.maybeWhen(prism: (_, wall) => wall.title?.trim(), orElse: () => null) ?? '';
    // "Wallpaper by Ana" only repeats the creator line above it, so the fallback title shows only without a creator.
    final bool showTitle = title.isNotEmpty || creator == null;
    return InkWell(
      key: _summaryKey,
      onTap: () => _toggleDetails(context, state),
      child: Padding(
        // The toggle's visible box ends on the page margin. Its tap target reaches past it.
        padding: const EdgeInsets.fromLTRB(
          _sheetHPad,
          PrismSpace.xs,
          _sheetHPad - (kMinInteractiveDimension - _toggleSize) / 2,
          PrismSpace.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showTitle) ...[
                    Text(
                      wallpaperPreviewTitle(context.l10n, entity),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTextStyles.rowTitle(context).copyWith(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: PrismSpace.xxs + 2),
                  ],
                  Row(
                    children: [
                      PrismAvatar(url: photo, name: creator ?? provider, size: 22),
                      const SizedBox(width: PrismSpace.xs),
                      if (creator != null) ...[
                        Flexible(
                          child: Text(
                            creator,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTextStyles.body(context).copyWith(color: cs.onSurface),
                          ),
                        ),
                        const SizedBox(width: PrismSpace.xs),
                      ],
                      Flexible(
                        child: Text(
                          provider,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTextStyles.body(context),
                        ),
                      ),
                    ],
                  ),
                  ?_buildQualityLine(context, entity.wallpaperCore),
                ],
              ),
            ),
            IconButton(
              tooltip: state.panelCollapsed
                  ? context.l10n.wallpaperExpandDetails
                  : context.l10n.wallpaperCollapseDetails,
              onPressed: () => _toggleDetails(context, state),
              icon: AnimatedRotation(
                turns: state.panelCollapsed ? 0 : 0.5,
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.move,
                child: const Icon(PrismIcons.expandMore, size: 22),
              ),
              color: cs.onSurface,
              style: IconButton.styleFrom(
                backgroundColor: cs.onSurface.withValues(alpha: 0.08),
                fixedSize: const Size.square(_toggleSize),
                minimumSize: const Size.square(_toggleSize),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.padded,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(PrismRadius.xs + 2)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The wall's size in pixels and what it means on this phone. Null when the size is not known.
  Widget? _buildQualityLine(BuildContext context, WallpaperCore core) {
    final Size? size = wallpaperPixelSize(core);
    if (size == null) return null;
    final Size screen = _screenPixels(context);
    final bool low = isLowResolutionForScreen(core, screen);
    final String? verdict = low
        ? context.l10n.wallpaperLowResolutionScreen
        : isSharpOnScreen(core, screen)
        ? context.l10n.wallpaperSharpOnScreen
        : null;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey<String>('detail-quality'),
      padding: const EdgeInsets.only(top: PrismSpace.xxs),
      child: Row(
        children: [
          if (verdict != null) ...[
            Icon(low ? PrismIcons.info : PrismIcons.checkCircle, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: PrismSpace.xxs),
          ],
          Flexible(
            child: Text(
              [?verdict, '${size.width.round()} × ${size.height.round()}'].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTextStyles.caption(
                context,
              ).copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorBar(BuildContext context, WallpaperDetailLoaded state) {
    final String fullUrl = state.entity.fullUrl.trim();
    final File? openedFile = _localFileFor(state);
    if (openedFile != null || !isValidNetworkUrl(fullUrl)) {
      return _buildColorBarWithImage(context, state, localFile: openedFile);
    }

    return FutureBuilder<File?>(
      future: _offlinePreviewFor(state.entity),
      builder: (BuildContext context, AsyncSnapshot<File?> snapshot) {
        final bool pending = snapshot.connectionState != ConnectionState.done;
        final File? retained = snapshot.data;
        return _buildColorBarWithImage(
          context,
          state,
          localFile: !pending && retained != null && retained.existsSync() ? retained : null,
          withholdThumbnail: pending,
        );
      },
    );
  }

  Widget _buildColorBarWithImage(
    BuildContext context,
    WallpaperDetailLoaded state, {
    required File? localFile,
    bool withholdThumbnail = false,
  }) {
    final colors = state.colors;
    final thumbnailUrl = withholdThumbnail ? '' : WallpaperDisplaySource.of(state.entity).thumbnail;

    // Build the default (no-filter) swatch + one swatch per palette color.
    final swatches = <Widget>[
      _buildColorSwatch(
        context: context,
        thumbnailUrl: thumbnailUrl,
        localFile: localFile,
        color: null,
        isSelected: !state.colorChanged,
        onTap: () {
          context.read<WallpaperDetailBloc>().add(const ResetAccentColor());
        },
        onLongPress: null,
      ),
      for (final color in colors ?? const <Color>[])
        _buildColorSwatch(
          context: context,
          thumbnailUrl: thumbnailUrl,
          localFile: localFile,
          color: color,
          isSelected: state.colorChanged && color == state.accent,
          onTap: () => _handleColorSelected(context, color),
          onLongPress: () async {
            if (!await requireSignedInAction(context) || !context.mounted) return;
            PrismHaptics.impact();
            final String copiedMessage = context.l10n.wallpaperDetailColorCodeCopied;
            Clipboard.setData(
              ClipboardData(text: '#${color.rgbHex.toUpperCase()}'),
            ).then((_) => toasts.color(color, message: copiedMessage));
          },
        ),
    ];

    final Color? accent = state.accent;
    // A row of small round variations, the untouched wallpaper first. The ring sits inside each 44 point target.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: _sheetHPad - (_swatchTarget - _swatchSize) / 2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: swatches),
          ),
        ),
        if (state.colorChanged && accent != null && _themeTakesAccent(context))
          Padding(
            padding: const EdgeInsetsDirectional.only(start: _sheetHPad, top: PrismSpace.sm),
            child: PrismButton(
              label: context.l10n.wallpaperUseAsAppAccent,
              icon: PrismIcons.palette,
              variant: PrismButtonVariant.tonal,
              size: PrismButtonSize.compact,
              onPressed: () => _useAsAppAccent(context, accent),
            ),
          ),
      ],
    );
  }

  Widget _buildColorSwatch({
    required BuildContext context,
    required String thumbnailUrl,
    required File? localFile,
    required Color? color,
    required bool isSelected,
    required VoidCallback? onTap,
    required VoidCallback? onLongPress,
  }) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final label = color == null ? context.l10n.wallpaperAccentColorsOriginal : context.l10n.wallpaperAccentColor;
    final placeholder = color ?? cs.onSurface.withValues(alpha: 0.08);
    final hint = color == null ? null : context.l10n.wallpaperCopyAccentHexHint;
    final BlendMode? blendMode = color == null ? null : BlendMode.hue;
    return Semantics(
      button: onTap != null,
      selected: isSelected,
      label: label,
      hint: hint,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                PrismHaptics.selection();
                onTap();
              },
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: _swatchTarget,
          child: AnimatedContainer(
            duration: context.motion(PrismDurations.fast),
            curve: PrismCurves.move,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: isSelected ? cs.onSurface : Colors.transparent, width: 2),
            ),
            child: ClipOval(
              child: localFile != null
                  ? Image(
                      image: CoverImage.forSize(
                        FileImage(localFile),
                        const Size.square(_swatchTarget),
                        MediaQuery.devicePixelRatioOf(context),
                      ),
                      fit: BoxFit.cover,
                      color: color,
                      colorBlendMode: blendMode,
                      errorBuilder: (_, _, _) => ColoredBox(color: placeholder),
                    )
                  : thumbnailUrl.isNotEmpty
                  ? CachedNetworkImage(
                      cacheManager: PrismImageCache.instance,
                      imageUrl: thumbnailUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 120,
                      color: color,
                      colorBlendMode: blendMode,
                      placeholder: (_, u) => ColoredBox(color: placeholder),
                      errorWidget: (_, u, e) => ColoredBox(color: placeholder),
                    )
                  : ColoredBox(color: placeholder),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetadataRow(BuildContext context, FeedItemEntity entity, WallpaperDetailLoaded state) {
    return entity.when(
      prism: (_, wallpaper) => _buildPrismMetadata(context, wallpaper, state),
      wallhaven: (_, wallpaper) => _buildWallhavenMetadata(context, wallpaper),
      pexels: (_, wallpaper) => _buildPexelsMetadata(context, wallpaper),
    );
  }

  /// The details: who made the wall and where it is from, then its facts in a two-column grid on the page margin.
  Widget _metadataShell({
    List<Widget> header = const <Widget>[],
    required String thumbnailUrl,
    required WallCredit credit,
    required List<_Fact> facts,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_sheetHPad, PrismSpace.xxs, _sheetHPad, PrismSpace.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...header,
          HomeFitSavedBadge(thumbnailUrl: thumbnailUrl, itemId: _dwellEntity?.id ?? widget.entity?.id ?? widget.wallId),
          WallCreditRow(credit: credit, itemId: _dwellEntity?.id ?? widget.entity?.id ?? widget.wallId),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: PrismSpace.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final double cell = (constraints.maxWidth - PrismSpace.md) / 2;
                return Wrap(
                  spacing: PrismSpace.md,
                  runSpacing: PrismSpace.sm,
                  children: [for (final _Fact fact in facts) SizedBox(width: cell, child: _buildFact(context, fact))],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// A caption label over its value.
  Widget _buildFact(BuildContext context, _Fact fact) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(fact.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PrismTextStyles.caption(context)),
        const SizedBox(height: 2),
        Text(
          fact.value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: PrismTextStyles.rowTitle(context).copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// "general" as "General". Categories are stored lower case.
  static String _sentenceCase(String text) => '${text[0].toUpperCase()}${text.substring(1)}';

  /// Views as "1.2K". Unknown or zero views stay hidden.
  _Fact? _viewsFact(BuildContext context, int? views) {
    if (views == null || views <= 0) return null;
    final NumberFormat compact = NumberFormat.compact(locale: context.l10n.localeName)..maximumFractionDigits = 1;
    return (label: context.l10n.statsViews, value: compact.format(views));
  }

  Widget _buildPrismMetadata(BuildContext context, PrismWallpaper wallpaper, WallpaperDetailLoaded state) {
    final AppLocalizations l10n = context.l10n;
    final collections = wallpaper.collections;
    final category = wallpaper.core.category;
    final resolution = wallpaper.core.resolution;
    final sizeBytes = wallpaper.core.sizeBytes;
    final createdAt = wallpaper.core.createdAt;
    final String? reportDocId = BundledWallpapers.isStarter(state.entity) ? null : wallpaper.firestoreDocumentId;
    final int? sets = state.setCount;
    final bool showSets = sets != null && sets >= _minSetCountShown;
    final bool showTippers = state.tipperCount >= _minTippersShown;
    return _metadataShell(
      thumbnailUrl: WallpaperDisplaySource.of(state.entity).thumbnail,
      header: [
        if (showSets || showTippers)
          Padding(
            padding: const EdgeInsets.only(bottom: PrismSpace.xs),
            child: Wrap(
              spacing: PrismSpace.sm,
              runSpacing: PrismSpace.xxs,
              children: [
                if (showSets) Text(l10n.wallpaperSetCount(sets), style: PrismTextStyles.body(context)),
                if (showTippers) Text(l10n.wallTippedBy(state.tipperCount), style: PrismTextStyles.body(context)),
              ],
            ),
          ),
        if (AiContentFilter.isAi(wallpaper))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AiGeneratedTag(wallpaper: wallpaper, reportDocId: reportDocId, reportSubtitle: state.entity.id),
          ),
        if (_isPick(wallpaper))
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Align(alignment: AlignmentDirectional.centerStart, child: EditorsChoiceLabel()),
          ),
        if (wallpaper.isCreatorPriced)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: CreatorWallGate(
                wall: wallpaper,
                builder: (context, access) =>
                    CreatorPriceChip(price: wallpaper.creatorPrice, unlocked: access == CreatorWallAccess.unlocked),
              ),
            ),
          ),
      ],
      credit: WallCredit.of(state.entity),
      facts: [
        ?_viewsFact(context, int.tryParse(state.views ?? '')),
        if (resolution != null) (label: l10n.wallpaperUploadResolution, value: resolution),
        if (sizeBytes != null) (label: l10n.wallpaperUploadFileSize, value: formatMegabytes(sizeBytes, l10n)),
        if (category != null && category.isNotEmpty) (label: l10n.wallpaperCategory, value: _sentenceCase(category)),
        if (collections != null && collections.isNotEmpty)
          (
            label: collections.length > 1 ? l10n.wallpaperLibraryCollections : l10n.wallpaperCollection,
            value: collections.take(2).join(', '),
          ),
        if (createdAt != null)
          (label: l10n.adminUploaded, value: _formatDate(createdAt, l10n, Localizations.localeOf(context))),
      ],
    );
  }

  Widget _buildWallhavenMetadata(BuildContext context, WallhavenWallpaper wallpaper) {
    final AppLocalizations l10n = context.l10n;
    final sizeBytes = wallpaper.sizeBytes ?? wallpaper.core.sizeBytes;
    final category = wallpaper.core.category;
    final resolution = wallpaper.core.resolution;
    return _metadataShell(
      thumbnailUrl: wallpaper.thumbnailUrl,
      credit: WallCredit.of(FeedItemEntity.wallhaven(id: wallpaper.id, wallpaper: wallpaper)),
      facts: [
        (label: l10n.adminWallId, value: wallpaper.id.toUpperCase()),
        ?_viewsFact(context, wallpaper.views),
        if (resolution != null) (label: l10n.wallpaperUploadResolution, value: resolution),
        if (sizeBytes != null) (label: l10n.wallpaperUploadFileSize, value: formatMegabytes(sizeBytes, l10n)),
        if (category != null && category.isNotEmpty) (label: l10n.wallpaperCategory, value: _sentenceCase(category)),
      ],
    );
  }

  Widget _buildPexelsMetadata(BuildContext context, PexelsWallpaper wallpaper) {
    final AppLocalizations l10n = context.l10n;
    final width = wallpaper.core.width;
    final height = wallpaper.core.height;
    return _metadataShell(
      thumbnailUrl: wallpaper.thumbnailUrl,
      credit: WallCredit.of(FeedItemEntity.pexels(id: wallpaper.id, wallpaper: wallpaper)),
      facts: [
        (label: l10n.adminWallId, value: wallpaper.id),
        if (width != null && height != null) (label: l10n.wallpaperUploadResolution, value: '${width}x$height'),
      ],
    );
  }

  /// Stored wall colours: Prism palette ids or Wallhaven hex values such as "#663399".
  List<Color> _sharePalette(FeedItemEntity entity) {
    final List<String> stored = entity.when(
      prism: (_, wall) => wall.colors ?? const <String>[],
      wallhaven: (_, wall) => wall.colors ?? const <String>[],
      pexels: (_, _) => const <String>[],
    );
    return <Color>[
      for (final String value in stored)
        if (paletteColorById(value)?.color ?? _hexColor(value) case final Color color) color,
    ];
  }

  static Color? _hexColor(String value) {
    final String hex = value.replaceFirst('#', '');
    final int? rgb = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  static String _tintKey(Color tint) => 'tint-${tint.rgbHex}';

  static final RegExp _savedTintKey = RegExp(r'_(tint-[0-9a-f]{6})(?: \(\d+\))?$');

  /// The colour key in the name of a tinted wallpaper saved from this screen, so a reopened file is that variation.
  static String? _savedTintKeyOf(String path) => _savedTintKey.firstMatch(downloadBaseName(path))?.group(1);

  Widget _buildActionBar(BuildContext context, WallpaperDetailLoaded state) {
    final entity = state.entity;
    final (String, int)? historySession = getIt.isRegistered<SyncedHistoryStore>()
        ? getIt<SyncedHistoryStore>().recordingSession
        : null;
    final (String, bool) historyOwner = (app_state.prismUser.id, app_state.prismUser.loggedIn);
    final url = entity.fullUrl;
    final String previewTitle = wallpaperPreviewTitle(context.l10n, entity);
    final File? localFile = _localFileFor(state);
    final WallLive? live = localFile == null ? _liveOf(entity) : null;
    final DownloadedWallRef? localIdentity = localFile != null && getIt.isRegistered<DownloadedWallIndex>()
        ? getIt<DownloadedWallIndex>().resolve(localFile.path)
        : null;
    final WallpaperSource indexSource =
        localFile == null || (localIdentity?.id == entity.id && localIdentity?.source == entity.source)
        ? entity.source
        : WallpaperSource.downloaded;
    final String source = localFile?.path ?? url;
    final Future<String> Function()? localSource = localFile == null ? null : () async => localFile.path;
    final Color? tint = state.tint;
    final double deviceLongSidePx = _screenPixels(context).longestSide;
    final WallDesktopVariant? desktop = widget.desktopDownload && localFile == null && entity is PrismFeedItem
        ? entity.wallpaper.desktop
        : null;
    Future<String> Function()? prepareSource;
    Future<String> Function(String)? prepareAuthorized;
    DownloadVariant? variant;
    if (desktop == null && tint != null) {
      Future<String> renderTint(String from, {required bool lossless}) => renderTintedWallpaper(
        source: from,
        tint: tint,
        deviceLongSidePx: deviceLongSidePx,
        lossless: lossless,
        wallpaperId: entity.id,
        wallpaperSource: entity.source,
      );
      prepareAuthorized = (authorized) => renderTint(authorized, lossless: false);
      prepareSource = () => renderTint(source, lossless: false);
      variant = DownloadVariant(
        key: _tintKey(tint),
        prepare: () => renderTint(source, lossless: true),
        prepareAuthorized: (authorized) => renderTint(authorized, lossless: true),
      );
    } else if (localFile != null) {
      final String? savedKey = _savedTintKeyOf(localFile.path);
      if (savedKey != null) variant = DownloadVariant(key: savedKey, prepare: () async => localFile.path);
    }
    // A readability fix or a composer edit saves a screen-size copy, made from the variation or the authorized original.
    DownloadVariant? variantWith(List<ReadabilityFix> fixes, ComposedSave? composed) {
      if ((fixes.isEmpty && composed == null) || desktop != null) return variant;
      final Size screenPixels = composed?.frame ?? _screenPixels(context);
      final WallpaperPlacement placement = WallpaperPlacement(fixes: fixes);
      Future<String> fix(String path) async {
        if (composed == null) return (await PlacedWallpaper.render(path, placement, screenPixels, lossless: true)).path;
        // The composer worked on the fixed picture, so its edits go over that one.
        final PlacedWallpaper? fixed = fixes.isEmpty
            ? null
            : await PlacedWallpaper.render(path, placement, screenPixels, lossless: true);
        try {
          return (await PlacedWallpaper.render(
            fixed?.path ?? path,
            composed.placement,
            screenPixels,
            lossless: true,
          )).path;
        } finally {
          await fixed?.discard();
        }
      }

      // Deletes only the folder of the copy [fix] rendered, never the source or a tinted copy.
      Future<void> discard(String rendered) => PlacedWallpaper(path: rendered, placement: placement).discard();

      final DownloadVariant? base = variant;
      final String key = <String?>[
        base?.key,
        if (fixes.isNotEmpty) readabilityFixesKey(fixes),
        composed?.key,
      ].nonNulls.join('-');
      if (base == null) {
        return DownloadVariant(
          key: key,
          prepare: () => fix(source),
          prepareAuthorized: localFile == null ? fix : null,
          discard: discard,
        );
      }
      final Future<String> Function(String)? baseAuthorized = base.prepareAuthorized;
      return DownloadVariant(
        key: key,
        prepare: () async => fix(await base.prepare()),
        prepareAuthorized: baseAuthorized == null ? null : (authorized) async => fix(await baseAuthorized(authorized)),
        discard: discard,
      );
    }

    final PrismWallpaper? creatorWall = localFile == null && entity is PrismFeedItem ? entity.wallpaper : null;

    // The round icon buttons and the compact button press-scale themselves. Only the labelled pill needs the wrapper.
    Widget downloadButton({
      String? label,
      bool compact = false,
      bool expand = false,
      List<ReadabilityFix> fixes = const <ReadabilityFix>[],
      ComposedSave? composed,
    }) {
      final ComposedSave? edits = (composed?.hasEdits ?? false) ? composed : null;
      DownloadButton build({required bool owned}) => DownloadButton(
        owned: owned,
        label: label,
        primary: compact || expand,
        expand: expand,
        link: source,
        variant: variantWith(fixes, edits),
        confirm: composed == null ? null : () async => await composed.confirm() != null,
        desktop: desktop,
        isPremiumContent: isPremiumFeedItem(entity, app_state.premiumCollections),
        contentId: entity.id,
        wallpaperSource: localFile == null ? entity.source : WallpaperSource.downloaded,
        indexSource: indexSource,
        // A composition is a new file, so it never takes the name of the reopened one.
        savedIdentity: edits == null && localFile != null && tint == null && getIt.isRegistered<DownloadedWallIndex>()
            ? getIt<DownloadedWallIndex>().acquiredIdentityForLocalFile(
                filePath: localFile.path,
                id: entity.id,
                source: indexSource,
              )
            : null,
        depthTier: depthTierOf(entity),
        duoReveal: isDuoWallpaper(entity),
        spatialTier: spatialOf(entity)?.tier,
        sourceContext: _getSourceContext(state),
        requestId: widget.requestId,
        onDownloaded: () {
          _didDownload = true;
          if (!mounted || historyOwner != (app_state.prismUser.id, app_state.prismUser.loggedIn)) return;
          if (live != null) {
            unawaited(analytics.track(const LiveWallSetEvent(platform: 'ios', action: 'poster', result: 'ok')));
          }
          AdExperimentService.instance.recordSuccessfulWallpaperAction();
          final (String, int)? currentSession = getIt.isRegistered<SyncedHistoryStore>()
              ? getIt<SyncedHistoryStore>().recordingSession
              : null;
          if (currentSession != historySession) return;
          _recordTaste(TasteAction.download, entity);
          _actedOn(entity);
          unawaited(_recordDownload(entity));
        },
      );
      final Widget button = creatorWall == null || !creatorWall.isCreatorPriced
          ? build(owned: false)
          : CreatorWallGate(
              wall: creatorWall,
              builder: (_, access) =>
                  build(owned: access == CreatorWallAccess.owner || access == CreatorWallAccess.unlocked),
            );
      return label == null || compact || expand ? button : PressScale(child: button);
    }

    final bool premiumContent = isPremiumFeedItem(entity, app_state.premiumCollections);
    // A priced creator wall shows Set and Edit only once it is unlocked, so they are already paid for.
    final bool ownedWall = creatorWall?.isCreatorPriced ?? false;
    Widget setButton({required String label, bool stillOnly = false}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PressScale(
          child: SetWallpaperButton(
            key: _setButtonKey,
            label: label,
            url: source,
            wallpaperId: entity.id,
            wallpaperSource: localFile == null ? entity.source : WallpaperSource.downloaded,
            depthTier: depthTierOf(entity),
            spatial: spatialOf(entity),
            prepareSource: prepareSource,
            prepareAuthorized: prepareAuthorized,
            thumbnailUrl: WallpaperDisplaySource.of(entity).thumbnail,
            promptNotificationPermissionOnSuccess: true,
            entryPoint: 'wallpaper_detail',
            requestId: widget.requestId,
            previewTint: tint,
            duoReveal: isDuoWallpaper(entity),
            allowDuo: isLandscapeWallpaper(entity.wallpaperCore),
            notes: <String>[
              if (stillOnly) context.l10n.wallpaperLiveVideoUnsupported,
              ...wallpaperResolutionNotes(context.l10n, entity.wallpaperCore, _screenPixels(context)),
            ],
            onMatchAccent: _matchAccentAction(context, state),
            onSet: () => _onWallpaperSet(entity),
            isPremiumContent: premiumContent,
            owned: ownedWall,
          ),
        ),
        if (DailyMomentConfig.enabled &&
            _setAwardOwner == app_state.prismUser.id &&
            _setAwardWall == entity.id &&
            _setAwardCoins > 0)
          Text(
            context.l10n.economyCoinsEarned(_setAwardCoins),
            style: PrismTextStyles.caption(context).copyWith(color: Theme.of(context).colorScheme.primary),
          ),
      ],
    );
    // A priced creator wall the user has not unlocked shows the unlock button in place of Save, Set and Download.
    final bool noOriginal = _noOriginal(state);
    final bool withheld = _withheld(state);
    _saveAction = hideSetWallpaperUi && !noOriginal
        ? (label, fixes, composed) => downloadButton(label: label, expand: true, fixes: fixes, composed: composed)
        : null;
    _headerSave = hideSetWallpaperUi && !noOriginal
        ? () => downloadButton(label: context.l10n.wallpaperSave, compact: true)
        : null;
    final String saveLabel = live == null ? context.l10n.wallpaperSaveToPhotos : context.l10n.liveWallSetPoster;
    WallpaperBarAction primary(bool? playsLive) => withheld
        ? WallpaperBarAction(label: '', child: _streakExclusiveNote(context))
        : hideSetWallpaperUi
        ? WallpaperBarAction(
            label: saveLabel,
            child: downloadButton(label: saveLabel),
          )
        : live == null
        ? WallpaperBarAction(
            label: context.l10n.wallpaperSetAsWallpaper,
            child: setButton(label: context.l10n.wallpaperSet),
          )
        : WallpaperBarAction(
            label: switch (playsLive) {
              true => context.l10n.liveWallSetLive,
              false => context.l10n.liveWallSetStill,
              null => context.l10n.wallpaperSetAsWallpaper,
            },
            child: playsLive ?? false
                ? LiveSetButton(key: _liveSetKey, live: live, wallId: entity.id, onSet: () => _onWallpaperSet(entity))
                : setButton(
                    label: playsLive == null ? context.l10n.wallpaperSet : context.l10n.liveWallSetStill,
                    stillOnly: playsLive == false,
                  ),
          );
    // The buttons work while the wall refreshes. The server checks the price and access of every Set and Save again.
    // The bar keeps 8 at its end. This brings Save in to the page margin, in line with the rows under it.
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: _sheetHPad - 8),
      child: _withLiveSupport(
        live == null || hideSetWallpaperUi || withheld ? null : _liveVideoSupport ??= _probeLiveVideo(),
        (playsLive) => CreatorWallGate(
          wall: creatorWall,
          builder: (context, access) => WallpaperActionBar(
            primary: !withheld && access.locked
                ? WallpaperBarAction(
                    label: context.l10n.creatorWallUnlockButton(creatorWall!.creatorPrice),
                    child: CreatorWallUnlockButton(
                      wall: creatorWall,
                      checking: access == CreatorWallAccess.checking,
                      onUnlocked: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  )
                : primary(playsLive),
            secondary: [
              if (!hideSetWallpaperUi && !access.locked && !withheld)
                WallpaperBarAction(label: context.l10n.wallpaperDownload, child: downloadButton()),
              if (hideSetWallpaperUi && live != null && !access.locked && !withheld)
                WallpaperBarAction(
                  label: context.l10n.liveWallSaveVideo,
                  child: LiveSaveVideoButton(live: live),
                ),
            ],
            actions: [
              WallpaperBarAction(
                label: context.l10n.wallpaperFavourite,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FeatureHint(
                      id: HintId.folderHold,
                      enabled: app_state.prismUser.loggedIn,
                      child: PressScale(
                        child: FavouriteWallpaperButton(
                          wall: FavouriteWallEntity.fromFeedItem(entity),
                          trash: false,
                          onFavourited: () {
                            _didFavourite = true;
                            _recordTaste(TasteAction.favourite, entity);
                            _actedOn(entity);
                          },
                        ),
                      ),
                    ),
                    // The published total sits beside the heart.
                    ..._favouriteCount(context, entity),
                  ],
                ),
              ),
              if (_commentsWall(entity) case final CommentsWall wall)
                WallpaperBarAction(
                  label: context.l10n.commentsAction,
                  child: CommentsButton(wall: wall),
                ),
              WallpaperBarAction(
                label: context.l10n.wallpaperShare,
                child: ShareButton(
                  id: entity.id,
                  source: entity.source,
                  url: entity.fullUrl,
                  thumbUrl: entity.thumbnailUrl,
                  creator: entity.wallpaperCore.authorName,
                  palette: _sharePalette(entity),
                  duoReveal: isDuoWallpaper(entity),
                  onShareTapped: () {
                    _didShare = true;
                    _recordTaste(TasteAction.share, entity);
                  },
                  createLink: (id, source, url, thumbUrl) => createDynamicLink(
                    id,
                    source,
                    url,
                    thumbUrl,
                    l10n: context.l10n,
                    title: previewTitle,
                    core: entity.wallpaperCore,
                  ),
                ),
              ),
              if (_remixSeedOf(state) case final AiRemixSeed seed)
                WallpaperBarAction(
                  label: context.l10n.wallRemixActionTooltip,
                  child: RemixActionButton(seed: seed),
                ),
              if (!access.locked && !withheld)
                WallpaperBarAction(
                  label: context.l10n.wallpaperEdit,
                  child: EditButton(
                    url: source,
                    wallpaperId: entity.id,
                    wallpaperSource: localFile == null ? entity.source : WallpaperSource.downloaded,
                    // The editor can save its source as it is, so it gets the lossless copy.
                    prepareSource: variant?.prepare ?? localSource,
                    prepareAuthorized: variant?.prepareAuthorized,
                    isPremiumContent: premiumContent,
                    owned: ownedWall,
                    onEditTapped: () => _didEdit = true,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the action bar with what [support] found: null while it is open or when it does not matter. A live wall that
  /// this phone cannot play says so under the bar, because its button sets a still image.
  Widget _withLiveSupport(Future<bool>? support, Widget Function(bool? playsLive) bar) => FutureBuilder<bool>(
    future: support,
    builder: (context, snapshot) {
      final bool? playsLive = support == null ? null : snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          bar(playsLive),
          if (playsLive == false)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(_sheetHPad, PrismSpace.xxs, 8, PrismSpace.xs),
              child: LiveNote(context.l10n.wallpaperLiveVideoUnsupported),
            ),
        ],
      );
    },
  );

  Widget _streakExclusiveNote(BuildContext context) {
    final Color ink = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 13, bottom: PrismSpace.sm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(PrismIcons.lock, size: 18, color: ink),
          const SizedBox(width: PrismSpace.xs),
          Flexible(child: Text(context.l10n.wallpaperStreakExclusive, style: PrismTextStyles.body(context))),
        ],
      ),
    );
  }

  /// Opens the iOS Live Photo sheet. The first palette colour tints the Shimmer glow.
  Future<void> _openLivePhoto(BuildContext context, WallpaperDetailLoaded state, ImageProvider? preview) {
    final entity = state.entity;
    return openLivePhoto(
      context,
      url: widget.localFile?.path ?? entity.fullUrl,
      wallId: entity.id,
      wallpaperSource: widget.localFile == null ? entity.source : WallpaperSource.downloaded,
      premiumWall: isPremiumFeedItem(entity, app_state.premiumCollections),
      preview: preview,
      depthMapUrl: spatialOf(entity)?.mapUrl,
      tint: state.colors?.firstOrNull,
    );
  }

  /// The wall's comments, for an approved Prism wall while the kill switch is on.
  CommentsWall? _commentsWall(FeedItemEntity entity) {
    if (!CommentsConfig.enabled ||
        BundledWallpapers.isStarter(entity) ||
        OriginalAccessService.isPlaceWall(entity.id, entity.source)) {
      return null;
    }
    return switch (entity) {
      PrismFeedItem(:final wallpaper)
          when wallpaper.review == true && (wallpaper.firestoreDocumentId?.trim().isNotEmpty ?? false) =>
        (
          wallId: wallpaper.firestoreDocumentId!.trim(),
          statsId: wallpaper.id,
          creatorUid: wallpaper.core.authorUid?.trim() ?? '',
        ),
      _ => null,
    };
  }

  /// Opens Make it live. The first palette colour seeds its gradients, so they follow this wallpaper.
  Future<void> _openMakeItLive(BuildContext context, WallpaperDetailLoaded state) async {
    final entity = state.entity;
    final AppLocalizations l10n = context.l10n;
    final String owner = app_state.prismUser.id;
    String? imageUrl;
    try {
      imageUrl = await resolveOriginalWithConsent(
        context,
        url: _localFileFor(state)?.path ?? entity.fullUrl,
        wallpaperId: entity.id,
        wallpaperSource: _localFileFor(state) == null ? entity.source : WallpaperSource.downloaded,
        action: OriginalAccessAction.live,
        label: l10n.wallpaperMakeItLive,
      );
    } catch (error) {
      if (!app_state.prismUser.loggedIn || (owner.isNotEmpty && owner != app_state.prismUser.id)) return;
      final failure = await originalFailure(error, l10n, fallback: l10n.coreCouldNotLoadWallpaperForEditing);
      if (context.mounted && app_state.prismUser.loggedIn && (owner.isEmpty || owner == app_state.prismUser.id)) {
        toasts.error(failure.message);
      }
      return;
    }
    if (context.mounted && imageUrl != null) {
      await context.router.push(
        LiveWallpaperRoute(
          imageUrl: imageUrl,
          accentSeed: state.colors?.firstOrNull,
          depthMapUrl: spatialOf(entity)?.mapUrl,
        ),
      );
    }
  }

  Size _screenPixels(BuildContext context) {
    final Size px = MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    return Size(px.shortestSide, px.longestSide);
  }

  Future<void> _onWallpaperSet(FeedItemEntity entity) async {
    _didApply = true;
    AdExperimentService.instance.recordSuccessfulWallpaperAction();
    _recordTaste(TasteAction.set, entity);
    _actedOn(entity);
    if (mounted && _setAwardCoins != 0) setState(() => _setAwardCoins = 0);
    if (shouldRecordWallpaperSetStats(entity)) {
      final owner = app_state.prismUser.id;
      final result = await getIt<RecordWallpaperActionUseCase>()(entity.id, WallpaperAction.set);
      final receipt = result.data;
      if (mounted &&
          owner == app_state.prismUser.id &&
          receipt != null &&
          receipt.coins > 0 &&
          receipt.receiptId != null &&
          _shownSetReceipts.add(receipt.receiptId!)) {
        setState(() {
          _setAwardCoins = receipt.coins;
          _setAwardWall = entity.id;
          _setAwardOwner = owner;
        });
        unawaited(CoinsService.instance.refreshBalance().catchError((Object _) => app_state.prismUser.coins));
      }
    }
  }

  /// "Match accent" on the success snackbar: sets Prism's accent to the first palette colour of this wallpaper.
  VoidCallback? _matchAccentAction(BuildContext context, WallpaperDetailLoaded state) {
    final Color? color = state.colors?.firstOrNull;
    if (color == null) return null;
    final ThemeBloc? themeBloc = _themeBloc(context);
    if (themeBloc == null || !_themeTakesAccent(context)) return null;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return () {
      themeBloc.add(
        dark
            ? ThemeEvent.darkAccentChanged(accentColorValue: color.toARGB32())
            : ThemeEvent.lightAccentChanged(accentColorValue: color.toARGB32()),
      );
      unawaited(analytics.track(const AccentMatchedFromWallEvent()));
    };
  }

  /// False while the active theme brings its own accent (Material You), so accent actions do nothing there.
  bool _themeTakesAccent(BuildContext context) =>
      _themeBloc(context)?.state.themeOption(Theme.of(context).brightness).usesAccent ?? true;

  ThemeBloc? _themeBloc(BuildContext context) {
    try {
      return context.read<ThemeBloc>();
    } catch (_) {
      return null;
    }
  }

  bool _canEditMetadata(PrismWallpaper wall) {
    if (!app_state.prismUser.loggedIn || wall.review != true || wall.firestoreDocumentId?.isNotEmpty != true) {
      return false;
    }
    final String uid = wall.core.authorUid?.trim() ?? '';
    if (uid.isNotEmpty) return uid == app_state.prismUser.id;
    final String email = wall.core.authorEmail?.trim() ?? '';
    return email.isNotEmpty && email == app_state.prismUser.email;
  }

  Future<void> _editMetadata(BuildContext context, PrismWallpaper wall) async {
    final WallpaperDetailBloc bloc = context.read<WallpaperDetailBloc>();
    final String docId = wall.firestoreDocumentId!;
    final WallMetadataSnapshot? saved = await Navigator.of(context).push<WallMetadataSnapshot>(
      MaterialPageRoute<WallMetadataSnapshot>(
        builder: (_) => WallMetadataEditor(
          wall: FirestoreDocument(docId, <String, dynamic>{
            'review': true,
            'title': wall.title ?? '',
            'desc': wall.description ?? '',
            'tags': wall.tags ?? const <String>[],
            'email': wall.core.authorEmail ?? '',
            'creatorUid': wall.core.authorUid ?? '',
            'creatorPrice': wall.creatorPrice,
          }),
          approved: true,
        ),
      ),
    );
    if (saved != null && !bloc.isClosed) bloc.add(RefreshWallMetadata(wallDocId: docId, saved: saved));
  }

  Future<void> _metadataHistory(BuildContext context, PrismWallpaper wall) async {
    final WallpaperDetailBloc bloc = context.read<WallpaperDetailBloc>();
    final String docId = wall.firestoreDocumentId!;
    final bool? changed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute<bool>(builder: (_) => WallMetadataHistoryPage(wallDocId: docId)));
    if (changed == true && !bloc.isClosed) bloc.add(RefreshWallMetadata(wallDocId: docId));
  }

  bool _isPick(PrismWallpaper wall) => _pickOverrides[wall.firestoreDocumentId] ?? wall.editorsChoiceAt != null;

  Future<void> _togglePick(BuildContext context, PrismWallpaper wall) async {
    final AppLocalizations l10n = context.l10n;
    final String docId = wall.firestoreDocumentId!;
    final bool current = _isPick(wall);
    final bool next = !current;
    bool confirmed = current;
    bool confirmationKnown = true;
    bool? confirmedOverride = _pickOverrides[docId];
    setState(() => _pickOverrides[docId] = next);
    toasts.success(next ? l10n.editorsChoicePicked : l10n.editorsChoiceUnpicked);
    _desiredPicks[docId] = next;
    if (!_pendingPicks.add(docId)) return;

    void restoreOverride() {
      if (!mounted) return;
      setState(() {
        if (confirmedOverride case final bool value) {
          _pickOverrides[docId] = value;
        } else {
          _pickOverrides.remove(docId);
        }
      });
    }

    try {
      while (_desiredPicks.containsKey(docId)) {
        final bool target = _desiredPicks.remove(docId)!;
        if (confirmationKnown && target == confirmed) {
          restoreOverride();
          break;
        }
        try {
          await (_picks ??= getIt<EditorsChoiceCubit>()).setPick(wallDocId: docId, picked: target);
          confirmed = target;
          confirmationKnown = true;
          confirmedOverride = target;
          unawaited(analytics.track(EditorsChoicePickChangedEvent(picked: target, surface: 'detail')));
        } on EditorsChoiceNotEligible {
          if (!_desiredPicks.containsKey(docId)) {
            restoreOverride();
            toasts.error(l10n.editorsChoiceNotEligible);
          }
        } catch (error, stackTrace) {
          // A timeout can arrive after the server saved the pick, so the next queued value must be sent.
          confirmationKnown = false;
          logger.w("Editors' Choice pick did not save", error: error, stackTrace: stackTrace);
          if (!_desiredPicks.containsKey(docId)) {
            restoreOverride();
            toasts.error(l10n.coreSomethingWentWrong);
          }
        }
      }
    } finally {
      _pendingPicks.remove(docId);
    }
  }

  List<Widget> _buildPanelExtras(BuildContext context, WallpaperDetailLoaded state) {
    final entity = state.entity;
    final WallViewer? remixViewer = _remixViewer();
    final theme = Theme.of(context);
    final tags = wallpaperTags(entity);
    final notes = wallpaperResolutionNotes(context.l10n, entity.wallpaperCore, _screenPixels(context));
    final bool canBlock = canBlockWallCreator(entity);
    final WallDepthTier? depthTier = depthTierOf(entity);
    final WallSpatial? spatial = spatialOf(entity);
    final String? reportWallDocId = BundledWallpapers.isStarter(entity)
        ? null
        : switch (entity) {
            PrismFeedItem(:final wallpaper) => wallpaper.firestoreDocumentId,
            _ => null,
          };
    final PrismWallpaper? tipWall = switch (entity) {
      PrismFeedItem(:final wallpaper)
          when wallpaper.review == true &&
              reportWallDocId != null &&
              reportWallDocId.isNotEmpty &&
              canTipCreator(wallpaper.core.authorUid, _blockedCreators) =>
        wallpaper,
      _ => null,
    };
    const gap = SizedBox(height: 12);
    Widget padded(Widget child) =>
        Padding(padding: const EdgeInsets.fromLTRB(_sheetHPad, 0, _sheetHPad, 12), child: child);
    return [
      if (entity case PrismFeedItem(:final wallpaper) when wallpaper.description?.trim().isNotEmpty == true)
        padded(Text(wallpaper.description!, style: PrismTextStyles.body(context))),
      if (entity case PrismFeedItem(:final wallpaper) when _canEditMetadata(wallpaper))
        padded(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrismButton(
              label: context.l10n.wallMetadataEditDetails,
              icon: PrismIcons.editNote,
              variant: PrismButtonVariant.tonal,
              onPressed: () => _editMetadata(context, wallpaper),
            ),
          ),
        ),
      if (entity case PrismFeedItem(
        :final wallpaper,
      ) when _canEditMetadata(wallpaper) && !(state.variants?.isFull ?? false))
        padded(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrismButton(
              label: context.l10n.wallVariantAdd,
              icon: PrismIcons.addPhotoAlternate,
              variant: PrismButtonVariant.tonal,
              onPressed: () => _addVariant(context, state, wallpaper),
            ),
          ),
        ),
      if (entity case PrismFeedItem(:final wallpaper) when _canEditMetadata(wallpaper))
        padded(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DesktopVersionAction(
              wallDocId: wallpaper.firestoreDocumentId!,
              uid: app_state.prismUser.id,
              hasDesktop: wallpaper.desktop != null,
              onOpen: (bool replace) => _openDesktopUpload(context, state, wallpaper, replace),
            ),
          ),
        ),
      if (entity case PrismFeedItem(:final wallpaper)
          when wallpaper.review == true &&
              wallpaper.firestoreDocumentId != null &&
              isAdminEmail(app_state.prismUser.email))
        padded(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrismButton(
              label: context.l10n.wallMetadataHistory,
              icon: PrismIcons.history,
              variant: PrismButtonVariant.ghost,
              onPressed: () => _metadataHistory(context, wallpaper),
            ),
          ),
        ),
      if (entity case PrismFeedItem(
        :final wallpaper,
      ) when wallpaper.review == true && wallpaper.firestoreDocumentId != null && app_state.isAdminUser())
        padded(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrismButton(
              label: _isPick(wallpaper) ? context.l10n.editorsChoiceUnpick : context.l10n.editorsChoicePick,
              icon: PrismIcons.autoAwesome,
              variant: PrismButtonVariant.ghost,
              onPressed: () => unawaited(_togglePick(context, wallpaper)),
            ),
          ),
        ),
      for (final note in notes)
        padded(
          Row(
            children: [
              Icon(PrismIcons.error, size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(note, style: PrismTextStyles.body(context).copyWith(color: theme.colorScheme.secondary)),
              ),
            ],
          ),
        ),
      if (tags.isNotEmpty)
        padded(
          WallpaperTagChips(
            key: ValueKey<String>('tags-${entity.id}'),
            tags: tags,
            onTagTap: (tag) => openTagSearch(context, tag),
          ),
        ),
      // The remix rows size themselves: they take no padding when they show nothing.
      if (entity case PrismFeedItem(:final wallpaper)
          when remixViewer != null &&
              wallpaper.aiSource != null &&
              wallpaper.remixOf != null &&
              wallpaper.remixOf!.trim().isNotEmpty &&
              wallpaper.remixOf!.trim() != wallpaper.firestoreDocumentId?.trim())
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sheetHPad),
          child: RemixCreditRow(remixOfDocId: wallpaper.remixOf!, viewer: remixViewer),
        ),
      if (entity case PrismFeedItem(:final wallpaper)
          when remixViewer != null &&
              wallpaper.aiSource != null &&
              wallpaper.remixCount > 0 &&
              wallpaper.firestoreDocumentId != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sheetHPad),
          child: RemixesSection(original: wallpaper, viewer: remixViewer),
        ),
      if (depthTier != null && showsDepthEffect(depthTier)) padded(DepthEffectRow(tier: depthTier)),
      if (spatial != null && showsSpatialScene(spatial.tier))
        padded(SpatialSceneRow(tier: spatial.tier, wallId: entity.id)),
      if (entity case PrismFeedItem(:final wallpaper) when wallpaper.desktop != null && !_withheld(state))
        padded(
          DesktopVersionChip(
            wall: wallpaper,
            canSendToComputer: !isPremiumFeedItem(entity, app_state.premiumCollections) && !wallpaper.isStreakExclusive,
          ),
        ),
      // A locked creator wall has no save of any kind. The gate also rebuilds the row when the unlock lands.
      if (showsWatchSet(entity) && !_withheld(state))
        CreatorWallGate(
          wall: entity is PrismFeedItem && _localFileFor(state) == null ? entity.wallpaper : null,
          builder: (_, access) => access.locked ? const SizedBox.shrink() : padded(WatchSetRow(entity: entity)),
        ),
      if (hideSetWallpaperUi && _liveOf(entity) != null && !_noOriginal(state))
        padded(LiveNote(context.l10n.liveWallIosBody)),
      if (_liveOf(entity) == null &&
          !_noOriginal(state) &&
          !hideSetWallpaperUi &&
          (entity.fullUrl.trim().isNotEmpty || entity.source == WallpaperSource.prism))
        padded(
          Align(
            alignment: Alignment.centerLeft,
            child: MakeItLiveButton(onPressed: () => _openMakeItLive(context, state)),
          ),
        ),
      if (entity case PrismFeedItem(:final wallpaper) when canBoostWall(wallpaper))
        padded(PrismGroup(children: <Widget>[BoostWallRow(wall: wallpaper)])),
      if (reportWallDocId != null && reportWallDocId.isNotEmpty)
        padded(
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              children: [
                if (tipWall != null)
                  TextButton.icon(
                    onPressed: () {
                      PrismHaptics.tap();
                      showTipSheet(
                        context,
                        creatorUid: tipWall.core.authorUid!.trim(),
                        creatorName: creatorLabel(
                          name: tipWall.core.authorName ?? '',
                          username: '',
                          fallback: context.l10n.accountCreatorFallback,
                        ),
                        source: 'wall',
                        wallId: reportWallDocId,
                      );
                    },
                    icon: const PrismCoinIcon(),
                    label: Text(
                      context.l10n.tipAction,
                      style: PrismTextStyles.button.copyWith(color: theme.colorScheme.onSurface),
                    ),
                  ),
                TextButton.icon(
                  // showContentReportSheet plays the tap haptic.
                  onPressed: () {
                    showContentReportSheet(
                      context,
                      contentType: 'wall',
                      targetFirestoreDocId: reportWallDocId,
                      subtitle: entity.id,
                      onBlockCreator: canBlock
                          ? () => unawaited(blockWallCreator(context, entity, source: 'wall_report'))
                          : null,
                    );
                  },
                  icon: Icon(PrismIcons.outlinedFlag, size: 20, color: theme.colorScheme.secondary),
                  label: Text(
                    context.l10n.wallpaperReport,
                    style: PrismTextStyles.button.copyWith(color: theme.colorScheme.onSurface),
                  ),
                ),
                if (canBlock)
                  TextButton.icon(
                    onPressed: () {
                      PrismHaptics.tap();
                      unawaited(blockWallCreator(context, entity));
                    },
                    icon: Icon(PrismIcons.personRemove, size: 20, color: theme.colorScheme.secondary),
                    label: Text(
                      context.l10n.wallpaperBlockCreator,
                      style: PrismTextStyles.button.copyWith(color: theme.colorScheme.onSurface),
                    ),
                  ),
              ],
            ),
          ),
        ),
      gap,
    ];
  }

  Widget _buildImageBody(
    BuildContext context,
    bool paletteLoading,
    WallpaperDetailLoaded state, {
    bool canonicalLoading = false,
  }) {
    final _FeedStep? feed = _FeedStep.maybeOf(context);
    final entity = state.entity;
    // The variants can load while the hint shows.
    final bool hint = _hintVisible && state.variants == null;
    final Widget image = _buildWallpaperImage(context, state, paletteLoading);
    final Widget card = Stack(
      fit: StackFit.expand,
      children: [
        // A hold that resets the original gives the card a short press: it shrinks a little and settles. A tap hides
        // the controls instead, and the card growing to the screen is its feedback.
        ShakeOnce(
          controller: _shake,
          distance: 0.03,
          builder: (context, t, child) => Transform.scale(scale: 1 - t, child: child),
          child: WallpaperQuickActionRegion(
            item: entity,
            onResetOriginal: () => _handleAccentLongPress(context, state),
            preview: ClipRRect(borderRadius: const BorderRadius.all(Radius.circular(_cardRadius)), child: image),
            readIsPinned: () => _favouritePinState(entity),
            variants: state.variants,
            surface: AnalyticsSurfaceValue.wallpaperScreen,
            onTogglePin: () async {
              final bool? pinned = _favouritePinState(entity);
              if (pinned == null) return null;
              return toggleFavouritePin(
                context,
                favouriteKey(entity.source, entity.id),
                pin: !pinned,
                surface: FavouritePinSurfaceValue.detail,
              );
            },
            child: _cardSemantics(
              feed,
              state: state,
              child: _FeedDragSurface(
                feed: feed,
                zoomable: _Immersion.maybeOf(context)?.on ?? false,
                overlay: _tryOn(context, state),
                onTap: () => _onCardTap(state),
                child: _withHero(image),
              ),
            ),
          ),
        ),
        if (!canonicalLoading &&
            !hideSetWallpaperUi &&
            !_noOriginal(state) &&
            _liveOf(entity) == null &&
            (entity.fullUrl.trim().isNotEmpty || entity.source == WallpaperSource.prism))
          PositionedDirectional(
            start: _chromeInset,
            bottom: _chromeInset,
            child: _hiddenWhenImmersive(_landed(MakeItLiveChip(onPressed: () => _openMakeItLive(context, state)))),
          ),
        // Taught once, on the first wall with similar walls under it. It gives way to the immersive hint.
        if (!canonicalLoading && state.recommendations.items.isNotEmpty)
          Positioned.fill(
            child: _hiddenWhenImmersive(
              AnimatedOpacity(
                opacity: hint ? 0 : 1,
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                child: GestureHintOverlay(
                  hint: GestureHint.swipeForSimilar,
                  label: context.l10n.gestureHintSwipeForSimilar,
                  icon: PrismIcons.swipeUp,
                  scrim: false,
                ),
              ),
            ),
          ),
        PositionedDirectional(
          start: _chromeInset,
          end: _chromeInset,
          bottom: _chromeInset + _chromeSize + PrismSpace.xs,
          child: IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: hint ? 1 : 0,
                duration: context.motion(PrismDurations.base),
                curve: PrismCurves.enter,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.all(Radius.circular(PrismRadius.lg)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm, vertical: PrismSpace.xs),
                    child: Text(
                      context.l10n.wallpaperImmersiveHint,
                      style: PrismTextStyles.body(context).copyWith(color: PrismColors.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return ExcludeSemantics(excluding: canonicalLoading && feed != null, child: card);
  }

  /// Full screen, the wall wears the user's lock screen, so a swipe tries the next wall on.
  Widget? _tryOn(BuildContext context, WallpaperDetailLoaded state) {
    final _Immersion? immersion = _Immersion.maybeOf(context);
    if (immersion == null) return null;
    return AnimatedBuilder(
      animation: immersion.progress,
      builder: (context, child) => immersion.progress.value == 0
          ? const SizedBox.shrink()
          : Opacity(opacity: immersion.progress.value, child: child),
      child: LockScreenTryOn(thumbnailUrl: WallpaperDisplaySource.of(state.entity).thumbnail, tint: state.tint),
    );
  }

  /// Whether the favourite [entity] is pinned, or null when it is not a favourite, so the hold menu shows no Pin.
  bool? _favouritePinState(FeedItemEntity entity) {
    final String key = favouriteKey(entity.source, entity.id);
    if (!getIt<FavoritesLocalDataSource>().isWallFavourite(app_state.prismUser.id, key)) return null;
    final FavouriteWallsBloc? bloc = context.read<FavouriteWallsBloc?>();
    if (bloc == null) return null;
    final bool? pinned = currentFavouritePinState(context, key);
    if (pinned == null &&
        (bloc.state.status == LoadStatus.initial ||
            bloc.state.status == LoadStatus.failure ||
            bloc.state.userId != app_state.prismUser.id)) {
      _loadFavouritesForPinMenu();
    }
    return pinned;
  }

  /// The card's picture: thumbnail first, then the best image the user may see. The spinner lives outside this subtree.
  /// It decodes for the whole screen, so immersive mode shows the same picture with no new decode.
  Widget _buildWallpaperImage(BuildContext context, WallpaperDetailLoaded state, bool paletteLoading) {
    final FeedItemEntity entity = state.entity;
    _beginImageLoadTracking(entity.id, entity.source);
    final File? localFile = _localFileFor(state);
    final Widget still = localFile != null
        ? ProgressiveWallpaperImage(
            display: WallpaperDisplaySource(
              thumbnail: '',
              full: localFile.path,
              pixelSize: wallpaperPixelSize(entity.wallpaperCore),
            ),
            onPictureSize: (Size size) => _onPictureSize(size, entity),
            onError: () => _reportImageLoadResult(result: BinaryResultValue.failure, entityOverride: entity),
            errorBuilder: (_, _) =>
                GlintState(kind: GlintStateKind.error, title: context.l10n.wallpaperDownloadedWallpaperUnavailable),
          )
        : ProgressiveWallpaperImage(
            display: WallpaperDisplaySource.of(entity),
            onThumbnailOnly: () => _reportImageLoadResult(result: BinaryResultValue.success, entityOverride: entity),
            onPictureSize: (Size size) => _onPictureSize(size, entity),
            onError: () => _reportImageLoadResult(result: BinaryResultValue.failure, entityOverride: entity),
            errorBuilder: (_, _) =>
                Center(child: Icon(PrismIcons.cancelFilled, color: _chromeColor(context, paletteLoading, state))),
          );
    // A live wall plays its video over the still, which is the poster frame.
    final WallLive? live = localFile == null ? _liveOf(entity) : null;
    final Widget image = live == null ? still : LiveWallVideo(live: live, poster: still, surface: LiveSurface.detail);
    // A colour variant cross-fades in over the one on screen, which stays opaque under it, so the card never dims.
    final Key shown = ValueKey<String>('${entity.source.name}:${entity.id}');
    return SizedBox.expand(
      child: AnimatedSwitcher(
        duration: context.motion(PrismDurations.base),
        switchInCurve: PrismCurves.enter,
        layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
        transitionBuilder: (child, animation) =>
            child.key == shown ? FadeTransition(opacity: animation, child: child) : child,
        child: KeyedSubtree(
          key: shown,
          child: _HueTint(tint: state.tint, duration: context.motion(PrismDurations.base), child: image),
        ),
      ),
    );
  }

  Future<File?> _offlinePreviewFor(FeedItemEntity entity) {
    if (entity.source == WallpaperSource.prism && !BundledWallpapers.isStarter(entity)) {
      return Future<File?>.value();
    }
    final String url = entity.fullUrl.trim();
    final String key = '${entity.source.wireValue}\u0000${entity.id}\u0000$url';
    if (_offlinePreviewKey != key) {
      _offlinePreviewKey = key;
      _offlinePreviewFuture = WallpaperService.resolveToLocalFile(
        url,
        allowNetwork: false,
        wallpaperId: entity.id,
        wallpaperSource: entity.source,
      ).then<File?>((File file) => file).catchError((Object _) => null);
    }
    return _offlinePreviewFuture ?? Future<File?>.value();
  }

  Color _chromeColor(BuildContext context, bool paletteLoading, WallpaperDetailLoaded state) {
    if (paletteLoading) return Theme.of(context).colorScheme.secondary;
    final accent = state.accent;
    return accent == null ? Colors.white : onColor(accent);
  }

  String _formatDate(DateTime date, AppLocalizations l10n, Locale locale) {
    final local = date.toLocal();
    final now = DateTime.now();
    if (now.difference(local).inDays < 7) {
      return localizedRelativeTime(l10n, local, locale: locale);
    }
    return (local.year == now.year ? DateFormat.MMMd(l10n.localeName) : DateFormat.yMMMd(l10n.localeName)).format(
      local,
    );
  }
}

/// The tint [t] of the way from [a] to [b]. Colours blend in HSL space and the hue takes the short way round. A blend in
/// RGB passes through grey between opposite hues, and a grey tint takes the colour out of the wallpaper. With no tint
/// at one end, the other fades in or out.
@visibleForTesting
Color? lerpHueTint(Color? a, Color? b, double t) {
  if (a == null || b == null) return Color.lerp(a, b, t);
  final HSLColor from = HSLColor.fromColor(a);
  final HSLColor to = HSLColor.fromColor(b);
  final double sweep = ((to.hue - from.hue + 540) % 360) - 180;
  return HSLColor.fromAHSL(
    lerpDouble(from.alpha, to.alpha, t)!,
    (from.hue + sweep * t) % 360,
    lerpDouble(from.saturation, to.saturation, t)!,
    lerpDouble(from.lightness, to.lightness, t)!,
  ).toColor();
}

class _HueTintTween extends Tween<Color?> {
  _HueTintTween({super.begin, super.end});

  @override
  Color? lerp(double t) => lerpHueTint(begin, end, t);
}

/// Shows [child] with the hue of [tint]. A new tint slides over from the one on screen, and no tint fades the hue out.
class _HueTint extends StatefulWidget {
  const _HueTint({required this.tint, required this.duration, required this.child});

  final Color? tint;
  final Duration duration;
  final Widget child;

  @override
  State<_HueTint> createState() => _HueTintState();
}

class _HueTintState extends State<_HueTint> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.duration)..value = 1;
  late _HueTintTween _tween = _HueTintTween(begin: widget.tint, end: widget.tint);
  // Keeps the picture mounted when the filter wrapper appears or goes, so it does not reload.
  final GlobalKey _picture = GlobalKey();

  Color? get _shown => _tween.transform(PrismCurves.enter.transform(_controller.value));

  @override
  void didUpdateWidget(_HueTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tint == widget.tint) return;
    _tween = _HueTintTween(begin: _shown, end: widget.tint);
    _controller
      ..duration = widget.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: RepaintBoundary(key: _picture, child: widget.child),
      builder: (BuildContext context, Widget? child) {
        final Color? tint = _shown;
        return tint == null ? child! : ColorFiltered(colorFilter: ColorFilter.mode(tint, BlendMode.hue), child: child);
      },
    );
  }
}

/// Platform scroll physics that first offer each release to [onRelease]. When it returns an offset, the page springs
/// there from the release velocity, so the drag and the snap are one motion.
class _SimilarSnapPhysics extends ScrollPhysics {
  const _SimilarSnapPhysics({required this.onRelease, super.parent});

  final double? Function(ScrollMetrics position, double velocity) onRelease;

  /// Critically damped: about 330 ms to settle within 2%, near [PrismDurations.slow].
  static final SpringDescription _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 300);

  @override
  _SimilarSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SimilarSnapPhysics(onRelease: onRelease, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final double? target = position.outOfRange ? null : onRelease(position, velocity);
    final Tolerance tolerance = toleranceFor(position);
    if (target == null || (target - position.pixels).abs() <= tolerance.distance) {
      return super.createBallisticSimulation(position, velocity);
    }
    // A critically damped spring overshoots when it starts faster than this toward its target. Past it, "More like
    // this" would slide under the header and come back.
    final double distance = target - position.pixels;
    final double limit = sqrt(_spring.stiffness / _spring.mass) * distance.abs();
    return ScrollSpringSimulation(
      _spring,
      position.pixels,
      target,
      velocity.clamp(-limit, limit),
      tolerance: tolerance,
    );
  }
}

/// Paints [color], and eases to a new one over [PrismDurations.base].
class _PageTint extends StatelessWidget {
  const _PageTint({super.key, required this.color, this.child});

  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: color),
    duration: context.motion(PrismDurations.base),
    curve: PrismCurves.enter,
    child: child,
    builder: (context, shown, child) => ColoredBox(color: shown ?? color, child: child),
  );
}

/// One fact in the details grid.
typedef _Fact = ({String label, String value});
