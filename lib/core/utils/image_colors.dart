import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

/// The colours of [image], most common first. Empty for a blank picture.
Future<List<Color>> imageColors(ui.Image image, {int maxColors = 16}) async {
  final ByteData? data = await image.toByteData();
  if (data == null) return const <Color>[];
  final Uint8List rgba = data.buffer.asUint8List();
  final List<int> colors = await Isolate.run(() => _rankedColors(rgba, maxColors));
  return <Color>[for (final int argb in colors) Color(argb)];
}

/// Decodes [provider] natively, or requests [side] x [side] pixels without upscaling. The caller disposes the image.
Future<ui.Image> decodeImageProvider(
  ImageProvider provider, {
  int? side,
  Duration timeout = const Duration(seconds: 15),
}) {
  final ImageProvider resolvedProvider = side == null ? provider : ResizeImage(provider, width: side, height: side);
  final ImageStream stream = resolvedProvider.resolve(ImageConfiguration.empty);
  final Completer<ui.Image> completer = Completer<ui.Image>();
  Timer? loadTimeout;
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, bool _) {
      loadTimeout?.cancel();
      stream.removeListener(listener);
      completer.complete(info.image.clone());
      info.dispose();
    },
    onError: (Object error, StackTrace? stackTrace) {
      loadTimeout?.cancel();
      stream.removeListener(listener);
      completer.completeError(error, stackTrace);
    },
  );
  if (timeout != Duration.zero) {
    loadTimeout = Timer(timeout, () {
      stream.removeListener(listener);
      completer.completeError(TimeoutException('Timeout occurred trying to load from $provider'));
    });
  }
  stream.addListener(listener);
  return completer.future;
}

Future<List<int>> _rankedColors(Uint8List rgba, int maxColors) async {
  if (maxColors <= 0) return const <int>[];
  final int len = rgba.length;
  final List<int> argb = <int>[];
  for (int i = 0; i < len; i += 4) {
    if (rgba[i + 3] == 0) continue;
    final int r = rgba[i];
    final int g = rgba[i + 1];
    final int b = rgba[i + 2];
    if (_isFilteredRgb(r & 0xf8, g & 0xf8, b & 0xf8)) continue;
    argb.add(0xFF000000 | (r << 16) | (g << 8) | b);
  }
  if (argb.isEmpty) return const <int>[];
  final Map<int, int> counts = (await QuantizerCelebi().quantize(argb, maxColors)).colorToCount;
  final List<int> ranked = <int>[
    for (final int color in counts.keys)
      if (!_isFilteredRgb((color >> 16) & 0xff, (color >> 8) & 0xff, color & 0xff)) color,
  ]..sort((int a, int b) => counts[b]!.compareTo(counts[a]!));
  return ranked;
}

/// Zero-allocation equivalent of `palette_generator`'s default HSL filter: drops near black (`L <= 0.05`),
/// near white (`L >= 0.95`), and the skin-tone band (`10 <= H <= 37 && S <= 0.82`).
bool _isFilteredRgb(int r, int g, int b) {
  final int maxC = r >= g ? (r >= b ? r : b) : (g >= b ? g : b);
  final int minC = r <= g ? (r <= b ? r : b) : (g <= b ? g : b);
  final int sum = maxC + minC;
  // Lightness = sum / 510.0. Near-black <= 0.05 (sum <= 25.5), near-white >= 0.95 (sum >= 484.5).
  if (sum <= 25 || sum >= 485) return true;
  final int delta = maxC - minC;
  if (delta == 0) return false;
  // Hue is in [10, 37] degrees ONLY when red is the maximum channel and green >= blue.
  if (maxC != r || g < b) return false;
  final double hue = 60.0 * (g - b) / delta;
  if (hue < 10.0 || hue > 37.0) return false;
  final int denom = sum <= 255 ? sum : (510 - sum);
  return delta <= 0.82 * denom;
}
