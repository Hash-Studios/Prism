import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/env/env.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';

/// Remote Config switch for home screen setups (docs/features/setups.md). Off hides the tab and every other entry.
/// Admins always see it, so there are good setups to show before everyone gets it.
class SetupsConfig {
  SetupsConfig._();

  static const String remoteConfigKey = 'setups_enabled';
  static const bool defaultEnabled = false;

  /// Test seam. Null reads Remote Config.
  static bool? debugOverride;

  static bool get enabled {
    final bool? override = debugOverride;
    if (override != null) return override;
    if (kDebugMode && Env.localQa) return true;
    try {
      return (FirebaseInit.remoteConfigIfInitialized?.getBool(remoteConfigKey) ?? defaultEnabled) ||
          app_state.isAdminUser();
    } catch (error) {
      logger.w('[Setups] flag unreadable, using the default: $error');
      return defaultEnabled;
    }
  }
}
