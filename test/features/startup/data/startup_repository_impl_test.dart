import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';

class _HangingFirestore extends FakeFirestoreClient {
  int reads = 0;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    reads++;
    return Completer<T?>().future;
  }
}

void main() {
  late _HangingFirestore firestore;
  late Directory tempDir;

  setUp(() async {
    await getIt.reset();
    tempDir = await Directory.systemTemp.createTemp('startup_repo_test_');
    firestore = _HangingFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    EconomyConfig.resetForTest();
    EconomyConfig.setStoreForTest(DurableJsonStore('economy_config', directory: tempDir));
  });

  tearDown(() async {
    await getIt.reset();
    EconomyConfig.resetForTest();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('bootstrap returns without waiting for the economy config read', () async {
    FirebaseInit.setFuture(Future<bool>.value(true));

    final result = await StartupRepositoryImpl().bootstrap().timeout(const Duration(seconds: 1));
    // The load reads its disk cache before Firestore. That is real I/O, which pumpEventQueue does not wait for.
    final Stopwatch waited = Stopwatch()..start();
    while (firestore.reads == 0 && waited.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(result.isSuccess, isTrue);
    expect(firestore.reads, 1);
  });
}
