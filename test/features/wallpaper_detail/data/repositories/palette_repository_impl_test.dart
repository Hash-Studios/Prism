import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/wallpaper_detail/data/repositories/palette_repository_impl.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/palette_entity.dart';
import 'package:file/local.dart' as local;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = PaletteRepositoryImpl();

  test('generates a palette from a downloaded image file', () async {
    final directory = await Directory.systemTemp.createTemp('palette-test-');
    addTearDown(() => directory.delete(recursive: true));
    final image = File('${directory.path}/download.png');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffff0000), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final uiImage = await picture.toImage(10, 10);
    final png = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    await image.writeAsBytes(png!.buffer.asUint8List());
    picture.dispose();
    uiImage.dispose();

    final result = await repository.generatePalette(image.path);

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(result.data?.imageUrl, image.path);
    expect(result.data?.dominantColorValue, 0xffff0000);
    expect(result.data?.paletteColorValues, contains(0xffff0000));
  });

  test('uses the fallback when the image has no palette colours', () async {
    final directory = await Directory.systemTemp.createTemp('palette-test-');
    addTearDown(() => directory.delete(recursive: true));
    final File image = File('${directory.path}/white.png');
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    final ui.Picture picture = recorder.endRecording();
    final ui.Image uiImage = await picture.toImage(10, 10);
    final png = (await uiImage.toByteData(format: ui.ImageByteFormat.png))!;
    await image.writeAsBytes(png.buffer.asUint8List());
    picture.dispose();
    uiImage.dispose();

    final result = await repository.generatePalette(image.path);

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(result.data?.dominantColorValue, 0xffe57697);
    expect(result.data?.paletteColorValues, isEmpty);
  });

  test('a deleted downloaded image returns a failure instead of throwing', () async {
    final directory = await Directory.systemTemp.createTemp('palette-test-');
    addTearDown(() => directory.delete(recursive: true));
    final image = File('${directory.path}/deleted.png');

    final result = await repository.generatePalette(image.path);

    expect(result.isFailure, isTrue);
    expect(result.failure, isA<NetworkFailure>());
    expect(result.failure?.message, startsWith('Failed to build palette:'));
  });

  test('rejects relative paths instead of treating them as local files', () async {
    final result = await repository.generatePalette('download.png');

    expect(result.failure, isA<ValidationFailure>());
  });

  test('resolves network thumbnails via PrismImageCache.getSingleFile without touching PrismFullImageCache', () async {
    final directory = await Directory.systemTemp.createTemp('palette-cache-test-');
    addTearDown(() => directory.delete(recursive: true));
    final File image = File('${directory.path}/thumb.png');
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff00aa44), ui.BlendMode.src);
    final ui.Picture picture = recorder.endRecording();
    final ui.Image uiImage = await picture.toImage(10, 10);
    final png = (await uiImage.toByteData(format: ui.ImageByteFormat.png))!;
    await image.writeAsBytes(png.buffer.asUint8List());
    picture.dispose();
    uiImage.dispose();

    final _MockCacheManager thumbCache = _MockCacheManager();
    final _MockCacheManager fullCache = _MockCacheManager();
    PrismImageCache.testOverride = thumbCache;
    PrismFullImageCache.testOverride = fullCache;
    addTearDown(() {
      PrismImageCache.testOverride = null;
      PrismFullImageCache.testOverride = null;
    });

    const String url = 'https://img.prismwalls.com/previews/thumb-palette.jpg';
    when(() => thumbCache.getFileFromCache(url)).thenAnswer((_) async => null);
    when(() => thumbCache.getSingleFile(url)).thenAnswer((_) async => const local.LocalFileSystem().file(image.path));

    final PaletteRepositoryImpl repo = PaletteRepositoryImpl();
    final result = await repo.generatePalette(url);

    expect(result.isSuccess, isTrue, reason: result.failure?.message);
    expect(result.data?.dominantColorValue, 0xff00aa44);
    verify(() => thumbCache.getSingleFile(url)).called(1);
    verifyZeroInteractions(fullCache);
  });

  testWidgets('gives up on a thumbnail download that takes longer than 30 seconds', (tester) async {
    const String url = 'https://img.prismwalls.com/previews/slow-palette.jpg';
    final _MockCacheManager thumbCache = _MockCacheManager();
    PrismImageCache.testOverride = thumbCache;
    addTearDown(() => PrismImageCache.testOverride = null);
    when(() => thumbCache.getFileFromCache(url)).thenAnswer((_) async => null);
    when(() => thumbCache.getSingleFile(url)).thenAnswer((_) => Completer<Never>().future);

    Result<PaletteEntity>? result;
    unawaited(PaletteRepositoryImpl().generatePalette(url).then((value) => result = value));
    await tester.pump(const Duration(seconds: 29));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));

    expect(result?.failure, isA<NetworkFailure>());
  });
}
