import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

typedef CoverImageKey = ({Object source, int width, int height});

/// Decodes [source] at the smallest size that still covers [width] x [height] physical pixels, and never larger than the
/// file. [ResizeImage] cannot do this: it needs the image's aspect to know which side must fill the box.
@immutable
class CoverImage extends ImageProvider<CoverImageKey> {
  const CoverImage(this.source, {required this.width, required this.height});

  /// Covers a box of [size] logical pixels.
  CoverImage.forSize(this.source, Size size, double devicePixelRatio)
    : width = (size.width * devicePixelRatio).ceil(),
      height = (size.height * devicePixelRatio).ceil();

  final ImageProvider source;
  final int width;
  final int height;

  @override
  Future<CoverImageKey> obtainKey(ImageConfiguration configuration) =>
      source.obtainKey(configuration).then<CoverImageKey>((Object key) => (source: key, width: width, height: height));

  @override
  ImageStreamCompleter loadImage(CoverImageKey key, ImageDecoderCallback decode) {
    final ImageStreamCompleter completer = source.loadImage(
      key.source,
      (ui.ImmutableBuffer buffer, {ui.TargetImageSizeCallback? getTargetSize}) =>
          decode(buffer, getTargetSize: _targetSize),
    );
    // The source evicts its own key when it fails, not this one. Without this a retry would get the old error.
    completer.addEphemeralErrorListener(
      (_, _) => scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key)),
    );
    return completer;
  }

  ui.TargetImageSize _targetSize(int imageWidth, int imageHeight) {
    final double scale = math.max(width / imageWidth, height / imageHeight);
    if (scale >= 1) return const ui.TargetImageSize();
    return ui.TargetImageSize(width: (imageWidth * scale).round(), height: (imageHeight * scale).round());
  }

  @override
  bool operator ==(Object other) =>
      other is CoverImage && other.source == source && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(source, width, height);
}
