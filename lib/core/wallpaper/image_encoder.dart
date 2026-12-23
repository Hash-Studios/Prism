import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/logger/logger.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

/// JPEG quality of a rendered wallpaper that the phone sets. At 95 a smooth dark gradient gets purple and teal bands.
const int wallpaperJpegQuality = 100;

const int _bitmapHeaderSize = 66;

/// An encoded image. [extension] names the format of [bytes], without a dot.
typedef EncodedImage = ({Uint8List bytes, String extension});

/// Encodes a rendered wallpaper. A PNG when [lossless], for a file the user keeps or shares. Otherwise a JPEG, which is
/// ready much sooner, or a PNG when the JPEG encode fails.
Future<EncodedImage> encodeWallpaper(ui.Image image, {required bool lossless}) async {
  if (!lossless) {
    try {
      return (bytes: await encodeJpeg(image), extension: 'jpg');
    } catch (error, stackTrace) {
      logger.w('JPEG encode failed, using PNG', error: error, stackTrace: stackTrace);
    }
  }
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw StateError('PNG encode returned null');
  return (bytes: data.buffer.asUint8List(), extension: 'png');
}

/// Encodes [image] as a JPEG with no metadata. Transparent pixels turn black.
///
/// The platform encoder reads the pixels from an uncompressed bitmap file, because `toByteData` takes most of a second
/// to make a full-size PNG and a 60 MB platform message does not fit in the Java heap of a small phone.
Future<Uint8List> encodeJpeg(ui.Image image, {int quality = wallpaperJpegQuality}) async {
  final int width = image.width;
  final int height = image.height;
  final Directory directory = await (await getTemporaryDirectory()).createTemp('prism_encode_');
  try {
    final File bitmap = File('${directory.path}/image.bmp');
    await _writeBitmap(image, bitmap);
    final Uint8List? jpeg = await FlutterImageCompress.compressWithFile(
      bitmap.path,
      minWidth: width,
      minHeight: height,
      quality: quality,
      autoCorrectionAngle: false,
      // Each extra retry after an out of memory error halves the size of the picture.
      numberOfRetries: 1,
    );
    if (jpeg == null || jpeg.isEmpty) throw StateError('JPEG encode returned no data');
    return jpeg;
  } finally {
    await directory.delete(recursive: true);
  }
}

Future<void> _writeBitmap(ui.Image image, File file) async {
  final ByteData? pixels = await image.toByteData();
  if (pixels == null) throw StateError('Pixel read returned null');
  final RandomAccessFile output = await file.open(mode: FileMode.write);
  try {
    await output.writeFrom(_bitmapHeader(image.width, image.height));
    await output.writeFrom(pixels.buffer.asUint8List());
  } finally {
    await output.close();
  }
}

/// The header of a 32-bit BMP whose pixels are RGBA bytes, top row first. The alpha byte is not used.
Uint8List _bitmapHeader(int width, int height) {
  final int pixelBytes = width * height * 4;
  final ByteData header = ByteData(_bitmapHeaderSize)
    ..setUint16(0, 0x424D)
    ..setUint32(2, _bitmapHeaderSize + pixelBytes, Endian.little)
    ..setUint32(10, _bitmapHeaderSize, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, -height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 32, Endian.little)
    ..setUint32(30, 3, Endian.little)
    ..setUint32(34, pixelBytes, Endian.little)
    ..setUint32(54, 0x000000FF, Endian.little)
    ..setUint32(58, 0x0000FF00, Endian.little)
    ..setUint32(62, 0x00FF0000, Endian.little);
  return header.buffer.asUint8List();
}
