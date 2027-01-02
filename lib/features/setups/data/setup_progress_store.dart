import 'dart:convert';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// How far the user is with copying one setup.
@immutable
class SetupProgress {
  const SetupProgress({
    required this.setupId,
    required this.name,
    required this.thumbUrl,
    required this.total,
    required this.done,
  });

  final String setupId;
  final String name;
  final String thumbUrl;
  final int total;

  /// The keys of the finished steps.
  final Set<String> done;

  bool get isFinished => done.length >= total;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': setupId,
    'name': name,
    'thumb': thumbUrl,
    'total': total,
    'done': done.toList(growable: false),
  };

  static SetupProgress? tryParse(Object? raw) {
    if (raw is! Map || raw['id'] is! String || raw['total'] is! int || raw['done'] is! List) return null;
    return SetupProgress(
      setupId: raw['id'] as String,
      name: raw['name'] is String ? raw['name'] as String : '',
      thumbUrl: raw['thumb'] is String ? raw['thumb'] as String : '',
      total: raw['total'] as int,
      done: (raw['done'] as List).whereType<String>().toSet(),
    );
  }
}

/// The checklists the user started, newest first. They stay on this phone: the steps are about this phone.
@lazySingleton
class SetupProgressStore extends ValueNotifier<List<SetupProgress>> {
  SetupProgressStore(this._settings) : super(_read(_settings));

  static const String settingsKey = 'setups.progress';
  static const int _limit = 20;

  final SettingsLocalDataSource _settings;

  static List<SetupProgress> _read(SettingsLocalDataSource settings) {
    try {
      final Object? raw = jsonDecode(settings.get<String>(settingsKey, defaultValue: '[]'));
      return raw is List ? raw.map(SetupProgress.tryParse).nonNulls.toList(growable: false) : const <SetupProgress>[];
    } catch (error) {
      logger.w('[Setups] progress unreadable, starting empty: ${error.runtimeType}');
      return const <SetupProgress>[];
    }
  }

  Set<String> doneOf(String setupId) =>
      value.where((SetupProgress p) => p.setupId == setupId).firstOrNull?.done ?? const <String>{};

  /// The newest checklist with a step done and a step left.
  SetupProgress? get unfinished => value.where((SetupProgress p) => p.done.isNotEmpty && !p.isFinished).firstOrNull;

  Future<void> save(SetupProgress progress) {
    value = <SetupProgress>[
      progress,
      ...value.where((SetupProgress p) => p.setupId != progress.setupId),
    ].take(_limit).toList(growable: false);
    return _settings.set(settingsKey, jsonEncode(<Object?>[for (final SetupProgress p in value) p.toJson()]));
  }
}
