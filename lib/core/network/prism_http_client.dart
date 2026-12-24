import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Shared persistent HTTP client for the app.
///
/// Reuses a single keep-alive [IOClient] and [HttpClient] pool across API calls
/// to avoid per-request TCP+TLS handshakes (~4-6 KB each), while still honoring
/// [http.runWithClient] zones and [HttpOverrides] in tests.
class PrismHttpClient extends http.BaseClient {
  PrismHttpClient._();

  static final PrismHttpClient instance = PrismHttpClient._();

  static http.Client? _sharedClient;
  static http.Client? _overrideClient;
  static Expando<http.Client> _zoneClients = Expando<http.Client>('prism_http_zone_client');

  static HttpClient? _sharedIoClient;
  static HttpOverrides? _sharedIoOverrides;

  /// Returns the active persistent [http.Client] for the current zone.
  static http.Client get client => _resolveClient();

  /// Returns the shared persistent `dart:io` [HttpClient] for streaming file transfers.
  ///
  /// Re-initializes automatically if [HttpOverrides.current] changes (e.g. between tests).
  static HttpClient get ioClient {
    final HttpOverrides? currentOverrides = HttpOverrides.current;
    if (_sharedIoClient == null || !identical(_sharedIoOverrides, currentOverrides)) {
      _sharedIoOverrides = currentOverrides;
      _sharedIoClient = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    }
    return _sharedIoClient!;
  }

  static http.Client _resolveClient() {
    final http.Client? override = _overrideClient;
    if (override != null) return override;

    final Zone zone = Zone.current;
    final http.Client? cached = _zoneClients[zone];
    if (cached != null) return cached;

    final http.Client candidate = http.Client();
    if (candidate is IOClient) {
      final http.Client shared;
      if (_sharedClient == null) {
        shared = _sharedClient = candidate;
      } else {
        candidate.close();
        shared = _sharedClient!;
      }
      _zoneClients[zone] = shared;
      return shared;
    }

    _zoneClients[zone] = candidate;
    return candidate;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _resolveClient().send(request);

  @override
  void close() {
    // Shared process-lifetime client: callers must not close the pool.
  }

  @visibleForTesting
  static http.Client? get clientForTesting => _overrideClient;

  @visibleForTesting
  static set clientForTesting(http.Client? client) => _overrideClient = client;

  @visibleForTesting
  static void resetForTesting() {
    _overrideClient = null;
    _zoneClients = Expando<http.Client>('prism_http_zone_client');
    _sharedClient?.close();
    _sharedClient = null;
    _sharedIoClient?.close(force: true);
    _sharedIoClient = null;
    _sharedIoOverrides = null;
  }
}
