import 'package:flutter/material.dart';
import 'package:prism_design/src/foundation/prism_haptics.dart';
import 'package:prism_design/src/foundation/prism_motion.dart';
import 'package:prism_design/src/theme/prism_metrics.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Two to four exclusive choices as joined buttons. The selected one is a pill in the soft accent.
class PrismSegmented<T> extends StatelessWidget {
  const PrismSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T>? onChanged;
  final IconData? Function(T)? iconOf;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double minHeight = prismTapTarget(context);
    final Radius outer = Radius.circular(minHeight / 2);
    const Radius inner = Radius.circular(PrismRadius.rowInner);
    // The fills sit under the labels and take the height of the tallest one. [_SegmentLabel] cannot answer an
    // IntrinsicHeight.
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Row(
            spacing: PrismSpace.split,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final (int i, T value) in values.indexed)
                Expanded(
                  child: AnimatedContainer(
                    duration: context.motion(PrismDurations.base),
                    curve: PrismCurves.enter,
                    decoration: BoxDecoration(
                      color: value == selected
                          ? cs.primaryContainer
                          : cs.onSurface.withValues(alpha: PrismLook.controlAlpha),
                      borderRadius: BorderRadiusDirectional.horizontal(
                        start: value == selected || i == 0 ? outer : inner,
                        end: value == selected || i == values.length - 1 ? outer : inner,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          spacing: PrismSpace.split,
          children: <Widget>[for (final T value in values) Expanded(child: _label(context, cs, value, minHeight))],
        ),
      ],
    );
  }

  Widget _label(BuildContext context, ColorScheme cs, T value, double minHeight) {
    final bool on = value == selected;
    final Color ink = on ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null || on
            ? null
            : () {
                PrismHaptics.selection();
                onChanged!(value);
              },
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: 44, minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (iconOf?.call(value) != null) ...<Widget>[
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: ink),
                    duration: context.motion(PrismDurations.fast),
                    curve: PrismCurves.enter,
                    builder: (_, Color? c, _) => Icon(iconOf!(value), size: 18, color: c),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: context.motion(PrismDurations.fast),
                    style: PrismTextStyles.button.copyWith(
                      fontSize: 14,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                      color: ink,
                      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                    ),
                    child: _SegmentLabel(labelOf(value)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps labels at spaces onto two lines and shrinks them when needed to keep localized choices readable.
class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final TextStyle style = DefaultTextStyle.of(context).style;
      final double fontSize = style.fontSize ?? 14;
      final double reader = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
      final TextDirection direction = Directionality.of(context);
      bool fits(double scale) {
        final TextPainter words = TextPainter(
          text: TextSpan(text: label.replaceAll(' ', '\n'), style: style),
          textDirection: direction,
          textScaler: TextScaler.linear(scale),
        )..layout();
        final TextPainter lines = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: direction,
          textScaler: TextScaler.linear(scale),
          maxLines: 2,
        )..layout(maxWidth: constraints.maxWidth);
        final bool ok = words.width <= constraints.maxWidth && !lines.didExceedMaxLines;
        words.dispose();
        lines.dispose();
        return ok;
      }

      double scale = reader;
      for (int i = 0; i < 12 && !fits(scale); i++) {
        scale *= 0.92;
      }
      return Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        textScaler: scale == reader ? null : TextScaler.linear(scale),
      );
    },
  );
}
