import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:flutter/material.dart';

/// Makes every [CircularMenuButton] below it draw a bare icon button: no fill and no shadow. This is the look of the
/// glass action bar on the wallpaper detail screen, and it keeps the metrics of the current app: a 20 point icon in the
/// theme ink with [CircularMenuButton.padding] around it. A row can set its own [iconSize] and [padding]; a button's
/// own padding still wins.
class FlatMenuButtons extends InheritedWidget {
  const FlatMenuButtons({
    super.key,
    this.iconSize = 20,
    this.padding = const EdgeInsets.all(17),
    this.costBeside = false,
    required super.child,
  });

  final double iconSize;

  /// Space around each icon whose button sets no padding of its own.
  final EdgeInsets padding;

  /// Shows a price beside its icon, which makes the button wider. Only for a row with room to spare. Else the price
  /// sits under the icon and the button keeps its size.
  final bool costBeside;

  static FlatMenuButtons? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FlatMenuButtons>();

  static bool of(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(FlatMenuButtons oldWidget) =>
      iconSize != oldWidget.iconSize || padding != oldWidget.padding || costBeside != oldWidget.costBeside;
}

/// Shared skeleton for the round action buttons of the wallpaper detail screen: a 48 point neutral circle around
/// [child], a spinner ring while [isLoading], and press feedback. The icon in [child] takes its colour and size from
/// the button. With a [caption] the label is shown under the circle.
class CircularMenuButton extends StatelessWidget {
  const CircularMenuButton({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    required this.isLoading,
    this.padding,
    this.selected,
    this.caption,
    this.cost,
    this.onImage = false,
  });

  /// Screen reader label.
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool isLoading;

  /// Space around [child] in the bare look. Null takes the padding of the enclosing [FlatMenuButtons].
  final EdgeInsets? padding;

  /// For toggle actions such as Favourite, so screen readers announce the current state.
  final bool? selected;

  /// Short visible label under the circle.
  final String? caption;

  /// Coins the tap spends, shown small under the icon, or beside it (see [FlatMenuButtons.costBeside]).
  final int? cost;

  /// For a button that sits on a wallpaper: a dark translucent circle and a white icon on every theme.
  final bool onImage;

  static const double size = 48;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color fg = onImage ? Colors.white : cs.onSurface;
    final FlatMenuButtons? flat = FlatMenuButtons.maybeOf(context);
    if (flat != null) return _flatButton(context, flat);
    final Color bg = onImage ? Colors.black.withValues(alpha: 0.38) : cs.onSurface.withValues(alpha: 0.08);
    final Widget face = Stack(
      alignment: Alignment.center,
      children: <Widget>[
        IconTheme(
          data: IconThemeData(color: fg, size: 22),
          child: Center(child: child),
        ),
        IgnorePointer(
          child: AnimatedSwitcher(
            duration: context.motion(PrismDurations.fast),
            child: isLoading
                ? Padding(
                    key: const ValueKey<bool>(true),
                    padding: const EdgeInsets.all(PrismSpace.xxs),
                    child: PrismSpinner(color: fg),
                  )
                : const SizedBox.shrink(key: ValueKey<bool>(false)),
          ),
        ),
      ],
    );
    final Widget circle = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: face,
      ),
    );
    final Widget? costBadge = cost != null && !isLoading ? _costBadge(context, cost!) : null;
    final Widget content = caption == null && costBadge == null
        ? circle
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              circle,
              if (caption != null) ...<Widget>[
                const SizedBox(height: PrismSpace.xxs + 2),
                ExcludeSemantics(
                  child: Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTextStyles.caption(context),
                  ),
                ),
              ],
              if (costBadge != null) ...<Widget>[const SizedBox(height: PrismSpace.xxs), costBadge],
            ],
          );
    return Semantics(
      button: true,
      label: label,
      selected: selected,
      child: PressScale(
        child: onTap == null
            ? content
            : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: content),
      ),
    );
  }

  /// The bare look of the glass action bar, as on the current app.
  Widget _flatButton(BuildContext context, FlatMenuButtons flat) {
    final EdgeInsets space = padding ?? flat.padding;
    Widget iconWith(EdgeInsetsGeometry iconPadding) => Padding(
      padding: iconPadding,
      child: IconTheme(
        data: IconThemeData(color: Theme.of(context).colorScheme.secondary, size: flat.iconSize),
        child: child,
      ),
    );
    final Widget button = Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        if (cost case final int cost when !isLoading && flat.costBeside)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              iconWith(
                EdgeInsetsDirectional.only(
                  start: space.left,
                  top: space.top,
                  bottom: space.bottom,
                  end: space.right / 2,
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(end: space.right / 2),
                child: _costBadge(context, cost),
              ),
            ],
          )
        else
          iconWith(space),
        if (cost case final int cost when !isLoading && !flat.costBeside)
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: FittedBox(fit: BoxFit.scaleDown, child: _costBadge(context, cost)),
          ),
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: context.motion(PrismDurations.fast),
            child: isLoading
                ? const PrismSpinner(key: ValueKey<bool>(true))
                : const SizedBox.shrink(key: ValueKey<bool>(false)),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      label: label,
      selected: selected,
      child: onTap == null
          ? button
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: PressScale(child: button),
            ),
    );
  }

  Widget _costBadge(BuildContext context, int cost) => ExcludeSemantics(
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const PrismCoinIcon(size: 10),
          const SizedBox(width: 2),
          Text(
            '$cost',
            maxLines: 1,
            softWrap: false,
            style: PrismTextStyles.caption(
              context,
            ).copyWith(fontSize: 12, height: 1, fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
          ),
        ],
      ),
    ),
  );
}
