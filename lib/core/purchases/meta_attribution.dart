import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/meta_ads_flag.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/logger/logger.dart';
import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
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
    required Future<bool?> Function() tracking,
    required Future<bool> Function() adIdAllowed,
    required Future<bool> Function() consentNotRequired,
    required Future<String> Function() activateSdk,
    required Future<void> Function() logAppOpen,
    required Future<void> Function(String id) setFBAnonymousID,
    required Future<void> Function(Map<String, String> attributes) setAttributes,
    required Future<void> Function() collectDeviceIdentifiers,
    DateTime Function() now = DateTime.now,
    void Function(MetaGate gate)? reportGate,
    SettingsLocalDataSource? Function()? settings,
    Future<String> Function()? customerId,
  }) : _flagEnabled = flagEnabled,
       _configured = configured,
       _tracking = tracking,
       _adIdAllowed = adIdAllowed,
       _consentNotRequired = consentNotRequired,
       _activateSdk = activateSdk,
       _logAppOpen = logAppOpen,
       _setFBAnonymousID = setFBAnonymousID,
       _setAttributes = setAttributes,
       _collectDeviceIdentifiers = collectDeviceIdentifiers,
       _now = now,
       _reportGate = reportGate ?? _ignoreGate,
       _settings = settings,
       _customerId = customerId;

  static void _ignoreGate(MetaGate gate) {}

  static SettingsLocalDataSource? _defaultSettings() {
    if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    return settings.isOpen ? settings : null;
  }

  static final bool _ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static final MetaAttribution instance = MetaAttribution(
    flagEnabled: MetaAdsFlag.settled,
    configured: () => Env.metaNativeConfigured,
    tracking: AdConsent.instance.trackingAnswer,
    adIdAllowed: AdConsent.instance.adIdAllowed,
    consentNotRequired: AdConsent.instance.consentNotRequired,
    activateSdk: () => platformActivateSdk(isIOS: _ios),
    logAppOpen: platformLogAppOpen,
    setFBAnonymousID: Purchases.setFBAnonymousID,
    setAttributes: Purchases.setAttributes,
    collectDeviceIdentifiers: Purchases.collectDeviceIdentifiers,
    reportGate: _platformReportGate,
    settings: _defaultSettings,
    customerId: () => Purchases.appUserID,
  );

  /// Request removal of every ID that can qualify a customer for Meta delivery.
  static const Map<String, String> _clearedKeys = <String, String>{r'$fbAnonId': '', r'$gpsAdId': '', r'$idfa': ''};
  static const String _clearedMarkerPrefix = 'meta_attribution.cleared.';

  final Future<bool> Function() _flagEnabled;
  final bool Function() _configured;
  final Future<bool?> Function() _tracking;
  final Future<bool> Function() _adIdAllowed;
  final Future<bool> Function() _consentNotRequired;
  final Future<String> Function() _activateSdk;
  final Future<void> Function() _logAppOpen;
  final Future<void> Function(String id) _setFBAnonymousID;
  final Future<void> Function(Map<String, String> attributes) _setAttributes;
  final Future<void> Function() _collectDeviceIdentifiers;
  final DateTime Function() _now;
  final void Function(MetaGate gate) _reportGate;
  final SettingsLocalDataSource? Function()? _settings;

  /// The current RevenueCat customer. Each logout makes a new anonymous one, so an account ID cannot stand in for it.
  final Future<String> Function()? _customerId;

  /// Meta's own session timeout: a return within it is the same session, not a new app open.
  static const Duration _sessionTimeout = Duration(seconds: 60);

  /// Meta's standard app-open event name. It is a Meta SDK event, not a Prism analytics event.
  static const String _appOpenEvent = 'fb_mobile_activate_app';
  DateTime? _pausedAt;

  bool _sdkStarted = false;

  final Completer<MetaGate> _gate = Completer<MetaGate>();
  Future<void>? _deciding;

  bool _recheck = false;
  Future<void>? _tagging;
  bool _tagAgain = false;
  String _anonymousId = '';

  /// The gate once it is final. It does not change for the rest of the process: iOS ends the app when the user
  /// changes tracking in Settings, and the flag is read once per launch.
  Future<MetaGate> get gate => _gate.future;

  /// Runs at launch. With the flag off it reads only the flag, so no consent or Meta call happens.
  Future<void> start() {
    if (_gate.isCompleted) return Future<void>.value();
    final Future<void>? running = _deciding;
    if (running != null) {
      _recheck = true;
      return running;
    }
    return _deciding = _decideUntilFinal();
  }

  Future<void> _decideUntilFinal() async {
    try {
      do {
        _recheck = false;
        await _decideAndActivate();
      } while (!_gate.isCompleted && _recheck);
    } finally {
      _deciding = null;
    }
  }

  /// Main calls this when the app goes to the background.
  void onPaused() => _pausedAt = _now();

  /// The ATT alert ends with a resume, so an unanswered gate decides again here. A later resume after at least
  /// [_sessionTimeout] in the background is an app open, but only on a started SDK.
  Future<void> onResumed() async {
    // Every resume consumes the background interval, so a later resume cannot count it again.
    final DateTime? pausedAt = _pausedAt;
    _pausedAt = null;
    if (!_gate.isCompleted) return start();
    if (pausedAt == null || _now().difference(pausedAt) < _sessionTimeout) return;
    if (await _gate.future != MetaGate.allowed || !_sdkStarted) return;
    await _safely('log the app open', _logAppOpen);
  }

  /// Tags the current RevenueCat customer. PurchasesService runs it after configure and after each account change.
  ///
  /// Pending calls share the consent decision. A switch during a write needs another pass for the latest customer.
  Future<void> tagCustomer() {
    final Future<void>? running = _tagging;
    if (running != null) {
      if (_gate.isCompleted) _tagAgain = true;
      return running;
    }
    return _tagging = _tagUntilIdle();
  }

  Future<void> _tagUntilIdle() async {
    try {
      do {
        _tagAgain = false;
        await _tagOnce();
      } while (_tagAgain);
    } finally {
      _tagging = null;
    }
  }

  /// Null when the customer is unknown. Then no marker is read or written, and the clear always runs.
  Future<String?> _clearedKeyForCurrentCustomer() async {
    final Future<String> Function()? customerId = _customerId;
    if (customerId == null) return null;
    try {
      final String id = (await customerId()).trim();
      return id.isEmpty ? null : '$_clearedMarkerPrefix$id';
    } catch (_) {
      return null;
    }
  }

  Future<void> _tagOnce() async {
    final MetaGate gate = await _gate.future;
    final SettingsLocalDataSource? settings = _settings?.call();
    final String? clearedKey = await _clearedKeyForCurrentCustomer();
    final bool marked =
        settings != null &&
        settings.isOpen &&
        clearedKey != null &&
        settings.get<bool>(clearedKey, defaultValue: false);
    if (gate == MetaGate.allowed) {
      // Before the identifiers go out, so a run that stops halfway cannot leave them set and marked as cleared.
      if (marked) await _safely('reset the cleared marker', () => settings.delete(clearedKey));
      final String id = _anonymousId;
      if (id.isNotEmpty) await _safely('set the Meta anonymous ID', () => _setFBAnonymousID(id));
      await _safely('collect device identifiers', _collectDeviceIdentifiers);
    } else if (gate.refused) {
      if (marked) return;
      final bool cleared = await _safely('clear the Meta identifiers', () => _setAttributes(_clearedKeys));
      if (!cleared || settings == null || clearedKey == null) return;
      // An account switch during the write sends the clear to the new customer, so this one is not marked.
      if (await _clearedKeyForCurrentCustomer() == clearedKey && settings.isOpen) {
        unawaited(settings.set(clearedKey, true).catchError((Object _) {}));
      }
    }
  }

  Future<void> _decideAndActivate() async {
    final MetaGate gate = await _decide();
    if (gate == MetaGate.trackingUnanswered) return;
    if (gate == MetaGate.allowed) {
      await _safely('start the Meta SDK', () async {
        _anonymousId = (await _activateSdk()).trim();
        _sdkStarted = true;
      });
    }
    logger.i('Meta attribution: ${gate.name}', tag: 'MetaAttribution');
    // The gate completes first: a failed report must not hold back the refusal clear in [tagCustomer].
    _gate.complete(gate);
    if (gate != MetaGate.flagOff) await _safely('report the gate', () async => _reportGate(gate));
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
        error: _describe(error),
        stackTrace: stackTrace,
      );
      return MetaGate.unavailable;
    }
  }

  static Future<bool> _safely(String action, Future<void> Function() call) async {
    try {
      await call();
      return true;
    } catch (error, stackTrace) {
      logger.w('Could not $action.', tag: 'MetaAttribution', error: _describe(error), stackTrace: stackTrace);
      return false;
    }
  }

  /// SDK error messages can carry IDs or request detail, so only the type and the platform code are logged.
  static String _describe(Object error) =>
      error is PlatformException ? 'PlatformException(${error.code})' : error.runtimeType.toString();

  /// One event per launch with the final gate, so a release build shows which check failed. Carries the raw UMP
  /// answer once the consent check ran. No IDs.
  static void _platformReportGate(MetaGate gate) {
    final bool umpRead = gate == MetaGate.consentRequired || gate == MetaGate.allowed;
    unawaited(
      analytics
          .track(MetaAttributionGateEvent(gate: gate.name, ump: umpRead ? AdConsent.instance.umpSummary : null))
          .catchError((Object _) {}),
    );
  }

  /// Starts the SDK held back by FacebookAutoInitEnabled=false (iOS) and the removed init provider (Android), then
  /// logs the first app activation, which is the install. Automatic logging stays off.
  @visibleForTesting
  static Future<String> platformActivateSdk({required bool isIOS}) async {
    final FacebookAppEvents sdk = FacebookAppEvents();
    await sdk.initializeSdk();
    // QA builds only, for device proof. Release builds never log SDK traffic.
    if (kDebugMode && Env.metaAdsQaOn) await _safely('turn on SDK debug logs', () => sdk.setDebugLoggingEnabled(true));
    await sdk.setAdvertiserIdCollectionEnabled(true);
    await sdk.activateApp();
    if (!isIOS) await _safely('log the app open', platformLogAppOpen);
    String id = '';
    await _safely('read the Meta anonymous ID', () async {
      id = await sdk.getAnonymousId() ?? '';
    });
    return id;
  }

  /// iOS can restore the session before Flutter resumes, making a second `activateApp` skip the open event.
  @visibleForTesting
  static Future<void> platformLogAppOpen() => FacebookAppEvents().logEvent(name: _appOpenEvent);
}
