import 'dart:convert';
import 'dart:math';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:injectable/injectable.dart';

/// Remembers which wallpapers the home feed already showed, so the ranker can
/// fade them out (X's previously-seen filter and feedback fatigue).
@lazySingleton
class FeedImpressionStore {
  FeedImpressionStore(this._settingsLocal);

  final SettingsLocalDataSource _settingsLocal;

  static const String _key = 'personalized_feed_impressions_v1';
  static const String _hiddenKey = 'personalized_feed_hidden_v1';
  static const String _scrolledPastKey = 'personalized_feed_scrolled_past_v1';
  Future<void>? _scrolledPastWrite;
  static const int _cap = 800;
  static const int _hiddenCap = 2000;
  static const Duration _window = Duration(days: 14);
  int _revision = 0;
  int _version = 0;
  int _hiddenVersion = 0;
  String? _cachedImpressionsRaw;
  Map<String, _Impression>? _cachedImpressions;
  String? _cachedHiddenRaw;
  List<String>? _cachedHidden;
  String? _cachedScrolledPastRaw;
  Set<String>? _cachedScrolledPast;

  int get revision => _revision;

  /// Monotonic mutation counter incremented on every write, clear, or external change to the underlying keys.
  int get version {
    _syncExternalMutation();
    return _version;
  }

  /// Like [version], but only for hidden walls and a clear. Walls shown on screen do not change it.
  int get hiddenVersion {
    _syncExternalMutation();
    return _hiddenVersion;
  }

  void _syncExternalMutation() {
    final String impressionsRaw = _settingsLocal.get<String>(_key, defaultValue: '');
    if (!identical(impressionsRaw, _cachedImpressionsRaw)) {
      if (_cachedImpressionsRaw != null && impressionsRaw != _cachedImpressionsRaw) {
        _version++;
        _cachedImpressions = null;
      }
      _cachedImpressionsRaw = impressionsRaw;
    }
    final String hiddenRaw = _settingsLocal.get<String>(_hiddenKey, defaultValue: '');
    if (!identical(hiddenRaw, _cachedHiddenRaw)) {
      if (_cachedHiddenRaw != null && hiddenRaw != _cachedHiddenRaw) {
        _version++;
        _hiddenVersion++;
        _cachedHidden = null;
      }
      _cachedHiddenRaw = hiddenRaw;
    }
  }

  void _invalidateCaches() {
    _cachedImpressionsRaw = null;
    _cachedImpressions = null;
    _cachedHiddenRaw = null;
    _cachedHidden = null;
    _cachedScrolledPastRaw = null;
    _cachedScrolledPast = null;
  }

  /// A hidden wallpaper counts as shown this often, which removes it from the feed.
  static const int hiddenShows = 99;

  /// Key to times shown within the last 14 days. Hidden walls report [hiddenShows].
  Map<String, int> recentShows(DateTime now) {
    final DateTime cutoff = now.subtract(_window);
    return <String, int>{
      for (final MapEntry<String, _Impression> entry in _read().entries)
        if (entry.value.lastShown.isAfter(cutoff)) entry.key: entry.value.count,
      for (final String key in _readHidden()) key: hiddenShows,
    };
  }

  Future<void> recordShown(Iterable<String> keys, DateTime now, {int? expectedRevision}) {
    if (expectedRevision != null && expectedRevision != _revision) {
      return Future<void>.value();
    }
    final Map<String, _Impression> all = Map<String, _Impression>.of(_read());
    final DateTime cutoff = now.subtract(_window);
    for (final String key in keys) {
      final _Impression? old = all.remove(key);
      final int count = old == null || old.lastShown.isBefore(cutoff) ? 1 : min(old.count + 1, hiddenShows - 1);
      all[key] = _Impression(count, now);
    }
    return _write(all);
  }

  /// Hides are kept apart from impressions, so a busy feed never evicts them.
  Future<void> hide(String key, DateTime now) async {
    final int revision = _revision;
    final List<String> hidden = List<String>.of(_readHidden())
      ..remove(key)
      ..add(key);
    final List<String> kept = hidden.length > _hiddenCap ? hidden.sublist(hidden.length - _hiddenCap) : hidden;
    final String encoded = json.encode(kept);
    await _settingsLocal.set(_hiddenKey, encoded);
    if (revision == _revision) {
      _cachedHiddenRaw = encoded;
      _cachedHidden = kept;
      _version++;
      _hiddenVersion++;
    }
  }

  Future<void> unhide(String key) async {
    final int revision = _revision;
    final List<String> hidden = List<String>.of(_readHidden());
    if (!hidden.remove(key)) {
      return;
    }
    final String encoded = json.encode(hidden);
    await _settingsLocal.set(_hiddenKey, encoded);
    if (revision == _revision) {
      _cachedHiddenRaw = encoded;
      _cachedHidden = hidden;
      _version++;
      _hiddenVersion++;
    }
  }

  /// Keeps consumed feedback for as long as the corresponding impression is retained.
  Set<String> scrolledPastKeys(DateTime now) {
    final Set<String> stored = _readScrolledPast();
    if (stored.isEmpty) return <String>{};
    final Map<String, int> retained = recentShows(now);
    return <String>{
      for (final String key in stored)
        if (retained.containsKey(key)) key,
    };
  }

  Future<void> recordScrolledPast(
    Iterable<String> keys,
    DateTime now, {
    required int expectedRevision,
    bool Function()? isCurrent,
  }) {
    final Future<void> write = (_scrolledPastWrite ?? Future<void>.value()).then((_) async {
      if (_revision != expectedRevision || (isCurrent != null && !isCurrent())) return;
      final Map<String, int> retained = recentShows(now);
      final Set<String> all = <String>{...scrolledPastKeys(now), ...keys.where(retained.containsKey)};
      final String encoded = json.encode(all.toList(growable: false));
      await _settingsLocal.set(_scrolledPastKey, encoded);
      if (_revision == expectedRevision) {
        _cachedScrolledPastRaw = encoded;
        _cachedScrolledPast = all;
        _version++;
      }
    });
    _scrolledPastWrite = write.catchError((Object _) {});
    return write;
  }

  Future<void> clear() {
    _revision++;
    _version++;
    _hiddenVersion++;
    _invalidateCaches();
    final Future<void> clear = (_scrolledPastWrite ?? Future<void>.value()).then((_) async {
      try {
        await Future.wait<void>(<Future<void>>[
          _settingsLocal.delete(_key),
          _settingsLocal.delete(_hiddenKey),
          _settingsLocal.delete(_scrolledPastKey),
        ]);
      } finally {
        _invalidateCaches();
      }
    });
    _scrolledPastWrite = clear.catchError((Object _) {});
    return clear;
  }

  Set<String> _readScrolledPast() {
    final String raw = _settingsLocal.get<String>(_scrolledPastKey, defaultValue: '');
    if (_cachedScrolledPast != null && identical(raw, _cachedScrolledPastRaw)) {
      return _cachedScrolledPast!;
    }
    if (_cachedScrolledPast != null && raw == _cachedScrolledPastRaw) {
      _cachedScrolledPastRaw = raw;
      return _cachedScrolledPast!;
    }
    _cachedScrolledPastRaw = raw;
    if (raw.isEmpty) {
      return _cachedScrolledPast = const <String>{};
    }
    try {
      final Object? decoded = json.decode(raw);
      return _cachedScrolledPast = decoded is List ? decoded.whereType<String>().toSet() : const <String>{};
    } catch (_) {
      return _cachedScrolledPast = const <String>{};
    }
  }

  List<String> _readHidden() {
    final String raw = _settingsLocal.get<String>(_hiddenKey, defaultValue: '');
    if (_cachedHidden != null && identical(raw, _cachedHiddenRaw)) {
      return _cachedHidden!;
    }
    if (_cachedHidden != null && raw == _cachedHiddenRaw) {
      _cachedHiddenRaw = raw;
      return _cachedHidden!;
    }
    if (_cachedHiddenRaw != null && raw != _cachedHiddenRaw) {
      _version++;
      _hiddenVersion++;
    }
    _cachedHiddenRaw = raw;
    if (raw.isEmpty) {
      return _cachedHidden = const <String>[];
    }
    try {
      final Object? decoded = json.decode(raw);
      return _cachedHidden = decoded is List ? decoded.whereType<String>().toList(growable: false) : const <String>[];
    } catch (_) {
      return _cachedHidden = const <String>[];
    }
  }

  Map<String, _Impression> _read() {
    final String raw = _settingsLocal.get<String>(_key, defaultValue: '');
    if (_cachedImpressions != null && identical(raw, _cachedImpressionsRaw)) {
      return _cachedImpressions!;
    }
    if (_cachedImpressions != null && raw == _cachedImpressionsRaw) {
      _cachedImpressionsRaw = raw;
      return _cachedImpressions!;
    }
    if (_cachedImpressionsRaw != null && raw != _cachedImpressionsRaw) {
      _version++;
    }
    _cachedImpressionsRaw = raw;
    if (raw.isEmpty) {
      return _cachedImpressions = const <String, _Impression>{};
    }
    try {
      final Object? decoded = json.decode(raw);
      if (decoded is! Map) {
        return _cachedImpressions = const <String, _Impression>{};
      }
      final Map<String, _Impression> out = <String, _Impression>{};
      decoded.forEach((key, value) {
        if (key is String && value is List && value.length == 2 && value[0] is int && value[1] is int) {
          final int count = value[0] as int;
          final int timestampMinutes = value[1] as int;
          if (count < 0 || timestampMinutes < -144000000000 || timestampMinutes > 144000000000) {
            return;
          }
          out[key] = _Impression(count, DateTime.fromMillisecondsSinceEpoch(timestampMinutes * 60000, isUtc: true));
        }
      });
      return _cachedImpressions = out;
    } catch (_) {
      return _cachedImpressions = const <String, _Impression>{};
    }
  }

  Future<void> _write(Map<String, _Impression> all) async {
    final int revision = _revision;
    final List<MapEntry<String, _Impression>> entries = all.entries.toList()
      ..sort((a, b) => a.value.lastShown.compareTo(b.value.lastShown));
    final Iterable<MapEntry<String, _Impression>> kept = entries.length > _cap
        ? entries.skip(entries.length - _cap)
        : entries;
    final Map<String, List<int>> wire = <String, List<int>>{};
    final Map<String, _Impression> cached = <String, _Impression>{};
    for (final MapEntry<String, _Impression> entry in kept) {
      final int timestampMinutes = entry.value.lastShown.millisecondsSinceEpoch ~/ 60000;
      wire[entry.key] = <int>[entry.value.count, timestampMinutes];
      cached[entry.key] = _Impression(
        entry.value.count,
        DateTime.fromMillisecondsSinceEpoch(timestampMinutes * 60000, isUtc: true),
      );
    }
    final String encoded = json.encode(wire);
    await _settingsLocal.set(_key, encoded);
    if (revision == _revision) {
      _cachedImpressionsRaw = encoded;
      _cachedImpressions = cached;
      _version++;
    }
  }
}

class _Impression {
  const _Impression(this.count, this.lastShown);

  final int count;
  final DateTime lastShown;
}
