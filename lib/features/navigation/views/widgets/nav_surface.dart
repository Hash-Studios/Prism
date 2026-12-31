import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// The solid surface of the floating navigation: the page colour with a fine edge and a soft shadow, so it stands off
/// any wallpaper behind it. [circle] draws a disc, else a pill.
class NavSurface extends StatelessWidget {
  const NavSurface({super.key, required this.child, this.circle = false});

  final Widget child;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final BorderSide edge = BorderSide(color: cs.onSurface.withValues(alpha: 0.12), width: 0.5);
    final ShapeBorder shape = circle ? CircleBorder(side: edge) : StadiumBorder(side: edge);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: cs.surface,
        shape: shape,
        shadows: <BoxShadow>[
          BoxShadow(
            color: cs.shadow.withValues(alpha: PrismLook.shadow),
            blurRadius: 24,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: child,
      ),
    );
  }
}
