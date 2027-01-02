import 'dart:convert';

import 'package:Prism/core/utils/json_utils.dart';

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

  static final Expando<(int, int, String)> _cacheKeyMemo = Expando<(int, int, String)>('firestore_query_cache_key');
  static final Expando<(int, int, String)> _filtersHashMemo = Expando<(int, int, String)>(
    'firestore_query_filters_hash',
  );

  /// Structural query identity for in-memory caching and in-flight coalescing.
  /// Excludes telemetry and cache-policy metadata (`sourceTag`, `cachePolicy`, `dedupeWindowMs`, `isStream`)
  /// so identical queries from different features share cached entries and in-flight requests.
  String get cacheKey {
    final (int h1, int h2) = _mutableInputFingerprint();
    final (int, int, String)? cached = _cacheKeyMemo[this];
    if (cached != null && cached.$1 == h1 && cached.$2 == h2) {
      return cached.$3;
    }
    final String encoded = base64Url.encode(utf8.encode(jsonEncode(_toCacheKeyJson())));
    _cacheKeyMemo[this] = (h1, h2, encoded);
    return encoded;
  }

  String get filtersHash {
    final (int h1, int h2) = _mutableInputFingerprint();
    final (int, int, String)? cached = _filtersHashMemo[this];
    if (cached != null && cached.$1 == h1 && cached.$2 == h2) {
      return cached.$3;
    }
    final String encoded = base64Url.encode(utf8.encode(jsonEncode(toJson())));
    _filtersHashMemo[this] = (h1, h2, encoded);
    return encoded;
  }

  /// Zero-allocation 2-lane fingerprint over mutable list/map inputs (`filters`, `orderBy`, `startAfterFieldValues`),
  /// so memoized keys invalidate immediately if a caller mutates an input list in place.
  (int, int) _mutableInputFingerprint() {
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;

    void mix(int v) {
      h1 = ((h1 ^ v) * 16777619) & 0x7fffffff;
      h2 = (((h2 * 31) + v) ^ (v >> 16)) & 0x7fffffff;
    }

    void mixValue(Object? value) {
      if (value == null) {
        mix(1);
        return;
      }
      if (value is String || value is num || value is bool || value is DateTime || value is Enum) {
        mix(value.hashCode);
        return;
      }
      if (value is List) {
        mix(value.length ^ 0x4c495354);
        for (var i = 0; i < value.length; i++) {
          mixValue(value[i]);
        }
        return;
      }
      if (value is Iterable) {
        var count = 0;
        for (final Object? element in value) {
          count++;
          mixValue(element);
        }
        mix(count ^ 0x49544552);
        return;
      }
      if (value is Map) {
        mix(value.length ^ 0x4d415021);
        value.forEach((Object? k, Object? v) {
          mixValue(k);
          mixValue(v);
        });
        return;
      }
      mix(value.hashCode);
    }

    mix(filters.length);
    for (var i = 0; i < filters.length; i++) {
      final FirestoreFilter f = filters[i];
      mix(f.field.hashCode);
      mix(f.op.index);
      mixValue(f.value);
    }
    mix(orderBy.length);
    for (var i = 0; i < orderBy.length; i++) {
      final FirestoreOrderBy o = orderBy[i];
      mix(o.field.hashCode);
      mix(o.descending ? 1 : 0);
    }
    final List<Object?>? cursor = startAfterFieldValues;
    if (cursor != null) {
      mix(cursor.length ^ 0x43555253);
      for (var i = 0; i < cursor.length; i++) {
        mixValue(cursor[i]);
      }
    }
    return (h1, h2);
  }
}
