import 'dart:io';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/utils/image_colors.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/palette_entity.dart';
import 'package:Prism/features/wallpaper_detail/domain/repositories/palette_repository.dart';
import 'package:flutter/material.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

@LazySingleton(as: PaletteRepository)
class PaletteRepositoryImpl implements PaletteRepository {
  @override
  Future<Result<PaletteEntity>> generatePalette(String imageUrl) async {
    final isLocalFile = p.isAbsolute(imageUrl) || Uri.tryParse(imageUrl)?.scheme == 'file';
    if (!isValidNetworkUrl(imageUrl) && !isLocalFile) {
      return Result.error(const ValidationFailure('Image url is not a valid network URI'));
    }

    try {
      final File image = await WallpaperService.resolveToLocalFile(imageUrl);
      final decoded = await decodeImageProvider(FileImage(image), side: 64);
      final List<Color> palette;
      try {
        palette = await imageColors(decoded);
      } finally {
        decoded.dispose();
      }

      final dominant = palette.isEmpty ? 0xffe57697 : palette.first.toARGB32();
      final colors = palette.map((color) => color.toARGB32()).toList();
      return Result.success(
        PaletteEntity(imageUrl: imageUrl, dominantColorValue: dominant, paletteColorValues: colors),
      );
    } catch (error) {
      return Result.error(NetworkFailure('Failed to build palette: $error'));
    }
  }
}
