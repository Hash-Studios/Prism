import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/animated/shake_once.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/creator_walls/data/creator_wall_unlocks.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_page.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_action_bar.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/favourite_test_scope.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../../../support/offline_asset_fixture.dart';

class _DetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState> implements WallpaperDetailBloc {}

FeedItemEntity _item(String id) => PexelsFeedItem(
  id: id,
  wallpaper: PexelsWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.pexels,
      fullUrl: '',
      thumbnailUrl: '',
      width: 1080,
      height: 1920,
    ),
  ),
);

WallpaperDetailLoaded _loaded(String id) => WallpaperDetailLoaded(
  entity: _item(id),
  paletteLoading: false,
  recommendations: RecommendationState(
    items: List.generate(30, (index) => _item('$index')),
    kind: RecommendationKind.discovery,
    status: RecommendationStatus.exhausted,
  ),
);

void main() {
  setUpFavouriteCounts();
  late OfflineAssetFixture assets;
  setUp(() async {
    assets = await OfflineAssetFixture.create();
    assets.install();
    getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
    getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore())));
  });
  tearDown(() async {
    await assets.dispose();
    await getIt.reset();
  });

  Future<_DetailBloc> pump(
    WidgetTester tester, {
    GlobalKey<NavigatorState>? navigatorKey,
    WallpaperDetailLoaded? state,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    final bloc = _DetailBloc();
    whenListen(bloc, const Stream<WallpaperDetailState>.empty(), initialState: state ?? _loaded('parent'));
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        navigatorKey: navigatorKey,
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallpaperDetailBloc>.value(
          value: bloc,
          child: WallpaperDetailScreen(entity: _item('parent')),
        ),
      ),
    );
    await tester.pump();
    return bloc;
  }

  testWidgets('image, actions, summary and a hint of lazy recommendations share one scroll', (tester) async {
    await pump(tester);
    final image = tester.getRect(find.byType(ShakeOnce));
    final actions = tester.getRect(find.byType(WallpaperActionBar));
    // A 9:16 wall spans the screen and runs up behind the 47 point status bar. Under the bar it takes 62% of the screen.
    expect(image, const Rect.fromLTRB(0, 0, 390, 47 + 844 * 0.62));
    expect(actions.top, image.bottom);
    expect(tester.getRect(find.byType(PrismWallTile).first).top, lessThan(844));
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(find.byType(PrismWallTile).evaluate().length, lessThan(30));
    expect(find.bySemanticsLabel('Original wallpaper colors'), findsOneWidget);
    final quick = tester.widgetList<WallpaperQuickActionRegion>(find.byType(WallpaperQuickActionRegion));
    expect(quick.first.onResetOriginal, isNotNull);
    expect(quick.skip(1).every((region) => region.onResetOriginal == null), isTrue);
  });

  testWidgets('Back stays in the safe area after scrolling deeply into discovery', (tester) async {
    await pump(tester);
    final before = tester.getRect(find.byTooltip('Back'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1600));
    await tester.pumpAndSettle();
    // Back glides 8 points up and in from the card corner into the solid header, now with a 48 point target.
    expect(tester.getRect(find.byTooltip('Back')).center, before.center - const Offset(8, 8));
    expect(before.top, greaterThanOrEqualTo(47));
    expect(before.bottom, lessThan(47 + kMinInteractiveDimension + 24));
    final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    expect(scroll.offset, greaterThan(1000));
    expect(find.byType(PrismWallTile).evaluate().length, lessThan(30));
  });

  testWidgets(
    'the card is round at the bottom only, and Back and the clock stay under the status bar while the feed scrolls',
    (tester) async {
      await pump(tester);
      final card = tester.getRect(find.byType(ShakeOnce));
      final clip = tester.widget<ClipRRect>(
        find.descendant(of: find.byType(ShakeOnce), matching: find.byType(ClipRRect)).first,
      );
      expect(clip.borderRadius, const BorderRadius.vertical(bottom: Radius.circular(PrismRadius.card)));
      final back = tester.getRect(find.byTooltip('Back'));
      final clock = tester.getRect(find.byTooltip('Preview on your screen'));
      expect(back, Rect.fromLTWH(card.left + 12, 47 + 12, 44, 44));
      // The clock is a labelled Preview pill: as tall as Back, its end on the same inset.
      expect(clock.right, card.right - 12);
      expect(clock.top, 47 + 12);
      expect(clock.height, 44);
      expect(clock.width, greaterThan(44));
      expect(
        find.descendant(of: find.byTooltip('Preview on your screen'), matching: find.text('Preview')),
        findsOneWidget,
      );

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byTooltip('Back')).center, back.center - const Offset(8, 8));
      expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('once the card scrolls away, a solid header holds Back and the clock hides off the actions', (
    tester,
  ) async {
    await pump(tester);
    final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    final cardHeight = tester.getRect(find.byType(ShakeOnce)).height;
    double header() => tester.widget<AnimatedOpacity>(find.byKey(const ValueKey<String>('detail-header'))).opacity;
    double clock() => tester.widget<AnimatedOpacity>(find.byKey(const ValueKey<String>('detail-clock'))).opacity;
    final Finder clockButton = find.byTooltip('Preview on your screen');
    expect(header(), 0);
    expect(clock(), 1);

    // The card's bottom edge is still below back and the clock (12 + 44 under the status bar).
    scroll.jumpTo(cardHeight - 47 - 56 - 1);
    await tester.pumpAndSettle();
    expect(header(), 0);
    expect(clockButton.hitTestable(), findsOneWidget);

    // One point further, the clock would start to cover the actions.
    scroll.jumpTo(cardHeight - 47 - 56 + 1);
    await tester.pumpAndSettle();
    expect(header(), 1);
    expect(clock(), 0);
    expect(clockButton.hitTestable(), findsNothing);
    final Rect headerRect = tester.getRect(find.byKey(const ValueKey<String>('detail-header')));
    expect(headerRect.top, 0);
    // The header covers the old chrome area, so nothing on it overlaps the actions scrolled beneath.
    expect(headerRect.bottom, greaterThanOrEqualTo(tester.getRect(find.byTooltip('Back')).bottom));
    final Rect actions = tester.getRect(find.byType(WallpaperActionBar));
    expect(clockButton.hitTestable().evaluate(), isEmpty, reason: 'clock must not sit on $actions');

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(header(), 0);
    expect(clockButton.hitTestable(), findsOneWidget);
  });

  for (final TargetPlatform platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('$platform: under the header the action bar fades and the primary action moves into the header', (
      tester,
    ) async {
      await pump(tester);
      final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
      final cardHeight = tester.getRect(find.byType(ShakeOnce)).height;
      final Finder bar = find.byKey(const ValueKey<String>('detail-action-bar'));
      final Finder headerAction = find.byKey(const ValueKey<String>('detail-header-action'));
      final String label = platform == TargetPlatform.iOS ? 'Save' : 'Set';
      double barOpacity() => tester.widget<AnimatedOpacity>(bar).opacity;
      expect(barOpacity(), 1);
      expect(headerAction, findsNothing);

      scroll.jumpTo(cardHeight - 56 + 1);
      await tester.pumpAndSettle();
      expect(barOpacity(), 0);
      // The faded bar stays in the tree, so the header's Set can reach its button, but it takes no taps.
      expect(find.byType(WallpaperActionBar), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.byType(WallpaperActionBar)).hitTestable(), findsNothing);
      expect(find.descendant(of: headerAction, matching: find.textContaining(label)).hitTestable(), findsOneWidget);
      final Rect action = tester.getRect(headerAction);
      final Rect back = tester.getRect(find.byTooltip('Back'));
      expect(action.center.dy, closeTo(back.center.dy, 0.5));
      // The header action ends on the page margin, like Save in the bar.
      expect(action.right, tester.getSize(find.byType(WallpaperDetailScreen)).width - 16);

      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(barOpacity(), 1);
      expect(headerAction, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('the solid header has no action on a locked creator wall, and gets it when the unlock lands', (
    tester,
  ) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'buyer'
      ..loggedIn = true;
    CreatorWallUnlocks.instance.resetSession();
    addTearDown(() {
      CreatorWallUnlocks.instance.resetSession();
      app_state.prismUser = app_constants.createGuestPrismUser();
    });
    const PrismWallpaper wall = PrismWallpaper(
      core: WallpaperCore(
        id: 'wall',
        source: WallpaperSource.prism,
        fullUrl: '',
        thumbnailUrl: '',
        authorUid: 'seller',
        width: 1080,
        height: 1920,
      ),
      firestoreDocumentId: 'doc-1',
      creatorPrice: 40,
    );
    await pump(
      tester,
      state: _loaded('wall').copyWith(
        entity: const FeedItemEntity.prism(id: 'wall', wallpaper: wall),
      ),
    );
    final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    final Finder headerAction = find.byKey(const ValueKey<String>('detail-header-action'));
    scroll.jumpTo(tester.getRect(find.byType(ShakeOnce)).height);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<AnimatedOpacity>(find.byKey(const ValueKey<String>('detail-header'))).opacity, 1);
    expect(headerAction, findsNothing);

    CreatorWallUnlocks.instance.markUnlocked('doc-1', wallId: 'wall');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final String label = defaultTargetPlatform == TargetPlatform.iOS ? 'Save' : 'Set';
    expect(find.descendant(of: headerAction, matching: find.textContaining(label)).hitTestable(), findsOneWidget);
  }, variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('Back and the clock sit on the theme scrim with the light on-scrim ink', (tester) async {
    const Color scrim = Color(0xFF102030);
    await pump(
      tester,
      theme: ThemeData(colorScheme: const ColorScheme.light(scrim: scrim)),
    );
    final IconButton back = tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip('Back'), matching: find.byType(IconButton)),
    );
    expect(back.style!.backgroundColor!.resolve(<WidgetState>{}), scrim.withValues(alpha: 0.55));
    expect(back.color, PrismColors.onPrimary);
    final ButtonStyle preview = tester
        .widget<ButtonStyleButton>(
          find.descendant(
            of: find.byTooltip('Preview on your screen'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        )
        .style!;
    expect(preview.backgroundColor!.resolve(<WidgetState>{}), scrim.withValues(alpha: 0.55));
    expect(preview.foregroundColor!.resolve(<WidgetState>{}), PrismColors.onPrimary);
  });

  for (final brightness in Brightness.values) {
    testWidgets('$brightness status icons follow the card behind them, then the page and the feed', (tester) async {
      final lightFeed = brightness == Brightness.light;
      await pump(
        tester,
        state: _loaded('parent').copyWith(accent: lightFeed ? Colors.black : Colors.white),
        theme: ThemeData(brightness: brightness, scaffoldBackgroundColor: lightFeed ? Colors.white : Colors.black),
      );
      final region = find
          .descendant(
            of: find.byType(WallpaperDetailScreen),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first;
      AnnotatedRegion<SystemUiOverlayStyle> overlay() => tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(region);
      final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
      // At rest the card runs up behind the status bar, so the icons sit on the wall.
      // Once the card scrolls past back, the icons sit on the solid header in the page colour.
      double fade() => tester.widget<AnimatedOpacity>(find.byKey(const ValueKey<String>('detail-header'))).opacity;
      // White on the shade, also on this bright wall.
      const Brightness onWall = Brightness.light;
      double shade() =>
          tester.widget<AnimatedOpacity>(find.byKey(const ValueKey<String>('detail-status-shade'))).opacity;
      final Brightness onPage = lightFeed ? Brightness.dark : Brightness.light;
      const headerAt = 47 + 56;
      final cardHeight = tester.getRect(find.byType(ShakeOnce)).height;
      // The offset is known after the first frame, so the first real scroll settles the style.
      scroll.jumpTo(1);
      await tester.pump();
      final imageStyle = overlay();
      expect(imageStyle.value.statusBarIconBrightness, onWall);
      expect(imageStyle.value.systemNavigationBarIconBrightness, onPage, reason: 'the bottom bar sits on the page');
      expect(fade(), 0);
      expect(shade(), 1);

      scroll.jumpTo(cardHeight - headerAt - 1);
      await tester.pump();
      expect(overlay(), same(imageStyle), reason: 'scrolling within the card must not rebuild the detail shell');
      scroll.jumpTo(cardHeight - headerAt + 1);
      await tester.pump();
      // The rest of the card is under the solid header now, so the icons follow the page.
      expect(overlay().value.statusBarIconBrightness, onPage);
      expect(fade(), 1);
      expect(shade(), 0);
      scroll.jumpTo(cardHeight + 1);
      await tester.pump();
      final feedStyle = overlay();
      expect(feedStyle.value.statusBarIconBrightness, onPage);
      expect(fade(), 1);
      scroll.jumpTo(cardHeight + 300);
      await tester.pump();
      expect(overlay(), same(feedStyle), reason: 'scrolling within the feed must not rebuild the detail shell');
      scroll.jumpTo(0);
      await tester.pump();
      expect(overlay().value.statusBarIconBrightness, onWall);
      expect(fade(), 0);
    });
  }

  testWidgets('white status icons keep 3:1 contrast on a white wall', (tester) async {
    await pump(tester);
    final Finder shade = find.byKey(const ValueKey<String>('detail-status-shade'));
    final LinearGradient gradient =
        (tester.widget<DecoratedBox>(find.descendant(of: shade, matching: find.byType(DecoratedBox))).decoration
                    as BoxDecoration)
                .gradient!
            as LinearGradient;
    // The icons are in the middle of the 47 point status bar.
    final double depth = 47 / 2 / tester.getSize(shade).height;
    final Color behind = Color.alphaBlend(
      Color.lerp(gradient.colors.first, gradient.colors.last, depth)!,
      const Color(0xFFFFFFFF),
    );
    expect(contrastRatio(const Color(0xFFFFFFFF), behind), greaterThanOrEqualTo(3));
  });

  testWidgets(
    'at rest before any scroll, status icons follow an edge-to-edge card and stay on page for a narrow card',
    (tester) async {
      await pump(
        tester,
        state: _loaded('parent').copyWith(accent: Colors.black),
        theme: ThemeData(brightness: Brightness.light, scaffoldBackgroundColor: Colors.white),
      );
      AnnotatedRegion<SystemUiOverlayStyle> overlay() => tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .descendant(
              of: find.byType(WallpaperDetailScreen),
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      expect(overlay().value.statusBarIconBrightness, Brightness.light);

      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      final tabletBloc = _DetailBloc();
      whenListen(
        tabletBloc,
        const Stream<WallpaperDetailState>.empty(),
        initialState: _loaded('tablet').copyWith(accent: Colors.black),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          theme: ThemeData(brightness: Brightness.light, scaffoldBackgroundColor: Colors.white),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<WallpaperDetailBloc>.value(
            value: tabletBloc,
            child: WallpaperDetailScreen(entity: _item('tablet')),
          ),
        ),
      );
      await tester.pump();
      expect(overlay().value.statusBarIconBrightness, Brightness.dark);
    },
  );

  testWidgets('color swatches remain opaque and tappable at rest when header offset is below swatch height', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);
    const FeedItemEntity banner = PexelsFeedItem(
      id: 'banner',
      wallpaper: PexelsWallpaper(
        core: WallpaperCore(
          id: 'banner',
          source: WallpaperSource.pexels,
          fullUrl: '',
          thumbnailUrl: '',
          width: 4000,
          height: 500,
        ),
      ),
    );
    final bloc = _DetailBloc();
    whenListen(
      bloc,
      const Stream<WallpaperDetailState>.empty(),
      initialState: const WallpaperDetailLoaded(
        entity: banner,
        paletteLoading: false,
        recommendations: RecommendationState.exhausted(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallpaperDetailBloc>.value(
          value: bloc,
          child: const WallpaperDetailScreen(entity: banner),
        ),
      ),
    );
    await tester.pump();

    final Opacity swatches = tester.widget<Opacity>(find.byKey(const ValueKey<String>('detail-swatches')));
    expect(swatches.opacity, 1);
    expect(find.bySemanticsLabel('Original wallpaper colors').hitTestable(), findsOneWidget);
  });

  testWidgets('a very short window does not overflow the Preview chrome button', (tester) async {
    tester.view.physicalSize = const Size(390, 120);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);
    final bloc = _DetailBloc();
    whenListen(bloc, const Stream<WallpaperDetailState>.empty(), initialState: _loaded('short'));
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallpaperDetailBloc>.value(
          value: bloc,
          child: WallpaperDetailScreen(entity: _item('short')),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('Back and Preview do not overlap on a landscape phone in German at large text', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 47, right: 47);
    addTearDown(tester.view.reset);
    final bloc = _DetailBloc();
    whenListen(bloc, const Stream<WallpaperDetailState>.empty(), initialState: _loaded('landscape'));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: favouriteTestBuilder(context, child),
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallpaperDetailBloc>.value(
          value: bloc,
          child: WallpaperDetailScreen(entity: _item('landscape')),
        ),
      ),
    );
    await tester.pump();

    final Rect back = tester.getRect(find.byKey(const ValueKey<String>('detail-card-back')));
    final Rect preview = tester.getRect(find.byKey(const ValueKey<String>('detail-clock')));
    expect(tester.takeException(), isNull);
    expect(back.right, lessThanOrEqualTo(preview.left));
  });

  testWidgets('a nested detail pop restores the exact feed, scroll offset and hero tags', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    final parent = await pump(tester, navigatorKey: nav);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1300));
    await tester.pumpAndSettle();
    final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    final offset = scroll.offset;
    final tags = tester.widgetList<PrismWallTile>(find.byType(PrismWallTile)).map((tile) => tile.heroTag).toList();
    final child = _DetailBloc();
    whenListen(child, const Stream<WallpaperDetailState>.empty(), initialState: _loaded('child'));
    unawaited(
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => BlocProvider<WallpaperDetailBloc>.value(
            value: child,
            child: WallpaperDetailScreen(entity: _item('child')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect((child.state as WallpaperDetailLoaded).entity.id, 'child');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.offset, offset);
    expect(tester.widgetList<PrismWallTile>(find.byType(PrismWallTile)).map((tile) => tile.heroTag), tags);
    expect((parent.state as WallpaperDetailLoaded).recommendations.items.map((item) => item.id), [
      for (var index = 0; index < 30; index++) '$index',
    ]);
    expect((parent.state as WallpaperDetailLoaded).entity.id, 'parent');
  });
}
