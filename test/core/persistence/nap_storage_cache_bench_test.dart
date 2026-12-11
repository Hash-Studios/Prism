// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/persistence/store_adapters/shared_prefs_store_adapter.dart';
import 'package:Prism/core/persistence/store_value_codec.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/offline_wallpaper_catalog.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BenchPathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _BenchPathProvider(this.pathValue);

  final String pathValue;

  @override
  Future<String?> getApplicationSupportPath() async => pathValue;
}

FeedItemEntity _benchItem(int i, {String prefix = 'wall'}) => PrismFeedItem(
  id: '$prefix-$i',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: '$prefix-$i',
      source: WallpaperSource.prism,
      fullUrl: 'https://cdn.prismwalls.com/full/$prefix-$i.jpg',
      thumbnailUrl: 'https://cdn.prismwalls.com/thumb/$prefix-$i.jpg',
      authorName: 'Creator $i',
      category: 'Abstract',
      resolution: '1440x3200',
      width: 1440,
      height: 3200,
    ),
    title: 'Neon Horizon #$i',
    collections: const <String>['Featured', 'AMOLED'],
    tags: <String>['neon', 'dark', 'amoled', 'tag-$i'],
  ),
);

/// Simulates the legacy uncached SharedPrefsStoreAdapter.get() behavior.
Object? _legacySharedPrefsGet(SharedPreferences prefs, String key) {
  final Object? raw = prefs.get(key);
  if (raw is! String) return raw;
  return StoreValueCodec.decode(raw);
}

/// Simulates the legacy FeedCacheLocalDataSource cold-start read() behavior:
/// calls store.readAll(), runs _snapshotBytes on every record, then reads + decodes target.
Future<FeedSnapshot?> _legacyFeedCacheColdRead(DurableJsonStore store, String source, String scope) async {
  final Map<String, Map<String, Object?>> stored = await store.readAll();
  final Map<String, int> recordBytes = <String, int>{};
  for (final MapEntry<String, Map<String, Object?>> entry in stored.entries) {
    if (!entry.key.startsWith(PersistenceKeys.cacheFeedPrefix)) continue;
    recordBytes[entry.key] = utf8.encode(jsonEncode(entry.value)).length;
  }
  final String key = PersistenceKeys.cacheFeed(source, scope);
  final Map<String, Object?>? raw = await store.read(key);
  if (raw == null) return null;
  if (utf8.encode(jsonEncode(raw)).length > FeedCacheLocalDataSource.maxSnapshotBytes) return null;
  final Map<String, dynamic> map = toJsonMap(raw);
  final DateTime? cachedAt = DateTime.tryParse(map['cachedAtUtc']?.toString() ?? '')?.toUtc();
  if (cachedAt == null) return null;
  final Object? ttlHours = map['ttlHours'];
  return FeedSnapshot(payload: map['payload'], cachedAtUtc: cachedAt, ttlHours: (ttlHours as num?)?.toInt() ?? 1);
}

/// Simulates the legacy OfflineWallpaperCatalog.remember() behavior:
/// per-item jsonEncode(encodeFeedItem) comparison, per-item directory stat scan + write,
/// per-item utf8.encode(jsonEncode(value)), and per-item full sort eviction.
Future<void> _legacyCatalogRemember(
  Directory dir,
  Map<String, ({FeedItemEntity item, DateTime savedAtUtc, int bytes})> records,
  Iterable<FeedItemEntity> items,
) async {
  for (final FeedItemEntity item in items) {
    final String key = '${item.source.wireValue}/${Uri.encodeComponent(item.id.trim())}';
    final DateTime savedAt = DateTime.now().toUtc();
    final Map<String, Object?> itemJson = encodeFeedItem(item);
    final Map<String, Object?> value = <String, Object?>{'savedAtUtc': savedAt.toIso8601String(), 'item': itemJson};
    final existing = records[key];
    if (existing != null && jsonEncode(encodeFeedItem(existing.item)) == jsonEncode(itemJson)) continue;

    // Legacy DurableJsonStore per-write directory scan + 2-stage encode/write + fsync.
    final Uint8List bytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': value}));
    await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
      if (entity is File && path.extension(entity.path) == '.json') {
        await entity.length();
      }
    }
    final File tmp = File(path.join(dir.path, '.legacy_${item.id}.part'));
    final File target = File(path.join(dir.path, '${item.id}.json'));
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);

    records[key] = (item: item, savedAtUtc: savedAt, bytes: utf8.encode(jsonEncode(value)).length);
    final list = records.entries.toList(growable: false)
      ..sort((a, b) => a.value.savedAtUtc.compareTo(b.value.savedAtUtc));
    if (list.isEmpty) continue;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Benchmark 1: SharedPrefsStoreAdapter.get() repeated reads', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'flutter.theme': StoreValueCodec.encode('dark'),
      'flutter.grid_columns': StoreValueCodec.encode(3),
      'flutter.amoled': StoreValueCodec.encode(true),
      'flutter.recent_searches': StoreValueCodec.encode(<String>['amoled', 'minimal', 'neon', 'nature', 'abstract']),
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final SharedPrefsStoreAdapter adapter = SharedPrefsStoreAdapter();
    await adapter.init();

    // Warm up JIT and prime cache.
    for (var i = 0; i < 1000; i++) {
      _legacySharedPrefsGet(prefs, 'theme');
      _legacySharedPrefsGet(prefs, 'grid_columns');
      _legacySharedPrefsGet(prefs, 'amoled');
      adapter.get('theme');
      adapter.get('grid_columns');
      adapter.get('amoled');
    }

    const int iterations = 50000;
    final Stopwatch legacySw = Stopwatch()..start();
    var legacySink = 0;
    for (var i = 0; i < iterations; i++) {
      final Object? a = _legacySharedPrefsGet(prefs, 'theme');
      final Object? b = _legacySharedPrefsGet(prefs, 'grid_columns');
      final Object? c = _legacySharedPrefsGet(prefs, 'amoled');
      if (a != null && b != null && c != null) legacySink++;
    }
    legacySw.stop();

    final Stopwatch newSw = Stopwatch()..start();
    var newSink = 0;
    for (var i = 0; i < iterations; i++) {
      final Object? a = adapter.get('theme');
      final Object? b = adapter.get('grid_columns');
      final Object? c = adapter.get('amoled');
      if (a != null && b != null && c != null) newSink++;
    }
    newSw.stop();

    final double speedup =
        legacySw.elapsedMicroseconds / (newSw.elapsedMicroseconds == 0 ? 1 : newSw.elapsedMicroseconds);
    debugPrint(
      '[NAP BENCH 1] SharedPrefsStoreAdapter.get() (${iterations * 3} primitive reads): '
      'before=${legacySw.elapsedMicroseconds}us, after=${newSw.elapsedMicroseconds}us, '
      'speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(legacySink, iterations);
    expect(newSink, iterations);
  });

  test('Benchmark 2: FeedCacheLocalDataSource cold-start & warm read with 50 snapshots on disk', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('nap_bench_feed_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    PathProviderPlatform.instance = _BenchPathProvider(tempDir.path);

    final Directory durableDir = Directory(path.join(tempDir.path, 'durable_feed'));
    final DurableJsonStore seedStore = DurableJsonStore('feed_cache', directory: durableDir);
    final Map<String, Map<String, Object?>> seedEntries = <String, Map<String, Object?>>{};
    final List<Map<String, Object?>> itemsPayload = <Map<String, Object?>>[
      for (var j = 0; j < 60; j++)
        <String, Object?>{
          'id': 'wall_$j',
          'title': 'Abstract Neon Wallpaper #$j',
          'url': 'https://cdn.prismwalls.com/full/wall_$j.jpg',
          'thumb': 'https://cdn.prismwalls.com/thumb/wall_$j.jpg',
          'tags': <String>['neon', 'amoled', 'minimal', 'dark', '4k', 'tag_$j'],
          'meta': 'padding_' * 30,
        },
    ];
    final String nowIso = DateTime.now().toUtc().toIso8601String();
    for (var i = 0; i < 50; i++) {
      final String key = PersistenceKeys.cacheFeed('prism', 'category_$i');
      seedEntries[key] = <String, Object?>{
        'cachedAtUtc': nowIso,
        'ttlHours': 6,
        'payload': <String, Object?>{'category': i, 'walls': itemsPayload},
      };
    }
    await seedStore.writeBatch(seedEntries);

    // Measure legacy cold-start read (reads all 50 files + _snapshotBytes on each).
    final DurableJsonStore legacyStore = DurableJsonStore('feed_cache', directory: durableDir);
    final Stopwatch legacySw = Stopwatch()..start();
    final FeedSnapshot? legacySnapshot = await _legacyFeedCacheColdRead(legacyStore, 'prism', 'category_25');
    legacySw.stop();
    expect(legacySnapshot, isNotNull);

    // Measure new cold-start single-file read.
    var newColdFileReads = 0;
    final DurableJsonStore newStore = DurableJsonStore(
      'feed_cache',
      directory: durableDir,
      beforeReadContents: (_) async => newColdFileReads++,
    );
    final FeedCacheLocalDataSource newCache = FeedCacheLocalDataSource(store: newStore);
    final Stopwatch newColdSw = Stopwatch()..start();
    final FeedSnapshot? coldSnapshot = await newCache.read(source: 'prism', scope: 'category_25');
    newColdSw.stop();
    expect(coldSnapshot, isNotNull);
    expect(newColdFileReads, 1);

    // Measure warm LRU memory cache read (100 reads).
    const int warmReads = 100;
    final Stopwatch warmSw = Stopwatch()..start();
    for (var i = 0; i < warmReads; i++) {
      final FeedSnapshot? hit = await newCache.read(source: 'prism', scope: 'category_25');
      expect(hit, isNotNull);
    }
    warmSw.stop();
    expect(newColdFileReads, 1);

    final double coldSpeedup =
        legacySw.elapsedMicroseconds / (newColdSw.elapsedMicroseconds == 0 ? 1 : newColdSw.elapsedMicroseconds);
    final double warmPerReadUs = warmSw.elapsedMicroseconds / warmReads;
    final double warmSpeedup = legacySw.elapsedMicroseconds / (warmPerReadUs == 0 ? 1 : warmPerReadUs);
    debugPrint(
      '[NAP BENCH 2] FeedCacheLocalDataSource (50 snapshots, ~${seedEntries.length * 25}KB on disk): '
      'legacyCold=${legacySw.elapsedMicroseconds}us (51 file reads), '
      'newCold=${newColdSw.elapsedMicroseconds}us (1 file read, ${coldSpeedup.toStringAsFixed(1)}x faster), '
      'newWarmLRU=${warmPerReadUs.toStringAsFixed(1)}us/read (0 disk reads, ${warmSpeedup.toStringAsFixed(1)}x faster)',
    );
  });

  test('Benchmark 3: OfflineWallpaperCatalog.remember() batch write & unchanged refresh', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('nap_bench_catalog_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final Directory legacyDir = Directory(path.join(tempDir.path, 'legacy'))..createSync(recursive: true);
    final Directory newDir = Directory(path.join(tempDir.path, 'new'))..createSync(recursive: true);

    // Pre-populate both catalogs with 200 existing wallpapers so directory scan cost is realistic.
    final List<FeedItemEntity> existing200 = <FeedItemEntity>[
      for (var i = 0; i < 200; i++) _benchItem(i, prefix: 'old'),
    ];
    final Map<String, ({FeedItemEntity item, DateTime savedAtUtc, int bytes})> legacyRecords =
        <String, ({FeedItemEntity item, DateTime savedAtUtc, int bytes})>{};
    for (final FeedItemEntity item in existing200) {
      final String key = '${item.source.wireValue}/${Uri.encodeComponent(item.id)}';
      final DateTime ts = DateTime.now().toUtc();
      final Map<String, Object?> val = <String, Object?>{
        'savedAtUtc': ts.toIso8601String(),
        'item': encodeFeedItem(item),
      };
      final Uint8List raw = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': val}));
      File(path.join(legacyDir.path, '${item.id}.json')).writeAsBytesSync(raw);
      legacyRecords[key] = (item: item, savedAtUtc: ts, bytes: raw.length);
    }

    final _CountingBenchStore newCatalogStore = _CountingBenchStore('catalog', directory: newDir);
    final OfflineWallpaperCatalog newCatalog = OfflineWallpaperCatalog(store: newCatalogStore);
    await newCatalog.remember(existing200);
    newCatalogStore.writeBatchCalls = 0;

    // 3a. Initial batch of 50 new wallpapers into a 200-item catalog.
    final List<FeedItemEntity> batch50 = <FeedItemEntity>[for (var i = 0; i < 50; i++) _benchItem(i, prefix: 'batch')];

    final Stopwatch legacyBatchSw = Stopwatch()..start();
    await _legacyCatalogRemember(legacyDir, legacyRecords, batch50);
    legacyBatchSw.stop();

    final Stopwatch newBatchSw = Stopwatch()..start();
    await newCatalog.remember(batch50);
    newBatchSw.stop();
    expect(newCatalogStore.writeBatchCalls, 1);

    // 3b. Re-remembering 50 unchanged wallpapers (newly constructed FeedItemEntity instances).
    final List<FeedItemEntity> refresh50 = <FeedItemEntity>[
      for (var i = 0; i < 50; i++) _benchItem(i, prefix: 'batch'),
    ];

    // Warm up JIT for both paths before measuring steady-state unchanged refresh.
    await _legacyCatalogRemember(legacyDir, legacyRecords, refresh50);
    await newCatalog.remember(refresh50);

    const int refreshRounds = 20;
    final Stopwatch legacyRefreshSw = Stopwatch()..start();
    for (var r = 0; r < refreshRounds; r++) {
      await _legacyCatalogRemember(legacyDir, legacyRecords, refresh50);
    }
    legacyRefreshSw.stop();

    final Stopwatch newRefreshSw = Stopwatch()..start();
    for (var r = 0; r < refreshRounds; r++) {
      await newCatalog.remember(refresh50);
    }
    newRefreshSw.stop();
    expect(newCatalogStore.writeBatchCalls, 1);

    final double batchSpeedup =
        legacyBatchSw.elapsedMicroseconds / (newBatchSw.elapsedMicroseconds == 0 ? 1 : newBatchSw.elapsedMicroseconds);
    final double refreshSpeedup =
        legacyRefreshSw.elapsedMicroseconds /
        (newRefreshSw.elapsedMicroseconds == 0 ? 1 : newRefreshSw.elapsedMicroseconds);

    debugPrint(
      '[NAP BENCH 3a] OfflineWallpaperCatalog.remember(50 new items into 200-item catalog): '
      'before=${legacyBatchSw.elapsedMicroseconds}us, after=${newBatchSw.elapsedMicroseconds}us, '
      'speedup=${batchSpeedup.toStringAsFixed(1)}x',
    );
    debugPrint(
      '[NAP BENCH 3b] OfflineWallpaperCatalog.remember(50 unchanged items x$refreshRounds rounds): '
      'before=${legacyRefreshSw.elapsedMicroseconds}us, after=${newRefreshSw.elapsedMicroseconds}us, '
      'speedup=${refreshSpeedup.toStringAsFixed(1)}x',
    );
  });
}

class _CountingBenchStore extends DurableJsonStore {
  _CountingBenchStore(super.name, {required super.directory});

  int writeBatchCalls = 0;

  @override
  Future<Map<String, int>> writeBatch(Map<String, Map<String, Object?>> entries) {
    writeBatchCalls++;
    return super.writeBatch(entries);
  }
}
