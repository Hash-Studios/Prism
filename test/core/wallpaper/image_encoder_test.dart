import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_jpeg_compressor.dart';

const MethodChannel _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

class _FullDiskFile extends Fake implements File {
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      throw const FileSystemException('No space left on device');
}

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

  testWidgets('a full disk still gives a JPEG, made from a PNG in memory', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _image();
      addTearDown(image.dispose);

      final Uint8List jpeg = await IOOverrides.runZoned(
        () => encodeJpeg(image, quality: 92),
        createFile: (path) => _FullDiskFile(),
      );

      expect(jpeg, FakeJpegCompressor.jpeg);
      expect(compressor.calls, isEmpty);
      final call = compressor.listCalls.single;
      expect((call.minWidth, call.minHeight, call.quality), (7, 5, 92));
      expect((await _decode(call.image)).pixel(3, 2), <int>[200, 100, 50, 255]);
      expect(temp.listSync(), isEmpty, reason: 'the folder of the bitmap is deleted');
    });
  });

  testWidgets('a bitmap that is already gone does not fail the encode', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _image();
      addTearDown(image.dispose);
      compressor.result = () {
        File(compressor.calls.last.path).parent.deleteSync(recursive: true);
        return FakeJpegCompressor.jpeg;
      };

      expect(await encodeJpeg(image), FakeJpegCompressor.jpeg);
      expect(compressor.listCalls, isEmpty);
    });
  });

  testWidgets('the first encode deletes the bitmap of an app run that ended during an encode', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _image();
      addTearDown(image.dispose);
      final Directory leftover = Directory('${temp.path}/prism_encode_old')..createSync();
      File('${leftover.path}/image.bmp').writeAsBytesSync(<int>[1, 2, 3]);
      final Directory other = Directory('${temp.path}/prism_edit')..createSync();

      final List<Uint8List> jpegs = await Future.wait(<Future<Uint8List>>[encodeJpeg(image), encodeJpeg(image)]);

      expect(jpegs, <Uint8List>[FakeJpegCompressor.jpeg, FakeJpegCompressor.jpeg]);
      expect(compressor.calls, hasLength(2), reason: 'the cleanup does not touch a running encode');
      expect(temp.listSync().map((entry) => entry.path), <String>[other.path]);
    });
  });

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
