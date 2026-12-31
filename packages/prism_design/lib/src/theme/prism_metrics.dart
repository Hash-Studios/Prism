import 'package:flutter/material.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Metrics of the app-wide chip theme built by `withPrismChipTheme` in `theme.dart`.
abstract final class PrismChipMetrics {
  static const double fontSize = 14;

  /// Line height factor. It fixes the label at 18 px, so the chip is 36 px high with [padding] and its 1 px border.
  static const double labelHeight = 1.3;

  static const double iconSize = 16;

  /// Around the label and the icon. With [labelPadding] a chip has 14 px at each end. A chip that sets its own
  /// padding keeps this label padding, so its text never touches the rounded end.
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 6, vertical: 8);
  static const EdgeInsets labelPadding = EdgeInsets.symmetric(horizontal: 8);

  /// Alpha of the foreground colour for the fill of an unselected chip.
  static const double restFillAlpha = 0.08;

  /// Alpha of the foreground colour for the fill of a disabled chip.
  static const double disabledFillAlpha = 0.08;

  /// Alpha of the label of a disabled chip.
  static const double disabledLabelAlpha = 0.5;

  /// The avatar box is 24 px wide for a 16 px icon, so the icon keeps clear of the rounded end.
  static const BoxConstraints avatarConstraints = BoxConstraints.tightFor(width: 24, height: 16);

  /// Contrast an unselected label must reach against its fill. A theme foreground that is weaker is darkened
  /// (or lightened) until it does.
  static const double minLabelContrast = 4.5;
}

/// Width caps for tablets. Each cap is wider than any phone, so a phone keeps the full screen width.
abstract final class PrismLayout {
  /// Most a page of text, lists or forms grows to.
  static const double readableWidth = 640;

  /// Most a floating panel or bar over full-screen art grows to.
  static const double panelWidth = 560;

  /// Shortest side, in logical pixels, from which a screen is a tablet.
  static const double tabletShortestSide = 600;
}

/// Columns for a grid of large wallpaper tiles: 2 on any phone (narrower than 600), then one per 200 pt up to 6.
int largeTileGridColumns(double width) => (width / 200).floor().clamp(2, 6);

/// The smallest tap area: 48 dp on Android, as Material asks, and 44 points everywhere else, as Apple asks.
double prismTapTarget(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android ? kMinInteractiveDimension : 44;

/// Layout and sizing tokens for modal bottom sheets.
///
/// Keeping these in one place ensures all sheets share the same visual
/// language — drag handles, section labels, action bars, and spacing all
/// derive from here.
abstract final class PrismBottomSheet {
  static const double dragHandleWidth = 36;
  static const double dragHandleHeight = 4;

  /// Fully-rounded pill radius for the drag handle.
  static const double dragHandleRadius = 99;

  /// Gap between the status bar and the top of a full-height sheet.
  static const double topInset = 6;

  /// Radius of the sheet's top corners.
  static const double topRadius = PrismRadius.sheet;

  /// Height of the header row that holds the close button, the title and the trailing action.
  static const double headerRowHeight = 44;

  static const double closeButtonSize = 40;

  static const EdgeInsets headerPadding = EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: PrismSpace.xs);
  static const EdgeInsets bodyPadding = EdgeInsets.fromLTRB(PrismSpace.xl, 0, PrismSpace.xl, PrismSpace.xl);
  static const EdgeInsets actionsPadding = EdgeInsets.fromLTRB(
    PrismSpace.xl,
    PrismSpace.sm,
    PrismSpace.xl,
    PrismSpace.sm,
  );

  /// Cast under the floating sheet. Heavier than a card, so the sheet reads as a separate object.
  static const List<BoxShadow> shadow = <BoxShadow>[
    BoxShadow(color: Color(0x14000000), offset: Offset(0, 2), blurRadius: 6),
    BoxShadow(color: Color(0x1F000000), offset: Offset(0, 14), blurRadius: 36),
  ];

  /// Dims the screen behind a sheet.
  static const Color barrier = Color(0x52000000);

  static const double chipSpacing = 8;
  static const double chipRunSpacing = 8;

  static const int interestGridColumns = 3;
  static const double interestTileSpacing = 8;
  static const double interestTileAspectRatio = 0.9;
  static const double interestTileLabelInset = 8;
  static const double interestTileSelectedBorderWidth = 2;

  /// Selected tiles sink slightly, like a pressed card.
  static const double interestTileSelectedScale = 0.96;

  /// Strongest alpha of the [ColorScheme.scrim] gradient under the tile name.
  static const double interestTileScrimAlpha = 0.65;

  static const double interestCheckBadgeSize = 22;
  static const double interestCheckIconSize = 14;

  static const int learnedTermCount = 6;
  static const EdgeInsets learnedPillPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 10);

  /// Fixed track width so strengths compare across pills.
  static const double learnedBarWidth = 48;
  static const double learnedBarHeight = 3;
  static const double learnedBarTrackAlpha = 0.18;
}
