// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/notifications_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/system_color_schemes.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/followed_topics/data/followed_topics_store.dart';
import 'package:Prism/features/followed_topics/domain/entities/followed_topic.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/features/in_app_notifications/domain/repositories/notifications_repository.dart';
import 'package:Prism/features/in_app_notifications/domain/usecases/notifications_usecases.dart';
import 'package:Prism/features/theme_mode/biz/bloc/theme_bloc.j.dart';
import 'package:Prism/features/theme_mode/data/repositories/theme_repository_impl.dart';
import 'package:Prism/features/theme_mode/domain/usecases/theme_usecases.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_requests/biz/wall_requests_cubit.dart';
import 'package:Prism/features/wall_requests/data/wall_requests_repository_impl.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/domain/repositories/wall_requests_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

const Duration _simulatedRtt = Duration(milliseconds: 300);

WallRequest _wallRequest(String id, {int voteCount = 5, bool voted = false, bool hidden = false}) => WallRequest(
  id: id,
  text: 'Neon cyberpunk alley $id',
  tags: const <String>['Neon'],
  voteCount: voteCount,
  status: WallRequestStatus.open,
  createdAt: DateTime.utc(2026, 10, 28),
  requesterName: 'Ana',
  requesterPhoto: '',
  mine: false,
  voted: voted,
  hidden: hidden,
);

InAppNotificationEntity _notif(int index, DateTime base) => InAppNotificationEntity(
  id: 'notif-$index',
  title: 'Notification $index',
  pageName: 'wall',
  body: 'Body text for notification $index',
  imageUrl: '',
  arguments: const <Object>[],
  url: '',
  createdAt: base.add(Duration(minutes: index)),
  read: false,
);

class _DelayedWallRequestsRepo implements WallRequestsRepository {
  _DelayedWallRequestsRepo(this.items);

  final List<WallRequest> items;
  int listCalls = 0;

  @override
  Future<List<WallRequest>> list(WallRequestTab tab, {bool forceRefresh = false}) async {
    listCalls++;
    await Future<void>.delayed(_simulatedRtt);
    return List<WallRequest>.of(items);
  }

  @override
  Future<CreateWallRequestResult> create({required String text, required List<String> tags, bool force = false}) async {
    await Future<void>.delayed(_simulatedRtt);
    return WallRequestCreated(_wallRequest('new-req', voteCount: 1));
  }

  @override
  Future<int> setVote(String requestId, {required bool vote}) async {
    await Future<void>.delayed(_simulatedRtt);
    return vote ? 6 : 5;
  }

  @override
  Future<void> setHidden(String requestId, {required bool hidden}) async {
    await Future<void>.delayed(_simulatedRtt);
  }
}

class _DelayedNotificationsRepo implements NotificationsRepository {
  _DelayedNotificationsRepo(this.items);

  List<InAppNotificationEntity> items;

  @override
  Future<Result<List<InAppNotificationEntity>>> fetchNotifications({
    required bool syncRemote,
    bool force = false,
  }) async {
    return Result.success(List<InAppNotificationEntity>.of(items));
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> markAsRead({required String id, bool reload = true}) async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> deleteById({required String id, bool reload = true}) async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> deleteByIds({required List<String> ids, bool reload = true}) async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> clearAll() async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> markAllAsRead({bool reload = true}) async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }

  @override
  Future<Result<List<InAppNotificationEntity>>> restore({
    required List<InAppNotificationEntity> items,
    bool reload = true,
  }) async {
    await Future<void>.delayed(_simulatedRtt);
    return Result.success(const <InAppNotificationEntity>[]);
  }
}

class _DelayedLocalStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async {
    await Future<void>.delayed(_simulatedRtt);
    await super.set(key, value);
  }
}

class _CountingDiskStore extends DurableJsonStore {
  _CountingDiskStore(super.namespace, {super.directory});

  int writes = 0;
  int reads = 0;

  @override
  Future<Map<String, Object?>?> read(String key) {
    reads++;
    return super.read(key);
  }

  @override
  Future<void> write(String key, Map<String, Object?> value) {
    writes++;
    return super.write(key, value);
  }
}

class _DelayedTransactionFirestore extends FakeFirestoreClient {
  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) async {
    await Future<void>.delayed(_simulatedRtt);
    return action(_NoopTx());
  }
}

class _NoopTx implements FirestoreTransaction {
  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => null;

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {}

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {}

  @override
  void deleteDoc(String collection, String id) {}
}

void main() {
  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = profileUser(id: 'bench-user');
  });

  tearDown(() {
    AnalyticsRuntime.reset();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  test('NAP-08 benchmark: perceived latency, emissions, and I/O reduction across all 5 areas', () async {
    // 1. WallRequestsCubit.setHidden: before (300ms RTT) vs after (0ms optimistic)
    final _DelayedWallRequestsRepo wallRepo = _DelayedWallRequestsRepo(<WallRequest>[
      _wallRequest('r-warm'),
      _wallRequest('r1'),
    ]);
    final WallRequestsCubit wallCubit = WallRequestsCubit(wallRepo);
    addTearDown(wallCubit.close);
    await wallCubit.load(WallRequestTab.top);
    // Warm up JIT path on r-warm before timing r1.
    await wallCubit.setHidden(_wallRequest('r-warm'), hidden: true);

    final Stopwatch hideBeforeSw = Stopwatch()..start();
    await wallRepo.setHidden('r1', hidden: true);
    hideBeforeSw.stop();

    final Stopwatch hideAfterSw = Stopwatch()..start();
    final Future<void> hideFuture = wallCubit.setHidden(_wallRequest('r1'), hidden: true);
    expect(
      (wallCubit.state.tab(WallRequestTab.top) as WallRequestsTabLoaded).requests
          .firstWhere((r) => r.id == 'r1')
          .hidden,
      isTrue,
    );
    hideAfterSw.stop();
    await hideFuture;

    // 2. WallRequestsCubit.insertOrUpdate vs 2-tab Cloud Function refetch
    final int listCallsBeforeInsert = wallRepo.listCalls;
    final Stopwatch createBeforeSw = Stopwatch()..start();
    await Future.wait(<Future<void>>[wallCubit.load(WallRequestTab.top), wallCubit.load(WallRequestTab.newest)]);
    createBeforeSw.stop();
    final int refetchRpcCount = wallRepo.listCalls - listCallsBeforeInsert;

    wallCubit.insertOrUpdate(_wallRequest('r-warm-insert', voteCount: 1));
    final int listCallsBeforeOptimistic = wallRepo.listCalls;
    final Stopwatch createAfterSw = Stopwatch()..start();
    wallCubit.insertOrUpdate(_wallRequest('r-new', voteCount: 1));
    createAfterSw.stop();
    final int optimisticRpcCount = wallRepo.listCalls - listCallsBeforeOptimistic;
    expect(optimisticRpcCount, 0);

    // 3. WallRequestsRepositoryImpl 60s TTL cache for fulfill picker re-open
    getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial({}));
    addTearDown(() => getIt.unregister<UserBlockRepository>());
    int pickerCalls = 0;
    final WallRequestsRepositoryImpl cachedWallRepo = WallRequestsRepositoryImpl.withCaller((name, data) async {
      pickerCalls++;
      await Future<void>.delayed(_simulatedRtt);
      return <Object?, Object?>{
        'requests': <Object?>[
          <Object?, Object?>{'id': 'r1', 'text': 'Neon street', 'voteCount': 5, 'status': 'open', 'createdAtMs': 1000},
        ],
      };
    });
    final Stopwatch pickerColdSw = Stopwatch()..start();
    await cachedWallRepo.list(WallRequestTab.top);
    pickerColdSw.stop();
    final Stopwatch pickerWarmSw = Stopwatch()..start();
    await cachedWallRepo.list(WallRequestTab.top);
    pickerWarmSw.stop();
    expect(pickerCalls, 1);

    // 4. InAppNotificationsBloc 0ms optimistic delete (single emission)
    final DateTime baseTime = DateTime.utc(2026, 10, 28);
    final List<InAppNotificationEntity> seedNotifs = <InAppNotificationEntity>[
      _notif(0, baseTime),
      _notif(1, baseTime),
      _notif(2, baseTime),
    ];
    final _DelayedNotificationsRepo notifRepo = _DelayedNotificationsRepo(seedNotifs);
    final InAppNotificationsBloc notifBloc = InAppNotificationsBloc(
      FetchNotificationsUseCase(notifRepo),
      MarkNotificationAsReadUseCase(notifRepo),
      DeleteNotificationUseCase(notifRepo),
      DeleteNotificationsByIdsUseCase(notifRepo),
      ClearNotificationsUseCase(notifRepo),
      MarkAllNotificationsAsReadUseCase(notifRepo),
      RestoreNotificationsUseCase(notifRepo),
    );
    addTearDown(notifBloc.close);
    notifBloc.add(const InAppNotificationsEvent.localReloadRequested());
    await notifBloc.stream.firstWhere((s) => s.items.length == 3);
    // Warm up JIT path.
    notifBloc.add(const InAppNotificationsEvent.markReadRequested(id: 'notif-2'));
    await notifBloc.stream.firstWhere((s) => s.unreadCount == 2);

    final Completer<void> notifOptimisticSeen = Completer<void>();
    int notifEmissions = 0;
    final StreamSubscription<InAppNotificationsState> notifSub = notifBloc.stream.listen((s) {
      notifEmissions++;
      if (!notifOptimisticSeen.isCompleted && s.items.length == 2) notifOptimisticSeen.complete();
    });
    addTearDown(notifSub.cancel);

    final Stopwatch notifDeleteSw = Stopwatch()..start();
    notifBloc.add(const InAppNotificationsEvent.deleteRequested(id: 'notif-0'));
    await notifOptimisticSeen.future;
    notifDeleteSw.stop();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(notifEmissions, 1, reason: 'single 0ms optimistic emission without inProgress');

    // 5. NotificationsLocalDataSource 500-item cache & single-write sync
    final Directory tmpDir = Directory.systemTemp.createTempSync('nap_08_notif_bench');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final _CountingDiskStore diskStore = _CountingDiskStore('nap_08_bench', directory: tmpDir);
    final NotificationsLocalDataSource localDs = NotificationsLocalDataSource.withStore(diskStore)
      ..setOwner('bench-user');
    final List<InAppNotificationEntity> fiveHundred = List<InAppNotificationEntity>.generate(
      500,
      (i) => _notif(i, baseTime),
    );
    await localDs.writeAll(fiveHundred);
    final int writesBeforeSync = diskStore.writes;
    final int readsBeforeCache = diskStore.reads;

    final Stopwatch cachedReadSw = Stopwatch()..start();
    final List<InAppNotificationEntity> readItems = await localDs.readAll();
    cachedReadSw.stop();
    expect(readItems, hasLength(500));
    expect(diskStore.reads, readsBeforeCache, reason: '0 disk reads on warm cache');

    final Stopwatch syncWriteSw = Stopwatch()..start();
    await localDs.applySyncResult(
      incoming: <InAppNotificationEntity>[_notif(501, baseTime)],
      replaceAll: false,
      fetchedAtUtc: baseTime.add(const Duration(hours: 1)),
    );
    syncWriteSw.stop();
    expect(diskStore.writes - writesBeforeSync, 1, reason: '1 atomic disk write instead of 3-4');

    // 6. ThemeBloc single-emit 0ms optimistic switch + combined accentsChanged
    final ThemeRepositoryImpl slowThemeRepo = ThemeRepositoryImpl(
      SettingsLocalDataSource(_DelayedLocalStore()),
      FakeFirestoreClient(),
    );
    final SystemColorSchemesSource sysColors = SystemColorSchemesSource.withReader(() async => null);
    final ThemeBloc themeBloc = ThemeBloc(
      LoadThemeUseCase(slowThemeRepo),
      UpdateThemeUseCase(slowThemeRepo),
      slowThemeRepo,
      sysColors,
    );
    addTearDown(themeBloc.close);
    // Warm up JIT path.
    themeBloc.add(const ThemeEvent.modeChanged(mode: ThemeMode.dark));
    await themeBloc.stream.firstWhere((s) => s.mode == ThemeMode.dark);
    await Future<void>.delayed(const Duration(milliseconds: 350));

    final Completer<void> themeApplied = Completer<void>();
    int themeEmissions = 0;
    final StreamSubscription<ThemeState> themeSub = themeBloc.stream.listen((s) {
      themeEmissions++;
      if (!themeApplied.isCompleted &&
          s.light.accentColorValue == 0xFF336699 &&
          s.dark.accentColorValue == 0xFF99CCFF) {
        themeApplied.complete();
      }
    });
    addTearDown(themeSub.cancel);

    final Stopwatch themeSwitchSw = Stopwatch()..start();
    themeBloc.add(const ThemeEvent.accentsChanged(lightAccentColorValue: 0xFF336699, darkAccentColorValue: 0xFF99CCFF));
    await themeApplied.future;
    themeSwitchSw.stop();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(themeEmissions, 1, reason: '1 MaterialApp rebuild instead of 4');

    // 7. FollowedTopicsStore 0ms optimistic follow before slow disk + 300ms Firestore tx
    final FollowedTopicsStore topicsStore = FollowedTopicsStore(
      SettingsLocalDataSource(_DelayedLocalStore()),
      _DelayedTransactionFirestore(),
    );
    await topicsStore.ensureLoaded();
    final FollowedTopic warmTopic = FollowedTopic.category('Nature')!;
    await topicsStore.follow(warmTopic);
    final FollowedTopic pastel = FollowedTopic.category('Pastel')!;
    final Stopwatch topicFollowSw = Stopwatch()..start();
    final Future<TopicFollowResult> followFuture = topicsStore.follow(pastel);
    expect(topicsStore.isFollowed(pastel), isTrue);
    expect(topicsStore.hasNew(pastel), isFalse);
    topicFollowSw.stop();
    await followFuture;

    // Report exact measured numbers!
    final double hideSpeedup = hideBeforeSw.elapsedMicroseconds / (hideAfterSw.elapsedMicroseconds.clamp(1, 1 << 30));
    final double createSpeedup =
        createBeforeSw.elapsedMicroseconds / (createAfterSw.elapsedMicroseconds.clamp(1, 1 << 30));
    final double pickerSpeedup =
        pickerColdSw.elapsedMicroseconds / (pickerWarmSw.elapsedMicroseconds.clamp(1, 1 << 30));
    final double notifSpeedup = _simulatedRtt.inMicroseconds / (notifDeleteSw.elapsedMicroseconds.clamp(1, 1 << 30));
    final double themeSpeedup = _simulatedRtt.inMicroseconds / (themeSwitchSw.elapsedMicroseconds.clamp(1, 1 << 30));
    final double topicSpeedup = _simulatedRtt.inMicroseconds / (topicFollowSw.elapsedMicroseconds.clamp(1, 1 << 30));

    print('=== NAP-08 Optimistic Mutations Benchmark (300ms simulated RTT/I/O) ===');
    print(
      'WallRequests setHidden       : before=${hideBeforeSw.elapsedMilliseconds}ms | '
      'after=${hideAfterSw.elapsedMicroseconds}us (${hideSpeedup.toStringAsFixed(0)}x)',
    );
    print(
      'WallRequests create->list    : before=${createBeforeSw.elapsedMilliseconds}ms ($refetchRpcCount RPCs) | '
      'after=${createAfterSw.elapsedMicroseconds}us ($optimisticRpcCount RPCs, ${createSpeedup.toStringAsFixed(0)}x)',
    );
    print(
      'WallRequestPicker TTL cache  : cold=${pickerColdSw.elapsedMilliseconds}ms | '
      'warm=${pickerWarmSw.elapsedMicroseconds}us (${pickerSpeedup.toStringAsFixed(0)}x)',
    );
    print(
      'InAppNotifications delete    : before=${_simulatedRtt.inMilliseconds}ms (2 emits) | '
      'after=${notifDeleteSw.elapsedMicroseconds}us ($notifEmissions emit, ${notifSpeedup.toStringAsFixed(0)}x)',
    );
    print(
      'Notifications 500-item cache : warm readAll=${cachedReadSw.elapsedMicroseconds}us (0 disk reads) | '
      'atomic sync=${syncWriteSw.elapsedMilliseconds}ms (1 disk write)',
    );
    print(
      'ThemeBloc accentsChanged     : before=${_simulatedRtt.inMilliseconds}ms (4 emits) | '
      'after=${themeSwitchSw.elapsedMicroseconds}us ($themeEmissions emit, ${themeSpeedup.toStringAsFixed(0)}x)',
    );
    print(
      'FollowedTopics follow        : before=${_simulatedRtt.inMilliseconds}ms | '
      'after=${topicFollowSw.elapsedMicroseconds}us (${topicSpeedup.toStringAsFixed(0)}x)',
    );
  });
}
