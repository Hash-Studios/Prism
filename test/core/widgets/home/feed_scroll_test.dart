import 'package:Prism/core/widgets/home/feed_scroll.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

bool _near(double pixels, {required double end, double viewport = 800}) => isNearFeedEnd(
  FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: end,
    pixels: pixels,
    viewportDimension: viewport,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 1,
  ),
);

void main() {
  tearDown(() => LowDataMode.enabled.value = false);

  test('is near from 2,400 px before the end, on a phone and on a tablet', () {
    for (final double viewport in <double>[800, 1200]) {
      expect(_near(1599, end: 4000, viewport: viewport), isFalse);
      expect(_near(1600, end: 4000, viewport: viewport), isTrue);
    }
  });

  test('is not near at the top, on a pull to refresh, or in a list that does not scroll', () {
    expect(_near(0, end: 1000), isFalse);
    expect(_near(-80, end: 1000), isFalse);
    expect(_near(40, end: 0), isFalse);
    expect(_near(1, end: 1000), isTrue);
  });

  test('keeps the short distance in Data saver mode', () {
    LowDataMode.enabled.value = true;
    expect(_near(3399, end: 4000), isFalse);
    expect(_near(3400, end: 4000), isTrue);
  });
}
