import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/data/upload/upload_image_encoder.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockImageCompress extends Mock implements FlutterImageCompressPlatform {}

void main() {
  setUpAll(() {
    registerFallbackValue(CompressFormat.webp);
  });

  group('webpUploadBasename', () {
    test('replaces common image extensions with .webp', () {
      expect(webpUploadBasename('photo.jpg'), 'photo.webp');
      expect(webpUploadBasename('avatar.PNG'), 'avatar.webp');
      expect(webpUploadBasename('cover.heic'), 'cover.webp');
      expect(webpUploadBasename('already.webp'), 'already.webp');
      expect(webpUploadBasename('my.holiday.pic.jpeg'), 'my.holiday.pic.webp');
    });

    test('appends .webp when the filename has no extension', () {
      expect(webpUploadBasename('avatar'), 'avatar.webp');
    });
  });

  group('encodeUploadWebpFile', () {
    late FlutterImageCompressPlatform originalPlatform;
    late _MockImageCompress mockPlatform;
    final File sampleFile = File('/tmp/sample_upload_image.png');

    setUp(() {
      originalPlatform = FlutterImageCompressPlatform.instance;
      mockPlatform = _MockImageCompress();
      FlutterImageCompressPlatform.instance = mockPlatform;
    });

    tearDown(() {
      FlutterImageCompressPlatform.instance = originalPlatform;
    });

    test('encodes as EXIF-stripped WebP at quality 88 with requested minWidth', () async {
      final Uint8List webpBytes = Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
      when(
        () => mockPlatform.compressWithFile(
          sampleFile.absolute.path,
          minWidth: 400,
          quality: uploadWebpQuality,
          format: CompressFormat.webp,
        ),
      ).thenAnswer((_) async => webpBytes);

      final EncodedUploadImage encoded = await encodeUploadWebpFile(sampleFile, minWidth: 400);

      expect(encoded.format, CompressFormat.webp);
      expect(encoded.bytes, webpBytes);
      verify(
        () => mockPlatform.compressWithFile(
          sampleFile.absolute.path,
          minWidth: 400,
          quality: 88,
          format: CompressFormat.webp,
        ),
      ).called(1);
    });

    test('falls back to EXIF-stripped JPEG q85 when WebP encoding throws', () async {
      final Uint8List jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      when(
        () => mockPlatform.compressWithFile(
          sampleFile.absolute.path,
          minWidth: 1080,
          quality: uploadWebpQuality,
          format: CompressFormat.webp,
        ),
      ).thenThrow(UnsupportedError('webp unavailable'));
      when(
        () =>
            mockPlatform.compressWithFile(sampleFile.absolute.path, minWidth: 1080, quality: uploadJpegFallbackQuality),
      ).thenAnswer((_) async => jpegBytes);

      final EncodedUploadImage encoded = await encodeUploadWebpFile(sampleFile, minWidth: 1080);

      expect(encoded.format, CompressFormat.jpeg);
      expect(encoded.bytes, jpegBytes);
    });

    test('falls back to JPEG when WebP returns null or empty bytes', () async {
      final Uint8List jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      when(
        () => mockPlatform.compressWithFile(
          sampleFile.absolute.path,
          minWidth: 400,
          quality: uploadWebpQuality,
          format: CompressFormat.webp,
        ),
      ).thenAnswer((_) async => Uint8List(0));
      when(
        () =>
            mockPlatform.compressWithFile(sampleFile.absolute.path, minWidth: 400, quality: uploadJpegFallbackQuality),
      ).thenAnswer((_) async => jpegBytes);

      final EncodedUploadImage encoded = await encodeUploadWebpFile(sampleFile, minWidth: 400);

      expect(encoded.format, CompressFormat.jpeg);
      expect(encoded.bytes, jpegBytes);
    });

    test('throws StateError when both WebP and JPEG fallback return empty', () async {
      when(
        () => mockPlatform.compressWithFile(
          sampleFile.absolute.path,
          minWidth: 400,
          quality: any(named: 'quality'),
          format: any(named: 'format'),
        ),
      ).thenAnswer((_) async => null);

      await expectLater(encodeUploadWebpFile(sampleFile, minWidth: 400), throwsStateError);
    });
  });

  group('encodeWallThumbJpegFile', () {
    late FlutterImageCompressPlatform originalPlatform;
    late _MockImageCompress mockPlatform;
    final File sampleFile = File('/tmp/sample_wall_thumb.png');

    setUp(() {
      originalPlatform = FlutterImageCompressPlatform.instance;
      mockPlatform = _MockImageCompress();
      FlutterImageCompressPlatform.instance = mockPlatform;
    });

    tearDown(() {
      FlutterImageCompressPlatform.instance = originalPlatform;
    });

    test('encodes wall thumbnails as JPEG q88 so iOS rich push can attach them', () async {
      final Uint8List jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      when(
        () => mockPlatform.compressWithFile(sampleFile.absolute.path, minWidth: 400, quality: uploadThumbJpegQuality),
      ).thenAnswer((_) async => jpegBytes);

      expect(await encodeWallThumbJpegFile(sampleFile, minWidth: 400), jpegBytes);
      verifyNever(
        () => mockPlatform.compressWithFile(
          any(),
          minWidth: any(named: 'minWidth'),
          quality: any(named: 'quality'),
          format: CompressFormat.webp,
        ),
      );
    });

    test('throws StateError when JPEG encoding returns no bytes', () async {
      when(
        () => mockPlatform.compressWithFile(sampleFile.absolute.path, minWidth: 400, quality: uploadThumbJpegQuality),
      ).thenAnswer((_) async => null);

      await expectLater(encodeWallThumbJpegFile(sampleFile, minWidth: 400), throwsStateError);
    });
  });
}
