import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/coins/economy_state.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/creator_walls/data/creator_wall_unlocks.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/coins_test_backend.dart';
import '../../support/in_memory_local_store.dart';

PrismWallpaper _pricedWall(String id, String docId) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    fullUrl: '',
    thumbnailUrl: 'https://example.com/thumb.jpg',
    authorUid: 'maker',
  ),
  firestoreDocumentId: docId,
  creatorPrice: 40,
);

class _LocalDownloadedWallIndex extends DownloadedWallIndex {
  _LocalDownloadedWallIndex() : super(SettingsLocalDataSource(InMemoryLocalStore()));

  @override
  Future<File?> localFileForIdentity({required String id, required WallpaperSource source}) async =>
      File('/local/$id.jpg');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (String basis, int freeUsed) in <(String, int)>[('grace', 2), ('coins', 1)]) {
    test('a $basis grant ${basis == 'grace' ? 'reads the free saves again' : 'reads nothing'}', () async {
      final CoinsService coins = CoinsService.instance;
      final backend = CoinsTestBackend();
      await backend.install();
      coins
        ..resetSession()
        ..setPassesForTest(Passes.empty);
      coins.graceDownloadsUsedNotifier.value = 1;
      final firestore = CoinsTestFirestore()
        ..userData = <String, dynamic>{'coins': 100}
        ..docs['usersv2/${backend.userId}/private/economy'] = <String, dynamic>{'graceDownloadsUsed': 2};
      getIt.registerSingleton<FirestoreClient>(firestore);
      addTearDown(() async {
        coins.resetSession();
        await getIt.reset();
        app_state.prismUser = app_constants.createGuestPrismUser();
      });

      await OriginalAccessService(
        call: (_) async => <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.example/original',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 100,
          'basis': basis,
        },
      ).resolve(url: '', wallpaperId: 'w1', wallpaperSource: WallpaperSource.prism, action: OriginalAccessAction.set);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(coins.graceDownloadsUsedNotifier.value, freeUsed);
    });
  }

  final now = DateTime.utc(2026);
  for (final pair in [false, true]) {
    group(pair ? 'pair retry deadline' : 'single retry deadline', () {
      late DateTime clock;
      late SettingsLocalDataSource settings;
      late List<Map<String, dynamic>> calls;
      late OriginalAccessService service;

      OriginalAccessService createService() => OriginalAccessService(
        owner: () => 'alice',
        now: () => clock,
        call: (input) async {
          calls.add(input);
          if (input['mode'] == 'quote') return {'status': 'quoted', 'requiredCoins': 10, 'currentBalance': 40};
          final grant = {
            'url': 'https://signed.example/original',
            'expiresAt': clock.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          };
          return {
            'status': 'granted',
            'currentBalance': 30,
            if (pair)
              'grants': [
                for (final id in ['home', 'lock']) {'assetId': id, ...grant},
              ]
            else
              ...grant,
          };
        },
      );
      Future<OriginalAccessQuote> quote() => pair
          ? service.quotePair(['home', 'lock'])
          : service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set);
      Future<void> acquire({bool Function()? isActive}) async {
        if (pair) {
          await service.resolvePair(['home', 'lock'], maxCoins: 10, isActive: isActive);
        } else {
          await service.resolve(
            url: '',
            wallpaperId: 'wall',
            wallpaperSource: WallpaperSource.prism,
            action: OriginalAccessAction.set,
            maxCoins: 10,
            isActive: isActive,
          );
        }
      }

      setUp(() {
        clock = now;
        calls = [];
        settings = SettingsLocalDataSource(InMemoryLocalStore());
        getIt.registerSingleton<SettingsLocalDataSource>(settings);
        service = createService();
      });
      tearDown(getIt.reset);

      test('consent delay preserves five minutes of acquisition retries across restart', () async {
        await quote();
        clock = now.add(const Duration(minutes: 3));
        service = createService();
        await acquire();
        clock = now.add(const Duration(minutes: 5, seconds: 30));
        service = createService();
        await quote();
        await acquire();
        expect(calls.map((input) => input['requestId']).toSet(), hasLength(1));

        clock = now.add(const Duration(minutes: 8));
        service = createService();
        await expectLater(acquire(), throwsStateError);
        expect(calls, hasLength(4));
      });

      test('abandoned quote does not expire or start a persisted acquisition deadline', () async {
        await quote();
        final id = pair ? 'pair:home,lock' : 'wall';
        expect(settings.get<int?>('originalAccess.alice.$id.set.until'), isNull);
        clock = now.add(const Duration(minutes: 6));
        service = createService();
        await quote();
        await acquire();
        expect(calls.map((input) => input['requestId']).toSet(), hasLength(1));
        expect(
          settings.get<int?>('originalAccess.alice.$id.set.until'),
          clock.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        );
      });

      test('an acquisition cancelled before its request does not start the deadline of the next one', () async {
        await quote();
        await expectLater(acquire(isActive: () => false), throwsA(isA<OriginalAccessCancelled>()));
        expect(calls, hasLength(1));
        clock = now.add(const Duration(minutes: 4));
        await quote();
        clock = now.add(const Duration(minutes: 6));
        await acquire();
        expect(calls.map((input) => input['requestId']).toSet(), hasLength(1));
      });

      test('a cancel after a sent acquisition keeps its request id and deadline', () async {
        await acquire();
        final id = pair ? 'pair:home,lock' : 'wall';
        final int? deadline = settings.get<int?>('originalAccess.alice.$id.set.until');
        clock = now.add(const Duration(minutes: 1));
        await expectLater(acquire(isActive: () => false), throwsA(isA<OriginalAccessCancelled>()));
        expect(settings.get<int?>('originalAccess.alice.$id.set.until'), deadline);
        await acquire();
        expect(calls.map((input) => input['requestId']).toSet(), hasLength(1));
      });

      test('quoting after an expired acquisition starts a fresh consent operation', () async {
        await acquire();
        final expiredId = calls.single['requestId'];
        clock = now.add(const Duration(minutes: 6));
        service = createService();
        await quote();
        await acquire();
        expect(calls[1]['requestId'], isNot(expiredId));
        expect(calls[2]['requestId'], calls[1]['requestId']);
      });
    });
  }
  for (final source in <WallpaperSource?>[null, WallpaperSource.unknown, WallpaperSource.downloaded]) {
    for (final url in ['https://untrusted.test/original', 'HTTPS://untrusted.test/original']) {
      test('remote $source fails closed for $url', () async {
        var calls = 0;
        final service = OriginalAccessService(
          call: (_) async {
            calls++;
            return {};
          },
        );
        await expectLater(
          service.resolve(url: url, wallpaperId: 'wall', wallpaperSource: source, action: OriginalAccessAction.set),
          throwsStateError,
        );
        expect(calls, 0);
      });
    }
  }
  test('price discovery is quote-only and does not acquire an original', () async {
    final inputs = <Map<String, dynamic>>[];
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      call: (input) async {
        inputs.add(input);
        return {'status': 'quoted', 'requiredCoins': 12, 'currentBalance': 40};
      },
    );
    final quote = await service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set);
    expect(quote.requiredCoins, 12);
    expect(quote.currentBalance, 40);
    expect(inputs.single['mode'], 'quote');
    expect(inputs.single.keys, unorderedEquals(['assetId', 'action', 'requestId', 'mode']));
  });

  test('desktop creator_locked clears only that buyer cached unlock and notifies the gate', () async {
    var markerReads = 0;
    final CreatorWallUnlocks unlocks = CreatorWallUnlocks(
      owner: () => 'alice',
      read: (_, _) async {
        markerReads++;
        return <String, dynamic>{'wallDocId': 'doc-asset', 'wallId': 'asset'};
      },
    );
    unlocks.markUnlocked('doc-asset', wallId: 'asset', ownerUid: 'alice');
    final int before = unlocks.changes.value;
    final OriginalAccessService service = OriginalAccessService(
      owner: () => 'alice',
      creatorWallUnlocks: unlocks,
      call: (_) async => <String, dynamic>{
        'status': 'creator_locked',
        'assetId': 'asset',
        'wallId': 'doc-asset',
        'requiredCoins': 40,
        'currentBalance': 10,
      },
    );

    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'asset',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
        desktop: true,
        desktopVersion: 'v2',
      ),
      throwsA(isA<OriginalAccessCreatorLocked>()),
    );

    expect(unlocks.changes.value, before + 1);
    expect(unlocks.accessFor(_pricedWall('asset', 'doc-asset')), CreatorWallAccess.locked);
    expect(unlocks.changes.value, before + 1);
    expect(markerReads, 0);
  });

  test('pair creator_locked clears only the refused wall and local-only resolves do not clear cache', () async {
    var markerReads = 0;
    final CreatorWallUnlocks unlocks = CreatorWallUnlocks(
      owner: () => 'alice',
      read: (_, _) async {
        markerReads++;
        return <String, dynamic>{'wallDocId': 'doc-lock', 'wallId': 'lock'};
      },
    );
    unlocks.markUnlocked('doc-home', wallId: 'home', ownerUid: 'alice');
    unlocks.markUnlocked('doc-lock', wallId: 'lock', ownerUid: 'alice');
    final OriginalAccessService service = OriginalAccessService(
      owner: () => 'alice',
      creatorWallUnlocks: unlocks,
      call: (_) async => <String, dynamic>{
        'status': 'creator_locked',
        'assetId': 'lock',
        'wallId': 'doc-lock',
        'requiredCoins': 40,
        'currentBalance': 10,
      },
    );
    final int before = unlocks.changes.value;

    await expectLater(
      service.resolvePair(<String>['home', 'lock'], maxCoins: 80),
      throwsA(isA<OriginalAccessCreatorLocked>()),
    );
    expect(unlocks.changes.value, before + 1);
    expect(unlocks.accessFor(_pricedWall('home', 'doc-home')), CreatorWallAccess.unlocked);
    expect(unlocks.accessFor(_pricedWall('lock', 'doc-lock')), CreatorWallAccess.locked);
    expect(unlocks.changes.value, before + 1);
    expect(markerReads, 0);

    getIt.registerSingleton<DownloadedWallIndex>(_LocalDownloadedWallIndex());
    addTearDown(getIt.reset);
    final int beforeLocal = unlocks.changes.value;
    final String localPath = await service.resolve(
      url: '',
      wallpaperId: 'home',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
    );
    expect(localPath, '/local/home.jpg');
    expect(unlocks.changes.value, beforeLocal);
  });

  test('a late creator_locked reply cannot clear the replacement signed-in buyer cache', () async {
    var owner = 'alice';
    final CreatorWallUnlocks unlocks = CreatorWallUnlocks(owner: () => owner);
    owner = 'bob';
    unlocks.markUnlocked('doc-asset', wallId: 'asset', ownerUid: 'bob');
    owner = 'alice';
    final OriginalAccessService service = OriginalAccessService(
      owner: () => owner,
      creatorWallUnlocks: unlocks,
      call: (_) async {
        owner = 'bob';
        return <String, dynamic>{
          'status': 'creator_locked',
          'assetId': 'asset',
          'wallId': 'doc-asset',
          'requiredCoins': 40,
        };
      },
    );

    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'asset',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        desktop: true,
      ),
      throwsStateError,
    );
    expect(unlocks.accessFor(_pricedWall('asset', 'doc-asset')), CreatorWallAccess.unlocked);
  });

  test('a cancel while the request is prepared sends no request', () async {
    bool active = true;
    int calls = 0;
    final OriginalAccessService service = OriginalAccessService(
      owner: () => 'alice',
      call: (_) async {
        calls++;
        return <String, dynamic>{};
      },
    );
    final Future<String> result = service.resolve(
      url: 'https://stale.example/original.jpg',
      wallpaperId: 'wall',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
      isActive: () => active,
    );
    active = false;
    await expectLater(result, throwsA(isA<OriginalAccessCancelled>()));
    expect(calls, 0);
  });

  for (final action in OriginalAccessAction.values) {
    test('${action.name}: denied access never invokes the original consumer', () async {
      var consumed = false;
      final service = OriginalAccessService(
        owner: () => 'alice',
        call: (_) async => {'status': 'insufficient_balance', 'currentBalance': 0, 'requiredCoins': 10},
      );
      await expectLater(
        service
            .resolve(
              url: 'https://stale.example/original.jpg',
              wallpaperId: 'wall',
              wallpaperSource: WallpaperSource.prism,
              action: action,
            )
            .then((_) => consumed = true),
        throwsA(isA<OriginalAccessInsufficientBalance>()),
      );
      expect(consumed, isFalse);
    });
  }

  test('uses only the server URL and sends identity, not client price or premium', () async {
    Map<String, dynamic>? input;
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      call: (request) async {
        input = request;
        return {
          'status': 'granted',
          'currentBalance': 90,
          'url': 'https://signed.example/original',
          'expiresAt': now.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        };
      },
    );
    expect(
      await service.resolve(
        url: 'https://stale.example/original',
        wallpaperId: 'canonical-wall',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        requestId: 'tap',
      ),
      'https://signed.example/original',
    );
    expect(input, {'assetId': 'canonical-wall', 'action': 'download', 'requestId': 'tap'});
  });

  test('account switch discards a granted URL', () async {
    var owner = 'alice';
    final service = OriginalAccessService(
      owner: () => owner,
      now: () => now,
      call: (_) async {
        owner = 'bob';
        return {
          'status': 'granted',
          'currentBalance': 90,
          'url': 'https://signed.example/original',
          'expiresAt': now.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        };
      },
    );
    await expectLater(
      service.resolve(
        url: 'https://stale.example/original',
        wallpaperId: 'wall',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
      ),
      throwsStateError,
    );
  });

  test('a lost callable reply retries the same owner-scoped operation', () async {
    final ids = <String>[];
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      call: (input) async {
        ids.add(input['requestId'] as String);
        if (ids.length == 1) throw StateError('transport lost after debit');
        return {
          'status': 'granted',
          'currentBalance': 90,
          'url': 'https://signed.example/original',
          'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        };
      },
    );
    Future<String> acquire() => service.resolve(
      url: '',
      wallpaperId: 'wall',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
    );
    await expectLater(acquire(), throwsStateError);
    await acquire();
    expect(ids[0], ids[1]);
  });

  test('an ambiguous acquisition survives service restart without crossing accounts', () async {
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    addTearDown(getIt.reset);
    final ids = <String>[];
    var fail = true;
    Future<Map<String, dynamic>> call(Map<String, dynamic> input) async {
      ids.add(input['requestId'] as String);
      if (fail) throw StateError('reply lost');
      return {
        'status': 'granted',
        'currentBalance': 90,
        'url': 'https://signed.example/original',
        'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      };
    }

    Future<String> acquire(OriginalAccessService service) => service.resolve(
      url: '',
      wallpaperId: 'wall',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
    );
    await expectLater(
      acquire(OriginalAccessService(owner: () => 'alice', now: () => now, call: call)),
      throwsStateError,
    );
    fail = false;
    await acquire(OriginalAccessService(owner: () => 'alice', now: () => now, call: call));
    await acquire(OriginalAccessService(owner: () => 'bob', now: () => now, call: call));
    expect(ids[0], ids[1]);
    expect(ids[2], isNot(ids[0]));
  });

  test('native save failure keeps the granted operation until explicit success', () async {
    final ids = <String>[];
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      call: (input) async {
        ids.add(input['requestId'] as String);
        return {
          'status': 'granted',
          'currentBalance': 90,
          'url': 'https://signed.example/original',
          'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        };
      },
    );
    Future<String> acquire() => service.resolve(
      url: '',
      wallpaperId: 'wall',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
    );
    await acquire();
    // A downstream save/transform failure does not call complete.
    await acquire();
    expect(ids[0], ids[1]);
    await service.complete(wallpaperId: 'wall', action: OriginalAccessAction.download);
    await acquire();
    expect(ids[2], isNot(ids[1]));
  });

  test('a Prism descriptor with a local-looking URL still requires a grant', () async {
    final service = OriginalAccessService(
      owner: () => 'alice',
      call: (_) async => {'status': 'insufficient_balance', 'requiredCoins': 10, 'currentBalance': 0},
    );
    await expectLater(
      service.resolve(
        url: '/cache/unproven.jpg',
        wallpaperId: 'wall',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.edit,
      ),
      throwsA(isA<OriginalAccessInsufficientBalance>()),
    );
  });

  test('an unlocked Drop wall uses its unlock url without a grant', () async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'alice'
      ..loggedIn = true;
    CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
      'drop': DropUnlock(wallId: 'drop', weekKey: '2026-W43', url: 'https://example.com/drop.jpg'),
    });
    addTearDown(() {
      CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{};
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    final calls = <Map<String, dynamic>>[];
    final service = OriginalAccessService(
      owner: () => 'alice',
      call: (input) async {
        calls.add(input);
        return {'status': 'insufficient_balance', 'requiredCoins': 10, 'currentBalance': 0};
      },
    );
    expect(
      await service.resolve(
        url: 'https://example.com/drop.jpg',
        wallpaperId: 'drop',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
      ),
      'https://example.com/drop.jpg',
    );
    expect(calls, isEmpty);
    expect(OriginalAccessService.requiresGrant('https://example.com/other.jpg', 'drop', WallpaperSource.prism), isTrue);
    expect(OriginalAccessService.requiresGrant('https://example.com/drop.jpg', 'other', WallpaperSource.prism), isTrue);
    expect(
      OriginalAccessService.isUnlockedDropUrl('https://example.com/drop.jpg', 'drop', WallpaperSource.wallhaven),
      isFalse,
    );
  });

  test("another account cannot use the previous account's Drop unlock", () {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'alice'
      ..loggedIn = true;
    CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
      'drop': DropUnlock(wallId: 'drop', weekKey: '2026-W43', url: 'https://example.com/drop.jpg'),
    });
    addTearDown(() {
      CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{};
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'bob'
      ..loggedIn = true;

    expect(OriginalAccessService.requiresGrant('https://example.com/drop.jpg', 'drop', WallpaperSource.prism), isTrue);
  });

  test('two protected pair assets share one quote, aggregate consent and acquisition request', () async {
    final calls = <Map<String, dynamic>>[];
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      call: (input) async {
        calls.add(input);
        if (input['mode'] == 'quote') return {'status': 'quoted', 'requiredCoins': 5, 'currentBalance': 20};
        return {
          'status': 'granted',
          'currentBalance': 15,
          'grants': [
            for (final id in ['home', 'lock'])
              {
                'assetId': id,
                'url': 'https://signed.example/$id',
                'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
                'objectId': List.filled(64, 'a').join(),
              },
          ],
        };
      },
    );
    final quote = await service.quotePair(['home', 'lock']);
    expect(quote.requiredCoins, 5);
    final result = await service.resolvePair(['home', 'lock'], maxCoins: quote.requiredCoins);
    expect(result.keys, ['home', 'lock']);
    expect(calls, hasLength(2));
    expect(calls[1]['assets'], [
      {'assetId': 'home', 'action': 'set'},
      {'assetId': 'lock', 'action': 'set'},
    ]);
    expect(calls[1]['maxCoins'], 5);
    expect(calls[1]['requestId'], calls[0]['requestId']);
    expect(calls[1].containsKey('assetId'), isFalse);
  });

  test('a quote keeps a debt that the server reports as 0', () async {
    addTearDown(() => CoinsService.instance.balanceNotifier.value = 0);
    int quoted = 0;
    int? real = -20;
    String owner = 'alice';
    final reads = <String>[];
    final service = OriginalAccessService(
      owner: () => owner,
      now: () => now,
      readCoins: (userId) async {
        reads.add(userId);
        if (real == null) owner = 'bob';
        return real;
      },
      call: (_) async => {'status': 'quoted', 'requiredCoins': 10, 'currentBalance': quoted},
    );
    Future<int> balance() async =>
        (await service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set)).currentBalance;

    CoinsService.instance.balanceNotifier.value = -20;
    expect(await balance(), -20);
    expect((await service.quotePair(['home', 'lock'])).currentBalance, -20);
    real = 0;
    expect(await balance(), 0, reason: 'the debt was paid on another device');
    expect(reads, <String>['alice', 'alice', 'alice']);
    quoted = 4;
    expect(await balance(), 4, reason: 'coins on the server mean the debt is paid');
    quoted = 0;
    CoinsService.instance.balanceNotifier.value = 7;
    expect(await balance(), 0);
    expect(reads, hasLength(3), reason: 'only a remembered debt needs the read');

    CoinsService.instance.balanceNotifier.value = -20;
    real = null;
    await expectLater(balance(), throwsStateError, reason: 'the account changed while the balance was read');
  });

  test('a balance that changes while the debt is read wins over the read', () async {
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'alice'
      ..loggedIn = true;
    addTearDown(() async {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    int? read = -20;
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      readCoins: (_) async {
        CoinsService.instance.applyServerBalance(80, ownerId: 'alice');
        return read;
      },
      call: (input) async {
        final grant = {
          'url': 'https://signed.example/original',
          'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        };
        return {
          'status': input['mode'] == 'quote' ? 'quoted' : 'granted',
          'requiredCoins': 10,
          'currentBalance': 0,
          'chargedCoins': 0,
          if (input.containsKey('assets'))
            'grants': [
              for (final id in ['home', 'lock']) {'assetId': id, ...grant},
            ]
          else
            ...grant,
        };
      },
    );
    void owe() => CoinsService.instance.applyServerBalance(-20, ownerId: 'alice');

    for (read in <int?>[-20, null]) {
      owe();
      expect((await service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set)).currentBalance, 80);
      owe();
      await service.resolve(
        url: '',
        wallpaperId: 'wall',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
        maxCoins: 0,
      );
      expect(CoinsService.instance.balanceNotifier.value, 80);
      owe();
      await service.resolvePair(['home', 'lock'], maxCoins: 0);
      expect(CoinsService.instance.balanceNotifier.value, 80);
    }
  });

  test('a debt that cannot be confirmed is not used', () async {
    addTearDown(() => CoinsService.instance.balanceNotifier.value = 0);
    CoinsService.instance.balanceNotifier.value = -20;
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      readCoins: (_) async => null,
      call: (_) async => {'status': 'quoted', 'requiredCoins': 10, 'currentBalance': 0},
    );
    expect((await service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set)).currentBalance, 0);
  });

  test('a grant that used a free save reads the free-save count again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      CoinsService.instance.balanceNotifier.value = 0;
      await getIt.reset();
    });
    getIt.registerSingleton<FirestoreClient>(
      CoinsTestFirestore()
        ..userData = <String, dynamic>{'coins': 3}
        ..docs['usersv2/${backend.userId}/private/economy'] = <String, dynamic>{'rev': 1, 'graceDownloadsUsed': 2},
    );
    final int before = CoinsService.instance.graceDownloadsLeft;
    String basis = 'coins';
    final service = OriginalAccessService(
      now: () => now,
      call: (_) async => {
        'status': 'granted',
        'currentBalance': 3,
        'chargedCoins': 0,
        'basis': basis,
        'url': 'https://signed.example/original',
        'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      },
    );
    Future<void> save(String id) async {
      await service.resolve(
        url: '',
        wallpaperId: id,
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
        maxCoins: 0,
      );
      await pumpEventQueue(times: 50);
    }

    await save('paid');
    expect(CoinsService.instance.graceDownloadsLeft, before);
    basis = 'grace';
    await save('free');
    expect(CoinsService.instance.graceDownloadsLeft, CoinPolicy.graceDownloads - 2);
  });

  test('a price_changed reply refreshes a stale daily free save from the server', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final backend = CoinsTestBackend();
    await backend.install();
    addTearDown(() async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      CoinsService.instance.resetSession();
      await getIt.reset();
    });
    final String today = economyDayKey(DateTime.now());
    getIt.registerSingleton<FirestoreClient>(
      CoinsTestFirestore()
        ..userData = <String, dynamic>{'coins': 40}
        ..docs['usersv2/${backend.userId}/private/economy'] = <String, dynamic>{
          'rev': 1,
          'graceDownloadsUsed': CoinPolicy.graceDownloads,
          'dailyFreeSaveDay': today,
        },
    );
    CoinsService.instance.setPassesForTest(Passes.empty);
    CoinsService.instance.graceDownloadsUsedNotifier.value = CoinPolicy.graceDownloads;
    CoinsService.instance.dailyFreeSaveDayNotifier.value = '';
    expect(CoinsService.instance.freeSavesLeft, 1);

    final service = OriginalAccessService(
      now: () => now,
      call: (_) async => {'status': 'price_changed', 'requiredCoins': 10, 'currentBalance': 40},
    );
    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'stale-daily',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
        maxCoins: 0,
      ),
      throwsA(isA<OriginalAccessInsufficientBalance>()),
    );
    await pumpEventQueue(times: 50);

    expect(CoinsService.instance.dailyFreeSaveDayNotifier.value, today);
    expect(CoinsService.instance.freeSavesLeft, 0);
  });

  test('a free grant keeps a negative balance, a paid grant updates to 0, and insufficient keeps debt', () async {
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'alice'
      ..loggedIn = true
      ..coins = -20;
    CoinsService.instance.balanceNotifier.value = -20;
    addTearDown(() async {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    final grant = {
      'url': 'https://signed.example/original',
      'expiresAt': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
    };
    int chargedCoins = 0;
    String status = 'granted';
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => now,
      readCoins: (_) async => -20,
      call: (input) async {
        if (status == 'insufficient_balance') {
          return {'status': 'insufficient_balance', 'requiredCoins': 10, 'currentBalance': 0};
        }
        return {
          'status': 'granted',
          'currentBalance': 0,
          'chargedCoins': chargedCoins,
          if (input.containsKey('assets'))
            'grants': [
              for (final id in ['home', 'lock']) {'assetId': id, ...grant},
            ]
          else
            ...grant,
        };
      },
    );

    await service.resolve(
      url: '',
      wallpaperId: 'wall',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
      maxCoins: 0,
    );
    expect(CoinsService.instance.balanceNotifier.value, -20);
    await service.resolvePair(['home', 'lock'], maxCoins: 0);
    expect(CoinsService.instance.balanceNotifier.value, -20);

    status = 'insufficient_balance';
    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'wall2',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        maxCoins: 10,
      ),
      throwsA(isA<OriginalAccessInsufficientBalance>().having((e) => e.currentBalance, 'currentBalance', -20)),
    );
    await expectLater(
      service.resolvePair(['home2', 'lock2'], maxCoins: 10),
      throwsA(isA<OriginalAccessInsufficientBalance>().having((e) => e.currentBalance, 'currentBalance', -20)),
    );

    status = 'granted';
    chargedCoins = 10;
    await service.resolve(
      url: '',
      wallpaperId: 'wall3',
      wallpaperSource: WallpaperSource.prism,
      action: OriginalAccessAction.download,
      maxCoins: 10,
    );
    expect(CoinsService.instance.balanceNotifier.value, 0);
  });

  test('a free grant never fails because the extra balance read throws or takes time', () async {
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'alice'
      ..loggedIn = true
      ..coins = -20;
    addTearDown(() async {
      CoinsService.instance.balanceNotifier.value = 0;
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    DateTime clock = now;
    int reads = 0;
    bool throwOnRead = true;
    int expiryOffsetSeconds = 120;
    String status = 'granted';
    final service = OriginalAccessService(
      owner: () => 'alice',
      now: () => clock,
      readCoins: (_) async {
        reads++;
        if (throwOnRead) throw StateError('firestore unavailable');
        clock = clock.add(const Duration(seconds: 10));
        return -20;
      },
      call: (input) async {
        if (input['mode'] == 'quote') {
          return {'status': 'quoted', 'requiredCoins': 10, 'currentBalance': 0};
        }
        final grant = {
          'url': 'https://signed.example/original',
          'expiresAt': clock.add(Duration(seconds: expiryOffsetSeconds)).millisecondsSinceEpoch,
        };
        return {
          'status': status,
          'currentBalance': 0,
          'chargedCoins': 0,
          if (input.containsKey('assets'))
            'grants': [
              for (final id in ['home', 'lock']) {'assetId': id, ...grant},
            ]
          else
            ...grant,
        };
      },
    );

    CoinsService.instance.balanceNotifier.value = -20;
    expect(
      await service.resolve(
        url: '',
        wallpaperId: 'wall-throw',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        maxCoins: 0,
      ),
      'https://signed.example/original',
    );
    expect(CoinsService.instance.balanceNotifier.value, 0);

    CoinsService.instance.balanceNotifier.value = -20;
    expect(await service.resolvePair(['home', 'lock'], maxCoins: 0), {
      'home': 'https://signed.example/original',
      'lock': 'https://signed.example/original',
    });
    expect(CoinsService.instance.balanceNotifier.value, 0);

    CoinsService.instance.balanceNotifier.value = -20;
    expect((await service.quote(wallpaperId: 'wall-q', action: OriginalAccessAction.set)).currentBalance, 0);

    throwOnRead = false;
    expiryOffsetSeconds = 5;
    CoinsService.instance.balanceNotifier.value = -20;
    expect(
      await service.resolve(
        url: '',
        wallpaperId: 'wall-slow',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        maxCoins: 0,
      ),
      'https://signed.example/original',
    );
    expect(CoinsService.instance.balanceNotifier.value, -20);

    expect(await service.resolvePair(['home', 'lock'], maxCoins: 0), {
      'home': 'https://signed.example/original',
      'lock': 'https://signed.example/original',
    });
    expect(CoinsService.instance.balanceNotifier.value, -20);

    final int readsBeforeInvalid = reads;
    status = 'unexpected';
    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'wall-bad',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.download,
        maxCoins: 0,
      ),
      throwsStateError,
    );
    await expectLater(service.resolvePair(['home', 'lock'], maxCoins: 0), throwsStateError);
    expect(reads, readsBeforeInvalid, reason: 'invalid replies must not trigger a server balance read');
  });

  test('switching accounts during a creator_locked quote or resolve throws StateError', () async {
    String owner = 'alice';
    bool switchOnCall = true;
    final store = _SwitchOnDeleteStore(() {
      if (!switchOnCall) owner = 'bob';
    });
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(store));
    addTearDown(getIt.reset);
    final service = OriginalAccessService(
      owner: () => owner,
      now: () => now,
      call: (_) async {
        if (switchOnCall) owner = 'bob';
        return {'status': 'creator_locked', 'assetId': 'wall', 'wallId': 'doc-wall', 'requiredCoins': 50};
      },
    );

    await expectLater(service.quote(wallpaperId: 'wall', action: OriginalAccessAction.set), throwsStateError);
    owner = 'alice';
    await expectLater(service.quotePair(['home', 'lock']), throwsStateError);

    switchOnCall = false;
    owner = 'alice';
    await expectLater(
      service.resolve(
        url: '',
        wallpaperId: 'wall',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
        maxCoins: 50,
      ),
      throwsStateError,
    );
    owner = 'alice';
    await expectLater(service.resolvePair(['home', 'lock'], maxCoins: 50), throwsStateError);
  });

  test('a Prism Place wall needs no grant, and only the placewall: id prefix counts', () {
    const String url = 'https://img.prismwalls.com/place/2027-W01/wall.png';
    expect(OriginalAccessService.requiresGrant(url, 'placewall:2027-W01', WallpaperSource.prism), isFalse);
    expect(OriginalAccessService.isGrantFree(url, 'placewall:2027-W01', WallpaperSource.prism), isTrue);
    expect(OriginalAccessService.requiresGrant(url, 'place_2027-W01', WallpaperSource.prism), isTrue);
    expect(OriginalAccessService.isPlaceWall('placewall:2027-W01', WallpaperSource.wallhaven), isFalse);
  });

  group('warmUp', () {
    late List<http.BaseRequest> requests;
    late List<int> sentBytes;
    late Future<http.Response> Function() reply;
    late DateTime clock;

    setUp(() {
      requests = <http.BaseRequest>[];
      sentBytes = <int>[];
      reply = () async => http.Response('', 204);
      clock = DateTime.utc(2026, 1, 1, 12);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'alice'
        ..loggedIn = true;
      PrismHttpClient.clientForTesting = MockClient.streaming((http.BaseRequest request, http.ByteStream body) async {
        requests.add(request);
        sentBytes.addAll(await body.toBytes());
        final http.Response response = await reply();
        return http.StreamedResponse(http.ByteStream.fromBytes(response.bodyBytes), response.statusCode);
      });
      addTearDown(() {
        PrismHttpClient.resetForTesting();
        app_state.prismUser = app_constants.createGuestPrismUser();
      });
    });

    OriginalAccessService build([String? project = 'prism-test']) =>
        OriginalAccessService(now: () => clock, projectId: () => project);

    Future<void> open(OriginalAccessService service, [String id = 'wall-secret']) =>
        service.warmUp(url: 'https://example.com/$id.jpg', wallpaperId: id, wallpaperSource: WallpaperSource.prism);

    test('sends one bare OPTIONS request to the app region', () async {
      await open(build());

      final http.BaseRequest request = requests.single;
      expect(request.method, 'OPTIONS');
      expect(request.url.toString(), 'https://us-central1-prism-test.cloudfunctions.net/resolveOriginalAccess');
      expect(request.headers, isEmpty);
      expect(sentBytes, isEmpty);
    });

    test('sends nothing for the emulator project or without Firebase', () async {
      await open(build('demo-prism'));
      await open(build(null));

      expect(requests, isEmpty);
    });

    test('sends nothing for guests or walls that need no grant', () async {
      CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
        'drop-1': DropUnlock(wallId: 'drop-1', weekKey: '2026-W43', url: 'https://example.com/drop.jpg'),
      });
      addTearDown(() => CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{});
      final OriginalAccessService service = build();
      for (final (String url, String id, WallpaperSource source) in <(String, String, WallpaperSource)>[
        ('https://example.com/starter.jpg', 'starter-prism', WallpaperSource.prism),
        ('https://example.com/drop.jpg', 'drop-1', WallpaperSource.prism),
        ('https://img.prismwalls.com/place/wall.png', 'placewall:2027-W01', WallpaperSource.prism),
        ('https://images.pexels.com/photos/1.jpg', '1', WallpaperSource.pexels),
        ('https://wallhaven.cc/w/1', 'wh1', WallpaperSource.wallhaven),
      ]) {
        await service.warmUp(url: url, wallpaperId: id, wallpaperSource: source);
      }
      // A signed-out session can keep an old id.
      app_state.prismUser.loggedIn = false;
      await open(service);

      expect(requests, isEmpty);
    });

    test('sends at most one request every 10 minutes, also while one is open', () async {
      final Completer<http.Response> slow = Completer<http.Response>();
      reply = () => slow.future;
      final OriginalAccessService service = build();
      final Future<void> first = open(service, 'w1');
      await open(service, 'w2');
      slow.complete(http.Response('', 204));
      await first;

      clock = clock.add(const Duration(minutes: 9, seconds: 59));
      await open(service, 'w3');
      expect(requests, hasLength(1));

      clock = clock.add(const Duration(seconds: 1));
      await open(service, 'w4');
      expect(requests, hasLength(2));
    });

    test('tries again on the next wall after an error or a server fault', () async {
      final OriginalAccessService service = build();
      reply = () async => throw const SocketException('offline');
      await open(service, 'w1');
      reply = () async => http.Response('', 503);
      await open(service, 'w2');
      reply = () async => http.Response('', 204);
      await open(service, 'w3');
      await open(service, 'w4');

      expect(requests, hasLength(3));
    });

    testWidgets('closes a request that hangs, and only then allows another', (WidgetTester tester) async {
      reply = () async {
        await (requests.last as http.Abortable).abortTrigger;
        throw http.RequestAbortedException();
      };
      final OriginalAccessService service = build();
      unawaited(open(service, 'w1'));
      await tester.pump(const Duration(seconds: 9));
      unawaited(open(service, 'w2'));
      await tester.pump();
      expect(requests, hasLength(1));

      await tester.pump(const Duration(seconds: 1));
      unawaited(open(service, 'w3'));
      await tester.pump();
      expect(requests, hasLength(2));
      await tester.pump(const Duration(seconds: 10));
    });

    test('skips warmUp when NetworkQuality is constrained or device is known offline', () async {
      addTearDown(NetworkQualityMonitor.instance.reset);
      final OriginalAccessService service = build();

      // Constrained 3G network skips warm-up.
      NetworkQualityMonitor.instance.recordTransfer(bytes: 32 * 1024, elapsed: const Duration(seconds: 1));
      expect(NetworkQualityMonitor.instance.current, NetworkQuality.constrained);
      await open(service, 'w-constrained');
      expect(requests, isEmpty);

      // Offline also skips warm-up.
      NetworkQualityMonitor.instance.reportOffline();
      await open(service, 'w-offline');
      expect(requests, isEmpty);

      // Normal network allows warm-up.
      NetworkQualityMonitor.instance.reset();
      await open(service, 'w-normal');
      expect(requests, hasLength(1));
    });
  });

  group('account-scoped offline local reuse and fast-offline guard', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('prism-original-access-offline-');
      OfflineAssetStore.testOverride = OfflineAssetStore(directory: Directory('${tempDir.path}/store'));
    });

    tearDown(() async {
      OfflineAssetStore.testOverride = null;
      NetworkQualityMonitor.instance.reset();
      await getIt.reset();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('reuses account-scoped OfflineAssetStore original offline without calling server', () async {
      final File image = File('${tempDir.path}/wall.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
      final File retained = await OfflineAssetStore.instance.retain(
        OriginalAccessService.scopedAssetKey(ownerId: 'alice', wallpaperId: 'wall-42'),
        file: image,
      );

      int calls = 0;
      final OriginalAccessService aliceService = OriginalAccessService(
        owner: () => 'alice',
        call: (_) async {
          calls++;
          throw const SocketException('offline');
        },
      );

      final OriginalAccessQuote quote = await aliceService.quote(
        wallpaperId: 'wall-42',
        action: OriginalAccessAction.set,
      );
      expect(quote.requiredCoins, 0);

      final String resolved = await aliceService.resolve(
        url: '',
        wallpaperId: 'wall-42',
        wallpaperSource: WallpaperSource.prism,
        action: OriginalAccessAction.set,
      );
      expect(resolved, retained.path);
      expect(calls, 0);
    });

    test('enforces strict account isolation for OfflineAssetStore originals', () async {
      final File image = File('${tempDir.path}/paid.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
      // Retain under Alice's scoped key AND under legacy unscoped key.
      await OfflineAssetStore.instance.retain(
        OriginalAccessService.scopedAssetKey(ownerId: 'alice', wallpaperId: 'paid-wall'),
        file: image,
      );
      await OfflineAssetStore.instance.retain('prism:paid-wall', file: image);

      int calls = 0;
      final OriginalAccessService bobService = OriginalAccessService(
        owner: () => 'bob',
        call: (_) async {
          calls++;
          return <String, dynamic>{'status': 'insufficient_balance', 'requiredCoins': 20, 'currentBalance': 0};
        },
      );

      await expectLater(
        bobService.resolve(
          url: '',
          wallpaperId: 'paid-wall',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.set,
        ),
        throwsA(isA<OriginalAccessInsufficientBalance>()),
      );
      expect(calls, 1, reason: 'Bob must never reuse Alice or unscoped retained originals');
    });

    test('fast-offline guard fails immediately without calling resolveOriginalAccess', () async {
      final InternetConnectivityService connectivity = InternetConnectivityService.forTesting(
        observeLifecycle: false,
        httpClient: MockClient((_) async => throw const SocketException('offline')),
      );
      addTearDown(connectivity.dispose);
      getIt.registerSingleton<ConnectivityService>(connectivity);
      connectivity.reportOffline();

      int calls = 0;
      final OriginalAccessService service = OriginalAccessService(
        owner: () => 'alice',
        call: (_) async {
          calls++;
          return <String, dynamic>{};
        },
      );

      await expectLater(
        service.resolve(
          url: '',
          wallpaperId: 'uncached-wall',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.download,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(calls, 0);
    });
  });
}

class _SwitchOnDeleteStore extends InMemoryLocalStore {
  _SwitchOnDeleteStore(this.onDelete);

  final void Function() onDelete;

  @override
  Future<void> delete(String key) async {
    onDelete();
    await super.delete(key);
  }
}
