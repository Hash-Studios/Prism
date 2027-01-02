import 'dart:async';
import 'dart:io';

import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// `HttpFileService` shared by Prism's image caches.
///
/// Reuses a single persistent keep-alive [http.Client] across requests (avoiding per-image TCP+TLS handshakes) with
/// bounded connect and per-phase silence timeouts, and sends an `Accept` header negotiating WebP unless the caller
/// already supplied an explicit `Accept` header.
class PrismImageFileService extends HttpFileService {
  PrismImageFileService({http.Client? httpClient}) : super(httpClient: httpClient ?? sharedHttpClient);

  static const String defaultAcceptHeader = 'image/webp, image/jpeg, image/*;q=0.8';

  /// The same limits as the Android download code (`PrismImageTransfer.kt`). The slowest cold start seen was 5.3 s.
  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration idleTimeout = Duration(seconds: 20);

  /// Caps concurrent sockets per CDN host so bursts of grid thumbnails reuse warm keep-alive connections instead of
  /// opening 20+ simultaneous TCP+TLS handshakes.
  static const int maxConnectionsPerHost = 6;
  static const Duration keepAliveIdleTimeout = Duration(seconds: 45);

  static http.Client? _sharedHttpClient;

  /// Shared persistent keep-alive HTTP client reused across `PrismImageCache` and `PrismFullImageCache`.
  /// `PrismFullImageCache` uses it without this class, so full images never negotiate WebP.
  static http.Client get sharedHttpClient => _sharedHttpClient ??= createHttpClient();

  static HttpClient _newIoHttpClient(Duration connectTimeout) {
    final HttpClient io = HttpClient()..connectionTimeout = connectTimeout;
    try {
      io
        ..maxConnectionsPerHost = maxConnectionsPerHost
        ..idleTimeout = keepAliveIdleTimeout;
    } catch (_) {
      // Minimal HttpClient test fakes may only implement `connectionTimeout`.
    }
    return io;
  }

  @visibleForTesting
  static http.Client createHttpClient({
    Duration connectTimeout = connectTimeout,
    Duration idleTimeout = idleTimeout,
    http.Client? inner,
  }) => _SilenceLimitClient(inner ?? IOClient(_newIoHttpClient(connectTimeout)), idleTimeout);

  /// Returns [headers] with [defaultAcceptHeader] added unless an `Accept` header is already present.
  static Map<String, String> mergeAcceptWebpHeader(Map<String, String>? headers) {
    if (headers == null || headers.isEmpty) {
      return const <String, String>{'Accept': defaultAcceptHeader};
    }
    if (headers.keys.any((String key) => key.toLowerCase() == 'accept')) {
      return headers;
    }
    return <String, String>{'Accept': defaultAcceptHeader, ...headers};
  }

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    return super.get(url, headers: mergeAcceptWebpHeader(headers));
  }
}

/// Gives up when the server is silent for [_silence], before the headers or between two chunks, and closes the socket.
/// A slow download that keeps moving never stops here. The image caches only send GET requests, so no body is copied.
class _SilenceLimitClient extends http.BaseClient {
  _SilenceLimitClient(this._inner, this._silence);

  final http.Client _inner;
  final Duration _silence;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final Completer<void> abort = Completer<void>();
    // ponytail: an answer that lands in the same instant as the limit keeps its socket until the server closes it.
    final http.StreamedResponse response = await _inner
        .send(
          http.AbortableRequest(request.method, request.url, abortTrigger: abort.future)
            ..headers.addAll(request.headers)
            ..followRedirects = request.followRedirects
            ..maxRedirects = request.maxRedirects
            ..persistentConnection = request.persistentConnection,
        )
        .timeout(
          _silence,
          onTimeout: () {
            abort.complete();
            throw TimeoutException('Image server did not answer', _silence);
          },
        );
    final Duration rtt = stopwatch.elapsed;
    if (response.statusCode >= 100 && response.statusCode < 600) {
      NetworkQualityMonitor.instance.recordRtt(rtt);
      reportPassiveNetworkOnline();
    }
    final Stream<List<int>> metered = NetworkQualityMonitor.instance.measure(
      response.stream.timeout(
        _silence,
        onTimeout: (EventSink<List<int>> sink) => sink
          ..addError(TimeoutException('Image download stalled', _silence))
          ..close(),
      ),
    );
    return http.StreamedResponse(
      // Closing the sink cancels the inner stream, which closes the socket.
      metered,
      response.statusCode,
      contentLength: response.contentLength,
      request: request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}
