import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';

/// The lookup failure message when two documents share one wall id.
const String ambiguousWallpaperIdentity = 'Ambiguous wallpaper identity';

abstract class PrismWallpaperRepository {
  /// Set [allowSavedFallback] to false when the screen already has items.
  Future<Result<List<PrismWallpaper>>> fetchFeed({required bool refresh, bool allowSavedFallback = true});

  /// Reviewed walls whose classifier category is [category], newest first. Hides blocked creators.
  Future<Result<List<PrismWallpaper>>> fetchByCategory(
    String category, {
    String? startAfterDocId,
    int limit = 24,
    String sourceTag = 'category_feed.prism_first',
  });

  /// Approved walls that have a desktop version, in a stable order.
  Future<Result<List<PrismWallpaper>>> fetchDesktopCompanions({String? startAfterDocId, int limit = 24});
  Future<Result<PrismWallpaper?>> fetchById(String id);

  /// Reads the current reviewed wall by canonical identity, without offline fallback.
  Future<Result<PrismWallpaper?>> fetchCanonicalById(String id);

  Future<Result<PrismWallpaper?>> fetchCanonicalByDocumentId(String documentId);

  /// Loads [walls/{documentId}] by Firestore document id (WOTD pointer uses doc ids).
  Future<Result<PrismWallpaper?>> fetchByDocumentId(String documentId);
  Future<Result<List<PrismWallpaper>>> fetchStreakShopWallpapers();
  bool get hasMore;
}
