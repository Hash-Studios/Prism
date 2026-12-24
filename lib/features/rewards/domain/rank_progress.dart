import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/features/shop/domain/shop_catalog.dart';
import 'package:Prism/l10n/l10n.dart';

/// A catalog reward stays pending until the server confirms it in inventory.
class RankRewardProgress {
  const RankRewardProgress({required this.item, required this.rank, required this.earned, required this.owned});

  final ShopItem item;
  final RankDef rank;
  final bool earned;
  final bool owned;

  String name(AppLocalizations l10n) =>
      '${shopItemName(item, l10n)} ${switch (item.kind) {
        ShopItemKind.theme => l10n.economyCosmeticTheme,
        ShopItemKind.appIcon => l10n.economyCosmeticAppIcon,
        ShopItemKind.frame => l10n.economyCosmeticFrame,
        ShopItemKind.nameGlow => l10n.economyCosmeticNameGlow,
      }}';
}

class _RankIndex {
  _RankIndex(List<RankDef> ranks) : ranksById = <String, RankDef>{for (final RankDef r in ranks) r.id: r} {
    final List<({ShopItem item, RankDef rank})> entries = <({ShopItem item, RankDef rank})>[];
    for (final ShopItem item in shopCatalog) {
      final String? rankId = item.rankReward;
      if (rankId == null) continue;
      final RankDef? milestone = ranksById[rankId];
      if (milestone == null) continue;
      entries.add((item: item, rank: milestone));
    }
    entries.sort(
      (({ShopItem item, RankDef rank}) a, ({ShopItem item, RankDef rank}) b) => a.rank.min.compareTo(b.rank.min),
    );
    sortedRewards = List<({ShopItem item, RankDef rank})>.unmodifiable(entries);
  }

  final Map<String, RankDef> ranksById;
  late final List<({ShopItem item, RankDef rank})> sortedRewards;
}

final Expando<_RankIndex> _rankIndexCache = Expando<_RankIndex>('rankProgressIndex');

_RankIndex _rankIndexFor(List<RankDef> ranks) => _rankIndexCache[ranks] ??= _RankIndex(ranks);

class RankProgress {
  RankProgress({required this.xp, required Set<String> owned, required this.config})
    : rank = config.rankFor(xp),
      rewards = _rewards(xp, owned, config);

  final int xp;
  final EconomyConfig config;
  final Rank rank;
  final List<RankRewardProgress> rewards;

  RankDef? get nextRank => rank.next;
  RankRewardProgress? get nextReward => rewards.where((RankRewardProgress reward) => !reward.owned).firstOrNull;
  int get remainingXp => nextRank == null ? 0 : (nextRank!.min - xp).clamp(0, nextRank!.min);

  static List<RankRewardProgress> _rewards(int xp, Set<String> owned, EconomyConfig config) {
    final List<({ShopItem item, RankDef rank})> indexed = _rankIndexFor(config.xp.ranks).sortedRewards;
    return List<RankRewardProgress>.unmodifiable(<RankRewardProgress>[
      for (final ({ShopItem item, RankDef rank}) entry in indexed)
        RankRewardProgress(
          item: entry.item,
          rank: entry.rank,
          earned: xp >= entry.rank.min,
          owned: owned.contains(entry.item.id),
        ),
    ]);
  }
}

String rankTitle(String id, AppLocalizations l10n) => shopRankName(id, l10n);

String groupedXp(int value, AppLocalizations l10n) => formatLocalizedNumber(value, l10n);
