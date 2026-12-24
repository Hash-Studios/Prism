import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';

class PersistenceMigrationRunner {
  const PersistenceMigrationRunner._();

  static Future<void> run(LocalStore store) async {
    final version = (store.get(PersistenceKeys.schemaVersion) as int?) ?? 0;
    if (version < 3) {
      await _migrateToV3(store);
    }
    if (version < 4) {
      await _migrateToV4(store);
    }
  }

  /// v→3: consolidate per-item favorite keys into set-based keys, and remove
  /// stale large-payload keys from SharedPreferences (feed cache, icon cache,
  /// notifications — these now live in JSON files via LazyFileCache).
  static Future<void> _migrateToV3(LocalStore store) async {
    final allKeys = await store.keys();

    // Consolidate wall favorites: favorites.walls.<scope>.<itemId> → set key
    final wallKeys = allKeys.where((k) => k.startsWith(PersistenceKeys.favoritesWallPrefix)).toList();
    final wallsByScope = <String, Set<String>>{};
    for (final key in wallKeys) {
      // Key format: favorites.walls.<scope>.<itemId>
      // Skip the new set-based keys (contain '__set.')
      if (key.contains('__set.')) continue;
      final withoutPrefix = key.substring(PersistenceKeys.favoritesWallPrefix.length);
      final dotIndex = withoutPrefix.indexOf('.');
      if (dotIndex < 0) continue;
      final scope = withoutPrefix.substring(0, dotIndex);
      final itemId = withoutPrefix.substring(dotIndex + 1);
      wallsByScope.putIfAbsent(scope, () => <String>{}).add(itemId);
    }
    if (wallsByScope.isNotEmpty) {
      await Future.wait(
        wallsByScope.entries.map((entry) {
          final setKey = PersistenceKeys.favoritesWallSet(entry.key);
          final existing = store.get(setKey);
          final existingSet = existing is List ? Set<String>.from(existing.cast<String>()) : <String>{};
          existingSet.addAll(entry.value);
          return store.set(setKey, existingSet.toList(growable: false));
        }),
      );
    }

    // Delete all old per-item wall favorite keys and stale large-payload keys in parallel.
    // Large payloads now live in JSON files via DurableJsonStore / LazyFileCache.
    await Future.wait(<Future<void>>[
      for (final key in wallKeys)
        if (!key.contains('__set.')) store.delete(key),
      store.clearPrefix(PersistenceKeys.cacheFeedPrefix),
      store.delete(PersistenceKeys.cacheIconsAppsPayload),
      store.delete(PersistenceKeys.cacheIconsAppsUpdatedAtUtc),
      store.delete(PersistenceKeys.notificationsItems),
    ]);

    // Stamp the new schema version after all deletes succeed.
    await Future.wait(<Future<void>>[
      store.set(PersistenceKeys.schemaVersion, 3),
      store.set(PersistenceKeys.schemaMigratedAtUtc, DateTime.now().toUtc().toIso8601String()),
    ]);
  }

  static Future<void> _migrateToV4(LocalStore store) async {
    await store.clearPrefix(PersistenceKeys.favoritesSetupPrefix);
    await Future.wait(<Future<void>>[
      store.set(PersistenceKeys.schemaVersion, 4),
      store.set(PersistenceKeys.schemaMigratedAtUtc, DateTime.now().toUtc().toIso8601String()),
    ]);
  }
}
