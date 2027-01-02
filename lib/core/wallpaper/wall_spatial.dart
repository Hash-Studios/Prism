/// How well a wall works as an iOS 26 Spatial Scene, read from `walls.spatial.tier`.
enum WallSpatialTier {
  /// The near and far parts split clearly. A strong 3D effect.
  great,

  /// Some split. A gentle 3D effect.
  ok,

  /// Too flat for a Spatial Scene.
  none;

  bool get suitsSpatialScene => this != none;

  /// Null for a missing or unknown value, which means the wall was not checked.
  static WallSpatialTier? parse(Object? value) {
    for (final tier in values) {
      if (tier.name == value) return tier;
    }
    return null;
  }
}

/// How the near plane of a Spatial depth map interacts with the Lock Screen clock box.
enum SpatialClockSafeTier {
  /// Top 75% of the clock box stays clear of near-plane foreground pixels.
  clear,

  /// Foreground layers cleanly near the bottom of the clock without crowding the digits.
  layered,

  /// Near-plane foreground crowds the top 75% of the clock box.
  crowded;

  static SpatialClockSafeTier? parse(Object? value) {
    for (final tier in values) {
      if (tier.name == value) return tier;
    }
    return null;
  }
}

/// Additive clock-zone depth evaluation from `walls.spatial.clockProfile`.
final class SpatialClockProfile {
  const SpatialClockProfile({
    required this.clockNearRatio,
    required this.clockEdgeOverlap,
    required this.fgThreshold,
    required this.clockSafeTier,
    required this.suggestedOffsetY,
  });

  final double clockNearRatio;
  final double clockEdgeOverlap;
  final double fgThreshold;
  final SpatialClockSafeTier clockSafeTier;
  final double suggestedOffsetY;

  static SpatialClockProfile? parse(Object? value) {
    if (value is! Map) return null;
    final SpatialClockSafeTier? tier = SpatialClockSafeTier.parse(value['clockSafeTier']);
    final double? nearRatio = _parseUnit(value['clockNearRatio']);
    final double? edgeOverlap = _parseUnit(value['clockEdgeOverlap']);
    final double? fgThreshold = _parseUnit(value['fgThreshold']);
    final double? offsetY = _parseSignedOffset(value['suggestedOffsetY']);
    if (tier == null || nearRatio == null || edgeOverlap == null || fgThreshold == null || offsetY == null) {
      return null;
    }
    return SpatialClockProfile(
      clockNearRatio: nearRatio,
      clockEdgeOverlap: edgeOverlap,
      fgThreshold: fgThreshold,
      clockSafeTier: tier,
      suggestedOffsetY: offsetY,
    );
  }

  static double? _parseUnit(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    return raw.toDouble().clamp(0.0, 1.0);
  }

  static double? _parseSignedOffset(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    return raw.toDouble().clamp(-0.5, 0.5);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'clockNearRatio': clockNearRatio,
    'clockEdgeOverlap': clockEdgeOverlap,
    'fgThreshold': fgThreshold,
    'clockSafeTier': clockSafeTier.name,
    'suggestedOffsetY': suggestedOffsetY,
  };

  @override
  bool operator ==(Object other) =>
      other is SpatialClockProfile &&
      other.clockNearRatio == clockNearRatio &&
      other.clockEdgeOverlap == clockEdgeOverlap &&
      other.fgThreshold == fgThreshold &&
      other.clockSafeTier == clockSafeTier &&
      other.suggestedOffsetY == suggestedOffsetY;

  @override
  int get hashCode => Object.hash(clockNearRatio, clockEdgeOverlap, fgThreshold, clockSafeTier, suggestedOffsetY);
}

/// `walls.spatial`: the tier, the URL of the wall's depth map, and optional clock-zone profile.
final class WallSpatial {
  const WallSpatial({required this.tier, this.mapUrl, this.clockProfile});

  final WallSpatialTier tier;

  /// Null when the stored value is not an https URL.
  final String? mapUrl;

  /// Additive clock-zone depth evaluation. Null on older documents written before clock awareness.
  final SpatialClockProfile? clockProfile;

  /// Null when [value] is not a map with a known tier.
  static WallSpatial? parse(Object? value) {
    if (value is! Map) return null;
    final WallSpatialTier? tier = WallSpatialTier.parse(value['tier']);
    if (tier == null) return null;
    final Object? map = value['map'];
    final Uri? uri = map is String ? Uri.tryParse(map) : null;
    final bool https = uri != null && uri.isScheme('https') && uri.host.isNotEmpty;
    return WallSpatial(
      tier: tier,
      mapUrl: https ? map as String? : null,
      clockProfile: SpatialClockProfile.parse(value['clockProfile']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'tier': tier.name,
    'map': ?mapUrl,
    if (clockProfile != null) 'clockProfile': clockProfile!.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is WallSpatial && other.tier == tier && other.mapUrl == mapUrl && other.clockProfile == clockProfile;

  @override
  int get hashCode => Object.hash(tier, mapUrl, clockProfile);
}
