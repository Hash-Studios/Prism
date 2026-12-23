import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/ads/data/ad_experiment_telemetry.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Owns one preload for a detail route opened from a wallpaper grid.
class ExperimentalInterstitialReturn extends StatefulWidget {
  const ExperimentalInterstitialReturn({
    required this.grid,
    required this.child,
    this.service,
    this.android,
    this.loadAd,
    super.key,
  });

  final BuildContext grid;
  final Widget child;
  final AdExperimentService? service;
  final bool? android;
  final Future<void> Function(String id, InterstitialAdLoadCallback callback)? loadAd;

  @override
  State<ExperimentalInterstitialReturn> createState() => _ExperimentalInterstitialReturnState();
}

class _ExperimentalInterstitialReturnState extends State<ExperimentalInterstitialReturn> with WidgetsBindingObserver {
  AdExperimentService get _service => widget.service ?? AdExperimentService.instance;
  InterstitialAd? _ad;
  int _generation = 0;
  int? _bucket;
  String _version = '';
  bool _returning = false;
  bool _loading = false;
  bool _preloadInFlight = false;
  bool _lastLoadNoFill = false;
  StreamSubscription<void>? _sessionSubscription;

  @override
  void initState() {
    super.initState();
    _service.consumeSuccessfulWallpaperAction();
    _service.wallpaperActionListenable.addListener(_onWallpaperAction);
    AdConsent.instance.invalidationListeners.add(_invalidate);
    _sessionSubscription = _service.watchEligibilityChanges().listen((_) => _invalidate());
    WidgetsBinding.instance.addObserver(this);
  }

  bool get _active =>
      mounted &&
      !_returning &&
      ModalRoute.of(context)?.isCurrent == true &&
      TickerMode.valuesOf(context).enabled &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  void _sync() {
    // After the pop, _showAfterReturn owns the ad and rechecks the grid itself.
    if (_returning) return;
    if (!_active) {
      _invalidate();
    }
  }

  void _onWallpaperAction() {
    if (_returning || !_active || _loading || _ad != null) return;
    if (!_service.config.enabled(AdExperimentFormat.interstitial)) return;
    unawaited(_preload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  void _detachListeners() {
    AdConsent.instance.invalidationListeners.remove(_invalidate);
    unawaited(_sessionSubscription?.cancel());
    _sessionSubscription = null;
  }

  void _invalidate() {
    _generation++;
    _loading = false;
    _preloadInFlight = false;
    _lastLoadNoFill = false;
    _ad?.dispose();
    _ad = null;
  }

  void _event(String outcome, {double? value, String? currency, String? precision}) {
    final bucket = _bucket;
    if (bucket == null) return;
    trackAdExperiment(
      AdExperimentEvent(
        placement: 'return_to_browse',
        format: AdExperimentFormat.interstitial,
        bucket: bucket,
        version: _version,
        outcome: outcome,
        valueMicros: value,
        currency: currency,
        precision: precision,
      ),
    );
  }

  Future<void> _preload() async {
    _loading = true;
    _preloadInFlight = true;
    _lastLoadNoFill = false;
    final generation = _generation;
    bool awaitingCallback = false;
    try {
      if (widget.android == null && !Platform.isAndroid && !Platform.isIOS) return;
      if (!await _service.permits(AdExperimentFormat.interstitial, active: true, action: true)) return;
      if (generation != _generation || (!_active && !_returning)) return;
      try {
        await _service.initializeAds();
      } catch (_) {
        return;
      }
      final config = _service.config;
      final id = config.unitId(AdExperimentFormat.interstitial, android: widget.android ?? Platform.isAndroid);
      final bucket = await _service.bucket();
      if (generation != _generation || (!_active && !_returning) || id.isEmpty || bucket == null) return;
      _bucket = bucket;
      _version = config.version;
      _event('requested');
      final callback = InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (generation != _generation || (!_active && !_returning)) {
            ad.dispose();
            return;
          }
          _preloadInFlight = false;
          _ad = ad;
          _event('loaded');
        },
        onAdFailedToLoad: (_) {
          if (generation == _generation) {
            _preloadInFlight = false;
            _lastLoadNoFill = true;
          }
          _event('no_fill');
        },
      );
      awaitingCallback = true;
      await (widget.loadAd?.call(id, callback) ??
          InterstitialAd.load(
            adUnitId: id,
            request: AdRequest(nonPersonalizedAds: AdConsent.instance.nonPersonalizedAds),
            adLoadCallback: callback,
          ));
    } catch (_) {
      awaitingCallback = false;
      _event('failed');
    } finally {
      if (!awaitingCallback && generation == _generation) {
        _preloadInFlight = false;
      }
    }
  }

  Future<void> _showAfterReturn() async {
    if (_ad == null && !_preloadInFlight) {
      if (_lastLoadNoFill) {
        unawaited(analytics.track(const AdInterstitialOutcomeEvent(outcome: 'no_fill', placement: 'return_to_browse')));
      }
      _detachListeners();
      return;
    }
    final generation = _generation;
    final grid = widget.grid;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final ad = _ad;
    _ad = null;
    _detachListeners();
    if (ad == null) {
      final String outcome = generation != _generation
          ? 'skipped_inactive'
          : _lastLoadNoFill
          ? 'no_fill'
          : 'skipped_late_load';
      // Discard any late load that finishes after the return window has passed.
      _generation++;
      _preloadInFlight = false;
      _lastLoadNoFill = false;
      unawaited(analytics.track(AdInterstitialOutcomeEvent(outcome: outcome, placement: 'return_to_browse')));
      return;
    }
    if (generation != _generation ||
        !grid.mounted ||
        ModalRoute.of(grid)?.isCurrent != true ||
        !TickerMode.valuesOf(grid).enabled ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        AdConsent.instance.privacyOptionsOpen ||
        !_service.config.enabled(AdExperimentFormat.interstitial)) {
      unawaited(
        analytics.track(const AdInterstitialOutcomeEvent(outcome: 'skipped_inactive', placement: 'return_to_browse')),
      );
      ad.dispose();
      return;
    }
    Stopwatch? showTimer;
    bool outcomeReported = false;
    void trackOutcome(String outcome) {
      if (outcomeReported) return;
      outcomeReported = true;
      unawaited(
        analytics.track(
          AdInterstitialOutcomeEvent(
            outcome: outcome,
            placement: 'return_to_browse',
            durationMs: showTimer?.elapsedMilliseconds,
          ),
        ),
      );
    }

    ad.onPaidEvent = (_, value, precision, currency) =>
        _event('paid', value: value, precision: precision.name, currency: currency);
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (_) {
        showTimer = Stopwatch()..start();
        unawaited(_service.recordFullscreen().catchError((Object _) {}));
      },
      onAdImpression: (_) {
        unawaited(_service.recordInterstitialImpression().catchError((Object _) {}));
        _event('impression');
      },
      onAdDismissedFullScreenContent: (ad) {
        trackOutcome('dismissed');
        ad.dispose();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        _event('failed_to_show');
        trackOutcome('failed_to_show');
        ad.dispose();
      },
    );
    try {
      await ad.show();
    } catch (_) {
      _event('failed_to_show');
      trackOutcome('failed_to_show');
      ad.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _service.wallpaperActionListenable.removeListener(_onWallpaperAction);
    if (!_returning) {
      _detachListeners();
      _invalidate();
      _service.consumeSuccessfulWallpaperAction();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop || _returning) return;
      _returning = true;
      if (_service.consumeSuccessfulWallpaperAction()) {
        unawaited(_showAfterReturn());
      } else {
        _detachListeners();
        _invalidate();
      }
    },
    child: widget.child,
  );
}
