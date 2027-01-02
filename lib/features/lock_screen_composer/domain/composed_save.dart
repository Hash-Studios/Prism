import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:flutter/widgets.dart' show Size, Widget;

/// Builds the Save button of the phone preview. It saves the wall with [fixes] and then with [composed] on top.
typedef PreviewSaveAction = Widget Function(String label, List<ReadabilityFix> fixes, ComposedSave? composed);

/// The name keys of a saved readability fix and of a [ComposedSave].
final RegExp _croppedCopyKey = RegExp(r'[_-](read-(clock|icons)-|lsc_-?\d)');

/// True when [path] is a copy that Save cropped to the screen, so the depth data of the wall does not fit it.
bool isCroppedCopy(String path) => _croppedCopyKey.hasMatch(path.split('/').last);

/// The Lock Screen Composer edits that a Save must put in the file.
class ComposedSave {
  const ComposedSave({required this.placement, required this.frame, required this.confirm});

  final WallpaperPlacement placement;

  /// False when there is nothing to compose yet. [confirm] can still find an edit made just before the tap.
  bool get hasEdits => placement != const WallpaperPlacement();

  /// The preview in physical pixels. The file has this shape, so a tablet on its side saves the crop it shows.
  final Size frame;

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
      if (frame.width > frame.height) 'wide',
    ].join('_');
  }
}
