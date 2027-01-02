import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/monitoring/sentry_before_send.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_interests_catalog.dart';
import 'package:Prism/core/personalization/ranking_rules.dart';
import 'package:Prism/core/personalization/taste_profile.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/anime_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:Prism/features/personalized_feed/data/personalized_ranking_service.dart';
import 'package:Prism/features/personalized_feed/domain/entities/feed_mix.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: PersonalizedFeedRepository)
class PersonalizedFeedRepositoryImpl implements PersonalizedFeedRepository {
  PersonalizedFeedRepositoryImpl(
    this._firestoreClient,
    this._feedCacheLocal,
    this._settingsLocal,
    this._wallhavenRepository,
    this._pexelsRepository,
    this._userBlockRepository,
    this._favouriteWallsRepository,
    this._tasteSignals,
    this._impressions, {
    @ignoreParam OfflineWallpaperCatalog? offlineCatalog,
    @ignoreParam DateTime Function()? now,
  }) : _offlineCatalog = offlineCatalog ?? OfflineWallpaperCatalog.instance,
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final FeedCacheLocalDataSource _feedCacheLocal;
  final SettingsLocalDataSource _settingsLocal;
  final WallhavenWallpaperRepository _wallhavenRepository;
  final PexelsWallpaperRepository _pexelsRepository;
  final UserBlockRepository _userBlockRepository;
  final FavouriteWallsRepository _favouriteWallsRepository;
  final TasteSignalStore _tasteSignals;
  final FeedImpressionStore _impressions;
  final OfflineWallpaperCatalog _offlineCatalog;
  final DateTime Function() _now;
  final PersonalizedRankingService _rankingService = const PersonalizedRankingService();
  final Random _random = Random();
  String? _variantScope;
  final Map<String, String> _selectedVariantGroups = <String, String>{};

  static const int _cacheTtlHours = 2;
  static const int _popularCacheTtlHours = 6;
  static const Duration _followingGraphTtl = Duration(minutes: 10);
  static const int _cacheCap = 48;
  static const int _cachedPageSize = 24;
  static const int _popularLimit = 40;
  static const int _whereInChunkSize = 30;
  static const int _recommendationCreatorChunkLimit = 30;
  static const int _followingPageSize = 12;
  static const String _popularCollection = 'popular';
  static const String _wallStatsCollection = 'wallpaper_stats';
  static const Duration _poolTimeout = Duration(seconds: 6);

  /// Values the `onWallCategorize` Cloud Function writes to `walls.category`.
  static const List<String> _wallCategories = <String>[
    'Nature',
    'Architecture',
    'Cars',
    'Anime',
    'Space',
    'Ocean',
    'Flowers',
    'Neon',
    'Dark',
    'Abstract', //
    '3D Render',
    'Minimal',
    'Gradient',
    'AI Art',
    'Cyberpunk',
    'Vintage',
    'Landscape',
    'Galaxy',
  ];

  /// Reused on `page > 1` to avoid Remote Config + Firestore user doc on every scroll page.
  String? _bootstrapScope;
  Future<void>? _tasteSeedInFlight;
  String? _tasteSeedScope;
  int? _tasteSeedRevision;
  List<PersonalizedInterest> _catalog = const <PersonalizedInterest>[];
  List<String> _interests = const <String>[];
  List<String> _following = const <String>[];
  ({String owner, List<String> uids, DateTime at})? _followingGraph;
  int _followingGraphRevision = 0;

  /// The follow changes that are still being saved. Until then, the saved Following page looks fresh.
  Future<void>? _followingInvalidation;

  /// Accounts whose saved follow list or saved Following page is older than a follow change, with the revision of that
  /// change. An entry goes when the device saved the change or new server data.
  final Map<String, int> _oldFollowingGraphs = <String, int>{};
  final Map<String, int> _oldFollowingPages = <String, int>{};
  int _followingGeneration = 0;
  String? _followingScope;
  String? _followingLoadedFor;
  int _followingLoadSeq = 0;
  List<_CreatorChunk> _followingChunks = <_CreatorChunk>[];

  RankingRules get _rules => RankingRules.current;

  @override
  Future<void> lessLikeThis(FeedItemEntity item) async {
    final String userId = app_state.prismUser.id.trim();
    final int tasteRevision = _tasteSignals.revision;
    final int impressionRevision = _impressions.revision;
    final DateTime now = DateTime.now().toUtc();
    await _tasteSignals.record(
      item.when(
        prism: (_, wall) => TasteSignal.forWallpaper(
          TasteAction.lessLikeThis,
          wall.core,
          tags: wall.tags,
          collections: wall.collections,
          at: now,
        ),
        wallhaven: (_, wall) => TasteSignal.forWallpaper(TasteAction.lessLikeThis, wall.core, tags: wall.tags, at: now),
        pexels: (_, wall) => TasteSignal.forWallpaper(TasteAction.lessLikeThis, wall.core, at: now),
      ),
    );
    if (app_state.prismUser.id.trim() != userId ||
        _tasteSignals.revision != tasteRevision ||
        _impressions.revision != impressionRevision) {
      return;
    }
    await _impressions.hide(item.canonicalKey, now);
  }

  @override
  Future<void> undoLessLikeThis(FeedItemEntity item) => _impressions.unhide(item.canonicalKey);

  @override
  Future<void> recordShown(Iterable<String> keys) =>
      _impressions.recordShown(keys, DateTime.now().toUtc(), expectedRevision: _impressions.revision);

  String get _cacheScope {
    final String userId = app_state.prismUser.id.trim();
    return userId.isEmpty ? 'guest' : userId.toLowerCase();
  }

  ({String scope, Future<FeedSnapshot?> snapshot})? _warm;

  @override
  void warmCache() {
    final String scope = _cacheScope;
    if (_warm?.scope == scope) return;
    final snapshot = _feedCacheLocal.read(source: 'personalized', scope: scope);
    snapshot.ignore();
    _warm = (scope: scope, snapshot: snapshot);
  }

  @override
  Future<PersonalizedFeedPage?> readCached() async {
    final String scope = _cacheScope;
    final int impressionRevision = _impressions.revision;
    final PersonalizedFeedPage? primed = await _readPrimedPage();
    if (scope != _cacheScope || impressionRevision != _impressions.revision) return null;
    if (primed != null) {
      _clearOpenedWith();
      return primed;
    }
    final warm = _warm;
    _warm = null;
    final page = await _readCachedPage(scope, snapshot: warm?.scope == scope ? warm!.snapshot : null);
    final PersonalizedFeedPage? latestPrime = await _readPrimedPage();
    if (scope != _cacheScope || impressionRevision != _impressions.revision) return null;
    if (latestPrime != null) {
      _clearOpenedWith();
      return latestPrime;
    }
    if (page != null && page.items.isNotEmpty && !page.items.every(BundledWallpapers.isStarter)) {
      _openedWith = <String>{for (final item in page.items) item.canonicalKey};
      _openedWithScope = scope;
      _openedWithImpressionRevision = impressionRevision;
    } else {
      _clearOpenedWith();
    }
    return page;
  }

  /// A finished matching prime. One still loading is skipped, so the cached paint never waits on the network;
  /// [fetch] still joins it.
  Future<PersonalizedFeedPage?> _readPrimedPage() async {
    final primed = _primed;
    if (primed == null ||
        !primed.completed ||
        primed.key != _primeKey() ||
        _now().difference(primed.at) >= _primedTtl) {
      return null;
    }
    final PersonalizedFeedPage? page = (await _resolvePageOne(primed, strictPrime: true)).data;
    if (page == null) return null;
    return PersonalizedFeedPage(
      items: page.items,
      hasMore: page.hasMore,
      usedKeys: page.usedKeys,
      isStale: page.isStale,
      fromCache: page.fromCache,
      onStartupAccepted: () {
        if (!identical(_primed, primed) || primed.generation != _feedGeneration) return;
        primed.claimed = true;
        _bootstrapScope = null;
      },
    );
  }

  Future<PersonalizedFeedPage?> _readCachedPage(String scope, {Future<FeedSnapshot?>? snapshot}) async {
    final _CachedFeed? cached = await _readCached(
      scope: scope,
      blocked: () => _userBlockRepository.loadBlockedCreators(),
      snapshot: snapshot,
    );
    if (cached == null || cached.items.isEmpty) {
      final List<FeedItemEntity> starters = await BundledWallpapers.load();
      return PersonalizedFeedPage(
        items: starters.take(_cachedPageSize).toList(growable: false),
        hasMore: false,
        usedKeys: starters.map((item) => item.canonicalKey).toList(growable: false),
        fromCache: true,
      );
    }
    final List<FeedItemEntity> items = _dedupeVariants(cached.items).take(_cachedPageSize).toList(growable: false);
    if (scope == _cacheScope) _rememberVariants(items, const <String>{});
    return PersonalizedFeedPage(
      items: items,
      hasMore: true,
      usedKeys: items.map((item) => item.canonicalKey).toList(growable: false),
      isStale: _isStale(cached.cachedAt),
      fromCache: true,
    );
  }

  /// How long a [primeFirstPage] result stays usable.
  static const Duration _primedTtl = Duration(minutes: 15);

  /// The saved walls that Home opened with. They stay at the top of the screen, but not at the top of the next save, or
  /// each start would open with the same walls.
  Set<String> _openedWith = const <String>{};
  String? _openedWithScope;
  int? _openedWithImpressionRevision;

  void _clearOpenedWith() {
    _openedWith = const <String>{};
    _openedWithScope = null;
    _openedWithImpressionRevision = null;
  }

  _PrimedPage? _primed;
  _PrimedPage? _inFlightPageOne;
  int _feedGeneration = 0;

  String _primeKey() {
    final int utcDay = _now().toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    return '${_primeContextKey()}|$utcDay|${_tasteSignals.revision}:${_tasteSignals.version}|${_impressions.revision}:${_impressions.version}';
  }

  /// What a page-one refresh must match when it ends. The screen reports the saved walls as shown while the refresh still
  /// loads, and the user may open one. That changes the next ranking, not the use of this page.
  String _refreshKey() =>
      '${_primeContextKey()}|${_tasteSignals.revision}|${_impressions.revision}:${_impressions.hiddenVersion}';

  String _primeContextKey() => <Object?>[
    _cacheScope,
    _contentFilters(),
    _settingsLocal.get<String>(personalizedFeedMixLocalKey, defaultValue: ''),
    _settingsLocal.get<String>(OnboardingV2Keys.selectedInterests, defaultValue: ''),
    AnimeContentFilter.showsAnime(_settingsLocal),
    AiContentFilter.showsAi(_settingsLocal),
  ].join('|');

  @override
  Future<PersonalizedFeedPage?> primeFirstPage() {
    final String key = _primeKey();
    final _PrimedPage? existing = _matchingPageOne(key);
    if (existing != null) {
      _primed = existing;
      return _primeResult(existing);
    }
    const FetchPersonalizedFeedRequest request = FetchPersonalizedFeedRequest(
      page: 1,
      refresh: true,
      seenKeys: <String>[],
      existingItems: <FeedItemEntity>[],
    );
    final _PrimedPage entry = _startPageOne(request, key: key, offer: true);
    return _primeResult(entry);
  }

  Future<PersonalizedFeedPage?> _primeResult(_PrimedPage entry) async =>
      (await _resolvePageOne(entry, strictPrime: true)).data;

  Future<Result<PersonalizedFeedPage>> _resolvePageOne(_PrimedPage entry, {bool strictPrime = false}) async {
    try {
      final Result<PersonalizedFeedPage> result = await entry.page;
      if (!result.isSuccess ||
          entry.generation != _feedGeneration ||
          !(strictPrime ? entry.key == _primeKey() : _isCurrentPage(entry)) ||
          _now().difference(entry.at) >= _primedTtl ||
          _needsKnownBlocksRebuild(entry)) {
        return Result.error(const UnknownFailure('Primed feed page is no longer current'));
      }
      return Result.success(_excludingBlocked(result.data!));
    } catch (_) {
      return Result.error(const UnknownFailure('Primed feed page failed'));
    }
  }

  bool _isCurrentPage(_PrimedPage entry) =>
      entry.refreshKey == null ? entry.key == _primeKey() : entry.refreshKey == _refreshKey();

  bool _needsKnownBlocksRebuild(_PrimedPage entry) =>
      entry.builtWithUnknownBlocks && _userBlockRepository.blockedCreators is KnownBlockedCreators;

  _PrimedPage? _matchingPageOne(String key) {
    final _PrimedPage? primed = _primed;
    if (primed != null &&
        primed.key == key &&
        primed.generation == _feedGeneration &&
        _now().difference(primed.at) < _primedTtl &&
        !_needsKnownBlocksRebuild(primed) &&
        (!primed.completed || !primed.claimed)) {
      return primed;
    }
    final _PrimedPage? inFlight = _inFlightPageOne;
    return inFlight != null &&
            inFlight.key == key &&
            inFlight.generation == _feedGeneration &&
            _now().difference(inFlight.at) < _primedTtl &&
            !_needsKnownBlocksRebuild(inFlight)
        ? inFlight
        : null;
  }

  _PrimedPage _startPageOne(FetchPersonalizedFeedRequest request, {required String key, required bool offer}) {
    final _PrimedPage? existing = _matchingPageOne(key);
    if (existing != null) {
      if (offer) _primed = existing;
      return existing;
    }
    final int generation = ++_feedGeneration;
    final Completer<Result<PersonalizedFeedPage>> completer = Completer<Result<PersonalizedFeedPage>>();
    final String? refreshKey = offer ? null : _refreshKey();
    final _PrimedPage entry = _PrimedPage(
      key: key,
      refreshKey: refreshKey,
      at: _now(),
      page: completer.future,
      generation: generation,
    );
    entry.claimed = !offer;
    _inFlightPageOne = entry;
    if (offer) _primed = entry;
    unawaited(() async {
      try {
        final Result<PersonalizedFeedPage> result = await _fetchFresh(
          request,
          expectedPrimeKey: key,
          expectedRefreshKey: () => entry.refreshKey,
          onPrimeKeyChanged: (updatedKey) => entry.key = updatedKey,
          onUnknownBlocks: () => entry.builtWithUnknownBlocks = true,
          operationGeneration: generation,
          awaitCacheWrite: offer,
        );
        entry.completed = true;
        if (identical(_inFlightPageOne, entry)) _inFlightPageOne = null;
        completer.complete(result);
        // An offline fallback is not a live page, so the next refresh asks the sources again.
        if ((result.isFailure || result.data!.fromCache) && identical(_primed, entry)) _primed = null;
      } catch (error, stackTrace) {
        entry.completed = true;
        if (identical(_inFlightPageOne, entry)) _inFlightPageOne = null;
        if (identical(_primed, entry)) _primed = null;
        completer.completeError(error, stackTrace);
      }
    }());
    return entry;
  }

  @override
  Future<Result<PersonalizedFeedPage>> fetch(FetchPersonalizedFeedRequest request) async {
    if (request.page == 1 && request.refresh) {
      final String key = _primeKey();
      final _PrimedPage? shared = _matchingPageOne(key);
      if (shared != null) {
        final bool isPrime = shared.refreshKey == null;
        shared.claimed = true;
        shared.refreshKey ??= _refreshKey();
        final Result<PersonalizedFeedPage> resolved = await _resolvePageOne(shared);
        // A joined prime that fell back may have started before the network came back, so ask the sources once more.
        if (resolved.isSuccess && (!isPrime || !resolved.data!.fromCache)) {
          // Page 2 reloads the follows and interests, which the starter pack changes after the quiz.
          _bootstrapScope = null;
          return resolved;
        }
      }
      final String retryKey = _primeKey();
      final _PrimedPage? newerPage = _matchingPageOne(retryKey);
      if (newerPage != null) {
        final bool isPrime = newerPage.refreshKey == null;
        newerPage.claimed = true;
        newerPage.refreshKey ??= _refreshKey();
        final Result<PersonalizedFeedPage> resolved = await _resolvePageOne(newerPage);
        if (resolved.isSuccess && (!isPrime || !resolved.data!.fromCache)) {
          _bootstrapScope = null;
          return resolved;
        }
      }
      final _PrimedPage started = _startPageOne(request, key: retryKey, offer: false);
      final Result<PersonalizedFeedPage> result = await _resolvePageOne(started);
      if (result.isSuccess ||
          started.generation != _feedGeneration ||
          !_isCurrentPage(started) ||
          _now().difference(started.at) >= _primedTtl ||
          !_needsKnownBlocksRebuild(started)) {
        return result;
      }

      final String recoveryKey = _primeKey();
      return _resolvePageOne(_startPageOne(request, key: recoveryKey, offer: false));
    }
    return _fetchFresh(request);
  }

  Future<Result<PersonalizedFeedPage>> _fetchFresh(
    FetchPersonalizedFeedRequest request, {
    String? expectedPrimeKey,
    String? Function()? expectedRefreshKey,
    void Function(String updatedKey)? onPrimeKeyChanged,
    void Function()? onUnknownBlocks,
    int? operationGeneration,
    bool awaitCacheWrite = false,
  }) async {
    final String userId = app_state.prismUser.id.trim();
    final int tasteRevision = _tasteSignals.revision;
    final int impressionRevision = _impressions.revision;
    final int impressionVersion = _impressions.version;
    final int generation = operationGeneration ?? _feedGeneration;
    bool isCurrentSession() =>
        app_state.prismUser.id.trim() == userId &&
        _tasteSignals.revision == tasteRevision &&
        _impressions.revision == impressionRevision;
    String? primeKey = expectedPrimeKey;
    final String primeContext = _primeContextKey();
    final String refreshKey = expectedRefreshKey?.call() ?? _refreshKey();
    // Only a first page is dropped when the user hides a wall. The next pages stay useful.
    bool contextChanged() =>
        expectedPrimeKey == null ? primeContext != _primeContextKey() : refreshKey != _refreshKey();
    bool isCurrentPrime() {
      // Read each time: Home can join a prime while it loads.
      final String? joinedKey = expectedRefreshKey?.call();
      return joinedKey != null
          ? joinedKey == _refreshKey()
          : primeKey == null || (primeContext == _primeContextKey() && primeKey == _primeKey());
    }

    bool isCurrentGeneration() => generation == _feedGeneration;
    final bool isGuest = userId.isEmpty;
    final String cacheScope = isGuest ? 'guest' : userId.toLowerCase();

    try {
      int successfulSources = 0;
      final List<Object> sourceFailures = <Object>[];
      // Overlaps the pools. Awaited before ranking, so blocked creators never slip in.
      final Future<BlockedCreators> blockedFuture = _userBlockRepository.loadBlockedCreators();
      blockedFuture.ignore();
      // Fresh and gems need nothing from the bootstrap, so they start now.
      final Future<List<RankingCandidate>> freshPool = _pool(
        CandidatePool.fresh,
        _fetchFreshItems(),
        onSuccess: () => successfulSources++,
        onFailure: sourceFailures.add,
      );
      final Future<List<RankingCandidate>> gemsPool = _pool(
        CandidatePool.gems,
        _randomWallSlice(sourceTag: 'personalized.gems', limit: 15),
        onSuccess: () => successfulSources++,
        onFailure: sourceFailures.add,
      );

      final bool lowData = LowDataMode.enabled.value;
      Future<List<RankingCandidate>>? wallhavenPool;
      Future<List<RankingCandidate>>? pexelsPool;

      if (request.refresh || _bootstrapScope != cacheScope) {
        Future<Map<String, dynamic>> loadUserDoc() async {
          if (isGuest) {
            return const <String, dynamic>{};
          }
          try {
            return await _resolveUserDoc(userId: userId);
          } catch (error) {
            logger.w('[PersonalizedFeed] user profile source failed: $error');
            return const <String, dynamic>{};
          }
        }

        final Future<Map<String, dynamic>> userDocFuture = loadUserDoc();
        final Future<List<String>?> followingFuture = isGuest
            ? Future.value(const <String>[])
            : _loadFollowingUids(userId);
        final bool maySeedTaste = !isGuest && !_tasteSignals.isSeeded;
        final Future<void> seedFuture = isGuest
            ? Future<void>.value()
            : _seedTasteFromFavourites(userId, expectedRevision: tasteRevision);
        final List<PersonalizedInterest> catalog = await PersonalizedInterestsCatalog.load(
          remoteConfig: FirebaseInit.remoteConfigIfInitialized,
          settingsLocal: _settingsLocal,
        );
        final Map<String, dynamic> userDoc = await userDocFuture;
        if (!isCurrentSession() || contextChanged() || !isCurrentGeneration()) {
          return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
        }
        final List<String> interests = _resolveInterests(userDoc, catalog);
        // External pools only depend on catalog + interests; start them now so they overlap with seedFuture and followingFuture.
        wallhavenPool = _fetchExternal(
          WallpaperSource.wallhaven,
          refresh: request.refresh,
          maxQueries: lowData ? 1 : 2,
          catalog: catalog,
          interests: interests,
          onSuccess: () => successfulSources++,
          onFailure: sourceFailures.add,
        );
        pexelsPool = _fetchExternal(
          WallpaperSource.pexels,
          refresh: request.refresh,
          maxQueries: lowData ? 1 : 2,
          catalog: catalog,
          interests: interests,
          onSuccess: () => successfulSources++,
          onFailure: sourceFailures.add,
        );
        wallhavenPool.ignore();
        pexelsPool.ignore();

        await seedFuture;
        if (!isCurrentSession() || contextChanged() || !isCurrentGeneration()) {
          return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
        }
        if (maySeedTaste && primeKey != null && _impressions.version == impressionVersion) {
          primeKey = _primeKey();
          onPrimeKeyChanged?.call(primeKey);
        }
        if (!isCurrentPrime()) {
          return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
        }
        final List<String>? following = await followingFuture;
        if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
          return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
        }
        _catalog = catalog;
        _interests = interests;
        _following = following ?? const <String>[];
        _followingLoadedFor = isGuest || following == null ? null : cacheScope;
        _bootstrapScope = cacheScope;
      }

      final DateTime now = DateTime.now().toUtc();
      final RankingRules rules = _rules;
      final TasteProfile profile = TasteProfile.build(
        interests: _interests,
        following: _following,
        signals: _tasteSignals.read(),
        now: now,
        rules: rules,
      );
      final FeedMix mix = FeedMix.parse(_settingsLocal.get<String>(personalizedFeedMixLocalKey, defaultValue: ''));

      final List<String> tasteCategories = _tasteCategories(profile);
      final List<List<RankingCandidate>> pools = await Future.wait(<Future<List<RankingCandidate>>>[
        _pool(
          CandidatePool.following,
          _fetchRecommendationCreatorItems(
            following: _following,
            page: request.page,
          ).then((creators) => creators.items),
          onSuccess: _following.isEmpty ? null : () => successfulSources++,
          onFailure: sourceFailures.add,
        ),
        freshPool,
        gemsPool,
        _pool(
          CandidatePool.taste,
          _fetchTasteItems(tasteCategories),
          onSuccess: tasteCategories.isEmpty ? null : () => successfulSources++,
          onFailure: sourceFailures.add,
        ),
        wallhavenPool ??
            _fetchExternal(
              WallpaperSource.wallhaven,
              refresh: request.refresh,
              maxQueries: lowData ? 1 : 2,
              onSuccess: () => successfulSources++,
              onFailure: sourceFailures.add,
            ),
        pexelsPool ??
            _fetchExternal(
              WallpaperSource.pexels,
              refresh: request.refresh,
              maxQueries: lowData ? 1 : 2,
              onSuccess: () => successfulSources++,
              onFailure: sourceFailures.add,
            ),
      ]);

      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }

      final BlockedCreators blocked = await blockedFuture;
      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      if (blocked is UnknownBlockedCreators) onUnknownBlocks?.call();
      final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
      final bool showAi = AiContentFilter.showsAi(_settingsLocal);
      final List<RankingCandidate> candidates = pools
          .expand((pool) => pool)
          .where(
            (c) =>
                !BlockedCreatorsFilter.hidesFeedItem(c.item, blocked) &&
                !AnimeContentFilter.hidesFeedItem(c.item, showAnime: showAnime) &&
                !AiContentFilter.hidesFeedItem(c.item, showAi: showAi),
          )
          .toList(growable: false);
      for (final RankingCandidate candidate in candidates) {
        rememberFeedTerms(candidate.key, candidate.terms);
      }
      if (successfulSources == 0) {
        throw _AllSourcesFailed(sourceFailures);
      }

      final Map<String, int> recentShows = _impressions.recentShows(now);
      final Set<String> excludedKeys = <String>{
        ...request.seenKeys,
        ...request.existingItems.map((item) => item.canonicalKey),
      };
      final PersonalizedRankingResult ranking = _rankingService.rank(
        candidates: candidates,
        profile: profile,
        recentShows: recentShows,
        excludedKeys: excludedKeys,
        mix: mix,
        random: _random,
        now: now,
        rules: rules,
        excludedVariantGroups: <String>{
          if (_variantScope == cacheScope)
            for (final String key in excludedKeys)
              if (_selectedVariantGroups[key] case final String group) group,
          for (final FeedItemEntity item in request.existingItems)
            if (item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null) case final String group)
              group,
        },
      );
      final List<TasteSignal> skipped = rules.scrolledPast
          ? scrolledPastSignals(
              candidates: candidates,
              recentShows: recentShows,
              excludedKeys: excludedKeys,
              signaledKeys: <String>{..._tasteSignals.signaledKeys(), ..._impressions.scrolledPastKeys(now)},
              now: now,
            )
          : const <TasteSignal>[];
      if (sourceFailures.isNotEmpty && ranking.items.isEmpty) {
        throw StateError('Personalized feed sources failed without ranked candidates');
      }

      final List<FeedItemEntity> existingItems = request.refresh
          ? const <FeedItemEntity>[]
          : ranking.items.isEmpty
          ? request.existingItems
          : request.existingItems.where((item) => !BundledWallpapers.isStarter(item)).toList(growable: false);
      final List<FeedItemEntity> merged = _mergeCachedAndNew(existingItems, ranking.items);
      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      // Pages 1 and 2 fill the cap, so later pages would only rewrite the same items.
      if (blocked is KnownBlockedCreators && (request.refresh || request.page <= 2)) {
        final Set<String> openedWith =
            _openedWithScope == cacheScope && _openedWithImpressionRevision == impressionRevision
            ? _openedWith
            : const <String>{};
        final Future<void> cacheWrite = _writeCachedItems(
          scope: cacheScope,
          cachedItems: <FeedItemEntity>[
            ...merged.where((item) => !openedWith.contains(item.canonicalKey)),
            ...merged.where((item) => openedWith.contains(item.canonicalKey)),
          ].take(_cacheCap).toList(growable: false),
        );
        if (awaitCacheWrite) {
          await cacheWrite;
        } else {
          unawaited(cacheWrite);
        }
      }
      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      if (skipped.isNotEmpty) {
        final bool keyWasCurrent = primeKey != null && primeKey == _primeKey();
        try {
          await _tasteSignals.recordAll(skipped, expectedRevision: tasteRevision);
          if (isCurrentSession() && isCurrentGeneration()) {
            await _impressions.recordScrolledPast(
              skipped.map((signal) => signal.wallKey!),
              now,
              expectedRevision: impressionRevision,
              isCurrent: isCurrentSession,
            );
          }
        } catch (error) {
          logger.w('[PersonalizedFeed] scrolled-past signals failed: $error');
        }
        if (!isCurrentSession() || contextChanged() || !isCurrentGeneration()) {
          return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
        }
        if (keyWasCurrent) {
          primeKey = _primeKey();
          onPrimeKeyChanged?.call(primeKey);
        }
      }
      _rememberVariants(<FeedItemEntity>[...request.existingItems, ...ranking.items], excludedKeys);
      unawaited(_rememberInCatalog(ranking.items));

      logger.i(
        '[PersonalizedFeed] fetch success',
        fields: <String, Object?>{
          'is_guest': isGuest,
          'refresh': request.refresh,
          'page': request.page,
          'mix': mix.name,
          'candidates': candidates.length,
          'items': ranking.items.length,
        },
      );

      return Result.success(
        PersonalizedFeedPage(items: ranking.items, hasMore: ranking.items.isNotEmpty, usedKeys: ranking.usedKeys),
      );
    } catch (error, stackTrace) {
      if (error is _AllSourcesFailed && error.isOffline) {
        logger.w('[PersonalizedFeed] every source failed, so the feed falls back to cached walls: $error');
      } else {
        logger.e('[PersonalizedFeed] fetch failed', error: error, stackTrace: stackTrace);
      }
      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      final _CachedFeed? cached = await _readCached(
        scope: cacheScope,
        blocked: () => _userBlockRepository.loadBlockedCreators(),
      );
      final List<FeedItemEntity> cachedItems = cached?.items ?? const <FeedItemEntity>[];
      final List<FeedItemEntity> fallbackItems = cachedItems.isEmpty ? await BundledWallpapers.load() : cachedItems;
      if (!isCurrentSession() || !isCurrentPrime() || !isCurrentGeneration()) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      if (fallbackItems.isNotEmpty) {
        final Set<String> excluded = <String>{
          ...request.seenKeys,
          ...request.existingItems.map((item) => item.canonicalKey),
        };
        final List<FeedItemEntity> unseenCachedItems = _dedupeVariants(
          fallbackItems.where((item) => !excluded.contains(item.canonicalKey)).toList(growable: false),
          excludedKeys: excluded,
          existingItems: request.existingItems,
        );
        if (unseenCachedItems.isNotEmpty || fallbackItems.every(BundledWallpapers.isStarter)) {
          _rememberVariants(<FeedItemEntity>[...request.existingItems, ...unseenCachedItems], excluded);
          return Result.success(
            PersonalizedFeedPage(
              items: unseenCachedItems,
              hasMore: !fallbackItems.every(BundledWallpapers.isStarter),
              usedKeys: unseenCachedItems.map((item) => item.canonicalKey).toList(growable: false),
              // Bundled starters have no age.
              isStale: cachedItems.isNotEmpty && _isStale(cached!.cachedAt),
              fromCache: true,
            ),
          );
        }
      }
      return Result.error(ServerFailure('Failed to fetch personalized feed: $error'));
    }
  }

  void _rememberVariants(List<FeedItemEntity> items, Set<String> excludedKeys) {
    if (_variantScope != _cacheScope) _selectedVariantGroups.clear();
    _variantScope = _cacheScope;
    _selectedVariantGroups.removeWhere((key, _) => !excludedKeys.contains(key));
    for (final FeedItemEntity item in items) {
      if (item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null) case final String group) {
        _selectedVariantGroups[item.canonicalKey] = group;
      }
    }
  }

  List<FeedItemEntity> _dedupeVariants(
    List<FeedItemEntity> items, {
    Set<String> excludedKeys = const <String>{},
    List<FeedItemEntity> existingItems = const <FeedItemEntity>[],
  }) {
    if (!_rules.dedupeVariants) return items;
    final Set<String> groups = <String>{
      if (_variantScope == _cacheScope)
        for (final String key in excludedKeys)
          if (_selectedVariantGroups[key] case final String group) group,
      for (final FeedItemEntity item in existingItems)
        if (item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null) case final String group) group,
    };
    return items
        .where((item) {
          final String? group = item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null);
          return group == null || groups.add(group);
        })
        .toList(growable: false);
  }

  PersonalizedFeedPage _excludingBlocked(PersonalizedFeedPage page) {
    final BlockedCreators blocked = _userBlockRepository.blockedCreators;
    final List<FeedItemEntity> items = page.items
        .where((item) => !BlockedCreatorsFilter.hidesFeedItem(item, blocked))
        .toList(growable: false);
    if (items.length == page.items.length) return page;
    return PersonalizedFeedPage(
      items: items,
      hasMore: page.hasMore,
      usedKeys: items.map((item) => item.canonicalKey).toList(growable: false),
      isStale: page.isStale,
      fromCache: page.fromCache,
    );
  }

  Future<void> _rememberInCatalog(Iterable<FeedItemEntity> items) async {
    try {
      await _offlineCatalog.remember(items);
    } catch (error) {
      logger.w('[PersonalizedFeed] local catalog write failed: $error');
    }
  }

  /// One failing source must not empty the whole feed.
  Future<List<RankingCandidate>> _pool(
    CandidatePool pool,
    Future<List<FeedItemEntity>> items, {
    void Function()? onSuccess,
    required void Function(Object error) onFailure,
  }) async {
    try {
      final List<FeedItemEntity> result = await items.timeout(_poolTimeout);
      onSuccess?.call();
      return result.map((item) => RankingCandidate(item: item, pool: pool)).toList(growable: false);
    } catch (error) {
      logger.w('[PersonalizedFeed] ${pool.name} source failed: $error');
      onFailure(error);
      return const <RankingCandidate>[];
    }
  }

  /// Existing users already told us their taste through favourites. Read them
  /// once so the feed is personal from the first open after this update.
  Future<void> _seedTasteFromFavourites(String userId, {required int expectedRevision}) async {
    if (_tasteSignals.isSeeded || _tasteSignals.revision != expectedRevision) {
      return;
    }
    if (_tasteSeedInFlight == null || _tasteSeedScope != userId || _tasteSeedRevision != expectedRevision) {
      _tasteSeedScope = userId;
      _tasteSeedRevision = expectedRevision;
      _tasteSeedInFlight = _loadTasteFromFavourites(userId, expectedRevision: expectedRevision);
    }
    final Future<void> seeding = _tasteSeedInFlight!;
    try {
      await seeding.timeout(const Duration(seconds: 1));
    } catch (error) {
      logger.w('[PersonalizedFeed] favourite taste seed failed: $error');
    }
  }

  Future<void> _loadTasteFromFavourites(String userId, {required int expectedRevision}) async {
    try {
      final Result<List<FavouriteWallEntity>> result = await _favouriteWallsRepository.fetchFavourites(userId: userId);
      if (result.isFailure ||
          _tasteSignals.isSeeded ||
          _tasteSignals.revision != expectedRevision ||
          app_state.prismUser.id.trim() != userId) {
        return;
      }
      final DateTime now = DateTime.now().toUtc();
      final List<TasteSignal> signals = <TasteSignal>[
        for (final FavouriteWallEntity fav in result.data ?? const <FavouriteWallEntity>[])
          ?switch (fav) {
            PrismFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(
              TasteAction.favourite,
              wallpaper.core,
              tags: wallpaper.tags,
              collections: wallpaper.collections,
              at: fav.createdAt ?? now,
            ),
            WallhavenFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(
              TasteAction.favourite,
              wallpaper.core,
              tags: wallpaper.tags,
              at: now,
            ),
            PexelsFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(
              TasteAction.favourite,
              wallpaper.core,
              at: now,
            ),
            _ => null,
          },
      ];
      if (signals.isNotEmpty) {
        await _tasteSignals.recordAll(signals, expectedRevision: expectedRevision);
      }
      if (_tasteSignals.revision == expectedRevision && app_state.prismUser.id.trim() == userId) {
        await _tasteSignals.markSeeded();
      }
    } catch (error) {
      logger.w('[PersonalizedFeed] favourite taste seed failed: $error');
    } finally {
      if (_tasteSeedScope == userId && _tasteSeedRevision == expectedRevision) {
        _tasteSeedInFlight = null;
        _tasteSeedScope = null;
        _tasteSeedRevision = null;
      }
    }
  }

  Future<Map<String, dynamic>> _resolveUserDoc({required String userId}) async {
    final doc = await _firestoreClient.getById<Map<String, dynamic>>(
      FirebaseCollections.usersV2,
      userId,
      (data, _) => data,
      sourceTag: 'personalized.user_doc_by_id',
      cacheWindow: const Duration(minutes: 5),
    );
    if (doc != null) {
      return doc;
    }

    return <String, dynamic>{};
  }

  List<String> _resolveInterests(Map<String, dynamic> userDoc, List<PersonalizedInterest> catalog) {
    final remote = _toStringList(userDoc['interestCategories']);
    if (remote.isNotEmpty) {
      return remote;
    }

    final localRaw = _settingsLocal.get<String>(OnboardingV2Keys.selectedInterests, defaultValue: '');
    final local = localRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(growable: false);
    if (local.isNotEmpty) {
      return local;
    }

    return PersonalizedInterestsCatalog.defaultSelection(catalog);
  }

  static String _followingGraphKey(String scope) => 'personalized.following_graph.$scope';

  @override
  Future<void> invalidateFollowingCache({String? userId}) {
    late final Future<void> pending;
    pending = Future.wait(<Future<void>>[?_followingInvalidation, _invalidateFollowing(userId)]).whenComplete(() {
      if (identical(_followingInvalidation, pending)) _followingInvalidation = null;
    });
    return _followingInvalidation = pending;
  }

  Future<void> _invalidateFollowing(String? userId) async {
    final String scope = (userId ?? app_state.prismUser.id).trim().toLowerCase();
    final int revision = ++_followingGraphRevision;
    if (scope.isEmpty || _followingGraph?.owner == scope) _followingGraph = null;
    if (scope.isNotEmpty) {
      _oldFollowingGraphs[scope] = revision;
      _oldFollowingPages[scope] = revision;
      try {
        await _settingsLocal.delete(_followingGraphKey(scope));
        if (_oldFollowingGraphs[scope] == revision) _oldFollowingGraphs.remove(scope);
      } catch (error) {
        logger.w('[PersonalizedFeed] following graph cache invalidation failed: $error');
      }
      try {
        // The saved page is from the old follow list. It stays for offline use, and the next open loads a new one.
        final FeedSnapshot? saved = await _feedCacheLocal.read(source: 'following', scope: scope);
        if (saved != null) {
          await _feedCacheLocal.write(source: 'following', scope: scope, ttlHours: 0, payload: saved.payload);
        }
        if (_oldFollowingPages[scope] == revision) _oldFollowingPages.remove(scope);
      } catch (error) {
        logger.w('[PersonalizedFeed] saved Following page invalidation failed: $error');
      }
    }
  }

  ({List<String> uids, bool isFresh})? _readCachedFollowingGraph(String scope) {
    try {
      final String raw = _settingsLocal.get<String>(_followingGraphKey(scope), defaultValue: '');
      if (raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, dynamic> payload = toJsonMap(decoded);
      final Object? rawAtMs = payload['atMs'];
      if (rawAtMs is! int) return null;
      final DateTime cachedAt = DateTime.fromMillisecondsSinceEpoch(rawAtMs, isUtc: true);
      final List<String> uids = _toStringList(payload['uids']).toList()..sort();
      final bool isFresh = _now().toUtc().difference(cachedAt) < _followingGraphTtl;
      return (uids: uids, isFresh: isFresh);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedFollowingGraph(String scope, List<String> uids, {required int revision}) async {
    try {
      await _settingsLocal.set(
        _followingGraphKey(scope),
        jsonEncode(<String, Object?>{'atMs': _now().toUtc().millisecondsSinceEpoch, 'uids': uids}),
      );
      if (revision == _followingGraphRevision) _oldFollowingGraphs.remove(scope);
    } catch (error) {
      logger.w('[PersonalizedFeed] following graph cache write failed: $error');
    }
  }

  /// The UIDs that [userId] follows. Null when the server did not answer and no list is saved. An empty list is read
  /// again each time, because the starter follows of a new account arrive after the first load.
  Future<List<String>?> _loadFollowingUids(String userId, {bool forceRefresh = false}) async {
    final String scope = userId.trim().toLowerCase();
    if (scope.isEmpty) return const <String>[];
    if (!forceRefresh) {
      final graph = _followingGraph;
      if (graph != null &&
          graph.owner == scope &&
          graph.uids.isNotEmpty &&
          _now().difference(graph.at) < _followingGraphTtl) {
        return graph.uids;
      }
      final disk = _oldFollowingGraphs.containsKey(scope) ? null : _readCachedFollowingGraph(scope);
      if (disk != null && disk.isFresh && disk.uids.isNotEmpty) return disk.uids;
    }
    final int revision = _followingGraphRevision;
    try {
      final rows = await _firestoreClient.query<String>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.profileFollowing(userId),
          sourceTag: 'personalized.following_uids',
          // The answer is saved, so an incomplete SDK disk cache must not give it.
          cachePolicy: FirestoreCachePolicy.serverOnly,
        ),
        (_, docId) => docId,
      );
      final List<String> sorted = rows.toSet().toList()..sort();
      if (revision == _followingGraphRevision) {
        _followingGraph = (owner: scope, uids: sorted, at: _now());
        unawaited(_writeCachedFollowingGraph(scope, sorted, revision: revision));
      }
      return sorted;
    } catch (error) {
      logger.w('[PersonalizedFeed] following graph read failed: $error');
      return _readCachedFollowingGraph(scope)?.uids;
    }
  }

  Future<({List<FeedItemEntity> items, bool hasMore})> _fetchRecommendationCreatorItems({
    required List<String> following,
    required int page,
  }) async {
    if (following.isEmpty) {
      return (items: const <FeedItemEntity>[], hasMore: false);
    }

    final List<String> creators = following.toSet().toList(growable: false);
    final chunks = creators.slices(_whereInChunkSize).toList(growable: false);
    // Budget per 10 creators, as before whereIn(30) batching, so 11-30 follows keep the full candidate pool.
    final int perTenLimit = ((12 * page) / (creators.length / 10).ceil()).ceil().clamp(
      10,
      _recommendationCreatorChunkLimit,
    );
    int chunkLimit(List<String> chunk) => perTenLimit * (chunk.length / 10).ceil();

    final chunkedRows = await Future.wait(
      chunks.mapIndexed(
        (chunkIndex, chunk) => _firestoreClient.query<_WallRow>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'personalized.creator_chunk_${chunkIndex + 1}',
            filters: <FirestoreFilter>[
              const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
              FirestoreFilter(field: 'creatorUid', op: FirestoreFilterOp.whereIn, value: chunk),
            ],
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: chunkLimit(chunk),
            cachePolicy: FirestoreCachePolicy.memoryFirst,
          ),
          _toWallRow,
        ),
      ),
    );
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final allRows = chunkedRows.expand((rows) => rows).toList()
      ..sort((a, b) => (b.dto.createdAt ?? epoch).compareTo(a.dto.createdAt ?? epoch));
    return (
      items: _dedupeByCanonicalKey(allRows),
      hasMore:
          perTenLimit < _recommendationCreatorChunkLimit &&
          chunkedRows.mapIndexed((index, rows) => rows.length >= chunkLimit(chunks[index])).any((full) => full),
    );
  }

  List<String> _followingForOwner(String owner) =>
      (_followingLoadedFor == owner && owner != 'guest' ? _following : const <String>[]).toSet().toList()..sort();

  @override
  Future<PersonalizedFeedPage?> readCachedFollowing() async {
    final String owner = _cacheScope;
    if (owner == 'guest') return null;
    final int generation = _followingGeneration;
    final int loadSeq = _followingLoadSeq;
    await _followingInvalidation;
    final int graphRevision = _followingGraphRevision;
    final PersonalizedFeedPage? cached = await _readCachedFeedTab(source: 'following', scope: owner);
    if (cached == null || _cacheScope != owner || _followingGeneration != generation || _followingLoadSeq != loadSeq) {
      return null;
    }
    // Page two must rebuild from the saved first page, not from a previous screen's live cursors.
    _followingGeneration++;
    _followingLoadSeq++;
    _followingScope = null;
    _followingChunks = <_CreatorChunk>[];
    final bool isOld = graphRevision != _followingGraphRevision || _oldFollowingPages.containsKey(owner);
    return isOld
        ? PersonalizedFeedPage(items: cached.items, hasMore: cached.hasMore, isStale: true, fromCache: true)
        : cached;
  }

  @override
  Future<Result<PersonalizedFeedPage>> fetchFollowing({
    required int page,
    bool forceRefresh = false,
    bool allowSavedFallback = true,
  }) async {
    final String owner = _cacheScope;
    final int graphRevision = _followingGraphRevision;
    if (owner != 'guest' && (page == 1 || _followingLoadedFor != owner)) {
      final int loadSeq = ++_followingLoadSeq;
      final following = await _loadFollowingUids(app_state.prismUser.id.trim(), forceRefresh: forceRefresh);
      if (_cacheScope != owner || loadSeq != _followingLoadSeq) {
        return Result.error(const UnknownFailure('Feed request was invalidated by a session change'));
      }
      if (following == null) {
        const Failure failure = ServerFailure('Failed to fetch following feed: the follow list did not load');
        return page == 1 && allowSavedFallback ? _savedTabOr(failure, readCachedFollowing) : Result.error(failure);
      }
      _following = following;
      _followingLoadedFor = owner;
    }
    final List<String> following = _followingForOwner(owner);
    final String scope = '$owner:${following.join(',')}';
    final bool resetChunks = page == 1 || _followingScope != scope;
    if (resetChunks) {
      _followingGeneration++;
    }
    final int generation = _followingGeneration;
    bool isCurrent() =>
        generation == _followingGeneration &&
        _cacheScope == owner &&
        const ListEquality<String>().equals(_followingForOwner(owner), following);
    final chunks = resetChunks
        ? following.slices(_whereInChunkSize).map((emails) => _CreatorChunk(emails)).toList()
        : _followingChunks.map((chunk) => chunk.copy()).toList();
    try {
      final Future<BlockedCreators>? blockedFuture = chunks.isEmpty ? null : _userBlockRepository.loadBlockedCreators();
      blockedFuture?.ignore();
      final rows = <_WallRow>[];
      // Without the cursors of the pages before it, as after a saved first page, a later page starts at the first wall.
      final int rowTarget = resetChunks ? page * _followingPageSize : _followingPageSize;
      while (rows.length < rowTarget) {
        await Future.wait(
          chunks.mapIndexed((index, chunk) async {
            if (chunk.buffer.isNotEmpty || !chunk.hasMore) return;
            final batch = await _firestoreClient.query<_WallRow>(
              FirestoreQuerySpec(
                collection: FirebaseCollections.walls,
                sourceTag: 'personalized.creator_chunk_${index + 1}',
                filters: <FirestoreFilter>[
                  const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
                  FirestoreFilter(field: 'creatorUid', op: FirestoreFilterOp.whereIn, value: chunk.emails),
                ],
                orderBy: const <FirestoreOrderBy>[
                  FirestoreOrderBy(field: 'createdAt', descending: true),
                  FirestoreOrderBy(field: firestoreDocumentIdField, descending: true),
                ],
                startAfterDocId: chunk.cursor,
                limit: _followingPageSize,
                // Offline, an incomplete SDK disk cache would replace the saved page or end the list early.
                cachePolicy: FirestoreCachePolicy.serverOnly,
              ),
              _toWallRow,
            );
            chunk.buffer.addAll(batch);
            if (batch.isNotEmpty) chunk.cursor = batch.last.docId;
            chunk.hasMore = batch.length == _followingPageSize;
          }),
        );
        if (!isCurrent()) return Result.error(const UnknownFailure('Following request was invalidated'));
        final available = chunks.where((chunk) => chunk.buffer.isNotEmpty).toList();
        if (available.isEmpty) break;
        available.sort((a, b) {
          final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          final byDate = (b.buffer.first.dto.createdAt ?? epoch).compareTo(a.buffer.first.dto.createdAt ?? epoch);
          return byDate != 0 ? byDate : b.buffer.first.docId.compareTo(a.buffer.first.docId);
        });
        rows.add(available.first.buffer.removeAt(0));
      }
      final BlockedCreators blocked = rows.isEmpty
          ? KnownBlockedCreators(const <String>{})
          : await (blockedFuture ?? _userBlockRepository.loadBlockedCreators());
      if (!isCurrent()) return Result.error(const UnknownFailure('Following request was invalidated'));
      // Every Following row has a creator, so an unknown list would hide the page and still advance the cursors.
      if (blocked is UnknownBlockedCreators) {
        return Result.error(const ServerFailure('Failed to fetch following feed: blocked accounts did not load'));
      }
      _followingScope = scope;
      _followingChunks = chunks;
      final List<FeedItemEntity> items = _dedupeByCanonicalKey(rows);
      final List<FeedItemEntity> visibleItems = AiContentFilter.filterFeedItems(
        AnimeContentFilter.filterFeedItems(
          BlockedCreatorsFilter.filterFeedItems(items, blocked),
          showAnime: AnimeContentFilter.showsAnime(_settingsLocal),
        ),
        showAi: AiContentFilter.showsAi(_settingsLocal),
      );
      final bool hasMore = chunks.any((chunk) => chunk.buffer.isNotEmpty || chunk.hasMore);
      if (page == 1 && owner != 'guest' && blocked is KnownBlockedCreators) {
        unawaited(
          _writeCachedFeedTab(
            source: 'following',
            scope: owner,
            items: items.take(_cacheCap).toList(growable: false),
            hasMore: hasMore,
            ttlHours: graphRevision == _followingGraphRevision ? _cacheTtlHours : 0,
          ).then((bool saved) {
            if (saved && graphRevision == _followingGraphRevision) _oldFollowingPages.remove(owner);
          }),
        );
      }
      return Result.success(PersonalizedFeedPage(items: visibleItems, hasMore: hasMore));
    } catch (error, stackTrace) {
      logger.e('[PersonalizedFeed] following failed', error: error, stackTrace: stackTrace);
      final Failure failure = ServerFailure('Failed to fetch following feed: $error');
      return page == 1 && owner != 'guest' && allowSavedFallback && isCurrent()
          ? _savedTabOr(failure, readCachedFollowing)
          : Result.error(failure);
    }
  }

  @override
  TasteProfile currentTasteProfile() => TasteProfile.build(
    interests: _interests,
    following: _following,
    signals: _tasteSignals.read(),
    now: DateTime.now().toUtc(),
    rules: _rules,
  );

  @override
  Future<PersonalizedFeedPage?> readCachedPopular() => _readCachedFeedTab(source: 'popular', scope: 'global');

  @override
  Future<Result<PersonalizedFeedPage>> fetchPopular({bool forceRefresh = false, bool allowSavedFallback = true}) async {
    try {
      final Future<BlockedCreators> blockedFuture = _userBlockRepository.loadBlockedCreators();
      blockedFuture.ignore();
      List<String> ids = const <String>[];
      try {
        final Map<String, dynamic>? doc = await _firestoreClient.getById<Map<String, dynamic>>(
          _popularCollection,
          'current',
          (data, _) => data,
          sourceTag: 'popular.current',
          cacheWindow: forceRefresh ? null : const Duration(minutes: 5),
        );
        ids = _toStringList(doc?['wallIds']);
      } catch (error) {
        logger.w('[PersonalizedFeed] popular list unavailable: $error');
      }
      if (ids.isEmpty) {
        ids = await _firestoreClient.query<String>(
          const FirestoreQuerySpec(
            collection: _wallStatsCollection,
            sourceTag: 'popular.stats',
            orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'views', descending: true)],
            limit: _popularLimit,
            cachePolicy: FirestoreCachePolicy.serverOnly,
          ),
          (_, docId) => docId,
        );
      }
      ids = ids.map((id) => id.toUpperCase()).take(_popularLimit).toList(growable: false);
      final List<List<FeedItemEntity>> chunks = await Future.wait(
        ids
            .slices(_whereInChunkSize)
            .mapIndexed(
              (index, chunk) => _queryWalls(
                FirestoreQuerySpec(
                  collection: FirebaseCollections.walls,
                  sourceTag: 'popular.walls',
                  filters: <FirestoreFilter>[
                    const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
                    FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: chunk),
                  ],
                  limit: chunk.length,
                  // The answer is saved as fresh, so an incomplete SDK disk cache must not give it.
                  cachePolicy: FirestoreCachePolicy.serverOnly,
                ),
              ),
            ),
      );
      final Map<String, FeedItemEntity> byId = <String, FeedItemEntity>{
        for (final FeedItemEntity item in chunks.expand((chunk) => chunk)) item.id.toUpperCase(): item,
      };
      final BlockedCreators blocked = await blockedFuture;
      final List<FeedItemEntity> items = <FeedItemEntity>[for (final String id in ids) ?byId[id]];
      final List<FeedItemEntity> visible = BlockedCreatorsFilter.filterFeedItems(items, blocked);
      // Popular is one page with no block-list listener, so walls hidden now would not come back without a refresh.
      if (blocked is UnknownBlockedCreators && visible.length != items.length) {
        return Result.error(const ServerFailure('Failed to fetch popular feed: blocked accounts did not load'));
      }
      final List<FeedItemEntity> filtered = AiContentFilter.filterFeedItems(
        AnimeContentFilter.filterFeedItems(visible, showAnime: AnimeContentFilter.showsAnime(_settingsLocal)),
        showAi: AiContentFilter.showsAi(_settingsLocal),
      );
      if (blocked is KnownBlockedCreators) {
        unawaited(
          _writeCachedFeedTab(
            source: 'popular',
            scope: 'global',
            items: items.take(_popularLimit).toList(growable: false),
            hasMore: false,
            ttlHours: _popularCacheTtlHours,
          ),
        );
      }
      return Result.success(PersonalizedFeedPage(items: filtered, hasMore: false));
    } catch (error, stackTrace) {
      logger.e('[PersonalizedFeed] popular failed', error: error, stackTrace: stackTrace);
      final Failure failure = ServerFailure('Failed to fetch popular feed: $error');
      return allowSavedFallback ? _savedTabOr(failure, readCachedPopular) : Result.error(failure);
    }
  }

  /// The saved tab as a stale page, or [failure] when it has no walls to show.
  Future<Result<PersonalizedFeedPage>> _savedTabOr(
    Failure failure,
    Future<PersonalizedFeedPage?> Function() readCachedPage,
  ) async {
    final PersonalizedFeedPage? cached = await readCachedPage();
    return cached == null
        ? Result.error(failure)
        : Result.success(
            PersonalizedFeedPage(items: cached.items, hasMore: cached.hasMore, isStale: true, fromCache: true),
          );
  }

  Future<PersonalizedFeedPage?> _readCachedFeedTab({required String source, required String scope}) async {
    try {
      final FeedSnapshot? saved = await _feedCacheLocal.read(source: source, scope: scope);
      if (saved == null || saved.payload is! Map) return null;
      final Map<String, dynamic> payload = toJsonMap(saved.payload);
      final Object? rawItems = payload['items'];
      if (rawItems is! List) return null;
      final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
      final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
      final bool showAi = AiContentFilter.showsAi(_settingsLocal);
      final List<FeedItemEntity> allowed = rawItems
          .whereType<Map>()
          .map((entry) => decodeFeedItem(toJsonMap(entry)))
          .whereType<FeedItemEntity>()
          .where((item) => !AnimeContentFilter.hidesFeedItem(item, showAnime: showAnime))
          .where((item) => !AiContentFilter.hidesFeedItem(item, showAi: showAi))
          .toList(growable: false);
      final List<FeedItemEntity> items = BlockedCreatorsFilter.filterFeedItems(allowed, blocked);
      // An unknown block list hides every creator's walls. The rest is not the saved page, so load it again.
      if (items.isEmpty || (blocked is UnknownBlockedCreators && items.length != allowed.length)) return null;
      return PersonalizedFeedPage(
        items: items,
        hasMore: payload['hasMore'] == true,
        isStale: saved.isStale,
        fromCache: true,
      );
    } catch (error) {
      logger.w('[PersonalizedFeed] $source cache read failed: $error');
      return null;
    }
  }

  /// Saves [items] before the block, anime and AI filters. [_readCachedFeedTab] applies the filters of the reader.
  Future<bool> _writeCachedFeedTab({
    required String source,
    required String scope,
    required List<FeedItemEntity> items,
    required bool hasMore,
    required int ttlHours,
  }) async {
    try {
      await _feedCacheLocal.write(
        source: source,
        scope: scope,
        ttlHours: ttlHours,
        payload: <String, Object?>{'hasMore': hasMore, 'items': items.map(encodeFeedItem).toList(growable: false)},
      );
      return true;
    } catch (error) {
      logger.w('[PersonalizedFeed] $source cache write failed: $error');
      return false;
    }
  }

  /// Newest reviewed uploads, so rare new walls still surface. Fatigue sinks
  /// them once seen.
  Future<List<FeedItemEntity>> _fetchFreshItems() => _queryWalls(
    const FirestoreQuerySpec(
      collection: FirebaseCollections.walls,
      sourceTag: 'personalized.fresh',
      filters: <FirestoreFilter>[FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true)],
      orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
      limit: 16,
      cachePolicy: FirestoreCachePolicy.memoryFirst,
    ),
  );

  /// Walls from the taste's top categories, from a random point in each. Anime is left out when the user hides it.
  List<String> _tasteCategories(TasteProfile profile) {
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    return <String>{
      for (final String term in profile.topTerms(6))
        ?_wallCategories
            .where((c) => showAnime || c != 'Anime')
            .where((c) => term.contains(c.toLowerCase()) || c.toLowerCase().contains(term))
            .firstOrNull,
    }.toList()..shuffle(_random);
  }

  Future<List<FeedItemEntity>> _fetchTasteItems(List<String> categories) async {
    final List<List<FeedItemEntity>> slices = await Future.wait(
      categories
          .take(2)
          .map((category) => _randomWallSlice(sourceTag: 'personalized.taste', limit: 8, category: category)),
    );
    return slices.expand((slice) => slice).toList(growable: false);
  }

  /// A random window of the reviewed catalog: order by document id and start
  /// after a random id. Old walls get the same chance as new ones.
  Future<List<FeedItemEntity>> _randomWallSlice({
    required String sourceTag,
    required int limit,
    String? category,
  }) async {
    FirestoreQuerySpec spec(String? cursor, int take) => FirestoreQuerySpec(
      collection: FirebaseCollections.walls,
      sourceTag: sourceTag,
      filters: <FirestoreFilter>[
        const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
        if (category != null) FirestoreFilter(field: 'category', op: FirestoreFilterOp.isEqualTo, value: category),
      ],
      orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: firestoreDocumentIdField)],
      startAfterFieldValues: cursor == null ? null : <Object?>[cursor],
      limit: take,
    );

    final List<FeedItemEntity> first = await _queryWalls(spec(_randomDocId(), limit));
    if (first.isNotEmpty) {
      return first;
    }
    // Past the last id: wrap around to the start of the key space.
    return _queryWalls(spec(null, limit));
  }

  String _randomDocId() {
    const String alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
    return String.fromCharCodes(List<int>.generate(20, (_) => alphabet.codeUnitAt(_random.nextInt(alphabet.length))));
  }

  Future<List<FeedItemEntity>> _queryWalls(FirestoreQuerySpec spec) async {
    final List<PrismWallpaper> walls = await _firestoreClient.query<PrismWallpaper>(
      spec,
      (data, docId) => PrismWallDocDto.fromJson(data).toDomain(docId: docId),
    );
    return walls.map((wall) => PrismFeedItem(id: wall.id, wallpaper: wall)).toList(growable: false);
  }

  /// A few of the user's interests per page, each from a random start page,
  /// so external walls change between opens.
  Future<List<RankingCandidate>> _fetchExternal(
    WallpaperSource source, {
    required bool refresh,
    required int maxQueries,
    required void Function() onSuccess,
    required void Function(Object error) onFailure,
    List<PersonalizedInterest>? catalog,
    List<String>? interests,
  }) async {
    final List<PersonalizedInterest> activeCatalog = catalog ?? _catalog;
    final List<String> activeInterests = interests ?? _interests;
    final Set<String> picked = activeInterests.map((e) => e.toLowerCase()).toSet();
    List<PersonalizedInterest> entries = activeCatalog
        .where((e) => e.supports(source) && picked.contains(e.name.toLowerCase()))
        .toList();
    if (entries.isEmpty) {
      entries = activeCatalog.where((e) => e.supports(source)).toList();
    }
    entries.shuffle(_random);

    final CandidatePool pool = source == WallpaperSource.wallhaven ? CandidatePool.wallhaven : CandidatePool.pexels;
    int succeeded = 0;
    final List<List<RankingCandidate>> results = await Future.wait(
      entries.take(maxQueries).map((entry) async {
        try {
          final List<FeedItemEntity> items = await _fetchExternalPage(
            source,
            entry.query,
            refresh: refresh,
          ).timeout(_poolTimeout);
          succeeded++;
          return items
              .map((item) => RankingCandidate(item: item, pool: pool, extraTerms: <String>[entry.name]))
              .toList(growable: false);
        } catch (error) {
          logger.w('[PersonalizedFeed] ${source.name} "${entry.query}" failed: $error');
          onFailure(error);
          return const <RankingCandidate>[];
        }
      }),
    );
    if (succeeded > 0) {
      onSuccess();
    }
    return results.expand((e) => e).toList(growable: false);
  }

  Future<List<FeedItemEntity>> _fetchExternalPage(WallpaperSource source, String query, {required bool refresh}) async {
    Future<List<FeedItemEntity>> load(int startPage) async {
      if (source == WallpaperSource.wallhaven) {
        final result = await _wallhavenRepository.fetchFeed(
          categoryName: query,
          refresh: refresh,
          startPage: startPage,
          paginationKey: 'personalized:$query',
          categories: _settingsLocal.get<int>('WHcategories', defaultValue: 100),
          purity: _settingsLocal.get<int>('WHpurity', defaultValue: 100),
        );
        if (result.isFailure) {
          throw const _ProviderFeedFailed(WallpaperSource.wallhaven);
        }
        return (result.data ?? const <WallhavenWallpaper>[])
            .map((wall) => WallhavenFeedItem(id: wall.id, wallpaper: wall))
            .toList(growable: false);
      }
      final result = await _pexelsRepository.fetchFeed(
        categoryName: query,
        refresh: refresh,
        startPage: startPage,
        paginationKey: 'personalized:$query',
      );
      if (result.isFailure) {
        throw const _ProviderFeedFailed(WallpaperSource.pexels);
      }
      return (result.data ?? const <PexelsWallpaper>[])
          .map((wall) => PexelsFeedItem(id: wall.id, wallpaper: wall))
          .toList(growable: false);
    }

    final int startPage = refresh ? 1 + _random.nextInt(4) : 1;
    final List<FeedItemEntity> items = await load(startPage);
    if (items.isEmpty && refresh && startPage > 1) {
      // Small queries may have fewer pages than the random start.
      return load(1);
    }
    return items;
  }

  _WallRow _toWallRow(Map<String, dynamic> data, String docId) => (docId: docId, dto: PrismWallDocDto.fromJson(data));

  List<FeedItemEntity> _dedupeByCanonicalKey(List<_WallRow> rows) {
    final dedupe = <String, FeedItemEntity>{};
    for (final row in rows) {
      final wall = row.dto.toDomain(docId: row.docId);
      final item = PrismFeedItem(id: wall.id, wallpaper: wall);
      dedupe[item.canonicalKey] = item;
    }
    return dedupe.values.toList(growable: false);
  }

  List<FeedItemEntity> _mergeCachedAndNew(List<FeedItemEntity> cachedItems, List<FeedItemEntity> newItems) {
    final merged = <String, FeedItemEntity>{for (final item in cachedItems) item.canonicalKey: item};
    for (final item in newItems) {
      merged[item.canonicalKey] = item;
    }
    return merged.values.toList(growable: false);
  }

  static bool _isStale(DateTime cachedAt) =>
      DateTime.now().toUtc().difference(cachedAt) > const Duration(hours: _cacheTtlHours);

  Future<_CachedFeed?> _readCached({
    required String scope,
    required Future<BlockedCreators> Function() blocked,
    Future<FeedSnapshot?>? snapshot,
  }) async {
    final saved = await (snapshot ?? _feedCacheLocal.read(source: 'personalized', scope: scope));
    if (saved == null || saved.payload is! Map) {
      return null;
    }
    final Map<String, dynamic> payload = toJsonMap(saved.payload);
    final Object? rawItems = payload['items'];
    if (rawItems is! List) {
      return null;
    }
    final BlockedCreators blockedUids = await blocked();
    // A cache written under other content filters may hold Wallhaven items the user now excludes. Caches from
    // older builds may also hold anime Prism walls.
    final bool sameFilters = (payload['filters'] ?? '100.100') == _contentFilters();
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    final List<FeedItemEntity> items = rawItems
        .whereType<Map>()
        .map((entry) => decodeFeedItem(toJsonMap(entry)))
        .whereType<FeedItemEntity>()
        .where((item) => sameFilters || item is! WallhavenFeedItem)
        .where((item) => !AnimeContentFilter.hidesFeedItem(item, showAnime: showAnime))
        .where((item) => !AiContentFilter.hidesFeedItem(item, showAi: showAi))
        .toList(growable: false);
    final Map<String, int> recentShows = _impressions.recentShows(DateTime.now().toUtc());
    return (
      cachedAt: saved.cachedAtUtc,
      items: BlockedCreatorsFilter.filterFeedItems(items, blockedUids)
          .where((item) => (recentShows[item.canonicalKey] ?? 0) < FeedImpressionStore.hiddenShows)
          .toList(growable: false),
    );
  }

  /// The Wallhaven category and purity settings, as one string.
  String _contentFilters() {
    final int categories = _settingsLocal.get<int>('WHcategories', defaultValue: 100);
    final int purity = _settingsLocal.get<int>('WHpurity', defaultValue: 100);
    return '$categories.$purity';
  }

  Future<void> _writeCachedItems({required String scope, required List<FeedItemEntity> cachedItems}) async {
    try {
      await _feedCacheLocal.write(
        source: 'personalized',
        scope: scope,
        ttlHours: _cacheTtlHours,
        payload: <String, Object?>{
          'filters': _contentFilters(),
          'items': cachedItems.map(encodeFeedItem).toList(growable: false),
        },
      );
    } catch (error) {
      logger.w('[PersonalizedFeed] cache write failed: $error');
    }
  }
}

typedef _CachedFeed = ({DateTime cachedAt, List<FeedItemEntity> items});

typedef _WallRow = ({String docId, PrismWallDocDto dto});

class _PrimedPage {
  _PrimedPage({
    required this.key,
    required this.refreshKey,
    required this.at,
    required this.page,
    required this.generation,
  });

  String key;

  /// Set when a screen refresh starts or joins this page. Null for a prime that has not joined a refresh.
  String? refreshKey;
  final DateTime at;
  final Future<Result<PersonalizedFeedPage>> page;
  final int generation;
  bool claimed = false;
  bool completed = false;
  bool builtWithUnknownBlocks = false;
}

class _CreatorChunk {
  _CreatorChunk(this.emails);

  final List<String> emails;
  String? cursor;
  bool hasMore = true;
  final List<_WallRow> buffer = <_WallRow>[];

  _CreatorChunk copy() => _CreatorChunk(emails)
    ..cursor = cursor
    ..hasMore = hasMore
    ..buffer.addAll(buffer);
}

List<String> _toStringList(Object? value) {
  if (value is! List) {
    return const <String>[];
  }
  return value.map((e) => e?.toString().trim() ?? '').where((e) => e.isNotEmpty).toSet().toList(growable: false);
}

/// The Wallhaven and Pexels repositories log their own cause before they return a failed result.
class _ProviderFeedFailed implements Exception {
  const _ProviderFeedFailed(this.source);

  final WallpaperSource source;

  @override
  String toString() => '${source.name} feed request failed';
}

class _AllSourcesFailed implements Exception {
  const _AllSourcesFailed(this.failures);

  final List<Object> failures;

  /// The cached fallback covers a lost or slow connection. Any other cause is a bug to report.
  bool get isOffline => failures.every((error) => isNetworkNoise(error) || error is _ProviderFeedFailed);

  @override
  String toString() => failures.map((error) => '$error').toSet().join('; ');
}
