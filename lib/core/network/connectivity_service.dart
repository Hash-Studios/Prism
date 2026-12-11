import 'package:Prism/core/debug/performance_probe.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

const Duration _connectivityCheckTimeout = Duration(seconds: 3);

/// Checks hosts Prism already depends on, so a status check never sends the user's IP to a third-party mock API.
/// One reachable host is enough to count as online.
InternetConnectionChecker buildInternetConnectionChecker({http.Client? httpClient}) =>
    InternetConnectionChecker.createInstance(
      addresses: <AddressCheckOption>[
        AddressCheckOption(uri: Uri.parse('https://prismwalls.com/'), timeout: _connectivityCheckTimeout),
        AddressCheckOption(uri: Uri.parse('https://firestore.googleapis.com/'), timeout: _connectivityCheckTimeout),
      ],
      checkTimeout: _connectivityCheckTimeout,
      checkInterval: const Duration(seconds: 20),
      httpClient: httpClient,
    );

abstract class ConnectivityService {
  Future<bool> hasConnection();

  Stream<bool> get onConnectionChange;
}

@LazySingleton(as: ConnectivityService)
class InternetConnectivityService implements ConnectivityService {
  InternetConnectivityService(this._checker) : _cacheTtl = defaultCacheTtl, _now = DateTime.now;

  /// Creates an instance with a custom [cacheTtl] and [now] clock for testing.
  InternetConnectivityService.withClock(this._checker, {Duration cacheTtl = defaultCacheTtl, DateTime Function()? now})
    : _cacheTtl = cacheTtl,
      _now = now ?? DateTime.now;

  static const Duration defaultCacheTtl = Duration(seconds: 5);

  final InternetConnectionChecker _checker;
  final Duration _cacheTtl;
  final DateTime Function() _now;

  bool? _cachedResult;
  DateTime? _cachedAt;
  Future<bool>? _inFlight;
  int _cacheGeneration = 0;

  bool _isCacheFresh() {
    final DateTime? cachedAt = _cachedAt;
    if (_cachedResult == null || cachedAt == null) {
      return false;
    }
    return _now().difference(cachedAt) < _cacheTtl;
  }

  void _recordResult(bool connected) {
    _cachedResult = connected;
    _cachedAt = _now();
  }

  /// Clears any cached connectivity status so the next [hasConnection] probes fresh.
  void invalidateCache() {
    _cacheGeneration++;
    _cachedResult = null;
    _cachedAt = null;
    _inFlight = null;
  }

  @override
  Future<bool> hasConnection() {
    if (_isCacheFresh()) {
      return Future<bool>.value(_cachedResult!);
    }
    final Future<bool>? pending = _inFlight;
    if (pending != null) {
      return pending;
    }
    final int generation = _cacheGeneration;
    late final Future<bool> probe;
    probe = PerformanceProbe.measure('network', 'connectivity.has_connection', () => _checker.hasConnection)
        .then((bool connected) {
          if (generation == _cacheGeneration) {
            _recordResult(connected);
          }
          return connected;
        })
        .whenComplete(() {
          if (identical(_inFlight, probe)) {
            _inFlight = null;
          }
        });
    _inFlight = probe;
    return probe;
  }

  @override
  Stream<bool> get onConnectionChange => _checker.onStatusChange.map((InternetConnectionStatus status) {
    final bool connected = status == InternetConnectionStatus.connected;
    _cacheGeneration++;
    _recordResult(connected);
    return connected;
  });
}
