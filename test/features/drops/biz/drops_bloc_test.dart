import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/drops/biz/bloc/drops_bloc.j.dart';
import 'package:Prism/features/drops/data/repositories/drops_repository_impl.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/wait_until.dart';
import '../drop_fixtures.dart';

class _MockRepository extends Mock implements DropsRepository {}

class _MockDiskDropsRepository extends Mock implements DropsRepositoryImpl {}

class _OfflineDropsClient extends FakeFirestoreClient {
  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, Object?>, String) map,
  ) => Stream.error(FirestoreError(code: 'unavailable', message: 'offline'));
}

class _FailingUnlockStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async {
    if (key.contains('pendingEconomyRequest.unlockDrop.')) throw StateError('disk full');
    await super.set(key, value);
  }
}

Map<String, Object?> _reply({
  required bool success,
  String reason = 'ok',
  List<String> unlocked = const <String>[],
  int delta = -30,
  bool insufficient = false,
}) => <String, Object?>{
  'success': success,
  'changed': success,
  'previousBalance': 100,
  'currentBalance': 100 + delta,
  'delta': success ? delta : 0,
  'reason': reason,
  if (insufficient) 'insufficientBalance': true,
  'unlocked': [
    for (final String id in unlocked) <String, String>{'id': id, 'url': 'https://full.test/$id.jpg'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final CoinsTestBackend backend = CoinsTestBackend();
  late _MockRepository repository;
  late FakeAppAnalytics analytics;
  late DropsBloc bloc;
  late List<(String, Map<String, dynamic>)> calls;

  setUpAll(() => registerFallbackValue(DateTime.utc(2026)));

  setUp(() async {
    await backend.install();
    calls = <(String, Map<String, dynamic>)>[];
    CoinsService.instance.balanceNotifier.value = 100;
    CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{};
    repository = _MockRepository();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    bloc = DropsBloc(repository);
  });

  tearDown(() async {
    await bloc.close();
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  void stubLoad({DropEntity? live, List<DropEntity> past = const <DropEntity>[]}) {
    when(() => repository.fetchLive(any())).thenAnswer((_) async => Result.success(live));
    when(() => repository.fetchByWeekKey(any())).thenAnswer((_) async => Result.success(null));
    for (final DropEntity drop in past) {
      when(() => repository.fetchByWeekKey(drop.weekKey)).thenAnswer((_) async => Result.success(drop));
    }
  }

  void reply(Object? Function(String name, Map<String, dynamic> params) answer) {
    backend.onCall = (name, params) async {
      calls.add((name, params));
      return answer(name, params);
    };
  }

  Future<DropsState> loaded() {
    bloc.add(const DropsEvent.started());
    return bloc.stream.firstWhere((s) => s.status == LoadStatus.success || s.status == LoadStatus.failure);
  }

  test('started loads this week and the vault, and records the view', () async {
    final live = dropEntity();
    final old = dropEntity(weekKey: '2026-W41', startedAgo: const Duration(days: 9), endsIn: const Duration(days: -2));
    stubLoad(live: live, past: <DropEntity>[old]);
    CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{
      'A': DropUnlock(wallId: 'A', weekKey: '2026-W41', url: 'https://full.test/A.jpg'),
    };

    await loaded();
    await pumpEventQueue();
    final DropsState state = bloc.state;

    expect(state.drop, live);
    expect(state.past, <DropEntity>[old]);
    expect(state.isLive, isTrue);
    expect(state.vault, <DropEntity>[old]);
    expect(state.lockedWalls.length, 3);
    expect(analytics.events.single.eventName, 'drop_viewed');
    expect(analytics.events.single.toWireParameters(), containsPair('week_key', '2026-W42'));
  });

  test('a past Drop with no owned wall is never fetched', () async {
    stubLoad(
      live: dropEntity(),
      past: <DropEntity>[
        dropEntity(weekKey: '2026-W41', wallIds: <String>['X']),
      ],
    );

    expect((await loaded()).vault, isEmpty);
    verifyNever(() => repository.fetchByWeekKey(any()));
  });

  test('the vault holds every owned week, not only recent ones, and fetches each Drop once', () async {
    final List<DropEntity> old = <DropEntity>[
      for (int week = 1; week <= 20; week++)
        dropEntity(weekKey: '2025-W${week.toString().padLeft(2, '0')}', wallIds: <String>['W$week']),
    ];
    stubLoad(live: dropEntity(), past: old);
    CoinsService.instance.dropsUnlockedNotifier.value = <String, DropUnlock>{
      for (int week = 1; week <= 20; week++)
        'W$week': DropUnlock(wallId: 'W$week', weekKey: '2025-W${week.toString().padLeft(2, '0')}', url: 'u'),
    };

    await loaded();
    await pumpEventQueue();
    final DropsState state = bloc.state;
    expect(state.vault.map((DropEntity d) => d.weekKey).first, '2025-W20');
    expect(state.vault, hasLength(20));

    CoinsService.instance.dropsUnlockedNotifier.value = <String, DropUnlock>{
      ...CoinsService.instance.dropsUnlockedNotifier.value,
      'A': const DropUnlock(wallId: 'A', weekKey: '2026-W42', url: 'u'),
    };
    await pumpEventQueue();
    verify(() => repository.fetchByWeekKey('2025-W01')).called(1);
    verifyNever(() => repository.fetchByWeekKey('2026-W42'));
  });

  test('the vault fetches at most the newest 52 owned weeks', () async {
    stubLoad();
    CoinsService.instance.dropsUnlockedNotifier.value = <String, DropUnlock>{
      for (int i = 0; i < 60; i++)
        'W$i': DropUnlock(
          wallId: 'W$i',
          weekKey: '${2020 + i ~/ 50}-W${(i % 50 + 1).toString().padLeft(2, '0')}',
          url: 'u',
        ),
    };

    await loaded();
    await pumpEventQueue();
    verify(() => repository.fetchByWeekKey(any())).called(DropsBloc.vaultCap);
  });

  test('started with a week key loads that Drop only', () async {
    final old = dropEntity(weekKey: '2026-W41', endsIn: const Duration(days: -2));
    when(() => repository.fetchByWeekKey('2026-W41')).thenAnswer((_) async => Result.success(old));

    bloc.add(const DropsEvent.started(weekKey: '2026-W41'));
    final state = await bloc.stream.firstWhere((s) => s.status == LoadStatus.success);

    expect(state.drop, old);
    expect(state.isLive, isFalse);
    verifyNever(() => repository.fetchLive(any()));
  });

  test('an owned past Drop paints before the live read and stays visible when offline', () async {
    final old = dropEntity(weekKey: '2026-W41', endsIn: const Duration(days: -2));
    final directory = Directory.systemTemp.createTempSync('prism-offline-vault-test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final store = DurableJsonStore('drops', directory: directory);
    await store.write('recent', <String, Object?>{
      'drops': [
        <String, Object?>{
          'weekKey': old.weekKey,
          'startsAt': old.startsAt.millisecondsSinceEpoch,
          'endsAt': old.endsAt.millisecondsSinceEpoch,
          'walls': [
            <String, Object?>{'id': 'A'},
          ],
        },
      ],
    });
    await bloc.close();
    CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{
      'A': DropUnlock(wallId: 'A', weekKey: '2026-W41', url: 'https://full.test/A.jpg'),
    };
    final client = _OfflineDropsClient();
    bloc = DropsBloc(DropsRepositoryImpl(client, store: store));

    final firstPaint = bloc.stream.first;
    bloc.add(const DropsEvent.started());
    final painted = await firstPaint;
    expect(painted.status, LoadStatus.success);
    expect(painted.vault.single.weekKey, old.weekKey);
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);

    bloc.add(const DropsEvent.refreshed());
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.vault.single.weekKey, old.weekKey);
  });

  test('vault rows update when the server revalidates an already visible title', () async {
    final old = dropEntity(weekKey: '2026-W41', endsIn: const Duration(days: -2));
    final renamed = DropEntity(
      weekKey: old.weekKey,
      title: 'Renamed',
      startsAt: old.startsAt,
      endsAt: old.endsAt,
      priceWall: old.priceWall,
      pricePack: old.pricePack,
      count: old.count,
      walls: old.walls,
    );
    final diskRepo = _MockDiskDropsRepository();
    final liveRead = Completer<Result<DropEntity?>>();
    when(() => diskRepo.readCachedLive(any())).thenAnswer((_) async => null);
    when(() => diskRepo.readCachedPast(any())).thenAnswer((_) async => [old]);
    when(() => diskRepo.fetchLive(any())).thenAnswer((_) => liveRead.future);
    when(() => diskRepo.cachedWeeksNeedingRefresh()).thenAnswer((_) async => {old.weekKey});
    when(() => diskRepo.fetchByWeekKey(old.weekKey)).thenAnswer((_) async => Result.success(renamed));
    await bloc.close();
    CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{
      'A': DropUnlock(wallId: 'A', weekKey: '2026-W41', url: 'https://full.test/A.jpg'),
    };
    bloc = DropsBloc(diskRepo);

    final painted = bloc.stream.firstWhere((state) => state.vault.isNotEmpty);
    bloc.add(const DropsEvent.started());
    expect((await painted).vault.single.title, old.title);
    liveRead.complete(Result.success(null));
    await pumpEventQueue();

    expect(bloc.state.vault.single.title, 'Renamed');
  });

  test('a failed load of the live Drop is a failure', () async {
    when(() => repository.fetchLive(any())).thenAnswer((_) async => Result.error(const ServerFailure('x')));

    expect((await loaded()).status, LoadStatus.failure);
  });

  test('a failed vault load still shows the live Drop', () async {
    when(() => repository.fetchLive(any())).thenAnswer((_) async => Result.success(dropEntity()));
    when(() => repository.fetchByWeekKey(any())).thenAnswer((_) async => Result.error(const ServerFailure('x')));
    CoinsService.instance.dropsUnlockedNotifier.value = const <String, DropUnlock>{
      'A': DropUnlock(wallId: 'A', weekKey: '2026-W41', url: 'https://full.test/A.jpg'),
    };

    final state = await loaded();

    expect(state.status, LoadStatus.success);
    expect(state.past, isEmpty);
  });

  group('unlockRequested', () {
    test('one wall: calls the callable, keeps the url and tracks the unlock at the wall price', () async {
      stubLoad(live: dropEntity());
      await loaded();
      reply((_, _) => _reply(success: true, unlocked: <String>['A']));

      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      final state = await bloc.stream.firstWhere((s) => s.lastResult != null);

      expect(calls.single.$1, 'unlockDrop');
      expect(calls.single.$2, containsPair('wallId', 'A'));
      expect(state.lastResult!.outcome, DropUnlockOutcome.unlocked);
      expect(state.busyKey, isNull);
      await pumpEventQueue();
      final settled = bloc.state;
      expect(settled.unlocked['A']!.url, 'https://full.test/A.jpg');
      expect(settled.lockedWalls.length, 3);
      final event = analytics.events.firstWhere((e) => e.eventName == 'drop_unlocked');
      final Map<String, Object?> params = event.toWireParameters();
      expect(params['week_key'], '2026-W42');
      expect(params['pack'], 0);
      expect(params['count'], 1);
      expect(params['price'], 30);
      expect(params['wall_id'], 'A');
      expect(params['is_pro_price'], 0);
      expect(params['duration_ms'], isA<int>());
    });

    test('the pack is capped by the pack price, halved for Pro', () async {
      app_state.prismUser.premium = true;
      stubLoad(live: dropEntity());
      await loaded();
      reply((_, _) => _reply(success: true, unlocked: <String>['A', 'B', 'C', 'D']));

      bloc.add(const DropsEvent.unlockRequested());
      await bloc.stream.firstWhere((s) => s.lastResult != null);

      expect(calls.single.$2['wallId'], isNull);
      final event = analytics.events.firstWhere((e) => e.eventName == 'drop_unlocked');
      final Map<String, Object?> params = event.toWireParameters();
      expect(params['week_key'], '2026-W42');
      expect(params['pack'], 1);
      expect(params['count'], 4);
      expect(params['price'], 50);
      expect(params['is_pro_price'], 1);
      expect(params['duration_ms'], isA<int>());
    });

    test('too few coins gives an insufficient result and no unlock event', () async {
      stubLoad(live: dropEntity());
      await loaded();
      reply((_, _) => _reply(success: false, reason: 'dropWall_insufficient_balance', insufficient: true));

      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      final state = await bloc.stream.firstWhere((s) => s.lastResult != null);

      expect(state.lastResult!.outcome, DropUnlockOutcome.insufficient);
      expect(state.unlocked, isEmpty);
      expect(analytics.events.where((e) => e.eventName == 'drop_unlocked'), isEmpty);
    });

    test('a refused pack has no price, because only the server knows how many walls it priced', () async {
      stubLoad(live: dropEntity());
      await loaded();
      reply((_, _) => _reply(success: false, reason: 'dropPack_insufficient_balance', insufficient: true));

      bloc.add(const DropsEvent.unlockRequested());
      final state = await bloc.stream.firstWhere((s) => s.lastResult != null);

      expect(state.lastResult!.outcome, DropUnlockOutcome.insufficient);
      expect(state.lastResult!.price, isNull);
    });

    test('a second unlock event while the first callable is pending is ignored', () async {
      stubLoad(live: dropEntity());
      await loaded();
      final Completer<Object?> pendingReply = Completer<Object?>();
      backend.onCall = (name, params) {
        calls.add((name, params));
        return pendingReply.future;
      };

      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      final DropsState busy = await bloc.stream.firstWhere((state) => state.busyKey == 'A');
      expect(busy.busyKey, 'A');

      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      await pumpEventQueue();
      expect(calls, hasLength(1));
      expect(bloc.state.busyKey, 'A');

      pendingReply.complete(_reply(success: true, unlocked: <String>['A']));
      final DropsState completed = await bloc.stream.firstWhere((state) => state.lastResult != null);
      expect(completed.lastResult!.outcome, DropUnlockOutcome.unlocked);
      expect(completed.busyKey, isNull);
      expect(calls, hasLength(1));
    });

    test('a callable that throws ends as a failed result and clears busy', () async {
      stubLoad(live: dropEntity());
      await loaded();
      backend.onCall = (name, params) async => throw StateError('boom');

      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      final state = await bloc.stream.firstWhere((s) => s.lastResult != null);

      expect(state.lastResult!.outcome, DropUnlockOutcome.failed);
      expect(state.busyKey, isNull);
    });

    test('each storage-failed retry publishes a new failure notice for the page listener', () async {
      stubLoad(live: dropEntity());
      await loaded();
      await getIt.unregister<SettingsLocalDataSource>();
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_FailingUnlockStore()));
      final List<DropUnlockResult> notices = <DropUnlockResult>[];
      DropUnlockResult? previous;
      final subscription = bloc.stream.listen((state) {
        final result = state.lastResult;
        if (result != null && result != previous) notices.add(result);
        previous = result;
      });
      addTearDown(subscription.cancel);

      for (int attempt = 0; attempt < 2; attempt++) {
        bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
        await bloc.stream.firstWhere((state) => state.busyKey == null && state.lastResult != null);
      }

      expect(notices.map((result) => result.outcome), <DropUnlockOutcome>[
        DropUnlockOutcome.failed,
        DropUnlockOutcome.failed,
      ]);
      expect(bloc.state.busyKey, isNull);
      expect(bloc.state.unlocked, isEmpty);
      expect(analytics.events.where((event) => event.eventName == 'drop_unlocked'), isEmpty);
    });

    test('is ignored with no Drop loaded', () async {
      bloc.add(const DropsEvent.unlockRequested(wallId: 'A'));
      await Future<void>.delayed(Duration.zero);

      expect(calls, isEmpty);
    });
  });

  group('renameRequested', () {
    test('renames the Drop, emits an ok result and reloads the Drop', () async {
      stubLoad(live: dropEntity());
      await loaded();
      clearInteractions(repository);
      when(() => repository.rename(any(), any())).thenAnswer((_) async => Result.success('Night Swim'));

      bloc.add(const DropsEvent.renameRequested(title: 'Night Swim'));
      final DropsState state = await bloc.stream.firstWhere((s) => s.lastRename != null);

      expect(state.lastRename!.ok, isTrue);
      await pumpEventQueue();
      verify(() => repository.rename('2026-W42', 'Night Swim')).called(1);
      verify(() => repository.fetchLive(any())).called(1);
    });

    test('a failed rename emits a not ok result and does not reload', () async {
      stubLoad(live: dropEntity());
      await loaded();
      clearInteractions(repository);
      when(() => repository.rename(any(), any())).thenAnswer((_) async => Result.error(const ServerFailure('x')));

      bloc.add(const DropsEvent.renameRequested(title: 'Night Swim'));
      final DropsState state = await bloc.stream.firstWhere((s) => s.lastRename != null);

      expect(state.lastRename!.ok, isFalse);
      await pumpEventQueue();
      verifyNever(() => repository.fetchLive(any()));
    });
  });

  test('a ticked event moves the clock', () async {
    stubLoad(live: dropEntity());
    final before = (await loaded()).now;
    await Future<void>.delayed(const Duration(milliseconds: 5));

    bloc.add(const DropsEvent.ticked());
    final after = await bloc.stream.firstWhere((s) => s.now.isAfter(before));

    expect(after.now.isAfter(before), isTrue);
  });

  test('disableViewTracking prevents DropCard from inflating drop_viewed', () async {
    stubLoad(live: dropEntity());
    bloc.disableViewTracking();
    await loaded();
    await pumpEventQueue();

    expect(analytics.events.whereType<DropViewedEvent>(), isEmpty);
  });

  test('repeated started calls dedupe drop_viewed for the same week', () async {
    stubLoad(live: dropEntity());
    await loaded();
    await pumpEventQueue();
    bloc.add(const DropsEvent.started());
    await pumpEventQueue();

    expect(analytics.events.whereType<DropViewedEvent>(), hasLength(1));
  });

  test('retry after a failed initial load emits drop_viewed once', () async {
    when(() => repository.fetchLive(any())).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
    await loaded();
    await pumpEventQueue();
    expect(analytics.events.whereType<DropViewedEvent>(), isEmpty);

    stubLoad(live: dropEntity());
    bloc.add(const DropsEvent.refreshed());
    await bloc.stream.firstWhere((DropsState s) => s.status == LoadStatus.success);
    await pumpEventQueue();
    expect(analytics.events.whereType<DropViewedEvent>(), hasLength(1));

    bloc.add(const DropsEvent.refreshed());
    await pumpEventQueue();
    expect(analytics.events.whereType<DropViewedEvent>(), hasLength(1));
  });

  group('a saved live Drop', () {
    late FakeUserBlockRepository blocks;
    late Directory directory;
    setUp(() async {
      directory = Directory.systemTemp.createTempSync('prism-drops-saved-live');
      final live = dropEntity();
      final store = DurableJsonStore('drops', directory: directory);
      await store.write('recent', <String, Object?>{
        'drops': [
          <String, Object?>{
            'weekKey': live.weekKey,
            'startsAt': live.startsAt.millisecondsSinceEpoch,
            'endsAt': live.endsAt.millisecondsSinceEpoch,
            'priceWall': 30,
            'pricePack': 100,
            'walls': [
              <String, Object?>{'id': 'A', 'creatorUid': 'ana'},
              <String, Object?>{'id': 'B', 'creatorUid': 'ben'},
            ],
          },
        ],
      });
      blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{'ana'});
      getIt.registerSingleton<UserBlockRepository>(blocks);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'viewer'
        ..loggedIn = true;
      await bloc.close();
      bloc = DropsBloc(DropsRepositoryImpl(_OfflineDropsClient(), store: store));
    });
    tearDown(() => directory.deleteSync(recursive: true));

    // The server sells every locked wall in a pack, so a hidden wall would make the quote too low.
    test('a pack is quoted for every locked wall, also when one of the creators is blocked', () async {
      final DropEntity drop = (await loaded()).drop!;
      expect(drop.walls, hasLength(2));
      expect(bloc.state.lockedWalls, hasLength(2));
      expect(drop.packPrice(remaining: bloc.state.lockedWalls.length, isPro: false), 60);
    });

    test('a wall that syncs as owned during the disk read is not shown as locked', () async {
      final states = <DropsState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);
      bloc.add(const DropsEvent.started());
      await Future<void>.value();
      CoinsService.instance.dropsUnlockedNotifier.value = <String, DropUnlock>{
        'A': DropUnlock(wallId: 'A', weekKey: dropEntity().weekKey, url: 'https://full.test/A.jpg'),
      };
      await waitUntil(() => bloc.state.drop != null);
      expect(bloc.state.lockedWalls.map((wall) => wall.id), <String>['B']);
      expect(states.last.unlocked.keys, <String>['A']);
    });
  });
}
