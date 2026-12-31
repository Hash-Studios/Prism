import 'dart:io';

import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _ConfigFirestore extends Fake implements FirestoreClient {
  int cacheReads = 0;
  int serverReads = 0;
  bool cacheFails = false;
  bool serverFails = false;
  bool serverMissing = false;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    cacheReads++;
    if (cacheFails) throw StateError('cache unavailable');
    return map(<String, dynamic>{'version': 3}, id);
  }

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic>, String) map,
  ) async* {
    serverReads++;
    if (serverFails) throw StateError('offline');
    yield (
      items: serverMissing
          ? <T>[]
          : <T>[
              map(<String, dynamic>{'version': 4}, 'current'),
            ],
      isFromCache: false,
    );
  }
}

void main() {
  late _ConfigFirestore firestore;

  setUp(() async {
    await getIt.reset();
    EconomyConfig.resetForTest();
    firestore = _ConfigFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
  });

  tearDown(() async {
    EconomyConfig.resetForTest();
    await getIt.reset();
  });

  test('config refresh uses a confirmed server read instead of an offline cache fallback', () async {
    await EconomyConfig.load();

    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 1);
  });

  test('an offline cache does not mark config fresh and prevent a later server refresh', () async {
    firestore.serverFails = true;
    await EconomyConfig.load();
    expect(EconomyConfig.current.version, 3);

    firestore.serverFails = false;
    await EconomyConfig.refreshIfStale();

    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 2);
  });

  test('a failed cache read still attempts the server refresh', () async {
    firestore.cacheFails = true;

    await EconomyConfig.load();

    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 1);
  });

  test('a missing server doc keeps the cached config and leaves it stale', () async {
    firestore.serverMissing = true;
    await EconomyConfig.load();
    expect(EconomyConfig.current.version, 3);

    firestore.serverMissing = false;
    await EconomyConfig.refreshIfStale();

    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 2);
  });

  test('cold start skips server read when persisted disk cache is within TTL, and bypasses on force: true', () async {
    final Directory dir = Directory.systemTemp.createTempSync('economy_config_ttl_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    DateTime now = DateTime.utc(2026, 12, 11, 10);
    DurableJsonStore newStore() => DurableJsonStore('economy_config', directory: dir);

    EconomyConfig.setStoreForTest(newStore());
    EconomyConfig.setClockForTest(() => now);
    await EconomyConfig.load();
    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 1);

    // Simulate cold start 2 hours later (within 6h TTL).
    EconomyConfig.resetForTest();
    now = now.add(const Duration(hours: 2));
    EconomyConfig.setStoreForTest(newStore());
    EconomyConfig.setClockForTest(() => now);

    await EconomyConfig.load();
    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 1, reason: 'fresh disk cache should skip server read on cold start');
    expect(firestore.cacheReads, 1, reason: 'fresh disk cache should also skip Firestore cache read');

    // Explicit force: true bypasses the fresh disk cache and hits the server.
    await EconomyConfig.load(force: true);
    expect(firestore.serverReads, 2);

    // Simulate cold start 7 hours later (past 6h TTL).
    EconomyConfig.resetForTest();
    now = now.add(const Duration(hours: 7));
    EconomyConfig.setStoreForTest(newStore());
    EconomyConfig.setClockForTest(() => now);

    await EconomyConfig.load();
    expect(EconomyConfig.current.version, 4);
    expect(firestore.serverReads, 3, reason: 'expired disk cache should refresh from server');
  });
}
