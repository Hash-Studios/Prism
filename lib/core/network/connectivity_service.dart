import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

/// Checks a host Prism already depends on, so a status check never sends the user's IP to a third-party mock API.
/// Uses a single lightweight Firestore endpoint (no Cloudflare Worker hits on prismwalls.com).
/// When [httpClient] is omitted (the DI placeholder), a dormant client keeps the checker's own probes off the network.
/// [InternetConnectivityService] uses the checker only for its OS connectivity events (`connectivity_plus`), so the
/// long `checkInterval` adds no periodic traffic.
InternetConnectionChecker buildInternetConnectionChecker({http.Client? httpClient}) =>
    InternetConnectionChecker.createInstance(
      addresses: <AddressCheckOption>[AddressCheckOption(uri: InternetConnectivityService.defaultProbeUri)],
      checkTimeout: InternetConnectivityService.defaultProbeTimeout,
      checkInterval: const Duration(hours: 1),
      httpClient: httpClient ?? _DormantHttpClient(),
    );

class _DormantHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(const Stream<List<int>>.empty(), 204);
  }
}

abstract class ConnectivityService {
  Future<bool> hasConnection();

  Stream<bool> get onConnectionChange;
}

/// Passively refreshes the connectivity service's online state when a real HTTP or Firestore request succeeds,
/// avoiding redundant HEAD probes.
void reportPassiveNetworkOnline() {
  if (!getIt.isRegistered<ConnectivityService>()) return;
  try {
    final ConnectivityService service = getIt<ConnectivityService>();
    if (service is InternetConnectivityService) {
      service.reportOnline();
    }
  } catch (_) {}
}

/// Synchronously returns `true` when the active [ConnectivityService] already knows the device is offline (either
/// from OS connectivity events or a fresh cached offline check), so callers can skip slow network waits immediately.
bool isKnownOfflineSync() {
  if (!getIt.isRegistered<ConnectivityService>()) return false;
  try {
    final ConnectivityService service = getIt<ConnectivityService>();
    return service is InternetConnectivityService && service.isKnownOffline;
  } catch (_) {
    return false;
  }
}

/// True when [error] came from a lost connection. A failed functions call gives a different code on each platform, and the
/// server uses `unavailable` too, so the code alone cannot tell. This asks the network instead.
Future<bool> isOfflineFailure(Object? error) async {
  if (error is SocketException || error is OfflineAssetUnavailableException) return true;
  if (!getIt.isRegistered<ConnectivityService>()) return false;
  try {
    final ConnectivityService service = getIt<ConnectivityService>();
    if (service is InternetConnectivityService) {
      if (service.isOsDisconnected) return true;
      // A cached "online" can be older than the failure.
      return !await service.checkConnection(force: true);
    }
    return !await service.hasConnection();
  } catch (_) {
    return false;
  }
}

@LazySingleton(as: ConnectivityService)
class InternetConnectivityService with WidgetsBindingObserver implements ConnectivityService {
  InternetConnectivityService(InternetConnectionChecker checker)
    : this._(
        probeUri: checker.addresses.isNotEmpty ? checker.addresses.first.uri : defaultProbeUri,
        probeTimeout: checker.checkTimeout,
        statusChanges: checker.onStatusChange,
      );

  @visibleForTesting
  InternetConnectivityService.forTesting({
    http.Client? httpClient,
    Uri? probeUri,
    Duration onlineTtl = defaultOnlineTtl,
    Duration offlineTtl = defaultOfflineTtl,
    Duration offlinePollInterval = defaultOfflinePollInterval,
    Duration probeTimeout = defaultProbeTimeout,
    DateTime Function()? clock,
    bool observeLifecycle = true,
    Stream<InternetConnectionStatus>? statusChanges,
  }) : this._(
         httpClient: httpClient,
         probeUri: probeUri ?? defaultProbeUri,
         onlineTtl: onlineTtl,
         offlineTtl: offlineTtl,
         offlinePollInterval: offlinePollInterval,
         probeTimeout: probeTimeout,
         clock: clock,
         observeLifecycle: observeLifecycle,
         statusChanges: statusChanges,
       );

  InternetConnectivityService._({
    http.Client? httpClient,
    required Uri probeUri,
    Duration onlineTtl = defaultOnlineTtl,
    Duration offlineTtl = defaultOfflineTtl,
    Duration offlinePollInterval = defaultOfflinePollInterval,
    Duration probeTimeout = defaultProbeTimeout,
    DateTime Function()? clock,
    bool observeLifecycle = true,
    Stream<InternetConnectionStatus>? statusChanges,
  }) : _httpClient = httpClient,
       _probeUri = probeUri,
       _onlineTtl = onlineTtl,
       _offlineTtl = offlineTtl,
       _offlinePollInterval = offlinePollInterval,
       _probeTimeout = probeTimeout,
       _clock = clock ?? DateTime.now,
       _offlineDwell = DwellTracker(clock: clock),
       _observeLifecycle = observeLifecycle,
       _statusChanges = statusChanges {
    _controller = StreamController<bool>.broadcast(onListen: _onListenerAdded, onCancel: _onListenersCancelled);
    _attachLifecycleObserver();
  }

  static final Uri defaultProbeUri = Uri.parse('https://firestore.googleapis.com/');
  static const Duration defaultOnlineTtl = Duration(minutes: 5);
  static const Duration defaultOfflineTtl = Duration(seconds: 10);
  static const Duration defaultOfflinePollInterval = Duration(seconds: 30);
  static const Duration defaultProbeTimeout = Duration(seconds: 5);

  final http.Client? _httpClient;
  final Uri _probeUri;
  final Duration _onlineTtl;
  final Duration _offlineTtl;
  final Duration _offlinePollInterval;
  final Duration _probeTimeout;
  final DateTime Function() _clock;
  final bool _observeLifecycle;
  final Stream<InternetConnectionStatus>? _statusChanges;
  StreamSubscription<InternetConnectionStatus>? _statusSubscription;

  late final StreamController<bool> _controller;
  Future<bool>? _inFlightProbe;
  Timer? _offlinePollTimer;
  bool? _lastOnline;
  bool? _lastEmittedOnline;
  DateTime? _lastCheckedAt;
  bool _osDisconnected = false;
  int _passiveOnlineReports = 0;
  final DwellTracker _offlineDwell;
  bool _isForeground = true;

  /// Resumed, so the user can use the app. Narrower than [_isForeground], which also counts inactive.
  bool _isActive = true;
  bool _observingLifecycle = false;
  bool _disposed = false;

  /// True when OS connectivity events have already reported the device disconnected.
  bool get isOsDisconnected => _osDisconnected;

  /// True when the device is known offline either from OS events or a fresh cached offline check.
  bool get isKnownOffline => _osDisconnected || (_lastOnline == false && _hasFreshCache());

  @override
  Future<bool> hasConnection() =>
      PerformanceProbe.measure('network', 'connectivity.has_connection', () => checkConnection());

  /// Checks connectivity using a single lightweight HEAD request, coalescing concurrent callers and caching fresh
  /// results for [defaultOnlineTtl] when online or [defaultOfflineTtl] when offline. Pass [force] = true to bypass
  /// the cached TTL.
  Future<bool> checkConnection({bool force = false}) {
    if (_disposed) return Future<bool>.value(_lastOnline ?? false);
    if (!force && _hasFreshCache()) {
      return Future<bool>.value(_lastOnline!);
    }
    final Future<bool>? existing = _inFlightProbe;
    if (existing != null) return existing;

    final Future<bool> probe = _runProbe();
    _inFlightProbe = probe;
    return probe;
  }

  /// Passively refreshes the online state when a real HTTP or Firestore transfer succeeds, skipping redundant probes.
  void reportOnline() {
    if (_disposed) return;
    _passiveOnlineReports++;
    _lastOnline = true;
    _lastCheckedAt = _clock();
    _osDisconnected = false;
    NetworkQualityMonitor.instance.reportOnline();
    _emitIfChanged(true);
    _syncOfflinePolling();
  }

  /// Marks the connection as offline immediately (for example, when a network caller observes a socket failure) and
  /// begins foreground-only recovery polling while listeners are attached.
  void reportOffline() {
    if (_disposed) return;
    _lastOnline = false;
    _lastCheckedAt = _clock();
    NetworkQualityMonitor.instance.reportOffline();
    _emitIfChanged(false);
    _syncOfflinePolling();
  }

  @override
  Stream<bool> get onConnectionChange => _controller.stream;

  bool _hasFreshCache() {
    final bool? online = _lastOnline;
    final DateTime? checkedAt = _lastCheckedAt;
    if (online == null || checkedAt == null) return false;
    final Duration ttl = online ? _onlineTtl : _offlineTtl;
    return _clock().difference(checkedAt) < ttl;
  }

  Future<bool> _runProbe() async {
    bool online = false;
    final int reportsAtStart = _passiveOnlineReports;
    try {
      final http.Client client = _httpClient ?? PrismHttpClient.client;
      final http.Response response = await client.head(_probeUri).timeout(_probeTimeout);
      online = response.statusCode >= 100 && response.statusCode < 600;
    } catch (_) {
      online = false;
    } finally {
      _inFlightProbe = null;
    }
    if (_disposed) return online;
    // A real request succeeded after this probe started, so the failed probe is the older news.
    if (!online && _passiveOnlineReports != reportsAtStart) return _lastOnline ?? online;
    _lastOnline = online;
    _lastCheckedAt = _clock();
    if (online) {
      _osDisconnected = false;
      NetworkQualityMonitor.instance.reportOnline();
    } else {
      NetworkQualityMonitor.instance.reportOffline();
    }
    _emitIfChanged(online);
    _syncOfflinePolling();
    return online;
  }

  void _emitIfChanged(bool online) {
    if (_lastEmittedOnline == online) return;
    final bool? previous = _lastEmittedOnline;
    _lastEmittedOnline = online;
    _trackConnectivityChange(online: online, previous: previous);
    if (_controller.hasListener && !_controller.isClosed) {
      _controller.add(online);
    }
  }

  void _trackConnectivityChange({required bool online, required bool? previous}) {
    try {
      if (!online) {
        if (!_offlineDwell.isActive) {
          _offlineDwell.start();
          if (!_isActive) {
            _offlineDwell.pause();
          }
        }
        unawaited(analytics.track(const ConnectivityChangedEvent(online: false)).catchError((Object _) {}));
        return;
      }
      if (previous == false) {
        final int? offlineDurationMs = _offlineDwell.isActive ? _offlineDwell.finish() : null;
        unawaited(
          analytics
              .track(ConnectivityChangedEvent(online: true, offlineDurationMs: offlineDurationMs))
              .catchError((Object _) {}),
        );
      }
    } catch (_) {
      // Telemetry failures must never disrupt connectivity updates.
    }
  }

  void _onListenerAdded() {
    if (_disposed) return;
    _attachLifecycleObserver();
    _syncStatusSubscription();
    if (_lastOnline == null && _isForeground) {
      unawaited(checkConnection());
      return;
    }
    _syncOfflinePolling();
  }

  void _onListenersCancelled() {
    _cancelOfflinePolling();
    _syncStatusSubscription();
  }

  /// Follows OS network changes only while the app is in the foreground and someone listens, so a mid-session drop
  /// emits offline at once and a reconnect triggers one real probe.
  void _syncStatusSubscription() {
    final Stream<InternetConnectionStatus>? changes = _statusChanges;
    if (changes == null || _disposed || !_isForeground || !_controller.hasListener) {
      unawaited(_statusSubscription?.cancel());
      _statusSubscription = null;
      return;
    }
    _statusSubscription ??= changes.listen(_onStatusChange, onError: (Object _) {});
  }

  void _onStatusChange(InternetConnectionStatus status) {
    if (_disposed) return;
    if (status == InternetConnectionStatus.disconnected) {
      _osDisconnected = true;
      reportOffline();
    } else {
      _osDisconnected = false;
      unawaited(checkConnection(force: _lastOnline == false));
    }
  }

  void _syncOfflinePolling() {
    if (_disposed || !_isForeground || _lastOnline != false || !_controller.hasListener) {
      _cancelOfflinePolling();
      return;
    }
    if (_offlinePollTimer != null) return;
    _offlinePollTimer = Timer(_offlinePollInterval, () {
      _offlinePollTimer = null;
      if (_disposed || !_isForeground || !_controller.hasListener) return;
      unawaited(checkConnection(force: true));
    });
  }

  void _cancelOfflinePolling() {
    _offlinePollTimer?.cancel();
    _offlinePollTimer = null;
  }

  void _attachLifecycleObserver() {
    if (!_observeLifecycle || _observingLifecycle) return;
    try {
      final WidgetsBinding binding = WidgetsBinding.instance;
      binding.addObserver(this);
      _observingLifecycle = true;
      final AppLifecycleState? state = binding.lifecycleState;
      if (state != null) {
        _isForeground = _isForegroundState(state);
        _isActive = state == AppLifecycleState.resumed;
      }
    } catch (_) {
      // WidgetsBinding is not initialized in pure Dart unit tests.
    }
  }

  bool _isForegroundState(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    _isActive = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.inactive) {
      _offlineDwell.pause();
      return;
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached || state == AppLifecycleState.hidden) {
      _isForeground = false;
      _offlineDwell.pause();
      _cancelOfflinePolling();
      _syncStatusSubscription();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      _offlineDwell.resume();
      _syncStatusSubscription();
      if (_lastOnline == false) {
        unawaited(checkConnection(force: true));
      } else if (_controller.hasListener && !_hasFreshCache()) {
        unawaited(checkConnection());
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelOfflinePolling();
    _syncStatusSubscription();
    if (_observingLifecycle) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observingLifecycle = false;
    }
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}
