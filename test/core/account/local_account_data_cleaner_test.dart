import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/account/local_account_data_cleaner.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/pigeon/prism_widget_api.g.dart';
import 'package:Prism/core/platform/widget_channel.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_store.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/data/repositories/folders_repository_impl.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/ios_shortcuts/data/native_asset_paths_store.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/applied_wallpaper.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/favourite_walls/support/fav_fixtures.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _MockGuestFavouritesStore extends Mock implements GuestFavouritesStore {}

class _MockFeedCache extends Mock implements FeedCacheLocalDataSource {}

class _PendingFolderStore extends DurableJsonStore {
  _PendingFolderStore({required super.beforeDelete}) : super('folders_snapshots');

  final writeQueued = Completer<void>();

  @override
  Future<void> write(String key, Map<String, Object?> value) {
    final write = super.write(key, value);
    if (key == 'folders:user-1') writeQueued.complete();
    return write;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storeDirectory;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => storeDirectory.path,
  );
  setUp(() async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    storeDirectory = await Directory.systemTemp.createTemp('prism-account-cleaner-test-');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });
  tearDown(() async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await getIt.reset();
    if (await storeDirectory.exists()) await storeDirectory.delete(recursive: true);
  });

  test('every step runs and one failed step does not stop the rest', () async {
    final ran = <String>[];
    final cleaner = LocalAccountDataCleaner(
      steps: <LocalClearStep>[
        (name: 'a', run: (String id) async => ran.add('a:$id')),
        (name: 'b', run: (String id) async => throw StateError('disk full')),
        (name: 'c', run: (String id) async => ran.add('c:$id')),
      ],
    );

    await cleaner.clearForUser('user-1');

    expect(ran, <String>['a:user-1', 'c:user-1']);
  });

  test('the default steps empty the favourite ids, guest favourites, download index, history and feed cache', () async {
    await getIt.reset();
    final store = InMemoryLocalStore();
    final settings = SettingsLocalDataSource(store);
    final favourites = FavoritesLocalDataSource(store);
    await favourites.setWallFavourite('user-1', 'wall-1', true);
    await favourites.setWallFavourite('user-2', 'wall-9', true);
    await favourites.updateWallSnapshot('user-1', (_) => <FavouriteWallEntity>[prismFav('wall-1')]);
    await favourites.createFavouriteOperation(
      'user-1',
      'wall-1',
      desired: true,
      wall: <String, Object?>{'id': 'wall-1'},
    );
    final blockRecords = DurableJsonStore('user_blocks');
    await blockRecords.write('user-1::blocked-user', <String, Object?>{'owner': 'user-1'});
    await blockRecords.write('user-2::blocked-user', <String, Object?>{'owner': 'user-2'});
    final profileRecords = DurableJsonStore('public_profiles');
    await profileRecords.write('user-1::profile', <String, Object?>{'owner': 'user-1'});
    await profileRecords.write('user-2::profile', <String, Object?>{'owner': 'user-2'});
    final privateEconomy = DurableJsonStore('private_economy');
    final drawTickets = DurableJsonStore('draw_read_snapshots');
    final friendRanks = DurableJsonStore('leaderboard_read_snapshots');
    for (final String owner in <String>['user-1', 'user-2']) {
      await privateEconomy.write(owner, <String, Object?>{'ownerId': owner, 'rev': 1, 'data': <String, Object?>{}});
      await drawTickets.write('tickets:$owner', <String, Object?>{'count': 1});
      await friendRanks.write('friends:$owner', <String, Object?>{'entries': <Object?>[]});
    }
    final downloadedIndex = DownloadedWallIndex(settings);
    await downloadedIndex.remember(
      link: 'https://example.test/user-1.jpg',
      id: 'wall-1',
      source: WallpaperSource.prism,
      ownerId: 'user-1',
    );
    await downloadedIndex.remember(
      link: 'https://example.test/user-2.jpg',
      id: 'wall-2',
      source: WallpaperSource.prism,
      ownerId: 'user-2',
    );
    final history = WallpaperHistoryStore(settings);
    final recentlyViewed = RecentlyViewedStore(settings);
    final syncedHistory = SyncedHistoryStore(settings, FakeFirestoreClient(), ownerId: () => '');
    final HistoryWall wall = HistoryWall.tryCreate(
      id: 'wall-1',
      source: WallpaperSource.wallhaven,
      thumbnailUrl: 'https://th.wallhaven.cc/small/ab/wall-1.jpg',
      action: HistoryAction.set,
      at: DateTime.utc(2026, 10, 20, 12),
    )!;
    await recentlyViewed.record(wall);
    await syncedHistory.record(wall);
    await history.record(
      AppliedWallpaper(
        id: 'wall-1',
        source: 'prism',
        thumbnailUrl: 't',
        fullUrl: 'f',
        target: 'home',
        appliedAt: DateTime.utc(2026),
      ),
    );
    final guest = _MockGuestFavouritesStore();
    when(guest.clear).thenAnswer((_) async {});
    final feed = _MockFeedCache();
    when(feed.clearAllFeedCaches).thenAnswer((_) async {});
    SharedPreferences.setMockInitialValues(<String, Object>{
      PersistenceKeys.shortcutsFavourites: '[{"id":"owner-b-wall","url":"https://example.com/b.jpg"}]',
      PersistenceKeys.quickTileFavWallUrls: '["https://example.com/b.jpg"]',
      NativeAssetPathsStore.privateOwnerKey: 'owner-b',
      NativeAssetPathsStore.preferenceKey: '{"https://example.com/b.jpg":"assets/b.asset"}',
      '${NativeAssetPathsStore.preferenceKey}.favourites': '{"https://example.com/b.jpg":"assets/b.asset"}',
      '${NativeAssetPathsStore.preferenceKey}.shortcuts': '{"https://example.com/b.jpg":"assets/b.asset"}',
    });
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<DownloadedWallIndex>(downloadedIndex)
      ..registerSingleton<FavoritesLocalDataSource>(favourites)
      ..registerSingleton<WallpaperHistoryStore>(history)
      ..registerSingleton<RecentlyViewedStore>(recentlyViewed)
      ..registerSingleton<SyncedHistoryStore>(syncedHistory)
      ..registerSingleton<GuestFavouritesStore>(guest)
      ..registerSingleton<FeedCacheLocalDataSource>(feed);

    app_state.prismUser = profileUser(id: 'user-1');
    await LocalAccountDataCleaner.clearSharedForUser('user-1');
    app_state.prismUser = profileUser(id: 'owner-b', loggedIn: true);
    await LocalAccountDataCleaner().clearForUser('user-1');
    app_state.prismUser = profileUser(id: '', loggedIn: false);

    expect(favourites.isWallFavourite('user-1', 'wall-1'), isFalse);
    expect(favourites.isWallFavourite('user-2', 'wall-9'), isTrue);
    expect(await favourites.readWallSnapshot('user-1'), isEmpty);
    expect(await favourites.readFavouriteOperation('user-1', 'wall-1'), isNull);
    expect(await blockRecords.read('user-1::blocked-user'), isNull);
    expect(await blockRecords.read('user-2::blocked-user'), isNotNull);
    expect(await profileRecords.read('user-1::profile'), isNull);
    expect(await profileRecords.read('user-2::profile'), isNotNull);
    expect(await privateEconomy.read('user-1'), isNull);
    expect(await privateEconomy.read('user-2'), isNotNull);
    expect(await drawTickets.read('tickets:user-1'), isNull);
    expect(await drawTickets.read('tickets:user-2'), isNotNull);
    expect(await friendRanks.read('friends:user-1'), isNull);
    expect(await friendRanks.read('friends:user-2'), isNotNull);
    final acquisitions = jsonDecode(settings.get<String>('downloaded_walls_v1', defaultValue: '{}')) as Map;
    expect(acquisitions.values.map((value) => value['owner']), <String>['user-2']);
    expect(history.items(), isEmpty);
    expect(recentlyViewed.items(), isEmpty);
    expect(syncedHistory.items(), isEmpty);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(PersistenceKeys.shortcutsFavourites), contains('b.jpg'));
    expect(preferences.getString(PersistenceKeys.quickTileFavWallUrls), contains('b.jpg'));
    expect(preferences.getString(NativeAssetPathsStore.preferenceKey), contains('b.jpg'));
    expect(preferences.getString('${NativeAssetPathsStore.preferenceKey}.favourites'), contains('b.jpg'));
    expect(preferences.getString('${NativeAssetPathsStore.preferenceKey}.shortcuts'), contains('b.jpg'));
    verify(guest.clear).called(1);
    verify(feed.clearAllFeedCaches).called(1);
  });

  test('a cleanup after the user logged out keeps the guest favourites and history of the current session', () async {
    final settings = SettingsLocalDataSource(InMemoryLocalStore());
    final history = WallpaperHistoryStore(settings);
    final recentlyViewed = RecentlyViewedStore(settings);
    final syncedHistory = SyncedHistoryStore(settings, FakeFirestoreClient(), ownerId: () => '');
    final guest = _MockGuestFavouritesStore();
    when(guest.clear).thenAnswer((_) async {});
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<WallpaperHistoryStore>(history)
      ..registerSingleton<RecentlyViewedStore>(recentlyViewed)
      ..registerSingleton<SyncedHistoryStore>(syncedHistory)
      ..registerSingleton<GuestFavouritesStore>(guest);
    final HistoryWall wall = HistoryWall.tryCreate(
      id: 'wall-1',
      source: WallpaperSource.wallhaven,
      thumbnailUrl: 'https://th.wallhaven.cc/small/ab/wall-1.jpg',
      action: HistoryAction.set,
      at: DateTime.utc(2026, 10, 20, 12),
    )!;
    await recentlyViewed.record(wall);
    await syncedHistory.record(wall);
    await history.record(
      AppliedWallpaper(
        id: 'wall-1',
        source: 'prism',
        thumbnailUrl: 't',
        fullUrl: 'f',
        target: 'home',
        appliedAt: DateTime.utc(2026),
      ),
    );

    await LocalAccountDataCleaner.clearSharedForUser('user-1');
    await LocalAccountDataCleaner().clearForUser('user-1');

    verifyNever(guest.clear);
    expect(history.items(), hasLength(1));
    expect(recentlyViewed.items(), hasLength(1));
    expect(syncedHistory.items(), hasLength(1));
  });

  test('account deletion clears only its saved folders, wall requests and challenges', () async {
    List<(String, String)> keysOf(String owner) => <(String, String)>[
      ('folders_snapshots', 'folders:$owner'),
      ('folders_snapshots', 'items:$owner:folder-1'),
      ('public_folders_snapshots', 'followed:$owner'),
      ('public_folders_snapshots', 'owner:$owner'),
      ('wall_requests_snapshots', 'tab:$owner|top'),
      ('weekly_challenges_snapshots', 'list:$owner|open'),
      ('weekly_challenges_snapshots', 'detail:$owner|week-1|top'),
    ];
    for (final (String store, String key) in <(String, String)>[...keysOf('user-1'), ...keysOf('user-2')]) {
      await DurableJsonStore(store).write(key, <String, Object?>{'saved': true});
    }
    await DurableJsonStore('public_folders_snapshots').write('discover', <String, Object?>{'saved': true});

    await LocalAccountDataCleaner().clearForUser('user-1');

    for (final (String store, String key) in keysOf('user-1')) {
      expect(await DurableJsonStore(store).read(key), isNull, reason: key);
    }
    for (final (String store, String key) in keysOf('user-2')) {
      expect(await DurableJsonStore(store).read(key), isNotNull, reason: key);
    }
    expect(await DurableJsonStore('public_folders_snapshots').read('discover'), isNotNull);
  });

  test('account deletion clears a folder snapshot already queued before sign-out', () async {
    final deleting = Completer<void>();
    final release = Completer<void>();
    final store = _PendingFolderStore(
      beforeDelete: (_) {
        if (!deleting.isCompleted) deleting.complete();
        return release.future;
      },
    );
    await store.write('blocker', {'saved': true});
    final blockedDelete = store.deleteBatch(['blocker']);
    await deleting.future;

    app_state.prismUser = profileUser(id: 'user-1');
    final client = FakeFirestoreClient(
      onQuery: (spec) => spec.collection == FirebaseCollections.folders
          ? [
              (id: 'folder-1', data: {'ownerId': 'user-1', 'name': 'Saved folder'}),
            ]
          : [],
    );
    final repo = FoldersRepositoryImpl(client, store: store);
    final cleanupReachedRepository = Completer<void>();
    getIt.registerLazySingleton<FoldersRepository>(() {
      cleanupReachedRepository.complete();
      return repo;
    });
    expect((await repo.fetchFolders('user-1')).data, hasLength(1));
    await store.writeQueued.future;
    app_state.prismUser = profileUser(id: '', loggedIn: false);

    final cleanup = LocalAccountDataCleaner().clearForUser('user-1');
    // If cleanup uses a separate store, it finishes without seeing the pending write.
    await Future.any([cleanup, cleanupReachedRepository.future]);
    release.complete();
    await blockedDelete;
    await cleanup;
    expect(await repo.readCachedFolders('user-1'), isNull);
  });

  test('account deletion clears only its auto-rotate pass record', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);

    await settings.set('autoRotate.passRecord', jsonEncode(<String, Object?>{'ownerId': 'user-2', 'untilMs': 1}));
    await LocalAccountDataCleaner().clearForUser('user-1');
    expect(settings.get<String?>('autoRotate.passRecord'), contains('user-2'));

    await settings.set('autoRotate.passRecord', jsonEncode(<String, Object?>{'ownerId': 'user-1', 'untilMs': 1}));
    await LocalAccountDataCleaner().clearForUser('user-1');
    expect(settings.get<String?>('autoRotate.passRecord'), isNull);
  });

  test('account deletion clears only its onboarding starter follows record', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);

    await settings.set(StarterFollows.keyFor('user-2'), 'user-2|a,b,c|done');
    await LocalAccountDataCleaner().clearForUser('user-1');
    expect(settings.get<String>(StarterFollows.keyFor('user-2'), defaultValue: ''), 'user-2|a,b,c|done');

    await settings.set(StarterFollows.keyFor('user-1'), 'user-1|a,b,c|done');
    await LocalAccountDataCleaner().clearForUser('user-1');
    expect(settings.get<String>(StarterFollows.keyFor('user-1'), defaultValue: ''), isEmpty);
  });

  test('account deletion clears the iOS folders snapshot and rotation folder of the deleted user', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PersistenceKeys.shortcutsFolders: '{"ownerId":"user-1","folders":[{"id":"f1"}]}',
      PersistenceKeys.shortcutsRotationFolder: 'f1',
      PersistenceKeys.shortcutsShuffleBags: '{"f1":[0]}',
      'offline.native_asset_paths.folders': '{"https://example.com/a.jpg":"a.jpg"}',
      'offline.native_asset_paths.category': '{"https://example.com/c.jpg":"c.jpg"}',
      'offline.native_asset_paths': '{"https://example.com/a.jpg":"a.jpg","https://example.com/c.jpg":"c.jpg"}',
      'offline.native_asset_paths.private_owner': 'user-1',
    });

    await LocalAccountDataCleaner().clearForUser('user-1');

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PersistenceKeys.shortcutsFolders), '{"folders":[]}');
    expect(prefs.getString(PersistenceKeys.shortcutsRotationFolder), isNull);
    expect(prefs.getString(PersistenceKeys.shortcutsShuffleBags), isNull);
    expect(prefs.getString('offline.native_asset_paths.folders'), '{}');
    expect(prefs.getString('offline.native_asset_paths'), '{"https://example.com/c.jpg":"c.jpg"}');
  });

  group('iOS widget streak', () {
    late _FakeWidgetApi widgets;

    setUp(() {
      widgets = _FakeWidgetApi();
      WidgetChannel.api = widgets;
      WidgetChannel.isSupportedPlatform = () => true;
    });

    tearDown(() {
      WidgetChannel.api = PrismWidgetHostApi();
      WidgetChannel.isSupportedPlatform = () => false;
    });

    test('clears the snapshot once the deleted account is signed out', () async {
      app_state.prismUser = profileUser(id: '', loggedIn: false);

      await LocalAccountDataCleaner.clearWidgetStreakForUser('deleted');

      expect(widgets.snapshots, <StreakWidgetSnapshot?>[null]);
    });

    test('keeps the snapshot of another account that signed in first', () async {
      app_state.prismUser = profileUser(id: 'other');

      await LocalAccountDataCleaner.clearWidgetStreakForUser('deleted');

      expect(widgets.snapshots, isEmpty);
    });
  });
}

class _FakeWidgetApi implements PrismWidgetHostApi {
  final List<StreakWidgetSnapshot?> snapshots = <StreakWidgetSnapshot?>[];

  @override
  Future<void> setStreakSnapshot(StreakWidgetSnapshot? snapshot) async => snapshots.add(snapshot);

  @override
  Future<void> reloadWallOfTheDay() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
