import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'home_fit_fixtures.dart';

String _grid(HomeScreenMask mask) {
  final String codes = mask.encode().split(':')[1];
  return <String>[
    for (int r = 0; r < mask.layout.rows; r++) codes.substring(r * mask.layout.cols, (r + 1) * mask.layout.cols),
  ].join('\n');
}

void main() {
  const double iphone = 852 / 393;

  group('detectHomeScreenMask', () {
    for (final HomeFixture fixture in homeFixtures()) {
      test('finds every cell on ${fixture.name}', () {
        final TargetPlatform platform = fixture.expected.layout == HomeLayout.iosPhone
            ? TargetPlatform.iOS
            : TargetPlatform.android;
        final HomeScreenMask mask = detectHomeScreenMask(fixture.frame, platform: platform);
        expect(mask.layout, fixture.expected.layout);
        expect(_grid(mask), _grid(fixture.expected));
      });
    }

    test('a tablet-shaped screenshot uses the tablet grid', () {
      final HomeFixture fixture = homeFixtures().first;
      // Crop the iPhone fixture to a 4:3 frame.
      final int height = (fixture.frame.width * 4 / 3).round();
      final mask = detectHomeScreenMask(fixture.frame.cropTop(height), platform: TargetPlatform.iOS);
      expect(mask.layout, HomeLayout.tablet);
    });
  });

  group('HomeScreenMask', () {
    test('round-trips through its stored form', () {
      final HomeScreenMask mask = homeFixtures()[1].expected;
      expect(HomeScreenMask.parse(mask.encode()), mask);
    });

    test('rejects a stored value with the wrong length, layout or cell code', () {
      expect(HomeScreenMask.parse('iosPhone:iii'), isNull);
      expect(HomeScreenMask.parse('nokia:${'e' * 24}'), isNull);
      expect(HomeScreenMask.parse('iosPhone:${'x' * 24}'), isNull);
      expect(HomeScreenMask.parse(42), isNull);
    });

    test('a tap cycles empty, icon, widget', () {
      expect(HomeCell.empty.next, HomeCell.icon);
      expect(HomeCell.icon.next, HomeCell.widget);
      expect(HomeCell.widget.next, HomeCell.empty);
    });
  });

  group('fitScore', () {
    final HomeScreenMask topIcons = homeFixtures().first.expected; // three rows of icons at the top
    final WallMap calmTop = wallMapOf(wallFrame((y) => y < 0.5));
    final WallMap busyTop = wallMapOf(wallFrame((y) => y >= 0.5));

    test('stays within 0 to 100', () {
      for (final WallMap wall in <WallMap>[calmTop, busyTop, wallMapOf(wallFrame((_) => true))]) {
        expect(fitScore(wall, topIcons, aspect: iphone), inInclusiveRange(0, 100));
      }
    });

    test('a calm top fits icons at the top better than a busy top', () {
      expect(
        fitScore(calmTop, topIcons, aspect: iphone),
        greaterThan(fitScore(busyTop, topIcons, aspect: iphone) + 20),
      );
    });

    test('an empty page with only the dock prefers the busy part away from the dock', () {
      final HomeScreenMask empty = homeFixtures()[4].expected;
      final WallMap busyBottom = wallMapOf(wallFrame((y) => y < 0.6));
      final WallMap busyTopOnly = wallMapOf(wallFrame((y) => y > 0.4));
      expect(fitScore(busyTopOnly, empty, aspect: iphone), greaterThan(fitScore(busyBottom, empty, aspect: iphone)));
    });

    test('a flat wall gets a neutral placement and full calm', () {
      final int flat = fitScore(wallMapOf(wallFrame((_) => true)), topIcons, aspect: iphone);
      // calm 1, labels 1 (dark), placement 0.5.
      expect(flat, (100 * (fitCalmWeight + fitLabelWeight + fitPlacementWeight * 0.5)).round());
    });

    test('interest above the launcher grid counts toward the whole wall', () {
      final HomeScreenMask empty = homeFixtures()[4].expected;
      final Float32List brightness = Float32List(WallMap.cellCount)..fillRange(0, WallMap.cols, 1);
      final WallMap wall = WallMap(
        busy: Float32List(WallMap.cellCount),
        bright: brightness,
        lowContrast: Float32List(WallMap.cellCount),
      );
      // The empty cells cover over half the screen but contain none of its interest.
      // Placement is zero; calm (45) and legible labels (25) remain.
      expect(fitScore(wall, empty, aspect: iphone), 70);
    });
  });

  group('rankByFit', () {
    test('with a mask, a calm-top wall beats a busy-top wall', () {
      final HomeScreenMask mask = homeFixtures().first.expected;
      final Map<String, WallMap> walls = <String, WallMap>{
        'busy-top': wallMapOf(wallFrame((y) => y >= 0.5)),
        'calm-top': wallMapOf(wallFrame((y) => y < 0.5)),
      };
      final List<String> ranked = rankByFit(<String>[
        'busy-top',
        'calm-top',
      ], (key) => fitScore(walls[key]!, mask, aspect: iphone));
      expect(ranked, <String>['calm-top', 'busy-top']);
    });

    test('keeps the order for equal scores and puts unscored items last', () {
      expect(rankByFit(<String>['a', 'b', 'c', 'd'], (k) => k == 'c' ? null : (k == 'd' ? 90 : 50)), <String>[
        'd',
        'a',
        'b',
        'c',
      ]);
    });
  });
}
