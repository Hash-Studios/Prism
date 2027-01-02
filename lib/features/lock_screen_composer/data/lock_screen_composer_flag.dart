import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/logger/logger.dart';

/// Feature gate for the Clock-Aware Spatial & Depth Composer (`docs/features/lock-screen-composer.md`).
///
/// Defaults to `false` so existing preview and Set/Save flows stay unchanged until Remote Config enables it.
// ignore: avoid_classes_with_only_static_members
abstract final class LockScreenComposerFlag {
  static const String remoteConfigKey = 'lock_screen_composer_enabled';
  static const bool defaultEnabled = false;

  /// Test seam. Null reads Firebase Remote Config.
  static bool? debugOverride;

  static bool get enabled {
    final bool? override = debugOverride;
    if (override != null) return override;
    try {
      return FirebaseInit.remoteConfigIfInitialized?.getBool(remoteConfigKey) ?? defaultEnabled;
    } catch (error) {
      logger.w('[LockScreenComposer] flag unreadable, using default: $error');
      return defaultEnabled;
    }
  }
}
