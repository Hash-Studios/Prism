import 'dart:async';
import 'dart:io';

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

  static http.Client? _sharedHttpClient;

  /// Shared persistent keep-alive HTTP client reused across `PrismImageCache` and `PrismFullImageCache`.
  /// `PrismFullImageCache` uses it without this class, so full images never negotiate WebP.
  static http.Client get sharedHttpClient => _sharedHttpClient ??= createHttpClient();

  @visibleForTesting
  static http.Client createHttpClient({
    Duration connectTimeout = connectTimeout,
    Duration idleTimeout = idleTimeout,
    http.Client? inner,
  }) => _SilenceLimitClient(inner ?? IOClient(HttpClient()..connectionTimeout = connectTimeout), idleTimeout);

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
    final Completer<void> abort = Completer<void>();
    var timedOut = false;
    final Future<http.StreamedResponse> pending = _inner.send(
      http.AbortableRequest(request.method, request.url, abortTrigger: abort.future)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection,
    );
    final Future<http.StreamedResponse> bounded = pending.timeout(
      _silence,
      onTimeout: () {
        timedOut = true;
        abort.complete();
        throw TimeoutException('Image server did not answer', _silence);
      },
    );
    unawaited(
      pending.then((http.StreamedResponse late) {
        if (timedOut) _discardLateResponse(late, request.method);
      }, onError: (Object _) {}),
    );
    final http.StreamedResponse response = await bounded;
    return http.StreamedResponse(
      // Closing the sink cancels the inner stream, which closes the socket.
      response.stream.timeout(
        _silence,
        onTimeout: (EventSink<List<int>> sink) => sink
          ..addError(TimeoutException('Image download stalled', _silence))
          ..close(),
      ),
      response.statusCode,
      contentLength: response.contentLength,
      request: request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static void _discardLateResponse(http.StreamedResponse response, String method) {
    final bool hasBody =
        method.toUpperCase() != 'HEAD' &&
        response.statusCode != HttpStatus.notModified &&
        response.statusCode != HttpStatus.noContent &&
        (response.statusCode < 100 || response.statusCode >= 200) &&
        response.contentLength != 0;
    if (response is IOStreamedResponse) {
      if (hasBody) {
        unawaited(response.detachSocket().then((Socket socket) => socket.destroy(), onError: (Object _) {}));
      }
      return;
    }
    unawaited(response.stream.listen((_) {}, onError: (Object _) {}).cancel().catchError((Object _) {}));
  }

  @override
  void close() => _inner.close();
}
