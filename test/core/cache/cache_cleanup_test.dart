import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/cache/prism_live_video_cache.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/app_icons_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/cache_maintenance_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_cache_manager/src/cache_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

import '../../support/in_memory_local_store.dart';

class _MockAppIconsLocal extends Mock implements AppIconsLocalDataSource {}

class _InMemoryCacheRepo implements CacheInfoRepository {
  final Map<String, CacheObject> _byKey = <String, CacheObject>{};
  int _nextId = 1;

  @override
  Future<bool> open() async => true;

  @override
  Future<bool> close() async => true;

  @override
  Future<void> deleteDataFile() async => _byKey.clear();

  @override
  Future<bool> exists() async => true;

  @override
  Future<CacheObject> insert(CacheObject cacheObject, {bool setTouchedToNow = true}) async {
    final obj = CacheObject(
      cacheObject.url,
      key: cacheObject.key,
      relativePath: cacheObject.relativePath,
      validTill: cacheObject.validTill,
      eTag: cacheObject.eTag,
      id: cacheObject.id ?? _nextId++,
      length: cacheObject.length,
      touched: setTouchedToNow ? DateTime.now() : cacheObject.touched,
    );
    _byKey[obj.key] = obj;
    return obj;
  }

  @override
  Future<int> update(CacheObject cacheObject, {bool setTouchedToNow = true}) async {
    final existing = _byKey[cacheObject.key];
    final obj = CacheObject(
      cacheObject.url,
      key: cacheObject.key,
      relativePath: cacheObject.relativePath,
      validTill: cacheObject.validTill,
      eTag: cacheObject.eTag,
      id: cacheObject.id ?? existing?.id ?? _nextId++,
      length: cacheObject.length,
      touched: setTouchedToNow ? DateTime.now() : cacheObject.touched,
    );
    _byKey[obj.key] = obj;
    return 1;
  }

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) {
    final existing = _byKey[cacheObject.key];
    if (existing != null) {
      return insert(cacheObject.copyWith(id: existing.id));
    }
    return insert(cacheObject);
  }

  @override
  Future<CacheObject?> get(String key) async => _byKey[key];

  @override
  Future<int> delete(int id) async {
    _byKey.removeWhere((_, v) => v.id == id);
    return 1;
  }

  @override
  Future<int> deleteAll(Iterable<int> ids) async {
    final set = ids.toSet();
    _byKey.removeWhere((_, v) => set.contains(v.id));
    return set.length;
  }

  @override
  Future<List<CacheObject>> getAllObjects() async => _byKey.values.toList();

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async {
    final list = _byKey.values.toList()..sort((a, b) => (a.touched ?? DateTime(0)).compareTo(b.touched ?? DateTime(0)));
    if (list.length <= capacity) return <CacheObject>[];
    return list.sublist(0, list.length - capacity);
  }

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) async {
    final cutoff = DateTime.now().subtract(maxAge);
    return _byKey.values.where((o) => (o.touched ?? DateTime(0)).isBefore(cutoff)).toList();
  }
}

class _FixedDirFileSystem implements FileSystem {
  _FixedDirFileSystem(String key, {this.failDeleteName}) : _inner = IOFileSystem(key);

  final String? failDeleteName;
  final IOFileSystem _inner;

  @override
  Future<cache_file.File> createFile(String name) async {
    final cache_file.File real = await _inner.createFile(name);
    if (failDeleteName != null && name == failDeleteName) {
      final _MockCacheFile mock = _MockCacheFile();
      when(() => mock.path).thenReturn(real.path);
      when(() => mock.existsSync()).thenAnswer((_) => real.existsSync());
      when(() => mock.delete(recursive: any(named: 'recursive'))).thenThrow(FileSystemException('locked', real.path));
      return mock;
    }
    return real;
  }
}

class _MockCacheFile extends Mock implements cache_file.File {}

CacheManager _makeRealCacheManager({
  required String key,
  required Duration stalePeriod,
  required int maxObjects,
  required _InMemoryCacheRepo repo,
  String? failDeleteName,
}) {
  final Config config = Config(
    key,
    stalePeriod: stalePeriod,
    maxNrOfCacheObjects: maxObjects,
    repo: repo,
    fileSystem: _FixedDirFileSystem(key, failDeleteName: failDeleteName),
  );
  return CacheManager.custom(config, cacheStore: CacheStore(config));
}

Future<void> _seedTrackedFile(
  _InMemoryCacheRepo repo,
  Directory dir,
  String name, {
  List<int> bytes = const <int>[1, 2, 3, 4],
  DateTime? touched,
}) async {
  await dir.create(recursive: true);
  final File file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  await repo.insert(
    CacheObject(
      'https://example.test/$name',
      relativePath: name,
      validTill: DateTime.now().add(const Duration(days: 7)),
      length: bytes.length,
      touched: touched,
    ),
    setTouchedToNow: touched == null,
  );
}

List<File> _listFiles(Directory dir) {
  if (!dir.existsSync()) return <File>[];
  return dir.listSync(recursive: true, followLinks: false).whereType<File>().toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory tempDir;
  late Directory docsDir;
  late _MockAppIconsLocal icons;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-cache-cleanup-');
    tempDir = Directory(p.join(root.path, 'temp'))..createSync(recursive: true);
    docsDir = Directory(p.join(root.path, 'docs'))..createSync(recursive: true);
    icons = _MockAppIconsLocal();
    when(() => icons.clear()).thenAnswer((_) async {});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathProviderChannel, (
      MethodCall call,
    ) async {
      return call.method == 'getTemporaryDirectory' ? tempDir.path : docsDir.path;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      null,
    );
    await root.delete(recursive: true);
  });

  test('limit reached: real CacheStore deletes evicted files from disk', () async {
    final Directory dir = Directory(p.join(tempDir.path, PrismFullImageCache.key));
    final _InMemoryCacheRepo repo = _InMemoryCacheRepo();
    final Config config = Config(
      PrismFullImageCache.key,
      stalePeriod: PrismFullImageCache.stalePeriod,
      maxNrOfCacheObjects: 60,
      repo: repo,
      fileSystem: _FixedDirFileSystem(PrismFullImageCache.key),
    );
    final CacheStore store = CacheStore(config);

    for (int i = 0; i < 80; i++) {
      await _seedTrackedFile(
        repo,
        dir,
        'full_$i.jpg',
        bytes: Uint8List(64),
        touched: DateTime.now().subtract(Duration(minutes: 100 - i)),
      );
    }

    final List<CacheObject> over = await repo.getObjectsOverCapacity(60);
    expect(over, hasLength(20));
    for (final CacheObject obj in over) {
      await store.removeCachedFile(obj);
    }

    expect(await repo.getAllObjects(), hasLength(60));
    expect(_listFiles(dir), hasLength(60));
    for (final CacheObject obj in over) {
      expect(File(p.join(dir.path, obj.relativePath)).existsSync(), isFalse);
    }
  });

  test('too old: real CacheStore deletes expired files from disk and keeps fresh ones', () async {
    final Directory dir = Directory(p.join(tempDir.path, PrismImageCache.key));
    final _InMemoryCacheRepo repo = _InMemoryCacheRepo();
    final Config config = Config(
      PrismImageCache.key,
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 100,
      repo: repo,
      fileSystem: _FixedDirFileSystem(PrismImageCache.key),
    );
    final CacheStore store = CacheStore(config);

    await _seedTrackedFile(repo, dir, 'old.jpg', touched: DateTime.now().subtract(const Duration(days: 10)));
    await _seedTrackedFile(repo, dir, 'fresh.jpg', touched: DateTime.now().subtract(const Duration(days: 1)));

    final List<CacheObject> old = await repo.getOldObjects(const Duration(days: 7));
    expect(old.map((CacheObject o) => o.relativePath), <String>['old.jpg']);
    for (final CacheObject obj in old) {
      await store.removeCachedFile(obj);
    }

    expect(File(p.join(dir.path, 'old.jpg')).existsSync(), isFalse);
    expect(File(p.join(dir.path, 'fresh.jpg')).existsSync(), isTrue);
    expect(await repo.getAllObjects(), hasLength(1));
  });

  test('delete failure: CacheStore removes siblings and keeps only failed row for retry', () async {
    final Directory dir = Directory(p.join(tempDir.path, PrismFullImageCache.key));
    final _InMemoryCacheRepo repo = _InMemoryCacheRepo();
    final Config config = Config(
      PrismFullImageCache.key,
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 10,
      repo: repo,
      fileSystem: _FixedDirFileSystem(PrismFullImageCache.key, failDeleteName: 'locked.jpg'),
    );
    final CacheStore store = CacheStore(config);

    await _seedTrackedFile(repo, dir, 'a.jpg');
    await _seedTrackedFile(repo, dir, 'locked.jpg');
    await _seedTrackedFile(repo, dir, 'b.jpg');

    await expectLater(store.emptyCache(), throwsA(isA<FileSystemException>()));

    expect(File(p.join(dir.path, 'a.jpg')).existsSync(), isFalse);
    expect(File(p.join(dir.path, 'b.jpg')).existsSync(), isFalse);
    expect(File(p.join(dir.path, 'locked.jpg')).existsSync(), isTrue);
    final List<CacheObject> remaining = await repo.getAllObjects();
    expect(remaining.map((CacheObject o) => o.relativePath), <String>['locked.jpg']);
  });

  test(
    'Clear cache frees tracked files, orphan files, and live video cache while preserving OfflineAssetStore',
    () async {
      final OfflineAssetStore offlineAssets = OfflineAssetStore(directory: Directory(p.join(root.path, 'offline')));
      final File retainedSource = File(p.join(root.path, 'source.jpg'))..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
      final File retained = await offlineAssets.retain('wall-1', file: retainedSource);

      final Map<String, _InMemoryCacheRepo> repos = <String, _InMemoryCacheRepo>{};
      final Map<String, CacheManager> managers = <String, CacheManager>{};
      for (final MapEntry<String, Duration> entry in prismCacheStalePeriods.entries) {
        final Directory dir = Directory(p.join(tempDir.path, entry.key));
        final _InMemoryCacheRepo repo = _InMemoryCacheRepo();
        repos[entry.key] = repo;
        managers[entry.key] = _makeRealCacheManager(
          key: entry.key,
          stalePeriod: entry.value,
          maxObjects: 20,
          repo: repo,
        );
        await _seedTrackedFile(repo, dir, 'tracked_${entry.key}.bin', bytes: Uint8List(512));
        final File orphan = File(p.join(dir.path, 'sub', 'orphan_${entry.key}.bin'))..createSync(recursive: true);
        orphan.writeAsBytesSync(Uint8List(256));
      }

      final int bytesBefore = computeImageCacheBytesInIsolate(tempDir.path);
      expect(bytesBefore, 4 * (512 + 256));

      final CacheMaintenanceService service = CacheMaintenanceService(
        icons,
        imageCache: managers[DefaultCacheManager.key],
        thumbnailCache: managers[PrismImageCache.key],
        fullImageCache: managers[PrismFullImageCache.key],
        liveVideoCache: managers[PrismLiveVideoCache.key],
        offlineAssetStore: offlineAssets,
      );

      expect(await service.clearTransientCache(), isTrue);

      final int bytesAfter = computeImageCacheBytesInIsolate(tempDir.path);
      expect(bytesAfter, 0);
      expect(bytesBefore - bytesAfter, 4 * (512 + 256));
      for (final String key in prismCacheStalePeriods.keys) {
        expect(_listFiles(Directory(p.join(tempDir.path, key))), isEmpty, reason: key);
        expect(await repos[key]!.getAllObjects(), isEmpty, reason: key);
      }
      expect(retained.existsSync(), isTrue);
    },
  );

  test('Clear cache returns false when a file cannot be deleted but still clears the rest', () async {
    final Directory lockedDir = Directory(p.join(tempDir.path, PrismImageCache.key, 'locked_sub'))
      ..createSync(recursive: true);
    final File lockedFile = File(p.join(lockedDir.path, 'stuck.jpg'))..writeAsBytesSync(const <int>[1, 2, 3]);
    final File otherFile = File(p.join(tempDir.path, PrismFullImageCache.key, 'ok.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[4, 5, 6]);
    await Process.run('chmod', <String>['0555', lockedDir.path]);
    addTearDown(() => Process.run('chmod', <String>['0755', lockedDir.path]));

    final CacheMaintenanceService service = CacheMaintenanceService(
      icons,
      imageCache: _makeRealCacheManager(
        key: DefaultCacheManager.key,
        stalePeriod: const Duration(days: 30),
        maxObjects: 10,
        repo: _InMemoryCacheRepo(),
      ),
      thumbnailCache: _makeRealCacheManager(
        key: PrismImageCache.key,
        stalePeriod: PrismImageCache.stalePeriod,
        maxObjects: 10,
        repo: _InMemoryCacheRepo(),
      ),
      fullImageCache: _makeRealCacheManager(
        key: PrismFullImageCache.key,
        stalePeriod: PrismFullImageCache.stalePeriod,
        maxObjects: 10,
        repo: _InMemoryCacheRepo(),
      ),
      liveVideoCache: _makeRealCacheManager(
        key: PrismLiveVideoCache.key,
        stalePeriod: PrismLiveVideoCache.stalePeriod,
        maxObjects: 10,
        repo: _InMemoryCacheRepo(),
      ),
    );

    final bool cleared = await service.clearTransientCache();
    expect(cleared, isFalse);
    expect(otherFile.existsSync(), isFalse);
    expect(lockedFile.existsSync(), isTrue);
  });

  test('orphan cleanup deletes only files older than each cache stalePeriod and protects referenced paths', () async {
    final DateTime now = DateTime(2026, 12, 25, 12);
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());

    final File defaultOld = File(p.join(tempDir.path, DefaultCacheManager.key, 'old.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    defaultOld.setLastModifiedSync(now.subtract(const Duration(days: 31)));

    final File defaultKeep = File(p.join(tempDir.path, DefaultCacheManager.key, 'keep.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    defaultKeep.setLastModifiedSync(now.subtract(const Duration(days: 20)));

    final File fullOld = File(p.join(tempDir.path, PrismFullImageCache.key, 'old.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    fullOld.setLastModifiedSync(now.subtract(const Duration(days: 8)));

    final File fullHistory = File(p.join(tempDir.path, PrismFullImageCache.key, 'history.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    fullHistory.setLastModifiedSync(now.subtract(const Duration(days: 40)));

    final File fullRotate = File(p.join(tempDir.path, PrismFullImageCache.key, 'rotate.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    fullRotate.setLastModifiedSync(now.subtract(const Duration(days: 40)));

    final File videoOld = File(p.join(tempDir.path, PrismLiveVideoCache.key, 'old.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    videoOld.setLastModifiedSync(now.subtract(const Duration(days: 4)));

    final File videoKeep = File(p.join(tempDir.path, PrismLiveVideoCache.key, 'keep.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const <int>[1]);
    videoKeep.setLastModifiedSync(now.subtract(const Duration(days: 2)));

    final File outside = File(p.join(root.path, 'outside.jpg'))..writeAsBytesSync(const <int>[9]);
    final Directory imageDir = Directory(p.join(tempDir.path, PrismImageCache.key))..createSync(recursive: true);
    final Link link = Link(p.join(imageDir.path, 'sym.jpg'))..createSync(outside.path);
    addTearDown(() {
      if (link.existsSync()) link.deleteSync();
    });

    await settings.set(
      PersistenceKeys.wallpaperHistoryItems,
      jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'fullUrl': 'file://${fullHistory.path}', 'thumbnailUrl': ''},
      ]),
    );
    await settings.set('autoRotate.appliedSources', jsonEncode(<String>[fullRotate.path]));

    final OrphanCacheSweepResult? first = await cleanupOrphanedCacheFilesOnce(
      settings: settings,
      tempDirectoryProvider: () async => tempDir,
      now: now,
    );
    expect(first, isNotNull);
    expect(first!.deletedFiles, 3);
    expect(first.failedFiles, 0);
    expect(defaultOld.existsSync(), isFalse);
    expect(defaultKeep.existsSync(), isTrue);
    expect(fullOld.existsSync(), isFalse);
    expect(fullHistory.existsSync(), isTrue);
    expect(fullRotate.existsSync(), isTrue);
    expect(videoOld.existsSync(), isFalse);
    expect(videoKeep.existsSync(), isTrue);
    expect(outside.existsSync(), isTrue);
    expect(FileSystemEntity.typeSync(link.path, followLinks: false), FileSystemEntityType.link);

    // Second run is skipped because the version flag is stamped.
    final OrphanCacheSweepResult? second = await cleanupOrphanedCacheFilesOnce(
      settings: settings,
      tempDirectoryProvider: () async => tempDir,
      now: now,
    );
    expect(second, isNull);
  });

  test('in-use open file stays readable after deletion and IndexedFullImageCacheManager recovers on miss', () async {
    final _InMemoryCacheRepo repo = _InMemoryCacheRepo();
    final Config config = Config(
      PrismFullImageCache.key,
      stalePeriod: PrismFullImageCache.stalePeriod,
      maxNrOfCacheObjects: 10,
      repo: repo,
      fileSystem: _FixedDirFileSystem(PrismFullImageCache.key),
    );
    final CacheManager inner = CacheManager.custom(config, cacheStore: CacheStore(config));
    final DurableJsonStore indexStore = DurableJsonStore('test_full_index', directory: root);
    final IndexedFullImageCacheManager indexed = IndexedFullImageCacheManager(() => inner, indexStore: indexStore);

    final File saved = await indexed.putFile('https://example.test/inuse.jpg', Uint8List.fromList(<int>[1, 2, 3, 4]));
    final RandomAccessFile openHandle = saved.openSync();
    addTearDown(openHandle.closeSync);

    saved.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 10)));
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final OrphanCacheSweepResult? res = await cleanupOrphanedCacheFilesOnce(
      settings: settings,
      tempDirectoryProvider: () async => tempDir,
    );
    expect(res?.deletedFiles, 1);

    // Already-open handle still reads its bytes on POSIX.
    expect(openHandle.readSync(4), <int>[1, 2, 3, 4]);
    // Cache lookup treats vanished file as a miss and clears the sync index.
    expect(await indexed.getFileFromCache('https://example.test/inuse.jpg'), isNull);
    expect(indexed.getCachedFileSync('https://example.test/inuse.jpg'), isNull);
  });

  test('missing cache folders succeed without creating them', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final OrphanCacheSweepResult? result = await cleanupOrphanedCacheFilesOnce(
      settings: settings,
      tempDirectoryProvider: () async => tempDir,
    );

    expect(result?.deletedFiles, 0);
    expect(result?.failedFiles, 0);
    for (final String key in prismCacheStalePeriods.keys) {
      expect(Directory(p.join(tempDir.path, key)).existsSync(), isFalse);
    }
  });

  test('5,000 leftover orphan files are swept off the main isolate quickly', () async {
    final Directory dir = Directory(p.join(tempDir.path, PrismImageCache.key))..createSync(recursive: true);
    final DateTime oldTime = DateTime.now().subtract(const Duration(days: 20));
    for (int i = 0; i < 5000; i++) {
      final File f = File(p.join(dir.path, 'leftover_$i.webp'))..writeAsBytesSync(const <int>[1]);
      f.setLastModifiedSync(oldTime);
    }

    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final Stopwatch sw = Stopwatch()..start();
    final OrphanCacheSweepResult? result = await cleanupOrphanedCacheFilesOnce(
      settings: settings,
      tempDirectoryProvider: () async => tempDir,
    );
    sw.stop();

    debugPrint('5,000 leftover orphan sweep elapsed: ${sw.elapsedMilliseconds} ms');
    expect(result?.deletedFiles, 5000);
    expect(result?.failedFiles, 0);
    expect(_listFiles(dir), isEmpty);
  });

  test('computeImageCacheBytesInIsolate includes prism_live_videos', () {
    File(p.join(tempDir.path, DefaultCacheManager.key, 'a.bin'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(10));
    File(p.join(tempDir.path, PrismImageCache.key, 'b.bin'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(20));
    File(p.join(tempDir.path, PrismFullImageCache.key, 'c.bin'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(30));
    File(p.join(tempDir.path, PrismLiveVideoCache.key, 'd.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(40));
    File(p.join(tempDir.path, 'prism_tint', 'e.png'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(50));

    expect(computeImageCacheBytesInIsolate(tempDir.path), 150);
  });
}
