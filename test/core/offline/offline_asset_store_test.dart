import 'dart:async';
import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/features/ios_shortcuts/data/native_asset_paths_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory assets;
  late _MockCacheManager cache;

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => root.path,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-offline-assets-');
    assets = Directory('${root.path}/retained');
    cache = _MockCacheManager();
    when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
  });

  Future<cache_file.File> cacheFile(File source, String name) async {
    final cached = await IOFileSystem(
      'prism-offline-test',
    ).createFile('${DateTime.now().microsecondsSinceEpoch}-$name');
    await cached.writeAsBytes(await source.readAsBytes());
    return cached;
  }

  tearDown(() async {
    await root.delete(recursive: true);
    OfflineAssetStore.testOverride = null;
  });

  test('retains a flushed copy that resolves after a store restart', () async {
    final source = File('${root.path}/download.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    final saved = await store.retain('wall-1', file: source);
    source.writeAsBytesSync(<int>[9]);

    final restarted = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(await restarted.resolve('wall-1', allowNetwork: false).then((file) => file.readAsBytes()), <int>[
      0xff,
      0xd8,
      0xff,
      0xe0,
    ]);
    expect(saved.existsSync(), isTrue);
    expect(await restarted.storedBytes, 4);
    expect(await restarted.localPaths(), <String, String>{'wall-1': saved.path});
  });

  test('concurrent retains of the same source create one saved copy', () async {
    final source = File('${root.path}/deduplicated.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    final retained = await Future.wait(<Future<File>>[
      store.retain('wall-deduplicated', file: source),
      store.retain('wall-deduplicated', file: source),
    ]);

    expect(retained[0].path, retained[1].path);
    expect(await Directory('${assets.path}/assets').list().length, 1);
  });

  test('evicts least-recently-used entries to stay within the byte budget without throwing', () async {
    final small = File('${root.path}/small.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final large = File('${root.path}/large.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedBytes: 5);
    final retainedFirst = await store.retain('first', file: small);

    final retainedSecond = await store.retain('second', file: large);

    expect(await retainedFirst.exists(), isFalse);
    expect(await retainedSecond.readAsBytes(), <int>[0xff, 0xd8, 0xff, 0xe0]);
    expect(await store.lookup('first'), isNull);
    expect(await store.lookup('second'), isNotNull);
    expect(await store.storedBytes, 4);
  });

  test('rejects a single file larger than the entire byte budget without evicting saved content', () async {
    final small = File('${root.path}/small.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final oversized = File('${root.path}/oversized.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedBytes: 5);
    final retained = await store.retain('first', file: small);

    await expectLater(store.retain('too-big', file: oversized), throwsA(isA<OfflineAssetStoreLimitException>()));

    expect(await retained.readAsBytes(), <int>[0xff, 0xd8, 0xff]);
    expect(await store.lookup('too-big'), isNull);
    expect(await store.storedBytes, 3);
  });

  test('uses valid stale full-cache bytes before considering the network', () async {
    final stale = File('${root.path}/stale.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final cachedStale = await cacheFile(stale, 'stale.jpg');
    when(
      () => cache.getFileFromCache('https://example.test/wall.jpg'),
    ).thenAnswer((_) async => FileInfo(cachedStale, FileSource.Cache, DateTime(2000), 'https://example.test/wall.jpg'));
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    final resolved = await store.resolve('https://example.test/wall.jpg', allowNetwork: false);

    expect(await resolved.readAsBytes(), <int>[0xff, 0xd8, 0xff]);
    verifyNever(() => cache.getSingleFile(any()));
    expect(await store.localPaths(), isEmpty);
  });

  test('finds a cached full image that the loaded in-memory index does not know', () async {
    const String url = 'https://example.test/not-indexed.jpg';
    final File source = File('${root.path}/not-indexed.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final cache_file.File cached = await cacheFile(source, 'not-indexed.jpg');
    when(
      () => cache.getFileFromCache(url),
    ).thenAnswer((_) async => FileInfo(cached, FileSource.Cache, DateTime(2000), url));
    final IndexedFullImageCacheManager indexed = IndexedFullImageCacheManager(() => cache);
    PrismFullImageCache.testOverride = indexed;
    addTearDown(() => PrismFullImageCache.testOverride = null);
    expect(indexed.isIndexLoaded, isTrue);
    expect(indexed.getCachedFileSync(url), isNull);

    final File? found = await OfflineAssetStore(directory: assets).lookup(url);

    expect(found?.path, cached.path);
    expect(indexed.getCachedFileSync(url)?.path, cached.path);
  });

  test('retaining a source repairs a missing manifest file before using stale cache bytes', () async {
    const source = 'https://example.test/missing-retained.jpg';
    final stale = File('${root.path}/stale-retained.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final cachedStale = await cacheFile(stale, 'stale-retained.jpg');
    when(
      () => cache.getFileFromCache(source),
    ).thenAnswer((_) async => FileInfo(cachedStale, FileSource.Cache, DateTime(2000), source));
    await DurableJsonStore(
      'asset_manifest',
      directory: assets,
    ).write(source, <String, Object?>{'file': 'assets/no-longer-there.asset', 'bytes': 3});
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    final retained = await store.retain(source).timeout(const Duration(seconds: 10));

    expect(await retained.readAsBytes(), <int>[0xff, 0xd8, 0xff]);
    expect(await store.localPaths(), <String, String>{source: retained.path});
  });

  test('manifest paths stay relative when the app support root moves', () async {
    final source = File('${root.path}/portable.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    await store.retain('wall-portable', file: source);
    final manifest = DurableJsonStore('asset_manifest', directory: assets);
    expect((await manifest.read('wall-portable'))!['file'], startsWith('assets/'));
    final movedRoot = Directory('${root.path}/moved-offline-assets');
    await assets.rename(movedRoot.path);

    final restarted = OfflineAssetStore(directory: movedRoot, cacheManager: cache);
    final file = await restarted.resolve('wall-portable', allowNetwork: false);

    expect(file.path, startsWith(movedRoot.path));
    expect(await file.readAsBytes(), <int>[0xff, 0xd8, 0xff]);
  });

  test('startup sweep removes abandoned part and orphan asset files', () async {
    final assetFiles = Directory('${assets.path}/assets')..createSync(recursive: true);
    final part = File('${assetFiles.path}/interrupted.asset.part')..writeAsBytesSync(<int>[1]);
    final orphan = File('${assetFiles.path}/orphan.asset')..writeAsBytesSync(<int>[2]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(await store.localPaths(), isEmpty);

    expect(await part.exists(), isFalse);
    expect(await orphan.exists(), isFalse);
  });

  test('rejects invalid image bytes without leaving a partial file or manifest record', () async {
    final invalid = File('${root.path}/not-an-image.jpg')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    await expectLater(store.retain('invalid', file: invalid), throwsA(isA<FormatException>()));

    expect(await store.lookup('invalid'), isNull);
    expect(await Directory('${assets.path}/assets').exists(), isFalse);
  });

  test('failed persistence does not report success or poison a later retain', () async {
    final blocked = File('${root.path}/blocked-offline-root')..writeAsStringSync('not a directory');
    final source = File('${root.path}/recoverable.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final store = OfflineAssetStore(directory: Directory(blocked.path), cacheManager: cache);

    await expectLater(store.retain('recoverable', file: source), throwsA(isA<FileSystemException>()));
    blocked.deleteSync();
    Directory(blocked.path).createSync();

    final retained = await store.retain('recoverable', file: source);

    expect(await retained.exists(), isTrue);
    expect(await store.localPaths(), contains('recoverable'));
  });

  test('remove wins over a retain waiting for network resolution', () async {
    const source = 'https://example.test/pending-remove.jpg';
    final downloaded = File('${root.path}/pending-remove.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final resolution = Completer<cache_file.File>();
    when(() => cache.getSingleFile(source)).thenAnswer((_) => resolution.future);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    final pendingRetain = store.retain(source);

    await store.remove(source);
    resolution.complete(await cacheFile(downloaded, 'pending-remove.jpg'));

    await expectLater(pendingRetain, throwsA(isA<OfflineAssetRetainCancelledException>()));
    expect(await store.lookup(source), isNull);
    final retainedAgain = await store.retain(source, file: downloaded);
    expect(await retainedAgain.exists(), isTrue);
  });

  test('clearRetained wins over retains waiting for network resolution', () async {
    const source = 'https://example.test/pending-clear.jpg';
    final downloaded = File('${root.path}/pending-clear.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final resolution = Completer<cache_file.File>();
    when(() => cache.getSingleFile(source)).thenAnswer((_) => resolution.future);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    final pendingRetain = store.retain(source);

    await store.clearRetained();
    resolution.complete(await cacheFile(downloaded, 'pending-clear.jpg'));

    await expectLater(pendingRetain, throwsA(isA<OfflineAssetRetainCancelledException>()));
    expect(await store.localPaths(), isEmpty);
    expect(await store.storedBytes, 0);
  });

  test('asset-count capacity evicts the least-recently-used entry and promotes looked-up entries', () async {
    final first = File('${root.path}/first-at-capacity.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final second = File('${root.path}/second-at-capacity.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final third = File('${root.path}/third-at-capacity.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe1]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2);
    final retainedFirst = await store.retain('first', file: first);
    final retainedSecond = await store.retain('second', file: second);

    // Touch 'first' so 'second' becomes the least-recently-used entry.
    expect((await store.lookup('first'))?.path, retainedFirst.path);

    final retainedThird = await store.retain('third', file: third);

    expect(await retainedFirst.exists(), isTrue);
    expect(await retainedSecond.exists(), isFalse);
    expect(await retainedThird.exists(), isTrue);
    expect((await store.localPaths()).keys, unorderedEquals(<String>['first', 'third']));
    expect(await store.storedBytes, 7);
  });

  test('repairs a retained manifest entry whose file was deleted', () async {
    final original = File('${root.path}/original.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    final saved = await store.retain('wall-2', file: original);
    await saved.delete();

    expect(await store.lookup('wall-2'), isNull);
    expect(await store.localPaths(), isEmpty);
    expect(await store.storedBytes, 0);
  });

  test('rejects a manifest path outside the retained root', () async {
    final outside = File('${root.path}/outside.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final manifest = DurableJsonStore('asset_manifest', directory: assets);
    await manifest.write('wall-traversal', <String, Object?>{'file': '../outside.jpg', 'bytes': 3});
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(await store.lookup('wall-traversal'), isNull);
    expect(await outside.exists(), isTrue);
    expect(await manifest.read('wall-traversal'), isNull);
  });

  test('does not follow a symlinked assets directory outside the retained root', () async {
    final outside = Directory('${root.path}/outside-assets')..createSync();
    final external = File('${outside.path}/external.asset')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    await assets.create(recursive: true);
    final assetDirectory = Link('${assets.path}/assets');
    await assetDirectory.create(outside.path);
    final manifest = DurableJsonStore('asset_manifest', directory: assets);
    await manifest.write('external', <String, Object?>{'file': 'assets/external.asset', 'bytes': 3});
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(await store.lookup('external'), isNull);
    final image = File('${root.path}/symlink-save.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    await expectLater(store.retain('symlink-save', file: image), throwsA(isA<FileSystemException>()));
    expect(await external.exists(), isTrue);
  });

  test('a retained file must match its manifest byte count', () async {
    final assetFiles = Directory('${assets.path}/assets')..createSync(recursive: true);
    final retained = File('${assetFiles.path}/retained.asset')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final manifest = DurableJsonStore('asset_manifest', directory: assets);
    await manifest.write('wall-size', <String, Object?>{'file': 'assets/retained.asset', 'bytes': 4});
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(await store.lookup('wall-size'), isNull);
    expect(await retained.exists(), isFalse);
    expect(await manifest.read('wall-size'), isNull);
  });

  test('does not report empty or unreadable cached files as successful resolution', () async {
    final empty = File('${root.path}/empty.jpg')..createSync();
    final cachedEmpty = await cacheFile(empty, 'empty.jpg');
    when(() => cache.getFileFromCache('https://example.test/empty.jpg')).thenAnswer(
      (_) async => FileInfo(cachedEmpty, FileSource.Cache, DateTime(2000), 'https://example.test/empty.jpg'),
    );
    when(() => cache.getSingleFile('https://example.test/empty.jpg')).thenThrow(const SocketException('offline'));
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);

    await expectLater(store.resolve('https://example.test/empty.jpg'), throwsA(isA<SocketException>()));
  });

  test('remove and clearRetained only remove explicitly retained content', () async {
    final first = File('${root.path}/first.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final second = File('${root.path}/second.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final store = OfflineAssetStore(directory: assets, cacheManager: cache);
    final firstSaved = await store.retain('first', file: first);
    final secondSaved = await store.retain('second', file: second);

    await store.remove('first');
    expect(await firstSaved.exists(), isFalse);
    expect(await secondSaved.exists(), isTrue);
    await store.clearRetained();
    expect(await secondSaved.exists(), isFalse);
    expect(await store.storedBytes, 0);
  });

  test('lookupSync and mayHaveEntry stay consistent across retain, remove, clearRetained, and restart', () async {
    const String urlA = 'https://example.test/sync-a.jpg';
    const String urlB = 'https://example.test/sync-b.jpg';
    final File first = File('${root.path}/sync-a.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
    final File second = File('${root.path}/sync-b.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
    final OfflineAssetStore store = OfflineAssetStore(directory: assets, cacheManager: cache);

    expect(store.lookupSync(urlA), isNull);
    expect(store.mayHaveEntry(urlA), isFalse);

    final File retainedA = await store.retain(urlA, file: first);
    final File retainedB = await store.retain(urlB, file: second);
    expect(store.lookupSync(urlA)?.path, retainedA.path);
    expect(store.mayHaveEntry(urlA), isTrue);
    expect(store.lookupSync(urlB)?.path, retainedB.path);

    // A restarted store populates its in-memory index when localPaths/lookup runs.
    final OfflineAssetStore restarted = OfflineAssetStore(directory: assets, cacheManager: cache);
    expect(restarted.lookupSync(urlA), isNull);
    await restarted.localPaths();
    expect(restarted.lookupSync(urlA)?.path, retainedA.path);
    expect(restarted.lookupSync(urlB)?.path, retainedB.path);
    expect(restarted.lookupSync('https://example.test/never-retained.jpg'), isNull);
    expect(restarted.mayHaveEntry('https://example.test/never-retained.jpg'), isFalse);

    await store.remove(urlA);
    expect(store.lookupSync(urlA), isNull);
    expect(store.mayHaveEntry(urlA), isFalse);
    expect(store.lookupSync(urlB)?.path, retainedB.path);

    await store.clearRetained();
    expect(store.lookupSync(urlB), isNull);
    expect(store.mayHaveEntry(urlB), isFalse);
    verifyNever(() => cache.getFileFromCache('https://example.test/never-retained.jpg'));
  });

  group('presigned R2 stable cache keys', () {
    test('strips volatile X-Amz-* params while preserving non-Amz params and returns null for plain URLs', () {
      const String presignedA =
          'https://bucket.r2.cloudflarestorage.com/originals/wall-42.jpg'
          '?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=credA&X-Amz-Date=20261211T000000Z'
          '&X-Amz-Expires=300&X-Amz-SignedHeaders=host&X-Amz-Signature=sigA';
      const String presignedB =
          'https://bucket.r2.cloudflarestorage.com/originals/wall-42.jpg'
          '?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=credB&X-Amz-Date=20261211T010000Z'
          '&X-Amz-Expires=300&X-Amz-SignedHeaders=host&X-Amz-Signature=sigB';
      const String withExtraParam =
          'https://bucket.r2.cloudflarestorage.com/originals/wall-42.jpg?v=2&x-amz-signature=sigC';

      expect(
        OfflineAssetStore.stableCacheKey(presignedA),
        'https://bucket.r2.cloudflarestorage.com/originals/wall-42.jpg',
      );
      expect(OfflineAssetStore.stableCacheKey(presignedB), OfflineAssetStore.stableCacheKey(presignedA));
      expect(
        OfflineAssetStore.stableCacheKey(withExtraParam),
        'https://bucket.r2.cloudflarestorage.com/originals/wall-42.jpg?v=2',
      );
      expect(OfflineAssetStore.stableCacheKey('https://cdn.example.test/wall.jpg'), isNull);
      expect(OfflineAssetStore.stableCacheKey('https://cdn.example.test/wall.jpg?w=1440&fm=webp'), isNull);
      expect(OfflineAssetStore.stableCacheKey('/tmp/local.jpg'), isNull);
    });

    test('resolve stores presigned R2 URLs under stable key and subsequent presigned URLs hit disk cache', () async {
      const String stableKey = 'https://bucket.r2.cloudflarestorage.com/originals/wall-99.jpg';
      const String presignedFirst = '$stableKey?X-Amz-Date=20261211T000000Z&X-Amz-Signature=sig1';
      const String presignedSecond = '$stableKey?X-Amz-Date=20261211T020000Z&X-Amz-Signature=sig2';
      final File image = File('${root.path}/wall-99.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
      final cache_file.File cached = await cacheFile(image, 'wall-99.jpg');

      when(() => cache.getSingleFile(presignedFirst, key: stableKey)).thenAnswer((_) async => cached);
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);

      final File first = await store.resolve(presignedFirst);
      expect(await first.readAsBytes(), <int>[0xff, 0xd8, 0xff, 0xe0]);
      verify(() => cache.getSingleFile(presignedFirst, key: stableKey)).called(1);

      when(
        () => cache.getFileFromCache(stableKey),
      ).thenAnswer((_) async => FileInfo(cached, FileSource.Cache, DateTime(2099), stableKey));

      final File? second = await store.lookup(presignedSecond);
      expect(second?.path, cached.path);
      verifyNever(() => cache.getSingleFile(presignedSecond, key: any(named: 'key')));
    });

    test('lookup falls back to a file cached under the raw presigned URL', () async {
      const String presigned =
          'https://bucket.r2.cloudflarestorage.com/originals/wall-7.jpg?X-Amz-Date=20261211T000000Z&X-Amz-Signature=s';
      final File image = File('${root.path}/wall-7.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
      final cache_file.File cached = await cacheFile(image, 'wall-7.jpg');
      when(
        () => cache.getFileFromCache(presigned),
      ).thenAnswer((_) async => FileInfo(cached, FileSource.Cache, DateTime(2099), presigned));
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);

      final File? found = await store.lookup(presigned);

      expect(found?.path, cached.path);
      verify(() => cache.getFileFromCache('https://bucket.r2.cloudflarestorage.com/originals/wall-7.jpg')).called(1);
    });
  });

  group('retained index', () {
    File image(String name, [int extra = 0]) =>
        File('${root.path}/$name.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, ...List<int>.filled(extra, 1)]);

    test('a file that could not be decoded is hidden but still counts until it is deleted', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
      final File broken = await store.retain('broken', file: image('broken', 5));

      store.evictFromSyncIndex('broken');

      expect(store.lookupSync('broken'), isNull);
      expect(store.mayHaveEntry('broken'), isFalse);
      expect(await store.lookupRetained('broken'), isNull);
      expect(await store.storedBytes, 8);
      await store.retain('next', file: image('next'));
      expect(await broken.exists(), isFalse);
      expect(await store.storedBytes, 3);
    });

    test('lookupRetained drops a truncated file that kept its image header', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);
      final File saved = await store.retain('cut', file: image('cut', 20));
      saved.writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);

      expect(await store.lookupRetained('cut'), isNull);
      expect(await saved.exists(), isFalse);
      expect(await store.storedBytes, 0);
    });

    test('a lookup keeps its place in the eviction order after a restart', () async {
      final store = OfflineAssetStore(
        directory: assets,
        cacheManager: cache,
        maxRetainedAssets: 2,
        // Stands still, so every access is in one second. Later than the real file times, which count too.
        clock: () => DateTime(2100, 1, 1, 12, 0, 0, 500),
      );
      final File a = await store.retain('a', file: image('a'));
      final File b = await store.retain('b', file: image('b'));
      expect((await store.lookupRetained('a'))?.path, a.path);
      // Some file systems keep only whole seconds, so the same second must be enough.
      final int seconds = a.lastModifiedSync().millisecondsSinceEpoch ~/ 1000;
      a.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(seconds * 1000));

      final restarted = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2);
      await restarted.retain('c', file: image('c'));

      expect(await a.exists(), isTrue);
      expect(await b.exists(), isFalse);
    });

    test('a scan keeps a copy that replaced the file it started with', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);
      for (int i = 0; i < 20; i++) {
        await store.retain('wall', file: image('old-$i', i));
        final Future<Map<String, String>> scan = store.localPaths();
        final File replacement = await store.retain('wall', file: image('new-$i', i + 1));
        await scan;

        expect(store.lookupSync('wall')?.path, replacement.path);
        expect(await replacement.exists(), isTrue);
        expect((await store.localPaths())['wall'], replacement.path);
      }
    });

    test('a retained file can be the input of the retain that evicts it', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
      final File a = await store.retain('a', file: image('a', 4));

      final File b = await store.retain('b', file: a);

      expect(await b.length(), 7);
      expect(await a.exists(), isFalse);
      expect(await store.localPaths(), <String, String>{'b': b.path});
    });

    test('a lookup that ends after a remove does not bring the file back', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);
      for (int i = 0; i < 40; i++) {
        await store.retain('wall', file: image('wall', 5));
        final Future<void> removed = Future<void>.delayed(Duration(microseconds: i * 40), () => store.remove('wall'));
        await Future.wait(<Future<void>>[
          removed,
          for (int j = 0; j < 6; j++)
            Future<void>.delayed(
              Duration(microseconds: j * 150),
              () => j.isEven ? store.lookupRetained('wall') : store.lookup('wall'),
            ),
        ]);

        expect(store.lookupSync('wall'), isNull, reason: 'round $i');
        expect(await store.storedBytes, 0, reason: 'round $i');
      }
    });

    test('a lookup does not show a file again that could not be decoded', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache);
      await store.retain('broken', file: image('broken', 5));
      store.evictFromSyncIndex('broken');

      await store.lookup('broken');
      expect(store.lookupSync('broken'), isNull);

      final File replacement = await store.retain('broken', file: image('good', 6));
      expect(store.lookupSync('broken')?.path, replacement.path);
    });

    test('a lookup keeps its place after the user moves the clock back', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2);
      final File a = await store.retain('a', file: image('a'));
      final File b = await store.retain('b', file: image('b'));
      final manifest = DurableJsonStore('asset_manifest', directory: assets);
      final int tomorrow = DateTime.now().add(const Duration(days: 1)).microsecondsSinceEpoch;
      for (final (String key, int accessedAt) in <(String, int)>[('a', tomorrow), ('b', tomorrow + 1)]) {
        await manifest.write(key, <String, Object?>{...(await manifest.read(key))!, 'accessedAt': accessedAt});
      }

      await OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2).lookupRetained('a');
      final restarted = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2);
      await restarted.lookupRetained('a');
      final again = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 2);
      await again.retain('c', file: image('c'));

      expect(await a.exists(), isTrue);
      expect(await b.exists(), isFalse);
    });

    test('withPaths holds off an eviction until its paths are used', () async {
      final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
      final File a = await store.retain('a', file: image('a'));
      final Completer<void> release = Completer<void>();
      final Completer<Map<String, String>> found = Completer<Map<String, String>>();

      final Future<void> using = store.withPaths(<String>['a', 'missing'], (Map<String, String> paths) async {
        found.complete(paths);
        await release.future;
      });
      expect(await found.future, <String, String>{'a': a.path});
      final Future<File> next = store.retain('b', file: image('b'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await a.exists(), isTrue);

      release.complete();
      await using;
      await next;
      expect(await a.exists(), isFalse);
    });

    group('a published day and night wall', () {
      late File wall;

      setUp(() async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 3);
        wall = await store.retain('https://example.test/day.jpg', file: image('day'));
        await store.retain('b', file: image('b'));
        await store.retain('c', file: image('c'));
        await NativeAssetPathsStore.replaceGroup('daynight', <String, String>{
          'https://example.test/day.jpg': wall.path.substring(assets.path.length + 1),
        });
      });

      test('is not evicted to make room, and a store with no other file refuses the new one', () async {
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 3);
        await store.retain('d', file: image('d'));
        expect((await store.localPaths()).keys, unorderedEquals(<String>['https://example.test/day.jpg', 'c', 'd']));

        final full = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
        await expectLater(full.retain('e', file: image('e')), throwsA(isA<OfflineAssetStoreLimitException>()));
        expect(await wall.exists(), isTrue);
      });

      test('is not evicted by the startup sweep, and can be evicted once it is unpublished', () async {
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
        expect((await store.localPaths()).keys, <String>['https://example.test/day.jpg']);

        await NativeAssetPathsStore.replaceGroup('daynight', const <String, String>{});
        await store.retain('e', file: image('e'));
        expect(await wall.exists(), isFalse);
      });

      test('does not cost the other walls when a new one has no room next to it', () async {
        final int wallBytes = await wall.length();
        final big = File('${root.path}/big.jpg')
          ..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, ...List<int>.filled(wallBytes * 3, 1)]);
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedBytes: wallBytes * 3 + 3);

        await expectLater(store.retain('big', file: big), throwsA(isA<OfflineAssetStoreLimitException>()));
        expect((await store.localPaths()).keys, unorderedEquals(<String>['https://example.test/day.jpg', 'b', 'c']));
      });

      test('keeps its file when a newer copy replaces it, until it is unpublished', () async {
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 3);
        final File newer = await store.retain('https://example.test/day.jpg', file: image('newer'));
        expect(newer.path, isNot(wall.path));
        expect(await wall.exists(), isTrue);

        await OfflineAssetStore(directory: assets, cacheManager: cache).localPaths();
        expect(await wall.exists(), isTrue);

        await NativeAssetPathsStore.replaceGroup('daynight', const <String, String>{});
        await OfflineAssetStore(directory: assets, cacheManager: cache).localPaths();
        expect(await wall.exists(), isFalse);
        expect(await newer.exists(), isTrue);
      });

      test('counts toward both limits after a newer copy replaces it, also after a restart', () async {
        final int before = await OfflineAssetStore(directory: assets, cacheManager: cache).storedBytes;
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 3);
        final File newer = await store.retain('https://example.test/day.jpg', file: image('newer'));

        final Map<String, String> left = await store.localPaths();
        expect(left.keys, unorderedEquals(<String>['https://example.test/day.jpg', 'c']));
        expect(await store.storedBytes, before);
        expect(await OfflineAssetStore(directory: assets, cacheManager: cache).storedBytes, before);

        await NativeAssetPathsStore.replaceGroup('daynight', const <String, String>{});
        await store.retain('d', file: image('d'));
        expect(await wall.exists(), isFalse);
        expect(await newer.exists(), isTrue);
      });

      test('counts toward the asset limit of a later save while a newer copy is next to it', () async {
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 3);
        await store.retain('https://example.test/day.jpg', file: image('newer'));
        await store.retain('d', file: image('d'));

        expect((await store.localPaths()).keys, unorderedEquals(<String>['https://example.test/day.jpg', 'd']));
        expect(await wall.exists(), isTrue);
      });

      for (final (String name, Future<void> Function(OfflineAssetStore store) drop)
          in <(String, Future<void> Function(OfflineAssetStore))>[
            ('a lookup', (store) => store.lookup('https://example.test/day.jpg')),
            ('a remove', (store) => store.remove('https://example.test/day.jpg')),
          ]) {
        test('does not count any more after $name deletes its damaged file', () async {
          final int others = await File('${root.path}/b.jpg').length() + await File('${root.path}/c.jpg').length();
          wall.writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 1]);
          final store = OfflineAssetStore(directory: assets, cacheManager: cache);
          expect(await store.storedBytes, others + 4);

          await drop(store);
          expect(await wall.exists(), isFalse);
          expect(await store.storedBytes, others);
        });
      }

      test('refuses a newer copy that has no room next to the published one', () async {
        final store = OfflineAssetStore(directory: assets, cacheManager: cache, maxRetainedAssets: 1);
        await expectLater(
          store.retain('https://example.test/day.jpg', file: image('newer')),
          throwsA(isA<OfflineAssetStoreLimitException>()),
        );
        expect((await store.localPaths())['https://example.test/day.jpg'], wall.path);
      });

      test('keeps its file when the sweep finds no record of it', () async {
        await DurableJsonStore('asset_manifest', directory: assets).delete('https://example.test/day.jpg');
        await OfflineAssetStore(directory: assets, cacheManager: cache).localPaths();
        expect(await wall.exists(), isTrue);
      });
    });
  });
}
