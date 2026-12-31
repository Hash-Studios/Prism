import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// One result set. Pagination keeps this object; refresh replaces it.
class WallpaperImpressionSession {
  static final Expando<WallpaperImpressionSession> _sessions = Expando<WallpaperImpressionSession>();

  /// Caps per-surface analytics impression events per session so endless scrolling does not flood analytics wire bytes.
  /// Local `onVisible` callbacks remain uncapped for every unique tile.
  static const int defaultMaxTrackedPerSurface = 20;

  WallpaperImpressionSession({String? requestId, this.maxTrackedPerSurface = defaultMaxTrackedPerSurface})
    : requestId = requestId ?? AnalyticsCorrelation.newId();

  final String requestId;
  final int maxTrackedPerSurface;
  final Set<String> _seen = <String>{};
  final Map<String, int> _trackedBySurface = <String, int>{};

  String _key(String provider, String itemId, String? surface) =>
      surface == null ? '$provider:$itemId' : '$surface:$provider:$itemId';

  bool contains(String provider, String itemId, {String? surface}) => _seen.contains(_key(provider, itemId, surface));

  bool record(String provider, String itemId, {String? surface}) => _seen.add(_key(provider, itemId, surface));

  bool _claimAnalyticsSlot(String surface) {
    if (maxTrackedPerSurface <= 0) return false;
    final int current = _trackedBySurface[surface] ?? 0;
    if (current >= maxTrackedPerSurface) return false;
    _trackedBySurface[surface] = current + 1;
    return true;
  }

  factory WallpaperImpressionSession.forContext(BuildContext context) {
    final WallpaperImpressionSession? scope = WallpaperImpressionScope.maybeOf(context);
    if (scope != null) return scope;
    final Object owner = Scrollable.maybeOf(context) ?? context;
    return _sessions[owner] ??= WallpaperImpressionSession();
  }
}

class WallpaperImpressionScope extends InheritedWidget {
  const WallpaperImpressionScope({super.key, required this.session, required super.child});
  final WallpaperImpressionSession session;
  static WallpaperImpressionSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WallpaperImpressionScope>()?.session;
  @override
  bool updateShouldNotify(WallpaperImpressionScope oldWidget) => session != oldWidget.session;
}

/// Counts a tile only after at least half its area remains visible for 1000 ms.
class WallpaperImpression extends StatefulWidget {
  const WallpaperImpression({
    super.key,
    required this.itemId,
    required this.provider,
    required this.surface,
    required this.source,
    required this.index,
    required this.child,
    this.session,
    this.onVisible,
  });

  final String itemId;
  final String provider;
  final AnalyticsSurfaceValue surface;
  final String source;
  final int index;
  final Widget child;
  final WallpaperImpressionSession? session;
  final VoidCallback? onVisible;

  @override
  State<WallpaperImpression> createState() => _WallpaperImpressionState();
}

class _WallpaperImpressionState extends State<WallpaperImpression> with WidgetsBindingObserver {
  static const Duration _dwellDuration = Duration(milliseconds: 1000);

  final Set<ScrollPosition> _positions = <ScrollPosition>{};
  Animation<double>? _secondaryAnimation;
  bool _initialized = false;
  Timer? _dwellTimer;
  bool _dwellElapsed = false;
  bool _recorded = false;
  bool _checkScheduled = false;
  bool _passiveFrameWatchArmed = false;
  bool _recheckAfterVisibilityLoss = false;
  late WallpaperImpressionSession _session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _secondaryAnimation?.removeListener(_onRouteAnimation);
    _secondaryAnimation = ModalRoute.of(context)?.secondaryAnimation;
    _secondaryAnimation?.addListener(_onRouteAnimation);
    final WallpaperImpressionSession session =
        widget.session ?? WallpaperImpressionScope.maybeOf(context) ?? WallpaperImpressionSession.forContext(context);
    if (_initialized && _session != session) {
      _recorded = false;
      _cancelDwell();
    }
    _session = session;
    _initialized = true;
    for (final position in _positions) {
      position.removeListener(_onScroll);
    }
    _positions.clear();
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        _positions.add((element.state as ScrollableState).position);
      }
      return true;
    });
    for (final position in _positions) {
      position.addListener(_onScroll);
    }
    if (!TickerMode.valuesOf(context).enabled || !(ModalRoute.isCurrentOf(context) ?? true)) {
      _cancelDwell();
    }
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(WallpaperImpression oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.itemId != widget.itemId ||
        oldWidget.provider != widget.provider ||
        oldWidget.surface != widget.surface) {
      _cancelDwell();
      _recorded = false;
      _session = widget.session ?? WallpaperImpressionSession.forContext(context);
      _scheduleCheck();
    }
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellElapsed = false;
    _recheckAfterVisibilityLoss = false;
  }

  void _startDwell() {
    if (_dwellTimer != null) return;
    _recheckAfterVisibilityLoss = false;
    _dwellTimer = Timer(_dwellDuration, _onDwellTimeout);
    _armPassiveFrameWatch();
  }

  /// Passively observes rendered frames during active dwell (or after a non-scroll visibility loss) without
  /// scheduling any frames of its own, so idle screens stay at 0 scheduled frames while layout shifts still reset dwell.
  void _armPassiveFrameWatch() {
    if (_recorded || _passiveFrameWatchArmed) return;
    _passiveFrameWatchArmed = true;
    WidgetsBinding.instance.addPostFrameCallback(_onRenderedFrame);
  }

  void _onRenderedFrame(Duration _) {
    _passiveFrameWatchArmed = false;
    if (!mounted || _recorded) return;
    if (_dwellTimer == null && !_recheckAfterVisibilityLoss) return;
    if (!_isVisible()) {
      if (_dwellTimer != null) {
        _cancelDwell();
        _recheckAfterVisibilityLoss = true;
      }
      final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
      final bool canReappear =
          TickerMode.valuesOf(context).enabled &&
          (ModalRoute.isCurrentOf(context) ?? true) &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed);
      if (canReappear) {
        _armPassiveFrameWatch();
      }
      return;
    }
    if (_dwellTimer == null && _recheckAfterVisibilityLoss) {
      _startDwell();
      return;
    }
    _armPassiveFrameWatch();
  }

  bool _isVisible() {
    final bool tickerEnabled = TickerMode.valuesOf(context).enabled;
    final bool routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (!tickerEnabled || !routeCurrent) return false;
    final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return false;
    final RenderObject? object = context.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize || object.size.isEmpty) return false;
    final Rect bounds = object.localToGlobal(Offset.zero) & object.size;
    Rect visible = bounds.intersect(Offset.zero & MediaQuery.sizeOf(context));
    RenderObject? ancestor = object.parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport && ancestor is RenderBox) {
        final RenderBox viewport = ancestor as RenderBox;
        visible = visible.intersect(viewport.localToGlobal(Offset.zero) & viewport.size);
      }
      ancestor = ancestor.parent;
    }
    return !visible.isEmpty && visible.width * visible.height >= bounds.width * bounds.height * 0.5;
  }

  void _onRouteAnimation() {
    if (!mounted || _recorded) return;
    if (!(ModalRoute.isCurrentOf(context) ?? true)) {
      _cancelDwell();
      return;
    }
    _scheduleCheck();
  }

  // One check per frame, after layout: the scroll offset changes before the tiles move.
  void _onScroll() {
    if (_recorded || _checkScheduled) return;
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_recorded || _checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted) _check();
    });
  }

  void _onDwellTimeout() {
    _dwellTimer = null;
    if (!mounted || _recorded) return;
    final String surfaceWire = widget.surface.wireValue;
    if (_session.contains(widget.provider, widget.itemId, surface: surfaceWire)) {
      _recorded = true;
      return;
    }
    // A scroll or route update is pending layout on the next frame; defer verification until post-frame geometry settles.
    if (_checkScheduled) {
      _dwellElapsed = true;
      return;
    }
    if (!_isVisible()) {
      _cancelDwell();
      return;
    }
    _record();
  }

  void _check() {
    if (!mounted || _recorded) return;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.postFrameCallbacks) {
      _scheduleCheck();
      return;
    }
    if (!_isVisible()) {
      _cancelDwell();
      return;
    }
    if (_dwellElapsed) {
      _record();
      return;
    }
    _startDwell();
  }

  void _record() {
    _cancelDwell();
    _recorded = true;
    final String surfaceWire = widget.surface.wireValue;
    if (!_session.record(widget.provider, widget.itemId, surface: surfaceWire)) return;
    widget.onVisible?.call();
    if (LowDataMode.enabled.value) return;
    if (!_session._claimAnalyticsSlot(surfaceWire)) return;
    unawaited(
      analytics.track(
        WallpaperImpressionEvent(
          itemId: widget.itemId,
          provider: widget.provider,
          surface: surfaceWire,
          requestId: _session.requestId,
          index: widget.index,
          source: widget.source,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _cancelDwell();
    _secondaryAnimation?.removeListener(_onRouteAnimation);
    for (final position in _positions) {
      position.removeListener(_onScroll);
    }
    _positions.clear();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    TickerMode.valuesOf(context);
    ModalRoute.isCurrentOf(context);
    return widget.child;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _cancelDwell();
    if (state != AppLifecycleState.resumed || !mounted || _recorded) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle && !_checkScheduled) {
      if (_isVisible()) {
        _startDwell();
      }
      return;
    }
    _scheduleCheck();
  }
}
