import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart';
import 'package:Prism/features/wallpaper_position/domain/placement_geometry.dart';
import 'package:flutter/painting.dart';

/// Maximum long side of the downsampled depth grid kept in RAM (~25 KB).
const int composerDepthGridLongSide = 216;

/// Decodes an R2 depth map [provider] into a lightweight grayscale [DepthMapGrid]. A flat map has no subject to
/// protect or to clear, so it gives null.
Future<DepthMapGrid?> loadDepthMapGrid(ImageProvider provider, {double? serverFgThreshold}) async {
  final ui.Image decoded = await decodeForFrame(provider, composerDepthGridLongSide);
  try {
    final ByteData? rgba = await decoded.toByteData();
    if (rgba == null) return null;
    final Uint8List bytes = rgba.buffer.asUint8List();
    final int pixelCount = decoded.width * decoded.height;
    if (bytes.length < pixelCount * 4) return null;
    final Uint8List gray = Uint8List(pixelCount);
    for (int i = 0, offset = 0; i < pixelCount; i++, offset += 4) {
      gray[i] = bytes[offset];
    }
    if (ClockZoneEvaluator.isFlatDepth(gray)) return null;
    final double threshold = serverFgThreshold ?? ClockZoneEvaluator.computeFgThreshold(gray);
    return DepthMapGrid(pixels: gray, width: decoded.width, height: decoded.height, fgThreshold: threshold);
  } finally {
    decoded.dispose();
  }
}

/// The pixels the clock check reads, with the size of the picture they were made from.
typedef ComposerBuffer = ({ReadabilityFrame frame, Size imageSize});

/// Decodes [provider] into a small [ComposerBuffer] of the whole wall. The clock check applies the crop itself.
Future<ComposerBuffer> loadComposerBuffer(ImageProvider provider, {required Size viewport, ui.Color? tint}) async {
  final ui.Image source = await decodeForFrame(provider, _frameHeight(viewport) * 2);
  try {
    return await composerBufferOf(source, viewport: viewport, tint: tint);
  } finally {
    source.dispose();
  }
}

/// [source] scaled down until it just covers the analysis frame of [viewport], with nothing cut off.
Future<ComposerBuffer> composerBufferOf(ui.Image source, {required Size viewport, ui.Color? tint}) async {
  final Size image = Size(source.width.toDouble(), source.height.toDouble());
  final Size target = Size(analysisWidth.toDouble(), _frameHeight(viewport).toDouble());
  final double scale = math.min(1, PlacementGeometry.coverScale(image, target));
  final int width = math.max(2, (image.width * scale).round());
  final int height = math.max(2, (image.height * scale).round());
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    Offset.zero & image,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = tint == null ? null : ui.ColorFilter.mode(tint, BlendMode.hue),
  );
  final ui.Image small = await rasterizePicture(recorder.endRecording(), width, height);
  try {
    return (frame: await readabilityFrameOf(small), imageSize: image);
  } finally {
    small.dispose();
  }
}

int _frameHeight(Size viewport) {
  final Size screen = viewport.isEmpty ? const Size(393, 852) : viewport;
  return (analysisWidth * screen.height / screen.width).round().clamp(108, 260);
}

/// An image the size of [grid] whose alpha is how much of the top scrim reaches each pixel. The caller disposes it.
Future<ui.Image> subjectShadeMask(DepthMapGrid grid) {
  final Uint8List rgba = Uint8List(grid.width * grid.height * 4);
  for (int i = 0; i < grid.width * grid.height; i++) {
    rgba[i * 4 + 3] = (composerSubjectShade(grid.pixels[i] / 255.0, grid.fgThreshold) * 255.0).round();
  }
  final Completer<ui.Image> done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, grid.width, grid.height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// Paints the Lock Screen top scrim over [frame]. The preview and the export both paint through here.
///
/// [subjectMask] is a [subjectShadeMask] of the wall, and [wallRect] is where the whole wall sits in the frame. With
/// them the subject stays lit.
void paintComposerTopScrim(
  Canvas canvas,
  Size frame, {
  required double strength,
  ui.Image? subjectMask,
  Rect? wallRect,
}) {
  final double alpha = strength.clamp(0.0, 0.9);
  if (alpha <= 0) return;
  final Rect bounds = Offset.zero & frame;
  const int steps = 16;
  final Paint shade = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      Offset(0, frame.height * defaultScrimHeight),
      <ui.Color>[
        for (int i = 0; i <= steps; i++)
          ui.Color.fromRGBO(0, 0, 0, alpha * composerScrimFalloff(defaultScrimHeight * i / steps)),
      ],
      <double>[for (int i = 0; i <= steps; i++) i / steps],
    );
  if (subjectMask == null || wallRect == null) {
    canvas.drawRect(bounds, shade);
    return;
  }
  canvas
    ..saveLayer(bounds, Paint())
    ..drawRect(bounds, shade)
    ..drawImageRect(
      subjectMask,
      Offset.zero & Size(subjectMask.width.toDouble(), subjectMask.height.toDouble()),
      wallRect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..filterQuality = FilterQuality.medium,
    )
    ..restore();
}
