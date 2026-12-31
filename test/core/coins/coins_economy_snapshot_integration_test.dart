import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coin_policy.dart';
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
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';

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

  for (final (String name, Future<Object?> Function() buy) in <(String, Future<Object?> Function())>[
    ('streak freeze', service.buyStreakFreeze),
    ('collection preview', () => service.unlockPremiumPreview24hForCollection(collectionKey: 'Collection')),
  ]) {
    test('bootstrap reads the balance after the reply of a $name purchase is lost', () async {
      final String userPath = 'usersv2/${backend.userId}';
      final CoinsTestFirestore firestore = useFirestore(CoinsTestFirestore())
        ..docs[userPath] = <String, Object?>{'coins': 100}
        ..docs['$userPath/private/economy'] = <String, Object?>{'rev': 3};
      await service.bootstrapForCurrentUser();
      backend.onCall = (_, _) {
        firestore.docs[userPath] = <String, Object?>{'coins': 60};
        return Future<Object?>.error(FirebaseFunctionsException(code: 'unavailable', message: 'reply lost'));
      };

      await buy();
      await service.bootstrapForCurrentUser();

      expect(service.balanceNotifier.value, 60);
    });
  }

  test('a purchase that lands after an account switch shows when the buyer comes back', () async {
    final String userPath = 'usersv2/${backend.userId}';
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

    final purchase = service.purchaseShopItem('frame-cosmos');
    await called.future;
    app_state.prismUser = createGuestPrismUser()
      ..id = 'other-user'
      ..loggedIn = true;
    service.resetSession();
    firestore.docs['$userPath/private/economy'] = <String, Object?>{
      'rev': 4,
      'inventory': <String, Object?>{
        'owned': <String>['frame-cosmos'],
      },
    };
    reply.complete(<String, Object?>{'success': true, 'changed': true, 'currentBalance': 90, 'delta': -10});
    expect((await purchase).outcome.name, 'failed');

    app_state.prismUser = buyer;
    service.resetSession();
    await service.bootstrapForCurrentUser();

    expect(service.inventoryNotifier.value.owned, contains('frame-cosmos'));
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
