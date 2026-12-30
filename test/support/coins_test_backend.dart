import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_snapshot_store.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'in_memory_local_store.dart';
import 'test_firebase_auth.dart';

class CoinsTestBackend {
  Future<dynamic> Function(String name, Map<String, dynamic> parameters) onCall = (_, _) async => claimPayload;
  Completer<void>? callStarted;

  /// The timeout in milliseconds of the latest call of each function, as the plugin sent it.
  final Map<String, int> timeoutsMs = <String, int>{};
  final Map<String, ({bool premium, int coins})> originalAssets = {};
  final List<Map<String, dynamic>> originalCalls = [];
  final Map<String, Map<String, dynamic>> _originalReceipts = {};
  int originalBalance = 100;
  int originalGrace = 0;
  bool originalPro = false;
  bool originalPass = false;
  bool originalAuthenticated = true;
  int originalDebits = 0;

  Map<String, dynamic> resolveOriginal(Map<String, dynamic> input) {
    originalCalls.add(input);
    if (!originalAuthenticated) throw FirebaseFunctionsException(code: 'unauthenticated', message: 'Sign in');
    final assetId = input['assetId'];
    final asset = originalAssets[assetId];
    if (asset == null) throw FirebaseFunctionsException(code: 'not-found', message: 'Missing asset');
    final requestId = input['requestId'];
    if (requestId is! String || requestId.isEmpty || input['action'] != 'download') {
      throw FirebaseFunctionsException(code: 'invalid-argument', message: 'Invalid action');
    }
    final key = '$userId:$assetId:$requestId';
    final previous = _originalReceipts[key];
    final cost =
        previous != null || originalPro || (asset.premium && originalPass) || (!asset.premium && originalGrace > 0)
        ? 0
        : asset.coins;
    if (input['mode'] == 'quote') {
      return {
        'status': 'quoted',
        'assetId': assetId,
        'action': 'download',
        'generation': '1',
        'requiredCoins': cost,
        'currentBalance': originalBalance,
        'basis': cost == 0 ? 'entitlement' : 'coins',
      };
    }
    if (previous != null) return previous;
    if (input['maxCoins'] is num && cost > (input['maxCoins'] as num)) {
      return {'status': 'price_changed', 'requiredCoins': cost, 'currentBalance': originalBalance};
    }
    if (originalBalance < cost) {
      return {'status': 'insufficient_balance', 'requiredCoins': cost, 'currentBalance': originalBalance};
    }
    originalBalance -= cost;
    if (cost > 0) originalDebits++;
    if (!asset.premium && !originalPro && originalGrace > 0) originalGrace--;
    final grant = <String, dynamic>{
      'status': 'granted',
      'url': 'https://signed.test/$assetId',
      'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      'generation': '1',
      'transactionId': 'original:$key',
      'currentBalance': originalBalance,
      'chargedCoins': cost,
      'basis': cost == 0 ? 'entitlement' : 'coins',
    };
    _originalReceipts[key] = grant;
    return grant;
  }

  static const Map<String, Object> claimPayload = <String, Object>{
    'claimed': true,
    'alreadyClaimedToday': false,
    'streakDay': 3,
    'streakCount': 3,
    'dailyReward': 8,
    'totalReward': 8,
    'newBalance': 108,
    'todayLocalKey': '2026-09-30',
  };

  static int _installs = 0;

  /// A fresh signed-in user per install, so per-user state in the CoinsService singleton never leaks between tests.
  late String userId;

  Future<void> install() async {
    originalAssets.clear();
    originalCalls.clear();
    _originalReceipts.clear();
    originalBalance = 100;
    originalGrace = 0;
    originalPro = false;
    originalPass = false;
    originalAuthenticated = true;
    originalDebits = 0;
    CoinsService.instance.setEconomySnapshotStoreForTest(EconomySnapshotStore(store: _MemoryCoinsSnapshotStore()));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.firebase_core_platform_interface.FirebaseCoreHostApi.initializeCore',
        _FirebaseCoreTestCodec(),
      ),
      (_) async => <Object?>[
        <Object?>[
          (
            130,
            <Object?>[
              '[DEFAULT]',
              (
                129,
                <Object?>[
                  'test-api-key',
                  'test-app-id',
                  'test-sender',
                  'test-project',
                  ...List<Object?>.filled(10, null),
                ],
              ),
              true,
              <String, Object?>{},
            ],
          ),
        ],
      ],
    );
    messenger.setMockDecodedMessageHandler<Object?>(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
        StandardMessageCodec(),
      ),
      (message) async {
        final arguments = Map<String, dynamic>.from((message! as List<Object?>).first! as Map<Object?, Object?>);
        try {
          final Completer<void>? started = callStarted;
          if (started != null && !started.isCompleted) started.complete();
          timeoutsMs[arguments['functionName'] as String] = arguments['timeout'] as int;
          final parameters = Map<String, dynamic>.from(arguments['parameters'] as Map<Object?, Object?>);
          if (arguments['functionName'] == 'resolveOriginalAccess' && originalAssets.isNotEmpty) {
            return <Object?>[resolveOriginal(parameters)];
          }
          return <Object?>[
            await onCall(
              arguments['functionName'] as String,
              Map<String, dynamic>.from(arguments['parameters'] as Map<Object?, Object?>),
            ),
          ];
        } on FirebaseFunctionsException catch (error) {
          return <Object?>[
            error.code,
            error.message,
            <String, Object?>{'code': error.code, 'message': error.message, 'additionalData': error.details},
          ];
        }
      },
    );
    await Firebase.initializeApp();
    if (!getIt.isRegistered<SettingsLocalDataSource>()) {
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    }
    userId = 'user-${++_installs}';
    await TestFirebaseAuth.instance.install(userId);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = userId
      ..loggedIn = true
      ..coins = 100;
  }
}

class _MemoryCoinsSnapshotStore extends DurableJsonStore {
  _MemoryCoinsSnapshotStore() : super('coins_test_memory');

  final Map<String, Map<String, Object?>> _records = <String, Map<String, Object?>>{};

  Map<String, Object?> _copy(Map<String, Object?> value) =>
      (jsonDecode(jsonEncode(value))! as Map).cast<String, Object?>();

  @override
  Future<Map<String, Object?>?> read(String key) async {
    final Map<String, Object?>? value = _records[key];
    return value == null ? null : _copy(value);
  }

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async => _records.map(
    (String key, Map<String, Object?> value) => MapEntry<String, Map<String, Object?>>(key, _copy(value)),
  );

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    _records[key] = _copy(value);
  }

  @override
  Future<void> delete(String key) async {
    _records.remove(key);
  }

  @override
  Future<void> clear() async {
    _records.clear();
  }
}

class _FirebaseCoreTestCodec extends StandardMessageCodec {
  const _FirebaseCoreTestCodec();

  // Firebase core's native Pigeon response uses tags 129 (options) and 130 (app).
  @override
  void writeValue(WriteBuffer buffer, Object? value) {
    if (value case (final int tag, final List<Object?> fields)) {
      buffer.putUint8(tag);
      super.writeValue(buffer, fields);
    } else {
      super.writeValue(buffer, value);
    }
  }
}

class CoinsTestFirestore extends Fake implements FirestoreClient {
  Map<String, dynamic> userData = <String, dynamic>{};

  /// Docs other than the user doc, keyed `collection/id`. A key missing here reads [userData].
  Map<String, Map<String, dynamic>> docs = <String, Map<String, dynamic>>{};
  Future<Map<String, dynamic>>? userResponse;
  Future<Map<String, dynamic>?>? privateEconomyResponse;
  final Completer<void> privateEconomyReadStarted = Completer<void>();
  Object? privateEconomyError;
  List<Map<String, dynamic>> transactions = <Map<String, dynamic>>[];
  int getByIdCalls = 0;

  /// Reads of the root user doc only, not the private economy doc.
  int userDocReads = 0;
  int privateEconomyServerReads = 0;
  int queries = 0;
  int? dedupeWindowMs;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    getByIdCalls++;
    if (collection == 'usersv2') userDocReads++;
    final Map<String, dynamic>? doc = docs['$collection/$id'];
    if (doc != null) return map(doc, id);
    return map(userResponse == null ? userData : await userResponse!, id);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    queries++;
    dedupeWindowMs = spec.dedupeWindowMs;
    return transactions.map((row) => map(row, row['id'] as String)).toList();
  }

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic>, String) map,
  ) async* {
    final Object? error = privateEconomyError;
    if (error != null) throw error;
    final String collection = spec.collection;
    if (collection.contains('/private')) {
      privateEconomyServerReads++;
      if (!privateEconomyReadStarted.isCompleted) privateEconomyReadStarted.complete();
      final Map<String, dynamic>? data = privateEconomyResponse != null
          ? await privateEconomyResponse
          : docs['$collection/economy'];
      yield (items: <T>[if (data != null) map(data, 'economy')], isFromCache: false);
      return;
    }
    if (collection == 'economyConfig') {
      final Map<String, dynamic>? data = docs['economyConfig/current'];
      yield (items: <T>[if (data != null) map(data, 'current')], isFromCache: false);
      return;
    }
    yield (items: <T>[], isFromCache: false);
  }
}

/// Answers the server read that confirms a debt.
class ServerBalanceFirestore extends CoinsTestFirestore implements FirestoreUnaryServerReader {
  ServerBalanceFirestore(int coins) {
    userData = <String, dynamic>{'coins': coins};
  }

  @override
  Future<T?> getByIdUnaryServer<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
  }) => getById(collection, id, map, sourceTag: sourceTag);
}

/// Opts into the tracked client's completed-document reuse for root read regressions.
class CoinsCachedTestFirestore extends CoinsTestFirestore {
  final Map<(String, String), ({DateTime at, Map<String, Object?> data})> _completedReads = {};

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, Object?>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    final (String, String) key = (collection, id);
    final cached = _completedReads[key];
    if (cached != null && cacheWindow != null && DateTime.now().difference(cached.at) <= cacheWindow) {
      return map(cached.data, id);
    }
    return super.getById<T>(collection, id, (data, docId) {
      final Map<String, Object?> snapshot = Map<String, Object?>.of(data);
      _completedReads[key] = (at: DateTime.now(), data: snapshot);
      return map(snapshot, docId);
    }, sourceTag: sourceTag);
  }
}
