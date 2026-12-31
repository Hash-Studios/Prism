import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_session_manager.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/providers/firebase_analytics_provider.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_schedule.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

typedef ConsentStep = Future<void> Function();
typedef CanRequestAds = Future<bool> Function();
typedef PrivacyOptionsRequired = Future<bool> Function();

/// Resolves true when the user allows tracking, or the platform has no App Tracking Transparency.
/// Throws while iOS has no final answer.
typedef TrackingRequest = Future<bool> Function();

/// Sets whether SDKs other than ads may use the advertising identifier. Runs once per final ATT answer.
typedef AdIdentifierConsent = Future<void> Function({required bool allowed});

/// The time until which Prism must not ask for tracking, or null when it may ask now.
typedef TrackingHoldRead = Future<DateTime?> Function();

/// Tells iOS not to ask on its own until [until]. Returns the answer that iOS already has, or null without one.
typedef HoldTracking = Future<bool?> Function(DateTime until);

typedef ConsentStatusRead = Future<ConsentStatus> Function();
typedef PrivacyOptionsStatusRead = Future<PrivacyOptionsRequirementStatus> Function();

/// True when the device lets apps use its advertising ID.
typedef AdIdStatus = Future<bool> Function();

/// A failed UMP consent info update. [code] is UMP's native error code: iOS `UMPRequestErrorCode` (1 internal,
/// 2 invalid app ID, 3 network, 4 misconfiguration) or Android `FormError.ErrorCode` (1 internal, 2 internet,
/// 3 invalid operation, 4 timeout). The message can name the app ID, so it stays out of analytics.
class UmpUpdateException implements Exception {
  const UmpUpdateException(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'UmpUpdateException($code): $message';
}

/// Google UMP consent. Ads load only after [ensure] returns true. It never throws.
class AdConsent {
  AdConsent({
    ConsentStep? requestInfoUpdate,
    ConsentStep? showFormIfRequired,
    CanRequestAds? canRequestAds,
    PrivacyOptionsRequired? privacyOptionsRequired,
    ConsentStep? showPrivacyOptions,
    TrackingRequest? requestTracking,
    TrackingHoldRead? trackingHoldUntil,
    HoldTracking? holdTracking,
    AdIdentifierConsent? allowAdIdentifiers,
    ConsentStatusRead? consentStatus,
    PrivacyOptionsStatusRead? privacyOptionsStatus,
    AdIdStatus? adIdAllowed,
    this.updateTimeout = const Duration(seconds: 10),
    this.trackingTimeout = const Duration(seconds: 12),
  }) : _requestInfoUpdate = requestInfoUpdate ?? _platformRequestInfoUpdate,
       _showFormIfRequired = showFormIfRequired ?? _platformShowFormIfRequired,
       _canRequestAds = canRequestAds ?? ConsentInformation.instance.canRequestAds,
       _privacyOptionsRequired = privacyOptionsRequired ?? _platformPrivacyOptionsRequired,
       _showPrivacyOptions = showPrivacyOptions ?? _platformShowPrivacyOptions,
       _requestTracking = requestTracking ?? _platformRequestTracking,
       _trackingHoldUntil = trackingHoldUntil ?? _ritualHoldUntil,
       _holdTracking = holdTracking ?? _platformHoldTracking,
       _allowAdIdentifiers = allowAdIdentifiers ?? _platformAllowAdIdentifiers,
       _consentStatus = consentStatus ?? ConsentInformation.instance.getConsentStatus,
       _privacyOptionsStatus = privacyOptionsStatus ?? ConsentInformation.instance.getPrivacyOptionsRequirementStatus,
       _adIdAllowed = adIdAllowed ?? _platformAdIdAllowed;

  static AdConsent instance = AdConsent();

  final ConsentStep _requestInfoUpdate;
  final ConsentStep _showFormIfRequired;
  final CanRequestAds _canRequestAds;
  final PrivacyOptionsRequired _privacyOptionsRequired;
  final ConsentStep _showPrivacyOptions;
  final TrackingRequest _requestTracking;
  final TrackingHoldRead _trackingHoldUntil;
  final HoldTracking _holdTracking;
  final AdIdentifierConsent _allowAdIdentifiers;
  final ConsentStatusRead _consentStatus;
  final PrivacyOptionsStatusRead _privacyOptionsStatus;
  final AdIdStatus _adIdAllowed;
  final Duration updateTimeout;
  final Duration trackingTimeout;

  Future<bool>? _pending;
  Future<bool>? _tracking;
  Future<void>? _updating;
  int? _updatedGeneration;
  bool _trackingAllowed = false;
  bool _trackingAnswered = false;
  int generation = 0;
  bool privacyOptionsOpen = false;
  final Set<void Function()> invalidationListeners = <void Function()>{};

  /// True until tracking is allowed. Ad requests then ask Google for non-personalized ads.
  bool get nonPersonalizedAds => !_trackingAllowed;

  /// The final tracking answer: true when allowed, false when refused, null while iOS has no final ATT answer.
  /// Platforms without App Tracking Transparency answer true.
  Future<bool?> trackingAnswer() async => await requestTracking() ? _trackingAllowed : null;

  /// Runs UMP's `requestConsentInfoUpdate` at most once per [generation] (while coalescing concurrent callers), so
  /// `ensure()` and `MetaAttribution.start()` share one network round-trip per launch. Invalidated when privacy
  /// options open/close or when `ensure()` returns refused so a retry fetches fresh consent.
  Future<void> _updateInfo() {
    final int currentGeneration = generation;
    if (_updatedGeneration == currentGeneration) return Future<void>.value();
    return _updating ??= _requestInfoUpdate()
        .timeout(updateTimeout)
        .then((_) {
          if (generation == currentGeneration) _updatedGeneration = currentGeneration;
        })
        .whenComplete(() => _updating = null);
  }

  /// The raw UMP answer of the last [consentNotRequired] check, as `<consentStatus>/<privacyOptions>`, or the step
  /// that failed: `update_failed:<code_N|timeout|type>` or `read_failed`. `not_checked` means the check stopped
  /// before the read: no final ATT answer, or the privacy options opened. For diagnostics. No IDs.
  String umpSummary = 'unread';

  /// True only outside the regions that need consent. UMP marks those with a privacy options entry point that the
  /// user must be able to reopen: GDPR (EEA, UK, Switzerland) and the US state regulations. `consentStatus` is not
  /// a region signal: an IDFA explainer message makes it `required` or `obtained` everywhere on iOS.
  /// A stored UMP answer can refer to another region, so this needs a fresh update, even for users who see no ads.
  Future<bool> consentNotRequired() async {
    umpSummary = 'not_checked';
    String failure = 'tracking_failed';
    try {
      final int before = generation;
      if (privacyOptionsOpen) return false;
      if (!await requestTracking()) return false;
      if (privacyOptionsOpen || before != generation) return false;
      failure = 'update_failed';
      await _updateInfo();
      if (privacyOptionsOpen || before != generation) return false;
      failure = 'read_failed';
      final ConsentStatus status = await _consentStatus();
      final PrivacyOptionsRequirementStatus options = await _privacyOptionsStatus();
      if (privacyOptionsOpen || before != generation) return false;
      umpSummary = '${status.name}/${options.name}';
      // After a real update UMP knows the consent status. `unknown` means the answer is not from this update.
      return options == PrivacyOptionsRequirementStatus.notRequired && status != ConsentStatus.unknown;
    } catch (error, stackTrace) {
      umpSummary = failure == 'update_failed' ? 'update_failed:${_updateFailure(error)}' : failure;
      logger.w('Could not read the consent status.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  static String _updateFailure(Object error) => switch (error) {
    UmpUpdateException(:final int code) => 'code_$code',
    TimeoutException() => 'timeout',
    _ => error.runtimeType.toString(),
  };

  /// True when the advertising ID is available: ATT allowed on iOS, ad ID not limited or deleted on Android.
  /// False on any error.
  Future<bool> adIdAllowed() async {
    try {
      return await _adIdAllowed();
    } catch (error, stackTrace) {
      logger.w('Could not read the ad ID status.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// Asks for App Tracking Transparency (iOS only). Every ad request waits for a terminal answer first.
  Future<bool> requestTracking() {
    final Future<bool> pending = _tracking ??= _askTracking();
    unawaited(
      pending.then((bool allowed) {
        if (!allowed && identical(_tracking, pending)) _tracking = null;
      }),
    );
    return pending;
  }

  Future<bool> _askTracking() async {
    try {
      final DateTime? holdUntil = await _trackingHoldUntil();
      if (holdUntil != null) {
        // The prompt can have shown before the hold, for example when Remote Config was late on the first launch.
        final bool? answer = await _holdTracking(holdUntil);
        if (answer == null) return false;
        _trackingAllowed = answer;
      } else {
        _trackingAllowed = await _requestTracking().timeout(trackingTimeout);
      }
      _trackingAnswered = true;
      unawaited(_allowAdIdentifiersSafely(_trackingAllowed));
      return true;
    } catch (error, stackTrace) {
      logger.w('Could not ask for tracking permission.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> _allowAdIdentifiersSafely(bool allowed) async {
    try {
      await _allowAdIdentifiers(allowed: allowed);
    } catch (error, stackTrace) {
      logger.w('Could not set the ad identifier consent.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
    }
  }

  Future<bool> canShow() async {
    try {
      final int before = generation;
      if (privacyOptionsOpen) return false;
      if (!await requestTracking()) return false;
      if (privacyOptionsOpen || before != generation) return false;
      final allowed = await _canRequestAds();
      return allowed && !privacyOptionsOpen && before == generation;
    } catch (_) {
      return false;
    }
  }

  /// Runs the consent flow once per session. A refused result is not kept, so the next call tries again.
  Future<bool> ensure() {
    if (privacyOptionsOpen) return Future<bool>.value(false);
    final Future<bool> pending = _pending ??= _run(generation);
    unawaited(
      pending.then((bool canRequest) {
        if (!canRequest && identical(_pending, pending)) {
          _pending = null;
          _updatedGeneration = null;
        }
      }),
    );
    return pending;
  }

  /// True when the user must be able to reopen the consent choices, for example in the EEA and the UK.
  Future<bool> privacyOptionsRequired() async {
    try {
      // On iOS, read Google's stored consent only after a final ATT answer. This never asks for ATT itself.
      if (!_trackingAnswered && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) return false;
      return await _privacyOptionsRequired();
    } catch (error, stackTrace) {
      logger.w('Could not read the privacy options status.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// Opens the UMP privacy options form. It never throws.
  Future<void> showPrivacyOptions() async {
    privacyOptionsOpen = true;
    _pending = null;
    _updatedGeneration = null;
    generation++;
    for (final listener in invalidationListeners.toList()) {
      listener();
    }
    try {
      if (!await requestTracking()) return;
      await _showPrivacyOptions();
    } catch (error, stackTrace) {
      logger.w('Could not show the privacy options.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
    } finally {
      privacyOptionsOpen = false;
      _pending = null;
      _updatedGeneration = null;
      generation++;
      for (final listener in invalidationListeners.toList()) {
        listener();
      }
    }
  }

  Future<bool> _run(int generationAtStart) {
    return PerformanceProbe.measure('startup', 'ad_consent', () async {
      if (!await requestTracking()) {
        unawaited(analytics.track(const AdConsentResultEvent(status: 'refused')));
        return false;
      }
      if (privacyOptionsOpen || generationAtStart != generation) {
        unawaited(analytics.track(const AdConsentResultEvent(status: 'refused')));
        return false;
      }

      try {
        await _updateInfo();
        if (privacyOptionsOpen || generationAtStart != generation) {
          unawaited(analytics.track(const AdConsentResultEvent(status: 'refused')));
          return false;
        }
        await _showFormIfRequired();
      } catch (error, stackTrace) {
        logger.w(
          'Ad consent flow failed; using the stored consent.',
          tag: 'AdConsent',
          error: error,
          stackTrace: stackTrace,
        );
      }
      bool canRequest;
      try {
        canRequest = await _canRequestAds();
      } catch (error, stackTrace) {
        logger.w('Could not read ad consent.', tag: 'AdConsent', error: error, stackTrace: stackTrace);
        canRequest = false;
      }
      canRequest = canRequest && !privacyOptionsOpen && generationAtStart == generation;
      unawaited(analytics.track(AdConsentResultEvent(status: canRequest ? 'can_request' : 'refused')));
      return canRequest;
    });
  }

  static const MethodChannel _trackingChannel = MethodChannel('prism/tracking');

  static Future<DateTime?> _ritualHoldUntil() => ritualHoldUntil(
    installedAt: AnalyticsSessionManager.instance.firstLaunchAtUtc,
    remoteConfigSettled: StartupRepositoryImpl.firstBootstrapEnded,
  );

  @visibleForTesting
  static Future<DateTime?> ritualHoldUntil({
    required DateTime? installedAt,
    required Future<void> remoteConfigSettled,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    if (installedAt != null && RitualSchedule.isWithinNewInstall(installedAtUtc: installedAt, now: DateTime.now())) {
      // The first launch has no Remote Config values yet, so the flag still reads as off.
      await remoteConfigSettled.timeout(const Duration(seconds: 8), onTimeout: () {});
    }
    if (!First48hRitualConfig.enabled || !getIt.isRegistered<First48hRitualCubit>()) return null;
    return getIt<First48hRitualCubit>().attHoldUntil;
  }

  static Future<bool?> _platformHoldTracking(DateTime until) async => _finalAnswer(
    await _trackingChannel.invokeMethod<String>('hold', <String, Object?>{'untilMs': until.millisecondsSinceEpoch}),
  );

  /// Null while iOS has no final answer.
  static bool? _finalAnswer(String? status) => switch (status) {
    'authorized' => true,
    'denied' || 'restricted' => false,
    _ => null,
  };

  static Future<bool> _platformRequestTracking() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return true;
    final String? status = await _trackingChannel.invokeMethod<String>('request');
    if (kDebugMode) debugPrint('ATT status: $status');
    return _finalAnswer(status) ?? (throw StateError('Tracking permission did not reach a terminal status: $status'));
  }

  static Future<bool> _platformAdIdAllowed() async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.iOS) return await instance.trackingAnswer() ?? false;
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    return await _trackingChannel.invokeMethod<bool>('adIdAllowed') ?? false;
  }

  static Future<void> _platformAllowAdIdentifiers({required bool allowed}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    if (await FirebaseInit.readyFuture) await FirebaseAnalyticsProvider.setAdConsent(granted: allowed);
  }

  static Future<bool> _platformPrivacyOptionsRequired() async =>
      await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
      PrivacyOptionsRequirementStatus.required;

  static Future<void> _platformShowPrivacyOptions() {
    final Completer<void> completer = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((FormError? error) {
      if (error == null) {
        completer.complete();
      } else {
        completer.completeError(StateError('${error.errorCode}: ${error.message}'));
      }
    });
    return completer.future;
  }

  static Future<void> _platformRequestInfoUpdate() {
    final Completer<void> completer = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      completer.complete,
      (FormError error) => completer.completeError(UmpUpdateException(error.errorCode, error.message)),
    );
    return completer.future;
  }

  static Future<void> _platformShowFormIfRequired() {
    final Completer<void> completer = Completer<void>();
    ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
      if (error == null) {
        completer.complete();
      } else {
        completer.completeError(StateError('${error.errorCode}: ${error.message}'));
      }
    });
    return completer.future;
  }
}
