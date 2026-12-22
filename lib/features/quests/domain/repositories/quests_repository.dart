import 'package:Prism/core/coins/coins_service.dart';

abstract class QuestsRepository {
  /// Today's quests. Emits the current value first.
  Stream<QuestState?> watchQuests();

  /// Quest items the server just paid. Emits the current value first.
  Stream<List<QuestAward>> watchAwards();

  /// Syncs the quest state with the server. Returns true when the refresh succeeded.
  Future<bool> refresh();

  /// Call after the awards were shown.
  void consumeAwards();
}
