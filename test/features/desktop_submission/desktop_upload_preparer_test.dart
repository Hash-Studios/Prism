import 'dart:typed_data';

import 'package:Prism/features/desktop_submission/data/desktop_upload_preparer.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockImageCompress extends Mock implements FlutterImageCompressPlatform {}

void main() {
  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(CompressFormat.jpeg);
  });

  group('desktopUploadTargetSize', () {
    test('caps 4K 16:9 at 2560x1440 preserving aspect ratio', () {
      final DesktopUploadTarget target = desktopUploadTargetSize(width: 3840, height: 2160);
      expect(target.width, 2560);
      expect(target.height, 1440);
      expect(target.resized, isTrue);
    });

    test('caps 6K 16:10 at 2560x1600 preserving aspect ratio', () {
      final DesktopUploadTarget target = desktopUploadTargetSize(width: 6144, height: 3840);
      expect(target.width, 2560);
      expect(target.height, 1600);
      expect(target.resized, isTrue);
    });

    test('never upscales images at or below 2560px on the long edge', () {
      for (final ({int width, int height}) size in <({int width, int height})>[
        (width: 1920, height: 1080),
        (width: 1920, height: 1200),
        (width: 2560, height: 1440),
        (width: 2560, height: 1600),
      ]) {
        final DesktopUploadTarget target = desktopUploadTargetSize(width: size.width, height: size.height);
        expect(target.width, size.width);
        expect(target.height, size.height);
        expect(target.resized, isFalse);
      }
    });
  });

  group('prepareDesktopUploadBytes', () {
    test('downscales >2560px image with quality 92 and keepExif false when smaller', () async {
      final Uint8List raw = Uint8List.fromList(List<int>.filled(4096, 1));
      final Uint8List shrunk = Uint8List.fromList(List<int>.filled(512, 2));
      int? passedWidth;
      int? passedHeight;
      int? passedQuality;
      bool? passedKeepExif;

      final Uint8List result = await prepareDesktopUploadBytes(
        raw,
        measure: (_) async => (width: 5120, height: 3200),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async {
          passedWidth = minWidth;
          passedHeight = minHeight;
          passedQuality = quality;
          passedKeepExif = keepExif;
          return shrunk;
        },
      );

      expect(result, shrunk);
      expect(passedWidth, 2560);
      expect(passedHeight, 1600);
      expect(passedQuality, desktopUploadJpegQuality);
      expect(passedKeepExif, isFalse);
    });

    test(
      'keeps native dimensions for <=2560px image without upscaling while still compressing oversized files',
      () async {
        final Uint8List rawPng = Uint8List.fromList(List<int>.filled(8192, 3));
        final Uint8List compressedJpeg = Uint8List.fromList(List<int>.filled(1024, 4));
        int? passedWidth;
        int? passedHeight;

        final Uint8List result = await prepareDesktopUploadBytes(
          rawPng,
          measure: (_) async => (width: 1920, height: 1080),
          compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async {
            passedWidth = minWidth;
            passedHeight = minHeight;
            return compressedJpeg;
          },
        );

        expect(result, compressedJpeg);
        expect(passedWidth, 1920);
        expect(passedHeight, 1080);
      },
    );

    test('sends a JPEG at or below 2560px as is, without re-encoding', () async {
      final Uint8List jpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, ...List<int>.filled(4096, 1)]);
      bool compressedCalled = false;

      final Uint8List result = await prepareDesktopUploadBytes(
        jpeg,
        measure: (_) async => (width: 2560, height: 1440),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async {
          compressedCalled = true;
          return Uint8List(1);
        },
      );

      expect(result, same(jpeg));
      expect(compressedCalled, isFalse);
    });

    test('still downscales a JPEG above 2560px', () async {
      final Uint8List jpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, ...List<int>.filled(4096, 1)]);
      final Uint8List shrunk = Uint8List.fromList(List<int>.filled(512, 2));

      final Uint8List result = await prepareDesktopUploadBytes(
        jpeg,
        measure: (_) async => (width: 3840, height: 2160),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async => shrunk,
      );

      expect(result, shrunk);
    });

    test('falls back safely to original bytes when compression throws', () async {
      final Uint8List raw = Uint8List.fromList(List<int>.filled(2048, 5));

      final Uint8List result = await prepareDesktopUploadBytes(
        raw,
        measure: (_) async => (width: 3840, height: 2160),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async =>
            throw StateError('codec unavailable'),
      );

      expect(result, same(raw));
    });

    test('falls back safely to original bytes when compressed output does not shrink the file', () async {
      final Uint8List raw = Uint8List.fromList(List<int>.filled(512, 6));
      final Uint8List larger = Uint8List.fromList(List<int>.filled(1024, 7));

      final Uint8List result = await prepareDesktopUploadBytes(
        raw,
        measure: (_) async => (width: 2560, height: 1440),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async => larger,
      );

      expect(result, same(raw));
    });

    test('falls back safely to original bytes when compressed output is empty', () async {
      final Uint8List raw = Uint8List.fromList(List<int>.filled(512, 8));

      final Uint8List result = await prepareDesktopUploadBytes(
        raw,
        measure: (_) async => (width: 3840, height: 2160),
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async =>
            Uint8List(0),
      );

      expect(result, same(raw));
    });

    test('skips compression for empty or non-image bytes when measurement fails', () async {
      bool compressedCalled = false;
      final Uint8List nonImage = Uint8List.fromList(<int>[1, 2, 3, 4]);

      final Uint8List result = await prepareDesktopUploadBytes(
        nonImage,
        measure: (_) async => null,
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async {
          compressedCalled = true;
          return Uint8List.fromList(<int>[9]);
        },
      );

      expect(result, same(nonImage));
      expect(compressedCalled, isFalse);
      expect(await prepareDesktopUploadBytes(Uint8List(0)), isEmpty);
    });

    test('falls back to 2560x1440 bounds for unmeasurable HEIC bytes with valid header', () async {
      final Uint8List heic = Uint8List.fromList(<int>[
        0x00, 0x00, 0x00, 0x18, // box size
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x68, 0x65, 0x69, 0x63, // heic
        ...List<int>.filled(256, 0),
      ]);
      final Uint8List shrunk = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      int? passedWidth;
      int? passedHeight;

      final Uint8List result = await prepareDesktopUploadBytes(
        heic,
        measure: (_) async => null,
        compress: (bytes, {required minWidth, required minHeight, required quality, required keepExif}) async {
          passedWidth = minWidth;
          passedHeight = minHeight;
          return shrunk;
        },
      );

      expect(result, shrunk);
      expect(passedWidth, desktopUploadMaxEdge);
      expect(passedHeight, desktopUploadMinHeight);
    });

    test('default compressor calls FlutterImageCompressPlatform with JPEG q92 and keepExif false', () async {
      final FlutterImageCompressPlatform originalPlatform = FlutterImageCompressPlatform.instance;
      final _MockImageCompress mockPlatform = _MockImageCompress();
      FlutterImageCompressPlatform.instance = mockPlatform;
      addTearDown(() => FlutterImageCompressPlatform.instance = originalPlatform);

      final Uint8List raw = Uint8List.fromList(List<int>.filled(2048, 1));
      final Uint8List expected = Uint8List.fromList(List<int>.filled(256, 2));
      when(
        () => mockPlatform.compressWithList(raw, minWidth: 2560, minHeight: 1600, quality: desktopUploadJpegQuality),
      ).thenAnswer((_) async => expected);

      final Uint8List result = await prepareDesktopUploadBytes(raw, measure: (_) async => (width: 3840, height: 2400));

      expect(result, expected);
      verify(() => mockPlatform.compressWithList(raw, minWidth: 2560, minHeight: 1600, quality: 92)).called(1);
    });
  });
}
