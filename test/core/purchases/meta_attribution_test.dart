import 'dart:async';
import 'dart:io';

import 'package:Prism/core/purchases/meta_ads_flag.dart';
import 'package:Prism/core/purchases/meta_attribution.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake {
  _Fake({
    this.flag = true,
    this.configured = true,
    this.isIOS = true,
    List<bool?>? tracking,
    this.adId = true,
    this.consentNotRequired = true,
    this.activateThrows = false,
    this.rcThrows = false,
  }) : tracking = tracking ?? <bool?>[true];

  bool flag;
  bool configured;
  bool isIOS;
  List<bool?> tracking;
  bool adId;
  bool consentNotRequired;
  bool activateThrows;
  bool rcThrows;

  /// Every call that reaches Meta, RevenueCat, or a consent source, in order.
  final List<String> calls = <String>[];

  late final MetaAttribution meta = MetaAttribution(
    flagEnabled: () async {
      calls.add('flag');
      return flag;
    },
    configured: () => configured,
    isIOS: isIOS,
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
    collectDeviceIdentifiers: () async {
      calls.add('rc:collect');
      if (rcThrows) throw PlatformException(code: 'not_configured');
    },
  );

  Iterable<String> get metaCalls => calls.where((String c) => c.startsWith('meta:'));
  Iterable<String> get rcCalls => calls.where((String c) => c.startsWith('rc:'));
}

void main() {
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

  test('ATT denied: no SDK start, no collectDeviceIdentifiers, and an old Meta ID is cleared', () async {
    final fake = _Fake(tracking: <bool?>[false]);
    await fake.meta.start();
    await fake.meta.tagCustomer();

    expect(await fake.meta.gate, MetaGate.trackingDenied);
    expect(fake.metaCalls, isEmpty);
    expect(fake.rcCalls, <String>['rc:fbAnonId=']);
  });

  test('a limited Android ad ID or a consent region keeps Meta off', () async {
    final limited = _Fake(isIOS: false, adId: false);
    await limited.meta.start();
    await limited.meta.tagCustomer();
    expect(await limited.meta.gate, MetaGate.adIdLimited);
    expect(limited.metaCalls, isEmpty);
    expect(limited.rcCalls, <String>['rc:fbAnonId=']);

    final eea = _Fake(consentNotRequired: false);
    await eea.meta.start();
    await eea.meta.tagCustomer();
    expect(await eea.meta.gate, MetaGate.consentRequired);
    expect(eea.metaCalls, isEmpty);
    expect(eea.rcCalls, <String>['rc:fbAnonId=']);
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

  test('an account switch tags the new customer again', () async {
    final fake = _Fake();
    await fake.meta.start();
    await fake.meta.tagCustomer();
    await fake.meta.tagCustomer();

    expect(fake.rcCalls, <String>['rc:fbAnonId=anon-1', 'rc:collect', 'rc:fbAnonId=anon-1', 'rc:collect']);
    expect(fake.metaCalls, <String>['meta:activate'], reason: 'the SDK starts once per process');
  });

  test('later resumes log app opens on iOS only', () async {
    final ios = _Fake();
    await ios.meta.start();
    await ios.meta.onResumed();
    expect(ios.metaCalls, <String>['meta:activate', 'meta:appOpen']);

    final android = _Fake(isIOS: false);
    await android.meta.start();
    await android.meta.onResumed();
    expect(android.metaCalls, <String>['meta:activate']);
  });

  test('a throw in the Meta SDK or RevenueCat never escapes', () async {
    final fake = _Fake(activateThrows: true, rcThrows: true);
    await expectLater(fake.meta.start(), completes);
    await expectLater(fake.meta.tagCustomer(), completes);

    expect(await fake.meta.gate, MetaGate.allowed);
    expect(fake.rcCalls, <String>['rc:collect'], reason: 'no anonymous ID to send when the SDK failed');
  });

  test('a throw while reading consent leaves Meta off and RevenueCat untouched', () async {
    final fake = _Fake();
    final meta = MetaAttribution(
      flagEnabled: () async => true,
      configured: () => true,
      isIOS: true,
      tracking: () async => throw StateError('channel gone'),
      adIdAllowed: () async => true,
      consentNotRequired: () async => true,
      activateSdk: () async {
        fake.calls.add('meta:activate');
        return 'anon';
      },
      logAppOpen: () async {},
      setFBAnonymousID: (String id) async => fake.calls.add('rc:fbAnonId=$id'),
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
