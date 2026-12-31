import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_tile.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import 'package:prism_design/prism_design.dart';

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

const FeedItemEntity _item = PrismFeedItem(
  id: 'wall-1',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'wall-1',
      source: WallpaperSource.prism,
      fullUrl: 'https://example.test/wall-1.jpg',
      thumbnailUrl: '',
      authorName: 'Ana',
    ),
  ),
);

const FeedItemEntity _pexelsItem = PexelsFeedItem(
  id: 'shared-id',
  wallpaper: PexelsWallpaper(
    core: WallpaperCore(id: 'shared-id', source: WallpaperSource.pexels, fullUrl: '', thumbnailUrl: ''),
  ),
);

void main() {
  setUpFavouriteCounts();
  late FavoritesLocalDataSource favourites;
  late _MockFavouriteWallsBloc bloc;
  late StreamController<FavouriteWallsState> states;
  late FavouriteWallsState current;
  final List<FavouriteWallsEvent> events = <FavouriteWallsEvent>[];

  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u'
      ..loggedIn = true;
    favourites = FavoritesLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<FavoritesLocalDataSource>(favourites);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (_) async => true,
    );

    events.clear();
    current = FavouriteWallsState.initial().copyWith(status: LoadStatus.success, userId: 'u');
    states = StreamController<FavouriteWallsState>.broadcast(sync: true);
    bloc = _MockFavouriteWallsBloc();
    when(() => bloc.state).thenAnswer((_) => current);
    when(() => bloc.stream).thenAnswer((_) => states.stream);
    when(() => bloc.add(any())).thenAnswer((Invocation invocation) {
      final FavouriteWallsEvent event = invocation.positionalArguments.single as FavouriteWallsEvent;
      events.add(event);
      final int? operationId = event.mapOrNull(toggleRequested: (e) => e.operationId);
      if (operationId == null) return;
      current = current.copyWith(actionStatus: ActionStatus.success, completedOperationId: operationId);
      states.add(current);
    });
  });

  setUpAll(() => registerFallbackValue(const FavouriteWallsEvent.refreshRequested()));

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
    app_state.prismUser = app_constants.createGuestPrismUser();
    await states.close();
    await getIt.reset();
  });

  Future<void> pumpTile(WidgetTester tester, {VoidCallback? onShowLess, FeedItemEntity item = _item}) {
    return tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: BlocProvider<FavouriteWallsBloc>.value(
          value: bloc,
          child: Scaffold(
            body: SizedBox(
              width: 120,
              height: 240,
              child: WallpaperTile(item: item, index: 0, onShowLessLikeThis: onShowLess),
            ),
          ),
        ),
      ),
    );
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final gesture = await tester.startGesture(tester.getCenter(find.byType(PrismImageTile)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 180));
    return gesture;
  }

  testWidgets('all tiles offer favourite and share while held, never set or fake see less', (tester) async {
    await pumpTile(tester);
    final gesture = await hold(tester);
    expect(find.bySemanticsLabel('Favourite'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Share link'), findsOneWidget);
    expect(find.text('Set as wallpaper'), findsNothing);
    expect(find.text('Show less like this'), findsNothing);
    await gesture.up();
    await tester.pump();
    expect(find.bySemanticsLabel('Share link'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(find.bySemanticsLabel('Share link'), findsNothing);
    expect(events, isEmpty);
  });

  testWidgets('a raw-ID favourite from another source does not change this tile menu', (tester) async {
    await favourites.setWallFavourite('u', 'shared-id', true);
    await pumpTile(tester, item: _pexelsItem);

    final gesture = await hold(tester);

    expect(find.bySemanticsLabel('Favourite'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Unfavourite'), findsNothing);
    await gesture.up();
  });

  testWidgets('release on see less calls the real callback once on the closing frame', (tester) async {
    var calls = 0;
    await pumpTile(
      tester,
      onShowLess: () {
        expect(find.bySemanticsLabel('Share link'), findsOneWidget);
        calls++;
      },
    );
    final gesture = await hold(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Show less like this')));
    await tester.pump();
    expect(find.text('Show less like this'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(calls, 1);
    expect(find.bySemanticsLabel('Share link'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(find.bySemanticsLabel('Share link'), findsNothing);
  });

  testWidgets('favourite and unfavourite release map to adapter desired state, not detail or set', (tester) async {
    await pumpTile(tester);
    var gesture = await hold(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Favourite').last));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(events.single.mapOrNull(toggleRequested: (e) => e.desired), isTrue);
    expect(events.single.mapOrNull(toggleRequested: (e) => e.wall.id), 'wall-1');

    await favourites.setWallFavourite('u', 'wall-1', true);
    gesture = await hold(tester);
    expect(find.bySemanticsLabel('Unfavourite'), findsOneWidget);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Unfavourite')));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(events.last.mapOrNull(toggleRequested: (e) => e.desired), isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the labelled interactive heart sits on the image at its bottom-start corner', (tester) async {
    await favourites.setWallFavourite('u', 'wall-1', true);
    current = current.copyWith(items: [FavouriteWallEntity.fromFeedItem(_item)]);
    final semantics = tester.ensureSemantics();
    await pumpTile(tester);
    final label = AppLocalizationsEn().wallpaperUnfavourite;
    expect(find.byTooltip(label), findsOneWidget);
    final Rect image = tester.getRect(find.byType(PrismImageTile));
    final Rect heart = tester.getRect(find.byIcon(PrismIcons.favoriteFilled));
    expect(image.contains(heart.topLeft) && image.contains(heart.bottomRight), isTrue);
    expect(heart.center.dx, lessThan(image.center.dx));
    expect(heart.center.dy, greaterThan(image.center.dy));
    semantics.dispose();
  });

  testWidgets('guest cancelling sign-in does not favourite', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final original = signedInActionSignIn;
    var prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      return false;
    };
    addTearDown(() => signedInActionSignIn = original);
    current = current.copyWith(userId: '');
    await pumpTile(tester);
    final gesture = await hold(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Favourite').last));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(prompts, 1);
    expect(events, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Favourite keeps a wall that the account signed in to already has', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    current = current.copyWith(userId: '');
    final original = signedInActionSignIn;
    signedInActionSignIn = (_) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'u'
        ..loggedIn = true;
      current = current.copyWith(userId: 'u');
      await favourites.setWallFavourite('u', 'wall-1', true);
      return true;
    };
    addTearDown(() => signedInActionSignIn = original);
    await pumpTile(tester);
    final gesture = await hold(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Favourite').last));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();

    expect(events.map((event) => event.mapOrNull(toggleRequested: (e) => e.desired)).nonNulls, <bool>[true]);
    await tester.pump(const Duration(seconds: 5));
  });

  group('a guest needs no account to', () {
    late int prompts;

    setUp(() {
      app_state.prismUser = app_constants.createGuestPrismUser();
      current = current.copyWith(userId: '');
      prompts = 0;
      final original = signedInActionSignIn;
      signedInActionSignIn = (_) async {
        prompts++;
        return false;
      };
      addTearDown(() => signedInActionSignIn = original);
    });

    Future<void> pick(WidgetTester tester, String label) async {
      final gesture = await hold(tester);
      await gesture.moveTo(tester.getCenter(find.bySemanticsLabel(label).last));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pump();
    }

    testWidgets('share a link', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpTile(tester);

      await pick(tester, 'Share link');
      await tester.pump(const Duration(seconds: 7));

      expect(prompts, 0);
      expect(copied, contains('wall-1'));
      expect(analytics.events.whereType<QuickActionSelectedEvent>().single.result, QuickActionResultValue.done);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('see less like a wall', (tester) async {
      var calls = 0;
      await pumpTile(tester, onShowLess: () => calls++);

      await pick(tester, 'Show less like this');

      expect(prompts, 0);
      expect(calls, 1);
    });

    testWidgets('remove a favourite kept on this device', (tester) async {
      await favourites.setWallFavourite('', 'wall-1', true);
      await pumpTile(tester);

      await pick(tester, 'Unfavourite');

      expect(prompts, 0);
      expect(events.single.mapOrNull(toggleRequested: (e) => e.desired), isFalse);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  for (final (FavouritePinOutcome?, QuickActionResultValue) entry in <(FavouritePinOutcome?, QuickActionResultValue)>[
    (FavouritePinOutcome.done, QuickActionResultValue.done),
    (FavouritePinOutcome.limit, QuickActionResultValue.failed),
    (null, QuickActionResultValue.cancelled),
  ]) {
    testWidgets('a pin that ends as ${entry.$1?.name ?? 'cancelled'} is reported as ${entry.$2.name}', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final Completer<FavouritePinOutcome?> outcome = Completer<FavouritePinOutcome?>();
      await tester.pumpWidget(
        MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: SizedBox(
              width: 160,
              height: 240,
              child: WallpaperQuickActionRegion(
                item: _item,
                surface: AnalyticsSurfaceValue.favouriteWallsGrid,
                readIsPinned: () => false,
                onTogglePin: () => outcome.future,
                child: const PrismImageTile(url: ''),
              ),
            ),
          ),
        ),
      );
      final TestGesture gesture = await hold(tester);
      await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Pin to top')));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(analytics.events.whereType<QuickActionSelectedEvent>(), isEmpty);
      outcome.complete(entry.$1);
      await tester.pump();
      final QuickActionSelectedEvent event = analytics.events.whereType<QuickActionSelectedEvent>().single;
      expect(event.result, entry.$2);
      expect(event.surface, AnalyticsSurfaceValue.favouriteWallsGrid);
    });
  }

  testWidgets('share release uses the existing clipboard link flow and does not share the original URL', (
    tester,
  ) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpTile(tester);
    final gesture = await hold(tester);
    await gesture.moveTo(tester.getCenter(find.bySemanticsLabel('Share link')));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(seconds: 5));
    expect(clipboard, contains('id=wall-1'));
    expect(clipboard, contains('source=prism'));
    expect(clipboard, isNot(contains('https://example.test/wall-1.jpg')));
    expect(events, isEmpty);
  });
}
