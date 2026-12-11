import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as path;

/// Quality for client-generated WebP avatars and profile covers.
const int uploadWebpQuality = 88;

/// Quality for wall thumbnails. They stay JPEG: iOS rich push (`PushImage.swift`, `UNNotificationAttachment`) rejects
/// WebP, so a WebP thumbnail would drop the image from every wall notification.
const int uploadThumbJpegQuality = 88;

/// Fallback JPEG quality if WebP encoding is unavailable or returns empty bytes.
const int uploadJpegFallbackQuality = 85;

/// Result of encoding a preview or profile upload asset.
typedef EncodedUploadImage = ({Uint8List bytes, CompressFormat format});

/// Replaces [basename]'s extension with `.webp` (or appends `.webp` when it has none).
String webpUploadBasename(String basename) {
  final String stem = path.basenameWithoutExtension(basename);
  if (stem.isEmpty) return '$basename.webp';
  return '$stem.webp';
}

/// Encodes [file] as an EXIF-stripped WebP image scaled to [minWidth], falling back to JPEG if WebP encoding fails.
Future<EncodedUploadImage> encodeUploadWebpFile(File file, {required int minWidth}) async {
  // FlutterImageCompress defaults to `keepExif: false` and `format: CompressFormat.jpeg`.
  try {
    final Uint8List? webp = await FlutterImageCompress.compressWithFile(
      file.absolute.path,
      minWidth: minWidth,
      quality: uploadWebpQuality,
      format: CompressFormat.webp,
    );
    if (webp != null && webp.isNotEmpty) {
      return (bytes: webp, format: CompressFormat.webp);
    }
  } on Object {
    // Fall back to JPEG below if WebP encoding is unavailable on a device/platform.
  }
  final Uint8List? jpeg = await FlutterImageCompress.compressWithFile(
    file.absolute.path,
    minWidth: minWidth,
    quality: uploadJpegFallbackQuality,
  );
  if (jpeg == null || jpeg.isEmpty) {
    throw StateError('Could not compress image.');
  }
  return (bytes: jpeg, format: CompressFormat.jpeg);
}

/// Encodes [file] as an EXIF-stripped JPEG wall thumbnail scaled to [minWidth].
Future<Uint8List> encodeWallThumbJpegFile(File file, {required int minWidth}) async {
  final Uint8List? jpeg = await FlutterImageCompress.compressWithFile(
    file.absolute.path,
    minWidth: minWidth,
    quality: uploadThumbJpegQuality,
  );
  if (jpeg == null || jpeg.isEmpty) throw StateError('Could not create a wallpaper preview.');
  return jpeg;
}
