import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Computes the decode target for a [BoxFit.cover] box of [width] x [height] physical pixels.
/// Returns null when the source should decode at native size (never upscales).
/// Checks both orientations so EXIF 90/270-degree rotated images still cover the box.
@visibleForTesting
ui.TargetImageSize? coverDecodeTarget({
  required int intrinsicWidth,
  required int intrinsicHeight,
  required int width,
  required int height,
}) {
  if (intrinsicWidth <= 0 || intrinsicHeight <= 0 || width <= 0 || height <= 0) return null;
  final double uprightScale = math.min(1.0, math.max(width / intrinsicWidth, height / intrinsicHeight));
  final double turnedScale = width == height
      ? uprightScale
      : math.min(1.0, math.max(width / intrinsicHeight, height / intrinsicWidth));
  final double scale = math.max(uprightScale, turnedScale);
  if (scale >= 1.0) return null;
  final int targetWidth = math.max(1, (intrinsicWidth * scale).ceil());
  final int targetHeight = math.max(1, (intrinsicHeight * scale).ceil());
  return targetWidth / intrinsicWidth >= targetHeight / intrinsicHeight
      ? ui.TargetImageSize(width: targetWidth)
      : ui.TargetImageSize(height: targetHeight);
}

@immutable
class CoverImageKey {
  const CoverImageKey._(this._providerCacheKey, this._width, this._height);

  final Object _providerCacheKey;
  final int _width;
  final int _height;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is CoverImageKey &&
        other._providerCacheKey == _providerCacheKey &&
        other._width == _width &&
        other._height == _height;
  }

  @override
  int get hashCode => Object.hash(_providerCacheKey, _width, _height);
}

/// Decodes [imageProvider] at the smallest scale that keeps aspect ratio and still covers [width] x [height] physical
/// pixels, so wide or tall images do not fall short on the shorter side. Never upscales.
@immutable
class CoverImage extends ImageProvider<CoverImageKey> {
  const CoverImage(this.imageProvider, {required this.width, required this.height})
    : assert(width > 0),
      assert(height > 0);

  final ImageProvider imageProvider;
  final int width;
  final int height;

  @override
  Future<CoverImageKey> obtainKey(ImageConfiguration configuration) {
    Completer<CoverImageKey>? completer;
    SynchronousFuture<CoverImageKey>? result;
    imageProvider.obtainKey(configuration).then((Object key) {
      if (completer == null) {
        result = SynchronousFuture<CoverImageKey>(CoverImageKey._(key, width, height));
      } else {
        completer.complete(CoverImageKey._(key, width, height));
      }
    });
    if (result != null) return result!;
    completer = Completer<CoverImageKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(CoverImageKey key, ImageDecoderCallback decode) {
    Future<ui.Codec> decodeCover(ui.ImmutableBuffer buffer, {ui.TargetImageSizeCallback? getTargetSize}) {
      assert(
        getTargetSize == null,
        'CoverImage cannot be composed with another ImageProvider that sets getTargetSize.',
      );
      return decode(
        buffer,
        getTargetSize: (int intrinsicWidth, int intrinsicHeight) =>
            coverDecodeTarget(
              intrinsicWidth: intrinsicWidth,
              intrinsicHeight: intrinsicHeight,
              width: width,
              height: height,
            ) ??
            const ui.TargetImageSize(),
      );
    }

    final ImageStreamCompleter completer = imageProvider.loadImage(key._providerCacheKey, decodeCover);
    if (!kReleaseMode) {
      completer.debugLabel = '${completer.debugLabel} - Cover(${key._width}x${key._height})';
    }
    completer.addEphemeralErrorListener((Object exception, StackTrace? stackTrace) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
    });
    return completer;
  }

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    CoverImageKey key,
    ImageErrorListener handleError,
  ) {
    super.resolveStreamForKey(configuration, stream, key, handleError);
  }
}
