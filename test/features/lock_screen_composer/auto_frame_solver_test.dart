import 'dart:typed_data';
import 'dart:ui' show Color, Size;

import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/domain/auto_frame_solver.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

ReadabilityFrame _frameWithBand({
  required int width,
  required int height,
  required double darkUntilFraction,
  int topRgb = 180,
  int bottomRgb = 20,
}) {
  final Uint8List rgba = Uint8List(width * height * 4);
  final int splitRow = (height * darkUntilFraction).floor();
  for (int y = 0; y < height; y++) {
    final int val = y < splitRow ? topRgb : bottomRgb;
    for (int x = 0; x < width; x++) {
      final int offset = (y * width + x) * 4;
      rgba[offset] = val;
      rgba[offset + 1] = val;
      rgba[offset + 2] = val;
      rgba[offset + 3] = 255;
    }
  }
  return ReadabilityFrame(rgba: rgba, width: width, height: height);
}

DepthMapGrid _depthWithSubjectStartingAt(int width, int height, double startFraction) {
  final Uint8List pixels = Uint8List(width * height);
  final int startRow = (height * startFraction).floor().clamp(0, height);
  for (int y = 0; y < height; y++) {
    final int val = y < startRow ? 18 : 238;
    for (int x = 0; x < width; x++) {
      pixels[y * width + x] = val;
    }
  }
  return DepthMapGrid(
    pixels: pixels,
    width: width,
    height: height,
    fgThreshold: ClockZoneEvaluator.computeFgThreshold(pixels),
  );
}

void main() {
  group('AutoFrameSolver', () {
    test('is strictly deterministic across repeated runs on identical input', () {
      final ReadabilityFrame frame = _frameWithBand(width: 108, height: 280, darkUntilFraction: 0.35);
      final DepthMapGrid depth = _depthWithSubjectStartingAt(108, 280, 0.22);
      final PlatformClockBox clockBox = PlatformClockBox.forPlatform(TargetPlatform.iOS);

      final AutoFrameProposal first = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: clockBox,
        frame: frame,
        depthMap: depth,
        wallDepthTier: WallDepthTier.menu,
      );
      final AutoFrameProposal second = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: clockBox,
        frame: frame,
        depthMap: depth,
        wallDepthTier: WallDepthTier.menu,
      );

      expect(first, second);
      expect(first.transform.zoom, lessThanOrEqualTo(maxAutoFrameZoom));
    });

    test('never exceeds the 1.18x zoom ceiling even when clearing requires shifting', () {
      final ReadabilityFrame frame = _frameWithBand(
        width: 108,
        height: 234,
        darkUntilFraction: 0.40,
        topRgb: 24,
        bottomRgb: 24,
      );
      // Subject sits over the lower half of the iOS top75 clock box (25%..28.5%): crowded at baseline, clearable within 1.18x.
      final DepthMapGrid clearableDepth = _depthWithSubjectStartingAt(108, 234, 0.25);
      final AutoFrameProposal clearable = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: frame,
        depthMap: clearableDepth,
        wallDepthTier: WallDepthTier.menu,
      );

      expect(clearable.before.spatialTier, SpatialClockSafeTier.crowded);
      expect(clearable.transform.zoom, lessThanOrEqualTo(maxAutoFrameZoom));
      expect(clearable.after.spatialTier, isNot(SpatialClockSafeTier.crowded));

      // Even when the subject sits very high (15%) on a tight wall, solver strictly refuses to zoom past 1.18x.
      final DepthMapGrid highDepth = _depthWithSubjectStartingAt(108, 234, 0.15);
      final AutoFrameProposal tight = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: frame,
        depthMap: highDepth,
        wallDepthTier: WallDepthTier.menu,
      );
      expect(tight.transform.zoom, lessThanOrEqualTo(maxAutoFrameZoom));
    });

    test('never recommends a dark top scrim on AMOLED #000000 or bright minimalist walls', () {
      final ReadabilityFrame amoled = _frameWithBand(
        width: 108,
        height: 234,
        darkUntilFraction: 1.0,
        topRgb: 0,
        bottomRgb: 0,
      );
      final DepthMapGrid crowdedDepth = _depthWithSubjectStartingAt(108, 234, 0.18);
      final AutoFrameProposal amoledProposal = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: amoled,
        depthMap: crowdedDepth,
        wallDepthTier: WallDepthTier.menu,
      );
      expect(amoledProposal.before.isAmoledDark, isTrue);
      expect(amoledProposal.transform.scrimStrength, ScrimStrength.off);

      final ReadabilityFrame brightMinimal = _frameWithBand(
        width: 108,
        height: 234,
        darkUntilFraction: 1.0,
        topRgb: 248,
        bottomRgb: 248,
      );
      final AutoFrameProposal brightProposal = AutoFrameSolver.solve(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        frame: brightMinimal,
      );
      expect(brightProposal.before.isBrightMinimalist, isTrue);
      expect(brightProposal.transform.scrimStrength, ScrimStrength.off);
      expect(brightProposal.hasChange, isFalse);
    });

    test('falls back to scrim-only when a uniform bright square wall cannot clear via <=1.18x zoom', () {
      final ReadabilityFrame uniformMidBright = _frameWithBand(
        width: 180,
        height: 180,
        darkUntilFraction: 1.0,
        topRgb: 175,
        bottomRgb: 175,
      );
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        frame: uniformMidBright,
        viewport: const Size(393, 852),
      );

      expect(proposal.transform.zoom, lessThanOrEqualTo(maxAutoFrameZoom));
      expect(proposal.scrimOnly, isTrue);
      expect(proposal.transform.scrimStrength, isNot(ScrimStrength.off));
      expect(proposal.transform.depthAwareScrim, isFalse);
      expect(proposal.after.readability, ClockReadabilityStatus.clear);
    });

    test('prefers depth-aware scrim when depth map is available and top shade is needed', () {
      final ReadabilityFrame uniformMidBright = _frameWithBand(
        width: 108,
        height: 234,
        darkUntilFraction: 1.0,
        topRgb: 175,
        bottomRgb: 175,
      );
      final DepthMapGrid depth = _depthWithSubjectStartingAt(108, 234, 0.55);
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: uniformMidBright,
        depthMap: depth,
        wallDepthTier: WallDepthTier.auto,
        clockTextColor: const Color(0xFFFFFFFF),
      );

      expect(proposal.transform.scrimStrength, isNot(ScrimStrength.off));
      expect(proposal.transform.depthAwareScrim, isTrue);
      expect(proposal.after.readability, ClockReadabilityStatus.clear);
    });

    test('uses the standard shade when the subject fills the whole clock zone', () {
      final ReadabilityFrame frame = _frameWithBand(
        width: 108,
        height: 234,
        darkUntilFraction: 1.0,
        topRgb: 175,
        bottomRgb: 175,
      );
      final Uint8List pixels = Uint8List(108 * 234)..fillRange(0, 108 * 187, 238);
      final DepthMapGrid depth = DepthMapGrid(
        pixels: pixels,
        width: 108,
        height: 234,
        fgThreshold: ClockZoneEvaluator.computeFgThreshold(pixels),
      );
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        frame: frame,
        depthMap: depth,
      );

      expect(proposal.after.readability, ClockReadabilityStatus.clear);
      expect(proposal.transform.scrimStrength, isNot(ScrimStrength.off));
      expect(proposal.transform.depthAwareScrim, isFalse);
    });

    test('the result of a shade still carries the server warning the shade does not fix', () {
      const WallSpatial spatial = WallSpatial(
        tier: WallSpatialTier.great,
        clockProfile: SpatialClockProfile(
          clockNearRatio: 0.65,
          clockEdgeOverlap: 0.9,
          fgThreshold: 0.55,
          clockSafeTier: SpatialClockSafeTier.crowded,
          suggestedOffsetY: -0.12,
        ),
      );
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: _frameWithBand(width: 108, height: 234, darkUntilFraction: 1.0, topRgb: 175),
        wallSpatial: spatial,
      );

      expect(proposal.scrimOnly, isTrue);
      expect(proposal.after.readability, ClockReadabilityStatus.clear);
      expect(proposal.after.spatialTier, SpatialClockSafeTier.crowded);
    });

    test('does not crop to escape a server warning it cannot measure without the depth map', () {
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        frame: _frameWithBand(width: 108, height: 234, darkUntilFraction: 1.0, topRgb: 20),
        wallSpatial: const WallSpatial(
          tier: WallSpatialTier.great,
          clockProfile: SpatialClockProfile(
            clockNearRatio: 0.65,
            clockEdgeOverlap: 0.9,
            fgThreshold: 0.55,
            clockSafeTier: SpatialClockSafeTier.crowded,
            suggestedOffsetY: -0.12,
          ),
        ),
      );

      expect(proposal.before.spatialTier, SpatialClockSafeTier.crowded);
      expect(proposal.hasChange, isFalse);
    });
  });
}
