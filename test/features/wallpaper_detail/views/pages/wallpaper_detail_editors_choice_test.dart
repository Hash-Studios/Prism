import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/favourite_test_scope.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../../../support/offline_asset_fixture.dart';
import '../../../../support/profile_user_fixture.dart';

class _MockWallpaperDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState>
    implements WallpaperDetailBloc {}

class _MockPicks extends Mock implements EditorsChoiceRepository {}

PrismWallpaper _wall({DateTime? editorsChoiceAt, bool byStudio = false, bool? review}) => PrismWallpaper(
  core: const WallpaperCore(
    id: 'prism-1',
    source: WallpaperSource.prism,
    fullUrl: 'https://img.test/full.jpg',
    thumbnailUrl: 'https://img.test/thumb.jpg',
    authorName: 'Akshay',
    authorUid: 'creator-uid',
  ),
  firestoreDocumentId: 'doc-1',
  editorsChoiceAt: editorsChoiceAt,
  byStudio: byStudio,
  review: review,
);

void main() {
  setUpFavouriteCounts();
  late _MockWallpaperDetailBloc bloc;
  late OfflineAssetFixture offlineAssets;

  setUpAll(() => registerFallbackValue(const FetchViews()));

  setUp(() async {
    offlineAssets = await OfflineAssetFixture.create(cacheMissByDefault: true);
    offlineAssets.install();
    getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
    app_state.prismUser = profileUser(loggedIn: false);
    bloc = _MockWallpaperDetailBloc();
  });

  tearDown(() async {
    await offlineAssets.dispose();
    await getIt.reset();
  });

  WallpaperDetailLoaded stateOf(PrismWallpaper wall) => WallpaperDetailLoaded(
    recommendations: const RecommendationState.exhausted(),
    entity: FeedItemEntity.prism(id: 'prism-1', wallpaper: wall),
    paletteLoading: false,
    panelCollapsed: false,
  );

  Future<void> pumpScreen(WidgetTester tester, PrismWallpaper wall, {Stream<WallpaperDetailState>? updates}) async {
    final entity = FeedItemEntity.prism(id: 'prism-1', wallpaper: wall);
    whenListen(bloc, updates ?? const Stream<WallpaperDetailState>.empty(), initialState: stateOf(wall));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallpaperDetailBloc>.value(
          value: bloc,
          child: WallpaperDetailScreen(entity: entity),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets("a picked wall shows the Editors' Choice label", (tester) async {
    await pumpScreen(tester, _wall(editorsChoiceAt: DateTime(2026)));

    expect(find.text("Editors' Choice"), findsOneWidget);
  });

  testWidgets("an unpicked wall shows no Editors' Choice label", (tester) async {
    await pumpScreen(tester, _wall());

    expect(find.text("Editors' Choice"), findsNothing);
  });

  for (final notEligible in [false, true]) {
    testWidgets(
      'canonical metadata replaces the first pick after ${notEligible ? 'ineligibility' : 'a failed write'}',
      (tester) async {
        app_state.prismUser.email = adminEmails.first;
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const channel = MethodChannel('PonnamKarthik/fluttertoast');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => true);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final updates = StreamController<WallpaperDetailState>.broadcast();
        addTearDown(updates.close);
        final write = Completer<void>();
        final repository = _MockPicks();
        when(repository.watchPickChanges).thenAnswer((_) => const Stream<void>.empty());
        when(() => repository.setPick(wallDocId: 'doc-1', picked: true)).thenAnswer((_) => write.future);
        getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(repository));

        await pumpScreen(tester, _wall(review: true), updates: updates.stream);
        final pick = find.widgetWithText(PrismButton, "Add to Editors' Choice");
        final unpick = find.widgetWithText(PrismButton, "Remove from Editors' Choice");
        await tester.ensureVisible(pick);
        await tester.tap(pick);
        await tester.pump();
        expect(unpick, findsOneWidget);
        write.completeError(notEligible ? const EditorsChoiceNotEligible() : StateError('offline'));
        await tester.pumpAndSettle();
        expect(pick, findsOneWidget);
        updates.add(stateOf(_wall(review: true, editorsChoiceAt: DateTime(2026))));
        await tester.pumpAndSettle();
        expect(unpick, findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }

  for (final notEligible in [false, true]) {
    testWidgets('a queued unpick after ${notEligible ? 'an ineligible' : 'an uncertain'} first pick '
        '${notEligible ? 'leaves canonical metadata in charge' : 'is still sent'}', (tester) async {
      app_state.prismUser.email = adminEmails.first;
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('PonnamKarthik/fluttertoast');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final updates = StreamController<WallpaperDetailState>.broadcast();
      addTearDown(updates.close);
      final write = Completer<void>();
      final repository = _MockPicks();
      when(repository.watchPickChanges).thenAnswer((_) => const Stream<void>.empty());
      when(() => repository.setPick(wallDocId: 'doc-1', picked: true)).thenAnswer((_) => write.future);
      when(() => repository.setPick(wallDocId: 'doc-1', picked: false)).thenAnswer((_) async {});
      getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(repository));

      await pumpScreen(tester, _wall(review: true), updates: updates.stream);
      final pick = find.widgetWithText(PrismButton, "Add to Editors' Choice");
      final unpick = find.widgetWithText(PrismButton, "Remove from Editors' Choice");
      await tester.ensureVisible(pick);
      await tester.tap(pick);
      await tester.pump();
      await tester.tap(unpick);
      await tester.pump();
      expect(pick, findsOneWidget);
      // A timeout can arrive after the server already saved the pick.
      write.completeError(notEligible ? const EditorsChoiceNotEligible() : StateError('deadline-exceeded'));
      await tester.pumpAndSettle();
      expect(pick, findsOneWidget);
      if (!notEligible) {
        verify(() => repository.setPick(wallDocId: 'doc-1', picked: false)).called(1);
      } else {
        verifyNever(() => repository.setPick(wallDocId: 'doc-1', picked: false));
        updates.add(stateOf(_wall(review: true, editorsChoiceAt: DateTime(2026))));
        await tester.pumpAndSettle();
        expect(unpick, findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('a Studio wall names Hash Studios in the summary, and the credit says Prism exclusive', (tester) async {
    await pumpScreen(tester, _wall(byStudio: true));

    expect(find.text('Hash Studios'), findsOneWidget);
    expect(find.text('Prism exclusive', skipOffstage: false), findsOneWidget);
    expect(find.text('Akshay'), findsNothing);
  });
}
