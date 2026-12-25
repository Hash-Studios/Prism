import 'dart:async';

import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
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
}
