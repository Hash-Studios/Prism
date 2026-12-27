import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

typedef ImageDimensions = ({int width, int height});

/// The upright pixel size of [bytes], or null when they do not decode as an image. The header already has the size with
/// the EXIF rotation applied; the small decode only proves that the file is not damaged.
Future<ImageDimensions?> measureUprightImageSize(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final ImageDimensions size = (width: descriptor.width, height: descriptor.height);
    final double scale = math.min(1, 256 / math.max(size.width, size.height));
    // Both sides are passed: from one side, the engine rounds the short side of a very long image down to 0 and fails.
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (size.width * scale).round()),
      targetHeight: math.max(1, (size.height * scale).round()),
    );
    (await codec.getNextFrame()).image.dispose();
    return size;
  } on Object {
    return null;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
