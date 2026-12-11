import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/core/widgets/pulse_placeholder.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:Prism/theme/jam_icons_icons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

class FavouriteTileImage extends StatelessWidget {
  const FavouriteTileImage({
    super.key,
    required this.thumbnailUrl,
    required this.fullUrl,
    required this.onUnavailable,
    this.allowFullUrlFallback = false,
    this.heroTag,
    this.memCacheHeight,
  });

  final String thumbnailUrl;
  final String fullUrl;
  final VoidCallback onUnavailable;
  final bool allowFullUrlFallback;
  final String? heroTag;
  final int? memCacheHeight;

  Widget _image(BuildContext context, String url, {String? fallback, int? decodeHeight}) => CachedNetworkImage(
    key: ValueKey<String>(url),
    imageUrl: url,
    cacheManager: PrismImageCache.instance,
    memCacheHeight: decodeHeight,
    fit: BoxFit.cover,
    fadeInDuration: context.motion(PrismDurations.fast),
    fadeInCurve: PrismCurves.enter,
    fadeOutDuration: context.motion(PrismDurations.fast),
    placeholder: (_, _) => const PulseFill(),
    errorWidget: (context, _, _) => fallback != null && fallback.isNotEmpty && fallback != url
        ? _image(context, fallback, decodeHeight: decodeHeight)
        : _unavailable(context),
  );

  Widget _unavailable(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => onUnavailable());
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(JamIcons.picture, color: theme.hintColor, size: 24),
            const SizedBox(height: 4),
            Text(
              context.l10n.wallpaperUnavailable,
              style: PrismTextStyles.caption(context).copyWith(color: theme.hintColor),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String? fallback = allowFullUrlFallback ? fullUrl : null;
    final String primary = thumbnailUrl.trim().isNotEmpty ? thumbnailUrl : fallback ?? '';
    final int resolvedHeight =
        memCacheHeight ?? gridTileDecodeHeight(context, crossAxisCount: PrismWallGrid.columns(context));
    final int? decodeHeight = resolvedHeight > 0 ? resolvedHeight : null;
    Widget tile = SizedBox.expand(
      child: primary.trim().isEmpty
          ? _unavailable(context)
          : _image(context, primary, fallback: fallback, decodeHeight: decodeHeight),
    );
    if (heroTag != null && !context.reduceMotion) {
      tile = Hero(tag: heroTag!, createRectTween: wallpaperHeroRectTween, child: tile);
    }
    return tile;
  }
}
