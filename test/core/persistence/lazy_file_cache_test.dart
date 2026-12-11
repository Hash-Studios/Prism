// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/persistence/data_sources/app_icons_local_data_source.dart';
import 'package:Prism/core/persistence/store_adapters/lazy_file_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;
  int supportPathCalls = 0;

  @override
  Future<String?> getApplicationSupportPath() async {
    supportPathCalls++;
    return path;
  }
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lazy_file_cache_test');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('many writes started together all land in the file and leave no temp file', () async {
    final cache = LazyFileCache('burst');

    await Future.wait(<Future<void>>[for (var i = 0; i < 25; i++) cache.set('key$i', i)]);
    await cache.delete('key3');
    await cache.flush();

    final Map<String, Object?> onDisk = (jsonDecode(File('${dir.path}/burst.json').readAsStringSync()) as Map)
        .cast<String, Object?>();
    expect(onDisk.length, 24);
    expect(onDisk.containsKey('key3'), isFalse);
    expect(onDisk['key24'], 24);
    expect(File('${dir.path}/burst.json.tmp').existsSync(), isFalse);
  });

  test('a second cache reads what the first one wrote', () async {
    final first = LazyFileCache('reload');
    await first.set('a', 'b');
    await first.flush();

    expect(await LazyFileCache('reload').get('a'), 'b');
  });

  test('sets made in one tick share one write', () async {
    final cache = LazyFileCache('coalesce');

    await Future.wait(<Future<void>>[for (var i = 0; i < 25; i++) cache.set('key$i', i)]);
    await cache.flush();

    expect(cache.writeCount, 1);
    final Map<String, Object?> onDisk = (jsonDecode(File('${dir.path}/coalesce.json').readAsStringSync()) as Map)
        .cast<String, Object?>();
    expect(onDisk.length, 25);
  });

  test('a set after a write finished starts another write', () async {
    final cache = LazyFileCache('later');

    await cache.set('a', 1);
    await cache.flush();
    await cache.set('b', 2);
    await cache.flush();

    expect(cache.writeCount, 2);
  });

  test('entries the prune callback picks are dropped on first load and the file is rewritten', () async {
    File('${dir.path}/pruned.json').writeAsStringSync(jsonEncode(<String, Object?>{'old': 1, 'keep': 2}));
    final cache = LazyFileCache('pruned', pruneOnLoad: (String key, Object? value) => key == 'old');

    expect(await cache.get('old'), isNull);
    expect(await cache.get('keep'), 2);
    await cache.flush();

    expect(jsonDecode(File('${dir.path}/pruned.json').readAsStringSync()), <String, Object?>{'keep': 2});
  });

  test('caches directory lookup across reads, writes, and clearAll', () async {
    final provider = _FakePathProvider(dir.path);
    PathProviderPlatform.instance = provider;
    final cache = LazyFileCache('cached_dir');

    await cache.set('a', 1);
    await cache.flush();
    await cache.set('b', 2);
    await cache.flush();
    expect(await cache.get('b'), 2);
    await cache.clearAll();

    expect(provider.supportPathCalls, 1);
  });

  test('clearAll deletes backing file directly without loading when unloaded', () async {
    final File backing = File('${dir.path}/unloaded.json')..writeAsStringSync('{corrupt-not-json');
    final File temp = File('${dir.path}/unloaded.json.tmp')..writeAsStringSync('temp');
    final cache = LazyFileCache('unloaded');

    await cache.clearAll();

    expect(backing.existsSync(), isFalse);
    expect(temp.existsSync(), isFalse);
    expect(cache.writeCount, 0);
    expect(await cache.get('anything'), isNull);

    // Subsequent writes after clearAll persist normally.
    await cache.set('fresh', 'ok');
    await cache.flush();
    expect(await LazyFileCache('unloaded').get('fresh'), 'ok');
  });

  test('AppIconsLocalDataSource.clear removes icons_cache.json directly without loading', () async {
    final File iconsFile = File('${dir.path}/icons_cache.json')
      ..writeAsStringSync(jsonEncode(<String, Object?>{'cache.icons.apps.payload': 'big'}));

    await AppIconsLocalDataSource().clear();

    expect(iconsFile.existsSync(), isFalse);
  });
}
