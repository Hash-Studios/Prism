import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:flutter/widgets.dart';

/// How close to the end of a feed, in logical pixels, the next page starts to load: about three phone screens.
///
/// A page takes about 1.1 s on a real phone (p90 2.1 s, December 2026), so a short distance leaves a fast scroll waiting
/// at the end.
const double kFeedLoadMoreExtent = 2400;

/// The same distance in Data saver mode, which does not load ahead.
const double kFeedLoadMoreExtentLowData = 600;

/// Whether the user scrolled down to within [kFeedLoadMoreExtent] of the end. At the top it is always false, so a short
/// list does not load its next page on a pull to refresh or a tab switch.
bool isNearFeedEnd(ScrollMetrics metrics) {
  final double lead = LowDataMode.enabled.value ? kFeedLoadMoreExtentLowData : kFeedLoadMoreExtent;
  return metrics.pixels > 0 && metrics.maxScrollExtent > 0 && metrics.pixels >= metrics.maxScrollExtent - lead;
}
