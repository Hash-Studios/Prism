import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/readability/domain/readability.dart' show ReadabilityFrame;
import 'package:Prism/logger/logger.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

/// "Fits your Home Screen" (docs/features/home-fit.md): the flag, the saved mask and the wall scores.
///
/// Privacy: the screenshot never leaves the phone. Only [HomeScreenMask.encode] (a short string of cell letters) is
/// stored, in the local settings box. The screenshot itself is held in memory for this app session only, for the "My
/// icons" preview, and is never written, logged, uploaded or sent to Sentry or analytics.
class HomeFit {
  HomeFit._();

  static const String remoteConfigKey = 'home_screen_fit_enabled';
  static const bool defaultEnabled = false;

  static const String maskKey = 'home_fit_mask';
  static const String feedSortKey = 'home_fit_feed_sort';

  /// Test seam. Null reads Remote Config.
  static bool? debugOverride;

  static bool get enabled {
    final bool? override = debugOverride;
    if (override != null) return override;
    try {
      return FirebaseInit.remoteConfigIfInitialized?.getBool(remoteConfigKey) ?? defaultEnabled;
    } catch (error) {
      logger.w('[HomeFit] flag unreadable, using the default: $error');
      return defaultEnabled;
    }
  }

  /// The saved mask, or null when there is none or the flag is off.
  static HomeScreenMask? mask(SettingsLocalDataSource settings) =>
      enabled ? HomeScreenMask.parse(settings.get<String>(maskKey, defaultValue: '')) : null;

  static Future<void> saveMask(SettingsLocalDataSource settings, HomeScreenMask mask) async {
    await settings.set(maskKey, mask.encode());
    personalizedFeedSettingsRevision.value += 1;
  }

  /// Deletes the mask and the in-memory screenshot.
  static Future<void> forget(SettingsLocalDataSource settings) async {
    await settings.delete(maskKey);
    await settings.delete(feedSortKey);
    setSessionShot(null);
    personalizedFeedSettingsRevision.value += 1;
  }

  /// The saved mask from the app-wide settings, or null when the flag is off, there is none, or the settings are not
  /// set up (tests).
  static HomeScreenMask? get current {
    if (!enabled || !GetIt.instance.isRegistered<SettingsLocalDataSource>()) return null;
    return mask(GetIt.instance<SettingsLocalDataSource>());
  }

  /// The mask when the home feed sorts by fit, else null.
  static HomeScreenMask? get feedSortMask {
    final HomeScreenMask? saved = current;
    if (saved == null) return null;
    return GetIt.instance<SettingsLocalDataSource>().get<bool>(feedSortKey, defaultValue: false) ? saved : null;
  }

  /// The home feed sorts by fit. Needs the flag and a saved mask.
  static bool feedSort(SettingsLocalDataSource settings) =>
      mask(settings) != null && settings.get<bool>(feedSortKey, defaultValue: false);

  static Future<void> setFeedSort(SettingsLocalDataSource settings, bool value) async {
    await settings.set(feedSortKey, value);
    personalizedFeedSettingsRevision.value += 1;
  }

  /// The screenshot the user picked in this app session. Memory only.
  static ui.Image? get sessionShot => _sessionShot;
  static ui.Image? _sessionShot;

  static void setSessionShot(ui.Image? shot) {
    if (identical(shot, _sessionShot)) return;
    _sessionShot?.dispose();
    _sessionShot = shot;
  }
}

/// The screen height over width that the fit uses: the phone's own screen.
double homeFitScreenAspect() {
  final Iterable<ui.FlutterView> views = ui.PlatformDispatcher.instance.views;
  if (views.isEmpty) return 19.5 / 9;
  final ui.Size size = views.first.physicalSize;
  return size.width <= 0 ? 19.5 / 9 : size.height / size.width;
}

/// Wall maps made on the phone from each wall's thumbnail, kept in memory.
///
/// ponytail: on demand, from the thumbnail the grid has already cached, about 25k pixels a wall. A backfill onto the
/// wall doc would skip the decode but costs a write per wall and covers no Wallhaven or Pexels wall.
class WallFitScorer {
  WallFitScorer({this.decode = _decodeThumb});

  static final WallFitScorer instance = WallFitScorer();

  /// Gives the RGBA frame of a thumbnail as the screen shows it, [width] wide at [aspect].
  final Future<ReadabilityFrame> Function(String url, int width, double aspect) decode;

  static const int _frameWidth = 72;
  static const int _cacheSize = 400;
  static const Duration _timeout = Duration(seconds: 4);

  final LinkedHashMap<String, Future<WallMap?>> _maps = LinkedHashMap<String, Future<WallMap?>>();

  /// The map of the thumbnail at [url], or null when it does not load.
  Future<WallMap?> mapOf(String url, {double? aspect}) {
    if (url.isEmpty) return Future<WallMap?>.value();
    final Future<WallMap?>? hit = _maps.remove(url);
    if (hit != null) return _maps[url] = hit;
    final Future<WallMap?> made = _make(url, aspect ?? homeFitScreenAspect());
    _maps[url] = made;
    if (_maps.length > _cacheSize) _maps.remove(_maps.keys.first);
    return made;
  }

  Future<WallMap?> _make(String url, double aspect) async {
    try {
      final ReadabilityFrame frame = await decode(url, _frameWidth, aspect).timeout(_timeout);
      return wallMapOf(frame);
    } catch (error) {
      _maps.remove(url);
      logger.d('[HomeFit] no wall map: ${error.runtimeType}');
      return null;
    }
  }

  /// The fit of the wall at [url] for [mask], 0 to 100, or null when the thumbnail does not load.
  Future<int?> scoreOf(String url, HomeScreenMask mask) async {
    final double aspect = homeFitScreenAspect();
    final WallMap? map = await mapOf(url, aspect: aspect);
    return map == null ? null : fitScore(map, mask, aspect: aspect);
  }

  /// [items] from the best fit to the worst. Walls whose thumbnail does not load keep their order at the end.
  Future<List<FeedItemEntity>> rank(List<FeedItemEntity> items, HomeScreenMask mask) async {
    final Map<String, int?> scores = <String, int?>{};
    for (int start = 0; start < items.length; start += 6) {
      final List<FeedItemEntity> batch = items.sublist(start, (start + 6).clamp(0, items.length));
      final List<int?> batchScores = await Future.wait(batch.map((item) => scoreOf(item.thumbnailUrl, mask)));
      for (int i = 0; i < batch.length; i++) {
        scores[batch[i].thumbnailUrl] = batchScores[i];
      }
    }
    return rankByFit(items, (item) => scores[item.thumbnailUrl]);
  }

  @visibleForTesting
  void clear() => _maps.clear();
}

Future<ReadabilityFrame> _decodeThumb(String url, int width, double aspect) async {
  final ui.Image source = await decodeForFrame(CachedNetworkImageProvider(url), width * 3);
  try {
    final ui.Image frame = await renderReadabilityFrame(
      source,
      width: width,
      height: (width * aspect).round(),
      platform: defaultTargetPlatform,
    );
    try {
      return await readabilityFrameOf(frame);
    } finally {
      frame.dispose();
    }
  } finally {
    source.dispose();
  }
}
