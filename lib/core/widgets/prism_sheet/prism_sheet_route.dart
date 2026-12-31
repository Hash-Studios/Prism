import 'dart:math' as math;

import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

/// A height a sheet can snap to.
///
/// - [fit]: the height of the content.
/// - [medium]: about half the screen. For long lists the user is expected to browse.
/// - [large]: full height, just under the status bar.
enum PrismSheetDetent { fit, medium, large }

// The fit detent follows the live content height, so a body that grows while open is never cut off.
const SheetOffset _fitOffset = SheetOffset(1);
const SheetOffset _mediumOffset = SheetOffset.proportionalToViewport(0.55);

class _LargeOffset implements SheetOffset {
  const _LargeOffset();

  @override
  double resolve(ViewportLayout metrics) {
    final double height = metrics.viewportSize.height;
    if (height <= 0) return 0;
    return height * ((height - metrics.viewportPadding.top) / height).clamp(0.0, 1.0);
  }
}

// A sheet opens a little slower than it closes. The close must stay long enough to read: on the strong ease-out,
// 200 ms put most of the drop and the dim fade inside three frames, and it looked like a cut.
const Duration _openDuration = Duration(milliseconds: 280);
const Duration _closeDuration = Duration(milliseconds: 240);

/// Keeps one padding edge inside the space the sheet viewport has left.
///
/// The sheet subtracts this padding from the viewport when it builds the content constraints. A keyboard, a status
/// bar, or a zero-size parent can ask for more space than the viewport has, and the content height goes negative.
double _insetWithin(double inset, double limit) {
  if (!inset.isFinite || inset <= 0) return 0;
  if (limit.isInfinite) return inset;
  if (!limit.isFinite || limit <= 0) return 0;
  return math.min(inset, limit);
}

/// Opens a Prism bottom sheet. Build the inside with [PrismSheetBody], which draws the handle, the close button,
/// the title and the sticky actions.
///
/// The sheet reaches the bottom and the sides of a dimmed screen. It opens at [initialDetent] (the first of [detents]) and the
/// user can drag it between [detents]. A scroll view inside scrolls first, and the sheet moves only once the scroll
/// view is at its top.
///
/// Set [barrierDismissible] and [swipeDismissible] to false for a sheet the user must answer.
/// Set [dismissKeyboardOnDrag] on sheets with a text field, so a downward drag closes the keyboard first.
Future<T?> showPrismSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  List<PrismSheetDetent> detents = const <PrismSheetDetent>[PrismSheetDetent.fit, PrismSheetDetent.large],
  PrismSheetDetent? initialDetent,
  bool barrierDismissible = true,
  bool swipeDismissible = true,
  bool dismissKeyboardOnDrag = false,
  bool useRootNavigator = false,
  String? routeName,
}) {
  assert(detents.isNotEmpty, 'detents must contain at least one entry');
  final bool fitOnly = detents.length == 1 && detents.single == PrismSheetDetent.fit;
  final SheetController controller = SheetController();
  final String? normalizedRouteName = routeName?.trim();
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    _PrismSheetRoute<T>(
      sheetController: controller,
      settings: RouteSettings(
        name: normalizedRouteName == null || normalizedRouteName.isEmpty ? 'unnamed_sheet' : normalizedRouteName,
      ),
      barrierColor: PrismBottomSheet.barrier,
      barrierDismissible: barrierDismissible,
      swipeDismissible: swipeDismissible,
      transitionDuration: context.motion(_openDuration),
      reverseTransitionDuration: context.motion(_closeDuration),
      transitionCurve: PrismCurves.sheet,
      viewportBuilder: (_, child) => _PrismSheetViewport(child: child),
      builder: (_) {
        final Widget sheet = _PrismSheet(
          controller: controller,
          detents: detents,
          initialDetent: initialDetent ?? detents.first,
          fitOnly: fitOnly,
          child: Builder(builder: builder),
        );
        if (!dismissKeyboardOnDrag) return sheet;
        return SheetKeyboardDismissible(
          dismissBehavior: const SheetKeyboardDismissBehavior.onDragDown(isContentScrollAware: true),
          child: sheet,
        );
      },
    ),
  );
}

/// How many Prism sheets are on screen, counting one that is still animating away.
int get openPrismSheetCount => _PrismSheetRoute.open;

/// Disposes the sheet controller with the route. The navigator disposes a route only after its subtree is unmounted,
/// so nothing listens to the controller any more.
class _PrismSheetRoute<T> extends ModalSheetRoute<T> {
  _PrismSheetRoute({
    required this.sheetController,
    required super.builder,
    super.settings,
    super.viewportBuilder,
    super.barrierColor,
    super.barrierDismissible,
    super.swipeDismissible,
    super.transitionDuration,
    required this.reverseTransitionDuration,
    super.transitionCurve,
  });

  final SheetController sheetController;

  @override
  final Duration reverseTransitionDuration;

  static int open = 0;

  /// One animation for the sheet and the dim, so they always finish together.
  late final CurvedAnimation _curved;

  /// The share of the page height the page slides to hide the sheet: from the sheet's top to the bottom of the
  /// screen. Before the first layout the sheet has no metrics, so the page slides its full height.
  double _travel(double height) {
    final SheetMetrics? metrics = sheetController.metrics;
    if (metrics == null || !height.isFinite || height <= 0) return 1;
    return math.min(1, metrics.offset / height);
  }

  /// How much of the dim shows. During a swipe it follows how much of the sheet shows, as smooth_sheets does, and
  /// stays full until the sheet passes its lowest detent.
  double get _dimShare {
    if (!(navigator?.userGestureInProgress ?? false)) return _curved.value;
    final SheetMetrics? metrics = sheetController.metrics;
    final double lowest = metrics == null || metrics.size.height <= 0
        ? 1
        : (metrics.minOffset / metrics.size.height).clamp(0.0, 1.0);
    return lowest > 0 ? (sheetVisibility.value / lowest).clamp(0.0, 1.0) : sheetVisibility.value;
  }

  @override
  ModalSheetBarrierBuilder<T>? get barrierBuilder =>
      (_, onDismiss) => AnimatedModalBarrier(
        onDismiss: onDismiss,
        color: _SheetDim(this),
        dismissible: barrierDismissible,
        semanticsLabel: barrierLabel,
        barrierSemanticsDismissible: semanticsDismissible,
      );

  // The sheet slides its own height, not the screen's, on the dim's animation, so the dim reaches zero in the frame
  // the sheet leaves the screen. smooth_sheets runs the close with the open curve backwards, so an ease-out holds
  // still and then drops: ease out on the way down too. A swipe keeps the package's own linear follow. Both paths
  // build a SlideTransition under a LayoutBuilder, so a swipe that starts never remounts the sheet.
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (navigator?.userGestureInProgress ?? false) {
          return super.buildTransitions(context, animation, secondaryAnimation, child);
        }
        return SlideTransition(
          position: _curved.drive(
            Animatable<Offset>.fromCallback((t) => Offset(0, (1 - t) * _travel(constraints.maxHeight))),
          ),
          child: child,
        );
      },
    );
  }

  @override
  void install() {
    super.install();
    // The close eases in and out: a flipped strong ease-out moved most of the sheet in the first two frames, which
    // read as the sheet vanishing.
    _curved = CurvedAnimation(parent: animation!, curve: transitionCurve, reverseCurve: Curves.easeInOutCubic);
    open += 1;
  }

  @override
  void dispose() {
    open -= 1;
    _curved.dispose();
    // One frame later, so a notification the controller queued for the end of this frame still finds it alive.
    WidgetsBinding.instance.addPostFrameCallback((_) => sheetController.dispose());
    super.dispose();
  }
}

/// The barrier colour on the route's sheet animation.
class _SheetDim extends Animation<Color?> with AnimationWithParentMixin<double> {
  _SheetDim(this.route);

  final _PrismSheetRoute<dynamic> route;

  @override
  Animation<double> get parent => route._curved;

  @override
  Color? get value => Color.lerp(PrismBottomSheet.barrier.withAlpha(0), PrismBottomSheet.barrier, route._dimShare);
}

/// Keeps the sheet under the status bar and lifts it above the keyboard.
class _PrismSheetViewport extends StatelessWidget {
  const _PrismSheetViewport({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final EdgeInsets view = MediaQuery.viewPaddingOf(context);
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Clamp here, where the viewport size is known. smooth_sheets subtracts this padding from the viewport to get
        // the content max height, and a negative result fails layout.
        final double top = _insetWithin(view.top + PrismBottomSheet.topInset, constraints.maxHeight);
        final double bottom = _insetWithin(keyboard, constraints.maxHeight - top);
        return SheetViewport(
          padding: EdgeInsets.only(top: top, bottom: bottom),
          child: child,
        );
      },
    );
  }
}

class _PrismSheet extends StatelessWidget {
  const _PrismSheet({
    required this.controller,
    required this.detents,
    required this.initialDetent,
    required this.fitOnly,
    required this.child,
  });

  final SheetController controller;
  final List<PrismSheetDetent> detents;
  final PrismSheetDetent initialDetent;
  final bool fitOnly;
  final Widget child;

  static SheetOffset _offset(PrismSheetDetent detent) => switch (detent) {
    PrismSheetDetent.fit => _fitOffset,
    PrismSheetDetent.medium => _mediumOffset,
    PrismSheetDetent.large => const _LargeOffset(),
  };

  @override
  Widget build(BuildContext context) {
    final List<SheetOffset> snaps = detents.map(_offset).toList();
    return Sheet(
      controller: controller,
      initialOffset: _offset(initialDetent),
      snapGrid: snaps.length == 1 ? SheetSnapGrid.single(snap: snaps.single) : SheetSnapGrid(snaps: snaps),
      // A fit-only sheet must not bounce past its height and show the barrier above it.
      physics: fitOnly ? const ClampingSheetPhysics() : const BouncingSheetPhysics(bounceExtent: 16),
      // The iOS handoff: an inner scroll view scrolls until it reaches its top, then the sheet starts to move.
      scrollConfiguration: fitOnly
          ? SheetScrollConfiguration.disabled
          : const SheetScrollConfiguration(
              scrollSyncMode: SheetScrollHandlingBehavior.onlyFromTop,
              delegateUnhandledOverscrollToChild: true,
            ),
      decoration: SheetDecorationBuilder(
        size: SheetSize.stretch,
        builder: (_, child) => _PrismSheetSurface(child: child),
      ),
      child: child,
    );
  }
}

/// Paints the sheet fill, its shadow and its top corners. The sheet reaches the other three edges.
class _PrismSheetSurface extends StatelessWidget {
  const _PrismSheetSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The theme sets the fill: `surface` on light Prism themes, `surfaceContainerLow` elsewhere.
    final ThemeData theme = Theme.of(context);
    const BorderRadius shape = BorderRadius.vertical(top: Radius.circular(PrismBottomSheet.topRadius));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.bottomSheetTheme.modalBackgroundColor ?? theme.colorScheme.surfaceContainerLow,
        borderRadius: shape,
        boxShadow: PrismBottomSheet.shadow,
      ),
      child: ClipRRect(borderRadius: shape, child: child),
    );
  }
}
