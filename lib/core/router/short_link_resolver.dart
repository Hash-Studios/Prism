import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/logger/logger.dart';
import 'package:http/http.dart' as http;

sealed class ShortLinkResult {
  const ShortLinkResult();
}

final class ShortLinkResolved extends ShortLinkResult {
  const ShortLinkResolved(this.action);

  final DeepLinkActionEntity action;
}

final class ShortLinkFailed extends ShortLinkResult {
  const ShortLinkFailed(this.reason, {this.isNetwork = false});

  final AnalyticsReasonValue reason;

  /// True when the request never reached a working server, so the link may still be valid.
  final bool isNetwork;
}

const Set<int> _serverUnavailableStatuses = <int>{502, 503, 504};

typedef _CachedShortLink = ({ShortLinkResolved result, DateTime expiresAt});

class ShortLinkResolver {
  ShortLinkResolver({
    http.Client? client,
    DeepLinkParser parser = const DeepLinkParser(),
    this.cacheTtl = const Duration(minutes: 10),
    DateTime Function() now = DateTime.now,
  }) : _client = client,
       _parser = parser,
       _now = now,
       _cache = client == null ? _defaultCache : <String, _CachedShortLink>{},
       _inFlight = client == null ? _defaultInFlight : <String, Future<ShortLinkResult>>{};

  static const int _maxCacheEntries = 64;
  static http.Client? _sharedClient;
  static final Map<String, _CachedShortLink> _defaultCache = <String, _CachedShortLink>{};
  static final Map<String, Future<ShortLinkResult>> _defaultInFlight = <String, Future<ShortLinkResult>>{};

  static http.Client get _defaultClient => _sharedClient ??= http.Client();

  final http.Client? _client;
  final DeepLinkParser _parser;
  final Duration cacheTtl;
  final DateTime Function() _now;
  final Map<String, _CachedShortLink> _cache;
  final Map<String, Future<ShortLinkResult>> _inFlight;

  Future<ShortLinkResult> resolve(String code) {
    final String shortCode = code.trim();
    if (shortCode.isEmpty) {
      return Future<ShortLinkResult>.value(const ShortLinkFailed(AnalyticsReasonValue.missingData));
    }
    final DateTime now = _now();
    final _CachedShortLink? cached = _cache[shortCode];
    if (cached != null) {
      if (now.isBefore(cached.expiresAt)) {
        return Future<ShortLinkResult>.value(cached.result);
      }
      _cache.remove(shortCode);
    }
    final Future<ShortLinkResult>? pending = _inFlight[shortCode];
    if (pending != null) return pending;

    final Future<ShortLinkResult> work = _fetch(shortCode, rawCode: code);
    _inFlight[shortCode] = work;
    return work.whenComplete(() {
      if (identical(_inFlight[shortCode], work)) _inFlight.remove(shortCode);
    });
  }

  Future<ShortLinkResult> _fetch(String shortCode, {required String rawCode}) async {
    try {
      final Uri endpoint = Uri.parse('$shortLinkApiUrl/$shortCode');
      const Map<String, String> headers = <String, String>{'Accept': 'application/json'};
      final http.Client client = _client ?? _defaultClient;
      final http.Response response = await client.get(endpoint, headers: headers).timeout(const Duration(seconds: 6));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        logger.w(
          'Short-link resolve returned non-success status.',
          fields: <String, Object?>{'status': response.statusCode, 'code': rawCode, 'body': response.body},
        );
        return ShortLinkFailed(
          AnalyticsReasonValue.error,
          isNetwork: _serverUnavailableStatuses.contains(response.statusCode),
        );
      }

      final Object? decoded = jsonDecode(response.body);
      final Object? canonical = decoded is Map<String, dynamic> ? decoded['canonical_url'] : null;
      final Uri? canonicalUri = canonical is String && canonical.isNotEmpty ? Uri.tryParse(canonical) : null;
      if (canonicalUri == null) return const ShortLinkFailed(AnalyticsReasonValue.missingData);

      final DeepLinkActionEntity action = _parser.parse(canonicalUri);
      if (action is UnknownIntent || action is ShortCodeIntent) {
        return const ShortLinkFailed(AnalyticsReasonValue.missingData);
      }
      final ShortLinkResolved resolved = ShortLinkResolved(action);
      if (_cache.length >= _maxCacheEntries) _cache.clear();
      _cache[shortCode] = (result: resolved, expiresAt: _now().add(cacheTtl));
      return resolved;
    } catch (error, stackTrace) {
      logger.w(
        'Failed to resolve short code.',
        error: error,
        stackTrace: stackTrace,
        fields: <String, Object?>{'code': rawCode},
      );
      return ShortLinkFailed(AnalyticsReasonValue.error, isNetwork: isNetworkNoise(error));
    }
  }
}
