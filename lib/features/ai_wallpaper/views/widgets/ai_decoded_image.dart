import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

class AiDecodedImage extends StatefulWidget {
  const AiDecodedImage({
    super.key,
    required this.url,
    required this.logicalWidth,
    required this.logicalHeight,
    this.filterQuality = FilterQuality.medium,
    this.useThumbnailCache = false,
    this.fallbackUrl,
  });

  final String url;

  /// The full image, shown when the thumbnail at [url] cannot load. A saved full image also works offline.
  final String? fallbackUrl;
  final double logicalWidth;
  final double logicalHeight;
  final FilterQuality filterQuality;
  final bool useThumbnailCache;

  @override
  State<AiDecodedImage> createState() => _AiDecodedImageState();
}

class _AiDecodedImageState extends State<AiDecodedImage> {
  late Future<File?> _localFile = _lookup(widget.url);

  Future<File?> _lookup(String url) async {
    try {
      return await OfflineAssetStore.instance.lookup(url);
    } on Object {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant AiDecodedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _localFile = _lookup(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int width = (widget.logicalWidth * dpr).round().clamp(32, 4096);
    final int height = (widget.logicalHeight * dpr).round().clamp(32, 4096);
    return FutureBuilder<File?>(
      future: _localFile,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file != null) {
          return Image.file(
            file,
            fit: BoxFit.cover,
            cacheWidth: width,
            cacheHeight: height,
            filterQuality: widget.filterQuality,
            // Clear cache or the cache limit can delete the file after the lookup.
            errorBuilder: (_, _, _) => _network(cs, width, height),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ColoredBox(color: cs.surfaceContainerHighest);
        }
        return _network(cs, width, height);
      },
    );
  }

  Widget _network(ColorScheme scheme, int width, int height) => CachedNetworkImage(
    imageUrl: widget.url,
    cacheManager: widget.useThumbnailCache ? PrismImageCache.instance : PrismFullImageCache.instance,
    fit: BoxFit.cover,
    memCacheWidth: width,
    memCacheHeight: height,
    filterQuality: widget.filterQuality,
    fadeInDuration: Duration.zero,
    fadeOutDuration: Duration.zero,
    errorWidget: (_, _, _) {
      final String? fallback = widget.fallbackUrl;
      if (fallback == null || fallback.isEmpty || fallback == widget.url) return _error(scheme);
      return AiDecodedImage(
        url: fallback,
        logicalWidth: widget.logicalWidth,
        logicalHeight: widget.logicalHeight,
        filterQuality: widget.filterQuality,
      );
    },
  );

  Widget _error(ColorScheme scheme) => ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Center(child: Icon(PrismIcons.brokenImage, color: scheme.onSurface.withValues(alpha: 0.3))),
  );
}
