import 'dart:collection';
import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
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

const Set<int> _serverUnavailableStatuses = <int>{429, 500, 502, 503, 504};

class ShortLinkResolver {
  const ShortLinkResolver({http.Client? client, DeepLinkParser parser = const DeepLinkParser()})
    : _client = client,
      _parser = parser;

  static const int maxCacheEntries = 64;
  static const Duration cacheTtl = Duration(minutes: 30);

  static Expando<_ShortLinkResolveStore> _stores = Expando<_ShortLinkResolveStore>('prism_short_link_resolver');

  static _ShortLinkResolveStore _storeFor(http.Client client) {
    final _ShortLinkResolveStore? existing = _stores[client];
    if (existing != null) return existing;
    final _ShortLinkResolveStore created = _ShortLinkResolveStore();
    _stores[client] = created;
    return created;
  }

  @visibleForTesting
  static void clearCacheForTesting() {
    _stores = Expando<_ShortLinkResolveStore>('prism_short_link_resolver');
  }

  final http.Client? _client;
  final DeepLinkParser _parser;

  Future<ShortLinkResult> resolve(String code) {
    final String shortCode = code.trim();
    if (shortCode.isEmpty) {
      return Future<ShortLinkResult>.value(const ShortLinkFailed(AnalyticsReasonValue.missingData));
    }

    final http.Client client = _client ?? PrismHttpClient.client;
    final _ShortLinkResolveStore store = _storeFor(client);
    final DeepLinkActionEntity? cached = store.read(shortCode, ttl: cacheTtl);
    if (cached != null) return Future<ShortLinkResult>.value(ShortLinkResolved(cached));

    final Future<ShortLinkResult>? existing = store.inFlight[shortCode];
    if (existing != null) return existing;

    late final Future<ShortLinkResult> request;
    request = _resolveRemote(client: client, store: store, shortCode: shortCode, rawCode: code).whenComplete(() {
      if (identical(store.inFlight[shortCode], request)) {
        store.inFlight.remove(shortCode);
      }
    });
    store.inFlight[shortCode] = request;
    return request;
  }

  Future<ShortLinkResult> _resolveRemote({
    required http.Client client,
    required _ShortLinkResolveStore store,
    required String shortCode,
    required String rawCode,
  }) async {
    try {
      final Uri endpoint = Uri.parse('$shortLinkApiUrl/$shortCode');
      const Map<String, String> headers = <String, String>{'Accept': 'application/json'};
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
      store.write(shortCode, action, maxEntries: maxCacheEntries);
      return ShortLinkResolved(action);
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

class _ResolvedShortLink {
  const _ResolvedShortLink({required this.action, required this.cachedAt});

  final DeepLinkActionEntity action;
  final DateTime cachedAt;
}

class _ShortLinkResolveStore {
  final LinkedHashMap<String, _ResolvedShortLink> entries = LinkedHashMap<String, _ResolvedShortLink>();
  final Map<String, Future<ShortLinkResult>> inFlight = <String, Future<ShortLinkResult>>{};

  DeepLinkActionEntity? read(String code, {required Duration ttl}) {
    final _ResolvedShortLink? entry = entries[code];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > ttl) {
      entries.remove(code);
      return null;
    }
    entries.remove(code);
    entries[code] = entry;
    return entry.action;
  }

  void write(String code, DeepLinkActionEntity action, {required int maxEntries}) {
    entries.remove(code);
    if (entries.length >= maxEntries) {
      entries.remove(entries.keys.first);
    }
    entries[code] = _ResolvedShortLink(action: action, cachedAt: DateTime.now());
  }
}
