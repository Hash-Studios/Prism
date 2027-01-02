@Tags(<String>['qa_render'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/gesture_hint.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../support/fake_app_analytics.dart';
import '../support/favourite_test_scope.dart';
import '../support/in_memory_local_store.dart';
import 'home_render_support.dart';

/// The core journey as pictures: open a wall, scroll to similar walls, see it on a lock screen and a home screen.
/// Photos and names come from `QA_PHOTOS` (`w01.jpg`.. and an optional `walls.json` from the public API).
/// Run: QA_PHOTOS=... QA_OUT=... fvm exec sh tool/dartgo.sh test --dart-define=QA_RENDER=1 test/qa_render/core_journey_render.dart
class _MockFavouriteBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState> implements FavouriteWallsBloc {}

class _MockDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState> implements WallpaperDetailBloc {}

final List<Map<String, Object?>> _meta = () {
  final File file = File('${Platform.environment['QA_PHOTOS'] ?? '/tmp/prism-qa/home-photos'}/walls.json');
  if (!file.existsSync()) return const <Map<String, Object?>>[];
  return (json.decode(file.readAsStringSync()) as List<Object?>).cast<Map<String, Object?>>();
}();

PrismWallpaper _wall(int n) {
  final String photo = photoUrl(portraitPhotos[n % portraitPhotos.length]);
  final Map<String, Object?> meta = n < _meta.length ? _meta[n] : const <String, Object?>{};
  final Map<String, Object?> creator = (meta['creator'] as Map<String, Object?>?) ?? const <String, Object?>{};
  return PrismWallpaper(
    core: WallpaperCore(
      id: 'qa$n',
      source: WallpaperSource.prism,
      fullUrl: photo,
      thumbnailUrl: '$photo?thumb',
      authorName: creator['name'] as String? ?? 'Creator $n',
      authorEmail: 'creator$n@example.com',
      category: meta['category'] as String? ?? 'Nature',
      width: meta['width'] as int? ?? 1440,
      height: meta['height'] as int? ?? 3200,
      resolution: '${meta['width'] ?? 1440}x${meta['height'] ?? 3200}',
      sizeBytes: 2400000,
      createdAt: DateTime(2026, 10, 12),
    ),
    title: meta['title'] as String? ?? 'Wall $n',
    tags: (meta['tags'] as List<Object?>?)?.cast<String>() ?? const <String>['mountain'],
  );
}

class _Journey {
  _Journey(this.tester) : shot = HomeShot(tester);

  final WidgetTester tester;
  final HomeShot shot;
  final MockStackRouter router = MockStackRouter();

  void setUp() {
    shot.configureView();
    QaPhotoCache.install();
    PrismFullImageCache.testOverride = PrismImageCache.testOverride;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'me'
      ..loggedIn = true;
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()))
      ..registerSingleton<TasteSignalStore>(TasteSignalStore(settings));
    when(() => router.push(any())).thenAnswer((_) async => null);
    ProgressiveWallpaperImage.offlineCopyOverride = (_) async => null;
    GestureHint.values.forEach(GestureHints.markSeen);
  }

  Future<void> mount(Widget home) async {
    final _MockFavouriteBloc favourites = _MockFavouriteBloc();
    whenListen(
      favourites,
      const Stream<FavouriteWallsState>.empty(),
      initialState: FavouriteWallsState.initial().copyWith(status: LoadStatus.success, userId: 'me'),
    );
    await tester.pumpWidget(
      shot.frame(
        brightness: Brightness.dark,
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          debugShowCheckedModeBanner: false,
          theme: kDarkTheme,
          themeAnimationDuration: Duration.zero,
          home: BlocProvider<FavouriteWallsBloc>.value(
            value: favourites,
            child: StackRouterScope(controller: router, stateHash: 0, child: home),
          ),
        ),
      ),
    );
    await shot.settle(frames: 10);
    await shot.settle(frames: 16, frameMs: 50);
  }

  Future<void> detail(int n) {
    final FeedItemEntity entity = PrismFeedItem(id: 'qa$n', wallpaper: _wall(n));
    final _MockDetailBloc bloc = _MockDetailBloc();
    whenListen(
      bloc,
      const Stream<WallpaperDetailState>.empty(),
      initialState: WallpaperDetailLoaded(
        entity: entity,
        paletteLoading: false,
        views: '1.2k',
        colors: const <Color>[Color(0xFF2B3A55), Color(0xFFE0A458), Color(0xFF8FA6C1), Color(0xFF1C1F26)],
        recommendations: RecommendationState(
          status: RecommendationStatus.exhausted,
          items: <FeedItemEntity>[
            for (int i = 1; i < 13; i++) PrismFeedItem(id: 'qa${n + i}', wallpaper: _wall((n + i) % 24)),
          ],
        ),
      ),
    );
    getIt.registerFactory<WallpaperDetailBloc>(() => bloc);
    return mount(
      Builder(builder: (BuildContext context) => WallpaperDetailScreen(entity: entity).wrappedRoute(context)),
    );
  }

  Future<void> preview(int n) {
    final PrismWallpaper wall = _wall(n);
    return mount(
      ClockOverlay(
        link: wall.fullUrl,
        file: false,
        wallpaperId: wall.id,
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: wall.thumbnailUrl,
        saveAction: (String label, _, _) => FilledButton(onPressed: () {}, child: Text(label)),
      ),
    );
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox.shrink());
    // Toasts, hints and the default cache manager leave timers, and a test may not end with one pending.
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    QaPhotoCache.uninstall();
    PrismFullImageCache.testOverride = null;
    ProgressiveWallpaperImage.offlineCopyOverride = null;
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  }
}

/// The lock screen mock asks iOS for its own font. A Mac has the same file, and elsewhere the clock shows as boxes.
Future<void> _loadSystemClockFont() async {
  final File font = File('/System/Library/Fonts/SFNS.ttf');
  if (!font.existsSync()) return;
  final ByteData bytes = ByteData.sublistView(font.readAsBytesSync());
  for (final String family in <String>['CupertinoSystemDisplay', 'CupertinoSystemText']) {
    await (FontLoader(family)..addFont(Future<ByteData>.value(bytes))).load();
  }
}

void main() {
  setUpFavouriteCounts();
  final List<String> results = <String>[];

  setUpAll(() async {
    registerFallbackValue(ProfileRoute());
    if (homeRender) {
      await loadAppFonts();
      await _loadSystemClockFont();
    }
  });

  tearDownAll(() {
    // ignore: avoid_print
    if (homeRender) print('\nQA_RENDER results\n${results.join('\n')}');
  });

  void scene(
    String name,
    Future<void> Function(_Journey journey) body, {
    TargetPlatform platform = TargetPlatform.iOS,
  }) {
    testWidgets(name, skip: !homeRender, (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final _Journey journey = _Journey(tester);
      try {
        journey.setUp();
        await body(journey);
        await journey.shot.save(name);
        final Object? exception = tester.takeException();
        results.add(exception == null ? 'OK    $name' : 'WARN  $name: $exception');
      } finally {
        await journey.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  // Walls 1, 7 and 13: a rule, not a pick. One flattering picture can decide how a screen is judged.
  for (final int n in <int>[0, 6, 12]) {
    scene('10-detail-${n + 1}', (_Journey j) => j.detail(n));
  }
  for (final int n in <int>[0, 6, 12]) {
    scene('13-full-screen-${n + 1}', (_Journey j) async {
      await j.detail(n);
      await j.tester.tapAt(const Offset(195, 300));
      await j.shot.settle(frames: 12, frameMs: 50);
    });
  }
  // Android has one button more in the action row (Download), and no iOS lock screen widgets.
  for (final int n in <int>[0, 6, 12]) {
    scene('14-android-detail-${n + 1}', (_Journey j) => j.detail(n), platform: TargetPlatform.android);
  }
  scene('15-android-full-screen', (_Journey j) async {
    await j.detail(0);
    await j.tester.tapAt(const Offset(195, 300));
    await j.shot.settle(frames: 12, frameMs: 50);
  }, platform: TargetPlatform.android);
  scene('11-detail-similar', (_Journey j) async {
    await j.detail(0);
    await j.shot.scrollBy(-420);
    await j.shot.settle(frames: 16, frameMs: 50);
  });
  scene('12-lock-preview', (_Journey j) => j.preview(0));
}
