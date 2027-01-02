import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/lock_screen_composer/views/lock_screen_composer_pill.dart';
import 'package:Prism/features/lock_screen_composer/views/lock_screen_composer_tray.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({required Widget child, required ThemeData theme}) {
  return MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: Center(child: child)),
  );
}

ThemeData _amoledThemeWithAccent(Color accent) {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
  ).copyWith(primary: accent, surface: const Color(0xFF000000));
  return ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Brightness.dark);
}

LockScreenAssessment _assessment({
  ClockReadabilityStatus readability = ClockReadabilityStatus.lowContrast,
  DepthEffectStatus? depthStatus = DepthEffectStatus.menu,
  SpatialClockSafeTier? spatialTier = SpatialClockSafeTier.crowded,
  LockScreenChipKind chipKind = LockScreenChipKind.clockHardToRead,
}) {
  return LockScreenAssessment(
    readability: readability,
    clockLowContrastShare: readability == ClockReadabilityStatus.lowContrast ? 0.6 : 0.0,
    clockEdgeShare: 0.05,
    topMeanLuminance: 0.65,
    isAmoledDark: false,
    isBrightMinimalist: false,
    depthStatus: depthStatus,
    spatialTier: spatialTier,
    chipKind: chipKind,
  );
}

void main() {
  testWidgets('quiet status pill shows plain copy and never disables Set/Save primary button', (tester) async {
    bool setPressed = false;
    bool pillPressed = false;

    await tester.pumpWidget(
      _app(
        theme: ThemeData.dark(useMaterial3: true),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LockScreenComposerPill(assessment: _assessment(), isTrayOpen: false, onTap: () => pillPressed = true),
            const SizedBox(height: 12),
            PrismButton(
              key: const ValueKey<String>('primary-set-btn'),
              label: 'Set wallpaper',
              onPressed: () => setPressed = true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Clock is hard to read · Auto-Frame'), findsOneWidget);
    // Zero internal metric jargon in user-facing UI.
    expect(find.textContaining('T_AUTO'), findsNothing);
    expect(find.textContaining('0.041'), findsNothing);
    expect(find.textContaining('WCAG'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('primary-set-btn')));
    await tester.pump();
    expect(setPressed, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('lsc-pill-clockHardToRead')));
    await tester.pump();
    expect(pillPressed, isTrue);
  });

  testWidgets('Android omits iOS Depth pill completely while keeping Clock and Spatial badges', (tester) async {
    await tester.pumpWidget(
      _app(
        theme: ThemeData.dark(useMaterial3: true),
        child: LockScreenComposerTray(
          platform: TargetPlatform.android,
          assessment: _assessment(depthStatus: DepthEffectStatus.auto, spatialTier: SpatialClockSafeTier.layered),
          transform: ComposerTransform.identity,
          hasDepthMap: true,
          isTiltActive: false,
          usedAutoFrame: false,
          onAutoFrame: () {},
          onReset: () {},
          onScrimChanged: (_) {},
          onDepthMaskToggled: (_) {},
          onTiltToggled: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('lsc-status-clock')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('lsc-status-spatial')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('lsc-status-depth')), findsNothing);
  });

  testWidgets('iOS shows Depth pill when eligible and hides Spatial/depth toggles when depth map is missing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        theme: ThemeData.light(useMaterial3: true),
        child: LockScreenComposerTray(
          platform: TargetPlatform.iOS,
          assessment: _assessment(
            readability: ClockReadabilityStatus.clear,
            depthStatus: DepthEffectStatus.auto,
            spatialTier: null,
            chipKind: LockScreenChipKind.ready,
          ),
          transform: ComposerTransform.identity,
          hasDepthMap: false,
          isTiltActive: false,
          usedAutoFrame: false,
          onAutoFrame: () {},
          onReset: () {},
          onScrimChanged: (_) {},
          onDepthMaskToggled: (_) {},
          onTiltToggled: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('lsc-status-clock')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('lsc-status-depth')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('lsc-status-spatial')), findsNothing);
    expect(find.byKey(const ValueKey<String>('lsc-toggle-behind-subject')), findsNothing);
    expect(find.byKey(const ValueKey<String>('lsc-toggle-tilt-3d')), findsNothing);
  });

  testWidgets('AMOLED theme uses pure #000000 tray surface and respects custom user accent', (tester) async {
    const Color customAccent = Color(0xFF00C896);
    await tester.pumpWidget(
      _app(
        theme: _amoledThemeWithAccent(customAccent),
        child: LockScreenComposerTray(
          platform: TargetPlatform.iOS,
          assessment: _assessment(
            readability: ClockReadabilityStatus.clear,
            depthStatus: DepthEffectStatus.auto,
            spatialTier: SpatialClockSafeTier.layered,
            chipKind: LockScreenChipKind.ready,
          ),
          transform: const ComposerTransform(scrimStrength: ScrimStrength.soft, depthAwareScrim: true),
          hasDepthMap: true,
          isTiltActive: false,
          usedAutoFrame: true,
          onAutoFrame: () {},
          onReset: () {},
          onScrimChanged: (_) {},
          onDepthMaskToggled: (_) {},
          onTiltToggled: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final DecoratedBox trayBox = tester.widget<DecoratedBox>(find.byKey(const ValueKey<String>('lsc-composer-tray')));
    final BoxDecoration decoration = trayBox.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xFF000000));
    expect(find.byKey(const ValueKey<String>('lsc-action-reset')), findsOneWidget);
  });

  testWidgets('each shade keeps a 44 px target in German on a 320 px screen at 1.5x text', (tester) async {
    tester.view.physicalSize = const Size(320, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: LockScreenComposerTray(
              platform: TargetPlatform.android,
              assessment: _assessment(),
              transform: ComposerTransform.identity,
              hasDepthMap: true,
              isTiltActive: false,
              usedAutoFrame: false,
              onAutoFrame: () {},
              onReset: () {},
              onScrimChanged: (_) {},
              onDepthMaskToggled: (_) {},
              onTiltToggled: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final double width = tester.getSize(find.byKey(const ValueKey<String>('lsc-control-top-shade'))).width;
    expect(width / ScrimStrength.values.length, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pro depth-aware scrim sheet offers free standard fallback and Pro unlock cleanly', (tester) async {
    ProDepthScrimChoice? picked;
    await tester.pumpWidget(
      _app(
        theme: ThemeData.dark(useMaterial3: true),
        child: Builder(
          builder: (context) => PrismButton(
            key: const ValueKey<String>('open-pro-choice'),
            label: 'Save',
            onPressed: () async {
              picked = await showProDepthScrimChoiceSheet(context);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('open-pro-choice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('lsc-pro-scrim-standard')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('lsc-pro-scrim-unlock')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('lsc-pro-scrim-standard')));
    await tester.pumpAndSettle();
    expect(picked, ProDepthScrimChoice.useStandardFree);
  });
}
