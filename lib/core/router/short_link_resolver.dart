import 'dart:collection';
import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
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
  const ShortLinkResolver({
    http.Client? client,
    DeepLinkParser parser = const DeepLinkParser(),
    DurableJsonStore? diskStore,
    DateTime Function()? clock,
  }) : _client = client,
       _parser = parser,
       _diskStore = diskStore,
       _clock = clock;

  static const int maxCacheEntries = 64;
  static const Duration cacheTtl = Duration(minutes: 30);

  static Expando<_ShortLinkResolveStore> _stores = Expando<_ShortLinkResolveStore>('prism_short_link_resolver');
  static DurableJsonStore? _defaultDiskStore;

  static _ShortLinkResolveStore _storeFor(http.Client client) {
    final _ShortLinkResolveStore? existing = _stores[client];
    if (existing != null) return existing;
    final _ShortLinkResolveStore created = _ShortLinkResolveStore();
    _stores[client] = created;
    return created;
  }

  DurableJsonStore? _resolveDiskStore() {
    if (_diskStore != null) return _diskStore;
    if (_client != null) return null;
    return _defaultDiskStore ??= DurableJsonStore('short_links');
  }

  @visibleForTesting
  static void clearCacheForTesting() {
    _stores = Expando<_ShortLinkResolveStore>('prism_short_link_resolver');
    _defaultDiskStore = null;
  }

  final http.Client? _client;
  final DeepLinkParser _parser;
  final DurableJsonStore? _diskStore;
  final DateTime Function()? _clock;

  DateTime _now() => _clock?.call() ?? DateTime.now();

  /// An entry from the future was saved before the clock moved back, so its age is unknown.
  bool _isFresh(_ResolvedShortLink entry) {
    final Duration age = _now().difference(entry.cachedAt);
    return !age.isNegative && age <= cacheTtl;
  }

  Future<ShortLinkResult> resolve(String code) {
    final String shortCode = code.trim();
    if (shortCode.isEmpty) {
      return Future<ShortLinkResult>.value(const ShortLinkFailed(AnalyticsReasonValue.missingData));
    }

    final http.Client client = _client ?? PrismHttpClient.client;
    final _ShortLinkResolveStore store = _storeFor(client);
    final _ResolvedShortLink? memEntry = store.peek(shortCode);
    if (memEntry != null && _isFresh(memEntry)) {
      store.touch(shortCode);
      return Future<ShortLinkResult>.value(ShortLinkResolved(memEntry.action));
    }

    final Future<ShortLinkResult>? existing = store.inFlight[shortCode];
    if (existing != null) return existing;

    late final Future<ShortLinkResult> request;
    request =
        _resolveWithCacheAndRemote(
          client: client,
          store: store,
          shortCode: shortCode,
          rawCode: code,
          staleMemory: memEntry,
        ).whenComplete(() {
          if (identical(store.inFlight[shortCode], request)) {
            store.inFlight.remove(shortCode);
          }
        });
    store.inFlight[shortCode] = request;
    return request;
  }

  Future<ShortLinkResult> _resolveWithCacheAndRemote({
    required http.Client client,
    required _ShortLinkResolveStore store,
    required String shortCode,
    required String rawCode,
    required _ResolvedShortLink? staleMemory,
  }) async {
    _ResolvedShortLink? staleEntry = staleMemory;
    final DurableJsonStore? disk = _resolveDiskStore();
    if (staleEntry == null && disk != null && !store.gone.contains(shortCode)) {
      final _ResolvedShortLink? diskEntry = await _readDiskEntry(disk, shortCode);
      if (diskEntry != null) {
        if (_isFresh(diskEntry)) {
          store.writeEntry(shortCode, diskEntry, maxEntries: maxCacheEntries);
          return ShortLinkResolved(diskEntry.action);
        }
        staleEntry = diskEntry;
      }
    }

    try {
      final Uri endpoint = Uri.parse('$shortLinkApiUrl/$shortCode');
      final Map<String, String> headers = <String, String>{
        'Accept': 'application/json',
        if (staleEntry?.etag != null && staleEntry!.etag!.isNotEmpty) 'If-None-Match': staleEntry.etag!,
      };
      final http.Response response = await client.get(endpoint, headers: headers).timeout(const Duration(seconds: 6));

      if (response.statusCode == 304 && staleEntry != null) {
        final String? refreshedEtag = _normalizeEtag(response.headers['etag']) ?? staleEntry.etag;
        final _ResolvedShortLink refreshed = _ResolvedShortLink(
          action: staleEntry.action,
          canonicalUrl: staleEntry.canonicalUrl,
          cachedAt: _now(),
          etag: refreshedEtag,
        );
        store.writeEntry(shortCode, refreshed, maxEntries: maxCacheEntries);
        await _writeDiskEntry(disk, store, shortCode, refreshed);
        return ShortLinkResolved(refreshed.action);
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        logger.w(
          'Short-link resolve returned non-success status.',
          fields: <String, Object?>{'status': response.statusCode, 'code': rawCode, 'body': response.body},
        );
        final bool isNetwork = _serverUnavailableStatuses.contains(response.statusCode);
        if (isNetwork && staleEntry != null) {
          return ShortLinkResolved(staleEntry.action);
        }
        // The link is gone, so a later network failure must not bring the old destination back.
        if (response.statusCode == 404 || response.statusCode == 410) {
          store.entries.remove(shortCode);
          store.gone.add(shortCode);
          try {
            await disk?.delete(shortCode);
          } catch (_) {}
        }
        return ShortLinkFailed(AnalyticsReasonValue.error, isNetwork: isNetwork);
      }

      final Object? decoded = jsonDecode(response.body);
      final Object? canonical = decoded is Map<String, dynamic> ? decoded['canonical_url'] : null;
      if (canonical is! String || canonical.isEmpty) {
        return const ShortLinkFailed(AnalyticsReasonValue.missingData);
      }
      final Uri? canonicalUri = Uri.tryParse(canonical);
      if (canonicalUri == null) return const ShortLinkFailed(AnalyticsReasonValue.missingData);

      final DeepLinkActionEntity action = _parser.parse(canonicalUri);
      if (action is UnknownIntent || action is ShortCodeIntent) {
        return const ShortLinkFailed(AnalyticsReasonValue.missingData);
      }
      final _ResolvedShortLink resolved = _ResolvedShortLink(
        action: action,
        canonicalUrl: canonical,
        cachedAt: _now(),
        etag: _normalizeEtag(response.headers['etag']),
      );
      store.writeEntry(shortCode, resolved, maxEntries: maxCacheEntries);
      await _writeDiskEntry(disk, store, shortCode, resolved);
      return ShortLinkResolved(action);
    } catch (error, stackTrace) {
      logger.w(
        'Failed to resolve short code.',
        error: error,
        stackTrace: stackTrace,
        fields: <String, Object?>{'code': rawCode},
      );
      final bool isNetwork = isNetworkNoise(error);
      if (isNetwork && staleEntry != null) {
        return ShortLinkResolved(staleEntry.action);
      }
      return ShortLinkFailed(AnalyticsReasonValue.error, isNetwork: isNetwork);
    }
  }

  Future<_ResolvedShortLink?> _readDiskEntry(DurableJsonStore disk, String shortCode) async {
    try {
      final Map<String, Object?>? record = await disk.read(shortCode);
      if (record == null) return null;
      final Object? rawUrl = record['canonicalUrl'];
      final Object? rawCachedAtMs = record['cachedAtMs'];
      if (rawUrl is! String || rawUrl.isEmpty || rawCachedAtMs is! int) return null;
      final Uri? uri = Uri.tryParse(rawUrl);
      if (uri == null) return null;
      final DeepLinkActionEntity action = _parser.parse(uri);
      if (action is UnknownIntent || action is ShortCodeIntent) return null;
      final Object? rawEtag = record['etag'];
      return _ResolvedShortLink(
        action: action,
        canonicalUrl: rawUrl,
        cachedAt: DateTime.fromMillisecondsSinceEpoch(rawCachedAtMs),
        etag: rawEtag is String && rawEtag.isNotEmpty ? rawEtag : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskEntry(
    DurableJsonStore? disk,
    _ShortLinkResolveStore store,
    String shortCode,
    _ResolvedShortLink entry,
  ) async {
    if (disk == null) return;
    try {
      await disk.write(shortCode, <String, Object?>{
        'canonicalUrl': entry.canonicalUrl,
        'cachedAtMs': entry.cachedAt.millisecondsSinceEpoch,
        if (entry.etag != null) 'etag': entry.etag,
      });
      store.gone.remove(shortCode);
    } catch (_) {}
  }

  static String? _normalizeEtag(String? raw) {
    final String? trimmed = raw?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

class _ResolvedShortLink {
  const _ResolvedShortLink({required this.action, required this.canonicalUrl, required this.cachedAt, this.etag});

  final DeepLinkActionEntity action;
  final String canonicalUrl;
  final DateTime cachedAt;
  final String? etag;
}

class _ShortLinkResolveStore {
  final LinkedHashMap<String, _ResolvedShortLink> entries = LinkedHashMap<String, _ResolvedShortLink>();

  /// Codes that the server no longer knew. Their disk entry is not read, because its delete can have failed, until a new
  /// one replaces it.
  final Set<String> gone = <String>{};
  final Map<String, Future<ShortLinkResult>> inFlight = <String, Future<ShortLinkResult>>{};

  _ResolvedShortLink? peek(String code) => entries[code];

  void touch(String code) {
    final _ResolvedShortLink? entry = entries.remove(code);
    if (entry != null) {
      entries[code] = entry;
    }
  }

  void writeEntry(String code, _ResolvedShortLink entry, {required int maxEntries}) {
    entries.remove(code);
    if (entries.length >= maxEntries) {
      entries.remove(entries.keys.first);
    }
    entries[code] = entry;
  }
}
