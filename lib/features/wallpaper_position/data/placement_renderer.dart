import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/core/utils/image_colors.dart';
import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:Prism/features/lock_screen_composer/data/composer_buffers.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart' show DepthMapGrid;
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/placement_geometry.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/painting.dart';

/// Size of the picture the palette is read from.
const int _paletteSide = 64;

/// Draws [source] as [placement] says onto a canvas of [width] x [height] pixels and encodes it, see
/// [encodeWallpaper].
///
/// It uses the same recorder and rasterize steps as the editor export. [WallpaperPlacement.fixes] go on top, on the
/// zones of [platform].
Future<EncodedImage> renderPlacement(
  ui.Image source,
  WallpaperPlacement placement, {
  required int width,
  required int height,
  required ui.Color fillColor,
  bool lossless = false,
  TargetPlatform? platform,
}) async {
  final ui.Size frame = ui.Size(width.toDouble(), height.toDouble());
  final ui.Size image = ui.Size(source.width.toDouble(), source.height.toDouble());
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  final Rect bounds = Offset.zero & frame;
  canvas.clipRect(bounds);
  final ui.Size content = PlacementGeometry.contentSize(image, frame, placement.fit);
  final Offset shift = PlacementGeometry.translation(content, frame, placement);
  final Rect sourceRect = Offset.zero & image;
  final DepthMapGrid? subject = placement.topScrimStrength > 0 && placement.fit == PlacementFit.fill
      ? placement.scrimSubject
      : null;
  final ui.Image? subjectMask = subject == null ? null : await subjectShadeMask(subject);
  void drawWall(Canvas canvas, Paint photo) {
    switch (placement.fit) {
      case PlacementFit.fill:
        canvas.drawImageRect(source, sourceRect, Offset.zero & content, photo);
      case PlacementFit.fitBlur:
        final double cover = PlacementGeometry.coverScale(image, frame);
        final Rect coverRect = Rect.fromCenter(
          center: bounds.center,
          width: image.width * cover,
          height: image.height * cover,
        );
        final double sigma = PlacementGeometry.blurFraction * math.min(frame.width, frame.height);
        canvas.drawImageRect(
          source,
          sourceRect,
          coverRect,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.mirror),
        );
        canvas.drawImageRect(source, sourceRect, PlacementGeometry.containRect(image, frame), photo);
      case PlacementFit.fitColor:
        canvas.drawRect(bounds, Paint()..color = fillColor);
        canvas.drawImageRect(source, sourceRect, PlacementGeometry.containRect(image, frame), photo);
    }
  }

  void drawPlaced(Canvas canvas, Paint photo) {
    canvas
      ..save()
      ..translate(shift.dx, shift.dy)
      ..scale(placement.zoom);
    drawWall(canvas, photo);
    canvas.restore();
    if (placement.dim > 0) {
      canvas.drawRect(bounds, Paint()..color = ui.Color.fromRGBO(0, 0, 0, placement.dim));
    }
    if (placement.topScrimStrength > 0) {
      paintComposerTopScrim(
        canvas,
        frame,
        strength: placement.topScrimStrength,
        subjectMask: subjectMask,
        wallRect: shift & (content * placement.zoom),
      );
    }
  }

  drawPlaced(canvas, Paint()..filterQuality = FilterQuality.high);
  paintReadabilityFixes(
    canvas,
    frame,
    placement.fixes,
    platform: platform ?? defaultTargetPlatform,
    redraw: drawPlaced,
  );
  final ui.Image rendered;
  try {
    rendered = await rasterizePicture(recorder.endRecording(), width, height);
  } finally {
    subjectMask?.dispose();
  }
  try {
    return await encodeWallpaper(rendered, lossless: lossless);
  } finally {
    rendered.dispose();
  }
}

/// The most common colour of [source], read from a 64 x 64 copy. Falls back to [fallback] for a blank picture.
Future<ui.Color> dominantColorOf(ui.Image source, {ui.Color fallback = const ui.Color(0xFF000000)}) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    Offset.zero & ui.Size(source.width.toDouble(), source.height.toDouble()),
    Rect.fromLTWH(0, 0, _paletteSide.toDouble(), _paletteSide.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final ui.Image small = await rasterizePicture(recorder.endRecording(), _paletteSide, _paletteSide);
  try {
    return (await imageColors(small)).firstOrNull ?? fallback;
  } finally {
    small.dispose();
  }
}
