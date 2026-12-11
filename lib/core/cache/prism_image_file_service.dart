import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

/// `HttpFileService` shared by Prism's image caches.
///
/// Reuses a single persistent keep-alive [http.Client] across requests (avoiding per-image TCP+TLS handshakes) and
/// sends an `Accept` header negotiating WebP unless the caller already supplied an explicit `Accept` header.
class PrismImageFileService extends HttpFileService {
  PrismImageFileService({http.Client? httpClient}) : super(httpClient: httpClient ?? sharedHttpClient);

  static const String defaultAcceptHeader = 'image/webp, image/jpeg, image/*;q=0.8';

  static http.Client? _sharedHttpClient;

  /// Shared persistent keep-alive HTTP client reused across `PrismImageCache` and `PrismFullImageCache`.
  /// `PrismFullImageCache` uses it without this class, so full images never negotiate WebP.
  static http.Client get sharedHttpClient => _sharedHttpClient ??= http.Client();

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
