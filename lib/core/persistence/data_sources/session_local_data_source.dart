import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
class SessionLocalDataSource {
  SessionLocalDataSource(this._store);

  final LocalStore _store;
  Future<void> _writeTail = Future<void>.value();
  int _revision = 0;
  Object? _lastValidatedRaw;
  int _lastValidatedRevision = -1;
  Map<String, dynamic>? _lastValidatedMap;
  static const String _corruptSessionPayloadKey = 'session.current_user.corrupt_payload';

  PrismUsersV2 readCurrentUser() {
    final int revision = _revision;
    final Object? raw = _store.get(PersistenceKeys.sessionCurrentUser);
    if (raw is Map) {
      if (revision == _lastValidatedRevision && identical(raw, _lastValidatedRaw) && _lastValidatedMap != null) {
        return PrismUsersV2.fromJson(_lastValidatedMap!);
      }
      final map = toJsonMap(raw);
      try {
        final PrismUsersV2 user = PrismUsersV2.fromJson(map);
        // Self-heal any stale or partially malformed payloads by rewriting
        // a normalized representation only when it actually differs.
        final normalized = user.toJson();
        if (!_jsonEquals(map, normalized)) {
          unawaited(_repair(revision, () => _store.set(PersistenceKeys.sessionCurrentUser, normalized)));
        } else {
          _lastValidatedRaw = raw;
          _lastValidatedRevision = revision;
          _lastValidatedMap = map;
        }
        return user;
      } catch (_) {
        unawaited(
          _repair(revision, () async {
            await _store.set(_corruptSessionPayloadKey, map);
            if (revision != _revision) return;
            await _store.delete(PersistenceKeys.sessionCurrentUser);
          }),
        );
        return createGuestPrismUser();
      }
    }
    return createGuestPrismUser();
  }

  static bool _jsonEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry<Object?, Object?> entry in a.entries) {
        if (!b.containsKey(entry.key) || !_jsonEquals(entry.value, b[entry.key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (int i = 0; i < a.length; i++) {
        if (!_jsonEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  Future<void> writeCurrentUser(PrismUsersV2 user) {
    final payload = user.toJson();
    return _mutate(() => _store.set(PersistenceKeys.sessionCurrentUser, payload));
  }

  Future<void> _repair(int revision, Future<void> Function() repair) async {
    try {
      await _serialize(() async {
        if (revision == _revision) await repair();
      });
    } catch (_) {
      // Read repair is best-effort. Keep the saved session if persistence fails.
    }
  }

  Future<void> clearCurrentUser() {
    return _mutate(() => _store.delete(PersistenceKeys.sessionCurrentUser));
  }

  Future<void> _mutate(Future<void> Function() mutation) {
    _revision++;
    _lastValidatedRaw = null;
    _lastValidatedMap = null;
    _lastValidatedRevision = -1;
    return _serialize(() async {
      try {
        await mutation();
      } finally {
        // A read made while this mutation was pending saw the old session.
        _revision++;
      }
    });
  }

  Future<void> _serialize(Future<void> Function() operation) {
    final Future<void> result = _writeTail.then((_) => operation());
    _writeTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
