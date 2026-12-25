import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

typedef ImageDimensions = ({int width, int height});

/// Reads the upright pixel dimensions of [bytes] by decoding a probe frame capped at 256 px on the long side.
/// Returns null when the bytes cannot be decoded as an image.
Future<ImageDimensions?> measureUprightImageSize(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final int storedWidth = descriptor.width;
    final int storedHeight = descriptor.height;
    if (storedWidth <= 0 || storedHeight <= 0) return null;
    final int target = math.min(256, math.max(storedWidth, storedHeight));
    final bool wide = storedWidth >= storedHeight;
    codec = await descriptor.instantiateCodec(targetWidth: wide ? target : null, targetHeight: wide ? null : target);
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
    descriptor?.dispose();
    buffer?.dispose();
  }
}
