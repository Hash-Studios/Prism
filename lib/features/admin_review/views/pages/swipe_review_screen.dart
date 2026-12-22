import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/bloc/review_batch_bloc.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/biz/drop_reserve.dart';
import 'package:Prism/features/admin_review/biz/reject_reasons.dart';
import 'package:Prism/features/admin_review/biz/wall_moderation.dart';
import 'package:Prism/features/admin_review/views/widgets/depth_tier_pill.dart';
import 'package:Prism/features/admin_review/views/widgets/full_screen_image_view.dart';
import 'package:Prism/features/admin_review/views/widgets/moderation_signals.dart';
import 'package:Prism/features/admin_review/views/widgets/reject_reason_sheet.dart';
import 'package:Prism/features/admin_review/views/widgets/swipe_action_overlay.dart';
import 'package:Prism/features/admin_review/views/widgets/swipe_wallpaper_card.dart';
import 'package:Prism/features/admin_review/views/widgets/wall_resubmission_notice.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';

@RoutePage()
class SwipeReviewScreen extends StatefulWidget {
  const SwipeReviewScreen({super.key});

  @override
  State<SwipeReviewScreen> createState() => _SwipeReviewScreenState();
}

enum _SwipePhase { idle, dragging, animating }

class _SwipeReviewScreenState extends State<SwipeReviewScreen> with TickerProviderStateMixin {
  late final ReviewBatchBloc _bloc;
  late final AnimationController _snapBackController;
  Animation<double>? _snapBackAnimation;
  late final AnimationController _dismissController;
  Animation<double>? _dismissAnimation;
  late final Listenable _cardListenable;
  FirestoreDocument? _dismissingWall;
  int _dismissGeneration = 0;
  bool _isAskingRejectReason = false;
  String? _dragWallId;
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  int _sessionActions = 0;

  _SwipePhase _phase = _SwipePhase.idle;
  // The drag moves the cards through this notifier, so a pan frame does not rebuild the page.
  final ValueNotifier<double> _drag = ValueNotifier<double>(0);
  final Set<String> _precachedUrls = <String>{};

  double get _dragX => _drag.value;
  set _dragX(double value) => _drag.value = value;

  static const double _swipeThreshold = 100;
  static const double _velocityThreshold = 500;
  static const int _precacheAheadCount = 4;

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
    _bloc = GetIt.I<ReviewBatchBloc>();
    _bloc.add(const ReviewBatchLoadRequested());

    _snapBackController = AnimationController(vsync: this);
    _dismissController = AnimationController(vsync: this);
    _cardListenable = Listenable.merge(<Listenable>[_snapBackController, _drag]);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _precacheUpcoming(context, _bloc.state);
    });
  }

  @override
  void dispose() {
    unawaited(
      analytics.track(
        AdminReviewActionEvent(
          action: 'swipe_session_ended',
          mode: 'swipe',
          count: _sessionActions,
          durationMs: _dwell.finish(),
        ),
      ),
    );
    _dwell.dispose();
    _snapBackController.dispose();
    _dismissController.dispose();
    _drag.dispose();
    _bloc.close();
    super.dispose();
  }

  static const double _offscreenFactor = 1.5;

  double _maxDragX(double screenWidth) => screenWidth * _offscreenFactor;

  double get _displayX {
    if (_phase == _SwipePhase.animating && _snapBackAnimation != null) {
      return _snapBackAnimation!.value;
    }
    return _dragX;
  }

  void _precacheUpcoming(BuildContext context, ReviewBatchState state) {
    if (!mounted || state.walls.isEmpty) return;
    final int start = state.currentIndex + 1;
    final int end = state.currentIndex + _precacheAheadCount;
    for (int i = start; i <= end && i < state.walls.length; i++) {
      final FirestoreDocument wall = state.walls[i];
      final String url = wall.wallpaperThumb.isNotEmpty ? wall.wallpaperThumb : wall.wallpaperUrl;
      if (url.isEmpty || !_precachedUrls.add(url)) continue;
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(url, cacheManager: PrismImageCache.instance),
          context,
          onError: (Object _, StackTrace? _) {},
        ).catchError((Object _) {}),
      );
    }
  }

  void _clearDismissingOverlay() {
    if (_dismissingWall == null) return;
    _dismissGeneration++;
    _dismissController.stop();
    _dismissController.reset();
    setState(() {
      _dismissingWall = null;
      _dismissAnimation = null;
    });
  }

  void _onPanStart(DragStartDetails details) {
    if (_bloc.state.isBusy || _isAskingRejectReason) return;
    final String? wallId = _bloc.state.currentWall?.id;
    if (wallId == null) return;
    if (_phase == _SwipePhase.animating) {
      _dragX = _displayX;
      _snapBackController.stop();
      _snapBackAnimation = null;
    }
    setState(() {
      _phase = _SwipePhase.dragging;
      _dragWallId = wallId;
    });
  }

  bool _cancelStaleDrag(String? currentWallId) {
    if (_dragWallId == null || _dragWallId == currentWallId) return false;
    setState(() {
      _dragWallId = null;
      _phase = _SwipePhase.idle;
      _dragX = 0;
    });
    return true;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_phase != _SwipePhase.dragging || _cancelStaleDrag(_bloc.state.currentWall?.id)) return;
    final maxX = _maxDragX(MediaQuery.sizeOf(context).width);
    _dragX = (_dragX + details.delta.dx).clamp(-maxX, maxX);
  }

  void _onPanEnd(DragEndDetails details) {
    if (_phase != _SwipePhase.dragging || _cancelStaleDrag(_bloc.state.currentWall?.id)) return;
    final String? wallId = _dragWallId;
    _dragWallId = null;
    final vx = details.velocity.pixelsPerSecond.dx;
    final dx = _dragX;

    if (dx.abs() > _swipeThreshold || vx.abs() > _velocityThreshold) {
      if (dx > 0 || vx > _velocityThreshold) {
        if (_canApproveCurrentWall()) {
          _startDismissAnimation(approve: true, expectedWallId: wallId);
        } else {
          _startSnapBackAnimation();
        }
      } else {
        unawaited(_askRejectReason());
      }
    } else if (dx.abs() < 0.5) {
      setState(() {
        _phase = _SwipePhase.idle;
        _dragX = 0;
      });
    } else {
      _startSnapBackAnimation();
    }
  }

  void _onPanCancel() {
    if (_phase != _SwipePhase.dragging || _isAskingRejectReason) return;
    _dragWallId = null;
    if (_dragX.abs() < 0.5) {
      setState(() {
        _phase = _SwipePhase.idle;
        _dragX = 0;
      });
    } else {
      _startSnapBackAnimation();
    }
  }

  /// A left swipe asks for a reason first. Cancelling snaps the card back.
  Future<void> _askRejectReason() async {
    if (_isAskingRejectReason || _bloc.state.isBusy) return;
    final String? targetWallId = _bloc.state.currentWall?.id;
    if (targetWallId == null) return;
    _isAskingRejectReason = true;
    _dragWallId = targetWallId;
    String? reason;
    try {
      await showRejectReasonSheet(context, onSubmit: (String picked, RejectReason? _) async => reason = picked);
    } finally {
      _isAskingRejectReason = false;
      _dragWallId = null;
    }
    if (!mounted) return;
    if (reason == null || _bloc.state.currentWall?.id != targetWallId) {
      if (_dragX.abs() >= 0.5) {
        _startSnapBackAnimation();
      } else {
        setState(() {
          _phase = _SwipePhase.idle;
          _dragX = 0;
        });
      }
      return;
    }
    _startDismissAnimation(approve: false, reason: reason, expectedWallId: targetWallId);
  }

  void _startDismissAnimation({required bool approve, String? reason, String? expectedWallId}) {
    if (_bloc.state.isBusy) return;
    final FirestoreDocument? outgoing = _bloc.state.currentWall;
    if (outgoing == null) return;
    if (expectedWallId != null && outgoing.id != expectedWallId) return;
    if (_dismissingWall?.id == outgoing.id) return;
    if (approve && !_canApproveCurrentWall()) return;

    PrismHaptics.impact();
    final double maxX = _maxDragX(MediaQuery.sizeOf(context).width);
    final double startX = _displayX;
    final double targetX = approve ? maxX : -maxX;

    _snapBackController.stop();
    _snapBackAnimation = null;
    _dragX = 0;

    final int dismissGen = ++_dismissGeneration;
    _dismissController.duration = context.motion(PrismDurations.fast);
    _dismissAnimation = Tween<double>(
      begin: startX,
      end: targetX,
    ).animate(_dismissController.drive(CurveTween(curve: PrismCurves.exit)));

    setState(() {
      _phase = _SwipePhase.idle;
      _dismissingWall = outgoing;
    });

    // Advance the optimistic bloc state immediately while the outgoing card finishes flying off
    // so the next card promotes cleanly without any ghost-card snap-back.
    _sessionActions++;
    unawaited(
      analytics.track(AdminReviewActionEvent(action: approve ? 'wall_approved' : 'wall_rejected', mode: 'swipe')),
    );
    _bloc.add(
      approve
          ? ReviewBatchSwipeApproved(wallId: outgoing.id)
          : reason == null
          ? ReviewBatchSwipeRejected(wallId: outgoing.id)
          : ReviewBatchSwipeRejected(reason: reason, wallId: outgoing.id),
    );

    _dismissController.forward(from: 0).then((_) {
      if (!mounted || dismissGen != _dismissGeneration) return;
      setState(() {
        _dismissingWall = null;
        _dismissAnimation = null;
      });
      _dismissController.reset();
    });
  }

  void _startSnapBackAnimation() {
    _snapBackController.duration = context.motion(PrismDurations.fast);
    _snapBackAnimation = Tween<double>(
      begin: _dragX,
      end: 0,
    ).animate(_snapBackController.drive(CurveTween(curve: PrismCurves.enter)));

    setState(() {
      _phase = _SwipePhase.animating;
    });

    _snapBackController.forward(from: 0).then((_) {
      if (!mounted || _phase != _SwipePhase.animating) return;
      setState(() {
        _phase = _SwipePhase.idle;
        _dragX = 0;
        _snapBackAnimation = null;
      });
      _snapBackController.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _bloc,
      child: PrismPage(
        title: context.l10n.adminSwipeReview,
        actions: [
          BlocBuilder<ReviewBatchBloc, ReviewBatchState>(
            builder: (context, state) => Padding(
              padding: const EdgeInsets.only(right: PrismSpace.xs),
              child: Text(
                context.l10n.adminReviewProgress(state.walls.isEmpty ? 0 : state.currentIndex + 1, state.walls.length),
                style: PrismTextStyles.caption(context),
              ),
            ),
          ),
        ],
        bottomBar: BlocBuilder<ReviewBatchBloc, ReviewBatchState>(builder: (context, state) => _buildBottomBar(state)),
        body: MultiBlocListener(
          listeners: [
            BlocListener<ReviewBatchBloc, ReviewBatchState>(
              listenWhen: (previous, current) => previous.currentWall?.id != current.currentWall?.id,
              listener: (_, state) => _cancelStaleDrag(state.currentWall?.id),
            ),
            BlocListener<ReviewBatchBloc, ReviewBatchState>(
              listenWhen: (previous, current) =>
                  current.pendingUndos.any((undo) => !previous.pendingUndos.contains(undo)),
              listener: (_, _) => _clearDismissingOverlay(),
            ),
            BlocListener<ReviewBatchBloc, ReviewBatchState>(
              listenWhen: (previous, current) => current.undoCount > previous.undoCount,
              listener: (context, _) => toasts.success(context.l10n.adminUndoSuccessful),
            ),
            BlocListener<ReviewBatchBloc, ReviewBatchState>(
              listenWhen: (previous, current) =>
                  previous.walls != current.walls || previous.currentIndex != current.currentIndex,
              listener: (context, state) => _precacheUpcoming(context, state),
            ),
          ],
          child: BlocConsumer<ReviewBatchBloc, ReviewBatchState>(
            listenWhen: (previous, current) =>
                previous.status != current.status || previous.errorMessage != current.errorMessage,
            listener: (context, state) {
              if (state.status == ReviewBatchStatus.error && state.errorMessage != null) {
                _clearDismissingOverlay();
                unawaited(
                  analytics.track(
                    const AdminReviewActionEvent(action: 'action_failed', mode: 'swipe', detail: 'batch_error'),
                  ),
                );
                toasts.error(context.l10n.adminBatchActionFailed);
              }
            },
            builder: (context, state) {
              if (state.status == ReviewBatchStatus.loading) {
                return _buildLoading();
              }

              if (state.walls.isEmpty) {
                return _buildEmptyState();
              }

              if (!state.hasMoreWalls) {
                return _buildBatchComplete(state);
              }

              return WallResubmissionScope(
                walls: state.walls,
                actions: _bloc.metadataActions,
                child: _buildSwipeArea(state),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoading() {
    return PrismSkeleton(
      child: Padding(
        padding: SwipeWallpaperCard.margin,
        child: LayoutBuilder(
          builder: (context, constraints) => PrismBone(height: constraints.maxHeight, radius: PrismRadius.lg),
        ),
      ),
    );
  }

  Widget _buildSwipeArea(ReviewBatchState state) {
    final currentWall = state.currentWall;
    if (currentWall == null) return const SizedBox.shrink();
    final FirestoreDocument? dismissingWall = _dismissingWall;
    final bool hideCurrentUnderDismiss = dismissingWall != null && dismissingWall.id == currentWall.id;

    return Column(
      children: [
        Expanded(
          child: Semantics(
            label: context.l10n.adminWallpaperToReview,
            customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
              CustomSemanticsAction(label: context.l10n.adminApprove): () => _dismissFromSemantics(approve: true),
              CustomSemanticsAction(label: context.l10n.adminReject): () => _dismissFromSemantics(approve: false),
              if (canReserveForDrop(currentWall))
                CustomSemanticsAction(label: context.l10n.adminReserveForDrop): _reserveForDrop,
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (state.currentIndex + 1 < state.walls.length)
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _cardListenable,
                      builder: (context, child) => Transform.scale(
                        scale: 0.94 + 0.06 * (_displayX.abs() / _swipeThreshold).clamp(0.0, 1.0),
                        child: child,
                      ),
                      child: SwipeWallpaperCard.fromDocument(
                        state.walls[state.currentIndex + 1],
                        key: ValueKey<String>(state.walls[state.currentIndex + 1].id),
                        isTopCard: false,
                      ),
                    ),
                  ),
                if (!hideCurrentUnderDismiss)
                  AnimatedBuilder(
                    animation: _cardListenable,
                    child: SwipeWallpaperCard.fromDocument(currentWall, key: ValueKey<String>(currentWall.id)),
                    builder: (context, child) {
                      final x = _displayX;
                      final swipeProgress = x / _swipeThreshold;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: Transform.translate(
                              offset: Offset(x, 0),
                              child: Transform.rotate(angle: (x / 1000) * 0.3, child: child),
                            ),
                          ),
                          SwipeActionOverlay(swipeProgress: swipeProgress),
                        ],
                      );
                    },
                  ),
                if (dismissingWall != null && _dismissAnimation != null)
                  IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _dismissController,
                      child: SwipeWallpaperCard.fromDocument(
                        dismissingWall,
                        key: ValueKey<String>('dismiss_${dismissingWall.id}'),
                      ),
                      builder: (context, child) {
                        final double x = _dismissAnimation?.value ?? 0;
                        final double swipeProgress = x / _swipeThreshold;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Center(
                              child: Transform.translate(
                                offset: Offset(x, 0),
                                child: Transform.rotate(angle: (x / 1000) * 0.3, child: child),
                              ),
                            ),
                            SwipeActionOverlay(swipeProgress: swipeProgress),
                          ],
                        );
                      },
                    ),
                  ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _onPanStart,
                  onPanUpdate: _onPanUpdate,
                  onPanEnd: _onPanEnd,
                  onPanCancel: _onPanCancel,
                  onTap: () => _showFullImage(currentWall),
                  child: const SizedBox.expand(),
                ),
                // Above the gesture layer so it takes taps. It hides while the card moves, because it does not follow.
                Positioned(
                  top: SwipeWallpaperCard.margin.top + PrismSpace.sm,
                  left: SwipeWallpaperCard.margin.left + PrismSpace.sm,
                  right: SwipeWallpaperCard.margin.right + PrismSpace.sm,
                  child: IgnorePointer(
                    ignoring: _phase != _SwipePhase.idle,
                    child: AnimatedOpacity(
                      opacity: _phase == _SwipePhase.idle ? 1 : 0,
                      duration: context.motion(PrismDurations.fast),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          DepthTierPill(
                            tier: wallDepthTier(currentWall),
                            onChanged: (WallDepthTier picked) =>
                                _bloc.add(ReviewBatchDepthChanged(currentWall.id, picked)),
                          ),
                          ModerationSignals(moderation: wallModeration(currentWall)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: PrismSpace.xxs, bottom: PrismSpace.xs),
          child: Text(context.l10n.adminSwipeInstructions, style: PrismTextStyles.caption(context)),
        ),
      ],
    );
  }

  void _reserveForDrop() {
    if (_bloc.state.isBusy || _isAskingRejectReason) return;
    final FirestoreDocument? wall = _bloc.state.currentWall;
    if (wall == null || !canReserveForDrop(wall)) return;
    PrismHaptics.tap();
    _bloc.add(ReviewBatchSwipeReserved(wallId: wall.id));
  }

  void _dismissFromSemantics({required bool approve}) {
    if (_bloc.state.isBusy || _isAskingRejectReason) return;
    if (approve) {
      if (_canApproveCurrentWall()) _startDismissAnimation(approve: true);
    } else {
      unawaited(_askRejectReason());
    }
  }

  bool _canApproveCurrentWall() {
    final FirestoreDocument? wall = _bloc.state.currentWall;
    if (wall == null) return false;
    final Map<String, dynamic> data = wall.data();
    if (WallKind.parse(data['kind']) != WallKind.live) return true;
    return WallLive.parse(kind: data['kind'], value: data['live'])?.verified == true;
  }

  Widget _buildBottomBar(ReviewBatchState state) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _ActionButton(
          icon: Icons.undo_rounded,
          label: context.l10n.adminUndo,
          enabled: state.canUndo && !state.isBusy,
          onTap: () {
            PrismHaptics.tap();
            _bloc.add(const ReviewBatchUndoRequested());
          },
        ),
        _ActionButton(
          icon: Icons.open_in_full_rounded,
          label: context.l10n.adminView,
          enabled: state.hasMoreWalls,
          onTap: () {
            final wall = state.currentWall;
            if (wall != null) {
              _showFullImage(wall);
            }
          },
        ),
        if (state.currentWall case final FirestoreDocument wall when canReserveForDrop(wall))
          _ActionButton(
            icon: Icons.auto_awesome_motion_outlined,
            label: context.l10n.adminReserve,
            semanticLabel: context.l10n.adminReserveForDrop,
            enabled: !state.isBusy,
            onTap: _reserveForDrop,
          ),
        _ActionButton(
          icon: Icons.skip_next_rounded,
          label: context.l10n.adminSkip,
          enabled: state.hasMoreWalls && !state.isBusy,
          onTap: () {
            if (_isAskingRejectReason) return;
            final FirestoreDocument? wall = _bloc.state.currentWall;
            if (wall == null) return;
            PrismHaptics.tap();
            _bloc.add(ReviewBatchSwipeSkipped(wallId: wall.id));
          },
        ),
        _ActionButton(
          icon: Icons.view_list_rounded,
          label: context.l10n.adminList,
          semanticLabel: context.l10n.adminBackToReviewList,
          onTap: () {
            PrismHaptics.tap();
            context.router.maybePop();
          },
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return GlintState(
      kind: GlintStateKind.nothingNew,
      title: context.l10n.adminAllCaughtUp,
      body: context.l10n.adminNoWallpapersPending,
      actionLabel: context.l10n.adminRefresh,
      onAction: () {
        PrismHaptics.tap();
        _bloc.add(const ReviewBatchLoadRequested());
      },
    );
  }

  Widget _buildBatchComplete(ReviewBatchState state) {
    return GlintState(
      kind: GlintStateKind.nothingNew,
      title: context.l10n.adminBatchComplete,
      body: context.l10n.adminWallpapersRemaining(state.totalPending),
      actionLabel: context.l10n.adminLoadNextBatch,
      onAction: () {
        PrismHaptics.tap();
        _bloc.add(const ReviewBatchNextBatchRequested());
      },
    );
  }

  void _showFullImage(FirestoreDocument wall) {
    final url = wall.wallpaperUrl.isNotEmpty ? wall.wallpaperUrl : wall.wallpaperThumb;
    if (url.isEmpty) return;
    PrismHaptics.tap();
    FullScreenImageView.show(context, url);
  }
}

/// A neutral 56 point circle with an icon and a caption. It dims when [enabled] is false.
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final bool enabled;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: PressScale(
        enabled: enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.38,
            child: SizedBox(
              width: 72,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                    child: Icon(icon, color: cs.onSurface, size: 26),
                  ),
                  const SizedBox(height: PrismSpace.xxs),
                  Text(label, style: PrismTextStyles.caption(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
