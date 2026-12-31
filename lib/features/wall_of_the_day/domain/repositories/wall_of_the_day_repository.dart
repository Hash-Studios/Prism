import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';

abstract class WallOfTheDayRepository {
  Future<Result<WallOfTheDayEntity?>> fetchToday({bool forceRefresh = false});

  /// Today's saved pick, without any network read. Null when nothing is saved for today (UTC) or its creator is blocked.
  Future<WallOfTheDayEntity?> readCachedToday();

  /// The latest picks, newest first. Walls that are gone, hidden or not reviewed are left out.
  Future<Result<List<WotdPastPick>>> fetchRecent({int limit = 30, bool forceRefresh = false});

  /// The cached past picks, without any network read. Null when no cache exists or the block list is unknown.
  Future<List<WotdPastPick>?> readCachedRecent();
}
