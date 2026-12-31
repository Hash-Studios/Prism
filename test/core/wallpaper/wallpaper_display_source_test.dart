import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

const String _previewUrl =
    'https://us-central1-prism-test.cloudfunctions.net/wallpaperPreview?id=p1&thumb=https%3A%2F%2Fimg%2Fthumb.jpg&fmt=webp&w=2560';

FeedItemEntity _prism({
  String id = 'p1',
  String fullUrl = 'https://img/full.jpg',
  String thumbnailUrl = 'https://img/thumb.jpg',
  List<String>? collections,
  bool isStreakExclusive = false,
  int? width,
  int? height,
}) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: fullUrl,
      thumbnailUrl: thumbnailUrl,
      width: width,
      height: height,
    ),
    collections: collections,
    isStreakExclusive: isStreakExclusive,
  ),
);

class _MockDownloadedWallIndex extends Mock implements DownloadedWallIndex {}

class _OfflineAssetStoreWithKnownOriginal extends OfflineAssetStore {
  _OfflineAssetStoreWithKnownOriginal() : super(directory: Directory.systemTemp);

  @override
  Future<File?> lookup(String source) async =>
      source == '/tmp/guest-original.jpg' || source == '/tmp/owner-original.jpg' ? File(source) : null;

  @override
  Future<File> resolve(String source, {bool allowNetwork = true}) async =>
      throw OfflineAssetUnavailableException(source);
}

class _SwitchingOfflineAssetStore extends OfflineAssetStore {
  _SwitchingOfflineAssetStore(this.onLookup) : super(directory: Directory.systemTemp);

  final void Function(String source) onLookup;

  @override
  Future<File?> lookup(String source) async {
    onLookup(source);
    return File(source);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    LowDataMode.enabled.value = false;
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    OfflineAssetStore.testOverride = null;
  });

  test('locked Prism wall shows the server preview, never the original', () {
    final display = WallpaperDisplaySource.of(_prism(), projectId: 'prism-test');
    expect(display.full, _previewUrl);
    expect(display.full, isNot(contains('full.jpg')));
    expect(display.thumbnail, 'https://img/thumb.jpg');
  });

  test('a Place wall shows its own public render, never the preview endpoint', () {
    final display = WallpaperDisplaySource.of(
      _prism(
        id: 'placewall:2027-W01',
        fullUrl: 'https://r2.example/place/2027-W01.png',
        thumbnailUrl: 'https://r2.example/place/2027-W01.png',
      ),
      projectId: 'prism-test',
    );
    expect(display.full, 'https://r2.example/place/2027-W01.png');
    expect(display.full, isNot(contains('wallpaperPreview')));
  });

  test('unlocked Prism wall still gets the preview URL from the picker', () {
    final display = WallpaperDisplaySource.of(_prism(collections: <String>['Nature']), projectId: 'prism-test');
    expect(display.full, _previewUrl);
    expect(display.full, isNot('https://img/full.jpg'));
  });

  test('premium Prism wall gets the preview URL, not the original', () {
    final display = WallpaperDisplaySource.of(_prism(collections: <String>['premium']), projectId: 'prism-test');
    expect(display.full, _previewUrl);
    expect(display.full, isNot('https://img/full.jpg'));
  });

  test('streak-exclusive Prism wall is withheld: no full image, thumbnail is the best link', () {
    final display = WallpaperDisplaySource.of(_prism(isStreakExclusive: true), projectId: 'prism-test');
    expect(display.full, '');
    expect(display.bestLink, 'https://img/thumb.jpg');
  });

  test('drop wall withheld: no full image', () {
    final display = WallpaperDisplaySource.forWall(
      id: 'd1',
      source: WallpaperSource.prism,
      thumbnail: 'https://img/d.jpg',
      withheld: true,
      projectId: 'prism-test',
    );
    expect(display.full, '');
  });

  test('Prism wall without a project id gets no preview and falls back to the thumbnail', () {
    final display = WallpaperDisplaySource.of(_prism(), projectId: '');
    expect(display.full, '');
    expect(display.bestLink, display.thumbnail);
    expect(display.bestLink, 'https://img/thumb.jpg');
  });

  test('Prism wall without Firebase initialization gets no preview URL', () {
    final display = WallpaperDisplaySource.of(_prism());

    expect(display.full, '');
    expect(display.bestLink, display.thumbnail);
  });

  test('Wallhaven wall keeps its public original', () {
    const entity = FeedItemEntity.wallhaven(
      id: 'w1',
      wallpaper: WallhavenWallpaper(
        core: WallpaperCore(
          id: 'w1',
          source: WallpaperSource.wallhaven,
          fullUrl: 'https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg',
          thumbnailUrl: 'https://th.wallhaven.cc/small/ab/ab1234.jpg',
        ),
      ),
    );
    final display = WallpaperDisplaySource.of(entity, projectId: 'prism-test');
    expect(display.full, 'https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg');
  });

  test('Pexels wall keeps its full-resolution public original for full-screen display', () {
    const String rawOriginal = 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg';
    const entity = FeedItemEntity.pexels(
      id: 'x1',
      wallpaper: PexelsWallpaper(
        core: WallpaperCore(
          id: 'x1',
          source: WallpaperSource.pexels,
          fullUrl: rawOriginal,
          thumbnailUrl: 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg?w=400',
        ),
        src: PexelsSrc(
          original: rawOriginal,
          large2x: 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg?auto=compress&cs=tinysrgb&dpr=2&h=650&w=940',
        ),
      ),
    );
    final display = WallpaperDisplaySource.of(entity, projectId: 'prism-test');
    expect(display.full, rawOriginal);
  });

  test('pexelsTilePreviewUrl sizes Imgix tiles to a crisp width', () {
    final Uri tile = Uri.parse(pexelsTilePreviewUrl('https://images.pexels.com/photos/1/pexels-photo-1.jpeg'));
    expect(tile.host, 'images.pexels.com');
    expect(tile.queryParameters['w'], '$pexelsTilePreviewWidth');
    expect(tile.queryParameters['fm'], 'webp');
  });

  test('pexelsTilePreviewUrl preserves already-sized Pexels URLs and falls back to large2x on non-Imgix hosts', () {
    const String alreadySized = 'https://images.pexels.com/photos/2/pexels-photo-2.jpeg?auto=compress&w=1200';
    expect(pexelsTilePreviewUrl(alreadySized), alreadySized);
    expect(
      pexelsTilePreviewUrl('https://cdn.other.test/photo.jpg', large2x: 'https://cdn.other.test/photo-large2x.jpg'),
      'https://cdn.other.test/photo-large2x.jpg',
    );
    expect(pexelsTilePreviewUrl('https://cdn.other.test/photo.jpg'), 'https://cdn.other.test/photo.jpg');
  });

  test('isPrismWallpaperPreviewUrl identifies server preview URLs and rejects other URLs', () {
    expect(isPrismWallpaperPreviewUrl(_previewUrl), isTrue);
    expect(isPrismWallpaperPreviewUrl('https://img.prismwalls.com/thumbs/a.jpg'), isFalse);
    expect(isPrismWallpaperPreviewUrl('https://images.pexels.com/photos/1/pexels-photo-1.jpeg'), isFalse);
    expect(isPrismWallpaperPreviewUrl('/tmp/local.jpg'), isFalse);
  });

  group('pexelsBannerUrl and WallpaperDisplaySource.forBanner', () {
    test('rewrites raw Pexels originals to 1170px WebP Imgix banner URLs', () {
      final Uri uri = Uri.parse(pexelsBannerUrl('https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg'));

      expect(uri.host, 'images.pexels.com');
      expect(uri.queryParameters['auto'], 'compress');
      expect(uri.queryParameters['cs'], 'tinysrgb');
      expect(uri.queryParameters['fm'], 'webp');
      expect(uri.queryParameters['w'], '$pexelsBannerWidth');
    });

    test('caps large2x (dpr=2, w=940) to 1170px WebP and never upscales smaller widths', () {
      final Uri large2x = Uri.parse(
        pexelsBannerUrl(
          'https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?auto=compress&cs=tinysrgb&dpr=2&h=650&w=940',
        ),
      );
      expect(large2x.queryParameters['w'], '$pexelsBannerWidth');
      expect(large2x.queryParameters['fm'], 'webp');
      expect(large2x.queryParameters.containsKey('h'), isFalse);
      expect(large2x.queryParameters.containsKey('dpr'), isFalse);

      final Uri small = Uri.parse(
        pexelsBannerUrl('https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?w=400'),
      );
      expect(small.queryParameters['w'], '400');
      expect(small.queryParameters['fm'], 'webp');
    });

    test('scales h with w on fit=crop URLs so the crop aspect never changes', () {
      final Uri portrait = Uri.parse(
        pexelsBannerUrl(
          'https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?auto=compress&cs=tinysrgb&fit=crop&h=1200&w=800',
        ),
      );
      expect(portrait.queryParameters['w'], '800');
      expect(portrait.queryParameters['h'], '1200');
      expect(portrait.queryParameters['fit'], 'crop');

      final Uri retina = Uri.parse(
        pexelsBannerUrl('https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?fit=crop&dpr=2&h=1200&w=800'),
      );
      expect(retina.queryParameters['w'], '$pexelsBannerWidth');
      expect(retina.queryParameters['h'], '${(1200 * pexelsBannerWidth / 800).round()}');
      expect(retina.queryParameters.containsKey('dpr'), isFalse);
      final double aspect = int.parse(retina.queryParameters['h']!) / int.parse(retina.queryParameters['w']!);
      expect(aspect, closeTo(1200 / 800, 0.01));

      const String noWidth = 'https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?fit=crop&h=350';
      expect(pexelsBannerUrl(noWidth), noWidth);
    });

    test('leaves non-Pexels and malformed URLs unchanged', () {
      const String wallhaven = 'https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg';
      const String malformed = 'https://images.pexels.com/photos/1/a.jpeg?w=%FF';

      expect(pexelsBannerUrl(wallhaven), wallhaven);
      expect(pexelsBannerUrl(malformed), malformed);
      expect(pexelsBannerUrl(''), '');
    });

    test('forBanner right-sizes Pexels and Prism previews while leaving Detail and Wallhaven untouched', () {
      const FeedItemEntity pexels = FeedItemEntity.pexels(
        id: 'x1',
        wallpaper: PexelsWallpaper(
          core: WallpaperCore(
            id: 'x1',
            source: WallpaperSource.pexels,
            fullUrl: 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg',
            thumbnailUrl: 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg?w=400',
          ),
        ),
      );
      final WallpaperDisplaySource detail = WallpaperDisplaySource.of(pexels, projectId: 'prism-test');
      final WallpaperDisplaySource banner = detail.forBanner();

      expect(detail.full, 'https://images.pexels.com/photos/1/pexels-photo-1.jpeg');
      final Uri bannerUri = Uri.parse(banner.full);
      expect(bannerUri.queryParameters['w'], '$pexelsBannerWidth');
      expect(bannerUri.queryParameters['fm'], 'webp');
      expect(banner.thumbnail, detail.thumbnail);

      final WallpaperDisplaySource prismDisplay = WallpaperDisplaySource.of(_prism(), projectId: 'prism-test');
      final Uri prismBannerUri = Uri.parse(prismDisplay.forBanner().full);
      expect(prismBannerUri.queryParameters['fmt'], 'webp');
      expect(prismBannerUri.queryParameters['w'], '1170');

      LowDataMode.enabled.value = true;
      final Uri prismLowDataBannerUri = Uri.parse(prismDisplay.forBanner().full);
      expect(prismLowDataBannerUri.queryParameters['fmt'], 'webp');
      expect(prismLowDataBannerUri.queryParameters['w'], '600');
      LowDataMode.enabled.value = false;

      const FeedItemEntity wallhaven = FeedItemEntity.wallhaven(
        id: 'w1',
        wallpaper: WallhavenWallpaper(
          core: WallpaperCore(
            id: 'w1',
            source: WallpaperSource.wallhaven,
            fullUrl: 'https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg',
            thumbnailUrl: 'https://th.wallhaven.cc/small/ab/ab1234.jpg',
          ),
        ),
      );
      final WallpaperDisplaySource wallhavenDisplay = WallpaperDisplaySource.of(wallhaven, projectId: 'prism-test');
      expect(wallhavenDisplay.forBanner(), wallhavenDisplay);
    });
  });

  group('prismWallpaperPreviewUrl WebP and width presets', () {
    test('snaps requested widths to server presets [600, 1170, 1440, 2560]', () {
      expect(snapPrismPreviewWidth(300), 600);
      expect(snapPrismPreviewWidth(600), 600);
      expect(snapPrismPreviewWidth(1080), 1170);
      expect(snapPrismPreviewWidth(1170), 1170);
      expect(snapPrismPreviewWidth(1290), 1440);
      expect(snapPrismPreviewWidth(1440), 1440);
      expect(snapPrismPreviewWidth(1640), 2560);
      expect(snapPrismPreviewWidth(4000), 2560);
    });

    test('requests fmt=webp and snapped width for explicit surfaces and LowDataMode', () {
      final Uri compact = Uri.parse(
        prismWallpaperPreviewUrl(id: 'p1', thumbnail: 'https://img/t.jpg', projectId: 'prism-test', width: 540),
      );
      expect(compact.queryParameters['fmt'], 'webp');
      expect(compact.queryParameters['w'], '600');

      final Uri standardPhone = Uri.parse(
        prismWallpaperPreviewUrl(id: 'p1', thumbnail: 'https://img/t.jpg', projectId: 'prism-test', width: 1080),
      );
      expect(standardPhone.queryParameters['fmt'], 'webp');
      expect(standardPhone.queryParameters['w'], '1170');

      final Uri widePhone = Uri.parse(
        prismWallpaperPreviewUrl(id: 'p1', thumbnail: 'https://img/t.jpg', projectId: 'prism-test', width: 1290),
      );
      expect(widePhone.queryParameters['fmt'], 'webp');
      expect(widePhone.queryParameters['w'], '1440');

      final Uri tablet = Uri.parse(
        prismWallpaperPreviewUrl(id: 'p1', thumbnail: 'https://img/t.jpg', projectId: 'prism-test', width: 2048),
      );
      expect(tablet.queryParameters['fmt'], 'webp');
      expect(tablet.queryParameters['w'], '2560');

      LowDataMode.enabled.value = true;
      final Uri lowData = Uri.parse(
        prismWallpaperPreviewUrl(id: 'p1', thumbnail: 'https://img/t.jpg', projectId: 'prism-test', width: 2560),
      );
      expect(lowData.queryParameters['fmt'], 'webp');
      expect(lowData.queryParameters['w'], '600');
    });

    test('lowDataWallpaperPreviewUrl caps Prism and Pexels to 600px WebP and returns empty for Wallhaven', () {
      final Uri prismLow = Uri.parse(lowDataWallpaperPreviewUrl(_previewUrl));
      expect(prismLow.queryParameters['fmt'], 'webp');
      expect(prismLow.queryParameters['w'], '600');

      final Uri pexelsLow = Uri.parse(
        lowDataWallpaperPreviewUrl('https://images.pexels.com/photos/1/pexels-photo-1.jpeg'),
      );
      expect(pexelsLow.queryParameters['fm'], 'webp');
      expect(pexelsLow.queryParameters['w'], '600');

      expect(lowDataWallpaperPreviewUrl('https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg'), '');
    });
  });

  test('bundled starter uses the exact local path returned by the trusted catalog', () async {
    final starters = await BundledWallpapers.load();
    final String trustedPath = starters.singleWhere((item) => item.id == 'starter-prism').fullUrl;
    final display = WallpaperDisplaySource.of(
      _prism(id: 'starter-prism', fullUrl: '/data/starter.jpg', thumbnailUrl: '/data/starter.jpg'),
      projectId: 'prism-test',
    );
    expect(display.full, trustedPath);
    expect(display.full, isNot('/data/starter.jpg'));
  });

  test('feed-supplied local paths are ignored even for a starter identity', () {
    final display = WallpaperDisplaySource.of(
      _prism(id: 'starter-prism', fullUrl: '/etc/passwd', thumbnailUrl: '/etc/passwd'),
      projectId: 'prism-test',
    );

    expect(display.full, endsWith('/prism-bundled-wallpapers/starter-prism.jpg'));
    expect(display.full, isNot('/etc/passwd'));
    expect(display.thumbnail, '');
  });

  test('a non-starter feed field never opens a local file', () {
    final display = WallpaperDisplaySource.forWall(
      id: 'w2',
      source: WallpaperSource.wallhaven,
      thumbnail: 'https://th.wallhaven.cc/small/ab/ab1234.jpg',
      fullUrl: '/etc/passwd',
      projectId: 'prism-test',
    );
    expect(display.full, '');
  });

  test('a guest cannot use an original from the downloaded-wall index offline', () async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final index = _MockDownloadedWallIndex();
    when(
      () => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism),
    ).thenAnswer((_) async => File('/tmp/guest-original.jpg'));
    when(
      () => index.localFileFor(
        link: any(named: 'link'),
        id: any(named: 'id'),
        source: WallpaperSource.prism,
      ),
    ).thenAnswer((_) async => null);
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _OfflineAssetStoreWithKnownOriginal();

    final File? offline = await wallpaperOfflineCopy(
      const WallpaperDisplaySource(
        thumbnail: 'https://img/thumb.jpg',
        full: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );

    expect(offline, isNull);
    verifyNever(() => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism));
  });

  test('a signed-in owner may use its original from the downloaded-wall index offline', () async {
    final owner = app_constants.createGuestPrismUser()
      ..id = 'owner-1'
      ..loggedIn = true;
    app_state.prismUser = owner;
    final index = _MockDownloadedWallIndex();
    when(
      () => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism),
    ).thenAnswer((_) async => File('/tmp/owner-original.jpg'));
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _OfflineAssetStoreWithKnownOriginal();

    final File? offline = await wallpaperOfflineCopy(
      const WallpaperDisplaySource(
        thumbnail: 'https://img/thumb.jpg',
        full: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );

    expect(offline?.path, '/tmp/owner-original.jpg');
    verify(() => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism)).called(1);
  });

  test('Prism offline fallback never asks the index for a preview-linked original', () async {
    final owner = app_constants.createGuestPrismUser()
      ..id = 'owner-1'
      ..loggedIn = true;
    app_state.prismUser = owner;
    final index = _MockDownloadedWallIndex();
    when(() => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism)).thenAnswer((_) async => null);
    when(
      () => index.localFileFor(
        link: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    ).thenAnswer((_) async => File('/tmp/owner-original.jpg'));
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _OfflineAssetStoreWithKnownOriginal();

    final File? offline = await wallpaperOfflineCopy(
      const WallpaperDisplaySource(
        thumbnail: 'https://img/thumb.jpg',
        full: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );

    expect(offline, isNull);
    verifyNever(
      () => index.localFileFor(
        link: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );
  });

  test('a withheld Prism wall cannot use a previously downloaded original', () async {
    final owner = app_constants.createGuestPrismUser()
      ..id = 'owner-1'
      ..loggedIn = true;
    app_state.prismUser = owner;
    final index = _MockDownloadedWallIndex();
    when(
      () => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism),
    ).thenAnswer((_) async => File('/tmp/owner-original.jpg'));
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _OfflineAssetStoreWithKnownOriginal();

    final File? offline = await wallpaperOfflineCopy(
      WallpaperDisplaySource.forWall(
        id: 'p1',
        source: WallpaperSource.prism,
        thumbnail: 'https://img/thumb.jpg',
        fullUrl: 'https://img/original.jpg',
        withheld: true,
        projectId: 'prism-test',
      ),
    );

    expect(offline, isNull);
    verifyNever(() => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism));
  });

  test('a downloaded original is discarded if the signed-in owner changes during verification', () async {
    final owner = app_constants.createGuestPrismUser()
      ..id = 'owner-1'
      ..loggedIn = true;
    app_state.prismUser = owner;
    final index = _MockDownloadedWallIndex();
    when(
      () => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism),
    ).thenAnswer((_) async => File('/tmp/owner-original.jpg'));
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _SwitchingOfflineAssetStore((_) {
      app_state.prismUser = app_constants.createGuestPrismUser();
    });

    final File? offline = await wallpaperOfflineCopy(
      const WallpaperDisplaySource(
        thumbnail: 'https://img/thumb.jpg',
        full: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );

    expect(offline, isNull);
  });

  test('a downloaded original is discarded if the signed-in owner changes while the index resolves', () async {
    final owner = app_constants.createGuestPrismUser()
      ..id = 'owner-1'
      ..loggedIn = true;
    app_state.prismUser = owner;
    final index = _MockDownloadedWallIndex();
    when(() => index.localFileForIdentity(id: 'p1', source: WallpaperSource.prism)).thenAnswer((_) async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      return File('/tmp/owner-original.jpg');
    });
    getIt.registerSingleton<DownloadedWallIndex>(index);
    OfflineAssetStore.testOverride = _OfflineAssetStoreWithKnownOriginal();

    final File? offline = await wallpaperOfflineCopy(
      const WallpaperDisplaySource(
        thumbnail: 'https://img/thumb.jpg',
        full: 'https://preview.test/wallpaperPreview?id=p1',
        id: 'p1',
        source: WallpaperSource.prism,
      ),
    );

    expect(offline, isNull);
  });

  test('Prism wall with no thumbnail has no preview and no best link', () {
    final display = WallpaperDisplaySource.of(_prism(thumbnailUrl: ''), projectId: 'prism-test');
    expect(display.thumbnail, '');
    expect(display.full, '');
    expect(display.bestLink, '');
  });

  test('Prism wall with its original repeated as thumbnail does not expose either URL', () {
    const String original = 'https://img/original.jpg';
    final display = WallpaperDisplaySource.of(
      _prism(fullUrl: original, thumbnailUrl: original),
      projectId: 'prism-test',
    );

    expect(display.thumbnail, '');
    expect(display.full, '');
    expect(display.bestLink, '');
  });

  test('a Prism preview URL is not built from a local thumbnail path', () {
    final display = WallpaperDisplaySource.forWall(
      id: 'p1',
      source: WallpaperSource.prism,
      thumbnail: '/etc/passwd',
      fullUrl: 'https://img/original.jpg',
      projectId: 'prism-test',
    );

    expect(display.thumbnail, '');
    expect(display.full, '');
  });

  test('pixel size comes from the wall width and height', () {
    final display = WallpaperDisplaySource.of(_prism(width: 1440, height: 3200), projectId: 'prism-test');
    expect(display.pixelSize, const Size(1440, 3200));
  });

  group('sizedWallpaperImage', () {
    const ImageProvider image = AssetImage('assets/wall.jpg');
    ResizeImage sized(Size box, Size? wall) => sizedWallpaperImage(image, box, 3, wall) as ResizeImage;

    test('an unknown size decodes the wall whole, within 4096 on each side', () {
      final ResizeImage resized = sized(const Size(390, 844), null);
      expect((resized.width, resized.height, resized.policy), (4096, 4096, ResizeImagePolicy.fit));
      expect(resized.imageProvider, image);
    });

    test('a portrait wall in a portrait box follows the box width', () {
      final ResizeImage resized = sized(const Size(390, 844), const Size(1440, 3200));
      expect((resized.width, resized.height, resized.policy), (1170, 2600, ResizeImagePolicy.fit));
    });

    test('a landscape 4K wall in a portrait box follows the box height and is never enlarged', () {
      final ResizeImage resized = sized(const Size(390, 844), const Size(3840, 2160));
      expect((resized.width, resized.height, resized.policy), (3840, 2160, ResizeImagePolicy.fit));
    });

    test('an 8K wall is capped at 4096 on its long side', () {
      final ResizeImage resized = sized(const Size(2000, 1000), const Size(7680, 4320));
      expect((resized.width, resized.height, resized.policy), (4096, 2304, ResizeImagePolicy.fit));
    });

    test('an extreme aspect ratio keeps both decoded sides within the cap', () {
      final ResizeImage resized = sized(const Size(390, 844), const Size(1, 100000));
      expect((resized.width, resized.height, resized.policy), (1, 4096, ResizeImagePolicy.fit));
    });

    test('a non-finite source size falls back to the bounded decode', () {
      final ResizeImage resized = sized(const Size(390, 844), const Size(double.infinity, 3200));
      expect((resized.width, resized.height, resized.policy), (4096, 4096, ResizeImagePolicy.fit));
    });
  });
}
