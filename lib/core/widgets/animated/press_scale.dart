import 'package:Prism/core/motion/prism_motion.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/widgets.dart';

/// Scales [child] down while a pointer is down on it. Uses a [Listener], so the child still gets its own taps.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.96, this.enabled = true});

  final Widget child;

  /// Scale while pressed.
  final double scale;

  /// When false, the child is shown as is.
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(vsync: this, value: 1);
  Offset? _down;

  @override
  void didUpdateWidget(PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _down = null;
      _controller.value = 1;
    } else if (oldWidget.scale != widget.scale && _down != null) {
      _setPressed(true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _down = null;
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (!mounted || !widget.enabled || context.reduceMotion) return;
    if (pressed) {
      _controller.animateTo(widget.scale, duration: PrismDurations.press, curve: PrismCurves.enter);
      return;
    }
    final SpringSimulation spring = SpringSimulation(
      PrismSprings.expressiveSpatialFast,
      _controller.value,
      1,
      _controller.velocity,
    );
    _controller.animateWith(spring).whenComplete(() {
      if (mounted && !_controller.isAnimating) _controller.value = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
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
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(scale: _controller.value, child: child),
        child: widget.child,
      ),
    );
  }
}
