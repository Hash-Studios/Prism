import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/constants/app_constants.dart' as constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/data/ad_experiment_policy.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _CountingFirestore extends FakeFirestoreClient {
  _CountingFirestore({super.docs});

  int getByIdCalls = 0;
  Object? getByIdError;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    getByIdCalls++;
    final Object? error = getByIdError;
    if (error != null) return Future<T?>.error(error);
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _FakeSessionRepository extends Fake implements SessionRepository {
  _FakeSessionRepository(this._current);

  PrismUsersV2 _current;
  final StreamController<PrismUsersV2> _controller = StreamController<PrismUsersV2>.broadcast();

  @override
  PrismUsersV2 get currentUser => _current;

  @override
  Future<Result<SessionEntity>> replaceCurrentUser(PrismUsersV2 user) async {
    _current = user;
    if (!_controller.isClosed) _controller.add(user);
    return Result.success(
      SessionEntity(
        userId: user.id,
        loggedIn: user.loggedIn,
        premium: user.premium,
        subscriptionTier: user.subscriptionTier,
      ),
    );
  }

  void emit(PrismUsersV2 user) {
    _current = user;
    if (!_controller.isClosed) _controller.add(user);
  }

  @override
  Stream<PrismUsersV2> watchCurrentUser() async* {
    yield _current;
    yield* _controller.stream;
  }

  Future<void> close() => _controller.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const String enabled = '{"version":"v1","native":true,"banner":true,"interstitial":true}';
  const AdExperimentEligibility eligible = AdExperimentEligibility(
    completedSessions: 2,
    isFree: true,
    consentAllowed: true,
    activePlacement: true,
    onboardingComplete: true,
  );
  final DateTime now = DateTime(2026, 10, 30, 12);

  bool permits({
    AdExperimentFormat format = AdExperimentFormat.native,
    int? bucket = 20,
    AdExperimentEligibility eligibility = eligible,
    int impressions = 0,
    bool shownToday = false,
    bool action = true,
    DateTime? lastFullscreen,
    AdExperimentConfig? config,
  }) => const AdExperimentPolicy().permits(
    config: config ?? AdExperimentConfig.parse(enabled),
    format: format,
    bucket: bucket,
    eligibility: eligibility,
    sessionImpressions: impressions,
    interstitialShownToday: shownToday,
    successfulWallpaperAction: action,
    lastFullscreen: lastFullscreen,
    now: now,
  );

  test('invalid config fails closed', () {
    for (final String value in <String>['', '{}', '[]', '{"version":"v1","native":1}']) {
      expect(permits(config: AdExperimentConfig.parse(value)), isFalse);
    }
  });

  test('disabled placements do not start persistence', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'ad_experiment.session': 'invalid'});
    final service = AdExperimentService();
    expect(await service.permits(AdExperimentFormat.native, active: true), isFalse);
    expect(await service.permits(AdExperimentFormat.native, active: false), isFalse);
    expect((await SharedPreferences.getInstance()).getString('ad_experiment.session'), 'invalid');
  });

  test('holdout and unknown eligibility fail closed', () {
    expect(permits(), isTrue);
    expect(permits(bucket: 19), isFalse);
    expect(permits(bucket: 100), isFalse);
    expect(permits(bucket: null), isFalse);
    expect(
      permits(
        eligibility: const AdExperimentEligibility(
          completedSessions: 2,
          isFree: null,
          consentAllowed: true,
          activePlacement: true,
          onboardingComplete: true,
        ),
      ),
      isFalse,
    );
  });

  test('impression caps and fullscreen spacing', () {
    expect(permits(impressions: 1), isFalse);
    expect(permits(format: AdExperimentFormat.banner, impressions: 1), isFalse);
    expect(permits(format: AdExperimentFormat.interstitial, shownToday: true), isFalse);
    expect(permits(format: AdExperimentFormat.interstitial, action: false), isFalse);
    expect(
      permits(format: AdExperimentFormat.interstitial, lastFullscreen: now.subtract(const Duration(minutes: 29))),
      isFalse,
    );
    expect(
      permits(format: AdExperimentFormat.interstitial, lastFullscreen: now.subtract(const Duration(minutes: 30))),
      isTrue,
    );
    expect(
      permits(format: AdExperimentFormat.interstitial, lastFullscreen: now.add(const Duration(seconds: 1))),
      isFalse,
    );
  });

  test('bucket persists and successful action is consumed', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AdExperimentService service = AdExperimentService()..applyConfig(enabled);
    final List<int?> buckets = await Future.wait(<Future<int?>>[
      service.bucket(accountId: 'account-a'),
      service.bucket(accountId: 'account-a'),
    ]);
    expect(buckets.first, inInclusiveRange(0, 99));
    expect(buckets.last, buckets.first);
    final AdExperimentService restarted = AdExperimentService()..applyConfig(enabled);
    expect(await restarted.bucket(accountId: 'account-a'), buckets.first);
    final prefs = await SharedPreferences.getInstance();
    final seed = prefs.getString('ad_experiment.install_seed')!;
    expect(await restarted.bucket(accountId: 'account-b'), AdExperimentService.bucketFor('$seed:account-b', 'v1'));
    expect(await restarted.bucket(accountId: ''), isNull);
    expect(service.consumeSuccessfulWallpaperAction(), isFalse);
    service.recordSuccessfulWallpaperAction();
    expect(service.consumeSuccessfulWallpaperAction(), isTrue);
    expect(service.consumeSuccessfulWallpaperAction(), isFalse);
  });

  test('platform ad IDs must be valid and configured for each format', () {
    final config = AdExperimentConfig.parse(
      '{"version":"v1","native":true,"banner":true,"interstitial":true,'
      '"android_native_id":"ca-app-pub-1234567890123456/1234567890",'
      '"ios_native_id":"invalid","android_banner_id":""}',
    );
    expect(
      config.unitId(AdExperimentFormat.native, android: true, isRelease: true),
      'ca-app-pub-1234567890123456/1234567890',
    );
    expect(config.unitId(AdExperimentFormat.native, android: true), 'ca-app-pub-3940256099942544/2247696110');
    expect(config.unitId(AdExperimentFormat.native, android: false), isEmpty);
    expect(config.unitId(AdExperimentFormat.banner, android: true), isEmpty);
    expect(config.unitId(AdExperimentFormat.interstitial, android: true), isEmpty);
  });

  test('interstitial cap uses UTC across local timezone boundaries', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = AdExperimentService();
    await service.recordInterstitialImpression(at: DateTime.parse('2026-10-30T23:55:00Z'));
    expect(await service.interstitialShownToday(at: DateTime.parse('2026-10-31T05:20:00+05:30')), isTrue);
    expect(await service.interstitialShownToday(at: DateTime.parse('2026-10-31T05:31:00+05:30')), isFalse);
  });

  test('completed background session is persisted exactly once across restarts', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ad_experiment.session':
          '{"count":1,"background":${DateTime.now().subtract(const Duration(minutes: 31)).millisecondsSinceEpoch}}',
    });
    final service = AdExperimentService();
    await service.start();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('ad_experiment.session'), '{"count":2,"background":null,"native":0,"banner":0}');
    service.dispose();
    final restarted = AdExperimentService();
    await restarted.start();
    expect(prefs.getString('ad_experiment.session'), '{"count":2,"background":null,"native":0,"banner":0}');
    restarted.dispose();
  });

  test('inline caps survive process restart within a session', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final first = AdExperimentService();
    await first.start();
    await first.recordInlineImpression(AdExperimentFormat.native);
    await first.recordInlineImpression(AdExperimentFormat.banner);
    first.dispose();
    final restarted = AdExperimentService();
    await restarted.start();
    expect(restarted.claimInline(AdExperimentFormat.native), isFalse);
    expect(restarted.claimInline(AdExperimentFormat.banner), isFalse);
    restarted.dispose();
  });

  test('only one inline placement can own an unfilled session slot', () {
    final service = AdExperimentService();
    expect(service.claimInline(AdExperimentFormat.native), isTrue);
    expect(service.claimInline(AdExperimentFormat.native), isFalse);
    service.releaseInline(AdExperimentFormat.native);
    expect(service.claimInline(AdExperimentFormat.native), isTrue);
    service.recordInlineImpression(AdExperimentFormat.native);
    service.releaseInline(AdExperimentFormat.native);
    expect(service.claimInline(AdExperimentFormat.native), isFalse);
    expect(service.claimInline(AdExperimentFormat.banner), isTrue);
  });

  group('session-cached getById eligibility check', () {
    late AdConsent originalConsent;
    late PrismUsersV2 originalUser;
    late _CountingFirestore firestore;
    late _FakeSessionRepository sessionRepo;
    late SettingsLocalDataSource settings;
    late DateTime clock;

    setUp(() async {
      await getIt.reset();
      originalConsent = AdConsent.instance;
      originalUser = app_state.prismUser;
      clock = DateTime(2026, 12, 11, 12);
      // Seed chosen so bucketFor('$seed:u1', 'v1') >= 20 (out of holdout).
      String winningSeed = 'seed0';
      for (int i = 0; i < 100; i++) {
        final String candidate = 'seed$i';
        if (AdExperimentService.bucketFor('$candidate:u1', 'v1') >= 20) {
          winningSeed = candidate;
          break;
        }
      }
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ad_experiment.install_seed': winningSeed,
        'ad_experiment.session': '{"count":2,"background":null,"native":0,"banner":0}',
      });
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        requestTracking: () async => true,
        canRequestAds: () async => true,
      );
      app_state.prismUser = profileUser();
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      await settings.set(OnboardingV2Keys.onboardedNew, true);
      firestore = _CountingFirestore(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.usersV2: <String, Map<String, dynamic>>{
            'u1': <String, dynamic>{'premium': false, 'subscriptionTier': 'free'},
          },
        },
      );
      sessionRepo = _FakeSessionRepository(app_state.prismUser);
      getIt
        ..registerSingleton<FirestoreClient>(firestore)
        ..registerSingleton<SettingsLocalDataSource>(settings)
        ..registerSingleton<SessionRepository>(sessionRepo);
    });

    tearDown(() async {
      await sessionRepo.close();
      AdConsent.instance = originalConsent;
      app_state.prismUser = originalUser;
      await getIt.reset();
    });

    test('uses getById without runTransaction, caches within TTL, and refreshes after TTL', () async {
      final AdExperimentService service = AdExperimentService(currentUserId: () => 'u1', now: () => clock)
        ..applyConfig(enabled);
      addTearDown(service.dispose);

      expect(await service.permits(AdExperimentFormat.native, active: true), isTrue);
      expect(firestore.getByIdCalls, 1);

      clock = clock.add(const Duration(minutes: 4, seconds: 59));
      expect(await service.permits(AdExperimentFormat.banner, active: true), isTrue);
      expect(firestore.getByIdCalls, 1);

      clock = clock.add(const Duration(seconds: 2));
      expect(await service.permits(AdExperimentFormat.banner, active: true), isTrue);
      expect(firestore.getByIdCalls, 2);
    });

    test('a failed eligibility read fails closed without an uncaught async error', () async {
      final AdExperimentService service = AdExperimentService(currentUserId: () => 'u1', now: () => clock)
        ..applyConfig(enabled);
      addTearDown(service.dispose);
      firestore.getByIdError = StateError('permission-denied');

      // An uncaught error from the in-flight cleanup tail would fail this test from the zone.
      expect(await service.permits(AdExperimentFormat.native, active: true), isFalse);
      await pumpEventQueue();

      // The in-flight slot is cleared, so the next call reads again and recovers.
      firestore.getByIdError = null;
      expect(await service.permits(AdExperimentFormat.native, active: true), isTrue);
      expect(firestore.getByIdCalls, 2);
    });

    test('invalidates cached free status on entitlement change and skips Firestore for Pro users', () async {
      final AdExperimentService service = AdExperimentService(currentUserId: () => 'u1', now: () => clock)
        ..applyConfig(enabled);
      addTearDown(service.dispose);

      expect(await service.permits(AdExperimentFormat.native, active: true), isTrue);
      expect(firestore.getByIdCalls, 1);

      // Upgrade to Pro -> invalidates cache and fails fast without hitting Firestore.
      final PrismUsersV2 proUser = profileUser(premium: true)..subscriptionTier = 'pro';
      app_state.prismUser = proUser;
      sessionRepo.emit(proUser);
      await pumpEventQueue();
      expect(await service.permits(AdExperimentFormat.native, active: true), isFalse);
      expect(firestore.getByIdCalls, 1);

      // Downgrade back to free -> cache was invalidated so Firestore is re-queried via getById.
      final PrismUsersV2 freeAgain = profileUser();
      app_state.prismUser = freeAgain;
      sessionRepo.emit(freeAgain);
      await pumpEventQueue();
      expect(await service.permits(AdExperimentFormat.native, active: true), isTrue);
      expect(firestore.getByIdCalls, 2);

      // Sign out -> fails closed without hitting Firestore.
      final PrismUsersV2 guest = constants.createGuestPrismUser();
      app_state.prismUser = guest;
      sessionRepo.emit(guest);
      await pumpEventQueue();
      expect(await service.permits(AdExperimentFormat.native, active: true), isFalse);
      expect(firestore.getByIdCalls, 2);
    });
  });
}
