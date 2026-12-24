import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/first_wallpaper_conversion.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

void main() {
  late SettingsLocalDataSource settings;
  late List<AnalyticsEvent> tracked;

  FirstWallpaperConversion conversion() =>
      FirstWallpaperConversion(settings: () => settings, track: (AnalyticsEvent event) async => tracked.add(event));

  SetWallEvent setWall(BinaryResultValue result) =>
      SetWallEvent(wallpaperTarget: WallpaperTarget.both, result: result, source: 'detail');

  setUp(() {
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    tracked = <AnalyticsEvent>[];
  });

  test('the first successful set counts once, and a failed set does not count', () async {
    final FirstWallpaperConversion first = conversion();
    first.onTracked(setWall(BinaryResultValue.failure));
    expect(tracked, isEmpty);

    first.onTracked(setWall(BinaryResultValue.success));
    first.onTracked(setWall(BinaryResultValue.success));
    first.onTracked(const DownloadWallpaperEvent(link: 'l', source: 'detail'));
    await pumpEventQueue();

    final FirstWallpaperUsedEvent event = tracked.cast<FirstWallpaperUsedEvent>().single;
    expect(event.method, 'set');
    expect(event.source, 'detail');
  });

  test('a saved download counts, and the next launch does not count again', () async {
    conversion().onTracked(const DownloadWallpaperEvent(link: 'l', sourceContext: 'folder'));
    await pumpEventQueue();
    conversion().onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();

    final FirstWallpaperUsedEvent event = tracked.cast<FirstWallpaperUsedEvent>().single;
    expect(event.method, 'download');
    expect(event.source, 'folder');
    expect(settings.get<bool>(FirstWallpaperConversion.doneKey, defaultValue: false), isTrue);
  });

  test('the onboarding wallpaper and a home and lock pair count, and their failures do not', () async {
    Future<({String method, String? source})> firstUse(List<AnalyticsEvent> events) async {
      tracked = <AnalyticsEvent>[];
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      final FirstWallpaperConversion first = conversion();
      events.forEach(first.onTracked);
      await pumpEventQueue();
      final FirstWallpaperUsedEvent event = tracked.cast<FirstWallpaperUsedEvent>().single;
      return (method: event.method, source: event.source);
    }

    OnboardingV2FirstWallpaperActionEvent onboarding(BinaryResultValue result, String platform) =>
        OnboardingV2FirstWallpaperActionEvent(result: result, elapsedMs: 900, platform: platform);
    SetWallPairEvent pair(String result) => SetWallPairEvent(homeSource: 'detail', lockSource: 'pick', result: result);

    expect(
      await firstUse(<AnalyticsEvent>[
        onboarding(BinaryResultValue.failure, 'android'),
        pair('failure'),
        pair('success'),
      ]),
      (method: 'set', source: 'detail'),
    );
    expect(await firstUse(<AnalyticsEvent>[pair('partial'), onboarding(BinaryResultValue.success, 'android')]), (
      method: 'set',
      source: 'onboarding',
    ));
    expect(await firstUse(<AnalyticsEvent>[onboarding(BinaryResultValue.success, 'ios')]), (
      method: 'download',
      source: 'onboarding',
    ));
  });

  test('a wallpaper used before settings open still lets a later use count', () async {
    bool ready = false;
    final FirstWallpaperConversion first = FirstWallpaperConversion(
      settings: () => ready ? settings : null,
      track: (AnalyticsEvent event) async => tracked.add(event),
    );
    first.onTracked(setWall(BinaryResultValue.success));
    expect(tracked, isEmpty);

    ready = true;
    first.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked.single, isA<FirstWallpaperUsedEvent>());
  });

  test('an install that onboarded before this version never counts, and a new install still does', () async {
    await settings.set(OnboardingV2Keys.onboardedNew, true);
    final FirstWallpaperConversion existing = conversion()..markExistingInstall();
    existing.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked, isEmpty);

    settings = SettingsLocalDataSource(InMemoryLocalStore());
    final FirstWallpaperConversion fresh = conversion()..markExistingInstall();
    // A new install onboards later in its first session, and later launches must not mark it as existing.
    await settings.set(OnboardingV2Keys.onboardedNew, true);
    conversion().markExistingInstall();
    fresh.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked.single, isA<FirstWallpaperUsedEvent>());
  });

  test('a failed save sends nothing, and the next use retries', () async {
    final _FailOnceStore store = _FailOnceStore();
    settings = SettingsLocalDataSource(store);
    final FirstWallpaperConversion first = conversion();
    first.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked, isEmpty);

    first.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked.single, isA<FirstWallpaperUsedEvent>());
  });

  test('an existing install stays excluded when saving its mark fails', () async {
    final _FailOnceStore store = _FailOnceStore();
    settings = SettingsLocalDataSource(store);
    store.data[PersistenceKeys.settings(OnboardingV2Keys.onboardedNew)] = true;
    final FirstWallpaperConversion existing = conversion()..markExistingInstall();
    await pumpEventQueue();
    existing.onTracked(setWall(BinaryResultValue.success));
    await pumpEventQueue();
    expect(tracked, isEmpty);
  });
}

class _FailOnceStore extends InMemoryLocalStore {
  bool _failed = false;

  @override
  Future<void> set(String key, Object? value) {
    if (_failed) return super.set(key, value);
    _failed = true;
    return Future<void>.error(StateError('write rejected'));
  }
}
