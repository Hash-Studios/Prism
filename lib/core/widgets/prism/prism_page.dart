import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/utils/edge_to_edge_overlay_style.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prism_design/prism_design.dart';

/// The header of every page: an optional back button, a large title and trailing actions.
class PrismHeader extends StatelessWidget {
  const PrismHeader({
    super.key,
    required this.title,
    this.showBack = true,
    this.onBack,
    this.actions = const <Widget>[],
    this.titleWidget,
  });

  final String title;
  final bool showBack;

  /// Defaults to popping the current route.
  final VoidCallback? onBack;
  final List<Widget> actions;

  /// Replaces the title text, for example a search field. [title] stays the screen reader label.
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xs),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: <Widget>[
            if (showBack) ...<Widget>[
              PrismIconButton(
                icon: PrismIcons.arrowBack,
                tooltip: context.l10n.coreBack,
                onPressed: onBack ?? () => context.router.maybePop(),
              ),
              const SizedBox(width: PrismSpace.sm),
            ],
            Expanded(
              child:
                  titleWidget ??
                  Semantics(
                    header: true,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.6,
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTextStyles.screenTitle(context),
                      ),
                    ),
                  ),
            ),
            for (final Widget action in actions) ...<Widget>[const SizedBox(width: PrismSpace.xs), action],
          ],
        ),
      ),
    );
  }
}

/// A page with the shared [PrismHeader] pinned above [body]. A hairline appears under the header once the body
/// scrolls, so content never runs into the title without a boundary.
class PrismPage extends StatefulWidget {
  const PrismPage({
    super.key,
    required this.title,
    required this.body,
    this.showBack = true,
    this.onBack,
    this.actions = const <Widget>[],
    this.titleWidget,
    this.headerBottom,
    this.bottomBar,
    this.resizeToAvoidBottomInset = true,
    this.maxContentWidth = PrismLayout.readableWidth,
  });

  final String title;
  final Widget body;
  final bool showBack;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final Widget? titleWidget;

  /// Pinned under the header, for example a tab bar or a filter row.
  final Widget? headerBottom;

  /// Pinned at the bottom, for example the page's main action.
  final Widget? bottomBar;
  final bool resizeToAvoidBottomInset;

  /// On a tablet the header, body and bottom bar sit in a centred column this wide. Pass [double.infinity] for a page
  /// whose body is a wallpaper grid, so the grid can use the whole screen.
  final double maxContentWidth;

  @override
  State<PrismPage> createState() => _PrismPageState();
}

class _PrismPageState extends State<PrismPage> {
  final ValueNotifier<bool> _scrolled = ValueNotifier<bool>(false);
  bool _hasBuilt = false;
  TabController? _tabController;
  List<bool> _tabScroll = <bool>[];

  void _setTabController(TabController? controller, int length) {
    if (identical(controller, _tabController) && _tabScroll.length == length) return;
    _tabController?.removeListener(_onTabChanged);
    _tabController = controller;
    _tabScroll = List<bool>.filled(length, false);
    controller?.addListener(_onTabChanged);
  }

  void _syncScrolledDuringBuild(bool scrolled) {
    if (_scrolled.value == scrolled) return;
    if (_hasBuilt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrolled.value = scrolled;
      });
    } else {
      _scrolled.value = scrolled;
    }
  }

  void _onTabChanged() {
    final int index = _tabController!.index;
    _scrolled.value = index < _tabScroll.length && _tabScroll[index];
  }

  bool _onTabScroll(int index, ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return false;
    final bool scrolled = metrics.pixels > 2;
    _tabScroll[index] = scrolled;
    if (_tabController?.index == index) _scrolled.value = scrolled;
    return false;
  }

  bool _onScroll(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return false;
    _scrolled.value = metrics.pixels > 2;
    return false;
  }

  Widget _buildBody() {
    final Widget body = widget.body;
    if (body is TabBarView) {
      final TabController? controller = body.controller ?? DefaultTabController.maybeOf(context);
      _setTabController(controller, body.children.length);
      final int activeIndex = controller?.index ?? 0;
      _syncScrolledDuringBuild(activeIndex < _tabScroll.length && _tabScroll[activeIndex]);
      return TabBarView(
        key: body.key,
        controller: body.controller,
        physics: body.physics,
        dragStartBehavior: body.dragStartBehavior,
        viewportFraction: body.viewportFraction,
        clipBehavior: body.clipBehavior,
        children: <Widget>[
          for (int index = 0; index < body.children.length; index++)
            NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) => _onTabScroll(index, n.metrics),
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) => _onTabScroll(index, n.metrics),
                child: body.children[index],
              ),
            ),
        ],
      );
    }
    _setTabController(null, 0);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onScroll(n.metrics),
      child: NotificationListener<ScrollNotification>(onNotification: (n) => _onScroll(n.metrics), child: body),
    );
  }

  @override
  void dispose() {
    _tabController?.removeListener(_onTabChanged);
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget body = _buildBody();
    _hasBuilt = true;
    // A page over an image leaves a light clock behind. Every page says which clock its own surface needs.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: edgeToEdgeOverlayStyle(
        statusBarIconBrightness: cs.brightness == Brightness.dark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: cs.surface,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        bottomNavigationBar: widget.bottomBar == null
            ? null
            : Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
                // A hairline on top separates the pinned action from the content that scrolls under it.
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: cs.onSurface.withValues(alpha: 0.08))),
                  ),
                  child: SafeArea(
                    minimum: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.md),
                    child: PrismMaxWidth(maxWidth: widget.maxContentWidth, child: widget.bottomBar!),
                  ),
                ),
              ),
        body: SafeArea(
          bottom: false,
          child: PrismMaxWidth(
            maxWidth: widget.maxContentWidth,
            child: Column(
              children: <Widget>[
                PrismHeader(
                  title: widget.title,
                  showBack: widget.showBack,
                  onBack: widget.onBack,
                  actions: widget.actions,
                  titleWidget: widget.titleWidget,
                ),
                if (widget.headerBottom != null) widget.headerBottom!,
                ValueListenableBuilder<bool>(
                  valueListenable: _scrolled,
                  child: Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.08)),
                  builder: (BuildContext context, bool scrolled, Widget? child) => AnimatedOpacity(
                    opacity: scrolled ? 1 : 0,
                    duration: context.motion(PrismDurations.fast),
                    child: child,
                  ),
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
