import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/analytics/analytics_identity_sync.dart';
import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/analytics_event.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class AnalyticsRuntime {
  AnalyticsRuntime._();

  static final ValueNotifier<AppAnalytics> changes = ValueNotifier<AppAnalytics>(const NoopAppAnalytics());
  static BufferedAppAnalytics _buffer = BufferedAppAnalytics();

  /// Supplies the active session ID at `track()` / `logScreenView()` call time so queued events retain the session ID
  /// that was active when they occurred, even across an idle session rotation.
  static String Function()? sessionIdProvider;

  static AppAnalytics get instance => _buffer;

  /// Called with every tracked event. Feature hints use it to see when a feature is used.
  static final List<void Function(AnalyticsEvent event)> trackListeners = <void Function(AnalyticsEvent event)>[];

  static set instance(AppAnalytics value) {
    _buffer.attach(value);
    changes.value = value;
  }

  static List<NavigatorObserver> buildNavigatorObservers() => <NavigatorObserver>[
    AnalyticsRouteObserver.shared(AnalyticsRouteObserver.sharedTracker),
  ];

  static void reset() {
    _buffer.dispose();
    _buffer = BufferedAppAnalytics();
    sessionIdProvider = null;
    AnalyticsRouteObserver.resetSharedTracker();
    AnalyticsIdentitySync.resetDefault();
    changes.value = const NoopAppAnalytics();
  }
}

class BufferedAppAnalytics implements AppAnalytics {
  BufferedAppAnalytics({this.capacity = 256, this.maxAge = const Duration(minutes: 2)}) : assert(capacity >= 32);

  static const int _maxRetainedProperties = 64;
  static const String _oncePrefix = 'once:';
  static const Set<String> _nonExpiringEvents = <String>{'app_session_start', 'app_session_end'};

  final int capacity;
  final Duration maxAge;
  final List<_BufferedCall> _calls = <_BufferedCall>[];
  final Map<String, String?> _properties = <String, String?>{};
  final Map<String, String?> _onceProperties = <String, String?>{};
  AppAnalytics? _target;
  Future<void>? _pending;
  String? _userId;
  bool _hasIdentity = false;
  bool _disposed = false;

  void attach(AppAnalytics target) {
    if (_disposed) return;
    final bool replacing = _target != null;
    _target = target;
    if (replacing) {
      final String? userId = _userId;
      if (_hasIdentity) _replay((AppAnalytics analytics) => analytics.setUserId(userId));
      for (final MapEntry<String, String?> entry in _properties.entries) {
        _replay((AppAnalytics analytics) => analytics.setUserProperty(name: entry.key, value: entry.value));
      }
      for (final MapEntry<String, String?> entry in _onceProperties.entries) {
        _replay((AppAnalytics analytics) => analytics.setUserPropertyOnce(name: entry.key, value: entry.value));
      }
    }
    final List<_BufferedCall> calls = List<_BufferedCall>.of(_calls);
    _calls.clear();
    final DateTime now = DateTime.now();
    for (final _BufferedCall call in calls) {
      // State changes must retain their order around surviving events, even when older than maxAge.
      if (call.expires && now.difference(call.createdAt) > maxAge) continue;
      _replay(call.apply);
    }
  }

  void _replay(Future<void> Function(AppAnalytics) apply) {
    unawaited(_enqueue(apply).catchError((Object _) {}));
  }

  Future<void> _enqueue(Future<void> Function(AppAnalytics) apply, {bool expires = true, String? propertyKey}) {
    if (_disposed) return Future<void>.value();
    final AppAnalytics? target = _target;
    if (target == null) {
      if (_calls.length >= capacity) {
        final int oldestExpiringIndex = _calls.indexWhere((_BufferedCall call) => call.expires);
        if (oldestExpiringIndex != -1) {
          _calls.removeAt(oldestExpiringIndex);
        } else {
          _compactStateCalls();
          if (_calls.length >= capacity) {
            final int oldestProperty = _calls.indexWhere((_BufferedCall call) => call.propertyKey != null);
            _calls.removeAt(math.max(0, oldestProperty));
          }
        }
      }
      _calls.add(_BufferedCall(apply, expires: expires, propertyKey: propertyKey));
      return Future<void>.value();
    }
    Future<void> dispatch() => _disposed ? Future<void>.value() : apply(target);
    final Future<void> operation = _pending?.then((_) => dispatch()) ?? Future<void>.sync(dispatch);
    late final Future<void> settled;
    settled = operation.catchError((Object _) {}).whenComplete(() {
      if (identical(_pending, settled)) {
        _pending = null;
      }
    });
    _pending = settled;
    return settled;
  }

  /// Keeps the last write of each property between two other calls, so an identity change or a session boundary still
  /// replays with the properties that were set before it. A once-property keeps its first write.
  void _compactStateCalls() {
    final Set<String> seen = <String>{};
    final List<_BufferedCall> kept = <_BufferedCall>[];
    for (final _BufferedCall call in _calls.reversed) {
      final String? key = call.propertyKey;
      if (key == null) {
        seen.clear();
      } else if (!seen.add(key)) {
        if (!key.startsWith(_oncePrefix)) continue;
        kept.removeAt(kept.lastIndexWhere((_BufferedCall later) => later.propertyKey == key));
      }
      kept.add(call);
    }
    _calls
      ..clear()
      ..addAll(kept.reversed);
  }

  void dispose() {
    _disposed = true;
    _calls.clear();
    _properties.clear();
    _onceProperties.clear();
  }

  @override
  Future<void> track(AnalyticsEvent event) {
    for (final void Function(AnalyticsEvent event) listener in List.of(AnalyticsRuntime.trackListeners)) {
      try {
        listener(event);
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stackTrace, library: 'Prism analytics observer'),
        );
      }
    }
    if (!kReleaseMode) {
      final Map<String, Object?> params = event.toWireParameters();
      final Object? ms = params['load_time_ms'] ?? params['duration_ms'];
      if (ms is int) {
        PerformanceProbe.emit(
          kind: 'analytics',
          name: event.eventName,
          durationMs: ms,
          success: params['result'] != 'failure',
          extra: params,
        );
      }
    }
    final String? capturedSessionId = _captureSessionId();
    final AnalyticsEvent taggedEvent = capturedSessionId == null
        ? event
        : _SessionTaggedAnalyticsEvent(event, capturedSessionId);
    final bool expires = !_nonExpiringEvents.contains(event.eventName);
    return _enqueue((AppAnalytics analytics) => analytics.track(taggedEvent), expires: expires);
  }

  @override
  Future<void> setUserId(String? userId) {
    _userId = userId;
    _hasIdentity = true;
    return _enqueue((AppAnalytics analytics) => analytics.setUserId(userId), expires: false);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) {
    if (!_properties.containsKey(name) && _properties.length >= _maxRetainedProperties) {
      _properties.remove(_properties.keys.first);
    }
    _properties[name] = value;
    return _enqueue(
      (AppAnalytics analytics) => analytics.setUserProperty(name: name, value: value),
      expires: false,
      propertyKey: name,
    );
  }

  @override
  Future<void> setUserPropertyOnce({required String name, String? value}) {
    if (!_onceProperties.containsKey(name)) {
      if (_onceProperties.length >= _maxRetainedProperties) {
        _onceProperties.remove(_onceProperties.keys.first);
      }
      _onceProperties[name] = value;
    }
    return _enqueue(
      (AppAnalytics analytics) => analytics.setUserPropertyOnce(name: name, value: value),
      expires: false,
      propertyKey: '$_oncePrefix$name',
    );
  }

  @override
  Future<void> logScreenView({required String screenName, String? screenClass, Map<String, Object?>? parameters}) {
    final String? capturedSessionId = _captureSessionId();
    final Map<String, Object?>? snapshot = (parameters == null && capturedSessionId == null)
        ? null
        : <String, Object?>{
            ...?parameters,
            if (capturedSessionId != null && !(parameters?.containsKey('analytics_session_id') ?? false))
              'analytics_session_id': capturedSessionId,
          };
    return _enqueue(
      (AppAnalytics analytics) =>
          analytics.logScreenView(screenName: screenName, screenClass: screenClass, parameters: snapshot),
    );
  }

  String? _captureSessionId() {
    final String? id = AnalyticsRuntime.sessionIdProvider?.call().trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  @override
  Future<void> flush() => _enqueue((AppAnalytics analytics) => analytics.flush());
}

class _BufferedCall {
  _BufferedCall(this.apply, {this.expires = true, this.propertyKey}) : createdAt = DateTime.now();

  final Future<void> Function(AppAnalytics) apply;
  final DateTime createdAt;
  final bool expires;

  /// Set for a property write. Compaction keeps one write per key.
  final String? propertyKey;
}

class _SessionTaggedAnalyticsEvent extends AnalyticsEvent {
  const _SessionTaggedAnalyticsEvent(this._delegate, this._sessionId);

  final AnalyticsEvent _delegate;
  final String _sessionId;

  @override
  String get eventName => _delegate.eventName;

  @override
  Map<String, Object?> toWireParameters() {
    final Map<String, Object?> base = _delegate.toWireParameters();
    if (base.containsKey('analytics_session_id')) {
      return base;
    }
    return <String, Object?>{...base, 'analytics_session_id': _sessionId};
  }
}
