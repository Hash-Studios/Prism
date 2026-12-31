import 'dart:io';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/features/category_feed/domain/entities/category_entity.dart';
import 'package:Prism/features/category_feed/domain/entities/category_feed_page.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/profile_user_fixture.dart';

class _MockCategoryFeedRepository extends Mock implements CategoryFeedRepository {}

class _MockWallOfTheDayRepository extends Mock implements WallOfTheDayRepository {}

class _SwitchingStore extends OfflineAssetStore {
  _SwitchingStore({required super.directory, required this.onLookup});

  final void Function() onLookup;

  @override
  Future<File?> lookup(String source) async {
    onLookup();
    return null;
  }

  @override
  Future<File?> lookupRetained(String source) async => null;
}

void main() {
  late _MockWallOfTheDayRepository wotdRepository;
  late FirstWallpaperService service;

  setUp(() {
    app_state.prismUser = profileUser();
    wotdRepository = _MockWallOfTheDayRepository();
    service = FirstWallpaperService(_MockCategoryFeedRepository(), wotdRepository);
  });
  tearDown(() => app_state.prismUser = profileUser(loggedIn: false));

  void stubWotd(Result<WallOfTheDayEntity?> result) =>
      when(() => wotdRepository.fetchToday()).thenAnswer((_) async => result);

  test('without interests the wall of the day is the recommendation', () async {
    stubWotd(
      Result.success(
        const WallOfTheDayEntity(
          wallId: 'w1',
          url: 'https://example.com/full.jpg',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          photographer: 'Ana',
        ),
      ),
    );

    final vm = await service.recommendForOnboarding(const <String>[]);

    expect(vm?.fullUrl, 'https://example.com/full.jpg');
    expect(vm?.thumbnailUrl, 'https://example.com/thumb.jpg');
  });

  test('protected WOTD is recommended using canonical identity and thumbnail', () async {
    stubWotd(
      Result.success(
        const WallOfTheDayEntity(
          wallId: 'protected',
          url: '',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          photographer: 'Ana',
        ),
      ),
    );
    final vm = await service.recommendForOnboarding(const <String>[]);
    expect(vm?.wallpaperId, 'protected');
    expect(vm?.wallpaperSource, WallpaperSource.prism);
    expect(vm?.fullUrl, isEmpty);
    expect(vm?.thumbnailUrl, 'https://example.com/thumb.jpg');
  });

  test('a missing Prism thumbnail never falls back to the original', () async {
    stubWotd(
      Result.success(
        const WallOfTheDayEntity(wallId: 'w1', url: 'https://example.com/full.jpg', thumbnailUrl: '', photographer: ''),
      ),
    );

    final vm = await service.recommendForOnboarding(const <String>[]);

    expect(vm?.thumbnailUrl, isEmpty);
  });

  test('no pick, an empty url or a failed fetch all mean no recommendation', () async {
    stubWotd(Result.success(null));
    expect(await service.recommendForOnboarding(const <String>[]), isNull);

    stubWotd(Result.success(const WallOfTheDayEntity(wallId: 'w1', url: '', thumbnailUrl: '', photographer: '')));
    expect(await service.recommendForOnboarding(const <String>[]), isNull);

    stubWotd(Result.error(const ServerFailure('offline')));
    expect(await service.recommendForOnboarding(const <String>[]), isNull);
  });

  group('only free walls', () {
    const category = CategoryEntity(
      name: 'Nature',
      source: WallpaperSource.prism,
      searchType: CategorySearchType.search,
      image: '',
      image2: '',
    );
    FeedItemEntity wall(
      String id, {
      int price = 0,
      bool streakExclusive = false,
      List<String> collections = const <String>[],
    }) => PrismFeedItem(
      id: id,
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: id,
          source: WallpaperSource.prism,
          fullUrl: '',
          thumbnailUrl: 'https://example.com/$id.jpg',
        ),
        collections: collections,
        creatorPrice: price,
        isStreakExclusive: streakExclusive,
      ),
    );

    test('a priced creator wall, streak-exclusive wall and premium collection wall are never suggested', () async {
      final feed = _MockCategoryFeedRepository();
      when(feed.getCategories).thenAnswer((_) async => Result.success(<CategoryEntity>[category]));
      when(() => feed.fetchCategoryFeed(category: category, refresh: false)).thenAnswer(
        (_) async => Result.success(
          CategoryFeedPage(
            items: <FeedItemEntity>[
              wall('priced', price: 50),
              wall('streak', streakExclusive: true),
              wall('premium', collections: <String>[app_state.premiumCollections.first]),
              wall('free'),
            ],
            hasMore: false,
          ),
        ),
      );
      final service = FirstWallpaperService(feed, wotdRepository);

      final picks = <String?>{
        for (int i = 0; i < 30; i++) (await service.recommendForOnboarding(<String>['Nature']))?.wallpaperId,
      };

      expect(picks, <String>{'free'});
    });

    test('a streak-exclusive Wall of the Day is not suggested', () async {
      stubWotd(
        Result.success(
          WallOfTheDayEntity(
            wallId: 'streak',
            url: '',
            thumbnailUrl: 'https://example.com/thumb.jpg',
            photographer: 'Ana',
            wallpaper: (wall('streak', streakExclusive: true) as PrismFeedItem).wallpaper,
          ),
        ),
      );

      expect(await service.recommendForOnboarding(const <String>[]), isNull);
    });

    test('a paid Wall of the Day is not suggested', () async {
      stubWotd(
        Result.success(
          WallOfTheDayEntity(
            wallId: 'priced',
            url: '',
            thumbnailUrl: 'https://example.com/thumb.jpg',
            photographer: 'Ana',
            wallpaper: (wall('priced', price: 50) as PrismFeedItem).wallpaper,
          ),
        ),
      );

      expect(await service.recommendForOnboarding(const <String>[]), isNull);
    });
  });

  test('the starter wallpaper is a local file that needs no server grant', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final starter = await service.starterWallpaper();

    expect(File(starter!.fullUrl).existsSync(), isTrue);
    expect(OriginalAccessService.requiresGrant(starter.fullUrl, starter.wallpaperId, starter.wallpaperSource), isFalse);
  });

  group('performAction', () {
    late List<WallpaperTarget> appliedTargets;
    late List<String> appliedUrls;
    late List<SaveMediaRequest> savedRequests;

    FirstWallpaperService build({
      required aw.WallpaperCapabilities capabilities,
      WallpaperSetResult? setResult,
      OperationResult? saveResult,
      bool capabilitiesThrow = false,
      bool setThrows = false,
      OriginalAccessService? originalAccess,
    }) => FirstWallpaperService(
      _MockCategoryFeedRepository(),
      wotdRepository,
      originalAccess: originalAccess,
      getCapabilities: () async => capabilitiesThrow ? throw StateError('no channel') : capabilities,
      setWallpaper: (url, target) async {
        appliedUrls.add(url);
        appliedTargets.add(target);
        if (setThrows) throw StateError('boom');
        return setResult ?? const WallpaperSetResult(WallpaperSetStatus.applied, WallpaperService.appliedMessage);
      },
      saveMedia: (request) async {
        savedRequests.add(request);
        return saveResult ?? OperationResult(success: true);
      },
    );

    setUp(() {
      appliedTargets = <WallpaperTarget>[];
      appliedUrls = <String>[];
      savedRequests = <SaveMediaRequest>[];
    });

    for (final platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
      test('guest local Pro cannot perform the first wallpaper action on $platform', () async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        app_state.prismUser = profileUser(loggedIn: false, premium: true);

        final result = await build(
          capabilities: const aw.WallpaperCapabilities(),
        ).performAction('/local.png', wallpaperSource: WallpaperSource.downloaded);

        expect(result.success, isFalse);
        expect(result.errorCode, 'sign_in_required');
        expect(appliedTargets, isEmpty);
        expect(savedRequests, isEmpty);
      });
    }

    tearDown(() => debugDefaultTargetPlatformOverride = null);

    const bothSupported = aw.WallpaperCapabilities(
      supportsStaticWallpaper: true,
      supportsHomeWallpaper: true,
      supportsLockWallpaper: true,
      supportsBothWallpapers: true,
    );

    test('denied Prism access never invokes native set or save', () async {
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        final result = await build(
          capabilities: bothSupported,
          originalAccess: OriginalAccessService(owner: () => 'user', call: (_) async => {'status': 'denied'}),
        ).performAction('', wallpaperId: 'protected', wallpaperSource: WallpaperSource.prism);
        expect(result.success, isFalse);
        expect(result.errorCode, FirstWallpaperService.originalUnavailable);
        expect(appliedTargets, isEmpty);
        expect(savedRequests, isEmpty);
      }
    });

    for (final (String name, Future<Map<String, dynamic>> Function() reply, bool notFree) in [
      ('a creator lock', () async => {'status': 'creator_locked', 'requiredCoins': 40, 'currentBalance': 0}, true),
      ('the premium price', () async => {'status': 'price_changed', 'requiredCoins': 25, 'currentBalance': 0}, true),
      (
        'a streak or Drop wall',
        () async => throw FirebaseFunctionsException(
          code: 'permission-denied',
          message: 'This original requires a separate entitlement.',
        ),
        true,
      ),
      (
        'the standard price, so no free save is left',
        () async => {'status': 'price_changed', 'requiredCoins': 10, 'currentBalance': 0},
        false,
      ),
      ('a lost connection', () async => throw const SocketException('offline'), false),
      (
        'a server error',
        () async => throw FirebaseFunctionsException(code: 'unavailable', message: 'Original delivery is unavailable.'),
        false,
      ),
      (
        'a refusal from a proxy',
        () async => throw FirebaseFunctionsException(code: 'permission-denied', message: 'Forbidden'),
        false,
      ),
    ]) {
      test('wallNotFree is $notFree after $name', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final result = await build(
          capabilities: bothSupported,
          originalAccess: OriginalAccessService(owner: () => 'user', call: (_) => reply()),
        ).performAction('', wallpaperId: 'protected', wallpaperSource: WallpaperSource.prism);

        expect(result.success, isFalse);
        expect(result.errorCode, FirstWallpaperService.originalUnavailable);
        expect(result.wallNotFree, notFree);
      });
    }

    test('account change during original access reports account_changed instead of original_unavailable', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      var currentOwner = 'user-1';
      app_state.prismUser = profileUser(id: currentOwner);
      final result = await build(
        capabilities: bothSupported,
        originalAccess: OriginalAccessService(
          owner: () => currentOwner,
          call: (_) async {
            currentOwner = 'user-2';
            app_state.prismUser = profileUser(id: currentOwner);
            return {
              'status': 'granted',
              'currentBalance': 100,
              'url': 'https://signed.example/original.jpg',
              'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
            };
          },
        ),
      ).performAction('', wallpaperId: 'protected', wallpaperSource: WallpaperSource.prism);

      expect(result.success, isFalse);
      expect(result.errorCode, 'account_changed');
      expect(appliedTargets, isEmpty);
      expect(savedRequests, isEmpty);
    });

    test('granted canonical original, not the public URL, reaches the native operation', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final result =
          await build(
            capabilities: bothSupported,
            originalAccess: OriginalAccessService(
              owner: () => 'user',
              call: (request) async {
                expect(request['assetId'], 'protected');
                expect(request['action'], 'set');
                return {
                  'status': 'granted',
                  'currentBalance': 100,
                  'url': 'https://signed.example/original.jpg',
                  'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
                };
              },
            ),
          ).performAction(
            'https://public.example/full.jpg',
            wallpaperId: 'protected',
            wallpaperSource: WallpaperSource.prism,
          );
      expect(result.success, isTrue);
      expect(appliedUrls, ['https://signed.example/original.jpg']);
      expect(appliedTargets, <WallpaperTarget>[WallpaperTarget.both]);
      expect(savedRequests, isEmpty);
    });

    test('unknown remote access never invokes native operations', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final result = await build(capabilities: bothSupported).performAction('https://example.com/full.jpg');
      expect(result.success, isFalse);
      expect(appliedTargets, isEmpty);
      expect(savedRequests, isEmpty);
    });

    test('Android sets the home and lock screens when the device supports both', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final result = await build(capabilities: bothSupported).performAction('/tmp/full.jpg');

      expect(result.success, isTrue);
      expect(result.target, WallpaperTarget.both);
      expect(appliedTargets, <WallpaperTarget>[WallpaperTarget.both]);
    });

    test('Android falls back to the home screen when both is not supported', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const homeOnly = aw.WallpaperCapabilities(supportsStaticWallpaper: true, supportsHomeWallpaper: true);

      final result = await build(capabilities: homeOnly).performAction('/tmp/full.jpg');

      expect(result.success, isTrue);
      expect(result.target, WallpaperTarget.home);
      expect(appliedTargets, <WallpaperTarget>[WallpaperTarget.home]);
    });

    test('Android reports unsupported without applying when no screen can be set', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const none = aw.WallpaperCapabilities(supportsStaticWallpaper: true);

      final result = await build(capabilities: none).performAction('/tmp/full.jpg');

      expect(result.success, isFalse);
      expect(result.errorCode, 'unsupported');
      expect(appliedTargets, isEmpty);
    });

    test('Android still tries both when the capability check fails', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final result = await build(capabilities: bothSupported, capabilitiesThrow: true).performAction('/tmp/full.jpg');

      expect(result.success, isTrue);
      expect(appliedTargets, <WallpaperTarget>[WallpaperTarget.both]);
    });

    test('Android passes the plugin error code through on failure', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final result = await build(
        capabilities: bothSupported,
        setResult: const WallpaperSetResult(WallpaperSetStatus.failed, 'x', errorCode: 'image-too-large'),
      ).performAction('/tmp/full.jpg');

      expect(result.success, isFalse);
      expect(result.errorCode, 'image-too-large');
    });

    test('a thrown error becomes a failure instead of an exception', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final result = await build(capabilities: bothSupported, setThrows: true).performAction('/tmp/full.jpg');

      expect(result.success, isFalse);
      expect(result.errorCode, 'exception');
    });

    test('iOS saves the wallpaper to Photos', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      final result = await build(capabilities: bothSupported).performAction('/tmp/full.jpg');

      expect(result.success, isTrue);
      expect(result.target, isNull);
      expect(savedRequests.single.link, '/tmp/full.jpg');
      expect(savedRequests.single.isLocalFile, isTrue);
      expect(savedRequests.single.kind, SaveMediaKind.wallpaper);
      expect(appliedTargets, isEmpty);
    });

    test('iOS keeps the Photos permission error code', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      final result = await build(
        capabilities: bothSupported,
        saveResult: OperationResult(success: false, errorCode: 'PHOTO_PERMISSION_DENIED'),
      ).performAction('/tmp/full.jpg');

      expect(result.success, isFalse);
      expect(result.errorCode, 'PHOTO_PERMISSION_DENIED');
    });

    test('iOS reuses cached OfflineAssetStore file with isLocalFile true instead of re-downloading URL', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory tempDir = await Directory.systemTemp.createTemp('prism-first-wall-cache-');
      final File sourceImage = File('${tempDir.path}/cached.jpg')..writeAsBytesSync(<int>[0xff, 0xd8, 0xff, 0xe0]);
      OfflineAssetStore.testOverride = OfflineAssetStore(directory: Directory('${tempDir.path}/store'));
      addTearDown(() async {
        OfflineAssetStore.testOverride = null;
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      const String remoteUrl = 'https://signed.example/original.jpg';
      final File retained = await OfflineAssetStore.instance.retain(remoteUrl, file: sourceImage);

      final result = await build(
        capabilities: bothSupported,
        originalAccess: OriginalAccessService(
          owner: () => 'user',
          call: (_) async => <String, dynamic>{
            'status': 'granted',
            'currentBalance': 100,
            'url': remoteUrl,
            'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
          },
        ),
      ).performAction('', wallpaperId: 'wall-cached', wallpaperSource: WallpaperSource.prism);

      expect(result.success, isTrue);
      expect(savedRequests.single.link, retained.path);
      expect(savedRequests.single.isLocalFile, isTrue);
    });

    test('iOS does not save when the account changes during the cache lookup', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final Directory tempDir = await Directory.systemTemp.createTemp('prism-first-wall-switch-');
      OfflineAssetStore.testOverride = _SwitchingStore(
        directory: Directory('${tempDir.path}/store'),
        onLookup: () => app_state.prismUser = profileUser(id: 'user-2'),
      );
      addTearDown(() async {
        OfflineAssetStore.testOverride = null;
        await tempDir.delete(recursive: true);
      });

      final result = await build(
        capabilities: bothSupported,
        originalAccess: OriginalAccessService(
          owner: () => 'user',
          call: (_) async => <String, dynamic>{
            'status': 'granted',
            'currentBalance': 100,
            'url': 'https://signed.example/original.jpg',
            'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
          },
        ),
      ).performAction('', wallpaperId: 'wall', wallpaperSource: WallpaperSource.prism);

      expect(result.errorCode, 'account_changed');
      expect(savedRequests, isEmpty);
    });
  });
}
