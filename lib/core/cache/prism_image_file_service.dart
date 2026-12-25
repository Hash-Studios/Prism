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

  /// TCP/DNS connect limit for image requests. Matches Android `PrismImageTransfer` (10 s).
  static const Duration connectTimeout = Duration(seconds: 10);

  /// Silence limit (no bytes received) for waiting on response headers and between consecutive body chunks.
  /// Leaves ~3x headroom over observed 3 to 5 s server cold starts while never capping slow steady downloads.
  static const Duration idleTimeout = Duration(seconds: 15);

  static http.Client? _sharedHttpClient;

  /// Shared persistent keep-alive HTTP client reused across `PrismImageCache` and `PrismFullImageCache`.
  /// `PrismFullImageCache` uses it without this class, so full images never negotiate WebP.
  static http.Client get sharedHttpClient => _sharedHttpClient ??= createHttpClient();

  /// Builds a persistent keep-alive [http.Client] with [connectTimeout] and per-phase [idleTimeout].
  @visibleForTesting
  static http.Client createHttpClient({
    Duration connectTimeout = connectTimeout,
    Duration idleTimeout = idleTimeout,
    HttpClient? ioClient,
  }) => _TimeoutHttpClient(connectTimeout: connectTimeout, idleTimeout: idleTimeout, ioClient: ioClient);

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

class _ClientSocketException extends http.ClientException implements SocketException {
  _ClientSocketException(this.cause, Uri uri) : super(cause.message, uri);

  final SocketException cause;

  @override
  InternetAddress? get address => cause.address;

  @override
  OSError? get osError => cause.osError;

  @override
  int? get port => cause.port;

  @override
  String toString() => 'ClientException with $cause, uri=$uri';
}

class _TimeoutHttpClient extends http.BaseClient {
  _TimeoutHttpClient({required this.connectTimeout, required this.idleTimeout, HttpClient? ioClient})
    : _injectedIoClient = ioClient;

  final Duration connectTimeout;
  final Duration idleTimeout;
  final HttpClient? _injectedIoClient;
  HttpClient? _ownedIoClient;
  HttpOverrides? _ownedIoOverrides;
  bool _closed = false;

  HttpClient get _ioClient {
    final HttpClient? injected = _injectedIoClient;
    if (injected != null) return injected;
    final HttpOverrides? current = HttpOverrides.current;
    if (_ownedIoClient == null || !identical(_ownedIoOverrides, current)) {
      _ownedIoOverrides = current;
      _ownedIoClient = HttpClient()..connectionTimeout = connectTimeout;
    }
    return _ownedIoClient!;
  }

  @override
  Future<IOStreamedResponse> send(http.BaseRequest request) async {
    if (_closed) {
      throw http.ClientException('HTTP request failed. Client is already closed.', request.url);
    }

    final Stream<List<int>> requestStream = request.finalize();
    try {
      final Future<HttpClientRequest> openFuture = _ioClient.openUrl(request.method, request.url);
      final HttpClientRequest ioRequest = await openFuture.timeout(
        connectTimeout,
        onTimeout: () {
          unawaited(openFuture.then((HttpClientRequest lateRequest) => lateRequest.abort(), onError: (Object _) {}));
          throw TimeoutException('Image connection timed out', connectTimeout);
        },
      );
      ioRequest
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..contentLength = request.contentLength ?? -1
        ..persistentConnection = request.persistentConnection;
      request.headers.forEach((String name, String value) {
        ioRequest.headers.set(name, value);
      });

      final HttpClientResponse response =
          await requestStream
                  .pipe(ioRequest)
                  .timeout(
                    idleTimeout,
                    onTimeout: () {
                      final TimeoutException error = TimeoutException('Image response timed out', idleTimeout);
                      ioRequest.abort(error);
                      throw error;
                    },
                  )
              as HttpClientResponse;

      final Map<String, String> headers = <String, String>{};
      response.headers.forEach((String key, List<String> values) {
        headers[key] = values.map((String value) => value.trimRight()).join(',');
      });

      // Cancelled on silence timeout and on stream cancel.
      // ignore: cancel_subscriptions
      StreamSubscription<List<int>>? subscription;
      Timer? silenceTimer;
      bool finished = false;
      late final StreamController<List<int>> controller;

      void cancelTimer() {
        silenceTimer?.cancel();
        silenceTimer = null;
      }

      void resetTimer() {
        cancelTimer();
        if (finished || controller.isClosed) return;
        silenceTimer = Timer(idleTimeout, () {
          if (finished || controller.isClosed) return;
          finished = true;
          final TimeoutException error = TimeoutException('Image download stalled', idleTimeout);
          final StreamSubscription<List<int>>? sub = subscription;
          subscription = null;
          if (sub != null) {
            unawaited(sub.cancel());
          }
          ioRequest.abort(error);
          controller
            ..addError(error)
            ..close();
        });
      }

      controller = StreamController<List<int>>(
        onListen: () {
          resetTimer();
          subscription = response.listen(
            (List<int> chunk) {
              resetTimer();
              controller.add(chunk);
            },
            onDone: () {
              finished = true;
              cancelTimer();
              subscription = null;
              if (!controller.isClosed) unawaited(controller.close());
            },
            onError: (Object err, StackTrace stackTrace) {
              finished = true;
              cancelTimer();
              subscription = null;
              if (err is HttpException) {
                controller.addError(http.ClientException(err.message, err.uri), stackTrace);
              } else {
                controller.addError(err, stackTrace);
              }
              if (!controller.isClosed) unawaited(controller.close());
            },
          );
        },
        onPause: () {
          cancelTimer();
          subscription?.pause();
        },
        onResume: () {
          subscription?.resume();
          resetTimer();
        },
        onCancel: () {
          finished = true;
          cancelTimer();
          final StreamSubscription<List<int>>? sub = subscription;
          subscription = null;
          if (sub != null) return sub.cancel();
        },
        sync: true,
      );

      return IOStreamedResponse(
        controller.stream,
        response.statusCode,
        contentLength: response.contentLength == -1 ? null : response.contentLength,
        request: request,
        headers: headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
        inner: response,
      );
    } on SocketException catch (error) {
      throw _ClientSocketException(error, request.url);
    } on HttpException catch (error) {
      throw http.ClientException(error.message, error.uri);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _ownedIoClient?.close(force: true);
    _ownedIoClient = null;
    _injectedIoClient?.close(force: true);
  }
}
