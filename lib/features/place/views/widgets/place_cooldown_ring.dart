import 'dart:async';

import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// The wait before the next pixel. A ring fills while the wait runs and shows the time left in the centre. When the
/// wait ends it shows a check and pops once. [nextAt] null or in the past means ready.
class PlaceCooldownRing extends StatefulWidget {
  const PlaceCooldownRing({
    super.key,
    required this.nextAt,
    required this.cooldown,
    this.size = 56,
    this.clock = DateTime.now,
  });

  final DateTime? nextAt;
  final Duration cooldown;
  final double size;
  final DateTime Function() clock;

  @override
  State<PlaceCooldownRing> createState() => _PlaceCooldownRingState();
}

class _PlaceCooldownRingState extends State<PlaceCooldownRing> with SingleTickerProviderStateMixin {
  static const double _popFrom = 0.9;

  late final AnimationController _pop = AnimationController(vsync: this, value: 1, lowerBound: 0.8, upperBound: 1.2);
  Timer? _timer;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _sync(animate: false);
  }

  @override
  void didUpdateWidget(PlaceCooldownRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nextAt != widget.nextAt) {
      _timer?.cancel();
      _timer = null;
      _sync(animate: true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pop.dispose();
    super.dispose();
  }

  /// Starts the one-second tick while waiting and stops it when ready. Pops once on the move to ready.
  void _sync({required bool animate}) {
    final bool ready = _isReady(widget.nextAt, widget.clock());
    if (ready) {
      _timer?.cancel();
      _timer = null;
      if (animate && !_ready && !context.reduceMotion) _pulse();
    } else {
      _timer ??= Timer.periodic(const Duration(seconds: 1), _onTick);
    }
    _ready = ready;
  }

  void _onTick(Timer _) {
    if (!mounted) return;
    setState(() {});
    _sync(animate: true);
  }

  void _pulse() {
    _pop.value = _popFrom;
    unawaited(_pop.animateWith(SpringSimulation(PrismSprings.expressiveSpatialFast, _popFrom, 1, 0)));
  }

  static bool _isReady(DateTime? nextAt, DateTime now) => nextAt == null || !nextAt.isAfter(now);

  static String _format(Duration d) {
    final int seconds = (d.inMilliseconds + 999) ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final DateTime now = widget.clock();
    final bool ready = _isReady(widget.nextAt, now);
    final DateTime? nextAt = widget.nextAt;
    final Duration remaining = ready || nextAt == null ? Duration.zero : nextAt.difference(now);
    final int cooldownMicros = widget.cooldown.inMicroseconds;
    final double progress = ready || cooldownMicros <= 0
        ? 1
        : (1 - remaining.inMicroseconds / cooldownMicros).clamp(0.0, 1.0);

    final Widget ring = SizedBox.expand(
      child: CircularProgressIndicator(
        value: progress,
        strokeWidth: 4,
        strokeCap: StrokeCap.round,
        // ignore: deprecated_member_use, the 2024 look is the Expressive ring the design asks for
        year2023: false,
        color: cs.primary,
        backgroundColor: cs.onSurface.withValues(alpha: 0.12),
      ),
    );
    final Widget centre = ready
        ? Icon(Icons.check_rounded, color: cs.primary, size: widget.size * 0.4)
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_format(remaining), style: PrismTextStyles.rowTitle(context)),
          );

    return Semantics(
      label: ready ? null : context.l10n.placeNextPixelIn(_format(remaining)),
      liveRegion: false,
      child: ExcludeSemantics(
        child: ScaleTransition(
          scale: _pop,
          child: SizedBox.square(
            dimension: widget.size,
            child: Stack(alignment: Alignment.center, children: <Widget>[ring, centre]),
          ),
        ),
      ),
    );
  }
}
