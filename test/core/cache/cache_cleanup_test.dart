import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/cache/prism_live_video_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/app_icons_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/cache_maintenance_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

import '../../support/in_memory_local_store.dart';

class _MockAppIconsLocal extends Mock implements AppIconsLocalDataSource {}

const Duration _old = Duration(minutes: 20);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory temp;
  late _MockAppIconsLocal icons;
  late SettingsLocalDataSource settings;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-cache-cleanup-');
    temp = Directory(p.join(root.path, 'temp'))..createSync();
    final Directory docs = Directory(p.join(root.path, 'docs'))..createSync();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    icons = _MockAppIconsLocal();
    when(() => icons.clear()).thenAnswer((_) async {});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (MethodCall call) async => call.method == 'getTemporaryDirectory' ? temp.path : docs.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      null,
    );
    await root.delete(recursive: true);
  });

  CacheManager manager(String key, {int maxObjects = 20}) => CacheManager(
    Config(
      key,
      maxNrOfCacheObjects: maxObjects,
      repo: JsonCacheInfoRepository.withFile(File(p.join(root.path, '$key.json'))),
    ),
  );

  File file(String folder, String name, {Duration age = Duration.zero}) => File(p.join(temp.path, folder, name))
    ..createSync(recursive: true)
    ..writeAsBytesSync(Uint8List(100))
    ..setLastModifiedSync(DateTime.now().subtract(age));

  List<File> filesIn(String key) => Directory(p.join(temp.path, key)).listSync().whereType<File>().toList();

  CacheMaintenanceService service([Map<String, CacheManager>? managers]) => CacheMaintenanceService(
    icons,
    imageCache: managers?[DefaultCacheManager.key] ?? manager(DefaultCacheManager.key),
    thumbnailCache: managers?[PrismImageCache.key] ?? manager(PrismImageCache.key),
    fullImageCache: managers?[PrismFullImageCache.key] ?? manager(PrismFullImageCache.key),
    liveVideoCache: managers?[PrismLiveVideoCache.key] ?? manager(PrismLiveVideoCache.key),
  );

  test('the cache limit deletes the evicted files from disk', () async {
    final CacheManager cache = manager(PrismFullImageCache.key, maxObjects: 3);
    cache.store.cleanupRunMinInterval = Duration.zero;
    for (int i = 0; i < 5; i++) {
      await cache.putFile('https://example.test/$i.jpg', Uint8List(100));
    }

    await cache.getFileFromCache('https://example.test/4.jpg', ignoreMemCache: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(filesIn(PrismFullImageCache.key), hasLength(3));
    expect(await cache.getFileFromCache('https://example.test/4.jpg'), isNotNull);
  });

  test(
    'Clear cache deletes tracked and leftover files and keeps downloads in progress and offline originals',
    () async {
      final OfflineAssetStore offline = OfflineAssetStore(directory: Directory(p.join(root.path, 'offline')));
      final File source = File(p.join(root.path, 'source.jpg'))..writeAsBytesSync(<int>[0xff, 0xd8, 0xff]);
      final File retained = await offline.retain('wall-1', file: source);
      final Map<String, CacheManager> managers = <String, CacheManager>{
        for (final String key in prismCacheFolders) key: manager(key),
      };
      final List<File> downloading = <File>[];
      for (final String key in prismCacheFolders) {
        await managers[key]!.putFile('https://example.test/$key', Uint8List(100));
        file(key, 'leftover.bin', age: _old);
        downloading.add(file(key, 'downloading.bin'));
      }

      expect(await service(managers).clearTransientCache(), isTrue);

      for (final String key in prismCacheFolders) {
        expect(filesIn(key).map((File file) => p.basename(file.path)), <String>['downloading.bin'], reason: key);
      }
      expect(retained.existsSync(), isTrue);
    },
  );

  test('Clear cache reports a file it cannot delete and still clears the rest', () async {
    final File stuck = file(PrismImageCache.key, 'stuck.jpg', age: _old);
    final File other = file(PrismFullImageCache.key, 'other.jpg', age: _old);
    await Process.run('chmod', <String>['0555', stuck.parent.path]);
    addTearDown(() => Process.run('chmod', <String>['0755', stuck.parent.path]));

    expect(await service().clearTransientCache(), isFalse);

    expect(other.existsSync(), isFalse);
    expect(stuck.existsSync(), isTrue);
  });

  test('the one-time clean-up deletes every untracked file, whatever its age, and keeps the tracked ones', () async {
    final File tracked = file(PrismFullImageCache.key, 'tracked.jpg', age: const Duration(days: 40));
    final File young = file(PrismFullImageCache.key, 'young.jpg', age: _old);
    final File ancient = file(PrismLiveVideoCache.key, 'ancient.mp4', age: const Duration(days: 40));
    final File downloading = file(PrismImageCache.key, 'downloading.webp');
    final List<String> read = <String>[];
    Future<void> run() => deleteUntrackedCacheFilesOnce(
      settings,
      trackedFiles: (String key) async {
        read.add(key);
        return <String>{'tracked.jpg'};
      },
    );

    await run();

    expect(tracked.existsSync(), isTrue);
    expect(young.existsSync(), isFalse);
    expect(ancient.existsSync(), isFalse);
    expect(downloading.existsSync(), isTrue);
    expect(read, <String>[PrismImageCache.key, PrismFullImageCache.key, PrismLiveVideoCache.key]);

    await run();
    expect(read, hasLength(3), reason: 'runs once');
  });

  test('the one-time clean-up deletes nothing when the database cannot be read, and tries again', () async {
    final File leftover = file(PrismFullImageCache.key, 'leftover.jpg', age: _old);

    await deleteUntrackedCacheFilesOnce(settings, trackedFiles: (_) async => throw StateError('locked'));
    expect(leftover.existsSync(), isTrue);

    await deleteUntrackedCacheFilesOnce(settings, trackedFiles: (_) async => <String>{});
    expect(leftover.existsSync(), isFalse);
  });

  test('the one-time clean-up tries again at the next start when a file could not be deleted', () async {
    final File stuck = file(PrismFullImageCache.key, 'stuck.jpg', age: _old);
    await Process.run('chmod', <String>['0555', stuck.parent.path]);
    addTearDown(() => Process.run('chmod', <String>['0755', stuck.parent.path]));

    await deleteUntrackedCacheFilesOnce(settings, trackedFiles: (_) async => <String>{});
    expect(stuck.existsSync(), isTrue);

    await Process.run('chmod', <String>['0755', stuck.parent.path]);
    await deleteUntrackedCacheFilesOnce(settings, trackedFiles: (_) async => <String>{});
    expect(stuck.existsSync(), isFalse);
  });

  test('the cache size counts the four cache folders and the tinted copies', () {
    for (final String folder in <String>[...prismCacheFolders, 'prism_tint', 'prism_edit']) {
      file(folder, 'a.bin');
    }

    expect(computeImageCacheBytesInIsolate(temp.path), 500);
  });
}
