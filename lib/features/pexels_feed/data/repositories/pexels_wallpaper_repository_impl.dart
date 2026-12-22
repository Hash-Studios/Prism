import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/feed_cache/paged_feed_cache.dart';
import 'package:Prism/data/feed_cache/pagination_session.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/pexels_feed/data/dtos/pexels_dtos.dart';
import 'package:Prism/features/pexels_feed/data/mappers/pexels_dto_mapper.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';

@LazySingleton(as: PexelsWallpaperRepository)
class PexelsWallpaperRepositoryImpl implements PexelsWallpaperRepository, PaginationSession {
  PexelsWallpaperRepositoryImpl(this._local);

  final FeedCacheLocalDataSource _local;
  final Map<String, PagedFeedCache> _feedCaches = <String, PagedFeedCache>{};
  final Map<String, Future<Result<List<PexelsWallpaper>>>> _inFlightFeeds =
      <String, Future<Result<List<PexelsWallpaper>>>>{};
  final Map<String, Future<Result<PexelsWallpaper?>>> _inFlightById = <String, Future<Result<PexelsWallpaper?>>>{};

  @visibleForTesting
  int get activePaginationSessions => _feedCaches.length;

  @override
  void releasePaginationKey(String paginationKey) => _feedCaches.remove(paginationKey);

  PagedFeedCache _cacheFor(String key, {bool refresh = false}) {
    if (!refresh && _feedCaches.containsKey(key)) return _feedCaches[key]!;
    return _feedCaches[key] = PagedFeedCache(_local, source: 'pexels', durable: !isEphemeralPaginationKey(key));
  }

  static const String _host = 'api.pexels.com';
  static const String _searchPath = '/v1/search';
  static const String _curatedPath = '/v1/curated';
  static const String _photosPath = '/v1/photos';
  static const Duration _requestTimeout = Duration(seconds: 10);
  static const Duration freshCacheWindow = Duration(minutes: 20);
  static const int _perPage = 24;

  /// The home feed ranks 24 items per page from a few queries, so it asks for fewer photos per query.
  static const String _personalizedKeyPrefix = 'personalized:';
  static const int _personalizedPerPage = 30;

  @override
  bool hasMoreForCategory(String categoryName, {String? paginationKey}) =>
      _feedCaches[paginationKey ?? categoryName]?.hasMore(paginationKey ?? categoryName) ?? true;

  @override
  Future<Result<List<PexelsWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? color,
    bool preferFreshCache = false,
  }) {
    return _fetchPage(
      categoryName,
      refresh: refresh,
      startPage: startPage,
      paginationKey: paginationKey,
      portraitOnly: portraitOnly,
      preferFreshCache: preferFreshCache,
      buildUri: (page) => categoryName == 'Curated'
          ? Uri.https(_host, _curatedPath, <String, String>{'per_page': '24', 'page': page.toString()})
          : _searchUri(
              query: categoryName,
              page: page,
              portraitOnly: portraitOnly,
              color: color,
              perPage: (paginationKey ?? '').startsWith(_personalizedKeyPrefix) ? _personalizedPerPage : _perPage,
            ),
    );
  }

  Uri _searchUri({
    required String query,
    required int page,
    required bool portraitOnly,
    String? color,
    int perPage = _perPage,
  }) {
    return Uri.https(_host, _searchPath, <String, String>{
      'query': query,
      if (portraitOnly) 'orientation': 'portrait',
      'color': ?color,
      'per_page': perPage.toString(),
      'page': page.toString(),
    });
  }

  Future<Result<List<PexelsWallpaper>>> _fetchPage(
    String categoryName, {
    required bool refresh,
    required Uri Function(int page) buildUri,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    bool preferFreshCache = false,
  }) {
    final String pageKey = paginationKey ?? categoryName;
    final String scope = _scope(categoryName, paginationKey, portraitOnly: portraitOnly);
    final int page = refresh ? startPage : (_feedCaches[pageKey]?.pageFor(pageKey) ?? 1);
    final Uri uri = buildUri(page);
    final String inFlightKey = '$pageKey|$refresh|$uri';
    final Future<Result<List<PexelsWallpaper>>>? existing = _inFlightFeeds[inFlightKey];
    if (existing != null) return existing;

    late final Future<Result<List<PexelsWallpaper>>> request;
    request =
        _executeFetchPage(
          categoryName,
          pageKey: pageKey,
          scope: scope,
          page: page,
          uri: uri,
          refresh: refresh,
          startPage: startPage,
          preferFreshCache: preferFreshCache,
        ).whenComplete(() {
          if (identical(_inFlightFeeds[inFlightKey], request)) {
            _inFlightFeeds.remove(inFlightKey);
          }
        });
    _inFlightFeeds[inFlightKey] = request;
    return request;
  }

  Future<Result<List<PexelsWallpaper>>> _executeFetchPage(
    String categoryName, {
    required String pageKey,
    required String scope,
    required int page,
    required Uri uri,
    required bool refresh,
    required int startPage,
    required bool preferFreshCache,
  }) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final String endpoint = categoryName == 'Curated' ? 'curated' : 'search';
    final PagedFeedCache cache = _cacheFor(pageKey, refresh: refresh);

    if (preferFreshCache && refresh && startPage == 1) {
      final List<PexelsWallpaper>? fresh = await _readCached(
        pageKey: pageKey,
        scope: scope,
        cache: cache,
        maxAge: freshCacheWindow,
      );
      if (fresh != null && fresh.isNotEmpty) {
        _trackProviderFetch(
          endpoint: endpoint,
          result: EventResultValue.success,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          itemCount: fresh.length,
          page: page,
          fromCache: true,
          isStale: false,
        );
        return Result.success(fresh, fromCache: true, isStale: false);
      }
    }

    try {
      final http.Response response = await PerformanceProbe.measure(
        'http',
        'pexels.search',
        () => PrismHttpClient.instance
            .get(uri, headers: <String, String>{'Authorization': Env.normalize(Env.pexelsApiKey)})
            .timeout(_requestTimeout),
      );
      if (response.statusCode != 200) {
        return await _cachedOrFailure(
          refresh: refresh,
          pageKey: pageKey,
          cache: cache,
          scope: scope,
          endpoint: endpoint,
          page: page,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          httpStatus: response.statusCode,
          errorCode: 'http_${response.statusCode}',
          failure: ServerFailure(
            'Pexels feed request failed (${response.statusCode}): ${response.reasonPhrase ?? 'unknown'}',
          ),
        );
      }

      final Map<String, dynamic> decoded = decodeJsonMap(response.body);
      final PexelsSearchResponseDto payload = PexelsSearchResponseDto.fromJson(decoded);
      final int currentPage = payload.page == 0 ? page : payload.page;
      final int totalPages = payload.perPage > 0 ? (payload.totalResults / payload.perPage).ceil() : currentPage;
      final bool hasMore = totalPages == 0 ? payload.photos.isNotEmpty : currentPage < totalPages;

      final List<PexelsWallpaper> walls = payload.photos.map((item) => item.toDomain()).toList(growable: false);
      if (!identical(_feedCaches[pageKey], cache)) return Result.success(walls);
      // A rate-limited Pexels can answer 200 with no photos. Keep the cached walls instead of an empty feed.
      if (refresh && walls.isEmpty) {
        final cached = await _readCached(pageKey: pageKey, scope: scope, cache: cache);
        if (cached != null && cached.isNotEmpty) {
          final List<PexelsWallpaper> served = startPage == 1 ? cached : walls;
          _trackProviderFetch(
            endpoint: endpoint,
            result: served.isEmpty ? EventResultValue.empty : EventResultValue.success,
            durationMs: (stopwatch..stop()).elapsedMilliseconds,
            itemCount: served.length,
            page: currentPage,
            fromCache: startPage == 1,
            isStale: startPage == 1,
            httpStatus: 200,
            rateLimitedEmpty: true,
          );
          logger.w(
            '[PexelsWallpaperRepository] empty refresh page; preserving cached snapshot',
            fields: <String, Object?>{'category': categoryName},
          );
          return Result.success(served, fromCache: startPage == 1, isStale: startPage == 1);
        }
      }
      _remember(walls);
      try {
        await cache.write(
          pageKey,
          scope: scope,
          payload: payload.toJson(),
          nextPage: currentPage + 1,
          hasMore: hasMore,
          append: !refresh,
          isCurrent: () => identical(_feedCaches[pageKey], cache),
        );
      } catch (error) {
        logger.w('[PexelsWallpaperRepository] feed cache write failed: $error');
        if (identical(_feedCaches[pageKey], cache)) {
          cache.advance(pageKey, nextPage: currentPage + 1, hasMore: hasMore);
        }
      }

      _trackProviderFetch(
        endpoint: endpoint,
        result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        itemCount: walls.length,
        page: currentPage,
        fromCache: false,
        isStale: false,
        httpStatus: 200,
      );
      logger.i(
        '[PexelsWallpaperRepository] fetchFeed success',
        fields: <String, Object?>{'category': categoryName, 'count': walls.length},
      );
      return Result.success(walls);
    } catch (error, stackTrace) {
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      final String? errorCode = _lookupFailure(error).code;
      final cached = refresh ? await _readCached(pageKey: pageKey, scope: scope, cache: cache) : null;
      if (cached != null) {
        _trackProviderFetch(
          endpoint: endpoint,
          result: EventResultValue.success,
          durationMs: durationMs,
          itemCount: cached.length,
          page: page,
          fromCache: true,
          isStale: true,
          errorCode: errorCode,
        );
        logger.w(
          '[PexelsWallpaperRepository] remote fetch failed; returning cached snapshot',
          error: error,
          stackTrace: stackTrace,
          fields: <String, Object?>{'category': categoryName},
        );
        return Result.success(cached, fromCache: true, isStale: true);
      }
      _trackProviderFetch(
        endpoint: endpoint,
        result: EventResultValue.failure,
        durationMs: durationMs,
        page: page,
        fromCache: false,
        errorCode: errorCode,
      );
      logger.e('[PexelsWallpaperRepository] fetchFeed failed', error: error, stackTrace: stackTrace);
      return Result.error(ServerFailure('Failed to fetch Pexels feed: $error'));
    }
  }

  @override
  Future<Result<PexelsWallpaper?>> fetchById(String id) {
    final Future<Result<PexelsWallpaper?>>? existing = _inFlightById[id];
    if (existing != null) return existing;
    late final Future<Result<PexelsWallpaper?>> request;
    request = _executeFetchById(id).whenComplete(() {
      if (identical(_inFlightById[id], request)) {
        _inFlightById.remove(id);
      }
    });
    _inFlightById[id] = request;
    return request;
  }

  Future<Result<PexelsWallpaper?>> _executeFetchById(String id) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final Uri uri = Uri.https(_host, '$_photosPath/$id');
    try {
      final http.Response response = await PerformanceProbe.measure(
        'http',
        'pexels.by_id',
        () => PrismHttpClient.instance
            .get(uri, headers: <String, String>{'Authorization': Env.normalize(Env.pexelsApiKey)})
            .timeout(_requestTimeout),
      );
      if (response.statusCode != 200) {
        _trackProviderFetch(
          endpoint: 'by_id',
          result: EventResultValue.failure,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          fromCache: false,
          httpStatus: response.statusCode,
          errorCode: 'http_${response.statusCode}',
        );
        return Result.error(
          ServerFailure(
            'Pexels wallpaper request failed (${response.statusCode}): ${response.reasonPhrase ?? 'unknown'}',
          ),
        );
      }

      final Map<String, dynamic> decoded = decodeJsonMap(response.body);
      final PexelsWallpaper wallpaper = PexelsPhotoDto.fromJson(decoded).toDomain();
      _remember(<PexelsWallpaper>[wallpaper]);
      _trackProviderFetch(
        endpoint: 'by_id',
        result: EventResultValue.success,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        itemCount: 1,
        fromCache: false,
        isStale: false,
        httpStatus: 200,
      );
      return Result.success(wallpaper);
    } catch (error, stackTrace) {
      final Failure failure = _lookupFailure(error);
      _trackProviderFetch(
        endpoint: 'by_id',
        result: EventResultValue.failure,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        fromCache: false,
        errorCode: failure.code,
      );
      logger.e('[PexelsWallpaperRepository] fetchById failed', error: error, stackTrace: stackTrace);
      return Result.error(failure);
    }
  }

  Failure _lookupFailure(Object error) => switch (error) {
    SocketException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'socket_error'),
    HandshakeException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'tls_error'),
    TimeoutException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'timeout'),
    http.ClientException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'http_client_error'),
    _ => ServerFailure('Failed to fetch Pexels wallpaper by id: $error', code: analyticsErrorCode(error)),
  };

  Future<Result<List<PexelsWallpaper>>> _cachedOrFailure({
    required PagedFeedCache cache,
    required bool refresh,
    required String pageKey,
    required String scope,
    required String endpoint,
    required int page,
    required int durationMs,
    required int httpStatus,
    required String errorCode,
    required Failure failure,
  }) async {
    final cached = refresh ? await _readCached(pageKey: pageKey, scope: scope, cache: cache) : null;
    if (cached != null) {
      _trackProviderFetch(
        endpoint: endpoint,
        result: EventResultValue.success,
        durationMs: durationMs,
        itemCount: cached.length,
        page: page,
        fromCache: true,
        isStale: true,
        httpStatus: httpStatus,
        errorCode: errorCode,
      );
      logger.w(
        '[PexelsWallpaperRepository] remote status failed; returning cached snapshot',
        fields: <String, Object?>{'scope': scope},
      );
      return Result.success(cached, fromCache: true, isStale: true);
    }
    _trackProviderFetch(
      endpoint: endpoint,
      result: EventResultValue.failure,
      durationMs: durationMs,
      page: page,
      fromCache: false,
      httpStatus: httpStatus,
      errorCode: errorCode,
    );
    return Result.error(failure);
  }

  void _trackProviderFetch({
    required String endpoint,
    required EventResultValue result,
    required int durationMs,
    int? itemCount,
    int? page,
    bool? fromCache,
    bool? isStale,
    int? httpStatus,
    String? errorCode,
    bool? rateLimitedEmpty,
  }) {
    unawaited(
      analytics.track(
        ProviderFeedFetchedEvent(
          provider: 'pexels',
          endpoint: endpoint,
          result: result,
          durationMs: durationMs,
          itemCount: itemCount,
          page: page,
          fromCache: fromCache,
          isStale: isStale,
          httpStatus: httpStatus,
          errorCode: errorCode,
          rateLimitedEmpty: rateLimitedEmpty,
        ),
      ),
    );
  }

  Future<List<PexelsWallpaper>?> _readCached({
    required String pageKey,
    required String scope,
    required PagedFeedCache cache,
    Duration? maxAge,
  }) async {
    try {
      return await cache.read(
        pageKey,
        scope: scope,
        maxAge: maxAge,
        decode: (payload) =>
            PexelsSearchResponseDto.fromJson(payload).photos.map((item) => item.toDomain()).toList(growable: false),
      );
    } catch (error) {
      logger.w('[PexelsWallpaperRepository] feed cache read failed: $error');
      return null;
    }
  }

  String _scope(String categoryName, String? paginationKey, {required bool portraitOnly}) {
    final String slug = feedCacheSlug(
      paginationKey == null || paginationKey == categoryName ? categoryName : '$categoryName.$paginationKey',
    );
    // The page size is part of the scope: a snapshot saved with another size would resume at overlapping pages.
    final int perPage = (paginationKey ?? '').startsWith(_personalizedKeyPrefix) ? _personalizedPerPage : _perPage;
    return '${portraitOnly ? '$slug.portrait' : slug}.pp$perPage';
  }

  void _remember(Iterable<PexelsWallpaper> walls) {
    unawaited(_persistRemembered(walls));
  }

  Future<void> _persistRemembered(Iterable<PexelsWallpaper> walls) async {
    try {
      await OfflineWallpaperCatalog.instance.remember(
        walls.map((wall) => PexelsFeedItem(id: wall.id, wallpaper: wall)),
      );
    } catch (error) {
      logger.w('[PexelsWallpaperRepository] local catalog write failed: $error');
    }
  }
}
