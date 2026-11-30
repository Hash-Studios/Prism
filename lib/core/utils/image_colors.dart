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
  final List<int> argb = <int>[
    for (int i = 0; i < rgba.length; i += 4)
      if (rgba[i + 3] != 0 &&
          !_isFiltered(0xff000000 | (rgba[i] & 0xf8) << 16 | (rgba[i + 1] & 0xf8) << 8 | rgba[i + 2] & 0xf8))
        0xFF000000 | rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2],
  ];
  if (argb.isEmpty) return const <int>[];
  final Map<int, int> counts = (await QuantizerCelebi().quantize(argb, maxColors)).colorToCount;
  final List<int> ranked = counts.keys.where((int color) => !_isFiltered(color)).toList()
    ..sort((int a, int b) => counts[b]!.compareTo(counts[a]!));
  return ranked;
}

/// palette_generator's default filter: drops near black, near white, and the skin-tone band.
bool _isFiltered(int argb) {
  final HSLColor hsl = HSLColor.fromColor(Color(argb));
  if (hsl.lightness <= 0.05 || hsl.lightness >= 0.95) return true;
  return hsl.hue >= 10 && hsl.hue <= 37 && hsl.saturation <= 0.82;
}
