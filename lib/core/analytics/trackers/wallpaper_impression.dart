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

/// Coordinates lifecycle observation, scroll listeners, and batched once-per-frame visibility passes across all
/// mounted [WallpaperImpression] tiles. Replaces per-tile `WidgetsBindingObserver`s, per-tile `ScrollPosition`
/// listeners, and duplicate post-frame callbacks with a single shared pass and per-frame viewport rect cache.
class _ImpressionCoordinator with WidgetsBindingObserver {
  _ImpressionCoordinator._();

  static final _ImpressionCoordinator instance = _ImpressionCoordinator._();

  final Set<_WallpaperImpressionState> _active = <_WallpaperImpressionState>{};
  final Map<ScrollPosition, _PositionBucket> _positions = <ScrollPosition, _PositionBucket>{};
  final Set<_WallpaperImpressionState> _pendingChecks = <_WallpaperImpressionState>{};
  final Set<_WallpaperImpressionState> _passiveWatchers = <_WallpaperImpressionState>{};
  bool _observingBinding = false;
  bool _frameCallbackArmed = false;

  void attach(_WallpaperImpressionState state) {
    if (_active.add(state) && !_observingBinding) {
      WidgetsBinding.instance.addObserver(this);
      _observingBinding = true;
    }
  }

  void detach(_WallpaperImpressionState state) {
    _pendingChecks.remove(state);
    _passiveWatchers.remove(state);
    if (_active.remove(state) && _active.isEmpty && _observingBinding) {
      WidgetsBinding.instance.removeObserver(this);
      _observingBinding = false;
    }
  }

  void listenScroll(ScrollPosition position, _WallpaperImpressionState state) {
    final _PositionBucket bucket = _positions.putIfAbsent(position, () {
      void listener() => _onPositionScroll(position);
      position.addListener(listener);
      return _PositionBucket(listener);
    });
    bucket.states.add(state);
  }

  void unlistenScroll(ScrollPosition position, _WallpaperImpressionState state) {
    final _PositionBucket? bucket = _positions[position];
    if (bucket == null) return;
    bucket.states.remove(state);
    if (bucket.states.isEmpty) {
      position.removeListener(bucket.listener);
      _positions.remove(position);
    }
  }

  void _onPositionScroll(ScrollPosition position) {
    final _PositionBucket? bucket = _positions[position];
    if (bucket == null) return;
    for (final _WallpaperImpressionState state in bucket.states) {
      if (!state._recorded) {
        _pendingChecks.add(state);
      }
    }
    if (_pendingChecks.isNotEmpty) {
      _armFrameCallback();
    }
  }

  void scheduleCheck(_WallpaperImpressionState state) {
    if (state._recorded) return;
    _pendingChecks.add(state);
    _armFrameCallback();
  }

  void armPassiveWatch(_WallpaperImpressionState state) {
    if (state._recorded) return;
    _passiveWatchers.add(state);
    _armFrameCallback();
  }

  void disarmPassiveWatch(_WallpaperImpressionState state) {
    _passiveWatchers.remove(state);
  }

  bool isCheckPending(_WallpaperImpressionState state) => _pendingChecks.contains(state);

  /// Passively registers a single post-frame callback without scheduling a frame, keeping idle screens at 0 frames.
  void _armFrameCallback() {
    if (_frameCallbackArmed) return;
    _frameCallbackArmed = true;
    WidgetsBinding.instance.addPostFrameCallback(_onFrame);
  }

  void _onFrame(Duration _) {
    _frameCallbackArmed = false;
    if (_pendingChecks.isEmpty && _passiveWatchers.isEmpty) return;

    final List<_WallpaperImpressionState> checks = _pendingChecks.isEmpty
        ? const <_WallpaperImpressionState>[]
        : _pendingChecks.toList(growable: false);
    _pendingChecks.clear();

    final List<_WallpaperImpressionState> passives = _passiveWatchers.isEmpty
        ? const <_WallpaperImpressionState>[]
        : _passiveWatchers.toList(growable: false);
    _passiveWatchers.clear();

    final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
    final bool lifecycleResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    final Map<RenderBox, Rect> viewportRects = <RenderBox, Rect>{};
    final Set<_WallpaperImpressionState> checkedThisFrame = <_WallpaperImpressionState>{};

    for (final _WallpaperImpressionState state in checks) {
      if (!state.mounted || state._recorded) continue;
      checkedThisFrame.add(state);
      state._runCheck(lifecycleResumed: lifecycleResumed, viewportRects: viewportRects);
    }

    for (final _WallpaperImpressionState state in passives) {
      if (!state.mounted || state._recorded) continue;
      if (checkedThisFrame.contains(state)) {
        // Already checked this frame; re-arm passive watch if still dwelling or awaiting reappearance.
        if (state._dwellTimer != null || state._recheckAfterVisibilityLoss) {
          _passiveWatchers.add(state);
        }
        continue;
      }
      state._runPassiveFrame(lifecycleResumed: lifecycleResumed, viewportRects: viewportRects);
    }

    if (_pendingChecks.isNotEmpty || _passiveWatchers.isNotEmpty) {
      _armFrameCallback();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final List<_WallpaperImpressionState> snapshot = _active.toList(growable: false);
    for (final _WallpaperImpressionState item in snapshot) {
      if (item.mounted) {
        item._handleLifecycleChange(state);
      }
    }
  }
}

class _PositionBucket {
  _PositionBucket(this.listener);

  final VoidCallback listener;
  final Set<_WallpaperImpressionState> states = <_WallpaperImpressionState>{};
}

class _WallpaperImpressionState extends State<WallpaperImpression> {
  static const Duration _dwellDuration = Duration(milliseconds: 1000);

  final List<ScrollPosition> _positions = <ScrollPosition>[];
  Animation<double>? _secondaryAnimation;
  bool _initialized = false;
  Timer? _dwellTimer;
  bool _dwellElapsed = false;
  bool _recorded = false;
  bool _recheckAfterVisibilityLoss = false;
  bool _tickerEnabled = true;
  bool _routeCurrent = true;
  Size _screenSize = Size.zero;
  late WallpaperImpressionSession _session;

  void _detachAllListeners() {
    _ImpressionCoordinator.instance.detach(this);
    _secondaryAnimation?.removeListener(_onRouteAnimation);
    _secondaryAnimation = null;
    for (final ScrollPosition position in _positions) {
      _ImpressionCoordinator.instance.unlistenScroll(position, this);
    }
    _positions.clear();
  }

  void _syncScrollPositions() {
    final List<ScrollPosition> next = <ScrollPosition>[];
    context.visitAncestorElements((Element element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        next.add((element.state as ScrollableState).position);
      }
      return true;
    });
    if (_positions.length == next.length) {
      var identicalList = true;
      for (var i = 0; i < next.length; i++) {
        if (!identical(_positions[i], next[i])) {
          identicalList = false;
          break;
        }
      }
      if (identicalList) return;
    }
    for (final ScrollPosition position in _positions) {
      _ImpressionCoordinator.instance.unlistenScroll(position, this);
    }
    _positions
      ..clear()
      ..addAll(next);
    for (final ScrollPosition position in _positions) {
      _ImpressionCoordinator.instance.listenScroll(position, this);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _screenSize = MediaQuery.sizeOf(context);

    final WallpaperImpressionSession session =
        widget.session ?? WallpaperImpressionScope.maybeOf(context) ?? WallpaperImpressionSession.forContext(context);
    if (_initialized && _session != session) {
      _recorded = false;
      _cancelDwell();
    }
    _session = session;
    _initialized = true;

    if (!_recorded && _session.contains(widget.provider, widget.itemId, surface: widget.surface.wireValue)) {
      _recorded = true;
    }
    if (_recorded) {
      _cancelDwell();
      _detachAllListeners();
      return;
    }

    _ImpressionCoordinator.instance.attach(this);
    final Animation<double>? nextSecondary = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(nextSecondary, _secondaryAnimation)) {
      _secondaryAnimation?.removeListener(_onRouteAnimation);
      _secondaryAnimation = nextSecondary;
      _secondaryAnimation?.addListener(_onRouteAnimation);
    }
    _syncScrollPositions();
    if (!_tickerEnabled || !_routeCurrent) {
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
      _session = widget.session ?? WallpaperImpressionSession.forContext(context);
      _recorded = _session.contains(widget.provider, widget.itemId, surface: widget.surface.wireValue);
      if (_recorded) {
        _detachAllListeners();
      } else {
        _ImpressionCoordinator.instance.attach(this);
        final Animation<double>? nextSecondary = ModalRoute.of(context)?.secondaryAnimation;
        if (!identical(nextSecondary, _secondaryAnimation)) {
          _secondaryAnimation?.removeListener(_onRouteAnimation);
          _secondaryAnimation = nextSecondary;
          _secondaryAnimation?.addListener(_onRouteAnimation);
        }
        _syncScrollPositions();
        _scheduleCheck();
      }
    }
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellElapsed = false;
    _recheckAfterVisibilityLoss = false;
    _ImpressionCoordinator.instance.disarmPassiveWatch(this);
  }

  void _startDwell() {
    if (_dwellTimer != null) return;
    _recheckAfterVisibilityLoss = false;
    _dwellTimer = Timer(_dwellDuration, _onDwellTimeout);
    _ImpressionCoordinator.instance.armPassiveWatch(this);
  }

  void _runPassiveFrame({required bool lifecycleResumed, required Map<RenderBox, Rect> viewportRects}) {
    if (!mounted || _recorded) return;
    if (_dwellTimer == null && !_recheckAfterVisibilityLoss) return;
    if (!_isVisible(lifecycleResumed: lifecycleResumed, viewportRects: viewportRects)) {
      if (_dwellTimer != null) {
        _cancelDwell();
        _recheckAfterVisibilityLoss = true;
      }
      if (_tickerEnabled && _routeCurrent && lifecycleResumed) {
        _ImpressionCoordinator.instance.armPassiveWatch(this);
      }
      return;
    }
    if (_dwellTimer == null && _recheckAfterVisibilityLoss) {
      _startDwell();
      return;
    }
    _ImpressionCoordinator.instance.armPassiveWatch(this);
  }

  bool _isVisible({bool? lifecycleResumed, Map<RenderBox, Rect>? viewportRects}) {
    if (!_tickerEnabled || !_routeCurrent) return false;
    final bool resumed =
        lifecycleResumed ??
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
    if (!resumed) return false;
    final RenderObject? object = context.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize || object.size.isEmpty) return false;
    final Size size = object.size;
    final Rect bounds = object.localToGlobal(Offset.zero) & size;
    Rect visible = bounds.intersect(Offset.zero & _screenSize);
    if (visible.isEmpty) return false;
    RenderObject? ancestor = object.parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport && ancestor is RenderBox) {
        final RenderBox viewport = ancestor as RenderBox;
        final Rect viewportRect = viewportRects != null
            ? (viewportRects[viewport] ??= viewport.localToGlobal(Offset.zero) & viewport.size)
            : (viewport.localToGlobal(Offset.zero) & viewport.size);
        visible = visible.intersect(viewportRect);
        if (visible.isEmpty) return false;
      }
      ancestor = ancestor.parent;
    }
    return visible.width * visible.height >= size.width * size.height * 0.5;
  }

  void _onRouteAnimation() {
    if (!mounted || _recorded) return;
    final bool current = ModalRoute.isCurrentOf(context) ?? true;
    _routeCurrent = current;
    if (!current) {
      _cancelDwell();
      return;
    }
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_recorded) return;
    _ImpressionCoordinator.instance.scheduleCheck(this);
  }

  void _onDwellTimeout() {
    _dwellTimer = null;
    if (!mounted || _recorded) return;
    final String surfaceWire = widget.surface.wireValue;
    if (_session.contains(widget.provider, widget.itemId, surface: surfaceWire)) {
      _recorded = true;
      _detachAllListeners();
      return;
    }
    // A scroll or route update is pending layout on the next frame; defer verification until post-frame geometry settles.
    if (_ImpressionCoordinator.instance.isCheckPending(this)) {
      _dwellElapsed = true;
      return;
    }
    if (!_isVisible()) {
      _cancelDwell();
      return;
    }
    _record();
  }

  void _runCheck({required bool lifecycleResumed, required Map<RenderBox, Rect> viewportRects}) {
    if (!mounted || _recorded) return;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.postFrameCallbacks) {
      _scheduleCheck();
      return;
    }
    if (!_isVisible(lifecycleResumed: lifecycleResumed, viewportRects: viewportRects)) {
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
    _detachAllListeners();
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
    _detachAllListeners();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }

  void _handleLifecycleChange(AppLifecycleState state) {
    _cancelDwell();
    if (state != AppLifecycleState.resumed || !mounted || _recorded) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        !_ImpressionCoordinator.instance.isCheckPending(this)) {
      if (_isVisible(lifecycleResumed: true)) {
        _startDwell();
      }
      return;
    }
    _scheduleCheck();
  }
}
