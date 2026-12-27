import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:flutter/widgets.dart';

/// How many screens before the end of a feed the next page starts to load.
///
/// A page takes about 1.1 s on a real phone (p90 2.1 s, December 2026), so a short distance leaves a fast scroll waiting
/// at the end.
const double kFeedLoadMoreScreens = 3;

/// How close to the end of a feed, in logical pixels, the next page starts to load in Data saver mode.
const double kFeedLoadMoreExtentLowData = 600;

/// Whether [metrics] are close enough to the end of the scroll extent to start loading the next page.
bool isNearFeedEnd(ScrollMetrics metrics) {
  if (!metrics.hasPixels || !metrics.hasContentDimensions || !metrics.hasViewportDimension) return false;
  final double pixels = metrics.pixels;
  final double maxExtent = metrics.maxScrollExtent;
  final double viewport = metrics.viewportDimension;
  if (!pixels.isFinite || !maxExtent.isFinite || !viewport.isFinite) return false;
  if (maxExtent <= 0 || pixels <= 0 || viewport <= 0) return false;
  final double lead = LowDataMode.enabled.value ? kFeedLoadMoreExtentLowData : viewport * kFeedLoadMoreScreens;
  return pixels >= maxExtent - lead;
}
