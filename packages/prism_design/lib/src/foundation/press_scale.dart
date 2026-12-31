import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/widgets.dart';
import 'package:prism_design/src/foundation/prism_motion.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Scales [child] down while a pointer is down on it. Uses a [Listener], so the child still gets its own taps.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = PrismLook.pressScale, this.enabled = true});

  final Widget child;

  /// Scale while pressed.
  final double scale;

  /// When false, the child is shown as is.
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  final GlobalKey _childKey = GlobalKey();
  Offset? _down;

  AnimationController _ensureController() {
    final AnimationController? existing = _controller;
    if (existing != null) return existing;
    final AnimationController created = AnimationController.unbounded(vsync: this, value: 1);
    _controller = created;
    setState(() {});
    return created;
  }

  @override
  void didUpdateWidget(PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _down = null;
      _controller?.value = 1;
    } else if (oldWidget.scale != widget.scale && _down != null) {
      _setPressed(true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _down = null;
      _controller?.value = 1;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (!mounted || !widget.enabled || context.reduceMotion) return;
    if (pressed) {
      final AnimationController controller = _ensureController();
      controller.animateTo(widget.scale, duration: PrismDurations.press, curve: PrismCurves.enter);
      return;
    }
    final AnimationController? controller = _controller;
    if (controller == null) return;
    final SpringSimulation spring = SpringSimulation(
      PrismSprings.expressiveSpatialFast,
      controller.value,
      1,
      controller.velocity,
    );
    controller.animateWith(spring).whenComplete(() {
      if (mounted && !controller.isAnimating) controller.value = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget keyedChild = KeyedSubtree(key: _childKey, child: widget.child);
    final AnimationController? controller = _controller;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (!widget.enabled || context.reduceMotion) return;
        _down = e.position;
        _setPressed(true);
      },
      // A drag is a scroll, not a press: release the shrink once the finger leaves the slop.
      onPointerMove: (e) {
        if (_down != null && (e.position - _down!).distance > kTouchSlop) {
          _down = null;
          _setPressed(false);
        }
      },
      onPointerUp: (_) {
        _down = null;
        _setPressed(false);
      },
      onPointerCancel: (_) {
        _down = null;
        _setPressed(false);
      },
      child: controller == null
          ? keyedChild
          : AnimatedBuilder(
              animation: controller,
              builder: (context, child) => Transform.scale(scale: controller.value, child: child),
              child: keyedChild,
            ),
    );
  }
}
