import 'dart:ui' as ui;

import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/setup_shot.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// A screenshot the user picked, drawn as it will be sent. A tap hides or shows what is under the finger.
class SetupShotView extends StatelessWidget {
  const SetupShotView({super.key, required this.shot, this.onToggle, this.radius = PrismRadius.tile});

  final SetupShot shot;

  /// Called with a point as a fraction of the screen. Null shows the screenshot only.
  final ValueChanged<Offset>? onToggle;
  final double radius;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1 / shot.aspect,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final Size size = box.biggest;
          final ValueChanged<Offset>? onToggle = this.onToggle;
          final Widget picture = CustomPaint(size: size, painter: _ShotPainter(shot, Set<int>.of(shot.hidden)));
          if (onToggle == null) return picture;
          final List<({List<Rect> cells, Rect badge, Offset target, bool hidden})> marks = shot.widgetMarks;
          return Stack(
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (TapUpDetails tap) =>
                    onToggle(Offset(tap.localPosition.dx / size.width, tap.localPosition.dy / size.height)),
                child: picture,
              ),
              if (marks.isNotEmpty)
                IgnorePointer(
                  child: CustomPaint(
                    size: size,
                    painter: _WidgetOutlinesPainter(shot, <List<Rect>>[for (final mark in marks) mark.cells]),
                  ),
                ),
              for (final (:int row, :int column, :Rect area, :bool hidden) in shot.looseSquares)
                Positioned.fromRect(
                  rect: Rect.fromLTRB(
                    area.left * size.width,
                    area.top * size.height,
                    area.right * size.width,
                    area.bottom * size.height,
                  ),
                  // Only for screen readers. A finger goes through to the picture.
                  child: Semantics(
                    button: true,
                    enabled: true,
                    toggled: hidden,
                    label: context.l10n.setupsHideSquare(row, column),
                    onTap: () => onToggle(area.center),
                    child: const SizedBox.expand(),
                  ),
                ),
              for (final (int i, (:Rect badge, :Offset target, :bool hidden, cells: _)) in marks.indexed)
                Positioned.fromRect(
                  rect: Rect.fromLTRB(
                    badge.left * size.width,
                    badge.top * size.height,
                    badge.right * size.width,
                    badge.bottom * size.height,
                  ).deflate(2),
                  child: _WidgetMark(number: i + 1, hidden: hidden, onTap: () => onToggle(target)),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _ShotPainter extends CustomPainter {
  _ShotPainter(this.shot, this.hidden);

  final SetupShot shot;

  /// A copy, so a change of the live set repaints.
  final Set<int> hidden;

  @override
  void paint(ui.Canvas canvas, Size size) => shot.paint(canvas, size);

  @override
  bool shouldRepaint(_ShotPainter old) =>
      old.shot != shot || old.hidden.length != hidden.length || !old.hidden.containsAll(hidden);
}

/// Traces the exact cells of each widget, so an L-shaped widget does not frame an empty corner beside it.
class _WidgetOutlinesPainter extends CustomPainter {
  _WidgetOutlinesPainter(this.shot, this.blocks);

  final SetupShot shot;
  final List<List<Rect>> blocks;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()
      ..color = PrismColors.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    for (final List<Rect> cells in blocks) {
      final List<Rect> parts = <Rect>[
        for (final Rect cell in cells)
          Rect.fromLTRB(
            (cell.left * size.width).roundToDouble(),
            (cell.top * size.height).roundToDouble(),
            (cell.right * size.width).roundToDouble(),
            (cell.bottom * size.height).roundToDouble(),
          ),
      ];
      final Rect bounds = parts.reduce((Rect a, Rect b) => a.expandToInclude(b));
      final double covered = parts.fold(0, (double sum, Rect part) => sum + part.width * part.height);
      if (covered < bounds.width * bounds.height * 0.95) {
        final Path shape = parts
            .map((Rect part) => Path()..addRect(part))
            .reduce((Path a, Path b) => Path.combine(PathOperation.union, a, b));
        canvas.drawPath(shape, stroke);
      } else {
        canvas.drawRRect(RRect.fromRectAndRadius(bounds.deflate(2), const Radius.circular(PrismRadius.xs)), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(_WidgetOutlinesPainter old) => old.shot != shot;
}

/// The eye badge of a widget Prism found, inside one of its own cells.
class _WidgetMark extends StatelessWidget {
  const _WidgetMark({required this.number, required this.hidden, required this.onTap});

  final int number;
  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: true,
    toggled: hidden,
    label: context.l10n.setupsHideWidget(number),
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: Align(
        alignment: Alignment.topRight,
        child: Container(
          margin: const EdgeInsets.all(PrismSpace.xxs),
          padding: const EdgeInsets.all(PrismSpace.xxs),
          decoration: BoxDecoration(color: PrismColors.imageScrim.withValues(alpha: 0.6), shape: BoxShape.circle),
          child: Icon(
            hidden ? PrismIcons.visibilityOff : PrismIcons.visibility,
            size: 14,
            color: PrismColors.onPrimary,
          ),
        ),
      ),
    ),
  );
}
