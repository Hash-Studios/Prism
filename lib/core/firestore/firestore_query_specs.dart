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
    this.keepOnDevice = false,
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

  /// For a list of public walls that the app saves nowhere else: it stays on the Firestore with a disk copy, so it still
  /// shows offline. See `openPublicWallsFirestore`.
  final bool keepOnDevice;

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
    if (keepOnDevice) 'keepOnDevice': true,
  };

  Map<String, Object?> _toCacheKeyJson() => <String, Object?>{
    'collection': collection,
    'filters': filters.map((f) => f.toJson()).toList(growable: false),
    'orderBy': orderBy.map((o) => o.toJson()).toList(growable: false),
    'limit': limit,
    'startAfterDocId': startAfterDocId,
    'startAfterFieldValues': startAfterFieldValues?.map(toJsonSafe).toList(growable: false),
    if (keepOnDevice) 'keepOnDevice': true,
  };

  /// Structural query identity for in-memory caching and in-flight coalescing.
  /// Excludes telemetry and cache-policy metadata (`sourceTag`, `cachePolicy`, `dedupeWindowMs`, `isStream`)
  /// so identical queries from different features share cached entries and in-flight requests.
  String get cacheKey => base64Url.encode(utf8.encode(jsonEncode(_toCacheKeyJson())));

  String get filtersHash => base64Url.encode(utf8.encode(jsonEncode(toJson())));
}
