import 'dart:convert';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:injectable/injectable.dart';

/// Persists [First48hRitualState] locally on this device using [SettingsLocalDataSource].
@lazySingleton
class First48hRitualStore {
  First48hRitualStore(this._settingsLocal);

  final SettingsLocalDataSource _settingsLocal;

  First48hRitualState read() {
    if (!_settingsLocal.isOpen) return First48hRitualState.initial();
    final String raw = _settingsLocal.get<String>(PersistenceKeys.first48hRitualState, defaultValue: '');
    if (raw.trim().isEmpty) return First48hRitualState.initial();
    try {
      final Object? decoded = jsonDecode(raw);
      return First48hRitualState.fromJson(decoded);
    } on FormatException {
      return First48hRitualState.initial();
    }
  }

  Future<void> write(First48hRitualState state) async {
    if (!_settingsLocal.isOpen) return;
    await _settingsLocal.set(PersistenceKeys.first48hRitualState, jsonEncode(state.toJson()));
  }

  Future<void> clear() async {
    if (!_settingsLocal.isOpen) return;
    await _settingsLocal.delete(PersistenceKeys.first48hRitualState);
  }
}
