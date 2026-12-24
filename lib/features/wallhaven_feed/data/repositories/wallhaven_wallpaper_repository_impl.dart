import 'dart:async';
import 'dart:collection';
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
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/wallhaven_feed/data/dtos/wallhaven_dtos.dart';
import 'package:Prism/features/wallhaven_feed/data/mappers/wallhaven_dto_mapper.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';

@LazySingleton(as: WallhavenWallpaperRepository)
class WallhavenWallpaperRepositoryImpl implements WallhavenWallpaperRepository, PaginationSession {
  WallhavenWallpaperRepositoryImpl(FeedCacheLocalDataSource feedCacheLocal)
    : _local = feedCacheLocal,
      _cache = PagedFeedCache(feedCacheLocal, source: 'wallhaven');

  final PagedFeedCache _cache;
  final FeedCacheLocalDataSource _local;
  final Map<String, PagedFeedCache> _feedCaches = <String, PagedFeedCache>{};
  final Map<String, Future<Result<List<WallhavenWallpaper>>>> _inFlightFeeds =
      <String, Future<Result<List<WallhavenWallpaper>>>>{};
  final Map<String, Future<Result<List<WallhavenWallpaper>>>> _inFlightToplist =
      <String, Future<Result<List<WallhavenWallpaper>>>>{};
  final LinkedHashMap<String, _CachedWallhavenWall> _byIdCache = LinkedHashMap<String, _CachedWallhavenWall>();
  final Map<String, Future<Result<WallhavenWallpaper?>>> _inFlightById =
      <String, Future<Result<WallhavenWallpaper?>>>{};

  @visibleForTesting
  int get activePaginationSessions => _feedCaches.length;

  @override
  void releasePaginationKey(String paginationKey) => _feedCaches.remove(paginationKey);

  PagedFeedCache _cacheFor(String key, {bool refresh = false}) {
    if (!refresh && _feedCaches.containsKey(key)) return _feedCaches[key]!;
    return _feedCaches[key] = PagedFeedCache(_local, source: 'wallhaven', durable: !isEphemeralPaginationKey(key));
  }

  static const String _host = 'wallhaven.cc';
  static const String _searchPath = '/api/v1/search';
  static const String _toplistKey = 'toplist';
  static const String _toplistScope = 'toplist.1M.portrait';

  /// The scope builds before the one month toplist cached under. Read only as an offline fallback.
  static const String _legacyToplistScope = 'toplist.3d.portrait';
  static const Duration _requestTimeout = Duration(seconds: 10);
  static const Duration freshCacheWindow = Duration(minutes: 20);
  static const Duration _byIdCacheTtl = Duration(minutes: 30);
  static const int _maxByIdCacheEntries = 128;

  @override
  bool hasMoreForCategory(String categoryName, {String? paginationKey}) =>
      _feedCaches[paginationKey ?? categoryName]?.hasMore(paginationKey ?? categoryName) ?? true;

  @override
  Future<Result<List<WallhavenWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int categories = 100,
    int purity = 100,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? minResolution,
    String? sorting,
    String? colors,
    bool preferFreshCache = false,
  }) {
    final String pageKey = paginationKey ?? categoryName;
    final String scope = _scope(
      categoryName: categoryName,
      categories: categories,
      purity: purity,
      paginationKey: paginationKey,
      portraitOnly: portraitOnly,
      minResolution: minResolution,
      sorting: sorting,
      colors: colors,
    );
    final int page = refresh ? startPage : (_feedCaches[pageKey]?.pageFor(pageKey) ?? 1);
    final Uri uri = Uri.https(_host, _searchPath, <String, String>{
      if (categoryName.isNotEmpty) 'q': categoryName,
      'page': page.toString(),
      'categories': categories.toString(),
      'purity': purity.toString(),
      if (portraitOnly) 'ratios': 'portrait',
      'atleast': ?minResolution,
      'sorting': ?sorting,
      'colors': ?colors,
      // The toplist covers only the last month by default, so most searches came back empty. 1y is the widest range.
      if (sorting == 'toplist') 'topRange': '1y',
    });

    final String inFlightKey = '$pageKey|$refresh|$uri';
    final Future<Result<List<WallhavenWallpaper>>>? existing = _inFlightFeeds[inFlightKey];
    if (existing != null) return existing;

    late final Future<Result<List<WallhavenWallpaper>>> request;
    request =
        _executeFetchFeed(
          categoryName: categoryName,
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

  Future<Result<List<WallhavenWallpaper>>> _executeFetchFeed({
    required String categoryName,
    required String pageKey,
    required String scope,
    required int page,
    required Uri uri,
    required bool refresh,
    required int startPage,
    required bool preferFreshCache,
  }) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final PagedFeedCache cache = _cacheFor(pageKey, refresh: refresh);

    if (preferFreshCache && refresh && startPage == 1) {
      final List<WallhavenWallpaper>? fresh = await _readCached(
        pageKey: pageKey,
        scope: scope,
        cache: cache,
        maxAge: freshCacheWindow,
      );
      if (fresh != null && fresh.isNotEmpty) {
        _trackProviderFetch(
          endpoint: 'search',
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
        'wallhaven.search',
        () => PrismHttpClient.instance.get(uri).timeout(_requestTimeout),
      );
      if (response.statusCode != 200) {
        return await _cachedOrFailure(
          refresh: refresh,
          pageKey: pageKey,
          cache: cache,
          scope: scope,
          endpoint: 'search',
          page: page,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          httpStatus: response.statusCode,
          errorCode: 'http_${response.statusCode}',
          failure: ServerFailure(
            'WallHaven feed request failed (${response.statusCode}): ${response.reasonPhrase ?? 'unknown'}',
          ),
        );
      }

      final Map<String, dynamic> decoded = decodeJsonMap(response.body);
      final WallhavenSearchResponseDto payload = WallhavenSearchResponseDto.fromJson(decoded);
      final int currentPage = payload.meta?.currentPage ?? page;
      final int lastPage = payload.meta?.lastPage ?? currentPage;
      final bool hasMore = currentPage < lastPage;

      final List<WallhavenWallpaper> walls = payload.data.map((item) => item.toDomain()).toList(growable: false);
      if (!identical(_feedCaches[pageKey], cache)) return Result.success(walls);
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
        logger.w('[WallhavenWallpaperRepository] feed cache write failed: $error');
        if (identical(_feedCaches[pageKey], cache)) {
          cache.advance(pageKey, nextPage: currentPage + 1, hasMore: hasMore);
        }
      }

      _trackProviderFetch(
        endpoint: 'search',
        result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        itemCount: walls.length,
        page: currentPage,
        fromCache: false,
        isStale: false,
        httpStatus: 200,
      );
      logger.i(
        '[WallhavenWallpaperRepository] fetchFeed success',
        fields: <String, Object?>{'category': categoryName, 'count': walls.length},
      );
      return Result.success(walls);
    } catch (error, stackTrace) {
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      final String? errorCode = _lookupFailure(error).code;
      final cached = refresh ? await _readCached(pageKey: pageKey, scope: scope, cache: cache) : null;
      if (cached != null) {
        _trackProviderFetch(
          endpoint: 'search',
          result: EventResultValue.success,
          durationMs: durationMs,
          itemCount: cached.length,
          page: page,
          fromCache: true,
          isStale: true,
          errorCode: errorCode,
        );
        logger.w(
          '[WallhavenWallpaperRepository] remote fetch failed; returning cached snapshot',
          error: error,
          stackTrace: stackTrace,
          fields: <String, Object?>{'category': categoryName},
        );
        return Result.success(cached, fromCache: true, isStale: true);
      }
      _trackProviderFetch(
        endpoint: 'search',
        result: EventResultValue.failure,
        durationMs: durationMs,
        page: page,
        fromCache: false,
        errorCode: errorCode,
      );
      logger.e('[WallhavenWallpaperRepository] fetchFeed failed', error: error, stackTrace: stackTrace);
      return Result.error(ServerFailure('Failed to fetch WallHaven feed: $error'));
    }
  }

  @override
  Future<Result<List<WallhavenWallpaper>>> fetchToplist({int page = 1, bool forceRefresh = false}) {
    final String inFlightKey = '$page|$forceRefresh';
    final Future<Result<List<WallhavenWallpaper>>>? existing =
        _inFlightToplist[inFlightKey] ?? (!forceRefresh ? _inFlightToplist['$page|true'] : null);
    if (existing != null) return existing;

    late final Future<Result<List<WallhavenWallpaper>>> request;
    request = _executeFetchToplist(page: page, forceRefresh: forceRefresh).whenComplete(() {
      if (identical(_inFlightToplist[inFlightKey], request)) {
        _inFlightToplist.remove(inFlightKey);
      }
    });
    _inFlightToplist[inFlightKey] = request;
    return request;
  }

  Future<Result<List<WallhavenWallpaper>>> _executeFetchToplist({required int page, required bool forceRefresh}) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    if (!forceRefresh && page == 1) {
      final List<WallhavenWallpaper>? fresh = await _cache.read(
        _toplistKey,
        scope: _toplistScope,
        decode: _decodeWalls,
        maxAge: freshCacheWindow,
      );
      if (fresh != null && fresh.isNotEmpty) {
        _trackProviderFetch(
          endpoint: 'toplist',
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

    final Uri uri = Uri.https(_host, _searchPath, <String, String>{
      'sorting': 'toplist',
      'topRange': '1M',
      'purity': '100',
      'categories': '100',
      'ratios': 'portrait',
      'page': page.toString(),
    });

    try {
      final http.Response response = await PerformanceProbe.measure(
        'http',
        'wallhaven.toplist',
        () => PrismHttpClient.instance.get(uri).timeout(_requestTimeout),
      );
      if (response.statusCode != 200) {
        return await _cachedToplistOrFailure(
          page: page,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          httpStatus: response.statusCode,
          errorCode: 'http_${response.statusCode}',
          failure: ServerFailure(
            'WallHaven toplist request failed (${response.statusCode}): ${response.reasonPhrase ?? 'unknown'}',
          ),
        );
      }

      final Map<String, dynamic> decoded = decodeJsonMap(response.body);
      final WallhavenSearchResponseDto payload = WallhavenSearchResponseDto.fromJson(decoded);
      final List<WallhavenWallpaper> walls = payload.data.map((item) => item.toDomain()).toList(growable: false);
      _remember(walls);

      try {
        await _cache.write(
          _toplistKey,
          scope: _toplistScope,
          payload: payload.toJson(),
          nextPage: page + 1,
          hasMore: walls.isNotEmpty,
          append: page > 1,
        );
      } catch (error) {
        logger.w('[WallhavenWallpaperRepository] toplist cache write failed: $error');
        _cache.advance(_toplistKey, nextPage: page + 1, hasMore: walls.isNotEmpty);
      }

      _trackProviderFetch(
        endpoint: 'toplist',
        result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        itemCount: walls.length,
        page: page,
        fromCache: false,
        isStale: false,
        httpStatus: 200,
      );
      logger.i('[WallhavenWallpaperRepository] fetchToplist success', fields: <String, Object?>{'count': walls.length});
      return Result.success(walls);
    } catch (error, stackTrace) {
      final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
      final String? errorCode = _lookupFailure(error).code;
      final cached = page == 1 ? await _readCachedToplist() : null;
      if (cached != null) {
        _trackProviderFetch(
          endpoint: 'toplist',
          result: EventResultValue.success,
          durationMs: durationMs,
          itemCount: cached.length,
          page: page,
          fromCache: true,
          isStale: true,
          errorCode: errorCode,
        );
        logger.w(
          '[WallhavenWallpaperRepository] toplist fetch failed; returning cached snapshot',
          error: error,
          stackTrace: stackTrace,
        );
        return Result.success(cached, fromCache: true, isStale: true);
      }
      _trackProviderFetch(
        endpoint: 'toplist',
        result: EventResultValue.failure,
        durationMs: durationMs,
        page: page,
        fromCache: false,
        errorCode: errorCode,
      );
      logger.e('[WallhavenWallpaperRepository] fetchToplist failed', error: error, stackTrace: stackTrace);
      return Result.error(ServerFailure('Failed to fetch WallHaven toplist: $error'));
    }
  }

  Future<Result<List<WallhavenWallpaper>>> _cachedToplistOrFailure({
    required int page,
    required int durationMs,
    required int httpStatus,
    required String errorCode,
    required Failure failure,
  }) async {
    final cached = page == 1 ? await _readCachedToplist() : null;
    if (cached != null) {
      _trackProviderFetch(
        endpoint: 'toplist',
        result: EventResultValue.success,
        durationMs: durationMs,
        itemCount: cached.length,
        page: page,
        fromCache: true,
        isStale: true,
        httpStatus: httpStatus,
        errorCode: errorCode,
      );
      return Result.success(cached, fromCache: true, isStale: true);
    }
    _trackProviderFetch(
      endpoint: 'toplist',
      result: EventResultValue.failure,
      durationMs: durationMs,
      page: page,
      fromCache: false,
      httpStatus: httpStatus,
      errorCode: errorCode,
    );
    return Result.error(failure);
  }

  Future<List<WallhavenWallpaper>?> _readCachedToplist() async =>
      await _cache.read(_toplistKey, scope: _toplistScope, decode: _decodeWalls) ??
      await _cache.read(_toplistKey, scope: _legacyToplistScope, decode: _decodeWalls);

  @override
  Future<Result<WallhavenWallpaper?>> fetchById(String id) {
    final String key = id.trim().toLowerCase();
    final _CachedWallhavenWall? cached = _readMemoizedById(key);
    if (cached != null) {
      return Future<Result<WallhavenWallpaper?>>.value(Result.success(cached.wallpaper));
    }
    final Future<Result<WallhavenWallpaper?>>? existing = _inFlightById[key];
    if (existing != null) return existing;

    late final Future<Result<WallhavenWallpaper?>> request;
    request = _executeFetchById(key).whenComplete(() {
      if (identical(_inFlightById[key], request)) {
        _inFlightById.remove(key);
      }
    });
    _inFlightById[key] = request;
    return request;
  }

  _CachedWallhavenWall? _readMemoizedById(String key) {
    final _CachedWallhavenWall? entry = _byIdCache[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _byIdCacheTtl) {
      _byIdCache.remove(key);
      return null;
    }
    // Refresh LRU order.
    _byIdCache.remove(key);
    _byIdCache[key] = entry;
    return entry;
  }

  void _memoizeById(String key, WallhavenWallpaper wallpaper) {
    _byIdCache.remove(key);
    if (_byIdCache.length >= _maxByIdCacheEntries) {
      _byIdCache.remove(_byIdCache.keys.first);
    }
    _byIdCache[key] = _CachedWallhavenWall(wallpaper: wallpaper, cachedAt: DateTime.now());
  }

  Future<Result<WallhavenWallpaper?>> _executeFetchById(String normalizedId) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final Uri uri = Uri.https(_host, '/api/v1/w/$normalizedId');
    try {
      final http.Response response = await PerformanceProbe.measure(
        'http',
        'wallhaven.by_id',
        () => PrismHttpClient.instance.get(uri).timeout(_requestTimeout),
      );
      if (response.statusCode == 404) {
        _trackProviderFetch(
          endpoint: 'by_id',
          result: EventResultValue.empty,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          itemCount: 0,
          fromCache: false,
          httpStatus: 404,
        );
        return Result.success(null);
      }
      if (response.statusCode != 200) {
        _trackProviderFetch(
          endpoint: 'by_id',
          result: EventResultValue.failure,
          durationMs: (stopwatch..stop()).elapsedMilliseconds,
          fromCache: false,
          httpStatus: response.statusCode,
          errorCode: 'http_${response.statusCode}',
        );
        logger.e(
          '[WallhavenWallpaperRepository] fetchById failed',
          fields: <String, Object?>{'status': response.statusCode, 'reason': response.reasonPhrase},
        );
        return Result.error(ServerFailure(wallpaperLoadFailureMessage, code: 'http_${response.statusCode}'));
      }

      final Map<String, dynamic> decoded = decodeJsonMap(response.body);
      final WallhavenSingleResponseDto payload = WallhavenSingleResponseDto.fromJson(decoded);
      final WallhavenWallpaper? wallpaper = payload.data?.toDomain();
      if (wallpaper != null) {
        _memoizeById(normalizedId, wallpaper);
        _remember(<WallhavenWallpaper>[wallpaper]);
      }
      _trackProviderFetch(
        endpoint: 'by_id',
        result: wallpaper == null ? EventResultValue.empty : EventResultValue.success,
        durationMs: (stopwatch..stop()).elapsedMilliseconds,
        itemCount: wallpaper == null ? 0 : 1,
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
      logger.e('[WallhavenWallpaperRepository] fetchById failed', error: error, stackTrace: stackTrace);
      return Result.error(failure);
    }
  }

  Failure _lookupFailure(Object error) => switch (error) {
    SocketException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'socket_error'),
    HandshakeException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'tls_error'),
    TimeoutException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'timeout'),
    http.ClientException() => const NetworkFailure(wallpaperLoadFailureMessage, code: 'http_client_error'),
    _ => ServerFailure(wallpaperLoadFailureMessage, code: analyticsErrorCode(error)),
  };

  Future<Result<List<WallhavenWallpaper>>> _cachedOrFailure({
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
        '[WallhavenWallpaperRepository] remote status failed; returning cached snapshot',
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
  }) {
    unawaited(
      analytics.track(
        ProviderFeedFetchedEvent(
          provider: 'wallhaven',
          endpoint: endpoint,
          result: result,
          durationMs: durationMs,
          itemCount: itemCount,
          page: page,
          fromCache: fromCache,
          isStale: isStale,
          httpStatus: httpStatus,
          errorCode: errorCode,
        ),
      ),
    );
  }

  Future<List<WallhavenWallpaper>?> _readCached({
    required String pageKey,
    required String scope,
    required PagedFeedCache cache,
    Duration? maxAge,
  }) => cache.read(pageKey, scope: scope, decode: _decodeWalls, maxAge: maxAge);

  List<WallhavenWallpaper> _decodeWalls(Map<String, dynamic> payload) =>
      WallhavenSearchResponseDto.fromJson(payload).data.map((item) => item.toDomain()).toList(growable: false);

  String _scope({
    required String categoryName,
    required int categories,
    required int purity,
    required bool portraitOnly,
    String? paginationKey,
    String? minResolution,
    String? sorting,
    String? colors,
  }) {
    final String cacheKey = paginationKey == null || paginationKey == categoryName
        ? categoryName
        : '$categoryName.$paginationKey';
    return <String>[
      feedCacheSlug(cacheKey),
      categories.toString(),
      purity.toString(),
      if (portraitOnly) 'portrait' else 'any',
      if (minResolution != null) 'min_${feedCacheSlug(minResolution)}',
      if (sorting != null) 'sort_${feedCacheSlug(sorting)}',
      if (colors != null) 'color_${feedCacheSlug(colors)}',
    ].join('.');
  }

  void _remember(Iterable<WallhavenWallpaper> walls) {
    unawaited(_persistRemembered(walls));
  }

  Future<void> _persistRemembered(Iterable<WallhavenWallpaper> walls) async {
    try {
      await OfflineWallpaperCatalog.instance.remember(
        walls.map((wall) => WallhavenFeedItem(id: wall.id, wallpaper: wall)),
      );
    } catch (error) {
      logger.w('[WallhavenWallpaperRepository] local catalog write failed: $error');
    }
  }
}

class _CachedWallhavenWall {
  const _CachedWallhavenWall({required this.wallpaper, required this.cachedAt});

  final WallhavenWallpaper wallpaper;
  final DateTime cachedAt;
}
