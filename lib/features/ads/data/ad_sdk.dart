import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

Future<InitializationStatus>? _initialization;

Future<InitializationStatus> initializeMobileAds() {
  final Future<InitializationStatus>? existing = _initialization;
  if (existing != null) return existing;
  final Future<InitializationStatus> pending = MobileAds.instance.initialize();
  _initialization = pending;
  unawaited(
    pending.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_initialization, pending)) _initialization = null;
      },
    ),
  );
  return pending;
}

@visibleForTesting
void resetMobileAdsInitializationForTesting() {
  _initialization = null;
}
