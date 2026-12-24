import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';

abstract class WallhavenWallpaperRepository {
  /// [portraitOnly] adds `ratios=portrait`. [minResolution] (for example `1080x1920`) maps to `atleast`.
  /// [sorting] is a raw Wallhaven value such as `date_added` or `toplist`; `null` keeps the API default.
  /// [colors] is a Wallhaven colour hex such as `0066cc`. An empty [categoryName] searches without a query.
  /// Only a [refresh] reads or writes the cached first page. A failed later page is an error.
  /// When [preferFreshCache] is true on a first-page load, a fresh cached snapshot is returned without a network call.
  Future<Result<List<WallhavenWallpaper>>> fetchFeed({
    required String categoryName,
    required bool refresh,
    int categories,
    int purity,
    int startPage = 1,
    String? paginationKey,
    bool portraitOnly = true,
    String? minResolution,
    String? sorting,
    String? colors,
    bool preferFreshCache = false,
  });

  Future<Result<List<WallhavenWallpaper>>> fetchToplist({int page = 1, bool forceRefresh = false});

  Future<Result<WallhavenWallpaper?>> fetchById(String id);
  bool hasMoreForCategory(String categoryName, {String? paginationKey});
}
