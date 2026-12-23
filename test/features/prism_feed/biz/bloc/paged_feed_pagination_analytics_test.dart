import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/prism_feed/biz/bloc/paged_feed_bloc.j.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_app_analytics.dart';

FeedItemEntity _item(String id) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://example.com/$id.jpg',
      thumbnailUrl: '',
    ),
  ),
);

class _TestPagedFeedBloc extends PagedFeedBloc {
  _TestPagedFeedBloc(this._pages)
    : super(surface: AnalyticsSurfaceValue.homeLatestGrid, sourceContext: 'home_latest_feed');

  final Map<int, Result<PersonalizedFeedPage>> _pages;

  @override
  Future<Result<PersonalizedFeedPage>> loadPage(int page) async =>
      _pages[page] ?? Result.success(const PersonalizedFeedPage(items: <FeedItemEntity>[], hasMore: false));
}

void main() {
  late FakeAppAnalytics analytics;

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(AnalyticsRuntime.reset);

  test('fetchMoreRequested tracks SurfaceContentLoadedEvent on success with loadMs and cache flags', () async {
    final bloc = _TestPagedFeedBloc(<int, Result<PersonalizedFeedPage>>{
      1: Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_item('a')], hasMore: true, fromCache: true, isStale: false),
      ),
      2: Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_item('b'), _item('c')], hasMore: false, fromCache: false),
      ),
    });
    addTearDown(bloc.close);

    bloc.add(const PagedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await Future<void>.delayed(Duration.zero);

    final List<SurfaceContentLoadedEvent> loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().toList();
    expect(loaded, hasLength(2));
    expect(loaded[0].sourceContext, 'home_latest_feed');
    expect(loaded[0].page, 1);
    expect(loaded[0].fromCache, isTrue);
    expect(loaded[0].isStale, isFalse);

    expect(loaded[1].sourceContext, 'home_latest_feed_more');
    expect(loaded[1].result, EventResultValue.success);
    expect(loaded[1].itemCount, 2);
    expect(loaded[1].page, 2);
    expect(loaded[1].loadTimeMs, greaterThanOrEqualTo(0));
    expect(loaded[1].fromCache, isFalse);
  });
}
