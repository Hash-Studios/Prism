import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/primary_action_pill.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/core/widgets/pulse_placeholder.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/creator_walls/views/widgets/creator_wall_unlock_button.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/live_wall_actions.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/make_it_live_button.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_action_bar.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_recommendations.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/wallpaper_tag_chips.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

import '../../../../support/favourite_test_scope.dart';
import '../../../../support/in_memory_local_store.dart';

Widget _host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: favouriteTestBuilder,
  home: Scaffold(body: child),
);

/// The Android row: Favourite, Comments, Share and Edit, then Download and Set.
Widget _priceRow({required double width, required double scale, required String label, String? note, int? cost}) {
  WallpaperBarAction icon(String name, IconData glyph, {int? cost}) => WallpaperBarAction(
    label: name,
    child: CircularMenuButton(label: name, cost: cost, isLoading: false, child: Icon(glyph)),
  );
  return _host(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: WallpaperActionBar(
            actions: <WallpaperBarAction>[
              icon('Favourite', PrismIcons.favoriteFilled),
              icon('Comments', Icons.chat),
              icon('Share', Icons.share),
              icon('Edit', PrismIcons.edit, cost: 10),
            ],
            secondary: <WallpaperBarAction>[icon('Download', PrismIcons.download, cost: cost)],
            primary: WallpaperBarAction(
              label: label,
              child: PrimaryActionPill(label: label, semanticLabel: label, isLoading: false, note: note, cost: cost),
            ),
          ),
        ),
      ),
    ),
  );
}

const List<String> _tagThemes = <String>['Frost White', 'Cotton Blue', 'AMOLED'];

void main() {
  setUpFavouriteCounts();
  group('WallpaperActionBar', () {
    testWidgets('shows the labelled primary action and an icon action with a tooltip for each button', (tester) async {
      await tester.pumpWidget(
        _host(
          const WallpaperActionBar(
            primary: WallpaperBarAction(label: 'Set as wallpaper', child: Text('Set')),
            actions: <WallpaperBarAction>[
              WallpaperBarAction(label: 'Download', child: Icon(PrismIcons.download)),
              WallpaperBarAction(label: 'Favourite', child: Icon(PrismIcons.favoriteFilled)),
              WallpaperBarAction(label: 'Share', child: Icon(Icons.share)),
              WallpaperBarAction(label: 'Edit', child: Icon(PrismIcons.edit)),
            ],
          ),
        ),
      );

      expect(find.text('Set'), findsOneWidget);
      for (final String label in <String>['Set as wallpaper', 'Download', 'Favourite', 'Share', 'Edit']) {
        expect(find.byTooltip(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('draws menu buttons bare and the primary action as an accent pill', (tester) async {
      await tester.pumpWidget(
        _host(
          const WallpaperActionBar(
            primary: WallpaperBarAction(
              label: 'Set as wallpaper',
              child: PrimaryActionPill(label: 'Set', semanticLabel: 'Set as wallpaper', isLoading: false),
            ),
            actions: <WallpaperBarAction>[
              WallpaperBarAction(
                label: 'Share',
                child: CircularMenuButton(label: 'Share', isLoading: false, child: Icon(Icons.share)),
              ),
            ],
          ),
        ),
      );

      expect(find.descendant(of: find.byType(CircularMenuButton), matching: find.byType(DecoratedBox)), findsNothing);
      final DecoratedBox pill = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(PrimaryActionPill), matching: find.byType(DecoratedBox)).first,
      );
      final Color accent = Theme.of(tester.element(find.byType(PrimaryActionPill))).colorScheme.primary;
      expect((pill.decoration as ShapeDecoration).color, accent);
    });

    testWidgets('keeps every action inside a narrow screen', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          WallpaperActionBar(
            primary: const WallpaperBarAction(label: 'Set as wallpaper', child: SizedBox(width: 54, height: 54)),
            actions: List<WallpaperBarAction>.generate(
              4,
              (i) => WallpaperBarAction(label: 'a$i', child: const SizedBox(width: 54, height: 54)),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps icon actions at least 44 points wide with large text on a narrow screen', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: WallpaperActionBar(
              primary: WallpaperBarAction(
                label: 'Set as wallpaper',
                child: PrimaryActionPill(label: 'Set', semanticLabel: 'Set as wallpaper', isLoading: false),
              ),
              actions: <WallpaperBarAction>[
                WallpaperBarAction(
                  label: 'Download',
                  child: CircularMenuButton(label: 'Download', isLoading: false, child: Icon(PrismIcons.download)),
                ),
                WallpaperBarAction(
                  label: 'Favourite',
                  child: CircularMenuButton(
                    label: 'Favourite',
                    isLoading: false,
                    child: Icon(PrismIcons.favoriteFilled),
                  ),
                ),
                WallpaperBarAction(
                  label: 'Share',
                  child: CircularMenuButton(label: 'Share', isLoading: false, child: Icon(Icons.share)),
                ),
                WallpaperBarAction(
                  label: 'Edit',
                  child: CircularMenuButton(label: 'Edit', isLoading: false, child: Icon(PrismIcons.edit)),
                ),
              ],
            ),
          ),
        ),
      );

      final SemanticsHandle semantics = tester.ensureSemantics();
      for (final String label in <String>['Download', 'Favourite', 'Share', 'Edit']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(label)).rect.width,
          greaterThanOrEqualTo(44),
          reason: '$label tap target',
        );
      }
      semantics.dispose();
    });
  });

  group('FlatMenuButtons', () {
    Future<void> pumpRow(WidgetTester tester, Widget row) => tester.pumpWidget(_host(Center(child: row)));
    double iconSize(WidgetTester tester, String label) => IconTheme.of(
      tester.element(find.descendant(of: find.bySemanticsLabel(label), matching: find.byType(Icon))),
    ).size!;
    Size target(WidgetTester tester, String label) => tester.getSize(
      find.ancestor(of: find.bySemanticsLabel(label), matching: find.byType(CircularMenuButton)).first,
    );

    testWidgets('a plain flat row keeps the old 20 point icon and 17 point padding', (tester) async {
      await pumpRow(
        tester,
        const FlatMenuButtons(
          child: CircularMenuButton(label: 'Share', isLoading: false, child: Icon(Icons.share)),
        ),
      );
      expect(iconSize(tester, 'Share'), 20);
      expect(target(tester, 'Share'), const Size.square(54));
    });

    testWidgets('the detail row sets 24 and 13 points, and a button that sets its own padding keeps it', (
      tester,
    ) async {
      await pumpRow(
        tester,
        const FlatMenuButtons(
          iconSize: 24,
          padding: EdgeInsets.all(13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularMenuButton(label: 'Share', isLoading: false, child: Icon(Icons.share)),
              CircularMenuButton(
                label: 'Edit',
                isLoading: false,
                padding: EdgeInsets.zero,
                child: Icon(PrismIcons.edit),
              ),
            ],
          ),
        ),
      );
      expect(iconSize(tester, 'Share'), 24);
      expect(target(tester, 'Share'), const Size.square(50));
      expect(target(tester, 'Edit'), const Size.square(24));
    });

    testWidgets('a price under the icon does not change the button size', (tester) async {
      await pumpRow(
        tester,
        const FlatMenuButtons(
          iconSize: 24,
          padding: EdgeInsets.all(13),
          child: CircularMenuButton(label: 'Edit', cost: 25, isLoading: false, child: Icon(PrismIcons.edit)),
        ),
      );
      expect(find.text('25'), findsOneWidget);
      expect(target(tester, 'Edit'), const Size.square(50));
      final Rect buttonRect = tester.getRect(find.byType(CircularMenuButton));
      final Rect iconRect = tester.getRect(find.byIcon(PrismIcons.edit));
      final Rect costRect = tester.getRect(find.text('25'));
      expect(costRect.bottom, lessThanOrEqualTo(buttonRect.bottom + 0.5));
      expect(costRect.top, greaterThanOrEqualTo(iconRect.bottom - 1));
    });

    testWidgets('the edit price sits beside its icon, or under it when Download shares the row', (tester) async {
      const WallpaperBarAction edit = WallpaperBarAction(
        label: 'Edit',
        child: CircularMenuButton(label: 'Edit', cost: 25, isLoading: false, child: Icon(PrismIcons.edit)),
      );
      const WallpaperBarAction download = WallpaperBarAction(
        label: 'Download',
        child: CircularMenuButton(label: 'Download', isLoading: false, child: Icon(PrismIcons.download)),
      );
      for (final bool shared in <bool>[false, true]) {
        await pumpRow(
          tester,
          WallpaperActionBar(
            primary: const WallpaperBarAction(label: 'Set', child: SizedBox(width: 100, height: 44)),
            secondary: <WallpaperBarAction>[if (shared) download],
            actions: const <WallpaperBarAction>[edit],
          ),
        );
        final Rect icon = tester.getRect(find.byIcon(PrismIcons.edit));
        final Rect price = tester.getRect(find.text('25'));
        expect(price.left, shared ? lessThan(icon.right) : greaterThanOrEqualTo(icon.right));
        expect(price.top, shared ? greaterThanOrEqualTo(icon.bottom - 1) : lessThan(icon.bottom - 1));
      }
    });

    testWidgets('large text, long languages and prices move Set to a second line and keep every icon full size', (
      tester,
    ) async {
      for (final (String label, String? note, int? cost) in <(String, String?, int?)>[
        ('Festlegen', '3 gratis übrig', null),
        ('Festlegen', null, 125),
        ('Establecer', 'Quedan 3 gratis', null),
        ('Set', null, 10),
      ]) {
        for (final double scale in <double>[1.35, 2, 3.1]) {
          await tester.pumpWidget(_priceRow(width: 390, scale: scale, label: label, note: note, cost: cost));
          final String reason = '$label $note $cost at $scale';
          expect(tester.takeException(), isNull, reason: reason);
          final Rect set = tester.getRect(find.byType(PrimaryActionPill));
          for (final Element button in find.byType(CircularMenuButton).evaluate()) {
            final Rect rect = tester.getRect(find.byWidget(button.widget));
            expect(rect.width, greaterThanOrEqualTo(44), reason: reason);
            expect(rect.overlaps(set), isFalse, reason: reason);
          }
          expect(set.left, greaterThanOrEqualTo(0), reason: reason);
          expect(set.right, lessThanOrEqualTo(390), reason: reason);
          expect(set.height, greaterThanOrEqualTo(44), reason: reason);
        }
      }
    });

    testWidgets('normal text keeps one 60 point line, with a price too', (tester) async {
      for (final (String label, String? note, int? cost) in <(String, String?, int?)>[
        ('Set', '3 free left', null),
        ('Set', null, 10),
        ('Festlegen', '3 gratis übrig', null),
      ]) {
        // The test font is much wider than Proxima Nova, so this stands for a 390 point phone.
        await tester.pumpWidget(_priceRow(width: 520, scale: 1, label: label, note: note, cost: cost));
        expect(tester.getSize(find.byType(WallpaperActionBar)).height, WallpaperActionBar.height, reason: label);
        expect(
          tester.getCenter(find.byType(PrimaryActionPill)).dy,
          moreOrLessEquals(tester.getCenter(find.byIcon(PrismIcons.favoriteFilled)).dy, epsilon: 1),
          reason: label,
        );
      }
    });

    testWidgets(
      'German action bar never overflows from 320 to 600 wide and 1 to 3.1 text scale, with tune badge, creator unlock, live actions and RTL',
      (tester) async {
        final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
        await settings.set(PersistenceKeys.defaultApplyTarget, 'home');
        getIt.registerSingleton<SettingsLocalDataSource>(settings);
        addTearDown(() => getIt.reset());

        const PrismWallpaper priced = PrismWallpaper(
          core: WallpaperCore(id: 'w1', source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
          creatorPrice: 40,
        );
        const WallLive live = WallLive(videoUrl: 'https://img.test/live.mp4', verified: true);
        WallpaperBarAction icon(String name, IconData glyph, {int? cost}) => WallpaperBarAction(
          label: name,
          child: CircularMenuButton(label: name, cost: cost, isLoading: false, child: Icon(glyph)),
        );

        Future<void> checkCase({
          required double width,
          required double scale,
          required TextDirection direction,
          required List<WallpaperBarAction> actions,
          required List<WallpaperBarAction> secondary,
          required WallpaperBarAction primary,
          required String tag,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('de'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: favouriteTestBuilder,
              home: Scaffold(
                body: Directionality(
                  textDirection: direction,
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: width,
                        child: WallpaperActionBar(actions: actions, secondary: secondary, primary: primary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final String reason = '$tag w=$width scale=$scale $direction';
          expect(tester.takeException(), isNull, reason: reason);
          for (final Element button in find.byType(CircularMenuButton).evaluate()) {
            expect(tester.getRect(find.byWidget(button.widget)).width, greaterThanOrEqualTo(43.99), reason: reason);
          }
        }

        final List<WallpaperBarAction> crowdedActions = <WallpaperBarAction>[
          const WallpaperBarAction(
            label: 'Favourite',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CircularMenuButton(label: 'Favourite', isLoading: false, child: Icon(PrismIcons.favoriteFilled)),
                Text('12.3K'),
              ],
            ),
          ),
          icon('Comments', Icons.chat),
          icon('Share', Icons.share),
          icon('Remix', PrismIcons.autoAwesome),
          icon('Edit', PrismIcons.edit, cost: 25),
        ];

        for (final double width in <double>[320, 390, 600]) {
          for (final double scale in <double>[1, 2, 3.1]) {
            for (final TextDirection direction in TextDirection.values) {
              await checkCase(
                width: width,
                scale: scale,
                direction: direction,
                actions: crowdedActions,
                secondary: <WallpaperBarAction>[icon('Download', PrismIcons.download, cost: 125)],
                primary: const WallpaperBarAction(
                  label: 'Festlegen',
                  child: SetWallpaperButton(url: 'https://img.test/w.jpg', label: 'Festlegen'),
                ),
                tag: 'tune-badge',
              );
              await checkCase(
                width: width,
                scale: scale,
                direction: direction,
                actions: <WallpaperBarAction>[icon('Favourite', PrismIcons.favoriteFilled), icon('Share', Icons.share)],
                secondary: const <WallpaperBarAction>[],
                primary: const WallpaperBarAction(
                  label: 'Freischalten',
                  child: CreatorWallUnlockButton(wall: priced),
                ),
                tag: 'creator-unlock',
              );
              await checkCase(
                width: width,
                scale: scale,
                direction: direction,
                actions: <WallpaperBarAction>[icon('Favourite', PrismIcons.favoriteFilled), icon('Share', Icons.share)],
                secondary: <WallpaperBarAction>[
                  const WallpaperBarAction(
                    label: 'Save video',
                    child: LiveSaveVideoButton(live: live),
                  ),
                ],
                primary: const WallpaperBarAction(
                  label: 'Standbild als Hintergrundbild festlegen',
                  child: PrimaryActionPill(
                    label: 'Standbild als Hintergrundbild festlegen',
                    semanticLabel: 'Standbild als Hintergrundbild festlegen',
                    isLoading: false,
                  ),
                ),
                tag: 'ios-live',
              );
              await checkCase(
                width: width,
                scale: scale,
                direction: direction,
                actions: <WallpaperBarAction>[icon('Favourite', PrismIcons.favoriteFilled), icon('Share', Icons.share)],
                secondary: <WallpaperBarAction>[icon('Download', PrismIcons.download)],
                primary: const WallpaperBarAction(
                  label: 'Live',
                  child: LiveSetButton(live: live, wallId: 'w1'),
                ),
                tag: 'android-live',
              );
            }
          }
        }

        // RTL mirrors the bar's start (4) and end (8) padding so the primary action aligns with the end margin.
        await checkCase(
          width: 390,
          scale: 1,
          direction: TextDirection.rtl,
          actions: <WallpaperBarAction>[icon('Favourite', PrismIcons.favoriteFilled)],
          secondary: const <WallpaperBarAction>[],
          primary: const WallpaperBarAction(
            label: 'Set',
            child: PrimaryActionPill(label: 'Set', semanticLabel: 'Set', isLoading: false),
          ),
          tag: 'rtl-padding',
        );
        expect(tester.getRect(find.byType(PrimaryActionPill)).left, 8);
      },
    );

    testWidgets(
      'outside a flat row the round button ignores padding, stays 48 points, and shows its cost when priced',
      (tester) async {
        await pumpRow(tester, const CircularMenuButton(label: 'Share', isLoading: false, child: Icon(Icons.share)));
        expect(target(tester, 'Share'), const Size.square(CircularMenuButton.size));

        await pumpRow(
          tester,
          const CircularMenuButton(label: 'Set', cost: 10, isLoading: false, child: Icon(PrismIcons.wallpaper)),
        );
        expect(find.text('10'), findsOneWidget);
      },
    );
  });

  group('WallpaperRecommendations', () {
    Future<void> pumpRecommendations(WidgetTester tester, RecommendationState state, {VoidCallback? onLoadMore}) =>
        tester.pumpWidget(
          _host(
            CustomScrollView(
              slivers: [
                WallpaperRecommendations(
                  state: state,
                  heroScope: 'test-visit',
                  onOpen: (_, _, _) {},
                  onLoadMore: onLoadMore ?? () {},
                ),
              ],
            ),
          ),
        );

    testWidgets('successful exhausted empty results leave no orphan heading or footer', (tester) async {
      await pumpRecommendations(tester, const RecommendationState.exhausted());
      expect(find.byType(Text), findsNothing);
      expect(find.byType(PrismLoader), findsNothing);
    });

    testWidgets('initial loading shows tile placeholders and failed empty results can retry', (tester) async {
      await pumpRecommendations(tester, const RecommendationState.initial());
      expect(find.byType(PulseFill), findsWidgets);
      expect(find.byType(PrismLoader), findsNothing);
      var retries = 0;
      await pumpRecommendations(tester, const RecommendationState.initial().failure(), onLoadMore: () => retries++);
      expect(find.byType(PulseFill), findsNothing);
      expect(find.byType(PrismLoader), findsNothing);
      await tester.tap(find.byType(PrismButton));
      expect(retries, 1);
    });

    testWidgets('recommendations use the feed footer without changing image aspect ratio', (tester) async {
      final item = WallhavenFeedItem(
        id: 'stats-wall',
        wallpaper: WallhavenWallpaper(
          core: WallpaperCore(
            id: 'stats-wall',
            source: WallpaperSource.wallhaven,
            thumbnailUrl: '',
            fullUrl: '',
            favourites: 24,
          ),
          views: 1234,
        ),
      );
      final semantics = tester.ensureSemantics();
      await pumpRecommendations(tester, RecommendationState(items: [item], status: RecommendationStatus.exhausted));
      expect(find.byType(FavouriteWallpaperCard), findsOneWidget);
      expect(find.byType(FavouriteWallpaperFooter), findsOneWidget);
      // Tiles show the heart only. Counts live on the detail screen.
      expect(find.text('24'), findsNothing);
      expect(find.text('1.2K'), findsNothing);
      expect(find.bySemanticsLabel(AppLocalizationsEn().wallpaperViewCount(1234)), findsNothing);
      final image = tester.getRect(find.byType(PrismWallTile));
      final heart = tester.getRect(find.byType(FavouriteWallpaperFooter));
      // The heart sits on the image at its bottom-start corner.
      expect(heart.bottomLeft, image.bottomLeft);
      expect(heart.size, const Size.square(44));
      expect(image.width / image.height, closeTo(0.5, 0.001));
      semantics.dispose();
    });

    testWidgets('append retry retains tiles and protected Prism tiles never use original fallback', (tester) async {
      final item = PrismFeedItem(
        id: 'protected',
        wallpaper: PrismWallpaper(
          core: WallpaperCore(
            id: 'protected',
            source: WallpaperSource.prism,
            thumbnailUrl: '',
            fullUrl: 'https://protected.test/original.jpg',
          ),
        ),
      );
      var retries = 0;
      await pumpRecommendations(
        tester,
        RecommendationState(items: [item], status: RecommendationStatus.failure),
        onLoadMore: () => retries++,
      );
      expect(tester.widget<PrismWallTile>(find.byType(PrismWallTile)).fallbackUrl, isNull);
      await tester.tap(find.byType(PrismButton));
      expect(retries, 1);
      expect(find.byKey(ValueKey((WallpaperSource.prism, 'protected'))), findsOneWidget);
    });

    testWidgets('opening a recommended wall plays one tap haptic, like every other grid', (tester) async {
      final List<Object?> haptics = <Object?>[];
      const MethodChannel hapticsChannel = MethodChannel('prism/haptics');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(hapticsChannel, (MethodCall call) async {
        haptics.add(call.arguments);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(hapticsChannel, null));
      const item = PrismFeedItem(
        id: 'open-me',
        wallpaper: PrismWallpaper(
          core: WallpaperCore(id: 'open-me', source: WallpaperSource.prism, thumbnailUrl: '', fullUrl: ''),
        ),
      );
      await pumpRecommendations(
        tester,
        RecommendationState(items: const [item], status: RecommendationStatus.exhausted),
      );
      await tester.tap(find.byType(PrismWallTile));
      expect(haptics, <Object?>['tap']);
    });
  });

  group('WallpaperTagChips', () {
    testWidgets('tapping a tag reports it', (tester) async {
      String? tapped;
      await tester.pumpWidget(
        _host(WallpaperTagChips(tags: const <String>['space', 'stars'], onTagTap: (tag) => tapped = tag)),
      );
      await tester.tap(find.text('stars'));
      expect(tapped, 'stars');
    });

    testWidgets('renders nothing without tags', (tester) async {
      await tester.pumpWidget(_host(WallpaperTagChips(tags: const <String>[], onTagTap: (_) {})));

      expect(find.byType(PrismChip), findsNothing);
    });

    testWidgets('shows eight tags, then a "+N" chip that shows the rest', (tester) async {
      final List<String> tags = <String>[for (int i = 1; i <= 10; i++) 'tag$i'];
      await tester.pumpWidget(_host(WallpaperTagChips(tags: tags, onTagTap: (_) {})));

      expect(find.byType(PrismChip), findsNWidgets(9));
      expect(find.text('tag8'), findsOneWidget);
      expect(find.text('tag9'), findsNothing);
      expect(find.byTooltip('See more'), findsOneWidget);

      await tester.tap(find.text('+2'));
      await tester.pump();
      expect(find.text('+2'), findsNothing);
      expect(find.byType(PrismChip), findsNWidgets(10));
      expect(find.text('tag10'), findsOneWidget);
    });

    testWidgets('eight tags or fewer show no "+N" chip', (tester) async {
      final List<String> tags = <String>[for (int i = 1; i <= 8; i++) 'tag$i'];
      await tester.pumpWidget(_host(WallpaperTagChips(tags: tags, onTagTap: (_) {})));

      expect(find.byType(PrismChip), findsNWidgets(8));
      expect(find.textContaining('+'), findsNothing);
    });

    for (final String themeName in _tagThemes) {
      testWidgets('$themeName tags are compact readable pills with a 44 point target on the page', (tester) async {
        final PrismThemeOption option = <PrismThemeOption>[
          ...prismLightThemes,
          ...prismDarkThemes,
        ].firstWhere((PrismThemeOption o) => prismThemeDisplayName(o, AppLocalizationsEn()) == themeName);
        final ThemeData theme = withPrismAccent(option.theme, option.defaultAccentValue);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme,
            home: Scaffold(
              body: WallpaperTagChips(tags: const <String>['space', 'stars'], onTagTap: (_) {}),
            ),
          ),
        );

        for (final String tag in <String>['space', 'stars']) {
          final Finder chip = find.widgetWithText(PrismChip, tag);
          final Finder pill = find.descendant(of: chip, matching: find.byType(AnimatedContainer));
          final BoxDecoration decoration = tester.widget<AnimatedContainer>(pill).decoration! as BoxDecoration;
          final Color fill = Color.alphaBlend(decoration.color!, theme.scaffoldBackgroundColor);
          final Color label = tester
              .widget<RichText>(find.descendant(of: chip, matching: find.byType(RichText)))
              .text
              .style!
              .color!;
          expect(contrastRatio(label, fill), greaterThanOrEqualTo(4.5), reason: tag);
          expect(tester.getSize(pill).height, 34, reason: tag);
          expect(tester.getSize(chip).height, greaterThanOrEqualTo(44), reason: tag);
        }
      });
    }
  });

  group('MakeItLiveButton', () {
    testWidgets('appears when the device supports OpenGL live wallpapers', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(_host(MakeItLiveButton(supportProbe: () async => true, onPressed: () => pressed++)));
      await tester.pump();

      await tester.tap(find.text('Make it live'));

      expect(pressed, 1);
    });

    testWidgets('stays hidden when unsupported or when the probe fails', (tester) async {
      await tester.pumpWidget(_host(MakeItLiveButton(supportProbe: () async => false, onPressed: () {})));
      await tester.pump();
      expect(find.text('Make it live'), findsNothing);

      await tester.pumpWidget(
        _host(MakeItLiveButton(key: UniqueKey(), supportProbe: () async => throw Exception('x'), onPressed: () {})),
      );
      await tester.pump();
      expect(find.text('Make it live'), findsNothing);
    });
  });
}
