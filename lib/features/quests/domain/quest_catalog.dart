import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// A quest's title and icon. Mirrors `functions/src/questCatalog.ts`; ids are stable.
class QuestInfo {
  const QuestInfo({required this.title, required this.icon});

  final String title;
  final IconData icon;
}

/// Falls back to a readable title for an id this build does not know.
QuestInfo questInfo(String id, AppLocalizations l10n) {
  final (String title, IconData icon)? known = switch (id) {
    'set_wall' => (l10n.economyQuestSetWall, PrismIcons.wallpaper),
    'fav_3' => (l10n.economyQuestFav3, PrismIcons.favorite),
    'wotd_view' => (l10n.economyQuestWotd, PrismIcons.today),
    'colour_search' => (l10n.economyQuestColourSearch, PrismIcons.palette),
    'trending_view' => (l10n.economyQuestTrending, PrismIcons.trendingUp),
    'share_wall' => (l10n.economyQuestShareWall, PrismIcons.iosShare),
    'download_2' => (l10n.economyQuestDownload2, PrismIcons.download),
    'browse_10' => (l10n.economyQuestBrowse10, PrismIcons.visibility),
    'watch_ad' => (l10n.economyQuestWatchAd, PrismIcons.playCircle),
    'pro_spin' => (l10n.economyQuestProSpin, PrismIcons.workspacePremium),
    'weekly_set_5' => (l10n.economyQuestWeeklySet5, PrismIcons.eventAvailable),
    _ => null,
  };
  return known == null
      ? QuestInfo(title: l10n.economyQuestUnknown, icon: PrismIcons.checkCircle)
      : QuestInfo(title: known.$1, icon: known.$2);
}

/// Localized fallback for a cosmetic id missing from the shop catalog.
String cosmeticName(AppLocalizations l10n) {
  return l10n.economyUnknownCosmetic;
}
