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
          return Stack(
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (TapUpDetails tap) =>
                    onToggle(Offset(tap.localPosition.dx / size.width, tap.localPosition.dy / size.height)),
                child: picture,
              ),
              for (final (int i, (:Rect area, :Offset target, :bool hidden)) in shot.widgetMarks.indexed)
                Positioned.fromRect(
                  rect: Rect.fromLTRB(
                    area.left * size.width,
                    area.top * size.height,
                    area.right * size.width,
                    area.bottom * size.height,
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

/// The outline of a widget Prism found, with an eye that says if people see it.
class _WidgetMark extends StatelessWidget {
  const _WidgetMark({required this.number, required this.hidden, required this.onTap});

  final int number;
  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: hidden,
    label: context.l10n.setupsHideWidget(number),
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: PrismColors.onPrimary, width: 1.5),
          borderRadius: BorderRadius.circular(PrismRadius.xs),
        ),
        child: Align(
          alignment: AlignmentDirectional.topEnd,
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
    ),
  );
}
