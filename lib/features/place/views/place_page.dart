import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/place_rollback_sheet.dart';
import 'package:Prism/features/place/biz/place_cubit.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/place/views/place_wall.dart';
import 'package:Prism/features/place/views/widgets/place_canvas_view.dart';
import 'package:Prism/features/place/views/widgets/place_cooldown_ring.dart';
import 'package:Prism/features/place/views/widgets/place_palette_bar.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The week's shared canvas, or its final wall once the week ends. With the flag off it shows nothing and reads nothing.
@RoutePage()
class PlacePage extends StatelessWidget {
  const PlacePage({super.key, this.source = 'deep_link'});

  /// Where the user came from, for analytics: home, drops, push or deep_link.
  final String source;

  @override
  Widget build(BuildContext context) {
    if (!PlaceConfig.enabled) {
      return PrismPage(
        title: context.l10n.placeTitle,
        body: GlintState(kind: GlintStateKind.nothingNew, title: context.l10n.placeRefusedDisabled),
      );
    }
    final String uid = app_state.prismUser.hasAccount ? app_state.prismUser.id.trim() : '';
    final bool frozenOnly = source == 'drops' || source == 'push' || source == 'inbox';
    return BlocProvider<PlaceCubit>(
      create: (_) => PlaceCubit(getIt<PlaceRepository>(), uid: uid, frozenOnly: frozenOnly)..load(),
      child: _PlaceView(source: source),
    );
  }
}

class _PlaceView extends StatefulWidget {
  const _PlaceView({required this.source});

  final String source;

  @override
  State<_PlaceView> createState() => _PlaceViewState();
}

class _PlaceViewState extends State<_PlaceView> {
  late final LifecycleDwellSession _dwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  bool _visible = true;
  bool _appResumed = true;
  bool _selecting = false;
  PlaceArea? _area;
  Timer? _readyTimer;
  bool _opened = false;
  int _lastRefusalSeq = 0;
  int _pixelsPlaced = 0;
  bool _zoomTracked = false;
  bool _guestBlockedTracked = false;
  bool _findMinePending = false;
  String? _lastWeekKey;
  String _lastStatus = 'none';

  void _onDwellLifecycle(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncDwell();
  }

  void _syncDwell() {
    if (_visible && _appResumed) {
      _dwell.resume();
    } else {
      _dwell.pause();
    }
  }

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final bool tickerEnabled = TickerMode.valuesOf(context).enabled;
    _visible = isCurrent && tickerEnabled;
    _syncDwell();
  }

  @override
  void dispose() {
    final int durationMs = _dwell.finish();
    _dwell.dispose();
    unawaited(
      analytics.track(
        PlaceSessionEndEvent(
          durationMs: durationMs,
          pixelsPlaced: _pixelsPlaced,
          status: _lastStatus,
          weekKey: _lastWeekKey,
        ),
      ),
    );
    _readyTimer?.cancel();
    super.dispose();
  }

  /// Rebuilds once the cooldown ends, so the place button turns on without a tap.
  void _scheduleReady(DateTime? nextAt) {
    _readyTimer?.cancel();
    if (nextAt == null) return;
    final Duration wait = nextAt.difference(DateTime.now());
    if (wait > Duration.zero) _readyTimer = Timer(wait, () => mounted ? setState(() {}) : null);
  }

  String _refusalText(BuildContext context, PlaceRefusal refusal) => switch (refusal) {
    PlaceRefusal.cooldown => context.l10n.placeRefusedCooldown,
    PlaceRefusal.tooNew => context.l10n.placeRefusedTooNew,
    PlaceRefusal.banned => context.l10n.placeRefusedBanned,
    PlaceRefusal.closed => context.l10n.placeRefusedClosed,
    PlaceRefusal.disabled => context.l10n.placeRefusedDisabled,
    PlaceRefusal.guest => context.l10n.placeRefusedGuest,
    PlaceRefusal.failed => context.l10n.placeFailed,
    PlaceRefusal.unconfirmed => context.l10n.placeUnconfirmed,
  };

  Future<void> _place(PlaceCubit cubit) async {
    final int colour = cubit.state.colour;
    final String? weekKey = cubit.state.canvas?.weekKey;
    final Stopwatch timer = Stopwatch()..start();
    unawaited(analytics.track(PlaceActionEvent(action: 'place_attempt', weekKey: weekKey, colour: colour)));
    if (!await cubit.place()) return;
    _pixelsPlaced++;
    PrismHaptics.success();
    placeTrackPlaced(
      colour,
      weekKey: weekKey,
      placementsInSession: _pixelsPlaced,
      durationMs: timer.elapsedMilliseconds,
    );
  }

  Future<void> _rollback(PlaceCanvas canvas, PlaceArea area) async {
    final int? changed = await showPlaceRollbackSheet(context, weekKey: canvas.weekKey, area: area);
    if (!mounted || changed == null) return;
    setState(() {
      _selecting = false;
      _area = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PlaceCubit, PlaceState>(
      listenWhen: (PlaceState a, PlaceState b) =>
          a.refusalSeq != b.refusalSeq || a.nextAt != b.nextAt || a.status != b.status || a.canvas != b.canvas,
      listener: (BuildContext context, PlaceState state) {
        _scheduleReady(state.nextAt);
        if ((_selecting || _area != null) && !(state.canvas?.isOpenAt(DateTime.now()) ?? false)) {
          setState(() {
            _selecting = false;
            _area = null;
          });
        }
        if (state.canvas != null) {
          _lastWeekKey = state.canvas!.weekKey;
          _lastStatus = state.canvas!.status.name;
        }
        if (state.status == LoadStatus.failure) {
          unawaited(analytics.track(PlaceActionEvent(action: 'load_failed', weekKey: _lastWeekKey)));
        }
        if (state.status == LoadStatus.success && !_opened) {
          _opened = true;
          placeTrackOpened(widget.source, state.canvas, isGuest: context.read<PlaceCubit>().uid.isEmpty);
        }
        if (state.refusalSeq != _lastRefusalSeq) {
          _lastRefusalSeq = state.refusalSeq;
          final PlaceRefusal? refusal = state.refusal;
          if (refusal != null) {
            PrismHaptics.error();
            placeTrackRefused(
              refusal,
              weekKey: state.canvas?.weekKey,
              action: _findMinePending ? 'find_mine' : 'place',
            );
            toasts.error(_refusalText(context, refusal));
          }
        }
      },
      builder: (BuildContext context, PlaceState state) {
        final PlaceCanvas? canvas = state.canvas;
        final bool admin = app_state.isAdminUser();
        final bool open = canvas != null && canvas.isOpenAt(DateTime.now());
        return PrismPage(
          title: state.frozen ? context.l10n.placeFinalTitle : context.l10n.placeTitle,
          maxContentWidth: double.infinity,
          actions: <Widget>[
            if (canvas != null && admin && open)
              PrismIconButton(
                icon: _selecting ? Icons.close_rounded : Icons.select_all_rounded,
                tooltip: context.l10n.placeRollbackTitle,
                onPressed: () => setState(() {
                  _selecting = !_selecting;
                  _area = null;
                }),
              ),
            if (canvas != null)
              PrismIconButton(
                icon: Icons.flag_rounded,
                tooltip: context.l10n.placeReport,
                onPressed: () =>
                    showContentReportSheet(context, contentType: 'place', targetFirestoreDocId: canvas.weekKey),
              ),
          ],
          body: switch (state.status) {
            LoadStatus.initial ||
            LoadStatus.loading => GlintState(kind: GlintStateKind.loading, title: context.l10n.placeTitle),
            LoadStatus.failure => GlintState(
              kind: GlintStateKind.error,
              title: context.l10n.placeLoadFailed,
              body: context.l10n.errorNetwork,
              actionLabel: context.l10n.actionRetry,
              onAction: () {
                unawaited(analytics.track(PlaceActionEvent(action: 'retry', weekKey: _lastWeekKey)));
                context.read<PlaceCubit>().load();
              },
            ),
            LoadStatus.success when canvas == null || state.pixels == null => GlintState(
              kind: GlintStateKind.nothingNew,
              title: context.l10n.placeRefusedClosed,
            ),
            LoadStatus.success => _body(context, state, canvas!, open: open),
          },
        );
      },
    );
  }

  Widget _body(BuildContext context, PlaceState state, PlaceCanvas canvas, {required bool open}) {
    final PlaceCubit cubit = context.read<PlaceCubit>();
    final TextStyle caption = PrismTextStyles.caption(context);
    final bool selecting = _selecting && open;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              selecting
                  ? context.l10n.placeRollbackSelect
                  : state.frozen
                  ? context.l10n.placeCredits(canvas.contributors, canvas.placements)
                  : context.l10n.placeEndsIn(placeTimeLeft(canvas.endsAt.difference(DateTime.now()))),
              style: caption,
            ),
          ),
        ),
        const SizedBox(height: PrismSpace.sm),
        Expanded(
          child: PlaceCanvasView(
            pixels: state.pixels!,
            cursor: open && !selecting ? state.cursor : null,
            highlight: state.showMine ? state.mine?.toSet() : null,
            onTapPixel: open
                ? (int x, int y) {
                    unawaited(analytics.track(PlaceActionEvent(action: 'pixel_selected', weekKey: canvas.weekKey)));
                    cubit.select(x, y);
                  }
                : null,
            selectingArea: selecting,
            area: selecting ? _area : null,
            onArea: (PlaceArea area) => setState(() => _area = area),
            onInteraction: () {
              if (_zoomTracked) return;
              _zoomTracked = true;
              unawaited(analytics.track(PlaceActionEvent(action: 'canvas_zoomed', weekKey: canvas.weekKey)));
            },
          ),
        ),
        const SizedBox(height: PrismSpace.md),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
            child: selecting
                ? PrismButton(
                    label: context.l10n.placeRollbackAction,
                    expand: true,
                    variant: PrismButtonVariant.danger,
                    onPressed: _area == null ? null : () => _rollback(canvas, _area!),
                  )
                : state.frozen
                ? _frozenActions(context, state, canvas)
                : _placeActions(context, state, cubit),
          ),
        ),
      ],
    );
  }

  Widget _placeActions(BuildContext context, PlaceState state, PlaceCubit cubit) {
    if (cubit.uid.isEmpty) {
      if (!_guestBlockedTracked) {
        _guestBlockedTracked = true;
        unawaited(analytics.track(PlaceActionEvent(action: 'guest_blocked', weekKey: state.canvas?.weekKey)));
      }
      return Text(context.l10n.placeSignInToDraw, style: PrismTextStyles.body(context), textAlign: TextAlign.center);
    }
    final bool ready = cubit.canPlaceAt(DateTime.now());
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PlacePaletteBar(
          selected: state.colour,
          onSelected: (int colour) {
            unawaited(
              analytics.track(
                PlaceActionEvent(action: 'colour_picked', weekKey: state.canvas?.weekKey, colour: colour),
              ),
            );
            cubit.pickColour(colour);
          },
        ),
        const SizedBox(height: PrismSpace.sm),
        Row(
          children: <Widget>[
            PlaceCooldownRing(nextAt: state.nextAt, cooldown: state.cooldown),
            const SizedBox(width: PrismSpace.md),
            Expanded(
              child: PrismButton(
                label: state.cursor == null ? context.l10n.placePickPixel : context.l10n.placePlacePixel,
                expand: true,
                loading: state.placing,
                onPressed: ready ? () => _place(cubit) : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _frozenActions(BuildContext context, PlaceState state, PlaceCanvas canvas) {
    final PlaceCubit cubit = context.read<PlaceCubit>();
    final List<int>? mine = state.mine;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (state.showMine && mine != null)
          Padding(
            padding: const EdgeInsets.only(bottom: PrismSpace.sm),
            child: Text(
              mine.isEmpty ? context.l10n.placeNoneOfMine : context.l10n.placeMineCount(mine.length),
              style: PrismTextStyles.body(context),
            ),
          ),
        Row(
          children: <Widget>[
            if (cubit.uid.isNotEmpty)
              Expanded(
                child: PrismButton(
                  label: state.showMine ? context.l10n.placeShowAll : context.l10n.placeFindMine,
                  variant: PrismButtonVariant.tonal,
                  expand: true,
                  onPressed: () async {
                    if (_findMinePending) return;
                    final bool first = state.mine == null;
                    _findMinePending = true;
                    try {
                      await cubit.toggleMine();
                    } finally {
                      // The cubit's refusal reaches the listener one microtask after toggleMine ends.
                      scheduleMicrotask(() => _findMinePending = false);
                    }
                    final List<int>? found = cubit.state.mine;
                    if (mounted && first && found != null) placeTrackFindMine(found.length);
                  },
                ),
              ),
            if (cubit.uid.isNotEmpty && canvas.wallUrl.isNotEmpty) const SizedBox(width: PrismSpace.md),
            if (canvas.wallUrl.isNotEmpty)
              Expanded(
                child: PrismButton(
                  label: context.l10n.coreSetWallpaper,
                  expand: true,
                  onPressed: () {
                    unawaited(analytics.track(PlaceActionEvent(action: 'set_wallpaper', weekKey: canvas.weekKey)));
                    context.router.push(
                      WallpaperDetailRoute(entity: placeWallFeedItem(canvas, title: context.l10n.placeFinalTitle)),
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// `2d 4h`, `3h 12m` or `12m`.
String placeTimeLeft(Duration left) {
  if (left.isNegative) return '0m';
  if (left.inDays > 0) return '${left.inDays}d ${left.inHours % 24}h';
  if (left.inHours > 0) return '${left.inHours}h ${left.inMinutes % 60}m';
  return '${left.inMinutes}m';
}
