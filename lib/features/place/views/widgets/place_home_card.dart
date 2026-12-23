import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_hero_card.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// The Prism Place card on Home. Its picture is a mosaic of the palette, stable for the week.
class PlaceHomeCard extends StatelessWidget {
  const PlaceHomeCard({required this.canvas, required this.memCacheHeight, super.key});

  final PlaceCanvas canvas;
  final int memCacheHeight;

  @override
  Widget build(BuildContext context) {
    final String title = context.l10n.placeTitle;
    return FeatureHint(
      id: HintId.prismPlace,
      child: FeedHeroCard(
        image: SizedBox.expand(
          child: CustomPaint(isComplex: true, painter: _PlaceMosaicPainter(seed: canvas.weekKey.hashCode)),
        ),
        semanticLabel: title,
        title: title,
        subtitle: context.l10n.placeHomeSubtitle,
        onTap: () {
          PrismHaptics.tap();
          unawaited(analytics.track(PlaceActionEvent(action: 'home_card_tapped', weekKey: canvas.weekKey)));
          context.router.push(PlaceRoute(source: 'home'));
        },
      ),
    );
  }
}

/// Square tiles of palette colours. The same seed always draws the same mosaic.
class _PlaceMosaicPainter extends CustomPainter {
  const _PlaceMosaicPainter({required this.seed});

  static const int _columns = 18;

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final double cell = size.width / _columns;
    final int rows = (size.height / cell).ceil();
    final math.Random random = math.Random(seed);
    final Paint paint = Paint();
    for (int row = 0; row < rows; row++) {
      for (int column = 0; column < _columns; column++) {
        paint.color = Color(placePalette[random.nextInt(placePalette.length)]);
        canvas.drawRect(Rect.fromLTWH(column * cell, row * cell, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PlaceMosaicPainter old) => old.seed != seed;
}
