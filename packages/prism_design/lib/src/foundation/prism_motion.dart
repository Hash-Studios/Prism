import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Shared easing curves. All of them start fast: the first frames are what the user watches.
abstract final class PrismCurves {
  /// Things that appear or arrive. A strong ease-out.
  static const Curve enter = Cubic(0.23, 1, 0.32, 1);

  /// Things that leave, and press feedback. Also an ease-out, so nothing starts slow. Pair it with a shorter
  /// duration than the matching entrance.
  static const Curve exit = Cubic(0.23, 1, 0.32, 1);

  /// [exit] for curves that run from 1 to 0: `reverseCurve` and `AnimatedSwitcher.switchOutCurve`. Flutter does not
  /// flip those, so a plain [exit] there holds still and then drops at the end.
  static const Curve exitReverse = FlippedCurve(exit);

  /// Things that move from one place to another on screen.
  static const Curve move = Cubic(0.77, 0, 0.175, 1);

  /// Bottom sheets and drawers.
  static const Curve sheet = Cubic(0.16, 1, 0.3, 1);

  /// A small overshoot for playful pops (badges, success ticks). Use sparingly.
  static const Curve pop = Cubic(.34, 1.56, .64, 1);

  /// The system spring as a curve, for things that change place or shape in an implicit animation. It passes the end
  /// and comes back, so never put it on an opacity. Pair it with [PrismSprings.duration].
  static const Curve spring = _SpringCurve();
}

/// Material 3 Expressive springs. Run them with [SpringSimulation]; they have no duration.
// ignore: avoid_classes_with_only_static_members
abstract final class PrismSprings {
  /// Small things that spring back to rest with a slight overshoot: press release.
  static final SpringDescription expressiveSpatialFast = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: PrismLook.springStiffness,
    ratio: PrismLook.springDamping,
  );

  /// How long [PrismCurves.spring] takes to settle.
  static const Duration duration = Duration(milliseconds: 500);
}

/// Eases [animation] with [PrismCurves.enter] going in and [PrismCurves.exitReverse] coming out. It owns the
/// [CurvedAnimation], so a transition builder that runs again does not stack up listeners on the route animation.
class PrismEased extends StatefulWidget {
  const PrismEased({super.key, required this.animation, required this.builder});

  final Animation<double> animation;
  final Widget Function(Animation<double> eased) builder;

  @override
  State<PrismEased> createState() => _PrismEasedState();
}

class _PrismEasedState extends State<PrismEased> {
  late CurvedAnimation _eased = _make();

  CurvedAnimation _make() =>
      CurvedAnimation(parent: widget.animation, curve: PrismCurves.enter, reverseCurve: PrismCurves.exitReverse);

  @override
  void didUpdateWidget(PrismEased oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _eased.dispose();
      _eased = _make();
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_eased);
}

extension PrismMotionContext on BuildContext {
  /// True when the system asks for less motion.
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;

  /// [d], or [Duration.zero] when the system asks for less motion.
  Duration motion(Duration d) => reduceMotion ? Duration.zero : d;
}

/// [Duration.zero] jumps.
///
/// [ScrollPosition.animateTo] builds a [DrivenScrollActivity] that reads its late
/// controller before the constructor finishes assigning it. Release builds throw
/// [LateInitializationError]. [PrismMotionContext.motion] is what produces that duration.
extension PrismScrollMotion on ScrollController {
  Future<void> animateOrJump(double offset, {required Duration duration, required Curve curve}) {
    return _jumpOrAnimate(
      duration: duration,
      jump: () => jumpTo(offset),
      animate: () => animateTo(offset, duration: duration, curve: curve),
    );
  }
}

extension PrismPageMotion on PageController {
  Future<void> animateOrJumpToPage(int page, {required Duration duration, required Curve curve}) {
    return _jumpOrAnimate(
      duration: duration,
      jump: () => jumpToPage(page),
      animate: () => animateToPage(page, duration: duration, curve: curve),
    );
  }
}

Future<void> _jumpOrAnimate({
  required Duration duration,
  required void Function() jump,
  required Future<void> Function() animate,
}) {
  if (duration == Duration.zero) {
    jump();
    return Future<void>.value();
  }
  return animate();
}

/// The step response of the token spring, sampled over [PrismSprings.duration].
class _SpringCurve extends Curve {
  const _SpringCurve();

  @override
  double transformInternal(double t) {
    const double damping = PrismLook.springDamping;
    final double omega = math.sqrt(PrismLook.springStiffness);
    final double wd = omega * math.sqrt(1 - damping * damping);
    final double s = t * PrismSprings.duration.inMilliseconds / 1000;
    return 1 - math.exp(-damping * omega * s) * (math.cos(wd * s) + damping * omega / wd * math.sin(wd * s));
  }
}
