import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';

class CategoryFeedPage {
  const CategoryFeedPage({required this.items, required this.hasMore, this.fromCache = false, this.isStale = false});

  final List<FeedItemEntity> items;
  final bool hasMore;
  final bool fromCache;
  final bool isStale;
}
