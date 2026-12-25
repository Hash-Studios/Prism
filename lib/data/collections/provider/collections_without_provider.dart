import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/data/offline/offline_snapshot_codec.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';

const int _pageSize = 24;
const int _collectionsIndexLimit = 100;
const Duration _offlineQueryTimeout = Duration(seconds: 2);

List<Map<String, dynamic>> collections = <Map<String, dynamic>>[];
List<Map<String, dynamic>> anyCollectionWalls = <Map<String, dynamic>>[];
bool collectionHasMore = true;
String? _lastCollectionCursorDocId;
String? _currentCollectionName;
int _indexGeneration = 0;
int _savedIndexGeneration = 0;
int _collectionGeneration = 0;
int? _activeCollectionLoadGeneration;

/// The newest load that saved each collection. The late answer of an older one must not save over it.
final Map<String, int> _savedLoadByCollection = <String, int>{};

/// The load that saves each collection now. It counts as saved until its write fails.
final Map<String, int> _savingLoadByCollection = <String, int>{};
bool _hasCollectionSnapshot = false;
FeedCacheLocalDataSource? _fallbackCache;

FeedCacheLocalDataSource get _feedCacheLocal => getIt.isRegistered<FeedCacheLocalDataSource>()
    ? getIt<FeedCacheLocalDataSource>()
    : _fallbackCache ??= FeedCacheLocalDataSource();

Future<void> getCollections({bool forceRefresh = false}) async {
  final int generation = ++_indexGeneration;
  final ({List<Map<String, dynamic>> items, bool isFresh})? cached = await _readCollectionIndex();
  if (generation != _indexGeneration) return;
  if (cached != null) collections = cached.items;
  if (!forceRefresh && cached != null && cached.isFresh) return;
  final bool hasSnapshot = cached != null || collections.isNotEmpty;
  try {
    final Future<List<Map<String, dynamic>>> request = firestoreClient.query<Map<String, dynamic>>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.collections,
        sourceTag: 'collections.getCollections',
        orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'lastEditTime', descending: true)],
        limit: _collectionsIndexLimit,
        cachePolicy: forceRefresh ? FirestoreCachePolicy.networkOnly : FirestoreCachePolicy.memoryFirst,
        dedupeWindowMs: forceRefresh ? 0 : 30000,
      ),
      (data, _) => data,
    );
    final List<Map<String, dynamic>> fresh = hasSnapshot
        ? await request.timeout(
            _offlineQueryTimeout,
            onTimeout: () {
              // The late answer is saved for the next open, so a slow network does not keep the old list for good.
              request.then((late) => _saveCollectionIndex(generation, late)).ignore();
              throw TimeoutException('collections');
            },
          )
        : await request;
    try {
      await _saveCollectionIndex(generation, fresh);
    } catch (_) {}
  } catch (_) {
    if (generation != _indexGeneration) return;
    if (!hasSnapshot) rethrow;
  }
}

Future<void> getCollectionWithName(String name) {
  final int generation = ++_collectionGeneration;
  _currentCollectionName = name;
  return _runCollectionLoad(generation, () async {
    final CachedCollectionWalls? cached = await _readCollectionWalls(name);
    if (generation != _collectionGeneration) return;
    final List<Map<String, dynamic>> items = cached == null
        ? <Map<String, dynamic>>[]
        : (await _filterBlockedWalls(cached.items)).walls;
    if (generation != _collectionGeneration) return;
    _hasCollectionSnapshot = cached != null;
    anyCollectionWalls = items;
    _lastCollectionCursorDocId = cached?.lastDocId;
    collectionHasMore = cached?.hasMore ?? true;
    await _loadCollectionPage(
      name: name,
      generation: generation,
      sourceTag: 'collections.getCollectionWithName',
      replace: true,
    );
  });
}

/// Reloads the open collection. The walls on screen stay if the reload fails.
Future<void> refreshCollectionWithName() async {
  final String? name = _currentCollectionName;
  if (name == null) return;
  final int generation = ++_collectionGeneration;
  await _runCollectionLoad(
    generation,
    () => _loadCollectionPage(
      name: name,
      generation: generation,
      sourceTag: 'collections.refreshCollectionWithName',
      replace: true,
    ),
  );
}

Future<void> seeMoreCollectionWithName() async {
  if (_activeCollectionLoadGeneration != null) return;
  final String? name = _currentCollectionName;
  if (name == null) return;
  final String? cursor = _lastCollectionCursorDocId;
  if (!collectionHasMore || cursor == null || cursor.isEmpty) {
    collectionHasMore = false;
    return;
  }
  final int generation = _collectionGeneration;
  await _runCollectionLoad(
    generation,
    () => _loadCollectionPage(
      name: name,
      generation: generation,
      sourceTag: 'collections.seeMoreCollectionWithName',
      startAfterDocId: cursor,
    ),
  );
}

Future<void> _runCollectionLoad(int generation, Future<void> Function() load) async {
  _activeCollectionLoadGeneration = generation;
  try {
    await load();
  } finally {
    if (_activeCollectionLoadGeneration == generation) _activeCollectionLoadGeneration = null;
  }
}

Future<void> _loadCollectionPage({
  required String name,
  required int generation,
  required String sourceTag,
  String? startAfterDocId,
  bool replace = false,
}) async {
  final List<Map<String, dynamic>> previousItems = List<Map<String, dynamic>>.of(anyCollectionWalls);
  final bool hasSnapshot = _hasCollectionSnapshot || previousItems.isNotEmpty;
  final Future<List<({String docId, Map<String, dynamic> data})>> request = firestoreClient
      .query<({String docId, Map<String, dynamic> data})>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.walls,
          sourceTag: sourceTag,
          filters: <FirestoreFilter>[
            const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
            FirestoreFilter(field: 'collections', op: FirestoreFilterOp.arrayContains, value: name),
          ],
          orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
          startAfterDocId: startAfterDocId,
          limit: _pageSize,
          dedupeWindowMs: 1000,
        ),
        (data, docId) => (docId: docId, data: data),
      );
  late final List<({String docId, Map<String, dynamic> data})> rows;
  try {
    rows = hasSnapshot ? await request.timeout(_offlineQueryTimeout) : await request;
  } on TimeoutException {
    // The late answer is saved for the next open, so a slow network does not keep the old walls for good.
    if (replace) request.then((late) => _saveLateCollectionPage(name, generation, late)).ignore();
    if (generation != _collectionGeneration || replace) return;
    rethrow;
  } catch (_) {
    if (generation != _collectionGeneration || (hasSnapshot && replace)) return;
    rethrow;
  }
  if (generation != _collectionGeneration) return;
  final filteredPage = await _filterBlockedWalls(rows.map((row) => row.data).toList(growable: false));
  if (generation != _collectionGeneration) return;
  final List<Map<String, dynamic>> pageItems = filteredPage.walls;
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[if (!replace) ...previousItems, ...pageItems];
  final String? lastDocId = rows.isNotEmpty ? rows.last.docId : (replace ? null : startAfterDocId);
  final bool hasMore = rows.length == _pageSize;
  anyCollectionWalls = items;
  _lastCollectionCursorDocId = lastDocId;
  collectionHasMore = hasMore;
  _hasCollectionSnapshot = true;
  try {
    await _writeCollectionWalls(
      name,
      generation: generation,
      blocked: filteredPage.blocked,
      items: items,
      lastDocId: lastDocId,
      hasMore: hasMore,
      preserveLastItemsCount: pageItems.length,
    );
  } catch (_) {}
}

Future<void> _saveLateCollectionPage(
  String name,
  int generation,
  List<({String docId, Map<String, dynamic> data})> rows,
) async {
  final page = await _filterBlockedWalls(rows.map((row) => row.data).toList(growable: false));
  // Another collection may be open by now, and a newer load may have failed. Only newer saved walls make this one old.
  // A next page has the generation of its first page, so an equal generation is newer too.
  if (math.max(_savedLoadByCollection[name] ?? 0, _savingLoadByCollection[name] ?? 0) >= generation) return;
  await _writeCollectionWalls(
    name,
    generation: generation,
    blocked: page.blocked,
    items: page.walls,
    lastDocId: rows.isEmpty ? null : rows.last.docId,
    hasMore: rows.length == _pageSize,
    preserveLastItemsCount: page.walls.length,
  );
}

Future<({List<Map<String, dynamic>> items, bool isFresh})?> _readCollectionIndex() async {
  try {
    final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: 'collections', scope: 'index');
    if (snapshot == null) return null;
    return (items: OfflineSnapshotCodec.decodeCollectionIndex(snapshot), isFresh: !snapshot.isStale);
  } catch (_) {
    return null;
  }
}

Future<void> _saveCollectionIndex(int generation, List<Map<String, dynamic>> items) async {
  if (generation < _savedIndexGeneration) return;
  _savedIndexGeneration = generation;
  collections = items;
  await _feedCacheLocal.write(
    source: 'collections',
    scope: 'index',
    ttlHours: 24,
    payload: toJsonMap(OfflineSnapshotCodec.encodeCollectionIndex(items)),
  );
}

Future<CachedCollectionWalls?> _readCollectionWalls(String name) async {
  try {
    final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: 'collections', scope: 'walls.$name');
    return OfflineSnapshotCodec.decodeCollectionWalls(snapshot);
  } catch (_) {
    return null;
  }
}

Future<({List<Map<String, dynamic>> walls, BlockedCreators blocked})> _filterBlockedWalls(
  List<Map<String, dynamic>> walls,
) async {
  final UserBlockRepository? repository = getIt.isRegistered<UserBlockRepository>()
      ? getIt<UserBlockRepository>()
      : null;
  final BlockedCreators blocked = repository != null
      ? await repository.loadBlockedCreators()
      : const UnknownBlockedCreators();
  return (
    walls: walls
        .where((wall) => !BlockedCreatorsFilter.hidesCreatorUid(wall['creatorUid']?.toString(), blocked))
        .toList(growable: false),
    blocked: blocked,
  );
}

/// Saves nothing when the block list is unknown or changed after [items] were filtered with [blocked].
Future<void> _writeCollectionWalls(
  String name, {
  required int generation,
  required BlockedCreators blocked,
  required List<Map<String, dynamic>> items,
  required String? lastDocId,
  required bool hasMore,
  required int preserveLastItemsCount,
}) async {
  final UserBlockRepository? blocks = getIt.isRegistered<UserBlockRepository>() ? getIt<UserBlockRepository>() : null;
  if (blocked is! KnownBlockedCreators || blocks?.blockedCreators != blocked) return;
  _savingLoadByCollection[name] = generation;
  final Map<String, Map<String, dynamic>> unique = <String, Map<String, dynamic>>{
    for (final Map<String, dynamic> wall in items)
      (wall['id']?.toString().trim().isNotEmpty == true ? wall['id'].toString() : wall['wallpaper_url'].toString()):
          wall,
  };
  try {
    await _feedCacheLocal.write(
      source: 'collections',
      scope: 'walls.$name',
      ttlHours: 24,
      payload: toJsonMap(
        OfflineSnapshotCodec.encodeCollectionWalls(
          items: unique.values.toList(growable: false),
          lastDocId: lastDocId,
          hasMore: hasMore,
          preserveLastItemsCount: preserveLastItemsCount,
        ),
      ),
    );
    _savedLoadByCollection[name] = math.max(_savedLoadByCollection[name] ?? 0, generation);
  } finally {
    // After a failed write nothing was saved, so an older late answer may still be saved.
    if (_savingLoadByCollection[name] == generation) _savingLoadByCollection.remove(name);
  }
}
