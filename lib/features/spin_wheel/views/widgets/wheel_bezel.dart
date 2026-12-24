import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/features/spin_wheel/domain/bulb_pattern.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_geometry.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_palette.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const int wheelBulbCount = 16;

final Paint _bulbSocketPaint = Paint();
final Paint _bulbRimPaint = Paint()..style = PaintingStyle.stroke;
final Paint _bulbGlowPaint = Paint();
final Paint _bulbBodyPaint = Paint();
final Paint _bulbGlintPaint = Paint();

const List<double> _bulbGlowStops = <double>[0, 0.35, 0.68, 1];

/// Paints one bulb at [center]. [lit] runs from 0 (dim gold) to 1 (a near white core with a soft glow).
void paintBulb(Canvas canvas, Offset center, double radius, double lit, WheelGold gold) {
  final Color unlit = Color.lerp(gold.deep, gold.dark, 0.7)!;
  final Color core = gold.glint;
  _bulbSocketPaint.color = Color.lerp(gold.dark, gold.ink, 0.5)!;
  canvas.drawCircle(center, radius * 1.38, _bulbSocketPaint);

  _bulbRimPaint
    ..strokeWidth = radius * 0.22
    ..color = gold.highlight.withValues(alpha: 0.28);
  canvas.drawCircle(center, radius * 1.38, _bulbRimPaint);

  if (lit > 0.12) {
    final double glow = math.pow(lit, 1.6).toDouble();
    final double haloRadius = radius * 3.1;
    _bulbGlowPaint.shader = ui.Gradient.radial(center, haloRadius, <Color>[
      gold.base.withValues(alpha: 0.6 * glow),
      gold.base.withValues(alpha: 0.34 * glow),
      gold.base.withValues(alpha: 0.1 * glow),
      gold.base.withValues(alpha: 0),
    ], _bulbGlowStops);
    canvas.drawCircle(center, haloRadius, _bulbGlowPaint);
  }

  _bulbBodyPaint.shader = ui.Gradient.radial(center.translate(-radius * 0.3, -radius * 0.35), radius * 1.9, <Color>[
    Color.lerp(unlit, core, lit)!,
    Color.lerp(gold.dark, gold.base, lit)!,
  ]);
  canvas.drawCircle(center, radius, _bulbBodyPaint);

  _bulbGlintPaint.color = gold.glint.withValues(alpha: 0.28 + 0.4 * lit);
  canvas.drawCircle(center.translate(-radius * 0.3, -radius * 0.34), radius * 0.24, _bulbGlintPaint);
}

/// The static part of the wheel: the soft shadow, the gold bezel and the dark ring inside it. It does not turn and it
/// does not repaint on bulb frames. [WheelBulbsPainter] paints the bulbs on top.
class WheelBezelPainter extends CustomPainter {
  WheelBezelPainter({required this.geometry, required this.palette});

  final WheelGeometry geometry;
  final WheelPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double outer = geometry.radius;
    final double inner = outer - geometry.bezelWidth;
    final WheelGold gold = palette.gold;
    final Rect bounds = Rect.fromCircle(center: c, radius: outer);

    canvas.drawCircle(
      c.translate(0, geometry.diameter * 0.035),
      outer * 0.98,
      Paint()
        ..color = palette.colorScheme.scrim.withValues(alpha: palette.dark ? 0.55 : 0.3)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, geometry.diameter * 0.04),
    );

    final Path ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(bounds)
      ..addOval(Rect.fromCircle(center: c, radius: inner));
    canvas.drawPath(
      ring,
      Paint()
        ..shader = SweepGradient(
          colors: gold.metal,
          transform: const GradientRotation(-math.pi * 0.62),
        ).createShader(bounds),
    );
    canvas.drawCircle(
      c,
      outer - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = gold.dark.withValues(alpha: 0.7),
    );
    canvas.drawCircle(
      c,
      outer - geometry.diameter * 0.011,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = geometry.diameter * 0.006
        ..shader = SweepGradient(
          colors: <Color>[
            gold.highlight.withValues(alpha: 0.2),
            gold.glint.withValues(alpha: 0.75),
            gold.highlight.withValues(alpha: 0.2),
            gold.highlight.withValues(alpha: 0.05),
            gold.highlight.withValues(alpha: 0.2),
          ],
          stops: const <double>[0, 0.12, 0.3, 0.7, 1],
          transform: const GradientRotation(-math.pi * 0.9),
        ).createShader(bounds),
    );
    canvas.drawCircle(
      c,
      inner + 0.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = gold.dark.withValues(alpha: 0.85),
    );

    final double ringOuter = inner;
    final Rect ringBounds = Rect.fromCircle(center: c, radius: ringOuter);
    canvas.drawCircle(
      c,
      ringOuter,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color.lerp(palette.ink, palette.shine, 0.12)!, palette.ink],
        ).createShader(ringBounds),
    );
  }

  @override
  bool shouldRepaint(WheelBezelPainter oldDelegate) =>
      oldDelegate.geometry != geometry || oldDelegate.palette.colorScheme != palette.colorScheme;
}

/// The bulbs on the bezel. It repaints when [frame] changes, which is a bulb change, never a layout change.
class WheelBulbsPainter extends CustomPainter {
  WheelBulbsPainter({required this.geometry, required this.palette, required this.frame}) : super(repaint: frame);

  final WheelGeometry geometry;
  final WheelPalette palette;
  final ValueListenable<BulbFrame> frame;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final BulbFrame bulbs = frame.value;
    const double step = 2 * math.pi / wheelBulbCount;
    for (int k = 0; k < wheelBulbCount; k++) {
      final double a = -math.pi / 2 + (k + 0.5) * step;
      final Offset p = c + Offset(math.cos(a), math.sin(a)) * geometry.bulbOrbit;
      paintBulb(canvas, p, geometry.bulbRadius, bulbs.intensity(k), palette.gold);
    }
  }

  @override
  bool shouldRepaint(WheelBulbsPainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.palette.colorScheme != palette.colorScheme ||
      oldDelegate.frame != frame;
}
