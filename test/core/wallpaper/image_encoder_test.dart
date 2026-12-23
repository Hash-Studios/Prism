import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_jpeg_compressor.dart';

const MethodChannel _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

/// 7 x 5 pixels: orange, with a blue top left corner and a half transparent red bottom right corner.
Future<ui.Image> _image() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(const ui.Rect.fromLTWH(0, 0, 7, 5), ui.Paint()..color = const ui.Color(0xFFC86432))
    ..drawRect(const ui.Rect.fromLTWH(0, 0, 2, 2), ui.Paint()..color = const ui.Color(0xFF0000FF))
    ..drawRect(
      const ui.Rect.fromLTWH(5, 3, 2, 2),
      ui.Paint()
        ..color = const ui.Color(0x80FF0000)
        ..blendMode = ui.BlendMode.src,
    );
  final ui.Picture picture = recorder.endRecording();
  try {
    return await picture.toImage(7, 5);
  } finally {
    picture.dispose();
  }
}

Future<({int width, int height, List<int> Function(int x, int y) pixel})> _decode(Uint8List bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData data = (await image.toByteData())!;
  final int width = image.width;
  final int height = image.height;
  image.dispose();
  codec.dispose();
  return (
    width: width,
    height: height,
    pixel: (int x, int y) => data.buffer.asUint8List((y * width + x) * 4, 4).toList(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  late FakeJpegCompressor compressor;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('image_encoder_test_');
    messenger.setMockMethodCallHandler(_pathChannel, (_) async => temp.path);
    compressor = FakeJpegCompressor.install();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_pathChannel, null);
    temp.deleteSync(recursive: true);
  });

  testWidgets('the platform encoder gets every pixel at full size, upright and in the right colours', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _image();
      addTearDown(image.dispose);

      expect(await encodeJpeg(image, quality: 90), FakeJpegCompressor.jpeg);

      final call = compressor.calls.single;
      expect((call.minWidth, call.minHeight, call.quality), (7, 5, 90));
      final decoded = await _decode(call.bitmap);
      expect((decoded.width, decoded.height), (7, 5));
      expect(decoded.pixel(0, 0), <int>[0, 0, 255, 255]);
      expect(decoded.pixel(3, 2), <int>[200, 100, 50, 255]);
      expect(decoded.pixel(6, 4), <int>[128, 0, 0, 255], reason: 'half transparent red over black');
      expect(temp.listSync(), isEmpty, reason: 'the bitmap is deleted');
    });
  });

  final Map<String, Uint8List? Function()> failures = <String, Uint8List? Function()>{
    'throws': () => throw CompressError('encode_failed'),
    'returns nothing': () => null,
    'returns no bytes': () => Uint8List(0),
  };
  for (final MapEntry<String, Uint8List? Function()> failure in failures.entries) {
    testWidgets('a wallpaper is still made, as a PNG, when the JPEG encoder ${failure.key}', (tester) async {
      await tester.runAsync(() async {
        final ui.Image image = await _image();
        addTearDown(image.dispose);
        compressor.result = failure.value;

        await expectLater(encodeJpeg(image), throwsA(anything));
        final EncodedImage encoded = await encodeWallpaper(image, lossless: false);

        expect(encoded.extension, 'png');
        expect((await _decode(encoded.bytes)).pixel(3, 2), <int>[200, 100, 50, 255]);
        expect(temp.listSync(), isEmpty, reason: 'the bitmap is deleted');
      });
    });
  }

  testWidgets('only a lossless wallpaper skips the JPEG encoder', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _image();
      addTearDown(image.dispose);

      final EncodedImage kept = await encodeWallpaper(image, lossless: true);
      expect(kept.extension, 'png');
      expect((await _decode(kept.bytes)).pixel(6, 4), <int>[128, 0, 0, 128]);
      expect(compressor.calls, isEmpty);

      final EncodedImage set = await encodeWallpaper(image, lossless: false);
      expect(set, (bytes: FakeJpegCompressor.jpeg, extension: 'jpg'));
      expect(compressor.calls.single.quality, wallpaperJpegQuality);
    });
  });
}
