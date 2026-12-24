import 'package:Prism/core/utils/result.dart';

import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';

abstract class FavouriteWallsRepository {
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId});

  Future<Result<bool>> toggleFavourite({
    required String userId,
    required FavouriteWallEntity wall,
    required bool currentlyFavourited,
  });

  Future<Result<bool>> clearAll({required String userId, required List<String> wallIds});

  /// Restores multiple removed favourites in chunked batch writes.
  Future<Result<bool>> restoreMany({required String userId, required List<FavouriteWallEntity> walls});

  /// Pins [wall] at [pinnedAt], or unpins it when [pinnedAt] is null.
  Future<Result<void>> setPinned({required String userId, required FavouriteWallEntity wall, DateTime? pinnedAt});
}
