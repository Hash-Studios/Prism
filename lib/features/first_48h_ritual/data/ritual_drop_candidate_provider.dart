import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:injectable/injectable.dart';

/// Builds a [RitualDropPreview] from existing client feeds (personalized category candidate -> Wall of the Day ->
/// bundled starter fallback), requiring zero undeployed backend endpoints.
@lazySingleton
class RitualDropCandidateProvider {
  RitualDropCandidateProvider(this._firstWallpaperService, this._wallOfTheDayRepository);

  final FirstWallpaperService _firstWallpaperService;
  final WallOfTheDayRepository _wallOfTheDayRepository;

  static const List<int> defaultDarkPaletteArgb = <int>[0xFF151922, 0xFF28344A, 0xFF4B6283, 0xFF93A8C7];
  static const List<int> defaultWarmPaletteArgb = <int>[0xFF3E2723, 0xFF8D5B4C, 0xFFD49A6A, 0xFFF2D3B3];
  static const List<int> defaultCoolPaletteArgb = <int>[0xFF102A43, 0xFF243B53, 0xFF486581, 0xFF9FB3C8];

  /// Null when no wallpaper outside [excludeWallpaperIds] is available right now, for example when the phone is offline.
  Future<RitualDropPreview?> prepareDrop({
    required int ritualDay,
    required DateTime unlockAtUtc,
    required List<String> tasteTags,
    required String fallbackStyleLabel,
    Set<String> excludeWallpaperIds = const <String>{},
  }) async {
    final String styleLabel = deriveStyleLabel(tasteTags, fallback: fallbackStyleLabel);
    final List<int> palette = derivePalette(tasteTags);
    final String dropId = 'ritual_day${ritualDay}_${unlockAtUtc.toUtc().millisecondsSinceEpoch}';

    OnboardingWallpaperVm? pick;
    try {
      pick = await _firstWallpaperService.recommendForOnboarding(tasteTags).timeout(const Duration(seconds: 3));
      if (pick != null && excludeWallpaperIds.contains(pick.wallpaperId)) {
        pick = null;
      }
    } catch (_) {
      pick = null;
    }

    if (pick != null && (pick.thumbnailUrl.isNotEmpty || pick.fullUrl.isNotEmpty)) {
      return RitualDropPreview(
        dropId: dropId,
        wallpaperId: pick.wallpaperId ?? dropId,
        wallpaperSource: pick.wallpaperSource ?? WallpaperSource.prism,
        fullUrl: pick.fullUrl,
        thumbnailUrl: pick.thumbnailUrl.isNotEmpty ? pick.thumbnailUrl : pick.fullUrl,
        styleLabel: styleLabel,
        paletteArgb: palette,
        unlockAtUtc: unlockAtUtc.toUtc(),
        ritualDay: ritualDay,
      );
    }

    try {
      final result = await _wallOfTheDayRepository.fetchToday().timeout(const Duration(seconds: 3));
      final WallOfTheDayEntity? wotd = result.data;
      final PrismWallpaper? wall = wotd?.wallpaper;
      if (result.isSuccess &&
          wotd != null &&
          (wotd.url.isNotEmpty || wotd.thumbnailUrl.isNotEmpty) &&
          (wall == null || FirstWallpaperService.isFreeWall(wall)) &&
          !excludeWallpaperIds.contains(wotd.wallId)) {
        return RitualDropPreview(
          dropId: dropId,
          wallpaperId: wotd.wallId,
          wallpaperSource: wotd.source == WallpaperSource.unknown ? WallpaperSource.prism : wotd.source,
          fullUrl: wotd.url,
          thumbnailUrl: wotd.thumbnailUrl.isNotEmpty ? wotd.thumbnailUrl : wotd.url,
          styleLabel: styleLabel,
          paletteArgb: palette,
          unlockAtUtc: unlockAtUtc.toUtc(),
          ritualDay: ritualDay,
        );
      }
    } catch (_) {
      // Fall through to bundled offline fallback.
    }

    try {
      final starters = await BundledWallpapers.load();
      final starter = starters.where((w) => !excludeWallpaperIds.contains(w.id)).firstOrNull;
      if (starter == null) return null;
      return RitualDropPreview(
        dropId: dropId,
        wallpaperId: starter.id,
        wallpaperSource: starter.source,
        fullUrl: starter.fullUrl,
        thumbnailUrl: starter.thumbnailUrl,
        styleLabel: styleLabel,
        paletteArgb: palette,
        unlockAtUtc: unlockAtUtc.toUtc(),
        ritualDay: ritualDay,
      );
    } catch (_) {
      return null;
    }
  }

  /// Derives a concise editorial style label from user [tasteTags].
  static String deriveStyleLabel(List<String> tasteTags, {required String fallback}) {
    final List<String> cleaned = tasteTags
        .map((String tag) => tag.trim())
        .where((String tag) => tag.isNotEmpty)
        .take(2)
        .map(_titleCase)
        .toList(growable: false);
    if (cleaned.isEmpty) return fallback;
    return cleaned.join(' ');
  }

  /// Selects a coherent 4-swatch fallback palette matching the user's taste tone.
  static List<int> derivePalette(List<String> tasteTags) {
    final String joined = tasteTags.join(' ').toLowerCase();
    if (joined.contains('warm') || joined.contains('sunset') || joined.contains('earth') || joined.contains('autumn')) {
      return defaultWarmPaletteArgb;
    }
    if (joined.contains('ocean') || joined.contains('sky') || joined.contains('nature') || joined.contains('blue')) {
      return defaultCoolPaletteArgb;
    }
    return defaultDarkPaletteArgb;
  }

  static String _titleCase(String value) {
    if (value.isEmpty) return value;
    return value
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .map((String part) => '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
        .join(' ');
  }
}
