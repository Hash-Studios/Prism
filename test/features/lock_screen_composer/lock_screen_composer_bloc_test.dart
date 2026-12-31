import 'dart:typed_data';
import 'dart:ui' show Color, Size;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/biz/bloc/lock_screen_composer_bloc.j.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

ReadabilityFrame _solidFrame(int r, int g, int b) {
  const int w = 108;
  const int h = 234;
  final Uint8List rgba = Uint8List(w * h * 4);
  for (int i = 0; i < rgba.length; i += 4) {
    rgba[i] = r;
    rgba[i + 1] = g;
    rgba[i + 2] = b;
    rgba[i + 3] = 255;
  }
  return ReadabilityFrame(rgba: rgba, width: w, height: h);
}

DepthMapGrid _depthGrid({required double startFraction}) {
  const int w = 108;
  const int h = 234;
  final Uint8List pixels = Uint8List(w * h);
  final int startRow = (h * startFraction).floor();
  for (int y = 0; y < h; y++) {
    final int val = y < startRow ? 20 : 235;
    for (int x = 0; x < w; x++) {
      pixels[y * w + x] = val;
    }
  }
  return DepthMapGrid(pixels: pixels, width: w, height: h, fgThreshold: ClockZoneEvaluator.computeFgThreshold(pixels));
}

void main() {
  setUp(() {
    LockScreenComposerBloc.useIsolate = false;
  });

  tearDown(() {
    LockScreenComposerBloc.useIsolate = true;
    LockScreenComposerFlag.debugOverride = null;
  });

  test('LockScreenComposerFlag defaults to false and honors debugOverride', () {
    expect(LockScreenComposerFlag.defaultEnabled, isFalse);
    expect(LockScreenComposerFlag.enabled, isFalse);
    LockScreenComposerFlag.debugOverride = true;
    expect(LockScreenComposerFlag.enabled, isTrue);
    LockScreenComposerFlag.debugOverride = false;
    expect(LockScreenComposerFlag.enabled, isFalse);
  });

  test('LockScreenComposerBloc hydrates progressively, applies Auto-Frame, and resets cleanly', () async {
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);

    bloc.add(
      LockScreenComposerEvent.started(
        wallId: 'wall_123',
        platform: TargetPlatform.iOS,
        viewport: const Size(393, 852),
        clockTextColor: const Color(0xFFFFFFFF),
        wallDepthTier: WallDepthTier.menu,
        wallSpatial: const WallSpatial(tier: WallSpatialTier.great, mapUrl: 'https://img.example/m.webp'),
        frame: _solidFrame(175, 175, 175),
      ),
    );
    await pumpEventQueue();

    expect(bloc.state.hydration, ComposerHydration.loadingDepth);
    expect(bloc.state.hasDepthMap, isFalse);
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.lowContrast);

    bloc.add(LockScreenComposerEvent.depthMapHydrated(_depthGrid(startFraction: 0.50)));
    await pumpEventQueue();

    expect(bloc.state.hydration, ComposerHydration.complete);
    expect(bloc.state.hasDepthMap, isTrue);
    expect(bloc.state.assessment?.spatialTier, SpatialClockSafeTier.clear);

    bloc.add(const LockScreenComposerEvent.autoFrameTapped());
    await pumpEventQueue();

    expect(bloc.state.usedAutoFrame, isTrue);
    expect(bloc.state.isTrayOpen, isTrue);
    expect(bloc.state.transform.scrimStrength, isNot(ScrimStrength.off));
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.clear);

    bloc.add(const LockScreenComposerEvent.compareOriginalChanged(true));
    await pumpEventQueue();
    expect(bloc.state.isComparingOriginal, isTrue);

    bloc.add(const LockScreenComposerEvent.tiltPreviewToggled(true));
    await pumpEventQueue();
    expect(bloc.state.isTiltActive, isTrue);

    bloc.add(const LockScreenComposerEvent.resetTapped());
    await pumpEventQueue();
    expect(bloc.state.transform, ComposerTransform.identity);
    expect(bloc.state.usedAutoFrame, isFalse);
    expect(bloc.state.isTiltActive, isFalse);
  });

  test('rapid events keep their order while evaluations run in the background', () async {
    LockScreenComposerBloc.useIsolate = true;
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);

    bloc
      ..add(
        LockScreenComposerEvent.started(
          platform: TargetPlatform.android,
          viewport: const Size(393, 852),
          wallSpatial: const WallSpatial(tier: WallSpatialTier.great, mapUrl: 'https://img.example/m.webp'),
          frame: _solidFrame(175, 175, 175),
        ),
      )
      ..add(LockScreenComposerEvent.depthMapHydrated(_depthGrid(startFraction: 0.5)))
      ..add(const LockScreenComposerEvent.cropChanged(dx: 0, dy: 0.4, zoom: 1.1))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: false))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.deep, depthAware: false))
      ..add(const LockScreenComposerEvent.trayToggled(open: true));
    final LockScreenComposerState last = await bloc.stream.firstWhere((state) => state.isTrayOpen);

    expect(last.hydration, ComposerHydration.complete);
    expect(last.assessment?.spatialTier, isNotNull);
    expect(last.transform, const ComposerTransform(dy: 0.4, zoom: 1.1, scrimStrength: ScrimStrength.deep));
  });

  test('quick taps on two shade controls keep both changes, in either order', () async {
    for (final bool strengthFirst in <bool>[true, false]) {
      final LockScreenComposerBloc bloc = LockScreenComposerBloc();
      addTearDown(bloc.close);
      const LockScreenComposerEvent deep = LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.deep);
      const LockScreenComposerEvent behind = LockScreenComposerEvent.scrimChanged(depthAware: true);
      bloc
        ..add(
          LockScreenComposerEvent.started(
            platform: TargetPlatform.android,
            viewport: const Size(393, 852),
            depthMap: _depthGrid(startFraction: 0.5),
          ),
        )
        ..add(strengthFirst ? deep : behind)
        ..add(strengthFirst ? behind : deep);
      await pumpEventQueue();

      expect(bloc.state.transform, const ComposerTransform(scrimStrength: ScrimStrength.deep, depthAwareScrim: true));
    }
  });

  test('the crowding warning stays when a shade already made the clock readable', () async {
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);
    final Uint8List near = Uint8List(108 * 234)..fillRange(0, 108 * 187, 235);
    bloc..add(
      LockScreenComposerEvent.started(
        platform: TargetPlatform.iOS,
        viewport: const Size(393, 852),
        frame: _solidFrame(175, 175, 175),
        depthMap: DepthMapGrid(pixels: near, width: 108, height: 234, fgThreshold: 0.5),
      ),
    );
    await pumpEventQueue();
    expect(bloc.state.proposal?.scrimOnly, isTrue);
    expect(bloc.state.assessment?.chipKind, LockScreenChipKind.addTopShade);

    bloc.add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.deep));
    await pumpEventQueue();
    bloc.add(LockScreenComposerEvent.filtersChanged(_solidFrame(175, 175, 175)));
    await pumpEventQueue();
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.clear);
    expect(bloc.state.assessment?.chipKind, LockScreenChipKind.subjectCrowdsClock);
  });

  test('a shade change is tracked as scrim and a Behind subject change as depth_mask', () async {
    final FakeAppAnalytics recorded = FakeAppAnalytics();
    AnalyticsRuntime.instance = recorded;
    addTearDown(AnalyticsRuntime.reset);
    // Events that earlier tests left in the queue arrive now.
    await pumpEventQueue();
    recorded.events.clear();
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);
    bloc
      ..add(
        LockScreenComposerEvent.started(
          platform: TargetPlatform.android,
          viewport: const Size(393, 852),
          depthMap: _depthGrid(startFraction: 0.5),
        ),
      )
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: false))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft, depthAware: true));
    await pumpEventQueue();

    expect(recorded.events.whereType<LscManualAdjustedEvent>().map((event) => event.control), <String>[
      'scrim',
      'depth_mask',
    ]);
  });

  test('a second quick tap on the same shade is still tracked as scrim', () async {
    final FakeAppAnalytics recorded = FakeAppAnalytics();
    AnalyticsRuntime.instance = recorded;
    addTearDown(AnalyticsRuntime.reset);
    await pumpEventQueue();
    recorded.events.clear();
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);
    bloc
      ..add(const LockScreenComposerEvent.started(platform: TargetPlatform.android, viewport: Size(393, 852)))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft))
      ..add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.soft));
    await pumpEventQueue();

    expect(recorded.events.whereType<LscManualAdjustedEvent>().map((event) => event.control), <String>[
      'scrim',
      'scrim',
    ]);
  });

  test('LockScreenComposerBloc re-evaluates readability on filtersChanged and cropChanged', () async {
    final LockScreenComposerBloc bloc = LockScreenComposerBloc();
    addTearDown(bloc.close);

    bloc.add(
      LockScreenComposerEvent.started(
        wallId: 'wall_456',
        platform: TargetPlatform.android,
        viewport: const Size(393, 852),
        frame: _solidFrame(20, 20, 20),
      ),
    );
    await pumpEventQueue();
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.clear);
    expect(bloc.state.hydration, ComposerHydration.localOnly);

    bloc.add(LockScreenComposerEvent.filtersChanged(_solidFrame(180, 180, 180)));
    await pumpEventQueue();
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.lowContrast);

    bloc.add(const LockScreenComposerEvent.scrimChanged(strength: ScrimStrength.deep, depthAware: false));
    await pumpEventQueue();
    expect(bloc.state.assessment?.readability, ClockReadabilityStatus.clear);

    bloc.add(const LockScreenComposerEvent.cropChanged(dx: 0.0, dy: -0.2, zoom: 1.1));
    await pumpEventQueue();
    expect(bloc.state.transform.dy, closeTo(-0.2, 0.001));
    expect(bloc.state.transform.zoom, closeTo(1.1, 0.001));

    bloc.add(const LockScreenComposerEvent.androidClockStyleChanged(AndroidClockStyle.compact));
    await pumpEventQueue();
    expect(bloc.state.androidClockStyle, AndroidClockStyle.compact);

    bloc.add(const LockScreenComposerEvent.commitRecorded(commitType: 'set_lock'));
    await pumpEventQueue();
  });
}
