import 'dart:async';

import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';

/// Remote Config switch for Meta ad attribution (docs/features/meta-ads-attribution.md). Off sends nothing to Meta.
class MetaAdsFlag {
  MetaAdsFlag._();

  static const String remoteConfigKey = 'meta_ads_enabled';
  static const bool defaultEnabled = false;

  /// Test seam. Null reads Remote Config.
  static bool? debugOverride;

  static Completer<void> _fetched = Completer<void>();

  static bool get enabled {
    final bool? override = debugOverride;
    if (override != null) return override;
    if (kDebugMode && Env.metaAdsQaOn) return true;
    try {
      return FirebaseInit.remoteConfigIfInitialized?.getBool(remoteConfigKey) ?? defaultEnabled;
    } catch (error) {
      logger.w('[MetaAds] flag unreadable, using the default: $error');
      return defaultEnabled;
    }
  }

  /// Startup passes this launch's Remote Config fetch, so the first launch reads the fresh value, not the default.
  static void notifyOnActivation(Future<bool> activation) {
    unawaited(activation.then<void>((_) => _markFetched(), onError: (Object _) => _markFetched()));
  }

  static void _markFetched() {
    if (!_fetched.isCompleted) _fetched.complete();
  }

  /// The flag after this launch's fetch. A fetch slower than [wait], or no fetch, uses the activated or default value.
  static Future<bool> settled({Duration wait = const Duration(seconds: 10)}) async {
    if (debugOverride == null) await _fetched.future.timeout(wait, onTimeout: () {});
    return enabled;
  }

  @visibleForTesting
  static void resetForTesting() {
    debugOverride = null;
    _fetched = Completer<void>();
  }
}
