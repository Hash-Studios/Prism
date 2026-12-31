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
  String _loadedFor = '';
  Future<void>? _loading;

  /// What the user wants for each setup with a call in flight.
  final Map<String, bool> _wanted = <String, bool>{};

  static String get _uid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  /// Loads the list once for each account. A guest has none.
  Future<void> ensureLoaded({bool force = false}) {
    final String uid = _uid;
    if (uid != _loadedFor) {
      _loadedFor = '';
      _loading = null;
      if (value.isNotEmpty) value = const <String>[];
    }
    if (uid.isEmpty || (_loadedFor == uid && !force)) return Future<void>.value();
    return _loading ??= _load(uid).whenComplete(() => _loading = null);
  }

  Future<void> _load(String uid) async {
    final List<String> ids = await _repository.savedIds(uid);
    if (_uid != uid) return;
    _loadedFor = uid;
    // A tap made while the list loaded wins over it.
    value = <String>[
      for (final MapEntry<String, bool> tap in _wanted.entries)
        if (tap.value && !ids.contains(tap.key)) tap.key,
      ...ids.where((String id) => _wanted[id] ?? true),
    ];
  }

  void _set(String id, bool saved) => value = <String>[if (saved) id, ...value.where((String other) => other != id)];

  /// Changes the heart at once and tells the server. Taps during a call end in one more call with the last choice.
  /// False when the server refused; the heart then goes back.
  Future<bool> setSaved(String id, {required bool saved, required String surface}) async {
    final String uid = _uid;
    if (uid.isEmpty) return false;
    final bool before = value.contains(id);
    if (before == saved && !_wanted.containsKey(id)) return true;
    _set(id, saved);
    final bool busy = _wanted.containsKey(id);
    _wanted[id] = saved;
    if (busy) return true;
    unawaited(analytics.track(SetupSavedEvent(setupId: id, saved: saved, surface: surface)));
    bool? sent;
    try {
      while (_wanted[id] != sent) {
        final bool next = _wanted[id]!;
        await _repository.setSaved(id, saved: next);
        sent = next;
      }
      return true;
    } catch (error, stackTrace) {
      logger.w('[Setups] save failed', error: error, stackTrace: stackTrace);
      if (_uid == uid) _set(id, sent ?? before);
      return false;
    } finally {
      _wanted.remove(id);
    }
  }
}
