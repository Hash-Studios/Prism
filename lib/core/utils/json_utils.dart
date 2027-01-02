import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// Safely decodes JSON response body to [Map<String, dynamic>].
///
/// `jsonDecode` already yields fresh `Map<String, dynamic>` and `List<Object?>` nodes with string keys.
Map<String, dynamic> decodeJsonMap(String source) {
  final Object? decoded = jsonDecode(source);
  if (decoded is Map<String, dynamic>) {
    return decoded;
  }
  if (decoded is Map) {
    return _toMap(decoded);
  }
  throw FormatException('Expected JSON object', source);
}

/// Recursively normalizes cached or untyped maps to [Map<String, dynamic>].
/// Returns empty map if value is null or not a Map.
Map<String, dynamic> toJsonMap(Object? value) {
  if (value == null) return <String, dynamic>{};
  if (value is Map) {
    if (value is Map<String, dynamic> && _isNormalizedMap(value)) {
      return value;
    }
    return _toMap(value);
  }
  return <String, dynamic>{};
}

/// Converts [value] into something [jsonEncode] accepts: primitives pass through,
/// dates become UTC ISO strings, enums their name, collections recurse, the rest [Object.toString].
Object? toJsonSafe(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  if (value is DateTime) {
    return value.toUtc().toIso8601String();
  }
  if (value is Timestamp) {
    return value.toDate().toUtc().toIso8601String();
  }
  if (value is Enum) {
    return value.name;
  }
  if (value is List) {
    return List<Object?>.generate(value.length, (int i) => toJsonSafe(value[i]), growable: false);
  }
  if (value is Iterable) {
    return value.map(toJsonSafe).toList(growable: false);
  }
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    value.forEach((Object? key, Object? nested) {
      out[key is String ? key : key.toString()] = toJsonSafe(nested);
    });
    return out;
  }
  return value.toString();
}

bool _isNormalizedMap(Map<String, dynamic> map) {
  for (final Object? value in map.values) {
    if (value == null || value is String || value is num || value is bool) continue;
    if (value is Map) {
      if (value is! Map<String, dynamic> || !_isNormalizedMap(value)) return false;
    } else if (value is List) {
      if (!_isNormalizedList(value)) return false;
    }
  }
  return true;
}

bool _isNormalizedList(List<Object?> list) {
  for (var i = 0; i < list.length; i++) {
    final Object? value = list[i];
    if (value == null || value is String || value is num || value is bool) continue;
    if (value is Map) {
      if (value is! Map<String, dynamic> || !_isNormalizedMap(value)) return false;
    } else if (value is List) {
      if (!_isNormalizedList(value)) return false;
    }
  }
  return true;
}

Map<String, dynamic> _toMap(Map map) {
  final Map<String, dynamic> out = <String, dynamic>{};
  map.forEach((Object? key, Object? value) {
    out[key is String ? key : key.toString()] = _toJsonValue(value);
  });
  return out;
}

Object? _toJsonValue(Object? value) {
  if (value == null || value is String || value is num || value is bool) return value;
  if (value is Map) {
    if (value is Map<String, dynamic> && _isNormalizedMap(value)) return value;
    return _toMap(value);
  }
  if (value is List) {
    if (_isNormalizedList(value)) return value;
    return List<Object?>.generate(value.length, (int i) => _toJsonValue(value[i]));
  }
  return value;
}
