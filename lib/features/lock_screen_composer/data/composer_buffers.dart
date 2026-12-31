import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/painting.dart';

/// Maximum long side of the downsampled depth grid kept in RAM (~25 KB).
const int composerDepthGridLongSide = 216;

/// Decodes an R2 depth map [provider] into a lightweight grayscale [DepthMapGrid].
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
    final double threshold = serverFgThreshold ?? ClockZoneEvaluator.computeFgThreshold(gray);
    return DepthMapGrid(pixels: gray, width: decoded.width, height: decoded.height, fgThreshold: threshold);
  } finally {
    decoded.dispose();
  }
}

/// Decodes [provider] into a small [ReadabilityFrame] matching the wallpaper's natural aspect ratio.
Future<ReadabilityFrame?> loadComposerReadabilityFrame(ImageProvider provider, {Size? viewport, ui.Color? tint}) async {
  final Size screen = viewport != null && !viewport.isEmpty ? viewport : const Size(393, 852);
  final int frameHeight = (analysisWidth * screen.height / screen.width).round().clamp(108, 260);
  final ui.Image source = await decodeForFrame(provider, frameHeight * 2);
  try {
    final ui.Image frame = await renderReadabilityFrame(
      source,
      width: analysisWidth,
      height: frameHeight,
      platform: defaultTargetPlatform,
      tint: tint,
    );
    try {
      return await readabilityFrameOf(frame);
    } finally {
      frame.dispose();
    }
  } finally {
    source.dispose();
  }
}

/// Paints a smooth uniform top scrim matching the `spatial_tilt.frag` vertical falloff.
void paintComposerTopScrim(
  Canvas canvas,
  Size frame, {
  required double strength,
  double heightFraction = defaultScrimHeight,
}) {
  final double alpha = strength.clamp(0.0, 0.9);
  if (alpha <= 0 || heightFraction <= 0) return;
  final double endY = frame.height * heightFraction.clamp(0.05, 1.0);
  final Rect bounds = Offset.zero & frame;
  canvas.drawRect(
    bounds,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, endY),
        <ui.Color>[
          ui.Color.fromRGBO(0, 0, 0, alpha),
          ui.Color.fromRGBO(0, 0, 0, alpha * 0.55),
          const ui.Color(0x00000000),
        ],
        const <double>[0.0, 0.55, 1.0],
      ),
  );
}

/// Renders a depth-aware top scrim using `shaders/spatial_tilt.frag` with zero tilt so preview and export match 1:1.
Future<ui.Image?> renderDepthAwareScrimImage(
  ui.Image source,
  ui.Image depthMap, {
  required int width,
  required int height,
  required double scrimStrength,
  required double fgThreshold,
  double scrimHeight = defaultScrimHeight,
}) async {
  final ui.FragmentProgram program = await ui.FragmentProgram.fromAsset('shaders/spatial_tilt.frag');
  final ui.FragmentShader shader = program.fragmentShader();
  try {
    final Size size = Size(width.toDouble(), height.toDouble());
    final double clampedScrim = scrimStrength.clamp(0.0, 0.9);
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, source.width.toDouble())
      ..setFloat(3, source.height.toDouble())
      ..setFloat(4, 0.0)
      ..setFloat(5, 0.0)
      ..setFloat(6, 0.0)
      ..setFloat(7, clampedScrim)
      ..setFloat(8, clampedScrim > 0 ? scrimHeight.clamp(0.0, 1.0) : 0.0)
      ..setFloat(9, 1.0)
      ..setFloat(10, fgThreshold.clamp(0.0, 1.0))
      ..setImageSampler(0, source, filterQuality: FilterQuality.high)
      ..setImageSampler(1, depthMap, filterQuality: FilterQuality.medium);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(Offset.zero & size, Paint()..shader = shader);
    return await rasterizePicture(recorder.endRecording(), width, height);
  } finally {
    shader.dispose();
  }
}
