import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/features/drops/biz/bloc/drops_bloc.j.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/views/preview/phone_screen_overlay.dart';
import 'package:Prism/features/drops/views/preview/preview_bottom_bar.dart';
import 'package:Prism/features/drops/views/preview/preview_chrome.dart';
import 'package:Prism/features/drops/views/preview/preview_wall_page.dart';
import 'package:Prism/features/drops/views/widgets/drop_actions.dart';
import 'package:Prism/features/drops/views/widgets/drop_wall_tiles.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens the full-screen preview of the live Drop at [wall]. Reads the [DropsBloc] from [context].
Future<void> openDropPreview(BuildContext context, {required DropWall wall}) async {
  final DropsBloc bloc = context.read<DropsBloc>();
  if (bloc.state.drop == null) return;
  PrismHaptics.tap();
  await Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: context.motion(PrismDurations.base),
      reverseTransitionDuration: context.motion(PrismDurations.fast),
      pageBuilder: (_, _, _) => BlocProvider<DropsBloc>.value(
        value: bloc,
        child: DropPreviewPage(wallId: wall.id),
      ),
      transitionsBuilder: (_, animation, _, child) {
        return PrismEased(
          animation: animation,
          builder: (eased) => FadeTransition(
            opacity: eased,
            child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(eased), child: child),
          ),
        );
      },
    ),
  );
}

/// Resolves a preview independently when opened outside the Drops page.
@RoutePage(name: 'DropPreviewRoute')
class DropPreviewRoutePage extends StatelessWidget {
  const DropPreviewRoutePage({
    super.key,
    @PathParam('weekKey') required this.weekKey,
    @PathParam('wallId') required this.wallId,
    this.bloc,
  });

  final String weekKey;
  final String wallId;
  final DropsBloc? bloc;

  @override
  Widget build(BuildContext context) {
    final Widget child = _ResolvedDropPreview(weekKey: weekKey, wallId: wallId);
    final DropsBloc? existing = bloc;
    if (existing != null) return BlocProvider<DropsBloc>.value(value: existing, child: child);
    return BlocProvider<DropsBloc>(
      create: (_) => getIt<DropsBloc>()
        ..setSurface('drop_preview')
        ..add(DropsEvent.started(weekKey: weekKey)),
      child: child,
    );
  }
}

class _ResolvedDropPreview extends StatelessWidget {
  const _ResolvedDropPreview({required this.weekKey, required this.wallId});

  final String weekKey;
  final String wallId;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DropsBloc, DropsState>(
      builder: (context, state) {
        if (state.status == LoadStatus.initial || state.status == LoadStatus.loading) {
          return PrismPage(
            title: context.l10n.economyDropPreviewTitle,
            body: const Center(child: PrismLoader()),
          );
        }
        if (state.status == LoadStatus.failure) {
          return PrismPage(
            title: context.l10n.economyDropPreviewTitle,
            body: GlintState(
              kind: GlintStateKind.error,
              title: context.l10n.economyDropLoadFailed,
              actionLabel: context.l10n.actionRetry,
              onAction: () {
                unawaited(analytics.track(DropActionEvent(action: 'retry', weekKey: weekKey, wallId: wallId)));
                context.read<DropsBloc>().add(const DropsEvent.refreshed());
              },
            ),
          );
        }
        final DropEntity? drop = state.drop;
        if (drop == null || drop.weekKey != weekKey || !drop.walls.any((wall) => wall.id == wallId)) {
          return PrismPage(
            title: context.l10n.economyDropPreviewTitle,
            body: GlintState(kind: GlintStateKind.empty, title: context.l10n.economyDropWallpaperUnavailable),
          );
        }
        return DropPreviewPage(key: ValueKey<String>('$weekKey/$wallId'), wallId: wallId);
      },
    );
  }
}

/// The pager over every wall of the live Drop, starting at [wallId].
class DropPreviewPage extends StatefulWidget {
  const DropPreviewPage({super.key, required this.wallId});

  final String wallId;

  @override
  State<DropPreviewPage> createState() => _DropPreviewPageState();
}

class _DropPreviewPageState extends State<DropPreviewPage> {
  late final PageController _pages;
  late final ValueNotifier<int> _index;
  DropPreviewMode _mode = DropPreviewMode.lockScreen;
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  String? _weekKey;

  @override
  void initState() {
    super.initState();
    final DropEntity? drop = context.read<DropsBloc>().state.drop;
    _weekKey = drop?.weekKey;
    final List<DropWall> walls = drop?.walls ?? const <DropWall>[];
    final int start = math.max(0, walls.indexWhere((w) => w.id == widget.wallId));
    _index = ValueNotifier<int>(start);
    _pages = PageController(initialPage: start, viewportFraction: 0.82);
    _dwell
      ..attach()
      ..start();
    unawaited(analytics.track(DropActionEvent(action: 'preview_opened', weekKey: _weekKey, wallId: widget.wallId)));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A wall page over this one counts its own time.
    _dwell.setVisible(ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    final int durationMs = _dwell.finish();
    _dwell.dispose();
    unawaited(
      analytics.track(
        DropActionEvent(action: 'preview_closed', weekKey: _weekKey, wallId: widget.wallId, durationMs: durationMs),
      ),
    );
    _pages.dispose();
    _index.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocBuilder<DropsBloc, DropsState>(
        builder: (context, state) {
          final DropEntity? drop = state.drop;
          if (drop == null || drop.walls.isEmpty) return const SizedBox.shrink();
          final bool isPro = app_state.prismUser.premium;
          return SafeArea(
            child: Column(
              children: <Widget>[
                const SizedBox(height: PrismSpace.xs),
                ValueListenableBuilder<int>(
                  valueListenable: _index,
                  builder: (context, i, _) {
                    final DropWall wall = drop.walls[i];
                    return PreviewHeader(
                      index: i,
                      total: drop.walls.length,
                      wall: wall,
                      owned: state.unlocked.containsKey(wall.id),
                    );
                  },
                ),
                const SizedBox(height: PrismSpace.sm),
                PreviewModeToggle(
                  mode: _mode,
                  onChanged: (mode) {
                    unawaited(
                      analytics.track(
                        DropActionEvent(action: 'preview_mode', weekKey: drop.weekKey, detail: mode.name),
                      ),
                    );
                    setState(() => _mode = mode);
                  },
                ),
                const SizedBox(height: PrismSpace.sm),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final double height = math.min(box.maxHeight, MediaQuery.sizeOf(context).height * 0.72);
                      return PageView.builder(
                        controller: _pages,
                        itemCount: drop.walls.length,
                        onPageChanged: (i) {
                          _index.value = i;
                          unawaited(
                            analytics.track(
                              DropActionEvent(
                                action: 'preview_swiped',
                                weekKey: drop.weekKey,
                                wallId: drop.walls[i].id,
                              ),
                            ),
                          );
                        },
                        itemBuilder: (context, i) {
                          final DropWall wall = drop.walls[i];
                          return _PageScale(
                            controller: _pages,
                            index: i,
                            child: PreviewWallPage(
                              wall: wall,
                              mode: _mode,
                              now: state.now,
                              height: height,
                              heroTag: state.unlocked.containsKey(wall.id) ? _heroTag(drop, i, wall) : null,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: _index,
                  builder: (context, i, _) {
                    final DropWall wall = drop.walls[i];
                    final DropUnlock? unlock = state.unlocked[wall.id];
                    return PreviewBottomBar(
                      drop: drop,
                      now: state.now,
                      owned: unlock != null,
                      busy: state.busyKey == wall.id,
                      isPro: isPro,
                      onUnlock: () => askToUnlock(context, state, wall),
                      onOpen: () {
                        if (unlock != null) {
                          openDropWall(context, wall, unlock, heroTag: _heroTag(drop, i, wall), haptic: false);
                        }
                      },
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _heroTag(DropEntity drop, int index, DropWall wall) =>
      prismHeroTag(this, index, 'drop-preview-${drop.weekKey}-${wall.id}');
}

class _PageScale extends StatelessWidget {
  const _PageScale({required this.controller, required this.index, required this.child});

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final double page = controller.hasClients && controller.position.haveDimensions
            ? controller.page ?? index.toDouble()
            : controller.initialPage.toDouble();
        final double scale = 1 - 0.07 * (page - index).abs().clamp(0, 1);
        return Transform.scale(scale: scale, child: child);
      },
    );
  }
}
