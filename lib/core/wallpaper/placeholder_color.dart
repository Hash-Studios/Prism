import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:flutter/painting.dart';

/// How far a wall's colour moves toward the page surface, so a grid of colour blocks stays calm.
const double _mute = 0.25;

/// The block a tile of [item] shows while its picture loads: the wall's dominant colour, mixed a quarter of the way
/// toward [surface]. The hue stays. Null when the wall has no known colour; the caller then keeps its grey pulse.
Color? placeholderColorOf(FeedItemEntity item, Color surface) {
  final Color? colour = switch (item) {
    PrismFeedItem(:final wallpaper) => paletteColorById(wallpaper.colors?.firstOrNull)?.color,
    WallhavenFeedItem(:final wallpaper) => _parseHex(wallpaper.colors?.firstOrNull),
    PexelsFeedItem() => null,
  };
  return colour == null ? null : Color.lerp(colour, surface, _mute);
}

/// A Wallhaven colour such as `#663300`.
Color? _parseHex(String? value) {
  if (value == null || value.isEmpty) return null;
  var start = 0;
  var end = value.length;
  while (start < end && value.codeUnitAt(start) <= 0x20) {
    start++;
  }
  while (end > start && value.codeUnitAt(end - 1) <= 0x20) {
    end--;
  }
  if (start < end && value.codeUnitAt(start) == 0x23) start++; // '#'
  if (end - start != 6) return null;
  var rgb = 0;
  for (var i = start; i < end; i++) {
    final int c = value.codeUnitAt(i);
    final int nibble;
    if (c >= 0x30 && c <= 0x39) {
      nibble = c - 0x30;
    } else if (c >= 0x41 && c <= 0x46) {
      nibble = c - 0x41 + 10;
    } else if (c >= 0x61 && c <= 0x66) {
      nibble = c - 0x61 + 10;
    } else {
      return null;
    }
    rgb = (rgb << 4) | nibble;
  }
  return Color(0xFF000000 | rgb);
}
