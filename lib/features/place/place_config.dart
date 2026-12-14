import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/env/env.dart';
import 'package:flutter/foundation.dart';

/// Remote Config flag `prism_place_enabled`. Missing or unreadable means off. Off hides every Prism Place surface,
/// so nothing reads the canvas or opens a listener, and the server refuses placements.
class PlaceConfig {
  PlaceConfig._();

  static const String enabledKey = 'prism_place_enabled';

  @visibleForTesting
  static bool? override;

  static bool get enabled =>
      override ??
      (kDebugMode && Env.placeQaOpen) ||
          switch (FirebaseInit.remoteConfigIfInitialized?.getString(enabledKey).trim().toLowerCase()) {
            'true' || '1' => true,
            _ => false,
          };
}
