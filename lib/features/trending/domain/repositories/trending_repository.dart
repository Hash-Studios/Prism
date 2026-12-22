import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';

abstract class TrendingRepository {
  /// The Prism wallpapers trending this week, most trending first. Walls that are gone, hidden or from blocked creators
  /// are left out. Returns a fresh local cache without hitting Firestore unless [forceRefresh] is true; when the
  /// network fails, it falls back to the last saved list.
  Future<TrendingFetch> fetch({bool forceRefresh = false});

  /// The last saved list, without any network read. Empty when nothing is saved or the save has expired.
  Future<List<PrismWallpaper>> readCached();
}

/// A load that failed because Firebase was not ready permits one refresh after successful initialization without
/// delaying its cache or error result.
class TrendingFetch {
  TrendingFetch.success(
    List<PrismWallpaper> walls, {
    this.retryAfterInitialization,
    this.fromCache = false,
    this.isStale = false,
  }) : result = Result.success(walls);

  TrendingFetch.error(Failure failure, {this.retryAfterInitialization})
    : result = Result.error(failure),
      fromCache = false,
      isStale = false;

  final Result<List<PrismWallpaper>> result;
  final Future<bool>? retryAfterInitialization;
  final bool fromCache;
  final bool isStale;
}
