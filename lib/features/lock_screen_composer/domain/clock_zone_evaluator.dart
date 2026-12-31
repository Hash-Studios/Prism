import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Rect, Size;

import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;

/// Highest top-75% mask overlap at which iOS turns Depth Effect on automatically (~0.0414).
const double depthTAuto = 0.2 * 70.0 / 338.0;

/// Highest top-75% mask overlap at which iOS lets the user enable Depth Effect in the menu (~0.2811).
const double depthTMenu = depthTAuto + 0.25 * (1.0 - depthTAuto);

/// Minimum overlap inside the clock box required for iOS Depth Effect to consider the subject touching the clock.
const double depthMinClockTouch = 0.002;

/// Minimum foreground share across the cropped screen required for iOS Depth Effect.
const double depthMinSubjectShare = 0.02;

/// Spatial near-plane thresholds over the top 75% and bottom 25% of the clock box.
const double spatialCrowdedThreshold = 0.24;
const double spatialLayeredTopMin = 0.04;
const double spatialLayeredEdgeMin = 0.08;

/// Top-zone luminance ceiling below which the wall is already dark / AMOLED safe.
const double amoledDarkMaxLuma = 0.16;

/// Bright minimalist wall threshold: native OS switches to dark clock text cleanly, so no dark scrim is forced.
const double brightMinimalistMinLuma = 0.85;
const double brightMinimalistMaxEdgeShare = 0.08;

/// Normalized height at which the Lock Screen top scrim has faded to nothing.
const double defaultScrimHeight = 0.42;

/// Share of the top scrim strength at normalized screen height [y]: full at the top, then a smooth fade to zero at
/// [defaultScrimHeight]. The clock check and the scrim painter both read it, so what is assessed is what is drawn.
double composerScrimFalloff(double y) {
  const double fadeStart = defaultScrimHeight * 0.55;
  final double t = ((y - fadeStart) / (defaultScrimHeight - fadeStart)).clamp(0.0, 1.0);
  return 1.0 - t * t * (3.0 - 2.0 * t);
}

/// Share of the top scrim that reaches a pixel with near-plane value [depth] when the subject is protected.
double composerSubjectShade(double depth, double fgThreshold) {
  final double t = ((depth - (fgThreshold - 0.08)) / 0.16).clamp(0.0, 1.0);
  return 1.0 - t * t * (3.0 - 2.0 * t) * 0.85;
}

/// Normalized Lock Screen clock box geometry for a given platform and viewport.
class PlatformClockBox {
  const PlatformClockBox({required this.clockRect, this.widgetRowRect});

  /// Normalized [0..1] screen rectangle covering the Lock Screen clock digits.
  final Rect clockRect;

  /// Optional iOS Lock Screen widget row rectangle (~34% to 44% height).
  final Rect? widgetRowRect;

  /// Builds the platform-accurate Lock Screen clock box, accounting for top safe inset on iOS.
  factory PlatformClockBox.forPlatform(
    TargetPlatform platform, {
    Size viewport = const Size(393, 852),
    double topSafeInset = 0,
    AndroidClockStyle androidStyle = AndroidClockStyle.standard,
  }) {
    if (platform == TargetPlatform.iOS) {
      final double safeShift = viewport.height > 0 && topSafeInset > 59
          ? ((topSafeInset - 59) / viewport.height).clamp(0.0, 0.04)
          : 0.0;
      const double left = 27.5 / 393.0;
      const double right = 365.5 / 393.0;
      final double top = (190.0 / 852.0 + safeShift).clamp(0.15, 0.35);
      final double bottom = (260.0 / 852.0 + safeShift).clamp(top + 0.05, 0.42);
      final double widgetTop = (bottom + 0.035).clamp(0.30, 0.42);
      final double widgetBottom = (widgetTop + 0.095).clamp(widgetTop + 0.05, 0.50);
      return PlatformClockBox(
        clockRect: Rect.fromLTRB(left, top, right, bottom),
        widgetRowRect: Rect.fromLTRB(0.10, widgetTop, 0.90, widgetBottom),
      );
    }
    return switch (androidStyle) {
      AndroidClockStyle.standard => const PlatformClockBox(clockRect: Rect.fromLTRB(0.10, 0.07, 0.90, 0.30)),
      AndroidClockStyle.compact => const PlatformClockBox(clockRect: Rect.fromLTRB(0.10, 0.05, 0.90, 0.18)),
    };
  }
}

/// Pure, isolate-safe evaluator combining local Readability, iOS Depth Effect bounds, and Spatial depth maps.
// ignore: avoid_classes_with_only_static_members
abstract final class ClockZoneEvaluator {
  /// Computes an Otsu midpoint foreground cutoff [0..1] from 8-bit grayscale depth pixels (bright is near).
  static double computeFgThreshold(Uint8List pixels) => _splitDepth(pixels) ?? 0.75;

  /// True when [pixels] have no separate near plane. The server calls such a map clear, whatever its brightness.
  static bool isFlatDepth(Uint8List pixels) => _splitDepth(pixels) == null;

  /// The Otsu midpoint between the far and near planes, or null for a flat map.
  static double? _splitDepth(Uint8List pixels) {
    final int total = pixels.length;
    if (total == 0) return null;
    final Int32List histogram = Int32List(256);
    for (int i = 0; i < total; i++) {
      histogram[pixels[i]]++;
    }
    double sum = 0;
    for (int i = 0; i < 256; i++) {
      sum += i * histogram[i];
    }
    final double mean = sum / total;
    double variance = 0;
    for (int i = 0; i < 256; i++) {
      final double diff = i - mean;
      variance += histogram[i] * diff * diff;
    }
    variance /= total;
    if (variance <= 0) return null;

    double bestBetween = -1;
    double bestFarMean = 0;
    double bestNearMean = 255;
    int farCount = 0;
    double farSum = 0;
    for (int t = 0; t < 255; t++) {
      farCount += histogram[t];
      farSum += t * histogram[t];
      final int nearCount = total - farCount;
      if (farCount == 0 || nearCount == 0) continue;
      final double farMean = farSum / farCount;
      final double nearMean = (sum - farSum) / nearCount;
      final double between = farCount * nearCount * (nearMean - farMean) * (nearMean - farMean) / (total * total);
      if (between > bestBetween) {
        bestBetween = between;
        bestFarMean = farMean;
        bestNearMean = nearMean;
      }
    }
    if ((bestNearMean - bestFarMean) / 255.0 < 0.12) return null;
    return (((bestFarMean + bestNearMean) / 2.0) / 255.0).clamp(0.1, 0.95);
  }

  /// Evaluates the active [transform] against the Lock Screen clock zone.
  static LockScreenAssessment evaluate({
    required TargetPlatform platform,
    required PlatformClockBox clockBox,
    required ComposerTransform transform,
    ReadabilityFrame? frame,
    DepthMapGrid? depthMap,
    WallDepthTier? wallDepthTier,
    WallSpatial? wallSpatial,
    Color? clockTextColor,
    Size viewport = const Size(393, 852),
  }) {
    final double screenAspect = viewport.height > 0 ? viewport.width / viewport.height : 393.0 / 852.0;

    // 1. Readability over clock box (accounting for crop transform + top scrim).
    final _ReadabilityMetrics readabilityMetrics = frame != null
        ? _evaluateReadability(
            frame: frame,
            depthMap: depthMap,
            clockBox: clockBox,
            transform: transform,
            clockTextColor: clockTextColor,
            screenAspect: screenAspect,
          )
        : const _ReadabilityMetrics(
            lowContrastShare: 0,
            edgeShare: 0,
            meanLuminance: 0.35,
            isAmoledDark: false,
            isBrightMinimalist: false,
            status: ClockReadabilityStatus.clear,
          );

    // 2. Depth map clock-zone metrics on the active crop.
    final _DepthMetrics? localDepth = depthMap != null
        ? _evaluateDepthGrid(depthMap: depthMap, clockBox: clockBox, transform: transform, screenAspect: screenAspect)
        : null;

    // 3. Spatial clock-zone tier (local depth map preferred, server clockProfile fallback before map hydrates).
    SpatialClockSafeTier? spatialTier;
    double? spatialNearRatio;
    if (localDepth != null) {
      spatialNearRatio = localDepth.top75NearRatio;
      spatialTier = _classifySpatialTier(localDepth.top75NearRatio, localDepth.bottom25NearRatio);
    } else if (wallSpatial?.clockProfile case final SpatialClockProfile profile?
        when _matchesServerProfile(platform, clockBox, transform, screenAspect)) {
      spatialNearRatio = profile.clockNearRatio;
      spatialTier = profile.clockSafeTier;
    }

    // 4. iOS Depth Effect classification (strictly omitted on Android and on depth-ineligible walls).
    DepthEffectStatus? depthStatus;
    double? depthOverlapTop75;
    final bool depthEligible =
        platform == TargetPlatform.iOS &&
        wallDepthTier != WallDepthTier.none &&
        (wallDepthTier != null || localDepth != null);
    if (depthEligible) {
      if (localDepth != null) {
        depthOverlapTop75 = localDepth.top75NearRatio;
        depthStatus = classifyDepthOverlap(
          top75Overlap: localDepth.top75NearRatio,
          bottom25Overlap: localDepth.bottom25NearRatio,
          subjectShare: localDepth.subjectShare,
        );
      } else if (wallDepthTier != null) {
        depthStatus = switch (wallDepthTier) {
          WallDepthTier.auto => DepthEffectStatus.auto,
          WallDepthTier.menu => DepthEffectStatus.menu,
          WallDepthTier.none => null,
        };
      }
    }

    // 5. Unified single-chip priority:
    //    1) Clock readability failure
    //    2) Spatial clock crowding
    //    3) Recoverable iOS Depth Effect
    //    4) All clear
    final LockScreenChipKind chipKind;
    if (readabilityMetrics.status == ClockReadabilityStatus.lowContrast) {
      chipKind = LockScreenChipKind.clockHardToRead;
    } else if (spatialTier == SpatialClockSafeTier.crowded) {
      chipKind = LockScreenChipKind.subjectCrowdsClock;
    } else if (platform == TargetPlatform.iOS && depthStatus != null && depthStatus != DepthEffectStatus.auto) {
      chipKind = LockScreenChipKind.shiftForDepth;
    } else {
      chipKind = LockScreenChipKind.ready;
    }

    return LockScreenAssessment(
      readability: readabilityMetrics.status,
      clockLowContrastShare: readabilityMetrics.lowContrastShare,
      clockEdgeShare: readabilityMetrics.edgeShare,
      topMeanLuminance: readabilityMetrics.meanLuminance,
      isAmoledDark: readabilityMetrics.isAmoledDark,
      isBrightMinimalist: readabilityMetrics.isBrightMinimalist,
      depthStatus: depthStatus,
      depthOverlapTop75: depthOverlapTop75,
      spatialTier: spatialTier,
      spatialClockNearRatio: spatialNearRatio,
      chipKind: chipKind,
    );
  }

  /// The server measures [SpatialClockProfile] on one iPhone clock box and an uncropped wall. It says nothing about
  /// another clock, another screen shape or another crop.
  static bool _matchesServerProfile(
    TargetPlatform platform,
    PlatformClockBox clockBox,
    ComposerTransform transform,
    double screenAspect,
  ) =>
      platform == TargetPlatform.iOS &&
      !transform.hasCropChange &&
      (screenAspect - 393.0 / 852.0).abs() < 0.02 &&
      (clockBox.clockRect.top - 190.0 / 852.0).abs() < 0.005 &&
      (clockBox.clockRect.bottom - 260.0 / 852.0).abs() < 0.005;

  /// Classifies iOS Depth Effect status against the decompiled `T_AUTO` (~0.041) and `T_MENU` (~0.281) bounds.
  static DepthEffectStatus classifyDepthOverlap({
    required double top75Overlap,
    required double bottom25Overlap,
    required double subjectShare,
  }) {
    final double clockMean = 0.75 * top75Overlap + 0.25 * bottom25Overlap;
    if (subjectShare <= depthMinSubjectShare || clockMean <= depthMinClockTouch) {
      return DepthEffectStatus.off;
    }
    if (top75Overlap <= depthTAuto) return DepthEffectStatus.auto;
    if (top75Overlap <= depthTMenu) return DepthEffectStatus.menu;
    return DepthEffectStatus.off;
  }

  static SpatialClockSafeTier _classifySpatialTier(double top75Near, double bottom25Near) {
    if (top75Near > spatialCrowdedThreshold) return SpatialClockSafeTier.crowded;
    if (top75Near >= spatialLayeredTopMin || bottom25Near >= spatialLayeredEdgeMin) {
      return SpatialClockSafeTier.layered;
    }
    return SpatialClockSafeTier.clear;
  }

  /// Maps a normalized screen point `(sx, sy)` into image UV coordinates through the active cover crop + zoom.
  static ({double u, double v}) screenToImageUv({
    required double sx,
    required double sy,
    required double imageAspect,
    required double screenAspect,
    required ComposerTransform transform,
  }) {
    final double baseVisW = screenAspect > imageAspect ? 1.0 : screenAspect / imageAspect;
    final double baseVisH = screenAspect > imageAspect ? imageAspect / screenAspect : 1.0;
    final double visW = (baseVisW / transform.zoom).clamp(0.05, 1.0);
    final double visH = (baseVisH / transform.zoom).clamp(0.05, 1.0);
    final double slackX = math.max(0.0, 1.0 - visW);
    final double slackY = math.max(0.0, 1.0 - visH);
    final double originU = slackX * (1.0 + transform.dx) / 2.0;
    final double originV = slackY * (1.0 + transform.dy) / 2.0;
    return (u: (originU + sx * visW).clamp(0.0, 1.0), v: (originV + sy * visH).clamp(0.0, 1.0));
  }

  static _ReadabilityMetrics _evaluateReadability({
    required ReadabilityFrame frame,
    required DepthMapGrid? depthMap,
    required PlatformClockBox clockBox,
    required ComposerTransform transform,
    required Color? clockTextColor,
    required double screenAspect,
  }) {
    final int width = frame.width;
    final int height = frame.height;
    if (width < 2 || height < 2 || frame.rgba.length < width * height * 4) {
      return const _ReadabilityMetrics(
        lowContrastShare: 0,
        edgeShare: 0,
        meanLuminance: 0.35,
        isAmoledDark: false,
        isBrightMinimalist: false,
        status: ClockReadabilityStatus.clear,
      );
    }

    final Uint8List rgba = frame.rgba;
    final double imageAspect = width / height;
    final double scrimOpacity = transform.scrimStrength.opacity;
    final bool useDepthMask = transform.depthAwareScrim && depthMap != null && scrimOpacity > 0;
    final double textLuminance = clockTextColor?.computeLuminance() ?? 1.0;
    final Rect clock = clockBox.clockRect;

    const int cols = 28;
    const int rows = 16;
    final Float32List sampleLuma = Float32List(cols * rows);
    double rawLumaSum = 0;
    int lowContrast = 0;
    int total = 0;

    for (int r = 0; r < rows; r++) {
      final double sy = clock.top + ((r + 0.5) / rows) * clock.height;
      final double grad = scrimOpacity > 0 ? composerScrimFalloff(sy) : 0.0;
      for (int c = 0; c < cols; c++) {
        final double sx = clock.left + ((c + 0.5) / cols) * clock.width;
        final ({double u, double v}) uv = screenToImageUv(
          sx: sx,
          sy: sy,
          imageAspect: imageAspect,
          screenAspect: screenAspect,
          transform: transform,
        );
        final int px = (uv.u * width).floor().clamp(0, width - 1);
        final int py = (uv.v * height).floor().clamp(0, height - 1);
        final int offset = (py * width + px) * 4;
        double rChan = rgba[offset] / 255.0;
        double gChan = rgba[offset + 1] / 255.0;
        double bChan = rgba[offset + 2] / 255.0;

        final double rawLuma = 0.2126 * rChan + 0.7152 * gChan + 0.0722 * bChan;
        rawLumaSum += rawLuma;

        if (scrimOpacity > 0 && grad > 0) {
          double fgMask = 1.0;
          if (useDepthMask) {
            final int dpx = (uv.u * depthMap.width).floor().clamp(0, depthMap.width - 1);
            final int dpy = (uv.v * depthMap.height).floor().clamp(0, depthMap.height - 1);
            final double depthVal = depthMap.pixels[dpy * depthMap.width + dpx] / 255.0;
            fgMask = composerSubjectShade(depthVal, depthMap.fgThreshold);
          }
          final double factor = 1.0 - (scrimOpacity * grad * fgMask).clamp(0.0, 0.9);
          rChan *= factor;
          gChan *= factor;
          bChan *= factor;
        }

        final double effLuma = 0.2126 * rChan + 0.7152 * gChan + 0.0722 * bChan;
        sampleLuma[r * cols + c] = effLuma;
        final double linear = 0.2126 * _toLinear(rChan) + 0.7152 * _toLinear(gChan) + 0.0722 * _toLinear(bChan);
        final double lighter = math.max(linear, textLuminance);
        final double darker = math.min(linear, textLuminance);
        if ((lighter + 0.05) / (darker + 0.05) < minContrast) lowContrast++;
        total++;
      }
    }

    int edges = 0;
    int edgeSamples = 0;
    for (int r = 0; r < rows - 1; r++) {
      for (int c = 0; c < cols - 1; c++) {
        final double base = sampleLuma[r * cols + c];
        final double step = (sampleLuma[r * cols + c + 1] - base).abs() + (sampleLuma[(r + 1) * cols + c] - base).abs();
        if (step > edgeStep) edges++;
        edgeSamples++;
      }
    }

    final double meanLuminance = total == 0 ? 0.0 : rawLumaSum / total;
    final double lowShare = total == 0 ? 0.0 : lowContrast / total;
    final double edgeShare = edgeSamples == 0 ? 0.0 : edges / edgeSamples;
    final bool isAmoledDark = meanLuminance <= amoledDarkMaxLuma;
    final bool isBrightMinimalist =
        meanLuminance >= brightMinimalistMinLuma && edgeShare <= brightMinimalistMaxEdgeShare;

    // Bright minimalist walls read cleanly with native dark OS clock glyphs; dark AMOLED walls read cleanly with white.
    final ClockReadabilityStatus status;
    if (isBrightMinimalist) {
      status = ClockReadabilityStatus.clear;
    } else if (isAmoledDark && textLuminance >= 0.5) {
      status = ClockReadabilityStatus.clear;
    } else if (lowShare > maxLowContrastShare || edgeShare > maxEdgeShare) {
      status = ClockReadabilityStatus.lowContrast;
    } else {
      status = ClockReadabilityStatus.clear;
    }

    return _ReadabilityMetrics(
      lowContrastShare: lowShare,
      edgeShare: edgeShare,
      meanLuminance: meanLuminance,
      isAmoledDark: isAmoledDark,
      isBrightMinimalist: isBrightMinimalist,
      status: status,
    );
  }

  static _DepthMetrics _evaluateDepthGrid({
    required DepthMapGrid depthMap,
    required PlatformClockBox clockBox,
    required ComposerTransform transform,
    required double screenAspect,
  }) {
    final int width = depthMap.width;
    final int height = depthMap.height;
    if (width <= 0 || height <= 0 || depthMap.pixels.length < width * height) {
      return const _DepthMetrics(top75NearRatio: 0, bottom25NearRatio: 0, subjectShare: 0);
    }
    final double imageAspect = width / height;
    final int cutoffByte = (depthMap.fgThreshold * 255.0).round().clamp(1, 255);
    final Rect clock = clockBox.clockRect;
    final double splitY = clock.top + 0.75 * clock.height;

    double sampleNear(double yStart, double yEnd, int cols, int rows) {
      int near = 0;
      final int total = cols * rows;
      for (int r = 0; r < rows; r++) {
        final double sy = yStart + ((r + 0.5) / rows) * (yEnd - yStart);
        for (int c = 0; c < cols; c++) {
          final double sx = clock.left + ((c + 0.5) / cols) * clock.width;
          final ({double u, double v}) uv = screenToImageUv(
            sx: sx,
            sy: sy,
            imageAspect: imageAspect,
            screenAspect: screenAspect,
            transform: transform,
          );
          final int px = (uv.u * width).floor().clamp(0, width - 1);
          final int py = (uv.v * height).floor().clamp(0, height - 1);
          if (depthMap.pixels[py * width + px] >= cutoffByte) near++;
        }
      }
      return near / total;
    }

    // Coarse full-screen foreground check for the iOS > 2% subject rule.
    int subjectHits = 0;
    const int fullCols = 16;
    const int fullRows = 24;
    for (int r = 0; r < fullRows; r++) {
      final double sy = (r + 0.5) / fullRows;
      for (int c = 0; c < fullCols; c++) {
        final double sx = (c + 0.5) / fullCols;
        final ({double u, double v}) uv = screenToImageUv(
          sx: sx,
          sy: sy,
          imageAspect: imageAspect,
          screenAspect: screenAspect,
          transform: transform,
        );
        final int px = (uv.u * width).floor().clamp(0, width - 1);
        final int py = (uv.v * height).floor().clamp(0, height - 1);
        if (depthMap.pixels[py * width + px] >= cutoffByte) subjectHits++;
      }
    }

    return _DepthMetrics(
      top75NearRatio: sampleNear(clock.top, splitY, 24, 12),
      bottom25NearRatio: sampleNear(splitY, clock.bottom, 24, 6),
      subjectShare: subjectHits / (fullCols * fullRows),
    );
  }

  static double _toLinear(double channel) =>
      channel <= 0.04045 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

class _ReadabilityMetrics {
  const _ReadabilityMetrics({
    required this.lowContrastShare,
    required this.edgeShare,
    required this.meanLuminance,
    required this.isAmoledDark,
    required this.isBrightMinimalist,
    required this.status,
  });

  final double lowContrastShare;
  final double edgeShare;
  final double meanLuminance;
  final bool isAmoledDark;
  final bool isBrightMinimalist;
  final ClockReadabilityStatus status;
}

class _DepthMetrics {
  const _DepthMetrics({required this.top75NearRatio, required this.bottom25NearRatio, required this.subjectShare});

  final double top75NearRatio;
  final double bottom25NearRatio;
  final double subjectShare;
}
