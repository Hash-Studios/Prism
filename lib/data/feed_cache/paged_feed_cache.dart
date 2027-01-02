import 'dart:convert';
import 'dart:math' show max;

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/utils/json_utils.dart';

/// Lower-case, underscore-separated form of [value] for feed cache scopes.
String feedCacheSlug(String value) => value.trim().toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_');

/// Page cursor, "has more" flag and on-disk snapshot of a paged remote feed, keyed by category.
class PagedFeedCache {
  PagedFeedCache(this._local, {required this.source, this.durable = true});

  static const int ttlHours = 6;
  static const int _maxPages = 8;
  static const int _maxItems = 240;
  static const int _maxSnapshotBytes = FeedCacheLocalDataSource.maxSnapshotBytes;

  final FeedCacheLocalDataSource _local;
  final String source;

  /// False keeps only the cursor, in memory: [write] stores no snapshot and [read] finds none.
  final bool durable;
  final Map<String, int> _pageNumbers = <String, int>{};
  final Map<String, bool> _hasMoreMap = <String, bool>{};

  int pageFor(String key) => _pageNumbers[key] ?? 1;

  bool hasMore(String key) => _hasMoreMap[key] ?? true;

  /// Moves the cursor without touching the on-disk snapshot. Used for pages after the first.
  void advance(String key, {required int nextPage, required bool hasMore}) {
    _pageNumbers[key] = nextPage;
    _hasMoreMap[key] = hasMore;
  }

  /// Advances the cursor and stores [payload] (a DTO's `toJson()`) under [scope].
  /// [isCurrent] rejects invalidated requests after an append's cache read and before committing the cursor.
  Future<void> write(
    String key, {
    required String scope,
    required Map<String, dynamic> payload,
    required int nextPage,
    required bool hasMore,
    bool append = false,
    bool Function()? isCurrent,
  }) async {
    if (!durable) {
      if (isCurrent == null || isCurrent()) advance(key, nextPage: nextPage, hasMore: hasMore);
      return;
    }
    final List<Object?> pages = <Object?>[];
    if (append) {
      final FeedSnapshot? snapshot = await _local.read(source: source, scope: scope);
      final Map<String, dynamic> cached = toJsonMap(snapshot?.payload);
      final Object? previousPages = cached['pages'];
      if (previousPages is List) {
        pages.addAll(previousPages);
      } else if (cached['payload'] is Map) {
        pages.add(cached['payload']);
      }
    }
    if (isCurrent != null && !isCurrent()) return;
    pages.add(_normalizeJsonValue(payload));
    if (pages.length > _maxPages) {
      pages.removeRange(0, pages.length - _maxPages);
    }
    while (pages.length > 1 && _itemCount(pages) > _maxItems) {
      pages.removeAt(0);
    }
    while (_itemCount(pages) > _maxItems || _exceedsSnapshotBudget(pages, nextPage, hasMore)) {
      if (pages.length > 1) {
        pages.removeAt(0);
        continue;
      }
      final Object? trimmedPage = _trimPage(_cloneJsonValue(pages.single));
      if (trimmedPage == null) {
        throw const DurableJsonStoreLimitException('The feed page is larger than the feed cache budget.');
      }
      pages[0] = trimmedPage;
    }
    await _local.write(
      source: source,
      scope: scope,
      ttlHours: ttlHours,
      payload: <String, Object?>{'pages': pages, 'nextPage': nextPage, 'hasMore': hasMore},
    );
    if (isCurrent == null || isCurrent()) advance(key, nextPage: nextPage, hasMore: hasMore);
  }

  /// Converts nested DTO objects (whose `toJson()` is not yet expanded) into plain JSON values while
  /// zero-copying maps and lists that are already plain JSON.
  static Object? _normalizeJsonValue(Object? value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is List) {
      List<Object?>? copy;
      for (var i = 0; i < value.length; i++) {
        final Object? original = value[i];
        final Object? normalized = _normalizeJsonValue(original);
        if (copy != null) {
          copy[i] = normalized;
        } else if (!identical(normalized, original)) {
          copy = List<Object?>.of(value, growable: true);
          copy[i] = normalized;
        }
      }
      return copy ?? value;
    }
    if (value is Map) {
      Map<String, Object?>? copy;
      var index = 0;
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        final Object? key = entry.key;
        final Object? original = entry.value;
        final bool keyNeedsString = key is! String;
        final Object? normalized = _normalizeJsonValue(original);
        if (copy != null) {
          copy[key is String ? key : key.toString()] = normalized;
        } else if (keyNeedsString || !identical(normalized, original)) {
          copy = <String, Object?>{};
          var prefix = 0;
          for (final MapEntry<Object?, Object?> prev in value.entries) {
            if (prefix++ >= index) break;
            copy[prev.key as String] = prev.value;
          }
          copy[key is String ? key : key.toString()] = normalized;
        }
        index++;
      }
      return copy ?? value;
    }
    return jsonDecode(jsonEncode(value));
  }

  Object? _cloneJsonValue(Object? value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): _cloneJsonValue(entry.value),
      };
    }
    if (value is List) {
      return <Object?>[for (final Object? element in value) _cloneJsonValue(element)];
    }
    return jsonDecode(jsonEncode(value));
  }

  /// Exact upper bound on UTF-8 JSON bytes; avoids main-isolate `jsonEncode` unless pages are close to the cap.
  bool _exceedsSnapshotBudget(List<Object?> pages, int nextPage, bool hasMore) {
    if (_estimateMaxJsonBytes(pages) + 256 <= _maxSnapshotBytes) return false;
    return _snapshotBytes(pages, nextPage, hasMore) > _maxSnapshotBytes;
  }

  static int _estimateMaxJsonBytes(Object? value) {
    if (value == null) return 4;
    if (value is bool) return 5;
    if (value is num) return 24;
    if (value is String) return value.length * 6 + 2;
    if (value is List) {
      var total = 2 + value.length;
      for (var i = 0; i < value.length; i++) {
        total += _estimateMaxJsonBytes(value[i]);
        if (total > _maxSnapshotBytes) return total;
      }
      return total;
    }
    if (value is Map) {
      var total = 2 + value.length * 2;
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        final String key = entry.key is String ? entry.key! as String : entry.key.toString();
        total += key.length * 6 + 2 + _estimateMaxJsonBytes(entry.value);
        if (total > _maxSnapshotBytes) return total;
      }
      return total;
    }
    return _maxSnapshotBytes + 1;
  }

  int _snapshotBytes(List<Object?> pages, int nextPage, bool hasMore) => utf8
      .encode(
        jsonEncode(<String, Object?>{
          'cachedAtUtc': DateTime.now().toUtc().toIso8601String(),
          'ttlHours': ttlHours,
          'payload': <String, Object?>{'pages': pages, 'nextPage': nextPage, 'hasMore': hasMore},
        }),
      )
      .length;

  Object? _trimPage(Object? page) {
    final Map<String, dynamic> candidate = toJsonMap(page);
    final List<List<Object?>> lists = candidate.values.whereType<List<Object?>>().toList(growable: false);
    if (lists.isEmpty || lists.every((list) => list.isEmpty)) return null;
    final List<Object?> largest = lists.reduce((a, b) => a.length >= b.length ? a : b);
    final int removeCount = largest.length > 1 ? largest.length ~/ 2 : 1;
    largest.removeRange(0, removeCount);
    return candidate;
  }

  int _itemCount(List<Object?> pages) => pages.fold<int>(
    0,
    (total, page) => total + toJsonMap(page).values.whereType<List>().map((items) => items.length).fold<int>(0, max),
  );

  /// Decodes the snapshot under [scope] with [decode]. A snapshot that decodes to nothing counts as a miss.
  /// When [maxAge] is provided, snapshots that are stale or older than [maxAge] return null.
  /// A hit also restores the cursor saved with it, so paging continues from the cached page.
  Future<List<T>?> read<T>(
    String key, {
    required String scope,
    required List<T> Function(Map<String, dynamic> payload) decode,
    Duration? maxAge,
    DateTime Function()? clock,
  }) async {
    if (!durable) return null;
    final FeedSnapshot? snapshot = await _local.read(source: source, scope: scope);
    if (snapshot == null) return null;
    if (maxAge != null) {
      final DateTime now = (clock?.call() ?? DateTime.now()).toUtc();
      if (snapshot.isStale || now.difference(snapshot.cachedAtUtc) > maxAge) {
        return null;
      }
    }
    final Map<String, dynamic> map = toJsonMap(snapshot.payload);
    final Object? rawPages = map['pages'];
    final Map<String, dynamic> legacyPayload = toJsonMap(map['payload']);
    final List<Map<String, dynamic>> pages = rawPages is List
        ? rawPages.map(toJsonMap).where((page) => page.isNotEmpty).toList(growable: false)
        : legacyPayload.isEmpty
        ? <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[legacyPayload];
    if (pages.isEmpty) return null;
    final List<T> items = <T>[];
    for (final Map<String, dynamic> page in pages) {
      final decoded = decode(page);
      if (decoded.isNotEmpty) items.addAll(decoded);
    }
    if (items.isEmpty) {
      return null;
    }
    _pageNumbers[key] = (map['nextPage'] as num?)?.toInt() ?? pageFor(key);
    _hasMoreMap[key] = map['hasMore'] == true;
    return items;
  }
}
