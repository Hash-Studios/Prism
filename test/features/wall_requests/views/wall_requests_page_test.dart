import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/moods/biz/gallery_walls_cubit.dart';
import 'package:Prism/features/moods/views/pages/gallery_screen.dart';
import 'package:Prism/features/wall_requests/biz/wall_request_sheet_cubit.dart';
import 'package:Prism/features/wall_requests/biz/wall_requests_cubit.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/views/pages/wall_requests_page.dart';
import 'package:Prism/features/wall_requests/views/widgets/wall_request_row.dart';
import 'package:Prism/features/wall_requests/views/widgets/wall_request_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/fake_app_analytics.dart';

class _MockWallRequestsCubit extends MockCubit<WallRequestsState> implements WallRequestsCubit {}

class _MockGalleryCubit extends MockCubit<GalleryWallsState> implements GalleryWallsCubit {}

class _MockSheetCubit extends MockCubit<WallRequestSheetState> implements WallRequestSheetCubit {}

WallRequest _request({
  String id = 'r1',
  String text = 'dark minimal mountains',
  WallRequestStatus status = WallRequestStatus.open,
  String filledWallId = '',
  String filledWallThumb = '',
  WallRequestFiller? filledBy,
}) => WallRequest(
  id: id,
  text: text,
  tags: const <String>['Minimal'],
  voteCount: 4,
  status: status,
  createdAt: DateTime(2026, 10, 28),
  requesterName: 'Ana',
  requesterPhoto: '',
  mine: false,
  voted: false,
  hidden: false,
  filledWallId: filledWallId,
  filledWallThumb: filledWallThumb,
  filledBy: filledBy,
);

WallRequestsState _state({
  Map<WallRequestTab, WallRequestsTabState> tabs = const <WallRequestTab, WallRequestsTabState>{},
}) {
  return WallRequestsState(
    tabs: <WallRequestTab, WallRequestsTabState>{
      for (final WallRequestTab tab in WallRequestTab.values) tab: tabs[tab] ?? const WallRequestsTabLoading(),
    },
  );
}

void main() {
  late _MockWallRequestsCubit cubit;
  late StreamController<WallRequestsState> states;

  setUpAll(() {
    registerFallbackValue(WallRequestTab.top);
  });

  setUp(() {
    cubit = _MockWallRequestsCubit();
    states = StreamController<WallRequestsState>.broadcast();
    when(() => cubit.load(any())).thenAnswer((_) async {});
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  tearDown(() async {
    await states.close();
  });

  void stub(WallRequestsState state) {
    when(() => cubit.state).thenReturn(state);
    whenListen(cubit, states.stream, initialState: state);
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<WallRequestsCubit>.value(value: cubit, child: const WallRequestsPage()),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows the three tab labels', (tester) async {
    stub(_state());
    await pumpPage(tester);

    expect(find.text('Wall requests'), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Filled'), findsOneWidget);
  });

  testWidgets('the top tab loads once and lists its requests', (tester) async {
    stub(
      _state(
        tabs: <WallRequestTab, WallRequestsTabState>{
          WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[
            _request(id: 'a'),
            _request(id: 'b', text: 'neon city rain'),
          ]),
        },
      ),
    );
    await pumpPage(tester);

    verify(() => cubit.load(WallRequestTab.top)).called(1);
    expect(find.byType(WallRequestRow), findsNWidgets(2));
    expect(find.text('Dark minimal mountains'), findsOneWidget);
    expect(find.text('Neon city rain'), findsOneWidget);
  });

  testWidgets('a short list has its Request button in the list and no pinned bar, a long list pins it', (tester) async {
    Future<void> pumpTop(int rows) async {
      await tester.pumpWidget(const SizedBox());
      stub(
        _state(
          tabs: <WallRequestTab, WallRequestsTabState>{
            WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[
              for (int i = 0; i < rows; i++) _request(id: 'r$i', text: 'wall $i'),
            ]),
          },
        ),
      );
      await pumpPage(tester);
    }

    Widget? pinnedBar() => tester
        .widget<Scaffold>(find.descendant(of: find.byType(PrismPage), matching: find.byType(Scaffold)))
        .bottomNavigationBar;

    await pumpTop(2);
    expect(pinnedBar(), isNull);
    expect(find.text('Request a wall'), findsOneWidget);
    expect(find.text("Ask for the wall you can't find. Others can upvote it."), findsOneWidget);

    await pumpTop(4);
    expect(pinnedBar(), isNotNull);
    expect(find.text('Request a wall'), findsOneWidget);
    expect(find.text("Ask for the wall you can't find. Others can upvote it."), findsNothing);
  });

  testWidgets('a short list shows filled walls under it and See all opens the Filled tab', (tester) async {
    stub(
      _state(
        tabs: <WallRequestTab, WallRequestsTabState>{
          WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[_request()]),
          WallRequestTab.filled: WallRequestsTabLoaded(<WallRequest>[
            for (int i = 0; i < 8; i++)
              _request(
                id: 'f$i',
                status: WallRequestStatus.filled,
                filledWallId: 'w$i',
                filledWallThumb: 'https://example.com/$i.jpg',
              ),
          ]),
        },
      ),
    );
    await pumpPage(tester);
    await tester.scrollUntilVisible(find.text('See all'), 200, scrollable: find.byType(Scrollable).last);

    expect(find.text('Filled'), findsNWidgets(2));
    expect(find.byType(CachedNetworkImage, skipOffstage: false), findsNWidgets(6));
    await tester.tap(find.text('See all'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(WallRequestRow), findsAtLeastNWidgets(4));
  });

  testWidgets('a short list with no filled walls shows no extra section', (tester) async {
    stub(
      _state(
        tabs: <WallRequestTab, WallRequestsTabState>{
          WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[_request()]),
          WallRequestTab.filled: const WallRequestsTabLoaded(<WallRequest>[]),
        },
      ),
    );
    await pumpPage(tester);

    expect(find.text('See all'), findsNothing);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('switching to Filled loads it and shows the filled wall thumbnail', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final WallRequestsState initial = _state(
      tabs: <WallRequestTab, WallRequestsTabState>{
        WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[_request()]),
        WallRequestTab.filled: WallRequestsTabLoaded(<WallRequest>[
          _request(
            id: 'f1',
            text: 'forest cabin',
            status: WallRequestStatus.filled,
            filledWallId: 'wall-1',
            filledBy: WallRequestFiller.studio,
          ),
        ]),
      },
    );
    stub(initial);
    await pumpPage(tester);

    await tester.tap(find.text('Filled'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    verify(() => cubit.load(WallRequestTab.filled)).called(1);
    expect(find.text('Forest cabin'), findsOneWidget);
    expect(find.bySemanticsLabel('Open the wall'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('changing tab plays one selection haptic, tapping the same tab plays none', (tester) async {
    const MethodChannel channel = MethodChannel('prism/haptics');
    final List<String> played = <String>[];
    PrismHaptics.enabled = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      played.add(call.arguments as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    stub(_state());
    await pumpPage(tester);

    await tester.tap(find.text('Top'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(played, isEmpty);

    await tester.tap(find.text('New'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(played, <String>['selection']);
  });

  testWidgets('a failed tab shows a retry that loads it again', (tester) async {
    stub(_state(tabs: <WallRequestTab, WallRequestsTabState>{WallRequestTab.top: const WallRequestsTabFailed()}));
    await pumpPage(tester);

    expect(find.widgetWithText(GlintState, "Couldn't load requests"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();

    verify(() => cubit.load(WallRequestTab.top)).called(2);
  });

  for (final bool signsIn in <bool>[true, false]) {
    testWidgets(
      'closing the request sheet ${signsIn ? 'after a sign-in reloads every loaded list' : 'reloads nothing'}',
      (tester) async {
        final _MockSheetCubit sheet = _MockSheetCubit();
        whenListen(sheet, const Stream<WallRequestSheetState>.empty(), initialState: const WallRequestSheetEditing());
        when(() => sheet.close()).thenAnswer((_) async {});
        getIt.registerFactory<WallRequestSheetCubit>(() => sheet);
        addTearDown(() => getIt.unregister<WallRequestSheetCubit>());
        stub(
          _state(
            tabs: <WallRequestTab, WallRequestsTabState>{
              WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[_request()]),
            },
          ),
        );
        await pumpPage(tester);
        clearInteractions(cubit);

        await tester.tap(find.text('Request a wall'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        if (signsIn) {
          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'account'
            ..loggedIn = true;
        }
        Navigator.of(tester.element(find.byType(WallRequestSheetBody))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        for (final WallRequestTab tab in <WallRequestTab>[WallRequestTab.top, WallRequestTab.filled]) {
          signsIn ? verify(() => cubit.load(tab)).called(1) : verifyNever(() => cubit.load(tab));
        }
        verifyNever(() => cubit.load(WallRequestTab.newest));
      },
    );
  }

  testWidgets('a rejected row upvote shows the localized account-age error', (tester) async {
    app_state.prismUser.loggedIn = true;
    final WallRequest request = _request();
    final WallRequestsState loaded = _state(
      tabs: <WallRequestTab, WallRequestsTabState>{
        WallRequestTab.top: WallRequestsTabLoaded(<WallRequest>[request]),
      },
    );
    final List<String> messages = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (MethodCall call) async {
        if (call.method == 'showToast') messages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        return true;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
    });
    stub(loaded);
    when(() => cubit.toggleVote(request, WallRequestTab.top)).thenAnswer((_) async {
      states.add(WallRequestsState(tabs: loaded.tabs, error: WallRequestError.accountTooNew));
    });
    await pumpPage(tester);

    await tester.tap(find.byTooltip('Upvote'));
    await tester.pump();
    verify(() => cubit.toggleVote(request, WallRequestTab.top)).called(1);
    await tester.pump();

    expect(messages, <String>["Your account can request walls and vote once it's 10 days old."]);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('tapping a filled wall opens the real gallery route with its single logical id', (tester) async {
    app_state.prismUser.loggedIn = true;
    app_state.prismUser.id = 'user';
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final AppRouter router = AppRouter();
    final _MockGalleryCubit gallery = _MockGalleryCubit();
    when(() => cubit.close()).thenAnswer((_) async {});
    when(() => gallery.load(any())).thenAnswer((_) async {});
    when(() => gallery.close()).thenAnswer((_) async {});
    whenListen(gallery, const Stream<GalleryWallsState>.empty(), initialState: const GalleryWallsLoaded([]));
    stub(
      _state(
        tabs: <WallRequestTab, WallRequestsTabState>{
          WallRequestTab.filled: WallRequestsTabLoaded(<WallRequest>[
            _request(status: WallRequestStatus.filled, filledWallId: 'logical-wall-1'),
          ]),
        },
      ),
    );
    getIt.registerFactory<WallRequestsCubit>(() => cubit);
    getIt.registerFactory<GalleryWallsCubit>(() => gallery);
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      router.dispose();
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router.config(
          deepLinkBuilder: (_) => DeepLink(<PageRouteInfo>[WallRequestsRoute(tab: 'filled')]),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.bySemanticsLabel('Open the wall'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(router.current.name, GalleryRoute.name);
    final GalleryScreen screen = tester.widget<GalleryScreen>(find.byType(GalleryScreen));
    expect(screen.ids, 'logical-wall-1');
    expect(screen.source, 'request');
    verify(() => gallery.load(<String>['logical-wall-1'])).called(1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
