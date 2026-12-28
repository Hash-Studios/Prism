import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/features/wallpaper_history/data/history_owner.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/applied_wallpaper.dart';
import 'package:Prism/logger/logger.dart';
import 'package:injectable/injectable.dart';

const int wallpaperHistoryLimit = 100;
const Duration wallpaperHistoryDedupeWindow = Duration(minutes: 1);

@lazySingleton
class WallpaperHistoryStore {
  WallpaperHistoryStore(this._settings);

  final SettingsLocalDataSource _settings;

  static WallpaperHistoryStore get instance => getIt<WallpaperHistoryStore>();

  OwnedHistory<AppliedWallpaper>? _cache;
  int _revision = 0;
  Future<void>? _writeTail;

  int get revision => _revision;

  List<AppliedWallpaper> items() => List<AppliedWallpaper>.unmodifiable(_load());

  /// The newest item that is on [target] now: its own target or `both`. Null when Prism set nothing there yet.
  AppliedWallpaper? currentFor(String target) => currentWallpaperFor(_load(), target);

  /// Saves [item] at the top and returns its id. The same wall set again on the same target within
  /// [wallpaperHistoryDedupeWindow] moves to the top instead of making a second row.
  Future<String> record(AppliedWallpaper item) async {
    final List<AppliedWallpaper> next = <AppliedWallpaper>[
      item,
      ..._load().where(
        (existing) =>
            !(existing.identity == item.identity &&
                existing.target == item.target &&
                item.appliedAt.difference(existing.appliedAt).abs() < wallpaperHistoryDedupeWindow),
      ),
    ];
    next.sort((a, b) => b.appliedAt.compareTo(a.appliedAt));
    await _save(next.length > wallpaperHistoryLimit ? next.sublist(0, wallpaperHistoryLimit) : next);
    return item.id;
  }

  Future<void> remove(String id) async {
    final List<AppliedWallpaper> current = _load();
    if (!current.any((item) => item.id == id)) return;
    await _save(current.where((item) => item.id != id).toList(growable: false));
  }

  Future<void> clear() => _save(const <AppliedWallpaper>[]);

  Future<void> _save(List<AppliedWallpaper> next) {
    final OwnedHistory<AppliedWallpaper> owned = _cache = OwnedHistory<AppliedWallpaper>(currentHistoryOwner(), next);
    _revision++;
    final String encoded = owned.encode((item) => item.toJson());
    final Future<void>? previous = _writeTail;
    final Future<void> result = previous == null
        ? _settings.set(PersistenceKeys.wallpaperHistoryItems, encoded)
        : previous.then((_) => _settings.set(PersistenceKeys.wallpaperHistoryItems, encoded));
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {}).whenComplete(() {
      if (identical(_writeTail, tail)) _writeTail = null;
    });
    _writeTail = tail;
    return result;
  }

  List<AppliedWallpaper> _load() => (_cache ??= _read()).itemsFor(currentHistoryOwner());

  OwnedHistory<AppliedWallpaper> _read() {
    try {
      return OwnedHistory.decode(
        _settings.get<String>(PersistenceKeys.wallpaperHistoryItems, defaultValue: ''),
        AppliedWallpaper.tryFromJson,
      );
    } catch (error, stackTrace) {
      logger.w('WallpaperHistoryStore: could not read history', error: error, stackTrace: stackTrace);
      return const OwnedHistory<AppliedWallpaper>(null, <AppliedWallpaper>[]);
    }
  }
}
