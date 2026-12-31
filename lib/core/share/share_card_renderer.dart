import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/share/share_card.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

typedef ShareCardRender = Future<File> Function(ShareCardFormat format, ShareCardContent content);
typedef ShareCardImageResolver = Future<ui.Image> Function(ImageProvider provider);

/// Renders [format] off-screen and writes it to the temp dir as a PNG.
Future<File> renderShareCardFile(
  ShareCardFormat format,
  ShareCardContent content, {
  ImageProvider? wallpaperProvider,
  ImageProvider? logoProvider,
  ShareCardImageResolver resolveImage = resolveShareCardImage,
}) async {
  ui.Image? wallpaper;
  ui.Image? logo;
  try {
    Future<ui.Image> loadWallpaper() async {
      // Fit within card bounds at decode time while preserving the source aspect ratio.
      final ImageProvider provider;
      if (wallpaperProvider != null) {
        provider = wallpaperProvider;
      } else {
        File? cached = await OfflineAssetStore.instance.lookup(content.imageUrl);
        if (cached == null && content.imageUrl.startsWith('http')) {
          cached = await _lookupCachedThumbnail(content.imageUrl);
        }
        final File source;
        if (cached != null) {
          source = cached;
        } else if (isKnownOfflineSync()) {
          final File? fallback = await _lookupPreviewGridFallback(content.imageUrl);
          source = fallback ?? await WallpaperService.resolveToLocalFile(content.imageUrl, allowNetwork: false);
        } else {
          File? resolved;
          try {
            resolved = await WallpaperService.resolveToLocalFile(content.imageUrl);
          } catch (_) {
            resolved = await _lookupPreviewGridFallback(content.imageUrl);
            if (resolved == null) rethrow;
          }
          source = resolved;
        }
        provider = FileImage(source);
      }
      return resolveImage(
        ResizeImage(
          provider,
          width: format.size.width.toInt(),
          height: format.size.height.toInt(),
          policy: ResizeImagePolicy.fit,
        ),
      );
    }

    final images = await Future.wait<ui.Image>(<Future<ui.Image>>[
      loadWallpaper(),
      Future.sync(() => resolveImage(logoProvider ?? const AssetImage(ShareCardStyle.logoAsset))),
    ], cleanUp: (image) => image.dispose());
    wallpaper = images[0];
    logo = images[1];
    final ByteData? bytes = await paintShareCard(
      ShareCard(wallpaper: wallpaper, logo: logo, content: content, format: format),
      size: format.size,
    );
    if (bytes == null) throw StateError('share card encode failed');
    final Directory dir = await getTemporaryDirectory();
    final File file = File('${dir.path}/prism_share_${format.name}_${DateTime.now().microsecondsSinceEpoch}.png');
    try {
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      return file;
    } catch (_) {
      try {
        if (await file.exists()) await file.delete();
      } catch (error, stackTrace) {
        logger.w('Could not delete incomplete share card', error: error, stackTrace: stackTrace);
      }
      rethrow;
    }
  } finally {
    wallpaper?.dispose();
    logo?.dispose();
  }
}

Future<File?> _lookupCachedThumbnail(String url) async {
  try {
    final File? thumbCached = (await PrismImageCache.instance.getFileFromCache(url))?.file;
    if (thumbCached != null && await thumbCached.exists() && await thumbCached.length() > 0) {
      return thumbCached;
    }
  } catch (_) {}
  return null;
}

/// When a Prism display derivative URL (`wallpaperPreview?id=...&thumb=...`) is not cached (e.g. offline), falls back
/// to the grid thumbnail already cached in [PrismImageCache].
Future<File?> _lookupPreviewGridFallback(String imageUrl) async {
  if (!isPrismWallpaperPreviewUrl(imageUrl)) return null;
  final String? thumb = Uri.tryParse(imageUrl.trim())?.queryParameters['thumb']?.trim();
  if (thumb == null || thumb.isEmpty || !thumb.startsWith('http')) return null;
  return await _lookupCachedThumbnail(thumb) ?? await OfflineAssetStore.instance.lookup(thumb);
}

/// Decodes [provider] once, failing after 12 seconds.
Future<ui.Image> resolveShareCardImage(ImageProvider provider) {
  final Completer<ui.Image> done = Completer<ui.Image>();
  final ImageStream stream = provider.resolve(ImageConfiguration.empty);
  late final Timer timeout;
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) {
        timeout.cancel();
        done.complete(info.image);
      } else {
        info.dispose();
      }
    },
    onError: (Object error, StackTrace? stackTrace) {
      stream.removeListener(listener);
      if (!done.isCompleted) {
        timeout.cancel();
        done.completeError(error, stackTrace);
      }
    },
  );
  timeout = Timer(const Duration(seconds: 12), () {
    stream.removeListener(listener);
    if (!done.isCompleted) done.completeError(TimeoutException('Image load timed out'));
  });
  stream.addListener(listener);
  return done.future;
}

class _ShareCardAdapter extends RenderObjectToWidgetAdapter<RenderBox> {
  _ShareCardAdapter({required super.container, super.child});

  @override
  _ShareCardElement createElement() => _ShareCardElement(this);
}

class _ShareCardElement extends RenderObjectToWidgetElement<RenderBox> {
  _ShareCardElement(super.widget);

  @override
  void deactivate() => super.deactivate();

  @override
  void unmount() => super.unmount();

  void disposeRoot() {
    deactivate();
    unmount();
  }
}

/// Lays out and paints [card] in its own render tree, so it never needs to be on screen.
Future<ByteData?> paintShareCard(Widget card, {Size size = const Size(1080, 1920)}) async {
  final RenderRepaintBoundary boundary = RenderRepaintBoundary();
  final PipelineOwner pipelineOwner = PipelineOwner();
  final RenderPositionedBox positionedBox = RenderPositionedBox(child: boundary);
  final RenderView renderView = RenderView(
    view: WidgetsBinding.instance.platformDispatcher.views.first,
    configuration: ViewConfiguration(logicalConstraints: BoxConstraints.tight(size)),
    child: positionedBox,
  );
  pipelineOwner.rootNode = renderView;
  final FocusManager focusManager = FocusManager();
  final BuildOwner buildOwner = BuildOwner(focusManager: focusManager);
  _ShareCardElement? element;
  try {
    renderView.prepareInitialFrame();
    element =
        _ShareCardAdapter(
              container: boundary,
              child: Directionality(textDirection: TextDirection.ltr, child: card),
            ).attachToRenderTree(buildOwner)
            as _ShareCardElement;
    buildOwner.buildScope(element);
    buildOwner.finalizeTree();
    pipelineOwner
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final ui.Image image = await boundary.toImage();
    try {
      return await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
  } finally {
    if (element != null) {
      element.update(_ShareCardAdapter(container: boundary));
      buildOwner.buildScope(element);
      buildOwner.finalizeTree();
    }
    pipelineOwner.rootNode = null;
    if (element != null) {
      element.disposeRoot();
    } else {
      boundary.dispose();
    }
    positionedBox.dispose();
    renderView.dispose();
    pipelineOwner.dispose();
    focusManager.dispose();
  }
}
