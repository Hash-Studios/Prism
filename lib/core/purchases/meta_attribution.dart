import 'dart:async';

import 'package:Prism/core/purchases/meta_ads_flag.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/logger/logger.dart';
import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// Why Meta attribution is on or off for this launch. The first check that fails names the gate.
enum MetaGate {
  flagOff,
  notConfigured,

  /// iOS has no final ATT answer yet. The next resume checks again.
  trackingUnanswered,
  trackingDenied,
  adIdLimited,
  consentRequired,
  allowed,
  unavailable;

  /// The user said no to tracking. RevenueCat must not keep a Meta ID for this customer.
  bool get refused => this == trackingDenied || this == adIdLimited || this == consentRequired;
}

/// Meta ad attribution. The Meta SDK sends install and app open events, and RevenueCat sends trials, purchases and
/// renewals to Meta from its servers. Both need [MetaGate.allowed]. Nothing here throws.
///
/// The SDK never logs purchases. Its automatic event logging stays off (native config), so its in-app purchase
/// logging never starts, and this class never calls a purchase API. RevenueCat is the only purchase source, so Meta
/// counts each purchase once.
class MetaAttribution {
  MetaAttribution({
    required Future<bool> Function() flagEnabled,
    required bool Function() configured,
    required bool isIOS,
    required Future<bool?> Function() tracking,
    required Future<bool> Function() adIdAllowed,
    required Future<bool> Function() consentNotRequired,
    required Future<String> Function() activateSdk,
    required Future<void> Function() logAppOpen,
    required Future<void> Function(String id) setFBAnonymousID,
    required Future<void> Function() collectDeviceIdentifiers,
  }) : _flagEnabled = flagEnabled,
       _configured = configured,
       _isIOS = isIOS,
       _tracking = tracking,
       _adIdAllowed = adIdAllowed,
       _consentNotRequired = consentNotRequired,
       _activateSdk = activateSdk,
       _logAppOpen = logAppOpen,
       _setFBAnonymousID = setFBAnonymousID,
       _collectDeviceIdentifiers = collectDeviceIdentifiers;

  static final MetaAttribution instance = MetaAttribution(
    flagEnabled: MetaAdsFlag.settled,
    configured: () => Env.normalize(Env.metaAppId).isNotEmpty,
    isIOS: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
    tracking: AdConsent.instance.trackingAnswer,
    adIdAllowed: AdConsent.instance.adIdAllowed,
    consentNotRequired: AdConsent.instance.consentNotRequired,
    activateSdk: _platformActivateSdk,
    logAppOpen: () => FacebookAppEvents().activateApp(),
    setFBAnonymousID: Purchases.setFBAnonymousID,
    collectDeviceIdentifiers: Purchases.collectDeviceIdentifiers,
  );

  final Future<bool> Function() _flagEnabled;
  final bool Function() _configured;
  final bool _isIOS;
  final Future<bool?> Function() _tracking;
  final Future<bool> Function() _adIdAllowed;
  final Future<bool> Function() _consentNotRequired;
  final Future<String> Function() _activateSdk;
  final Future<void> Function() _logAppOpen;
  final Future<void> Function(String id) _setFBAnonymousID;
  final Future<void> Function() _collectDeviceIdentifiers;

  final Completer<MetaGate> _gate = Completer<MetaGate>();
  Future<void>? _deciding;
  String _anonymousId = '';

  /// The gate once it is final. It does not change for the rest of the process: iOS ends the app when the user
  /// changes tracking in Settings, and the flag is read once per launch.
  Future<MetaGate> get gate => _gate.future;

  /// Runs at launch. With the flag off it reads only the flag, so no consent or Meta call happens.
  Future<void> start() {
    if (_gate.isCompleted) return Future<void>.value();
    return _deciding ??= _decideAndActivate().whenComplete(() => _deciding = null);
  }

  /// The ATT alert ends with a resume, so an unanswered gate decides again here. On iOS each later resume is an app
  /// open; the Android SDK counts those itself once activated.
  Future<void> onResumed() async {
    if (!_gate.isCompleted) return start();
    if (!_isIOS || await _gate.future != MetaGate.allowed) return;
    await _safely('log the app open', _logAppOpen);
  }

  /// Tags the current RevenueCat customer. PurchasesService runs it after configure and after each account change.
  Future<void> tagCustomer() async {
    final MetaGate gate = await _gate.future;
    if (gate == MetaGate.allowed) {
      final String id = _anonymousId;
      if (id.isNotEmpty) await _safely('set the Meta anonymous ID', () => _setFBAnonymousID(id));
      await _safely('collect device identifiers', _collectDeviceIdentifiers);
    } else if (gate.refused) {
      // A Meta ID from an earlier launch with consent must not keep linking this customer's renewals.
      await _safely('clear the Meta anonymous ID', () => _setFBAnonymousID(''));
    }
  }

  Future<void> _decideAndActivate() async {
    final MetaGate gate = await _decide();
    if (gate == MetaGate.trackingUnanswered) return;
    if (gate == MetaGate.allowed) {
      await _safely('start the Meta SDK', () async => _anonymousId = (await _activateSdk()).trim());
    }
    logger.i('Meta attribution: ${gate.name}', tag: 'MetaAttribution');
    _gate.complete(gate);
  }

  Future<MetaGate> _decide() async {
    try {
      if (!await _flagEnabled()) return MetaGate.flagOff;
      if (!_configured()) return MetaGate.notConfigured;
      final bool? tracking = await _tracking();
      if (tracking == null) return MetaGate.trackingUnanswered;
      if (!tracking) return MetaGate.trackingDenied;
      if (!await _adIdAllowed()) return MetaGate.adIdLimited;
      if (!await _consentNotRequired()) return MetaGate.consentRequired;
      return MetaGate.allowed;
    } catch (error, stackTrace) {
      logger.w(
        'Meta attribution check failed; leaving it off.',
        tag: 'MetaAttribution',
        error: error,
        stackTrace: stackTrace,
      );
      return MetaGate.unavailable;
    }
  }

  static Future<void> _safely(String action, Future<void> Function() call) async {
    try {
      await call();
    } catch (error, stackTrace) {
      logger.w('Could not $action.', tag: 'MetaAttribution', error: error, stackTrace: stackTrace);
    }
  }

  /// Starts the SDK held back by FacebookAutoInitEnabled=false (iOS) and the removed init provider (Android), then
  /// logs the app activation: the first one is the install. Automatic logging stays off.
  static Future<String> _platformActivateSdk() async {
    final FacebookAppEvents sdk = FacebookAppEvents();
    await sdk.initializeSdk();
    if (kDebugMode) await sdk.setDebugLoggingEnabled(true);
    // Reached only with tracking allowed: ATT on iOS, an ad ID that is not limited on Android.
    await sdk.setAdvertiserIdCollectionEnabled(true);
    await sdk.activateApp();
    return await sdk.getAnonymousId() ?? '';
  }
}
