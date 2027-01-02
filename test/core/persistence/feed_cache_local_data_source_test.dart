// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/data/feed_cache/paged_feed_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _CountingStore extends DurableJsonStore {
  _CountingStore(super.name, {super.directory});

  int fullScans = 0;

  @override
  Future<FeedEvictionScan> readFeedEvictionMetadata({required String keyPrefix, required int maxValueBytes}) {
    fullScans++;
    return super.readFeedEvictionMetadata(keyPrefix: keyPrefix, maxValueBytes: maxValueBytes);
  }
}

Map<String, Object?> _entry(DateTime cachedAt, {int ttlHours = 6}) => <String, Object?>{
  'cachedAtUtc': cachedAt.toUtc().toIso8601String(),
  'ttlHours': ttlHours,
  'payload': <String, Object?>{'walls': <Object?>[]},
};

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('feed_cache_local_test');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('a fresh snapshot is not stale', () async {
    final source = FeedCacheLocalDataSource();
    await source.write(source: 'prism', scope: 'all', payload: <String, Object?>{}, ttlHours: 6);

    final FeedSnapshot? snapshot = await source.read(source: 'prism', scope: 'all');

    expect(snapshot, isNotNull);
    expect(snapshot!.isStale, isFalse);
  });

  test('a snapshot past its TTL is still returned and is marked stale', () async {
    final String key = PersistenceKeys.cacheFeed('prism', 'all');
    File(
      '${dir.path}/feed_cache.json',
    ).writeAsStringSync(jsonEncode(<String, Object?>{key: _entry(DateTime.now().subtract(const Duration(hours: 7)))}));

    final FeedSnapshot? snapshot = await FeedCacheLocalDataSource().read(source: 'prism', scope: 'all');

    expect(snapshot, isNotNull);
    expect(snapshot!.isStale, isTrue);
    expect(snapshot.payload, isNotNull);
  });

  test('useful scopes older than 30 days are retained as stale fallback', () async {
    final String oldKey = PersistenceKeys.cacheFeed('prism', 'old');
    final String newKey = PersistenceKeys.cacheFeed('prism', 'recent');
    File('${dir.path}/feed_cache.json').writeAsStringSync(
      jsonEncode(<String, Object?>{
        oldKey: _entry(DateTime.now().subtract(const Duration(days: 31))),
        newKey: _entry(DateTime.now().subtract(const Duration(days: 29))),
      }),
    );
    final source = FeedCacheLocalDataSource();

    final FeedSnapshot? stale = await source.read(source: 'prism', scope: 'old');
    expect(stale, isNotNull);
    expect(stale!.isStale, isTrue);
    expect(await source.read(source: 'prism', scope: 'recent'), isNotNull);
  });

  test('oversized legacy snapshots are ignored and are not migrated', () async {
    final String key = PersistenceKeys.cacheFeed('prism', 'large-legacy');
    final Map<String, Object?> oversized = <String, Object?>{
      ..._entry(DateTime.now().subtract(const Duration(hours: 7))),
      'payload': <String, Object?>{
        'content': List<String>.filled(FeedCacheLocalDataSource.maxSnapshotBytes + 1, 'x').join(),
      },
    };
    File('${dir.path}/feed_cache.json').writeAsStringSync(jsonEncode(<String, Object?>{key: oversized}));
    final DurableJsonStore store = DurableJsonStore('feed_cache', directory: Directory('${dir.path}/durable'));

    final FeedSnapshot? snapshot = await FeedCacheLocalDataSource(
      store: store,
    ).read(source: 'prism', scope: 'large-legacy');

    expect(snapshot, isNull);
    expect(await store.read(key), isNull);
  });

  test('oversized durable snapshots are ignored without deleting the record', () async {
    final String key = PersistenceKeys.cacheFeed('prism', 'large-durable');
    final Map<String, Object?> oversized = <String, Object?>{
      ..._entry(DateTime.now()),
      'payload': <String, Object?>{
        'content': List<String>.filled(FeedCacheLocalDataSource.maxSnapshotBytes + 1, 'x').join(),
      },
    };
    final DurableJsonStore store = DurableJsonStore('feed_cache', directory: Directory('${dir.path}/durable'));
    await store.write(key, oversized);

    final FeedSnapshot? snapshot = await FeedCacheLocalDataSource(
      store: store,
    ).read(source: 'prism', scope: 'large-durable');

    expect(snapshot, isNull);
    expect(await store.read(key), oversized);
  });

  test('valid stale legacy snapshots are still returned and migrated', () async {
    final String key = PersistenceKeys.cacheFeed('prism', 'stale-legacy');
    final Map<String, Object?> stale = _entry(DateTime.now().subtract(const Duration(hours: 7)));
    File('${dir.path}/feed_cache.json').writeAsStringSync(jsonEncode(<String, Object?>{key: stale}));
    final DurableJsonStore store = DurableJsonStore('feed_cache', directory: Directory('${dir.path}/durable'));

    final FeedSnapshot? snapshot = await FeedCacheLocalDataSource(
      store: store,
    ).read(source: 'prism', scope: 'stale-legacy');

    expect(snapshot, isNotNull);
    expect(snapshot!.isStale, isTrue);
    expect(await store.read(key), stale);
  });

  test('paged cache JSON restores pages and cursor after datasource restart', () async {
    final PagedFeedCache first = PagedFeedCache(FeedCacheLocalDataSource(), source: 'test');
    await first.write(
      'nature',
      scope: 'nature',
      payload: <String, dynamic>{
        'items': <String>['first'],
      },
      nextPage: 2,
      hasMore: true,
    );
    await first.write(
      'nature',
      scope: 'nature',
      payload: <String, dynamic>{
        'items': <String>['second'],
      },
      nextPage: 3,
      hasMore: false,
      append: true,
    );

    final PagedFeedCache restarted = PagedFeedCache(FeedCacheLocalDataSource(), source: 'test');
    final List<String>? items = await restarted.read<String>(
      'nature',
      scope: 'nature',
      decode: (payload) => ((payload['items'] as List?) ?? const <Object?>[]).cast<String>(),
    );

    expect(items, <String>['first', 'second']);
    expect((restarted.pageFor('nature'), restarted.hasMore('nature')), (3, false));
  });

  test('cold-start read opens only the single target file and subsequent reads hit the LRU cache', () async {
    final Directory durableDir = Directory('${dir.path}/single_read_test');
    final DurableJsonStore seedStore = DurableJsonStore('feed_cache', directory: durableDir);
    final FeedCacheLocalDataSource seeder = FeedCacheLocalDataSource(store: seedStore);
    for (var i = 0; i < 30; i++) {
      await seeder.write(
        source: 'prism',
        scope: 'scope_$i',
        payload: <String, Object?>{
          'scope': i,
          'items': <String>['w_$i'],
        },
        ttlHours: 6,
      );
    }

    var diskReads = 0;
    final DurableJsonStore readerStore = DurableJsonStore(
      'feed_cache',
      directory: durableDir,
      beforeReadContents: (_) async {
        diskReads++;
      },
    );
    final FeedCacheLocalDataSource coldReader = FeedCacheLocalDataSource(store: readerStore);

    final FeedSnapshot? first = await coldReader.read(source: 'prism', scope: 'scope_15');
    expect(first, isNotNull);
    expect((first!.payload! as Map<String, Object?>)['scope'], 15);
    expect(diskReads, 1);

    // Mutating returned payload must not corrupt the in-memory LRU cache.
    (first.payload! as Map<String, Object?>)['scope'] = -1;

    final FeedSnapshot? second = await coldReader.read(source: 'prism', scope: 'scope_15');
    expect(second, isNotNull);
    expect((second!.payload! as Map<String, Object?>)['scope'], 15);
    expect(diskReads, 1);
  });

  test('LRU cache evicts least-recently-used entry past capacity and invalidates on write and clear', () async {
    final Directory durableDir = Directory('${dir.path}/lru_test');
    var diskReads = 0;
    final DurableJsonStore store = DurableJsonStore(
      'feed_cache',
      directory: durableDir,
      beforeReadContents: (_) async {
        diskReads++;
      },
    );
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(store: store);
    for (var i = 0; i < 9; i++) {
      await cache.write(source: 'prism', scope: 's$i', payload: <String, Object?>{'i': i}, ttlHours: 6);
    }
    expect(diskReads, 0);

    // s1..s8 are in the 8-entry LRU cache -> 0 disk reads.
    expect(((await cache.read(source: 'prism', scope: 's8'))!.payload! as Map<String, Object?>)['i'], 8);
    expect(diskReads, 0);

    // s0 was evicted from the 8-entry LRU cache -> triggers 1 disk read.
    expect(((await cache.read(source: 'prism', scope: 's0'))!.payload! as Map<String, Object?>)['i'], 0);
    expect(diskReads, 1);

    // Overwriting s0 updates the LRU entry immediately.
    await cache.write(source: 'prism', scope: 's0', payload: <String, Object?>{'i': 999}, ttlHours: 6);
    expect(((await cache.read(source: 'prism', scope: 's0'))!.payload! as Map<String, Object?>)['i'], 999);
    expect(diskReads, 1);

    // clearAllFeedCaches invalidates both memory cache and disk.
    await cache.clearAllFeedCaches();
    expect(await cache.read(source: 'prism', scope: 's0'), isNull);
  });

  test('eviction removes oldest snapshots from both disk and memory cache when total bytes exceed budget', () async {
    final Directory durableDir = Directory('${dir.path}/budget_test');
    final DurableJsonStore store = DurableJsonStore('feed_cache', directory: durableDir);
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(store: store);

    // 10 snapshots of ~450 KB each -> ~4.5 MB > maxTotalBytes (4 MB).
    final String bigChunk = 'a' * (450 * 1024);
    for (var i = 0; i < 10; i++) {
      await cache.write(
        source: 'prism',
        scope: 'big_$i',
        payload: <String, Object?>{'i': i, 'data': bigChunk},
        ttlHours: 6,
      );
    }

    // Oldest snapshot(s) must be evicted from memory cache and disk.
    expect(await cache.read(source: 'prism', scope: 'big_0'), isNull);
    expect(await cache.read(source: 'prism', scope: 'big_9'), isNotNull);
  });

  Set<String> savedIndexKeys(Directory directory) {
    final File index = File('${directory.path}/.feed_eviction.idx');
    final Map<String, dynamic> decoded = jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
    return (decoded['e'] as Map<String, dynamic>).keys.toSet();
  }

  test('a finished write leaves no index write running behind it', () async {
    final Directory durableDir = Directory('${dir.path}/index_settled');
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
      store: DurableJsonStore('feed_cache', directory: durableDir),
    );

    for (var i = 0; i < 5; i++) {
      await cache.write(source: 'prism', scope: 's$i', payload: <String, Object?>{'i': i}, ttlHours: 6);
      expect(savedIndexKeys(durableDir), <String>{
        for (var saved = 0; saved <= i; saved++) PersistenceKeys.cacheFeed('prism', 's$saved'),
      });
    }
    durableDir.deleteSync(recursive: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(durableDir.existsSync(), isFalse);
  });

  test('queued writes save one complete index, also when the last queued action is a read', () async {
    final Directory durableDir = Directory('${dir.path}/index_burst');
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
      store: DurableJsonStore('feed_cache', directory: durableDir),
    );

    await Future.wait(<Future<void>>[
      for (var i = 0; i < 12; i++)
        cache.write(source: 'prism', scope: 's$i', payload: <String, Object?>{'i': i}, ttlHours: 6),
      cache.read(source: 'prism', scope: 'missing'),
    ]);

    expect(savedIndexKeys(durableDir), <String>{
      for (var i = 0; i < 12; i++) PersistenceKeys.cacheFeed('prism', 's$i'),
    });
  });

  test('a restart does not trust the saved index for a record replaced by one of the same size', () async {
    final Directory durableDir = Directory('${dir.path}/index_same_size');
    DurableJsonStore store() => DurableJsonStore('feed_cache', directory: durableDir);
    final FeedCacheLocalDataSource first = FeedCacheLocalDataSource(store: store());
    for (final String scope in <String>['a', 'b']) {
      await first.write(source: 'prism', scope: scope, payload: <String, Object?>{'i': 1}, ttlHours: 6);
    }
    final String keyA = PersistenceKeys.cacheFeed('prism', 'a');
    final File fileA = File('${durableDir.path}/${DurableJsonStore.recordIdOf(keyA)}.json');
    final int sizeBefore = fileA.lengthSync();
    final Map<String, dynamic> record = jsonDecode(fileA.readAsStringSync()) as Map<String, dynamic>;
    final Map<String, dynamic> value = record['value'] as Map<String, dynamic>;
    final String oldTime = value['cachedAtUtc'] as String;
    final String newTime = oldTime.replaceRange(0, 4, '2099');
    fileA.writeAsStringSync(fileA.readAsStringSync().replaceFirst(oldTime, newTime));
    fileA.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    expect(fileA.lengthSync(), sizeBefore);

    final FeedCacheLocalDataSource restarted = FeedCacheLocalDataSource(store: store());
    await restarted.write(source: 'prism', scope: 'c', payload: <String, Object?>{'i': 1}, ttlHours: 6);

    final Map<String, dynamic> index =
        jsonDecode(File('${durableDir.path}/.feed_eviction.idx').readAsStringSync()) as Map<String, dynamic>;
    final List<Object?> entryA = (index['e'] as Map<String, dynamic>)[keyA] as List<Object?>;
    expect(entryA.first, DateTime.parse(newTime).microsecondsSinceEpoch);
  });

  test('a restart uses a matching index without reading the records again', () async {
    final Directory durableDir = Directory('${dir.path}/index_reused');
    DurableJsonStore store() => DurableJsonStore('feed_cache', directory: durableDir);
    await FeedCacheLocalDataSource(
      store: store(),
    ).write(source: 'prism', scope: 'a', payload: <String, Object?>{'i': 1}, ttlHours: 6);
    final _CountingStore counting = _CountingStore('feed_cache', directory: durableDir);

    await FeedCacheLocalDataSource(
      store: counting,
    ).write(source: 'prism', scope: 'b', payload: <String, Object?>{'i': 1}, ttlHours: 6);

    expect(counting.fullScans, 0);
    expect(savedIndexKeys(durableDir), hasLength(2));
  });

  test('an eviction that fails still saves the index, and the next start finishes it without a rescan', () async {
    final Directory durableDir = Directory('${dir.path}/index_failed_eviction');
    var failDeletes = false;
    final FeedCacheLocalDataSource first = FeedCacheLocalDataSource(
      store: DurableJsonStore(
        'feed_cache',
        directory: durableDir,
        beforeDelete: (File file) async {
          if (failDeletes) throw FileSystemException('locked', file.path);
        },
      ),
    );
    Future<void> write(FeedCacheLocalDataSource cache, String scope, Object? payload) =>
        cache.write(source: 'prism', scope: scope, payload: payload, ttlHours: 6);
    await Future.wait(<Future<void>>[
      for (var i = 0; i < FeedCacheLocalDataSource.maxSnapshots; i++) write(first, 's$i', i),
    ]);
    failDeletes = true;
    await expectLater(write(first, 'over', 1), throwsA(isA<DurableJsonBatchDeleteException>()));
    expect(savedIndexKeys(durableDir), hasLength(FeedCacheLocalDataSource.maxSnapshots + 1));

    final _CountingStore counting = _CountingStore('feed_cache', directory: durableDir);
    final String tooLarge = 'x' * (FeedCacheLocalDataSource.maxSnapshotBytes + 1);
    await expectLater(
      write(FeedCacheLocalDataSource(store: counting), 'large', tooLarge),
      throwsA(isA<DurableJsonStoreLimitException>()),
    );

    expect(counting.fullScans, 0);
    expect(savedIndexKeys(durableDir), hasLength(FeedCacheLocalDataSource.maxSnapshots));
  });

  test('a file that holds no usable record costs one rescan, not one on every start', () async {
    final Directory durableDir = Directory('${dir.path}/index_unusable_file')..createSync();
    final String keyB = PersistenceKeys.cacheFeed('prism', 'b');
    File('${durableDir.path}/${DurableJsonStore.recordIdOf(keyB)}.json').writeAsStringSync('{"key":"torn');
    Future<int> scansOfStartThatWrites(String scope) async {
      final _CountingStore counting = _CountingStore('feed_cache', directory: durableDir);
      await FeedCacheLocalDataSource(store: counting).write(source: 'prism', scope: scope, payload: 1, ttlHours: 6);
      return counting.fullScans;
    }

    expect(await scansOfStartThatWrites('a'), 1);
    expect(await scansOfStartThatWrites('a'), 0);
    // A good record replaces the unusable file.
    expect(await scansOfStartThatWrites('b'), 0);
    expect(await scansOfStartThatWrites('a'), 0);
    expect(savedIndexKeys(durableDir), <String>{PersistenceKeys.cacheFeed('prism', 'a'), keyB});
  });
}
