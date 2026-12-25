import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/core/coins/spin_wheel.dart';
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:Prism/features/streak/data/streak_rescue_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'daily_moment_cubit.freezed.dart';

@freezed
abstract class DailyMomentState with _$DailyMomentState {
  const factory DailyMomentState({
    DailyMomentStep? step,
    @Default(false) bool busy,
    @Default(false) bool done,
    @Default(false) bool unavailable,
    @Default(false) bool error,
    StreakClaimResult? receipt,
    int? coins,
    String? itemId,
    @Default(0) int chestCost,
    @Default(0) int questsLeft,
    @Default(0) int balance,
  }) = _DailyMomentState;
  const DailyMomentState._();
  bool get hasReceipt => receipt != null || coins != null || itemId != null;

  /// The chest costs more than the balance, so the step offers coins instead of a tap the server refuses.
  bool get needsCoins =>
      step == DailyMomentStep.chest && !busy && !error && !unavailable && !hasReceipt && balance < chestCost;
}

class DailyMomentCubit extends Cubit<DailyMomentState> {
  DailyMomentCubit(this.repository, {this.requestedStep, this.receipt, this.onStepDone})
    : _owner = repository.accountId,
      super(const DailyMomentState(busy: true)) {
    _balanceSubscription = repository.watchBalance().listen((balance) {
      if (_active) emit(state.copyWith(balance: balance));
    });
    _accountSubscription = repository.watchAccount().listen((account) {
      if (account == _owner || isClosed || _closedByUser) return;
      _closedByUser = true;
      _prefetch = null;
      emit(const DailyMomentState(unavailable: true));
    });
  }
  final DailyMomentRepository repository;
  final DailyMomentStep? requestedStep;
  final StreakClaimResult? receipt;
  final void Function(DailyMomentStep step)? onStepDone;
  final String _owner;
  bool _closedByUser = false;
  late final StreamSubscription<String> _accountSubscription;
  late final StreamSubscription<int> _balanceSubscription;

  bool get _active => !isClosed && !_closedByUser && repository.accountId == _owner && _owner.isNotEmpty;

  Future<void> start() async {
    if (!_active) return;
    final StreakClaimResult? pending = receipt ?? repository.pendingReceipt;
    if (requestedStep == null && pending != null) {
      repository.consumeReceipt();
      if (!_active) return;
      emit(DailyMomentState(step: DailyMomentStep.streak, receipt: pending, balance: repository.balance));
      onStepDone?.call(DailyMomentStep.streak);
      _startPrefetch(pending);
      return;
    }
    await _load(requestedStep ?? DailyMomentStep.streak);
  }

  String? _loadedUtcDay;
  Future<bool>? _prefetch;

  void _startPrefetch(StreakClaimResult claim) {
    if (!_active || _prefetch != null || StreakRescueOffer.fromClaim(claim) != null) return;
    final String today = _utcDay;
    late final Future<bool> flight;
    // The reply carries a balance but no order. Startup can pay a badge or a referral during this call, so an older
    // reply could take those coins off the screen. A sync pays nothing itself: if the balance moved, read it again.
    bool balanceMoved = false;
    final StreamSubscription<int> balances = repository.watchBalance().listen((_) => balanceMoved = true);
    flight = () async {
      try {
        final bool synced = await repository.refresh();
        if (!_active || _prefetch != flight) return false;
        if (synced && _utcDay == today) {
          _loadedUtcDay = today;
          return true;
        }
        return false;
      } catch (_) {
        return false;
      } finally {
        if (_prefetch == flight) _prefetch = null;
        unawaited(balances.cancel());
        if (balanceMoved && repository.accountId == _owner) {
          unawaited(repository.refreshBalance().catchError((Object _) {}));
        }
      }
    }();
    if (_active) _prefetch = flight;
  }

  /// A new UTC day brings a new chest, so the price and quests on screen are old.
  bool get dayChanged => _loadedUtcDay != _utcDay;
  String get _utcDay => repository.now().toUtc().toIso8601String().substring(0, 10);

  Future<void> _load(DailyMomentStep step, {bool forceRefresh = false}) async {
    if (!_active) return;
    emit(DailyMomentState(step: step, busy: true, balance: repository.balance));
    try {
      if (step == DailyMomentStep.streak) {
        final result = await repository.claimStreak();
        if (!_active) return;
        if (result != null) {
          repository.consumeReceipt();
          emit(DailyMomentState(step: step, receipt: result, balance: repository.balance));
          onStepDone?.call(step);
          _startPrefetch(result);
        } else if (requestedStep == null) {
          await _load(DailyMomentStep.chest);
        } else {
          emit(DailyMomentState(step: step, unavailable: true, balance: repository.balance));
        }
        return;
      }
      // Reuse the refresh already fetched on this UTC day when advancing/skipping from chest -> spin so we never
      // fire a duplicate sequential progressQuest(null) Cloud Function call.
      // A refresh that crosses the reset loads again, because its reply can still hold the old day.
      final Future<bool>? prefetch = _prefetch;
      if (prefetch != null) {
        await prefetch;
        if (!_active) return;
      }
      bool refresh = forceRefresh || dayChanged;
      while (refresh) {
        final String today = _utcDay;
        await repository.refresh();
        if (!_active) return;
        _loadedUtcDay = today;
        refresh = dayChanged;
      }
      final DailyChestStatus? chest = repository.chest;
      final bool unavailable = switch (step) {
        DailyMomentStep.streak => true,
        DailyMomentStep.chest => chest == null || chest.opened,
        DailyMomentStep.spin => !repository.freeSpinAvailable,
      };
      if (unavailable && requestedStep != step) {
        if (step == DailyMomentStep.chest) {
          await _load(DailyMomentStep.spin);
        } else {
          emit(DailyMomentState(done: true, balance: repository.balance));
        }
        return;
      }
      emit(
        DailyMomentState(
          step: step,
          unavailable: unavailable,
          chestCost: chest?.nextCost ?? 0,
          questsLeft: chest?.questsLeft ?? 0,
          balance: repository.balance,
        ),
      );
    } catch (_) {
      if (_active) emit(DailyMomentState(step: step, error: true, balance: repository.balance));
    }
  }

  Future<void> primary() async {
    if (!_active || state.busy || state.done || state.unavailable) return;
    final DailyMomentStep? step = state.step;
    if (step == null) return;
    if (state.hasReceipt) {
      if (step == DailyMomentStep.spin) {
        emit(DailyMomentState(done: true, balance: repository.balance));
      } else {
        await _load(step == DailyMomentStep.streak ? DailyMomentStep.chest : DailyMomentStep.spin);
      }
      return;
    }
    if (state.error) {
      await _load(step, forceRefresh: true);
      return;
    }
    if (dayChanged) {
      await _load(step);
      return;
    }
    if (state.needsCoins) return;
    final int maxCost = state.chestCost;
    final int questsLeft = state.questsLeft;
    emit(
      DailyMomentState(step: step, busy: true, chestCost: maxCost, questsLeft: questsLeft, balance: repository.balance),
    );
    try {
      int? coins;
      String? itemId;
      if (step == DailyMomentStep.chest) {
        final DailyChestResult result = await repository.openChest(maxCost: maxCost);
        if (!_active) return;
        if (result is ChestWon) {
          coins = result.win.coins;
          itemId = result.win.itemId;
        } else if (result is ChestRefused) {
          final int price = result.price ?? maxCost;
          final bool refusedShort = result.refusal == ChestRefusal.insufficientBalance;
          // The server saw a lower balance than this screen, so read it again before showing it.
          if (refusedShort) await repository.refreshBalance();
          if (!_active) return;
          final bool opened = result.refusal == ChestRefusal.alreadyOpened;
          emit(
            DailyMomentState(
              step: step,
              unavailable: opened,
              error: !opened && !(refusedShort && repository.balance < price),
              chestCost: price,
              questsLeft: repository.chest?.questsLeft ?? questsLeft,
              balance: repository.balance,
            ),
          );
          return;
        }
      } else if (step == DailyMomentStep.spin) {
        final SpinWheelResult result = await repository.takeFreeSpin();
        if (!_active) return;
        if (result is SpinWon) {
          coins = result.win.coins;
          itemId = result.win.itemId;
        } else if (result is SpinRefused) {
          emit(DailyMomentState(step: step, unavailable: true, balance: repository.balance));
          return;
        }
      }
      if (!_active) return;
      emit(
        DailyMomentState(
          step: step,
          error: coins == null && itemId == null,
          coins: coins,
          itemId: itemId,
          chestCost: maxCost,
          balance: repository.balance,
        ),
      );
      if (coins != null || itemId != null) onStepDone?.call(step);
    } catch (_) {
      if (_active) emit(DailyMomentState(step: step, error: true, chestCost: maxCost, balance: repository.balance));
    }
  }

  void stop() {
    _closedByUser = true;
    _prefetch = null;
  }

  @override
  Future<void> close() async {
    _prefetch = null;
    await _accountSubscription.cancel();
    await _balanceSubscription.cancel();
    await super.close();
  }
}
