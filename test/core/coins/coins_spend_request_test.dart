import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';

const Map<String, Object> _spent = <String, Object>{
  'success': true,
  'changed': true,
  'previousBalance': 100,
  'currentBalance': 95,
  'delta': -5,
  'transactionId': 'spend_tx',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final backend = CoinsTestBackend();
  final service = CoinsService.instance;
  final idPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  setUp(() async {
    await backend.install();
    service.balanceNotifier.value = 100;
  });
  tearDown(() async {
    app_state.prismUser.id = backend.userId;
    await getIt<SettingsLocalDataSource>().delete('pendingAiRefunds');
  });

  test('a payer refund waits for that account and retries exactly once when it signs back in', () async {
    final String payer = app_state.prismUser.id;
    final settings = getIt<SettingsLocalDataSource>();
    final calls = <Map<String, dynamic>>[];
    final callers = <String>[];
    backend.onCall = (name, parameters) async {
      expect(name, 'awardCoins');
      calls.add(parameters);
      callers.add(app_state.prismUser.id);
      return <String, Object>{..._spent, 'delta': 5, 'currentBalance': 100};
    };
    app_state.prismUser.id = 'other-account';

    final result = await service.refundSpend(
      CoinSpendAction.premiumFilter,
      sourceTag: 'test',
      transactionId: 'filter-refund',
      userId: payer,
      reason: 'premium_filter_export_failed_refund',
    );

    expect(result.changed, isFalse);
    expect(result.success, isFalse);
    expect(result.reason, 'refund_queued');
    expect(calls, isEmpty);
    final entry = (jsonDecode(settings.get<String>('pendingAiRefunds', defaultValue: '')) as List).single as Map;
    expect(entry['transactionId'], 'filter-refund');
    expect(entry['userId'], payer);
    expect(entry['action'], 'premiumFilter');
    expect(entry['reason'], 'premium_filter_export_failed_refund');
    await service.retryPendingRefunds();
    expect(calls, isEmpty);

    app_state.prismUser.id = payer;
    await service.retryPendingRefunds();
    await service.retryPendingRefunds();

    expect(calls, hasLength(1));
    expect(callers, <String>[payer]);
    expect(calls.single['action'], 'refund');
    expect(calls.single['transactionId'], 'filter-refund');
    expect(calls.single['reason'], 'premium_filter_export_failed_refund');
    expect(settings.get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a payer refund queues for the payer if the account changes during the call', () async {
    final String payer = app_state.prismUser.id;
    var calls = 0;
    backend.onCall = (name, parameters) async {
      expect(name, 'awardCoins');
      expect(app_state.prismUser.id, payer);
      calls++;
      app_state.prismUser.id = 'other-account';
      return <String, Object>{..._spent, 'delta': 5, 'currentBalance': 100};
    };

    final result = await service.refundSpend(
      CoinSpendAction.premiumFilter,
      sourceTag: 'test',
      transactionId: 'switch-during-refund',
      userId: payer,
    );

    expect(calls, 1);
    expect(result.reason, 'refund_queued');
    final stored = getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');
    final entry = (jsonDecode(stored) as List).single as Map;
    expect(entry['userId'], payer);
    expect(entry['transactionId'], 'switch-during-refund');
    expect(entry['reason'], 'refund_premiumFilter');
  });

  test('a payer refund queues retryable failures but not failed-precondition', () async {
    final String payer = app_state.prismUser.id;
    final settings = getIt<SettingsLocalDataSource>();
    backend.onCall = (name, parameters) async =>
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');

    final retryable = await service.refundSpend(
      CoinSpendAction.premiumFilter,
      sourceTag: 'test',
      transactionId: 'offline-filter-refund',
      userId: payer,
    );

    expect(retryable.reason, 'refund_queued');
    final entry = (jsonDecode(settings.get<String>('pendingAiRefunds', defaultValue: '')) as List).single as Map;
    expect(entry['userId'], payer);
    expect(entry['transactionId'], 'offline-filter-refund');
    await settings.delete('pendingAiRefunds');
    backend.onCall = (name, parameters) async =>
        throw FirebaseFunctionsException(code: 'failed-precondition', message: 'Not refundable');

    final denied = await service.refundSpend(
      CoinSpendAction.premiumFilter,
      sourceTag: 'test',
      transactionId: 'denied-filter-refund',
      userId: payer,
    );

    expect(denied.reason, 'failed-precondition');
    expect(settings.get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a premium filter spend with no reply queues its deterministic refund after both attempts', () async {
    final String payer = app_state.prismUser.id;
    final requestIds = <String>[];
    backend.onCall = (name, parameters) {
      expect(name, 'spendCoins');
      requestIds.add(parameters['requestId'] as String);
      return Future<dynamic>.error(FirebaseFunctionsException(code: 'unavailable', message: 'lost reply'));
    };

    final result = await service.spend(CoinSpendAction.premiumFilter);

    expect(requestIds, hasLength(2));
    expect(requestIds[0], requestIds[1]);
    final String expectedId = 'spend_${payer}_${requestIds.first}';
    expect(result.success, isFalse);
    expect(result.unknownOutcomeTransactionId, expectedId);
    final stored = getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');
    expect(stored, isNotEmpty);
    final entry = (jsonDecode(stored) as List).single as Map;
    expect(entry['transactionId'], expectedId);
    expect(entry['userId'], payer);
    expect(entry['action'], 'premiumFilter');
  });

  test('every spend sends a fresh requestId that fits the server pattern', () async {
    final calls = <Map<String, dynamic>>[];
    backend.onCall = (name, parameters) async {
      if (name == 'spendCoins') calls.add(parameters);
      return _spent;
    };

    await service.spend(CoinSpendAction.wallpaperDownload);
    await service.spend(CoinSpendAction.wallpaperDownload);

    expect(calls, hasLength(2));
    expect(calls[0]['requestId'], matches(idPattern));
    expect(calls[1]['requestId'], matches(idPattern));
    expect(calls[0]['requestId'], isNot(calls[1]['requestId']));
  });

  test('a lost reply is retried once with the same requestId', () async {
    final requestIds = <String>[];
    backend.onCall = (name, parameters) async {
      requestIds.add(parameters['requestId'] as String);
      if (requestIds.length == 1) throw FirebaseFunctionsException(code: 'unavailable', message: 'lost reply');
      return _spent;
    };

    final result = await service.spend(CoinSpendAction.wallpaperDownload);

    expect(requestIds, hasLength(2));
    expect(requestIds[0], requestIds[1]);
    expect(result.changed, isTrue);
    expect(result.currentBalance, 95);
  });

  test('deadline-exceeded is retried once and then gives up', () async {
    var calls = 0;
    backend.onCall = (name, parameters) {
      calls++;
      return Future<dynamic>.error(FirebaseFunctionsException(code: 'deadline-exceeded', message: 'slow'));
    };

    final result = await service.spend(CoinSpendAction.wallpaperDownload);

    expect(calls, 2);
    expect(result.success, isFalse);
    expect(result.reason, 'deadline-exceeded');
  });

  test('other errors are not retried', () async {
    var calls = 0;
    backend.onCall = (name, parameters) {
      calls++;
      return Future<dynamic>.error(FirebaseFunctionsException(code: 'permission-denied', message: 'no'));
    };

    final result = await service.spend(CoinSpendAction.wallpaperDownload);

    expect(calls, 1);
    expect(result.reason, 'permission-denied');
  });

  test('awards and refunds do not carry a requestId', () async {
    final calls = <Map<String, dynamic>>[];
    backend.onCall = (name, parameters) async {
      calls.add(parameters);
      return _spent;
    };

    await service.refundSpend(CoinSpendAction.wallpaperDownload, sourceTag: 'test', transactionId: 'tx-1');

    expect(calls.single.containsKey('requestId'), isFalse);
  });

  test('a refund that cannot reach the server is stored and retried on the next bootstrap', () async {
    backend.onCall = (name, parameters) async =>
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');

    final first = await service.rollbackAiGenerationReservation(
      AiChargeMode.coinSpend,
      reservationTransactionId: 'reservation-1',
    );
    expect(first.changed, isFalse);
    expect(
      getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''),
      contains('reservation-1'),
    );

    final refunds = <Map<String, dynamic>>[];
    backend.onCall = (name, parameters) async {
      if (name == 'awardCoins') refunds.add(parameters);
      return <String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 90,
        'currentBalance': 100,
        'delta': 10,
      };
    };
    await service.retryPendingRefunds();

    expect(refunds, hasLength(1));
    expect(refunds.single['transactionId'], 'reservation-1');
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a refund the server refuses for good is not stored', () async {
    backend.onCall = (name, parameters) async =>
        throw FirebaseFunctionsException(code: 'failed-precondition', message: 'No refundable spend.');

    await service.rollbackAiGenerationReservation(AiChargeMode.coinSpend, reservationTransactionId: 'reservation-2');

    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a spend with no reply after both attempts queues a refund for the deterministic transaction id', () async {
    final requestIds = <String>[];
    backend.onCall = (name, parameters) async {
      if (name == 'spendCoins') {
        requestIds.add(parameters['requestId'] as String);
        throw FirebaseFunctionsException(code: 'deadline-exceeded', message: 'slow');
      }
      return _spent;
    };

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    final expectedId = 'spend_${app_state.prismUser.id}_${requestIds.first}';
    expect(reservation.success, isFalse);
    expect(reservation.refundPending, isTrue);
    expect(reservation.mutation.unknownOutcomeTransactionId, expectedId);
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), contains(expectedId));
  });

  test('an uncertain first attempt followed by a definite error still queues the deterministic id', () async {
    final requestIds = <String>[];
    backend.onCall = (name, parameters) {
      requestIds.add(parameters['requestId'] as String);
      final code = requestIds.length == 1 ? 'unavailable' : 'unauthenticated';
      return Future<dynamic>.error(FirebaseFunctionsException(code: code, message: 'failed'));
    };

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    final expectedId = 'spend_${app_state.prismUser.id}_${requestIds.first}';
    expect(requestIds, hasLength(2));
    expect(reservation.mutation.reason, 'unauthenticated');
    expect(reservation.mutation.unknownOutcomeTransactionId, expectedId);
    final stored = getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');
    expect(stored, contains(expectedId));
    expect(stored, contains(app_state.prismUser.id));
  });

  test('a refund queued while a retry is in flight survives the retry', () async {
    final settings = getIt<SettingsLocalDataSource>();
    final now = DateTime.now().millisecondsSinceEpoch;
    await settings.set(
      'pendingAiRefunds',
      '[{"userId":"${app_state.prismUser.id}","transactionId":"tx-a","atMs":$now}]',
    );
    final gate = Completer<void>();
    backend.onCall = (name, parameters) async {
      if (parameters['transactionId'] == 'tx-b') {
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      }
      await gate.future;
      return <String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 90,
        'currentBalance': 100,
        'delta': 10,
      };
    };

    final retry = service.retryPendingRefunds();
    await Future<void>.delayed(Duration.zero);
    final failedB = await service.rollbackAiGenerationReservation(
      AiChargeMode.coinSpend,
      reservationTransactionId: 'tx-b',
    );
    expect(failedB.changed, isFalse);
    gate.complete();
    await retry;

    final stored = settings.get<String>('pendingAiRefunds', defaultValue: '');
    expect(stored, contains('tx-b'));
    expect(stored, isNot(contains('tx-a')));
  });

  test('an account switch after a lost first reply never retries the debit on the new account', () async {
    final accountA = app_state.prismUser.id;
    final requestIds = <String>[];
    backend.onCall = (name, parameters) async {
      if (name == 'spendCoins') {
        requestIds.add(parameters['requestId'] as String);
        app_state.prismUser.id = 'user-b';
        throw FirebaseFunctionsException(code: 'unavailable', message: 'lost reply');
      }
      return _spent;
    };

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    final expectedId = 'spend_${accountA}_${requestIds.single}';
    expect(requestIds, hasLength(1));
    expect(reservation.refundPending, isTrue);
    expect(reservation.mutation.unknownOutcomeTransactionId, expectedId);
    final stored = getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');
    expect(stored, contains(expectedId));
    expect(stored, contains('"userId":"$accountA"'));

    final refunds = <Map<String, dynamic>>[];
    backend.onCall = (name, parameters) async {
      refunds.add(parameters);
      return <String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 90,
        'currentBalance': 100,
        'delta': 10,
      };
    };
    await service.retryPendingRefunds();
    expect(refunds, isEmpty);

    app_state.prismUser.id = accountA;
    await service.retryPendingRefunds();
    expect(refunds.single['transactionId'], expectedId);
  });

  test('a debit that succeeds after an account switch is queued for a refund under the original account', () async {
    final accountA = app_state.prismUser.id;
    backend.onCall = (name, parameters) async {
      app_state.prismUser.id = 'user-b';
      return _spent;
    };

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    expect(reservation.success, isFalse);
    expect(reservation.refundPending, isTrue);
    expect(reservation.mutation.unknownOutcomeTransactionId, startsWith('spend_${accountA}_'));
    expect(
      getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''),
      contains('"userId":"$accountA"'),
    );
  });

  test(
    'an account switch during a refund retry stops the retry and keeps every refund it did not see settle',
    () async {
      final accountA = app_state.prismUser.id;
      final settings = getIt<SettingsLocalDataSource>();
      final now = DateTime.now().millisecondsSinceEpoch;
      await settings.set(
        'pendingAiRefunds',
        '[{"userId":"$accountA","transactionId":"tx-1","atMs":$now},'
            '{"userId":"$accountA","transactionId":"tx-2","atMs":$now}]',
      );
      final refunded = <String>[];
      backend.onCall = (name, parameters) async {
        refunded.add(parameters['transactionId'] as String);
        app_state.prismUser.id = 'user-b';
        return <String, Object>{
          'success': true,
          'changed': true,
          'previousBalance': 90,
          'currentBalance': 100,
          'delta': 10,
        };
      };

      await service.retryPendingRefunds();

      expect(refunded, <String>['tx-1']);
      final stored = settings.get<String>('pendingAiRefunds', defaultValue: '');
      expect(stored, contains('tx-1'));
      expect(stored, contains('tx-2'));
    },
  );

  test('a definite spend failure does not queue a refund', () async {
    backend.onCall = (name, parameters) async =>
        throw FirebaseFunctionsException(code: 'permission-denied', message: 'no');

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    expect(reservation.refundPending, isFalse);
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a queued refund for a debit that never committed is dropped on retry', () async {
    backend.onCall = (name, parameters) {
      final code = name == 'spendCoins' ? 'unavailable' : 'failed-precondition';
      return Future<dynamic>.error(FirebaseFunctionsException(code: code, message: 'refused'));
    };
    await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isNotEmpty);

    await service.retryPendingRefunds();

    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a queued refund for a debit that committed is refunded on retry', () async {
    var refundedId = '';
    backend.onCall = (name, parameters) async {
      if (name == 'spendCoins') throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      refundedId = parameters['transactionId'] as String;
      return <String, Object>{
        'success': true,
        'changed': true,
        'previousBalance': 90,
        'currentBalance': 100,
        'delta': 10,
      };
    };
    await service.reserveForAiGeneration(qualityTier: AiQualityTier.fast);

    await service.retryPendingRefunds();

    expect(refundedId, startsWith('spend_${app_state.prismUser.id}_'));
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a successful rollback reports the balance change and stores nothing', () async {
    backend.onCall = (name, parameters) async => <String, Object>{
      'success': true,
      'changed': true,
      'previousBalance': 90,
      'currentBalance': 100,
      'delta': 10,
    };

    final refund = await service.rollbackAiGenerationReservation(
      AiChargeMode.coinSpend,
      reservationTransactionId: 'reservation-3',
    );

    expect(refund.changed, isTrue);
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('a stored AI refund older than the 24 hour server window is dropped without a call', () async {
    final settings = getIt<SettingsLocalDataSource>();
    final old = DateTime.now().subtract(const Duration(hours: 24, minutes: 1)).millisecondsSinceEpoch;
    await settings.set(
      'pendingAiRefunds',
      '[{"userId":"${app_state.prismUser.id}","transactionId":"old-tx","atMs":$old}]',
    );
    var calls = 0;
    backend.onCall = (name, parameters) async {
      calls++;
      return _spent;
    };

    await service.retryPendingRefunds();

    expect(calls, 0);
    expect(settings.get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
  });

  test('reserveForAiGeneration sends the tier and records the charge the server made', () async {
    final calls = <Map<String, dynamic>>[];
    backend.onCall = (name, parameters) async {
      calls.add(parameters);
      return <String, Object>{..._spent, 'currentBalance': 50, 'delta': -50};
    };

    final reservation = await service.reserveForAiGeneration(qualityTier: AiQualityTier.quality);

    expect(calls.single['qualityTier'], 'quality');
    expect(calls.single.containsKey('amount'), isFalse);
    expect(calls.single['pricingVersion'], 2);
    expect(reservation.coinsSpent, 50);
  });
}
