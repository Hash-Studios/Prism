import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/lock_screen_composer/biz/bloc/lock_screen_composer_bloc.j.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/lock_screen_composer/domain/composed_save.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/data/readability_tips.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

final String _wall = File('assets/images/prism.webp').absolute.path;
const ValueKey<String> _setKey = ValueKey<String>('set-screen-set');

class _Client implements WallpaperClient {
  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async => const aw.WallpaperCapabilities(
    supportsStaticWallpaper: true,
    supportsHomeWallpaper: true,
    supportsLockWallpaper: true,
    supportsBothWallpapers: true,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records what a render starts from. The file it gives is a copy of the wall.
class _Repository implements WallpaperPositionRepository {
  final List<String> inputs = <String>[];
  final List<WallpaperPlacement> placements = <WallpaperPlacement>[];

  @override
  Future<PlacementSource> load(String url) async {
    inputs.add(url);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    return PlacementSource(image: recorder.endRecording().toImageSync(1, 1), dominantColor: const Color(0xFF000000));
  }

  @override
  Future<File> render(PlacementSource source, WallpaperPlacement placement, Size size, {bool lossless = false}) async {
    placements.add(placement);
    return File(_copy());
  }
}

String _copy() {
  final Directory folder = Directory.systemTemp.createTempSync('composer_');
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  return File(_wall).copySync('${folder.path}/placed.webp').path;
}

void main() {
  late LockScreenComposerBloc bloc;
  late _Repository repository;

  setUp(() {
    LockScreenComposerFlag.debugOverride = true;
    LockScreenComposerBloc.useIsolate = false;
    ReadabilityTips.useIsolate = false;
    app_state.prismUser = app_constants.createGuestPrismUser();
    bloc = LockScreenComposerBloc();
    repository = _Repository();
    getIt
      ..registerSingleton<LockScreenComposerBloc>(bloc)
      ..registerSingleton<WallpaperPositionRepository>(repository)
      ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    aw.AsyncWallpaper.debugSetClient(_Client());
  });

  tearDown(() async {
    aw.AsyncWallpaper.debugResetClient();
    LockScreenComposerFlag.debugOverride = null;
    LockScreenComposerBloc.useIsolate = true;
    ReadabilityTips.useIsolate = true;
    ReadabilityTips.instance.reset();
    await getIt.reset();
  });

  Future<void> until(WidgetTester tester, bool Function() done, String reason) async {
    for (int i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(done(), isTrue, reason: reason);
  }

  Future<void> pump(WidgetTester tester, Widget overlay) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: overlay,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<List<SetWallpaperChoice?>> openSet(WidgetTester tester, SetScreenRequest request) async {
    final List<SetWallpaperChoice?> results = <SetWallpaperChoice?>[];
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(await showSetScreen(context, request)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  bool ready() => bloc.state.assessment != null;

  Future<void> compose(WidgetTester tester, {double zoom = 1.1, ScrimStrength shade = ScrimStrength.soft}) async {
    bloc
      ..add(LockScreenComposerEvent.cropChanged(dx: 0.3, dy: 0.2, zoom: zoom))
      ..add(LockScreenComposerEvent.scrimChanged(strength: shade, depthAware: false));
    await until(tester, () => bloc.state.transform.scrimStrength == shade, 'the edits are in the state');
    await tester.pumpAndSettle();
  }

  testWidgets('a crop moves the wall and leaves the clock where it is', (tester) async {
    await pump(tester, ClockOverlay(link: _wall, file: true));
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    final Finder shade = find.byKey(const ValueKey<String>('lsc-scrim'));
    final Rect clock = tester.getRect(find.byType(LockPreviewLayer));

    final Finder picture = find.byType(ProgressiveWallpaperImage);
    final Rect before = tester.getRect(picture);

    await compose(tester, zoom: 1.18);

    expect(tester.getRect(picture).height, closeTo(before.height * 1.18, 0.5));
    expect(tester.getRect(picture).left, isNot(before.left));

    expect(tester.getRect(find.byType(LockPreviewLayer)), clock);
    expect(tester.getRect(shade), Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Both exports the lock edits also from the Home mock, and an issue never blocks Set', (tester) async {
    final List<WallpaperPlacement> applied = <WallpaperPlacement>[];
    final results = await openSet(
      tester,
      SetScreenRequest(
        url: _wall,
        onApplyFixes: (_, placement) async {
          applied.add(placement);
          return PlacedWallpaper(path: _copy(), placement: placement);
        },
      ),
    );
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    await tester.tap(find.text('Home screen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Both'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('lsc-scrim')), findsOneWidget);

    await tester.tap(find.byKey(_setKey));
    await until(tester, () => results.isNotEmpty, 'Set finishes');

    expect(applied.single, const WallpaperPlacement(dx: 0.3, dy: 0.2, zoom: 1.1, topScrimStrength: 0.28));
    expect(results.single?.target, WallpaperTarget.both);
    expect(results.single?.placed, isNotNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a failed render sets nothing and keeps the screen open for another try', (tester) async {
    bool fail = true;
    final results = await openSet(
      tester,
      SetScreenRequest(
        url: _wall,
        onApplyFixes: (_, placement) async =>
            fail ? throw StateError('render') : PlacedWallpaper(path: _copy(), placement: placement),
      ),
    );
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);

    await tester.tap(find.byKey(_setKey));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    expect(find.byType(ClockOverlay), findsOneWidget);

    fail = false;
    await tester.tap(find.byKey(_setKey));
    await until(tester, () => results.isNotEmpty, 'the second try works');
    expect(results.single?.placed, isNotNull);
    await tester.pump(const Duration(seconds: 10));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('after Adjust the edits are drawn over the placed wall', (tester) async {
    final String placed = _copy();
    final results = await openSet(
      tester,
      SetScreenRequest(
        url: _wall,
        onAdjust: (_) async => PlacedWallpaper(path: placed, placement: const WallpaperPlacement(zoom: 2)),
        onApplyFixes: (_, _) async => fail('the original must not be rendered again'),
      ),
    );
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();
    await until(tester, () => ready() && bloc.state.transform.isIdentity, 'the placed wall is checked afresh');
    await compose(tester);

    await tester.tap(find.byKey(_setKey));
    await until(tester, () => results.isNotEmpty, 'Set finishes');

    expect(repository.inputs, <String>[placed]);
    expect(repository.placements.single.zoom, 1.1);
    expect(results.single?.placed?.placement.zoom, 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('switching from Duo to Phone checks the wall', (tester) async {
    await pump(tester, ClockOverlay(link: _wall, file: true, duoReveal: true, allowDuo: true));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(ready(), isFalse);

    await tester.tap(find.text('Phone'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Save to Photos gets the edits, and a free account can save the standard shade', (tester) async {
    ComposedSave? composed;
    await pump(
      tester,
      ClockOverlay(
        link: _wall,
        file: true,
        saveAction: (label, _, save) {
          composed = save;
          return Text(label);
        },
      ),
    );
    await until(tester, ready, 'the wall is checked');
    expect(composed, isNull);
    await compose(tester);
    expect(composed?.placement, const WallpaperPlacement(dx: 0.3, dy: 0.2, zoom: 1.1, topScrimStrength: 0.28));
    expect(composed?.key, 'lsc_30_20_110_28');

    final DepthMapGrid depth = DepthMapGrid(
      pixels: Uint8List(100)..fillRange(50, 100, 240),
      width: 10,
      height: 10,
      fgThreshold: 0.5,
    );
    bloc
      ..add(LockScreenComposerEvent.depthMapHydrated(depth))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: true));
    await until(tester, () => bloc.state.transform.depthAwareScrim, 'the depth-aware shade is on');

    WallpaperPlacement? confirmed;
    composed!.confirm().then((placement) => confirmed = placement);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('lsc-pro-scrim-standard')));
    await until(tester, () => confirmed != null, 'the save goes on');
    expect(confirmed?.scrimSubject, isNull);
    expect(confirmed?.topScrimStrength, 0.28);
    expect(bloc.state.transform.depthAwareScrim, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
