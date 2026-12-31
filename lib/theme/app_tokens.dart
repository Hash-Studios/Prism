import 'package:flutter/widgets.dart';
import 'package:prism_design/prism_design.dart';

export 'package:prism_design/prism_design.dart';

/// Layout constants for the personalized feed carousel and wallpaper grid.
abstract final class PrismFeedLayout {
  /// Number of wallpaper previews shown inside the carousel.
  static const int carouselPreviewCount = 4;

  /// Grid tile aspect ratio (width : height).
  static const double gridTileAspectRatio = 0.5;

  /// Minimal spacer appended when the feed still has more pages to load.
  static const double endOfPageSpacerHeight = 22;

  /// Gap between tiles of the home grid, on both axes. The same as the `PrismWallGrid` spacing.
  static const double gridSpacing = 8.0;

  /// Side margin of the home grid. The same as the `PrismWallGrid` margin, so every grid lines up.
  static const EdgeInsets gridPadding = EdgeInsets.symmetric(horizontal: PrismSpace.page);
}
