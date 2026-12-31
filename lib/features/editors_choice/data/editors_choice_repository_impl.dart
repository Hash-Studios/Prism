import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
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
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_metadata.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:injectable/injectable.dart';
import 'package:rxdart/rxdart.dart';

typedef EditorsChoiceCaller = Future<Object?> Function(String name, Map<String, Object?> data);

@LazySingleton(as: EditorsChoiceRepository)
class EditorsChoiceRepositoryImpl implements EditorsChoiceRepository {
  EditorsChoiceRepositoryImpl(
    this._firestoreClient,
    this._userBlockRepository,
    this._settingsLocal, {
    @ignoreParam EditorsChoiceCaller? caller,
    @ignoreParam DurableJsonStore? store,
    @ignoreParam DateTime Function()? now,
  }) : _call = caller ?? _callable,
       _store = store ?? DurableJsonStore('editors_choice_snapshots'),
       _now = now ?? DateTime.now;

  final FirestoreClient _firestoreClient;
  final UserBlockRepository _userBlockRepository;
  final SettingsLocalDataSource _settingsLocal;
  final EditorsChoiceCaller _call;
  final DurableJsonStore _store;
  final DateTime Function() _now;

  /// A pick can stop being listable after it was picked (a premium collection, a Drop), or the viewer can hide it.
  /// Reading twice the limit keeps those from emptying the row.
  static const int _overfetch = 2;
  static const Duration _memoryCacheTtl = Duration(minutes: 5);
  static const String _snapshotKey = 'picks';
  final StreamController<void> _pickChanges = StreamController<void>.broadcast();
  ({List<PrismWallpaper> rawPicks, int fetchedLimit, DateTime cachedAt})? _cachedPicks;

  int _pickGeneration = 0;
  final Map<(int, int), Future<List<PrismWallpaper>>> _pickQueries = <(int, int), Future<List<PrismWallpaper>>>{};

  @override
  Stream<void> watchPickChanges() => Rx.merge<void>(<Stream<void>>[
    _pickChanges.stream,
    _userBlockRepository.watchBlockedCreators().distinct().skip(1),
  ]);

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 30)))
              .call<Object?>(data))
          .data;

  Future<List<PrismWallpaper>?> readCachedPicks({required int limit}) async {
    final BlockedCreators blocked = _userBlockRepository.blockedCreators;
    if (blocked is! KnownBlockedCreators) return null;
    final ({List<PrismWallpaper> rawPicks, int fetchedLimit, DateTime cachedAt})? mem = _cachedPicks;
    if (mem != null) {
      return _visible(mem.rawPicks, blocked).take(limit).toList(growable: false);
    }
    final int generation = _pickGeneration;
    final List<PrismWallpaper>? disk = await _readDiskPicks();
    final BlockedCreators current = _userBlockRepository.blockedCreators;
    if (disk == null || current is! KnownBlockedCreators || generation != _pickGeneration) return null;
    return _visible(disk, current).take(limit).toList(growable: false);
  }

  @override
  Future<List<PrismWallpaper>> fetchPicks({required int limit}) async {
    final int generation = _pickGeneration;
    final ({List<PrismWallpaper> rawPicks, int fetchedLimit, DateTime cachedAt})? mem = _cachedPicks;
    if (mem != null && mem.fetchedLimit >= limit && _now().difference(mem.cachedAt) < _memoryCacheTtl) {
      final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
      return _visible(mem.rawPicks, blocked).take(limit).toList(growable: false);
    }
    try {
      final List<PrismWallpaper> picks = await _queryPicks(limit, generation);
      if (generation == _pickGeneration) {
        final ({List<PrismWallpaper> rawPicks, int fetchedLimit, DateTime cachedAt})? existing = _cachedPicks;
        if (existing == null ||
            limit >= existing.fetchedLimit ||
            _now().difference(existing.cachedAt) >= _memoryCacheTtl) {
          _cachedPicks = (rawPicks: picks, fetchedLimit: limit, cachedAt: _now());
          unawaited(_writeDiskPicks(picks));
        }
      }
      final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
      return _visible(picks, blocked).take(limit).toList(growable: false);
    } catch (error) {
      if (_isTransient(error)) {
        final List<PrismWallpaper>? disk = await _readDiskPicks();
        if (disk != null) {
          final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
          return _visible(disk, blocked).take(limit).toList(growable: false);
        }
      }
      rethrow;
    }
  }

  /// A reload while the same query runs, such as when the block list loads at app start, joins it.
  Future<List<PrismWallpaper>> _queryPicks(int limit, int generation) {
    final (int, int) key = (limit, generation);
    return _pickQueries[key] ??= _firestoreClient
        .query<PrismWallpaper?>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'editors_choice.picks',
            filters: const <FirestoreFilter>[
              FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
            ],
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'editorsChoiceAt', descending: true)],
            limit: limit * _overfetch,
            // Offline, an incomplete SDK disk cache would replace the saved picks.
            cachePolicy: FirestoreCachePolicy.serverOnly,
          ),
          (data, docId) => isFreeListableWallDoc(data) && data['editorsChoiceAt'] != null
              ? PrismWallDocDto.fromJson(data).toDomain(docId: docId)
              : null,
        )
        .then((picks) => picks.whereType<PrismWallpaper>().toList(growable: false))
        .whenComplete(() {
          _pickQueries.remove(key);
        });
  }

  @override
  Future<void> setPick({required String wallDocId, required bool picked}) async {
    try {
      await _call('setEditorsChoice', <String, Object?>{
        'wallId': wallDocId,
        'picked': picked,
        'requestId': newWallMetadataOperationId(),
      });
    } on cf.FirebaseFunctionsException catch (error) {
      if (error.code == 'failed-precondition') throw const EditorsChoiceNotEligible();
      rethrow;
    }
    _pickGeneration++;
    _cachedPicks = null;
    unawaited(_store.delete(_snapshotKey).catchError((Object _) {}));
    _firestoreClient.invalidateQueryCache();
    _pickChanges.add(null);
  }

  Future<List<PrismWallpaper>?> _readDiskPicks() async {
    try {
      final Object? raw = (await _store.read(_snapshotKey))?['walls'];
      if (raw is! List) return null;
      final List<PrismWallpaper> walls = <PrismWallpaper>[];
      for (final Object? entry in raw) {
        if (entry is! Map) continue;
        final FeedItemEntity? decoded = decodeFeedItem(toJsonMap(entry));
        if (decoded is PrismFeedItem) walls.add(decoded.wallpaper);
      }
      return walls;
    } on Object {
      return null;
    }
  }

  Future<void> _writeDiskPicks(List<PrismWallpaper> walls) async {
    try {
      await _store.write(_snapshotKey, <String, Object?>{
        'walls': walls
            .map((PrismWallpaper wall) => encodeFeedItem(PrismFeedItem(id: wall.id, wallpaper: wall)))
            .toList(growable: false),
      });
    } on Object {}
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
