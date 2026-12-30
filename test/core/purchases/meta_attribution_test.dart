import 'dart:async';
import 'dart:io';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/meta_ads_flag.dart';
import 'package:Prism/core/purchases/meta_attribution.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

class _Fake {
  _Fake({
    this.flag = true,
    this.configured = true,
    List<bool?>? tracking,
    this.adId = true,
    this.consentNotRequired = true,
    this.activateThrows = false,
    this.rcThrows = false,
  }) : tracking = tracking ?? <bool?>[true];

  bool flag;
  bool configured;
  List<bool?> tracking;
  bool adId;
  bool consentNotRequired;
  bool activateThrows;
  bool rcThrows;

  /// Every call that reaches Meta, RevenueCat, or a consent source, in order.
  final List<String> calls = <String>[];

  /// Final gates sent as the release-visible analytics event.
  final List<MetaGate> reports = <MetaGate>[];
  DateTime clock = DateTime(2026, 12, 15);

  /// Background for [away], then come back.
  Future<void> returnAfter(Duration away) {
    meta.onPaused();
    clock = clock.add(away);
    return meta.onResumed();
  }

  late final MetaAttribution meta = MetaAttribution(
    flagEnabled: () async {
      calls.add('flag');
      return flag;
    },
    configured: () => configured,
    tracking: () async {
      calls.add('tracking');
      return tracking.length > 1 ? tracking.removeAt(0) : tracking.first;
    },
    adIdAllowed: () async {
      calls.add('adId');
      return adId;
    },
    consentNotRequired: () async {
      calls.add('consent');
      return consentNotRequired;
    },
    activateSdk: () async {
      calls.add('meta:activate');
      if (activateThrows) throw PlatformException(code: 'sdk_initialization_failed');
      return ' anon-1 ';
    },
    logAppOpen: () async => calls.add('meta:appOpen'),
    setFBAnonymousID: (String id) async {
      calls.add('rc:fbAnonId=$id');
      if (rcThrows) throw PlatformException(code: 'not_configured');
    },
    setAttributes: (Map<String, String> attributes) async {
      calls.add('rc:attrs=${(attributes.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}');
    },
    collectDeviceIdentifiers: () async {
      calls.add('rc:collect');
      if (rcThrows) throw PlatformException(code: 'not_configured');
    },
    now: () => clock,
    reportGate: reports.add,
  );

  Iterable<String> get metaCalls => calls.where((String c) => c.startsWith('meta:'));
  Iterable<String> get rcCalls => calls.where((String c) => c.startsWith('rc:'));
}

const String _cleared = r'rc:attrs=$fbAnonId=,$gpsAdId=,$idfa=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(MetaAdsFlag.resetForTesting);

  test('the flag waits for the Remote Config fetch of this launch, and defaults to off', () async {
    final Completer<bool> fetch = Completer<bool>();
    MetaAdsFlag.notifyOnActivation(fetch.future);
    bool? value;
    final Future<void> reading = MetaAdsFlag.settled(wait: const Duration(seconds: 5)).then((bool v) => value = v);
    await Future<void>.delayed(Duration.zero);
    expect(value, isNull, reason: 'the first launch must not read the default before the fetch');
    fetch.complete(true);
    await reading;
    expect(value, isFalse);

    MetaAdsFlag.resetForTesting();
    expect(await MetaAdsFlag.settled(wait: const Duration(milliseconds: 10)), isFalse, reason: 'no fetch: default');
  });

  test('each launch reports its final gate once, and flag off reports nothing', () async {
    final off = _Fake(flag: false);
    await off.meta.start();
    expect(off.reports, isEmpty, reason: 'no event for users without the flag');

    final waiting = _Fake(tracking: <bool?>[null, true]);
    await waiting.meta.start();
    expect(waiting.reports, isEmpty, reason: 'an unanswered ATT prompt is not final');
    await waiting.meta.onResumed();
    await waiting.meta.onResumed();
    expect(waiting.reports, <MetaGate>[MetaGate.allowed]);

    final eea = _Fake(consentNotRequired: false);
    await eea.meta.start();
    expect(eea.reports, <MetaGate>[MetaGate.consentRequired]);
  });

  test('the resume that answers ATT uses up its background interval, so the next resume logs no app open', () async {
    final fake = _Fake(tracking: <bool?>[null, true]);
    await fake.meta.start();
    await fake.returnAfter(const Duration(seconds: 61)); // the alert closed; the gate completes here
    expect(await fake.meta.gate, MetaGate.allowed);
    fake.clock = fake.clock.add(const Duration(seconds: 1));
    await fake.meta.onResumed(); // inactive to resumed, with no new pause
    expect(fake.metaCalls, <String>['meta:activate']);
  });

  test('a failed gate report still completes the gate, so a refusal clears the RevenueCat IDs', () async {
    final List<String> calls = <String>[];
    final meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => false,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => fail('refused'),
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async => fail('refused'),
      setAttributes: (Map<String, String> attributes) async => calls.add(attributes.keys.join(',')),
      collectDeviceIdentifiers: () async => fail('refused'),
      reportGate: (MetaGate gate) => throw StateError('analytics down'),
    );
    await expectLater(meta.start(), completes);
    expect(await meta.gate.timeout(const Duration(seconds: 1)), MetaGate.trackingDenied);
    await meta.tagCustomer().timeout(const Duration(seconds: 1));
    expect(calls, <String>[r'$fbAnonId,$gpsAdId,$idfa']);
  });

  test('flag off reads only the flag: no consent, Meta or RevenueCat call', () async {
    final fake = _Fake(flag: false);
    await fake.meta.start();
    await fake.meta.onResumed();
    await fake.meta.tagCustomer();

    expect(await fake.meta.gate, MetaGate.flagOff);
    expect(fake.calls, <String>['flag']);
  });

  test('flag on without native config stays off and asks for no consent', () async {
    final fake = _Fake(configured: false);
    await fake.meta.start();
    await fake.meta.tagCustomer();

    expect(await fake.meta.gate, MetaGate.notConfigured);
    expect(fake.calls, <String>['flag']);
  });

  test('flag on plus consent starts the SDK and sets the anonymous ID on RevenueCat', () async {
    final fake = _Fake();
    await fake.meta.start();
    await fake.meta.tagCustomer();

    expect(await fake.meta.gate, MetaGate.allowed);
    expect(fake.calls, <String>[
      'flag',
      'tracking',
      'adId',
      'consent',
      'meta:activate',
      'rc:fbAnonId=anon-1',
      'rc:collect',
    ]);
  });

  test('ATT denied: no SDK start, no collectDeviceIdentifiers, and every Meta key is cleared in one call', () async {
    final fake = _Fake(tracking: <bool?>[false]);
    await fake.meta.start();
    await fake.meta.tagCustomer();

    expect(await fake.meta.gate, MetaGate.trackingDenied);
    expect(fake.metaCalls, isEmpty);
    expect(fake.rcCalls, <String>[_cleared]);
  });

  test('a limited Android ad ID or a consent region keeps Meta off and clears the Meta keys', () async {
    final limited = _Fake(adId: false);
    await limited.meta.start();
    await limited.meta.tagCustomer();
    expect(await limited.meta.gate, MetaGate.adIdLimited);
    expect(limited.metaCalls, isEmpty);
    expect(limited.rcCalls, <String>[_cleared]);

    final eea = _Fake(consentNotRequired: false);
    await eea.meta.start();
    await eea.meta.tagCustomer();
    expect(await eea.meta.gate, MetaGate.consentRequired);
    expect(eea.metaCalls, isEmpty);
    expect(eea.rcCalls, <String>[_cleared]);
  });

  test('persisted attribution-cleared marker skips redundant RevenueCat clear POSTs per customer', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final List<String> clears = <String>[];
    bool failClear = true;
    String customer = 'u1';

    MetaAttribution makeRefused() => MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => false,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => 'anon',
      logAppOpen: () async {},
      setFBAnonymousID: (String _) async {},
      setAttributes: (Map<String, String> attrs) async {
        clears.add(attrs.keys.join(','));
        if (failClear) throw PlatformException(code: 'offline');
      },
      collectDeviceIdentifiers: () async {},
      settings: () => settings,
      customerId: () async => customer,
    );

    // Failed clear must not persist the marker so a later launch retries.
    final MetaAttribution failedRun = makeRefused();
    await failedRun.start();
    await failedRun.tagCustomer();
    expect(clears, hasLength(1));

    // Successful clear persists the marker for u1.
    failClear = false;
    final MetaAttribution firstSuccess = makeRefused();
    await firstSuccess.start();
    await firstSuccess.tagCustomer();
    expect(clears, hasLength(2));

    // Subsequent cold launch for u1 skips redundant RevenueCat setAttributes POST.
    final MetaAttribution nextLaunch = makeRefused();
    await nextLaunch.start();
    await nextLaunch.tagCustomer();
    expect(clears, hasLength(2));

    // A different account still gets cleared once.
    customer = 'u2';
    await nextLaunch.tagCustomer();
    await nextLaunch.tagCustomer();
    expect(clears, hasLength(3));
    customer = 'u1';

    // If tracking is later allowed for u1, the cleared marker resets so a future refusal clears again.
    final MetaAttribution allowedRun = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => true,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => 'anon-2',
      logAppOpen: () async {},
      setFBAnonymousID: (String _) async {},
      setAttributes: (Map<String, String> _) async {},
      collectDeviceIdentifiers: () async {},
      settings: () => settings,
      customerId: () async => customer,
    );
    await allowedRun.start();
    await allowedRun.tagCustomer();

    final MetaAttribution refusedAgain = makeRefused();
    await refusedAgain.start();
    await refusedAgain.tagCustomer();
    expect(clears, hasLength(4));
  });

  test('an account switch during the clear leaves the first customer unmarked', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final List<String> cleared = <String>[];
    String customer = 'u1';
    bool switchDuringClear = true;
    final MetaAttribution meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => false,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => 'anon',
      logAppOpen: () async {},
      setFBAnonymousID: (String _) async {},
      setAttributes: (Map<String, String> _) async {
        if (switchDuringClear) customer = 'u2';
        switchDuringClear = false;
        cleared.add(customer);
      },
      collectDeviceIdentifiers: () async {},
      settings: () => settings,
      customerId: () async => customer,
    );
    await meta.start();
    await meta.tagCustomer();
    expect(cleared, <String>['u2']);

    customer = 'u1';
    await meta.tagCustomer();
    expect(cleared, <String>['u2', 'u1']);
  });

  group('a refused launch still clears a customer that was cleared before', () {
    late InMemoryLocalStore store;
    late List<String> sent;
    late String customer;
    late bool customerKnown;
    void Function()? duringSend;

    setUp(() {
      store = InMemoryLocalStore();
      sent = <String>[];
      customer = 'u1';
      customerKnown = true;
      duringSend = null;
    });

    Future<void> launch({required bool allowed}) async {
      final MetaAttribution meta = MetaAttribution(
        flagEnabled: () async => true,
        configured: () => true,
        tracking: () async => allowed,
        adIdAllowed: () async => true,
        consentNotRequired: () async => true,
        activateSdk: () async => 'anon',
        logAppOpen: () async {},
        setFBAnonymousID: (String _) async {
          duringSend?.call();
          sent.add('set $customer');
        },
        setAttributes: (Map<String, String> _) async => sent.add('clear $customer'),
        collectDeviceIdentifiers: () async {},
        settings: () => SettingsLocalDataSource(store),
        customerId: () async => customerKnown ? customer : throw PlatformException(code: 'unknown'),
      );
      await meta.start();
      await meta.tagCustomer();
    }

    test('when the allowed launch could not read the customer', () async {
      await launch(allowed: false);
      customerKnown = false;
      await launch(allowed: true);
      customerKnown = true;
      await launch(allowed: false);
      expect(sent, <String>['clear u1', 'set u1', 'clear u1']);
    });

    test('when the identifiers landed on it during an account switch', () async {
      customer = 'u2';
      await launch(allowed: false);
      customer = 'u1';
      duringSend = () => customer = 'u2';
      await launch(allowed: true);
      await launch(allowed: false);
      expect(sent, <String>['clear u2', 'set u2', 'clear u2']);
    });

    test('and no identifier goes out while the marker cannot be reset', () async {
      await launch(allowed: false);
      store = _UndeletableStore()..data.addAll(store.data);
      await launch(allowed: true);
      expect(sent, <String>['clear u1']);
    });
  });

  test('a failed clear never escapes', () async {
    final meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => false,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => 'anon',
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async {},
      setAttributes: (Map<String, String> attributes) async => throw PlatformException(code: 'not_configured'),
      collectDeviceIdentifiers: () async {},
    );
    await meta.start();
    await expectLater(meta.tagCustomer(), completes);
  });

  test('no ATT answer yet waits, and the resume after the alert decides', () async {
    final fake = _Fake(tracking: <bool?>[null, true]);
    await fake.meta.start();
    bool tagged = false;
    final Future<void> tagging = fake.meta.tagCustomer().then((_) => tagged = true);
    await Future<void>.delayed(Duration.zero);
    expect(tagged, isFalse, reason: 'RevenueCat waits for a final answer');
    expect(fake.metaCalls, isEmpty);

    await fake.meta.onResumed();
    await tagging;
    expect(await fake.meta.gate, MetaGate.allowed);
    expect(fake.metaCalls, <String>['meta:activate']);
    expect(fake.rcCalls, <String>['rc:fbAnonId=anon-1', 'rc:collect']);
  });

  test('a resume during the ATT decision is not lost', () async {
    final Completer<bool?> first = Completer<bool?>();
    final List<String> calls = <String>[];
    int reads = 0;
    final MetaAttribution meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () => reads++ == 0 ? first.future : Future<bool?>.value(true),
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async {
        calls.add('meta:activate');
        return 'anon';
      },
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async {},
      setAttributes: (Map<String, String> attributes) async {},
      collectDeviceIdentifiers: () async {},
    );
    final Future<void> starting = meta.start();
    await Future<void>.delayed(Duration.zero);
    final Future<void> resumed = meta.onResumed(); // the alert closed while the first read is still open
    first.complete(null); // that read ran before the answer
    await Future.wait(<Future<void>>[starting, resumed]);

    expect(await meta.gate.timeout(const Duration(seconds: 1)), MetaGate.allowed);
    expect(calls, <String>['meta:activate']);
  });

  test('tag calls while the gate is pending collapse into one run', () async {
    final fake = _Fake(tracking: <bool?>[null, true]);
    await fake.meta.start();
    final List<Future<void>> tags = <Future<void>>[
      fake.meta.tagCustomer(),
      fake.meta.tagCustomer(),
      fake.meta.tagCustomer(),
    ];
    await fake.meta.onResumed();
    await Future.wait(tags);

    expect(fake.rcCalls, <String>['rc:fbAnonId=anon-1', 'rc:collect']);
  });

  test('a tag asked for during a running tag runs once more, never overlapping', () async {
    final Completer<void> hold = Completer<void>();
    final List<String> calls = <String>[];
    int collects = 0;
    final MetaAttribution meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => true,
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async => 'anon',
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async => calls.add('id'),
      setAttributes: (Map<String, String> attributes) async {},
      collectDeviceIdentifiers: () async {
        calls.add('collect:start');
        if (collects++ == 0) await hold.future;
        calls.add('collect:end');
      },
    );
    await meta.start();
    final Future<void> first = meta.tagCustomer();
    await Future<void>.delayed(Duration.zero);
    final Future<void> second = meta.tagCustomer(); // the account changed mid-run
    hold.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(calls, <String>['id', 'collect:start', 'collect:end', 'id', 'collect:start', 'collect:end']);
  });

  test('an account switch tags the new customer again', () async {
    final fake = _Fake();
    await fake.meta.start();
    await fake.meta.tagCustomer();
    await fake.meta.tagCustomer();

    expect(fake.rcCalls, <String>['rc:fbAnonId=anon-1', 'rc:collect', 'rc:fbAnonId=anon-1', 'rc:collect']);
    expect(fake.metaCalls, <String>['meta:activate'], reason: 'the SDK starts once per process');
  });

  test('later resumes log app opens once the SDK started', () async {
    final fake = _Fake();
    await fake.meta.start();
    await fake.returnAfter(const Duration(minutes: 2));
    await fake.returnAfter(const Duration(seconds: 61));
    expect(fake.metaCalls, <String>['meta:activate', 'meta:appOpen', 'meta:appOpen']);
  });

  test('a return within Meta session timeout is the same session, not an app open', () async {
    final fake = _Fake();
    await fake.meta.start();
    await fake.meta.onResumed();
    await fake.returnAfter(const Duration(seconds: 5));
    await fake.returnAfter(const Duration(seconds: 59));
    expect(fake.metaCalls, <String>['meta:activate'], reason: 'an alert or a quick app switch is not a new session');
  });

  test('a throw in the Meta SDK or RevenueCat never escapes, and a failed start gets no resume events', () async {
    final fake = _Fake(activateThrows: true, rcThrows: true);
    await expectLater(fake.meta.start(), completes);
    await expectLater(fake.meta.tagCustomer(), completes);
    await expectLater(fake.meta.onResumed(), completes);

    expect(await fake.meta.gate, MetaGate.allowed);
    expect(fake.rcCalls, <String>['rc:collect'], reason: 'no anonymous ID to send when the SDK failed');
    expect(fake.metaCalls, <String>['meta:activate'], reason: 'the SDK never started, so no app open');
  });

  group('platform calls on the Meta channel', () {
    final List<MethodCall> sent = <MethodCall>[];
    String? failingMethod;

    setUp(() {
      sent.clear();
      failingMethod = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.oddbit.id/facebook_app_events'),
        (MethodCall call) async {
          sent.add(call);
          if (call.method == failingMethod) throw PlatformException(code: 'unavailable');
          return call.method == 'getAnonymousId' ? 'anon-1' : null;
        },
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.oddbit.id/facebook_app_events'),
        null,
      );
    });

    List<String> methods() => sent.map((MethodCall c) => c.method).toList();

    test('an anonymous ID lookup failure preserves activation and later app opens', () async {
      DateTime clock = DateTime(2026, 12, 15);
      failingMethod = 'getAnonymousId';
      final List<String> tags = <String>[];
      final meta = MetaAttribution(
        flagEnabled: () async => true,
        configured: () => true,
        tracking: () async => true,
        adIdAllowed: () async => true,
        consentNotRequired: () async => true,
        activateSdk: () => MetaAttribution.platformActivateSdk(isIOS: true),
        logAppOpen: MetaAttribution.platformLogAppOpen,
        setFBAnonymousID: (id) async => tags.add(id),
        setAttributes: (_) async => tags.add('clear'),
        collectDeviceIdentifiers: () async => tags.add('collect'),
        now: () => clock,
      );
      await meta.start();
      await meta.tagCustomer();
      meta.onPaused();
      clock = clock.add(const Duration(minutes: 5));
      await meta.onResumed();
      expect(tags, <String>['collect']);
      expect(methods(), <String>[
        'initializeSdk',
        'setAdvertiserIdCollectionEnabled',
        'activateApp',
        'getAnonymousId',
        'logEvent',
      ]);
    });

    test('a failed Android open event does not lose the anonymous ID after activation', () async {
      failingMethod = 'logEvent';
      expect(await MetaAttribution.platformActivateSdk(isIOS: false), 'anon-1');
      expect(methods(), containsAllInOrder(<String>['activateApp', 'logEvent', 'getAnonymousId']));
    });

    test('Android publishes the install once and logs opens without SDK network logging', () async {
      expect(await MetaAttribution.platformActivateSdk(isIOS: false), 'anon-1');
      expect(methods(), <String>[
        'initializeSdk',
        'setAdvertiserIdCollectionEnabled',
        'activateApp',
        'logEvent',
        'getAnonymousId',
      ]);
      expect(sent[1].arguments, isTrue);
      expect((sent[3].arguments as Map<Object?, Object?>)['name'], 'fb_mobile_activate_app');

      sent.clear();
      await MetaAttribution.platformLogAppOpen();
      expect(methods(), <String>['logEvent']);
      expect((sent.single.arguments as Map<Object?, Object?>)['name'], 'fb_mobile_activate_app');
    });

    test('iOS publishes the install once and explicitly logs subsequent opens', () async {
      await MetaAttribution.platformActivateSdk(isIOS: true);
      expect(methods(), <String>['initializeSdk', 'setAdvertiserIdCollectionEnabled', 'activateApp', 'getAnonymousId']);
      expect(sent[1].arguments, isTrue);

      sent.clear();
      await MetaAttribution.platformLogAppOpen();
      expect(methods(), <String>['logEvent']);
      expect((sent.single.arguments as Map<Object?, Object?>)['name'], 'fb_mobile_activate_app');
    });
  });

  test('a throw while reading consent leaves Meta off and RevenueCat untouched', () async {
    final fake = _Fake();
    final meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      tracking: () async => throw StateError('channel gone'),
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async {
        fake.calls.add('meta:activate');
        return 'anon';
      },
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async => fake.calls.add('rc:fbAnonId=$id'),
      setAttributes: (Map<String, String> attributes) async => fake.calls.add('rc:attrs'),
      collectDeviceIdentifiers: () async => fake.calls.add('rc:collect'),
    );
    await meta.start();
    await meta.tagCustomer();

    expect(await meta.gate, MetaGate.unavailable);
    expect(fake.calls, isEmpty);
  });

  test('only meta_attribution.dart uses the Meta SDK, and nothing logs purchases to it', () {
    final List<String> users = <String>[];
    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String source = entity.readAsStringSync();
      if (source.contains('package:facebook_app_events/')) users.add(entity.path.replaceAll(r'\', '/'));
      expect(
        RegExp(r'\.(logPurchase|logSubscribe|logStartTrial|logInitiatedCheckout)\(').hasMatch(source),
        isFalse,
        reason: '${entity.path}: RevenueCat sends purchases to Meta; the SDK must not (double count)',
      );
    }
    expect(users, <String>['lib/core/purchases/meta_attribution.dart']);
  });
}

class _UndeletableStore extends InMemoryLocalStore {
  @override
  Future<void> delete(String key) async => throw StateError('delete failed for $key');
}
