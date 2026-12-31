import 'package:flutter/material.dart';
import 'package:prism_design/src/foundation/press_scale.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// The app's card: a filled surface with no border. Do not nest a [PrismCard] in a [PrismCard].
class PrismCard extends StatelessWidget {
  const PrismCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PrismSpace.cardPadding),
    this.onTap,
    this.color,
    this.radius = PrismRadius.card,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Defaults to `surfaceContainerHigh`.
  final Color? color;
  final double radius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final BorderRadius br = BorderRadius.circular(radius);
    final Widget card = DecoratedBox(
      decoration: BoxDecoration(color: color ?? cs.surfaceContainerHigh, borderRadius: br),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return card;
    return PressScale(
      scale: 0.98,
      child: Semantics(
        button: true,
        label: semanticLabel,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card),
      ),
    );
  }
}
