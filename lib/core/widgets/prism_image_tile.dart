import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/widgets/pulse_placeholder.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// Hero tag for a wallpaper tile. It is unique per grid ([scope]), position and wallpaper, so the same wallpaper
/// shown twice never shares a tag.
String prismHeroTag(Object scope, int index, String id) => 'wall-${identityHashCode(scope)}-$index-$id';

/// Decode height, in physical pixels, for a grid tile that spans one of [crossAxisCount] equal columns of the screen
/// and has the given [aspectRatio] (width / height).
int gridTileDecodeHeight(BuildContext context, {required int crossAxisCount, double aspectRatio = 0.5}) {
  final double tileWidth = MediaQuery.sizeOf(context).width / crossAxisCount;
  return (tileWidth / aspectRatio * MediaQuery.devicePixelRatioOf(context)).round();
}

/// How long a tile's picture takes to fade in over its [PrismImageTile.placeholderColor].
const Duration _colourFade = Duration(milliseconds: 200);

/// A grid image that fades in over the [PulseFill] skeleton, or over [placeholderColor] when the wall's colour is
/// known. Fills its parent.
class PrismImageTile extends StatefulWidget {
  const PrismImageTile({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.memCacheHeight,
    this.memCacheWidth,
    this.heroTag,
    this.borderRadius,
    this.placeholderColor,
    this.cachedFullUrl,
  });

  final String url;

  /// Tries the full wallpaper after a thumbnail failure, then offers retry if both fail.
  final String? fallbackUrl;
  final int? memCacheHeight;
  final int? memCacheWidth;
  final String? heroTag;
  final BorderRadius? borderRadius;

  /// The wall's own colour (see `placeholderColorOf`). When set, the tile is a still block of it until the picture
  /// decodes, instead of the grey pulse.
  final Color? placeholderColor;

  /// The wall's full picture, the link the detail page caches (`WallpaperDisplaySource.of(wall).full`). When it is
  /// already in [PrismFullImageCache], the tile shows it at tile size instead of the small [url]. It is never
  /// downloaded here. Leave it empty for a wall whose full picture is withheld.
  final String? cachedFullUrl;

  @override
  State<PrismImageTile> createState() => _PrismImageTileState();
}

class _PrismImageTileState extends State<PrismImageTile> {
  int _attempt = 0;
  bool _retrying = false;
  bool _loadReported = false;
  bool _localFileFailed = false;
  final Stopwatch? _loadWatch = kReleaseMode ? null : (Stopwatch()..start());
  File? _syncLocalFile;
  Future<File?>? _localFileFuture;
  ValueListenable<int>? _watchedAssetIndex;
  ValueListenable<int>? _watchedFullIndex;

  @override
  void initState() {
    super.initState();
    _initLocalLookup();
  }

  @override
  void dispose() {
    _detachIndexListeners();
    super.dispose();
  }

  void _detachIndexListeners() {
    _watchedAssetIndex?.removeListener(_onIndexUpdated);
    _watchedAssetIndex = null;
    _watchedFullIndex?.removeListener(_onIndexUpdated);
    _watchedFullIndex = null;
  }

  void _onIndexUpdated() {
    if (!mounted || _localFileFailed) {
      _detachIndexListeners();
      return;
    }
    final String url = _effectiveUrl;
    if (url.isEmpty || _isLocalSource(url)) {
      _detachIndexListeners();
      return;
    }
    final String primary = widget.fallbackUrl?.trim().isNotEmpty == true ? widget.fallbackUrl!.trim() : url;
    final OfflineAssetStore assetStore = OfflineAssetStore.instance;
    final File? retainedSync = assetStore.lookupSync(primary);
    if (retainedSync != null) {
      _detachIndexListeners();
      setState(() => _syncLocalFile = retainedSync);
      return;
    }
    final String full = widget.cachedFullUrl?.trim() ?? '';
    if (isValidNetworkUrl(full)) {
      final File? cachedFullSync = PrismFullImageCache.getCachedFileSync(full);
      if (cachedFullSync != null) {
        _detachIndexListeners();
        setState(() => _syncLocalFile = cachedFullSync);
        return;
      }
    }
    if (assetStore.isIndexReady) {
      _watchedAssetIndex?.removeListener(_onIndexUpdated);
      _watchedAssetIndex = null;
    }
    if (PrismFullImageCache.isIndexLoaded) {
      _watchedFullIndex?.removeListener(_onIndexUpdated);
      _watchedFullIndex = null;
    }
  }

  @override
  void didUpdateWidget(PrismImageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fallbackUrl != widget.fallbackUrl ||
        oldWidget.cachedFullUrl != widget.cachedFullUrl) {
      _attempt = 0;
      _retrying = false;
      _loadReported = false;
      _localFileFailed = false;
      _loadWatch
        ?..reset()
        ..start();
      _initLocalLookup();
    }
  }

  void _initLocalLookup() {
    _detachIndexListeners();
    _syncLocalFile = null;
    _localFileFuture = null;
    final String url = _effectiveUrl;
    if (url.isEmpty || _isLocalSource(url)) return;

    final String primary = widget.fallbackUrl?.trim().isNotEmpty == true ? widget.fallbackUrl!.trim() : url;
    if (_isLocalSource(primary)) {
      _localFileFuture = _lookupLocalFile();
      return;
    }

    final OfflineAssetStore assetStore = OfflineAssetStore.instance;
    final File? retainedSync = assetStore.lookupSync(primary);
    if (retainedSync != null) {
      _syncLocalFile = retainedSync;
      return;
    }

    final String full = widget.cachedFullUrl?.trim() ?? '';
    final bool hasValidFull = isValidNetworkUrl(full);
    if (hasValidFull) {
      final File? cachedFullSync = PrismFullImageCache.getCachedFileSync(full);
      if (cachedFullSync != null) {
        _syncLocalFile = cachedFullSync;
        return;
      }
    }

    if (assetStore.mayHaveEntry(primary) || (hasValidFull && !PrismFullImageCache.hasSyncIndex)) {
      _localFileFuture = _lookupLocalFile();
      return;
    }

    if (!assetStore.isIndexReady) {
      final ValueListenable<int> assetIndex = assetStore.indexVersion;
      _watchedAssetIndex = assetIndex;
      assetIndex.addListener(_onIndexUpdated);
      assetStore.warmIndex();
    }
    if (hasValidFull && !PrismFullImageCache.isIndexLoaded) {
      final ValueListenable<int>? fullIndex = PrismFullImageCache.indexVersion;
      if (fullIndex != null) {
        _watchedFullIndex = fullIndex;
        fullIndex.addListener(_onIndexUpdated);
        PrismFullImageCache.warmIndex();
      }
    }
  }

  Future<File?> _lookupLocalFile() async {
    final String url = _effectiveUrl;
    if (url.isEmpty) return null;
    if (_isLocalSource(url)) return File(_filePath(url));
    final String primary = widget.fallbackUrl?.trim().isNotEmpty == true ? widget.fallbackUrl!.trim() : url;
    final String source = _filePath(primary);
    try {
      if (_isLocalSource(primary)) {
        final File localFile = File(source);
        if (await localFile.exists()) return localFile;
      }
      final File? retained = await OfflineAssetStore.instance.lookup(source);
      if (retained != null) return retained;
    } catch (_) {}
    return _cachedFull();
  }

  /// The full picture from the disk cache the detail page fills. Reads the cache only.
  Future<File?> _cachedFull() async {
    final String full = widget.cachedFullUrl?.trim() ?? '';
    if (!isValidNetworkUrl(full)) return null;
    try {
      return (await PrismFullImageCache.instance.getFileFromCache(full))?.file;
    } catch (_) {
      return null;
    }
  }

  String _filePath(String source) {
    final Uri? uri = Uri.tryParse(source);
    return uri?.scheme == 'file' ? uri!.toFilePath() : source;
  }

  bool _isLocalSource(String source) {
    final int len = source.length;
    if (len == 0) return false;
    if (len >= 7 &&
        (source.codeUnitAt(0) | 0x20) == 0x68 && // h
        (source.codeUnitAt(1) | 0x20) == 0x74 && // t
        (source.codeUnitAt(2) | 0x20) == 0x74 && // t
        (source.codeUnitAt(3) | 0x20) == 0x70) {
      // p
      final int c4 = source.codeUnitAt(4);
      if (c4 == 0x3a && source.codeUnitAt(5) == 0x2f && source.codeUnitAt(6) == 0x2f) return false;
      if ((c4 | 0x20) == 0x73 &&
          len >= 8 &&
          source.codeUnitAt(5) == 0x3a &&
          source.codeUnitAt(6) == 0x2f &&
          source.codeUnitAt(7) == 0x2f) {
        return false;
      }
    }
    final String scheme = Uri.tryParse(source)?.scheme.toLowerCase() ?? '';
    return scheme != 'http' && scheme != 'https';
  }

  String get _effectiveUrl => widget.url.trim().isNotEmpty ? widget.url.trim() : widget.fallbackUrl?.trim() ?? '';

  Future<void> _retry() async {
    PrismHaptics.tap();
    setState(() => _retrying = true);
    try {
      for (final url in {widget.url, widget.fallbackUrl}.whereType<String>().where((url) => url.isNotEmpty)) {
        await CachedNetworkImage.evictFromCache(url, cacheManager: PrismImageCache.instance);
      }
    } catch (error, stackTrace) {
      logger.w('Could not clear the wallpaper image cache for retry', error: error, stackTrace: stackTrace);
    } finally {
      if (mounted) {
        setState(() {
          _retrying = false;
          _localFileFailed = false;
          _attempt++;
          _initLocalLookup();
        });
      }
    }
  }

  bool get _hasExplicitDecodeSize => widget.memCacheHeight != null || widget.memCacheWidth != null;

  /// Decodes at the tile's own size so a grid does not hold full wallpapers in memory. A caller's width is used alone:
  /// a width and a height together decode to exactly that box and squash the image.
  int? _decodeHeight(BuildContext context, BoxConstraints constraints) =>
      widget.memCacheHeight ??
      (widget.memCacheWidth == null && constraints.hasBoundedHeight
          ? (constraints.maxHeight * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 4096)
          : null);

  Widget _image(BuildContext context, String url, {String? fallback}) => _hasExplicitDecodeSize
      ? _network(context, url, widget.memCacheHeight, fallback: fallback)
      : LayoutBuilder(
          builder: (context, constraints) =>
              _network(context, url, _decodeHeight(context, constraints), fallback: fallback),
        );

  void _reportImage(String name, {required bool success}) {
    if (kReleaseMode || _loadReported) return;
    _loadReported = true;
    PerformanceProbe.emit(
      kind: 'image.thumb',
      name: name,
      durationMs: _loadWatch!.elapsedMilliseconds,
      success: success,
    );
  }

  Widget _network(BuildContext context, String url, int? decodeHeight, {String? fallback}) => CachedNetworkImage(
    key: ValueKey((url, _attempt)),
    imageUrl: url,
    cacheManager: PrismImageCache.instance,
    fit: BoxFit.cover,
    fadeInDuration: context.motion(widget.placeholderColor == null ? PrismDurations.fast : _colourFade),
    fadeInCurve: PrismCurves.enter,
    fadeOutDuration: Duration.zero,
    memCacheHeight: decodeHeight,
    memCacheWidth: widget.memCacheWidth,
    imageBuilder: kReleaseMode
        ? null
        : (BuildContext context, ImageProvider imageProvider) {
            _reportImage('decoded', success: true);
            final ImageProvider provider = imageProvider is ResizeImage
                ? imageProvider
                : ResizeImage.resizeIfNeeded(widget.memCacheWidth, decodeHeight, imageProvider);
            return Image(image: provider, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
          },
    placeholder: (_, _) => _placeholder(),
    errorWidget: (context, _, _) {
      _reportImage('error', success: false);
      return _offlineOrNetworkFallback(context, url: url, decodeHeight: decodeHeight, fallback: fallback);
    },
  );

  Widget _offlineOrNetworkFallback(
    BuildContext context, {
    required String url,
    required int? decodeHeight,
    String? fallback,
  }) => FutureBuilder<File?>(
    key: ValueKey((url, fallback)),
    future: _localFileFuture ??= _lookupLocalFile(),
    builder: (context, snapshot) {
      final File? localFile = snapshot.data;
      if (localFile != null && !_localFileFailed) {
        final String fallbackUrl = fallback != null && fallback != url ? fallback : url;
        return _fileImage(localFile, decodeHeight, fallbackUrl: fallbackUrl);
      }
      if (snapshot.connectionState != ConnectionState.done) return _placeholder();
      if (fallback != null && fallback.isNotEmpty && fallback != url) {
        return _network(context, fallback, decodeHeight);
      }
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Align(
          alignment: AlignmentDirectional.bottomEnd,
          child: IconButton(
            tooltip: context.l10n.coreRetryImage,
            onPressed: _retrying ? null : _retry,
            icon: const Icon(PrismIcons.refresh),
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );
    },
  );

  /// The colour block shows through from under the tile, so it needs nothing here.
  Widget _placeholder() =>
      widget.placeholderColor == null ? PulseFill(borderRadius: widget.borderRadius) : const SizedBox.expand();

  Widget _fileImage(File file, int? decodeHeight, {String? fallbackUrl, String? secondaryFallbackUrl}) => Image.file(
    file,
    fit: BoxFit.cover,
    cacheHeight: decodeHeight,
    cacheWidth: widget.memCacheWidth,
    frameBuilder: (context, child, frame, sync) => sync
        ? child
        : AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: context.motion(widget.placeholderColor == null ? PrismDurations.fast : _colourFade),
            curve: PrismCurves.enter,
            child: child,
          ),
    errorBuilder: (context, _, _) {
      _localFileFailed = true;
      if (_syncLocalFile != null) {
        final String primary = widget.fallbackUrl?.trim().isNotEmpty == true
            ? widget.fallbackUrl!.trim()
            : _effectiveUrl;
        OfflineAssetStore.instance.evictFromSyncIndex(primary);
        final String full = widget.cachedFullUrl?.trim() ?? '';
        if (full.isNotEmpty) PrismFullImageCache.evictFromSyncIndex(full);
      }
      return fallbackUrl != null && isValidNetworkUrl(fallbackUrl)
          ? _network(context, fallbackUrl, decodeHeight, fallback: secondaryFallbackUrl)
          : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest, child: const SizedBox.expand());
    },
  );

  Widget _sizedFileImage(BuildContext context, File file, {String? fallbackUrl, String? secondaryFallbackUrl}) =>
      _hasExplicitDecodeSize
      ? _fileImage(file, widget.memCacheHeight, fallbackUrl: fallbackUrl, secondaryFallbackUrl: secondaryFallbackUrl)
      : LayoutBuilder(
          builder: (context, constraints) => _fileImage(
            file,
            _decodeHeight(context, constraints),
            fallbackUrl: fallbackUrl,
            secondaryFallbackUrl: secondaryFallbackUrl,
          ),
        );
  Widget _localImage(BuildContext context, String source) => _sizedFileImage(context, File(_filePath(source)));

  Widget _retainedOrNetworkImage(BuildContext context, String url) {
    final File? syncFile = _syncLocalFile;
    if (syncFile != null && !_localFileFailed) {
      return _sizedFileImage(context, syncFile, fallbackUrl: url, secondaryFallbackUrl: widget.fallbackUrl);
    }
    final Future<File?>? pendingLookup = _localFileFuture;
    if (pendingLookup == null) {
      return _image(context, url, fallback: widget.fallbackUrl);
    }
    return FutureBuilder<File?>(
      key: ValueKey((url, widget.fallbackUrl, widget.cachedFullUrl)),
      future: pendingLookup,
      builder: (context, snapshot) {
        final File? localFile = snapshot.data;
        if (localFile != null && !_localFileFailed) {
          return _sizedFileImage(context, localFile, fallbackUrl: url, secondaryFallbackUrl: widget.fallbackUrl);
        }
        final String primary = widget.fallbackUrl?.trim().isNotEmpty == true ? widget.fallbackUrl!.trim() : url;
        if (OfflineAssetStore.instance.mayHaveLocalFile(_filePath(primary)) &&
            snapshot.connectionState == ConnectionState.waiting) {
          return _placeholder();
        }
        return _image(context, url, fallback: widget.fallbackUrl);
      },
    );
  }

  static final Map<(int, BorderRadius?), BoxDecoration> _hairlineCache = <(int, BorderRadius?), BoxDecoration>{};

  static BoxDecoration _hairlineDecoration(Color onSurface, BorderRadius? borderRadius) {
    final (int, BorderRadius?) key = (onSurface.toARGB32(), borderRadius);
    return _hairlineCache[key] ??= () {
      if (_hairlineCache.length >= 16) _hairlineCache.clear();
      return BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: onSurface.withValues(alpha: 0.06)),
      );
    }();
  }

  @override
  Widget build(BuildContext context) {
    final String url = _effectiveUrl;
    Widget tile;
    if (url.isEmpty) {
      tile = _placeholder();
    } else if (_isLocalSource(url)) {
      tile = _localImage(context, url);
    } else {
      tile = _retainedOrNetworkImage(context, url);
    }
    tile = SizedBox.expand(child: tile);
    if (widget.placeholderColor case final Color colour) tile = ColoredBox(color: colour, child: tile);
    if (widget.borderRadius != null) tile = ClipRRect(borderRadius: widget.borderRadius!, child: tile);
    // A faint hairline keeps a light image from melting into a white page, and a dark one into a black page.
    tile = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: _hairlineDecoration(Theme.of(context).colorScheme.onSurface, widget.borderRadius),
      child: tile,
    );
    return widget.heroTag == null || context.reduceMotion
        ? tile
        : Hero(tag: widget.heroTag!, createRectTween: wallpaperHeroRectTween, child: tile);
  }
}
