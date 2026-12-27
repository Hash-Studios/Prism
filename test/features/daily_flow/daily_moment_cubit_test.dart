import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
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
    expect(repository.calls, <String>['refresh']);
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
    expect(repository.calls, <String>['refresh']);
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

  group('streak chest prefetch', () {
    StreakClaimResult brokenClaim(int previous) => StreakClaimResult.fromPayload(<String, dynamic>{
      'claimed': true,
      'totalReward': 3,
      'streakCount': 1,
      'previousStreakCount': previous,
      'streakBroken': true,
    });

    test('a pending receipt starts one refresh and Continue makes no second one', () async {
      final repository = FakeDailyMomentRepository()..pendingRefresh = Completer<void>();
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      expect(cubit.state.step, DailyMomentStep.streak);
      expect(cubit.state.error, isFalse);
      expect(repository.calls, <String>['refresh']);

      repository.pendingRefresh!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.dayChanged, isFalse);

      await cubit.primary();
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(cubit.state.chestCost, 20);
      expect(repository.calls, <String>['refresh']);
    });

    test('an in-sheet claim refreshes only after the claim ends and balance never goes down', () async {
      final claimGate = Completer<StreakClaimResult?>();
      final repository = _ClaimGateRepository(claimGate)
        ..pendingReceipt = null
        ..balance = 100;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      final Future<void> starting = cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, <String>['streak']);
      expect(cubit.state.busy, isTrue);

      final receipt = StreakClaimResult.fromPayload(<String, dynamic>{
        'claimed': true,
        'totalReward': 7,
        'streakCount': 3,
      });
      repository.balance = 107;
      claimGate.complete(receipt);
      await starting;

      expect(cubit.state.step, DailyMomentStep.streak);
      expect(cubit.state.receipt?.totalReward, 7);
      expect(cubit.state.balance, 107);
      expect(repository.calls, <String>['streak', 'refresh']);

      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.balance, 107);
      await cubit.primary();
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(cubit.state.balance, 107);
      expect(repository.calls, <String>['streak', 'refresh']);
    });

    test('Continue during an in-flight prefetch waits for that single call', () async {
      final gate = Completer<void>();
      final repository = FakeDailyMomentRepository()..pendingRefresh = gate;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      expect(repository.calls, <String>['refresh']);

      final Future<void> continuing = cubit.primary();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(cubit.state.busy, isTrue);
      expect(repository.calls, <String>['refresh']);

      gate.complete();
      await continuing;
      expect(cubit.state.busy, isFalse);
      expect(cubit.state.chestCost, 20);
      expect(repository.calls, <String>['refresh']);
    });

    test('a failed prefetch shows no error on the streak step and Continue retries', () async {
      final repository = _FailFirstRefreshRepository();
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.step, DailyMomentStep.streak);
      expect(cubit.state.error, isFalse);
      expect(cubit.state.hasReceipt, isTrue);
      expect(repository.calls, <String>['refresh']);

      await cubit.primary();
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(cubit.state.error, isFalse);
      expect(cubit.state.chestCost, 20);
      expect(repository.calls, <String>['refresh', 'refresh']);
    });

    test('a failed prefetch with a saved chest loads again on Continue', () async {
      final repository = FakeDailyMomentRepository()..online = false;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);
      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, <String>['refresh']);

      repository
        ..online = true
        ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 20);
      await cubit.primary();
      expect(repository.calls, <String>['refresh', 'refresh']);
      expect(cubit.state.chestCost, 0);
    });

    test('Continue still offline shows the saved chest', () async {
      final repository = FakeDailyMomentRepository()..online = false;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.primary();
      expect(repository.calls, <String>['refresh', 'refresh']);
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(cubit.state.error, isFalse);
      expect(cubit.state.chestCost, 20);
    });

    test('a UTC day change after or during prefetch forces a new refresh', () async {
      final repository = FakeDailyMomentRepository()..clock = DateTime.utc(2026, 10, 29, 23, 59);
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, <String>['refresh']);

      repository
        ..clock = DateTime.utc(2026, 10, 30)
        ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 30);
      await cubit.primary();
      expect(repository.calls, <String>['refresh', 'refresh']);
      expect(cubit.state.chestCost, 0);

      final gate = Completer<void>();
      final repo2 = FakeDailyMomentRepository()
        ..clock = DateTime.utc(2026, 10, 29, 23, 59)
        ..pendingRefresh = gate;
      final cubit2 = DailyMomentCubit(repo2);
      addTearDown(cubit2.close);

      await cubit2.start();
      expect(repo2.calls, <String>['refresh']);
      repo2
        ..clock = DateTime.utc(2026, 10, 30)
        ..chest = const DailyChestStatus(opened: false, questsLeft: 0, price: 30);
      final Future<void> continuing = cubit2.primary();
      await Future<void>.delayed(Duration.zero);
      expect(repo2.calls, <String>['refresh']);
      gate.complete();
      await continuing;
      expect(repo2.calls, <String>['refresh', 'refresh']);
      expect(cubit2.state.chestCost, 0);
    });

    test('closing or switching account during prefetch drops the result', () async {
      final closeGate = Completer<void>();
      final closeRepo = FakeDailyMomentRepository()..pendingRefresh = closeGate;
      final closeCubit = DailyMomentCubit(closeRepo);
      addTearDown(closeCubit.close);

      await closeCubit.start();
      expect(closeRepo.calls, <String>['refresh']);
      closeCubit.stop();
      closeGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(closeCubit.dayChanged, isTrue);

      final switchGate = Completer<void>();
      final switchRepo = FakeDailyMomentRepository()..pendingRefresh = switchGate;
      final switchCubit = DailyMomentCubit(switchRepo);
      addTearDown(switchCubit.close);

      await switchCubit.start();
      expect(switchRepo.calls, <String>['refresh']);
      switchRepo.accountId = 'other';
      await Future<void>.delayed(Duration.zero);
      switchGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(switchCubit.dayChanged, isTrue);
      expect(switchCubit.state.unavailable, isTrue);
      expect(switchCubit.state.hasReceipt, isFalse);

      final disposedGate = Completer<void>();
      final disposedRepo = FakeDailyMomentRepository()..pendingRefresh = disposedGate;
      final disposedCubit = DailyMomentCubit(disposedRepo);
      await disposedCubit.start();
      await disposedCubit.close();
      disposedGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(disposedCubit.dayChanged, isTrue);
    });

    for (final bool closed in <bool>[false, true]) {
      test('an older reply does not keep coins off the balance, sheet closed: $closed', () async {
        final gate = Completer<void>();
        final repository = FakeDailyMomentRepository()..pendingRefresh = gate;
        final cubit = DailyMomentCubit(repository);
        addTearDown(cubit.close);
        await cubit.start();
        if (closed) {
          cubit.stop();
          await cubit.close();
        }

        // A badge pays 25 while the call runs, then the older reply puts 100 back.
        repository
          ..serverBalance = 125
          ..balance = 125
          ..balance = 100;
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        await Future<void>.delayed(Duration.zero);

        expect(repository.balance, 125);
        if (!closed) expect(cubit.state.balance, 125);
      });
    }

    test('an account switch during prefetch does not read the balance of the next account', () async {
      final gate = Completer<void>();
      final repository = FakeDailyMomentRepository()
        ..pendingRefresh = gate
        ..serverBalance = 999;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);
      await cubit.start();
      repository
        ..accountId = 'other'
        ..balance = 5;
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(repository.balance, 5);
    });

    test('a prefetch with a still balance does not read the balance again', () async {
      final repository = FakeDailyMomentRepository()..serverBalance = 999;
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);
      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.dayChanged, isFalse);
      expect(repository.balance, 100);
    });

    test('a rescue offer skips prefetch and loads on Continue', () async {
      final repository = FakeDailyMomentRepository()..pendingReceipt = brokenClaim(7);
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.step, DailyMomentStep.streak);
      expect(repository.calls, isEmpty);

      await cubit.primary();
      expect(cubit.state.step, DailyMomentStep.chest);
      expect(repository.calls, <String>['refresh']);
    });

    test('a short broken streak without a rescue offer still prefetches', () async {
      final repository = FakeDailyMomentRepository()..pendingReceipt = brokenClaim(6);
      final cubit = DailyMomentCubit(repository);
      addTearDown(cubit.close);

      await cubit.start();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, <String>['refresh']);
    });
  });
}

class _ClaimGateRepository extends FakeDailyMomentRepository {
  _ClaimGateRepository(this._claimGate);
  final Completer<StreakClaimResult?> _claimGate;

  @override
  Future<StreakClaimResult?> claimStreak() {
    calls.add('streak');
    return _claimGate.future;
  }
}

class _FailFirstRefreshRepository extends FakeDailyMomentRepository {
  int _attempts = 0;

  @override
  Future<bool> refresh() async {
    calls.add('refresh');
    _attempts++;
    if (_attempts == 1) throw StateError('offline');
    return true;
  }
}
