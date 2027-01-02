import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/theme/contrast.dart';

/// Black or white text, whichever reads on the top third of [image], where the clock sits.
/// Pass a small decode, about 32 px wide: the colour is the average of its top rows.
///
/// With a [tint] the top third is measured as the preview shows it, under a hue blend of that colour.
/// With a [viewport] only the part that `BoxFit.cover` shows in a box of that shape counts.
Future<ui.Color> textColorForTopThird(ui.Image image, {ui.Color? tint, ui.Size? viewport}) async {
  final ui.Image shown = tint == null ? image : await _withHue(image, tint);
  try {
    return await _readableOn(shown, viewport);
  } finally {
    if (!identical(shown, image)) shown.dispose();
  }
}

Future<ui.Image> _withHue(ui.Image image, ui.Color tint) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Paint paint = ui.Paint()..colorFilter = ui.ColorFilter.mode(tint, ui.BlendMode.hue);
  ui.Canvas(recorder).drawImage(image, ui.Offset.zero, paint);
  final ui.Picture picture = recorder.endRecording();
  try {
    return await picture.toImage(image.width, image.height);
  } finally {
    picture.dispose();
  }
}

/// The pixels of [image] that a centred `BoxFit.cover` shows in [viewport]. All of them without one.
({int left, int top, int right, int bottom}) _covered(ui.Image image, ui.Size? viewport) {
  final int width = image.width;
  final int height = image.height;
  if (viewport == null || viewport.isEmpty) return (left: 0, top: 0, right: width, bottom: height);
  final double scale = math.max(viewport.width / width, viewport.height / height);
  final int left = ((width - viewport.width / scale) / 2).round().clamp(0, width - 1);
  final int top = ((height - viewport.height / scale) / 2).round().clamp(0, height - 1);
  return (left: left, top: top, right: math.max(left + 1, width - left), bottom: math.max(top + 1, height - top));
}

Future<ui.Color> _readableOn(ui.Image image, ui.Size? viewport) async {
  final ByteData? data = await image.toByteData();
  if (data == null || image.width == 0 || image.height == 0) return const ui.Color(0xFFFFFFFF);
  final ({int left, int top, int right, int bottom}) shown = _covered(image, viewport);
  final int rows = ((shown.bottom - shown.top) / 3).ceil();
  double red = 0;
  double green = 0;
  double blue = 0;
  final int pixels = rows * (shown.right - shown.left);
  for (int y = shown.top; y < shown.top + rows; y++) {
    for (int x = shown.left; x < shown.right; x++) {
      final int offset = (y * image.width + x) * 4;
      red += data.getUint8(offset);
      green += data.getUint8(offset + 1);
      blue += data.getUint8(offset + 2);
    }
  }
  return onColor(ui.Color.fromARGB(255, (red / pixels).round(), (green / pixels).round(), (blue / pixels).round()));
}
