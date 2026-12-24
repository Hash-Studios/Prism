import 'dart:async';

import 'package:Prism/core/coins/daily_chest.dart';
import 'package:Prism/features/daily_flow/biz/daily_moment_cubit.dart';
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_daily_moment_repository.dart';

void main() {
  test('shows actual streak receipt before chest and only a free spin', () async {
    final repository = FakeDailyMomentRepository();
    final cubit = DailyMomentCubit(repository);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.step, DailyMomentStep.streak);
    expect(cubit.state.receipt?.totalReward, 7);
    expect(repository.pendingReceipt, isNull);
    expect(repository.calls, isEmpty);
    await cubit.primary();
    expect(cubit.state.step, DailyMomentStep.chest);
    expect(cubit.state.chestCost, 20);
    await cubit.primary();
    expect(cubit.state.coins, 12);
    await cubit.primary();
    expect(cubit.state.step, DailyMomentStep.spin);
    await cubit.primary();
    expect(cubit.state.coins, 10);
    await cubit.primary();
    expect(cubit.state.done, isTrue);
    expect(repository.calls, <String>['refresh', 'chest:20', 'spin:0']);
  });

  test('late ad settlement updates balance without changing the displayed receipt', () async {
    final repository = FakeDailyMomentRepository();
    final cubit = DailyMomentCubit(repository);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.balance, 100);
    repository.balance = 110;
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.balance, 110);
    expect(cubit.state.receipt?.totalReward, 7);
    expect(cubit.state.step, DailyMomentStep.streak);
    repository.accountId = 'other';
    repository.balance = 900;
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.balance, 0);
    expect(cubit.state.unavailable, isTrue);
  });

  test('fast taps issue one mutation and closing stops progression', () async {
    final repository = FakeDailyMomentRepository()..pendingChest = Completer<DailyChestResult>();
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    final first = cubit.primary();
    await cubit.primary();
    expect(repository.calls.where((call) => call.startsWith('chest:')), hasLength(1));
    cubit.stop();
    repository.pendingChest!.complete(const ChestFailed('offline'));
    await first;
    await cubit.primary();
    expect(repository.calls, <String>['refresh', 'chest:20']);
  });

  test('explicit unavailable spin stays on spin and never opens chest', () async {
    final repository = FakeDailyMomentRepository()..freeSpinAvailable = false;
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.spin);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.step, DailyMomentStep.spin);
    expect(cubit.state.unavailable, isTrue);
    await cubit.primary();
    expect(repository.calls, <String>['refresh']);
  });

  test('normal flow ends after chest without a free Pro spin', () async {
    final repository = FakeDailyMomentRepository()..freeSpinAvailable = false;
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    await cubit.primary();
    await cubit.primary();
    expect(cubit.state.done, isTrue);
    expect(repository.calls, isNot(contains('spin:0')));
  });

  test('account changes discard a late result', () async {
    final repository = FakeDailyMomentRepository()..pendingChest = Completer<DailyChestResult>();
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    final request = cubit.primary();
    repository.accountId = 'other';
    repository.pendingChest!.complete(
      const ChestWon(win: ChestWin(slot: 0, coins: 12), cost: 20, doubled: false, slots: defaultChest),
    );
    await request;
    expect(cubit.state.coins, isNull);
  });
  test('account changes clear a displayed receipt and never resume for the previous account', () async {
    final repository = FakeDailyMomentRepository();
    final cubit = DailyMomentCubit(repository);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.hasReceipt, isTrue);
    repository.accountId = 'other';
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.hasReceipt, isFalse);
    expect(cubit.state.unavailable, isTrue);
    repository.accountId = 'account';
    await cubit.primary();
    expect(repository.calls, isEmpty);
  });

  test('a manual moment with no pending receipt checks the daily streak first', () async {
    final repository = FakeDailyMomentRepository()..pendingReceipt = null;
    final cubit = DailyMomentCubit(repository);
    addTearDown(cubit.close);
    await cubit.start();
    expect(repository.calls, <String>['streak', 'refresh']);
    expect(cubit.state.step, DailyMomentStep.chest);
  });

  test('UTC rollover refreshes the visible price before any chest charge', () async {
    final repository = FakeDailyMomentRepository()..clock = DateTime.utc(2026, 10, 29, 23, 59);
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    repository.clock = DateTime.utc(2026, 10, 30);
    repository.chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 30);
    await cubit.primary();
    expect(repository.calls, <String>['refresh', 'refresh']);
    expect(cubit.state.chestCost, 0);
    await cubit.primary();
    expect(repository.calls.last, 'chest:0');
  });

  test('UTC rollover refreshes a chest the balance could not pay for', () async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 10, 29, 23, 59)
      ..balance = 4;
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.needsCoins, isTrue);
    repository
      ..clock = DateTime.utc(2026, 10, 30)
      ..chest = const DailyChestStatus(opened: false, questsLeft: 3, price: 20);
    await cubit.primary();
    expect(repository.calls, <String>['refresh', 'refresh']);
    expect(cubit.state.questsLeft, 3);
  });

  test('a refresh that crosses the UTC reset loads the new chest before showing it', () async {
    final repository = FakeDailyMomentRepository()
      ..clock = DateTime.utc(2026, 10, 29, 23, 59)
      ..pendingRefresh = Completer<void>();
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    final Future<void> start = cubit.start();
    repository.clock = DateTime.utc(2026, 10, 30);
    repository.pendingRefresh!.complete();
    await start;
    expect(repository.calls, <String>['refresh', 'refresh']);
    expect(cubit.dayChanged, isFalse);
  });

  test('a chest refused for too few coins offers coins, not an error, and opens once they arrive', () async {
    final repository = FakeDailyMomentRepository()
      ..serverBalance = 4
      ..pendingChest = (Completer<DailyChestResult>()..complete(const ChestRefused(ChestRefusal.insufficientBalance)));
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.needsCoins, isFalse);
    await cubit.primary();
    expect(cubit.state.error, isFalse);
    expect(cubit.state.needsCoins, isTrue);
    expect(cubit.state.balance, 4);
    expect(cubit.state.chestCost, 20);
    expect(cubit.state.questsLeft, 2);
    await cubit.primary();
    expect(repository.calls, <String>['refresh', 'chest:20']);
    repository
      ..pendingChest = null
      ..balance = 25;
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.needsCoins, isFalse);
    await cubit.primary();
    expect(cubit.state.coins, 12);
  });

  test('a refusal that the refreshed balance does not explain stays an error', () async {
    final repository = FakeDailyMomentRepository()
      ..pendingChest = (Completer<DailyChestResult>()..complete(const ChestRefused(ChestRefusal.insufficientBalance)));
    final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
    addTearDown(cubit.close);
    await cubit.start();
    await cubit.primary();
    expect(cubit.state.error, isTrue);
  });

  test(
    'insufficient balance refusal picks up updated questsLeft and ignores late refresh after account switch',
    () async {
      final repository = FakeDailyMomentRepository()
        ..serverBalance = 4
        ..pendingChest = (Completer<DailyChestResult>()
          ..complete(const ChestRefused(ChestRefusal.insufficientBalance)));
      final cubit = DailyMomentCubit(repository, requestedStep: DailyMomentStep.chest);
      addTearDown(cubit.close);
      await cubit.start();
      repository.chest = const DailyChestStatus(opened: false, questsLeft: 1, price: 20);
      await cubit.primary();
      expect(cubit.state.needsCoins, isTrue);
      expect(cubit.state.questsLeft, 1);

      final Completer<void> refresh = Completer<void>();
      final repo2 = FakeDailyMomentRepository()
        ..serverBalance = 4
        ..pendingBalanceRefresh = refresh
        ..pendingChest = (Completer<DailyChestResult>()
          ..complete(const ChestRefused(ChestRefusal.insufficientBalance)));
      final cubit2 = DailyMomentCubit(repo2, requestedStep: DailyMomentStep.chest);
      addTearDown(cubit2.close);
      await cubit2.start();
      final Future<void> run = cubit2.primary();
      await Future<void>.delayed(Duration.zero);
      repo2.accountId = 'other';
      await Future<void>.delayed(Duration.zero);
      refresh.complete();
      await run;
      expect(cubit2.state.unavailable, isTrue);
      expect(cubit2.state.needsCoins, isFalse);
    },
  );
}
