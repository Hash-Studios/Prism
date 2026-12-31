import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/anime_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/data/prism_wall_search.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_search/data/photo_match_ranking.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/domain/entities/photo_query.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:get_it/get_it.dart';
import 'package:injectable/injectable.dart';

/// [prismResults] are Prism catalogue walls that match the query by search terms. They are empty when nothing
/// matches or the Prism query fails.
typedef WallpaperSearchPage = ({
  SearchProviderValue provider,
  List<FeedItemEntity> results,
  List<FeedItemEntity> prismResults,
  bool isLocal,
});

typedef _SearchResult = ({WallpaperSearchPage page, bool prismTimedOut});

/// Thrown by [WallpaperSearchService.search] when Wallhaven and Pexels both fail.
class WallpaperSearchException implements Exception {
  const WallpaperSearchException(this.message);

  final String message;

  @override
  String toString() => 'WallpaperSearchException: $message';
}

/// Free-text wallpaper search over Wallhaven, with Pexels as the fallback, plus matching Prism walls.
@lazySingleton
class WallpaperSearchService {
  WallpaperSearchService(
    this._wallhavenRepository,
    this._pexelsRepository,
    this._settingsLocal,
    this._prismSearch, [
    @ignoreParam OfflineWallpaperCatalog? offlineCatalog,
    @ignoreParam FutureOr<BlockedCreators> Function()? blockedUids,
    @ignoreParam Future<bool> Function()? isOnline,
  ]) : _offlineCatalog = offlineCatalog ?? OfflineWallpaperCatalog.instance,
       _blockedUids = blockedUids ?? _currentBlockedUids,
       _isOnline = isOnline ?? _defaultIsOnline;

  final WallhavenWallpaperRepository _wallhavenRepository;
  final PexelsWallpaperRepository _pexelsRepository;
  final SettingsLocalDataSource _settingsLocal;
  final PrismWallSearch _prismSearch;
  final OfflineWallpaperCatalog _offlineCatalog;
  final FutureOr<BlockedCreators> Function() _blockedUids;
  final Future<bool> Function() _isOnline;
  final Map<String, _CachedSearch> _pageCache = <String, _CachedSearch>{};
  static const int _pageCacheSize = 16;
  static const Duration _pageCacheTtl = Duration(minutes: 10);
  static const Duration _cachedSearchDecisionBudget = Duration(seconds: 3);
  static const Duration _prismOnlyTimeout = Duration(seconds: 5);
  static const int _prismLimit = 12;

  static Future<bool> _defaultIsOnline() async {
    if (!GetIt.instance.isRegistered<ConnectivityService>()) return true;
    try {
      return await GetIt.instance<ConnectivityService>().hasConnection();
    } catch (_) {
      return true;
    }
  }

  /// The Depth Effect, Spatial and kind lists have no next page, so a browse asks for a full screen at once.
  static const int _depthBrowseLimit = 48;

  /// A Prism-only text search has no next page either. Its matches are checked on the device, so it reads 4 times
  /// this many walls.
  static const int _prismOnlyQueryLimit = 24;

  /// First page of [query]. An empty [query] is allowed with a colour filter. Pexels needs a query, so a colour-only
  /// search skips it. When Wallhaven fails the search moves to Pexels so the user still gets results.
  /// When both providers fail but Prism has matches, the page has provider [SearchProviderValue.prism], no
  /// [WallpaperSearchPage.results] and no external pagination. Throws [WallpaperSearchException] when Prism is empty too.
  /// With [SearchFilters.prismOnly] only Prism walls can match, so the page holds them as
  /// [WallpaperSearchPage.results], has no next page and never throws.
  Future<WallpaperSearchPage> search(String query, {SearchFilters filters = const SearchFilters()}) {
    return PerformanceProbe.measure(
      'search',
      'wallpaper.search',
      () => _search(query, filters: filters).then((page) => _pageByFit(page, filters)),
    );
  }

  /// With the [SearchSort.homeFit] sort, [page] from the best fit for the saved Home Screen to the worst.
  Future<WallpaperSearchPage> _pageByFit(WallpaperSearchPage page, SearchFilters filters) async {
    final HomeScreenMask? mask = filters.sort == SearchSort.homeFit ? HomeFit.mask(_settingsLocal) : null;
    if (mask == null) return page;
    final (results, prismResults) = await (
      WallFitScorer.instance.rank(page.results, mask),
      WallFitScorer.instance.rank(page.prismResults, mask),
    ).wait;
    if (HomeFit.mask(_settingsLocal) != mask) return page;
    return (provider: page.provider, results: results, prismResults: prismResults, isLocal: page.isLocal);
  }

  /// The search for a picked photo. External results come from [search] with the top label as the query and the top
  /// colour as the colour filter. When that finds nothing it tries the colour alone. [WallpaperSearchPage.prismResults]
  /// are Prism walls ranked by palette closeness and label overlap. [query] is the text query of the page, which the
  /// grid uses for the next pages. Throws [WallpaperSearchException] only when every source fails.
  Future<({WallpaperSearchPage page, String query})> searchByPhoto(
    PhotoQuery photo, {
    SearchFilters filters = const SearchFilters(),
  }) async {
    final SearchFilters photoFilters = filters.copyWith(color: photo.topColor, depthOnly: false, spatialOnly: false);
    final providerFilters = photoFilters.sort == SearchSort.homeFit
        ? photoFilters.copyWith(sort: SearchSort.relevance)
        : photoFilters;
    final Future<List<FeedItemEntity>> prism = _prismSearch
        .photoCandidates(photo)
        .then(
          (candidates) => rankPhotoMatches(photo, <PhotoCandidate>[
            for (final PhotoCandidate candidate in candidates)
              if (photoFilters.acceptsResolution(candidate.wall.core.resolution) &&
                  photoFilters.acceptsKinds(candidate.wall))
                candidate,
          ]),
        )
        .then((walls) => <FeedItemEntity>[for (final wall in walls) PrismFeedItem(id: wall.id, wallpaper: wall)]);
    // A kind or Prism walls only keeps Wallhaven and Pexels out, so the ranked Prism walls are the whole page.
    if (photoFilters.prismOnly) {
      return (
        page: await _pageByFit(
          await _withoutHidden((
            provider: SearchProviderValue.prism,
            results: await prism,
            prismResults: const <FeedItemEntity>[],
            isLocal: false,
          )),
          photoFilters,
        ),
        query: '',
      );
    }
    String query = photo.topLabel;
    WallpaperSearchPage? page;
    try {
      page = await search(query, filters: providerFilters);
      if (page.results.isEmpty && query.isNotEmpty) {
        final WallpaperSearchPage colourOnly = await search('', filters: providerFilters);
        if (colourOnly.results.isNotEmpty) (page, query) = (colourOnly, '');
      }
    } on WallpaperSearchException {
      if (page == null && (await prism).isEmpty) rethrow;
    }
    return (
      page: await _pageByFit(
        await _withoutHidden((
          provider: page?.provider ?? SearchProviderValue.prism,
          results: page?.results ?? const <FeedItemEntity>[],
          prismResults: await prism,
          isLocal: page?.isLocal ?? false,
        )),
        photoFilters,
      ),
      query: query,
    );
  }

  Future<WallpaperSearchPage> _search(String query, {SearchFilters filters = const SearchFilters()}) async {
    final BlockedCreators blocked = await _blockedUids();
    final String cacheKey = _cacheKey(query, filters, blocked);
    final _CachedSearch? hit = _pageCache.remove(cacheKey);
    if (hit != null && DateTime.now().isBefore(hit.expiresAt)) {
      _pageCache[cacheKey] = hit;
      return _withoutHidden(hit.page, blocked: blocked);
    }
    if (!await _isOnline()) {
      List<FeedItemEntity> local = const <FeedItemEntity>[];
      try {
        local = query.trim().isEmpty && (filters.depthOnly || filters.spatialOnly || filters.kinds.isNotEmpty)
            ? (await _offlineCatalog.browse())
                  .where((item) => _matchesLocalFilters(item, filters))
                  .take(100)
                  .toList(growable: false)
            : await _localResults(query, filters);
      } catch (error) {
        logger.w('Local wallpaper catalog search failed: $error');
      }
      if (filters.prismOnly) {
        return _withoutHidden((
          provider: SearchProviderValue.prism,
          results: local,
          prismResults: const <FeedItemEntity>[],
          isLocal: local.isNotEmpty,
        ));
      }
      if (local.isNotEmpty) {
        return _withoutHidden((
          provider: SearchProviderValue.wallhaven,
          results: local,
          prismResults: const <FeedItemEntity>[],
          isLocal: true,
        ));
      }
      throw const WallpaperSearchException('Offline and no cached matches.');
    }
    final (:page, :prismTimedOut) = filters.prismOnly
        ? await _prismOnlySearch(query, filters)
        : await _searchNetwork(query, filters);
    // A missing Prism response does not mean it had no matches.
    if (!prismTimedOut && !page.isLocal && (filters.prismOnly || page.provider != SearchProviderValue.prism)) {
      final String pageKey = filters.prismOnly ? cacheKey : _paginationKey(query, filters);
      if (!filters.prismOnly) {
        _pageCache.removeWhere((_, entry) => entry.pageKey == pageKey);
      }
      _pageCache[cacheKey] = _CachedSearch(page, pageKey, DateTime.now().add(_pageCacheTtl));
      if (_pageCache.length > _pageCacheSize) _pageCache.remove(_pageCache.keys.first);
    }
    return _withoutHidden(page);
  }

  String _cacheKey(String query, SearchFilters filters, BlockedCreators blocked) => jsonEncode(<Object?>[
    query.trim(),
    filters.portraitOnly,
    filters.minResolution,
    // The Home Screen sort is local and ranks after the cache, so it shares the relevance page.
    filters.wallhavenSorting,
    filters.color?.id,
    filters.prismOnly,
    filters.depthOnly,
    filters.spatialOnly,
    filters.source.name,
    filters.kinds.map((kind) => kind.wire).toList()..sort(),
    _settingsLocal.get<int>('WHcategories', defaultValue: 100),
    _settingsLocal.get<int>('WHpurity', defaultValue: 100),
    app_state.prismUser.id,
    switch (blocked) {
      KnownBlockedCreators(:final uids) => uids.toList()..sort(),
      UnknownBlockedCreators() => null,
    },
  ]);

  /// Drops walls from blocked creators, and anime or AI Prism walls when the user hides them.
  Future<WallpaperSearchPage> _withoutHidden(WallpaperSearchPage page, {BlockedCreators? blocked}) async {
    final BlockedCreators activeBlocked = blocked ?? await _blockedUids();
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    if (activeBlocked == KnownBlockedCreators(const <String>{}) && showAnime && showAi) return page;
    List<FeedItemEntity> visible(List<FeedItemEntity> items) => AiContentFilter.filterFeedItems(
      AnimeContentFilter.filterFeedItems(
        BlockedCreatorsFilter.filterFeedItems(items, activeBlocked),
        showAnime: showAnime,
      ),
      showAi: showAi,
    );
    return (
      provider: page.provider,
      results: visible(page.results),
      prismResults: visible(page.prismResults),
      isLocal: page.isLocal,
    );
  }

  static FutureOr<BlockedCreators> _currentBlockedUids() => GetIt.instance.isRegistered<UserBlockRepository>()
      ? GetIt.instance<UserBlockRepository>().loadBlockedCreators()
      : KnownBlockedCreators(const <String>{});

  Future<_SearchResult> _searchNetwork(String query, SearchFilters filters) async {
    final Future<List<FeedItemEntity>> wallhavenFetch = _fetchPage(
      SearchProviderValue.wallhaven,
      query,
      refresh: true,
      filters: filters,
    )..ignore();
    final Future<List<FeedItemEntity>> prismSearch = _prismResults(query, filters);
    List<FeedItemEntity> cachedResults = const <FeedItemEntity>[];
    try {
      cachedResults = await _localResults(query, filters);
    } catch (error) {
      logger.w('Local wallpaper catalog search failed: $error');
    }
    bool prismTimedOut = false;
    final Future<List<FeedItemEntity>> prism = cachedResults.isEmpty
        ? prismSearch
        : prismSearch.timeout(
            _cachedSearchDecisionBudget,
            onTimeout: () {
              prismTimedOut = true;
              return const <FeedItemEntity>[];
            },
          );
    bool usedLocalFallback = false;
    try {
      return (
        page: (
          provider: SearchProviderValue.wallhaven,
          results: cachedResults.isEmpty
              ? await wallhavenFetch
              : await wallhavenFetch.timeout(
                  _cachedSearchDecisionBudget,
                  onTimeout: () {
                    usedLocalFallback = true;
                    return cachedResults;
                  },
                ),
          prismResults: await prism,
          isLocal: usedLocalFallback,
        ),
        prismTimedOut: prismTimedOut,
      );
    } catch (error, stackTrace) {
      logger.w('Wallhaven search failed; falling back to Pexels.', error: error, stackTrace: stackTrace);
    }
    Object failure = 'Wallhaven failed and there is no query for Pexels.';
    if (query.trim().isNotEmpty) {
      try {
        return (
          page: (
            provider: SearchProviderValue.pexels,
            results: cachedResults.isEmpty
                ? await _fetchPage(SearchProviderValue.pexels, query, refresh: true, filters: filters)
                : await _fetchPage(SearchProviderValue.pexels, query, refresh: true, filters: filters).timeout(
                    _cachedSearchDecisionBudget,
                    onTimeout: () {
                      usedLocalFallback = true;
                      return cachedResults;
                    },
                  ),
            prismResults: await prism,
            isLocal: usedLocalFallback,
          ),
          prismTimedOut: prismTimedOut,
        );
      } catch (error, stackTrace) {
        logger.e('Pexels search failed.', error: error, stackTrace: stackTrace);
        failure = error;
      }
    }
    final List<FeedItemEntity> prismResults = await prism;
    if (prismResults.isNotEmpty) {
      return (
        page: (
          provider: SearchProviderValue.prism,
          results: const <FeedItemEntity>[],
          prismResults: prismResults,
          isLocal: false,
        ),
        prismTimedOut: prismTimedOut,
      );
    }
    try {
      if (cachedResults.isNotEmpty) {
        return (
          page: (
            provider: SearchProviderValue.wallhaven,
            results: cachedResults,
            prismResults: const <FeedItemEntity>[],
            isLocal: true,
          ),
          prismTimedOut: prismTimedOut,
        );
      }
    } catch (error) {
      logger.w('Local wallpaper catalog search failed: $error');
    }
    throw WallpaperSearchException('Wallhaven and Pexels both failed: $failure');
  }

  Future<_SearchResult> _prismOnlySearch(String query, SearchFilters filters) async {
    final Future<List<FeedItemEntity>> prismFetch = _prismResults(query, filters)..ignore();
    List<FeedItemEntity> cachedResults = const <FeedItemEntity>[];
    try {
      cachedResults = await _localResults(query, filters);
    } catch (error) {
      logger.w('Local wallpaper catalog search failed: $error');
    }
    final Duration timeout = cachedResults.isNotEmpty ? _cachedSearchDecisionBudget : _prismOnlyTimeout;
    bool timedOut = false;
    List<FeedItemEntity> results = await prismFetch.timeout(
      timeout,
      onTimeout: () {
        timedOut = true;
        return const <FeedItemEntity>[];
      },
    );
    bool isLocal = false;
    if (results.isEmpty && cachedResults.isNotEmpty) {
      results = cachedResults;
      isLocal = true;
    }
    return (
      page: (
        provider: SearchProviderValue.prism,
        results: results,
        prismResults: const <FeedItemEntity>[],
        isLocal: isLocal,
      ),
      prismTimedOut: timedOut,
    );
  }

  Future<List<FeedItemEntity>> _localResults(String query, SearchFilters filters) async {
    final List<FeedItemEntity> local = (await _offlineCatalog.search(
      query,
      limit: 100,
    )).where((item) => _matchesLocalFilters(item, filters)).toList(growable: false);
    if (local.isNotEmpty || filters.color == null) return local;
    return (await _offlineCatalog.search(
      filters.color!.id,
      limit: 100,
    )).where((item) => _matchesLocalFilters(item, filters)).toList(growable: false);
  }

  bool _matchesLocalFilters(FeedItemEntity item, SearchFilters filters) {
    if (!filters.acceptsResolution(item.wallpaperCore.resolution)) return false;
    if (filters.prismOnly && item is! PrismFeedItem) return false;
    if (item case PrismFeedItem(:final wallpaper) when !filters.acceptsKinds(wallpaper)) return false;
    if (filters.depthOnly) {
      final bool supportsDepth = item.when(
        prism: (_, wall) => wall.depthTier?.supportsDepth ?? false,
        wallhaven: (_, _) => false,
        pexels: (_, _) => false,
      );
      if (!supportsDepth) return false;
    }
    if (filters.spatialOnly) {
      final bool suitsSpatialScene = item.when(
        prism: (_, wall) => wall.spatial?.tier.suitsSpatialScene ?? false,
        wallhaven: (_, _) => false,
        pexels: (_, _) => false,
      );
      if (!suitsSpatialScene) return false;
    }
    final color = filters.color;
    if (color == null) return true;
    final List<String> colors = item.when(
      prism: (_, wall) => wall.colors ?? const <String>[],
      wallhaven: (_, wall) => wall.colors ?? const <String>[],
      pexels: (_, _) => const <String>[],
    );
    return colors.any((value) => value.toLowerCase() == color.id || value.toLowerCase() == color.hex.toLowerCase());
  }

  /// One page from [provider]. The repository keeps the page cursor per [query]; [refresh] restarts it.
  /// Throws when the provider fails.
  Future<List<FeedItemEntity>> fetchPage(
    SearchProviderValue provider,
    String query, {
    required bool refresh,
    SearchFilters filters = const SearchFilters(),
  }) async {
    final List<FeedItemEntity> items = await _fetchPage(provider, query, refresh: refresh, filters: filters);
    final HomeScreenMask? mask = filters.sort == SearchSort.homeFit ? HomeFit.mask(_settingsLocal) : null;
    if (mask == null) return items;
    final ranked = await WallFitScorer.instance.rank(items, mask);
    return HomeFit.mask(_settingsLocal) == mask ? ranked : items;
  }

  Future<List<FeedItemEntity>> _fetchPage(
    SearchProviderValue provider,
    String query, {
    required bool refresh,
    SearchFilters filters = const SearchFilters(),
  }) async {
    final String pageKey = _paginationKey(query, filters);
    _pageCache.removeWhere((_, entry) => entry.pageKey == pageKey);
    if (provider == SearchProviderValue.pexels) {
      final result = await _pexelsRepository.fetchFeed(
        categoryName: query.trim(),
        refresh: refresh,
        paginationKey: _paginationKey(query, filters),
        portraitOnly: filters.portraitOnly,
        color: filters.color?.pexelsName,
      );
      return result.fold(
        onSuccess: (walls) => walls
            .where((wall) => filters.acceptsResolution(wall.core.resolution))
            .map((wall) => PexelsFeedItem(id: wall.id, wallpaper: wall))
            .toList(growable: false),
        onFailure: (failure) => throw Exception(failure.message),
      );
    }
    final result = await _wallhavenRepository.fetchFeed(
      categoryName: query.trim(),
      refresh: refresh,
      paginationKey: _paginationKey(query, filters),
      categories: _settingsLocal.get<int>('WHcategories', defaultValue: 100),
      purity: _settingsLocal.get<int>('WHpurity', defaultValue: 100),
      portraitOnly: filters.portraitOnly,
      minResolution: filters.minResolution,
      sorting: filters.wallhavenSorting,
      colors: filters.color?.hex,
    );
    return result.fold(
      onSuccess: (walls) =>
          walls.map((wall) => WallhavenFeedItem(id: wall.id, wallpaper: wall)).toList(growable: false),
      onFailure: (failure) => throw Exception(failure.message),
    );
  }

  String _paginationKey(String query, SearchFilters filters) =>
      filters.color == null ? 'search:${query.trim()}' : 'search:${query.trim()}:color:${filters.color!.id}';

  Future<List<FeedItemEntity>> _prismResults(String query, SearchFilters filters) async {
    final List<PrismWallpaper> walls = await _prismSearch.search(
      query,
      limit: !filters.prismOnly
          ? _prismLimit
          : query.trim().isEmpty
          ? _depthBrowseLimit
          : _prismOnlyQueryLimit,
      colorId: filters.color?.id,
      depthOnly: filters.depthOnly,
      spatialOnly: filters.spatialOnly,
      kinds: filters.kinds,
    );
    return walls
        .where((wall) => filters.acceptsResolution(wall.core.resolution))
        .map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall))
        .toList(growable: false);
  }
}

class _CachedSearch {
  const _CachedSearch(this.page, this.pageKey, this.expiresAt);

  final WallpaperSearchPage page;
  final String pageKey;
  final DateTime expiresAt;
}
