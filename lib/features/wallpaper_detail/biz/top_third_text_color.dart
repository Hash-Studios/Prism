import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/theme/contrast.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

/// The black shade iOS draws behind white lock screen text: this strong at the top, and gone at [lockShadeHeight] of the
/// screen.
const double lockShadeAlpha = 0.25;
const double lockShadeHeight = 0.4;

/// Where the date and the clock are on the lock screen mock, as fractions of the screen. Measured on the real screens.
ui.Rect get _clockText => defaultTargetPlatform == TargetPlatform.iOS
    ? const ui.Rect.fromLTRB(0.22, 0.09, 0.78, 0.24)
    : const ui.Rect.fromLTRB(0.24, 0.17, 0.76, 0.33);

/// Black or white text, whichever reads on the top third of [image], where the clock sits.
/// Pass a small decode, about 32 px wide: the colour is the average of its top rows.
///
/// With a [tint] the top third is measured as the preview shows it, under a hue blend of that colour.
/// With a [viewport] the wall is measured as `BoxFit.cover` shows it on a screen of that shape, and only where the lock
/// screen date and clock are. White text also gets [lockShadeAlpha] behind it, so it may sit on a slightly brighter
/// wall than black text may sit on a darker one.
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

/// The pixels of [image] behind the clock on a screen of shape [viewport]. The whole top third without one.
({int left, int top, int right, int bottom}) _behindClock(ui.Image image, ui.Size? viewport) {
  final int width = image.width;
  final int height = image.height;
  if (viewport == null || viewport.isEmpty) {
    return (left: 0, top: 0, right: width, bottom: (height / 3).ceil().clamp(1, height));
  }
  final double scale = math.max(viewport.width / width, viewport.height / height);
  final ui.Size shown = viewport / scale;
  final ui.Rect clock = _clockText;
  int x(double share) => ((width - shown.width) / 2 + share * shown.width).round();
  int y(double share) => ((height - shown.height) / 2 + share * shown.height).round();
  final int left = x(clock.left).clamp(0, width - 1);
  final int top = y(clock.top).clamp(0, height - 1);
  return (
    left: left,
    top: top,
    right: x(clock.right).clamp(left + 1, width),
    bottom: y(clock.bottom).clamp(top + 1, height),
  );
}

Future<ui.Color> _readableOn(ui.Image image, ui.Size? viewport) async {
  final ByteData? data = await image.toByteData();
  if (data == null || image.width == 0 || image.height == 0) return const ui.Color(0xFFFFFFFF);
  final ({int left, int top, int right, int bottom}) area = _behindClock(image, viewport);
  double red = 0;
  double green = 0;
  double blue = 0;
  final int pixels = (area.bottom - area.top) * (area.right - area.left);
  for (int y = area.top; y < area.bottom; y++) {
    for (int x = area.left; x < area.right; x++) {
      final int offset = (y * image.width + x) * 4;
      red += data.getUint8(offset);
      green += data.getUint8(offset + 1);
      blue += data.getUint8(offset + 2);
    }
  }
  final ui.Color wall = ui.Color.fromARGB(
    255,
    (red / pixels).round(),
    (green / pixels).round(),
    (blue / pixels).round(),
  );
  if (viewport == null || viewport.isEmpty) return onColor(wall);
  const ui.Color black = ui.Color(0xFF000000);
  const ui.Color white = ui.Color(0xFFFFFFFF);
  final double shade = lockShadeAlpha * (1 - _clockText.center.dy / lockShadeHeight);
  final ui.Color shaded = ui.Color.alphaBlend(black.withValues(alpha: shade), wall);
  return contrastRatio(black, wall) > contrastRatio(white, shaded) ? black : white;
}
