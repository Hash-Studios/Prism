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

/// Decodes [provider] to a [ui.Image] of at most [side] x [side] pixels. The caller disposes the image.
Future<ui.Image> decodeImageProvider(ImageProvider provider, {int side = 112}) {
  final ImageStream stream = ResizeImage(
    provider,
    width: side,
    height: side,
    policy: ResizeImagePolicy.fit,
  ).resolve(ImageConfiguration.empty);
  final Completer<ui.Image> completer = Completer<ui.Image>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, bool _) {
      stream.removeListener(listener);
      completer.complete(info.image.clone());
      info.dispose();
    },
    onError: (Object error, StackTrace? stackTrace) {
      stream.removeListener(listener);
      completer.completeError(error, stackTrace);
    },
  );
  stream.addListener(listener);
  return completer.future;
}

Future<List<int>> _rankedColors(Uint8List rgba, int maxColors) async {
  final List<int> argb = <int>[
    for (int i = 0; i < rgba.length; i += 4)
      if (rgba[i + 3] != 0) 0xFF000000 | rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2],
  ];
  if (argb.isEmpty) return const <int>[];
  final Map<int, int> counts = (await QuantizerCelebi().quantize(argb, maxColors)).colorToCount;
  return counts.keys.toList()..sort((int a, int b) => counts[b]!.compareTo(counts[a]!));
}
