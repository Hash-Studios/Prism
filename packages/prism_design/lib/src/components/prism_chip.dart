import 'package:flutter/material.dart';
import 'package:prism_design/src/foundation/press_scale.dart';
import 'package:prism_design/src/foundation/prism_haptics.dart';
import 'package:prism_design/src/foundation/prism_motion.dart';
import 'package:prism_design/src/theme/prism_metrics.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// A filter or a quick choice. An outline at rest, the soft accent when selected.
class PrismChip extends StatelessWidget {
  const PrismChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.leading,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Replaces [icon], for example a colour dot.
  final Widget? leading;

  /// A smaller chip (34 tall, 13 pt label) for a scrolling row of shortcuts. The tap area keeps [prismTapTarget].
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color fg = selected ? cs.onPrimaryContainer : cs.onSurface;
    final double pill = compact ? 34 : PrismSize.chip;
    final double tap = prismTapTarget(context);
    return PressScale(
      enabled: onTap != null,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null
              ? null
              : () {
                  PrismHaptics.selection();
                  onTap!();
                },
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: (tap - pill) / 2),
            child: AnimatedContainer(
              duration: context.motion(PrismDurations.fast),
              curve: PrismCurves.enter,
              constraints: BoxConstraints(minWidth: tap, minHeight: pill),
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14, vertical: compact ? 0 : 6),
              decoration: BoxDecoration(
                color: selected ? cs.primaryContainer : cs.primaryContainer.withValues(alpha: 0),
                border: Border.all(
                  color: selected ? cs.primaryContainer : cs.outline,
                  // Half outside, so a compact chip keeps room for its label at 2x text.
                  strokeAlign: BorderSide.strokeAlignCenter,
                ),
                borderRadius: BorderRadius.circular(PrismRadius.chip),
              ),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: fg),
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                builder: (_, c, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (leading != null) ...<Widget>[leading!, const SizedBox(width: 6)],
                    if (leading == null && icon != null) ...<Widget>[
                      Icon(icon, size: 16, color: c),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTextStyles.rowTitle(context)
                            .copyWith(fontSize: compact ? 13 : 14, height: compact ? kTextHeightNone : null, color: c),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
