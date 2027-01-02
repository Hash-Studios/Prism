import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/theme/contrast.dart';

/// The black shade iOS draws behind white lock screen text: this strong at the top, and gone at [lockShadeHeight] of the
/// screen.
const double lockShadeAlpha = 0.25;
const double lockShadeHeight = 0.4;

/// A full screen of [size] and where the lock screen date and clock are on it, both in logical points.
typedef LockClockArea = ({ui.Size size, ui.Rect text});

/// Black or white text, whichever reads on the top third of [image], where the clock sits.
/// Pass a small decode, about 32 px wide: the colour is the average of its top rows.
///
/// With a [tint] the top third is measured as the preview shows it, under a hue blend of that colour.
/// With a [screen] the wall is measured as `BoxFit.cover` shows it there, and only in [LockClockArea.text], where the lock
/// screen date and clock are. White text also gets the [lockShadeAlpha] shade, so that counts for it.
Future<ui.Color> textColorForTopThird(ui.Image image, {ui.Color? tint, LockClockArea? screen}) async {
  final ui.Image shown = tint == null ? image : await _withHue(image, tint);
  try {
    return await _readableOn(shown, screen);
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

/// Pixel range `[start, end)` for a continuous `[a, b]` interval on an axis of length [limit].
({int start, int end}) _band(double a, double b, int limit) {
  final int start = a.round();
  final int end = b.round();
  if (end > start) {
    final int clampedStart = start.clamp(0, limit - 1);
    return (start: clampedStart, end: end.clamp(clampedStart + 1, limit));
  }
  final int pixel = ((a + b) / 2).floor().clamp(0, limit - 1);
  return (start: pixel, end: pixel + 1);
}

/// The pixels of [image] behind the clock of [screen]. The whole top third without one.
({int left, int top, int right, int bottom}) _behindClock(ui.Image image, LockClockArea? screen) {
  final int width = image.width;
  final int height = image.height;
  if (screen == null) return (left: 0, top: 0, right: width, bottom: (height / 3).ceil().clamp(1, height));
  final double scale = math.max(screen.size.width / width, screen.size.height / height);
  final double left = (width - screen.size.width / scale) / 2;
  final double top = (height - screen.size.height / scale) / 2;
  final ({int start, int end}) cols = _band(left + screen.text.left / scale, left + screen.text.right / scale, width);
  final ({int start, int end}) rows = _band(top + screen.text.top / scale, top + screen.text.bottom / scale, height);
  return (left: cols.start, top: rows.start, right: cols.end, bottom: rows.end);
}

Future<ui.Color> _readableOn(ui.Image image, LockClockArea? screen) async {
  final ByteData? data = await image.toByteData();
  if (data == null || image.width == 0 || image.height == 0) return const ui.Color(0xFFFFFFFF);
  final ({int left, int top, int right, int bottom}) area = _behindClock(image, screen);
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
  if (screen == null) return onColor(wall);
  const ui.Color black = ui.Color(0xFF000000);
  const ui.Color white = ui.Color(0xFFFFFFFF);
  final double depth = screen.text.center.dy / screen.size.height / lockShadeHeight;
  final double shade = lockShadeAlpha * (1 - depth).clamp(0.0, 1.0);
  final ui.Color shaded = ui.Color.alphaBlend(black.withValues(alpha: shade), wall);
  return contrastRatio(black, wall) > contrastRatio(white, shaded) ? black : white;
}
