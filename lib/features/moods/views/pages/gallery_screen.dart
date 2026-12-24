import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/home/wallpapers/loading.dart';
import 'package:Prism/core/widgets/prism/prism_page.dart';
import 'package:Prism/features/moods/biz/gallery_walls_cubit.dart';
import 'package:Prism/features/moods/views/widgets/wall_ids_grid.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The comma-separated wall ids of a gallery link, trimmed and without repeats.
List<String> galleryWallIds(String raw) =>
    raw.split(',').map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList(growable: false);

/// The exact walls of a gallery push, in the order the push sent them.
@RoutePage()
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, @QueryParam('ids') this.ids = '', @QueryParam('source') this.source = 'link'});

  /// Comma-separated wall ids.
  final String ids;

  /// Where the user opened the page, for example 'push' or 'link'. For analytics.
  final String source;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late final GalleryWallsCubit _cubit;
  late final LifecycleDwellSession _dwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  int _itemsOpened = 0;
  int? _ttfoMs;
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _cubit = getIt<GalleryWallsCubit>()..load(galleryWallIds(widget.ids));
    _trackOpened();
  }

  void _onDwellLifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_isVisible) return;
        if (_dwell.tracker.isActive) {
          _dwell.resume();
        } else {
          _itemsOpened = 0;
          _ttfoMs = null;
          _dwell.start();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _flushDwell();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _dwell.pause();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _isVisible = visible;
    _dwell.setVisible(visible);
    if (visible && _dwell.isResumed && !_dwell.tracker.isActive) {
      _itemsOpened = 0;
      _ttfoMs = null;
      _dwell.start();
    }
  }

  @override
  void didUpdateWidget(GalleryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool changed = oldWidget.ids != widget.ids || oldWidget.source != widget.source;
    if (changed) {
      _flushDwell();
      if (_isVisible && _dwell.isResumed) {
        _dwell.start();
      }
    }
    if (oldWidget.ids != widget.ids) unawaited(_cubit.load(galleryWallIds(widget.ids)));
    if (changed) _trackOpened();
  }

  void _recordTileOpened() {
    _ttfoMs ??= _dwell.elapsedMs;
    _itemsOpened++;
  }

  void _flushDwell() {
    if (!_dwell.tracker.isActive) return;
    final int durationMs = _dwell.finish();
    final int itemsOpened = _itemsOpened;
    final int? ttfoMs = _ttfoMs;
    _itemsOpened = 0;
    _ttfoMs = null;
    if (durationMs <= 0 && itemsOpened == 0) return;
    unawaited(
      analytics.track(
        DiscoveryDwellEvent(
          surface: AnalyticsSurfaceValue.galleryScreen,
          durationMs: durationMs,
          itemsOpened: itemsOpened,
          timeToFirstOpenMs: ttfoMs,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _flushDwell();
    _dwell.dispose();
    unawaited(_cubit.close());
    super.dispose();
  }

  void _trackOpened() {
    unawaited(analytics.track(GalleryOpenedEvent(source: widget.source, wallCount: galleryWallIds(widget.ids).length)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PrismPage(
      title: l10n.galleryScreenTitle,
      body: BlocBuilder<GalleryWallsCubit, GalleryWallsState>(
        bloc: _cubit,
        builder: (_, state) {
          return switch (state) {
            GalleryWallsLoading() => const LoadingCards(useFeedLayout: true),
            GalleryWallsFailed() => GlintState(
              kind: GlintStateKind.error,
              title: l10n.moodLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: () {
                unawaited(
                  analytics.track(
                    const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.galleryScreen, cta: 'retry'),
                  ),
                );
                unawaited(_cubit.load(galleryWallIds(widget.ids)));
              },
            ),
            GalleryWallsLoaded(:final walls) when walls.isEmpty => GlintState(
              kind: GlintStateKind.empty,
              title: l10n.galleryEmptyTitle,
              body: l10n.galleryEmptyBody,
            ),
            GalleryWallsLoaded(:final walls) => WallIdsGrid(
              walls: walls,
              surface: AnalyticsSurfaceValue.galleryScreen,
              sourceContext: 'gallery_screen',
              scrollListName: ScrollListNameValue.galleryGrid,
              onTileOpened: _recordTileOpened,
            ),
          };
        },
      ),
    );
  }
}
