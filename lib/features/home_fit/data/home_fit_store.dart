import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/readability/domain/readability.dart' show ReadabilityFrame;
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:get_it/get_it.dart';

/// "Fits your Home Screen" (docs/features/home-fit.md): the flag, the saved mask and the wall scores.
///
/// Privacy: the screenshot never leaves the phone. Settings hold only [HomeScreenMask.encode] (a short string of cell
/// letters) and the sort switch. The decoded screenshot stays in memory for this app session, for the "My icons"
/// preview. The mobile gallery picker writes a temporary copy; the sheet deletes it right after reading it.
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
  static HomeScreenMask? mask(SettingsLocalDataSource settings) {
    if (!enabled) return null;
    try {
      return HomeScreenMask.parse(settings.get<String>(maskKey, defaultValue: ''));
    } catch (error) {
      logger.w('[HomeFit] mask unreadable, ignoring it: ${error.runtimeType}');
      return null;
    }
  }

  static Future<void> saveMask(SettingsLocalDataSource settings, HomeScreenMask mask) async {
    await settings.set(maskKey, mask.encode());
    personalizedFeedSettingsRevision.value += 1;
  }

  /// Deletes the mask and the in-memory screenshot.
  static Future<void> forget(SettingsLocalDataSource settings) async {
    await settings.delete(feedSortKey);
    // The sort is off once its key is gone, so the feed hears about it even when the mask delete fails.
    try {
      await settings.delete(maskKey);
      setSessionShot(null);
    } finally {
      personalizedFeedSettingsRevision.value += 1;
    }
  }

  /// Tells open screens when [activation] (a Remote Config fetch that finishes after startup) turns the flag on or off.
  /// Only a saved mask makes the flag change what a screen shows, so a user without one keeps the feed as it is.
  static void notifyOnActivation(Future<bool> activation) {
    final bool before = enabled;
    unawaited(
      activation.then<void>((_) {
        if (enabled == before) return;
        flagRevision.value += 1;
        if (_hasSavedMask) personalizedFeedSettingsRevision.value += 1;
      }, onError: (Object _) {}),
    );
  }

  /// Ticks on every flag flip from [notifyOnActivation], saved mask or not. The Tune rows show without a mask, so they
  /// listen here; feeds listen to [personalizedFeedSettingsRevision] and do not reload for a user without a mask.
  static final ValueNotifier<int> flagRevision = ValueNotifier<int>(0);

  /// A mask is in the app-wide settings, whatever the flag says.
  static bool get _hasSavedMask {
    if (!GetIt.instance.isRegistered<SettingsLocalDataSource>()) return false;
    try {
      return GetIt.instance<SettingsLocalDataSource>().get<String>(maskKey, defaultValue: '').isNotEmpty;
    } catch (_) {
      return false;
    }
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
    try {
      return GetIt.instance<SettingsLocalDataSource>().get<bool>(feedSortKey, defaultValue: false) ? saved : null;
    } catch (error) {
      logger.w('[HomeFit] feed sort unreadable, ignoring it: ${error.runtimeType}');
      return null;
    }
  }

  /// The home feed sorts by fit. Needs the flag and a saved mask.
  static bool feedSort(SettingsLocalDataSource settings) {
    if (mask(settings) == null) return false;
    try {
      return settings.get<bool>(feedSortKey, defaultValue: false);
    } catch (_) {
      return false;
    }
  }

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
  WallFitScorer({this.decode = _decodeThumb, this.rankBudget = const Duration(milliseconds: 1500)});

  static final WallFitScorer _instance = WallFitScorer();
  static WallFitScorer get instance => debugInstance ?? _instance;

  @visibleForTesting
  static WallFitScorer? debugInstance;

  /// The most [rank] waits for thumbnails in all. Walls still loading then count as unscored.
  final Duration rankBudget;

  /// Gives the RGBA frame of a thumbnail as the screen shows it, [width] wide at [aspect].
  final Future<ReadabilityFrame?> Function(String url, int width, double aspect) decode;

  static const int _frameWidth = 72;
  static const int _cacheSize = 400;
  static const Duration _timeout = Duration(seconds: 4);

  final LinkedHashMap<(String, double), Future<WallMap?>> _maps = LinkedHashMap<(String, double), Future<WallMap?>>();

  /// The map of the thumbnail at [url], or null when it does not load.
  Future<WallMap?> mapOf(String url, {double? aspect}) {
    if (url.isEmpty) return Future<WallMap?>.value();
    final double shape = aspect ?? homeFitScreenAspect();
    // The map is cut to the screen shape, so the shape is part of the key.
    final key = (url, shape);
    final Future<WallMap?>? hit = _maps.remove(key);
    if (hit != null) return _maps[key] = hit;
    final Future<WallMap?> made = _make(url, shape);
    _maps[key] = made;
    // A failure is not kept, so the next page or screen tries the thumbnail again. This runs after the line above, so
    // a decode that throws at once is removed too.
    unawaited(
      made.then((map) {
        if (map == null && identical(_maps[key], made)) _maps.remove(key);
      }),
    );
    if (_maps.length > _cacheSize) _maps.remove(_maps.keys.first);
    return made;
  }

  Future<WallMap?> _make(String url, double aspect) async {
    try {
      final ReadabilityFrame? frame = await decode(url, _frameWidth, aspect).timeout(_timeout);
      return frame == null ? null : wallMapOf(frame);
    } catch (error) {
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

  /// [items] from the best fit to the worst. Walls whose thumbnail does not load, or does not load within
  /// [rankBudget] in all, keep their order at the end. A wall still loading then keeps going and is cached for later.
  Future<List<FeedItemEntity>> rank(List<FeedItemEntity> items, HomeScreenMask mask) async {
    final Map<String, int?> scores = <String, int?>{};
    final Stopwatch clock = Stopwatch()..start();
    for (int start = 0; start < items.length; start += 6) {
      final Duration left = rankBudget - clock.elapsed;
      if (left <= Duration.zero) break;
      final List<FeedItemEntity> batch = items.sublist(start, (start + 6).clamp(0, items.length));
      final List<int?> batchScores = await Future.wait(
        batch.map((item) => scoreOf(item.thumbnailUrl, mask).timeout(left, onTimeout: () => null)),
      );
      for (int i = 0; i < batch.length; i++) {
        scores[batch[i].thumbnailUrl] = batchScores[i];
      }
    }
    return rankByFit(items, (item) => scores[item.thumbnailUrl]);
  }

  @visibleForTesting
  void clear() => _maps.clear();
}

Future<ReadabilityFrame?> _decodeThumb(String url, int width, double aspect) async {
  // The grid's own cache: a thumbnail the grid has shown is read from disk, and one it has not is fetched once into the
  // cache the grid then reads. No extra download, and nothing but the wall URL goes out.
  final file =
      (await PrismImageCache.instance.getFileFromCache(url))?.file ?? await PrismImageCache.instance.getSingleFile(url);
  final ui.Image source = await decodeForFrame(FileImage(file), width * 3);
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
