import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// One row of the 24 Place colours. The selected swatch has a primary ring and a slight lift.
class PlacePaletteBar extends StatelessWidget {
  const PlacePaletteBar({super.key, required this.selected, required this.onSelected, this.enabled = true});

  final int selected;
  final ValueChanged<int> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: prismTapTarget(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < placePalette.length; i++)
              _PlaceSwatch(
                index: i,
                color: Color(placePalette[i]),
                selected: i == selected,
                enabled: enabled,
                onTap: () {
                  PrismHaptics.selection();
                  onSelected(i);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _PlaceSwatch extends StatelessWidget {
  const _PlaceSwatch({
    required this.index,
    required this.color,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final Color color;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double tap = prismTapTarget(context);
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: context.l10n.placeColourSemantics(index + 1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: SizedBox.square(
          dimension: tap,
          child: Center(
            child: Opacity(
              opacity: enabled ? 1 : 0.5,
              child: AnimatedScale(
                scale: selected ? 1.1 : 1,
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: selected ? Border.all(color: cs.primary, width: 2) : null,
                  ),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      border: Border.all(color: cs.onSurface.withValues(alpha: 0.2)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
