import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Testable active-foreground stopwatch that accumulates only active foreground milliseconds.
///
/// Call [start] to begin a measurement, [pause] / [resume] (or [onLifecycleChanged]) as foreground state changes, and
/// [finish] to collect the final elapsed foreground milliseconds (>= 0) and reset.
class DwellTracker {
  DwellTracker({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  int _accumulatedMs = 0;
  DateTime? _startedAt;
  bool _running = false;
  bool _active = false;

  bool get isRunning => _running;

  bool get isActive => _active;

  int get elapsedMs {
    if (!_running || _startedAt == null) {
      return _accumulatedMs;
    }
    final int delta = _clock().difference(_startedAt!).inMilliseconds;
    return _accumulatedMs + math.max(0, delta);
  }

  void start() {
    _accumulatedMs = 0;
    _startedAt = _clock();
    _running = true;
    _active = true;
  }

  void pause() {
    if (!_running || _startedAt == null) {
      return;
    }
    final int delta = _clock().difference(_startedAt!).inMilliseconds;
    _accumulatedMs += math.max(0, delta);
    _startedAt = null;
    _running = false;
  }

  void resume() {
    if (!_active || _running) {
      return;
    }
    _startedAt = _clock();
    _running = true;
  }

  void reset() {
    _accumulatedMs = 0;
    _startedAt = null;
    _running = false;
    _active = false;
  }

  /// Stops the tracker, resets it, and returns the accumulated foreground duration in milliseconds (>= 0).
  int finish() {
    final int total = elapsedMs;
    reset();
    return total;
  }

  void onLifecycleChanged(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        resume();
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        pause();
    }
  }
}

/// Lifecycle-aware wrapper around [DwellTracker] that registers with [WidgetsBindingObserver] so active dwell pauses
/// automatically whenever the app is inactive, hidden, paused, or detached, and resumes on foreground return.
class LifecycleDwellSession with WidgetsBindingObserver {
  LifecycleDwellSession({DateTime Function()? clock, void Function(AppLifecycleState state)? onLifecycle})
    : tracker = DwellTracker(clock: clock),
      _onLifecycle = onLifecycle;

  final DwellTracker tracker;
  final void Function(AppLifecycleState state)? _onLifecycle;

  bool _attached = false;
  bool _visible = true;
  bool _resumed = true;

  bool get isAttached => _attached;

  bool get isVisible => _visible;

  bool get isResumed => _resumed;

  bool get isRunning => tracker.isRunning;

  int get elapsedMs => tracker.elapsedMs;

  void attach() {
    if (_attached) {
      return;
    }
    try {
      final AppLifecycleState? current = WidgetsBinding.instance.lifecycleState;
      _resumed = current == null || current == AppLifecycleState.resumed;
      WidgetsBinding.instance.addObserver(this);
      _attached = true;
    } catch (_) {
      _attached = false;
    }
  }

  void detach() {
    if (!_attached) {
      return;
    }
    _attached = false;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
  }

  void start() {
    tracker.start();
    if (!_visible || !_resumed) {
      tracker.pause();
    }
  }

  void setVisible(bool visible) {
    if (_visible == visible) {
      return;
    }
    _visible = visible;
    if (!visible) {
      tracker.pause();
    } else if (_resumed) {
      tracker.resume();
    }
  }

  void pause() => tracker.pause();

  void resume() {
    if (!_visible || !_resumed) {
      return;
    }
    tracker.resume();
  }

  void reset() => tracker.reset();

  int finish() => tracker.finish();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    final void Function(AppLifecycleState state)? callback = _onLifecycle;
    if (callback != null) {
      callback(state);
      return;
    }
    if (state == AppLifecycleState.resumed) {
      if (_visible) {
        tracker.resume();
      }
      return;
    }
    tracker.onLifecycleChanged(state);
  }

  void dispose() {
    detach();
    tracker.reset();
  }
}
