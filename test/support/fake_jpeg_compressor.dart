import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the platform JPEG encoder and keeps the bitmap files it was given.
class FakeJpegCompressor extends Fake implements FlutterImageCompressPlatform {
  FakeJpegCompressor._();

  /// Installs the fake until the test ends.
  factory FakeJpegCompressor.install() {
    final FlutterImageCompressPlatform original = FlutterImageCompressPlatform.instance;
    final FakeJpegCompressor fake = FakeJpegCompressor._();
    FlutterImageCompressPlatform.instance = fake;
    addTearDown(() => FlutterImageCompressPlatform.instance = original);
    return fake;
  }

  static final Uint8List jpeg = Uint8List.fromList(<int>[255, 216, 255, 217]);

  final List<({String path, Uint8List bitmap, int minWidth, int minHeight, int quality})> calls = [];
  Uint8List? Function() result = () => jpeg;

  /// The images it was given in memory.
  final List<({Uint8List image, int minWidth, int minHeight, int quality})> listCalls = [];

  @override
  Future<Uint8List?> compressWithFile(
    String path, {
    int minWidth = 1920,
    int minHeight = 1080,
    int inSampleSize = 1,
    int quality = 95,
    int rotate = 0,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
    int numberOfRetries = 5,
  }) async {
    expect(format, CompressFormat.jpeg);
    expect(keepExif, isFalse);
    expect(numberOfRetries, 1, reason: 'a retry after an out of memory error halves the picture');
    calls.add((
      path: path,
      bitmap: await File(path).readAsBytes(),
      minWidth: minWidth,
      minHeight: minHeight,
      quality: quality,
    ));
    return result();
  }

  @override
  Future<Uint8List> compressWithList(
    Uint8List image, {
    int minWidth = 1920,
    int minHeight = 1080,
    int quality = 95,
    int rotate = 0,
    int inSampleSize = 1,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
  }) async {
    expect(format, CompressFormat.jpeg);
    expect(keepExif, isFalse);
    listCalls.add((image: image, minWidth: minWidth, minHeight: minHeight, quality: quality));
    return jpeg;
  }
}
