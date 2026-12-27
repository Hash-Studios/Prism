import 'package:Prism/core/widgets/home/feed_scroll.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FixedScrollMetrics _metrics({
  required double? pixels,
  required double? maxScrollExtent,
  required double? viewportDimension,
  double? minScrollExtent = 0,
}) => FixedScrollMetrics(
  minScrollExtent: minScrollExtent,
  maxScrollExtent: maxScrollExtent,
  pixels: pixels,
  viewportDimension: viewportDimension,
  axisDirection: AxisDirection.down,
  devicePixelRatio: 1,
);

void main() {
  setUp(() {
    LowDataMode.enabled.value = false;
  });

  tearDown(() {
    LowDataMode.enabled.value = false;
  });

  test('triggers within three viewports of the end once scrolled', () {
    expect(isNearFeedEnd(_metrics(pixels: 1599, maxScrollExtent: 4000, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 1600, maxScrollExtent: 4000, viewportDimension: 800)), isTrue);
  });

  test('returns false at the top or while pulling down to refresh', () {
    expect(isNearFeedEnd(_metrics(pixels: 0, maxScrollExtent: 1000, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: -80, maxScrollExtent: 1000, viewportDimension: 800)), isFalse);
  });

  test('returns false when the list does not scroll', () {
    expect(isNearFeedEnd(_metrics(pixels: 0, maxScrollExtent: 0, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 40, maxScrollExtent: 0, viewportDimension: 800)), isFalse);
  });

  test('returns false for zero, negative, infinite, NaN or missing dimensions', () {
    expect(isNearFeedEnd(_metrics(pixels: 0, maxScrollExtent: 0, viewportDimension: 0)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 4000, maxScrollExtent: 4000, viewportDimension: 0)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 100, maxScrollExtent: 4000, viewportDimension: -800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 100, maxScrollExtent: 4000, viewportDimension: double.infinity)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 100, maxScrollExtent: 4000, viewportDimension: double.nan)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 100, maxScrollExtent: double.infinity, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: double.nan, maxScrollExtent: 4000, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: null, maxScrollExtent: 4000, viewportDimension: 800)), isFalse);
    expect(
      isNearFeedEnd(_metrics(pixels: 100, minScrollExtent: null, maxScrollExtent: null, viewportDimension: 800)),
      isFalse,
    );
    expect(isNearFeedEnd(_metrics(pixels: 100, maxScrollExtent: 4000, viewportDimension: null)), isFalse);
  });

  test('keeps the 600 px distance when Data saver mode is on', () {
    LowDataMode.enabled.value = true;

    expect(isNearFeedEnd(_metrics(pixels: 1600, maxScrollExtent: 4000, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 3399, maxScrollExtent: 4000, viewportDimension: 800)), isFalse);
    expect(isNearFeedEnd(_metrics(pixels: 3400, maxScrollExtent: 4000, viewportDimension: 800)), isTrue);
  });
}
