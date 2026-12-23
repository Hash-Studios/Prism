import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart';
import 'package:Prism/features/wallpaper_position/data/placement_renderer.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:injectable/injectable.dart';
import 'package:path_provider/path_provider.dart';

const Duration _loadTimeout = Duration(seconds: 30);

@LazySingleton(as: WallpaperPositionRepository)
class WallpaperPositionRepositoryImpl implements WallpaperPositionRepository {
  @override
  Future<PlacementSource> load(String url) async {
    final File file = await WallpaperService.resolveToLocalFile(url).timeout(_loadTimeout);
    final ui.Image image = await _decodeCappedFromPath(file.path);
    return PlacementSource(image: image, computeDominantColor: () => dominantColorOf(image));
  }

  @override
  Future<File> render(
    PlacementSource source,
    WallpaperPlacement placement,
    ui.Size outputSize, {
    bool lossless = false,
  }) async {
    final ({int width, int height}) size = exportSize(
      outputSize.width.round(),
      outputSize.height.round(),
      deviceLongSidePx: math.max(outputSize.width, outputSize.height),
    );
    final ui.Color fillColor = placement.fit == PlacementFit.fitColor
        ? await source.resolveDominantColor()
        : source.dominantColor;
    final EncodedImage encoded = await renderPlacement(
      source.image,
      placement,
      width: size.width,
      height: size.height,
      fillColor: fillColor,
      lossless: lossless,
    );
    final Directory base = Directory('${(await getTemporaryDirectory()).path}/prism_edit');
    await base.create(recursive: true);
    final Directory directory = await base.createTemp('position_');
    final File file = File('${directory.path}/placement.${encoded.extension}');
    try {
      await file.writeAsBytes(encoded.bytes);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
    return file;
  }
}

Future<ui.Image> _decodeCappedFromPath(String filePath) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromFilePath(filePath);
  return _decodeCappedBuffer(buffer);
}

/// Decodes [bytes] so the long side is at most [maxExportLongSide], which keeps a 4K wall cheap to hold.
Future<ui.Image> decodeCapped(Uint8List bytes) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  return _decodeCappedBuffer(buffer);
}

Future<ui.Image> _decodeCappedBuffer(ui.ImmutableBuffer buffer) async {
  try {
    final ui.ImageDescriptor descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final int longSide = math.max(descriptor.width, descriptor.height);
      final double scale = longSide > maxExportLongSide ? maxExportLongSide / longSide : 1;
      final ui.Codec codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * scale).round(),
        targetHeight: (descriptor.height * scale).round(),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
