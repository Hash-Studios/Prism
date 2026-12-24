import 'dart:ui' as ui;

import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// An inclusive area of canvas pixels.
typedef PlaceArea = ({int x0, int y0, int x1, int y1});

/// The canvas as one sharp image: pinch to zoom, drag to move, tap to pick a pixel. With [selectingArea] a drag
/// selects an area instead of moving the canvas.
class PlaceCanvasView extends StatefulWidget {
  const PlaceCanvasView({
    super.key,
    required this.pixels,
    this.cursor,
    this.highlight,
    this.onTapPixel,
    this.selectingArea = false,
    this.area,
    this.onArea,
    this.onInteraction,
  });

  /// Palette index per pixel, y * 90 + x.
  final Uint8List pixels;
  final ({int x, int y})? cursor;

  /// When set, every other pixel is dimmed ("find my pixels").
  final Set<int>? highlight;
  final void Function(int x, int y)? onTapPixel;
  final bool selectingArea;
  final PlaceArea? area;
  final ValueChanged<PlaceArea>? onArea;
  final VoidCallback? onInteraction;

  @override
  State<PlaceCanvasView> createState() => _PlaceCanvasViewState();
}

class _PlaceCanvasViewState extends State<PlaceCanvasView> {
  ui.Image? _image;
  final TransformationController _zoom = TransformationController();
  double _scaleBeforeInteraction = 1;
  int _generation = 0;
  ({int x, int y})? _dragStart;

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(PlaceCanvasView old) {
    super.didUpdateWidget(old);
    if (!identical(old.pixels, widget.pixels) || !setEquals(old.highlight, widget.highlight)) _rebuild();
  }

  void _rebuild() {
    final int generation = ++_generation;
    final Uint8List rgba = placeRgba(widget.pixels, highlight: widget.highlight);
    ui.decodeImageFromPixels(rgba, placeWidth, placeHeight, ui.PixelFormat.rgba8888, (ui.Image image) {
      if (!mounted || generation != _generation) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
      });
    });
  }

  @override
  void dispose() {
    _generation++;
    _image?.dispose();
    _zoom.dispose();
    super.dispose();
  }

  ({int x, int y}) _pixelAt(Offset local, double cell) =>
      (x: (local.dx / cell).floor().clamp(0, placeWidth - 1), y: (local.dy / cell).floor().clamp(0, placeHeight - 1));

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double cell = (constraints.maxWidth / placeWidth)
            .clamp(0, constraints.maxHeight / placeHeight)
            .toDouble();
        if (cell <= 0) return const SizedBox.shrink();
        final Size size = Size(cell * placeWidth, cell * placeHeight);
        final Widget canvas = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.onTapPixel == null || widget.selectingArea
              ? null
              : (TapUpDetails d) {
                  final ({int x, int y}) p = _pixelAt(d.localPosition, cell);
                  widget.onTapPixel!(p.x, p.y);
                },
          // The area starts where the finger went down, not where the drag was recognised.
          onPanDown: widget.selectingArea ? (DragDownDetails d) => _dragStart = _pixelAt(d.localPosition, cell) : null,
          onPanUpdate: widget.selectingArea
              ? (DragUpdateDetails d) {
                  final ({int x, int y})? start = _dragStart;
                  if (start == null) return;
                  final ({int x, int y}) end = _pixelAt(d.localPosition, cell);
                  widget.onArea?.call((
                    x0: start.x < end.x ? start.x : end.x,
                    y0: start.y < end.y ? start.y : end.y,
                    x1: start.x < end.x ? end.x : start.x,
                    y1: start.y < end.y ? end.y : start.y,
                  ));
                }
              : null,
          child: CustomPaint(
            size: size,
            painter: _PlacePainter(
              zoom: _zoom,
              marks: widget.highlight,
              image: _image,
              cell: cell,
              cursor: widget.cursor,
              area: widget.area,
              cursorColor: cs.primary,
              halo: cs.surface,
              outline: cs.onSurface.withValues(alpha: 0.12),
            ),
          ),
        );
        return Semantics(
          label: context.l10n.placeCanvasSemantics,
          child: Center(
            child: InteractiveViewer(
              transformationController: _zoom,
              minScale: 1,
              maxScale: 24,
              panEnabled: !widget.selectingArea,
              scaleEnabled: !widget.selectingArea,
              boundaryMargin: EdgeInsets.all(cell * 8),
              onInteractionStart: (_) => _scaleBeforeInteraction = _zoom.value.getMaxScaleOnAxis(),
              onInteractionEnd: (_) {
                final double after = _zoom.value.getMaxScaleOnAxis();
                if ((after - _scaleBeforeInteraction).abs() > 0.01) {
                  widget.onInteraction?.call();
                }
              },
              child: SizedBox.fromSize(size: size, child: canvas),
            ),
          ),
        );
      },
    );
  }
}

/// RGBA bytes for the canvas. With [highlight], other pixels fade to a quarter of their colour over grey.
Uint8List placeRgba(Uint8List pixels, {Set<int>? highlight}) {
  final Uint8List out = Uint8List(placePixelCount * 4);
  for (int i = 0; i < placePixelCount && i < pixels.length; i++) {
    final int argb = placePalette[pixels[i] < placePalette.length ? pixels[i] : 0];
    int r = (argb >> 16) & 0xFF;
    int g = (argb >> 8) & 0xFF;
    int b = argb & 0xFF;
    if (highlight != null && !highlight.contains(i)) {
      r = (r + 3 * 128) ~/ 4;
      g = (g + 3 * 128) ~/ 4;
      b = (b + 3 * 128) ~/ 4;
    }
    out
      ..[i * 4] = r
      ..[i * 4 + 1] = g
      ..[i * 4 + 2] = b
      ..[i * 4 + 3] = 0xFF;
  }
  return out;
}

class _PlacePainter extends CustomPainter {
  _PlacePainter({
    required this.zoom,
    required this.marks,
    required this.image,
    required this.cell,
    required this.cursor,
    required this.area,
    required this.cursorColor,
    required this.halo,
    required this.outline,
  }) : super(repaint: zoom);

  /// The canvas zoom. The cursor and area lines keep one width on screen at every zoom.
  final TransformationController zoom;

  /// Pixels to ring ("find my pixels"), so a single pixel is easy to spot at any zoom. At most 500 get a ring.
  final Set<int>? marks;
  final ui.Image? image;
  final double cell;
  final ({int x, int y})? cursor;
  final PlaceArea? area;
  final Color cursorColor;
  final Color halo;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final ui.Image? img = image;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, placeWidth.toDouble(), placeHeight.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.none,
      );
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = outline,
    );
    final double px = 1 / zoom.value.getMaxScaleOnAxis();
    final Set<int>? mine = marks;
    if (mine != null) {
      final Paint ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * px
        ..color = cursorColor;
      for (final int i in mine.take(500)) {
        canvas.drawRect(
          Rect.fromLTWH((i % placeWidth) * cell, (i ~/ placeWidth) * cell, cell, cell).inflate(3 * px),
          ring,
        );
      }
    }
    final ({int x, int y})? c = cursor;
    if (c != null) {
      final Rect ring = Rect.fromLTWH(c.x * cell, c.y * cell, cell, cell).inflate(3 * px);
      canvas
        ..drawRect(
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5 * px
            ..color = halo,
        )
        ..drawRect(
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * px
            ..color = cursorColor,
        );
    }
    final PlaceArea? a = area;
    if (a != null) {
      final Rect r = Rect.fromLTRB(a.x0 * cell, a.y0 * cell, (a.x1 + 1) * cell, (a.y1 + 1) * cell);
      canvas
        ..drawRect(r, Paint()..color = cursorColor.withValues(alpha: 0.2))
        ..drawRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * px
            ..color = cursorColor,
        );
    }
  }

  @override
  bool shouldRepaint(_PlacePainter old) =>
      old.image != image ||
      old.cursor != cursor ||
      old.area != area ||
      !setEquals(old.marks, marks) ||
      old.cell != cell ||
      old.cursorColor != cursorColor;
}
