import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/usecases/public_profile_usecases.dart';
import 'package:Prism/features/public_profile/views/widgets/user_profile_grid.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';

class _MockPublicProfileBloc extends MockBloc<PublicProfileEvent, PublicProfileState> implements PublicProfileBloc {}

class _MockWalls extends Mock implements FetchPublicProfileWallsUseCase {}

class _MockFollow extends Mock implements FollowUserUseCase {}

class _MockUnfollow extends Mock implements UnfollowUserUseCase {}

class _MockRelationPage extends Mock implements FetchRelationPageUseCase {}

class _MockRelationIds extends Mock implements FetchRelationIdsUseCase {}

class _MockSearch extends Mock implements SearchUsersByUsernameUseCase {}

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

class _MockStackRouter extends Mock implements StackRouter {}

void main() {
  setUpFavouriteCounts();
  setUpAll(() {
    registerFallbackValue(const PublicProfileEvent.refreshRequested());
    registerFallbackValue(const FavouriteWallsEvent.refreshRequested());
    registerFallbackValue(WallpaperDetailRoute());
    registerFallbackValue(const FetchPublicProfileWallsParams(userId: '', refresh: false));
  });
  setUp(() => getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore())));
  tearDown(() async {
    if (getIt.isRegistered<SettingsLocalDataSource>()) await getIt.unregister<SettingsLocalDataSource>();
  });
  late _MockPublicProfileBloc bloc;

  setUp(() {
    bloc = _MockPublicProfileBloc();
    when(() => bloc.isClosed).thenReturn(false);
  });

  Future<void> pumpGrid(WidgetTester tester, PublicProfileState state, {bool ownProfile = false}) async {
    when(() => bloc.state).thenReturn(state);
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: BlocProvider<PublicProfileBloc>.value(
            value: bloc,
            child: CustomScrollView(slivers: <Widget>[UserProfileGrid(ownProfile: ownProfile)]),
          ),
        ),
      ),
    );
    // Glint loops, so pump a bounded time instead of settling.
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('shows a skeleton before the first load finishes', (tester) async {
    await pumpGrid(tester, PublicProfileState.initial());

    expect(find.byType(LoadingCards), findsOneWidget);
    expect(find.text('No wallpapers yet'), findsNothing);
  });

  testWidgets('says there are no wallpapers yet after a successful empty load', (tester) async {
    await pumpGrid(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success));

    expect(find.text('No wallpapers yet'), findsOneWidget);
    expect(find.text('Upload your first wallpaper to start your gallery.'), findsNothing);
    expect(find.text('Upload wallpaper'), findsNothing);
    expect(find.byType(LoadingCards), findsNothing);
    expect(find.byType(SliverGrid), findsNothing);
  });

  testWidgets('own empty gallery with no favourites shows only the compact upload prompt', (tester) async {
    await pumpGrid(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), ownProfile: true);

    expect(find.text('No wallpapers yet'), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Upload wallpaper'), findsOneWidget);
    expect(find.text('Upload your first wallpaper to start your gallery.'), findsNothing);
    expect(find.byType(GlintState), findsNothing, reason: 'the tall mascot state is gone on the own profile');
    expect(find.text('Favourites'), findsNothing);
    expect(find.byType(SliverGrid), findsNothing);
  });

  group('own empty gallery shows favourites', () {
    late _MockFavouriteWallsBloc favourites;
    late _MockStackRouter router;

    PrismFavouriteWall favourite(String id) => PrismFavouriteWall(
      id: id,
      wallpaper: PrismWallpaper(
        core: WallpaperCore(
          id: id,
          source: WallpaperSource.prism,
          fullUrl: 'https://example.com/$id.jpg',
          thumbnailUrl: 'https://example.com/$id-thumb.jpg',
        ),
      ),
    );

    setUp(() {
      favourites = _MockFavouriteWallsBloc();
      router = _MockStackRouter();
      when(() => router.push(any())).thenAnswer((_) async => null);
    });

    Future<void> pumpOwn(
      WidgetTester tester,
      PublicProfileState state,
      List<FavouriteWallEntity> items, {
      String? userId,
      LoadStatus status = LoadStatus.success,
      Stream<FavouriteWallsState> stream = const Stream<FavouriteWallsState>.empty(),
      bool ownProfile = true,
    }) async {
      when(() => bloc.state).thenReturn(state);
      whenListen(
        favourites,
        stream,
        initialState: FavouriteWallsState.initial().copyWith(
          status: status,
          userId: userId ?? app_state.prismUser.id,
          items: items,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StackRouterScope(
            controller: router,
            stateHash: 0,
            child: Scaffold(
              body: MultiBlocProvider(
                providers: [
                  BlocProvider<FavouriteWallsBloc>.value(value: favourites),
                  BlocProvider<PublicProfileBloc>.value(value: bloc),
                ],
                child: CustomScrollView(slivers: <Widget>[UserProfileGrid(ownProfile: ownProfile)]),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('no uploads and favourites: the compact prompt, then a Favourites grid that opens walls', (
      tester,
    ) async {
      await pumpOwn(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), <FavouriteWallEntity>[
        favourite('fav-1'),
        favourite('fav-2'),
      ]);

      expect(find.widgetWithText(PrismButton, 'Upload wallpaper'), findsOneWidget);
      expect(find.text('Favourites'), findsOneWidget);
      expect(find.byType(PrismWallTile), findsNWidgets(2));
      expect(
        tester.getRect(find.text('No wallpapers yet')).bottom,
        lessThan(tester.getRect(find.byType(PrismWallTile).first).top),
        reason: 'the prompt stays above the favourites',
      );
      expect(find.text('See all'), findsNothing, reason: 'every favourite fits in the preview');

      await tester.tap(find.byType(PrismWallTile).at(1));
      await tester.pump();

      final WallpaperDetailRoute route =
          verify(() => router.push(captureAny())).captured.single as WallpaperDetailRoute;
      expect(route.args!.entity!.id, 'fav-2');
    });

    testWidgets('more favourites than the preview holds: 12 tiles and See all', (tester) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpOwn(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), <FavouriteWallEntity>[
        for (int i = 0; i < 15; i++) favourite('fav-$i'),
      ]);

      expect(find.byType(PrismWallTile), findsNWidgets(12));
      expect(find.text('See all'), findsOneWidget);
    });

    testWidgets('See all includes favourites beyond the last complete row', (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpOwn(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), <FavouriteWallEntity>[
        for (int i = 0; i < 3; i++) favourite('fav-$i'),
      ]);

      expect(find.byType(PrismWallTile), findsNWidgets(2));
      expect(find.text('See all'), findsOneWidget);
    });

    testWidgets('does not show favourites cached for another account', (tester) async {
      await pumpOwn(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), <FavouriteWallEntity>[
        favourite('private'),
      ], userId: 'another-account');
      expect(find.byType(PrismWallTile), findsNothing);
      verify(() => favourites.add(FavouriteWallsEvent.started(userId: app_state.prismUser.id))).called(1);
    });

    testWidgets('failed favourites load offers retry without hiding the upload prompt', (tester) async {
      await pumpOwn(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success),
        const <FavouriteWallEntity>[],
        status: LoadStatus.failure,
      );
      expect(find.widgetWithText(PrismButton, 'Upload wallpaper'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      verify(() => favourites.add(FavouriteWallsEvent.started(userId: app_state.prismUser.id))).called(1);
    });

    testWidgets('status-only loading and failure changes rebuild the preview', (tester) async {
      final states = StreamController<FavouriteWallsState>();
      addTearDown(states.close);
      await pumpOwn(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success),
        const <FavouriteWallEntity>[],
        stream: states.stream,
      );
      states.add(favourites.state.copyWith(status: LoadStatus.loading));
      await tester.pump();
      await tester.pump();
      expect(find.byType(LoadingCards), findsOneWidget);
      states.add(favourites.state.copyWith(status: LoadStatus.failure));
      await tester.pump();
      await tester.pump();
      expect(find.byType(LoadingCards), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('another user profile never shows viewer favourites', (tester) async {
      await pumpOwn(tester, PublicProfileState.initial().copyWith(status: LoadStatus.success), <FavouriteWallEntity>[
        favourite('private'),
      ], ownProfile: false);
      expect(find.byType(PrismWallTile), findsNothing);
      expect(find.text('Favourites'), findsNothing);
      verifyNever(() => favourites.add(any()));
    });

    testWidgets('upload prompt uses the shared body typography', (tester) async {
      await pumpOwn(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success),
        const <FavouriteWallEntity>[],
      );
      final prompt = find.text('No wallpapers yet');
      expect(tester.widget<Text>(prompt).style, PrismTextStyles.body(tester.element(prompt)));
    });

    testWidgets('uploads present: the gallery shows and favourites do not', (tester) async {
      await pumpOwn(
        tester,
        PublicProfileState.initial().copyWith(
          status: LoadStatus.success,
          walls: <PublicProfileWallEntity>[
            const PublicProfileWallEntity(id: 'upload-1', by: 'Me', wallpaperUrl: 'https://example.com/u1.jpg'),
          ],
        ),
        <FavouriteWallEntity>[favourite('fav-1')],
      );

      expect(find.byType(PrismWallTile), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('upload-1')), findsOneWidget);
      expect(find.text('Favourites'), findsNothing);
      expect(find.text('No wallpapers yet'), findsNothing);
      expect(find.widgetWithText(PrismButton, 'Upload wallpaper'), findsNothing);
    });
  });

  testWidgets('shows an error with a retry that refreshes when the first load failed', (tester) async {
    await pumpGrid(tester, PublicProfileState.initial().copyWith(status: LoadStatus.failure));

    expect(find.text('Could not load wallpapers'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    verify(() => bloc.add(const PublicProfileEvent.refreshRequested())).called(1);
  });

  testWidgets('first loading state stays out of the empty state until a failed load can be retried', (tester) async {
    final states = StreamController<PublicProfileState>();
    addTearDown(states.close);
    final PublicProfileState loading = PublicProfileState.initial().copyWith(status: LoadStatus.loading);
    whenListen(bloc, states.stream, initialState: loading);
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: BlocProvider<PublicProfileBloc>.value(
            value: bloc,
            child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
          ),
        ),
      ),
    );

    expect(find.byType(LoadingCards), findsOneWidget);
    expect(find.text('No wallpapers yet'), findsNothing);

    states.add(PublicProfileState.initial().copyWith(status: LoadStatus.failure));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Could not load wallpapers'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    verify(() => bloc.add(const PublicProfileEvent.refreshRequested())).called(1);
  });

  testWidgets('a cached gallery keeps its retry when refresh fails', (tester) async {
    await pumpGrid(
      tester,
      PublicProfileState.initial().copyWith(
        status: LoadStatus.failure,
        walls: <PublicProfileWallEntity>[
          const PublicProfileWallEntity(id: 'cached', by: 'Ana', wallpaperUrl: 'https://example.com/cached.jpg'),
        ],
      ),
    );

    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.text('Could not load wallpapers'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    verify(() => bloc.add(const PublicProfileEvent.refreshRequested())).called(1);
  });

  for (final thumbnail in <String, String>{
    'https://th.wallhaven.cc/small/21/profile.jpg': 'https://th.wallhaven.cc/orig/21/profile.jpg',
    'https://images.pexels.com/photos/1/tiny.jpg?fit=crop&w=200&h=280':
        'https://images.pexels.com/photos/1/tiny.jpg?fit=max&w=200&fm=webp',
  }.entries) {
    testWidgets('normalizes the profile thumbnail ${thumbnail.key}', (tester) async {
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(
          status: LoadStatus.success,
          walls: <PublicProfileWallEntity>[
            PublicProfileWallEntity(
              id: 'wall-1',
              wallpaperThumb: thumbnail.key,
              wallpaperUrl: 'https://example.com/wall.jpg',
            ),
          ],
        ),
      );

      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, thumbnail.value);
    });
  }

  testWidgets('keeps every loaded wall and places See more in its own grid cell', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final walls = <PublicProfileWallEntity>[
        for (var index = 1; index <= 3; index++)
          PublicProfileWallEntity(id: 'wall-$index', by: 'Author $index', wallpaperUrl: 'https://example.com/$index'),
      ];
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success, walls: walls, hasMoreWalls: true),
      );

      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      expect((grid.delegate as SliverChildBuilderDelegate).childCount, walls.length + 1);
      for (var index = 1; index <= walls.length; index++) {
        expect(find.bySemanticsLabel('Wallpaper by Author $index'), findsOneWidget);
      }
      expect(find.text('See more'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('shows the final wall without See more when there is no next page', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final walls = <PublicProfileWallEntity>[
        for (var index = 1; index <= 3; index++)
          PublicProfileWallEntity(id: 'wall-$index', by: 'Author $index', wallpaperUrl: 'https://example.com/$index'),
      ];
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success, walls: walls, hasMoreWalls: false),
      );

      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      expect((grid.delegate as SliverChildBuilderDelegate).childCount, walls.length);
      expect(find.text('See more'), findsNothing);
      expect(find.bySemanticsLabel('Wallpaper by Author 3'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  group('AI walls hidden', () {
    final walls = <PublicProfileWallEntity>[
      const PublicProfileWallEntity(id: 'ai-1', isAiGenerated: true, wallpaperUrl: 'https://example.com/ai.jpg'),
      const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: 'https://example.com/human.jpg'),
    ];

    Future<void> hideAi() => AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);

    int tileCount(WidgetTester tester) =>
        (tester.widget<SliverGrid>(find.byType(SliverGrid)).delegate as SliverChildBuilderDelegate).childCount!;

    testWidgets("drops AI walls from another user's profile", (tester) async {
      await hideAi();
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success, walls: walls, hasMoreWalls: false),
      );

      expect(tileCount(tester), 1);
    });

    testWidgets("keeps AI walls on the signed-in user's own profile", (tester) async {
      await hideAi();
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(status: LoadStatus.success, walls: walls, hasMoreWalls: false),
        ownProfile: true,
      );

      expect(tileCount(tester), 2);
    });

    testWidgets('shows the empty state with a switch back on when only AI walls are left', (tester) async {
      await hideAi();
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(
          status: LoadStatus.success,
          walls: walls.take(1).toList(),
          hasMoreWalls: false,
        ),
      );

      expect(find.text('No human-made walls here yet'), findsOneWidget);
      await tester.tap(find.text('Show AI walls'));
      await tester.pump();
      expect(AiContentFilter.showsAi(getIt<SettingsLocalDataSource>()), isTrue);
      verify(() => bloc.add(const PublicProfileEvent.refreshRequested())).called(1);
    });

    testWidgets('does not refresh a profile after the AI setting write completes post-disposal', (tester) async {
      final InMemoryLocalStore store = InMemoryLocalStore();
      final SettingsLocalDataSource initialSettings = SettingsLocalDataSource(store);
      await AiContentFilter.setShowsAi(initialSettings, false);
      await getIt.unregister<SettingsLocalDataSource>();
      final _DelayedSettingsLocalDataSource settings = _DelayedSettingsLocalDataSource(store);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(
          status: LoadStatus.success,
          walls: walls.take(1).toList(),
          hasMoreWalls: false,
        ),
      );

      await tester.tap(find.text('Show AI walls'));
      await tester.pumpWidget(const SizedBox.shrink());
      settings.release.complete();
      await tester.pump();

      verifyNever(() => bloc.add(const PublicProfileEvent.refreshRequested()));
    });

    testWidgets('shows retry after the next hidden page fails instead of claiming the profile is exhausted', (
      tester,
    ) async {
      await hideAi();
      await pumpGrid(
        tester,
        PublicProfileState.initial().copyWith(
          status: LoadStatus.failure,
          walls: walls.take(1).toList(),
          hasMoreWalls: true,
        ),
      );

      expect(find.text('Could not load wallpapers'), findsOneWidget);
      expect(find.text('No human-made walls here yet'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('See more keeps fetching while the new pages hold only AI walls', (tester) async {
      await hideAi();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      var state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('See more'));
      expect(fetchMoreCalls, 1);
      personalizedFeedSettingsRevision.value += 1;
      await tester.pump();
      expect(fetchMoreCalls, 1, reason: 'an unrelated rebuild cannot spend another page before completion');

      state = state.copyWith(isFetchingMoreWalls: true);
      states.add(state);
      await tester.pump();
      state = state.copyWith(
        isFetchingMoreWalls: false,
        walls: <PublicProfileWallEntity>[
          ...state.walls,
          const PublicProfileWallEntity(id: 'ai-2', isAiGenerated: true, wallpaperUrl: ''),
        ],
      );
      states.add(state);
      await tester.pump();
      await tester.pump();
      expect(fetchMoreCalls, 2, reason: 'a page of only AI walls asks for the next one');

      state = state.copyWith(
        walls: <PublicProfileWallEntity>[
          ...state.walls,
          const PublicProfileWallEntity(id: 'human-3', wallpaperUrl: ''),
        ],
      );
      states.add(state);
      await tester.pump();
      await tester.pump();
      expect(fetchMoreCalls, 2, reason: 'a page with a visible wall stops the chain');
      expect(tileCount(tester), 3, reason: 'two human walls plus See more');
    });

    testWidgets('hiding AI while a shown-AI request is in flight does not start a scan', (tester) async {
      await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), true);
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      final PublicProfileState state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('See more'));
      expect(fetchMoreCalls, 1);

      states.add(state.copyWith(isFetchingMoreWalls: true));
      await tester.pump();
      await hideAi();
      personalizedFeedSettingsRevision.value += 1;
      await tester.pump();
      states.add(state);
      await tester.pump();
      await tester.pump();

      expect(fetchMoreCalls, 1, reason: 'hiding AI after the tap cannot turn the request into a bounded scan');
    });

    testWidgets('a See more retry continues after retained failure while its page is fetching', (tester) async {
      await hideAi();
      final _MockWalls walls = _MockWalls();
      final PublicProfileBloc realBloc = PublicProfileBloc(
        walls,
        _MockFollow(),
        _MockUnfollow(),
        _MockRelationPage(),
        _MockRelationIds(),
        _MockSearch(),
      );
      addTearDown(realBloc.close);
      var calls = 0;
      when(() => walls(any())).thenAnswer((_) async {
        calls++;
        return switch (calls) {
          1 => Result.success<({List<PublicProfileWallEntity> items, bool hasMore})>((
            items: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
            hasMore: true,
          )),
          2 => Result.error<({List<PublicProfileWallEntity> items, bool hasMore})>(const ServerFailure('offline')),
          3 => Result.success<({List<PublicProfileWallEntity> items, bool hasMore})>((
            items: <PublicProfileWallEntity>[
              const PublicProfileWallEntity(id: 'ai-2', isAiGenerated: true, wallpaperUrl: ''),
            ],
            hasMore: true,
          )),
          _ => Result.success<({List<PublicProfileWallEntity> items, bool hasMore})>((
            items: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-3', wallpaperUrl: '')],
            hasMore: true,
          )),
        };
      });
      realBloc.add(const PublicProfileEvent.started(identifier: 'profile'));
      await tester.pump();
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: realBloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, 1);

      await tester.tap(find.text('See more'));
      await tester.pump();
      await tester.pump();
      expect(realBloc.state.status, LoadStatus.failure);
      expect(realBloc.state.isFetchingMoreWalls, isFalse);
      expect(find.text('Try again'), findsOneWidget);

      // The retry state above the grid pushes the See more cell below the fold.
      await tester.ensureVisible(find.text('See more'));
      await tester.pump();
      await tester.tap(find.text('See more'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(calls, 4, reason: 'the retry page contains only AI walls, so the hidden-AI chain fetches one more page');
    });

    testWidgets('an own profile never chains See more across an empty page', (tester) async {
      await hideAi();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      final PublicProfileState state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid(ownProfile: true)]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('See more'));
      states.add(state.copyWith(isFetchingMoreWalls: true));
      await tester.pump();
      states.add(state);
      await tester.pump();

      expect(fetchMoreCalls, 1, reason: 'the own-profile exception must not trigger empty-page chaining');
    });

    testWidgets('a continuation never pages a replacement profile', (tester) async {
      await hideAi();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      var state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile-a',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      final List<String> requestedProfiles = <String>[];
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          requestedProfiles.add(bloc.state.profileId);
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('See more'));
      states.add(state.copyWith(isFetchingMoreWalls: true));
      await tester.pump();
      tester.binding.addPostFrameCallback((_) {
        state = state.copyWith(profileId: 'profile-b');
        states.add(state);
      });
      state = state.copyWith(
        walls: <PublicProfileWallEntity>[
          ...state.walls,
          const PublicProfileWallEntity(id: 'ai-2', isAiGenerated: true, wallpaperUrl: ''),
        ],
      );
      states.add(state);
      await tester.pump();
      await tester.pump();

      expect(requestedProfiles, <String>['profile-a', 'profile-a']);
    });

    testWidgets('refresh cancels an in-flight See more chain', (tester) async {
      await hideAi();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      var state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('See more'));
      state = state.copyWith(isFetchingMoreWalls: true);
      states.add(state);
      await tester.pump();

      state = state.copyWith(status: LoadStatus.loading, isFetchingMoreWalls: false);
      states.add(state);
      state = state.copyWith(status: LoadStatus.success);
      states.add(state);
      await tester.pump();
      await tester.pump();

      expect(fetchMoreCalls, 1, reason: 'a refresh starts a fresh sequence instead of continuing the old request');
    });

    testWidgets('showing AI cancels a See more continuation', (tester) async {
      await hideAi();
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      var state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[const PublicProfileWallEntity(id: 'human-1', wallpaperUrl: '')],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('See more'));
      state = state.copyWith(isFetchingMoreWalls: true);
      states.add(state);
      await tester.pump();

      await setShowAiWallpapers(settings, true);
      state = state.copyWith(isFetchingMoreWalls: false);
      states.add(state);
      await tester.pump();
      await tester.pump();

      expect(fetchMoreCalls, 1, reason: 'the newly visible AI walls make the follow-up page unnecessary');
    });

    testWidgets('bounds hidden-page scans at five, exposes a fetching retry, and resets the cap on refresh', (
      tester,
    ) async {
      await hideAi();
      final states = StreamController<PublicProfileState>.broadcast(sync: true);
      addTearDown(states.close);
      var state = PublicProfileState.initial().copyWith(
        status: LoadStatus.success,
        profileId: 'profile',
        walls: <PublicProfileWallEntity>[
          const PublicProfileWallEntity(id: 'ai-0', isAiGenerated: true, wallpaperUrl: ''),
        ],
        hasMoreWalls: true,
      );
      var fetchMoreCalls = 0;
      whenListen(bloc, states.stream, initialState: state);
      when(() => bloc.isClosed).thenReturn(false);
      when(() => bloc.close()).thenAnswer((_) async {});
      when(() => bloc.add(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == const PublicProfileEvent.fetchMoreWallsRequested()) {
          fetchMoreCalls++;
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<PublicProfileBloc>.value(
              value: bloc,
              child: const CustomScrollView(slivers: <Widget>[UserProfileGrid()]),
            ),
          ),
        ),
      );
      await tester.pump();
      for (var page = 1; page < 5; page++) {
        state = state.copyWith(
          walls: <PublicProfileWallEntity>[
            ...state.walls,
            PublicProfileWallEntity(id: 'ai-$page', isAiGenerated: true, wallpaperUrl: ''),
          ],
        );
        states.add(state);
        await tester.pump();
        await tester.pump();
      }

      expect(fetchMoreCalls, 5);
      state = state.copyWith(
        walls: <PublicProfileWallEntity>[
          ...state.walls,
          const PublicProfileWallEntity(id: 'ai-cap', isAiGenerated: true, wallpaperUrl: ''),
        ],
      );
      states.add(state);
      await tester.pump();
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(fetchMoreCalls, 6);
      state = state.copyWith(isFetchingMoreWalls: true);
      states.add(state);
      await tester.pump();
      expect(find.byType(LoadingCards), findsOneWidget);

      state = state.copyWith(status: LoadStatus.loading, isFetchingMoreWalls: false);
      states.add(state);
      state = state.copyWith(status: LoadStatus.success);
      states.add(state);
      await tester.pump();
      await tester.pump();

      expect(fetchMoreCalls, 7);
    });
  });
}

class _DelayedSettingsLocalDataSource extends SettingsLocalDataSource {
  _DelayedSettingsLocalDataSource(super.store);

  final Completer<void> release = Completer<void>();

  @override
  Future<void> set(String key, Object? value) async {
    await release.future;
    await super.set(key, value);
  }
}
