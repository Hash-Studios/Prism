import 'package:flutter/material.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Tabs that switch the content below them. The selected tab sits in a soft accent pill that slides to the next one.
class PrismTabBar extends StatelessWidget implements PreferredSizeWidget {
  const PrismTabBar({
    super.key,
    required this.tabs,
    this.controller,
    this.onTap,
    this.scrollable = true,
    this.height = 48,
  });

  static const double _pill = 36;

  /// One label for each tab.
  final List<Widget> tabs;
  final TabController? controller;

  final ValueChanged<int>? onTap;

  /// False shares the full width between the tabs.
  final bool scrollable;
  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: TabBar(
        controller: controller,
        isScrollable: scrollable,
        tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
        padding: PrismSpace.pageInsets,
        labelPadding: const EdgeInsets.symmetric(horizontal: 14),
        labelStyle: PrismTextStyles.button,
        unselectedLabelStyle: PrismTextStyles.button,
        labelColor: cs.onPrimaryContainer,
        unselectedLabelColor: cs.onSurfaceVariant,
        indicator: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(PrismRadius.pill)),
        indicatorPadding: EdgeInsets.symmetric(vertical: (height - _pill) / 2),
        indicatorSize: TabBarIndicatorSize.tab,
        // The pill is the indicator. A weight would add its own height under the tabs.
        indicatorWeight: 0,
        dividerColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        onTap: onTap,
        tabs: <Widget>[for (final Widget tab in tabs) Tab(height: height, child: tab)],
      ),
    );
  }
}
