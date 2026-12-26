import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/widgets/cover_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _png(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  picture.dispose();
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<(int, int)> _decodedSize(ImageProvider provider) {
  final Completer<(int, int)> completer = Completer<(int, int)>();
  final ImageStream stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, _) {
      completer.complete((info.image.width, info.image.height));
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (Object error, StackTrace? stackTrace) {
      stream.removeListener(listener);
      completer.completeError(error, stackTrace);
    },
  );
  stream.addListener(listener);
  return completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ImageCache cache = PaintingBinding.instance.imageCache;

  tearDown(() {
    cache
      ..clear()
      ..clearLiveImages();
  });

  test('decodes the smallest size that still covers the box, and never upscales', () async {
    for (final (int width, int height, (int, int) decoded) in <(int, int, (int, int))>[
      (400, 40, (200, 20)),
      (40, 400, (20, 200)),
      (400, 300, (27, 20)),
      (100, 100, (20, 20)),
      (12, 300, (12, 300)),
      (10, 8, (10, 8)),
    ]) {
      final ImageProvider provider = CoverImage(MemoryImage(await _png(width, height)), width: 20, height: 20);
      expect(await _decodedSize(provider), decoded, reason: '${width}x$height');
    }
  });

  test('covers a box that is not square, in physical pixels', () async {
    final MemoryImage source = MemoryImage(await _png(400, 300));
    expect(await _decodedSize(CoverImage.forSize(source, const Size(10, 20), 3)), (80, 60));
  });

  test('shares one cache entry per source and size', () async {
    final MemoryImage source = MemoryImage(await _png(40, 40));
    final CoverImage image = CoverImage(source, width: 20, height: 20);
    expect(image, CoverImage(source, width: 20, height: 20));
    expect(image, isNot(CoverImage(source, width: 30, height: 20)));

    await _decodedSize(image);
    expect(
      cache.containsKey(await CoverImage(source, width: 20, height: 20).obtainKey(ImageConfiguration.empty)),
      isTrue,
    );
    expect(
      cache.containsKey(await CoverImage(source, width: 30, height: 20).obtainKey(ImageConfiguration.empty)),
      isFalse,
    );
  });

  test('a failed decode leaves the cache, so the next try decodes again', () async {
    final Directory dir = Directory.systemTemp.createTempSync('cover_image_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File file = File('${dir.path}/image.png')..writeAsBytesSync(<int>[1, 2, 3]);
    final CoverImage image = CoverImage(FileImage(file), width: 20, height: 20);
    await expectLater(_decodedSize(image), throwsA(anything));
    await Future<void>.delayed(Duration.zero);
    expect(cache.containsKey(await image.obtainKey(ImageConfiguration.empty)), isFalse);

    file.writeAsBytesSync(await _png(400, 300));
    expect(await _decodedSize(image), (27, 20));
  });
}
