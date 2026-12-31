import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/daily_flow/data/coins_daily_moment_repository.dart';
import 'package:Prism/notifications/notification_pref_keys.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../quests/fake_quests_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final backend = CoinsTestBackend();
  final service = CoinsService.instance;
  late List<(String, Map<String, dynamic>)> calls;

  setUp(() async {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    await backend.install();
    calls = <(String, Map<String, dynamic>)>[];
    backend.onCall = (name, params) async {
      calls.add((name, params));
      if (name == 'claimDailyStreak') return CoinsTestBackend.claimPayload;
      return <String, Object?>{'success': false, 'reason': 'test_refusal'};
    };
  });
  tearDown(() async {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await service.refreshStreakStatus();
    await getIt.reset();
  });

  test('forwards claim preferences and purchase limits to production callables', () async {
    await getIt<SettingsLocalDataSource>().set(NotificationPrefKeys.streakReminders, false);
    final repository = CoinsDailyMomentRepository(coins: service);
    await repository.claimStreak();
    await repository.openChest(maxCost: 20);
    await repository.takeFreeSpin();
    final claim = calls.firstWhere((call) => call.$1 == 'claimDailyStreak').$2;
    expect(claim, <String, dynamic>{
      'timezoneOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      'reminderEnabled': false,
    });
    final chest = calls.firstWhere((call) => call.$1 == 'openDailyChest').$2;
    expect(chest['maxCost'], 20);
    expect(chest['sourceTag'], 'coins.daily_chest');
    final spin = calls.firstWhere((call) => call.$1 == 'spinWheel').$2;
    expect(spin['maxCost'], 0);
    expect(spin['sourceTag'], 'coins.spin_wheel');
  });
  test("a failed refresh is an error only while today's chest is unknown", () async {
    addTearDown(() => service.questsNotifier.value = null);
    final repository = CoinsDailyMomentRepository(coins: service);
    await repository.claimStreak();
    service.questsNotifier.value = questState(dayKey: '2020-01-01');
    await expectLater(repository.refresh(), throwsStateError);
    service.questsNotifier.value = questState();
    expect(await repository.refresh(), isFalse, reason: 'the call failed and the saved chest shows');
    expect(repository.chest?.opened, isFalse);
  });

  test("a reply without today's chest is not a finished refresh", () async {
    addTearDown(() => service.questsNotifier.value = null);
    final today = DateTime.now();
    String day = economyDayKey(today.subtract(const Duration(days: 1)));
    backend.onCall = (name, params) async => <String, Object?>{
      'success': true,
      'quests': <String, Object?>{
        'dayKey': day,
        'items': <Object?>[
          <String, Object?>{'id': 'set_wall', 'event': 'set_wallpaper', 'target': 1, 'progress': 0, 'claimed': false},
        ],
      },
    };
    final repository = CoinsDailyMomentRepository(coins: service);
    expect(await repository.refresh(), isFalse, reason: 'the phone reached the new UTC day before the server');
    expect(repository.chest, isNull);

    day = economyDayKey(today);
    expect(await repository.refresh(), isTrue);
    expect(repository.chest?.opened, isFalse);
  });

  test('a failed balance read stays quiet for a caller that ignores the error', () async {
    getIt.registerSingleton<FirestoreClient>(_OfflineFirestore());
    final repository = CoinsDailyMomentRepository(coins: service);
    await expectLater(repository.refreshBalance(), throwsStateError);
    await repository.refreshBalance().catchError((Object _) {});
  });

  test('publishes settled server balances and removes its listener on cancellation', () async {
    final repository = CoinsDailyMomentRepository(coins: service);
    final balances = <int>[];
    final subscription = repository.watchBalance().listen(balances.add);
    service.applyServerBalance(123, ownerId: app_state.prismUser.id);
    await Future<void>.delayed(Duration.zero);
    expect(balances, [123]);
    await subscription.cancel();
    service.applyServerBalance(135, ownerId: app_state.prismUser.id);
    await Future<void>.delayed(Duration.zero);
    expect(balances, [123]);
  });

  test('opens once a day, and once more on a later visit while the chest left after the streak still waits', () async {
    addTearDown(() => service.questsNotifier.value = null);
    int session = 7;
    final repository = CoinsDailyMomentRepository(coins: service, store: InMemoryLocalStore(), session: () => session);
    final String id = repository.accountId;
    service.questsNotifier.value = questState();
    expect(repository.canAutoShow, isTrue);
    await repository.markShown(id, repository.now());
    expect(repository.canAutoShow, isFalse);

    await repository.markUnfinished(id, repository.now());
    expect(repository.canAutoShow, isFalse, reason: 'the same visit');
    session++;
    expect(repository.canAutoShow, isTrue);
    service.questsNotifier.value = questState(chestOpened: true);
    expect(repository.canAutoShow, isFalse, reason: 'nothing is left');

    service.questsNotifier.value = questState();
    await repository.markShown(id, repository.now());
    session++;
    expect(repository.canAutoShow, isFalse, reason: 'it already opened again');
  });

  test('later visit still auto-opens when today quests are not loaded or still on yesterday', () async {
    addTearDown(() => service.questsNotifier.value = null);
    int session = 1;
    final repository = CoinsDailyMomentRepository(coins: service, store: InMemoryLocalStore(), session: () => session);
    final String id = repository.accountId;
    await repository.markShown(id, repository.now());
    await repository.markUnfinished(id, repository.now());
    session++;

    service.questsNotifier.value = null;
    expect(repository.canAutoShow, isTrue, reason: 'quests not fetched yet on cold start');

    service.questsNotifier.value = questState(dayKey: '2020-01-01', chestOpened: true);
    expect(repository.canAutoShow, isTrue, reason: 'yesterday opened chest does not block today');

    service.questsNotifier.value = questState(chestOpened: true);
    expect(repository.canAutoShow, isFalse, reason: 'today chest already opened');
  });
}

class _OfflineFirestore extends CoinsTestFirestore {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async => throw StateError('offline');
}
