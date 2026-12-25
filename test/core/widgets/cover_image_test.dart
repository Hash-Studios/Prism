import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/core/widgets/cover_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('coverDecodeTarget', () {
    test('keeps the shorter side covering a square swatch box even for a very wide panorama', () {
      final ui.TargetImageSize? pano = coverDecodeTarget(
        intrinsicWidth: 8000,
        intrinsicHeight: 800,
        width: 132,
        height: 132,
      );
      expect(pano, isNotNull);
      final double scalePano = (pano!.width ?? 8000) / 8000;
      final double scalePanoH = pano.height != null ? pano.height! / 800 : scalePano;
      expect((800 * scalePanoH).round(), greaterThanOrEqualTo(132));
      expect((8000 * scalePanoH).round(), greaterThanOrEqualTo(132));

      final ui.TargetImageSize? tall = coverDecodeTarget(
        intrinsicWidth: 800,
        intrinsicHeight: 8000,
        width: 132,
        height: 132,
      );
      expect(tall, isNotNull);
      final double scaleTall = tall!.width != null ? tall.width! / 800 : tall.height! / 8000;
      expect((800 * scaleTall).round(), greaterThanOrEqualTo(132));
      expect((8000 * scaleTall).round(), greaterThanOrEqualTo(132));
    });

    test('downscales a 48 MP photo to cover a 44 dp 3x swatch', () {
      final ui.TargetImageSize? target = coverDecodeTarget(
        intrinsicWidth: 6000,
        intrinsicHeight: 8000,
        width: 132,
        height: 132,
      );
      expect(target, isNotNull);
      expect(target!.width, 132);
      expect(target.height, isNull);
    });

    test('covers a non-square box in both upright and 90-degree rotated orientations', () {
      final ui.TargetImageSize? target = coverDecodeTarget(
        intrinsicWidth: 4032,
        intrinsicHeight: 3024,
        width: 216,
        height: 432,
      );
      expect(target, isNotNull);
      final double scale = target!.width != null ? target.width! / 4032 : target.height! / 3024;
      expect((4032 * scale).round(), greaterThanOrEqualTo(216));
      expect((3024 * scale).round(), greaterThanOrEqualTo(432));
      // If EXIF rotated 90 degrees, 3024x4032 must still cover 216x432.
      expect((3024 * scale).round(), greaterThanOrEqualTo(216));
      expect((4032 * scale).round(), greaterThanOrEqualTo(432));
    });

    test('never upscales images smaller than the box', () {
      expect(coverDecodeTarget(intrinsicWidth: 100, intrinsicHeight: 200, width: 132, height: 132), isNull);
      expect(coverDecodeTarget(intrinsicWidth: 1080, intrinsicHeight: 2400, width: 1080, height: 2400), isNull);
    });
  });

  test('CoverImage decodes a wide image with shorter side covering the box', () async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 400, 40), ui.Paint()..color = const ui.Color(0xFF336699));
    final ui.Picture pic = recorder.endRecording();
    final ui.Image src = await pic.toImage(400, 40);
    pic.dispose();
    final bytes = (await src.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    src.dispose();

    final ImageProvider provider = CoverImage(MemoryImage(bytes), width: 20, height: 20);
    final ImageStream stream = provider.resolve(ImageConfiguration.empty);
    final ImageInfo info = await _firstImage(stream);
    try {
      expect(info.image.height, greaterThanOrEqualTo(20));
      expect(info.image.width, greaterThanOrEqualTo(200));
    } finally {
      info.dispose();
    }
  });
}

Future<ImageInfo> _firstImage(ImageStream stream) {
  final Completer<ImageInfo> completer = Completer<ImageInfo>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, bool _) {
      stream.removeListener(listener);
      completer.complete(info);
    },
    onError: (Object error, StackTrace? stackTrace) {
      stream.removeListener(listener);
      completer.completeError(error, stackTrace);
    },
  );
  stream.addListener(listener);
  return completer.future;
}
