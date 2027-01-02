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
const int _cacheTtlHours = 24;
const Duration _offlineQueryTimeout = Duration(seconds: 2);

List<Map<String, dynamic>> collections = <Map<String, dynamic>>[];
List<Map<String, dynamic>> anyCollectionWalls = <Map<String, dynamic>>[];
bool collectionHasMore = true;
String? _lastCollectionCursorDocId;
String? _currentCollectionName;
int _indexGeneration = 0;
int _collectionGeneration = 0;
int? _activeCollectionLoadGeneration;
bool _hasCollectionSnapshot = false;

/// When the first page of the open collection gets old.
DateTime? _collectionFreshUntil;
FeedCacheLocalDataSource? _fallbackCache;

FeedCacheLocalDataSource get _feedCacheLocal => getIt.isRegistered<FeedCacheLocalDataSource>()
    ? getIt<FeedCacheLocalDataSource>()
    : _fallbackCache ??= FeedCacheLocalDataSource();

Future<void> getCollections({bool forceRefresh = false}) async {
  final int generation = ++_indexGeneration;
  final ({List<Map<String, dynamic>> items, bool isFresh})? cached = await _readCollectionIndex();
  if (generation != _indexGeneration) return;
  if (cached != null) collections = cached.items;
  // Short-circuit BEFORE starting the 100-doc Firestore query when the 24h index snapshot is fresh.
  if (!forceRefresh && cached != null && cached.isFresh) return;
  final bool hasSnapshot = cached != null || collections.isNotEmpty;
  try {
    final Future<List<Map<String, dynamic>>> request = firestoreClient.query<Map<String, dynamic>>(
      const FirestoreQuerySpec(
        collection: FirebaseCollections.collections,
        sourceTag: 'collections.getCollections',
        orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'lastEditTime', descending: true)],
        limit: _collectionsIndexLimit,
        // The answer is saved as fresh for 24 hours, so an incomplete SDK disk cache must not give it.
        cachePolicy: FirestoreCachePolicy.serverOnly,
      ),
      (data, _) => data,
    );
    // Nobody waits for this answer, so it does not move the cards on screen. It is there at the next open.
    void saveForNextOpen() => request.then((late) async {
      if (generation == _indexGeneration) await _writeCollectionIndex(late);
    }).ignore();
    final List<Map<String, dynamic>> fresh = hasSnapshot
        ? await request.timeout(
            _offlineQueryTimeout,
            onTimeout: () {
              saveForNextOpen();
              throw TimeoutException('collections');
            },
          )
        : await request;
    if (generation != _indexGeneration) return;
    collections = fresh;
    try {
      await _writeCollectionIndex(fresh);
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
    final ({CachedCollectionWalls data, DateTime freshUntil})? cached = await _readCollectionWalls(name);
    if (generation != _collectionGeneration) return;
    final List<Map<String, dynamic>> items = cached == null
        ? <Map<String, dynamic>>[]
        : (await _filterBlockedWalls(cached.data.items)).walls;
    if (generation != _collectionGeneration) return;
    _hasCollectionSnapshot = cached != null;
    _collectionFreshUntil = cached?.freshUntil;
    anyCollectionWalls = items;
    _lastCollectionCursorDocId = cached?.data.lastDocId;
    collectionHasMore = cached?.data.hasMore ?? true;
    if (cached != null) {
      if (DateTime.now().isAfter(cached.freshUntil)) {
        // Stale cache paints immediately and revalidates in background without blocking the UI.
        unawaited(
          _revalidateCollectionInBackground(
            name: name,
            generation: generation,
            sourceTag: 'collections.getCollectionWithName',
          ),
        );
      }
      return;
    }
    await _loadCollectionPage(
      name: name,
      generation: generation,
      sourceTag: 'collections.getCollectionWithName',
      replace: true,
    );
  });
}

Future<void> _revalidateCollectionInBackground({
  required String name,
  required int generation,
  required String sourceTag,
}) async {
  try {
    final List<({String docId, Map<String, dynamic> data})> rows = await firestoreClient
        .query<({String docId, Map<String, dynamic> data})>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: sourceTag,
            filters: <FirestoreFilter>[
              const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
              FirestoreFilter(field: 'collections', op: FirestoreFilterOp.arrayContains, value: name),
            ],
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: _pageSize,
            // The answer replaces the saved walls as fresh, so an incomplete SDK disk cache must not give it.
            cachePolicy: FirestoreCachePolicy.serverOnly,
          ),
          (data, docId) => (docId: docId, data: data),
        );
    await _saveLateCollectionPage(name, generation, rows);
  } catch (_) {
    // Background SWR failure keeps the displayed cached snapshot intact.
  }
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
  final int generation = ++_collectionGeneration;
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
          // The answer is saved with its cursor, so an incomplete SDK disk cache must not give it.
          cachePolicy: FirestoreCachePolicy.serverOnly,
        ),
        (data, docId) => (docId: docId, data: data),
      );
  late final List<({String docId, Map<String, dynamic> data})> rows;
  try {
    rows = hasSnapshot
        ? await request.timeout(
            _offlineQueryTimeout,
            onTimeout: () {
              // The late answer is saved for the next open, so a slow network does not keep the old walls for good.
              if (replace) request.then((late) => _saveLateCollectionPage(name, generation, late)).ignore();
              throw TimeoutException('collection walls');
            },
          )
        : await request;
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
  final DateTime now = DateTime.now();
  if (replace) _collectionFreshUntil = now.add(const Duration(hours: _cacheTtlHours));
  try {
    await _writeCollectionWalls(
      name,
      blocked: filteredPage.blocked,
      items: items,
      lastDocId: lastDocId,
      hasMore: hasMore,
      preserveLastItemsCount: pageItems.length,
      // A next page does not make the first page newer.
      ttlHours: math.max(0, _collectionFreshUntil?.difference(now).inHours ?? 0),
    );
  } catch (_) {}
}

Future<void> _saveLateCollectionPage(
  String name,
  int generation,
  List<({String docId, Map<String, dynamic> data})> rows,
) async {
  final page = await _filterBlockedWalls(rows.map((row) => row.data).toList(growable: false));
  // Any newer load makes this answer old. That load, or the next open, saves the walls.
  if (generation != _collectionGeneration) return;
  await _writeCollectionWalls(
    name,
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

Future<void> _writeCollectionIndex(List<Map<String, dynamic>> items) async {
  await _feedCacheLocal.write(
    source: 'collections',
    scope: 'index',
    ttlHours: _cacheTtlHours,
    payload: toJsonSafe(OfflineSnapshotCodec.encodeCollectionIndex(items)),
  );
}

Future<({CachedCollectionWalls data, DateTime freshUntil})?> _readCollectionWalls(String name) async {
  try {
    final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: 'collections', scope: 'walls.$name');
    final CachedCollectionWalls? decoded = OfflineSnapshotCodec.decodeCollectionWalls(snapshot);
    if (decoded == null || snapshot == null) return null;
    return (data: decoded, freshUntil: snapshot.cachedAtUtc.add(Duration(hours: snapshot.ttlHours)));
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

Future<void> _writeCollectionWalls(
  String name, {
  required BlockedCreators blocked,
  required List<Map<String, dynamic>> items,
  required String? lastDocId,
  required bool hasMore,
  required int preserveLastItemsCount,
  int ttlHours = _cacheTtlHours,
}) async {
  final UserBlockRepository? blocks = getIt.isRegistered<UserBlockRepository>() ? getIt<UserBlockRepository>() : null;
  if (blocked is! KnownBlockedCreators || blocks?.blockedCreators != blocked) return;
  final Map<String, Map<String, dynamic>> unique = <String, Map<String, dynamic>>{
    for (final Map<String, dynamic> wall in items)
      (wall['id']?.toString().trim().isNotEmpty == true ? wall['id'].toString() : wall['wallpaper_url'].toString()):
          wall,
  };
  await _feedCacheLocal.write(
    source: 'collections',
    scope: 'walls.$name',
    ttlHours: ttlHours,
    payload: toJsonSafe(
      OfflineSnapshotCodec.encodeCollectionWalls(
        items: unique.values.toList(growable: false),
        lastDocId: lastDocId,
        hasMore: hasMore,
        preserveLastItemsCount: preserveLastItemsCount,
      ),
    ),
  );
}
