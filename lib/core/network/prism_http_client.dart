import 'dart:async';
import 'dart:io';

import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Shared persistent HTTP client for the app.
///
/// Reuses a single keep-alive [IOClient] backed by [_sharedIoClient] (`connectionTimeout: 15s`) across API calls and
/// streaming transfers to avoid per-request TCP+TLS handshakes (~4-6 KB each) and blackhole 3G connect hangs, while
/// still honoring [http.runWithClient] zones and [HttpOverrides] in tests.
class PrismHttpClient extends http.BaseClient {
  PrismHttpClient._();

  static final PrismHttpClient instance = PrismHttpClient._();
  static const Duration connectTimeout = Duration(seconds: 15);

  /// Do not set `maxConnectionsPerHost`: callers give up with a plain `timeout`, which leaves the request on its socket,
  /// so a few silent requests would block the whole host.
  static const Duration keepAliveIdleTimeout = Duration(seconds: 45);

  static http.Client? _sharedClient;
  static HttpOverrides? _sharedClientOverrides;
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
      final HttpClient io = HttpClient()..connectionTimeout = connectTimeout;
      try {
        io.idleTimeout = keepAliveIdleTimeout;
      } catch (_) {
        // Minimal HttpClient test fakes may only implement `connectionTimeout`.
      }
      _sharedIoClient = io;
    }
    return _sharedIoClient!;
  }

  static http.Client _resolveClient() {
    final http.Client? override = _overrideClient;
    if (override != null) return override;

    final Zone zone = Zone.current;
    final HttpOverrides? currentOverrides = HttpOverrides.current;
    final http.Client? cached = _zoneClients[zone];
    if (cached != null && (!identical(cached, _sharedClient) || identical(_sharedClientOverrides, currentOverrides))) {
      return cached;
    }

    final http.Client candidate = http.Client();
    if (candidate is IOClient) {
      candidate.close();
      final http.Client shared;
      if (_sharedClient == null || !identical(_sharedClientOverrides, currentOverrides)) {
        _sharedClientOverrides = currentOverrides;
        shared = _sharedClient = IOClient(ioClient);
      } else {
        shared = _sharedClient!;
      }
      _zoneClients[zone] = shared;
      return shared;
    }

    _zoneClients[zone] = candidate;
    return candidate;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final http.StreamedResponse response = await _resolveClient().send(request);
    final Duration rtt = stopwatch.elapsed;
    if (response.statusCode >= 100 && response.statusCode < 600) {
      NetworkQualityMonitor.instance.recordRtt(rtt);
      reportPassiveNetworkOnline();
    }
    return http.StreamedResponse(
      NetworkQualityMonitor.instance.measure(response.stream),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request ?? request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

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
    _sharedClientOverrides = null;
    _sharedIoClient?.close(force: true);
    _sharedIoClient = null;
    _sharedIoOverrides = null;
  }
}
