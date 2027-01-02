import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_carousel.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_hero_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/app_fonts.dart';

void main() {
  setUpAll(loadAppFontsForTest);

  for (final double textScale in <double>[1, 1.5, 2, 3]) {
    testWidgets('on a 320 point phone at $textScale times text the tag stays above the title', (tester) async {
      const double width = 288;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: width * feedCarouselAspect,
              child: FeedHeroCard(
                image: const SizedBox.expand(),
                semanticLabel: 'Drop',
                title: 'Winter Drop',
                subtitle: '12 walls, ends in 2 days',
                tag: const PrismTag(label: 'Weekly Drop', icon: PrismIcons.lock),
                onTap: () {},
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(PrismTag)).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('Winter Drop')).top),
      );
    });
  }
}
