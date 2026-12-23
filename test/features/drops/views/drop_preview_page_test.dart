import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/drops.dart';
import 'package:Prism/features/drops/views/pages/drop_preview_page.dart';
import 'package:Prism/features/drops/views/widgets/drop_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/covered_dwell.dart';
import '../../../support/fake_app_analytics.dart';
import '../drop_fixtures.dart';

class _MockDropsBloc extends MockBloc<DropsEvent, DropsState> implements DropsBloc {}

class _MockStackRouter extends Mock implements StackRouter {}

class _RouteRecorder extends NavigatorObserver {
  PageRoute<dynamic>? pushed;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic>) pushed = route;
  }
}

class _TrackedAnimation extends Animation<double> {
  int statusListeners = 0;

  @override
  double get value => 0.5;

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void addStatusListener(AnimationStatusListener listener) => statusListeners++;

  @override
  void removeStatusListener(AnimationStatusListener listener) => statusListeners--;
}

void main() {
  late _MockDropsBloc bloc;
  late _MockStackRouter router;

  setUpAll(() {
    registerFallbackValue(const DropsEvent.started());
    registerFallbackValue(WallpaperDetailRoute());
  });

  setUp(() {
    bloc = _MockDropsBloc();
    router = _MockStackRouter();
    when(() => router.push(any())).thenAnswer((_) async => null);
    when(() => bloc.close()).thenAnswer((_) async {});
    getIt.registerFactory<DropsBloc>(() => bloc);
    CoinsService.instance.balanceNotifier.value = 100;
  });

  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  const DropUnlock ownedA = DropUnlock(wallId: 'A', weekKey: '2026-W42', url: 'https://full.test/A.jpg');
  const DropUnlock ownedB = DropUnlock(wallId: 'B', weekKey: '2026-W42', url: 'https://full.test/B.jpg');

  DropsState loaded(DropEntity? drop, {Map<String, DropUnlock> unlocked = const {}}) =>
      DropsState(status: LoadStatus.success, now: DateTime.now(), drop: drop, unlocked: unlocked);

  Future<void> openPreview(
    WidgetTester tester,
    DropsState state, {
    String wallId = 'A',
    StreamController<DropsState>? states,
    _RouteRecorder? observer,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    whenListen(bloc, states?.stream ?? const Stream<DropsState>.empty(), initialState: state);
    await tester.pumpWidget(
      BlocProvider<DropsBloc>.value(
        value: bloc,
        child: MaterialApp(
          navigatorObservers: observer == null ? const <NavigatorObserver>[] : <NavigatorObserver>[observer],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          builder: (context, child) => StackRouterScope(controller: router, stateHash: 0, child: child!),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openDropPreview(context, wall: dropWall(wallId)),
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('launch'));
    await tester.pumpAndSettle();
  }

  testWidgets('rebuilding the preview route transition does not retain status listeners', (tester) async {
    final _RouteRecorder recorder = _RouteRecorder();
    await openPreview(tester, loaded(dropEntity()), observer: recorder);
    final PageRoute<dynamic> route = recorder.pushed!;
    final _TrackedAnimation animation = _TrackedAnimation();
    final BuildContext context = tester.element(find.byType(Navigator).first);
    for (int i = 0; i < 100; i++) {
      route.buildTransitions(context, animation, animation, const SizedBox());
    }
    expect(animation.statusListeners, 0);
  });

  group('DropPreviewRoutePage', () {
    Future<void> pumpRoute(WidgetTester tester, DropsState state, {String wallId = 'C'}) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      whenListen(bloc, const Stream<DropsState>.empty(), initialState: state);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StackRouterScope(
            controller: router,
            stateHash: 0,
            child: DropPreviewRoutePage(weekKey: '2026-W42', wallId: wallId),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('loads its requested week and shows the requested wall without an unlock', (tester) async {
      await pumpRoute(tester, loaded(dropEntity()));

      expect(find.text('by Ana · 3 of 4'), findsOneWidget);
      expect(find.text('Wall C'), findsOneWidget);
      final List<Object?> events = verify(() => bloc.add(captureAny())).captured;
      expect(events, <DropsEvent>[const DropsEvent.started(weekKey: '2026-W42')]);
      expect(CoinsService.instance.balanceNotifier.value, 100);
    });

    testWidgets('Open passes the creator uid when resolving a preview route', (tester) async {
      await pumpRoute(
        tester,
        loaded(
          dropEntity(),
          unlocked: {'C': const DropUnlock(wallId: 'C', weekKey: '2026-W42', url: 'https://full.test/C.jpg')},
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();

      final route = verify(() => router.push(captureAny())).captured.single as WallpaperDetailRoute;
      final entity = route.args!.entity! as PrismFeedItem;
      expect(entity.wallpaper.core.authorUid, 'uid-C');
    });

    testWidgets('waits for the week before constructing the preview pager', (tester) async {
      await pumpRoute(tester, DropsState.initial());

      expect(find.byType(PrismLoader), findsOneWidget);
      expect(find.byType(DropPreviewPage), findsNothing);
    });

    testWidgets('an unknown wall does not silently preview the first wall', (tester) async {
      await pumpRoute(tester, loaded(dropEntity()), wallId: 'missing');

      expect(find.text('This wallpaper is unavailable'), findsOneWidget);
      expect(find.byType(DropPreviewPage), findsNothing);
      verifyNever(() => bloc.add(const DropsEvent.unlockRequested(wallId: 'missing')));
    });

    testWidgets('a missing week gives an unavailable state', (tester) async {
      await pumpRoute(tester, loaded(null));

      expect(find.text('This wallpaper is unavailable'), findsOneWidget);
      expect(find.byType(DropPreviewPage), findsNothing);
    });

    testWidgets('load failures expose a retry that only reloads the week', (tester) async {
      await pumpRoute(tester, DropsState.initial().copyWith(status: LoadStatus.failure));

      expect(find.text("Couldn't load the Drop"), findsOneWidget);
      await tester.tap(find.text('Try again'));
      verify(() => bloc.add(const DropsEvent.refreshed())).called(1);
      verifyNever(() => bloc.add(const DropsEvent.unlockRequested()));
    });
  });

  group('DropPreviewPage', () {
    testWidgets('opens at the tapped wall with its place and title', (tester) async {
      await openPreview(tester, loaded(dropEntity()), wallId: 'C');

      expect(find.text('by Ana · 3 of 4'), findsOneWidget);
      expect(find.text('Wall C'), findsOneWidget);
      expect(find.text('Lock screen'), findsOneWidget);
      expect(find.text('Home screen'), findsOneWidget);
      expect(find.byType(Hero), findsNothing);
    });

    testWidgets('does nothing when there is no Drop', (tester) async {
      await openPreview(tester, loaded(null));

      expect(find.byType(DropPreviewPage), findsNothing);
    });

    testWidgets('swiping changes the place and the wall the buy button targets', (tester) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'signed-in-uid'
        ..loggedIn = true;
      await openPreview(tester, loaded(dropEntity()));
      expect(find.text('by Ana · 1 of 4'), findsOneWidget);

      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();

      expect(find.text('by Ana · 2 of 4'), findsOneWidget);
      expect(find.text('Wall B'), findsOneWidget);

      await tester.tap(find.text('Unlock for 30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unlock this wall for 30'));
      await tester.pumpAndSettle();

      verify(() => bloc.add(const DropsEvent.unlockRequested(wallId: 'B'))).called(1);
    });

    testWidgets('a guest who taps the buy button gets the sign-in sheet, not the unlock sheet', (tester) async {
      final Future<bool> Function(BuildContext) realSignIn = dropSignIn;
      addTearDown(() => dropSignIn = realSignIn);
      int signIns = 0;
      dropSignIn = (_) async {
        signIns++;
        return false;
      };
      await openPreview(tester, loaded(dropEntity()));

      await tester.tap(find.text('Unlock for 30'));
      await tester.pumpAndSettle();

      expect(signIns, 1);
      expect(find.text('Unlock this wall for 30'), findsNothing);
      verifyNever(() => bloc.add(const DropsEvent.unlockRequested(wallId: 'A')));
    });

    testWidgets('a live Drop shows the price and the countdown, a Pro user sees the Pro tag', (tester) async {
      app_state.prismUser.premium = true;
      await openPreview(tester, loaded(dropEntity()));

      expect(find.text('Unlock for 15'), findsOneWidget);
      expect(find.text('Pro price'), findsOneWidget);
      expect(find.textContaining('Ends in 5d'), findsOneWidget);
      expect(find.text('Last call'), findsNothing);
    });

    testWidgets('the last day turns the time tag to the warning tone', (tester) async {
      await openPreview(tester, loaded(dropEntity(endsIn: const Duration(hours: 5, minutes: 30))));

      final PrismTag tag = tester.widget<PrismTag>(
        find.ancestor(of: find.textContaining('Ends in 5h'), matching: find.byType(PrismTag)),
      );
      expect(tag.tone, PrismTone.warning);
    });

    testWidgets('an ended Drop has no buy button', (tester) async {
      await openPreview(tester, loaded(dropEntity(endsIn: const Duration(minutes: -5))));

      expect(find.text('This Drop has ended'), findsOneWidget);
      expect(find.textContaining('Unlock for'), findsNothing);
      expect(find.text('Open'), findsNothing);
    });

    testWidgets('an owned wall shows Owned and Open, and Open opens the wall', (tester) async {
      await openPreview(tester, loaded(dropEntity(), unlocked: {'B': ownedB}), wallId: 'B');

      expect(find.text('Owned'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.textContaining('Unlock for'), findsNothing);

      await tester.tap(find.text('Open'));
      await tester.pump();

      final route = verify(() => router.push(captureAny())).captured.single as WallpaperDetailRoute;
      expect(route.args!.entity!.id, 'B');
      expect((route.args!.entity! as PrismFeedItem).wallpaper.core.authorUid, 'uid-B');
      expect(route.args!.heroTag, isNotNull);
      expect(tester.widgetList<Hero>(find.byType(Hero)).map((hero) => hero.tag), contains(route.args!.heroTag));
    });

    testWidgets('the bar switches to Open when the wall is unlocked', (tester) async {
      final DropsState before = loaded(dropEntity());
      final StreamController<DropsState> states = StreamController<DropsState>.broadcast();
      addTearDown(states.close);
      await openPreview(tester, before, states: states);
      expect(find.text('Unlock for 30'), findsOneWidget);

      states.add(before.copyWith(unlocked: {'A': ownedA}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Open'), findsOneWidget);
      expect(find.textContaining('Unlock for'), findsNothing);
      expect(find.text('Owned'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('the close button has a tooltip and closes the page', (tester) async {
      await openPreview(tester, loaded(dropEntity()));

      expect(find.byTooltip('Close preview'), findsOneWidget);
      await tester.tap(find.byTooltip('Close preview'));
      await tester.pumpAndSettle();

      expect(find.byType(DropPreviewPage), findsNothing);
    });

    testWidgets('has no save, set, share or download action', (tester) async {
      await openPreview(tester, loaded(dropEntity(), unlocked: {'B': ownedB}));
      final RegExp banned = RegExp(r'\b(download|set|save|share)\b', caseSensitive: false);

      final List<String> labels = <String>[
        for (final Text t in tester.widgetList<Text>(find.byType(Text))) t.data ?? t.textSpan?.toPlainText() ?? '',
        for (final Tooltip t in tester.widgetList<Tooltip>(find.byType(Tooltip))) t.message ?? '',
        for (final Semantics s in tester.widgetList<Semantics>(find.byType(Semantics)))
          '${s.properties.label ?? ''} ${s.properties.tooltip ?? ''}',
      ];

      expect(labels.where(banned.hasMatch), isEmpty);
      expect(find.byType(PopupMenuButton), findsNothing);
      expect(find.byType(IconButton), findsOneWidget);
      expect(find.byTooltip('Close preview'), findsOneWidget);
    });
  });

  testWidgets('time under another route is not preview dwell', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    // Drops what earlier tests buffered, or it would replay into this recorder.
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    final Stopwatch total = Stopwatch()..start();
    await openPreview(tester, loaded(dropEntity()));
    final int covered = await coverWithSheet(tester, find.byType(DropPreviewPage));
    await tester.pumpWidget(const SizedBox.shrink());
    final int? dwell = analytics.events
        .whereType<DropActionEvent>()
        .singleWhere((e) => e.action == 'preview_closed')
        .durationMs;
    expectDwellExcludes(dwell, coveredMs: covered, total: total);
  });
}
