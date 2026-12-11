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
  });

  static final Expando<String> _filtersHashMemo = Expando<String>('FirestoreQuerySpec.filtersHash');
  static final Expando<String> _cacheKeyMemo = Expando<String>('FirestoreQuerySpec.cacheKey');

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

  Map<String, Object?> _cacheKeyJson() => <String, Object?>{
    'collection': collection,
    'filters': filters.map((f) => f.toJson()).toList(growable: false),
    'orderBy': orderBy.map((o) => o.toJson()).toList(growable: false),
    'limit': limit,
    'startAfterDocId': startAfterDocId,
    'startAfterFieldValues': startAfterFieldValues?.map(toJsonSafe).toList(growable: false),
    'isStream': isStream,
  };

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
  };

  /// Query identity key excluding [sourceTag], [cachePolicy], and [dedupeWindowMs] so callers issuing the exact same
  /// Firestore query share in-memory cache and in-flight deduplication.
  String get cacheKey => _cacheKeyMemo[this] ??= base64Url.encode(utf8.encode(jsonEncode(_cacheKeyJson())));

  String get filtersHash => _filtersHashMemo[this] ??= base64Url.encode(utf8.encode(jsonEncode(toJson())));
}
