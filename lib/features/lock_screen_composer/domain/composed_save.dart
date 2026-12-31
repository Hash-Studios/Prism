import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:flutter/widgets.dart' show Widget;

/// Builds the Save button of the phone preview. It saves the wall with [fixes] and then with [composed] on top.
typedef PreviewSaveAction = Widget Function(String label, List<ReadabilityFix> fixes, ComposedSave? composed);

/// The Lock Screen Composer edits that a Save must put in the file.
class ComposedSave {
  const ComposedSave({required this.placement, required this.confirm});

  final WallpaperPlacement placement;

  /// Runs on the tap, before anything is charged. It asks about the Pro shade when the account has no Pro, and gives
  /// the placement to save. Null means the user stopped.
  final Future<WallpaperPlacement?> Function() confirm;

  /// Safe in a file name and different for each composition.
  String get key {
    int percent(double value) => (value * 100).round();
    return <Object>[
      'lsc',
      percent(placement.dx),
      percent(placement.dy),
      percent(placement.zoom),
      percent(placement.topScrimStrength),
      if (placement.scrimSubject != null) 'subject',
    ].join('_');
  }
}
