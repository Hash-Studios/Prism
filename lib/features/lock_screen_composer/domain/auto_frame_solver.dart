import 'dart:ui' show Color, Size;

import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;

/// Hard zoom ceiling for Auto-Frame so 4K wallpaper detail is never degraded.
const double maxAutoFrameZoom = 1.18;

/// Deterministic local optimizer that finds the smallest crop shift and top scrim to make a Lock Screen clean.
// ignore: avoid_classes_with_only_static_members
abstract final class AutoFrameSolver {
  static const List<double> _zoomSteps = <double>[1.0, 1.09, maxAutoFrameZoom];
  static const List<double> _dySteps = <double>[-1.0, -0.8, -0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6, 0.8, 1.0];
  static const List<double> _dxSteps = <double>[-0.1, 0.0, 0.1];

  /// Keeps the depth-aware shade first when both shades make the clock readable.
  static const double _standardShadeCost = 1.0;

  /// Computes a deterministic [AutoFrameProposal] bounded by [maxAutoFrameZoom].
  static AutoFrameProposal solve({
    required TargetPlatform platform,
    required PlatformClockBox clockBox,
    ReadabilityFrame? frame,
    DepthMapGrid? depthMap,
    WallDepthTier? wallDepthTier,
    WallSpatial? wallSpatial,
    Color? clockTextColor,
    Size viewport = const Size(393, 852),
  }) {
    final LockScreenAssessment baseline = ClockZoneEvaluator.evaluate(
      platform: platform,
      clockBox: clockBox,
      transform: ComposerTransform.identity,
      frame: frame,
      depthMap: depthMap,
      wallDepthTier: wallDepthTier,
      wallSpatial: wallSpatial,
      clockTextColor: clockTextColor,
      viewport: viewport,
    );

    if (!baseline.hasIssue) {
      return AutoFrameProposal(transform: ComposerTransform.identity, before: baseline, after: baseline);
    }

    // Without a depth map the server profile covers only the uncropped wall, so no crop can be compared with it. The
    // search then looks at readability alone.
    final WallSpatial? searchSpatial = depthMap == null ? null : wallSpatial;
    LockScreenAssessment assess(ComposerTransform candidate) => ClockZoneEvaluator.evaluate(
      platform: platform,
      clockBox: clockBox,
      transform: candidate,
      frame: frame,
      depthMap: depthMap,
      wallDepthTier: wallDepthTier,
      wallSpatial: searchSpatial,
      clockTextColor: clockTextColor,
      viewport: viewport,
    );

    // Never force a dark top scrim onto already-dark AMOLED walls or bright minimalist pastel/white walls.
    final List<ScrimStrength> scrimOptions = baseline.isAmoledDark || baseline.isBrightMinimalist
        ? const <ScrimStrength>[ScrimStrength.off]
        : const <ScrimStrength>[ScrimStrength.off, ScrimStrength.soft, ScrimStrength.deep];

    ComposerTransform bestTransform = ComposerTransform.identity;
    LockScreenAssessment bestAssessment = baseline;
    double bestScore = _objective(assess(ComposerTransform.identity), ComposerTransform.identity, platform);

    void consider(ComposerTransform candidate, LockScreenAssessment assessment, {double extraCost = 0}) {
      final double score = _objective(assessment, candidate, platform) + extraCost;
      if (_isBetter(score, candidate, bestScore, bestTransform)) {
        bestScore = score;
        bestTransform = candidate;
        bestAssessment = assessment;
      }
    }

    // Search deterministic grid: zoom -> dy -> dx -> scrim.
    for (final double zoom in _zoomSteps) {
      final double clampedZoom = zoom.clamp(1.0, maxAutoFrameZoom);
      for (final double dy in _dySteps) {
        final List<double> dxCandidates = clampedZoom > 1.0 || _hasHorizontalSlack(frame, depthMap, viewport)
            ? _dxSteps
            : const <double>[0.0];
        for (final double dx in dxCandidates) {
          for (final ScrimStrength scrim in scrimOptions) {
            final ComposerTransform candidate = ComposerTransform(
              dx: dx,
              dy: dy,
              zoom: clampedZoom,
              scrimStrength: scrim,
              depthAwareScrim: depthMap != null && scrim != ScrimStrength.off,
            );
            final LockScreenAssessment assessment = assess(candidate);
            consider(candidate, assessment);
            // A subject behind the whole clock keeps the shade off it, so only the standard shade can help the clock.
            if (candidate.depthAwareScrim && assessment.readability == ClockReadabilityStatus.lowContrast) {
              final ComposerTransform standard = candidate.copyWith(depthAwareScrim: false);
              consider(standard, assess(standard), extraCost: _standardShadeCost);
            }
          }
        }
      }
    }

    final bool scrimOnly = !bestTransform.hasCropChange && bestTransform.scrimStrength != ScrimStrength.off;
    return AutoFrameProposal(transform: bestTransform, before: baseline, after: bestAssessment, scrimOnly: scrimOnly);
  }

  static bool _hasHorizontalSlack(ReadabilityFrame? frame, DepthMapGrid? depthMap, Size viewport) {
    final double screenAspect = viewport.height > 0 ? viewport.width / viewport.height : 393.0 / 852.0;
    final double? imageAspect = frame != null && frame.height > 0
        ? frame.width / frame.height
        : depthMap != null && depthMap.height > 0
        ? depthMap.width / depthMap.height
        : null;
    if (imageAspect == null) return false;
    return imageAspect > screenAspect + 0.02;
  }

  /// Lower score is better. Priority: readability > spatial clearance > iOS Depth auto > minimal composition change.
  static double _objective(LockScreenAssessment assessment, ComposerTransform transform, TargetPlatform platform) {
    double cost = 0.0;

    // 1. Clock legibility (highest priority on both platforms).
    if (assessment.readability == ClockReadabilityStatus.lowContrast) {
      cost += 100.0 + assessment.clockLowContrastShare * 50.0 + assessment.clockEdgeShare * 25.0;
    }

    // 2. Spatial clock clearance.
    switch (assessment.spatialTier) {
      case SpatialClockSafeTier.crowded:
        cost += 40.0 + ((assessment.spatialClockNearRatio ?? 0.3) - spatialCrowdedThreshold) * 40.0;
      case SpatialClockSafeTier.layered:
        cost -= 3.0;
      case SpatialClockSafeTier.clear:
        cost -= 1.5;
      case null:
        break;
    }

    // 3. iOS Depth Effect auto-enable band when wall is depth-eligible.
    if (platform == TargetPlatform.iOS) {
      switch (assessment.depthStatus) {
        case DepthEffectStatus.auto:
          cost -= 6.0;
        case DepthEffectStatus.menu:
          cost += 8.0;
        case DepthEffectStatus.off:
          cost += 20.0;
        case null:
          break;
      }
    }

    // 4. Composition preservation: prefer subtle shifts and zero zoom over aggressive crops.
    cost += transform.dy.abs() * 1.4 + transform.dx.abs() * 1.8 + (transform.zoom - 1.0) * 14.0;

    // 5. Prefer clean framing without scrim when possible; soft scrim before deep scrim.
    cost += switch (transform.scrimStrength) {
      ScrimStrength.off => 0.0,
      ScrimStrength.soft => 2.5,
      ScrimStrength.deep => 5.5,
    };

    return cost;
  }

  static bool _isBetter(double candidateScore, ComposerTransform candidate, double bestScore, ComposerTransform best) {
    if (candidateScore < bestScore - 1e-6) return true;
    if ((candidateScore - bestScore).abs() > 1e-6) return false;
    // Deterministic tie-breaker: lower zoom, smaller |dy|, smaller |dx|, lighter scrim.
    if ((candidate.zoom - best.zoom).abs() > 1e-6) return candidate.zoom < best.zoom;
    if ((candidate.dy.abs() - best.dy.abs()).abs() > 1e-6) return candidate.dy.abs() < best.dy.abs();
    if ((candidate.dx.abs() - best.dx.abs()).abs() > 1e-6) return candidate.dx.abs() < best.dx.abs();
    return candidate.scrimStrength.opacity < best.scrimStrength.opacity;
  }
}
