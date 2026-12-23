import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/trending/biz/bloc/trending_bloc.j.dart';
import 'package:Prism/features/trending/domain/usecases/fetch_trending_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_user_block_repository.dart';

class _MockFetchTrending extends Mock implements FetchTrendingUseCase {}

PrismWallpaper _wall(String id) => PrismWallpaper(
  core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: 'https://example.com/$id.jpg', thumbnailUrl: ''),
);

void main() {
  late _MockFetchTrending fetch;
  late FakeUserBlockRepository blocks;
  late FakeAppAnalytics analytics;
  late TrendingBloc bloc;

  setUpAll(() => registerFallbackValue(const NoParams()));

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    fetch = _MockFetchTrending();
    when(() => fetch.readCached()).thenAnswer((_) async => const <PrismWallpaper>[]);
    blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    bloc = TrendingBloc(fetch, blocks);
  });

  tearDown(() async {
    await bloc.close();
    AnalyticsRuntime.reset();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('tracks homeTrendingGrid content load with cache fallback flags', () async {
    when(() => fetch(any(), forceRefresh: any(named: 'forceRefresh'))).thenAnswer(
      (_) async => TrendingFetch.success(<PrismWallpaper>[_wall('a'), _wall('b')], fromCache: true, isStale: true),
    );

    bloc.add(const TrendingEvent.started());
    await settle();

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.surface, AnalyticsSurfaceValue.homeTrendingGrid);
    expect(loaded.result, EventResultValue.success);
    expect(loaded.itemCount, 2);
    expect(loaded.fromCache, isTrue);
    expect(loaded.isStale, isTrue);
    expect(loaded.sourceContext, 'trending_initial');
  });

  test('tracks failure on trending load error', () async {
    when(
      () => fetch(any(), forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => TrendingFetch.error(const ServerFailure('offline', code: 'unavailable')));

    bloc.add(const TrendingEvent.refreshRequested());
    await settle();

    final SurfaceContentLoadedEvent loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().single;
    expect(loaded.surface, AnalyticsSurfaceValue.homeTrendingGrid);
    expect(loaded.result, EventResultValue.failure);
    expect(loaded.reason, AnalyticsReasonValue.error);
    expect(loaded.errorCode, 'unavailable');
    expect(loaded.sourceContext, 'trending_refresh');
  });

  test('distinguishes block-list reload sourceContext from trending_initial', () async {
    when(
      () => fetch(any(), forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => TrendingFetch.success(<PrismWallpaper>[_wall('a')]));

    bloc.add(const TrendingEvent.started());
    await settle();

    blocks.completeInitial(<String>{'blocked-1'});
    await settle();
    blocks.completeInitial(<String>{});
    await settle();

    final List<SurfaceContentLoadedEvent> loaded = analytics.events.whereType<SurfaceContentLoadedEvent>().toList();
    expect(loaded, hasLength(2));
    expect(loaded.first.sourceContext, 'trending_initial');
    expect(loaded.last.sourceContext, 'trending_block_list_reload');
  });
}
