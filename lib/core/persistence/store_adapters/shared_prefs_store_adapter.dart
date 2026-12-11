import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/store_value_codec.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SharedPrefsStoreAdapter implements LocalStore {
  SharedPrefsStoreAdapter();

  SharedPreferences? _prefs;
  final Map<String, ({Object raw, Object? decoded})> _decodedCache = <String, ({Object raw, Object? decoded})>{};

  SharedPreferences get _requirePrefs {
    final resolved = _prefs;
    if (resolved == null) {
      throw StateError('SharedPrefsStoreAdapter used before init().');
    }
    return resolved;
  }

  @override
  bool get isReady => _prefs != null;

  @override
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _decodedCache.clear();
  }

  @override
  Object? get(String key) {
    final prefs = _requirePrefs;
    final Object? raw = prefs.get(key);
    if (raw == null) {
      _decodedCache.remove(key);
      return null;
    }
    final ({Object raw, Object? decoded})? cached = _decodedCache[key];
    if (cached != null && _rawEquals(cached.raw, raw)) {
      final Object? decoded = cached.decoded;
      if (_isImmutablePrimitive(decoded)) {
        return decoded;
      }
      return _cloneMutable(decoded);
    }
    // A value that a different writer saved without the codec (a bool or int) is returned as it is, so startup does not throw.
    final Object? decoded = raw is String ? StoreValueCodec.decode(raw) : raw;
    _decodedCache[key] = (raw: raw, decoded: decoded);
    if (_isImmutablePrimitive(decoded)) {
      return decoded;
    }
    return _cloneMutable(decoded);
  }

  @override
  Future<void> set(String key, Object? value) {
    final prefs = _requirePrefs;
    final String encoded = StoreValueCodec.encode(value);
    final Object? cached = _isImmutablePrimitive(value) ? value : toJsonSafe(value);
    final Future<bool> write = prefs.setString(key, encoded);
    _decodedCache[key] = (raw: encoded, decoded: cached);
    return _confirmWrite(write);
  }

  @override
  Future<void> delete(String key) {
    final prefs = _requirePrefs;
    final Future<bool> write = prefs.remove(key);
    _decodedCache.remove(key);
    return _confirmWrite(write);
  }

  @override
  Future<List<String>> keys() async {
    return _requirePrefs.getKeys().toList(growable: false);
  }

  @override
  Future<void> clearPrefix(String prefix) async {
    final prefs = _requirePrefs;
    final matchedKeys = prefs.getKeys().where((key) => key.startsWith(prefix)).toList(growable: false);
    if (matchedKeys.isEmpty) {
      return;
    }
    for (final key in matchedKeys) {
      _decodedCache.remove(key);
    }
    try {
      final results = await Future.wait<bool>(matchedKeys.map(prefs.remove));
      if (results.any((ok) => !ok)) {
        _decodedCache.clear();
        await prefs.reload();
        throw StateError('The device did not save the local data.');
      }
    } catch (_) {
      _decodedCache.clear();
      rethrow;
    }
  }

  @override
  Future<void> clearAll() {
    final prefs = _requirePrefs;
    final Future<bool> write = prefs.clear();
    _decodedCache.clear();
    return _confirmWrite(write);
  }

  Future<void> _confirmWrite(Future<bool> write) async {
    try {
      if (!await write) {
        _decodedCache.clear();
        await _requirePrefs.reload();
        throw StateError('The device did not save the local data.');
      }
    } catch (_) {
      _decodedCache.clear();
      rethrow;
    }
  }

  static bool _rawEquals(Object left, Object right) => identical(left, right) || left == right;

  static bool _isImmutablePrimitive(Object? value) =>
      value == null || value is String || value is bool || value is int || value is double;

  static Object? _cloneMutable(Object? value) {
    if (_isImmutablePrimitive(value)) {
      return value;
    }
    if (value is List<String>) {
      return List<String>.of(value);
    }
    if (value is List) {
      return List<Object?>.generate(value.length, (int i) => _cloneMutable(value[i]));
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries) entry.key.toString(): _cloneMutable(entry.value),
      };
    }
    return value;
  }
}
