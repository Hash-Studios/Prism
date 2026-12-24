import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_snapshot_store.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/test_firebase_auth.dart';

class _ReminderFirestore extends CoinsTestFirestore {
  final Map<String, dynamic> updates = <String, dynamic>{};

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) => action(_ReminderTransaction(userData, updates));
}

class _ReminderTransaction extends Fake implements FirestoreTransaction {
  _ReminderTransaction(this.data, this.updates);

  final Map<String, dynamic> data;
  final Map<String, dynamic> updates;

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => data;

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) => updates.addAll(data);
}

class _FakeConnectivity extends Fake implements ConnectivityService {
  final StreamController<bool> changes = StreamController<bool>.broadcast();

  @override
  Stream<bool> get onConnectionChange => changes.stream;
}

class _HeldSnapshotStore extends EconomySnapshotStore {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Map<String, dynamic>?> readRoot(String ownerId) async {
    started.complete();
    await release.future;
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final backend = CoinsTestBackend();
  final service = CoinsService.instance;
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final List<String> messages = <String>[];

  for (final uid in <String?>[null, 'different-user']) {
    test('bootstrap does not read private data with Firebase uid $uid', () async {
      final firestore = CoinsTestFirestore();
      getIt.registerSingleton<FirestoreClient>(firestore);
      TestFirebaseAuth.instance.uid = uid;

      await service.bootstrapForCurrentUser();

      expect(firestore.userDocReads, 0);
      expect(firestore.privateEconomyServerReads, 0);
    });
  }

  test('bootstrap waits for restored Firebase auth before reading and can retry after sign-out', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final auth = TestFirebaseAuth.instance;
    auth.uid = null;
    await service.bootstrapForCurrentUser();
    expect(firestore.userDocReads, 0);
    final restored = Completer<void>();
    auth.restoration = restored;
    final bootstrap = service.bootstrapForCurrentUser();
    await pumpEventQueue();
    expect(firestore.userDocReads, 0);
    expect(firestore.privateEconomyServerReads, 0);
    auth.uid = backend.userId;
    restored.complete();
    await bootstrap;
    expect(firestore.userDocReads, 1);
    expect(firestore.privateEconomyServerReads, 1);
  });

  test('bootstrap rechecks Firebase ownership after the local cache read', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final snapshots = _HeldSnapshotStore();
    service.setEconomySnapshotStoreForTest(snapshots);
    final bootstrap = service.bootstrapForCurrentUser();
    await snapshots.started.future;
    TestFirebaseAuth.instance.uid = null;
    snapshots.release.complete();
    await bootstrap;
    expect(firestore.userDocReads, 0);
    expect(firestore.privateEconomyServerReads, 0);
  });

  Map<String, Object> currentClaimPayload() => <String, Object>{
    ...CoinsTestBackend.claimPayload,
    'todayLocalKey': DateTime.now().toIso8601String().substring(0, 10),
  };

  setUp(() async {
    messages.clear();
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') messages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    await backend.install();
    backend.onCall = (_, _) async => CoinsTestBackend.claimPayload;
    service.consumeLastClaim();
    service.balanceNotifier.value = 100;
    service.streakNotifier.value = StreakStatus.empty;
    service.earnFlagsNotifier.value = CoinEarnFlags.empty;
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(toastChannel, null);
    service.consumeLastClaim();
    service.earnFlagsNotifier.value = CoinEarnFlags.empty;
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  test('a claim completed after sign-out cannot change the guest balance or queue a sheet', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final claim = service.claimDailyLoginAndStreakIfEligible();
    app_state.prismUser = app_constants.createGuestPrismUser();
    response.complete(CoinsTestBackend.claimPayload);
    await claim;
    expect(app_state.prismUser.coins, 0);
    expect(service.lastClaimNotifier.value, isNull);
    expect(service.streakNotifier.value.active, isFalse);
  });

  test('server balance sync repairs a stale notifier without emitting a coin delta', () {
    app_state.prismUser.coins = 100;
    service.balanceNotifier.value = 40;
    service.deltaNotifier.value = 0;

    service.applyServerBalance(100);

    expect(app_state.prismUser.coins, 100);
    expect(service.balanceNotifier.value, 100);
    expect(service.deltaNotifier.value, 0);
  });

  test('claim response is rejected when the captured user object changes account in place', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final user = app_state.prismUser;
    final claim = service.claimDailyLoginAndStreakIfEligible();
    user.id = '${backend.userId}-other';
    user.coins = 9;
    response.complete(CoinsTestBackend.claimPayload);
    await claim;
    expect(user.coins, 9);
    expect(service.lastClaimNotifier.value, isNull);
  });

  test('claim response survives a profile replacement for the same account', () async {
    backend.onCall = (_, _) async => currentClaimPayload();
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final claim = service.claimDailyLoginAndStreakIfEligible();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true;
    response.complete(currentClaimPayload());
    await claim;
    expect(service.pendingClaimForCurrentUser, isNotNull);
  });

  test('claim failure does not refresh streak after the account changes in place', () async {
    final firestore = CoinsTestFirestore()
      ..userData = <String, dynamic>{
        'coinState': <String, Object>{'streakDay': 5, 'streakCount': 5, 'lastDailyClaimDate': '2026-09-30'},
      };
    getIt.registerSingleton<FirestoreClient>(firestore);
    backend.onCall = (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
    final user = app_state.prismUser;
    final claim = service.claimDailyLoginAndStreakIfEligible();
    user.id = '${backend.userId}-other';
    user.coins = 9;
    await claim;
    expect(service.streakNotifier.value.count, 0);
    expect(user.coins, 9);
    expect(firestore.getByIdCalls, 0);
  });

  test('a claim is skipped when the streak already shows today at the device offset', () async {
    final int offset = DateTime.now().timeZoneOffset.inMinutes;
    final String today = DateTime.now().toUtc().add(Duration(minutes: offset)).toIso8601String().substring(0, 10);
    service.streakNotifier.value = StreakStatus.empty.copyWith(
      lastClaimDate: today,
      timezoneOffsetMinutes: offset,
      claimedToday: true,
    );
    int calls = 0;
    backend.onCall = (name, _) async {
      if (name == 'claimDailyStreak') calls++;
      return CoinsTestBackend.claimPayload;
    };

    final result = await service.claimDailyLoginAndStreakIfEligible();

    expect(calls, 0);
    expect(result.success, isTrue);
    expect(result.changed, isFalse);
    expect(result.reason, 'daily_already_claimed');
  });

  test('a claim still calls the server when the last claim is an earlier day', () async {
    final int offset = DateTime.now().timeZoneOffset.inMinutes;
    service.streakNotifier.value = StreakStatus.empty.copyWith(
      lastClaimDate: '2020-01-01',
      timezoneOffsetMinutes: offset,
    );
    int calls = 0;
    backend.onCall = (name, _) async {
      if (name == 'claimDailyStreak') calls++;
      return CoinsTestBackend.claimPayload;
    };

    final result = await service.claimDailyLoginAndStreakIfEligible();

    expect(calls, 1);
    expect(result.changed, isTrue);
  });

  test('a streak response accepted yesterday is not presented as today’s receipt', () async {
    backend.onCall = (_, _) async => <String, Object>{
      ...CoinsTestBackend.claimPayload,
      'todayLocalKey': DateTime.now().subtract(const Duration(days: 1)).toIso8601String().substring(0, 10),
    };
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.pendingClaimForCurrentUser, isNull);
  });

  test('pending claim getter clears claims for an empty guest id', () async {
    backend.onCall = (_, _) async => currentClaimPayload();
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.pendingClaimForCurrentUser, isNotNull);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = '${backend.userId}-other'
      ..loggedIn = true;
    expect(service.pendingClaimForCurrentUser, isNull);
    app_state.prismUser = app_constants.createGuestPrismUser()..loggedIn = true;
    expect(service.pendingClaimForCurrentUser, isNull);
  });

  test('permanent referral skips clear the queued inviter without retrying', () async {
    backend.onCall = (_, _) async => <String, Object>{
      'success': false,
      'changed': false,
      'reason': 'referral_caller_not_new',
    };

    final result = await service.processPendingReferralIfEligible(inviterUserId: 'inviter');

    expect(result.reason, 'referral_caller_not_new');
    expect(service.pendingReferralInviterId, isNull);
  });

  group('the invited person is told what the invite did', () {
    void answer(String reason) =>
        backend.onCall = (_, _) async => <String, Object>{'success': false, 'changed': false, 'reason': reason};

    for (final (String reason, String message) in <(String, String)>[
      ('referral_caller_not_new', 'Invite coins are for new accounts only.'),
      ('referral_inviter_not_older', 'Your friend joined Prism after you, so this invite adds no coins.'),
      ('referral_already_processed', 'This account has already used an invite.'),
      ('referral_inviter_lifetime_limit', 'Your friend has used all their invites, so this one adds no coins.'),
    ]) {
      test('$reason says "$message"', () async {
        answer(reason);
        await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
        expect(messages, <String>[message]);
      });
    }

    test('a daily limit is said once, not on every sync', () async {
      answer('referral_inviter_daily_limit');
      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      await service.processPendingReferralIfEligible();
      expect(messages, <String>["Your friend reached today's invite limit. Open Prism tomorrow to try again."]);
    });

    test('your own link says so and asks no server', () async {
      int calls = 0;
      backend.onCall = (_, _) async => calls++;
      await service.processPendingReferralIfEligible(inviterUserId: backend.userId);
      expect(messages, <String>['This is your own invite link. Send it to a friend.']);
      expect(calls, 0);
    });

    test('a failure that Prism retries stays silent', () async {
      answer('unavailable');
      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      expect(messages, isEmpty);
    });

    test('a link tap and a sync at the same time claim once and say it once', () async {
      int calls = 0;
      backend.onCall = (_, _) async {
        calls++;
        return calls == 1
            ? <String, Object>{
                'success': true,
                'changed': true,
                'previousBalance': 0,
                'currentBalance': 100,
                'delta': 100,
              }
            : <String, Object>{'success': false, 'changed': false, 'reason': 'referral_already_processed'};
      };
      await Future.wait<void>(<Future<void>>[
        service.processPendingReferralIfEligible(inviterUserId: 'inviter'),
        service.processPendingReferralIfEligible(inviterUserId: 'inviter'),
      ]);
      expect(calls, 1);
      expect(messages, <String>['Your invite added 100 coins.']);
    });

    test('switching accounts during an in-flight claim lets the new account claim its own invite', () async {
      final firstStarted = Completer<void>();
      final firstReply = Completer<Object?>();
      final List<String> claimedInviters = <String>[];
      backend.onCall = (_, payload) {
        final String inviter = (payload as Map<Object?, Object?>)['inviterUserId']! as String;
        claimedInviters.add(inviter);
        if (inviter == 'inviterA') {
          firstStarted.complete();
          return firstReply.future;
        }
        return Future<Object?>.value(<String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 0,
          'currentBalance': 100,
          'delta': 100,
        });
      };

      final firstClaim = service.processPendingReferralIfEligible(inviterUserId: 'inviterA');
      await firstStarted.future;

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'userB'
        ..loggedIn = true;
      TestFirebaseAuth.instance.uid = 'userB';
      service.resetSession();

      final secondResult = await service.processPendingReferralIfEligible(inviterUserId: 'inviterB');
      firstReply.complete(<String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 0,
        'currentBalance': 100,
        'delta': 100,
      });
      final firstResult = await firstClaim;

      expect(claimedInviters, <String>['inviterA', 'inviterB']);
      expect(secondResult.changed, isTrue);
      expect(firstResult.reason, 'not_logged_in');
      expect(messages, <String>['Your invite added 100 coins.']);
    });

    test('a second inviter tapped during a retryable in-flight claim runs next', () async {
      final firstStarted = Completer<void>();
      final firstReply = Completer<Object?>();
      final List<String> claimedInviters = <String>[];
      backend.onCall = (_, payload) {
        final String inviter = (payload as Map<Object?, Object?>)['inviterUserId']! as String;
        claimedInviters.add(inviter);
        if (inviter == 'inviterA') {
          firstStarted.complete();
          return firstReply.future;
        }
        return Future<Object?>.value(<String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 0,
          'currentBalance': 100,
          'delta': 100,
        });
      };

      final firstClaim = service.processPendingReferralIfEligible(inviterUserId: 'inviterA');
      await firstStarted.future;
      final secondClaim = service.processPendingReferralIfEligible(inviterUserId: 'inviterB');
      firstReply.complete(<String, Object>{
        'success': false,
        'changed': false,
        'reason': 'referral_inviter_daily_limit',
      });

      final firstResult = await firstClaim;
      final secondResult = await secondClaim;

      expect(firstResult.reason, 'referral_inviter_daily_limit');
      expect(secondResult.changed, isTrue);
      expect(claimedInviters, <String>['inviterA', 'inviterB']);
      expect(service.pendingReferralInviterId, isNull);
      expect(messages, <String>[
        "Your friend reached today's invite limit. Open Prism tomorrow to try again.",
        'Your invite added 100 coins.',
      ]);
    });

    _HookStore useHookStore() {
      final SettingsLocalDataSource original = getIt<SettingsLocalDataSource>();
      final store = _HookStore();
      getIt.unregister<SettingsLocalDataSource>();
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(store));
      addTearDown(() {
        getIt.unregister<SettingsLocalDataSource>();
        getIt.registerSingleton<SettingsLocalDataSource>(original);
      });
      return store;
    }

    test('a daily limit notice that the device cannot record keeps the claim result', () async {
      useHookStore().onWrite = (key) {
        if (key.contains('referralWaitShownFor')) throw StateError('The device did not save the local data.');
      };
      answer('referral_inviter_daily_limit');
      final result = await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      expect(result.reason, 'referral_inviter_daily_limit');
      expect(messages, hasLength(1));
    });

    for (final (String inviter, String message) in <(String, String)>[
      ('inviter', 'Your invite added 100 coins.'),
      ('', 'This is your own invite link. Send it to a friend.'),
    ]) {
      test('a finished invite that the device cannot clear still says "$message"', () async {
        useHookStore().onDelete = (key) {
          if (key.contains('pendingReferralInviterId')) throw StateError('The device did not save the local data.');
        };
        backend.onCall = (_, _) async => <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 0,
          'currentBalance': 100,
          'delta': 100,
        };
        await service.processPendingReferralIfEligible(inviterUserId: inviter.isEmpty ? backend.userId : inviter);
        expect(messages, <String>[message]);
      });
    }

    test('a daily limit notice that an account switch hid is shown when the person comes back', () async {
      final store = useHookStore();
      void signIn(String uid) {
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = uid
          ..loggedIn = true;
        TestFirebaseAuth.instance.uid = uid;
      }

      answer('referral_inviter_daily_limit');
      store.onRead = (key) {
        if (key.contains('referralWaitShownFor')) signIn('userB');
      };
      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      expect(app_state.prismUser.id, 'userB');
      expect(messages, isEmpty);

      store.onRead = null;
      signIn(backend.userId);
      service.resetSession();
      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      expect(messages, <String>["Your friend reached today's invite limit. Open Prism tomorrow to try again."]);
    });

    test('daily limit notice is scoped per account so a new account on the same device still sees it', () async {
      answer('referral_inviter_daily_limit');
      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'userB'
        ..loggedIn = true;
      TestFirebaseAuth.instance.uid = 'userB';
      service.resetSession();

      await service.processPendingReferralIfEligible(inviterUserId: 'inviter');
      expect(messages, <String>[
        "Your friend reached today's invite limit. Open Prism tomorrow to try again.",
        "Your friend reached today's invite limit. Open Prism tomorrow to try again.",
      ]);
    });
  });

  test('daily referral cap keeps the queued inviter for a later retry', () async {
    backend.onCall = (_, _) async => <String, Object>{
      'success': false,
      'changed': false,
      'reason': 'referral_inviter_daily_limit',
    };

    final result = await service.processPendingReferralIfEligible(inviterUserId: 'inviter');

    expect(result.reason, 'referral_inviter_daily_limit');
    expect(service.pendingReferralInviterId, 'inviter');
  });

  test('claim sheet dedupe is retained per user and day when accounts alternate', () async {
    backend.onCall = (_, _) async => <String, Object>{
      'claimed': true,
      'streakDay': 3,
      'dailyReward': 8,
      'totalReward': 8,
      'newBalance': 108,
      'todayLocalKey': '2026-09-30',
    };
    await service.claimDailyLoginAndStreakIfEligible();
    service.consumeLastClaim();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = '${backend.userId}-other'
      ..loggedIn = true;
    await service.claimDailyLoginAndStreakIfEligible();
    service.consumeLastClaim();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true;
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNull);
  });

  test('pending claim survives sign-out and sign-in to the same account', () async {
    backend.onCall = (_, _) async => currentClaimPayload();
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNotNull);
    app_state.prismUser = app_constants.createGuestPrismUser();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true;
    expect(service.pendingClaimForCurrentUser, isNotNull);
  });

  test('freeze retries replay the same request after a lost response', () async {
    final requestIds = <String>[];
    backend.onCall = (_, parameters) async {
      requestIds.add(parameters['requestId'] as String);
      if (requestIds.length == 1) throw FirebaseFunctionsException(code: 'deadline-exceeded', message: 'lost reply');
      return <String, Object>{'success': true, 'changed': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1};
    };
    expect((await service.buyStreakFreeze()).outcome, StreakFreezeOutcome.failed);
    expect((await service.buyStreakFreeze()).outcome, StreakFreezeOutcome.success);
    expect(requestIds[1], requestIds[0]);
    await service.buyStreakFreeze();
    expect(requestIds[2], isNot(requestIds[0]));
  });

  test('freeze completed for a previous user cannot change the next user balance', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final purchase = service.buyStreakFreeze();
    await Future<void>.delayed(Duration.zero);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = '${backend.userId}-other'
      ..loggedIn = true
      ..coins = 9;
    response.complete(<String, Object>{'success': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1});
    await purchase;
    expect(app_state.prismUser.coins, 9);
    expect(service.streakNotifier.value.freezes, 0);
  });

  test('freeze response is rejected when the captured user object changes account in place', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final user = app_state.prismUser;
    final purchase = service.buyStreakFreeze();
    await Future<void>.delayed(Duration.zero);
    user.id = '${backend.userId}-other';
    user.coins = 9;
    response.complete(<String, Object>{'success': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1});
    await purchase;
    expect(user.coins, 9);
    expect(service.streakNotifier.value.freezes, 0);
  });

  test('freeze response survives a profile replacement for the same account', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final purchase = service.buyStreakFreeze();
    await Future<void>.delayed(Duration.zero);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true
      ..coins = 100;
    response.complete(<String, Object>{'success': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1});
    await purchase;
    expect(app_state.prismUser.coins, 50);
    expect(service.streakNotifier.value.freezes, 1);
  });

  test('freeze request persisted during an account switch is not sent', () async {
    var calls = 0;
    backend.onCall = (_, _) async {
      calls++;
      return <String, Object>{'success': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1};
    };
    final user = app_state.prismUser;
    final purchase = service.buyStreakFreeze();
    user.id = '${backend.userId}-other';
    user.coins = 9;
    final result = await purchase;
    expect(result.errorCode, 'session_changed');
    expect(calls, 0);
    expect(app_state.prismUser.coins, 9);
  });

  test('freeze pending request is not replayed for a different account', () async {
    final settings = getIt<SettingsLocalDataSource>();
    final requestIds = <String>[];
    backend.onCall = (_, parameters) async {
      requestIds.add(parameters['requestId'] as String);
      if (requestIds.length == 1) {
        throw FirebaseFunctionsException(code: 'unavailable', message: 'lost reply');
      }
      return <String, Object>{'success': true, 'currentBalance': 50, 'delta': -50, 'streakFreezes': 1};
    };
    await service.buyStreakFreeze();
    expect(settings.get<String>('pendingStreakFreezeRequest.${backend.userId}'), requestIds.single);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = '${backend.userId}-other'
      ..loggedIn = true
      ..coins = 9;
    await service.buyStreakFreeze();
    expect(requestIds, hasLength(2));
    expect(requestIds[1], isNot(requestIds[0]));
    expect(settings.get<String>('pendingStreakFreezeRequest.${backend.userId}'), requestIds[0]);
  });

  test('zero-count legacy documents preserve their cycle streak', () async {
    final now = DateTime.now().toUtc();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final firestore = CoinsTestFirestore()
      ..userData = <String, dynamic>{
        'coins': 100,
        'coinState': <String, Object>{
          'streakCount': 0,
          'streakDay': 4,
          'lastDailyClaimDate': today,
          'streakTimezoneOffsetMinutes': 0,
        },
      };
    getIt.registerSingleton<FirestoreClient>(firestore);
    final status = await service.refreshStreakStatus();
    expect(status.active, isTrue);
    expect(status.count, 4);
  });

  test('an old backend without freeze callable preserves current state', () async {
    backend.onCall = (_, _) async => throw FirebaseFunctionsException(code: 'not-found', message: 'missing');
    expect((await service.buyStreakFreeze()).outcome, StreakFreezeOutcome.unavailable);
    expect(app_state.prismUser.coins, 100);
    expect(service.streakNotifier.value.freezes, 0);
  });

  test('pending freeze request survives switching users and is removed after replay', () async {
    String? firstRequest;
    backend.onCall = (_, parameters) {
      firstRequest ??= parameters['requestId'] as String;
      return Future<dynamic>.error(FirebaseFunctionsException(code: 'unavailable', message: 'lost reply'));
    };
    await service.buyStreakFreeze();
    final settings = getIt<SettingsLocalDataSource>();
    expect(settings.get<String>('pendingStreakFreezeRequest.${backend.userId}'), firstRequest);
    app_state.prismUser.id = '${backend.userId}-other';
    backend.onCall = (_, _) async => throw FirebaseFunctionsException(code: 'not-found', message: 'missing');
    await service.buyStreakFreeze();
    app_state.prismUser.id = backend.userId;
    backend.onCall = (_, parameters) async {
      expect(parameters['requestId'], firstRequest);
      return <String, Object>{'success': true, 'changed': false, 'currentBalance': 50, 'delta': 0, 'streakFreezes': 1};
    };
    await service.buyStreakFreeze();
    expect(settings.get<String>('pendingStreakFreezeRequest.${backend.userId}', defaultValue: ''), isEmpty);
  });

  test('claim status keeps the server locked timezone', () async {
    backend.onCall = (_, _) async => <String, Object>{...CoinsTestBackend.claimPayload, 'timezoneOffsetMinutes': -720};
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.streakNotifier.value.timezoneOffsetMinutes, -720);
  });

  test('duplicate old-backend claim responses publish once per user and day', () async {
    backend.onCall = (_, _) async => <String, Object>{
      'claimed': true,
      'streakDay': 3,
      'dailyReward': 8,
      'totalReward': 8,
      'newBalance': 108,
      'todayLocalKey': '2026-09-30',
    };
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNotNull);
    service.consumeLastClaim();
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNull);
    backend.onCall = (_, _) async => <String, Object>{...CoinsTestBackend.claimPayload, 'todayLocalKey': '2026-10-01'};
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNotNull);
  });

  test('reminder preference schedules against the protected streak timezone', () async {
    const offset = -720;
    final localNow = DateTime.now().toUtc().add(const Duration(minutes: offset));
    final today =
        '${localNow.year}-${localNow.month.toString().padLeft(2, '0')}-${localNow.day.toString().padLeft(2, '0')}';
    final firestore = _ReminderFirestore()
      ..userData = <String, dynamic>{
        'coins': 100,
        'coinState': <String, Object>{
          'lastDailyClaimDate': today,
          'streakDay': 4,
          'streakCount': 4,
          'streakClaimTimezoneOffsetMinutes': offset,
        },
      };
    getIt.registerSingleton<FirestoreClient>(firestore);
    await service.setStreakReminderPreference(true);
    final expected = DateTime.utc(
      localNow.year,
      localNow.month,
      localNow.day + 1,
      20,
    ).subtract(const Duration(minutes: offset));
    expect(firestore.updates['coinState.streakReminderNextAtUtc'], expected);
  });

  test('delayed profile refreshes cannot write streak or earn flags to another account', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    for (final refresh in <Future<Object?> Function()>[
      service.bootstrapForCurrentUser,
      service.refreshBalance,
      service.refreshStreakStatus,
    ]) {
      final response = Completer<Map<String, dynamic>>();
      firestore.userResponse = response.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = '${backend.userId}-source'
        ..loggedIn = true
        ..coins = 100;
      final pending = refresh();
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = '${backend.userId}-other'
        ..loggedIn = true
        ..coins = 9;
      response.complete(<String, dynamic>{
        'coins': 500,
        'coinState': <String, Object>{'streakDay': 5, 'profileCompletionRewarded': true},
      });
      await pending;
      expect(app_state.prismUser.coins, 9);
      expect(service.earnFlagsNotifier.value, CoinEarnFlags.empty);
      expect(service.streakNotifier.value.count, 0);
    }
  });

  test('delayed refreshes reject an account change made on the captured user object', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    for (final refresh in <Future<Object?> Function()>[
      service.bootstrapForCurrentUser,
      service.refreshBalance,
      service.refreshStreakStatus,
    ]) {
      final response = Completer<Map<String, dynamic>>();
      firestore.userResponse = response.future;
      final user = app_state.prismUser;
      user.id = backend.userId;
      user.loggedIn = true;
      user.coins = 100;
      service.streakNotifier.value = StreakStatus.empty;
      service.earnFlagsNotifier.value = CoinEarnFlags.empty;
      final pending = refresh();
      user.id = '${backend.userId}-other';
      user.coins = 9;
      response.complete(<String, dynamic>{
        'coins': 500,
        'coinState': <String, Object>{'streakDay': 5, 'profileCompletionRewarded': true},
      });
      await pending;
      expect(user.coins, 9);
      expect(service.earnFlagsNotifier.value, CoinEarnFlags.empty);
      expect(service.streakNotifier.value.count, 0);
    }
  });

  test('all profile refreshes survive replacement by the same account', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final now = DateTime.now().toUtc();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    var refreshIndex = 0;
    for (final refresh in <Future<Object?> Function()>[
      service.bootstrapForCurrentUser,
      service.refreshBalance,
      service.refreshStreakStatus,
    ]) {
      final response = Completer<Map<String, dynamic>>();
      firestore.userResponse = response.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = backend.userId
        ..loggedIn = true
        ..coins = 100;
      service.streakNotifier.value = StreakStatus.empty;
      final pending = refresh();
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = backend.userId
        ..loggedIn = true
        ..coins = 100;
      response.complete(<String, dynamic>{
        'coins': 500,
        'coinState': <String, Object>{
          'streakDay': 5,
          'streakCount': 5,
          'lastDailyClaimDate': today,
          'streakTimezoneOffsetMinutes': 0,
          'firstWallpaperUploadRewarded': true,
        },
      });
      await pending;
      expect(app_state.prismUser.coins, refreshIndex < 2 ? 500 : 100);
      expect(service.streakNotifier.value.count, 5);
      expect(service.earnFlagsNotifier.value.firstUploadRewarded, isTrue);
      refreshIndex++;
    }
  });

  test('empty guest ids block every account-scoped coin request', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    var callableCount = 0;
    backend.onCall = (_, _) async {
      callableCount++;
      return <String, Object>{'success': true, 'changed': true, 'currentBalance': 500, 'delta': 400};
    };
    app_state.prismUser = app_constants.createGuestPrismUser()..loggedIn = true;
    final calls = <Future<dynamic> Function()>[
      service.bootstrapForCurrentUser,
      service.refreshBalance,
      service.refreshStreakStatus,
      service.claimDailyLoginAndStreakIfEligible,
      service.buyStreakFreeze,
      () => service.award(CoinEarnAction.dailyLogin),
      () => service.spend(CoinSpendAction.wallpaperDownload),
      service.maybeAwardFirstWallpaperUpload,
    ];
    for (final call in calls) {
      await call();
    }
    expect(firestore.getByIdCalls, 0);
    expect(callableCount, 0);
    expect(app_state.prismUser.coins, 0);
  });

  test('award response is rejected after sign-out or account switch', () async {
    for (final nextUser in <bool>[false, true]) {
      final response = Completer<dynamic>();
      backend.onCall = (_, _) => response.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = backend.userId
        ..loggedIn = true
        ..coins = 100;
      final award = service.award(CoinEarnAction.dailyLogin);
      if (nextUser) {
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = '${backend.userId}-other'
          ..loggedIn = true
          ..coins = 9;
      } else {
        app_state.prismUser = app_constants.createGuestPrismUser();
      }
      response.complete(<String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 100,
        'currentBalance': 500,
        'delta': 400,
      });
      await award;
      expect(app_state.prismUser.coins, nextUser ? 9 : 0);
    }
  });

  test('award response survives a profile replacement for the same account', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final award = service.award(CoinEarnAction.dailyLogin);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true
      ..coins = 100;
    response.complete(<String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 108,
      'delta': 8,
    });
    await award;
    expect(app_state.prismUser.coins, 108);
  });

  test('fixed award response cannot set earn flags after an account switch', () async {
    final response = Completer<dynamic>();
    backend.onCall = (_, _) => response.future;
    final user = app_state.prismUser;
    final award = service.maybeAwardFirstWallpaperUpload();
    user.id = '${backend.userId}-other';
    user.coins = 9;
    response.complete(<String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 100,
      'currentBalance': 500,
      'delta': 400,
    });
    await award;
    expect(user.coins, 9);
    expect(service.earnFlagsNotifier.value.firstUploadRewarded, isFalse);
  });

  test('fresh backend installs use distinct ids for claim dedupe isolation', () async {
    final firstUserId = backend.userId;
    await service.claimDailyLoginAndStreakIfEligible();
    service.consumeLastClaim();
    await backend.install();
    expect(backend.userId, isNot(firstUserId));
    await service.claimDailyLoginAndStreakIfEligible();
    expect(service.lastClaimNotifier.value, isNotNull);
  });

  test('spend and refund responses are rejected after an account switch', () async {
    for (final mutate in <Future<dynamic> Function()>[
      () => service.spend(CoinSpendAction.wallpaperDownload),
      () => service.reserveForAiGeneration(qualityTier: AiQualityTier.fast),
      () => service.refundSpend(
        CoinSpendAction.wallpaperDownload,
        sourceTag: 'test.refund',
        transactionId: 'prior-transaction',
      ),
    ]) {
      final response = Completer<dynamic>();
      backend.onCall = (_, _) => response.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = backend.userId
        ..loggedIn = true
        ..coins = 100;
      final mutation = mutate();
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = '${backend.userId}-other'
        ..loggedIn = true
        ..coins = 9;
      response.complete(<String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 100,
        'currentBalance': 500,
        'delta': 400,
      });
      await mutation;
      expect(app_state.prismUser.coins, 9);
    }
  });

  test('premium preview unlock stops if the account changes during its access check', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final response = Completer<Map<String, dynamic>>();
    firestore.userResponse = response.future;
    var callableCount = 0;
    backend.onCall = (_, _) async {
      callableCount++;
      return <String, Object>{'success': true, 'changed': false, 'currentBalance': 500, 'delta': 0};
    };
    final unlock = service.unlockPremiumPreview24hForCollection(collectionKey: 'featured');
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = '${backend.userId}-other'
      ..loggedIn = true
      ..coins = 9;
    response.complete(<String, dynamic>{'coins': 100, 'coinState': <String, Object>{}});
    await unlock;
    expect(callableCount, 0);
    expect(app_state.prismUser.coins, 9);
  });

  test('premium preview unlock calls the server callable and never writes coinState', () async {
    // CoinsTestFirestore has no write methods, so any client write would throw.
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    firestore.userData = <String, dynamic>{'coins': 100, 'coinState': <String, Object>{}};
    final calls = <String>[];
    Map<String, dynamic>? sent;
    backend.onCall = (name, args) async {
      calls.add(name);
      sent = args;
      return <String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 100,
        'currentBalance': 90,
        'delta': -10,
        'reason': 'premium_preview_unlock_24h',
      };
    };
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true
      ..coins = 100;
    final result = await service.unlockPremiumPreview24hForCollection(collectionKey: 'Featured');
    expect(calls, <String>['unlockPremiumPreview']);
    expect(sent?['collectionKey'], 'featured');
    expect(result.success, isTrue);
    expect(app_state.prismUser.coins, 90);
  });

  test('premium preview unlock continues after a same-account profile replacement', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final response = Completer<Map<String, dynamic>>();
    firestore.userResponse = response.future;
    var callableCount = 0;
    backend.onCall = (_, _) async {
      callableCount++;
      return <String, Object>{'success': false, 'changed': false, 'currentBalance': 100, 'delta': 0};
    };
    final unlock = service.unlockPremiumPreview24hForCollection(collectionKey: 'featured');
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true
      ..coins = 100;
    response.complete(<String, dynamic>{'coins': 100, 'coinState': <String, Object>{}});
    await unlock;
    expect(callableCount, 1);
    expect(app_state.prismUser.coins, 100);
  });

  test('a profile reload for the same account keeps the refresh', () async {
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    final response = Completer<Map<String, dynamic>>();
    firestore.userResponse = response.future;
    final pending = service.bootstrapForCurrentUser();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = backend.userId
      ..loggedIn = true
      ..coins = 100;
    response.complete(<String, dynamic>{
      'coins': 500,
      'coinState': <String, Object>{'streakDay': 5, 'firstWallpaperUploadRewarded': true},
    });
    await pending;
    expect(service.earnFlagsNotifier.value.firstUploadRewarded, isTrue);
  });

  test('late duplicate freeze response preserves a newer pending purchase', () async {
    final responses = <Completer<dynamic>>[];
    final requestIds = <String>[];
    backend.onCall = (_, parameters) {
      requestIds.add(parameters['requestId'] as String);
      final response = Completer<dynamic>();
      responses.add(response);
      return response.future;
    };
    final first = service.buyStreakFreeze();
    final duplicate = service.buyStreakFreeze();
    await Future<void>.delayed(Duration.zero);
    expect(requestIds[0], requestIds[1]);
    const result = <String, Object>{
      'success': true,
      'changed': false,
      'currentBalance': 50,
      'delta': 0,
      'streakFreezes': 1,
    };
    responses[1].complete(result);
    await duplicate;
    final next = service.buyStreakFreeze();
    await Future<void>.delayed(Duration.zero);
    responses[2].completeError(FirebaseFunctionsException(code: 'unavailable', message: 'lost reply'));
    await next;
    responses[0].complete(result);
    await first;
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingStreakFreezeRequest.${backend.userId}'), requestIds[2]);
  });

  group('pending refund retries', () {
    const queueKey = 'pendingAiRefunds';
    const refunded = <String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 90,
      'currentBalance': 100,
      'delta': 10,
    };

    Future<void> queueRefund(String id) => getIt<SettingsLocalDataSource>().set(
      queueKey,
      '[{"userId":"${app_state.prismUser.id}","transactionId":"$id","atMs":${DateTime.now().millisecondsSinceEpoch}}]',
    );

    String stored() => getIt<SettingsLocalDataSource>().get<String>(queueKey, defaultValue: '');

    tearDown(() async {
      service.pendingRetryInterval = const Duration(seconds: 30);
      await getIt<SettingsLocalDataSource>().delete(queueKey);
    });

    test('app resume retries a queued refund', () async {
      final FakeAppAnalytics recorder = FakeAppAnalytics();
      AnalyticsRuntime.instance = recorder;
      addTearDown(AnalyticsRuntime.reset);
      await queueRefund('tx-resume');
      final ids = <String>[];
      backend.onCall = (_, parameters) async {
        ids.add(parameters['transactionId'] as String);
        return refunded;
      };

      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();

      expect(ids, <String>['tx-resume']);
      expect(stored(), isEmpty);
      final AiChargeRolledBackEvent recovery = recorder.events.whereType<AiChargeRolledBackEvent>().single;
      expect(recovery.chargeTransactionId, 'tx-resume');
      expect(recovery.operationId, isNull);
    });

    test('app resume with an empty queue makes no call', () async {
      var calls = 0;
      backend.onCall = (_, _) async {
        calls++;
        return refunded;
      };

      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();

      expect(calls, 0);
    });

    test('other lifecycle changes do not retry', () async {
      await queueRefund('tx-paused');
      var calls = 0;
      backend.onCall = (_, _) async {
        calls++;
        return refunded;
      };

      service.didChangeAppLifecycleState(AppLifecycleState.paused);
      await pumpEventQueue();

      expect(calls, 0);
      expect(stored(), contains('tx-paused'));
    });

    test('a return of the network retries a queued refund', () async {
      final connectivity = _FakeConnectivity();
      getIt.registerSingleton<ConnectivityService>(connectivity);
      addTearDown(connectivity.changes.close);
      await queueRefund('tx-online');
      final ids = <String>[];
      backend.onCall = (_, parameters) async {
        ids.add(parameters['transactionId'] as String);
        return refunded;
      };
      service.startPendingRetryWatch();

      connectivity.changes.add(false);
      await pumpEventQueue();
      expect(ids, isEmpty);
      connectivity.changes.add(true);
      await pumpEventQueue();

      expect(ids, <String>['tx-online']);
      expect(stored(), isEmpty);
    });

    test('a timer retries while the queue holds a refund the network keeps refusing', () async {
      service.pendingRetryInterval = const Duration(milliseconds: 20);
      await queueRefund('tx-timer');
      var attempts = 0;
      backend.onCall = (_, _) async {
        attempts++;
        if (attempts < 3) throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
        return refunded;
      };

      service.startPendingRetryWatch();
      await service.retryPendingRefunds();
      expect(attempts, 1);
      expect(stored(), contains('tx-timer'));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(attempts, 3);
      expect(stored(), isEmpty);
    });
  });
}

class _HookStore extends InMemoryLocalStore {
  void Function(String key)? onRead;
  void Function(String key)? onWrite;
  void Function(String key)? onDelete;

  @override
  Object? get(String key) {
    onRead?.call(key);
    return super.get(key);
  }

  @override
  Future<void> set(String key, Object? value) async {
    onWrite?.call(key);
    await super.set(key, value);
  }

  @override
  Future<void> delete(String key) async {
    onDelete?.call(key);
    await super.delete(key);
  }
}
