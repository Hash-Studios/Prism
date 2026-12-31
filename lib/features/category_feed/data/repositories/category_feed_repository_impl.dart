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
  final Map<String, int> _savedPageRevisions = <String, int>{};

  /// Background page one reads of a provider. They share the provider's page cursor with load-more.
  final Map<String, Future<void>> _pendingRevalidations = <String, Future<void>>{};
  final Map<String, Future<Result<CategoryFeedPage>>> _inFlightFeeds = <String, Future<Result<CategoryFeedPage>>>{};

  static const int _feedTtlHours = 6;
  static const String _firstPageAtField = 'firstPageAtUtc';
  static const int _maxCachedItems = 240;
  static const Duration freshCacheWindow = Duration(minutes: 20);
  static const Duration _prismFirstTimeout = Duration(seconds: 10);
  static const int _desktopPageSize = 24;

  String? _desktopCursor;
  bool _desktopHasMore = true;
  final Set<String> _checkedDesktopKeys = <String>{};

  @override
  Future<Result<List<CategoryEntity>>> getCategories() async {
    final List<CategoryDefinition> definitions = CategoryCatalog.current;
    final bool showDesktop = definitions.any((def) => def.searchType == CategorySearchType.desktop) && _showsDesktop();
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
      final cached = await _readCachedWithFreshness(category, freshMaxAge: freshCacheWindow);
      if (cached != null && cached.page.items.isNotEmpty) {
        if (!cached.isFresh) {
          final int swrGeneration = (_generations[scope] ?? 0) + 1;
          _generations[scope] = swrGeneration;
          unawaited(_revalidateCategoryInBackground(category, scope: scope, generation: swrGeneration));
          return Result.success(
            CategoryFeedPage(items: cached.page.items, hasMore: cached.page.hasMore, fromCache: true, isStale: true),
          );
        }
        return Result.success(cached.page);
      }
    }
    final UserBlockRepository? blockRepository = getIt.isRegistered<UserBlockRepository>()
        ? getIt<UserBlockRepository>()
        : null;
    final BlockedCreators? blocksAtStart = blockRepository?.blockedCreators;
    final int generation = refresh ? (_generations[scope] ?? 0) + 1 : (_generations[scope] ?? 0);
    _generations[scope] = generation;
    bool isCurrent() => _generations[scope] == generation;
    if (!refresh) {
      await _pendingRevalidations[scope];
      // A refresh during the wait owns the provider cursor now.
      if (!isCurrent()) return Result.error(const UnknownFailure('Category request was invalidated'));
    }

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

  Future<void> _revalidateCategoryInBackground(
    CategoryEntity category, {
    required String scope,
    required int generation,
  }) async {
    bool isCurrent() => _generations[scope] == generation;
    final int savedPageRevision = _savedPageRevisions[scope] ?? 0;
    final UserBlockRepository? blockRepository = getIt.isRegistered<UserBlockRepository>()
        ? getIt<UserBlockRepository>()
        : null;
    final BlockedCreators? blocksAtStart = blockRepository?.blockedCreators;
    try {
      final Future<List<FeedItemEntity>> prismFirst = _fetchPrismFirst(
        category,
      ).timeout(_prismFirstTimeout, onTimeout: () => const <FeedItemEntity>[]);
      final Future<Result<CategoryFeedPage>> request = _fetchFromSource(
        category,
        refresh: true,
        preferCache: false,
        isCurrent: isCurrent,
      );
      final Future<void> pending = request.then<void>((_) {}, onError: (Object _) {});
      _pendingRevalidations[scope] = pending;
      final Result<CategoryFeedPage> fetched;
      try {
        fetched = await request;
      } finally {
        if (identical(_pendingRevalidations[scope], pending)) _pendingRevalidations.remove(scope)?.ignore();
      }
      if (!isCurrent()) return;
      final CategoryFeedPage? providerPage = fetched.data;
      if (providerPage == null || providerPage.isStale) return;
      final CategoryFeedPage page = CategoryFeedPage(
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
      if (!isCurrent()) return;
      // Do not replace a snapshot that load-more has extended while Prism-first was pending.
      if ((_savedPageRevisions[scope] ?? 0) == savedPageRevision && _canWriteCache(blockRepository, blocksAtStart)) {
        await _writeCache(category, page, append: false, isCurrent: isCurrent);
      }
      if (isCurrent()) _remember(page.items);
    } catch (_) {
      // Background SWR failure keeps the cached category snapshot intact.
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

  /// The Desktop category is listed only when it has enough visible walls. The answer is the last known one, so no
  /// screen waits for this check. It runs in the background once per app run and content filter setting, and the next
  /// category list uses its result. Before the first check Desktop follows the AI filter, because its walls are AI made.
  bool _showsDesktop() {
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final String key = 'desktop_category_shown_${showAi}_$showAnime';
    if (_checkedDesktopKeys.add(key)) unawaited(_checkDesktopWalls(key, showAi: showAi, showAnime: showAnime));
    return _settingsLocal.get<bool>(key, defaultValue: showAi);
  }

  Future<void> _checkDesktopWalls(String key, {required bool showAi, required bool showAnime}) async {
    try {
      final List<PrismWallpaper>? walls = (await _prismRepository.fetchDesktopCompanions()).data;
      if (walls == null) {
        _checkedDesktopKeys.remove(key);
        return;
      }
      final List<FeedItemEntity> items = walls
          .map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall))
          .toList(growable: false);
      final List<FeedItemEntity> visible = AnimeContentFilter.filterFeedItems(
        AiContentFilter.filterFeedItems(items, showAi: showAi),
        showAnime: showAnime,
      );
      await _settingsLocal.set(key, visible.length >= minimumCategoryWalls);
    } catch (error) {
      _checkedDesktopKeys.remove(key);
      logger.w('[CategoryFeedRepository] Desktop walls check failed; keeping the last answer', error: error);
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
    DateTime? firstPageAt;
    if (append) {
      final previousCache = await _readCachedWithFreshness(category);
      final CategoryFeedPage? previous = previousCache?.page;
      if (previousCache != null && previous != null) {
        firstPageAt = previousCache.firstPageAt;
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
      firstPageAt: firstPageAt,
    );
    final String scope = _scopeFor(category);
    if (append) _savedPageRevisions[scope] = (_savedPageRevisions[scope] ?? 0) + 1;
    return _feedCacheLocal.write(
      source: 'category',
      scope: scope,
      ttlHours: _feedTtlHours,
      payload: <String, Object?>{
        'items': encodedItems,
        'hasMore': page.hasMore,
        // A next page does not make the first page newer.
        if (firstPageAt != null) _firstPageAtField: firstPageAt.toIso8601String(),
      },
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
    DateTime? firstPageAt,
  }) {
    if (items.isEmpty) return const <Map<String, Object?>>[];
    final int capStart = items.length > maxItems ? items.length - maxItems : 0;
    final int envelopeBytes = utf8
        .encode(
          jsonEncode(<String, Object?>{
            'cachedAtUtc': (nowUtc ?? DateTime.now().toUtc()).toIso8601String(),
            'ttlHours': ttlHours,
            'payload': <String, Object?>{
              'items': const <Object?>[],
              'hasMore': hasMore,
              if (firstPageAt != null) _firstPageAtField: firstPageAt.toIso8601String(),
            },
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
    final result = await _readCachedWithFreshness(category, freshMaxAge: maxAge);
    if (result == null) return null;
    if (maxAge != null && !result.isFresh) return null;
    return result.page;
  }

  Future<({CategoryFeedPage page, bool isFresh, DateTime firstPageAt})?> _readCachedWithFreshness(
    CategoryEntity category, {
    Duration? freshMaxAge,
  }) async {
    final snapshot = await _feedCacheLocal.read(source: 'category', scope: _scopeFor(category));
    if (snapshot == null) return null;
    final payload = toJsonMap(snapshot.payload);
    final DateTime firstPageAt =
        DateTime.tryParse(payload[_firstPageAtField]?.toString() ?? '')?.toUtc() ?? snapshot.cachedAtUtc;
    final bool isFresh =
        !snapshot.isStale && (freshMaxAge == null || DateTime.now().toUtc().difference(firstPageAt) <= freshMaxAge);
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
      return (
        page: CategoryFeedPage(
          items: items,
          hasMore: payload['hasMore'] == true,
          fromCache: true,
          isStale: snapshot.isStale,
        ),
        isFresh: isFresh,
        firstPageAt: firstPageAt,
      );
    }
    final blocked = await getIt<UserBlockRepository>().loadBlockedCreators();
    final visibleItems = items.where((item) => !BlockedCreatorsFilter.hidesFeedItem(item, blocked)).toList();
    return visibleItems.isEmpty
        ? null
        : (
            page: CategoryFeedPage(
              items: visibleItems,
              hasMore: payload['hasMore'] == true,
              fromCache: true,
              isStale: snapshot.isStale,
            ),
            isFresh: isFresh,
            firstPageAt: firstPageAt,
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
