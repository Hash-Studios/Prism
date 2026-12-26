import 'dart:io';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/editors_choice/data/editors_choice_repository_impl.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/data/wall_traits_source.dart';
import 'package:Prism/features/moods/data/mood_repository_impl.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/wall_variant_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../../support/fake_feed_cache_local_data_source.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';

class _Recorder extends FakeFirestoreClient {
  final List<FirestoreQuerySpec> specs = <FirestoreQuerySpec>[];

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    specs.add(spec);
    return <T>[];
  }
}

class _Feed extends Fake implements PersonalizedFeedRepository {}

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _Paths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

const PrismWallpaper _wall = PrismWallpaper(
  core: WallpaperCore(
    id: 'SEEN',
    source: WallpaperSource.prism,
    fullUrl: '',
    thumbnailUrl: 'https://example.com/thumb.jpg',
  ),
  firestoreDocumentId: 'doc-seen',
  variantGroupId: 'group',
);

void main() {
  FakeUserBlockRepository blocks() => FakeUserBlockRepository.pending()..completeInitial(<String>{});

  // Offline, these screens only have the walls that the Firestore disk copy keeps.
  final Map<String, Future<Object?> Function(_Recorder)> lists = <String, Future<Object?> Function(_Recorder)>{
    'moods and Walls for you': (client) => MoodRepositoryImpl(
      client,
      blocks(),
      SettingsLocalDataSource(InMemoryLocalStore()),
      _Feed(),
    ).fetchMoodWalls(<String>['A'], keepOrder: true),
    "Editors' Choice": (client) => EditorsChoiceRepositoryImpl(
      client,
      blocks(),
      SettingsLocalDataSource(InMemoryLocalStore()),
    ).fetchPicks(limit: 4),
    'streak shop': (client) =>
        PrismWallpaperRepositoryImpl(client, FakeFeedCacheLocalDataSource(), blocks()).fetchStreakShopWallpapers(),
    'colour variants': (client) => WallVariantRepositoryImpl(firestore: () => client).load(_wall),
    'folder suggestions': (client) => WallTraitsSource(
      client,
    ).traitsOf(<FavouriteWallEntity>[const PrismFavouriteWall(id: 'SEEN', wallpaper: _wall)]),
  };
  for (final MapEntry<String, Future<Object?> Function(_Recorder)> list in lists.entries) {
    test('${list.key} keeps its walls on the device', () async {
      final _Recorder client = _Recorder();
      await list.value(client);
      expect(client.specs.singleWhere((spec) => spec.collection == 'walls').keepOnDevice, isTrue);
    });
  }

  test('offline, a link opens a wall that this phone has shown before', () async {
    final Directory directory = Directory.systemTemp.createTempSync('prism_public_walls');
    addTearDown(() => directory.deleteSync(recursive: true));
    PathProviderPlatform.instance = _Paths(directory.path);
    await OfflineWallpaperCatalog.instance.remember(<FeedItemEntity>[
      const PrismFeedItem(id: 'SEEN', wallpaper: _wall),
    ]);
    final FakeFirestoreClient client = FakeFirestoreClient()
      ..queryError = FirestoreError(message: 'offline', code: 'unavailable');
    final PrismWallpaperRepositoryImpl repository = PrismWallpaperRepositoryImpl(
      client,
      FakeFeedCacheLocalDataSource(),
      blocks(),
    );

    expect((await repository.fetchById('SEEN')).data?.id, 'SEEN');
    expect((await repository.fetchById('NEVER')).isFailure, isTrue);

    client.queryError = FirestoreError(message: 'refused', code: 'permission-denied');
    expect((await repository.fetchById('SEEN')).isFailure, isTrue);
  });
}
