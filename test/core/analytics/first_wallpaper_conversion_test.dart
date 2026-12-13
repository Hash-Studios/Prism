import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/first_wallpaper_conversion.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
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

  test('the first successful set counts once, and a failed set does not count', () {
    final FirstWallpaperConversion first = conversion();
    first.onTracked(setWall(BinaryResultValue.failure));
    expect(tracked, isEmpty);

    first.onTracked(setWall(BinaryResultValue.success));
    first.onTracked(setWall(BinaryResultValue.success));
    first.onTracked(const DownloadWallpaperEvent(link: 'l', source: 'detail'));

    final FirstWallpaperUsedEvent event = tracked.cast<FirstWallpaperUsedEvent>().single;
    expect(event.method, 'set');
    expect(event.source, 'detail');
  });

  test('a saved download counts, and the next launch does not count again', () {
    conversion().onTracked(const DownloadWallpaperEvent(link: 'l', sourceContext: 'folder'));
    conversion().onTracked(setWall(BinaryResultValue.success));

    final FirstWallpaperUsedEvent event = tracked.cast<FirstWallpaperUsedEvent>().single;
    expect(event.method, 'download');
    expect(event.source, 'folder');
    expect(settings.get<bool>(FirstWallpaperConversion.doneKey, defaultValue: false), isTrue);
  });

  test('a wallpaper used before settings open still lets a later use count', () {
    bool ready = false;
    final FirstWallpaperConversion first = FirstWallpaperConversion(
      settings: () => ready ? settings : null,
      track: (AnalyticsEvent event) async => tracked.add(event),
    );
    first.onTracked(setWall(BinaryResultValue.success));
    expect(tracked, isEmpty);

    ready = true;
    first.onTracked(setWall(BinaryResultValue.success));
    expect(tracked.single, isA<FirstWallpaperUsedEvent>());
  });
}
