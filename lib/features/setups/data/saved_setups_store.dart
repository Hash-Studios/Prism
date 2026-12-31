import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// The ids of the setups the signed-in user saved, newest first. Every heart in the app reads this list, so they agree.
@lazySingleton
class SavedSetupsStore extends ValueNotifier<List<String>> {
  SavedSetupsStore(this._repository) : super(const <String>[]);

  final SetupsRepository _repository;
  String _activeUid = '';
  String _loadedFor = '';
  int _generation = 0;
  Future<void>? _loading;

  /// What the user wants for each setup with a call in flight.
  final Map<String, bool> _wanted = <String, bool>{};

  /// Taps that already reached the server while the list was loading, so the older snapshot cannot drop them.
  final Map<String, bool> _settledDuringLoad = <String, bool>{};

  /// What the server's list said for a setup whose call was in flight when it loaded.
  final Map<String, bool> _listed = <String, bool>{};

  static String get _uid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  void _syncAccount(String uid) {
    if (uid == _activeUid) return;
    _generation++;
    _activeUid = uid;
    _loadedFor = '';
    _loading = null;
    _wanted.clear();
    _settledDuringLoad.clear();
    _listed.clear();
    if (value.isNotEmpty) value = const <String>[];
  }

  /// Loads the list once for each account. A guest has none.
  Future<void> ensureLoaded({bool force = false}) {
    final String uid = _uid;
    _syncAccount(uid);
    if (uid.isEmpty || (_loadedFor == uid && !force)) return Future<void>.value();
    final Future<void>? active = _loading;
    if (active != null) return active;
    final int gen = _generation;
    late final Future<void> load;
    load = _load(uid, gen).whenComplete(() {
      if (identical(_loading, load)) _loading = null;
    });
    return _loading = load;
  }

  Future<void> _load(String uid, int gen) async {
    _settledDuringLoad.clear();
    final List<String> ids = await _repository.savedIds(uid);
    if (gen != _generation || _uid != uid) return;
    _loadedFor = uid;
    // A tap made while the list loaded wins over it, even when its call already finished.
    final Map<String, bool> taps = <String, bool>{..._settledDuringLoad, ..._wanted};
    _settledDuringLoad.clear();
    for (final String id in _wanted.keys) {
      _listed[id] = ids.contains(id);
    }
    value = <String>[
      for (final MapEntry<String, bool> tap in taps.entries)
        if (tap.value && !ids.contains(tap.key)) tap.key,
      ...ids.where((String id) => taps[id] ?? true),
    ];
  }

  void _set(String id, bool saved, {int at = 0}) {
    final List<String> next = value.where((String other) => other != id).toList();
    if (saved) next.insert(at.clamp(0, next.length), id);
    value = next;
  }

  /// Changes the heart at once and tells the server. Taps during a call end in one more call with the last choice.
  /// False when the server refused; the heart then goes back.
  Future<bool> setSaved(String id, {required bool saved, required String surface}) async {
    final String uid = _uid;
    _syncAccount(uid);
    if (uid.isEmpty) return false;
    final int gen = _generation;
    final int place = value.indexOf(id);
    final bool before = place >= 0;
    if (before == saved && !_wanted.containsKey(id)) return true;
    _set(id, saved);
    final bool busy = _wanted.containsKey(id);
    _wanted[id] = saved;
    if (busy) return true;
    unawaited(analytics.track(SetupSavedEvent(setupId: id, saved: saved, surface: surface)));
    bool? sent;
    try {
      while (gen == _generation && _uid == uid && _wanted[id] != sent) {
        final bool next = _wanted[id]!;
        await _repository.setSaved(id, saved: next);
        sent = next;
        if (gen == _generation && _loading != null) _settledDuringLoad[id] = next;
      }
      return true;
    } catch (error, stackTrace) {
      logger.w('[Setups] save failed', error: error, stackTrace: stackTrace);
      if (gen == _generation && _uid == uid) _set(id, sent ?? _listed[id] ?? before, at: place);
      return false;
    } finally {
      if (gen == _generation) {
        _wanted.remove(id);
        _listed.remove(id);
      }
    }
  }
}
