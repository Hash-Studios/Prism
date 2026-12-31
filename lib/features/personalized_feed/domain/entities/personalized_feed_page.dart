import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';

class PersonalizedFeedPage {
  const PersonalizedFeedPage({
    required this.items,
    required this.hasMore,
    this.usedKeys = const <String>[],
    this.isStale = false,
    this.fromCache = false,
    void Function()? onStartupAccepted,
  }) : _onStartupAccepted = onStartupAccepted;

  final void Function()? _onStartupAccepted;

  /// Claims a completed prime only if this page replaces the startup fetch.
  void acceptForStartup() => _onStartupAccepted?.call();

  final List<FeedItemEntity> items;
  final bool hasMore;
  final List<String> usedKeys;

  /// For a cached page: it is older than the cache lifetime.
  final bool isStale;

  /// True when served from local cache or bundled starter pack rather than live network.
  final bool fromCache;
}
