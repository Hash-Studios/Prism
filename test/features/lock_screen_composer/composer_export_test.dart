import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/features/lock_screen_composer/data/composer_buffers.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/wallpaper_position/data/placement_renderer.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Red grows from left to right and green from top to bottom, so a colour names a place on the wall.
Future<ui.Image> _map(int width, int height, {int? grey}) async {
  final Uint8List rgba = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int i = (y * width + x) * 4;
      rgba[i] = grey ?? (x * 255 / (width - 1)).round();
      rgba[i + 1] = grey ?? (y * 255 / (height - 1)).round();
      rgba[i + 2] = grey ?? 0;
      rgba[i + 3] = 255;
    }
  }
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final ui.ImageDescriptor descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  return (await (await descriptor.instantiateCodec()).getNextFrame()).image;
}

Future<List<int> Function(int x, int y)> _export(ui.Image source, WallpaperPlacement placement) async {
  const int width = 197;
  final Uint8List file = (await renderPlacement(
    source,
    placement,
    width: width,
    height: 426,
    fillColor: const Color(0xFF000000),
    lossless: true,
  )).bytes;
  final ui.Image image = (await (await ui.instantiateImageCodec(file)).getNextFrame()).image;
  final ByteData data = (await image.toByteData())!;
  return (int x, int y) => <int>[for (int c = 0; c < 3; c++) data.getUint8((y * width + x) * 4 + c)];
}

void main() {
  const Size viewport = Size(393, 852);

  testWidgets('the clock check samples the same place of a square wall as the export', (tester) async {
    await tester.runAsync(() async {
      final ui.Image wall = await _map(800, 800);
      final ComposerBuffer buffer = await composerBufferOf(wall, viewport: viewport);
      expect(buffer.frame.width, buffer.frame.height);

      const ComposerTransform crop = ComposerTransform(dx: 0.6, dy: -0.4, zoom: 1.15);
      final List<int> Function(int, int) pixel = await _export(
        wall,
        WallpaperPlacement(dx: crop.dx, dy: crop.dy, zoom: crop.zoom),
      );
      for (final (double sx, double sy) in <(double, double)>[(0.1, 0.1), (0.5, 0.25), (0.9, 0.8)]) {
        final uv = ClockZoneEvaluator.screenToImageUv(
          sx: sx,
          sy: sy,
          imageAspect: buffer.frame.width / buffer.frame.height,
          screenAspect: viewport.aspectRatio,
          transform: crop,
        );
        final int x = (uv.u * buffer.frame.width).floor();
        final int y = (uv.v * buffer.frame.height).floor();
        final int offset = (y * buffer.frame.width + x) * 4;
        final List<int> out = pixel((sx * 197).floor(), (sy * 426).floor());
        expect(buffer.frame.rgba[offset], closeTo(out[0], 4));
        expect(buffer.frame.rgba[offset + 1], closeTo(out[1], 4));
      }
    });
  });

  testWidgets('the exported shade is as dark as the clock check assumes', (tester) async {
    await tester.runAsync(() async {
      final List<int> Function(int, int) pixel = await _export(
        await _map(197, 426, grey: 200),
        WallpaperPlacement(topScrimStrength: ScrimStrength.deep.opacity),
      );
      for (final double y in <double>[0.05, 0.2, 0.28, 0.33, 0.38, 0.5]) {
        final int row = (y * 426).floor();
        final double expected = 200 * (1 - ScrimStrength.deep.opacity * composerScrimFalloff((row + 0.5) / 426));
        expect(pixel(98, row)[0], closeTo(expected, 3), reason: 'at $y');
      }
    });
  });

  testWidgets('a depth-aware shade follows the crop and leaves the subject lit in the export', (tester) async {
    await tester.runAsync(() async {
      // The subject is the right half of a square wall.
      final Uint8List depth = Uint8List(100 * 100);
      for (int i = 0; i < depth.length; i++) {
        depth[i] = i % 100 < 50 ? 10 : 240;
      }
      final DepthMapGrid grid = DepthMapGrid(
        pixels: depth,
        width: 100,
        height: 100,
        fgThreshold: ClockZoneEvaluator.computeFgThreshold(depth),
      );
      final ui.Image wall = await _map(800, 800, grey: 200);
      Future<(int, int)> edges(double dx) async {
        final List<int> Function(int, int) pixel = await _export(
          wall,
          WallpaperPlacement(dx: dx, topScrimStrength: ScrimStrength.deep.opacity, scrimSubject: grid),
        );
        return (pixel(10, 20)[0], pixel(186, 20)[0]);
      }

      final double dark = 200 * (1 - ScrimStrength.deep.opacity);
      final double lit = 200 * (1 - ScrimStrength.deep.opacity * 0.15);
      final (int, int) centre = await edges(0);
      expect(centre.$1, closeTo(dark, 3));
      expect(centre.$2, closeTo(lit, 3));
      final (int, int) right = await edges(1);
      expect(right.$1, closeTo(lit, 3));
      expect(right.$2, closeTo(lit, 3));
    });
  });

  testWidgets('a flat depth map gives no subject', (tester) async {
    await tester.runAsync(() async {
      Future<DepthMapGrid?> load(int grey) async {
        final ui.Image image = await _map(40, 80, grey: grey);
        final Uint8List png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        return loadDepthMapGrid(MemoryImage(png), serverFgThreshold: 0.75);
      }

      expect(await load(240), isNull);
      expect(await load(10), isNull);
    });
  });
}
