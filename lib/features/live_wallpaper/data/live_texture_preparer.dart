import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:Prism/features/live_wallpaper/data/texture_geometry.dart';
import 'package:Prism/features/live_wallpaper/domain/entities/live_apply_outcome.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class LiveTextureException implements Exception {
  const LiveTextureException(this.failure);

  final LiveApplyFailure failure;

  @override
  String toString() => failure.name;
}

typedef _PreparedTexture = ({String path, TextureGeometry geometry, int sourceWidth, int sourceHeight});

/// Downloads a wallpaper and writes a screen-shaped JPEG that fits the renderer texture limits.
@lazySingleton
class LiveTexturePreparer {
  const LiveTexturePreparer();

  static int _nextOutputId = 0;

  Future<String> prepare(String imageUrl, double screenAspectRatio, {bool uniquePaths = false}) async =>
      (await _prepare(
        imageUrl,
        _fileName('live_wallpaper_texture.jpg', uniquePaths),
        (width, height) => _screenCrop(width, height, screenAspectRatio),
      )).path;

  /// The photo and its depth map, the map cropped with the photo's crop so near parts line up.
  Future<({String photo, String depth})> prepareWithDepth(
    String imageUrl,
    String depthMapUrl,
    double screenAspectRatio, {
    bool uniquePaths = false,
  }) async {
    final _PreparedTexture photo = await _prepare(
      imageUrl,
      _fileName('live_wallpaper_texture.jpg', uniquePaths),
      (width, height) => _screenCrop(width, height, screenAspectRatio),
    );
    try {
      final _PreparedTexture depth = await _prepare(
        depthMapUrl,
        _fileName('live_wallpaper_depth.jpg', uniquePaths),
        (width, height) => photo.geometry.scaledTo(
          fromWidth: photo.sourceWidth,
          fromHeight: photo.sourceHeight,
          toWidth: width,
          toHeight: height,
        ),
        useImageCache: true,
      );
      return (photo: photo.path, depth: depth.path);
    } catch (_) {
      try {
        await File(photo.path).delete();
      } catch (_) {}
      rethrow;
    }
  }

  static String _fileName(String name, bool uniquePaths) => uniquePaths
      ? '${p.basenameWithoutExtension(name)}_${DateTime.now().microsecondsSinceEpoch}_${_nextOutputId++}.jpg'
      : name;

  static TextureGeometry _screenCrop(int width, int height, double screenAspectRatio) =>
      TextureGeometry.compute(sourceWidth: width, sourceHeight: height, screenAspectRatio: screenAspectRatio);

  static Future<File> _resolveDepthMapFile(String url) async {
    if (!isValidNetworkUrl(url)) {
      return WallpaperService.resolveToLocalFile(url);
    }
    try {
      final File? cached = (await PrismImageCache.instance.getFileFromCache(url))?.file;
      if (cached != null && await cached.exists()) return cached;
    } catch (_) {}
    return PrismImageCache.instance.getSingleFile(url);
  }

  Future<_PreparedTexture> _prepare(
    String url,
    String fileName,
    TextureGeometry Function(int sourceWidth, int sourceHeight) geometryFor, {
    bool useImageCache = false,
  }) async {
    final File source;
    try {
      source = await (useImageCache ? _resolveDepthMapFile(url) : WallpaperService.resolveToLocalFile(url)).timeout(
        const Duration(seconds: 30),
      );
    } catch (_) {
      throw const LiveTextureException(LiveApplyFailure.textureDownloadFailed);
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? decoded;
    ui.PictureRecorder? recorder;
    ui.Picture? picture;
    ui.Image? cropped;
    File? target;
    try {
      final Uint8List bytes = await source.readAsBytes();
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final int sourceWidth = descriptor.width;
      final int sourceHeight = descriptor.height;
      final TextureGeometry geometry = geometryFor(sourceWidth, sourceHeight);
      final double scale = geometry.scale;
      codec = await descriptor.instantiateCodec(targetWidth: scale < 1 ? (descriptor.width * scale).round() : null);
      decoded = (await codec.getNextFrame()).image;
      codec.dispose();
      codec = null;
      recorder = ui.PictureRecorder();
      final double decodedScaleX = decoded.width / descriptor.width;
      final double decodedScaleY = decoded.height / descriptor.height;
      ui.Canvas(recorder).drawImageRect(
        decoded,
        ui.Rect.fromLTWH(
          geometry.cropLeft * decodedScaleX,
          geometry.cropTop * decodedScaleY,
          geometry.cropWidth * decodedScaleX,
          geometry.cropHeight * decodedScaleY,
        ),
        ui.Rect.fromLTWH(0, 0, geometry.outputWidth.toDouble(), geometry.outputHeight.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      picture = recorder.endRecording();
      cropped = await picture.toImage(geometry.outputWidth, geometry.outputHeight);
      picture.dispose();
      picture = null;
      decoded.dispose();
      decoded = null;
      descriptor.dispose();
      descriptor = null;
      buffer.dispose();
      buffer = null;
      final Uint8List jpeg = await encodeJpeg(cropped, quality: 90);
      if (jpeg.length > TextureGeometry.maxEncodedBytes) {
        throw const LiveTextureException(LiveApplyFailure.textureTooDetailed);
      }
      final Directory directory = await getTemporaryDirectory();
      target = File(p.join(directory.path, fileName));
      await target.writeAsBytes(jpeg, flush: true);
      return (path: target.path, geometry: geometry, sourceWidth: sourceWidth, sourceHeight: sourceHeight);
    } on LiveTextureException {
      rethrow;
    } catch (_) {
      if (target != null) {
        try {
          await target.delete();
        } catch (_) {}
      }
      throw const LiveTextureException(LiveApplyFailure.texturePreparationFailed);
    } finally {
      if (recorder?.isRecording ?? false) recorder!.endRecording().dispose();
      cropped?.dispose();
      picture?.dispose();
      decoded?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
