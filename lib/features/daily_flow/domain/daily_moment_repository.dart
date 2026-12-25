import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/core/coins/spin_wheel.dart';

enum DailyMomentStep { streak, chest, spin }

abstract class DailyMomentRepository {
  String get accountId;
  Stream<String> watchAccount();
  DateTime now();
  bool get streakAvailable;
  StreakClaimResult? get pendingReceipt;
  void consumeReceipt();
  Future<StreakClaimResult?> claimStreak();

  /// Syncs the chest and quests. True only when the server replied and today's chest is known. A failed call returns
  /// false while today's saved chest still shows, and throws without one.
  Future<bool> refresh();
  DailyChestStatus? get chest;
  bool get freeSpinAvailable;
  int get balance;
  Stream<int> watchBalance();
  Future<void> refreshBalance();
  Future<DailyChestResult> openChest({required int maxCost});
  Future<SpinWheelResult> takeFreeSpin();

  /// The streak was claimed for a local day that UTC has not reached, so today's UTC chest is still to come.
  bool get streakAheadOfChest;

  /// Reviewed walls added since the user last left Prism. 0 in the first session.
  Future<int> newWallsSinceLastVisit();

  /// Whether the sheet may open on its own now: once a day, and once more on a later visit when the user closed it with
  /// only the streak done.
  bool get canAutoShow;
  Future<void> markShown(String accountId, DateTime day);
  Future<void> markUnfinished(String accountId, DateTime day);
}
