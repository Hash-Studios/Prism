import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coin_transaction_entry.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/coins/economy_snapshot_store.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/rewards/data/coin_history_repository.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/test_firebase_auth.dart';

/// Refuses to change the key that contains [failing].
class _FailingWritesStore extends InMemoryLocalStore {
  String? failing;

  void _check(String key) {
    if (failing != null && key.contains(failing!)) throw StateError('no space for $key');
  }

  @override
  Future<void> set(String key, Object? value) async {
    _check(key);
    await super.set(key, value);
  }

  @override
  Future<void> delete(String key) async {
    _check(key);
    await super.delete(key);
  }
}

class _UnclearableEconomyStore extends EconomySnapshotStore {
  _UnclearableEconomyStore({required super.store});

  @override
  Future<void> clearForUser(String ownerId) async => throw StateError('disk');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final CoinsTestBackend backend = CoinsTestBackend();
  final CoinsService service = CoinsService.instance;
  late Directory directory;

  CoinsTestFirestore useFirestore(CoinsTestFirestore firestore) {
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    return firestore;
  }

  EconomySnapshotStore diskSnapshots() =>
      EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory));

  setUp(() async {
    await getIt.reset();
    await backend.install();
    backend.onCall = (_, _) async => <String, Object?>{};
    getIt.registerSingleton<FirestoreClient>(CoinsTestFirestore());
    directory = await Directory.systemTemp.createTemp('coins-economy-integration-');
    service.resetSession();
    service.setEconomySnapshotStoreForTest(
      EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)),
    );
  });

  tearDown(() async {
    service.resetSession();
    await getIt.reset();
    await directory.delete(recursive: true);
  });

  test('account clean-up removes the coin history when the economy clean-up fails', () async {
    service.setEconomySnapshotStoreForTest(
      _UnclearableEconomyStore(store: DurableJsonStore('integration', directory: directory)),
    );
    CoinHistoryRepository.cacheRecent(
      <CoinTransactionEntry>[
        CoinTransactionEntry.fromJson(const <String, dynamic>{'delta': 5}, fallbackId: 'tx-1'),
      ],
      user: app_state.prismUser,
      balance: 5,
    );
    expect(CoinHistoryRepository.cachedRecent(user: app_state.prismUser, balance: 5), isNotNull);

    await expectLater(service.clearForUser(backend.userId), throwsStateError);

    expect(CoinHistoryRepository.cachedRecent(user: app_state.prismUser, balance: 5), isNull);
  });

  test('an acknowledged shop purchase is durable across store instances', () async {
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'currentBalance': 90,
      'delta': -10,
      'owned': <String>['frame-cosmos'],
    };

    final result = await service.purchaseShopItem('frame-cosmos');
    final EconomySnapshot? snapshot = await EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    ).read(app_state.prismUser.id);

    expect(result.outcome.name, 'purchased');
    expect(snapshot?.revision, 0);
    expect(snapshot?.data['inventory'], <String, dynamic>{
      'owned': <String>['frame-cosmos'],
    });
    expect(snapshot?.data.containsKey('coins'), isFalse);
  });

  test('snapshot disk limit cannot hide an acknowledged purchase', () async {
    final String oversizedOwnedId = String.fromCharCodes(List<int>.filled(1_100_000, 120));
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'currentBalance': 90,
      'delta': -10,
      'owned': <String>[oversizedOwnedId],
    };

    final result = await service.purchaseShopItem('frame-acknowledged');

    expect(result.outcome.name, 'purchased');
    expect(app_state.prismUser.coins, 90);
  });

  test('snapshot disk failure does not prevent an unknown spend from queuing its refund', () async {
    final File blockingFile = File('${directory.path}/not-a-directory');
    await blockingFile.writeAsString('blocked');
    service.setEconomySnapshotStoreForTest(
      EconomySnapshotStore(store: DurableJsonStore('blocked', directory: Directory(blockingFile.path))),
    );
    backend.onCall = (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');

    final result = await service.spend(CoinSpendAction.wallpaperDownload);
    final String queued = getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');

    expect(result.unknownOutcomeTransactionId, isNotEmpty);
    expect(queued, contains(result.unknownOutcomeTransactionId));
  });

  test('local restore restores passes, quests, and inventory without a Firestore read', () async {
    final CoinsTestFirestore firestore = CoinsTestFirestore();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final EconomySnapshotStore snapshotStore = EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    );
    await snapshotStore.write(backend.userId, 3, <String, dynamic>{
      'passes': <String, Object?>{
        'autoRotatePassUntil': DateTime.utc(2099).millisecondsSinceEpoch,
        'liveStyles': <String, int>{'expired-style': DateTime.utc(2000).millisecondsSinceEpoch},
      },
      'quests': <String, Object?>{'dayKey': '2026-10-17'},
      'inventory': <String, Object?>{
        'owned': <String>['frame-local'],
      },
    });
    await snapshotStore.writeRoot(backend.userId, <String, dynamic>{
      'xp': 240,
      'xpWeek': <String, Object?>{'weekKey': economyWeekKey(DateTime.now()), 'xp': 40},
      'cosmetics': <String, Object?>{'frame': 'frame-equipped', 'nameGlow': 'glow-equipped'},
    });

    await service.restoreLocalEconomyForCurrentUser();

    expect(service.currentPasses.autoRotatePassActive(DateTime.utc(2026)), isTrue);
    expect(service.currentPasses.liveStyleActive('expired-style', DateTime.utc(2026)), isFalse);
    expect(service.questsNotifier.value?.dayKey, '2026-10-17');
    expect(service.inventoryNotifier.value.owned, contains('frame-local'));
    expect(service.xpNotifier.value.xp, 240);
    expect(service.xpNotifier.value.weekXp, 40);
    expect(service.inventoryNotifier.value.frame, 'frame-equipped');
    expect(service.inventoryNotifier.value.nameGlow, 'glow-equipped');
    expect(firestore.getByIdCalls, 0);
    expect(firestore.privateEconomyServerReads, 0);
  });

  test('local restore never applies another owner snapshot', () async {
    await EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)).write(
      backend.userId,
      3,
      <String, dynamic>{
        'inventory': <String, Object?>{
          'owned': <String>['frame-owner-a'],
        },
      },
    );
    app_state.prismUser.id = 'different-owner';

    await service.restoreLocalEconomyForCurrentUser();

    expect(service.inventoryNotifier.value.owned, isEmpty);
  });

  test('the economy is ready only after a bootstrap, not after the local restore', () async {
    await service.clearForUser(backend.userId);
    final CoinsTestFirestore firestore = CoinsTestFirestore();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);

    await service.restoreLocalEconomyForCurrentUser();
    expect(service.economyReadyUserId.value, isNull);

    firestore.docs['usersv2/${backend.userId}'] = <String, dynamic>{'coins': 40};
    await service.bootstrapForCurrentUser();
    expect(service.economyReadyUserId.value, backend.userId);

    await service.clearForUser(backend.userId);
    expect(service.economyReadyUserId.value, isNull);
  });

  test('a balance refresh makes the economy ready after a bootstrap that could not read the user document', () async {
    await service.clearForUser(backend.userId);
    final CoinsTestFirestore firestore = CoinsTestFirestore();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    firestore.userResponse = Future<Map<String, dynamic>>.error(StateError('offline'))..ignore();
    await expectLater(service.bootstrapForCurrentUser(), throwsStateError);
    expect(service.economyReadyUserId.value, isNull);

    firestore.docs['usersv2/${backend.userId}'] = <String, dynamic>{'coins': 40};
    await service.refreshBalance();
    expect(service.balanceNotifier.value, 40);
    expect(service.economyReadyUserId.value, backend.userId);
  });

  test('equal revision private read cannot overwrite an acknowledged purchase in flight', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    await EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)).write(
      backend.userId,
      6,
      <String, dynamic>{
        'inventory': <String, Object?>{
          'owned': <String>['frame-acknowledged'],
        },
      },
    );
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'owned': <String>['frame-acknowledged'],
    };

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    expect(firestore.privateEconomyServerReads, 1);
    await service.purchaseShopItem('frame-acknowledged');
    privateResponse.complete(<String, dynamic>{
      'rev': 6,
      'inventory': <String, dynamic>{'owned': <String, dynamic>{}},
    });
    await bootstrap;

    expect(service.inventoryNotifier.value.owned, contains('frame-acknowledged'));
  });

  test('authoritative missing private read cannot clear a purchase made in flight', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'owned': <String>['frame-acknowledged'],
    };

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    expect(firestore.privateEconomyServerReads, 1);
    await service.purchaseShopItem('frame-acknowledged');
    privateResponse.complete(null);
    await bootstrap;

    expect(service.inventoryNotifier.value.owned, contains('frame-acknowledged'));
  });

  test('a newer server snapshot replaces omitted fields and preserves timestamp-owned keys', () async {
    final CoinsTestFirestore firestore = CoinsTestFirestore()
      ..docs['usersv2/${backend.userId}/private/economy'] = <String, dynamic>{
        'rev': 7,
        'quests': <String, dynamic>{'dayKey': '2026-10-17'},
        'inventory': <String, dynamic>{
          'owned': <String, dynamic>{'frame-new': 1_800_000_000_000},
        },
      };
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    await EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)).write(
      backend.userId,
      6,
      <String, dynamic>{
        'inventory': <String, Object?>{
          'owned': <String>['frame-old'],
        },
        'drops': <String, Object?>{
          'unlocked': <String, Object?>{'wall': <String, Object?>{}},
        },
      },
    );

    await service.bootstrapForCurrentUser();

    expect(service.inventoryNotifier.value.owned, <String>{'frame-new'});
    expect(service.dropsUnlockedNotifier.value, isEmpty);
  });

  test('an equal-revision quest-patched server snapshot hydrates the complete economy document', () async {
    final CoinsTestFirestore firestore = CoinsTestFirestore()
      ..docs['usersv2/${backend.userId}/private/economy'] = <String, dynamic>{
        'rev': 7,
        'quests': <String, dynamic>{'dayKey': '2026-10-17'},
        'inventory': <String, dynamic>{
          'owned': <String, dynamic>{'frame-retained': 1_800_000_000_000},
        },
        'passes': <String, dynamic>{'autoRotatePassUntil': DateTime.utc(2099).millisecondsSinceEpoch},
      };
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    await EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)).write(
      backend.userId,
      7,
      <String, dynamic>{
        'quests': <String, dynamic>{'dayKey': '2026-10-17'},
      },
    );

    await service.bootstrapForCurrentUser();

    expect(service.questsNotifier.value?.dayKey, '2026-10-17');
    expect(service.inventoryNotifier.value.owned, <String>{'frame-retained'});
    expect(service.currentPasses.autoRotatePassActive(DateTime.utc(2026)), isTrue);
  });

  test('confirmed absence clears durability while unavailable reads preserve it', () async {
    final EconomySnapshotStore store = EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    );
    await store.write(backend.userId, 5, <String, dynamic>{
      'inventory': <String, Object?>{
        'owned': <String>['frame-saved'],
      },
    });
    final CoinsTestFirestore firestore = CoinsTestFirestore();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);

    await service.bootstrapForCurrentUser();
    expect(await store.read(backend.userId), isNull);

    await store.write(backend.userId, 5, <String, dynamic>{
      'inventory': <String, Object?>{
        'owned': <String>['frame-saved'],
      },
    });
    service.resetSession();
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      CoinsTestFirestore()..privateEconomyError = FirestoreError(code: 'unavailable', message: 'offline'),
    );

    await service.bootstrapForCurrentUser();

    expect(service.inventoryNotifier.value.owned, contains('frame-saved'));
    expect((await store.read(backend.userId))?.revision, 5);
  });

  test('permission denial retains the private snapshot in memory and on disk', () async {
    final EconomySnapshotStore store = EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    );
    await store.write(backend.userId, 5, <String, dynamic>{
      'inventory': <String, Object?>{
        'owned': <String>['frame-saved'],
      },
    });
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(
      CoinsTestFirestore()..privateEconomyError = FirestoreError(code: 'permission-denied', message: 'denied'),
    );

    await service.bootstrapForCurrentUser();

    expect(service.inventoryNotifier.value.owned, contains('frame-saved'));
    final EconomySnapshot? retained = await store.read(backend.userId);
    expect(retained?.revision, 5);
    expect(retained?.data['inventory'], <String, dynamic>{
      'owned': <String>['frame-saved'],
    });

    service.resetSession();
    await service.restoreLocalEconomyForCurrentUser();

    expect(service.inventoryNotifier.value.owned, contains('frame-saved'));
    final EconomySnapshot? restored = await store.read(backend.userId);
    expect(restored?.revision, 5);
    expect(restored?.data['inventory'], <String, dynamic>{
      'owned': <String>['frame-saved'],
    });
  });

  test('owner cleanup during a confirmed server read cannot restore late state', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    await service.clearForUser(backend.userId);
    privateResponse.complete(<String, dynamic>{
      'rev': 8,
      'inventory': <String, dynamic>{
        'owned': <String, dynamic>{'frame-late': 1},
      },
    });
    await bootstrap;

    expect(service.inventoryNotifier.value.owned, isEmpty);
    expect(
      await EconomySnapshotStore(store: DurableJsonStore('integration', directory: directory)).read(backend.userId),
      isNull,
    );
  });

  test('owner cleanup during a pending purchase rejects its late private result', () async {
    final Completer<dynamic> response = Completer<dynamic>();
    final Completer<void> callStarted = Completer<void>();
    backend.callStarted = callStarted;
    backend.onCall = (_, _) => response.future;
    final Future<ShopPurchaseResult> purchase = service.purchaseShopItem('frame-late');
    await callStarted.future.timeout(const Duration(seconds: 2));
    backend.callStarted = null;
    await service.clearForUser(backend.userId);
    response.complete(<String, Object>{
      'success': true,
      'changed': true,
      'currentBalance': 90,
      'delta': -10,
      'owned': <String>['frame-late'],
    });

    final ShopPurchaseResult result = await purchase;
    expect(result.outcome, ShopPurchaseOutcome.failed);
    expect(service.inventoryNotifier.value.owned, isEmpty);
    final EconomySnapshot? snapshot = await EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    ).read(backend.userId);
    expect(snapshot, isNull);
  });

  test('a late missing private read cannot erase a pass acknowledged without a revision', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    const int passUntil = 1_800_000_000_000;
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 50,
      'delta': -50,
      'passUntil': passUntil,
    };

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    final result = await service.spend(CoinSpendAction.autoRotatePass7d);
    privateResponse.complete(null);
    await bootstrap;

    final EconomySnapshot? snapshot = await EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    ).read(backend.userId);
    expect(result.success, isTrue);
    expect(service.currentPasses.autoRotatePassUntil?.millisecondsSinceEpoch, passUntil);
    expect(snapshot?.data['passes'], containsPair('autoRotatePassUntil', passUntil));
  });

  test('a late old private read cannot erase an acknowledged live style without a revision', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    const int passUntil = 1_800_000_000_000;
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 80,
      'delta': -20,
      'passUntil': passUntil,
    };

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    final result = await service.spend(CoinSpendAction.liveWallpaperStyle, styleId: 'neon_wave');
    privateResponse.complete(<String, dynamic>{
      'passes': <String, dynamic>{'liveStyles': <String, dynamic>{}},
    });
    await bootstrap;

    final EconomySnapshot? snapshot = await EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    ).read(backend.userId);
    expect(result.success, isTrue);
    expect(service.currentPasses.liveStyles['neon_wave']?.millisecondsSinceEpoch, passUntil);
    expect((snapshot?.data['passes'] as Map<String, dynamic>)['liveStyles'], containsPair('neon_wave', passUntil));
  });

  test('a late old private read cannot restore grace downloads spent without a revision', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()..privateEconomyResponse = privateResponse.future;
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': false,
      'bypassed': true,
      'previousBalance': 100,
      'currentBalance': 100,
      'delta': 0,
      'reason': 'grace_download',
      'graceDownloadsLeft': 2,
    };

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    final result = await service.spend(CoinSpendAction.wallpaperDownload);
    privateResponse.complete(<String, dynamic>{'graceDownloadsUsed': 0});
    await bootstrap;

    final EconomySnapshot? snapshot = await EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    ).read(backend.userId);
    expect(result.success, isTrue);
    expect(service.graceDownloadsLeft, 2);
    expect(snapshot?.data['graceDownloadsUsed'], 1);
  });

  test('a spend that omits free-save fields does not wipe cached dailyFreeSaveDay or graceDownloadsUsed', () async {
    final String today = economyDayKey(DateTime.now());
    final EconomySnapshotStore store = EconomySnapshotStore(
      store: DurableJsonStore('integration', directory: directory),
    );
    await store.replace(backend.userId, 0, <String, dynamic>{
      'graceDownloadsUsed': CoinPolicy.graceDownloads,
      'dailyFreeSaveDay': today,
    });
    // Simulate a cold start where the snapshot has not been hydrated into memory yet.
    service.resetSession();
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': true,
      'bypassed': false,
      'previousBalance': 100,
      'currentBalance': 90,
      'delta': -10,
      'reason': 'wallpaperDownload',
      'transactionId': 'spend_tx_1',
    };

    await service.spend(CoinSpendAction.wallpaperDownload);
    final EconomySnapshot? afterPaid = await store.read(backend.userId);
    expect(afterPaid?.data['graceDownloadsUsed'], CoinPolicy.graceDownloads);
    expect(afterPaid?.data['dailyFreeSaveDay'], today);

    // A daily-free-save reply omits graceDownloadsLeft and must keep the cached welcome count.
    service.resetSession();
    final String tomorrow = economyDayKey(DateTime.now().add(const Duration(days: 1)));
    backend.onCall = (_, _) async => <String, Object>{
      'success': true,
      'changed': false,
      'bypassed': true,
      'previousBalance': 90,
      'currentBalance': 90,
      'delta': 0,
      'reason': 'daily_free_download',
      'dailyFreeSaveDay': tomorrow,
    };

    await service.spend(CoinSpendAction.wallpaperDownload);
    final EconomySnapshot? afterDaily = await store.read(backend.userId);
    expect(afterDaily?.data['graceDownloadsUsed'], CoinPolicy.graceDownloads);
    expect(afterDaily?.data['dailyFreeSaveDay'], tomorrow);
  });

  test('bootstrap reads the new balance after a successful spend', () async {
    final CoinsTestFirestore firestore = useFirestore(CoinsCachedTestFirestore());
    final String userPath = 'usersv2/${backend.userId}';
    firestore.docs[userPath] = <String, Object?>{'coins': 100};
    backend.onCall = (name, _) async {
      expect(name, 'spendCoins');
      firestore.docs[userPath] = <String, Object?>{'coins': 90};
      return <String, Object?>{
        'success': true,
        'changed': true,
        'previousBalance': 100,
        'currentBalance': 90,
        'delta': -10,
      };
    };

    await service.bootstrapForCurrentUser();
    expect((await service.spend(CoinSpendAction.wallpaperDownload)).success, isTrue);
    expect(service.balanceNotifier.value, 90);

    await service.bootstrapForCurrentUser();
    expect(service.balanceNotifier.value, 90);
  });

  test('preview access sees the unlock immediately after purchase', () async {
    final CoinsTestFirestore firestore = useFirestore(CoinsCachedTestFirestore());
    final String userPath = 'usersv2/${backend.userId}';
    firestore.docs[userPath] = <String, Object?>{'coins': 100};
    final int expiry = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch;
    backend.onCall = (name, _) async {
      expect(name, 'unlockPremiumPreview');
      firestore.docs[userPath] = <String, Object?>{
        'coins': 80,
        'coinState': <String, Object?>{
          'premiumPreviewUnlocks': <String, int>{'collection': expiry},
        },
      };
      return <String, Object?>{
        'success': true,
        'changed': true,
        'previousBalance': 100,
        'currentBalance': 80,
        'delta': -20,
        'expiresAt': expiry,
      };
    };

    expect(await service.hasPremiumPreviewAccessForCollection('Collection'), isFalse);
    expect((await service.unlockPremiumPreview24hForCollection(collectionKey: 'Collection')).success, isTrue);

    expect(await service.hasPremiumPreviewAccessForCollection('Collection'), isTrue);
  });

  test('claim recovery reads the committed streak after the callable reply is lost', () async {
    final CoinsTestFirestore firestore = useFirestore(CoinsCachedTestFirestore());
    final String userPath = 'usersv2/${backend.userId}';
    final DateTime now = DateTime.now().toUtc();
    String dayKey(DateTime date) => date.toIso8601String().substring(0, 10);
    Map<String, Object?> claimState(String day, int count) => <String, Object?>{
      'coins': count == 2 ? 100 : 108,
      'coinState': <String, Object?>{
        'lastDailyClaimDate': day,
        'streakClaimTimezoneOffsetMinutes': 0,
        'streakDay': count,
        'streakCount': count,
      },
    };
    firestore.docs[userPath] = claimState(dayKey(now.subtract(const Duration(days: 1))), 2);
    backend.onCall = (name, _) {
      expect(name, 'claimDailyStreak');
      firestore.docs[userPath] = claimState(dayKey(now), 3);
      return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
    };

    // A completed document get populates the shared cache even without requesting reuse.
    await service.bootstrapForCurrentUser();
    expect(service.streakNotifier.value.claimedToday, isFalse);
    expect(service.streakNotifier.value.count, 2);

    await service.claimDailyLoginAndStreakIfEligible();

    expect(service.streakNotifier.value.claimedToday, isTrue);
    expect(service.streakNotifier.value.count, 3);

    await service.bootstrapForCurrentUser();
    expect(service.balanceNotifier.value, 108);
  });

  test('bootstrap recovers a pass whose purchase replies were all lost', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
    await service.bootstrapForCurrentUser();
    backend.onCall = (_, _) {
      firestore.docs['$userPath/private/economy'] = <String, Object?>{
        'rev': 4,
        'passes': <String, Object?>{'autoRotatePassUntil': DateTime.utc(2099).millisecondsSinceEpoch},
      };
      return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
    };

    expect((await service.spend(CoinSpendAction.autoRotatePass7d)).success, isFalse);
    await service.bootstrapForCurrentUser();

    expect(service.autoRotateUnlocked, isTrue);
  });

  for (final (String name, Future<Object?> Function() call) in <(String, Future<Object?> Function())>[
    ('streak freeze', service.buyStreakFreeze),
    ('collection preview', () => service.unlockPremiumPreview24hForCollection(collectionKey: 'Collection')),
    ('daily claim', service.claimDailyLoginAndStreakIfEligible),
    ('shop purchase', () => service.purchaseShopItem('frame-cosmos')),
    ('quest sync', service.refreshQuests),
    ('equip', () => service.equipCosmetic(CosmeticSlot.frame, 'frame-cosmos')),
    ('rank reward', service.reconcileRankRewards),
    ('upload award', service.maybeAwardFirstWallpaperUpload),
    ('referral', () => service.processPendingReferralIfEligible(inviterUserId: 'inviter')),
    ('AI reservation', () => service.reserveForAiGeneration(qualityTier: AiQualityTier.values.first)),
  ]) {
    // A preview and a claim wait for the read in flight themselves. The bootstrap retries the refund of an AI reservation.
    final bool alone = const <String>{'collection preview', 'daily claim', 'AI reservation'}.contains(name);
    for (final bool inFlight in <bool>[false, if (!alone) true]) {
      test('bootstrap reads the server after the reply of a $name call is lost (one in flight: $inFlight)', () async {
        final String userPath = 'usersv2/${backend.userId}';
        final firestore = _SharedReadFirestore()
          ..docs[userPath] = <String, Object?>{'coins': 100}
          ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
        useFirestore(firestore);
        final Completer<void> oldRead = Completer<void>();
        if (inFlight) firestore.userReadGate = oldRead.future;
        final Future<void> older = service.bootstrapForCurrentUser();
        await (inFlight ? firestore.userReadStarted.future : older);
        backend.onCall = (_, _) {
          firestore.docs[userPath] = <String, Object?>{'coins': 60};
          firestore.docs['$userPath/private/economy'] = <String, Object?>{
            'rev': 4,
            'inventory': <String, Object?>{
              'owned': <String>['frame-cosmos'],
            },
          };
          return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
        };

        await call();
        backend.onCall = (_, _) async => <String, Object?>{'currentBalance': 60};
        final Future<void> newer = service.bootstrapForCurrentUser();
        if (inFlight) await firestore.serverUserRead.future.timeout(const Duration(seconds: 2), onTimeout: () {});
        oldRead.complete();
        await Future.wait(<Future<void>>[older, newer]);

        expect(service.balanceNotifier.value, 60);
        expect(service.inventoryNotifier.value.owned, contains('frame-cosmos'));
      });
    }
  }

  test('an older bootstrap that ends last does not put the balance before a lost purchase back', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<Map<String, dynamic>?> oldRead = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..privateEconomyResponse = oldRead.future;
    final Future<void> older = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future;
    await pumpEventQueue();
    backend.onCall = (_, _) {
      firestore
        ..privateEconomyResponse = null
        ..docs[userPath] = <String, Object?>{'coins': 60}
        ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 4};
      return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
    };
    await service.purchaseShopItem('frame-cosmos');

    await service.bootstrapForCurrentUser();
    expect(service.balanceNotifier.value, 60);
    oldRead.complete(<String, dynamic>{'rev': 3});
    await older;

    expect(service.balanceNotifier.value, 60);
  });

  test('a tip shows its balance while an older bootstrap still reads the user', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<void> oldRead = Completer<void>();
    final firestore = _SharedReadFirestore()
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3}
      ..userReadGate = oldRead.future;
    useFirestore(firestore);
    final Future<void> older = service.bootstrapForCurrentUser();
    await firestore.userReadStarted.future;
    backend.onCall = (_, _) async {
      firestore.docs[userPath] = <String, Object?>{'coins': 60};
      return <String, Object?>{'success': true, 'changed': true, 'currentBalance': 60, 'delta': -40, 'amount': 40};
    };

    final Future<Object?> tip = service.tipCreator(creatorUid: 'creator', amount: 40);
    await firestore.serverUserRead.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    oldRead.complete();
    await Future.wait(<Future<Object?>>[older, tip]);

    expect(service.balanceNotifier.value, 60);
  });

  test('a bootstrap in flight does not take back a bought streak freeze', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<void> oldRead = Completer<void>();
    final firestore = _SharedReadFirestore()
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3}
      ..userReadGate = oldRead.future;
    useFirestore(firestore);
    final Future<void> older = service.bootstrapForCurrentUser();
    await firestore.userReadStarted.future;
    backend.onCall = (_, _) async => <String, Object?>{
      'success': true,
      'changed': true,
      'currentBalance': 60,
      'delta': -40,
      'streakFreezes': 2,
    };

    await service.buyStreakFreeze();
    oldRead.complete();
    await older;

    expect(service.streakNotifier.value.freezes, 2);
  });

  test('a bootstrap after a settled ad keeps the finished ad quest', () async {
    final String userPath = 'usersv2/${backend.userId}';
    Map<String, Object?> economy(int rev, {required bool watched}) => <String, Object?>{
      'rev': rev,
      'quests': <String, Object?>{
        'dayKey': economyDayKey(DateTime.now()),
        'bonus': <String, Object?>{
          'id': 'ad',
          'event': 'watch_ad',
          'target': 1,
          'progress': watched ? 1 : 0,
          'claimed': watched,
        },
      },
    };
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = economy(3, watched: false);
    await service.bootstrapForCurrentUser();
    await getIt<SettingsLocalDataSource>().set(
      'verifiedRewardSession_v1.${backend.userId}',
      '[{"userId":"${backend.userId}","requestId":"request","sessionId":"session","placement":"test"}]',
    );
    backend.onCall = (_, _) async {
      firestore.docs['$userPath/private/economy'] = economy(4, watched: true);
      return <String, Object?>{
        'version': 1,
        'sessionId': 'session',
        'status': 'settled',
        'currentBalance': 110,
        'rewardCoins': 10,
      };
    };

    expect(await service.reconcileRewardedSession(), isTrue);
    await service.bootstrapForCurrentUser();

    expect(service.questsNotifier.value?.bonus?.claimed, isTrue);
  });

  test('a bootstrap after a spend does not share the user read of an older streak refresh', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<void> oldRead = Completer<void>();
    final firestore = _SharedReadFirestore()
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3}
      ..userReadGate = oldRead.future;
    useFirestore(firestore);
    final Future<void> streak = service.refreshStreakStatus();
    await firestore.userReadStarted.future;
    backend.onCall = (_, _) async {
      firestore.docs[userPath] = <String, Object?>{'coins': 90};
      return <String, Object?>{'success': true, 'changed': true, 'currentBalance': 90, 'delta': -10};
    };
    await service.spend(CoinSpendAction.autoRotatePass7d);

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.serverUserRead.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    oldRead.complete();
    await Future.wait(<Future<void>>[streak, bootstrap]);

    expect(service.balanceNotifier.value, 90);
  });

  test('a refresh after a balance-only grant does not share an older private read', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<Map<String, dynamic>?> oldRead = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..privateEconomyResponse = oldRead.future;
    final Future<void> older = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future;
    firestore
      ..privateEconomyResponse = null
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 4, 'dailyFreeSaveDay': '2026-12-31'};

    service.applyServerBalance(100, ownerId: backend.userId);
    final Future<int> refresh = service.refreshBalance();
    // The refresh first reads the saved copies from the disk.
    final Stopwatch waited = Stopwatch()..start();
    while (firestore.privateEconomyServerReads < 2 && waited.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(firestore.privateEconomyServerReads, 2, reason: 'the older read has the state before the grant');
    oldRead.complete(<String, dynamic>{'rev': 3});
    await Future.wait(<Future<Object?>>[older, refresh]);

    expect(service.dailyFreeSaveDayNotifier.value, '2026-12-31');
  });

  test('a settled ad makes the saved economy old even when its receipt cannot be saved', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
    await service.bootstrapForCurrentUser();
    final int reads = firestore.privateEconomyServerReads;
    final String key = 'verifiedRewardSession_v1.${backend.userId}';
    final _FailingWritesStore store = _FailingWritesStore();
    getIt.unregister<SettingsLocalDataSource>();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(store));
    await getIt<SettingsLocalDataSource>().set(
      key,
      '[{"userId":"${backend.userId}","requestId":"request","sessionId":"session","placement":"test"}]',
    );
    store.failing = key;
    backend.onCall = (_, _) async => <String, Object?>{
      'version': 1,
      'sessionId': 'session',
      'status': 'settled',
      'currentBalance': 100,
      'rewardCoins': 10,
    };

    await service.reconcileRewardedSession();
    await service.bootstrapForCurrentUser();

    expect(firestore.privateEconomyServerReads, greaterThan(reads));
  });

  test('a late AI reservation does not drop the balance read of the next account', () async {
    final Completer<Object?> reply = Completer<Object?>();
    final Completer<void> called = Completer<void>();
    backend.onCall = (_, _) {
      called.complete();
      return reply.future;
    };
    final reservation = service.reserveForAiGeneration(qualityTier: AiQualityTier.values.first);
    await called.future;
    await TestFirebaseAuth.instance.install('other-user');
    app_state.prismUser = createGuestPrismUser()
      ..id = 'other-user'
      ..loggedIn = true;
    service.resetSession();
    final Completer<void> read = Completer<void>();
    final firestore = _SharedReadFirestore()
      ..docs['usersv2/other-user'] = <String, Object?>{'coins': 777}
      ..userReadGate = read.future;
    useFirestore(firestore);
    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await firestore.userReadStarted.future;

    reply.complete(<String, Object?>{'success': true, 'changed': true, 'currentBalance': 60, 'delta': -40});
    await reservation;
    read.complete();
    await bootstrap;

    expect(service.balanceNotifier.value, 777);
  });

  test('a rank call that never answers costs one read for each bootstrap, not a loop', () async {
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs['usersv2/${backend.userId}'] = <String, Object?>{'coins': 100, 'xp': 1000000};
    int calls = 0;
    backend.onCall = (_, _) {
      calls++;
      return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'offline'));
    };

    for (int i = 0; i < 3; i++) {
      await service.bootstrapForCurrentUser();
    }
    await pumpEventQueue();

    expect((firestore.userDocReads, firestore.privateEconomyServerReads, calls), (3, 3, 3));
  });

  for (final bool returnsFirst in <bool>[false, true]) {
    for (final (String name, Future<Object?> Function() buy, bool Function() owns)
        in <(String, Future<Object?> Function(), bool Function())>[
          (
            'shop purchase',
            () => service.purchaseShopItem('frame-cosmos'),
            () => service.inventoryNotifier.value.owned.contains('frame-cosmos'),
          ),
          (
            'pass purchase',
            () => service.spend(CoinSpendAction.autoRotatePass7d),
            () => service.passesNotifier.value.autoRotatePassUntil != null,
          ),
          ('quest sync', service.refreshQuests, () => service.inventoryNotifier.value.owned.contains('frame-cosmos')),
          (
            'rank reward',
            service.reconcileRankRewards,
            () => service.inventoryNotifier.value.owned.contains('frame-cosmos'),
          ),
          (
            'equip',
            () => service.equipCosmetic(CosmeticSlot.frame, 'frame-cosmos'),
            () => service.inventoryNotifier.value.owned.contains('frame-cosmos'),
          ),
          (
            'upload award',
            service.maybeAwardFirstWallpaperUpload,
            () => service.inventoryNotifier.value.owned.contains('frame-cosmos'),
          ),
          (
            'referral',
            () => service.processPendingReferralIfEligible(inviterUserId: 'inviter'),
            () => service.balanceNotifier.value == 90,
          ),
        ]) {
      test('a $name whose reply comes after a sign-out shows (buyer returns first: $returnsFirst)', () async {
        final String userPath = 'usersv2/${backend.userId}';
        final int until = DateTime.utc(2099).millisecondsSinceEpoch;
        final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
          ..docs[userPath] = <String, Object?>{'coins': 100}
          ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
        await service.bootstrapForCurrentUser();
        final Completer<Object?> reply = Completer<Object?>();
        final Completer<void> called = Completer<void>();
        backend.onCall = (_, _) {
          called.complete();
          return reply.future;
        };
        final buyer = app_state.prismUser;
        Future<void> comeBack() {
          app_state.prismUser = buyer;
          service.resetSession();
          return service.bootstrapForCurrentUser();
        }

        final purchase = buy();
        await called.future;
        app_state.prismUser = createGuestPrismUser()
          ..id = 'other-user'
          ..loggedIn = true;
        service.resetSession();
        if (returnsFirst) await comeBack();
        firestore.docs[userPath] = <String, Object?>{'coins': 90};
        firestore.docs['$userPath/private/economy'] = <String, Object?>{
          'rev': 4,
          'inventory': <String, Object?>{
            'owned': <String>['frame-cosmos'],
          },
          'passes': <String, Object?>{'autoRotatePassUntil': until},
        };
        reply.complete(<String, Object?>{
          'success': true,
          'changed': true,
          'currentBalance': 90,
          'delta': -10,
          'passUntil': until,
        });
        await purchase;
        expect(owns(), isFalse);

        returnsFirst ? await service.bootstrapForCurrentUser() : await comeBack();

        expect(owns(), isTrue);
      });
    }
  }

  test('a bootstrap after a change does not join a run that started before it', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final Completer<Map<String, dynamic>?> oldRead = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..privateEconomyResponse = oldRead.future;
    final Future<void> older = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future;
    backend.onCall = (_, _) =>
        Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
    await service.spend(CoinSpendAction.autoRotatePass7d);
    firestore
      ..privateEconomyResponse = null
      ..docs['$userPath/private/economy'] = <String, Object?>{
        'rev': 4,
        'passes': <String, Object?>{'autoRotatePassUntil': DateTime.utc(2099).millisecondsSinceEpoch},
      };

    final Future<void> newer = service.bootstrapForCurrentUser();
    oldRead.complete(<String, dynamic>{'rev': 3});
    await Future.wait(<Future<void>>[older, newer]);

    expect(service.autoRotateUnlocked, isTrue);
  });

  test('bootstrap never rolls back an acknowledged premium pass to the saved copy', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
    await service.bootstrapForCurrentUser();
    expect(firestore.privateEconomyServerReads, 1);
    final DateTime until = DateTime.utc(2099);
    service.applyServerPremiumPass(until, ownerId: backend.userId);
    firestore.docs['$userPath/private/economy'] = <String, Object?>{
      'rev': 4,
      'passes': <String, Object?>{'premiumPassUntil': until.millisecondsSinceEpoch},
    };

    final List<DateTime?> published = <DateTime?>[];
    void listener() => published.add(service.currentPasses.premiumPassUntil);
    service.passesNotifier.addListener(listener);
    addTearDown(() => service.passesNotifier.removeListener(listener));

    await service.bootstrapForCurrentUser();

    expect(service.currentPasses.premiumPassUntil, until);
    expect(published, isNot(contains(null)));
    expect(firestore.privateEconomyServerReads, 2);
  });

  test('a spend without a private patch invalidates saved freshness across restart', () async {
    final EconomySnapshotStore store = diskSnapshots();
    await store.replace(backend.userId, 3, <String, Object?>{
      'inventory': <String, Object?>{
        'owned': <String>['frame-saved'],
      },
    });
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs['usersv2/${backend.userId}/private/economy'] = <String, Object?>{'rev': 4};
    backend.onCall = (_, _) async => <String, Object?>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 90,
      'delta': -10,
    };

    expect((await service.spend(CoinSpendAction.wallpaperDownload)).success, isTrue);
    final EconomySnapshotStore restarted = diskSnapshots();
    final EconomySnapshot? saved = await restarted.read(backend.userId);
    expect(saved?.data['inventory'], <String, Object?>{
      'owned': <String>['frame-saved'],
    });
    expect(saved?.syncedAtUtc, isNull);
    service.resetSession();
    service.setEconomySnapshotStoreForTest(restarted);

    await service.bootstrapForCurrentUser();

    expect(firestore.privateEconomyServerReads, 1);
  });

  test('a pass grant during an authoritative disk write survives restart without marking the snapshot fresh', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{
        'rev': 4,
        'passes': <String, Object?>{'autoRotatePassUntil': DateTime.utc(2098).millisecondsSinceEpoch},
      };
    final _PausedEconomyDisk disk = _PausedEconomyDisk(directory, backend.userId);
    final EconomySnapshotStore store = EconomySnapshotStore(store: disk);
    service.setEconomySnapshotStoreForTest(store);

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await disk.writeStarted.future.timeout(const Duration(seconds: 2));
    final DateTime until = DateTime.utc(2099);
    service.applyServerPremiumPass(until, ownerId: backend.userId);
    disk.resumeWrite.complete();
    await bootstrap;
    // Drain the serialized writes before simulating a restart.
    await store.writeRoot(backend.userId, <String, Object?>{}, merge: true);

    final EconomySnapshotStore restarted = diskSnapshots();
    final EconomySnapshot? saved = await restarted.read(backend.userId);
    expect(saved?.syncedAtUtc, isNull);
    service.resetSession();
    service.setEconomySnapshotStoreForTest(restarted);
    await service.restoreLocalEconomyForCurrentUser();
    expect(service.currentPasses.premiumPassUntil, until);
    expect(service.currentPasses.autoRotatePassUntil, DateTime.utc(2098));
    expect(firestore.privateEconomyServerReads, 1);
  });

  test('a mutation during root disk persistence does not mark the old bootstrap fresh', () async {
    final String userPath = 'usersv2/${backend.userId}';
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
      ..docs[userPath] = <String, Object?>{'coins': 100}
      ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 4};
    final _PausedEconomyDisk disk = _PausedEconomyDisk(directory, 'root:${backend.userId}');
    service.setEconomySnapshotStoreForTest(EconomySnapshotStore(store: disk));

    final Future<void> bootstrap = service.bootstrapForCurrentUser();
    await disk.writeStarted.future.timeout(const Duration(seconds: 2));
    final DateTime until = DateTime.utc(2099);
    service.applyServerPremiumPass(until, ownerId: backend.userId);
    firestore.docs['$userPath/private/economy'] = <String, Object?>{
      'rev': 5,
      'passes': <String, Object?>{'premiumPassUntil': until.millisecondsSinceEpoch},
    };
    disk.resumeWrite.complete();
    await bootstrap;

    await service.bootstrapForCurrentUser();

    expect(firestore.privateEconomyServerReads, 2);
    expect(service.currentPasses.premiumPassUntil, until);
  });

  test('clock rollback expires the in-memory bootstrap cache', () async {
    DateTime now = DateTime.now().toUtc();
    service.clock = () => now;
    addTearDown(() => service.clock = DateTime.now);
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore());
    await service.bootstrapForCurrentUser();
    expect(firestore.userDocReads, 1);

    now = now.subtract(const Duration(days: 1));
    await service.bootstrapForCurrentUser();

    expect(firestore.userDocReads, 2);
  });

  test('clock rollback bypasses a future-dated private snapshot', () async {
    final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore());
    await diskSnapshots().replace(backend.userId, 3, <String, Object?>{});
    final DateTime rolledBack = DateTime.now().subtract(const Duration(days: 1));
    service.clock = () => rolledBack;
    addTearDown(() => service.clock = DateTime.now);

    await service.bootstrapForCurrentUser();

    expect(firestore.privateEconomyServerReads, 1);
  });

  test('bootstrapForCurrentUser coalesces concurrent calls and skips redundant reads while fresh', () async {
    final Completer<Map<String, dynamic>?> privateResponse = Completer<Map<String, dynamic>?>();
    final CoinsTestFirestore firestore = CoinsTestFirestore()
      ..privateEconomyResponse = privateResponse.future
      ..docs['usersv2/${backend.userId}'] = <String, dynamic>{'coins': 120};
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);

    final Future<void> first = service.bootstrapForCurrentUser();
    await firestore.privateEconomyReadStarted.future.timeout(const Duration(seconds: 2));
    final Future<void> second = service.bootstrapForCurrentUser();
    privateResponse.complete(<String, dynamic>{
      'rev': 4,
      'inventory': <String, dynamic>{
        'owned': <String>['frame-coalesced'],
      },
    });
    await Future.wait(<Future<void>>[first, second]);

    expect(firestore.privateEconomyServerReads, 1);
    expect(firestore.getByIdCalls, 1);

    // Repeat bootstrap within 15m TTL with no coin mutations skips both Firestore reads.
    await service.bootstrapForCurrentUser();
    expect(firestore.privateEconomyServerReads, 1);
    expect(firestore.getByIdCalls, 1);

    // Cold restart with a fresh authoritative snapshot (<15m) skips the private/economy server read.
    service.resetSession();
    firestore.privateEconomyResponse = null;
    await service.bootstrapForCurrentUser();
    expect(firestore.privateEconomyServerReads, 1);

    // Explicit forceRefresh always re-reads from server.
    await service.bootstrapForCurrentUser(forceRefresh: true);
    expect(firestore.privateEconomyServerReads, 2);
  });
}

/// Shares a user doc read in flight, as `FirestoreTrackedClient.getById` does. It never shares a server read.
class _SharedReadFirestore extends CoinsTestFirestore implements FirestoreUnaryServerReader {
  /// Holds the answer of a [getById], which keeps the doc as it was when the read started.
  Future<void>? userReadGate;
  final Completer<void> userReadStarted = Completer<void>();
  final Completer<void> serverUserRead = Completer<void>();
  Future<Map<String, dynamic>>? _userRead;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    final Map<String, dynamic> doc = docs['$collection/$id'] ?? userData;
    if (!userReadStarted.isCompleted) userReadStarted.complete();
    final Future<Map<String, dynamic>> read = _userRead ??= Future<Map<String, dynamic>>(() async {
      await userReadGate;
      return doc;
    }).whenComplete(() => _userRead = null);
    return map(await read, id);
  }

  @override
  Future<T?> getByIdUnaryServer<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
  }) async {
    if (collection == 'usersv2' && !serverUserRead.isCompleted) serverUserRead.complete();
    final Map<String, dynamic>? doc = docs['$collection/$id'];
    return doc == null ? null : map(doc, id);
  }
}

class _PausedEconomyDisk extends DurableJsonStore {
  _PausedEconomyDisk(Directory directory, this.pauseKey) : super('integration', directory: directory);

  final String pauseKey;

  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> resumeWrite = Completer<void>();

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    if (key == pauseKey && !writeStarted.isCompleted) {
      writeStarted.complete();
      await resumeWrite.future;
    }
    await super.write(key, value);
  }
}
