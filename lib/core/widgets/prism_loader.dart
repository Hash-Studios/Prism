import 'dart:ui' show PathMetric;

import 'package:Prism/core/motion/prism_motion.dart';
import 'package:flutter/material.dart';

/// The Prism mark drawn in three steps: the outline, the centre ridge, then the two facets in the accent colour.
/// [PrismLoader] loops the steps while something loads. [PrismLoader.progress] shows the steps for a value from 0 to 1,
/// for example a pull distance. With reduce motion on, the looping loader holds the finished mark.
class PrismLoader extends StatefulWidget {
  const PrismLoader({super.key, this.size = 28}) : progress = null;

  const PrismLoader.progress(double this.progress, {super.key, this.size = 28});

  /// Null loops. Otherwise 0 shows nothing, 1/3 the outline, 2/3 the ridge, 1 the filled mark.
  final double? progress;
  final double size;

  @override
  State<PrismLoader> createState() => _PrismLoaderState();
}

class _PrismLoaderState extends State<PrismLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: PrismDurations.shimmer);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PrismLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.progress == null && !context.reduceMotion) {
      if (!_loop.isAnimating) _loop.repeat();
    } else {
      _loop.stop();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double? progress = widget.progress;
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: progress != null || context.reduceMotion
              ? PrismMarkPainter(t: progress ?? 1, ink: cs.onSurface, fill: cs.primary)
              : PrismMarkPainter(animation: _loop, ink: cs.onSurface, fill: cs.primary),
        ),
      ),
    );
  }
}

class _PrismMarkGeometry {
  _PrismMarkGeometry(Size size)
    : strokeWidth = size.width / 14,
      apex = _point(size, 7, 0),
      bottom = _point(size, 7, 15.13),
      leftFacet = Path()
        ..addPolygon(<Offset>[_point(size, 7, 0), _point(size, 7, 15.13), _point(size, 0, 12.12)], true),
      rightFacet = Path()
        ..addPolygon(<Offset>[_point(size, 7, 0), _point(size, 14, 12.12), _point(size, 7, 15.13)], true),
      kite = Path()
        ..addPolygon(<Offset>[
          _point(size, 7, 0),
          _point(size, 14, 12.12),
          _point(size, 7, 15.13),
          _point(size, 0, 12.12),
        ], true) {
    kiteMetric = kite.computeMetrics().first;
    kiteLength = kiteMetric.length;
  }

  static Offset _point(Size size, double x, double y) {
    final double h = size.height * 0.82;
    final double w = h * 14 / 16;
    final Offset o = Offset((size.width - w) / 2, (size.height - h) / 2);
    return o + Offset(x / 14 * w, y / 15.13 * h);
  }

  final double strokeWidth;
  final Offset apex;
  final Offset bottom;
  final Path leftFacet;
  final Path rightFacet;
  final Path kite;
  late final PathMetric kiteMetric;
  late final double kiteLength;
}

const int _maxGeometryCacheEntries = 16;
final Map<Size, _PrismMarkGeometry> _geometryCache = <Size, _PrismMarkGeometry>{};
final Paint _facePaint = Paint();
final Paint _linePaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

_PrismMarkGeometry _geometryFor(Size size) {
  final _PrismMarkGeometry? cached = _geometryCache[size];
  if (cached != null) return cached;
  if (_geometryCache.length >= _maxGeometryCacheEntries) {
    _geometryCache.remove(_geometryCache.keys.first);
  }
  final _PrismMarkGeometry created = _PrismMarkGeometry(size);
  _geometryCache[size] = created;
  return created;
}

/// Paints the Prism mark (the kite in `prismVector`, 14 by 16) up to step [t].
class PrismMarkPainter extends CustomPainter {
  PrismMarkPainter({
    double t = 1,
    required this.ink,
    required this.fill,
    double opacity = 1,
    Animation<double>? animation,
  }) : _t = t,
       _opacity = opacity,
       _animation = animation,
       super(repaint: animation);

  final double _t;
  final double _opacity;
  final Animation<double>? _animation;
  final Color ink;
  final Color fill;

  double get t {
    final Animation<double>? animation = _animation;
    if (animation == null) return _t;
    // Build the mark over 75 % of the loop, hold it, then fade it out for the next pass.
    return PrismCurves.enter.transform((animation.value / 0.75).clamp(0.0, 1.0));
  }

  double get opacity {
    final Animation<double>? animation = _animation;
    if (animation == null) return _opacity;
    final double v = animation.value;
    return v < 0.88 ? 1 : 1 - (v - 0.88) / 0.12;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double currentT = t;
    final double currentOpacity = opacity;
    if (currentT <= 0 || currentOpacity <= 0) return;

    final _PrismMarkGeometry geom = _geometryFor(size);
    final double outline = (currentT * 3).clamp(0.0, 1.0);
    final double ridge = (currentT * 3 - 1).clamp(0.0, 1.0);
    final double facets = (currentT * 3 - 2).clamp(0.0, 1.0);

    if (facets > 0) {
      _facePaint.color = fill.withValues(alpha: fill.a * facets * currentOpacity);
      canvas.drawPath(geom.leftFacet, _facePaint);
      _facePaint.color = fill.withValues(alpha: fill.a * facets * currentOpacity * 0.6);
      canvas.drawPath(geom.rightFacet, _facePaint);
    }

    _linePaint
      ..color = ink.withValues(alpha: ink.a * currentOpacity)
      ..strokeWidth = geom.strokeWidth;
    if (outline >= 1) {
      canvas.drawPath(geom.kite, _linePaint);
    } else {
      canvas.drawPath(geom.kiteMetric.extractPath(0, geom.kiteLength * outline), _linePaint);
    }
    if (ridge > 0) canvas.drawLine(geom.apex, Offset.lerp(geom.apex, geom.bottom, ridge)!, _linePaint);
  }

  @override
  bool shouldRepaint(PrismMarkPainter old) =>
      old.ink != ink ||
      old.fill != fill ||
      old._animation != _animation ||
      (_animation == null && (old._t != _t || old._opacity != _opacity));
}
