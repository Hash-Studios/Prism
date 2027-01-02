import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/lock_screen_composer/biz/bloc/lock_screen_composer_bloc.j.dart';
import 'package:Prism/features/lock_screen_composer/data/composer_buffers.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/lock_screen_composer/domain/composed_save.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/data/readability_tips.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/spatial_tilt_view.dart';
import 'package:Prism/features/wallpaper_position/data/placement_renderer.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

final String _wall = File('assets/images/prism.webp').absolute.path;
const ValueKey<String> _setKey = ValueKey<String>('set-screen-set');

class _Client implements WallpaperClient {
  final List<aw.StaticWallpaperRequest> requests = <aw.StaticWallpaperRequest>[];
  bool lock = true;

  /// Holds the answer about what the phone can set.
  Future<void>? capabilitiesGate;

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    return aw.WallpaperOperationResult(status: aw.WallpaperOperationStatus.applied, requestedTarget: request.target);
  }

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async {
    await capabilitiesGate;
    return aw.WallpaperCapabilities(
      supportsStaticWallpaper: true,
      supportsHomeWallpaper: true,
      supportsLockWallpaper: lock,
      supportsBothWallpapers: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Keeps new events back while [held] is a list, like a queue that is still busy.
class _HeldBloc extends LockScreenComposerBloc {
  List<LockScreenComposerEvent>? held;

  @override
  void add(LockScreenComposerEvent event) => held == null ? super.add(event) : held!.add(event);
}

/// Records what a render starts from. The file it gives is a copy of the wall.
class _Repository implements WallpaperPositionRepository {
  final List<String> inputs = <String>[];
  final List<WallpaperPlacement> placements = <WallpaperPlacement>[];
  final List<String> files = <String>[];
  Future<void>? gate;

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
    await gate;
    files.add(_copy());
    return File(files.last);
  }
}

/// Keeps the events the screen adds.
class _RecordingBloc extends LockScreenComposerBloc {
  final List<LockScreenComposerEvent> events = <LockScreenComposerEvent>[];

  @override
  void add(LockScreenComposerEvent event) {
    events.add(event);
    super.add(event);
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
  late _Client client;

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
    aw.AsyncWallpaper.debugSetClient(client = _Client());
    WallpaperService.resetCapabilitiesCache();
  });

  tearDown(() async {
    aw.AsyncWallpaper.debugResetClient();
    WallpaperService.resetCapabilitiesCache();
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
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    expect(composed?.hasEdits, isFalse);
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

  final DepthMapGrid depthMap = DepthMapGrid(
    pixels: Uint8List(100)..fillRange(50, 100, 240),
    width: 10,
    height: 10,
    fgThreshold: 0.5,
  );

  const WallSpatial crowded = WallSpatial(
    tier: WallSpatialTier.great,
    mapUrl: 'https://img.test/depth.png',
    clockProfile: SpatialClockProfile(
      clockNearRatio: 0.9,
      clockEdgeOverlap: 0.9,
      fgThreshold: 0.5,
      clockSafeTier: SpatialClockSafeTier.crowded,
      suggestedOffsetY: 0,
    ),
  );

  /// The depth map is not in the cache and the network gives nothing.
  void mockCacheFolder(WidgetTester tester) {
    const MethodChannel paths = MethodChannel('plugins.flutter.io/path_provider');
    final String folder = File(_copy()).parent.path;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async => folder);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));
  }

  Future<void> shadeBehindSubject(WidgetTester tester) async {
    bloc
      ..add(LockScreenComposerEvent.depthMapHydrated(depthMap))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: true));
    await until(tester, () => bloc.state.transform.depthAwareScrim, 'the depth-aware shade is on');
    await tester.pumpAndSettle();
  }

  Future<List<SetWallpaperChoice?>> openLockSet(WidgetTester tester, SetScreenRequest request) async {
    final results = await openSet(tester, request);
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    return results;
  }

  Future<PlacedWallpaper?> place(BuildContext _, WallpaperPlacement placement) async =>
      PlacedWallpaper(path: _copy(), placement: placement, fromStudio: false);

  testWidgets('with the flag off the Set screen has no 3D toggle', (tester) async {
    LockScreenComposerFlag.debugOverride = false;
    await openSet(tester, SetScreenRequest(url: _wall, spatial: crowded, onApplyFixes: place));
    expect(find.text('3D'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    LockScreenComposerFlag.debugOverride = true;
    await openSet(tester, SetScreenRequest(url: _wall, spatial: crowded, onApplyFixes: place));
    expect(find.text('3D'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('composer edits do not count as a studio placement, and keep one that is there', (tester) async {
    for (final bool adjust in <bool>[false, true]) {
      final results = await openLockSet(
        tester,
        SetScreenRequest(
          url: _wall,
          onAdjust: (_) async => PlacedWallpaper(path: _copy(), placement: const WallpaperPlacement(zoom: 2)),
          onApplyFixes: place,
        ),
      );
      if (adjust) {
        await compose(tester);
        await tester.tap(find.text('Adjust'));
        await tester.pumpAndSettle();
        await until(tester, () => ready() && bloc.state.transform.isIdentity, 'the placed wall is checked afresh');
      }
      await compose(tester);
      await tester.tap(find.byKey(_setKey));
      await until(tester, () => results.isNotEmpty, 'Set finishes');
      expect(results.single?.placed?.fromStudio, adjust);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await getIt.unregister<LockScreenComposerBloc>();
      getIt.registerSingleton<LockScreenComposerBloc>(bloc = LockScreenComposerBloc());
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a target picked while the picture renders does not move the set', (tester) async {
    final Completer<void> gate = Completer<void>();
    final results = await openLockSet(
      tester,
      SetScreenRequest(
        url: _wall,
        onApplyFixes: (context, placement) async {
          await gate.future;
          return PlacedWallpaper(path: _copy(), placement: placement);
        },
      ),
    );
    await compose(tester);
    await tester.tap(find.byKey(_setKey));
    await tester.pump();
    await tester.tap(find.text('Home screen'));
    await tester.pump();
    gate.complete();
    await until(tester, () => results.isNotEmpty, 'Set finishes');
    expect(results.single?.target, WallpaperTarget.lock);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a local file sets on the target of the tap, and its rendered copy is deleted after', (tester) async {
    app_state.prismUser = profileUser(premium: true);
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    mockCacheFolder(tester);
    final Completer<void> gate = Completer<void>();
    repository.gate = gate.future;
    await pump(tester, Scaffold(body: ClockOverlay(link: _wall, file: true)));
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    await tester.tap(find.byKey(_setKey));
    await until(tester, () => repository.placements.isNotEmpty, 'the picture renders');
    await tester.tap(find.text('Home screen'));
    await tester.pump();
    gate.complete();
    await until(tester, () => client.requests.isNotEmpty, 'the wall is set');
    expect(client.requests.single.target, aw.WallpaperTarget.lock);
    final String rendered = client.requests.single.source.filePath!;
    expect(rendered, isNot(_wall));
    await until(tester, () => !File(rendered).existsSync(), 'the rendered copy is deleted');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a second tap on Set while the shade changes asks nothing and does not block the first', (tester) async {
    final results = await openLockSet(tester, SetScreenRequest(url: _wall, onApplyFixes: place));
    await shadeBehindSubject(tester);
    final Finder standard = find.byKey(const ValueKey<String>('lsc-pro-scrim-standard'));
    await tester.tap(find.byKey(_setKey));
    await tester.tap(find.byKey(_setKey), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(standard, findsOneWidget);

    // A real isolate gives no answer before [until] lets real time pass.
    LockScreenComposerBloc.useIsolate = true;
    await tester.tap(standard);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_setKey));
    await tester.pumpAndSettle();
    expect(standard, findsNothing);

    await until(tester, () => results.isNotEmpty, 'Set finishes');
    await tester.pumpAndSettle();
    expect(find.byType(ClockOverlay), findsNothing);
    expect(results.single?.placed?.placement.scrimSubject, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the standard shade goes on when the shade behind the subject is already off', (tester) async {
    final _RecordingBloc recording = _RecordingBloc();
    await getIt.unregister<LockScreenComposerBloc>();
    getIt.registerSingleton<LockScreenComposerBloc>(bloc = recording);
    final results = await openLockSet(tester, SetScreenRequest(url: _wall, onApplyFixes: place));
    await shadeBehindSubject(tester);
    await tester.tap(find.byKey(_setKey));
    await tester.pumpAndSettle();
    // A tap on Behind subject just before Set: its check ends only now.
    bloc.add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: false));
    await until(tester, () => !bloc.state.transform.depthAwareScrim, 'the late change is in the state');

    recording.events.clear();
    await tester.tap(find.byKey(const ValueKey<String>('lsc-pro-scrim-standard')));
    await until(tester, () => results.isNotEmpty, 'Set finishes');
    // The same shade again gives an equal state, which the bloc does not emit, so Set would wait for ever.
    expect(recording.events, const <LockScreenComposerEvent>[
      LockScreenComposerEvent.commitRecorded(commitType: 'set_lock'),
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a cancelled touch ends the comparison with the original', (tester) async {
    await openLockSet(tester, SetScreenRequest(url: _wall, onApplyFixes: place));
    await compose(tester);
    final Finder shade = find.byKey(const ValueKey<String>('lsc-scrim'));
    final TestGesture hold = await tester.startGesture(const Offset(400, 60));
    await tester.pump(const Duration(seconds: 1));
    await until(tester, () => shade.evaluate().isEmpty, 'the original shows');

    await hold.cancel();
    await until(tester, () => shade.evaluate().isNotEmpty, 'the edits show again');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('edits of one picture never show on the next while its check still waits', (tester) async {
    final _HeldBloc slow = _HeldBloc();
    await getIt.unregister<LockScreenComposerBloc>();
    getIt.registerSingleton<LockScreenComposerBloc>(bloc = slow);
    await pump(tester, ClockOverlay(link: _wall, file: true));
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the first picture is checked');
    await compose(tester);
    expect(find.byKey(const ValueKey<String>('lsc-scrim')), findsOneWidget);

    slow.held = <LockScreenComposerEvent>[];
    await pump(tester, ClockOverlay(link: _copy(), file: true));
    await until(tester, () => slow.held!.isNotEmpty, 'the second picture waits for its check');
    await tester.pumpAndSettle();
    expect(slow.state.transform.isIdentity, isFalse);
    expect(find.byKey(const ValueKey<String>('lsc-scrim')), findsNothing);

    final List<LockScreenComposerEvent> waiting = slow.held!;
    slow.held = null;
    waiting.forEach(slow.add);
    await until(tester, () => ready() && slow.state.transform.isIdentity, 'the second picture is checked');
    await compose(tester);
    expect(find.byKey(const ValueKey<String>('lsc-scrim')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Save right after the first edit saves that edit', (tester) async {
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
    LockScreenComposerBloc.useIsolate = true;
    bloc.add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft));
    WallpaperPlacement? confirmed;
    unawaited(composed!.confirm().then((placement) => confirmed = placement));
    await until(tester, () => confirmed != null, 'the save goes on');
    expect(confirmed?.topScrimStrength, 0.28);
    expect(composed?.hasEdits, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Set right after Reset sets the wall without the edits', (tester) async {
    final List<WallpaperPlacement> applied = <WallpaperPlacement>[];
    final results = await openLockSet(
      tester,
      SetScreenRequest(
        url: _wall,
        onApplyFixes: (context, placement) {
          applied.add(placement);
          return place(context, placement);
        },
      ),
    );
    await compose(tester);
    LockScreenComposerBloc.useIsolate = true;
    bloc.add(const LockScreenComposerEvent.resetTapped());
    await tester.tap(find.byKey(_setKey));
    await until(tester, () => results.isNotEmpty, 'Set finishes');
    expect(applied, isEmpty);
    expect(results.single?.placed, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('closing the preview cancels a Set that still waits for an edit', (tester) async {
    app_state.prismUser = profileUser(premium: true);
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => pushClockPreview(context, link: _wall, file: true),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    LockScreenComposerBloc.useIsolate = true;
    bloc.add(const LockScreenComposerEvent.resetTapped());
    await tester.tap(find.byKey(_setKey));
    await tester.tap(find.byTooltip('Close preview'));
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pumpAndSettle();
    expect(find.byType(ClockOverlay), findsNothing);
    expect(client.requests, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the icons tip waits while there are lock edits, because a fix would drop them', (tester) async {
    ReadabilityTips.budget = const Duration(minutes: 1);
    ReadabilityTips.analyzer = (_, {required platform, textColors = const <ReadabilityZone, Color>{}}) =>
        const <ReadabilityZone, ReadabilityResult>{
          ReadabilityZone.icons: ReadabilityResult(
            zone: ReadabilityZone.icons,
            lowContrastShare: 0,
            edgeShare: 0.9,
            fix: ReadabilityFixKind.blur,
          ),
        };
    addTearDown(() {
      ReadabilityTips.budget = const Duration(seconds: 2);
      ReadabilityTips.analyzer = analyzeReadability;
    });
    final Finder tip = find.byKey(const ValueKey<String>('readability-chip-icons'));
    // Its own file, so no cached analysis of an earlier test counts.
    await openLockSet(tester, SetScreenRequest(url: _copy(), onApplyFixes: place));
    await compose(tester);
    await tester.tap(find.text('Home screen'));
    await tester.pumpAndSettle();
    expect(tip, findsNothing);

    bloc.add(const LockScreenComposerEvent.resetTapped());
    await until(tester, () => tip.evaluate().isNotEmpty, 'the tip shows once the edits are gone');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a release after Reset ends the comparison', (tester) async {
    await pump(tester, ClockOverlay(link: _wall, file: true));
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    final TestGesture hold = await tester.startGesture(const Offset(200, 200));
    await tester.pump(const Duration(seconds: 1));
    expect(bloc.state.isComparingOriginal, isTrue);
    bloc.add(const LockScreenComposerEvent.resetTapped());
    await until(tester, () => bloc.state.transform.isIdentity, 'Reset is done');
    await hold.up();
    await tester.pumpAndSettle();
    expect(bloc.state.isComparingOriginal, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a rendered wall is not swapped for the plain one when the phone cannot set the target', (tester) async {
    app_state.prismUser = profileUser(premium: true);
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    final Completer<void> answer = Completer<void>();
    client
      ..lock = false
      ..capabilitiesGate = answer.future;
    await pump(tester, Scaffold(body: ClockOverlay(link: _wall, file: true)));
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();
    await until(tester, ready, 'the wall is checked');
    await compose(tester);
    await tester.tap(find.byKey(_setKey));
    await until(tester, () => repository.placements.isNotEmpty, 'the picture renders');
    answer.complete();
    await until(tester, () => repository.files.isNotEmpty, 'the picture is rendered');
    await until(tester, () => !File(repository.files.single).existsSync(), 'the rendered copy is deleted');
    await until(tester, () => !tester.widget<PrismButton>(find.byKey(_setKey)).loading, 'the screen is usable again');
    expect(find.byType(ClockOverlay), findsOneWidget);
    expect(client.requests, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a placed wall has no 3D view, because the depth map is of the uncropped wall', (tester) async {
    mockCacheFolder(tester);
    await openLockSet(
      tester,
      SetScreenRequest(
        url: _wall,
        spatial: crowded,
        onAdjust: (_) async => PlacedWallpaper(path: _copy(), placement: const WallpaperPlacement(zoom: 2)),
        onApplyFixes: place,
      ),
    );
    expect(find.text('3D'), findsOneWidget);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();
    expect(find.text('3D'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  /// Every wall has busy icons, so the Home mock offers a fix.
  void stubBusyIcons() {
    ReadabilityTips.analyzer = (_, {required platform, textColors = const <ReadabilityZone, Color>{}}) =>
        const <ReadabilityZone, ReadabilityResult>{
          ReadabilityZone.clock: ReadabilityResult(zone: ReadabilityZone.clock, lowContrastShare: 0, edgeShare: 0),
          ReadabilityZone.icons: ReadabilityResult(
            zone: ReadabilityZone.icons,
            lowContrastShare: 0,
            edgeShare: 0.9,
            fix: ReadabilityFixKind.blur,
          ),
        };
    addTearDown(() => ReadabilityTips.analyzer = analyzeReadability);
    ReadabilityTips.budget = const Duration(minutes: 1);
    addTearDown(() => ReadabilityTips.budget = const Duration(seconds: 2));
  }

  testWidgets('a depth map that turns out flat ends the 3D view, and the icons tip can show', (tester) async {
    mockCacheFolder(tester);
    stubBusyIcons();
    final Completer<ImageInfo> map = Completer<ImageInfo>();
    final Object key = await ResizeImage(
      CachedNetworkImageProvider(crowded.mapUrl!),
      width: composerDepthGridLongSide,
      height: composerDepthGridLongSide,
      policy: ResizeImagePolicy.fit,
    ).obtainKey(ImageConfiguration.empty);
    // An earlier test can still be loading the same map.
    imageCache
      ..clear()
      ..clearLiveImages();
    imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(map.future));
    addTearDown(imageCache.clear);
    await openSet(tester, SetScreenRequest(url: _wall, spatial: crowded, onApplyFixes: place));
    await until(tester, ready, 'the wall is checked');
    await tester.tap(find.text('3D'));
    await tester.pump();
    expect(find.byType(SpatialTiltView), findsOneWidget);

    await tester.runAsync(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFF808080), BlendMode.src);
      map.complete(ImageInfo(image: await recorder.endRecording().toImage(8, 8)));
    });
    await until(tester, () => find.text('3D').evaluate().isEmpty, 'a flat map has no 3D view');
    expect(find.byType(SpatialTiltView), findsNothing);
    await until(
      tester,
      () => find.byKey(const ValueKey<String>('readability-chip-icons')).evaluate().isNotEmpty,
      'the icons tip shows on the flat wall',
    );
    // The image cache keeps a clean-up timer.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a fixed picture has no 3D view, because the depth map is of the wall without the fix', (tester) async {
    mockCacheFolder(tester);
    stubBusyIcons();
    await pump(
      tester,
      ClockOverlay(
        link: _wall,
        file: true,
        spatial: crowded,
        spatialMapUrl: crowded.mapUrl,
        saveAction: (label, _, _) => Text(label),
      ),
    );
    await until(tester, ready, 'the wall is checked');
    expect(find.text('3D'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    final Finder chip = find.byKey(const ValueKey<String>('readability-chip-icons'));
    await until(tester, () => chip.evaluate().isNotEmpty, 'the icons tip shows');
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final Finder apply = find.byKey(const ValueKey<String>('readability-apply'));
    await until(tester, () => tester.widget<PrismButton>(apply).onPressed != null, 'the fix can be applied');
    await tester.tap(apply);
    await tester.pumpAndSettle();
    final Finder fixed = find.byKey(const ValueKey<String>('readability-fixed-preview'));
    await until(tester, () => fixed.evaluate().isNotEmpty, 'the fixed picture shows');
    expect(find.text('3D'), findsNothing);
    // The image cache keeps a clean-up timer.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a shade choice made for one picture does not save the next one', (tester) async {
    ComposedSave? composed;
    ClockOverlay preview(String link) => ClockOverlay(
      link: link,
      file: true,
      saveAction: (label, _, save) {
        composed = save;
        return Text(label);
      },
    );
    await pump(tester, preview(_wall));
    await until(tester, ready, 'the wall is checked');
    await shadeBehindSubject(tester);
    bool answered = false;
    WallpaperPlacement? confirmed;
    composed!.confirm().then((placement) {
      answered = true;
      confirmed = placement;
    });
    await tester.pumpAndSettle();

    await pump(tester, preview(_copy()));
    await until(tester, () => ready() && bloc.state.transform.isIdentity, 'the next picture is checked');
    await tester.tap(find.byKey(const ValueKey<String>('lsc-pro-scrim-standard')));
    await until(tester, () => answered, 'the save ends');
    expect(confirmed, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a reopened cropped copy is checked without the depth data of the whole wall', (tester) async {
    mockCacheFolder(tester);
    for (final (String name, bool cropped) in <(String, bool)>[
      ('wall', false),
      ('wall_lsc_30_20_110_28', true),
      ('wall_tint-ff8800-lsc_0_-20_100_0 (1)', true),
      ('wall_read-clock-dim', true),
    ]) {
      final String path = File(
        _copy(),
      ).renameSync('${Directory.systemTemp.createTempSync('named_').path}/$name.webp').path;
      addTearDown(() => File(path).parent.deleteSync(recursive: true));
      tester.view
        ..physicalSize = const Size(393, 852)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, ClockOverlay(link: path, file: true, spatial: crowded, spatialMapUrl: crowded.mapUrl));
      await until(tester, ready, '$name is checked');
      expect(find.text('3D'), cropped ? findsNothing : findsOneWidget, reason: name);
      expect(bloc.state.assessment?.spatialTier, cropped ? isNull : SpatialClockSafeTier.crowded, reason: name);
      await tester.pumpWidget(const SizedBox.shrink());
      await getIt.unregister<LockScreenComposerBloc>();
      getIt.registerSingleton<LockScreenComposerBloc>(bloc = LockScreenComposerBloc());
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the preview shows the same place of a wide, square and tall wall as the exported file', (tester) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const ComposerTransform crop = ComposerTransform(dx: 0.6, dy: -0.4, zoom: 1.15);
    for (final (int width, int height) in <(int, int)>[(900, 500), (700, 700), (400, 1200)]) {
      late String path;
      late Uint8List exported;
      await tester.runAsync(() async {
        // Red grows from left to right and green from top to bottom, so a colour names a place on the wall.
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        final Rect all = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
        ui.Canvas(recorder)
          ..drawRect(
            all,
            Paint()
              ..shader = ui.Gradient.linear(Offset.zero, all.topRight, <Color>[
                const Color(0xFF000000),
                const Color(0xFFFF0000),
              ]),
          )
          ..drawRect(
            all,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.linear(Offset.zero, all.bottomLeft, <Color>[
                const Color(0xFF000000),
                const Color(0xFF00FF00),
              ]),
          );
        final ui.Image wall = await recorder.endRecording().toImage(width, height);
        final ByteData png = (await wall.toByteData(format: ui.ImageByteFormat.png))!;
        path = '${File(_copy()).parent.path}/wall_$width.png';
        await File(path).writeAsBytes(png.buffer.asUint8List());
        final file = await renderPlacement(
          wall,
          WallpaperPlacement(dx: crop.dx, dy: crop.dy, zoom: crop.zoom),
          width: 393,
          height: 852,
          fillColor: const Color(0xFF000000),
          lossless: true,
        );
        final ui.Image image = (await (await ui.instantiateImageCodec(file.bytes)).getNextFrame()).image;
        exported = (await image.toByteData())!.buffer.asUint8List();
      });
      final GlobalKey screen = GlobalKey();
      await pump(
        tester,
        RepaintBoundary(
          key: screen,
          child: ClockOverlay(link: path, file: true),
        ),
      );
      await until(tester, ready, 'the wall is checked');
      bloc.add(LockScreenComposerEvent.cropChanged(dx: crop.dx, dy: crop.dy, zoom: crop.zoom));
      await until(tester, () => bloc.state.transform == crop, 'the crop is in the state');
      await tester.tapAt(const Offset(196, 480));
      await tester.pumpAndSettle();
      late Uint8List shown;
      await tester.runAsync(() async {
        final RenderRepaintBoundary boundary = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        shown = (await (await boundary.toImage()).toByteData())!.buffer.asUint8List();
      });
      for (final (int x, int y) in <(int, int)>[(20, 500), (196, 560), (372, 620)]) {
        final int i = (y * 393 + x) * 4;
        expect(shown[i], closeTo(exported[i], 4), reason: 'red of $width x $height at $x, $y');
        expect(shown[i + 1], closeTo(exported[i + 1], 4), reason: 'green of $width x $height at $x, $y');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await getIt.unregister<LockScreenComposerBloc>();
      getIt.registerSingleton<LockScreenComposerBloc>(bloc = LockScreenComposerBloc());
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
