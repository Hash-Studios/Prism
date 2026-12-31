import 'package:expressive_loading_indicator/expressive_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:material_wavy_progress_indicator/material_wavy_progress_indicator.dart';

/// Determinate progress bar with the Material 3 Expressive wave. A null [value] shows the indeterminate wave.
/// The bar keeps a fixed [height]. Under reduce motion the wave stays flat.
class PrismProgressBar extends StatelessWidget {
  const PrismProgressBar({
    super.key,
    this.value,
    this.height = 6,
    this.color,
    this.trackColor,
    this.semanticsLabel,
    this.semanticsValue,
  });

  final double? value;
  final double height;
  final Color? color;
  final Color? trackColor;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color fill = color ?? cs.primary;
    final bool still = MediaQuery.disableAnimationsOf(context);
    final double stroke = still ? height : height / 2;
    return RepaintBoundary(
      child: TickerMode(
        enabled: !still && TickerMode.valuesOf(context).enabled,
        child: SizedBox(
          height: height,
          child: WavyLinearProgressIndicator(
            value: value,
            semanticsLabel: semanticsLabel,
            semanticsValue: semanticsValue,
            color: fill,
            trackColor: trackColor ?? cs.onSurface.withValues(alpha: 0.08),
            stopIndicatorColor: fill,
            strokeWidth: stroke,
            stopIndicatorWidth: stroke,
            trackGap: stroke,
            amplitude: still ? 0 : height / 4,
            waveSpeed: still ? 0 : null,
          ),
        ),
      ),
    );
  }
}

/// Spinner for short waits. At 24 px and up it is the shape-morphing Expressive loader. Smaller, inside a button or
/// row, the loader reads as a dot, so it stays the plain ring. Under reduce motion it holds a still ring.
class PrismSpinner extends StatelessWidget {
  const PrismSpinner({super.key, this.size, this.color, this.semanticsLabel, this.semanticsValue});

  static const double _minExpressiveSize = 24;

  final double? size;
  final Color? color;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color tint = color ?? cs.primary;
    final bool still = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: Semantics(
        label: semanticsLabel,
        value: semanticsValue,
        child: SizedBox.square(
          dimension: size ?? 36,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              if (still) {
                return ExcludeSemantics(child: CircularProgressIndicator(value: 0.75, strokeWidth: 2, color: tint));
              }
              if (box.biggest.shortestSide < _minExpressiveSize) {
                return ExcludeSemantics(child: CircularProgressIndicator(strokeWidth: 2, color: tint));
              }
              return LoadingIndicator(activeIndicatorColor: tint);
            },
          ),
        ),
      ),
    );
  }
}
