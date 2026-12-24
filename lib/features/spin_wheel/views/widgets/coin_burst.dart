import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Coins that fly out from the middle and fade. [animation] runs 0 to 1; [radius] is how far the farthest coin goes.
/// It paints nothing at rest, and the page skips it under reduced motion.
class CoinBurst extends StatefulWidget {
  const CoinBurst({super.key, required this.animation, required this.radius, this.count = 10});

  final Animation<double> animation;
  final double radius;
  final int count;

  @override
  State<CoinBurst> createState() => _CoinBurstState();
}

class _CoinBurstState extends State<CoinBurst> {
  /// Fixed seed for the jitter: the same burst every time, so a frame is reproducible.
  static const int _jitterSeed = 7;
  static const AssetImage _coinAsset = AssetImage('assets/images/prism_coin.png');

  late List<_Coin> _coins;

  static List<_Coin> _generateCoins(int count) {
    final math.Random random = math.Random(_jitterSeed);
    return List<_Coin>.generate(
      count,
      (int i) => _Coin(
        angle: (i / count) * 2 * math.pi + (random.nextDouble() - 0.5) * 0.5,
        reach: 0.55 + 0.45 * random.nextDouble(),
        size: 20 + 10 * random.nextDouble(),
        delay: 0.06 * random.nextDouble(),
      ),
      growable: false,
    );
  }

  @override
  void initState() {
    super.initState();
    _coins = _generateCoins(widget.count);
  }

  @override
  void didUpdateWidget(covariant CoinBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.count != widget.count) {
      _coins = _generateCoins(widget.count);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: widget.animation,
        builder: (BuildContext context, Widget? _) {
          final double t = widget.animation.value;
          if (t <= 0 || t >= 1) return const SizedBox.shrink();
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[for (final _Coin coin in _coins) _paint(coin, t)],
          );
        },
      ),
    );
  }

  Widget _paint(_Coin coin, double t) {
    final double local = ((t - coin.delay) / (1 - coin.delay)).clamp(0.0, 1.0);
    final double out = Curves.easeOutCubic.transform(local);
    final double distance = widget.radius * coin.reach * out;
    final Offset offset = Offset(math.cos(coin.angle), math.sin(coin.angle)) * distance + Offset(0, 36 * local * local);
    final double fade = (local < 0.55 ? 1.0 : 1.0 - (local - 0.55) / 0.45).clamp(0.0, 1.0);
    final double scale = 0.55 + 0.45 * Curves.easeOut.transform(math.min(local * 3.5, 1)) - 0.15 * local;
    return Transform.translate(
      offset: offset,
      child: Transform.scale(
        scale: scale,
        // Image.opacity multiplies Paint.color alpha in RenderImage directly, avoiding per-coin Opacity saveLayers.
        child: Image(
          image: _coinAsset,
          width: coin.size,
          height: coin.size,
          opacity: AlwaysStoppedAnimation<double>(fade),
        ),
      ),
    );
  }
}

class _Coin {
  const _Coin({required this.angle, required this.reach, required this.size, required this.delay});

  final double angle;
  final double reach;
  final double size;
  final double delay;
}
