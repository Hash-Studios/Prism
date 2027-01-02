import 'dart:convert';

import 'package:Prism/core/utils/json_utils.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

enum FirestoreFilterOp {
  isEqualTo,
  isNotEqualTo,
  isLessThan,
  isLessThanOrEqualTo,
  isGreaterThan,
  isGreaterThanOrEqualTo,
  arrayContains,
  arrayContainsAny,
  whereIn,
  whereNotIn,
  isNull,
}

enum FirestoreCachePolicy { networkOnly, serverOnly, staleWhileRevalidate, memoryFirst, diskFirst }

class FirestoreFilter {
  const FirestoreFilter({required this.field, required this.op, this.value});

  final String field;
  final FirestoreFilterOp op;
  final Object? value;

  Map<String, Object?> toJson() => <String, Object?>{'field': field, 'op': op.name, 'value': toJsonSafe(value)};
}

const String firestoreDocumentIdField = '__name__';

class FirestoreOrderBy {
  const FirestoreOrderBy({required this.field, this.descending = false});

  final String field;
  final bool descending;

  Map<String, Object?> toJson() => <String, Object?>{'field': field, 'descending': descending};
}

class FirestoreQuerySpec {
  const FirestoreQuerySpec({
    required this.collection,
    required this.sourceTag,
    this.filters = const <FirestoreFilter>[],
    this.orderBy = const <FirestoreOrderBy>[],
    this.limit,
    this.startAfterDocId,
    this.startAfterFieldValues,
    this.isStream = false,
    this.cachePolicy = FirestoreCachePolicy.networkOnly,
    this.dedupeWindowMs = 0,
    this.allowPartialDiskPage = false,
  });

  final String collection;
  final String sourceTag;
  final List<FirestoreFilter> filters;
  final List<FirestoreOrderBy> orderBy;
  final int? limit;
  final String? startAfterDocId;
  final List<Object?>? startAfterFieldValues;
  final bool isStream;
  final FirestoreCachePolicy cachePolicy;
  final int dedupeWindowMs;
  final bool allowPartialDiskPage;

  Map<String, Object?> toJson() => <String, Object?>{
    'collection': collection,
    'sourceTag': sourceTag,
    'filters': filters.map((f) => f.toJson()).toList(growable: false),
    'orderBy': orderBy.map((o) => o.toJson()).toList(growable: false),
    'limit': limit,
    'startAfterDocId': startAfterDocId,
    'startAfterFieldValues': startAfterFieldValues?.map(toJsonSafe).toList(growable: false),
    'isStream': isStream,
    'cachePolicy': cachePolicy.name,
    'dedupeWindowMs': dedupeWindowMs,
    if (allowPartialDiskPage) 'allowPartialDiskPage': true,
  };

  Map<String, Object?> _toCacheKeyJson() => <String, Object?>{
    'collection': collection,
    'filters': filters.map((f) => f.toJson()).toList(growable: false),
    'orderBy': orderBy.map((o) => o.toJson()).toList(growable: false),
    'limit': limit,
    'startAfterDocId': startAfterDocId,
    'startAfterFieldValues': startAfterFieldValues?.map(toJsonSafe).toList(growable: false),
  };

  static final Expando<_MemoizedKey> _cacheKeyMemo = Expando<_MemoizedKey>('firestore_query_cache_key');
  static final Expando<_MemoizedKey> _filtersHashMemo = Expando<_MemoizedKey>('firestore_query_filters_hash');

  /// Structural query identity for in-memory caching and in-flight coalescing.
  /// Excludes telemetry and cache-policy metadata (`sourceTag`, `cachePolicy`, `dedupeWindowMs`, `isStream`)
  /// so identical queries from different features share cached entries and in-flight requests.
  String get cacheKey => _memoized(_cacheKeyMemo, _toCacheKeyJson);

  String get filtersHash => _memoized(_filtersHashMemo, toJson);

  /// Callers can change `filters`, `orderBy` and `startAfterFieldValues` in place, so a saved key is used only while
  /// those lists equal the copy taken with it. Comparing hashes is not enough: a collision returns another query's key.
  String _memoized(Expando<_MemoizedKey> memo, Map<String, Object?> Function() toKeyJson) {
    final _MemoizedKey? cached = memo[this];
    if (cached != null && cached.matches(this)) return cached.encoded;
    final String encoded = base64Url.encode(utf8.encode(jsonEncode(toKeyJson())));
    memo[this] = _MemoizedKey.of(this, encoded);
    return encoded;
  }
}

/// An encoded key with a detached copy of the mutable inputs it was made from.
class _MemoizedKey {
  _MemoizedKey.of(FirestoreQuerySpec spec, this.encoded)
    : _filters = List<FirestoreFilter>.of(spec.filters, growable: false),
      _filterValues = <Object?>[for (final FirestoreFilter filter in spec.filters) _copy(filter.value)],
      _orderBy = List<FirestoreOrderBy>.of(spec.orderBy, growable: false),
      _cursor = _copy(spec.startAfterFieldValues);

  final String encoded;
  final List<FirestoreFilter> _filters;
  final List<Object?> _filterValues;
  final List<FirestoreOrderBy> _orderBy;
  final Object? _cursor;

  bool matches(FirestoreQuerySpec spec) {
    if (spec.filters.length != _filters.length || spec.orderBy.length != _orderBy.length) return false;
    for (var i = 0; i < _filters.length; i++) {
      // A filter's own fields are final, so only its value can change under the same object.
      if (!identical(spec.filters[i], _filters[i]) || !_same(spec.filters[i].value, _filterValues[i])) return false;
    }
    for (var i = 0; i < _orderBy.length; i++) {
      if (!identical(spec.orderBy[i], _orderBy[i])) return false;
    }
    return _same(spec.startAfterFieldValues, _cursor);
  }

  static Object? _copy(Object? value) {
    if (value is List) return _ListCopy(<Object?>[for (final Object? item in value) _copy(item)]);
    if (value is Map) {
      return _MapCopy(<Object?>[
        for (final MapEntry<Object?, Object?> entry in value.entries) ...<Object?>[
          _copy(entry.key),
          _copy(entry.value),
        ],
      ]);
    }
    if (_isImmutable(value)) return value;
    return const _NeverSame();
  }

  static bool _same(Object? value, Object? copy) {
    if (copy is _ListCopy) {
      if (value is! List || value.length != copy.items.length) return false;
      for (var i = 0; i < copy.items.length; i++) {
        if (!_same(value[i], copy.items[i])) return false;
      }
      return true;
    }
    if (copy is _MapCopy) {
      if (value is! Map || value.length * 2 != copy.keysAndValues.length) return false;
      var i = 0;
      // The order counts, because the encoded key keeps it.
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        if (!_same(entry.key, copy.keysAndValues[i++]) || !_same(entry.value, copy.keysAndValues[i++])) return false;
      }
      return true;
    }
    // `identical` and not `==`: 1 and 1.0 are equal but encode differently.
    return identical(value, copy) || (value is String && value == copy);
  }

  static bool _isImmutable(Object? value) =>
      value == null ||
      value is String ||
      value is num ||
      value is bool ||
      value is DateTime ||
      value is Timestamp ||
      value is Enum;
}

class _ListCopy {
  const _ListCopy(this.items);

  final List<Object?> items;
}

class _MapCopy {
  const _MapCopy(this.keysAndValues);

  final List<Object?> keysAndValues;
}

/// Stands in for a value that may change unseen, so its key is encoded again each time.
class _NeverSame {
  const _NeverSame();
}
