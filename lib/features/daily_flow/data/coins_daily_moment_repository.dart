import 'dart:async';

import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/coins/spin_wheel.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_runtime.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:flutter/foundation.dart';

class CoinsDailyMomentRepository implements DailyMomentRepository {
  CoinsDailyMomentRepository({CoinsService? coins, LocalStore? store, int Function()? session})
    : _coins = coins ?? CoinsService.instance,
      _session = session ?? (() => AnalyticsSessionManager.instance.sessionNumber),
      _storeOverride = store;
  final int Function() _session;
  final LocalStore? _storeOverride;
  LocalStore get _store => _storeOverride ?? PersistenceRuntime.store;
  static final Map<String, String> _saved = <String, String>{};
  final CoinsService _coins;

  @override
  String get accountId => app_state.prismUser.loggedIn ? app_state.prismUser.id : '';
  @override
  Stream<String> watchAccount() => getIt.isRegistered<SessionRepository>()
      ? getIt<SessionRepository>().watchCurrentUser().map((user) => user.loggedIn ? user.id : '')
      : Stream<String>.value(accountId);
  @override
  DateTime now() => DateTime.now();
  @override
  bool get streakAvailable {
    final status = _coins.streakNotifier.value;
    final day = now().toUtc().add(Duration(minutes: status.timezoneOffsetMinutes)).toIso8601String().substring(0, 10);
    return status.lastClaimDate != day;
  }

  @override
  StreakClaimResult? get pendingReceipt => _coins.pendingClaimForCurrentUser;
  @override
  void consumeReceipt() => _coins.consumeLastClaim();
  @override
  Future<StreakClaimResult?> claimStreak() async {
    final result = await _coins.claimDailyLoginAndStreakIfEligible();
    if (!result.success) throw StateError(result.reason);
    return _coins.pendingClaimForCurrentUser;
  }

  @override
  Future<bool> refresh() async {
    final bool ok = await _coins.refreshQuests();
    _coins.refreshSpinWheelStatus();
    // Without today's quests the chest looks used up, so a failed call must not pass for a finished day.
    if (!ok && chest == null) throw StateError('Daily quests could not be loaded.');
    // A dropped older reply, or one for the day before a UTC reset, also succeeds but brings no chest for today.
    return ok && chest != null;
  }

  @override
  DailyChestStatus? get chest => DailyChestStatus.fromQuests(
    _coins.questsNotifier.value,
    today: economyDayKey(now()),
    price: CoinPolicy.dailyChestPrice,
  );
  @override
  bool get freeSpinAvailable {
    _coins.refreshSpinWheelStatus();
    return _coins.spinWheelNotifier.value.freeSpinAvailable;
  }

  @override
  int get balance => _coins.balanceNotifier.value;
  @override
  Stream<int> watchBalance() {
    late final StreamController<int> controller;
    void changed() => controller.add(balance);
    controller = StreamController<int>(
      onListen: () => _coins.balanceNotifier.addListener(changed),
      onCancel: () => _coins.balanceNotifier.removeListener(changed),
    );
    return controller.stream;
  }

  @override
  Future<void> refreshBalance() async {
    // Returned as it is, the Future<int> makes a void catchError handler throw.
    await _coins.refreshBalance();
  }

  @override
  bool get streakAheadOfChest => _coins.streakNotifier.value.lastClaimDate.compareTo(economyDayKey(now())) > 0;

  @override
  Future<int> newWallsSinceLastVisit() async {
    final DateTime? since = AnalyticsSessionManager.instance.previousSessionAt;
    if (since == null) return 0;
    return firestoreClient.count(
      FirestoreQuerySpec(
        collection: FirebaseCollections.walls,
        sourceTag: 'daily_moment.new_walls',
        filters: <FirestoreFilter>[
          const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
          FirestoreFilter(field: 'createdAt', op: FirestoreFilterOp.isGreaterThan, value: since),
        ],
        orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
      ),
    );
  }

  @override
  Future<DailyChestResult> openChest({required int maxCost}) => _coins.openDailyChest(maxCost: maxCost);
  @override
  Future<SpinWheelResult> takeFreeSpin() => _coins.spinWheel(maxCost: 0);

  String _day(DateTime date) => '${date.year}-${date.month}-${date.day}';
  String _shownKey(String id) => 'dailyMoment.shown.$id';
  String _unfinishedKey(String id) => 'dailyMoment.unfinished.$id';
  String _visit(DateTime day) => '${_day(day)}|${_session()}';
  Object? _read(String key) => _saved[key] ?? _store.get(key);

  @override
  bool get canAutoShow {
    final String id = accountId;
    if (id.isEmpty) return false;
    final DateTime today = now();
    if (_read(_shownKey(id)) != _day(today)) return true;
    final String unfinished = _read(_unfinishedKey(id))?.toString() ?? '';
    return unfinished.startsWith('${_day(today)}|') &&
        unfinished != _visit(today) &&
        (chest?.opened != true || freeSpinAvailable);
  }

  @override
  Future<void> markShown(String accountId, DateTime day) =>
      Future.wait<void>(<Future<void>>[_write(_unfinishedKey(accountId), ''), _write(_shownKey(accountId), _day(day))]);

  @override
  Future<void> markUnfinished(String accountId, DateTime day) => _write(_unfinishedKey(accountId), _visit(day));

  Future<void> _write(String key, String value) async {
    _saved[key] = value;
    try {
      await _store.set(key, value);
    } catch (_) {
      debugPrint('Daily moment marker could not be saved.');
    }
  }
}
