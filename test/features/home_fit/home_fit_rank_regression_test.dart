import 'dart:async';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/readability/domain/readability.dart' show ReadabilityFrame;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import 'home_fit_fixtures.dart';

FeedItemEntity _wall(String id) => FeedItemEntity.prism(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://x/$id-f.jpg',
      thumbnailUrl: 'https://x/$id.jpg',
    ),
  ),
);

class _Repo extends Fake implements PersonalizedFeedRepository {
  _Repo(this.items);

  final List<FeedItemEntity> items;

  @override
  Future<Result<PersonalizedFeedPage>> fetch(FetchPersonalizedFeedRequest request) async =>
      Result.success<PersonalizedFeedPage>(PersonalizedFeedPage(items: items, hasMore: true));
}

class _ThrowingStore extends InMemoryLocalStore {
  @override
  Object? get(String key) => throw StateError('store closed');
}

List<String> _ids(List<FeedItemEntity> items) => items.map((i) => i.id).toList();

void main() {
  final ReadabilityFrame calm = wallFrame((y) => y < 0.5);
  final ReadabilityFrame busy = wallFrame((y) => y >= 0.5);
  final HomeScreenMask mask = homeFixtures().first.expected;

  tearDown(() {
    HomeFit.debugOverride = null;
    WallFitScorer.debugInstance = null;
    HomeFit.setSessionShot(null);
    if (GetIt.instance.isRegistered<SettingsLocalDataSource>()) GetIt.instance.unregister<SettingsLocalDataSource>();
  });

  testWidgets('a thumbnail already in the grid cache can be scored while offline', (tester) async {
    final found = await tester.runAsync(() async {
      final assets = await OfflineAssetFixture.create();
      assets.install();
      try {
        return await WallFitScorer().mapOf('https://example.invalid/cached', aspect: 2);
      } finally {
        await assets.dispose();
      }
    });
    expect(found, isNotNull);
  });

  group('WallFitScorer cache', () {
    test('a decode that throws at once is not cached, so a retry loads the wall', () async {
      int calls = 0;
      final WallFitScorer scorer = WallFitScorer(
        decode: (url, width, aspect) {
          calls++;
          if (calls == 1) throw StateError('boom');
          return Future<ReadabilityFrame>.value(calm);
        },
      );
      expect(await scorer.mapOf('u', aspect: 2.1), isNull);
      expect(await scorer.mapOf('u', aspect: 2.1), isNotNull);
      expect(calls, 2);
    });

    test('a map made for one screen shape is not reused for another', () async {
      int calls = 0;
      final WallFitScorer scorer = WallFitScorer(
        decode: (url, width, aspect) {
          calls++;
          return Future<ReadabilityFrame>.value(calm);
        },
      );
      await scorer.mapOf('u', aspect: 2.1);
      await scorer.mapOf('u', aspect: 1.4);
      expect(calls, 2);
      await scorer.mapOf('u', aspect: 2.1);
      expect(calls, 2);
    });
  });

  group('WallFitScorer.rank latency', () {
    test('stops waiting at the budget and keeps the page order for walls that did not load', () async {
      final WallFitScorer scorer = WallFitScorer(
        decode: (url, width, aspect) => Completer<ReadabilityFrame>().future,
        rankBudget: const Duration(milliseconds: 100),
      );
      final List<FeedItemEntity> items = <FeedItemEntity>[for (int i = 0; i < 24; i++) _wall('w$i')];
      final Stopwatch clock = Stopwatch()..start();
      final List<FeedItemEntity> ranked = await scorer.rank(items, mask);
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
      expect(_ids(ranked), _ids(items));
    });

    test('walls that loaded before the budget are still ranked first', () async {
      final WallFitScorer scorer = WallFitScorer(
        decode: (url, width, aspect) =>
            url.endsWith('good.jpg') ? Future<ReadabilityFrame>.value(calm) : Completer<ReadabilityFrame>().future,
        rankBudget: const Duration(milliseconds: 100),
      );
      final List<FeedItemEntity> ranked = await scorer.rank(<FeedItemEntity>[_wall('slow'), _wall('good')], mask);
      expect(_ids(ranked), <String>['good', 'slow']);
    });
  });

  group('feed use case', () {
    late SettingsLocalDataSource settings;

    setUp(() {
      HomeFit.debugOverride = true;
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      GetIt.instance.registerSingleton<SettingsLocalDataSource>(settings);
    });

    test('with the flag off a saved feed sort preserves order without decoding', () async {
      await HomeFit.saveMask(settings, mask);
      await HomeFit.setFeedSort(settings, true);
      HomeFit.debugOverride = false;
      var decodes = 0;
      WallFitScorer.debugInstance = WallFitScorer(
        decode: (_, _, _) async {
          decodes++;
          return calm;
        },
      );
      final result = await FetchPersonalizedFeedUseCase(
        _Repo([_wall('b'), _wall('a')]),
      ).call(const FetchPersonalizedFeedRequest(page: 1, refresh: false, seenKeys: [], existingItems: []));
      expect(_ids(result.data!.items), ['b', 'a']);
      expect(decodes, 0);
    });

    test('ranks a page by fit', () async {
      await HomeFit.saveMask(settings, mask);
      await HomeFit.setFeedSort(settings, true);
      WallFitScorer.debugInstance = WallFitScorer(
        decode: (url, w, a) => Future<ReadabilityFrame>.value(url.contains('busy') ? busy : calm),
      );
      final result = await FetchPersonalizedFeedUseCase(_Repo(<FeedItemEntity>[_wall('busy'), _wall('calm')])).call(
        const FetchPersonalizedFeedRequest(
          page: 1,
          refresh: false,
          seenKeys: <String>[],
          existingItems: <FeedItemEntity>[],
        ),
      );
      expect(_ids(result.data!.items), <String>['calm', 'busy']);
    });

    test('a mask forgotten while the page ranks leaves the page in its own order', () async {
      await HomeFit.saveMask(settings, mask);
      await HomeFit.setFeedSort(settings, true);
      final Completer<void> gate = Completer<void>();
      WallFitScorer.debugInstance = WallFitScorer(
        decode: (url, w, a) async {
          await gate.future;
          return url.contains('busy') ? busy : calm;
        },
      );
      final Future<Result<PersonalizedFeedPage>> pending =
          FetchPersonalizedFeedUseCase(_Repo(<FeedItemEntity>[_wall('busy'), _wall('calm')])).call(
            const FetchPersonalizedFeedRequest(
              page: 1,
              refresh: false,
              seenKeys: <String>[],
              existingItems: <FeedItemEntity>[],
            ),
          );
      await Future<void>.delayed(Duration.zero);
      await HomeFit.forget(settings);
      gate.complete();
      expect(_ids((await pending).data!.items), <String>['busy', 'calm']);
    });

    test('a settings store that throws does not fail the feed', () async {
      GetIt.instance.unregister<SettingsLocalDataSource>();
      GetIt.instance.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_ThrowingStore()));
      final result = await FetchPersonalizedFeedUseCase(_Repo(<FeedItemEntity>[_wall('busy'), _wall('calm')])).call(
        const FetchPersonalizedFeedRequest(
          page: 1,
          refresh: false,
          seenKeys: <String>[],
          existingItems: <FeedItemEntity>[],
        ),
      );
      expect(_ids(result.data!.items), <String>['busy', 'calm']);
    });
  });

  group('stored values', () {
    late SettingsLocalDataSource settings;
    final LocalStore store = InMemoryLocalStore();

    setUp(() {
      HomeFit.debugOverride = true;
      settings = SettingsLocalDataSource(store);
    });

    for (final Object? hostile in <Object?>[
      42,
      true,
      <String>['iosPhone:x'],
      <String, Object?>{},
      '',
      ':',
      'iosPhone',
      'iosPhone:',
      'iosPhone:${'e' * 25}',
      ' iosPhone:${'e' * 24}',
      'iosPhone:${'e' * 23}\u{1F600}',
      'IOSPHONE:${'e' * 24}',
    ]) {
      test('mask ignores $hostile and the feed sort stays off', () async {
        await settings.set(HomeFit.maskKey, hostile);
        await settings.set(HomeFit.feedSortKey, 'yes');
        expect(HomeFit.mask(settings), isNull);
        expect(HomeFit.feedSort(settings), isFalse);
      });
    }

    test('a feed sort flag of the wrong type is off', () async {
      await HomeFit.saveMask(settings, mask);
      await settings.set(HomeFit.feedSortKey, 1);
      expect(HomeFit.feedSort(settings), isFalse);
    });

    test('a store that throws reads as no mask', () {
      final SettingsLocalDataSource broken = SettingsLocalDataSource(_ThrowingStore());
      expect(HomeFit.mask(broken), isNull);
      expect(HomeFit.feedSort(broken), isFalse);
    });
  });
}
