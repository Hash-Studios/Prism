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

/// Shape-morphing spinner for short waits. Pass [size] for a spinner inside a button or row. Under reduce motion it
/// falls back to the plain ring.
class PrismSpinner extends StatelessWidget {
  const PrismSpinner({super.key, this.size, this.color, this.semanticsLabel, this.semanticsValue});

  final double? size;
  final Color? color;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color tint = color ?? cs.primary;
    final Widget spinner = MediaQuery.disableAnimationsOf(context)
        ? ExcludeSemantics(child: CircularProgressIndicator(value: 0.75, strokeWidth: 2, color: tint))
        : LoadingIndicator(activeIndicatorColor: tint);
    return RepaintBoundary(
      child: Semantics(
        label: semanticsLabel,
        value: semanticsValue,
        child: SizedBox.square(dimension: size ?? 36, child: spinner),
      ),
    );
  }
}
