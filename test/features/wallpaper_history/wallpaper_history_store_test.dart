import 'dart:async';
import 'dart:convert';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _GatedFirstSetStore extends InMemoryLocalStore {
  final Completer<void> firstGate = Completer<void>();
  int _sets = 0;

  @override
  Future<void> set(String key, Object? value) async {
    if (_sets++ == 0) await firstGate.future;
    await super.set(key, value);
  }
}

AppliedWallpaper _item(String url, {String target = 'home', required DateTime at}) => AppliedWallpaper(
  id: '${at.microsecondsSinceEpoch}',
  source: 'prism',
  thumbnailUrl: url,
  fullUrl: url,
  target: target,
  appliedAt: at,
);

void main() {
  late InMemoryLocalStore backing;
  late WallpaperHistoryStore store;
  final DateTime t0 = DateTime.utc(2026, 1, 1, 12);

  setUp(() {
    backing = InMemoryLocalStore();
    store = WallpaperHistoryStore(SettingsLocalDataSource(backing));
  });

  test('starts empty', () {
    expect(store.items(), isEmpty);
  });

  test('canonical original identity survives persistence independently of the history row id', () async {
    await store.record(
      AppliedWallpaper(
        id: 'row',
        wallpaperId: 'canonical-wall',
        source: 'prism',
        thumbnailUrl: 'https://example.com/thumb.jpg',
        fullUrl: 'https://signed.example/original.jpg',
        target: 'home',
        appliedAt: t0,
      ),
    );
    final reloaded = WallpaperHistoryStore(SettingsLocalDataSource(backing)).items().single;
    expect(reloaded.id, 'row');
    expect(reloaded.wallpaperId, 'canonical-wall');
    expect(reloaded.source, 'prism');
  });

  test('keeps newest first', () async {
    await store.record(_item('a', at: t0));
    await store.record(_item('b', at: t0.add(const Duration(minutes: 5))));
    await store.record(_item('c', at: t0.add(const Duration(minutes: 10))));
    expect(store.items().map((i) => i.fullUrl), ['c', 'b', 'a']);
  });

  test('moves a repeat of the same url and target within one minute to the top instead of adding a row', () async {
    await store.record(_item('a', at: t0));
    await store.record(_item('b', at: t0.add(const Duration(seconds: 10))));
    final String id = await store.record(_item('a', at: t0.add(const Duration(seconds: 30))));
    expect(store.items().map((i) => i.fullUrl), ['a', 'b']);
    expect(store.items().first.id, id);
    expect(store.items().first.appliedAt, t0.add(const Duration(seconds: 30)));
  });

  test('record returns the id of the new row', () async {
    final String id = await store.record(_item('a', at: t0));
    expect(store.items().single.id, id);
  });

  test('keeps the same url on another target or after a minute', () async {
    await store.record(_item('a', at: t0));
    await store.record(_item('a', target: 'lock', at: t0.add(const Duration(seconds: 30))));
    await store.record(_item('a', at: t0.add(const Duration(minutes: 2))));
    expect(store.items(), hasLength(3));
  });

  test('caps the list at 100 and drops the oldest', () async {
    for (int i = 0; i < 105; i++) {
      await store.record(_item('wall$i', at: t0.add(Duration(minutes: 2 * i))));
    }
    final List<AppliedWallpaper> items = store.items();
    expect(items, hasLength(wallpaperHistoryLimit));
    expect(items.first.fullUrl, 'wall104');
    expect(items.last.fullUrl, 'wall5');
  });

  test('persists under the history key and survives a new store instance', () async {
    await store.record(_item('a', at: t0));
    expect(backing.data.containsKey(PersistenceKeys.settings(PersistenceKeys.wallpaperHistoryItems)), isTrue);
    final WallpaperHistoryStore reopened = WallpaperHistoryStore(SettingsLocalDataSource(backing));
    expect(reopened.items().single.fullUrl, 'a');
    expect(reopened.items().single.appliedAt.toUtc(), t0);
  });

  test('remove deletes one row and keeps the rest', () async {
    await store.record(_item('a', at: t0));
    await store.record(_item('b', at: t0.add(const Duration(minutes: 5))));
    await store.remove(store.items().last.id);
    expect(store.items().map((i) => i.fullUrl), ['b']);
    expect(WallpaperHistoryStore(SettingsLocalDataSource(backing)).items().map((i) => i.fullUrl), ['b']);
  });

  test('remove ignores an unknown id', () async {
    await store.record(_item('a', at: t0));
    await store.remove('missing');
    expect(store.items(), hasLength(1));
  });

  group('currentFor', () {
    test('is null before anything was set', () {
      expect(store.currentFor('home'), isNull);
      expect(store.currentFor('lock'), isNull);
    });

    test('is the newest row for the screen', () async {
      await store.record(_item('a', at: t0));
      await store.record(_item('b', target: 'lock', at: t0.add(const Duration(minutes: 5))));
      await store.record(_item('c', at: t0.add(const Duration(minutes: 10))));
      expect(store.currentFor('home')?.fullUrl, 'c');
      expect(store.currentFor('lock')?.fullUrl, 'b');
    });

    test('a both row counts for each screen until a newer row replaces it', () async {
      await store.record(_item('a', target: 'both', at: t0));
      expect(store.currentFor('home')?.fullUrl, 'a');
      expect(store.currentFor('lock')?.fullUrl, 'a');
      await store.record(_item('b', target: 'lock', at: t0.add(const Duration(minutes: 5))));
      expect(store.currentFor('home')?.fullUrl, 'a');
      expect(store.currentFor('lock')?.fullUrl, 'b');
    });
  });

  test('clear empties the list', () async {
    await store.record(_item('a', at: t0));
    await store.clear();
    expect(store.items(), isEmpty);
    expect(WallpaperHistoryStore(SettingsLocalDataSource(backing)).items(), isEmpty);
  });

  group('a list belongs to the account that made it', () {
    final PrismUsersV2 previous = app_state.prismUser;
    tearDown(() => app_state.prismUser = previous);
    WallpaperHistoryStore reopened() => WallpaperHistoryStore(SettingsLocalDataSource(backing));

    test('a guest or another account never sees it when sign-out could not clear it', () async {
      app_state.prismUser = profileUser(id: 'first');
      await store.record(_item('a', at: t0));

      app_state.prismUser = profileUser(id: '', loggedIn: false);
      expect(store.items(), isEmpty);
      expect(reopened().items(), isEmpty);
      app_state.prismUser = profileUser(id: 'second');
      expect(reopened().items(), isEmpty);
      app_state.prismUser = profileUser(id: 'first');
      expect(reopened().items(), hasLength(1));
    });

    test('a new wallpaper replaces the list of the last account', () async {
      app_state.prismUser = profileUser(id: 'first');
      await store.record(_item('a', at: t0));
      app_state.prismUser = profileUser(id: 'second');
      await store.record(_item('b', at: t0.add(const Duration(minutes: 5))));
      expect(reopened().items().single.fullUrl, 'b');
      app_state.prismUser = profileUser(id: 'first');
      expect(reopened().items(), isEmpty);
    });

    test("a guest's list goes along to the account, and a list from an older version stays", () async {
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await store.record(_item('a', at: t0));
      app_state.prismUser = profileUser(id: 'first');
      expect(reopened().items(), hasLength(1));

      await backing.set(
        PersistenceKeys.settings(PersistenceKeys.wallpaperHistoryItems),
        jsonEncode(<Object?>[_item('old', at: t0).toJson()]),
      );
      expect(reopened().items().single.fullUrl, 'old');
    });

    test('a slower record cannot overwrite a later clear on disk', () async {
      final _GatedFirstSetStore gated = _GatedFirstSetStore();
      final WallpaperHistoryStore gatedStore = WallpaperHistoryStore(SettingsLocalDataSource(gated));
      app_state.prismUser = profileUser(id: 'first');

      final Future<String> recording = gatedStore.record(_item('a', at: t0));
      final Future<void> clearing = gatedStore.clear();
      await Future<void>.delayed(Duration.zero);
      gated.firstGate.complete();
      await Future.wait(<Future<Object?>>[recording, clearing]);

      expect(WallpaperHistoryStore(SettingsLocalDataSource(gated)).items(), isEmpty);
    });
  });

  test('ignores corrupt stored data', () async {
    await backing.set(PersistenceKeys.settings(PersistenceKeys.wallpaperHistoryItems), 'not json');
    expect(store.items(), isEmpty);
    await backing.set(PersistenceKeys.settings(PersistenceKeys.wallpaperHistoryItems), '[1, {"id": "x"}]');
    expect(WallpaperHistoryStore(SettingsLocalDataSource(backing)).items(), isEmpty);
  });
}
