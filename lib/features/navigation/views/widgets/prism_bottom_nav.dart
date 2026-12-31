import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/layout_prefs/views/layout_prefs_scope.dart';
import 'package:Prism/features/layout_prefs/views/nav_tab_view.dart';
import 'package:Prism/features/navigation/views/widgets/nav_surface.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// The floating pill with the visible tab destinations, in the user's order, and a More entry for hidden tabs. It shows
/// icons only: the name is the tooltip and the screen reader label. A soft accent pill sits behind the active one.
/// [axis] is vertical in the side rail.
class PrismBottomNav extends StatefulWidget {
  const PrismBottomNav({this.axis = Axis.horizontal, this.compact = false, this.maxWidth, super.key});

  final Axis axis;

  /// Puts the tabs closer together, for the one-handed row that also holds the avatar and the bell.
  final bool compact;

  /// The room for the pill. On a narrow phone the tabs move closer together to fit, down to a 44 point target.
  final double? maxWidth;

  /// The pill length with every tab in it, the most it can hold.
  static double maxLength({bool compact = false}) =>
      NavTab.available.length * _PrismBottomNavState._slot(compact: compact) + 2 * _PrismBottomNavState._inset;

  @override
  State<PrismBottomNav> createState() => _PrismBottomNavState();
}

class _PrismBottomNavState extends State<PrismBottomNav> {
  static const double _inset = 4;

  /// Length of one tab along the bar.
  static double _slot({required bool compact}) => compact ? 48 : PrismSize.bottomBarSlot;

  TabsRouter? _tabsRouter;

  void _onRouterChange() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = AutoTabsRouter.of(context);
    if (router != _tabsRouter) {
      _tabsRouter?.removeListener(_onRouterChange);
      _tabsRouter = router;
      _tabsRouter!.addListener(_onRouterChange);
    }
  }

  @override
  void dispose() {
    _tabsRouter?.removeListener(_onRouterChange);
    super.dispose();
  }

  void _resetActiveTab(int index) {
    PrismHaptics.selection();
    final StackRouter? stack = _tabsRouter!.stackRouterOfIndex(index);
    if (stack != null && stack.canPop()) {
      stack.popUntilRoot();
    }
  }

  /// The dashboard keeps one route per [NavTab] in enum order, so a tab's index is its router index.
  void _switchTab(NavTab to) {
    final int fromIndex = _tabsRouter!.activeIndex;
    if (fromIndex == to.index) {
      _resetActiveTab(to.index);
      return;
    }
    PrismHaptics.selection();
    analytics.track(NavTabSelectedEvent(fromTab: NavTab.values[fromIndex].analyticsValue, toTab: to.analyticsValue));
    _tabsRouter!.setActiveIndex(to.index);
  }

  Future<void> _openMore(List<NavTab> hidden) async {
    PrismHaptics.selection();
    final NavTab? picked = await showPrismSheet<NavTab>(
      context,
      routeName: 'nav_more_sheet',
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      builder: (sheetContext) => PrismSheetBody(
        title: sheetContext.l10n.navMore,
        child: PrismGroup(
          children: <Widget>[
            for (final NavTab tab in hidden)
              PrismRow(
                icon: tab.icon,
                title: tab.label(sheetContext),
                onTap: () => Navigator.of(sheetContext).pop(tab),
              ),
            PrismRow(
              icon: PrismIcons.tune,
              title: sheetContext.l10n.navMoreEditTabs,
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.router.push(const LayoutSettingsRoute());
              },
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _switchTab(picked);
  }

  @override
  Widget build(BuildContext context) {
    final NavTab active = NavTab.values[_tabsRouter?.activeIndex ?? 0];
    final LayoutPrefs prefs = LayoutPrefsScope.of(context, LayoutAspect.tabs);
    final List<NavTab> hidden = prefs.hiddenInOrder;

    final bool vertical = widget.axis == Axis.vertical;
    final List<NavTab> visible = prefs.visibleTabs;
    final double full = _slot(compact: widget.compact);
    final double? room = widget.maxWidth;
    final double slot = room == null
        ? full
        : ((room - 2 * _inset) / (visible.length + (hidden.isEmpty ? 0 : 1))).clamp(44.0, full);
    return NavSurface(
      child: Container(
        padding: const EdgeInsets.all(_inset),
        width: vertical ? PrismSize.bottomBar : null,
        height: vertical ? null : PrismSize.bottomBar,
        child: Flex(
          direction: widget.axis,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final NavTab tab in visible)
              _TabButton(
                icon: active == tab ? tab.activeIcon : tab.icon,
                label: tab.label(context),
                isActive: active == tab,
                axis: widget.axis,
                length: slot,
                onPressed: () => _switchTab(tab),
              ),
            if (hidden.isNotEmpty)
              _TabButton(
                icon: PrismIcons.moreHoriz,
                label: context.l10n.navMore,
                isActive: hidden.contains(active),
                axis: widget.axis,
                length: slot,
                onPressed: () => _openMore(hidden),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.axis,
    required this.length,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final Axis axis;
  final double length;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Duration duration = context.motion(PrismDurations.fast);
    // The active pill is longer along the bar. The tap area is the whole slot.
    const double thickness = PrismSize.bottomBar - 2 * _PrismBottomNavState._inset;
    final bool vertical = axis == Axis.vertical;
    return SizedBox(
      width: vertical ? thickness : length,
      height: vertical ? length : thickness,
      child: Semantics(
        button: true,
        selected: isActive,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: PressScale(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: AnimatedContainer(
                duration: duration,
                curve: PrismCurves.enter,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isActive ? cs.primaryContainer : cs.primaryContainer.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(PrismRadius.pill),
                ),
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: isActive ? cs.onPrimaryContainer : cs.onSurfaceVariant),
                  duration: duration,
                  curve: PrismCurves.enter,
                  builder: (BuildContext context, Color? color, Widget? _) =>
                      Icon(icon, size: PrismSize.icon, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
