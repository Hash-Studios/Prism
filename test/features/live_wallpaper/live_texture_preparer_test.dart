import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/features/live_wallpaper/data/live_texture_preparer.dart';
import 'package:Prism/features/live_wallpaper/domain/entities/live_apply_outcome.dart';
import 'package:file/local.dart' as local;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_jpeg_compressor.dart';
import '../../support/offline_asset_fixture.dart';

class _MockImageCacheManager extends Mock implements BaseCacheManager {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('downloads the wallpaper through the full-size image cache', () async {
    final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
    fixture.install();
    addTearDown(fixture.dispose);

    await expectLater(
      const LiveTexturePreparer().prepare('https://example.com/a.jpg', 0.45),
      throwsA(
        isA<LiveTextureException>().having((error) => error.failure, 'failure', LiveApplyFailure.textureDownloadFailed),
      ),
    );
    verify(() => fixture.cacheManager.getSingleFile('https://example.com/a.jpg')).called(1);
  });

  test('reports an undecodable photo as a preparation failure', () async {
    final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
    fixture.install(immediateResolver: true);
    addTearDown(fixture.dispose);
    final File source = await fixture.createImage('broken.png');
    await source.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3]));
    fixture.mapSource('https://example.com/broken.png', source);

    await expectLater(
      const LiveTexturePreparer().prepare('https://example.com/broken.png', 0.5),
      throwsA(
        isA<LiveTextureException>().having(
          (error) => error.failure,
          'failure',
          LiveApplyFailure.texturePreparationFailed,
        ),
      ),
    );
  });

  test('reports an undecodable depth map as a preparation failure', () async {
    final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
    fixture.install(immediateResolver: true);
    addTearDown(fixture.dispose);
    final File photo = await fixture.createImage('photo.png');
    await photo.writeAsBytes(await _splitPng(width: 8, height: 4, whiteWidth: 4));
    fixture.mapSource('https://example.com/photo.png', photo);
    final File depth = await fixture.createImage('broken-depth.png');
    await depth.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3]));
    when(
      () => fixture.cacheManager.getSingleFile('https://example.com/broken-depth.png'),
    ).thenAnswer((_) async => const local.LocalFileSystem().file(depth.path));
    FakeJpegCompressor.install();

    await expectLater(
      const LiveTexturePreparer().prepareWithDepth(
        'https://example.com/photo.png',
        'https://example.com/broken-depth.png',
        0.5,
      ),
      throwsA(
        isA<LiveTextureException>().having(
          (error) => error.failure,
          'failure',
          LiveApplyFailure.texturePreparationFailed,
        ),
      ),
    );
  });

  testWidgets('decodes and crops a small image before writing compressed bytes', (tester) async {
    await tester.runAsync(() async {
      final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
      fixture.install(immediateResolver: true);
      addTearDown(fixture.dispose);
      final FakeJpegCompressor compressor = FakeJpegCompressor.install();
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawPaint(ui.Paint());
      final picture = recorder.endRecording();
      final image = await picture.toImage(8, 4);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      picture.dispose();
      final File source = await fixture.createImage('source.png');
      await source.writeAsBytes(data.buffer.asUint8List());
      fixture.mapSource('https://example.com/a.png', source);
      final String path = await const LiveTexturePreparer().prepare('https://example.com/a.png', 0.5);

      expect(path, '${fixture.directory.path}/live_wallpaper_texture.jpg');
      expect(await File(path).readAsBytes(), FakeJpegCompressor.jpeg);
      final call = compressor.calls.single;
      expect((call.minWidth, call.minHeight, call.quality), (2, 4, 90));
      final ui.Image cropped = await _decode(call.bitmap);
      expect((cropped.width, cropped.height), (2, 4));
      cropped.dispose();
    });
  });

  testWidgets('crops the decoded image with its actual rounded Y scale', (tester) async {
    await tester.runAsync(() async {
      const int sourceWidth = 1201;
      const int sourceHeight = 5000;
      const double aspect = 0.5;
      final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
      fixture.install(immediateResolver: true);
      addTearDown(fixture.dispose);
      final File source = await fixture.createImage('odd-dimensions.png');
      await source.writeAsBytes(await _horizontalEdgePng(width: sourceWidth, height: sourceHeight, edgeY: 1299.5));
      fixture.mapSource('https://example.com/odd-dimensions.png', source);

      final FakeJpegCompressor compressor = FakeJpegCompressor.install();

      await const LiveTexturePreparer().prepare('https://example.com/odd-dimensions.png', aspect);

      final ui.Image actual = await _decode(compressor.calls.single.bitmap);
      expect((actual.width, actual.height), (1200, 2400));
      final ByteData actualPixel = (await actual.toByteData())!;
      expect(actualPixel.getUint8(600 * 4), 127);
      actual.dispose();
    });
  });

  testWidgets('the photo and its depth map keep the same crop and depth uses PrismImageCache', (tester) async {
    await tester.runAsync(() async {
      final OfflineAssetFixture fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
      fixture.install(immediateResolver: true);
      addTearDown(fixture.dispose);
      final _MockImageCacheManager thumbCache = _MockImageCacheManager();
      final _MockImageCacheManager fullCache = _MockImageCacheManager();
      PrismImageCache.testOverride = thumbCache;
      PrismFullImageCache.testOverride = fullCache;

      final File photo = await fixture.createImage('photo.png');
      await photo.writeAsBytes(await _splitPng(width: 300, height: 200, whiteWidth: 120));
      fixture.mapSource('https://example.com/photo.png', photo);
      final File depth = await fixture.createImage('depth.png');
      await depth.writeAsBytes(await _splitPng(width: 150, height: 100, whiteWidth: 60));
      when(() => thumbCache.getFileFromCache('https://example.com/depth.png')).thenAnswer((_) async => null);
      when(
        () => thumbCache.getSingleFile('https://example.com/depth.png'),
      ).thenAnswer((_) async => const local.LocalFileSystem().file(depth.path));
      final FakeJpegCompressor compressor = FakeJpegCompressor.install();

      final ({String photo, String depth}) paths = await const LiveTexturePreparer().prepareWithDepth(
        'https://example.com/photo.png',
        'https://example.com/depth.png',
        0.5,
      );

      verify(() => thumbCache.getFileFromCache('https://example.com/depth.png')).called(1);
      verify(() => thumbCache.getSingleFile('https://example.com/depth.png')).called(1);
      verifyZeroInteractions(fullCache);
      expect(paths.photo, isNot(paths.depth));
      expect(compressor.calls, hasLength(2));
      final ui.Image photoImage = await _decode(compressor.calls[0].bitmap);
      final ui.Image depthImage = await _decode(compressor.calls[1].bitmap);
      expect((photoImage.width, photoImage.height), (100, 200));
      expect((depthImage.width, depthImage.height), (50, 100));
      expect(await _redAt(photoImage, 0.1), 255);
      expect(await _redAt(photoImage, 0.3), 0);
      expect(await _redAt(depthImage, 0.1), 255);
      expect(await _redAt(depthImage, 0.3), 0);
    });
  });
}

Future<Uint8List> _horizontalEdgePng({required int width, required int height, required double edgeY}) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawPaint(ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  canvas.drawRect(
    ui.Rect.fromLTWH(0, edgeY, width.toDouble(), height - edgeY),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  picture.dispose();
  return data.buffer.asUint8List();
}

Future<Uint8List> _splitPng({required int width, required int height, required int whiteWidth}) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, whiteWidth.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  picture.dispose();
  return data.buffer.asUint8List();
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.Image image = (await codec.getNextFrame()).image;
  codec.dispose();
  return image;
}

Future<int> _redAt(ui.Image image, double normalizedX) async {
  final ByteData rgba = (await image.toByteData())!;
  final int x = (normalizedX * image.width).floor();
  return rgba.getUint8(((image.height ~/ 2) * image.width + x) * 4);
}
