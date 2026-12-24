import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/anime_content_filter.dart';
import 'package:Prism/core/wallpaper/prism_preview.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/trending/domain/repositories/trending_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: TrendingRepository)
class TrendingRepositoryImpl implements TrendingRepository {
  TrendingRepositoryImpl(
    this._firestoreClient,
    this._feedCacheLocal,
    this._userBlockRepository,
    this._settingsLocal, {
    @ignoreParam Future<bool> Function()? initializationReady,
  }) : _initializationReady = initializationReady ?? _firebaseReady;

  final FirestoreClient _firestoreClient;
  final FeedCacheLocalDataSource _feedCacheLocal;
  final UserBlockRepository _userBlockRepository;
  final SettingsLocalDataSource _settingsLocal;
  final Future<bool> Function() _initializationReady;

  static Future<bool> _firebaseReady() {
    try {
      return FirebaseInit.readyFuture;
    } catch (_) {
      return Future<bool>.value(false);
    }
  }

  static const int _whereInLimit = 30;
  static const int _cacheTtlHours = 3;
  static const String _cacheSource = 'trending';
  static const String _cacheScope = 'week';
  static const String trendingLoadFailureMessage =
      "Couldn't load trending wallpapers. Check your connection and try again.";

  @override
  Future<TrendingFetch> fetch({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final List<PrismWallpaper>? fresh = await _readCached(onlyIfFresh: true);
      if (fresh != null) return TrendingFetch.success(fresh, fromCache: true, isStale: false);
    }
    final Future<bool> initialization = _initializationReady().catchError((Object _) => false);
    final Future<BlockedCreators> blockedFuture = _userBlockRepository.loadBlockedCreators();
    blockedFuture.ignore();
    try {
      final Map<String, dynamic>? doc = await _firestoreClient.getById<Map<String, dynamic>>(
        'trending',
        'current',
        (data, _) => data,
        sourceTag: 'trending.week.ids',
      );
      final List<String> ids = _wallIds(doc?['wallIds']);
      final List<PrismWallpaper> walls = await _loadWalls(ids);
      final BlockedCreators blocked = await blockedFuture;
      final List<PrismWallpaper> visible = _visible(walls, blocked);
      await _writeCache(walls);
      return TrendingFetch.success(visible);
    } catch (error, stackTrace) {
      final bool beforeInitialization =
          error is FirestoreNotReadyError || (error is FirestoreError && error.code == 'no-app');
      final Future<bool>? retry = beforeInitialization ? initialization : null;
      final List<PrismWallpaper>? cached = await _readCached();
      if (cached != null) {
        logger.w('[TrendingRepository] fetch failed; returning the saved list', error: error, stackTrace: stackTrace);
        return TrendingFetch.success(cached, retryAfterInitialization: retry, fromCache: true, isStale: true);
      }
      logger.e('[TrendingRepository] fetch failed', error: error, stackTrace: stackTrace);
      return TrendingFetch.error(const ServerFailure(trendingLoadFailureMessage), retryAfterInitialization: retry);
    }
  }

  /// Loads the walls by id in batches of 30 and puts them back in the order of [ids].
  Future<List<PrismWallpaper>> _loadWalls(List<String> ids) async {
    final List<List<PrismWallpaper>> batches = await Future.wait(
      ids.slices(_whereInLimit).map((batch) {
        return _firestoreClient.query<PrismWallpaper>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'trending.week.walls',
            filters: <FirestoreFilter>[
              const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
              FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: batch),
            ],
            limit: _whereInLimit,
            cachePolicy: FirestoreCachePolicy.memoryFirst,
          ),
          (data, docId) => PrismWallDocDto.fromJson(data).toDomain(docId: docId),
        );
      }),
    );
    final Map<String, PrismWallpaper> byId = <String, PrismWallpaper>{
      for (final PrismWallpaper wall in batches.expand((batch) => batch)) wall.id.toUpperCase(): wall,
    };
    return <PrismWallpaper>[for (final String id in ids) ?byId[id]];
  }

  List<PrismWallpaper> _visible(List<PrismWallpaper> walls, BlockedCreators blocked) {
    final bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
    final bool showAi = AiContentFilter.showsAi(_settingsLocal);
    return walls
        .where(
          (wall) =>
              hasPrismPreview(wall) &&
              !BlockedCreatorsFilter.hidesCreatorUid(wall.core.authorUid, blocked) &&
              (showAnime || !AnimeContentFilter.isAnime(wall)) &&
              (showAi || !AiContentFilter.isAi(wall)),
        )
        .toList(growable: false);
  }

  Future<void> _writeCache(List<PrismWallpaper> walls) async {
    try {
      await _feedCacheLocal.write(
        source: _cacheSource,
        scope: _cacheScope,
        ttlHours: _cacheTtlHours,
        payload: <String, Object?>{
          'items': walls
              .map((wall) => encodeFeedItem(PrismFeedItem(id: wall.id, wallpaper: wall)))
              .toList(growable: false),
        },
      );
    } catch (error) {
      logger.w('[TrendingRepository] cache write failed: $error');
    }
  }

  @override
  Future<List<PrismWallpaper>> readCached() async => await _readCached() ?? const <PrismWallpaper>[];

  Future<List<PrismWallpaper>?> _readCached({bool onlyIfFresh = false}) async {
    try {
      final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: _cacheSource, scope: _cacheScope);
      if (snapshot == null) return null;
      if (onlyIfFresh && snapshot.isStale) return null;
      final Object? rawItems = toJsonMap(snapshot.payload)['items'];
      if (rawItems is! List) return null;
      final List<PrismWallpaper> walls = rawItems
          .whereType<Map>()
          .map((entry) => decodeFeedItem(toJsonMap(entry)))
          .whereType<PrismFeedItem>()
          .map((item) => item.wallpaper)
          .toList(growable: false);
      final blocked = await _userBlockRepository.loadBlockedCreators();
      return _visible(walls, blocked);
    } catch (error) {
      logger.w('[TrendingRepository] cache read failed: $error');
      return null;
    }
  }
}

List<String> _wallIds(Object? value) {
  if (value is! List) return const <String>[];
  return value
      .map((id) => id?.toString().trim().toUpperCase() ?? '')
      .where((id) => id.isNotEmpty)
      .toSet()
      .toList(growable: false);
}
