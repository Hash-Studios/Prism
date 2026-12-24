import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Matches `DESKTOP_SIZE.width` and `DESKTOP_WIDE_SIZE.width` in `functions/src/studio/desktop.ts`.
const int desktopUploadMaxEdge = 2560;

/// Matches `DESKTOP_WIDE_SIZE.height` in `functions/src/studio/desktop.ts`.
const int desktopUploadMinHeight = 1440;

/// Exceeds `DESKTOP_JPEG_QUALITY` (90) on the server so client downscaling adds no visible loss.
const int desktopUploadJpegQuality = 92;

typedef DesktopImageDimensions = ({int width, int height});
typedef DesktopUploadTarget = ({int width, int height, bool resized});
typedef MeasureDesktopUploadImage = Future<DesktopImageDimensions?> Function(Uint8List bytes);
typedef CompressDesktopUploadImage =
    Future<Uint8List> Function(
      Uint8List bytes, {
      required int minWidth,
      required int minHeight,
      required int quality,
      required bool keepExif,
    });
typedef DesktopUploadBytesPreparer = Future<Uint8List> Function(Uint8List bytes);

/// Computes the target dimensions for a desktop upload: caps the long edge at [desktopUploadMaxEdge] while preserving
/// aspect ratio, and never upscales smaller images.
DesktopUploadTarget desktopUploadTargetSize({required int width, required int height}) {
  if (width <= 0 || height <= 0) {
    return (width: width, height: height, resized: false);
  }
  final int longEdge = math.max(width, height);
  if (longEdge <= desktopUploadMaxEdge) {
    return (width: width, height: height, resized: false);
  }
  final double scale = desktopUploadMaxEdge / longEdge;
  return (width: (width * scale).round(), height: (height * scale).round(), resized: true);
}

/// True when [bytes] starts with a JPEG, PNG, GIF, WebP, or ISO-BMFF (HEIC/HEIF/AVIF) image header accepted by
/// `submitDesktopVersion` (`isAllowedImageContent` in `functions/src/githubContent.ts`).
bool hasSupportedDesktopImageHeader(Uint8List bytes) {
  if (_isJpeg(bytes)) return true;
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return true;
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61) {
    return true;
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return true;
  }
  if (bytes.length >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) {
    final String brand = String.fromCharCodes(bytes.sublist(8, 12));
    return const <String>{'heic', 'heix', 'hevc', 'heim', 'heis', 'mif1', 'msf1', 'avif'}.contains(brand);
  }
  return false;
}

bool _isJpeg(Uint8List bytes) => bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;

/// Reads the upright pixel dimensions of [bytes] by decoding a tiny 256 px probe frame.
Future<DesktopImageDimensions?> _defaultMeasure(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.Codec? codec;
  try {
    int storedWidth = 0;
    int storedHeight = 0;
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (int width, int height) {
        storedWidth = width;
        storedHeight = height;
        return width >= height ? const ui.TargetImageSize(width: 256) : const ui.TargetImageSize(height: 256);
      },
    );
    final ui.Image small = (await codec.getNextFrame()).image;
    try {
      final bool turned = small.width != small.height && (storedWidth > storedHeight) != (small.width > small.height);
      return turned ? (width: storedHeight, height: storedWidth) : (width: storedWidth, height: storedHeight);
    } finally {
      small.dispose();
    }
  } on Object {
    return null;
  } finally {
    codec?.dispose();
    buffer?.dispose();
  }
}

Future<Uint8List> _defaultCompress(
  Uint8List bytes, {
  required int minWidth,
  required int minHeight,
  required int quality,
  required bool keepExif,
}) => FlutterImageCompress.compressWithList(
  bytes,
  minWidth: minWidth,
  minHeight: minHeight,
  quality: quality,
  keepExif: keepExif,
);

/// Caps desktop uploads at [desktopUploadMaxEdge] px on the long edge and strips EXIF using visually lossless JPEG
/// ([desktopUploadJpegQuality] exceeds the server's 90). Never upscales smaller images, and falls back safely to
/// [bytes] if compression fails or does not shrink the payload.
Future<Uint8List> prepareDesktopUploadBytes(
  Uint8List bytes, {
  MeasureDesktopUploadImage? measure,
  CompressDesktopUploadImage? compress,
}) async {
  if (bytes.isEmpty) return bytes;
  final DesktopImageDimensions? measured = await (measure ?? _defaultMeasure)(bytes);
  final int minWidth;
  final int minHeight;
  if (measured != null) {
    if (measured.width <= 0 || measured.height <= 0) return bytes;
    final DesktopUploadTarget target = desktopUploadTargetSize(width: measured.width, height: measured.height);
    // A JPEG already in budget goes as is: re-encoding it only adds generation loss. The server strips its EXIF.
    if (!target.resized && _isJpeg(bytes)) return bytes;
    minWidth = target.width;
    minHeight = target.height;
  } else if (hasSupportedDesktopImageHeader(bytes)) {
    minWidth = desktopUploadMaxEdge;
    minHeight = desktopUploadMinHeight;
  } else {
    return bytes;
  }
  try {
    final Uint8List compressed = await (compress ?? _defaultCompress)(
      bytes,
      minWidth: minWidth,
      minHeight: minHeight,
      quality: desktopUploadJpegQuality,
      keepExif: false,
    );
    if (compressed.isNotEmpty && compressed.length < bytes.length) {
      return compressed;
    }
  } on Object {
    // Fall back safely to the original bytes on any codec or plugin error.
  }
  return bytes;
}
