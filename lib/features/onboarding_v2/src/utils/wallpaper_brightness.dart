import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/utils/image_colors.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Brightness of the dominant colour of the image at [url], or null when it cannot be read. An empty [url] shows the
/// onboarding art, which is light.
Future<Brightness?> wallpaperBrightness(String url) async {
  if (url.isEmpty) return Brightness.light;
  try {
    final image = await decodeImageProvider(
      CachedNetworkImageProvider(url, cacheManager: PrismFullImageCache.instance),
      side: 64,
    );
    final List<Color> colors;
    try {
      colors = await imageColors(image, maxColors: 8);
    } finally {
      image.dispose();
    }
    return ThemeData.estimateBrightnessForColor(colors.firstOrNull ?? Colors.black);
  } catch (_) {
    return null;
  }
}
