import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_state.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/network/prism_http_client.dart';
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
      Future<void> acquire() async {
        if (pair) {
          await service.resolvePair(['home', 'lock'], maxCoins: 10);
        } else {
          await service.resolve(
            url: '',
            wallpaperId: 'wall',
            wallpaperSource: WallpaperSource.prism,
            action: OriginalAccessAction.set,
            maxCoins: 10,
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
    final Uri expectedUri = Uri.https('us-central1-prism-wallpapers.cloudfunctions.net', '/resolveOriginalAccess');

    test('warmUpUriForProject uses app region and skips empty or demo-prism projects', () {
      expect(OriginalAccessService.warmUpUriForProject('prism-wallpapers'), expectedUri);
      expect(OriginalAccessService.warmUpUriForProject(null), isNull);
      expect(OriginalAccessService.warmUpUriForProject(''), isNull);
      expect(OriginalAccessService.warmUpUriForProject('   '), isNull);
      expect(OriginalAccessService.warmUpUriForProject('demo-prism'), isNull);
    });

    test('sends one OPTIONS request with no auth header, user ID, wall ID or body', () async {
      final List<http.Request> requests = <http.Request>[];
      PrismHttpClient.clientForTesting = MockClient((http.Request request) async {
        requests.add(request);
        return http.Response('', 204);
      });
      addTearDown(PrismHttpClient.resetForTesting);

      final OriginalAccessService service = OriginalAccessService(owner: () => 'alice', warmUpUri: () => expectedUri);
      service.warmUp(
        url: 'https://example.com/w1.jpg',
        wallpaperId: 'wall-secret',
        wallpaperSource: WallpaperSource.prism,
      );
      await pumpEventQueue();

      expect(requests, hasLength(1));
      final http.Request request = requests.single;
      expect(request.method, 'OPTIONS');
      expect(request.url, expectedUri);
      expect(request.headers.keys.map((String k) => k.toLowerCase()), isNot(contains('authorization')));
      expect(request.body, isEmpty);
      expect(request.url.toString(), isNot(contains('alice')));
      expect(request.url.toString(), isNot(contains('wall-secret')));
    });

    test('skips guests, starter walls, Drop walls, Place walls and non-Prism walls', () async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'alice'
        ..loggedIn = true;
      CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
        'drop-1': DropUnlock(wallId: 'drop-1', weekKey: '2026-W43', url: 'https://example.com/drop.jpg'),
      });
      addTearDown(() {
        CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{};
        app_state.prismUser = app_constants.createGuestPrismUser();
      });

      int calls = 0;
      final OriginalAccessService signedInService = OriginalAccessService(
        warmUpUri: () => expectedUri,
        sendWarmUp: (_) async {
          calls++;
          return 204;
        },
      );
      final OriginalAccessService guestService = OriginalAccessService(
        owner: () => '',
        warmUpUri: () => expectedUri,
        sendWarmUp: (_) async {
          calls++;
          return 204;
        },
      );

      guestService.warmUp(url: 'https://example.com/w.jpg', wallpaperId: 'w', wallpaperSource: WallpaperSource.prism);
      signedInService.warmUp(
        url: 'https://example.com/starter.jpg',
        wallpaperId: 'starter-prism',
        wallpaperSource: WallpaperSource.prism,
      );
      signedInService.warmUp(
        url: 'https://example.com/drop.jpg',
        wallpaperId: 'drop-1',
        wallpaperSource: WallpaperSource.prism,
      );
      signedInService.warmUp(
        url: 'https://img.prismwalls.com/place/2027-W01/wall.png',
        wallpaperId: 'placewall:2027-W01',
        wallpaperSource: WallpaperSource.prism,
      );
      signedInService.warmUp(
        url: 'https://images.pexels.com/photos/1.jpg',
        wallpaperId: '1',
        wallpaperSource: WallpaperSource.pexels,
      );
      signedInService.warmUp(
        url: 'https://wallhaven.cc/w/1',
        wallpaperId: 'wh1',
        wallpaperSource: WallpaperSource.wallhaven,
      );

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'stale-id'
        ..loggedIn = false;
      signedInService.warmUp(
        url: 'https://example.com/w.jpg',
        wallpaperId: 'w',
        wallpaperSource: WallpaperSource.prism,
      );
      await pumpEventQueue();

      expect(calls, 0);
    });

    test('limits warm-ups to once per 10 minutes and deduplicates in-flight requests', () async {
      DateTime clock = DateTime.utc(2026, 1, 1, 12);
      final List<Completer<int>> pending = <Completer<int>>[];
      final OriginalAccessService service = OriginalAccessService(
        owner: () => 'alice',
        now: () => clock,
        warmUpUri: () => expectedUri,
        sendWarmUp: (_) {
          final Completer<int> completer = Completer<int>();
          pending.add(completer);
          return completer.future;
        },
      );

      service.warmUp(url: 'https://example.com/1.jpg', wallpaperId: 'w1', wallpaperSource: WallpaperSource.prism);
      service.warmUp(url: 'https://example.com/2.jpg', wallpaperId: 'w2', wallpaperSource: WallpaperSource.prism);
      expect(pending, hasLength(1));

      pending.single.complete(204);
      await pumpEventQueue();

      clock = clock.add(const Duration(minutes: 9, seconds: 59));
      service.warmUp(url: 'https://example.com/3.jpg', wallpaperId: 'w3', wallpaperSource: WallpaperSource.prism);
      expect(pending, hasLength(1));

      clock = clock.add(const Duration(seconds: 1));
      service.warmUp(url: 'https://example.com/4.jpg', wallpaperId: 'w4', wallpaperSource: WallpaperSource.prism);
      expect(pending, hasLength(2));
      pending.last.complete(204);
      await pumpEventQueue();
    });

    test('allows retrying on the next wall after an error or non-2xx response', () async {
      int attempt = 0;
      final OriginalAccessService service = OriginalAccessService(
        owner: () => 'alice',
        warmUpUri: () => expectedUri,
        sendWarmUp: (_) async {
          attempt++;
          if (attempt == 1) throw Exception('offline');
          if (attempt == 2) return 503;
          return 204;
        },
      );

      service.warmUp(url: 'https://example.com/1.jpg', wallpaperId: 'w1', wallpaperSource: WallpaperSource.prism);
      await pumpEventQueue();
      service.warmUp(url: 'https://example.com/2.jpg', wallpaperId: 'w2', wallpaperSource: WallpaperSource.prism);
      await pumpEventQueue();
      service.warmUp(url: 'https://example.com/3.jpg', wallpaperId: 'w3', wallpaperSource: WallpaperSource.prism);
      await pumpEventQueue();
      service.warmUp(url: 'https://example.com/4.jpg', wallpaperId: 'w4', wallpaperSource: WallpaperSource.prism);
      await pumpEventQueue();

      expect(attempt, 3);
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
