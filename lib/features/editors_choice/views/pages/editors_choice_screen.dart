import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/home/wallpapers/loading.dart';
import 'package:Prism/core/widgets/prism/prism_page.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/moods/views/widgets/wall_ids_grid.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Every Editors' Choice pick, newest first.
@RoutePage()
class EditorsChoiceScreen extends StatefulWidget {
  const EditorsChoiceScreen({super.key, @QueryParam('source') this.source = 'link'});

  /// Where the user opened the page: 'row' or 'link'. For analytics.
  final String source;

  @override
  State<EditorsChoiceScreen> createState() => _EditorsChoiceScreenState();
}

class _EditorsChoiceScreenState extends State<EditorsChoiceScreen> {
  static const int _loadLimit = 60;

  late final EditorsChoiceCubit _cubit;
  late final LifecycleDwellSession _dwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  int _itemsOpened = 0;
  int? _ttfoMs;
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _cubit = getIt<EditorsChoiceCubit>();
    unawaited(_cubit.load(limit: _loadLimit));
    unawaited(analytics.track(EditorsChoiceOpenedEvent(source: widget.source)));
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
          surface: AnalyticsSurfaceValue.editorsChoiceScreen,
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

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      title: context.l10n.editorsChoiceTitle,
      body: BlocBuilder<EditorsChoiceCubit, EditorsChoiceState>(
        bloc: _cubit,
        builder: (context, state) => _body(context, state),
      ),
    );
  }

  Widget _body(BuildContext context, EditorsChoiceState state) {
    final l10n = context.l10n;
    switch (state) {
      case EditorsChoiceLoading():
        return const LoadingCards(useFeedLayout: true);
      case EditorsChoiceFailed():
        return GlintState(
          kind: GlintStateKind.error,
          title: l10n.editorsChoiceLoadError,
          body: l10n.wallpaperCheckConnection,
          actionLabel: l10n.wallpaperTryAgain,
          onAction: () {
            unawaited(
              analytics.track(
                const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.editorsChoiceScreen, cta: 'retry'),
              ),
            );
            unawaited(_cubit.load(limit: _loadLimit));
          },
        );
      case EditorsChoiceLoaded(:final walls) when walls.isEmpty:
        return GlintState(
          kind: GlintStateKind.empty,
          title: l10n.editorsChoiceEmptyTitle,
          body: l10n.editorsChoiceEmptyBody,
        );
      case EditorsChoiceLoaded(:final walls):
        return WallIdsGrid(
          walls: walls,
          header: l10n.editorsChoiceRowBody,
          surface: AnalyticsSurfaceValue.editorsChoiceScreen,
          sourceContext: 'editors_choice_screen',
          scrollListName: ScrollListNameValue.editorsChoiceGrid,
          onTileOpened: _recordTileOpened,
        );
    }
  }
}
