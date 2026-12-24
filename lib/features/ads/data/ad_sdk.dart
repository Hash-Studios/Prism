import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

abstract final class AdSdk {
  static Future<InitializationStatus>? _initialization;

  static Future<InitializationStatus> initialize() {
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
  static void resetForTesting() {
    _initialization = null;
  }
}

Future<InitializationStatus> initializeMobileAds() => AdSdk.initialize();
