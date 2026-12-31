import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/crop_spec.dart';
import 'package:Prism/features/watch_set/data/depth_subject_box.dart';
import 'package:file/local.dart' as local;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

Uint8List rgbaMap(int width, int height, int Function(int x, int y) value) {
  final Uint8List map = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int i = (y * width + x) * 4;
      final int v = value(x, y);
      map[i] = v;
      map[i + 1] = v;
      map[i + 2] = v;
      map[i + 3] = 255;
    }
  }
  return map;
}

void main() {
  test('a flat depth map has no subject', () {
    final Uint8List map = rgbaMap(10, 10, (int x, int y) => 128);
    expect(subjectBoxFromDepth(map, 10, 10, sourceWidth: 100, sourceHeight: 200), isNull);
  });

  test('a depth map with a spread under 24 levels has no subject', () {
    final Uint8List map = rgbaMap(10, 10, (int x, int y) => x < 5 ? 100 : 110);
    expect(subjectBoxFromDepth(map, 10, 10, sourceWidth: 100, sourceHeight: 200), isNull);
  });

  test('a bright block on a dark background gives its box in source pixels', () {
    final Uint8List map = rgbaMap(10, 10, (int x, int y) => x >= 2 && x <= 4 && y >= 6 && y <= 8 ? 255 : 0);
    expect(subjectBoxFromDepth(map, 10, 10, sourceWidth: 100, sourceHeight: 200), const PixelRect(20, 120, 30, 60));
  });

  test('two bright blocks in the nearest quarter of the range are both in the box', () {
    final Uint8List map = rgbaMap(10, 10, (int x, int y) {
      if (x >= 8 && y >= 8) return 255;
      if (x <= 1 && y <= 1) return 200;
      return 0;
    });
    expect(subjectBoxFromDepth(map, 10, 10, sourceWidth: 10, sourceHeight: 10), const PixelRect(0, 0, 10, 10));
  });

  test('a map shorter than width by height by 4 has no subject', () {
    final Uint8List map = Uint8List(10 * 10 * 4 - 1);
    expect(subjectBoxFromDepth(map, 10, 10, sourceWidth: 100, sourceHeight: 200), isNull);
  });

  test(
    'loadDepthSubjectBox resolves network depth maps via PrismImageCache without touching PrismFullImageCache',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final Directory dir = await Directory.systemTemp.createTemp('depth-subject-test-');
      addTearDown(() => dir.delete(recursive: true));
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 128, 128), ui.Paint()..color = const ui.Color(0xFF000000));
      canvas.drawRect(const ui.Rect.fromLTWH(32, 64, 32, 32), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      final ui.Picture picture = recorder.endRecording();
      final ui.Image img = await picture.toImage(128, 128);
      final ByteData png = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      img.dispose();
      picture.dispose();
      final File depthFile = File('${dir.path}/depth.png')..writeAsBytesSync(png.buffer.asUint8List());

      final _MockCacheManager thumbCache = _MockCacheManager();
      final _MockCacheManager fullCache = _MockCacheManager();
      PrismImageCache.testOverride = thumbCache;
      PrismFullImageCache.testOverride = fullCache;
      addTearDown(() {
        PrismImageCache.testOverride = null;
        PrismFullImageCache.testOverride = null;
      });

      const String mapUrl = 'https://img.prismwalls.com/depth/wall-1.png';
      when(() => thumbCache.getFileFromCache(mapUrl)).thenAnswer(
        (_) async => FileInfo(
          const local.LocalFileSystem().file(depthFile.path),
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 7)),
          mapUrl,
        ),
      );

      final PixelRect? box = await loadDepthSubjectBox(mapUrl, sourceWidth: 128, sourceHeight: 256);
      expect(box, const PixelRect(32, 128, 32, 64));
      verify(() => thumbCache.getFileFromCache(mapUrl)).called(1);
      verifyNever(() => thumbCache.getSingleFile(any()));
      verifyZeroInteractions(fullCache);
    },
  );
}
