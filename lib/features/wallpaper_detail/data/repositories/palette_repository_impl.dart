import 'dart:collection';
import 'dart:io';

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/error/failure.dart';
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
  PaletteRepositoryImpl({
    @ignoreParam Future<File?> Function(String url)? cachedThumbnailFile,
    @ignoreParam Future<File> Function(String url)? resolveFile,
    @ignoreParam Future<List<Color>> Function(File file)? extractColors,
    @ignoreParam int maxCacheEntries = _defaultMaxCacheEntries,
  }) : _cachedThumbnailFile = cachedThumbnailFile ?? _defaultCachedThumbnailFile,
       _resolveFile = resolveFile ?? _defaultResolveFile,
       _extractColors = extractColors ?? _defaultExtractColors,
       _maxCacheEntries = maxCacheEntries;

  static const int _defaultMaxCacheEntries = 128;

  final Future<File?> Function(String url) _cachedThumbnailFile;
  final Future<File> Function(String url) _resolveFile;
  final Future<List<Color>> Function(File file) _extractColors;
  final int _maxCacheEntries;

  final LinkedHashMap<String, PaletteEntity> _cache = LinkedHashMap<String, PaletteEntity>();
  final Map<String, Future<Result<PaletteEntity>>> _inFlight = <String, Future<Result<PaletteEntity>>>{};

  static Future<File?> _defaultCachedThumbnailFile(String url) async {
    try {
      final File? file = (await PrismImageCache.instance.getFileFromCache(url))?.file;
      if (file != null && file.existsSync()) return file;
    } catch (_) {
      // Fall back to _defaultResolveFile on cache read errors.
    }
    return null;
  }

  static Future<File> _defaultResolveFile(String url) async {
    if (isValidNetworkUrl(url)) {
      return PrismImageCache.instance.getSingleFile(url).timeout(const Duration(seconds: 30));
    }
    final Uri? uri = Uri.tryParse(url);
    final File local = File(uri?.scheme == 'file' ? uri!.toFilePath() : url);
    if (!await local.exists()) {
      throw FileSystemException('Local image file does not exist', local.path);
    }
    return local;
  }

  static Future<List<Color>> _defaultExtractColors(File file) async {
    final decoded = await decodeImageProvider(FileImage(file), side: 64);
    try {
      return await imageColors(decoded);
    } finally {
      decoded.dispose();
    }
  }

  @override
  Future<Result<PaletteEntity>> generatePalette(String imageUrl) async {
    final bool isLocalFile = p.isAbsolute(imageUrl) || Uri.tryParse(imageUrl)?.scheme == 'file';
    if (!isValidNetworkUrl(imageUrl) && !isLocalFile) {
      return Result.error(const ValidationFailure('Image url is not a valid network URI'));
    }

    final PaletteEntity? cached = _cache.remove(imageUrl);
    if (cached != null) {
      _cache[imageUrl] = cached;
      return Result.success(cached);
    }

    final Future<Result<PaletteEntity>>? existing = _inFlight[imageUrl];
    if (existing != null) return existing;

    final Future<Result<PaletteEntity>> request = _computePalette(imageUrl, isLocalFile: isLocalFile);
    _inFlight[imageUrl] = request;
    try {
      final Result<PaletteEntity> result = await request;
      final PaletteEntity? data = result.data;
      if (result.isSuccess && data != null) {
        _putCache(imageUrl, data);
      }
      return result;
    } finally {
      if (identical(_inFlight[imageUrl], request)) {
        _inFlight.remove(imageUrl);
      }
    }
  }

  Future<Result<PaletteEntity>> _computePalette(String imageUrl, {required bool isLocalFile}) async {
    try {
      File? image;
      if (!isLocalFile) {
        image = await _cachedThumbnailFile(imageUrl);
      }
      image ??= await _resolveFile(imageUrl);
      final List<Color> palette = await _extractColors(image);

      final int dominant = palette.isEmpty ? 0xffe57697 : palette.first.toARGB32();
      final List<int> colors = palette.map((color) => color.toARGB32()).toList(growable: false);
      return Result.success(
        PaletteEntity(imageUrl: imageUrl, dominantColorValue: dominant, paletteColorValues: colors),
      );
    } catch (error) {
      return Result.error(NetworkFailure('Failed to build palette: $error'));
    }
  }

  void _putCache(String key, PaletteEntity value) {
    if (_maxCacheEntries <= 0) return;
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }
}
