// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _CountingPathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _CountingPathProvider(this.path);

  final String path;
  int supportPathCalls = 0;

  @override
  Future<String?> getApplicationSupportPath() async {
    supportPathCalls++;
    return path;
  }
}

/// Whether [directory] can be listed. Root can list it whatever its permissions are.
bool _canList(Directory directory) {
  try {
    directory.listSync();
    return true;
  } on FileSystemException {
    return false;
  }
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-json-store-');
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('awaited records survive a store restart', () async {
    final first = DurableJsonStore('walls', directory: root);
    await first.write('wall/1', <String, Object?>{'id': '1', 'saved': true});

    final restarted = DurableJsonStore('walls', directory: root);

    expect(await restarted.read('wall/1'), <String, Object?>{'id': '1', 'saved': true});
  });

  test('corrupt record is isolated from valid siblings', () async {
    final store = DurableJsonStore('walls', directory: root);
    await store.write('one', <String, Object?>{'value': 1});
    await store.write('two', <String, Object?>{'value': 2});
    final record = (await root.list().where((entity) => entity is File).cast<File>().toList()).firstWhere(
      (file) => file.readAsStringSync().contains('"two"'),
    );
    await record.writeAsString('{broken');

    expect(await store.read('two'), isNull);
    expect(await store.readAll(), <String, Map<String, Object?>>{
      'one': <String, Object?>{'value': 1},
    });
  });

  test('read returns null if the record is deleted after its size check', () async {
    final writer = DurableJsonStore('walls', directory: root);
    await writer.write('racing', <String, Object?>{'value': 1});
    final checked = Completer<void>();
    final continueRead = Completer<void>();
    final reader = DurableJsonStore(
      'walls',
      directory: root,
      beforeReadContents: (_) async {
        checked.complete();
        await continueRead.future;
      },
    );

    final pendingRead = reader.read('racing');
    await checked.future;
    final record = (await root.list().where((entity) => entity is File).cast<File>().toList()).single;
    await record.delete();
    continueRead.complete();

    expect(await pendingRead, isNull);
  });

  test('unsafe keys are stored without escaping the store directory', () async {
    final store = DurableJsonStore('walls', directory: root);
    await store.write('../../outside', <String, Object?>{'safe': true});

    expect(await store.read('../../outside'), <String, Object?>{'safe': true});
    expect(await File('${root.parent.path}/outside.json').exists(), isFalse);
    expect((await root.list().toList()).every((entity) => entity is File), isTrue);
  });

  test('a failed write does not poison later writes', () async {
    final blocked = File('${root.path}/blocked')..writeAsStringSync('not a directory');
    final store = DurableJsonStore('walls', directory: Directory(blocked.path));

    await expectLater(store.write('first', <String, Object?>{'value': 1}), throwsA(isA<FileSystemException>()));

    blocked.deleteSync();
    Directory(blocked.path).createSync();
    await store.write('second', <String, Object?>{'value': 2});
    final restarted = DurableJsonStore('walls', directory: Directory(blocked.path));
    expect(await restarted.read('second'), <String, Object?>{'value': 2});
  });

  test('concurrent writes are durable before they complete', () async {
    final store = DurableJsonStore('walls', directory: root);
    await Future.wait(<Future<void>>[
      for (var index = 0; index < 5; index++) store.write('wall-$index', <String, Object?>{'index': index}),
    ]);

    expect(await DurableJsonStore('walls', directory: root).readAll(), hasLength(5));
  });

  test('same-key writes commit in call order and a following clear waits for them', () async {
    final store = DurableJsonStore('walls', directory: root);
    await Future.wait([
      store.write('same', <String, Object?>{'value': 'x' * 500000}),
      store.write('same', <String, Object?>{'value': 'latest'}),
    ]);
    expect(await store.read('same'), <String, Object?>{'value': 'latest'});
    await Future.wait([
      store.write('same', <String, Object?>{'value': 'x' * 500000}),
      store.clear(),
    ]);
    expect(await store.readAll(), isEmpty);
  });

  test('write captures nested values before the caller can mutate them', () async {
    final store = DurableJsonStore('walls', directory: root);
    final nested = <String, Object?>{'value': 'original'};
    final value = <String, Object?>{'nested': nested};
    final write = store.write('captured', value);
    nested['value'] = 'changed';
    value.clear();
    await write;
    expect(await store.read('captured'), <String, Object?>{
      'nested': <String, Object?>{'value': 'original'},
    });
  });

  test('rejects a record over the hard byte cap without creating a partial record', () async {
    final store = DurableJsonStore('walls', directory: root);

    await expectLater(
      store.write('large', <String, Object?>{
        'payload': List<String>.filled(DurableJsonStore.maxRecordBytes + 1, 'x').join(),
      }),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );

    expect(await store.read('large'), isNull);
    expect(await root.list().toList(), isEmpty);
  });

  test('counts UTF-8 bytes when enforcing the record limit', () async {
    final store = DurableJsonStore('walls', directory: root);
    final payload = 'é' * (DurableJsonStore.maxRecordBytes ~/ 2);

    await expectLater(
      store.write('unicode', <String, Object?>{'payload': payload}),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );
    expect(await root.list().toList(), isEmpty);
  });

  test('does not undercount a corrupt directory already over the byte cap when replacing a record', () async {
    final store = DurableJsonStore('walls', directory: root);
    await store.write('target', <String, Object?>{'value': 'old'});
    final targetId = (await root.list().first as File).path;
    await File(targetId).writeAsBytes(List<int>.filled(40 * 1024 * 1024, 0), flush: true);
    for (final name in <String>['over-budget-a.json', 'over-budget-b.json']) {
      final file = File('${root.path}/$name');
      await file.create();
      await file.open(mode: FileMode.writeOnly).then((handle) async {
        await handle.truncate(40 * 1024 * 1024);
        await handle.close();
      });
    }

    await expectLater(
      store.write('target', <String, Object?>{'value': 'new'}),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );
  });

  test('readWithMeta and readAllWithMeta report exact value byte lengths including UTF-8 keys', () async {
    final store = DurableJsonStore('walls', directory: root);
    final Map<String, Object?> value = <String, Object?>{'title': 'café', 'count': 7};
    await store.write('clé/1', value);

    final DurableJsonRecord? record = await store.readWithMeta('clé/1');
    expect(record, isNotNull);
    expect(record!.value, value);
    expect(record.valueBytes, utf8.encode(jsonEncode(value)).length);
    expect(record.fileBytes, greaterThan(record.valueBytes));

    final Map<String, DurableJsonRecord> all = await store.readAllWithMeta();
    expect(all.keys, <String>['clé/1']);
    expect(all['clé/1']!.valueBytes, utf8.encode(jsonEncode(value)).length);
  });

  test('writeBatch writes atomically, captures nested mutations, and deleteBatch removes records', () async {
    final store = DurableJsonStore('walls', directory: root);
    final Map<String, Object?> nested = <String, Object?>{'tag': 'original'};
    final Map<String, Map<String, Object?>> batch = <String, Map<String, Object?>>{
      for (var i = 0; i < 20; i++) 'k/$i': <String, Object?>{'index': i, if (i == 0) 'nested': nested},
    };
    final Future<Map<String, int>> pending = store.writeBatch(batch);
    nested['tag'] = 'mutated';
    batch.clear();

    final Map<String, int> writtenBytes = await pending;
    expect(writtenBytes, hasLength(20));

    final restarted = DurableJsonStore('walls', directory: root);
    final Map<String, Map<String, Object?>> loaded = await restarted.readAll();
    expect(loaded, hasLength(20));
    expect((loaded['k/0']!['nested']! as Map<String, Object?>)['tag'], 'original');

    await store.deleteBatch(<String>['k/0', 'k/1', 'k/2', 'missing']);
    expect(await store.readAll(), hasLength(17));
  });

  test('writeBatch rejects oversized entries before writing any record in the batch', () async {
    final store = DurableJsonStore('walls', directory: root);
    await expectLater(
      store.writeBatch(<String, Map<String, Object?>>{
        'small': <String, Object?>{'ok': true},
        'huge': <String, Object?>{'payload': 'x' * (DurableJsonStore.maxRecordBytes + 1)},
      }),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );
    expect(await store.readAll(), isEmpty);
  });

  test('caches application support directory lookup across repeated store operations', () async {
    final provider = _CountingPathProvider(root.path);
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = provider;
    addTearDown(() => PathProviderPlatform.instance = previous);

    final store = DurableJsonStore('cached_dir_test');
    await store.write('a', <String, Object?>{'v': 1});
    await store.write('b', <String, Object?>{'v': 2});
    expect(await store.read('a'), <String, Object?>{'v': 1});
    expect(await store.readAll(), hasLength(2));
    await store.delete('a');
    await store.clear();

    expect(provider.supportPathCalls, 1);
  });

  test('writeBatch reports committed keys when another key in the batch fails', () async {
    final store = DurableJsonStore('walls', directory: root);
    await store.write('seed', <String, Object?>{'ok': true});
    // Place a directory at the target path for 'blocked' so rename fails deterministically.
    final String blockedRecordId = sha256.convert(utf8.encode('blocked')).toString();
    await Directory(path.join(root.path, '$blockedRecordId.json')).create(recursive: true);

    DurableJsonBatchWriteException? caught;
    try {
      await store.writeBatch(<String, Map<String, Object?>>{
        'good': <String, Object?>{'v': 1},
        'blocked': <String, Object?>{'v': 2},
      });
    } on DurableJsonBatchWriteException catch (error) {
      caught = error;
    }

    expect(caught, isNotNull);
    expect(caught!.writtenValueSizes.keys, <String>['good']);
    expect(await store.read('good'), <String, Object?>{'v': 1});
  });

  test('deleteBatch reports deleted keys and propagates filesystem errors instead of swallowing them', () async {
    final String failId = sha256.convert(utf8.encode('k/fail')).toString();
    final store = DurableJsonStore(
      'walls',
      directory: root,
      beforeDelete: (File file) async {
        if (path.basename(file.path) == '$failId.json') {
          throw FileSystemException('simulated delete failure', file.path);
        }
      },
    );
    await store.writeBatch(<String, Map<String, Object?>>{
      'k/ok': <String, Object?>{'v': 1},
      'k/fail': <String, Object?>{'v': 2},
    });

    DurableJsonBatchDeleteException? caught;
    try {
      await store.deleteBatch(<String>['k/ok', 'k/fail', 'k/missing']);
    } on DurableJsonBatchDeleteException catch (error) {
      caught = error;
    }

    expect(caught, isNotNull);
    expect(caught!.deletedKeys, containsAll(<String>['k/ok', 'k/missing']));
    expect(caught.deletedKeys, isNot(contains('k/fail')));
    expect(await store.read('k/ok'), isNull);
    expect(await store.read('k/fail'), <String, Object?>{'v': 2});
  });

  group('gzip compression and legacy plain-JSON compatibility', () {
    test('compresses payloads above gzipThresholdBytes on disk and reports exact uncompressed valueBytes', () async {
      final store = DurableJsonStore('walls', directory: root);
      final Map<String, Object?> payload = <String, Object?>{
        'items': List<Map<String, Object?>>.generate(
          40,
          (int i) => <String, Object?>{
            'id': 'wall-$i',
            'url': 'https://cdn.example.com/previews/wallpaper-$i-thumb.webp',
            'category': 'Abstract',
          },
        ),
      };
      await store.write('feed/home', payload);

      final File onDisk = (await root.list().where((e) => e is File).cast<File>().toList()).single;
      final List<int> rawBytes = await onDisk.readAsBytes();
      expect(rawBytes[0], 0x1f);
      expect(rawBytes[1], 0x8b);

      final DurableJsonRecord? record = await store.readWithMeta('feed/home');
      expect(record, isNotNull);
      expect(record!.value, payload);
      final int expectedValueBytes = utf8.encode(jsonEncode(payload)).length;
      expect(record.valueBytes, expectedValueBytes);
      expect(record.fileBytes, lessThan(expectedValueBytes ~/ 2));

      final Map<String, DurableJsonRecord> all = await store.readAllWithMeta();
      expect(all['feed/home']?.value, payload);
      expect(all['feed/home']?.valueBytes, expectedValueBytes);
    });

    test('transparently reads legacy uncompressed plain JSON files alongside gzipped files', () async {
      final store = DurableJsonStore('walls', directory: root);
      const String legacyKey = 'legacy/plain';
      final Map<String, Object?> legacyValue = <String, Object?>{'text': 'hello ' * 200};
      final String recordId = sha256.convert(utf8.encode(legacyKey)).toString();
      await File(
        path.join(root.path, '$recordId.json'),
      ).writeAsString(jsonEncode(<String, Object?>{'key': legacyKey, 'value': legacyValue}));

      final Map<String, Object?> gzippedValue = <String, Object?>{'text': 'world ' * 200};
      await store.write('modern/gzip', gzippedValue);

      expect(await store.read(legacyKey), legacyValue);
      expect(await store.read('modern/gzip'), gzippedValue);
      final Map<String, Map<String, Object?>> all = await store.readAll();
      expect(all, <String, Map<String, Object?>>{legacyKey: legacyValue, 'modern/gzip': gzippedValue});
    });
  });

  for (final batch in [false, true]) {
    final mode = batch ? 'batch' : 'single';
    test('$mode writes to a full protected store preserve pending operations', () async {
      final store = DurableJsonStore('favourites_ops', directory: root, maxRecordsLimit: 1);
      const operation = <String, Object?>{'status': 'pending'};
      await store.write('owner::op:first', operation);
      await expectLater(
        batch ? store.writeBatch({'owner::op:second': operation}) : store.write('owner::op:second', operation),
        throwsA(isA<DurableJsonStoreLimitException>()),
      );
      expect(await store.readAll(), {'owner::op:first': operation});
    });

    test('$mode writes over the byte limit preserve pending operations', () async {
      final store = DurableJsonStore('favourites_ops', directory: root, maxStoreBytesLimit: 150);
      final operation = <String, Object?>{'status': 'pending', 'wall': 'x' * 50};
      await store.write('owner::op:first', operation);
      await expectLater(
        batch ? store.writeBatch({'owner::op:second': operation}) : store.write('owner::op:second', operation),
        throwsA(isA<DurableJsonStoreLimitException>()),
      );
      expect(await store.readAll(), {'owner::op:first': operation});
    });

    test('$mode rejects oversized payloads without evicting existing records', () async {
      final store = DurableJsonStore('walls', directory: root, evictOnLimit: true, maxRecordsLimit: batch ? 2 : 1);
      const saved = <String, Object?>{'value': 'saved'};
      final large = <String, Object?>{'value': 'x' * DurableJsonStore.maxRecordBytes};
      await store.write('saved', saved);
      await expectLater(
        batch ? store.writeBatch({'small': saved, 'large': large}) : store.write('large', large),
        throwsA(isA<DurableJsonRecordTooLargeException>()),
      );
      expect(await store.readAll(), {'saved': saved});
    });

    test('$mode rejects an impossible byte budget without evicting existing records', () async {
      final store = DurableJsonStore(
        'walls',
        directory: root,
        evictOnLimit: true,
        maxRecordsLimit: batch ? 2 : 1,
        maxStoreBytesLimit: 150,
      );
      const saved = <String, Object?>{'value': 'saved'};
      final large = <String, Object?>{'value': 'x' * (batch ? 55 : 150)};
      await store.write('saved', saved);
      await expectLater(
        batch ? store.writeBatch({'new1': large, 'new2': large}) : store.write('large', large),
        throwsA(isA<DurableJsonStoreLimitException>()),
      );
      expect(await store.readAll(), {'saved': saved});
    });
  }

  group('LRU eviction', () {
    test('evicts the least-recently-used record when hitting the record limit', () async {
      final store = DurableJsonStore('walls', directory: root, evictOnLimit: true, maxRecordsLimit: 3);
      await store.write('k1', <String, Object?>{'v': 1});
      await store.write('k2', <String, Object?>{'v': 2});
      await store.write('k3', <String, Object?>{'v': 3});

      // Touch k1 so k2 becomes the least-recently-used entry.
      expect(await store.read('k1'), <String, Object?>{'v': 1});

      await store.write('k4', <String, Object?>{'v': 4});

      expect(await store.read('k2'), isNull, reason: 'LRU entry k2 should be evicted');
      expect(await store.read('k1'), <String, Object?>{'v': 1});
      expect(await store.read('k3'), <String, Object?>{'v': 3});
      expect(await store.read('k4'), <String, Object?>{'v': 4});
    });

    test('a read after reopen counts toward eviction before the first write', () async {
      final store = DurableJsonStore('walls', directory: root, evictOnLimit: true, maxRecordsLimit: 3);
      for (var index = 1; index <= 3; index++) {
        final key = 'k$index';
        await store.write(key, <String, Object?>{'v': index});
        final recordId = sha256.convert(utf8.encode(key)).toString();
        await File(path.join(root.path, '$recordId.json')).setLastModified(DateTime.utc(2026, 1, index));
      }

      final reopened = DurableJsonStore('walls', directory: root, evictOnLimit: true, maxRecordsLimit: 3);
      expect(await reopened.read('k1'), {'v': 1});
      await reopened.write('k4', <String, Object?>{'v': 4});

      expect((await reopened.readAll()).keys, unorderedEquals(['k1', 'k3', 'k4']));
    });

    test('evicts oldest records when hitting the store byte limit instead of throwing', () async {
      final store = DurableJsonStore('walls', directory: root, evictOnLimit: true, maxStoreBytesLimit: 300);
      await store.write('a', <String, Object?>{'v': '1' * 90});
      await store.write('b', <String, Object?>{'v': '2' * 90});
      expect(await store.read('a'), isNotNull);

      // Writing c exceeds 300 bytes with a + b; LRU entry b should be evicted cleanly.
      await store.write('c', <String, Object?>{'v': '3' * 90});

      expect(await store.read('b'), isNull);
      expect(await store.read('a'), isNotNull);
      expect(await store.read('c'), isNotNull);
    });
  });

  test('a directory that cannot be listed is an error, not an empty store', () async {
    final DurableJsonStore store = DurableJsonStore('walls', directory: root);
    await store.write('feed_1', <String, Object?>{'id': '1'});
    // Write and enter, but no list.
    Process.runSync('chmod', <String>['300', root.path]);
    addTearDown(() => Process.runSync('chmod', <String>['700', root.path]));
    if (_canList(root)) {
      markTestSkipped('this user, such as root, can list every directory');
      return;
    }

    await expectLater(store.readAllWithMeta(), throwsA(isA<FileSystemException>()));
    await expectLater(
      store.readFeedEvictionMetadata(keyPrefix: 'feed_', maxValueBytes: 1024),
      throwsA(isA<FileSystemException>()),
    );
    Process.runSync('chmod', <String>['700', root.path]);
    expect((await store.readAllWithMeta()).keys, <String>['feed_1']);
  }, skip: Platform.isWindows ? 'needs POSIX permissions' : null);
}
