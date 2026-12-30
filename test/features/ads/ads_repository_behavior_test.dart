import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/ads/biz/coin_gate_port.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/ads/data/ad_sdk.dart';
import 'package:Prism/features/ads/data/repositories/ads_repository_impl.dart';
import 'package:Prism/features/ads/domain/entities/ads_entity.dart';
import 'package:Prism/features/ads/domain/entities/rewarded_session.dart';
import 'package:Prism/features/ads/domain/repositories/ads_repository.dart';
import 'package:Prism/logger/app_logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart' show AdMessageCodec;
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/wait_for_real_io.dart';

class _ThrowingConsent extends AdConsent {
  @override
  Future<bool> ensure() async => throw StateError('consent unavailable');
}

/// Holds each delete until [release] completes, like a slow disk.
class _SlowDeleteSettings implements SettingsLocalDataSource {
  _SlowDeleteSettings(this._inner);

  final SettingsLocalDataSource _inner;
  final Completer<void> release = Completer<void>();

  @override
  bool get isOpen => _inner.isOpen;
  @override
  T get<T>(String key, {T? defaultValue, bool hasDefault = false}) =>
      _inner.get<T>(key, defaultValue: defaultValue, hasDefault: hasDefault);
  @override
  Future<void> set(String key, Object? value) => _inner.set(key, value);
  @override
  Future<void> delete(String key) async {
    await release.future;
    await _inner.delete(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = 'plugins.flutter.io/google_mobile_ads';
  late AdConsent originalConsent;
  late FakeAppAnalytics analytics;
  late AdsRepositoryImpl repository;
  late List<String> nativeMethods;
  late List<int> loadIds;
  late List<int> disposedIds;
  late bool throwLoad;
  final codec = StandardMethodCodec(AdMessageCodec());

  Future<void> adEvent(int id, String event, {LoadAdError? error, RewardItem? reward}) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      channel,
      codec.encodeMethodCall(
        MethodCall('onAdEvent', <String, Object?>{
          'adId': id,
          'eventName': event,
          if (error != null) 'loadAdError': error,
          if (reward != null) 'rewardItem': reward,
        }),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  void consent(bool granted) {
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => granted,
    );
  }

  setUp(() {
    AdSdk.resetForTesting();
    originalConsent = AdConsent.instance;
    consent(true);
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    repository = AdsRepositoryImpl();
    nativeMethods = [];
    loadIds = [];
    disposedIds = [];
    throwLoad = false;
    InMemoryLogSink.instance.clear();
    messenger.setMockMessageHandler(channel, (ByteData? message) async {
      final call = codec.decodeMethodCall(message);
      final method = call.method;
      nativeMethods.add(method);
      if (method == 'loadRewardedAd') {
        loadIds.add((call.arguments as Map)['adId'] as int);
        if (throwLoad) return codec.encodeErrorEnvelope(code: 'native_load_failed');
      }
      if (method == 'disposeAd') disposedIds.add((call.arguments as Map)['adId'] as int);
      if (method == 'MobileAds#initialize') return Completer<ByteData?>().future;
      return const StandardMethodCodec().encodeSuccessEnvelope(null);
    });
  });

  tearDown(() {
    messenger.setMockMessageHandler(channel, null);
    AdConsent.instance = originalConsent;
    AnalyticsRuntime.reset();
  });

  testWidgets('refused consent returns a failed state without requesting an ad', (tester) async {
    consent(false);
    final result = await repository.createRewardedAd();
    expect(result.isSuccess, true);
    expect(result.data?.failureReason, AdFailureReason.consent);
    expect(result.data?.adFailed, true);
    expect(result.data?.loadingAd, false);
    expect(result.data?.adLoaded, false);
    expect(nativeMethods, isEmpty);
    expect(
      analytics.events.whereType<AdLoadResultEvent>().single.toWireParameters(),
      allOf(containsPair('result', 'failed'), containsPair('reason', 'consent')),
    );
  });

  testWidgets('rewarded request waits for tracking before initializing or loading', (tester) async {
    final tracking = Completer<bool>();
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      requestTracking: () => tracking.future,
      canRequestAds: () async => true,
    );

    final pending = repository.createRewardedAd();
    await tester.pump();
    expect(nativeMethods, isEmpty);
    expect(loadIds, isEmpty);

    tracking.complete(true);
    await tester.pump();
    expect(nativeMethods, contains('MobileAds#initialize'));
    expect(loadIds, hasLength(1));
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    expect((await pending).data?.adLoaded, isTrue);
    expect(loadIds, [id]);
  });

  testWidgets('failed tracking blocks ads and a later tracking retry can load', (tester) async {
    int trackingAttempts = 0;
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      requestTracking: () async {
        trackingAttempts++;
        if (trackingAttempts == 1) throw StateError('tracking unavailable');
        return true;
      },
      canRequestAds: () async => true,
    );

    Result<AdsEntity>? denied;
    repository.createRewardedAd().then((result) => denied = result);
    await tester.pump();
    expect(denied?.data?.failureReason, AdFailureReason.consent);
    expect(nativeMethods, isEmpty);
    expect(loadIds, isEmpty);

    final pending = repository.createRewardedAd();
    await tester.pump();
    expect(trackingAttempts, 2);
    expect(nativeMethods, contains('MobileAds#initialize'));
    expect(loadIds, hasLength(1));
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    expect((await pending).data?.adLoaded, isTrue);
    expect(loadIds, [id]);
  });

  testWidgets('showing without a loaded ad returns a validation failure', (tester) async {
    final result = await repository.showRewardedAd();
    expect(result.isFailure, true);
    expect(result.failure, isA<ValidationFailure>());
    expect(result.failure?.message, 'Rewarded ad is not loaded');
    expect(
      analytics.events.whereType<AdShowResultEvent>().single.toWireParameters(),
      allOf(containsPair('result', 'failed'), containsPair('reason', 'not_loaded')),
    );
  });

  testWidgets('concurrent preloads share the final loaded result', (tester) async {
    final first = repository.createRewardedAd();
    final second = repository.createRewardedAd();
    expect(identical(first, second), isTrue);
    await tester.pump();
    expect(loadIds, hasLength(1));
    await adEvent(loadIds.single, 'onAdLoaded');
    expect((await first).data?.adLoaded, isTrue);
    expect((await second).data?.adLoaded, isTrue);
  });

  testWidgets('signed-in show configures SSV on the exact ad before showing', (tester) async {
    final owner = app_state.prismUser;
    await CoinsTestBackend().install();
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    final loaded = repository.prepareSession(
      RewardedSession(
        sessionId: 'session',
        userId: app_state.prismUser.id,
        customData: 'token',
        adUnitId: 'server-unit',
        watchId: 'watch',
        rewardCoins: 10,
        adsRemaining: 3,
        placement: 'download',
        callbackBeforeMs: DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
        showBeforeMs: DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
      ),
    );
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await loaded;
    final shown = repository.showRewardedAd();
    await tester.pump();
    expect(nativeMethods.indexOf('setServerSideVerificationOptions'), greaterThanOrEqualTo(0));
    expect(
      nativeMethods.indexOf('setServerSideVerificationOptions'),
      lessThan(nativeMethods.indexOf('showAdWithoutView')),
    );
    await adEvent(id, 'onAdDismissedFullScreenContent');
    await shown;
  });

  testWidgets('fullscreen show records spacing even without an impression callback', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final loaded = repository.createRewardedAd();
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await loaded;
    final shown = repository.showRewardedAd();
    await tester.pump();
    final before = DateTime.now();
    await adEvent(id, 'onAdShowedFullScreenContent');
    await tester.pump();
    expect((await AdExperimentService.instance.lastFullscreen())!.isBefore(before), isFalse);
    await adEvent(id, 'onAdDismissedFullScreenContent');
    await shown;
  });

  testWidgets('late SDK reward after both old timeouts waits for dismissal and disposes once', (tester) async {
    final loaded = repository.createRewardedAd();
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await loaded;
    Result<AdsEntity>? result;
    repository.showRewardedAd().then((value) => result = value);
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));
    expect(result, isNull);
    expect(disposedIds, isNot(contains(id)));
    expect((await repository.showRewardedAd()).isFailure, isTrue);
    await adEvent(id, 'onRewardedAdUserEarnedReward', reward: RewardItem(10, 'coins'));
    expect(result, isNull);
    await adEvent(id, 'onAdDismissedFullScreenContent');
    await tester.pump();
    expect(result?.data?.rewardEarned, isTrue);
    expect(disposedIds.where((value) => value == id), hasLength(1));
  });

  testWidgets('UI pending at 60 seconds retains fullscreen ownership and late verified reward', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    getIt.registerSingleton<AdsRepository>(repository);
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    bool verified = false;
    int begins = 0;
    backend.onCall = (name, parameters) async {
      if (name == 'beginRewardedSession') {
        begins++;
        return {
          'version': 1,
          'status': 'reserved',
          'sessionId': 'session',
          'userId': app_state.prismUser.id,
          'customData': 'token',
          'adUnitId': 'server-unit',
          'rewardCoins': 7,
          'adsRemaining': 3,
          'showBeforeMs': DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch,
        };
      }
      expectSync(name, 'getRewardedSession');
      return {
        'version': 1,
        'sessionId': 'session',
        'status': verified ? 'settled' : 'reserved',
        'rewardCoins': 7,
        'currentBalance': verified ? 107 : 100,
        'adsRemaining': 3,
      };
    };
    final quotes = <int>[];
    final port = AppCoinGatePort(
      () => throw StateError('No UI bloc should be required'),
      confirmRewardQuote: (coins) async {
        quotes.add(coins);
        return true;
      },
    );
    CoinMutationResult? uiResult;
    port.watchVerifiedReward('download').then((value) => uiResult = value);
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await tester.pump();
    expect(nativeMethods, contains('showAdWithoutView'));
    expect(quotes, [7]);
    await tester.pump(const Duration(seconds: 61));
    expect(uiResult?.reason, 'reward_pending');
    expect(uiResult?.unknownOutcomeTransactionId, 'session');
    CoinMutationResult? late;
    port.awaitPendingReward(uiResult!, isActive: () => true).then((value) => late = value);
    bool active = true;
    CoinMutationResult? left;
    port.awaitPendingReward(uiResult!, isActive: () => active).then((value) => left = value);
    active = false;
    await tester.pump(const Duration(seconds: 3));
    expect(left?.reason, 'reward_pending', reason: 'leaving the page ends the wait while the ad is still open');
    expect(late, isNull);
    expect((await port.watchVerifiedReward('another')).reason, 'reward_pending');
    expect(begins, 1);
    expect(disposedIds, isNot(contains(id)));
    await adEvent(id, 'onRewardedAdUserEarnedReward', reward: RewardItem(7, 'coins'));
    await tester.pump();
    expect(CoinsService.instance.balanceNotifier.value, 100);
    verified = true;
    await adEvent(id, 'onAdDismissedFullScreenContent');
    await tester.pump();
    expect(CoinsService.instance.balanceNotifier.value, 107);
    expect(CoinsService.instance.confirmedRewardCoins('session'), 7);
    expect(disposedIds.where((value) => value == id), hasLength(1));
    await tester.pump(const Duration(seconds: 3));
    expect(late?.changed, isTrue, reason: 'an ad longer than 60 seconds still finishes the waiting action');
    expect(late?.delta, 7);
  });

  testWidgets('an ad closed early after 60 seconds ends the wait at once, with no reward', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    getIt.registerSingleton<AdsRepository>(repository);
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (name, _) async => <String, dynamic>{
      'version': 1,
      'status': 'reserved',
      'sessionId': 'closed-early',
      'userId': app_state.prismUser.id,
      'customData': 'token',
      'adUnitId': 'server-unit',
      'rewardCoins': 7,
      'adsRemaining': 3,
      'currentBalance': 100,
      'showBeforeMs': DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch,
    };
    final port = AppCoinGatePort(() => throw StateError('No UI bloc'), confirmRewardQuote: (_) async => true);
    CoinMutationResult? watched;
    port.watchVerifiedReward('download').then((value) => watched = value);
    await tester.pump();
    await adEvent(loadIds.single, 'onAdLoaded');
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));
    CoinMutationResult? late;
    port.awaitPendingReward(watched!, isActive: () => true).then((value) => late = value);
    await adEvent(loadIds.single, 'onAdDismissedFullScreenContent');
    await waitForRealIo(tester, () => late != null, reason: 'early close');
    expect(late?.changed, isFalse);
    expect(late?.reason, 'ad_not_completed');
    await tester.pump(const Duration(seconds: 3));
    // The reservation keeps the retry timer alive until it is gone.
    await tester.runAsync(() async {
      await getIt<SettingsLocalDataSource>().delete('verifiedRewardSession_v1.${app_state.prismUser.id}');
      CoinsService.instance.startPendingRetryWatch();
    });
  });

  testWidgets('delayed SSV settlement after dismissal completes the verified watch', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    getIt.registerSingleton<AdsRepository>(repository);
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    bool verified = false;
    int begins = 0;
    backend.onCall = (name, parameters) async {
      if (name == 'beginRewardedSession') {
        begins++;
        return {
          'version': 1,
          'status': 'reserved',
          'sessionId': 'session',
          'userId': app_state.prismUser.id,
          'customData': 'token',
          'adUnitId': 'server-unit',
          'rewardCoins': 7,
          'adsRemaining': 3,
          'showBeforeMs': DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch,
        };
      }
      expectSync(name, 'getRewardedSession');
      return {
        'version': 1,
        'sessionId': 'session',
        'status': verified ? 'settled' : 'reserved',
        'rewardCoins': 7,
        'currentBalance': verified ? 107 : 100,
        'adsRemaining': 3,
      };
    };
    final quotes = <int>[];
    final port = AppCoinGatePort(
      () => throw StateError('No UI bloc should be required'),
      confirmRewardQuote: (coins) async {
        quotes.add(coins);
        return true;
      },
    );
    CoinMutationResult? uiResult;
    port.watchVerifiedReward('download').then((value) => uiResult = value);
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await tester.pump();
    expect(nativeMethods, contains('showAdWithoutView'));
    expect(quotes, [7]);
    await adEvent(id, 'onRewardedAdUserEarnedReward', reward: RewardItem(7, 'coins'));
    await adEvent(id, 'onAdDismissedFullScreenContent');
    await tester.pump();
    expect(uiResult, isNull);
    verified = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await waitForRealIo(
      tester,
      () => uiResult != null,
      reason: 'delayed signed reward',
      pumpDuration: const Duration(milliseconds: 100),
    );
    expect(begins, 1);
    expect(uiResult?.changed, isTrue);
    expect(uiResult?.delta, 7);
    expect(CoinsService.instance.balanceNotifier.value, 107);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('changed reward quote must be accepted before loading and a declined reservation can be reused', (
    tester,
  ) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    int begins = 0;
    backend.onCall = (name, parameters) async {
      if (name == 'getRewardedSession') {
        return {
          'version': 1,
          'sessionId': 'session',
          'status': 'reserved',
          'rewardCoins': 7,
          'currentBalance': 100,
          'adsRemaining': 3,
        };
      }
      begins++;
      return {
        'version': 1,
        'status': 'reserved',
        'sessionId': 'session',
        'userId': app_state.prismUser.id,
        'customData': 'token',
        'adUnitId': 'server-unit',
        'rewardCoins': 7,
        'adsRemaining': 3,
        'showBeforeMs': DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      };
    };
    final quotes = <int>[];
    final port = AppCoinGatePort(
      () => throw StateError('No UI bloc should be required'),
      confirmRewardQuote: (coins) async {
        quotes.add(coins);
        return false;
      },
    );
    expect((await port.watchVerifiedReward('download')).reason, 'reward_quote_cancelled');
    expect((await port.watchVerifiedReward('download')).reason, 'reward_quote_cancelled');
    expect(begins, 1);
    expect(quotes, [7, 7]);
    expect(loadIds, isEmpty);
    expect(nativeMethods, isNot(contains('showAdWithoutView')));
    await getIt<SettingsLocalDataSource>().delete('verifiedRewardSession_v1.${app_state.prismUser.id}');
    await CoinsService.instance.reconcileRewardedSession();
  });

  testWidgets('privacy invalidation during final consent query prevents native show', (tester) async {
    final finalConsent = Completer<bool>();
    int queries = 0;
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => ++queries == 4 ? finalConsent.future : true,
      showPrivacyOptions: () async {},
    );
    repository = AdsRepositoryImpl();
    final loaded = repository.createRewardedAd();
    await tester.pump();
    await adEvent(loadIds.single, 'onAdLoaded');
    await loaded;
    final showing = repository.showRewardedAd();
    await tester.pump();
    expect(queries, 4);
    await AdConsent.instance.showPrivacyOptions();
    finalConsent.complete(true);
    expect((await showing).isFailure, isTrue);
    expect(nativeMethods, isNot(contains('showAdWithoutView')));
  });

  testWidgets('privacy choices invalidate loaded ads and successful consent cache', (tester) async {
    bool allowed = true;
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => allowed,
      showPrivacyOptions: () async {
        allowed = false;
      },
    );
    repository = AdsRepositoryImpl();
    final loaded = repository.createRewardedAd();
    await tester.pump();
    final id = loadIds.single;
    await adEvent(id, 'onAdLoaded');
    await loaded;
    await AdConsent.instance.showPrivacyOptions();
    expect(await AdConsent.instance.ensure(), isFalse);
    expect((await repository.showRewardedAd()).isFailure, isTrue);
    expect(disposedIds, contains(id));
    expect(nativeMethods, isNot(contains('showAdWithoutView')));
  });

  testWidgets('a native load that never answers times out and clears its loading state', (tester) async {
    Result<AdsEntity>? result;
    repository.createRewardedAd().then((value) => result = value);
    await tester.pump();
    expect(nativeMethods, contains('loadRewardedAd'));
    await tester.pump(const Duration(seconds: 29));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(result?.failure, isA<NetworkFailure>());
    expect(result?.failure?.message, 'Timed out while loading rewarded ad');
    expect(
      analytics.events.whereType<AdLoadResultEvent>().single.toWireParameters(),
      allOf(containsPair('result', 'failed'), containsPair('reason', 'timeout')),
    );
    consent(false);
    final retry = await repository.createRewardedAd();
    expect(retry.data?.loadingAd, false);
    expect(retry.data?.adLoaded, false);
    expect(retry.data?.adFailed, true);
    expect(retry.data?.failureReason, AdFailureReason.consent);
    expect(nativeMethods.where((method) => method == 'loadRewardedAd').length, 1);
  });

  testWidgets('timed-out consent cannot start a native load after a newer refused request', (tester) async {
    final gate = Completer<bool>();
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () => gate.future,
    );
    Result<AdsEntity>? first;
    repository.createRewardedAd().then((value) => first = value);
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(first?.failure, isA<NetworkFailure>());
    consent(false);
    expect((await repository.createRewardedAd()).data?.failureReason, AdFailureReason.consent);
    gate.complete(true);
    await tester.pump();
    expect(loadIds, isEmpty);
    expect(analytics.events.whereType<AdLoadResultEvent>().length, 2);
  });

  testWidgets('a late loaded ad is disposed and cannot replace a newer loaded ad', (tester) async {
    repository.createRewardedAd();
    await tester.pump();
    final oldId = loadIds.single;
    await tester.pump(const Duration(seconds: 30));
    final second = repository.createRewardedAd();
    await tester.pump();
    final currentId = loadIds.last;
    await adEvent(currentId, 'onAdLoaded');
    expect((await second).data?.adLoaded, isTrue);
    await adEvent(oldId, 'onAdLoaded');
    await tester.pump();
    expect(disposedIds, contains(oldId));
    expect(disposedIds, isNot(contains(currentId)));
    expect(analytics.events.whereType<AdLoadResultEvent>().length, 2);
  });

  testWidgets('a retry scheduled near the deadline cannot load after timeout', (tester) async {
    repository.createRewardedAd();
    await tester.pump();
    await tester.pump(const Duration(seconds: 29));
    await adEvent(loadIds.single, 'onAdFailedToLoad', error: LoadAdError(0, 'test', 'internal', null));
    await tester.pump(const Duration(seconds: 1));
    consent(false);
    await repository.createRewardedAd();
    await tester.pump(const Duration(seconds: 2));
    expect(loadIds.length, 1);
  });

  testWidgets('each logical request gets a fresh retry budget for retryable errors', (tester) async {
    for (int request = 0; request < 2; request++) {
      final pending = repository.createRewardedAd();
      await tester.pump();
      for (int attempt = 0; attempt < 4; attempt++) {
        await adEvent(loadIds.last, 'onAdFailedToLoad', error: LoadAdError(0, 'test', 'internal', null));
        await tester.pump(const Duration(seconds: 2));
      }
      expect((await pending).data?.adFailed, isTrue);
      expect(loadIds.length, (request + 1) * 4);
    }
  });

  testWidgets('only the final SDK failure warns with its domain, code and message', (tester) async {
    final pending = repository.createRewardedAd();
    await tester.pump();
    for (int attempt = 0; attempt < 3; attempt++) {
      await adEvent(
        loadIds.last,
        'onAdFailedToLoad',
        error: LoadAdError(0, 'com.google.admob', 'Internal error.', null),
      );
      expect(InMemoryLogSink.instance.records.where((record) => record.level == AppLogLevel.warn), isEmpty);
      await tester.pump(const Duration(seconds: 2));
    }
    await adEvent(loadIds.last, 'onAdFailedToLoad', error: LoadAdError(0, 'com.google.admob', 'Internal error.', null));
    expect((await pending).data?.adFailed, isTrue);
    final warning = InMemoryLogSink.instance.records.where((record) => record.level == AppLogLevel.warn).single;
    expect(warning.tag, 'Ads');
    expect(warning.fields, {'domain': 'com.google.admob', 'code': 0, 'message': 'Internal error.'});
  });

  testWidgets('noFill and offline fail immediately without retrying', (tester) async {
    final int noFillCode = Platform.isAndroid ? 3 : 1;
    expect(AdsRepositoryImpl.loadFailureReasonForCode(3, isAndroid: true), AdFailureReason.noFill);
    expect(AdsRepositoryImpl.loadFailureReasonForCode(1, isAndroid: false), AdFailureReason.noFill);
    expect(AdsRepositoryImpl.loadFailureReasonForCode(2, isAndroid: true), AdFailureReason.offline);
    expect(AdsRepositoryImpl.loadFailureReasonForCode(2, isAndroid: false), AdFailureReason.offline);
    expect(AdsRepositoryImpl.isRetryableLoadFailure(AdFailureReason.noFill), isFalse);
    expect(AdsRepositoryImpl.isRetryableLoadFailure(AdFailureReason.offline), isFalse);
    expect(AdsRepositoryImpl.isRetryableLoadFailure(AdFailureReason.other), isTrue);

    final Future<Result<AdsEntity>> noFillAttempt = repository.createRewardedAd();
    await tester.pump();
    await adEvent(
      loadIds.last,
      'onAdFailedToLoad',
      error: LoadAdError(noFillCode, 'com.google.admob', 'No fill', null),
    );
    await tester.pump();
    final Result<AdsEntity> noFillResult = await noFillAttempt;
    expect(noFillResult.data?.adFailed, isTrue);
    expect(noFillResult.data?.failureReason, AdFailureReason.noFill);
    expect(loadIds, hasLength(1));

    final Future<Result<AdsEntity>> offlineAttempt = repository.createRewardedAd();
    await tester.pump();
    await adEvent(loadIds.last, 'onAdFailedToLoad', error: LoadAdError(2, 'com.google.admob', 'Network error', null));
    await tester.pump();
    final Result<AdsEntity> offlineResult = await offlineAttempt;
    expect(offlineResult.data?.adFailed, isTrue);
    expect(offlineResult.data?.failureReason, AdFailureReason.offline);
    expect(loadIds, hasLength(2));
  });

  testWidgets('consent exceptions terminate the request and allow a later retry', (tester) async {
    AdConsent.instance = _ThrowingConsent();
    expect((await repository.createRewardedAd()).data?.adFailed, isTrue);
    consent(false);
    expect((await repository.createRewardedAd()).data?.failureReason, AdFailureReason.consent);
  });

  testWidgets('native load exceptions clear loading without leaving retry timers', (tester) async {
    throwLoad = true;
    final result = await repository.createRewardedAd();
    expect(result.data?.adFailed, isTrue);
    expect(result.data?.loadingAd, isFalse);
    consent(false);
    expect((await repository.createRewardedAd()).data?.failureReason, AdFailureReason.consent);
  });

  testWidgets('sequential rewarded loads share one cached MobileAds.initialize call', (tester) async {
    final first = repository.createRewardedAd();
    await tester.pump();
    await adEvent(loadIds.single, 'onAdLoaded');
    await first;
    final shown = repository.showRewardedAd();
    await tester.pump();
    await adEvent(loadIds.single, 'onAdDismissedFullScreenContent');
    await shown;

    final second = repository.createRewardedAd();
    await tester.pump();
    await adEvent(loadIds.last, 'onAdLoaded');
    await second;

    expect(loadIds, hasLength(2));
    expect(nativeMethods.where((method) => method == 'MobileAds#initialize'), hasLength(1));
  });

  testWidgets('an earlier ad session that is still open counts as no ad, so the next prompt hides the option', (
    tester,
  ) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    getIt.registerSingleton<AdsRepository>(repository);
    addTearDown(() async {
      CoinsService.instance.startPendingRetryWatch();
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (name, _) async => <String, dynamic>{
      'version': 1,
      'status': 'unavailable',
      'reason': 'active_session',
      'adsRemaining': 3,
    };
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final result = await port.watchVerifiedReward('download');
    expect(result.reason, 'ad_noFill');
    await tester.runAsync(() async {
      await getIt<SettingsLocalDataSource>().delete('verifiedRewardSession_v1.${app_state.prismUser.id}');
      CoinsService.instance.startPendingRetryWatch();
    });
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('awaitPendingReward stops when isActive turns false during reconciliation', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    final settings = getIt<SettingsLocalDataSource>();
    await settings.set(
      'verifiedRewardSession_v1.${app_state.prismUser.id}',
      '[{"userId":"${app_state.prismUser.id}","requestId":"req-1","sessionId":"session-late","placement":"download"}]',
    );
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    bool active = true;
    backend.onCall = (_, _) async {
      active = false;
      return <String, dynamic>{
        'version': 1,
        'sessionId': 'session-late',
        'status': 'settled',
        'rewardCoins': 20,
        'currentBalance': 120,
        'adsRemaining': 3,
      };
    };
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final pending = CoinMutationResult.noChange(
      balance: 100,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: 'session-late',
    );
    CoinMutationResult? result;
    port.awaitPendingReward(pending, isActive: () => active).then((value) => result = value);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(result?.changed, isFalse);
    expect(result?.reason, 'reward_pending');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('awaitPendingReward ends after 2 minutes even when the server never answers', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    final settings = getIt<SettingsLocalDataSource>();
    final String key = 'verifiedRewardSession_v1.${app_state.prismUser.id}';
    await settings.set(
      key,
      '[{"userId":"${app_state.prismUser.id}","requestId":"req-1","sessionId":"session-late","placement":"download"}]',
    );
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (_, _) => Completer<Map<String, dynamic>>().future;
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final pending = CoinMutationResult.noChange(
      balance: 100,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: 'session-late',
    );
    CoinMutationResult? result;
    port.awaitPendingReward(pending, isActive: () => true).then((value) => result = value);
    for (int second = 0; second < 118; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 3));
    expect(result?.reason, 'reward_pending');

    bool active = true;
    CoinMutationResult? left;
    port.awaitPendingReward(pending, isActive: () => active).then((value) => left = value);
    await tester.pump(const Duration(seconds: 1));
    active = false;
    await tester.pump(const Duration(seconds: 3));
    expect(left?.reason, 'reward_pending', reason: 'leaving the page ends the wait while a check still hangs');
    // The reservation keeps the retry timer alive until it is gone.
    await tester.runAsync(() async {
      await settings.delete(key);
      CoinsService.instance.startPendingRetryWatch();
    });
    await tester.pump(const Duration(seconds: 25));
  });

  testWidgets('awaitPendingReward does not report a settled reward before its coins are in the balance', (
    tester,
  ) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    final settings = _SlowDeleteSettings(getIt<SettingsLocalDataSource>());
    getIt.unregister<SettingsLocalDataSource>();
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await settings.set(
      'verifiedRewardSession_v1.${app_state.prismUser.id}',
      '[{"userId":"${app_state.prismUser.id}","requestId":"req-1","sessionId":"session-late","placement":"download"}]',
    );
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (_, _) async => <String, dynamic>{
      'version': 1,
      'sessionId': 'session-late',
      'status': 'settled',
      'rewardCoins': 20,
      'currentBalance': 120,
      'adsRemaining': 3,
    };
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final pending = CoinMutationResult.noChange(
      balance: 100,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: 'session-late',
    );
    CoinMutationResult? result;
    port.awaitPendingReward(pending, isActive: () => true).then((value) => result = value);
    await tester.pump(const Duration(seconds: 1));
    expect(CoinsService.instance.rewardSessionSettled('session-late'), isTrue);
    // Already settled when this wait starts: it must not trust the marker either.
    CoinMutationResult? second;
    port.awaitPendingReward(pending, isActive: () => true).then((value) => second = value);
    for (int i = 0; i < 9; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(result, isNull, reason: 'the coins are not in the balance yet');
    expect(second, isNull, reason: 'the coins are not in the balance yet');
    expect(CoinsService.instance.balanceNotifier.value, isNot(120));
    settings.release.complete();
    await tester.pump();
    await tester.pump();
    expect(second?.currentBalance, 120);
    expect(result?.changed, isTrue);
    expect(result?.currentBalance, 120);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('awaitPendingReward notices landed coins while the check of another session hangs', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    final settings = getIt<SettingsLocalDataSource>();
    final String user = app_state.prismUser.id;
    final String key = 'verifiedRewardSession_v1.$user';
    await settings.set(
      key,
      '[{"userId":"$user","requestId":"req-1","sessionId":"session-late","placement":"download"},'
      '{"userId":"$user","requestId":"req-2","sessionId":"session-stuck","placement":"download"}]',
    );
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (_, parameters) => parameters['sessionId'] == 'session-stuck'
        ? Completer<Map<String, dynamic>>().future
        : Future<Map<String, dynamic>>.value(<String, dynamic>{
            'version': 1,
            'sessionId': 'session-late',
            'status': 'settled',
            'rewardCoins': 20,
            'currentBalance': 120,
            'adsRemaining': 3,
          });
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final pending = CoinMutationResult.noChange(
      balance: 100,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: 'session-late',
    );
    CoinMutationResult? result;
    port.awaitPendingReward(pending, isActive: () => true).then((value) => result = value);
    await tester.pump(const Duration(seconds: 1));
    expect(CoinsService.instance.balanceNotifier.value, 120);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(result?.changed, isTrue);
    expect(result?.currentBalance, 120);
    // The stuck session keeps the retry timer alive until it is gone.
    await tester.runAsync(() async {
      await settings.delete(key);
      CoinsService.instance.startPendingRetryWatch();
    });
    await tester.pump(const Duration(seconds: 25));
  });

  testWidgets('awaitPendingReward asks again after a check that fails', (tester) async {
    final owner = app_state.prismUser;
    final backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    final settings = getIt<SettingsLocalDataSource>();
    final String user = app_state.prismUser.id;
    final String key = 'verifiedRewardSession_v1.$user';
    await settings.set(key, 'not json');
    addTearDown(() async {
      app_state.prismUser = owner;
      await getIt.reset();
    });
    backend.onCall = (_, _) async => <String, dynamic>{
      'version': 1,
      'sessionId': 'session-late',
      'status': 'settled',
      'rewardCoins': 20,
      'currentBalance': 120,
      'adsRemaining': 3,
    };
    final port = AppCoinGatePort(() => throw StateError('No UI bloc should be required'));
    final pending = CoinMutationResult.noChange(
      balance: 100,
      success: false,
      reason: 'reward_pending',
      unknownOutcomeTransactionId: 'session-late',
    );
    CoinMutationResult? result;
    Object? failure;
    port
        .awaitPendingReward(pending, isActive: () => true)
        .then<void>((value) => result = value, onError: (Object error) => failure = error);
    await tester.pump(const Duration(seconds: 1));
    expect(failure, isNull);
    expect(result, isNull);
    await settings.set(
      key,
      '[{"userId":"$user","requestId":"req-1","sessionId":"session-late","placement":"download"}]',
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(result?.changed, isTrue);
    expect(result?.currentBalance, 120);
    await tester.pump(const Duration(seconds: 3));
  });
}
