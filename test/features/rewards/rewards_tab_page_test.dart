import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/features/quests/biz/bloc/quests_bloc.j.dart';
import 'package:Prism/features/rewards/views/pages/rewards_page.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../quests/fake_quests_repository.dart';

class _TabsRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(
        'Shell',
        builder: (_) => const AutoTabsRouter(routes: <PageRouteInfo>[RewardsTabRoute(), HomeTabRoute()]),
      ),
      children: <AutoRoute>[
        AutoRoute(path: 'rewards', page: RewardsTabRoute.page),
        AutoRoute(
          path: 'home',
          page: PageInfo(HomeTabRoute.name, builder: (_) => const Text('Home tab')),
        ),
      ],
    ),
  ];
}

void main() {
  late _TabsRouter router;

  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
    router = _TabsRouter();
  });

  tearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

  Future<void> pumpTabs(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router.config(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> showTab(WidgetTester tester, int index) async {
    router.innerRouterOf<TabsRouter>('Shell')!.setActiveIndex(index);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('the Rewards tab has no back button', (tester) async {
    await pumpTabs(tester);

    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('Rewards'), findsOneWidget);
  });

  testWidgets('the Rewards tab stops drawing frames while another tab shows, and resumes when it returns', (
    tester,
  ) async {
    await pumpTabs(tester);
    expect(tester.binding.hasScheduledFrame, isTrue);

    await showTab(tester, 1);
    expect(find.text('Home tab'), findsOneWidget);
    expect(find.byType(RewardsPage, skipOffstage: false), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await showTab(tester, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('signing in from the Rewards tab SignInPrompt refreshes creator progress in place', (tester) async {
    final Future<bool> Function(BuildContext) previousSignIn = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = previousSignIn);
    final CoinsTestFirestore firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerFactory<QuestsBloc>(() => QuestsBloc(FakeQuestsRepository()));
    addTearDown(getIt.reset);
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    addTearDown(CoinsService.instance.resetSession);
    final String signedInUserId = backend.userId;
    app_state.prismUser = app_constants.createGuestPrismUser();
    final int readsBefore = firestore.userDocReads;
    signedInActionSignIn = (_) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = signedInUserId
        ..loggedIn = true;
      return true;
    };

    await pumpTabs(tester);
    expect(find.byType(SignInPrompt), findsOneWidget);
    expect(firestore.userDocReads, readsBefore);

    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SignInPrompt), findsNothing);
    expect(firestore.userDocReads, greaterThan(readsBefore));
  });
}
