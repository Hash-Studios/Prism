import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/monitoring/error_reporter.dart';
import 'package:Prism/core/monitoring/monitoring_runtime.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

const Duration _thumbnailFade = PrismDurations.fast;
const Duration _fullFade = PrismDurations.base;

/// A wallpaper on a large surface, drawn with [BoxFit.cover]. The thumbnail shows first; the full picture fades in
/// over it and, once shown, stays. A copy on the device wins over the network. The full picture gets one retry, then
/// the thumbnail stays.
///
/// Without [placeholderColor], nothing is painted until a picture decodes, so whatever is under this (a grid tile's
/// Hero) shows through.
class ProgressiveWallpaperImage extends StatefulWidget {
  const ProgressiveWallpaperImage({
    super.key,
    required this.display,
    this.decodeBox,
    this.errorBuilder,
    this.onError,
    this.onPictureSize,
    this.onThumbnailOnly,
    this.placeholderColor,
  });

  final WallpaperDisplaySource display;

  /// The box, in logical pixels, the decode is sized for. Defaults to the screen. It is fixed, not the live layout, so
  /// a Hero flight does not decode again on every frame.
  final Size? decodeBox;

  /// Shown when no picture can load. `retry` loads both pictures again.
  final Widget Function(BuildContext context, VoidCallback retry)? errorBuilder;

  /// Called at most once per image attempt when loading the full picture fails (or the thumbnail fails when no full
  /// link is available).
  final VoidCallback? onError;

  /// Called after a frame with the pixel size of the full picture when it first paints. Its shape is the wallpaper's.
  /// The thumbnail is never reported: some sources crop it.
  final ValueChanged<Size>? onPictureSize;

  /// Called once when the thumbnail paints and the wall has no full link, as for a withheld original. The thumbnail
  /// is then all there is to load.
  final VoidCallback? onThumbnailOnly;

  /// The wall's own colour (see `placeholderColorOf`), painted under the pictures so the card is never blank or a
  /// foreign colour before the first frame. It covers anything under this widget, so leave it null where a decoded
  /// picture already sits underneath (a Hero flight from a grid tile).
  final Color? placeholderColor;

  /// Replaces the on-device lookup in tests.
  @visibleForTesting
  static Future<File?> Function(WallpaperDisplaySource display)? offlineCopyOverride;

  @override
  State<ProgressiveWallpaperImage> createState() => _ProgressiveWallpaperImageState();
}

class _ProgressiveWallpaperImageState extends State<ProgressiveWallpaperImage> {
  /// What the full layer loads: a URL, an `assets/` path or a file. Null while the device is checked.
  String? _full;
  File? _fullFile;

  /// The full picture is on the device, so it shows without a fade.
  bool _instant = false;

  /// The full picture has painted. From here the thumbnail is gone for this wall.
  bool _shown = false;
  ui.Image? _lastPaintedImage;
  ImageProvider? _lastPaintedProvider;
  bool _failed = false;
  bool _errorReported = false;
  bool _thumbnailOnlyReported = false;
  int _attempt = 0;
  int _generation = 0;
  int _retries = 0;
  Size? _reportedSize;

  @override
  void initState() {
    super.initState();
    LowDataMode.enabled.addListener(_onLowDataModeChanged);
    _resolve();
  }

  void _onLowDataModeChanged() {
    // The setting changes only what is downloaded. Starting over for a local or empty link would drop its callbacks.
    if (!mounted || !isValidNetworkUrl(widget.display.full)) return;
    // A full picture on screen is already paid for. Do not download a smaller one to replace it.
    if (_shown && LowDataMode.enabled.value) return;
    _failed = false;
    _errorReported = false;
    _attempt = 0;
    _resolve();
  }

  @override
  void didUpdateWidget(ProgressiveWallpaperImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.display == widget.display) return;
    final WallpaperDisplaySource before = oldWidget.display;
    final WallpaperDisplaySource now = widget.display;
    final bool sameWall = now.id != null && before.id == now.id && before.source == now.source;
    if (!sameWall || now.withheld) {
      _shown = false;
      _clearPaintedImages();
      _reportedSize = null;
    }
    _failed = false;
    _errorReported = false;
    _attempt = 0;
    _resolve();
  }

  @override
  void dispose() {
    LowDataMode.enabled.removeListener(_onLowDataModeChanged);
    ++_generation;
    _full = null;
    _fullFile = null;
    _clearPaintedImages();
    super.dispose();
  }

  void _clearPaintedImages() {
    final ui.Image? image = _lastPaintedImage;
    _lastPaintedImage = null;
    _lastPaintedProvider = null;
    image?.dispose();
  }

  RawImage? _rawImage(Widget child) {
    if (child is RawImage) return child;
    if (child is Semantics && child.child != null) return _rawImage(child.child!);
    return null;
  }

  void _markShown(int generation, ImageProvider provider, Widget child) {
    if (!mounted || generation != _generation) return;
    final RawImage? rawImage = _rawImage(child);
    if (rawImage?.image == null) return;
    final bool changed = provider != _lastPaintedProvider;
    if (changed) {
      _lastPaintedImage?.dispose();
      _lastPaintedImage = rawImage!.image!.clone();
    }
    _lastPaintedProvider = provider;
    if (!_shown || changed) setState(() => _shown = true);
  }

  void _notifyThumbnailOnly() {
    final String? effectiveFull = _full;
    if (_thumbnailOnlyReported ||
        widget.onThumbnailOnly == null ||
        (effectiveFull != null ? effectiveFull.isNotEmpty : widget.display.full.isNotEmpty)) {
      return;
    }
    _thumbnailOnlyReported = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onThumbnailOnly?.call();
    });
  }

  void _notifyError(int generation) {
    if (!mounted || generation != _generation || _errorReported) return;
    _errorReported = true;
    widget.onError?.call();
  }

  void _resolve() {
    _thumbnailOnlyReported = false;
    final int generation = ++_generation;
    final String full = widget.display.full;
    if (full.isEmpty) {
      _full = full;
      _fullFile = null;
      _instant = true;
      if (widget.display.source == WallpaperSource.prism && !widget.display.withheld) {
        unawaited(
          _onDevice(full).then((File? file) {
            if (!mounted || generation != _generation) return;
            if (file != null) {
              setState(() => _fullFile = file);
            } else if (_thumbnail.isEmpty) {
              _notifyError(generation);
            }
          }),
        );
      } else if (_thumbnail.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _notifyError(generation));
      }
      return;
    }
    if (!isValidNetworkUrl(full)) {
      _full = full;
      _fullFile = null;
      _instant = true;
      return;
    }
    // A wall that already shows its full picture keeps it until the new one is ready.
    if (!_shown) _full = null;
    unawaited(
      _onDevice(full).then((File? file) async {
        if (!mounted || generation != _generation) return;
        if (file != null) {
          setState(() {
            _fullFile = file;
            _instant = true;
            _full = full;
          });
          return;
        }
        final String link = _downloadLink(full);
        File? cachedLowData;
        if (link.isNotEmpty && link != full) {
          cachedLowData = await _cachedFullFile(link);
          if (!mounted || generation != _generation) return;
        }
        setState(() {
          _fullFile = cachedLowData;
          _instant = cachedLowData != null || link.isEmpty;
          _full = link;
        });
      }),
    );
  }

  /// What to download for [full]. Data saver mode takes the capped preview. An original that cannot be resized (such as
  /// Wallhaven's) gives an empty link, so the thumbnail stays.
  String _downloadLink(String full) {
    if (!LowDataMode.enabled.value || !isValidNetworkUrl(full)) return full;
    final String capped = lowDataWallpaperPreviewUrl(full);
    return capped.isEmpty && _thumbnail.isEmpty ? full : capped;
  }

  Future<File?> _cachedFullFile(String url) async {
    if (!isValidNetworkUrl(url)) return null;
    final File? syncCached = PrismFullImageCache.getCachedFileSync(url);
    if (syncCached != null && syncCached.existsSync()) return syncCached;
    try {
      return (await PrismFullImageCache.instance.getFileFromCache(url))?.file;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _onDevice(String full) async {
    final File? offline = await (ProgressiveWallpaperImage.offlineCopyOverride ?? wallpaperOfflineCopy)(widget.display);
    if (offline != null) return offline;
    return _cachedFullFile(full);
  }

  /// The thumbnail remains visible until the full image has actually painted, even when both links are the same.
  String get _thumbnail => isValidNetworkUrl(widget.display.thumbnail) ? widget.display.thumbnail : '';

  void _onFullError(Object error, int attempt, int generation) {
    if (!mounted || generation != _generation || attempt != _attempt || _failed) return;
    final String full = _full ?? widget.display.full;
    if (_attempt == 0) {
      unawaited(_evict(full, () => PrismFullImageCache.instance));
      setState(() {
        _attempt++;
        _instant = false;
        _fullFile = null;
        _full = _downloadLink(full);
      });
      return;
    }
    setState(() {
      _failed = true;
    });
    _notifyError(generation);
    unawaited(
      MonitoringRuntime.reporter.addBreadcrumb(
        message: 'Full wallpaper image failed, kept the thumbnail',
        category: 'wallpaper.image',
        severity: ErrorSeverity.warning,
        data: <String, Object?>{
          'source': widget.display.source?.name,
          'id': widget.display.id,
          'host': Uri.tryParse(full)?.host,
          'error': error.runtimeType.toString(),
        },
      ),
    );
  }

  /// Caches are passed as getters: a local file or asset must not open the disk cache.
  Future<void> _evict(String url, BaseCacheManager Function() cache) {
    if (!isValidNetworkUrl(url)) return Future<void>.value();
    return CachedNetworkImage.evictFromCache(url, cacheManager: cache()).then<void>((_) {}, onError: (Object _) {});
  }

  void _retry() {
    if (!mounted) return;
    final String thumb = widget.display.thumbnail;
    final String full = _full ?? widget.display.full;
    final ImageProvider? paintedProvider = _lastPaintedProvider;
    final int generation = ++_generation;
    _clearPaintedImages();
    setState(() {
      _failed = false;
      _errorReported = false;
      _shown = false;
      _full = null;
      _fullFile = null;
      _attempt = 0;
      _retries++;
      _reportedSize = null;
    });
    unawaited(
      Future.wait(<Future<void>>[
        if (paintedProvider != null) paintedProvider.evict().then<void>((_) {}, onError: (Object _) {}),
        _evict(thumb, () => PrismImageCache.instance),
        _evict(full, () => PrismFullImageCache.instance),
      ]).then((_) {
        if (!mounted || generation != _generation) return;
        setState(_resolve);
      }),
    );
  }

  ImageProvider? _provider(String link, BaseCacheManager Function() cache, File? file) {
    if (file != null) return FileImage(file);
    if (link.isEmpty) return null;
    if (link.startsWith('assets/')) return AssetImage(link);
    if (isValidNetworkUrl(link)) return CachedNetworkImageProvider(link, cacheManager: cache());
    final Uri? uri = Uri.tryParse(link);
    return FileImage(File(uri?.scheme == 'file' ? uri!.toFilePath() : link));
  }

  Widget _fadeIn(Widget child, Duration duration, {VoidCallback? onEnd}) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: 1),
    duration: duration,
    curve: PrismCurves.enter,
    onEnd: onEnd,
    builder: (_, double opacity, Widget? child) => Opacity(opacity: opacity, child: child),
    child: child,
  );

  Widget _thumbnailFrame(BuildContext context, Widget child, int? frame, bool sync) {
    if (frame == null) return const SizedBox.expand();
    _notifyThumbnailOnly();
    final Duration fade = context.motion(_thumbnailFade);
    return sync || fade == Duration.zero ? child : _fadeIn(child, fade);
  }

  void _reportSize(Widget child) {
    final ValueChanged<Size>? report = widget.onPictureSize;
    final ui.Image? image = _rawImage(child)?.image;
    if (report == null || image == null) return;
    final Size size = Size(image.width.toDouble(), image.height.toDouble());
    if (size == _reportedSize) return;
    _reportedSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) report(size);
    });
  }

  Widget _fullFrame(BuildContext context, Widget child, int? frame, bool sync, int generation, ImageProvider image) {
    if (frame != null) _reportSize(child);
    if (_shown && image == _lastPaintedProvider) return child;
    if (frame == null) return const SizedBox.expand();
    final Duration fade = context.motion(_fullFade);
    if (sync || _instant || fade == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _markShown(generation, image, child));
      return child;
    }
    return _fadeIn(child, fade, onEnd: () => _markShown(generation, image, child));
  }

  @override
  Widget build(BuildContext context) {
    final Size box = widget.decodeBox ?? MediaQuery.sizeOf(context);
    final double ratio = MediaQuery.devicePixelRatioOf(context);
    ImageProvider? sized(ImageProvider? provider) =>
        provider == null ? null : sizedWallpaperImage(provider, box, ratio, widget.display.pixelSize);

    final String? full = _full;
    final int generation = _generation;
    final ImageProvider? fullImage = _failed || full == null
        ? null
        : sized(_provider(full, () => PrismFullImageCache.instance, _fullFile));
    final ui.Image? fullFallback = _shown ? _lastPaintedImage : null;
    final ImageProvider? thumbnail = _shown ? null : sized(_provider(_thumbnail, () => PrismImageCache.instance, null));
    final bool fullMissing = _failed || (full != null ? full.isEmpty : widget.display.full.isEmpty);
    Widget buildError() => widget.errorBuilder?.call(context, _retry) ?? const SizedBox.expand();

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (widget.placeholderColor case final Color colour) ColoredBox(color: colour),
        if (fullFallback != null)
          RawImage(key: const ValueKey<String>('last-full'), image: fullFallback, fit: BoxFit.cover),
        if (thumbnail != null)
          Image(
            key: ValueKey<(String, int)>(('thumbnail', _retries)),
            image: thumbnail,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: _thumbnailFrame,
            errorBuilder: (_, _, _) {
              if (fullMissing) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _notifyError(generation));
                return buildError();
              }
              return const SizedBox.expand();
            },
          )
        else if (fullImage == null && fullFallback == null && fullMissing)
          buildError(),
        if (fullImage != null)
          Image(
            key: ValueKey<(String, int, int, int)>(('full', _retries, _attempt, _generation)),
            image: fullImage,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) =>
                _fullFrame(context, child, frame, sync, generation, fullImage),
            errorBuilder: (_, Object error, _) {
              final int attempt = _attempt;
              WidgetsBinding.instance.addPostFrameCallback((_) => _onFullError(error, attempt, generation));
              return const SizedBox.expand();
            },
          ),
      ],
    );
  }
}

/// Decodes the thumbnail of [display], and optionally downloads and decodes its full picture when [includeFull] is
/// true, with the keys a [ProgressiveWallpaperImage] for it reads. A widget built afterwards paints from memory, so a
/// switch shows no blank frame. A failure is ignored: the widget loads the picture itself.
Future<void> precacheWallpaperDisplay(
  BuildContext context,
  WallpaperDisplaySource display, {
  Size? decodeBox,
  bool includeFull = true,
}) async {
  final Size box = decodeBox ?? MediaQuery.sizeOf(context);
  final double ratio = MediaQuery.devicePixelRatioOf(context);
  ImageProvider sized(ImageProvider provider) => sizedWallpaperImage(provider, box, ratio, display.pixelSize);
  final List<Future<void>> work = <Future<void>>[
    if (isValidNetworkUrl(display.thumbnail))
      precacheImage(
        sized(CachedNetworkImageProvider(display.thumbnail, cacheManager: PrismImageCache.instance)),
        context,
        onError: (_, _) {},
      ),
  ];
  if (includeFull && isValidNetworkUrl(display.full)) {
    try {
      final File? syncCached = PrismFullImageCache.getCachedFileSync(display.full);
      final File? cached = syncCached != null && syncCached.existsSync()
          ? syncCached
          : (await PrismFullImageCache.instance.getFileFromCache(display.full))?.file;
      if (cached != null) {
        if (context.mounted) work.add(precacheImage(sized(FileImage(cached)), context, onError: (_, _) {}));
      } else if (!LowDataMode.enabled.value) {
        final File file = await PrismFullImageCache.instance.getSingleFile(display.full);
        if (context.mounted) work.add(precacheImage(sized(FileImage(file)), context, onError: (_, _) {}));
      }
    } catch (_) {}
  }
  await Future.wait(work);
}
