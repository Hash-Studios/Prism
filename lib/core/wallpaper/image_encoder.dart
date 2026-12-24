import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/logger/logger.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// JPEG quality of a rendered wallpaper that the phone sets. At 95 a smooth dark gradient gets purple and teal bands.
const int wallpaperJpegQuality = 100;

const int _bitmapHeaderSize = 66;
const String _folderPrefix = 'prism_encode_';

/// The one cleanup of old bitmaps in each temporary directory. An encode waits for it.
final Map<String, Future<void>> _sweeps = <String, Future<void>>{};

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
  return (bytes: await _encodePng(image), extension: 'png');
}

Future<Uint8List> _encodePng(ui.Image image) async {
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw StateError('PNG encode returned null');
  return data.buffer.asUint8List();
}

/// Encodes [image] as a JPEG with no metadata. Transparent pixels turn black.
///
/// The platform encoder reads the pixels from an uncompressed bitmap file, because `toByteData` takes most of a second
/// to make a full-size PNG and a 60 MB platform message does not fit in the Java heap of a small phone. When the file
/// cannot be written, for example on a full disk, the encoder gets a PNG in memory instead.
Future<Uint8List> encodeJpeg(ui.Image image, {int quality = wallpaperJpegQuality}) async {
  Uint8List? jpeg;
  try {
    jpeg = await _compressBitmap(image, quality);
  } on FileSystemException catch (error, stackTrace) {
    logger.w('Could not write the bitmap, sending a PNG to the JPEG encoder', error: error, stackTrace: stackTrace);
    jpeg = await FlutterImageCompress.compressWithList(
      await _encodePng(image),
      minWidth: image.width,
      minHeight: image.height,
      quality: quality,
      autoCorrectionAngle: false,
    );
  }
  if (jpeg == null || jpeg.isEmpty) throw StateError('JPEG encode returned no data');
  return jpeg;
}

Future<Uint8List?> _compressBitmap(ui.Image image, int quality) async {
  final Directory temp = await getTemporaryDirectory();
  await (_sweeps[temp.path] ??= _deleteLeftovers(temp));
  final Directory directory = await temp.createTemp(_folderPrefix);
  try {
    final File bitmap = File('${directory.path}/image.bmp');
    await _writeBitmap(image, bitmap);
    return await FlutterImageCompress.compressWithFile(
      bitmap.path,
      minWidth: image.width,
      minHeight: image.height,
      quality: quality,
      autoCorrectionAngle: false,
      // Each extra retry after an out of memory error halves the size of the picture.
      numberOfRetries: 1,
    );
  } finally {
    await _deleteFolder(directory);
  }
}

/// Deletes the bitmaps of an earlier app run that ended during an encode. Each one can be 60 MB.
Future<void> _deleteLeftovers(Directory temp) async {
  try {
    await for (final FileSystemEntity entry in temp.list(followLinks: false)) {
      if (entry is Directory && path.basename(entry.path).startsWith(_folderPrefix)) await _deleteFolder(entry);
    }
  } on FileSystemException catch (error, stackTrace) {
    logger.w('Could not look for old bitmaps', error: error, stackTrace: stackTrace);
  }
}

/// A failed delete must not fail an encode that worked.
Future<void> _deleteFolder(Directory directory) async {
  try {
    await directory.delete(recursive: true);
  } on FileSystemException catch (error, stackTrace) {
    logger.w('Could not delete a bitmap', error: error, stackTrace: stackTrace);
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
