import 'dart:io';
import 'dart:async';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('offline-wallpaper-catalog-');
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  FeedItemEntity prismItem(String id, {String title = '', List<String>? tags, List<String>? colors}) => PrismFeedItem(
    id: id,
    wallpaper: PrismWallpaper(
      core: WallpaperCore(
        id: id,
        source: WallpaperSource.prism,
        fullUrl: 'https://example.test/$id.jpg',
        thumbnailUrl: 'https://example.test/$id-thumb.jpg',
      ),
      title: title,
      tags: tags,
      colors: colors,
    ),
  );

  test('find is source-and-id scoped and survives a catalog restart', () async {
    final first = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));
    await first.remember(<FeedItemEntity>[prismItem('shared', title: 'Night skyline')]);
    await first.remember(<FeedItemEntity>[
      WallhavenFeedItem(
        id: 'shared',
        wallpaper: WallhavenWallpaper(
          core: WallpaperCore(
            id: 'shared',
            source: WallpaperSource.wallhaven,
            fullUrl: 'https://wallhaven.test/shared.jpg',
            thumbnailUrl: 'https://wallhaven.test/thumb.jpg',
          ),
          tags: <String>['mountain'],
        ),
      ),
    ]);

    final restarted = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));

    expect((await restarted.find(WallpaperSource.prism, 'shared'))?.fullUrl, 'https://example.test/shared.jpg');
    expect((await restarted.find(WallpaperSource.wallhaven, 'shared'))?.fullUrl, 'https://wallhaven.test/shared.jpg');
    expect(await restarted.find(WallpaperSource.pexels, 'shared'), isNull);
  });

  test('search covers locally remembered metadata without mixing private records', () async {
    final catalog = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));
    await catalog.remember(<FeedItemEntity>[
      prismItem('one', title: 'Quiet forest', tags: <String>['moss', 'green']),
      prismItem('two', title: 'City lights', tags: <String>['night']),
    ]);

    final matches = await catalog.search('MOSS');

    expect(matches.map((item) => item.id), <String>['one']);
  });

  test('a Prism wall saved before without colours gets them, and keeps them after a restart', () async {
    final first = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));
    await first.remember(<FeedItemEntity>[prismItem('one')]);
    await first.remember(<FeedItemEntity>[
      prismItem('one', colors: <String>['orange']),
    ]);

    final restarted = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));

    final PrismFeedItem match = (await restarted.search('orange')).single as PrismFeedItem;
    expect(match.wallpaper.colors, <String>['orange']);
  });

  test('find and search hide Prism items from the current blocked set', () async {
    final OfflineWallpaperCatalog catalog = OfflineWallpaperCatalog(
      store: DurableJsonStore('catalog', directory: directory),
      blockedUids: () => KnownBlockedCreators(<String>{'blocked-uid'}),
    );
    final FeedItemEntity blocked = PrismFeedItem(
      id: 'blocked',
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: 'blocked',
          source: WallpaperSource.prism,
          fullUrl: 'https://example.test/blocked.jpg',
          thumbnailUrl: 'https://example.test/blocked-thumb.jpg',
          authorEmail: 'private@example.test',
          authorUid: 'blocked-uid',
        ),
        title: 'blocked forest',
      ),
    );
    await catalog.remember(<FeedItemEntity>[blocked]);

    expect(await catalog.find(WallpaperSource.prism, 'blocked'), isNull);
    expect(await catalog.search('forest'), isEmpty);
  });

  test('find and search hide every Prism item while the block list is unknown', () async {
    final OfflineWallpaperCatalog catalog = OfflineWallpaperCatalog(
      store: DurableJsonStore('catalog', directory: directory),
      blockedUids: () => const UnknownBlockedCreators(),
    );
    await catalog.remember(<FeedItemEntity>[
      PrismFeedItem(
        id: 'prism',
        wallpaper: PrismWallpaper(
          core: WallpaperCore(
            id: 'prism',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.test/prism.jpg',
            thumbnailUrl: 'https://example.test/prism-thumb.jpg',
            authorUid: 'creator-uid',
          ),
          title: 'shared forest',
        ),
      ),
      WallhavenFeedItem(
        id: 'wallhaven',
        wallpaper: WallhavenWallpaper(
          core: WallpaperCore(
            id: 'wallhaven',
            source: WallpaperSource.wallhaven,
            fullUrl: 'https://wallhaven.test/wallhaven.jpg',
            thumbnailUrl: 'https://wallhaven.test/thumb.jpg',
          ),
          tags: <String>['shared forest'],
        ),
      ),
    ]);

    expect(await catalog.find(WallpaperSource.prism, 'prism'), isNull);
    expect((await catalog.find(WallpaperSource.wallhaven, 'wallhaven'))?.id, 'wallhaven');
    expect((await catalog.search('forest')).map((item) => item.id), <String>['wallhaven']);
  });

  test('find and search wait for the current block snapshot before exposing catalog items', () async {
    final Completer<BlockedCreators> blockSnapshot = Completer<BlockedCreators>();
    final catalog = OfflineWallpaperCatalog(
      store: DurableJsonStore('catalog', directory: directory),
      blockedUids: () => blockSnapshot.future,
    );
    await catalog.remember(<FeedItemEntity>[
      PrismFeedItem(
        id: 'blocked',
        wallpaper: PrismWallpaper(
          core: WallpaperCore(
            id: 'blocked',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.test/blocked.jpg',
            thumbnailUrl: 'https://example.test/blocked-thumb.jpg',
            authorEmail: 'private@example.test',
            authorUid: 'blocked-uid',
          ),
          title: 'blocked forest',
        ),
      ),
    ]);

    final Future<FeedItemEntity?> find = catalog.find(WallpaperSource.prism, 'blocked');
    final Future<List<FeedItemEntity>> search = catalog.search('forest');
    await Future<void>.delayed(Duration.zero);
    blockSnapshot.complete(KnownBlockedCreators(<String>{'blocked-uid'}));

    expect(await find, isNull);
    expect(await search, isEmpty);
  });

  test('the catalog keeps the newest records when the cumulative byte budget is exceeded', () async {
    final store = DurableJsonStore('catalog', directory: directory);
    final catalog = OfflineWallpaperCatalog(store: store);
    await catalog.remember(<FeedItemEntity>[
      prismItem('old', title: 'a' * 700000),
      prismItem('middle', title: 'b' * 700000),
      prismItem('new', title: 'c' * 700000),
    ]);

    final restarted = OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory));

    expect(await restarted.find(WallpaperSource.prism, 'old'), isNull);
    expect((await restarted.find(WallpaperSource.prism, 'middle'))?.id, 'middle');
    expect((await restarted.find(WallpaperSource.prism, 'new'))?.id, 'new');
  });

  test('remember skips disk writes for unchanged items and writes only changed items in a batch', () async {
    final store = _CountingDurableJsonStore('catalog', directory: directory);
    final catalog = OfflineWallpaperCatalog(store: store);

    final List<FeedItemEntity> initial = <FeedItemEntity>[
      for (var i = 0; i < 20; i++) prismItem('wall-$i', title: 'Title $i', tags: <String>['tag-$i']),
    ];
    await catalog.remember(initial);
    expect(store.writeBatchCalls, 1);
    expect(store.writtenKeysCount, 20);

    // Re-remembering newly constructed but structurally identical items performs 0 writes.
    final List<FeedItemEntity> identicalCopies = <FeedItemEntity>[
      for (var i = 0; i < 20; i++) prismItem('wall-$i', title: 'Title $i', tags: <String>['tag-$i']),
    ];
    await catalog.remember(identicalCopies);
    expect(store.writeBatchCalls, 1);
    expect(store.writtenKeysCount, 20);

    // Updating just 1 item writes only that 1 key in a single batch.
    final List<FeedItemEntity> oneChanged = <FeedItemEntity>[
      for (var i = 0; i < 20; i++)
        prismItem('wall-$i', title: i == 7 ? 'Updated Title 7' : 'Title $i', tags: <String>['tag-$i']),
    ];
    await catalog.remember(oneChanged);
    expect(store.writeBatchCalls, 2);
    expect(store.writtenKeysCount, 21);

    final FeedItemEntity? updated = await catalog.find(WallpaperSource.prism, 'wall-7');
    expect((updated! as PrismFeedItem).wallpaper.title, 'Updated Title 7');
  });

  test('Prism walls with and without colours are not written again after a restart', () async {
    List<FeedItemEntity> walls() => <FeedItemEntity>[
      prismItem('plain'),
      prismItem('coloured', colors: <String>['orange', 'black']),
    ];
    await OfflineWallpaperCatalog(store: DurableJsonStore('catalog', directory: directory)).remember(walls());

    final store = _CountingDurableJsonStore('catalog', directory: directory);
    await OfflineWallpaperCatalog(store: store).remember(walls());

    expect(store.writeBatchCalls, 0);
  });

  test('remember reconciles committed keys into the index on partial batch write failure', () async {
    final store = _PartialFailDurableJsonStore('catalog', directory: directory);
    final catalog = OfflineWallpaperCatalog(store: store);

    await expectLater(
      catalog.remember(<FeedItemEntity>[prismItem('ok-wall', title: 'OK'), prismItem('bad-wall', title: 'Bad')]),
      throwsA(isA<DurableJsonBatchWriteException>()),
    );

    expect((await catalog.find(WallpaperSource.prism, 'ok-wall'))?.id, 'ok-wall');
    expect(await catalog.find(WallpaperSource.prism, 'bad-wall'), isNull);
  });

  test('eviction keeps records in the index when deleteBatch fails for those keys', () async {
    final store = _PartialFailDurableJsonStore('catalog', directory: directory, failDeleteSubstr: 'old');
    final catalog = OfflineWallpaperCatalog(store: store);

    await expectLater(
      catalog.remember(<FeedItemEntity>[
        prismItem('old', title: 'a' * 700000),
        prismItem('middle', title: 'b' * 700000),
        prismItem('new', title: 'c' * 700000),
      ]),
      throwsA(isA<DurableJsonBatchDeleteException>()),
    );

    expect((await catalog.find(WallpaperSource.prism, 'old'))?.id, 'old');
    expect((await catalog.find(WallpaperSource.prism, 'middle'))?.id, 'middle');
    expect((await catalog.find(WallpaperSource.prism, 'new'))?.id, 'new');
  });
}

class _PartialFailDurableJsonStore extends DurableJsonStore {
  _PartialFailDurableJsonStore(super.name, {required super.directory, this.failDeleteSubstr});

  final String? failDeleteSubstr;

  @override
  Future<Map<String, int>> writeBatch(Map<String, Map<String, Object?>> entries) async {
    final Map<String, Map<String, Object?>> okEntries = <String, Map<String, Object?>>{};
    var hadBad = false;
    for (final MapEntry<String, Map<String, Object?>> entry in entries.entries) {
      if (entry.key.contains('bad-wall')) {
        hadBad = true;
      } else {
        okEntries[entry.key] = entry.value;
      }
    }
    final Map<String, int> written = await super.writeBatch(okEntries);
    if (hadBad) {
      throw DurableJsonBatchWriteException(writtenValueSizes: written, cause: StateError('simulated partial write'));
    }
    return written;
  }

  @override
  Future<Set<String>> deleteBatch(Iterable<String> keys) async {
    final String? substr = failDeleteSubstr;
    if (substr == null) return super.deleteBatch(keys);
    final List<String> okKeys = <String>[];
    var hadFailure = false;
    for (final String key in keys) {
      if (key.contains(substr)) {
        hadFailure = true;
      } else {
        okKeys.add(key);
      }
    }
    final Set<String> deleted = await super.deleteBatch(okKeys);
    if (hadFailure) {
      throw DurableJsonBatchDeleteException(deletedKeys: deleted, cause: StateError('simulated partial delete'));
    }
    return deleted;
  }
}

class _CountingDurableJsonStore extends DurableJsonStore {
  _CountingDurableJsonStore(super.name, {required super.directory});

  int writeBatchCalls = 0;
  int writtenKeysCount = 0;

  @override
  Future<Map<String, int>> writeBatch(Map<String, Map<String, Object?>> entries) {
    writeBatchCalls++;
    writtenKeysCount += entries.length;
    return super.writeBatch(entries);
  }
}
