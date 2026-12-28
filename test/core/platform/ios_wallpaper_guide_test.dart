import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every iPhone save after the guide says how to set the wallpaper.
const String savedWithNextStep = 'Saved to Photos. To set it, open it in Photos, tap Share, then Use as Wallpaper.';

void main() {
  final AppLocalizationsEn l10n = AppLocalizationsEn();
  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Builder(
          builder: (context) {
            captured = context;
            return const Scaffold();
          },
        ),
      ),
    );
    return captured;
  }

  setUp(() {
    IosWallpaperGuideSession.shown = false;
    IosWallpaperGuideSession.duoShown = false;
  });

  void platformTest(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  platformTest('shows three steps and an Open Photos button on iOS', TargetPlatform.iOS, (tester) async {
    final BuildContext context = await pumpHost(tester);

    unawaited(showIosSetWallpaperGuide(context));
    await tester.pumpAndSettle();

    expect(find.text('Open Photos.'), findsOneWidget);
    expect(find.text('Tap Share.'), findsOneWidget);
    expect(find.text('Tap Use as Wallpaper.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Open Photos'), findsOneWidget);
  });

  final String autoStep = l10n.coreDepthEffectAutoLongTip;
  final String menuStep = l10n.coreDepthEffectMenuShortTip;

  for (final (WallDepthTier tier, String step) in <(WallDepthTier, String)>[
    (WallDepthTier.auto, autoStep),
    (WallDepthTier.menu, menuStep),
  ]) {
    platformTest('a ${tier.name} Depth Effect wall adds a fourth step', TargetPlatform.iOS, (tester) async {
      final BuildContext context = await pumpHost(tester);

      unawaited(showIosSetWallpaperGuide(context, depthTier: tier));
      await tester.pumpAndSettle();

      expect(find.text('Tap Use as Wallpaper.'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text(step), findsOneWidget);
    });
  }

  for (final WallDepthTier? tier in <WallDepthTier?>[WallDepthTier.none, null]) {
    platformTest('a wall with tier ${tier?.name} keeps the three steps', TargetPlatform.iOS, (tester) async {
      final BuildContext context = await pumpHost(tester);

      unawaited(showIosSetWallpaperGuide(context, depthTier: tier));
      await tester.pumpAndSettle();

      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsNothing);
      expect(find.text(autoStep), findsNothing);
      expect(find.text(menuStep), findsNothing);
    });
  }

  platformTest('after the guide, the saved toast carries the Depth Effect step', TargetPlatform.iOS, (_) async {
    expect(savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.menu), l10n.coreWallpaperSavedPhotos);

    IosWallpaperGuideSession.shown = true;

    expect(
      savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.menu),
      l10n.coreWallpaperSavedWithTip(savedWithNextStep, l10n.coreDepthEffectMenuTip),
    );
    expect(
      savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.auto),
      l10n.coreWallpaperSavedWithTip(savedWithNextStep, l10n.coreDepthEffectAutoTip),
    );
    expect(savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.none), savedWithNextStep);
    expect(savedWallpaperMessage(l10n: l10n), savedWithNextStep);
  });

  platformTest('each guide turns on the steps for its own kind of wall', TargetPlatform.iOS, (_) async {
    IosWallpaperGuideSession.duoShown = true;

    expect(savedWallpaperMessage(l10n: l10n, duoReveal: true), savedWithNextStep);
    expect(savedWallpaperMessage(l10n: l10n), l10n.coreWallpaperSavedPhotos);
  });

  platformTest('a Duo wall omits Depth Effect and Spatial Scene tips in its saved toast', TargetPlatform.iOS, (
    _,
  ) async {
    IosWallpaperGuideSession.duoShown = true;

    expect(
      savedWallpaperMessage(
        l10n: l10n,
        duoReveal: true,
        depthTier: WallDepthTier.menu,
        spatialTier: WallSpatialTier.great,
      ),
      savedWithNextStep,
    );
  });

  platformTest('a Duo wall has no iOS steps on Android', TargetPlatform.android, (_) async {
    IosWallpaperGuideSession.duoShown = true;

    expect(
      savedWallpaperMessage(
        l10n: l10n,
        duoReveal: true,
        depthTier: WallDepthTier.menu,
        spatialTier: WallSpatialTier.great,
      ),
      l10n.coreWallpaperDownloadedPictures,
    );
  });

  platformTest('the saved message has no Depth Effect step on Android', TargetPlatform.android, (_) async {
    IosWallpaperGuideSession.shown = true;

    expect(savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.menu), l10n.coreWallpaperDownloadedPictures);
  });

  test('the Spatial Scene guide has three steps', () {
    expect(SpatialSceneGuideSheet.steps(l10n), <String>[
      'Save this wall to Photos.',
      'On the Lock Screen, touch and hold your screen. Tap the Add button, tap Photos, then select the photo.',
      'Tap the Spatial Scene button to turn the 3D effect on, then tap Add.',
    ]);
  });

  platformTest('after the guide, the saved toast carries the Spatial Scene step for a great wall', TargetPlatform.iOS, (
    _,
  ) async {
    expect(savedWallpaperMessage(l10n: l10n, spatialTier: WallSpatialTier.great), l10n.coreWallpaperSavedPhotos);

    IosWallpaperGuideSession.shown = true;

    expect(
      savedWallpaperMessage(l10n: l10n, spatialTier: WallSpatialTier.great),
      l10n.coreWallpaperSavedWithTip(savedWithNextStep, l10n.coreSpatialSceneTip),
    );
    expect(savedWallpaperMessage(l10n: l10n, spatialTier: WallSpatialTier.none), savedWithNextStep);
    expect(savedWallpaperMessage(l10n: l10n), savedWithNextStep);
  });

  platformTest('the saved message has no Spatial Scene step on Android', TargetPlatform.android, (_) async {
    IosWallpaperGuideSession.shown = true;

    expect(savedWallpaperMessage(l10n: l10n, spatialTier: WallSpatialTier.great), l10n.coreWallpaperDownloadedPictures);
  });

  platformTest('the Depth Effect tip wins over the Spatial Scene tip when a wall has both', TargetPlatform.iOS, (
    _,
  ) async {
    IosWallpaperGuideSession.shown = true;

    expect(
      savedWallpaperMessage(l10n: l10n, depthTier: WallDepthTier.menu, spatialTier: WallSpatialTier.great),
      l10n.coreWallpaperSavedWithTip(savedWithNextStep, l10n.coreDepthEffectMenuTip),
    );
  });

  platformTest('shows once per session', TargetPlatform.iOS, (tester) async {
    final BuildContext context = await pumpHost(tester);

    final Future<bool> first = showIosSetWallpaperGuide(context);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(IosWallpaperGuideSheet), findsNothing);
    expect(await first, isTrue);

    final Future<bool> second = showIosSetWallpaperGuide(context);
    await tester.pumpAndSettle();
    expect(find.byType(IosWallpaperGuideSheet), findsNothing);
    expect(await second, isFalse);
  });

  platformTest('does nothing on Android', TargetPlatform.android, (tester) async {
    final BuildContext context = await pumpHost(tester);

    unawaited(showIosSetWallpaperGuide(context));
    await tester.pumpAndSettle();
    expect(find.byType(IosWallpaperGuideSheet), findsNothing);
  });

  testWidgets('a denied Photos permission shows an Open settings action', (tester) async {
    final BuildContext context = await pumpHost(tester);

    showPhotosPermissionDenied(context);
    await tester.pump();

    expect(find.text('Open settings'), findsOneWidget);
  });

  test('only the denied code counts as a Photos permission problem', () {
    expect(isPhotosPermissionDenied('PHOTO_PERMISSION_DENIED'), isTrue);
    expect(isPhotosPermissionDenied('PHOTO_PERMISSION_RESTRICTED'), isFalse);
    expect(isPhotosPermissionDenied(null), isFalse);
  });

  platformTest(
    'does not open over another route, a hidden page, a held slot or a paywall, and stays available',
    TargetPlatform.iOS,
    (tester) async {
      addTearDown(StartupModalSlot.reset);
      final presenting = PaywallOrchestrator.instance.presenting as ValueNotifier<bool>;
      addTearDown(() => presenting.value = false);
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);
      final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, enabled, _) => TickerMode(
              enabled: enabled,
              child: Builder(
                builder: (inner) {
                  hostContext = inner;
                  return const Scaffold();
                },
              ),
            ),
          ),
        ),
      );

      unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('other')))));
      await tester.pumpAndSettle();
      expect(await showIosSetWallpaperGuide(hostContext), isFalse);
      expect(IosWallpaperGuideSession.shown, isFalse);
      nav.currentState!.pop();
      await tester.pumpAndSettle();

      visible.value = false;
      await tester.pump();
      expect(await showIosSetWallpaperGuide(hostContext), isFalse);
      expect(IosWallpaperGuideSession.shown, isFalse);
      visible.value = true;
      await tester.pump();

      final Completer<void> slot = Completer<void>();
      final Future<void> held = StartupModalSlot.holdWhile(() => slot.future);
      expect(await showIosSetWallpaperGuide(hostContext), isFalse);
      expect(IosWallpaperGuideSession.shown, isFalse);
      slot.complete();
      await held;

      presenting.value = true;
      expect(await showIosSetWallpaperGuide(hostContext), isFalse);
      expect(IosWallpaperGuideSession.shown, isFalse);
      presenting.value = false;

      final Future<bool> opened = showIosSetWallpaperGuide(hostContext);
      await tester.pumpAndSettle();
      expect(find.byType(IosWallpaperGuideSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(IosWallpaperGuideSheet))).pop();
      await tester.pumpAndSettle();
      expect(await opened, isTrue);
    },
  );

  platformTest('keeps the rating card from stacking while open, then lets a later moment ask', TargetPlatform.iOS, (
    tester,
  ) async {
    addTearDown(StartupModalSlot.reset);
    final BuildContext context = await pumpHost(tester);
    int reviewRequests = 0;
    final Map<String, Object?> store = <String, Object?>{
      RatePromptService.actionsKey: RatePromptService.minActions - 1,
    };
    final ratePrompt = RatePromptService(
      read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
      write: (String key, Object? value) async => store[key] = value,
      clock: () => DateTime.utc(2026, 3, 20),
      firstLaunchAt: () => DateTime.utc(2026, 3),
      sessionNumber: () => 4,
      appVersion: () => '3.4.0',
      isReviewAvailable: () async => true,
      requestReview: () async => reviewRequests += 1,
      wait: (_) async {},
      track: (AnalyticsEvent _) async {},
    );

    final Future<bool> guide = showIosSetWallpaperGuide(context);
    await tester.pumpAndSettle();

    await ratePrompt.maybePrompt(RatePromptTrigger.aiWallpaperSaved);
    expect(reviewRequests, 0);
    expect(StartupModalSlot.shown.value, isFalse);

    Navigator.of(tester.element(find.byType(IosWallpaperGuideSheet))).pop();
    await tester.pumpAndSettle();
    expect(await guide, isTrue);

    await ratePrompt.maybePrompt(RatePromptTrigger.aiWallpaperSaved);
    expect(reviewRequests, 1);
  });
}
