import 'package:flutter/widgets.dart';

/// How many screens before the end of a feed the next page starts to load.
///
/// A page takes about 1.1 s on a real phone (p90 2.1 s, December 2026), so a short distance leaves a fast scroll waiting
/// at the end.
const double kFeedLoadMoreScreens = 3;

/// Whether [metrics] are within [kFeedLoadMoreScreens] of the end of the scroll extent.
bool isNearFeedEnd(ScrollMetrics metrics) =>
    metrics.pixels >= metrics.maxScrollExtent - metrics.viewportDimension * kFeedLoadMoreScreens;
