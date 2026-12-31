import 'dart:async';
import 'dart:math';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/anime_content_filter.dart';
import 'package:Prism/core/wallpaper/free_wall_eligibility.dart';
import 'package:Prism/core/wallpaper/prism_preview.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/repositories/mood_repository.dart';
import 'package:Prism/features/personalized_feed/data/personalized_ranking_service.dart';
import 'package:Prism/features/personalized_feed/domain/entities/feed_mix.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:collection/collection.dart';
import 'package:injectable/injectable.dart';

const int _maxMoodWallIds = 60;

@LazySingleton(as: MoodRepository)
class MoodRepositoryImpl implements MoodRepository {
  MoodRepositoryImpl(
    this._firestoreClient,
    this._userBlockRepository,
    this._settingsLocal,
    this._feedRepository, {
    @ignoreParam Random? random,
    @ignoreParam DateTime Function()? now,
    @ignoreParam DurableJsonStore? store,
  }) : _random = random ?? Random(),
       _now = now ?? DateTime.now,
       _store = store ?? DurableJsonStore('moods_snapshots');

  final FirestoreClient _firestoreClient;
  final UserBlockRepository _userBlockRepository;
  final SettingsLocalDataSource _settingsLocal;
  final PersonalizedFeedRepository _feedRepository;
  final Random _random;
  final DateTime Function() _now;
  final DurableJsonStore _store;

  static const int _whereInLimit = 30;
  static const Duration _moodsCacheTtl = Duration(minutes: 5);
  static const Duration _wallsCacheTtl = Duration(minutes: 5);
  static const int _maxDiskCachedWalls = 240;
  static const String _moodsSnapshotKey = 'moods_list';
  static const String _wallsSnapshotKey = 'walls_by_id';

  List<MoodList>? _cachedMoods;
  DateTime? _cachedMoodsAt;
  final Map<String, ({PrismWallpaper wall, DateTime cachedAt})> _wallCache =
      <String, ({PrismWallpaper wall, DateTime cachedAt})>{};
  Map<String, PrismWallpaper>? _diskWallsCache;
  Future<void> _diskWallsTail = Future<void>.value();
  final Map<String, Future<List<PrismWallpaper?>>> _wallQueries = <String, Future<List<PrismWallpaper?>>>{};

  Future<List<MoodList>?> readCachedMoods() async {
    final List<MoodList>? mem = _cachedMoods;
    if (mem != null) return mem;
    return _readDiskMoods();
  }

  Future<List<PrismWallpaper>?> readCachedMoodWalls(List<String> ids, {bool keepOrder = false}) async {
    if (ids.isEmpty) return const <PrismWallpaper>[];
    if (_userBlockRepository.blockedCreators is! KnownBlockedCreators) return null;
    await _diskWallsTail;
    final Map<String, PrismWallpaper> disk = await _readDiskWalls();
    final BlockedCreators blocked = _userBlockRepository.blockedCreators;
    if (blocked is! KnownBlockedCreators) return null;
    final List<PrismWallpaper> resolved = <PrismWallpaper>[];
    for (final String id in ids) {
      final PrismWallpaper? wall = _wallCache[id]?.wall ?? disk[id];
      if (wall != null) resolved.add(wall);
    }
    if (resolved.isEmpty) return null;
    return _rankOrKeep(resolved, blocked, keepOrder: keepOrder);
  }

  @override
  Future<List<MoodList>> fetchMoods() async {
    final List<MoodList>? cached = _cachedMoods;
    final DateTime? cachedAt = _cachedMoodsAt;
    if (cached != null && cachedAt != null && _now().difference(cachedAt) < _moodsCacheTtl) {
      return cached;
    }
    try {
      final Map<String, Object?>? doc = await _firestoreClient.getById<Map<String, Object?>>(
        FirebaseCollections.moods,
        'current',
        (data, _) => data,
        sourceTag: 'moods.current',
      );
      final Object? rawMoods = doc?['moods'];
      if (rawMoods is! List) {
        _cachedMoods = const <MoodList>[];
        _cachedMoodsAt = _now();
        unawaited(_writeDiskMoods(const <MoodList>[]));
        return const <MoodList>[];
      }
      final List<MoodList> moods = _parseMoodLists(rawMoods);
      final List<MoodList> frozen = List<MoodList>.unmodifiable(moods);
      _cachedMoods = frozen;
      _cachedMoodsAt = _now();
      unawaited(_writeDiskMoods(frozen));
      return frozen;
    } catch (error) {
      if (_isTransient(error)) {
        final List<MoodList>? disk = await _readDiskMoods();
        if (disk != null) return disk;
      }
      rethrow;
    }
  }

  @override
  Stream<void> watchVisibilityChanges() {
    return Stream<void>.multi((controller) {
      BlockedCreators blocked = _userBlockRepository.blockedCreators;
      bool showAi = AiContentFilter.showsAi(_settingsLocal);
      bool showAnime = AnimeContentFilter.showsAnime(_settingsLocal);
      final StreamSubscription<BlockedCreators> subscription = _userBlockRepository.watchBlockedCreators().listen(
        (next) {
          if (next == blocked) return;
          blocked = next;
          controller.add(null);
        },
        onError: controller.addError,
        onDone: controller.close,
      );
      void onSettingsChanged() {
        final bool nextShowAi = AiContentFilter.showsAi(_settingsLocal);
        final bool nextShowAnime = AnimeContentFilter.showsAnime(_settingsLocal);
        if (nextShowAi == showAi && nextShowAnime == showAnime) return;
        showAi = nextShowAi;
        showAnime = nextShowAnime;
        controller.add(null);
      }

      personalizedFeedSettingsRevision.addListener(onSettingsChanged);
      controller
        ..onPause = subscription.pause
        ..onResume = subscription.resume
        ..onCancel = () async {
          personalizedFeedSettingsRevision.removeListener(onSettingsChanged);
          await subscription.cancel();
        };
    }, isBroadcast: true);
  }

  @override
  Future<List<PrismWallpaper>> fetchMoodWalls(List<String> ids, {bool keepOrder = false}) async {
    if (ids.isEmpty) return const <PrismWallpaper>[];
    final blockedFuture = _userBlockRepository.loadBlockedCreators();
    blockedFuture.ignore();
    final List<PrismWallpaper> walls = await _loadWalls(ids);
    await blockedFuture;
    return _rankOrKeep(walls, _userBlockRepository.blockedCreators, keepOrder: keepOrder);
  }

  List<PrismWallpaper> _rankOrKeep(List<PrismWallpaper> walls, BlockedCreators blocked, {required bool keepOrder}) {
    if (keepOrder) return _visible(walls, blocked);
    final List<RankingCandidate> candidates = <RankingCandidate>[
      for (final PrismWallpaper wall in _visible(walls, blocked))
        RankingCandidate(
          item: PrismFeedItem(id: wall.id, wallpaper: wall),
          pool: CandidatePool.taste,
        ),
    ];
    final PersonalizedRankingResult ranked = const PersonalizedRankingService().rank(
      candidates: candidates,
      profile: _feedRepository.currentTasteProfile(),
      recentShows: const <String, int>{},
      excludedKeys: const <String>{},
      mix: FeedMix.familiar,
      random: _random,
      now: _now(),
      limit: candidates.length,
    );
    return ranked.items.whereType<PrismFeedItem>().map((item) => item.wallpaper).toList(growable: false);
  }

  /// Loads the walls by id in batches of 30, serving fresh in-memory entries and falling back to disk offline.
  Future<List<PrismWallpaper>> _loadWalls(List<String> ids) async {
    final DateTime now = _now();
    final Map<String, PrismWallpaper> byId = <String, PrismWallpaper>{};
    final List<String> missing = <String>[];
    final Set<String> seen = <String>{};
    for (final String id in ids) {
      if (!seen.add(id)) continue;
      final ({PrismWallpaper wall, DateTime cachedAt})? cached = _wallCache[id];
      if (cached != null && now.difference(cached.cachedAt) < _wallsCacheTtl) {
        byId[id] = cached.wall;
      } else {
        missing.add(id);
      }
    }
    if (missing.isNotEmpty) {
      try {
        final List<List<PrismWallpaper?>> batches = await Future.wait(missing.slices(_whereInLimit).map(_queryWalls));
        final DateTime stamp = _now();
        final List<PrismWallpaper> fetched = <PrismWallpaper>[];
        for (final PrismWallpaper? wall in batches.expand((batch) => batch)) {
          if (wall != null) {
            byId[wall.id] = wall;
            _wallCache[wall.id] = (wall: wall, cachedAt: stamp);
            fetched.add(wall);
          }
        }
        final Set<String> excluded = missing.where((id) => !byId.containsKey(id)).toSet();
        for (final String id in excluded) {
          _wallCache.remove(id);
        }
        _diskWallsTail = _diskWallsTail.then((_) => _mergeDiskWalls(fetched, excluded));
      } catch (error) {
        if (_isTransient(error)) {
          await _diskWallsTail;
          final Map<String, PrismWallpaper> disk = await _readDiskWalls();
          bool hadAny = byId.isNotEmpty;
          for (final String id in missing) {
            final PrismWallpaper? wall = disk[id];
            if (wall != null) {
              byId[id] = wall;
              hadAny = true;
            }
          }
          if (hadAny) {
            return <PrismWallpaper>[for (final String id in ids) ?byId[id]];
          }
        }
        rethrow;
      }
    }
    return <PrismWallpaper>[for (final String id in ids) ?byId[id]];
  }

  /// A reload while the same query runs, such as when the block list loads at app start, joins it.
  Future<List<PrismWallpaper?>> _queryWalls(List<String> batch) {
    final String key = batch.join('|');
    return _wallQueries[key] ??= _firestoreClient
        .query<PrismWallpaper?>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'moods.walls',
            filters: <FirestoreFilter>[
              const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
              FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: batch),
            ],
            limit: _whereInLimit,
            // Offline, an incomplete SDK disk cache would make saved walls look removed.
            cachePolicy: FirestoreCachePolicy.serverOnly,
          ),
          (data, docId) => isFreeListableWallDoc(data) ? PrismWallDocDto.fromJson(data).toDomain(docId: docId) : null,
        )
        .whenComplete(() {
          _wallQueries.remove(key);
        });
  }

  List<MoodList> _parseMoodLists(List<Object?> rawMoods) {
    final List<MoodList> moods = <MoodList>[];
    for (final Object? entry in rawMoods) {
      if (entry is! Map) continue;
      final WallMood? mood = WallMood.parse(entry['id']);
      if (mood == null) continue;
      final List<String> ids = _moodWallIds(entry['wallIds']);
      if (ids.isEmpty || moods.any((list) => list.mood == mood)) continue;
      moods.add(MoodList(mood: mood, wallIds: ids));
    }
    return moods;
  }

  Future<List<MoodList>?> _readDiskMoods() async {
    try {
      final Object? raw = (await _store.read(_moodsSnapshotKey))?['moods'];
      if (raw is! List) return null;
      return List<MoodList>.unmodifiable(_parseMoodLists(raw));
    } on Object {
      return null;
    }
  }

  Future<void> _writeDiskMoods(List<MoodList> moods) async {
    try {
      await _store.write(_moodsSnapshotKey, <String, Object?>{
        'moods': moods.map((MoodList list) => <String, Object?>{'id': list.mood.id, 'wallIds': list.wallIds}).toList(),
      });
    } on Object {}
  }

  Future<Map<String, PrismWallpaper>> _readDiskWalls() async {
    final Map<String, PrismWallpaper>? loaded = _diskWallsCache;
    if (loaded != null) return loaded;
    try {
      final Object? raw = (await _store.read(_wallsSnapshotKey))?['walls'];
      if (raw is! List) return const <String, PrismWallpaper>{};
      final Map<String, PrismWallpaper> walls = <String, PrismWallpaper>{};
      for (final Object? entry in raw) {
        if (entry is! Map) continue;
        final PrismWallpaper? wall = _decodeWall(Map<String, Object?>.from(entry));
        if (wall != null) walls[wall.id] = wall;
      }
      return _diskWallsCache ??= walls;
    } on Object {
      return const <String, PrismWallpaper>{};
    }
  }

  Future<void> _mergeDiskWalls(List<PrismWallpaper> incoming, Set<String> excluded) async {
    try {
      final Map<String, PrismWallpaper> saved = await _readDiskWalls();
      if (incoming.isEmpty && !excluded.any(saved.containsKey)) return;
      final Map<String, PrismWallpaper> merged = Map<String, PrismWallpaper>.of(saved)
        ..removeWhere((id, _) => excluded.contains(id));
      for (final PrismWallpaper wall in incoming) {
        merged.remove(wall.id);
        merged[wall.id] = wall;
      }
      while (merged.length > _maxDiskCachedWalls) {
        merged.remove(merged.keys.first);
      }
      _diskWallsCache = merged;
      await _store.write(_wallsSnapshotKey, <String, Object?>{
        'walls': merged.values.map(_encodeWall).toList(growable: false),
      });
    } on Object {}
  }

  static Map<String, Object?> _encodeWall(PrismWallpaper wall) => <String, Object?>{
    'item': encodeFeedItem(PrismFeedItem(id: wall.id, wallpaper: wall)),
    if (wall.colors != null) 'colors': wall.colors,
  };

  static PrismWallpaper? _decodeWall(Map<String, Object?> map) {
    final Object? rawItem = map['item'];
    if (rawItem is! Map) return null;
    final FeedItemEntity? decoded = decodeFeedItem(toJsonMap(rawItem));
    if (decoded is! PrismFeedItem) return null;
    final Object? rawColors = map['colors'];
    if (rawColors is! List) return decoded.wallpaper;
    final PrismWallpaper base = decoded.wallpaper;
    return PrismWallpaper(
      core: base.core,
      title: base.title,
      description: base.description,
      collections: base.collections,
      review: base.review,
      tags: base.tags,
      colors: rawColors.whereType<String>().toList(growable: false),
      aiMetadata: base.aiMetadata,
      isAiGenerated: base.isAiGenerated,
      aiModel: base.aiModel,
      isStreakExclusive: base.isStreakExclusive,
      requiredStreakDays: base.requiredStreakDays,
      streakShopCoinCost: base.streakShopCoinCost,
      firestoreDocumentId: base.firestoreDocumentId,
      boostedUntil: base.boostedUntil,
      depthTier: base.depthTier,
      spatial: base.spatial,
      live: base.live,
      desktop: base.desktop,
      aiSource: base.aiSource,
      remixOf: base.remixOf,
      remixCount: base.remixCount,
      variantGroupId: base.variantGroupId,
      variantIndex: base.variantIndex,
      editorsChoiceAt: base.editorsChoiceAt,
      byStudio: base.byStudio,
      creatorPrice: base.creatorPrice,
    );
  }

  static bool _isTransient(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'internal',
        'resource-exhausted',
      }.contains(mapFirestoreError(error).code);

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
}

/// Trims the ids and drops empty ones and repeats, keeping the stored order.
List<String> _moodWallIds(Object? value) {
  if (value is! List) return const <String>[];
  final Set<String> ids = <String>{};
  for (final Object? id in value) {
    if (id is! String) continue;
    final String trimmed = id.trim();
    if (trimmed.isNotEmpty) ids.add(trimmed);
    if (ids.length == _maxMoodWallIds) break;
  }
  return ids.toList(growable: false);
}
