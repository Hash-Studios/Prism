import 'dart:typed_data';
import 'dart:ui' show Color, Size;

import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

ReadabilityFrame _solidFrame(int width, int height, int r, int g, int b) {
  final Uint8List rgba = Uint8List(width * height * 4);
  for (int i = 0; i < rgba.length; i += 4) {
    rgba[i] = r;
    rgba[i + 1] = g;
    rgba[i + 2] = b;
    rgba[i + 3] = 255;
  }
  return ReadabilityFrame(rgba: rgba, width: width, height: height);
}

DepthMapGrid _splitDepthGrid({
  required int width,
  required int height,
  required double foregroundStartFraction,
  int farValue = 20,
  int nearValue = 235,
}) {
  final Uint8List pixels = Uint8List(width * height);
  final int startRow = (height * foregroundStartFraction).floor().clamp(0, height);
  for (int y = 0; y < height; y++) {
    final int val = y < startRow ? farValue : nearValue;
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
  group('ClockZoneEvaluator Depth Effect boundaries (T_AUTO and T_MENU)', () {
    test('classifies T_AUTO (~0.0414) and T_MENU (~0.2811) boundaries accurately', () {
      expect(depthTAuto, closeTo(0.04142, 0.0002));
      expect(depthTMenu, closeTo(0.28107, 0.0002));

      expect(
        ClockZoneEvaluator.classifyDepthOverlap(top75Overlap: depthTAuto, bottom25Overlap: 0.4, subjectShare: 0.25),
        DepthEffectStatus.auto,
      );
      expect(
        ClockZoneEvaluator.classifyDepthOverlap(
          top75Overlap: depthTAuto + 0.001,
          bottom25Overlap: 0.4,
          subjectShare: 0.25,
        ),
        DepthEffectStatus.menu,
      );
      expect(
        ClockZoneEvaluator.classifyDepthOverlap(top75Overlap: depthTMenu, bottom25Overlap: 0.4, subjectShare: 0.25),
        DepthEffectStatus.menu,
      );
      expect(
        ClockZoneEvaluator.classifyDepthOverlap(
          top75Overlap: depthTMenu + 0.001,
          bottom25Overlap: 0.4,
          subjectShare: 0.25,
        ),
        DepthEffectStatus.off,
      );
    });

    test('returns off when subject share or clock touch is below minimum iOS thresholds', () {
      expect(
        ClockZoneEvaluator.classifyDepthOverlap(top75Overlap: 0.02, bottom25Overlap: 0.4, subjectShare: 0.015),
        DepthEffectStatus.off,
      );
      expect(
        ClockZoneEvaluator.classifyDepthOverlap(top75Overlap: 0.0, bottom25Overlap: 0.001, subjectShare: 0.3),
        DepthEffectStatus.off,
      );
    });
  });

  group('ClockZoneEvaluator platform, readability, and offline behavior', () {
    test('Android completely omits depthStatus even when wallDepthTier and depthMap are present', () {
      final DepthMapGrid depth = _splitDepthGrid(width: 108, height: 234, foregroundStartFraction: 0.29);
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 24, 24, 30),
        depthMap: depth,
        wallDepthTier: WallDepthTier.auto,
        wallSpatial: const WallSpatial(tier: WallSpatialTier.great, mapUrl: 'https://img.example/m.webp'),
      );
      expect(assessment.depthStatus, isNull);
      expect(assessment.depthOverlapTop75, isNull);
      expect(assessment.spatialTier, isNotNull);
    });

    test('iOS omits depthStatus when wallDepthTier is none (no valid foreground subject)', () {
      final DepthMapGrid depth = _splitDepthGrid(width: 108, height: 234, foregroundStartFraction: 0.29);
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 24, 24, 30),
        depthMap: depth,
        wallDepthTier: WallDepthTier.none,
      );
      expect(assessment.depthStatus, isNull);
    });

    test('degrades gracefully without depth map or server spatial metadata', () {
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 180, 180, 180),
        clockTextColor: const Color(0xFFFFFFFF),
      );
      expect(assessment.spatialTier, isNull);
      expect(assessment.depthStatus, isNull);
      expect(assessment.readability, ClockReadabilityStatus.lowContrast);
      expect(assessment.chipKind, LockScreenChipKind.clockHardToRead);
    });

    test('hydrates spatialTier immediately from server clockProfile before depth map downloads', () {
      const WallSpatial spatial = WallSpatial(
        tier: WallSpatialTier.great,
        mapUrl: 'https://img.example/m.webp',
        clockProfile: SpatialClockProfile(
          clockNearRatio: 0.65,
          clockEdgeOverlap: 0.9,
          fgThreshold: 0.55,
          clockSafeTier: SpatialClockSafeTier.crowded,
          suggestedOffsetY: -0.12,
        ),
      );
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 18, 20, 24),
        wallDepthTier: WallDepthTier.menu,
        wallSpatial: spatial,
      );
      expect(assessment.spatialTier, SpatialClockSafeTier.crowded);
      expect(assessment.depthStatus, DepthEffectStatus.menu);
      expect(assessment.chipKind, LockScreenChipKind.subjectCrowdsClock);
    });

    test('AMOLED pure black and bright minimalist walls evaluate as clear without forcing dark scrim', () {
      final LockScreenAssessment amoled = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 0, 0, 0),
        clockTextColor: const Color(0xFFFFFFFF),
      );
      expect(amoled.isAmoledDark, isTrue);
      expect(amoled.readability, ClockReadabilityStatus.clear);
      expect(amoled.chipKind, LockScreenChipKind.ready);

      final LockScreenAssessment brightMinimal = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.iOS,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.iOS),
        transform: ComposerTransform.identity,
        frame: _solidFrame(108, 234, 248, 248, 246),
        clockTextColor: const Color(0xFFFFFFFF),
      );
      expect(brightMinimal.isBrightMinimalist, isTrue);
      expect(brightMinimal.readability, ClockReadabilityStatus.clear);
      expect(brightMinimal.chipKind, LockScreenChipKind.ready);
    });

    test('applying a top scrim resolves mid-bright clock readability failure', () {
      final ReadabilityFrame midBright = _solidFrame(108, 234, 170, 170, 170);
      final LockScreenAssessment before = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        transform: ComposerTransform.identity,
        frame: midBright,
        clockTextColor: const Color(0xFFFFFFFF),
      );
      expect(before.readability, ClockReadabilityStatus.lowContrast);

      final LockScreenAssessment after = ClockZoneEvaluator.evaluate(
        platform: TargetPlatform.android,
        clockBox: PlatformClockBox.forPlatform(TargetPlatform.android),
        transform: const ComposerTransform(scrimStrength: ScrimStrength.deep),
        frame: midBright,
        clockTextColor: const Color(0xFFFFFFFF),
      );
      expect(after.readability, ClockReadabilityStatus.clear);
    });

    test('PlatformClockBox supports iOS widget row and Android compact clock style', () {
      final PlatformClockBox ios = PlatformClockBox.forPlatform(
        TargetPlatform.iOS,
        viewport: const Size(393, 852),
        topSafeInset: 68,
      );
      expect(ios.widgetRowRect, isNotNull);
      expect(ios.clockRect.top, greaterThan(190 / 852));

      final PlatformClockBox compact = PlatformClockBox.forPlatform(
        TargetPlatform.android,
        androidStyle: AndroidClockStyle.compact,
      );
      expect(compact.widgetRowRect, isNull);
      expect(compact.clockRect.bottom, lessThan(0.20));
    });
  });

  test('the server profile applies only to the iPhone clock and the uncropped wall it was measured on', () {
    SpatialClockSafeTier? tierFor(
      TargetPlatform platform, {
      ComposerTransform transform = ComposerTransform.identity,
      Size viewport = const Size(393, 852),
    }) => ClockZoneEvaluator.evaluate(
      platform: platform,
      clockBox: PlatformClockBox.forPlatform(platform, viewport: viewport),
      transform: transform,
      viewport: viewport,
      wallSpatial: const WallSpatial(
        tier: WallSpatialTier.great,
        clockProfile: SpatialClockProfile(
          clockNearRatio: 0.6,
          clockEdgeOverlap: 0.9,
          fgThreshold: 0.55,
          clockSafeTier: SpatialClockSafeTier.crowded,
          suggestedOffsetY: -0.12,
        ),
      ),
    ).spatialTier;

    expect(tierFor(TargetPlatform.iOS), SpatialClockSafeTier.crowded);
    expect(tierFor(TargetPlatform.android), isNull);
    expect(tierFor(TargetPlatform.iOS, transform: const ComposerTransform(zoom: 1.1)), isNull);
    expect(tierFor(TargetPlatform.iOS, viewport: const Size(375, 667)), isNull);
  });

  test('a flat depth map is flat at any brightness, and one with a subject is not', () {
    expect(ClockZoneEvaluator.isFlatDepth(Uint8List(400)..fillRange(0, 400, 240)), isTrue);
    expect(ClockZoneEvaluator.isFlatDepth(Uint8List(400)..fillRange(0, 400, 10)), isTrue);
    expect(ClockZoneEvaluator.isFlatDepth(Uint8List(400)..fillRange(0, 200, 240)), isFalse);
  });

  group('WallSpatial clockProfile additive parsing', () {
    test('parses legacy spatial payloads without clockProfile and new payloads with clockProfile', () {
      final WallSpatial? legacy = WallSpatial.parse(<String, Object?>{
        'tier': 'great',
        'map': 'https://img.example/spatial/v1/w.webp',
      });
      expect(legacy, isNotNull);
      expect(legacy!.clockProfile, isNull);

      final WallSpatial? modern = WallSpatial.parse(<String, Object?>{
        'tier': 'great',
        'map': 'https://img.example/spatial/v1/w.webp',
        'clockProfile': <String, Object?>{
          'clockNearRatio': 0.12,
          'clockEdgeOverlap': 0.45,
          'fgThreshold': 0.52,
          'clockSafeTier': 'layered',
          'suggestedOffsetY': -0.04,
        },
      });
      expect(modern, isNotNull);
      expect(modern!.clockProfile?.clockSafeTier, SpatialClockSafeTier.layered);
      expect(modern.clockProfile?.clockNearRatio, 0.12);
      expect(modern.clockProfile?.suggestedOffsetY, -0.04);
      expect(WallSpatial.parse(modern.toJson()), modern);
    });
  });
}
