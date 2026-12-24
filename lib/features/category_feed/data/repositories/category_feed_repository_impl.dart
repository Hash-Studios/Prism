import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/anime_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/categories/category_catalog.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/data/feed_cache/paged_feed_cache.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/category_entity.dart';
import 'package:Prism/features/category_feed/domain/entities/category_feed_page.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: CategoryFeedRepository)
class CategoryFeedRepositoryImpl implements CategoryFeedRepository {
  CategoryFeedRepositoryImpl(
    this._settingsLocal,
    this._feedCacheLocal,
    this._prismRepository,
    this._wallhavenRepository,
    this._pexelsRepository,
  );

  final SettingsLocalDataSource _settingsLocal;
  final FeedCacheLocalDataSource _feedCacheLocal;
  final PrismWallpaperRepository _prismRepository;
  final WallhavenWallpaperRepository _wallhavenRepository;
  final PexelsWallpaperRepository _pexelsRepository;
  final Map<String, int> _generations = <String, int>{};
  final Map<String, Future<Result<CategoryFeedPage>>> _inFlightFeeds = <String, Future<Result<CategoryFeedPage>>>{};
  Future<Result<List<CategoryEntity>>>? _inFlightCategories;

  static const int _feedTtlHours = 6;
  static const int _maxCachedItems = 240;
  static const Duration freshCacheWindow = Duration(minutes: 20);
  static const Duration _prismFirstTimeout = Duration(seconds: 10);
  static const int _desktopPageSize = 24;
  static const Duration _desktopCheckTimeout = Duration(seconds: 3);
  static const Duration _desktopCheckCacheTtl = Duration(minutes: 5);

  String? _desktopCursor;
  bool _desktopHasMore = true;
  ({bool showAi, bool showAnime, bool hasDesktop, DateTime cachedAt})? _desktopWallsCache;
  ({bool showAi, bool showAnime, Future<bool> future})? _desktopWallsInFlight;

  @override
  Future<Result<List<CategoryEntity>>> getCategories() {
    final Future<Result<List<CategoryEntity>>>? existing = _inFlightCategories;
    if (existing != null) return existing;
    late final Future<Result<List<CategoryEntity>>> request;
    request = _loadCategories().whenComplete(() {
      if (identical(_inFlightCategories, request)) {
        _inFlightCategories = null;
      }
    });
    _inFlightCategories = request;
    return request;
  }

  Future<Result<List<CategoryEntity>>> _loadCategories() async {
    final List<CategoryDefinition> definitions = CategoryCatalog.current;
    final bool showDesktop =
        definitions.any((def) => def.searchType == CategorySearchType.desktop) && await _hasDesktopWalls();
    final categories = definitions
        .where((def) => def.searchType != CategorySearchType.desktop || showDesktop)
        .map(
          (def) => CategoryEntity(
            name: def.name,
            source: def.source,
            searchType: def.searchType,
            image: def.imageUrl,
            image2: def.secondaryImageUrl,
            hasPrismWalls: def.hasPrismWalls,
            query: def.query,
          ),
        )
        .toList(growable: false);

    return Result.success(categories);
  }

  @override
  Future<Result<CategoryFeedPage>> fetchCategoryFeed({
    required CategoryEntity category,
    required bool refresh,
    bool preferCache = false,
  }) {
    final String scope = _scopeFor(category);
    if (preferCache || !refresh) {
      final String inFlightKey = '$scope|$refresh|$preferCache';
      final Future<Result<CategoryFeedPage>>? existing = _inFlightFeeds[inFlightKey];
      if (existing != null) return existing;
      late final Future<Result<CategoryFeedPage>> request;
      request = _executeFetchCategoryFeed(category: category, refresh: refresh, preferCache: preferCache).whenComplete(
        () {
          if (identical(_inFlightFeeds[inFlightKey], request)) {
            _inFlightFeeds.remove(inFlightKey);
          }
        },
      );
      _inFlightFeeds[inFlightKey] = request;
      return request;
    }
    return _executeFetchCategoryFeed(category: category, refresh: refresh, preferCache: false);
  }

  Future<Result<CategoryFeedPage>> _executeFetchCategoryFeed({
    required CategoryEntity category,
    required bool refresh,
    required bool preferCache,
  }) async {
    final mode = refresh ? 'r' : 'm';
    final String scope = _scopeFor(category);
    if (preferCache && refresh) {
      final CategoryFeedPage? fresh = await _readCached(category, maxAge: freshCacheWindow);
      if (fresh != null && fresh.items.isNotEmpty) {
        return Result.success(fresh);
      }
    }
    final UserBlockRepository? blockRepository = getIt.isRegistered<UserBlockRepository>()
        ? getIt<UserBlockRepository>()
        : null;
    final BlockedCreators? blocksAtStart = blockRepository?.blockedCreators;
    final int generation = refresh ? (_generations[scope] ?? 0) + 1 : (_generations[scope] ?? 0);
    _generations[scope] = generation;
    bool isCurrent() => _generations[scope] == generation;

    try {
      final Future<List<FeedItemEntity>> prismFirst = refresh
          ? _fetchPrismFirst(category).timeout(_prismFirstTimeout, onTimeout: () => const <FeedItemEntity>[])
          : Future.value(const <FeedItemEntity>[]);
      final fetched = await _fetchFromSource(
        category,
        refresh: refresh,
        preferCache: preferCache,
        isCurrent: isCurrent,
      );
      if (!isCurrent()) return Result.error(const UnknownFailure('Category request was invalidated'));
      final CategoryFeedPage? providerPage = fetched.data;
      final page = providerPage == null
          ? null
          : CategoryFeedPage(
              // Hidden AI walls go before the URL dedupe, so a provider copy of the same image still shows.
              items: AnimeContentFilter.filterFeedItems(
                _prependPrism(
                  AiContentFilter.filterFeedItems(await prismFirst, showAi: AiContentFilter.showsAi(_settingsLocal)),
                  AiContentFilter.filterFeedItems(providerPage.items, showAi: AiContentFilter.showsAi(_settingsLocal)),
                ),
                showAnime: AnimeContentFilter.showsAnime(_settingsLocal),
              ),
              hasMore: providerPage.hasMore,
              fromCache: providerPage.fromCache,
              isStale: providerPage.isStale,
            );
      if (page == null) {
        final failure = fetched.failure ?? const UnknownFailure('Failed to fetch feed');
        if (!refresh) {
          return Result.error(failure);
        }
        return await _cachedOrFailure(category: category, mode: mode, failure: failure);
      }
      if (!isCurrent()) return Result.error(const UnknownFailure('Category request was invalidated'));

      if (!page.isStale && _canWriteCache(blockRepository, blocksAtStart)) {
        try {
          await _writeCache(category, page, append: !refresh, isCurrent: isCurrent);
        } catch (error) {
          logger.w('[CategoryFeedRepository] feed cache write failed: $error');
        }
      }
      if (isCurrent()) _remember(page.items);

      logger.i(
        '[CategoryFeedRepository] fetchCategoryFeed success',
        fields: <String, Object?>{
          'category': category.name,
          'provider': category.source.legacyProviderString,
          'mode': mode,
          'itemCount': page.items.length,
          'hasMore': page.hasMore,
        },
      );

      return Result.success(page);
    } catch (error, stackTrace) {
      final cached = refresh ? await _readCached(category) : null;
      if (cached != null) {
        logger.w(
          '[CategoryFeedRepository] remote fetch failed; returning cached snapshot',
          error: error,
          stackTrace: stackTrace,
          fields: <String, Object?>{'category': category.name, 'provider': category.source.legacyProviderString},
        );
        return Result.success(
          CategoryFeedPage(items: cached.items, hasMore: cached.hasMore, fromCache: true, isStale: true),
        );
      }

      logger.e(
        '[CategoryFeedRepository] fetchCategoryFeed failed',
        error: error,
        stackTrace: stackTrace,
        fields: <String, Object?>{
          'category': category.name,
          'provider': category.source.legacyProviderString,
          'mode': mode,
        },
      );
      return Result.error(ServerFailure('Failed to fetch category feed: $error'));
    }
  }

  bool _canWriteCache(UserBlockRepository? repository, BlockedCreators? blocksAtStart) =>
      repository == null || (blocksAtStart is KnownBlockedCreators && repository.blockedCreators == blocksAtStart);

  /// Prism creator walls that match a category with classifier data. Never fails the feed.
  Future<List<FeedItemEntity>> _fetchPrismFirst(CategoryEntity category) async {
    if (!category.hasPrismWalls || category.source == WallpaperSource.prism) {
      return const <FeedItemEntity>[];
    }
    final result = await _prismRepository.fetchByCategory(category.name);
    final walls = result.data;
    if (walls == null) {
      logger.w(
        '[CategoryFeedRepository] Prism-first walls failed; showing the provider feed only',
        fields: <String, Object?>{'category': category.name, 'failure': result.failure?.message},
      );
      return const <FeedItemEntity>[];
    }
    return walls.map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall)).toList(growable: false);
  }

  List<FeedItemEntity> _prependPrism(List<FeedItemEntity> prism, List<FeedItemEntity> provider) {
    if (prism.isEmpty) return provider;
    final Map<String, FeedItemEntity> unique = <String, FeedItemEntity>{};
    for (final FeedItemEntity item in <FeedItemEntity>[...prism, ...provider]) {
      unique.putIfAbsent(item.canonicalKey, () => item);
    }
    return unique.values.toList(growable: false);
  }

  /// The Desktop category is listed only when it has enough visible walls. A failure hides it.
  /// Cached in memory per (showAi, showAnime) tuple for [_desktopCheckCacheTtl] so repeated calls
  /// never stall on the 3s Firestore check timeout.
  Future<bool> _hasDesktopWalls() {
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final DateTime now = DateTime.now();
    final cached = _desktopWallsCache;
    if (cached != null &&
        cached.showAi == showAi &&
        cached.showAnime == showAnime &&
        now.difference(cached.cachedAt) < _desktopCheckCacheTtl) {
      return Future<bool>.value(cached.hasDesktop);
    }
    final inFlight = _desktopWallsInFlight;
    if (inFlight != null && inFlight.showAi == showAi && inFlight.showAnime == showAnime) {
      return inFlight.future;
    }
    late final Future<bool> pending;
    pending = _queryHasDesktopWalls(showAi: showAi, showAnime: showAnime).whenComplete(() {
      if (identical(_desktopWallsInFlight?.future, pending)) {
        _desktopWallsInFlight = null;
      }
    });
    _desktopWallsInFlight = (showAi: showAi, showAnime: showAnime, future: pending);
    return pending;
  }

  Future<bool> _queryHasDesktopWalls({required bool showAi, required bool showAnime}) async {
    try {
      final result = await _prismRepository.fetchDesktopCompanions().timeout(_desktopCheckTimeout);
      final List<PrismWallpaper>? walls = result.data;
      if (walls == null) return false;
      final List<FeedItemEntity> items = walls
          .map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall))
          .toList(growable: false);
      final List<FeedItemEntity> visible = AnimeContentFilter.filterFeedItems(
        AiContentFilter.filterFeedItems(items, showAi: showAi),
        showAnime: showAnime,
      );
      final bool hasDesktop = visible.length >= minimumCategoryWalls;
      _desktopWallsCache = (showAi: showAi, showAnime: showAnime, hasDesktop: hasDesktop, cachedAt: DateTime.now());
      return hasDesktop;
    } catch (error) {
      logger.w('[CategoryFeedRepository] Desktop walls check failed; hiding the Desktop category', error: error);
      return false;
    }
  }

  Future<Result<CategoryFeedPage>> _fetchDesktopPage({
    required bool refresh,
    required bool Function() isCurrent,
  }) async {
    if (refresh) {
      _desktopCursor = null;
      _desktopHasMore = true;
    }
    if (!_desktopHasMore) {
      return Result.success(const CategoryFeedPage(items: <FeedItemEntity>[], hasMore: false));
    }
    final result = await _prismRepository.fetchDesktopCompanions(startAfterDocId: _desktopCursor);
    if (!isCurrent()) {
      return Result.error(const UnknownFailure('Category request was invalidated'));
    }
    final walls = result.data;
    if (walls == null) {
      return Result.error(result.failure ?? const UnknownFailure('Failed to fetch Prism feed'));
    }
    if (walls.isNotEmpty) {
      final PrismWallpaper last = walls.last;
      _desktopCursor = last.firestoreDocumentId ?? last.id;
    }
    _desktopHasMore = walls.length == _desktopPageSize;
    return Result.success(
      CategoryFeedPage(
        items: walls.map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall)).toList(growable: false),
        hasMore: _desktopHasMore,
      ),
    );
  }

  Future<Result<CategoryFeedPage>> _fetchFromSource(
    CategoryEntity category, {
    required bool refresh,
    required bool preferCache,
    required bool Function() isCurrent,
  }) async {
    switch (category.source) {
      case WallpaperSource.prism:
        if (category.searchType == CategorySearchType.desktop) {
          return _fetchDesktopPage(refresh: refresh, isCurrent: isCurrent);
        }
        final result = await _prismRepository.fetchFeed(refresh: refresh);
        return _toPage(
          result,
          label: 'Prism',
          toItem: (wall) => PrismFeedItem(id: wall.id, wallpaper: wall),
          hasMore: _prismRepository.hasMore,
        );
      case WallpaperSource.wallhaven:
        final result = await _wallhavenRepository.fetchFeed(
          categoryName: category.searchQuery,
          refresh: refresh,
          categories: _settingsLocal.get<int>('WHcategories', defaultValue: 100),
          purity: _settingsLocal.get<int>('WHpurity', defaultValue: 100),
          preferFreshCache: preferCache,
        );
        return _toPage(
          result,
          label: 'Wallhaven',
          toItem: (wall) => WallhavenFeedItem(id: wall.id, wallpaper: wall),
          hasMore: _wallhavenRepository.hasMoreForCategory(category.searchQuery),
        );
      case WallpaperSource.pexels:
        final result = await _pexelsRepository.fetchFeed(
          categoryName: category.searchQuery,
          refresh: refresh,
          preferFreshCache: preferCache,
        );
        return _toPage(
          result,
          label: 'Pexels',
          toItem: (wall) => PexelsFeedItem(id: wall.id, wallpaper: wall),
          hasMore: _pexelsRepository.hasMoreForCategory(category.searchQuery),
        );
      case WallpaperSource.downloaded:
      case WallpaperSource.unknown:
        return Result.error(const ValidationFailure('Unsupported category source'));
    }
  }

  Result<CategoryFeedPage> _toPage<W>(
    Result<List<W>> result, {
    required String label,
    required FeedItemEntity Function(W wall) toItem,
    required bool hasMore,
  }) {
    final walls = result.data;
    if (walls == null) {
      return Result.error(result.failure ?? UnknownFailure('Failed to fetch $label feed'));
    }
    return Result.success(
      CategoryFeedPage(
        items: walls.map(toItem).toList(growable: false),
        hasMore: hasMore,
        fromCache: result.fromCache,
        isStale: result.isStale,
      ),
    );
  }

  Future<void> _writeCache(
    CategoryEntity category,
    CategoryFeedPage page, {
    required bool append,
    required bool Function() isCurrent,
  }) async {
    List<FeedItemEntity> items = page.items;
    if (append) {
      final CategoryFeedPage? previous = await _readCached(category);
      if (previous != null) {
        final Map<String, FeedItemEntity> merged = <String, FeedItemEntity>{
          for (final FeedItemEntity item in previous.items) item.canonicalKey: item,
          for (final FeedItemEntity item in page.items) item.canonicalKey: item,
        };
        items = merged.values.toList(growable: false);
      }
    }
    if (!isCurrent()) return;
    final List<Map<String, Object?>> encodedItems = trimEncodedCategoryItems(
      items,
      hasMore: page.hasMore,
      ttlHours: _feedTtlHours,
    );
    return _feedCacheLocal.write(
      source: 'category',
      scope: _scopeFor(category),
      ttlHours: _feedTtlHours,
      payload: <String, Object?>{'items': encodedItems, 'hasMore': page.hasMore},
    );
  }

  /// Encodes kept items from newest to oldest in a single O(K) pass using a running UTF-8 byte sum,
  /// stopping immediately once adding an older item would exceed [maxSnapshotBytes].
  static List<Map<String, Object?>> trimEncodedCategoryItems(
    List<FeedItemEntity> items, {
    required bool hasMore,
    required int ttlHours,
    int maxItems = _maxCachedItems,
    int maxSnapshotBytes = FeedCacheLocalDataSource.maxSnapshotBytes,
    DateTime? nowUtc,
  }) {
    if (items.isEmpty) return const <Map<String, Object?>>[];
    final int capStart = items.length > maxItems ? items.length - maxItems : 0;
    final int envelopeBytes = utf8
        .encode(
          jsonEncode(<String, Object?>{
            'cachedAtUtc': (nowUtc ?? DateTime.now().toUtc()).toIso8601String(),
            'ttlHours': ttlHours,
            'payload': <String, Object?>{'items': const <Object?>[], 'hasMore': hasMore},
          }),
        )
        .length;
    if (envelopeBytes > maxSnapshotBytes) return const <Map<String, Object?>>[];
    int totalBytes = envelopeBytes;
    final List<Map<String, Object?>> keptReversed = <Map<String, Object?>>[];
    for (int i = items.length - 1; i >= capStart; i--) {
      final Map<String, Object?> encoded = encodeFeedItem(items[i]);
      final int itemBytes = utf8.encode(jsonEncode(encoded)).length;
      final int addedBytes = itemBytes + (keptReversed.isEmpty ? 0 : 1);
      if (totalBytes + addedBytes > maxSnapshotBytes) {
        break;
      }
      totalBytes += addedBytes;
      keptReversed.add(encoded);
    }
    if (keptReversed.isEmpty) return const <Map<String, Object?>>[];
    return keptReversed.reversed.toList(growable: false);
  }

  void _remember(Iterable<FeedItemEntity> items) {
    unawaited(_persistRemembered(items));
  }

  Future<void> _persistRemembered(Iterable<FeedItemEntity> items) async {
    try {
      await OfflineWallpaperCatalog.instance.remember(items);
    } catch (error) {
      logger.w('[CategoryFeedRepository] local catalog write failed: $error');
    }
  }

  Future<Result<CategoryFeedPage>> _cachedOrFailure({
    required CategoryEntity category,
    required String mode,
    required Failure failure,
  }) async {
    final cached = await _readCached(category);
    if (cached != null) {
      logger.w(
        '[CategoryFeedRepository] provider failed; returning cached snapshot',
        fields: <String, Object?>{
          'category': category.name,
          'provider': category.source.legacyProviderString,
          'mode': mode,
        },
      );
      return Result.success(
        CategoryFeedPage(items: cached.items, hasMore: cached.hasMore, fromCache: true, isStale: true),
      );
    }
    return Result.error(failure);
  }

  Future<CategoryFeedPage?> _readCached(CategoryEntity category, {Duration? maxAge}) async {
    final snapshot = await _feedCacheLocal.read(source: 'category', scope: _scopeFor(category));
    if (snapshot == null) return null;
    if (maxAge != null) {
      if (snapshot.isStale || DateTime.now().toUtc().difference(snapshot.cachedAtUtc) > maxAge) {
        return null;
      }
    }
    final payload = toJsonMap(snapshot.payload);
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    // A cache written while anime or AI was on may hold those Prism walls.
    final items = ((payload['items'] as List?) ?? const <Object?>[])
        .map((entry) => decodeFeedItem(toJsonMap(entry)))
        .nonNulls
        .where((item) => !AnimeContentFilter.hidesFeedItem(item, showAnime: showAnime))
        .where((item) => !AiContentFilter.hidesFeedItem(item, showAi: showAi))
        .toList(growable: false);

    if (items.isEmpty) {
      return null;
    }

    if (!getIt.isRegistered<UserBlockRepository>()) {
      return CategoryFeedPage(
        items: items,
        hasMore: payload['hasMore'] == true,
        fromCache: true,
        isStale: snapshot.isStale,
      );
    }
    final blocked = await getIt<UserBlockRepository>().loadBlockedCreators();
    final visibleItems = items.where((item) => !BlockedCreatorsFilter.hidesFeedItem(item, blocked)).toList();
    return visibleItems.isEmpty
        ? null
        : CategoryFeedPage(
            items: visibleItems,
            hasMore: payload['hasMore'] == true,
            fromCache: true,
            isStale: snapshot.isStale,
          );
  }

  String _scopeFor(CategoryEntity category) {
    final String base = '${category.source.wireValue}.${category.searchType.name}.${feedCacheSlug(category.name)}';
    return switch (category.source) {
      WallpaperSource.wallhaven =>
        '$base.${_settingsLocal.get<int>('WHcategories', defaultValue: 100)}'
            '.${_settingsLocal.get<int>('WHpurity', defaultValue: 100)}.portrait',
      WallpaperSource.pexels => '$base.portrait',
      _ => base,
    };
  }
}
