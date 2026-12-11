import 'dart:convert';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Things a user does with a wallpaper. The ranker turns these into weights,
/// like X's heavy ranker weighs predicted actions. [passedOver] is the wall
/// that lost a "This or that" round. [share], [folderAdd] and [scrolledPast] count only under the X 2026 rules.
enum TasteAction { open, favourite, download, set, lessLikeThis, passedOver, share, folderAdd, scrolledPast }

const Set<String> _noiseTerms = <String>{'community', 'general', 'wallpaper', 'wallpapers'};

/// Lowercase, de-duplicated descriptive terms of a wallpaper.
List<String> tasteTermsOf(WallpaperCore core, {List<String>? tags, List<String>? collections}) {
  return _normalizeTasteTerms(<String?>[core.category, ...?tags, ...?collections]);
}

List<String> _normalizeTasteTerms(Iterable<String?> rawTerms) {
  final Set<String> out = <String>{};
  for (final String? raw in rawTerms) {
    final String term = (raw ?? '').trim().toLowerCase();
    if (term.isNotEmpty && term.length <= 40 && !_noiseTerms.contains(term)) {
      out.add(term);
    }
  }
  return out.toList(growable: false);
}

final Map<String, List<String>> _feedTerms = <String, List<String>>{};
const int _feedTermsCap = 500;

/// Remembers terms the feed knew for a wall, such as the search query that
/// found it. Wallhaven and Pexels search results carry no tags, so without
/// this their signals would have nothing to learn from.
// ponytail: in-memory only, so a cold start forgets them until the next feed load.
void rememberFeedTerms(String fullUrl, List<String> terms) {
  final String key = fullUrl.trim().toLowerCase();
  if (key.isEmpty || terms.isEmpty) {
    return;
  }
  _feedTerms[key] = _normalizeTasteTerms(<String?>[...?_feedTerms.remove(key), ...terms]);
  if (_feedTerms.length > _feedTermsCap) {
    _feedTerms.remove(_feedTerms.keys.first);
  }
}

/// Who made a wallpaper: the creator email for Prism walls, else the author name.
String? tasteCreatorOf(WallpaperCore core) {
  final String creator = (core.authorEmail ?? core.authorName ?? '').trim().toLowerCase();
  return creator.isEmpty ? null : creator;
}

class TasteSignal {
  const TasteSignal({required this.action, required this.at, required this.terms, this.creator, this.wallKey});

  factory TasteSignal.forWallpaper(
    TasteAction action,
    WallpaperCore core, {
    List<String>? tags,
    List<String>? collections,
    DateTime? at,
  }) {
    final String url = core.fullUrl.trim().toLowerCase();
    final String key = url.isEmpty ? '${core.source.wireValue}:${core.id.trim().toLowerCase()}' : url;
    final List<String>? feedTerms = _feedTerms.remove(key);
    if (feedTerms != null) {
      _feedTerms[key] = feedTerms;
    }
    return TasteSignal(
      action: action,
      at: (at ?? DateTime.now()).toUtc(),
      terms: _normalizeTasteTerms(<String?>[
        ...tasteTermsOf(core, tags: tags, collections: collections),
        ...?feedTerms,
      ]),
      creator: tasteCreatorOf(core),
      wallKey: key,
    );
  }

  @visibleForTesting
  static void clearRememberedFeedTerms() => _feedTerms.clear();

  static TasteSignal? fromJson(Map<String, dynamic> json) {
    final TasteAction? action = TasteAction.values.asNameMap()[json['a']];
    final DateTime? at = DateTime.tryParse(json['t']?.toString() ?? '');
    final Object? terms = json['k'];
    if (action == null || at == null || terms is! List) {
      return null;
    }
    final List<String> normalizedTerms = _normalizeTasteTerms(terms.whereType<String>());
    final String creator = json['c']?.toString().trim().toLowerCase() ?? '';
    if (normalizedTerms.isEmpty && creator.isEmpty) {
      return null;
    }
    final String wallKey = json['w'] is String ? (json['w'] as String).trim().toLowerCase() : '';
    return TasteSignal(
      action: action,
      at: at.toUtc(),
      terms: normalizedTerms,
      creator: creator.isEmpty ? null : creator,
      wallKey: wallKey.isEmpty ? null : wallKey,
    );
  }

  final TasteAction action;
  final DateTime at;
  final List<String> terms;
  final String? creator;

  /// The canonical key of the wall, so the feed knows which walls the user acted on.
  final String? wallKey;

  Map<String, Object?> toJson() => <String, Object?>{
    'a': action.name,
    't': at.toIso8601String(),
    'k': terms,
    if (creator != null) 'c': creator,
    if (wallKey != null) 'w': wallKey,
  };
}

/// On-device log of recent [TasteSignal]s. Nothing leaves the device.
@lazySingleton
class TasteSignalStore {
  TasteSignalStore(this._settingsLocal);

  final SettingsLocalDataSource _settingsLocal;

  static const String _key = 'personalized_taste_signals_v1';
  static const String _seededKey = 'personalized_taste_seeded_v1';
  static const int _cap = 300;

  /// [TasteAction.scrolledPast] comes in bulk, so it may fill at most this many of the [_cap] places.
  static const int scrolledPastCap = 60;
  int _revision = 0;
  int _version = 0;
  String? _cachedRaw;
  List<TasteSignal>? _cachedSignals;
  late Future<void> _pendingWrite = Future<void>.value();

  int get revision => _revision;

  /// Monotonic mutation counter incremented on every write, clear, or external change to the underlying key.
  int get version {
    _syncExternalMutation();
    return _version;
  }

  void _syncExternalMutation() {
    final String raw = _settingsLocal.get<String>(_key, defaultValue: '');
    if (identical(raw, _cachedRaw)) return;
    if (_cachedRaw != null && raw != _cachedRaw) {
      _version++;
      _cachedSignals = null;
    }
    _cachedRaw = raw;
  }

  List<TasteSignal> read() {
    final String raw = _settingsLocal.get<String>(_key, defaultValue: '');
    if (_cachedSignals != null && identical(raw, _cachedRaw)) {
      return _cachedSignals!;
    }
    if (_cachedSignals != null && raw == _cachedRaw) {
      _cachedRaw = raw;
      return _cachedSignals!;
    }
    if (_cachedRaw != null && raw != _cachedRaw) {
      _version++;
    }
    _cachedRaw = raw;
    if (raw.isEmpty) {
      return _cachedSignals = const <TasteSignal>[];
    }
    try {
      final Object? decoded = json.decode(raw);
      if (decoded is! List) {
        return _cachedSignals = const <TasteSignal>[];
      }
      return _cachedSignals = List<TasteSignal>.unmodifiable(
        decoded
            .whereType<Map>()
            .map((e) => TasteSignal.fromJson(Map<String, dynamic>.from(e)))
            .whereType<TasteSignal>(),
      );
    } catch (_) {
      return _cachedSignals = const <TasteSignal>[];
    }
  }

  Future<void> record(TasteSignal signal) => recordAll(<TasteSignal>[signal]);

  Future<void> recordAll(List<TasteSignal> signals, {int? expectedRevision}) {
    final int revision = expectedRevision ?? _revision;
    return _enqueue(() async {
      if (revision != _revision) return;
      final List<TasteSignal> existing = read();
      final Set<String> signaled = <String>{
        for (final TasteSignal signal in existing)
          if (signal.wallKey case final String key) key,
      };
      final List<TasteSignal> all = <TasteSignal>[
        ...existing,
        for (final TasteSignal signal in signals)
          if ((signal.terms.isNotEmpty || signal.creator != null) &&
              (signal.action != TasteAction.scrolledPast || signal.wallKey == null || signaled.add(signal.wallKey!)))
            signal,
      ];
      final List<(int, TasteSignal)> ordered = all.indexed.toList()
        ..sort((a, b) {
          final int byTime = a.$2.at.compareTo(b.$2.at);
          return byTime == 0 ? a.$1.compareTo(b.$1) : byTime;
        });
      final int skippedCount = all.where((s) => s.action == TasteAction.scrolledPast).length;
      int skipDrops = skippedCount > scrolledPastCap ? skippedCount - scrolledPastCap : 0;
      final int overflow = all.length - _cap;
      if (overflow > skipDrops) skipDrops = overflow < skippedCount ? overflow : skippedCount;
      final List<TasteSignal> trimmed = <TasteSignal>[
        for (final (int, TasteSignal) entry in ordered)
          if (entry.$2.action != TasteAction.scrolledPast || skipDrops-- <= 0) entry.$2,
      ];
      final List<TasteSignal> kept = List<TasteSignal>.unmodifiable(
        trimmed.length > _cap ? trimmed.sublist(trimmed.length - _cap) : trimmed,
      );
      final String encoded = json.encode(kept.map((s) => s.toJson()).toList(growable: false));
      await _settingsLocal.set(_key, encoded);
      if (revision == _revision) {
        _cachedRaw = encoded;
        _cachedSignals = kept;
        _version++;
      }
    });
  }

  Future<void> _enqueue(Future<void> Function() write) {
    final Future<void> result = _pendingWrite.then((_) => write());
    _pendingWrite = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Walls with any signal: opened, saved, set, shared, hidden or already scrolled past.
  Set<String> signaledKeys() => <String>{
    for (final TasteSignal signal in read())
      if (signal.wallKey case final String key) key,
  };

  /// Seeding from older data (for example favourites) runs once per install.
  bool get isSeeded => _settingsLocal.get<bool>(_seededKey, defaultValue: false);

  Future<void> markSeeded() {
    final int revision = _revision;
    return _enqueue(() => revision == _revision ? _settingsLocal.set(_seededKey, true) : Future<void>.value());
  }

  /// [allowReseed] lets the next user seed from their own favourites (sign-out).
  /// Without it, a user who cleared their history is not re-learned from favourites.
  Future<void> clear({bool allowReseed = false}) {
    _revision++;
    _version++;
    _cachedRaw = null;
    _cachedSignals = null;
    _feedTerms.clear();
    return _enqueue(() async {
      try {
        await Future.wait<void>(<Future<void>>[
          _settingsLocal.delete(_key),
          _settingsLocal.set(_seededKey, !allowReseed),
        ]);
      } finally {
        _cachedRaw = null;
        _cachedSignals = null;
      }
    });
  }
}
