import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/utils/side_safe_column.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/layout_prefs/views/layout_prefs_scope.dart';
import 'package:Prism/features/navigation/views/widgets/account_controls.dart';
import 'package:Prism/features/navigation/views/widgets/nav_glass.dart';
import 'package:Prism/features/navigation/views/widgets/prism_bottom_nav.dart';
import 'package:Prism/features/navigation/views/widgets/prism_fab.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_floating_bottom_bar/flutter_floating_bottom_bar.dart' as floating;

/// The bar's default offset, the pill height, and a gap.
const double _snackBarBottomInset = 10 + 56 + PrismSpace.xs;

const double _createGap = 12;
const double _createSize = 56;
const double _controlSize = 44;

/// The space the floating bar leaves on each side of its row ([floating.BottomBarLayout.offset]).
const double _barInset = 10;

const double _compactRow = _controlSize + PrismSpace.xxs + _createGap + _createSize;

/// Height of the fade under the floating row, above the bottom safe area. Short and light, so the glass row, not the
/// fade, separates the content from the controls.
const double _fadeHeight = 64;

/// Size of the scroll-to-top button that takes the row's place while it hides.
const double _scrollTopSize = 44;

double _oneHandedRowSpace(BuildContext context) =>
    MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - 2 * _barInset;

/// The one-handed row keeps tab labels only where they fit next to both the avatar and the bell.
bool _oneHandedLabelsFit(BuildContext context) =>
    _oneHandedRowSpace(context) >= _compactRow + PrismBottomNav.maxLength(labels: true) + PrismSpace.xxs + _controlSize;

double _oneHandedPill(BuildContext context) => PrismBottomNav.maxLength(labels: _oneHandedLabelsFit(context));

/// Tab labels make the pill wider. They show only where the whole bottom row still fits with them. Else the tabs are
/// icons only, at the size they had before labels.
bool navLabelsFit(BuildContext context) => LayoutPrefsScope.oneHandedOf(context)
    ? _oneHandedLabelsFit(context)
    : _oneHandedRowSpace(context) >= PrismBottomNav.maxLength(labels: true) + _createGap + _createSize;

/// With one-handed controls on, the bottom row has room for both the avatar and the bell. Else the avatar alone holds
/// both, in a sheet.
bool oneHandedRowHasRoom(BuildContext context) =>
    _oneHandedRowSpace(context) >= _compactRow + _oneHandedPill(context) + PrismSpace.xxs + _controlSize;

/// Too narrow for the avatar in the row: it stands above the create button instead.
bool oneHandedAvatarAbove(BuildContext context) => _oneHandedRowSpace(context) < _compactRow + _oneHandedPill(context);

/// Hosts the tab content with the floating pill and create button above it. The bar hides while the user scrolls
/// down. The package's scroll-to-top button takes its place only after the user is more than two screens down and the
/// keyboard is not up.
///
/// Where iOS keeps a safe column on the right of a portrait screen (the iPhone Duo outer screen puts the status bar
/// there), the pill and the create button stand in that column instead, always visible.
///
/// With one-handed controls on, the profile and the notifications join the row, so they hide and show with it.
///
/// The pill, the create button and the floating controls are glass ([NavGlass]) that share one backdrop read. A light
/// fade to the page colour sits under the row, so content that scrolls under it does not fight the pill. While the
/// keyboard is up, the row stays at the bottom, so the keyboard covers it as it fades out and stops taking taps.
class BottomBar extends StatefulWidget {
  final Widget? child;
  const BottomBar({this.child, super.key});

  @override
  State<BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<BottomBar> {
  /// More than two screens down the active vertical scroll view. Only then is scroll-to-top worth a button.
  final ValueNotifier<bool> _deep = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isRewardsTab = ValueNotifier<bool>(false);
  final floating.BottomBarController _barController = floating.BottomBarController();
  TabsRouter? _tabsRouter;
  int? _activeTabIndex;

  /// One key for the life of the bar, so the glass controls keep sharing the same backdrop layer across rebuilds.
  final BackdropKey _backdropKey = BackdropKey();

  void _syncActiveTab() {
    final int activeTabIndex = _tabsRouter?.activeIndex ?? 0;
    if (_activeTabIndex != activeTabIndex) {
      _activeTabIndex = activeTabIndex;
      _deep.value = false;
      _isRewardsTab.value = activeTabIndex == NavTab.rewards.index;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final TabsRouter router = AutoTabsRouter.of(context);
    if (router != _tabsRouter) {
      _tabsRouter?.removeListener(_syncActiveTab);
      _tabsRouter = router;
      _tabsRouter!.addListener(_syncActiveTab);
    }
    _syncActiveTab();
  }

  @override
  void dispose() {
    _tabsRouter?.removeListener(_syncActiveTab);
    _deep.dispose();
    _isRewardsTab.dispose();
    _barController.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    final ScrollMetrics metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    final bool deep = metrics.pixels > 2 * metrics.viewportDimension;
    if (deep != _deep.value) _deep.value = deep;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _syncActiveTab();
    final Widget? child = widget.child;
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final double railWidth = sideSafeColumnWidth(context);
    final bool oneHanded = LayoutPrefsScope.oneHandedOf(context);
    final bool avatarAbove = oneHanded && oneHandedAvatarAbove(context);
    if (railWidth > 0) {
      return BackdropGroup(
        backdropKey: _backdropKey,
        child: ColoredBox(
          color: theme.scaffoldBackgroundColor,
          child: Row(
            textDirection: oneHanded ? TextDirection.ltr : null,
            children: [
              Expanded(
                child: SideSafeColumnScope(
                  nativeWidth: railWidth,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeRight: true,
                    child: child ?? const SizedBox(),
                  ),
                ),
              ),
              SizedBox(
                width: railWidth,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double bottomPadding = MediaQuery.viewPaddingOf(context).bottom + 12;
                    return SingleChildScrollView(
                      primary: false,
                      reverse: true,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: bottomPadding),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - bottomPadding).clamp(0.0, double.infinity),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (oneHanded) ...const [
                                ProfileAvatarButton(floating: true),
                                SizedBox(height: PrismSpace.xxs),
                                NotificationBell(source: NotificationsEntrySourceValue.bottom),
                                SizedBox(height: 12),
                              ],
                              const PrismBottomNav(axis: Axis.vertical),
                              const SizedBox(height: 12),
                              const PrismFab(),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }
    return BackdropGroup(
      backdropKey: _backdropKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          floating.BottomBar(
            controller: _barController,
            layout: floating.BottomBarLayout(
              width: MediaQuery.sizeOf(context).width,
              borderRadius: BorderRadius.circular(500),
              fit: StackFit.expand,
              // The package lifts the row over the keyboard by default. It rode up with the keyboard while it faded.
              avoidKeyboard: false,
            ),
            theme: floating.BottomBarThemeData(
              barDecoration: BoxDecoration(color: Colors.transparent, borderRadius: BorderRadius.circular(500)),
              iconDecoration: const BoxDecoration(),
              iconWidth: _scrollTopSize,
              iconHeight: _scrollTopSize,
            ),
            // Rendered by [_ScrollToTopButton] below so crossing the scroll-to-top threshold never rebuilds
            // [floating.BottomBar] or diffs the tab subtree.
            showIcon: false,
            // The tab Scaffolds do not know about the pill, so lift their floating snackbars above it. The keyboard hides
            // the pill, so then they sit on the keyboard.
            body: Theme(
              data: keyboardUp
                  ? theme
                  : theme.copyWith(
                      snackBarTheme: theme.snackBarTheme.copyWith(
                        insetPadding: (theme.snackBarTheme.insetPadding ?? const EdgeInsets.fromLTRB(15, 5, 15, 10))
                            .copyWith(bottom: _snackBarBottomInset + (avatarAbove ? _controlSize + PrismSpace.xs : 0)),
                      ),
                    ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _onScroll,
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: MediaQuery.viewPaddingOf(context).bottom + _fadeHeight,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [cs.surface.withValues(alpha: 0), cs.surface.withValues(alpha: 0.6)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            child: IgnorePointer(
              ignoring: keyboardUp,
              child: AnimatedOpacity(
                opacity: keyboardUp ? 0 : 1,
                duration: context.motion(PrismDurations.fast),
                child: Align(
                  heightFactor: 1.0,
                  child: oneHanded
                      ? _OneHandedRow(avatarAbove: avatarAbove, roomy: oneHandedRowHasRoom(context))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PrismBottomNav(labels: navLabelsFit(context)),
                            const SizedBox(width: _createGap),
                            const PrismFab(),
                          ],
                        ),
                ),
              ),
            ),
          ),
          _ScrollToTopButton(
            deep: _deep,
            isRewardsTab: _isRewardsTab,
            barController: _barController,
            keyboardUp: keyboardUp,
            iconColor: cs.onSurface,
          ),
        ],
      ),
    );
  }
}

/// The avatar before the pill and the bell after the create button. A narrower screen gets the avatar alone, which
/// opens a sheet with both, and the narrowest stands it above the create button so the pill keeps its size.
class _OneHandedRow extends StatelessWidget {
  const _OneHandedRow({required this.avatarAbove, required this.roomy});

  final bool avatarAbove;
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final Widget tabsAndCreate = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PrismBottomNav(labels: _oneHandedLabelsFit(context)),
        const SizedBox(width: _createGap),
        const PrismFab(),
      ],
    );
    if (avatarAbove) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const Padding(
            padding: EdgeInsetsDirectional.only(end: (_createSize - _controlSize) / 2),
            child: AccountButton(),
          ),
          const SizedBox(height: PrismSpace.xs),
          tabsAndCreate,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (roomy) const ProfileAvatarButton(floating: true) else const AccountButton(),
        const SizedBox(width: PrismSpace.xxs),
        tabsAndCreate,
        if (roomy) ...const [
          SizedBox(width: PrismSpace.xxs),
          NotificationBell(source: NotificationsEntrySourceValue.bottom),
        ],
      ],
    );
  }
}

/// Floating scroll-to-top disc that rebuilds independently of [floating.BottomBar] and the tab subtree when the
/// active scroll view crosses the two-viewport threshold or when the bar hides/shows.
class _ScrollToTopButton extends StatelessWidget {
  const _ScrollToTopButton({
    required this.deep,
    required this.isRewardsTab,
    required this.barController,
    required this.keyboardUp,
    required this.iconColor,
  });

  final ValueNotifier<bool> deep;
  final ValueNotifier<bool> isRewardsTab;
  final floating.BottomBarController barController;
  final bool keyboardUp;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    if (keyboardUp) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[deep, isRewardsTab, barController]),
      builder: (BuildContext context, Widget? _) {
        // Rewards is a card page, not a wall grid: the button would cover its text.
        if (!deep.value || barController.isVisible || isRewardsTab.value) {
          return const SizedBox.shrink();
        }
        final String label = context.l10n.navigationScrollToTop;
        return Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(_barInset),
              child: ExcludeSemantics(
                excluding: false,
                child: Semantics(
                  button: true,
                  label: label,
                  child: Tooltip(
                    excludeFromSemantics: true,
                    message: label,
                    child: SizedBox(
                      width: kMinInteractiveDimension,
                      height: kMinInteractiveDimension,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => unawaited(barController.scrollToStart()),
                          child: Center(
                            child: SizedBox(
                              width: _scrollTopSize,
                              height: _scrollTopSize,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween<double>(begin: 0, end: 1),
                                duration: context.motion(PrismDurations.fast),
                                curve: PrismCurves.enter,
                                builder: (BuildContext context, double t, Widget? child) => Opacity(
                                  opacity: t,
                                  child: Transform.scale(scale: 0.95 + 0.05 * t, child: child),
                                ),
                                child: NavGlass(
                                  circle: true,
                                  child: Center(child: Icon(Icons.arrow_upward_rounded, color: iconColor, size: 20)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
