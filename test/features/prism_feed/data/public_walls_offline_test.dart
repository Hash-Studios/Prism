import 'dart:typed_data';

import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/editors_choice/data/editors_choice_repository_impl.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/data/wall_traits_source.dart';
import 'package:Prism/features/moods/data/mood_repository_impl.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/prism_feed/data/prism_wall_search.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/domain/entities/photo_query.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/wall_variant_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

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

final PhotoQuery _photo = PhotoQuery(
  preview: Uint8List(0),
  palette: <PaletteShare>[(color: prismPalette.first, share: 1)],
  labels: const <String>['forest'],
  labelsStatus: PhotoLabelsStatus.found,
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
    'a link to one wall': (client) =>
        PrismWallpaperRepositoryImpl(client, FakeFeedCacheLocalDataSource(), blocks()).fetchById('SEEN'),
    'depth in Search': (client) => PrismWallSearch(client, blocks()).search('', depthOnly: true),
    'spatial in Search': (client) => PrismWallSearch(client, blocks()).search('', spatialOnly: true),
    'live in Search': (client) =>
        PrismWallSearch(client, blocks()).search('', kinds: const <PrismWallKind>{PrismWallKind.live}),
    'a colour in Search': (client) => PrismWallSearch(client, blocks()).search('', colorId: 'blue'),
    'photo search': (client) => PrismWallSearch(client, blocks()).photoCandidates(_photo),
    'colour variants': (client) => WallVariantRepositoryImpl(firestore: () => client).load(_wall),
    'folder suggestions': (client) => WallTraitsSource(
      client,
    ).traitsOf(<FavouriteWallEntity>[const PrismFavouriteWall(id: 'SEEN', wallpaper: _wall)]),
  };
  for (final MapEntry<String, Future<Object?> Function(_Recorder)> list in lists.entries) {
    test('${list.key} keeps its walls on the device', () async {
      final _Recorder client = _Recorder();
      await list.value(client);
      final Iterable<FirestoreQuerySpec> walls = client.specs.where((spec) => spec.collection == 'walls');
      expect(walls, isNotEmpty);
      expect(walls.every((spec) => spec.keepOnDevice), isTrue);
    });
  }
}
