import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';

/// A wall decoded for the studio.
class PlacementSource {
  PlacementSource({required this.image, ui.Color? dominantColor, Future<ui.Color> Function()? computeDominantColor})
    : _dominantColor = dominantColor,
      _computeDominantColor = computeDominantColor;

  final ui.Image image;
  ui.Color? _dominantColor;
  final Future<ui.Color> Function()? _computeDominantColor;
  Future<ui.Color>? _dominantColorFuture;

  /// Fills the bars in [PlacementFit.fitColor]. Falls back to black until [resolveDominantColor] completes.
  ui.Color get dominantColor => _dominantColor ?? const ui.Color.fromARGB(255, 0, 0, 0);

  /// True once [dominantColor] is known without running [resolveDominantColor].
  bool get hasDominantColor => _dominantColor != null;

  /// Computes [dominantColor] lazily on first demand (for [PlacementFit.fitColor]) and caches it.
  Future<ui.Color> resolveDominantColor() async {
    final ui.Color? cached = _dominantColor;
    if (cached != null) return cached;
    final Future<ui.Color> Function()? compute = _computeDominantColor;
    if (compute == null) return dominantColor;
    final ui.Color resolved = await (_dominantColorFuture ??= compute());
    _dominantColor = resolved;
    return resolved;
  }
}

abstract class WallpaperPositionRepository {
  /// Loads and decodes the wall at [url], a web address or a local file path. The decode is capped in size.
  Future<PlacementSource> load(String url);

  /// Renders [placement] at [outputSize] and writes it for the plugin to set. A file the user keeps is [lossless].
  Future<File> render(
    PlacementSource source,
    WallpaperPlacement placement,
    ui.Size outputSize, {
    bool lossless = false,
  });
}
