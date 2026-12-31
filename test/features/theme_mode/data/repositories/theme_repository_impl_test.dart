import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/theme_mode/data/legacy_themes.dart';
import 'package:Prism/features/theme_mode/data/repositories/theme_repository_impl.dart';
import 'package:Prism/features/theme_mode/domain/entities/theme_preferences.dart';
import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/theme/prism_theme_options.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_firestore_client.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../../../support/profile_user_fixture.dart';

class _ThrowingReadStore extends InMemoryLocalStore {
  @override
  Object? get(String key) => throw StateError('read failed');
}

class _FailOnceSetStore extends InMemoryLocalStore {
  String? failKey;

  @override
  Future<void> set(String key, Object? value) async {
    if (key == failKey) {
      failKey = null;
      throw StateError('write failed for $key');
    }
    await super.set(key, value);
  }
}

class _FailingAccountReadFirestoreClient extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => throw StateError('account read failed');
}

/// Holds the first write of [gatedKey] until [release], so a test can start another operation while one waits.
class _GatedSetStore extends InMemoryLocalStore {
  _GatedSetStore(this.gatedKey);

  final String gatedKey;
  final Completer<void> gate = Completer<void>();
  final Completer<void> waiting = Completer<void>();

  void release() => gate.complete();

  @override
  Future<void> set(String key, Object? value) async {
    if (key == gatedKey && !waiting.isCompleted) {
      waiting.complete();
      await gate.future;
    }
    await super.set(key, value);
  }
}

/// Holds the account read until [release], so a test can change the theme while a sync waits on the network.
class _GatedAccountReadFirestoreClient extends FakeFirestoreClient {
  final Completer<void> gate = Completer<void>();
  final Completer<void> reading = Completer<void>();

  void release() => gate.complete();

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    reading.complete();
    await gate.future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

/// The `usersv2/{uid}.themePrefs` wire shape.
Map<String, Object> _accountCopy({
  String mode = 'light',
  String lightId = 'kLCoffee',
  int lightAccent = 0xffc19439,
  String darkId = 'kDAMOLED',
  int darkAccent = 0xffffffff,
  required int changedAt,
}) => <String, Object>{
  'mode': mode,
  'lightThemeId': lightId,
  'lightAccent': lightAccent,
  'darkThemeId': darkId,
  'darkAccent': darkAccent,
  'changedAt': changedAt,
};

void main() {
  late InMemoryLocalStore store;
  late FakeFirestoreClient firestore;
  late ThemeRepositoryImpl repository;

  setUp(() {
    store = InMemoryLocalStore();
    firestore = FakeFirestoreClient();
    repository = ThemeRepositoryImpl(SettingsLocalDataSource(store), firestore);
    CoinsService.instance.inventoryNotifier.value = Inventory.empty;
  });

  tearDown(() {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    CoinsService.instance.inventoryNotifier.value = Inventory.empty;
  });

  test('returns the default themes and mode when nothing is stored', () async {
    final preferences = (await repository.load()).data!;
    final light = preferences.light;
    final dark = preferences.dark;

    expect(light.themeId, 'kLFrost White');
    expect(light.accentColorValue, 0xffe57697);
    expect(dark.themeId, 'kDMaterial Dark');
    expect(dark.accentColorValue, 0xffe57697);
    expect(preferences.mode, ThemeMode.system);
  });

  test('the first read stores the selected themes as legacy themes and later reads keep them', () async {
    store.data['settings.lightThemeID'] = 'kLRose';
    store.data['settings.darkThemeID'] = 'kDOlive';

    repository.readSync();
    await repository.update(lightThemeId: 'kLCoffee', darkThemeId: 'kDSky');
    repository.readSync();

    expect(store.data['settings.$legacyThemesSettingsKey'], 'kLRose,kDOlive');
    expect(readLegacyThemes(SettingsLocalDataSource(store)), <String>{'kLRose', 'kDOlive'});
  });

  test('an update before any read still records the themes that were selected before it', () async {
    store.data['settings.lightThemeID'] = 'kLRose';

    await repository.update(lightThemeId: 'kLCoffee');

    expect(readLegacyThemes(SettingsLocalDataSource(store)), <String>{'kLRose', 'kDMaterial Dark'});
  });

  test('without legacy themes nothing is grandfathered', () {
    expect(readLegacyThemes(SettingsLocalDataSource(store)), isEmpty);
  });

  test('setLightTheme stores the theme id and its default accent', () async {
    final result = await repository.update(lightThemeId: 'kLCoffee');

    expect(result.data!.light.themeId, 'kLCoffee');
    expect(result.data!.light.accentColorValue, 0xffc19439);
    expect(store.data['settings.lightThemeID'], 'kLCoffee');
    expect(store.data['settings.lightAccent'], 0xffc19439);
  });

  test('changing the theme keeps an accent the user picked', () async {
    await repository.update(lightAccentColorValue: 0xff123456);
    final result = await repository.update(lightThemeId: 'kLCoffee');

    expect(result.data!.light.themeId, 'kLCoffee');
    expect(result.data!.light.accentColorValue, 0xff123456);
  });

  test('changing the theme resets an accent that still equals the old theme default', () async {
    await repository.update(darkThemeId: 'kDOlive');
    final result = await repository.update(darkThemeId: 'kDSky');

    expect(result.data!.dark.accentColorValue, 0xff2d6079);
  });

  test('setDarkTheme gives AMOLED a white default accent', () async {
    final result = await repository.update(darkThemeId: 'kDAMOLED');

    expect(result.data!.dark.accentColorValue, 0xffffffff);
    expect(store.data['settings.darkThemeID'], 'kDAMOLED');
  });

  test('a stored black accent on AMOLED reads as the new default and is written back once', () async {
    await store.set('settings.darkThemeID', 'kDAMOLED');
    await store.set('settings.darkAccent', 0xff000000);

    final preferences = (await repository.load()).data!;

    expect(preferences.dark.accentColorValue, 0xffffffff);
    expect(store.data['settings.darkAccent'], 0xffffffff);
  });

  test('a stored black accent on AMOLED does not carry over to the next dark theme', () async {
    await store.set('settings.darkThemeID', 'kDAMOLED');
    await store.set('settings.darkAccent', 0xff000000);

    final result = await repository.update(darkThemeId: 'kDOlive');

    expect(result.data!.dark.accentColorValue, 0xff767b45);
  });

  test('a custom accent on AMOLED is left alone', () async {
    await store.set('settings.darkThemeID', 'kDAMOLED');
    await store.set('settings.darkAccent', 0xff123456);

    expect((await repository.load()).data!.dark.accentColorValue, 0xff123456);
    expect(store.data['settings.darkAccent'], 0xff123456);
  });

  test('readSync returns the stored selection without waiting', () async {
    await store.set('settings.lightThemeID', 'kLCoffee');
    await store.set('settings.themeMode', 'Light');

    final preferences = repository.readSync();

    expect(preferences.light.themeId, 'kLCoffee');
    expect(preferences.mode, ThemeMode.light);
  });

  test('an unknown theme id falls back to the default accent', () async {
    final result = await repository.update(lightThemeId: 'kLUnknown');

    expect(result.data!.light.themeId, 'kLUnknown');
    expect(result.data!.light.accentColorValue, 0xffe57697);
  });

  test('setLightAccent and setDarkAccent store only the accent', () async {
    await repository.update(lightAccentColorValue: 0xff123456);
    await repository.update(darkAccentColorValue: 0xff654321);

    expect(store.data['settings.lightAccent'], 0xff123456);
    expect(store.data['settings.darkAccent'], 0xff654321);
    expect(store.data.containsKey('settings.lightThemeID'), isFalse);
  });

  test('setThemeMode stores the label saved by earlier app versions', () async {
    await repository.update(mode: ThemeMode.system);
    expect(store.data['settings.themeMode'], 'System');

    await repository.update(mode: ThemeMode.light);
    expect(store.data['settings.themeMode'], 'Light');
    expect((await repository.load()).data!.mode, ThemeMode.light);
  });

  test('getThemeMode reads stored labels and treats an unknown label as dark', () async {
    await store.set('settings.themeMode', 'System');
    expect((await repository.load()).data!.mode, ThemeMode.system);

    await store.set('settings.themeMode', 'Purple');
    expect((await repository.load()).data!.mode, ThemeMode.dark);
  });

  test('read errors map to CacheFailure', () async {
    final failing = ThemeRepositoryImpl(SettingsLocalDataSource(_ThrowingReadStore()), firestore);

    expect((await failing.load()).failure, isA<CacheFailure>());
  });

  test('update while signed in writes the choice and its change time to the account', () async {
    app_state.prismUser = profileUser();

    await repository.update(lightThemeId: 'kLCoffee', darkThemeId: 'kDOlive', mode: ThemeMode.light);
    await repository.flushPendingPush();

    expect(firestore.writes.single.op, 'update');
    expect(firestore.writes.single.collection, FirebaseCollections.usersV2);
    expect(firestore.writes.single.id, 'u1');
    expect(firestore.writes.single.data, <String, Object?>{
      'themePrefs': <String, Object?>{
        'mode': 'light',
        'lightThemeId': 'kLCoffee',
        'lightAccent': 0xffc19439,
        'darkThemeId': 'kDOlive',
        'darkAccent': 0xff767b45,
        'changedAt': store.data['settings.theme.changed_at'],
      },
    });
  });

  test('update as a guest writes nothing to the account but stores the change time', () async {
    app_state.prismUser = profileUser(loggedIn: false);

    await repository.update(lightThemeId: 'kLCoffee');
    await pumpEventQueue();

    expect(firestore.writes, isEmpty);
    expect(store.data['settings.theme.changed_at'], isA<int>());
  });

  test('sync applies a newer account copy of free themes and emits it', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(changedAt: 1000)},
    };
    final List<ThemePreferences> emitted = <ThemePreferences>[];
    final StreamSubscription<ThemePreferences> subscription = repository.accountChanges.listen(emitted.add);
    addTearDown(subscription.cancel);

    await repository.syncWithAccount('u1');
    await pumpEventQueue();

    final ThemePreferences applied = repository.readSync();
    expect(applied.light.themeId, 'kLCoffee');
    expect(applied.light.accentColorValue, 0xffc19439);
    expect(applied.dark.themeId, 'kDAMOLED');
    expect(applied.dark.accentColorValue, 0xffffffff);
    expect(applied.mode, ThemeMode.light);
    expect(emitted.single.light.themeId, 'kLCoffee');
    expect(emitted.single.mode, ThemeMode.light);
    expect(store.data['settings.theme.changed_at'], 1000);
    expect(firestore.writes, isEmpty);
  });

  test('a second sync with the same account copy changes nothing and writes nothing', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: 'kDOlive', darkAccent: 0xff767b45, changedAt: 1000)},
    };

    await repository.syncWithAccount('u1');
    await repository.syncWithAccount('u1');

    final ThemePreferences applied = repository.readSync();
    expect(applied.light.themeId, 'kLCoffee');
    expect(applied.dark.themeId, 'kDMaterial Dark');
    expect(store.data['settings.theme.changed_at'], 1000);
    expect(firestore.writes, isEmpty);
  });

  test('sync keeps the local dark theme and accent when this device does not own the account dark theme', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: 'kDOlive', darkAccent: 0xff767b45, changedAt: 1000)},
    };
    store.data['settings.darkThemeID'] = 'kDAMOLED';
    store.data['settings.darkAccent'] = 0xff123456;

    await repository.syncWithAccount('u1');

    final ThemePreferences applied = repository.readSync();
    expect(applied.dark.themeId, 'kDAMOLED');
    expect(applied.dark.accentColorValue, 0xff123456);
    expect(applied.light.themeId, 'kLCoffee');
    expect(applied.mode, ThemeMode.light);
  });

  test('sync applies the account dark theme once this device owns it', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: 'kDOlive', darkAccent: 0xff767b45, changedAt: 1000)},
    };
    store.data['settings.darkThemeID'] = 'kDAMOLED';
    store.data['settings.darkAccent'] = 0xff123456;
    CoinsService.instance.inventoryNotifier.value = const Inventory(owned: <String>{'theme_olive'});

    await repository.syncWithAccount('u1');

    final ThemePreferences applied = repository.readSync();
    expect(applied.dark.themeId, 'kDOlive');
    expect(applied.dark.accentColorValue, 0xff767b45);
  });

  test('sync never turns the account paid theme into a legacy theme', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: 'kDOlive', darkAccent: 0xff767b45, changedAt: 1000)},
    };
    CoinsService.instance.inventoryNotifier.value = const Inventory(owned: <String>{'theme_olive'});

    await repository.syncWithAccount('u1');

    expect(repository.readSync().dark.themeId, 'kDOlive');
    expect(readLegacyThemes(SettingsLocalDataSource(store)), <String>{'kLFrost White', 'kDMaterial Dark'});
  });

  test('sync uploads the local choice when it changed after the account copy', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{'themePrefs': _accountCopy(changedAt: 1000)},
    };
    store.data['settings.lightThemeID'] = 'kLCoffee';
    store.data['settings.lightAccent'] = 0xffc19439;
    store.data['settings.darkThemeID'] = 'kDAMOLED';
    store.data['settings.darkAccent'] = 0xffffffff;
    store.data['settings.themeMode'] = 'Dark';
    store.data['settings.theme.changed_at'] = 2000;

    await repository.syncWithAccount('u1');

    expect(firestore.writes.single.op, 'update');
    expect(firestore.writes.single.data, <String, Object?>{
      'themePrefs': <String, Object?>{
        'mode': 'dark',
        'lightThemeId': 'kLCoffee',
        'lightAccent': 0xffc19439,
        'darkThemeId': 'kDAMOLED',
        'darkAccent': 0xffffffff,
        'changedAt': 2000,
      },
    });
    expect(store.data['settings.theme.changed_at'], 2000);
  });

  test('sync uploads a local change when the account has no copy', () async {
    app_state.prismUser = profileUser(loggedIn: false);
    await repository.update(lightThemeId: 'kLCoffee', mode: ThemeMode.light);
    app_state.prismUser = profileUser();

    await repository.syncWithAccount('u1');

    expect(firestore.writes.single.op, 'update');
    expect(firestore.writes.single.data, <String, Object?>{
      'themePrefs': <String, Object?>{
        'mode': 'light',
        'lightThemeId': 'kLCoffee',
        'lightAccent': 0xffc19439,
        'darkThemeId': 'kDMaterial Dark',
        'darkAccent': 0xffe57697,
        'changedAt': store.data['settings.theme.changed_at'],
      },
    });
  });

  test('sync with no account copy and no local change writes nothing', () async {
    await repository.syncWithAccount('u1');

    expect(firestore.writes, isEmpty);
    expect(store.data.containsKey('settings.theme.changed_at'), isFalse);
  });

  test('sync applies an account Material You copy and does not write it back', () async {
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{
        'themePrefs': _accountCopy(
          lightId: 'kLMaterial You',
          lightAccent: 0xff111111,
          darkId: 'kDMaterial You',
          darkAccent: 0xff222222,
          changedAt: 1000,
        ),
      },
    };

    await repository.syncWithAccount('u1');

    final ThemePreferences applied = repository.readSync();
    expect(applied.light.themeId, 'kLMaterial You');
    expect(applied.light.accentColorValue, 0xff111111);
    expect(applied.dark.themeId, 'kDMaterial You');
    expect(applied.dark.accentColorValue, 0xff222222);
    expect(store.data['settings.theme.changed_at'], 1000);
    expect(firestore.writes, isEmpty);
  });

  test('a later dark change keeps the account Material You light theme', () async {
    app_state.prismUser = profileUser();
    firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
      'u1': <String, dynamic>{
        'themePrefs': _accountCopy(
          lightId: 'kLMaterial You',
          lightAccent: 0xff111111,
          darkId: 'kDMaterial You',
          darkAccent: 0xff222222,
          changedAt: 1000,
        ),
      },
    };
    await repository.syncWithAccount('u1');

    await repository.update(darkThemeId: 'kDAMOLED');
    await repository.flushPendingPush();

    expect(firestore.writes.single.op, 'update');
    final Map<String, Object?> pushed = firestore.writes.single.data!['themePrefs'] as Map<String, Object?>;
    expect(pushed['lightThemeId'], 'kLMaterial You');
    expect(pushed['darkThemeId'], 'kDAMOLED');
  });

  group('winter season revert', () {
    test('a revert on load keeps the change time and uploads nothing', () async {
      seasonClock = () => DateTime(2027, 1, 7);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      app_state.prismUser = profileUser();

      final ThemePreferences reverted = (await repository.load()).data!;
      await pumpEventQueue();

      expect(reverted.dark.themeId, 'kDSky');
      expect(store.data['settings.theme.changed_at'], 100);
      expect(firestore.writes, isEmpty);
    });

    test('a newer account choice made after the season wins over a local revert', () async {
      seasonClock = () => DateTime(2027, 1, 8, 12);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'themePrefs': _accountCopy(
            darkId: 'kDMaterial Dark',
            changedAt: DateTime(2027, 1, 8, 10).millisecondsSinceEpoch,
          ),
        },
      };

      await repository.syncWithAccount('u1');

      expect(store.data['settings.darkThemeID'], 'kDMaterial Dark');
      expect(firestore.writes, isEmpty);
    });

    test('an old Winter copy from the account reverts again on a device that already reverted', () async {
      seasonClock = () => DateTime(2027, 1, 9);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = 'kDSky';
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'themePrefs': _accountCopy(
            darkId: prismWinterDarkThemeId,
            darkAccent: prismWinterDarkAccentValue,
            changedAt: 100,
          ),
        },
      };

      await repository.syncWithAccount('u1');

      expect(store.data['settings.darkThemeID'], 'kDSky');
      expect(store.data['settings.darkAccent'], prismThemeById(prismDarkThemes, 'kDSky')!.defaultAccentValue);
      expect(firestore.writes, isEmpty);
    });

    test('a theme picked while the account read is in flight is not overwritten by the older account copy', () async {
      final _GatedAccountReadFirestoreClient gated = _GatedAccountReadFirestoreClient();
      final ThemeRepositoryImpl gatedRepository = ThemeRepositoryImpl(SettingsLocalDataSource(store), gated);
      seasonClock = () => DateTime(2027, 1, 9);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      app_state.prismUser = profileUser(loggedIn: false);
      store.data['settings.darkThemeID'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      gated.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: 'kDAMOLED', changedAt: 1000)},
      };

      final Future<void> sync = gatedRepository.syncWithAccount('u1');
      await gated.reading.future;
      await gatedRepository.update(darkThemeId: 'kDOlive');
      gated.release();
      await sync;

      expect(store.data['settings.darkThemeID'], 'kDOlive');
      expect(gated.writes.single.data!['themePrefs'], containsPair('darkThemeId', 'kDOlive'));
    });

    test('sync uploads a local revert with its original change time when the account copy is older', () async {
      seasonClock = () => DateTime(2027, 1, 9);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: prismWinterDarkThemeId, changedAt: 50)},
      };

      await repository.syncWithAccount('u1');

      final Map<String, dynamic> pushed = firestore.writes.single.data!['themePrefs'] as Map<String, dynamic>;
      expect(pushed['darkThemeId'], 'kDSky');
      expect(pushed['changedAt'], 100);
      expect(store.data['settings.theme.changed_at'], 100);
    });

    test('an update waits until a load that is reverting Winter has finished', () async {
      final _GatedSetStore gatedStore = _GatedSetStore('settings.darkAccent');
      final ThemeRepositoryImpl gatedRepository = ThemeRepositoryImpl(SettingsLocalDataSource(gatedStore), firestore);
      seasonClock = () => DateTime(2027, 1, 9);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      gatedStore.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      gatedStore.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      gatedStore.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      gatedStore.data['settings.theme.changed_at'] = 100;

      final Future<Object?> load = gatedRepository.load();
      await gatedStore.waiting.future;
      bool updated = false;
      final Future<void> update = gatedRepository.update(darkThemeId: 'kDOlive').then((_) => updated = true);
      await pumpEventQueue();

      expect(updated, isFalse);
      expect(gatedStore.data['settings.darkThemeID'], prismWinterDarkThemeId);

      gatedStore.release();
      await load;
      await update;

      expect(gatedStore.data['settings.darkThemeID'], 'kDOlive');
      expect(gatedRepository.readSync().dark.themeId, 'kDOlive');
    });

    test('a failed previous-theme write does not replace the selected theme', () async {
      final _FailOnceSetStore flakyStore = _FailOnceSetStore();
      final ThemeRepositoryImpl flakyRepository = ThemeRepositoryImpl(SettingsLocalDataSource(flakyStore), firestore);
      flakyStore.data['settings.darkThemeID'] = 'kDSky';
      flakyStore.failKey = 'settings.${winterSeason.previousThemeKey(Brightness.dark)}';

      expect((await flakyRepository.update(darkThemeId: prismWinterDarkThemeId)).isFailure, isTrue);
      expect(flakyStore.data['settings.darkThemeID'], 'kDSky');

      final ThemePreferences retry = (await flakyRepository.update(darkThemeId: prismWinterDarkThemeId)).data!;
      expect(retry.dark.themeId, prismWinterDarkThemeId);
      expect(flakyStore.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'], 'kDSky');
    });

    test('a failed accent write during selection leaves the previous theme selected', () async {
      final _FailOnceSetStore flakyStore = _FailOnceSetStore();
      final ThemeRepositoryImpl flakyRepository = ThemeRepositoryImpl(SettingsLocalDataSource(flakyStore), firestore);
      flakyStore.data['settings.darkThemeID'] = 'kDSky';
      flakyStore.failKey = 'settings.darkAccent';

      expect((await flakyRepository.update(darkThemeId: prismWinterDarkThemeId)).isFailure, isTrue);
      expect(flakyStore.data['settings.darkThemeID'], 'kDSky');

      final ThemePreferences retry = (await flakyRepository.update(darkThemeId: prismWinterDarkThemeId)).data!;
      expect(retry.dark.themeId, prismWinterDarkThemeId);
      expect(retry.dark.accentColorValue, prismWinterDarkAccentValue);
    });

    test('a failed revert accent write leaves the winter selection eligible for retry', () async {
      final _FailOnceSetStore flakyStore = _FailOnceSetStore();
      final ThemeRepositoryImpl flakyRepository = ThemeRepositoryImpl(SettingsLocalDataSource(flakyStore), firestore);
      seasonClock = () => DateTime(2027, 1, 7);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      flakyStore.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      flakyStore.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      flakyStore.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      flakyStore.failKey = 'settings.darkAccent';

      expect((await flakyRepository.load()).isFailure, isTrue);
      expect(flakyStore.data['settings.darkThemeID'], prismWinterDarkThemeId);

      final ThemePreferences retry = (await flakyRepository.load()).data!;
      expect(retry.dark.themeId, 'kDSky');
      expect(retry.dark.accentColorValue, prismThemeById(prismDarkThemes, 'kDSky')!.defaultAccentValue);
    });

    test('sync remembers the local slots before applying Winter from the account', () async {
      seasonClock = () => DateTime(2026, 12, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.lightThemeID'] = 'kLCoffee';
      store.data['settings.darkThemeID'] = 'kDSky';
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'themePrefs': _accountCopy(
            lightId: prismWinterLightThemeId,
            lightAccent: prismWinterLightAccentValue,
            darkId: prismWinterDarkThemeId,
            darkAccent: prismWinterDarkAccentValue,
            changedAt: 100,
          ),
        },
      };

      await repository.syncWithAccount('u1');
      expect(store.data['settings.${winterSeason.previousThemeKey(Brightness.light)}'], 'kLCoffee');
      expect(store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'], 'kDSky');

      seasonClock = () => DateTime(2027, 1, 7);
      final ThemePreferences reverted = (await repository.load()).data!;
      expect(reverted.light.themeId, 'kLCoffee');
      expect(reverted.dark.themeId, 'kDSky');
    });

    test('sync reverts an expired account Winter on an untouched device and emits only the result', () async {
      seasonClock = () => DateTime(2027, 1, 8);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'themePrefs': _accountCopy(
            darkId: prismWinterDarkThemeId,
            darkAccent: prismWinterDarkAccentValue,
            changedAt: 100,
          ),
        },
      };
      final List<ThemePreferences> emitted = <ThemePreferences>[];
      final StreamSubscription<ThemePreferences> subscription = repository.accountChanges.listen(emitted.add);
      addTearDown(subscription.cancel);

      await repository.syncWithAccount('u1');
      await pumpEventQueue();

      expect(store.data['settings.darkThemeID'], prismDefaultDarkThemeId);
      expect(emitted.single.dark.themeId, prismDefaultDarkThemeId);
      expect(firestore.writes, isEmpty);
    });

    test('sync emits the local revert, then the account copy with its old Winter reverted', () async {
      seasonClock = () => DateTime(2027, 1, 8);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: prismWinterDarkThemeId, changedAt: 100)},
      };
      final List<ThemePreferences> emitted = <ThemePreferences>[];
      final StreamSubscription<ThemePreferences> subscription = repository.accountChanges.listen(emitted.add);
      addTearDown(subscription.cancel);

      await repository.syncWithAccount('u1');
      await pumpEventQueue();

      expect(emitted.map((p) => p.dark.themeId), <String>['kDSky', 'kDSky']);
      expect(emitted.last.light.themeId, 'kLCoffee');
      expect(firestore.writes, isEmpty);
    });

    test('sync emits the local seasonal revert even when the account read fails', () async {
      final ThemeRepositoryImpl failingRepository = ThemeRepositoryImpl(
        SettingsLocalDataSource(store),
        _FailingAccountReadFirestoreClient(),
      );
      seasonClock = () => DateTime(2027, 1, 8);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      final List<ThemePreferences> emitted = <ThemePreferences>[];
      final StreamSubscription<ThemePreferences> subscription = failingRepository.accountChanges.listen(emitted.add);
      addTearDown(subscription.cancel);

      await expectLater(failingRepository.syncWithAccount('u1'), throwsStateError);
      await pumpEventQueue();

      expect(store.data['settings.darkThemeID'], 'kDSky');
      expect(emitted.single.dark.themeId, 'kDSky');
    });

    test('a failed revert theme write retries after storing its accent', () async {
      final _FailOnceSetStore flakyStore = _FailOnceSetStore();
      final ThemeRepositoryImpl flakyRepository = ThemeRepositoryImpl(SettingsLocalDataSource(flakyStore), firestore);
      seasonClock = () => DateTime(2027, 1, 7);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      flakyStore.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      flakyStore.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      flakyStore.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      flakyStore.failKey = 'settings.darkThemeID';

      expect((await flakyRepository.load()).isFailure, isTrue);
      expect(flakyStore.data['settings.darkThemeID'], prismWinterDarkThemeId);

      final ThemePreferences retry = (await flakyRepository.load()).data!;
      expect(retry.dark.themeId, 'kDSky');
      expect(retry.dark.accentColorValue, prismThemeById(prismDarkThemes, 'kDSky')!.defaultAccentValue);
    });

    test('a dark season theme reverts to the previous theme on the first load after it ends', () async {
      seasonClock = () => DateTime(2026, 12, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = 'kDDeep Ocean';

      await repository.update(darkThemeId: prismWinterDarkThemeId);
      expect(store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'], 'kDDeep Ocean');

      seasonClock = () => DateTime(2027, 1, 7, 0, 0, 1);
      final ThemePreferences preferences = (await repository.load()).data!;

      expect(preferences.dark.themeId, 'kDDeep Ocean');
      expect(store.data['settings.darkThemeID'], 'kDDeep Ocean');
      expect(store.data['settings.theme.changed_at'], DateTime(2026, 12, 10).millisecondsSinceEpoch);
    });

    test('readSync shows the reverted dark theme on the first frame and writes nothing', () {
      seasonClock = () => DateTime(2027, 1, 8);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';

      final ThemePreferences preferences = repository.readSync();

      expect(preferences.dark.themeId, 'kDSky');
      expect(store.data['settings.darkThemeID'], prismWinterDarkThemeId);
    });

    test('the light slot reverts to its previous theme', () async {
      seasonClock = () => DateTime(2027, 1, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.lightThemeID'] = prismWinterLightThemeId;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.light)}'] = 'kLCoffee';

      final ThemePreferences preferences = (await repository.load()).data!;

      expect(preferences.light.themeId, 'kLCoffee');
    });

    for (final (String, String) previous in <(String, String)>[
      (prismMaterialYouLightThemeId, prismMaterialYouDarkThemeId),
      ('kLCoffee', 'kDOlive'),
    ]) {
      test('revert preserves previous Material You or legacy themes: $previous', () async {
        seasonClock = () => DateTime(2026, 12, 10);
        addTearDown(() => seasonClock = () => DateTime(2027, 2));
        store.data['settings.lightThemeID'] = previous.$1;
        store.data['settings.darkThemeID'] = previous.$2;

        await repository.update(lightThemeId: prismWinterLightThemeId, darkThemeId: prismWinterDarkThemeId);
        seasonClock = () => DateTime(2027, 1, 7);

        final ThemePreferences reverted = (await repository.load()).data!;
        expect(reverted.light.themeId, previous.$1);
        expect(reverted.dark.themeId, previous.$2);
      });
    }

    test('with no previous theme recorded, the dark slot reverts to the default dark theme', () async {
      seasonClock = () => DateTime(2027, 1, 7);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;

      final ThemePreferences preferences = (await repository.load()).data!;

      expect(preferences.dark.themeId, prismDefaultDarkThemeId);
      expect(preferences.dark.themeId, 'kDMaterial Dark');
    });

    test('the default accent follows the revert, and a custom accent stays', () async {
      seasonClock = () => DateTime(2026, 12, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = 'kDMaterial Dark';

      final ThemePreferences switched = (await repository.update(darkThemeId: prismWinterDarkThemeId)).data!;
      expect(switched.dark.accentColorValue, prismWinterDarkAccentValue);

      seasonClock = () => DateTime(2027, 1, 7);
      final ThemePreferences reverted = (await repository.load()).data!;
      expect(reverted.dark.themeId, 'kDMaterial Dark');
      expect(reverted.dark.accentColorValue, prismDefaultAccentValue);
      expect(prismDefaultAccentValue, 0xffe57697);
    });

    test('a custom accent survives the revert', () async {
      seasonClock = () => DateTime(2026, 12, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = 'kDMaterial Dark';
      store.data['settings.darkAccent'] = 0xff00ff00;

      await repository.update(darkThemeId: prismWinterDarkThemeId);
      seasonClock = () => DateTime(2027, 1, 7);
      final ThemePreferences reverted = (await repository.load()).data!;

      expect(reverted.dark.themeId, 'kDMaterial Dark');
      expect(reverted.dark.accentColorValue, 0xff00ff00);
    });

    test('a winter theme picked after the season end stays', () async {
      seasonClock = () => DateTime(2026, 12, 10);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = 'kDDeep Ocean';
      await repository.update(darkThemeId: prismWinterDarkThemeId);

      seasonClock = () => DateTime(2027, 1, 7);
      expect((await repository.load()).data!.dark.themeId, 'kDDeep Ocean');

      seasonClock = () => DateTime(2027, 1, 20);
      await repository.update(darkThemeId: prismWinterDarkThemeId);
      final ThemePreferences preferences = (await repository.load()).data!;

      expect(preferences.dark.themeId, prismWinterDarkThemeId);
    });

    test('an explicit Winter selection after season end stays even without a prior load', () async {
      seasonClock = () => DateTime(2027, 1, 20);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));

      await repository.update(lightThemeId: prismWinterLightThemeId, darkThemeId: prismWinterDarkThemeId);

      expect(repository.readSync().light.themeId, prismWinterLightThemeId);
      expect(repository.readSync().dark.themeId, prismWinterDarkThemeId);
      final ThemePreferences preferences = (await repository.load()).data!;
      expect(preferences.light.themeId, prismWinterLightThemeId);
      expect(preferences.dark.themeId, prismWinterDarkThemeId);
    });

    test('a post-season light Winter pick still expires the untouched old dark Winter slot', () async {
      seasonClock = () => DateTime(2027, 1, 20);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.lightThemeID'] = prismWinterLightThemeId;
      store.data['settings.lightAccent'] = prismWinterLightAccentValue;
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.light)}'] = 'kLCoffee';
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      app_state.prismUser = profileUser();

      final ThemePreferences updated = (await repository.update(lightThemeId: prismWinterLightThemeId)).data!;
      await repository.flushPendingPush();

      expect(updated.light.themeId, prismWinterLightThemeId);
      expect(updated.dark.themeId, 'kDSky');
      expect((await repository.load()).data!.dark.themeId, 'kDSky');
      expect(firestore.writes, hasLength(1));
      expect(firestore.writes.single.data!['themePrefs'], containsPair('lightThemeId', prismWinterLightThemeId));
      expect(firestore.writes.single.data!['themePrefs'], containsPair('darkThemeId', 'kDSky'));
    });

    test('a failure while reverting both slots retries the unfinished slot', () async {
      final _FailOnceSetStore flakyStore = _FailOnceSetStore();
      final ThemeRepositoryImpl flakyRepository = ThemeRepositoryImpl(SettingsLocalDataSource(flakyStore), firestore);
      seasonClock = () => DateTime(2027, 1, 7);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      flakyStore.data['settings.lightThemeID'] = prismWinterLightThemeId;
      flakyStore.data['settings.lightAccent'] = prismWinterLightAccentValue;
      flakyStore.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      flakyStore.data['settings.darkAccent'] = prismWinterDarkAccentValue;
      flakyStore.data['settings.${winterSeason.previousThemeKey(Brightness.light)}'] = 'kLCoffee';
      flakyStore.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      flakyStore.failKey = 'settings.darkThemeID';

      expect((await flakyRepository.load()).isFailure, isTrue);
      expect(flakyStore.data['settings.lightThemeID'], 'kLCoffee');
      expect(flakyStore.data['settings.darkThemeID'], prismWinterDarkThemeId);

      final ThemePreferences retry = (await flakyRepository.load()).data!;
      expect(retry.light.themeId, 'kLCoffee');
      expect(retry.dark.themeId, 'kDSky');
    });

    test('sync keeps an ended local winter revert over an older account snapshot', () async {
      seasonClock = () => DateTime(2027, 1, 8);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';
      store.data['settings.theme.changed_at'] = 100;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{'themePrefs': _accountCopy(darkId: prismWinterDarkThemeId, changedAt: 100)},
      };

      await repository.syncWithAccount('u1');

      expect(repository.readSync().dark.themeId, 'kDSky');
      expect(store.data['settings.darkThemeID'], 'kDSky');
    });

    test('nothing reverts before the season ends', () async {
      seasonClock = () => DateTime(2027, 1, 6, 23, 59);
      addTearDown(() => seasonClock = () => DateTime(2027, 2));
      store.data['settings.darkThemeID'] = prismWinterDarkThemeId;
      store.data['settings.${winterSeason.previousThemeKey(Brightness.dark)}'] = 'kDSky';

      final ThemePreferences preferences = (await repository.load()).data!;

      expect(preferences.dark.themeId, prismWinterDarkThemeId);
    });
  });

  group('debounced push', () {
    test('coalesces rapid swatch taps into a single latest-only Firestore write after 350ms', () {
      fakeAsync((FakeAsync async) {
        app_state.prismUser = profileUser();
        final ThemeRepositoryImpl debounced = ThemeRepositoryImpl(SettingsLocalDataSource(store), firestore);
        for (int i = 0; i < 10; i++) {
          unawaited(debounced.update(lightAccentColorValue: 0xFF100000 + i));
          async.elapse(const Duration(milliseconds: 50));
        }
        async.flushMicrotasks();
        expect(firestore.writes, isEmpty, reason: 'must not push while user is still browsing swatches');

        async.elapse(const Duration(milliseconds: 350));
        async.flushMicrotasks();
        expect(firestore.writes, hasLength(1));
        final Map<String, Object?> pushed = firestore.writes.single.data!['themePrefs'] as Map<String, Object?>;
        expect(pushed['lightAccent'], 0xFF100009);
      });
    });

    test('serializes in-flight push and sends only the latest queued update without out-of-order races', () async {
      app_state.prismUser = profileUser();
      final Completer<void> firstStarted = Completer<void>();
      final Completer<void> releaseFirst = Completer<void>();
      final _HoldingUpdateFirestore holding = _HoldingUpdateFirestore(
        firstStarted: firstStarted,
        releaseFirst: releaseFirst,
      );
      final ThemeRepositoryImpl repo = ThemeRepositoryImpl(
        SettingsLocalDataSource(store),
        holding,
        pushDebounce: Duration.zero,
      );

      await repo.update(lightAccentColorValue: 0xFF111111);
      await firstStarted.future;

      await repo.update(lightAccentColorValue: 0xFF222222);
      await repo.update(lightAccentColorValue: 0xFF333333);
      await repo.update(lightAccentColorValue: 0xFF444444);

      expect(holding.writes, hasLength(1), reason: 'must stay single-flight while first write is active');
      releaseFirst.complete();
      await repo.flushPendingPush();

      expect(holding.writes, hasLength(2), reason: 'intermediate writes must collapse to 1 latest follow-up');
      expect((holding.writes[0].data!['themePrefs'] as Map<String, Object?>)['lightAccent'], 0xFF111111);
      expect((holding.writes[1].data!['themePrefs'] as Map<String, Object?>)['lightAccent'], 0xFF444444);
    });
  });
}

class _HoldingUpdateFirestore extends FakeFirestoreClient {
  _HoldingUpdateFirestore({required this.firstStarted, required this.releaseFirst});

  final Completer<void> firstStarted;
  final Completer<void> releaseFirst;
  bool _held = false;

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    await super.updateDoc(collection, id, data, sourceTag: sourceTag);
    if (!_held) {
      _held = true;
      firstStarted.complete();
      await releaseFirst.future;
    }
  }
}
