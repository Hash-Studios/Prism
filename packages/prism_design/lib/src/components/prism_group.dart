import 'package:flutter/material.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// A list of rows (usually `PrismRow`s) as split tiles: the outer corners are card corners and the inner ones are tight.
/// Used for settings lists and menus.
class PrismGroup extends StatelessWidget {
  const PrismGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final Color fill = Theme.of(context).colorScheme.surfaceContainerHigh;
    const Radius outer = Radius.circular(PrismRadius.card);
    const Radius inner = Radius.circular(PrismRadius.rowInner);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < children.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : PrismSpace.split),
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? outer : inner,
                bottom: i == children.length - 1 ? outer : inner,
              ),
              child: ColoredBox(color: fill, child: children[i]),
            ),
          ),
      ],
    );
  }
}
