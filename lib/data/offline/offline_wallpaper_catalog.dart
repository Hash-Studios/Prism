import 'dart:async';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:get_it/get_it.dart';

class OfflineWallpaperCatalog {
  OfflineWallpaperCatalog({DurableJsonStore? store, FutureOr<BlockedCreators> Function()? blockedUids})
    : _store = store ?? DurableJsonStore('wallpaper_catalog'),
      _blockedUids = blockedUids ?? _currentBlockedUids;

  static final OfflineWallpaperCatalog _instance = OfflineWallpaperCatalog();
  static OfflineWallpaperCatalog get instance => _instance;

  static const int maxRecords = 500;
  static const int maxBytes = 2 * 1024 * 1024;

  final DurableJsonStore _store;
  final FutureOr<BlockedCreators> Function() _blockedUids;
  final Map<String, _CatalogRecord> _records = <String, _CatalogRecord>{};
  int _totalBytes = 0;
  DateTime? _lastSavedAtUtc;
  Future<void>? _loading;
  Future<void> _mutationTail = Future<void>.value();

  Future<void> remember(Iterable<FeedItemEntity> items) => _serialize(() async {
    await _ensureLoaded();
    final Map<String, Map<String, Object?>> pendingValues = <String, Map<String, Object?>>{};
    final Map<String, (FeedItemEntity, DateTime)> pendingMeta = <String, (FeedItemEntity, DateTime)>{};
    for (final FeedItemEntity item in items) {
      if (item.id.trim().isEmpty || !_isPublicCatalogSource(item.source)) continue;
      final String key = _key(item.source, item.id);
      final FeedItemEntity? existingItem = pendingMeta[key]?.$1 ?? _records[key]?.item;
      if (existingItem != null && _feedItemEquals(existingItem, item)) continue;
      final DateTime savedAt = _nextSavedAtUtc();
      pendingValues[key] = <String, Object?>{'savedAtUtc': savedAt.toIso8601String(), 'item': encodeFeedItem(item)};
      pendingMeta[key] = (item, savedAt);
    }
    if (pendingValues.isEmpty) return;
    Map<String, int> writtenBytes;
    Object? batchError;
    StackTrace? batchStack;
    try {
      writtenBytes = await _store.writeBatch(pendingValues);
    } on DurableJsonBatchWriteException catch (error, stackTrace) {
      writtenBytes = error.writtenValueSizes;
      batchError = error;
      batchStack = stackTrace;
    }
    for (final MapEntry<String, int> entry in writtenBytes.entries) {
      final (FeedItemEntity item, DateTime savedAt)? meta = pendingMeta[entry.key];
      if (meta == null) continue;
      _putRecord(entry.key, _CatalogRecord(item: meta.$1, savedAtUtc: meta.$2, bytes: entry.value));
    }
    if (batchError != null) {
      Error.throwWithStackTrace(batchError, batchStack!);
    }
    await _evictOverBudget();
  });

  Future<FeedItemEntity?> find(WallpaperSource source, String id) async {
    await _ensureLoaded();
    if (!_isPublicCatalogSource(source) || id.trim().isEmpty) return null;
    final FeedItemEntity? item = _records[_key(source, id)]?.item;
    return item != null && !BlockedCreatorsFilter.hidesFeedItem(item, await _blockedUids()) ? item : null;
  }

  Future<List<FeedItemEntity>> search(String query, {int limit = 100}) async {
    await _ensureLoaded();
    final String normalizedQuery = query.trim().toLowerCase();
    if (normalizedQuery.isEmpty || limit <= 0) return const <FeedItemEntity>[];
    return _search(normalizedQuery, limit);
  }

  Future<List<FeedItemEntity>> browse() async {
    await _ensureLoaded();
    return _search('', maxRecords);
  }

  Future<List<FeedItemEntity>> _search(String normalizedQuery, int limit) async {
    final List<_CatalogRecord> matches =
        _records.values.where((record) => record.searchText.contains(normalizedQuery)).toList(growable: false)
          ..sort((a, b) => b.savedAtUtc.compareTo(a.savedAtUtc));
    final BlockedCreators blocked = await _blockedUids();
    return matches
        .where((record) => !BlockedCreatorsFilter.hidesFeedItem(record.item, blocked))
        .take(limit)
        .map((record) => record.item)
        .toList(growable: false);
  }

  Future<void> _ensureLoaded() async {
    final Future<void> loading = _loading ??= _load();
    try {
      await loading;
    } catch (_) {
      if (identical(_loading, loading)) _loading = null;
      rethrow;
    }
  }

  Future<void> _load() async {
    final Map<String, DurableJsonRecord> stored = await _store.readAllWithMeta();
    for (final MapEntry<String, DurableJsonRecord> entry in stored.entries) {
      try {
        final Map<String, dynamic> value = entry.value.value;
        final Map<String, dynamic> encodedItem = _jsonMap(value['item']);
        final FeedItemEntity? item = decodeFeedItem(encodedItem);
        final DateTime? savedAt = DateTime.tryParse(value['savedAtUtc']?.toString() ?? '')?.toUtc();
        if (item == null || savedAt == null || !_isPublicCatalogSource(item.source)) continue;
        final String expectedKey = _key(item.source, item.id);
        if (entry.key != expectedKey) continue;
        _putRecord(entry.key, _CatalogRecord(item: item, savedAtUtc: savedAt, bytes: entry.value.valueBytes));
        final DateTime? last = _lastSavedAtUtc;
        if (last == null || savedAt.isAfter(last)) {
          _lastSavedAtUtc = savedAt;
        }
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    await _evictOverBudget();
  }

  void _putRecord(String key, _CatalogRecord record) {
    final _CatalogRecord? previous = _records[key];
    if (previous != null) {
      _totalBytes -= previous.bytes;
    }
    _records[key] = record;
    _totalBytes += record.bytes;
  }

  DateTime _nextSavedAtUtc() {
    final DateTime now = DateTime.now().toUtc();
    final DateTime? last = _lastSavedAtUtc;
    final DateTime next = (last != null && !now.isAfter(last)) ? last.add(const Duration(microseconds: 1)) : now;
    _lastSavedAtUtc = next;
    return next;
  }

  Future<void> _evictOverBudget() async {
    if (_records.length <= maxRecords && _totalBytes <= maxBytes) {
      return;
    }
    final List<MapEntry<String, _CatalogRecord>> oldestFirst = _records.entries.toList(growable: false)
      ..sort((a, b) => a.value.savedAtUtc.compareTo(b.value.savedAtUtc));
    var bytes = _totalBytes;
    var count = _records.length;
    final List<String> keysToDelete = <String>[];
    for (final MapEntry<String, _CatalogRecord> entry in oldestFirst) {
      if (count <= maxRecords && bytes <= maxBytes) break;
      if (count <= 1) break;
      keysToDelete.add(entry.key);
      count--;
      bytes -= entry.value.bytes;
    }
    if (keysToDelete.isEmpty) return;
    Set<String> deletedKeys;
    Object? deleteError;
    StackTrace? deleteStack;
    try {
      deletedKeys = await _store.deleteBatch(keysToDelete);
    } on DurableJsonBatchDeleteException catch (error, stackTrace) {
      deletedKeys = error.deletedKeys;
      deleteError = error;
      deleteStack = stackTrace;
    }
    for (final String key in deletedKeys) {
      final _CatalogRecord? removed = _records.remove(key);
      if (removed != null) {
        _totalBytes -= removed.bytes;
      }
    }
    if (deleteError != null) {
      Error.throwWithStackTrace(deleteError, deleteStack!);
    }
  }

  Future<void> _serialize(Future<void> Function() action) {
    final Future<void> result = _mutationTail.then((_) => action());
    _mutationTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static Future<BlockedCreators> _currentBlockedUids() => GetIt.instance.isRegistered<UserBlockRepository>()
      ? GetIt.instance<UserBlockRepository>().loadBlockedCreators()
      : Future<BlockedCreators>.value(KnownBlockedCreators(const <String>{}));

  static bool _isPublicCatalogSource(WallpaperSource source) =>
      source == WallpaperSource.prism || source == WallpaperSource.wallhaven || source == WallpaperSource.pexels;

  static String _key(WallpaperSource source, String id) => '${source.wireValue}/${Uri.encodeComponent(id.trim())}';

  static Map<String, dynamic> _jsonMap(Object? value) => toJsonMap(value);

  static bool _feedItemEquals(FeedItemEntity a, FeedItemEntity b) {
    if (identical(a, b)) return true;
    if (a.id != b.id || a.source != b.source) return false;
    if (a is PrismFeedItem && b is PrismFeedItem) {
      return _prismWallpaperEquals(a.wallpaper, b.wallpaper);
    }
    if (a is WallhavenFeedItem && b is WallhavenFeedItem) {
      return _wallhavenWallpaperEquals(a.wallpaper, b.wallpaper);
    }
    if (a is PexelsFeedItem && b is PexelsFeedItem) {
      return _pexelsWallpaperEquals(a.wallpaper, b.wallpaper);
    }
    return false;
  }

  static bool _coreEquals(WallpaperCore a, WallpaperCore b) {
    if (identical(a, b)) return true;
    return a.id == b.id &&
        a.source == b.source &&
        a.fullUrl == b.fullUrl &&
        a.thumbnailUrl == b.thumbnailUrl &&
        a.resolution == b.resolution &&
        a.sizeBytes == b.sizeBytes &&
        a.authorName == b.authorName &&
        a.authorEmail == b.authorEmail &&
        a.authorUid == b.authorUid &&
        a.authorPhoto == b.authorPhoto &&
        a.authorId == b.authorId &&
        a.category == b.category &&
        _dateUtcEquals(a.createdAt, b.createdAt) &&
        a.width == b.width &&
        a.height == b.height &&
        a.favourites == b.favourites;
  }

  static bool _prismWallpaperEquals(PrismWallpaper a, PrismWallpaper b) {
    if (identical(a, b)) return true;
    return _coreEquals(a.core, b.core) &&
        a.title == b.title &&
        a.description == b.description &&
        _stringListEquals(a.collections, b.collections) &&
        a.review == b.review &&
        a.isStreakExclusive == b.isStreakExclusive &&
        a.requiredStreakDays == b.requiredStreakDays &&
        a.streakShopCoinCost == b.streakShopCoinCost &&
        _stringListEquals(a.tags, b.tags) &&
        _deepEquals(a.aiMetadata, b.aiMetadata) &&
        a.isAiGenerated == b.isAiGenerated &&
        a.aiModel == b.aiModel &&
        a.firestoreDocumentId == b.firestoreDocumentId &&
        a.depthTier == b.depthTier &&
        (a.spatial == null
            ? b.spatial == null
            : b.spatial != null && _deepEquals(a.spatial!.toJson(), b.spatial!.toJson())) &&
        (a.live == null ? b.live == null : b.live != null && _deepEquals(a.live!.toJson(), b.live!.toJson())) &&
        (a.desktop == null
            ? b.desktop == null
            : b.desktop != null && _deepEquals(a.desktop!.toJson(), b.desktop!.toJson())) &&
        (a.aiSource == null
            ? b.aiSource == null
            : b.aiSource != null && _deepEquals(a.aiSource!.toJson(), b.aiSource!.toJson())) &&
        a.remixOf == b.remixOf &&
        a.remixCount == b.remixCount &&
        a.variantGroupId == b.variantGroupId &&
        a.variantIndex == b.variantIndex &&
        _dateUtcEquals(a.editorsChoiceAt, b.editorsChoiceAt) &&
        a.byStudio == b.byStudio &&
        a.creatorPrice == b.creatorPrice;
  }

  static bool _wallhavenWallpaperEquals(WallhavenWallpaper a, WallhavenWallpaper b) {
    if (identical(a, b)) return true;
    return _coreEquals(a.core, b.core) &&
        a.views == b.views &&
        a.favorites == b.favorites &&
        a.dimensionX == b.dimensionX &&
        a.dimensionY == b.dimensionY &&
        _stringListEquals(a.colors, b.colors) &&
        _stringMapEquals(a.thumbs, b.thumbs) &&
        _stringListEquals(a.tags, b.tags) &&
        a.sizeBytes == b.sizeBytes;
  }

  static bool _pexelsWallpaperEquals(PexelsWallpaper a, PexelsWallpaper b) {
    if (identical(a, b)) return true;
    return _coreEquals(a.core, b.core) &&
        a.photographer == b.photographer &&
        a.photographerUrl == b.photographerUrl &&
        _pexelsSrcEquals(a.src, b.src);
  }

  static bool _pexelsSrcEquals(PexelsSrc? a, PexelsSrc? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return a.original == b.original &&
        a.large2x == b.large2x &&
        a.large == b.large &&
        a.medium == b.medium &&
        a.small == b.small &&
        a.portrait == b.portrait &&
        a.landscape == b.landscape &&
        a.tiny == b.tiny;
  }

  static bool _dateUtcEquals(DateTime? a, DateTime? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return a.toUtc().isAtSameMomentAs(b.toUtc());
  }

  static bool _stringListEquals(List<String>? a, List<String>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _stringMapEquals(Map<String, String>? a, Map<String, String>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (final MapEntry<String, String> entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry<Object?, Object?> entry in a.entries) {
        if (!b.containsKey(entry.key) || !_deepEquals(entry.value, b[entry.key])) return false;
      }
      return true;
    }
    return a == b;
  }
}

class _CatalogRecord {
  _CatalogRecord({required this.item, required this.savedAtUtc, required this.bytes});

  final FeedItemEntity item;
  final DateTime savedAtUtc;
  final int bytes;
  String? _searchText;

  String get searchText => _searchText ??= _searchableText(item);

  static String _searchableText(FeedItemEntity item) {
    final List<String> terms = <String>[
      item.id,
      item.source.wireValue,
      item.wallpaperCore.authorName ?? '',
      item.wallpaperCore.category ?? '',
      item.wallpaperCore.resolution ?? '',
      ...item.when(
        prism: (_, wall) => <String>[wall.title ?? '', ...?wall.collections, ...?wall.tags, ...?wall.colors],
        wallhaven: (_, wall) => <String>[...?wall.tags, ...?wall.colors],
        pexels: (_, wall) => <String>[wall.photographer ?? ''],
      ),
    ];
    return terms.join(' ').toLowerCase();
  }
}
