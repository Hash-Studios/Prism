import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:flutter/foundation.dart';

/// Logs `first_wallpaper_used` once per install, on the first wallpaper set or saved. Ad networks import it as the
/// "got value" conversion, so it counts once like `first_open`, while `set_wall` and `download_wallpaper` count
/// every use.
class FirstWallpaperConversion {
  FirstWallpaperConversion({
    required SettingsLocalDataSource? Function() settings,
    required Future<void> Function(AnalyticsEvent event) track,
  }) : _settings = settings,
       _track = track;

  static final FirstWallpaperConversion instance = FirstWallpaperConversion(
    settings: () {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      return settings.isOpen ? settings : null;
    },
    track: (AnalyticsEvent event) => AnalyticsRuntime.instance.track(event),
  );

  static const String doneKey = 'analytics.first_wallpaper_used';

  final SettingsLocalDataSource? Function() _settings;
  final Future<void> Function(AnalyticsEvent event) _track;
  bool _done = false;
  bool _attached = false;

  /// Call once at launch, before the first frame. Events tracked earlier are not seen.
  void attach() {
    if (_attached) return;
    _attached = true;
    AnalyticsRuntime.trackListeners.add(onTracked);
  }

  /// The first launch with this class decides once whether the install already existed. A user who finished
  /// onboarding before this version came from no ad we can attribute now, so their next wallpaper does not count.
  /// Call at startup before the first frame, so onboarding in this launch can't make a new install look existing.
  void markExistingInstall() {
    final SettingsLocalDataSource? settings = _settings();
    if (settings == null || settings.get<bool?>(doneKey) != null) return;
    final bool existing = settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false);
    // A failed save only means the next launch decides again. Until then, an existing install stays excluded.
    if (existing) _done = true;
    unawaited(settings.set(doneKey, existing).catchError((Object _) {}));
  }

  @visibleForTesting
  void onTracked(AnalyticsEvent event) {
    if (_done) return;
    final ({String method, String? source})? use = switch (event) {
      SetWallEvent(result: BinaryResultValue.success, :final String? source) => (method: 'set', source: source),
      // A home and lock pair logs only this event, not set_wall.
      SetWallPairEvent(result: 'success', :final String homeSource) => (method: 'set', source: homeSource),
      // Onboarding sets the first wallpaper on Android and saves it elsewhere, and logs neither set_wall nor
      // download_wallpaper.
      OnboardingV2FirstWallpaperActionEvent(result: BinaryResultValue.success, :final String platform) => (
        method: platform == 'android' ? 'set' : 'download',
        source: 'onboarding',
      ),
      DownloadWallpaperEvent(:final String? source, :final String? sourceContext) => (
        method: 'download',
        source: source ?? sourceContext,
      ),
      _ => null,
    };
    if (use == null) return;
    final SettingsLocalDataSource? settings = _settings();
    if (settings == null) return;
    _done = true;
    if (settings.get<bool>(doneKey, defaultValue: false)) return;
    unawaited(_record(settings, FirstWallpaperUsedEvent(method: use.method, source: use.source)));
  }

  /// Sends the event only once the flag is saved, so a failed save can never send it twice. A later use retries.
  Future<void> _record(SettingsLocalDataSource settings, FirstWallpaperUsedEvent event) async {
    try {
      await settings.set(doneKey, true);
    } catch (_) {
      _done = false;
      return;
    }
    await _track(event);
  }
}
