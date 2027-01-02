import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// One tappable action in [WallpaperActionBar]. [child] is the button, [label] its tooltip.
class WallpaperBarAction {
  const WallpaperBarAction({required this.label, required this.child});

  final String label;
  final Widget child;
}

/// The row under the wallpaper card: plain icon [actions] at the start, then the [secondary] icons and the labelled
/// [primary] action at the end. A row that is too wide shrinks a little. Large text, long words and prices need more
/// room than that, so the end group then moves to a second line. It paints no surface of its own.
class WallpaperActionBar extends StatelessWidget {
  const WallpaperActionBar({required this.primary, required this.actions, this.secondary = const [], super.key});

  /// Least height of the row, including the space above the buttons. A second line makes it taller.
  static const double height = 60;

  /// The row never shrinks past this, so its 50 point icons keep a 44 point target.
  static const double _minScale = 44 / 50;

  final WallpaperBarAction primary;
  final List<WallpaperBarAction> actions;

  /// Icon actions that belong with [primary], placed just before it.
  final List<WallpaperBarAction> secondary;

  @override
  Widget build(BuildContext context) => layout(primary: primary, actions: actions, secondary: secondary);

  /// Lays out [actions], [secondary] and [primary] with the bar's scaling and wrapping rules.
  static Widget layout({
    required WallpaperBarAction primary,
    required List<WallpaperBarAction> actions,
    List<WallpaperBarAction> secondary = const <WallpaperBarAction>[],
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 8, 0),
        child: Align(
          heightFactor: 1,
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth, maxWidth: constraints.maxWidth / _minScale),
                child: FlatMenuButtons(
                  iconSize: 24,
                  padding: const EdgeInsets.all(13),
                  // A second icon action means a fuller row, often with two prices.
                  costBeside: secondary.isEmpty,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: PrismSpace.xxs,
                    children: <Widget>[
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: PrismSpace.xxs,
                        children: <Widget>[
                          for (final WallpaperBarAction action in actions)
                            Tooltip(message: action.label, child: action.child),
                        ],
                      ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: PrismSpace.xxs,
                        children: <Widget>[
                          for (final WallpaperBarAction action in secondary)
                            Tooltip(message: action.label, child: action.child),
                          Tooltip(message: primary.label, triggerMode: TooltipTriggerMode.manual, child: primary.child),
                        ],
                      ),
                    ],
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
