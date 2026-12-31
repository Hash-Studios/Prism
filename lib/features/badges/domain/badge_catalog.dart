import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// How the app shows one badge. The server owns the rules and the coin rewards (`functions/src/badges.ts`).
class BadgeInfo {
  const BadgeInfo({required this.id, required this.icon});

  final String id;
  final IconData icon;

  String name(AppLocalizations l10n) => switch (id) {
    'challenge_winner' => l10n.challengeBadge,
    'week_warrior' => l10n.economyBadgeWeekWarrior,
    'streak_master' => l10n.economyBadgeStreakMaster,
    'creator' => l10n.economyBadgeCreator,
    'ai_artist' => l10n.economyBadgeAiArtist,
    'prism_veteran' => l10n.economyBadgePrismVeteran,
    'collector' => l10n.economyBadgeCollector,
    'art_curator' => l10n.economyBadgeArtCurator,
    'social_butterfly' => l10n.economyBadgeSocialButterfly,
    'profile_complete' => l10n.economyBadgeProfileComplete,
    'pixel_artist' => l10n.economyBadgePixelArtist,
    _ => l10n.economyBadge,
  };

  String description(AppLocalizations l10n) => switch (id) {
    'challenge_winner' => l10n.challengeBadgeDescription,
    'week_warrior' => l10n.economyBadgeWeekWarriorDescription,
    'streak_master' => l10n.economyBadgeStreakMasterDescription,
    'creator' => l10n.economyBadgeCreatorDescription,
    'ai_artist' => l10n.economyBadgeAiArtistDescription,
    'prism_veteran' => l10n.economyBadgePrismVeteranDescription,
    'collector' => l10n.economyBadgeCollectorDescription,
    'art_curator' => l10n.economyBadgeArtCuratorDescription,
    'social_butterfly' => l10n.economyBadgeSocialButterflyDescription,
    'profile_complete' => l10n.economyBadgeProfileCompleteDescription,
    'pixel_artist' => l10n.economyBadgePixelArtistDescription,
    _ => l10n.economyBadgeDescription,
  };
}

const List<BadgeInfo> badgeCatalog = <BadgeInfo>[
  BadgeInfo(id: 'challenge_winner', icon: PrismIcons.emojiEvents),
  BadgeInfo(id: 'week_warrior', icon: PrismIcons.localFireDepartmentFilled),
  BadgeInfo(id: 'streak_master', icon: PrismIcons.whatshot),
  BadgeInfo(id: 'creator', icon: PrismIcons.brush),
  BadgeInfo(id: 'ai_artist', icon: PrismIcons.autoAwesome),
  BadgeInfo(id: 'prism_veteran', icon: PrismIcons.militaryTech),
  BadgeInfo(id: 'collector', icon: PrismIcons.favoriteFilled),
  BadgeInfo(id: 'art_curator', icon: PrismIcons.collections),
  BadgeInfo(id: 'social_butterfly', icon: PrismIcons.group),
  BadgeInfo(id: 'profile_complete', icon: PrismIcons.verifiedFilled),
  BadgeInfo(id: 'pixel_artist', icon: PrismIcons.gridOn),
];

/// The catalog entry for [id], or null for a badge this app version does not know.
BadgeInfo? badgeInfo(String id) {
  for (final BadgeInfo info in badgeCatalog) {
    if (info.id == id) return info;
  }
  return null;
}

/// The badges the Rewards list shows. While Prism Place is off, `pixel_artist` stays hidden unless the user already
/// holds it, so nobody sees a badge for a feature they cannot reach. [badgeInfo] still knows every badge.
List<BadgeInfo> visibleBadges(Iterable<String> earnedIds) {
  final Set<String> earned = earnedIds.toSet();
  return badgeCatalog
      .where((BadgeInfo b) => b.id != 'pixel_artist' || PlaceConfig.enabled || earned.contains(b.id))
      .toList();
}
