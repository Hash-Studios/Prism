import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/updates/app_update_host.dart';
import 'package:Prism/core/updates/code_push_updater.dart';
import 'package:Prism/core/updates/ota_update_controller.dart';
import 'package:Prism/core/updates/store_update_policy.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

const String _restartMessage = 'Close and reopen Prism to finish updating.';
const String _sheetMessage = 'A new version of Prism is available.';
const String _updateLabel = 'Update Prism';
const String _notNowLabel = 'Not now';
const MethodChannel _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
final List<String> _launchedUrls = <String>[];

void _mockUrlLauncher() {
  _launchedUrls.clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_urlLauncherChannel, (
    MethodCall call,
  ) async {
    final Object? url = (call.arguments as Map<Object?, Object?>?)?['url'];
    if (call.method == 'launch' && url is String) _launchedUrls.add(url);
    return true;
  });
}

class _NestedDashboard extends StatelessWidget {
  const _NestedDashboard({required this.controller, required this.storeUpdate});

  final OtaUpdateController controller;
  final StoreUpdate Function() storeUpdate;

  @override
  Widget build(BuildContext context) => AutoTabsRouter(
    routes: const <PageRouteInfo<Object?>>[HomeTabRoute()],
    builder: (context, child) => AppUpdateHost(controller: controller, storeUpdate: storeUpdate, child: child),
  );
}

class _NestedRouter extends AppRouter {
  _NestedRouter(this.controller, this.storeUpdate);

  final OtaUpdateController controller;
  final StoreUpdate Function() storeUpdate;

  // The app's account guard is not under test here.
  @override
  List<AutoRouteGuard> get guards => const <AutoRouteGuard>[];

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo(
        'Dashboard',
        builder: (_) => _NestedDashboard(controller: controller, storeUpdate: storeUpdate),
      ),
      children: <AutoRoute>[
        AutoRoute(
          path: 'home',
          initial: true,
          page: PageInfo(HomeTabRoute.name, builder: (_) => const AutoRouter()),
          children: <AutoRoute>[
            AutoRoute(
              path: '',
              initial: true,
              page: PageInfo('HomeRoot', builder: (_) => const Scaffold(body: Text('Home content'))),
            ),
            AutoRoute(
              path: 'detail',
              page: PageInfo('NestedDetail', builder: (_) => const Scaffold(body: Text('Nested detail'))),
            ),
          ],
        ),
      ],
    ),
  ];
}

class _FakeCodePushUpdater implements CodePushUpdater {
  int checkCalls = 0;
  int downloadCalls = 0;
  CodePushStatus checkStatus = CodePushStatus.upToDate;
  int? nextPatch;

  @override
  bool get isAvailable => true;

  @override
  Future<int?> currentPatchNumber() async => null;

  @override
  Future<int?> nextPatchNumber() async => nextPatch;

  @override
  Future<CodePushStatus> checkForUpdate() async {
    checkCalls++;
    return checkStatus;
  }

  @override
  Future<void> downloadUpdate() async {
    downloadCalls++;
  }
}

void main() {
  late _FakeCodePushUpdater updater;
  late SettingsLocalDataSource settings;
  late OtaUpdateController controller;
  late ValueNotifier<bool> paywall;
  late StoreUpdate storeUpdate;

  setUp(() {
    _mockUrlLauncher();
    StartupModalSlot.reset();
    updater = _FakeCodePushUpdater();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    controller = OtaUpdateController(
      updater: updater,
      settings: settings,
      analytics: FakeAppAnalytics(),
      release: () => (version: '3.14.0', build: '353'),
    );
    paywall = ValueNotifier<bool>(false);
    storeUpdate = StoreUpdate.none;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _urlLauncherChannel,
      null,
    );
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppUpdateHost(
          controller: controller,
          storeUpdate: () => storeUpdate,
          paywallPresenting: paywall,
          child: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );
  }

  testWidgets('defers launch OTA check past first-paint and cancels if unmounted early', (tester) async {
    await pumpApp(tester);
    await tester.pump();
    expect(updater.checkCalls, 0);

    await tester.pump(const Duration(seconds: 8));
    expect(updater.checkCalls, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(updater.checkCalls, 1);

    // Unmounting before the delay expires cancels the scheduled launch check.
    final _FakeCodePushUpdater secondUpdater = _FakeCodePushUpdater();
    final OtaUpdateController secondController = OtaUpdateController(
      updater: secondUpdater,
      settings: SettingsLocalDataSource(InMemoryLocalStore()),
      analytics: FakeAppAnalytics(),
      release: () => (version: '3.14.0', build: '353'),
    );
    // Without this, Flutter keeps the first host's State and the second host never starts a timer.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppUpdateHost(
          controller: secondController,
          storeUpdate: () => StoreUpdate.none,
          paywallPresenting: paywall,
          child: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    expect(secondUpdater.checkCalls, 0);
  });

  testWidgets('shows no toast for a downloaded patch', (tester) async {
    updater
      ..checkStatus = CodePushStatus.outdated
      ..nextPatch = 1;
    await pumpApp(tester);
    await tester.pump(AppUpdateHost.defaultLaunchCheckDelay);
    await tester.pumpAndSettle();

    expect(updater.downloadCalls, 1);
    expect(find.text(_restartMessage), findsNothing);
    expect(find.text(_sheetMessage), findsNothing);
  });

  testWidgets('waits while another route is on top', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();

    storeUpdate = StoreUpdate.suggested;
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsNothing);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsOneWidget);
    expect(find.text(_updateLabel), findsOneWidget);
  });

  testWidgets('waits while a sheet is on the root navigator', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final BuildContext context = tester.element(find.byType(AppUpdateHost));

    storeUpdate = StoreUpdate.suggested;
    unawaited(showPrismSheet<void>(context, builder: (_) => const Text('Root sheet')));
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsNothing);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsOneWidget);
    expect(find.text(_updateLabel), findsOneWidget);
  });

  testWidgets('waits while a route in the active tab router is on top', (tester) async {
    final router = _NestedRouter(controller, () => storeUpdate);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router.config(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    final StackRouter tabRouter = AutoRouter.of(tester.element(find.text('Home content')));

    storeUpdate = StoreUpdate.suggested;
    unawaited(tabRouter.push(const PageRouteInfo<void>('NestedDetail')));
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsNothing);

    tabRouter.pop();
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsOneWidget);
    router.dispose();
  });

  testWidgets('waits while a paywall is presenting', (tester) async {
    paywall.value = true;
    storeUpdate = StoreUpdate.suggested;
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsNothing);

    paywall.value = false;
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsOneWidget);
  });

  testWidgets('store update suggested shows the sheet once', (tester) async {
    storeUpdate = StoreUpdate.suggested;
    await pumpApp(tester);
    await tester.pumpAndSettle();

    expect(find.text(_sheetMessage), findsOneWidget);
    expect(find.text(_updateLabel), findsOneWidget);
    expect(find.text(_notNowLabel), findsOneWidget);
    expect(StartupModalSlot.shown.value, isTrue);

    await tester.tap(find.text(_notNowLabel));
    await tester.pumpAndSettle();
    expect(find.text(_sheetMessage), findsNothing);
  });

  testWidgets('store sheet respects the startup slot', (tester) async {
    StartupModalSlot.tryClaim();
    storeUpdate = StoreUpdate.suggested;
    await pumpApp(tester);
    await tester.pumpAndSettle();

    expect(find.text(_sheetMessage), findsNothing);
  });

  testWidgets('required and none store updates show no sheet', (tester) async {
    for (final StoreUpdate value in <StoreUpdate>[StoreUpdate.required, StoreUpdate.none]) {
      storeUpdate = value;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      expect(find.text(_sheetMessage), findsNothing);
      expect(find.text(_updateLabel), findsNothing);
      expect(StartupModalSlot.shown.value, isFalse);
    }
  });

  testWidgets('tapping Update Prism launches Play Store on Android', (tester) async {
    storeUpdate = StoreUpdate.suggested;
    await pumpApp(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text(_updateLabel));
    await tester.pumpAndSettle();

    expect(_launchedUrls, <String>[playStoreUrl]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('tapping Update Prism launches App Store on iOS', (tester) async {
    storeUpdate = StoreUpdate.suggested;
    await pumpApp(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text(_updateLabel));
    await tester.pumpAndSettle();

    expect(_launchedUrls, <String>[appStoreUrl]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
