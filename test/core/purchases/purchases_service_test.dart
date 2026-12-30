import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

const CustomerInfo _freeCustomer = CustomerInfo(
  EntitlementInfos(<String, EntitlementInfo>{}, <String, EntitlementInfo>{}),
  <String, String?>{},
  <String>[],
  <String>[],
  <StoreTransaction>[],
  '',
  'u1',
  <String, String?>{},
  '',
);

const CustomerInfo _proCustomer = CustomerInfo(
  EntitlementInfos(<String, EntitlementInfo>{
    PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
      PurchaseConstants.entitlementV3ProAccess,
      true,
      true,
      '2026-01-01T00:00:00Z',
      '2026-01-01T00:00:00Z',
      'prism_pro_yearly',
      false,
      expirationDate: '2027-01-01T00:00:00Z',
    ),
  }, <String, EntitlementInfo>{}),
  <String, String?>{},
  <String>[],
  <String>[],
  <StoreTransaction>[],
  '',
  'u1',
  <String, String?>{},
  '',
);

const CustomerInfo _trialCustomer = CustomerInfo(
  EntitlementInfos(
    <String, EntitlementInfo>{
      PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
        PurchaseConstants.entitlementV3ProAccess,
        true,
        true,
        '2026-11-01T00:00:00Z',
        '2026-11-01T00:00:00Z',
        'prism_pro_yearly',
        false,
        periodType: PeriodType.trial,
        expirationDate: '2099-11-08T00:00:00Z',
      ),
    },
    <String, EntitlementInfo>{
      PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
        PurchaseConstants.entitlementV3ProAccess,
        true,
        true,
        '2026-11-01T00:00:00Z',
        '2026-11-01T00:00:00Z',
        'prism_pro_yearly',
        false,
        periodType: PeriodType.trial,
        expirationDate: '2099-11-08T00:00:00Z',
      ),
    },
  ),
  <String, String?>{},
  <String>[],
  <String>[],
  <StoreTransaction>[],
  '',
  'u1',
  <String, String?>{},
  '',
);

const Map<String, dynamic> _freeCustomerJson = <String, dynamic>{
  'entitlements': <String, dynamic>{'all': <String, dynamic>{}, 'active': <String, dynamic>{}},
  'allPurchaseDates': <String, dynamic>{},
  'activeSubscriptions': <String>[],
  'allPurchasedProductIdentifiers': <String>[],
  'nonSubscriptionTransactions': <Map<String, dynamic>>[],
  'firstSeen': '',
  'originalAppUserId': 'u1',
  'allExpirationDates': <String, dynamic>{},
  'requestDate': '',
};

const Map<String, dynamic> _proEntitlementJson = <String, dynamic>{
  'identifier': PurchaseConstants.entitlementV3ProAccess,
  'isActive': true,
  'willRenew': true,
  'latestPurchaseDate': '2026-01-01T00:00:00Z',
  'originalPurchaseDate': '2026-01-01T00:00:00Z',
  'productIdentifier': 'prism_pro_yearly',
  'isSandbox': false,
  'expirationDate': '2027-01-01T00:00:00Z',
};

const Map<String, dynamic> _proCustomerJson = <String, dynamic>{
  'entitlements': <String, dynamic>{
    'all': <String, dynamic>{PurchaseConstants.entitlementV3ProAccess: _proEntitlementJson},
    'active': <String, dynamic>{PurchaseConstants.entitlementV3ProAccess: _proEntitlementJson},
  },
  'allPurchaseDates': <String, dynamic>{},
  'activeSubscriptions': <String>['prism_pro_yearly'],
  'allPurchasedProductIdentifiers': <String>['prism_pro_yearly'],
  'nonSubscriptionTransactions': <Map<String, dynamic>>[],
  'firstSeen': '',
  'originalAppUserId': 'u1',
  'allExpirationDates': <String, dynamic>{},
  'requestDate': '',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<CustomerInfoUpdateListener> listeners;
  late int syncCalls;
  late int failuresLeft;
  late int configureCalls;
  late List<String> loginCalls;
  late int resetTrialStateCalls;
  late List<String?> resetTrialKeepUsers;

  PurchasesService buildService({
    Future<void> Function(PurchasesConfiguration configuration)? configurePurchases,
    Future<void> Function(String userId)? logIn,
    Future<CustomerInfo> Function()? getCustomerInfo,
    String Function()? apiKey,
    Future<void> Function({String? keepUserId})? resetTrialState,
    Future<void> Function()? syncPurchases,
    Future<void> Function()? tagAttribution,
  }) => PurchasesService.forTesting(
    syncPurchases: syncPurchases,
    tagAttribution: tagAttribution,
    addCustomerInfoListener: listeners.add,
    syncSubscription: () async {
      syncCalls += 1;
      if (failuresLeft > 0) {
        failuresLeft -= 1;
        throw StateError('offline');
      }
      return <String, dynamic>{
        'premium': app_state.prismUser.premium,
        'subscriptionTier': app_state.prismUser.subscriptionTier,
      };
    },
    configurePurchases:
        configurePurchases ??
        (_) async {
          configureCalls++;
        },
    logIn:
        logIn ??
        (String userId) async {
          loginCalls.add(userId);
        },
    getCustomerInfo: getCustomerInfo,
    apiKey: apiKey,
    resetTrialState:
        resetTrialState ??
        ({String? keepUserId}) async {
          resetTrialStateCalls++;
          resetTrialKeepUsers.add(keepUserId);
        },
  );

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) async {
        if (call.method == 'setLogLevel') return null;
        throw StateError('Unexpected RevenueCat call: ${call.method}');
      },
    );
    listeners = <CustomerInfoUpdateListener>[];
    syncCalls = 0;
    failuresLeft = 0;
    configureCalls = 0;
    loginCalls = <String>[];
    resetTrialStateCalls = 0;
    resetTrialKeepUsers = <String?>[];
    app_state.prismUser = profileUser(premium: true);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      null,
    );
  });

  test('early anonymous setup and signed-in setup share one configuration and settle on the account', () async {
    final Completer<void> configureGate = Completer<void>();
    String? configuredApiKey;
    final PurchasesService service = buildService(
      configurePurchases: (PurchasesConfiguration configuration) async {
        configureCalls++;
        configuredApiKey = configuration.apiKey;
        await configureGate.future;
      },
      apiKey: () => 'test-key',
    );

    final Future<void> earlySetup = service.configureEarly();
    final Future<void> accountSetup = service.ensureConfigured('user-1');
    await Future<void>.delayed(Duration.zero);
    configureGate.complete();
    await Future.wait(<Future<void>>[earlySetup, accountSetup]);

    expect(configureCalls, 1);
    expect(configuredApiKey, 'test-key');
    expect(loginCalls, <String>['user-1']);
  });

  group('logout identity transition', () {
    late Future<Object?> Function() logout;
    late Future<Object?> Function() restore;

    setUp(() {
      logout = () async => _freeCustomerJson;
      restore = () async => _proCustomerJson;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          if (call.method == 'logOut') return logout();
          if (call.method == 'restorePurchases') return restore();
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
    });

    for (final bool alreadyAnonymous in <bool>[false, true]) {
      test('signed-in logout permits guest restore when already anonymous is $alreadyAnonymous', () async {
        if (alreadyAnonymous) {
          logout = () async => throw PlatformException(code: '22');
        }
        final service = buildService(getCustomerInfo: () async => _proCustomer);
        await service.ensureConfigured('u1');
        app_state.prismUser = profileUser(id: '', loggedIn: false);

        await service.logOut();

        expect(await service.restore(), PurchaseEntitlementStatus.guestSignInRequired);
        expect(app_state.prismUser.subscriptionTier, 'pro');
        expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.guestSignInRequired);
        expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
        expect(syncCalls, 0);
      });
    }

    test('logout waits for in-flight first configuration before ending the account session', () async {
      final configuration = Completer<void>();
      final service = buildService(configurePurchases: (_) => configuration.future);
      final setup = service.ensureConfigured('u1');
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      final signOut = service.logOut();
      configuration.complete();
      await Future.wait(<Future<void>>[setup, signOut]);

      expect(await service.restore(), PurchaseEntitlementStatus.guestSignInRequired);
      expect(app_state.prismUser.premium, isTrue);
      expect(syncCalls, 0);
    });

    test('logout waits for an older login and leaves the SDK ready for guest restore', () async {
      final login = Completer<void>();
      final service = buildService(logIn: (_) => login.future);
      await service.ensureConfigured('u1');
      app_state.prismUser = profileUser(id: 'other-user');
      final setup = service.ensureConfigured('other-user');
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      final signOut = service.logOut();
      login.complete();
      await Future.wait(<Future<void>>[setup, signOut]);

      expect(await service.restore(), PurchaseEntitlementStatus.guestSignInRequired);
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(syncCalls, 0);
    });

    for (final String nextUserId in <String>['u1', 'other-user']) {
      test('a newer login as $nextUserId waits for logout and reads that account from the SDK', () async {
        final logoutReply = Completer<Object?>();
        String sdkUserId = '';
        logout = () async {
          final result = await logoutReply.future;
          sdkUserId = '';
          return result;
        };
        final service = buildService(
          configurePurchases: (configuration) async => sdkUserId = configuration.appUserID ?? '',
          logIn: (userId) async => sdkUserId = userId,
          getCustomerInfo: () async => sdkUserId == nextUserId ? _proCustomer : _freeCustomer,
        );
        await service.ensureConfigured('u1');
        app_state.prismUser = profileUser(id: '', loggedIn: false);
        final signOut = service.logOut();
        await pumpEventQueue();
        app_state.prismUser = profileUser(id: nextUserId);
        final setup = service.ensureConfigured(nextUserId);
        await pumpEventQueue();
        logoutReply.complete(_freeCustomerJson);
        await Future.wait(<Future<void>>[signOut, setup]);

        expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.serverConfirmed);
        expect(sdkUserId, nextUserId);
        expect(app_state.prismUser.subscriptionTier, 'pro');
        expect(syncCalls, 1);
      });
    }

    test('customer-info reads and callbacks cannot apply while logout is pending', () async {
      final logoutReply = Completer<Object?>();
      final customerInfo = Completer<CustomerInfo>();
      logout = () => logoutReply.future;
      app_state.prismUser = profileUser();
      final service = buildService(getCustomerInfo: () => customerInfo.future);
      final pending = service.checkPurchaseEntitlement();
      await pumpEventQueue();
      final signOut = service.logOut();
      await pumpEventQueue();
      listeners.single(_proCustomer);
      customerInfo.complete(_proCustomer);

      expect(await pending, PurchaseEntitlementStatus.none);
      await pumpEventQueue();
      expect(app_state.prismUser.premium, isFalse);
      expect(syncCalls, 0);
      logoutReply.complete(_freeCustomerJson);
      await signOut;
    });

    test('a failed logout invalidates older customer info without claiming a guest SDK identity', () async {
      final customerInfo = Completer<CustomerInfo>();
      logout = () async => throw PlatformException(code: 'offline');
      app_state.prismUser = profileUser();
      final service = buildService(getCustomerInfo: () => customerInfo.future);
      final pending = service.checkPurchaseEntitlement();
      await pumpEventQueue();
      await expectLater(service.logOut(), throwsA(isA<PlatformException>()));
      customerInfo.complete(_proCustomer);

      expect(await pending, PurchaseEntitlementStatus.none);
      expect(app_state.prismUser.premium, isFalse);
      expect(syncCalls, 0);
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await expectLater(service.restore(), throwsA(isA<PlatformException>()));
      expect(app_state.prismUser.premium, isFalse);
    });

    test('a logout failure mentioning anonymous does not permit restore on the old account', () async {
      int restoreCalls = 0;
      logout = () async =>
          throw PlatformException(code: '10', message: 'Network error while creating an anonymous user');
      restore = () async {
        restoreCalls++;
        return _proCustomerJson;
      };
      final service = buildService();
      await service.ensureConfigured('u1');
      app_state.prismUser = profileUser(id: '', loggedIn: false);

      await expectLater(service.logOut(), throwsA(isA<PlatformException>()));
      await expectLater(service.restore(), throwsA(isA<PlatformException>()));

      expect(restoreCalls, 0);
      expect(app_state.prismUser.premium, isFalse);
      expect(syncCalls, 0);
    });

    test('a guest restore after logout cannot grant the account that signs in during restore', () async {
      final restoreReply = Completer<Object?>();
      restore = () => restoreReply.future;
      final service = buildService(getCustomerInfo: () async => _proCustomer);
      await service.ensureConfigured('u1');
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await service.logOut();
      final pending = service.restore();
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: 'other-user');
      await service.ensureConfigured('other-user');
      restoreReply.complete(_proCustomerJson);

      expect(await pending, PurchaseEntitlementStatus.none);
      expect(app_state.prismUser.premium, isFalse);
      expect(syncCalls, 0);
      expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.serverConfirmed);
      expect(syncCalls, 1);
    });
  });

  test('a failed RevenueCat account switch is propagated to the caller', () async {
    final PurchasesService service = buildService(
      logIn: (String userId) async {
        if (userId == 'user-2') throw PlatformException(code: 'login_failed');
      },
    );
    await service.ensureConfigured('user-1');

    await expectLater(service.ensureConfigured('user-2'), throwsA(isA<PlatformException>()));
  });

  test('ad attribution tags each RevenueCat customer, and a tagging failure never blocks setup', () async {
    int tags = 0;
    final PurchasesService service = buildService(
      tagAttribution: () {
        tags++;
        return Future<void>.error(StateError('Analytics has no instance id'));
      },
      logIn: (String userId) async {
        if (userId == 'user-3') throw PlatformException(code: 'login_failed');
        loginCalls.add(userId);
      },
    );

    await service.ensureConfigured('user-1');
    await Future<void>.delayed(Duration.zero);
    expect(tags, 1);

    await service.ensureConfigured('user-2');
    await Future<void>.delayed(Duration.zero);
    expect(tags, 2);

    await expectLater(service.ensureConfigured('user-3'), throwsA(isA<PlatformException>()));
    await Future<void>.delayed(Duration.zero);
    expect(tags, 2, reason: 'a failed switch keeps the old customer, which is already tagged');
    expect(loginCalls, <String>['user-2']);
  });

  test('configures RevenueCat without automatic device identifier collection, before any tagging', () async {
    final List<String> events = <String>[];
    bool? automaticCollection;
    final PurchasesService service = buildService(
      apiKey: () => 'test-key',
      configurePurchases: (PurchasesConfiguration configuration) async {
        events.add('configure');
        automaticCollection = configuration.automaticDeviceIdentifierCollectionEnabled;
      },
      tagAttribution: () async => events.add('tag'),
    );

    await service.configureEarly();
    await pumpEventQueue();

    expect(automaticCollection, isFalse);
    expect(events, <String>['configure', 'tag']);
  });

  test('tagging runs after each login and logout, never before the SDK call finishes', () async {
    final List<String> events = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) async {
        if (call.method == 'setLogLevel') return null;
        events.add(call.method);
        if (call.method == 'logOut') return _freeCustomerJson;
        throw StateError('Unexpected RevenueCat call: ${call.method}');
      },
    );
    final PurchasesService service = buildService(
      logIn: (String userId) async => events.add('logIn:$userId'),
      tagAttribution: () async => events.add('tag'),
    );

    await service.ensureConfigured('u1');
    await pumpEventQueue();
    await service.ensureConfigured('u2');
    await pumpEventQueue();
    await service.logOut();
    await pumpEventQueue();

    expect(events, <String>['tag', 'logIn:u2', 'tag', 'logOut', 'tag']);
  });

  test('ad attribution waits for Firebase before reading the instance id, and skips it when Firebase failed', () async {
    Future<List<String>> tag({required bool isIOS, required Completer<bool> firebase}) async {
      final List<String> calls = <String>[];
      final Future<void> tagging = PurchasesService.tagAdAttribution(
        isIOS: isIOS,
        enableAdServices: () async => calls.add('adServices'),
        firebaseReady: () => firebase.future,
        appInstanceId: () async {
          calls.add('instanceId');
          return ' firebase-id ';
        },
        setFirebaseAppInstanceId: (String id) async => calls.add('set:$id'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, isNot(contains('instanceId')), reason: 'Firebase is still starting');
      if (!firebase.isCompleted) firebase.complete(true);
      await tagging;
      return calls;
    }

    expect(await tag(isIOS: true, firebase: Completer<bool>()), <String>[
      'adServices',
      'instanceId',
      'set:firebase-id',
    ]);
    expect(await tag(isIOS: false, firebase: Completer<bool>()), <String>['instanceId', 'set:firebase-id']);
    expect(await tag(isIOS: false, firebase: Completer<bool>()..complete(false)), isEmpty);
  });

  test(
    'ad attribution persists tagged Firebase App Instance ID per customer and skips cold-start duplicates',
    () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final List<String> setCalls = <String>[];
      String instanceId = 'firebase-id-1';

      Future<void> runFor(String customer) => PurchasesService.tagAdAttribution(
        isIOS: false,
        enableAdServices: () async {},
        firebaseReady: () async => true,
        appInstanceId: () async => instanceId,
        setFirebaseAppInstanceId: (String id) async => setCalls.add('$customer:$id'),
        settings: settings,
        customerId: () async => customer,
      );

      await runFor('u1');
      await runFor('u1');
      expect(setCalls, <String>['u1:firebase-id-1']);

      // Switching account tags the new user once.
      await runFor('u2');
      await runFor('u2');
      expect(setCalls, <String>['u1:firebase-id-1', 'u2:firebase-id-1']);

      // A rotated instance id re-tags.
      instanceId = 'firebase-id-2';
      await runFor('u1');
      await runFor('u1');
      expect(setCalls, <String>['u1:firebase-id-1', 'u2:firebase-id-1', 'u1:firebase-id-2']);
    },
  );

  test('ad attribution tags each new anonymous customer and skips the marker when the account switches', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final List<String> tagged = <String>[];
    String customer = r'$RCAnonymousID:1';
    String? switchTo;

    Future<void> tag() => PurchasesService.tagAdAttribution(
      isIOS: false,
      enableAdServices: () async {},
      firebaseReady: () async => true,
      appInstanceId: () async => 'firebase-id',
      setFirebaseAppInstanceId: (String _) async {
        customer = switchTo ?? customer;
        switchTo = null;
        tagged.add(customer);
      },
      settings: settings,
      customerId: () async => customer,
    );

    await tag();
    await tag();
    customer = r'$RCAnonymousID:2';
    await tag();
    expect(tagged, <String>[r'$RCAnonymousID:1', r'$RCAnonymousID:2']);

    // The write lands on B while A is being tagged, so A still needs its own tag later.
    customer = 'a';
    switchTo = 'b';
    await tag();
    customer = 'a';
    await tag();
    expect(tagged.skip(2), <String>['b', 'a']);
  });

  test('ad attribution still tags when the customer ID cannot be read, and saves no marker', () async {
    final InMemoryLocalStore store = InMemoryLocalStore();
    final List<String> tagged = <String>[];
    await PurchasesService.tagAdAttribution(
      isIOS: false,
      enableAdServices: () async {},
      firebaseReady: () async => true,
      appInstanceId: () async => 'firebase-id',
      setFirebaseAppInstanceId: (String id) async => tagged.add(id),
      settings: SettingsLocalDataSource(store),
      customerId: () async => throw PlatformException(code: 'unknown'),
    );
    expect(tagged, <String>['firebase-id']);
    expect(store.data, isEmpty);
  });

  group('the guest entitlement check at startup', () {
    late CustomerInfo? answer;
    late int configures;

    setUp(() {
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      addTearDown(() => getIt.unregister<SettingsLocalDataSource>());
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      answer = _freeCustomer;
      configures = 0;
    });

    /// One cold start, with the same condition for the check as main.dart. A null [answer] means offline.
    Future<PurchasesService> launch() async {
      final PurchasesService service = buildService(
        apiKey: () => 'test-key',
        configurePurchases: (_) async => configures++,
        getCustomerInfo: () async => answer ?? (throw PlatformException(code: 'offline')),
      );
      await service.configureEarly();
      if (service.guestEntitlementCheckDue()) await service.checkAndPersistPremium();
      return service;
    }

    test('runs once for a guest without Pro', () async {
      await launch();
      expect(configures, 1);
      await launch();
      expect(configures, 1);
    });

    test('restores a guest who paid on a version that saved no marker, and keeps checking', () async {
      app_state.prismUser.premium = false;
      answer = _proCustomer;
      await launch();
      expect(app_state.prismUser.premium, isTrue);

      app_state.prismUser.premium = false;
      await launch();
      expect(configures, 2);
      expect(app_state.prismUser.premium, isTrue);
    });

    test('stays due after a failed check', () async {
      answer = null;
      await launch();
      await launch();
      expect(configures, 2);

      answer = _freeCustomer;
      await launch();
      expect((await launch()).guestEntitlementCheckDue(), isFalse);
      expect(configures, 3);
    });

    test('an unchanged answer still clears a check that startup marked as due again', () async {
      final PurchasesService service = await launch();
      expect(service.guestEntitlementCheckDue(), isFalse);

      await service.keepCheckingGuestEntitlement();
      await service.checkAndPersistPremium();
      expect(service.guestEntitlementCheckDue(), isFalse);
    });

    test('starts RevenueCat early while the check is due, before anything asks for it', () async {
      final PurchasesService service = buildService(
        apiKey: () => 'test-key',
        configurePurchases: (_) async => configures++,
      );
      await service.configureEarly();
      expect(configures, 1);
    });

    test('an answer for a signed-in account leaves the guest check due', () async {
      app_state.prismUser = profileUser();
      final PurchasesService service = buildService(
        apiKey: () => 'test-key',
        getCustomerInfo: () async => _freeCustomer,
      );
      expect(await service.checkAndPersistPremium(), isFalse);
      expect(syncCalls, 1);
      expect(service.guestEntitlementCheckDue(), isTrue);
    });

    test('runs again when startup is about to wipe a stored Pro', () async {
      final PurchasesService service = await launch();
      expect(service.guestEntitlementCheckDue(), isFalse);
      await service.keepCheckingGuestEntitlement();
      expect(service.guestEntitlementCheckDue(), isTrue);
    });
  });

  test('an account switch clears the prior trial and reminder before waiting for login', () async {
    final Completer<void> loginGate = Completer<void>();
    final PurchasesService service = buildService(logIn: (_) => loginGate.future);
    await service.ensureConfigured('u1');
    service.activeTrial.value = ActiveTrial(
      productId: 'prism_pro_yearly',
      endsAt: DateTime.utc(2099, 11, 8),
      willRenew: true,
    );

    final Future<void> pendingSwitch = service.ensureConfigured('u2');
    await pumpEventQueue();

    expect(service.activeTrial.value, isNull);
    expect(resetTrialStateCalls, 2);
    expect(resetTrialKeepUsers, <String?>['u1', 'u2']);

    loginGate.complete();
    await pendingSwitch;
  });

  test('logout clears trial state even when RevenueCat was never configured', () async {
    final PurchasesService service = buildService();
    service.activeTrial.value = ActiveTrial(
      productId: 'prism_pro_yearly',
      endsAt: DateTime.utc(2099, 11, 8),
      willRenew: true,
    );

    await service.logOut();

    expect(service.activeTrial.value, isNull);
    expect(resetTrialStateCalls, 1);
  });

  group('a cold start with a saved account (#526)', () {
    test('configures RevenueCat as the account, never as an anonymous ID that can take its subscription', () async {
      final List<String?> configuredUserIds = <String?>[];
      final PurchasesService service = buildService(
        configurePurchases: (PurchasesConfiguration configuration) async =>
            configuredUserIds.add(configuration.appUserID),
        apiKey: () => 'test-key',
      );

      await service.configureEarly();
      await service.ensureConfigured('u1');

      expect(configuredUserIds, <String?>['u1']);
      expect(loginCalls, isEmpty);
    });

    test('logs RevenueCat out when the saved account turns out to be signed out', () async {
      final List<String> nativeCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          nativeCalls.add(call.method);
          if (call.method == 'logOut') return _freeCustomerJson;
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
      final PurchasesService service = buildService(apiKey: () => 'test-key');
      await service.configureEarly();
      app_state.prismUser = profileUser(id: '', loggedIn: false);

      await service.ensureConfigured('');

      expect(nativeCalls, <String>['logOut']);
    });
  });

  group('a paid account that RevenueCat shows as free (#526)', () {
    late int storeSyncs;

    setUp(() {
      storeSyncs = 0;
      app_state.prismUser = profileUser(premium: true)..subscriptionTier = 'pro';
    });

    test('syncs the store purchases once and keeps Pro the sync brings back', () async {
      final PurchasesService service = buildService(
        getCustomerInfo: () async => storeSyncs == 0 ? _freeCustomer : _proCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isTrue);

      expect(storeSyncs, 1);
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
    });

    test('removes Pro when the store has no purchase either, and syncs only once', () async {
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isFalse);
      app_state.prismUser
        ..premium = true
        ..subscriptionTier = 'pro';
      expect(await service.checkAndPersistPremium(), isFalse);

      expect(storeSyncs, 1);
      expect(app_state.prismUser.premium, isFalse);
    });

    test('a failed store sync still applies the RevenueCat answer', () async {
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        syncPurchases: () async => throw PlatformException(code: 'offline'),
      );

      expect(await service.checkAndPersistPremium(), isFalse);
      expect(app_state.prismUser.premium, isFalse);
    });

    for (final bool failSync in <bool>[false, true]) {
      test('an account switch during recovery cannot revoke the new account (failure: $failSync)', () async {
        final gate = Completer<void>();
        final service = buildService(getCustomerInfo: () async => _freeCustomer, syncPurchases: () => gate.future);
        final pending = service.checkAndPersistPremium();
        await pumpEventQueue();
        app_state.prismUser = profileUser(id: 'other-user', premium: true)..subscriptionTier = 'pro';
        await service.ensureConfigured('other-user');
        if (failSync) {
          gate.completeError(PlatformException(code: 'offline'));
        } else {
          gate.complete();
        }
        await pending;
        expect(app_state.prismUser.premium, isTrue);
        expect(app_state.prismUser.subscriptionTier, 'pro');
        expect(syncCalls, 0);
      });
    }

    test('a failed recovery cannot overwrite a newer purchase check', () async {
      final gate = Completer<void>();
      bool paid = false;
      final service = buildService(
        getCustomerInfo: () async => paid ? _proCustomer : _freeCustomer,
        syncPurchases: () => gate.future,
      );
      final pending = service.checkAndPersistPremium();
      await pumpEventQueue();
      paid = true;
      expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.serverConfirmed);
      gate.completeError(PlatformException(code: 'offline'));
      await pending;
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
    });

    test('a free listener waits for recovery before local or server revocation', () async {
      final gate = Completer<void>();
      bool recovered = false;
      final service = buildService(
        getCustomerInfo: () async => recovered ? _proCustomer : _freeCustomer,
        syncPurchases: () async {
          storeSyncs++;
          await gate.future;
          recovered = true;
        },
      );
      final pending = service.checkAndPersistPremium();
      await pumpEventQueue();
      listeners.single(_freeCustomer);
      await pumpEventQueue();
      expect(app_state.prismUser.premium, isTrue);
      expect(syncCalls, 0);
      gate.complete();
      expect(await pending, isTrue);
      await pumpEventQueue();
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(storeSyncs, 1);
    });

    test('a recovery read cannot overwrite a newer paid listener', () async {
      final gate = Completer<CustomerInfo>();
      int reads = 0;
      final service = buildService(
        getCustomerInfo: () async => ++reads == 1 ? _freeCustomer : gate.future,
        syncPurchases: () async => storeSyncs++,
      );
      final pending = service.checkAndPersistPremium();
      await pumpEventQueue();
      listeners.single(_proCustomer);
      await pumpEventQueue();
      expect(app_state.prismUser.premium, isTrue);
      gate.complete(_freeCustomer);
      await pending;
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
    });

    testWidgets('store recovery and its reread share one ten-second deadline', (tester) async {
      final gate = Completer<void>();
      final reread = Completer<CustomerInfo>();
      int reads = 0;
      bool finished = false;
      final service = buildService(
        getCustomerInfo: () async => ++reads == 1 ? _freeCustomer : reread.future,
        syncPurchases: () => gate.future,
      );
      final pending = service.checkAndPersistPremium().then((value) => finished = true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(finished, isTrue);
      expect(app_state.prismUser.premium, isFalse);
      reread.complete(_proCustomer);
      await tester.pump();
      await pending;
      expect(app_state.prismUser.premium, isFalse);
    });

    test('logout during recovery cannot overwrite guest access', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async => call.method == 'logOut' ? _freeCustomerJson : null,
      );
      final gate = Completer<void>();
      final service = buildService(getCustomerInfo: () async => _freeCustomer, syncPurchases: () => gate.future);
      final pending = service.checkAndPersistPremium();
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: '', loggedIn: false, premium: true)..subscriptionTier = 'pro';
      await service.logOut();
      gate.complete();
      await pending;
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(syncCalls, 0);
    });

    for (final bool restoring in <bool>[false, true]) {
      test('a successful recovery cannot overwrite a newer forced result (restore: $restoring)', () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('purchases_flutter'),
          (call) async => call.method == 'restorePurchases' ? _proCustomerJson : null,
        );
        final gate = Completer<void>();
        bool paid = false;
        final service = buildService(
          getCustomerInfo: () async => paid ? _proCustomer : _freeCustomer,
          syncPurchases: () => gate.future,
        );
        final pending = service.checkAndPersistPremium();
        await pumpEventQueue();
        paid = true;
        expect(
          await (restoring ? service.restore() : service.checkPurchaseEntitlement()),
          PurchaseEntitlementStatus.serverConfirmed,
        );
        paid = false;
        gate.complete();
        await pending;
        expect(app_state.prismUser.premium, isTrue);
        expect(app_state.prismUser.subscriptionTier, 'pro');
      });
    }

    test('a paid guest never syncs the store before removing access', () async {
      await getIt.reset();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      addTearDown(getIt.reset);
      await settings.set('lastSyncedSubscription.', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      app_state.prismUser = profileUser(id: '', loggedIn: false, premium: true)..subscriptionTier = 'pro';
      final service = buildService(getCustomerInfo: () async => _freeCustomer, syncPurchases: () async => storeSyncs++);
      expect(await service.checkAndPersistPremium(), isFalse);
      expect(app_state.prismUser.premium, isFalse);
      expect(storeSyncs, 0);
    });

    test('a forced check does not perform automatic store recovery', () async {
      final service = buildService(getCustomerInfo: () async => _freeCustomer, syncPurchases: () async => storeSyncs++);
      expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.none);
      expect(app_state.prismUser.premium, isFalse);
      expect(storeSyncs, 0);
    });

    test('an account the server already marked free still recovers when this phone last confirmed Pro', () async {
      await getIt.reset();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      addTearDown(getIt.reset);
      await settings.set('lastSyncedSubscription.u1', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      app_state.prismUser = profileUser();
      final PurchasesService service = buildService(
        getCustomerInfo: () async => storeSyncs == 0 ? _freeCustomer : _proCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isTrue);

      expect(storeSyncs, 1);
      expect(app_state.prismUser.premium, isTrue);
    });

    test('a valid stale paid confirmation triggers recovery after a cold launch', () async {
      await getIt.reset();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      addTearDown(getIt.reset);
      final int old = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
      await settings.set('lastSyncedSubscription.u1', 'pro|$old');
      app_state.prismUser = profileUser();
      final PurchasesService service = buildService(
        getCustomerInfo: () async => storeSyncs == 0 ? _freeCustomer : _proCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isTrue);
      expect(storeSyncs, 1);
      expect(app_state.prismUser.premium, isTrue);
    });

    test('saved paid confirmation for another uid does not trigger recovery', () async {
      await getIt.reset();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      addTearDown(getIt.reset);
      await settings.set('lastSyncedSubscription.u2', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      app_state.prismUser = profileUser();
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isFalse);
      expect(storeSyncs, 0);
    });

    test('a free server confirmation prevents recovery on the next cold launch', () async {
      await getIt.reset();
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      addTearDown(getIt.reset);
      await settings.set('lastSyncedSubscription.u1', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      app_state.prismUser = profileUser();
      PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      expect(await service.checkAndPersistPremium(), isFalse);
      expect(storeSyncs, 1);

      service = buildService(getCustomerInfo: () async => _freeCustomer, syncPurchases: () async => storeSyncs++);
      expect(await service.checkAndPersistPremium(), isFalse);
      expect(storeSyncs, 1);
    });

    for (final Object? malformed in <Object?>[
      'pro',
      'pro|not-a-timestamp',
      'pro|-1',
      'pro|9223372036854775807',
      'pro|1|extra',
      1,
    ]) {
      test('malformed saved subscription state $malformed does not trigger recovery', () async {
        await getIt.reset();
        final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
        getIt.registerSingleton<SettingsLocalDataSource>(settings);
        addTearDown(getIt.reset);
        await settings.set('lastSyncedSubscription.u1', malformed);
        app_state.prismUser = profileUser();
        final PurchasesService service = buildService(
          getCustomerInfo: () async => _freeCustomer,
          syncPurchases: () async => storeSyncs++,
        );

        expect(await service.checkAndPersistPremium(), isFalse);
        expect(storeSyncs, 0);
        expect(app_state.prismUser.premium, isFalse);
      });
    }

    test('a free account never syncs the store', () async {
      app_state.prismUser = profileUser();
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        syncPurchases: () async => storeSyncs++,
      );

      await service.checkAndPersistPremium();

      expect(storeSyncs, 0);
    });
  });

  test(
    'configureEarly defers anonymous non-Pro guests until paywall/restore and configures known Pro guests',
    () async {
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      int guestConfigures = 0;
      final PurchasesService deferred = buildService(
        apiKey: () => 'test-key',
        configurePurchases: (_) async => guestConfigures++,
      );

      await deferred.configureEarly();
      expect(guestConfigures, 0);

      // Tapping paywall/restore explicitly configures on demand.
      await deferred.ensureConfigured('');
      expect(guestConfigures, 1);

      // A guest with a stored Pro entitlement still configures early without clearing the trial reminder.
      app_state.prismUser = profileUser(id: '', loggedIn: false, premium: true);
      ActiveTrial? trialAtConfigure;
      late PurchasesService service;
      service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async => trialAtConfigure = service.activeTrial.value,
        apiKey: () => 'test-key',
        resetTrialState: ({String? keepUserId}) async {
          resetTrialStateCalls++;
          resetTrialKeepUsers.add(keepUserId);
        },
      );
      service.activeTrial.value = ActiveTrial(
        productId: 'prism_pro_yearly',
        endsAt: DateTime.utc(2099, 11, 8),
        willRenew: true,
      );

      await service.configureEarly();

      expect(trialAtConfigure, isNotNull);
      expect(resetTrialStateCalls, 1, reason: 'only the explicit ensureConfigured("") above cleared trial state');
    },
  );

  test('a confirmed guest setup clears the prior account trial reminder', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final PurchasesService service = buildService();

    await service.ensureConfigured('');

    expect(resetTrialStateCalls, 1);
    expect(resetTrialKeepUsers, <String?>[null]);
  });

  test('a cold-start login clears another user reminder but preserves the target user reminder', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final PurchasesService service = buildService(apiKey: () => 'test-key');
    await service.configureEarly();
    app_state.prismUser = profileUser(id: 'u2');

    await service.ensureConfigured('u2');

    expect(resetTrialKeepUsers, <String?>['u2']);
  });

  test('applying a trial CustomerInfo exposes it as Pro with its store expiry', () async {
    final PurchasesService service = buildService(getCustomerInfo: () async => _trialCustomer);
    await service.ensureConfigured('u1');

    expect(await service.checkAndPersistPremium(), isTrue);
    expect(app_state.prismUser.subscriptionTier, 'pro');
    expect(service.activeTrial.value?.endsAt, DateTime.utc(2099, 11, 8));
  });

  test('ignores an anonymous customer-info callback while signing in', () async {
    final Completer<void> loginGate = Completer<void>();
    final PurchasesService service = buildService(
      logIn: (String userId) async {
        loginCalls.add(userId);
        await loginGate.future;
      },
      apiKey: () => 'test-key',
    );

    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await service.ensureConfigured('');
    app_state.prismUser = profileUser(premium: true)..subscriptionTier = 'pro';
    final Future<void> login = service.ensureConfigured('u1');
    await Future<void>.delayed(Duration.zero);

    listeners.single(_freeCustomer);
    await pumpEventQueue();

    expect(app_state.prismUser.premium, isTrue);
    expect(app_state.prismUser.subscriptionTier, 'pro');

    loginGate.complete();
    await login;
  });

  test('an anonymous customer-info response cannot replace the signed-in account state', () async {
    final Completer<CustomerInfo> customerInfoGate = Completer<CustomerInfo>();
    final PurchasesService service = buildService(getCustomerInfo: () => customerInfoGate.future);
    app_state.prismUser
      ..id = ''
      ..premium = false;

    final Future<bool> pendingCheck = service.checkAndPersistPremium();
    await Future<void>.delayed(Duration.zero);
    app_state.prismUser
      ..id = 'user-1'
      ..premium = true
      ..subscriptionTier = 'pro';
    await service.ensureConfigured('user-1');
    customerInfoGate.complete(_freeCustomer);

    expect(await pendingCheck, isTrue);
    expect(app_state.prismUser.premium, isTrue);
    expect(app_state.prismUser.subscriptionTier, 'pro');
  });

  test('a forced check does not report cached premium when the customer-info request fails', () async {
    app_state.prismUser = profileUser(premium: true);
    final PurchasesService service = buildService(
      getCustomerInfo: () async => throw PlatformException(code: 'offline'),
    );

    expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
    expect(app_state.prismUser.premium, isTrue);
    expect(syncCalls, 0);
  });

  testWidgets('customer-info refresh returns after the paywall load timeout', (WidgetTester tester) async {
    final Completer<CustomerInfo> customerInfo = Completer<CustomerInfo>();
    app_state.prismUser = profileUser();
    final PurchasesService service = buildService(getCustomerInfo: () => customerInfo.future);
    final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
    bool settled = false;
    unawaited(pending.then((_) => settled = true));

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    expect(settled, isTrue);
    expect(await pending, isFalse);
    customerInfo.complete(_proCustomer);
  });

  test('a forced check does not report cached premium for a guest without server acknowledgment', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final PurchasesService service = buildService(getCustomerInfo: () async => _proCustomer);

    expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
    expect(app_state.prismUser.premium, isTrue);
    expect(syncCalls, 0);
  });

  test('a background guest refresh still applies the local RevenueCat entitlement', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final PurchasesService service = buildService(getCustomerInfo: () async => _proCustomer);

    expect(await service.checkAndPersistPremium(), isTrue);
    expect(app_state.prismUser.premium, isTrue);
    expect(syncCalls, 0);
  });

  test('fresh guest purchase status is local-only and the forced bool remains server-only', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final PurchasesService service = buildService(getCustomerInfo: () async => _proCustomer);

    expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.guestSignInRequired);
    expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
    expect(app_state.prismUser.premium, isTrue);
    expect(syncCalls, 0);
  });

  test('cached guest premium is not store success when the fresh customer-info request fails', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false, premium: true);
    final PurchasesService service = buildService(
      getCustomerInfo: () async => throw PlatformException(code: 'offline'),
    );

    expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.none);
    expect(app_state.prismUser.premium, isTrue);
    expect(syncCalls, 0);
  });

  test('a guest without a paid store entitlement is not reported as local success', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false, premium: true);
    final PurchasesService service = buildService(getCustomerInfo: () async => _freeCustomer);

    expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.none);
    expect(app_state.prismUser.premium, isFalse);
    expect(syncCalls, 0);
  });

  test('guest purchase status is discarded if the account changes during the store check', () async {
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    final customerInfo = Completer<CustomerInfo>();
    final PurchasesService service = buildService(getCustomerInfo: () => customerInfo.future);
    final pending = service.checkPurchaseEntitlement();
    await pumpEventQueue();
    app_state.prismUser = profileUser(premium: true);
    customerInfo.complete(_proCustomer);

    expect(await pending, PurchaseEntitlementStatus.none);
    expect(syncCalls, 0);
  });

  test('a forced check aborted by an identity change does not return the new account cached premium', () async {
    final Completer<CustomerInfo> customerInfo = Completer<CustomerInfo>();
    final PurchasesService service = buildService(getCustomerInfo: () => customerInfo.future);

    final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
    await pumpEventQueue();
    app_state.prismUser = profileUser(premium: true)..id = 'other-user';
    customerInfo.complete(_proCustomer);

    expect(await pending, isFalse);
    expect(syncCalls, 0);
  });

  test('registers one customer info listener, however often it is asked', () {
    final service = buildService();

    service.registerCustomerInfoListener();
    service.registerCustomerInfoListener();

    expect(listeners, hasLength(1));
  });

  test('a customer info update from the store re-derives premium and syncs it', () async {
    final PurchasesService service = buildService();
    await service.ensureConfigured('u1');
    service.registerCustomerInfoListener();

    listeners.single(_freeCustomer);
    await pumpEventQueue();

    expect(app_state.prismUser.premium, isFalse);
    expect(app_state.prismUser.subscriptionTier, 'free');
    expect(syncCalls, 1);
  });

  test('syncSubscription is retried once after a failure', () async {
    failuresLeft = 1;
    final PurchasesService service = buildService();
    await service.ensureConfigured('u1');
    service.registerCustomerInfoListener();

    listeners.single(_freeCustomer);
    await pumpEventQueue();

    expect(syncCalls, 2);
  });

  test('a malformed syncSubscription reply is retried once and then given up on', () async {
    final PurchasesService service = PurchasesService.forTesting(
      addCustomerInfoListener: listeners.add,
      syncSubscription: () async {
        syncCalls += 1;
        return <String, dynamic>{'premium': 'yes'};
      },
      configurePurchases: (_) async {},
      logIn: (_) async {},
    );
    await service.ensureConfigured('u1');
    service.registerCustomerInfoListener();

    listeners.single(_freeCustomer);
    await pumpEventQueue();

    expect(syncCalls, 2);
  });

  test('a second failure is given up on without throwing', () async {
    failuresLeft = 5;
    final PurchasesService service = buildService();
    await service.ensureConfigured('u1');
    service.registerCustomerInfoListener();

    listeners.single(_freeCustomer);
    await pumpEventQueue();

    expect(syncCalls, 2);
    expect(app_state.prismUser.premium, isFalse);
  });

  group('subscription sync skip', () {
    late SettingsLocalDataSource settings;

    setUp(() async {
      await getIt.reset();
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
    });
    tearDown(() => getIt.reset());

    Future<void> storeUpdate(PurchasesService service, CustomerInfo info) async {
      await service.ensureConfigured('u1');
      service.registerCustomerInfoListener();
      listeners.single(info);
      await pumpEventQueue();
    }

    test('an unchanged tier synced under 24 hours ago is not synced again', () async {
      await settings.set('lastSyncedSubscription.u1', 'free|${DateTime.now().millisecondsSinceEpoch}');
      await storeUpdate(buildService(), _freeCustomer);
      expect(syncCalls, 0);
    });

    test('an unchanged tier synced over 24 hours ago is synced again and remembered', () async {
      final int old = DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch;
      await settings.set('lastSyncedSubscription.u1', 'free|$old');
      await storeUpdate(buildService(), _freeCustomer);
      expect(syncCalls, 1);
      final String saved = settings.get<String>('lastSyncedSubscription.u1', defaultValue: '');
      expect(saved.split('|').first, 'free');
      expect(int.parse(saved.split('|').last), greaterThan(old));
    });

    test('a changed tier is synced even when the last sync was recent', () async {
      await settings.set('lastSyncedSubscription.u1', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      await storeUpdate(buildService(), _freeCustomer);
      expect(syncCalls, 1);
    });

    test('a failed sync is not remembered', () async {
      failuresLeft = 5;
      await storeUpdate(buildService(), _freeCustomer);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: ''), isEmpty);
    });

    test('a server cooldown returning Free does not cache an unconfirmed Pro tier', () async {
      final CoinsTestBackend backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser = profileUser();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
          StandardMessageCodec(),
        ),
        (_) async {
          syncCalls++;
          return <Object?>[
            <String, Object?>{'premium': false, 'subscriptionTier': 'free'},
          ];
        },
      );
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _proCustomer,
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
      await pumpEventQueue();
      await service.checkAndPersistPremium();

      expect(syncCalls, 4);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: '').split('|').first, 'free');
    });

    test('a forced sync asks again until the server holds the paid tier', () async {
      final List<String> replies = <String>['free', 'free', 'pro'];
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          final String tier = replies[syncCalls++];
          return <String, dynamic>{'premium': tier != 'free', 'subscriptionTier': tier};
        },
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isTrue);
      expect(syncCalls, 3);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: '').split('|').first, 'pro');
    });

    test('a forced sync stops after three answers without the paid tier and reports it unconfirmed', () async {
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          syncCalls++;
          return <String, dynamic>{'premium': false, 'subscriptionTier': 'free'};
        },
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
      expect(syncCalls, 3);
      expect(app_state.prismUser.premium, isTrue);
    });

    test('an inconsistent premium flag does not confirm a paid tier', () async {
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async => <String, dynamic>{'premium': false, 'subscriptionTier': 'pro'},
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
    });

    test('a background sync does not ask again when the server answers with another tier', () async {
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          syncCalls++;
          return <String, dynamic>{'premium': false, 'subscriptionTier': 'free'};
        },
      );

      expect(await service.checkAndPersistPremium(), isTrue);
      expect(syncCalls, 1);
    });

    test('a server cooldown returning Pro does not cache an unconfirmed revocation', () async {
      final CoinsTestBackend backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser = profileUser(premium: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
          StandardMessageCodec(),
        ),
        (_) async {
          syncCalls++;
          return <Object?>[
            <String, Object?>{'premium': true, 'subscriptionTier': 'pro'},
          ];
        },
      );
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _freeCustomer,
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
      expect(syncCalls, 1);
      await pumpEventQueue();
      await service.checkAndPersistPremium();

      expect(syncCalls, 2);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: '').split('|').first, 'pro');
    });

    test('a forced sync waits for server confirmation before allowing premium actions', () async {
      await settings.set('lastSyncedSubscription.u1', 'pro|${DateTime.now().millisecondsSinceEpoch}');
      final Completer<void> release = Completer<void>();
      int forcedCalls = 0;
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        syncSubscription: () {
          forcedCalls++;
          return release.future.then((_) => <String, dynamic>{'premium': true, 'subscriptionTier': 'pro'});
        },
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
      );

      bool returned = false;
      final Future<bool> premium = service.checkAndPersistPremium(forceSync: true).then((value) {
        returned = true;
        return value;
      });
      await pumpEventQueue();

      expect(forcedCalls, 1);
      expect(release.isCompleted, isFalse);
      expect(returned, isFalse);
      release.complete();
      expect(await premium, isTrue);
    });

    test('a forced sync does not retry as a different account after the owner switches', () async {
      final Completer<Map<String, dynamic>> response = Completer<Map<String, dynamic>>();
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () {
          syncCalls++;
          if (syncCalls == 1) return response.future;
          return Future<Map<String, dynamic>>.value(<String, dynamic>{'premium': true, 'subscriptionTier': 'pro'});
        },
      );

      final Future<bool> premium = service.checkAndPersistPremium(forceSync: true);
      await pumpEventQueue();
      app_state.prismUser = profileUser()..id = 'other-user';
      response.completeError(StateError('offline'));
      await pumpEventQueue();
      await premium;

      expect(syncCalls, 1);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: ''), isEmpty);
    });

    test('a successful old-account response cannot confirm a forced sync after an identity switch', () async {
      final Completer<Map<String, dynamic>> response = Completer<Map<String, dynamic>>();
      int calls = 0;
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () {
          calls++;
          return response.future;
        },
      );

      final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: 'other-user');
      response.complete(<String, dynamic>{'premium': true, 'subscriptionTier': 'pro'});

      expect(await pending, isFalse);
      expect(calls, 1);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: ''), isEmpty);
      expect(app_state.prismUser.premium, isFalse);
    });

    test('an account switch away and back invalidates a pending paid-tier retry', () async {
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        confirmRetryDelay: const Duration(seconds: 1),
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          syncCalls++;
          return <String, dynamic>{'premium': false, 'subscriptionTier': 'free'};
        },
      );

      final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
      await pumpEventQueue();
      await service.ensureConfigured('other-user');
      await service.ensureConfigured('u1');

      expect(await pending, isFalse);
      expect(syncCalls, 1);
    });

    testWidgets('paid-tier mismatch waits past the server cooldown while Free mismatch waits six seconds', (
      WidgetTester tester,
    ) async {
      final List<String> replies = <String>['free', 'lifetime', 'pro'];
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        confirmRetryDelay: const Duration(seconds: 6),
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          final String tier = replies[syncCalls++];
          return <String, dynamic>{'premium': tier != 'free', 'subscriptionTier': tier};
        },
      );
      bool? result;
      unawaited(service.checkAndPersistPremium(forceSync: true).then((value) => result = value));

      await tester.pump();
      expect(syncCalls, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(syncCalls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(syncCalls, 2);
      await tester.pump(const Duration(seconds: 30));
      expect(syncCalls, 2);
      await tester.pump(const Duration(seconds: 1));
      expect(syncCalls, 3);
      expect(result, isTrue);
    });

    test('a newer store revocation invalidates a pending forced paid-tier acknowledgment', () async {
      final Completer<Map<String, dynamic>> forcedResponse = Completer<Map<String, dynamic>>();
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () {
          syncCalls++;
          if (syncCalls == 1) return forcedResponse.future;
          return Future<Map<String, dynamic>>.value(<String, dynamic>{'premium': false, 'subscriptionTier': 'free'});
        },
      );
      await service.ensureConfigured('u1');
      service.registerCustomerInfoListener();

      final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
      await pumpEventQueue();
      listeners.single(_freeCustomer);
      await pumpEventQueue();
      forcedResponse.complete(<String, dynamic>{'premium': true, 'subscriptionTier': 'pro'});

      expect(await pending, isFalse);
      expect(app_state.prismUser.premium, isFalse);
    });

    test('mixed sync errors and cooldown mismatches remain bounded', () async {
      final List<Object?> replies = <Object?>[
        <String, dynamic>{'premium': false, 'subscriptionTier': 'free'},
        StateError('offline'),
        <String, dynamic>{'premium': false, 'subscriptionTier': 'free'},
        StateError('offline'),
      ];
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () async {
          final Object? reply = replies[syncCalls++];
          if (reply is Error) throw reply;
          return reply! as Map<String, dynamic>;
        },
      );

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);
      expect(syncCalls, 4);
    });

    test('a forced check aborted by a sync error after an identity switch does not report success', () async {
      final Completer<Map<String, dynamic>> response = Completer<Map<String, dynamic>>();
      int calls = 0;
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        getCustomerInfo: () async => _proCustomer,
        syncSubscription: () {
          calls++;
          return response.future;
        },
      );

      final Future<bool> pending = service.checkAndPersistPremium(forceSync: true);
      await pumpEventQueue();
      app_state.prismUser = profileUser(premium: true)..id = 'other-user';
      response.completeError(StateError('offline'));

      expect(await pending, isFalse);
      expect(calls, 1);
      expect(settings.get<String>('lastSyncedSubscription.u1', defaultValue: ''), isEmpty);
    });

    test('restore does not sync or apply restored info to a different account', () async {
      final Completer<Object?> restoreResult = Completer<Object?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          if (call.method == 'restorePurchases') return restoreResult.future;
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _freeCustomer,
        apiKey: () => 'test-key',
      );

      final Future<PurchaseEntitlementStatus> pending = service.restore();
      await pumpEventQueue();
      app_state.prismUser = profileUser(id: 'other-user');
      restoreResult.complete(_freeCustomerJson);

      expect(await pending, PurchaseEntitlementStatus.none);
      expect(syncCalls, 0);
      expect(app_state.prismUser.premium, isFalse);
    });

    test('restore applies the returned customer info without making a second store read', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          if (call.method == 'restorePurchases') return _freeCustomerJson;
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
      int customerInfoReads = 0;
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async {
          customerInfoReads++;
          return _proCustomer;
        },
        syncSubscription: () async {
          syncCalls++;
          return <String, dynamic>{'premium': false, 'subscriptionTier': 'free'};
        },
      );

      expect(await service.restore(), PurchaseEntitlementStatus.none);
      expect(customerInfoReads, 0);
      expect(syncCalls, 1);
      expect(app_state.prismUser.subscriptionTier, 'free');
    });

    test('a paid notification from the restore itself does not reject the restore', () async {
      final Completer<Object?> restoreResult = Completer<Object?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          if (call.method == 'restorePurchases') return restoreResult.future;
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
      final PurchasesService service = buildService(
        getCustomerInfo: () async => _proCustomer,
        apiKey: () => 'test-key',
      );

      final Future<PurchaseEntitlementStatus> pending = service.restore();
      await pumpEventQueue();
      for (final CustomerInfoUpdateListener listener in listeners) {
        listener(_proCustomer);
      }
      await pumpEventQueue();
      restoreResult.complete(_proCustomerJson);

      expect(await pending, PurchaseEntitlementStatus.serverConfirmed);
      expect(app_state.prismUser.premium, isTrue);
    });
  });

  test('store offering failures return no offering and blank placements never reach the SDK', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) {
        calls.add(call);
        return Future<Object?>.error(PlatformException(code: 'offline', message: 'Store unavailable'));
      },
    );
    final service = buildService();

    expect(await service.getCurrentOfferingForPlacement('   '), isNull);
    expect(calls, isEmpty);
    expect(await service.getOfferings(), isNull);
    expect(await service.getCurrentOfferingForPlacement('  main_upsell  '), isNull);
    expect(calls.map((call) => call.method), <String>['getOfferings', 'getCurrentOfferingForPlacement']);
    expect(calls.last.arguments, <String, Object?>{'placementIdentifier': 'main_upsell'});
  });

  group('proOffering', () {
    late int placementCalls;
    late int offeringsCalls;

    Map<String, Object?> offeringJson(String id) => <String, Object?>{
      'identifier': id,
      'serverDescription': '',
      'metadata': <String, Object?>{},
      'availablePackages': <Object?>[],
    };

    void mockStore({required Future<Object?> Function() placement, Future<Object?> Function()? offerings}) {
      placementCalls = 0;
      offeringsCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          switch (call.method) {
            case 'setLogLevel':
              return null;
            case 'getCurrentOfferingForPlacement':
              placementCalls++;
              return placement();
            case 'getOfferings':
              offeringsCalls++;
              return (offerings ?? () async => <String, Object?>{'all': <String, Object?>{}})();
          }
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
    }

    Future<Object?> catalogWithV3Default() async => <String, Object?>{
      'all': <String, Object?>{'v3_default': offeringJson('v3_default')},
    };

    test('returns a v3 placement offering and skips the catalog', () async {
      mockStore(placement: () async => offeringJson('v3_weekly'), offerings: catalogWithV3Default);

      expect((await buildService().proOffering())?.identifier, 'v3_weekly');
      expect(offeringsCalls, 0);
    });

    final Map<String, Future<Object?> Function()> fallbackPlacements = <String, Future<Object?> Function()>{
      'null': () async => null,
      'default': () async => offeringJson('default'),
      'ultra': () async => offeringJson('ultra'),
      'platform error': () async => throw PlatformException(code: 'offline'),
      'malformed': () async => <String, Object?>{'identifier': 123},
    };
    fallbackPlacements.forEach((String name, Future<Object?> Function() placement) {
      test('falls back to v3_default when the placement is $name', () async {
        mockStore(placement: placement, offerings: catalogWithV3Default);

        expect((await buildService().proOffering())?.identifier, 'v3_default');
        expect(offeringsCalls, 1);
      });
    });

    test('returns null when the placement and the catalog both come up empty', () async {
      mockStore(placement: () async => null);
      expect(await buildService().proOffering(), isNull);

      mockStore(
        placement: () async => offeringJson('default'),
        offerings: () async => throw PlatformException(code: 'offline'),
      );
      expect(await buildService().proOffering(), isNull);
    });

    test('a timed out placement lookup never starts a late catalog fetch', () async {
      final Completer<Object?> placement = Completer<Object?>();
      mockStore(placement: () => placement.future, offerings: catalogWithV3Default);

      await expectLater(
        buildService().proOffering(timeout: const Duration(milliseconds: 20)),
        throwsA(isA<TimeoutException>()),
      );
      placement.complete(null);
      await pumpEventQueue();

      expect(offeringsCalls, 0);
    });

    test('one timeout bounds the placement lookup and the catalog fetch together', () async {
      mockStore(placement: () async => offeringJson('default'), offerings: () => Completer<Object?>().future);

      await expectLater(
        buildService().proOffering(timeout: const Duration(milliseconds: 40)),
        throwsA(isA<TimeoutException>()),
      );
      expect(offeringsCalls, 1);
    });

    for (final String placed in <String>['default', 'v3_weekly']) {
      test('an account switch during a "$placed" placement lookup returns null', () async {
        final Completer<Object?> placement = Completer<Object?>();
        mockStore(placement: () => placement.future, offerings: catalogWithV3Default);
        final PurchasesService service = buildService();
        await service.ensureConfigured('u1');

        final Future<Offering?> pending = service.proOffering();
        await pumpEventQueue();
        expect(placementCalls, 1);
        await service.ensureConfigured('u2');
        placement.complete(offeringJson(placed));

        expect(await pending, isNull);
        expect(offeringsCalls, 0);
      });
    }
  });

  test('logout avoids the native SDK before setup, tolerates anonymous users and propagates store failures', () async {
    final calls = <String>[];
    var anonymous = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) async {
        calls.add(call.method);
        if (call.method == 'setLogLevel') return null;
        throw PlatformException(code: anonymous ? '22' : 'offline', message: 'Store error');
      },
    );
    final service = buildService();

    await service.logOut();
    expect(calls, isEmpty);
    await service.ensureConfigured('u1');
    await service.logOut();
    anonymous = false;
    await expectLater(service.logOut(), throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'offline')));
    expect(calls.where((method) => method == 'logOut'), hasLength(2));
  });

  test('restore propagates store failure rather than reporting no purchases', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) async {
        if (call.method == 'setLogLevel') return null;
        throw PlatformException(code: 'offline', message: 'Store unavailable');
      },
    );
    final service = buildService();

    await expectLater(service.restore(), throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'offline')));
    expect(syncCalls, 0);
    expect(app_state.prismUser.premium, isTrue);
  });

  group('restore and cold start reapply RevenueCat state', () {
    late int restoreCalls;

    setUp(() {
      restoreCalls = 0;
      app_state.prismUser = profileUser();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (call) async {
          if (call.method == 'setLogLevel') return null;
          if (call.method == 'restorePurchases') {
            restoreCalls++;
            return _proCustomerJson;
          }
          throw StateError('Unexpected RevenueCat call: ${call.method}');
        },
      );
    });

    test('a restore reapplies Pro that the account lost and the server confirms it', () async {
      final service = buildService();

      expect(await service.restore(), PurchaseEntitlementStatus.serverConfirmed);
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(syncCalls, 1);
    });

    test('a restore that cannot sign in to RevenueCat throws and keeps the stored tier', () async {
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      final service = buildService(
        apiKey: () => 'test-key',
        logIn: (_) async => throw PlatformException(code: 'login_failed'),
      );
      await service.ensureConfigured('');
      app_state.prismUser = profileUser(premium: true)..subscriptionTier = 'pro';

      await expectLater(service.restore(), throwsA(isA<PlatformException>()));
      expect(restoreCalls, 0);
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(syncCalls, 0);
    });

    test('a background read that began before a restore cannot undo the restored Pro', () async {
      final staleRead = Completer<CustomerInfo>();
      final service = buildService(getCustomerInfo: () => staleRead.future);
      final Future<bool> background = service.checkAndPersistPremium();
      await pumpEventQueue();

      expect(await service.restore(), PurchaseEntitlementStatus.serverConfirmed);
      staleRead.complete(_freeCustomer);

      expect(await background, isTrue);
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
      expect(syncCalls, 1);
    });

    test('a background read that lands during the restore confirmation does not report no purchases', () async {
      final staleRead = Completer<CustomerInfo>();
      final serverReply = Completer<void>();
      final service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () => staleRead.future,
        syncSubscription: () async {
          syncCalls++;
          await serverReply.future;
          return <String, dynamic>{'premium': true, 'subscriptionTier': 'pro'};
        },
      );
      final Future<bool> background = service.checkAndPersistPremium();
      await pumpEventQueue();
      final Future<PurchaseEntitlementStatus> restored = service.restore();
      await pumpEventQueue();

      staleRead.complete(_freeCustomer);
      await pumpEventQueue();
      serverReply.complete();

      expect(await restored, PurchaseEntitlementStatus.serverConfirmed);
      await background;
      expect(app_state.prismUser.premium, isTrue);
      expect(syncCalls, 1);
    });

    test('a background read that began before a purchase check cannot undo the purchase', () async {
      final staleRead = Completer<CustomerInfo>();
      int reads = 0;
      final service = buildService(
        getCustomerInfo: () => ++reads == 1 ? staleRead.future : Future<CustomerInfo>.value(_proCustomer),
      );
      final Future<bool> background = service.checkAndPersistPremium();
      await pumpEventQueue();

      expect(await service.checkPurchaseEntitlement(), PurchaseEntitlementStatus.serverConfirmed);
      staleRead.complete(_freeCustomer);
      await background;

      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
    });

    test('a store update received before a purchase check cannot undo the purchase', () async {
      final service = buildService(getCustomerInfo: () async => _proCustomer);
      await service.ensureConfigured('u1');

      listeners.single(_freeCustomer);
      final PurchaseEntitlementStatus status = await service.checkPurchaseEntitlement();
      await pumpEventQueue();

      expect(status, PurchaseEntitlementStatus.serverConfirmed);
      expect(app_state.prismUser.premium, isTrue);
      expect(app_state.prismUser.subscriptionTier, 'pro');
    });

    test('a revocation that arrives after a restore still clears Pro', () async {
      final service = buildService();
      expect(await service.restore(), PurchaseEntitlementStatus.serverConfirmed);

      listeners.single(_freeCustomer);
      await pumpEventQueue();

      expect(app_state.prismUser.premium, isFalse);
      expect(app_state.prismUser.subscriptionTier, 'free');
    });

    test('a restored account does not pass Pro to the next account', () async {
      String sdkUserId = '';
      final service = buildService(
        configurePurchases: (configuration) async => sdkUserId = configuration.appUserID ?? '',
        logIn: (userId) async => sdkUserId = userId,
        getCustomerInfo: () async => sdkUserId == 'u1' ? _proCustomer : _freeCustomer,
      );
      expect(await service.restore(), PurchaseEntitlementStatus.serverConfirmed);

      app_state.prismUser = profileUser(id: 'other-user', premium: true)..subscriptionTier = 'pro';
      expect(await service.checkAndPersistPremium(), isFalse);

      expect(sdkUserId, 'other-user');
      expect(app_state.prismUser.premium, isFalse);
      expect(app_state.prismUser.subscriptionTier, 'free');
    });

    for (final bool active in <bool>[true, false]) {
      test('a cold start applies RevenueCat active=$active over the opposite stored tier', () async {
        app_state.prismUser = profileUser(premium: !active)..subscriptionTier = active ? 'free' : 'pro';
        final service = buildService(
          apiKey: () => 'test-key',
          getCustomerInfo: () async => active ? _proCustomer : _freeCustomer,
        );
        await service.configureEarly();

        expect(await service.checkAndPersistPremium(), active);
        expect(app_state.prismUser.premium, active);
        expect(app_state.prismUser.subscriptionTier, active ? 'pro' : 'free');
        expect(loginCalls, isEmpty);
        expect(syncCalls, 1);
      });
    }

    for (final String failure in <String>['sign-in', 'read']) {
      test('a cold start keeps stored Pro when the RevenueCat $failure fails', () async {
        app_state.prismUser = profileUser(premium: true)..subscriptionTier = 'pro';
        final service = buildService(
          apiKey: () => 'test-key',
          logIn: (_) async {
            if (failure == 'sign-in') throw PlatformException(code: 'offline');
          },
          getCustomerInfo: () async => throw PlatformException(code: 'offline'),
        );
        await service.configureEarly();

        expect(await service.checkAndPersistPremium(), isTrue);
        expect(app_state.prismUser.premium, isTrue);
        expect(app_state.prismUser.subscriptionTier, 'pro');
        expect(syncCalls, 0);
      });
    }
  });

  group('subscription conversion event', () {
    late FakeAppAnalytics fakeAnalytics;

    setUp(() {
      fakeAnalytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = fakeAnalytics;
      app_state.prismUser = profileUser();
    });
    tearDown(AnalyticsRuntime.reset);

    int conversions() => fakeAnalytics.events.whereType<SubscriptionConversionEvent>().length;

    test('is not logged when premium is found by an entitlement refresh', () async {
      final PurchasesService service = buildService();
      await service.ensureConfigured('u1');
      service.registerCustomerInfoListener();

      listeners.single(_proCustomer);
      await pumpEventQueue();

      expect(app_state.prismUser.premium, isTrue);
      expect(conversions(), 0);
    });

    test('repeated entitlement refreshes cannot fabricate a purchase or revenue', () async {
      final PurchasesService service = buildService(getCustomerInfo: () async => _proCustomer);
      await service.checkAndPersistPremium();
      await service.checkAndPersistPremium();

      expect(app_state.prismUser.premium, isTrue);
      expect(fakeAnalytics.events.whereType<SubscriptionConversionEvent>(), isEmpty);
      expect(fakeAnalytics.events.whereType<PurchaseVerifiedEvent>(), isEmpty);
      expect(fakeAnalytics.events.whereType<RevenueRecordedEvent>(), isEmpty);
    });

    test('a failed forced sync emits one failed refresh event', () async {
      failuresLeft = 5;
      app_state.prismUser = profileUser(premium: true);
      final PurchasesService service = buildService(getCustomerInfo: () async => _proCustomer);

      expect(await service.checkAndPersistPremium(forceSync: true), isFalse);

      await AnalyticsRuntime.instance.flush();
      final List<SubscriptionEntitlementRefreshEvent> events = fakeAnalytics.events
          .whereType<SubscriptionEntitlementRefreshEvent>()
          .toList();
      expect(events, hasLength(1));
      expect(events.single.result, SubscriptionEntitlementRefreshResultValue.failure);
    });
  });

  group('customer info apply deduplication', () {
    late FakeAppAnalytics fakeAnalytics;

    setUp(() {
      fakeAnalytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = fakeAnalytics;
      app_state.prismUser = profileUser();
    });

    tearDown(AnalyticsRuntime.reset);

    test('dedupes unchanged tier, activeEntitlements, and activeTrial on non-forced refreshes', () async {
      int customerInfoCallbacks = 0;
      CustomerInfo current = _trialCustomer;
      final PurchasesService service = PurchasesService.forTesting(
        addCustomerInfoListener: listeners.add,
        configurePurchases: (_) async {},
        logIn: (_) async {},
        getCustomerInfo: () async => current,
        onCustomerInfo: (_, {required String userId}) async => customerInfoCallbacks++,
        syncSubscription: () async {
          syncCalls++;
          return <String, dynamic>{
            'premium': app_state.prismUser.premium,
            'subscriptionTier': app_state.prismUser.subscriptionTier,
          };
        },
      );

      expect(await service.checkAndPersistPremium(), isTrue);
      await AnalyticsRuntime.instance.flush();
      expect(customerInfoCallbacks, 1);
      expect(syncCalls, 1);
      expect(fakeAnalytics.events.whereType<SubscriptionEntitlementRefreshEvent>(), hasLength(1));

      // Identical CustomerInfo via both polling and SDK listener must be deduped.
      expect(await service.checkAndPersistPremium(), isTrue);
      listeners.single(_trialCustomer);
      await pumpEventQueue();
      await AnalyticsRuntime.instance.flush();
      expect(customerInfoCallbacks, 1);
      expect(syncCalls, 1);
      expect(fakeAnalytics.events.whereType<SubscriptionEntitlementRefreshEvent>(), hasLength(1));

      // Forced sync always bypasses dedupe.
      expect(await service.checkAndPersistPremium(forceSync: true), isTrue);
      await AnalyticsRuntime.instance.flush();
      expect(customerInfoCallbacks, 2);
      expect(syncCalls, 2);
      expect(fakeAnalytics.events.whereType<SubscriptionEntitlementRefreshEvent>(), hasLength(2));

      // Change in activeTrial / activeEntitlements (trial -> paid Pro) bypasses dedupe.
      current = _proCustomer;
      expect(await service.checkAndPersistPremium(), isTrue);
      await AnalyticsRuntime.instance.flush();
      expect(customerInfoCallbacks, 3);
      expect(fakeAnalytics.events.whereType<SubscriptionEntitlementRefreshEvent>(), hasLength(3));

      // Explicit invalidation allows re-applying the same snapshot (e.g., after notification permission grant).
      service.invalidateAppliedCustomerInfo();
      expect(await service.checkAndPersistPremium(), isTrue);
      await AnalyticsRuntime.instance.flush();
      expect(customerInfoCallbacks, 4);
      expect(fakeAnalytics.events.whereType<SubscriptionEntitlementRefreshEvent>(), hasLength(4));
    });

    test('a cancelled renewal updates the plan although the access is the same, and logout clears it', () async {
      CustomerInfo plan({required bool willRenew}) {
        final Map<String, EntitlementInfo> entitlements = <String, EntitlementInfo>{
          PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
            PurchaseConstants.entitlementV3ProAccess,
            true,
            willRenew,
            '2026-01-01T00:00:00Z',
            '2026-01-01T00:00:00Z',
            'prism_v3_pro_annual',
            false,
            expirationDate: '2099-01-01T00:00:00Z',
          ),
        };
        return CustomerInfo(
          EntitlementInfos(entitlements, entitlements),
          const <String, String?>{},
          const <String>[],
          const <String>[],
          const <StoreTransaction>[],
          '',
          'u1',
          const <String, String?>{},
          '',
        );
      }

      CustomerInfo current = plan(willRenew: true);
      final PurchasesService service = buildService(getCustomerInfo: () async => current);
      await service.checkAndPersistPremium();
      expect(service.activePlan.value?.willRenew, isTrue);

      current = plan(willRenew: false);
      await service.checkAndPersistPremium();
      expect(service.activePlan.value?.willRenew, isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('purchases_flutter'),
        (_) async => null,
      );
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await service.logOut().catchError((Object _) {});
      expect(service.activePlan.value, isNull);
    });
  });
}
