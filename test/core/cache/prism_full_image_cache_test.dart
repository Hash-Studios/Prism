import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _MockCacheFile extends Mock implements cache_file.File {}

void main() {
  setUpAll(() => registerFallbackValue(Uint8List(0)));
  tearDown(() => PrismFullImageCache.testOverride = null);

  test('the full image cache has its own key and a smaller budget than the thumbnail cache', () {
    expect(PrismFullImageCache.key, 'prism_full');
    expect(PrismFullImageCache.key, isNot(PrismImageCache.key));
    expect(PrismFullImageCache.maxObjects, 60);
    expect(PrismFullImageCache.stalePeriod, const Duration(days: 7));
  });

  test('IndexedFullImageCacheManager misses in O(1) without instantiating the delegate', () {
    int delegateCreations = 0;
    final IndexedFullImageCacheManager manager = IndexedFullImageCacheManager(() {
      delegateCreations++;
      return _MockCacheManager();
    });
    PrismFullImageCache.testOverride = manager;

    expect(PrismFullImageCache.hasSyncIndex, isTrue);
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/uncached.jpg'), isNull);
    expect(delegateCreations, 0);
  });

  test('IndexedFullImageCacheManager keeps sync index consistent across put/get/stream/remove/empty/LRU', () async {
    final _MockCacheManager delegate = _MockCacheManager();
    final IndexedFullImageCacheManager manager = IndexedFullImageCacheManager(() => delegate, maxEntries: 2);
    PrismFullImageCache.testOverride = manager;

    final _MockCacheFile fileA = _MockCacheFile();
    final _MockCacheFile fileB = _MockCacheFile();
    final _MockCacheFile fileC = _MockCacheFile();
    when(() => delegate.getSingleFile('https://example.test/a.jpg')).thenAnswer((_) async => fileA);
    when(() => delegate.getFileStream('https://example.test/b.jpg', withProgress: false)).thenAnswer(
      (_) =>
          Stream<FileResponse>.value(FileInfo(fileB, FileSource.Cache, DateTime(2100), 'https://example.test/b.jpg')),
    );
    when(() => delegate.putFile('https://example.test/c.jpg', any())).thenAnswer((_) async => fileC);
    when(() => delegate.removeFile(any())).thenAnswer((_) async {});
    when(() => delegate.emptyCache()).thenAnswer((_) async {});

    await manager.getSingleFile('https://example.test/a.jpg');
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/a.jpg'), same(fileA));

    await manager.getFileStream('https://example.test/b.jpg').drain<void>();
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/b.jpg'), same(fileB));

    // Inserting a 3rd entry evicts oldest (a) due to maxEntries: 2.
    await manager.putFile('https://example.test/c.jpg', Uint8List.fromList(<int>[1, 2, 3]));
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/a.jpg'), isNull);
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/b.jpg'), same(fileB));
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/c.jpg'), same(fileC));

    await manager.removeFile('https://example.test/b.jpg');
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/b.jpg'), isNull);
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/c.jpg'), same(fileC));

    PrismFullImageCache.evictFromSyncIndex('https://example.test/c.jpg');
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/c.jpg'), isNull);

    when(
      () => delegate.getFileFromCache('https://example.test/a.jpg'),
    ).thenAnswer((_) async => FileInfo(fileA, FileSource.Cache, DateTime(2100), 'https://example.test/a.jpg'));
    await manager.getFileFromCache('https://example.test/a.jpg');
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/a.jpg'), isA<File>());

    await manager.emptyCache();
    expect(PrismFullImageCache.getCachedFileSync('https://example.test/a.jpg'), isNull);
  });

  test('IndexedFullImageCacheManager restores persisted live files and prunes missing ones without delegate', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('prism-full-index-test-');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final File liveFile = File('${tempDir.path}/live.jpg')..writeAsBytesSync(<int>[1, 2, 3]);
    final String gonePath = '${tempDir.path}/gone.jpg';

    final DurableJsonStore store = DurableJsonStore('prism_full_index_unit', directory: tempDir);
    await store.write('entries', <String, Object?>{
      'https://example.test/live.jpg': liveFile.path,
      'https://example.test/gone.jpg': gonePath,
    });

    var delegateCreations = 0;
    final IndexedFullImageCacheManager restarted = IndexedFullImageCacheManager(() {
      delegateCreations++;
      return _MockCacheManager();
    }, indexStore: store);

    expect(restarted.isIndexLoaded, isFalse);
    await restarted.warmIndex();
    expect(restarted.isIndexLoaded, isTrue);
    expect(restarted.getCachedFileSync('https://example.test/live.jpg')?.path, liveFile.path);
    expect(restarted.getCachedFileSync('https://example.test/gone.jpg'), isNull);
    expect(delegateCreations, 0);
  });
}
