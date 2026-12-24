import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_tile.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/views/pages/editors_choice_screen.dart';
import 'package:Prism/features/editors_choice/views/widgets/editors_choice_row.dart';
import 'package:Prism/features/moods/biz/gallery_walls_cubit.dart';
import 'package:Prism/features/moods/biz/mood_walls_cubit.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/views/pages/gallery_screen.dart';
import 'package:Prism/features/moods/views/pages/mood_screen.dart';
import 'package:Prism/features/moods/views/widgets/mood_row.dart';
import 'package:Prism/features/moods/views/widgets/wall_ids_grid.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/favourite_test_scope.dart';
import '../../editors_choice/fake_editors_choice_repository.dart';
import 'mood_test_support.dart';

const MoodList _dreamy = MoodList(mood: WallMood.dreamy, wallIds: <String>['wall-0', 'wall-1']);

void main() {
  setUpFavouriteCounts();

  late FakeAppAnalytics analytics;

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  testWidgets('MoodScreen passes moodScreen surface and mood sourceContext to WallIdsGrid', (tester) async {
    final repository = FakeMoodRepository(moods: const <MoodList>[_dreamy], walls: mockMoodWalls(2));
    getIt.registerFactory<MoodWallsCubit>(() => MoodWallsCubit(repository));

    await tester.pumpWidget(moodTestApp(const MoodScreen(moodId: 'dreamy', source: 'chip')));
    await tester.pump();
    await tester.pump();

    final WallIdsGrid grid = tester.widget<WallIdsGrid>(find.byType(WallIdsGrid));
    expect(grid.surface, AnalyticsSurfaceValue.moodScreen);
    expect(grid.sourceContext, 'mood_screen_dreamy');

    final WallpaperTile tile = tester.widgetList<WallpaperTile>(find.byType(WallpaperTile)).first;
    expect(tile.surface, AnalyticsSurfaceValue.moodScreen);
    expect(tile.sourceContext, 'mood_screen_dreamy');

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.surface, AnalyticsSurfaceValue.moodScreen);
    expect(loaded.result, EventResultValue.success);
    expect(loaded.itemCount, 2);
  });

  testWidgets('GalleryScreen passes galleryScreen surface and gallery sourceContext to WallIdsGrid', (tester) async {
    final repository = FakeMoodRepository(walls: mockMoodWalls(2));
    getIt.registerFactory<GalleryWallsCubit>(() => GalleryWallsCubit(repository));

    await tester.pumpWidget(moodTestApp(const GalleryScreen(ids: 'wall-0,wall-1', source: 'push')));
    await tester.pump();
    await tester.pump();

    final WallIdsGrid grid = tester.widget<WallIdsGrid>(find.byType(WallIdsGrid));
    expect(grid.surface, AnalyticsSurfaceValue.galleryScreen);
    expect(grid.sourceContext, 'gallery_screen');

    final WallpaperTile tile = tester.widgetList<WallpaperTile>(find.byType(WallpaperTile)).first;
    expect(tile.surface, AnalyticsSurfaceValue.galleryScreen);
    expect(tile.sourceContext, 'gallery_screen');

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.surface, AnalyticsSurfaceValue.galleryScreen);
    expect(loaded.result, EventResultValue.success);
    expect(loaded.itemCount, 2);
  });

  testWidgets('EditorsChoiceScreen passes editorsChoiceScreen surface to WallIdsGrid', (tester) async {
    getIt.registerFactory<EditorsChoiceCubit>(
      () => EditorsChoiceCubit(FakeEditorsChoiceRepository(walls: pickWalls(2))),
    );

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: EditorsChoiceScreen(source: 'row'),
      ),
    );
    await tester.pump();
    await tester.pump();

    final WallIdsGrid grid = tester.widget<WallIdsGrid>(find.byType(WallIdsGrid));
    expect(grid.surface, AnalyticsSurfaceValue.editorsChoiceScreen);
    expect(grid.sourceContext, 'editors_choice_screen');

    final WallpaperTile tile = tester.widgetList<WallpaperTile>(find.byType(WallpaperTile)).first;
    expect(tile.surface, AnalyticsSurfaceValue.editorsChoiceScreen);
    expect(tile.sourceContext, 'editors_choice_screen');

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.surface, AnalyticsSurfaceValue.editorsChoiceScreen);
    expect(loaded.result, EventResultValue.success);
    expect(loaded.itemCount, 2);
  });

  testWidgets('Home MoodRow, EditorsChoiceRow, and MoodsCubit attribute loads to homeWallpaperGrid', (tester) async {
    final repository = FakeMoodRepository(moods: const <MoodList>[_dreamy], walls: mockMoodWalls(4));
    getIt.registerFactory<MoodWallsCubit>(() => MoodWallsCubit(repository));
    final EditorsChoiceCubit picksCubit = EditorsChoiceCubit(FakeEditorsChoiceRepository(walls: pickWalls(4)));
    addTearDown(picksCubit.close);
    final MoodsCubit moodsCubit = MoodsCubit(repository);
    addTearDown(moodsCubit.close);

    await moodsCubit.load();
    await tester.pumpWidget(
      moodTestApp(
        Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                const MoodRow(list: _dreamy, slot: 0),
                EditorsChoiceRow(cubit: picksCubit),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final List<SurfaceContentLoadedEvent> loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().toList();
    expect(loaded, hasLength(3));
    expect(loaded.every((event) => event.surface == AnalyticsSurfaceValue.homeWallpaperGrid), isTrue);
    expect(
      loaded.map((event) => event.sourceContext),
      unorderedEquals(<String>['home_moods_list_load', 'home_mood_row_dreamy', 'home_editors_choice_row_load']),
    );
  });
}
