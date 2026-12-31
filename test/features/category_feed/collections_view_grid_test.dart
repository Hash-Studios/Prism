import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/data/collections/provider/collections_without_provider.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/collections_view_grid.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_feed_cache_local_data_source.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/favourite_test_scope.dart';
import '../../support/in_memory_local_store.dart';
import 'package:prism_design/prism_design.dart';

class _FailingHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FailingHttpClient();
}

class _FailingHttpClient implements HttpClient {
  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> postUrl(Uri url) =>
      Future<HttpClientRequest>.error(const SocketException('Network disabled in widget test'));

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw const SocketException('Network disabled in widget test');
}

void main() {
  setUpFavouriteCounts();
  setUp(() => getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore())));
  tearDown(() async {
    if (getIt.isRegistered<SettingsLocalDataSource>()) await getIt.unregister<SettingsLocalDataSource>();
  });

  Future<void> pumpAiHiddenGrid(WidgetTester tester, List<Map<String, dynamic>> walls) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = walls;
    collectionHasMore = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Map<String, dynamic> wall(String id, [Map<String, dynamic> extra = const <String, dynamic>{}]) => <String, dynamic>{
    'id': id,
    'wallpaper_thumb': 'https://example.test/$id-thumb.jpg',
    'wallpaper_url': 'https://example.test/$id.jpg',
    ...extra,
  };

  testWidgets('hides AI walls, flagged or with metadata only, and leaves no gap', (tester) async {
    await pumpAiHiddenGrid(tester, <Map<String, dynamic>>[
      wall('ai-flag', <String, dynamic>{'isAiGenerated': true}),
      wall('ai-meta', <String, dynamic>{
        'aiMetadata': <String, dynamic>{'prompt': 'a fox'},
      }),
      wall('human'),
    ]);

    expect(find.byType(PrismWallTile), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('human')), findsOneWidget);
  });

  testWidgets('shows the no human walls state when only AI walls are left', (tester) async {
    await pumpAiHiddenGrid(tester, <Map<String, dynamic>>[
      wall('ai-flag', <String, dynamic>{'isAiGenerated': true}),
    ]);

    expect(find.text('No human-made walls here yet'), findsOneWidget);
    expect(find.byType(PrismWallTile), findsNothing);
    expect(find.text('Show AI walls'), findsOneWidget);
  });

  testWidgets('a failed hidden-page load shows retry instead of a spinner or a no-human claim', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _PagingFailureFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('ai').catchError((Object _) {});

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    for (int i = 0; i < 4 && firestore.nextPageCalls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump();
    final int loadingIndicators = find.byType(PrismLoader).evaluate().length;
    final int prematureRetries = find.text('Try again').evaluate().length;
    firestore.releaseNextPage.complete();
    await tester.pump(const Duration(milliseconds: 50));

    expect(firestore.nextPageCalls, 1);
    expect(loadingIndicators, 1, reason: 'the automatic scan stays loading until its page completes');
    expect(prematureRetries, 0);
    expect(find.text("Couldn't load wallpapers"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(PrismLoader), findsNothing);
    expect(find.text('No human-made walls here yet'), findsNothing);
  });

  testWidgets('bounds automatic hidden-page loads at five and continues when the user retries', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _AiPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('ai');

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    for (int i = 0; i < 20 && firestore.nextPageCalls < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 5);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    for (int i = 0; i < 10 && firestore.nextPageCalls < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 6);
    expect(find.text('No human-made walls here yet'), findsOneWidget);
    expect(find.byType(PrismLoader), findsNothing);
  });

  testWidgets('See more pages past AI-only pages until a human wall arrives', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _MixedPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('mixed');
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey<String>('human-1')), findsOneWidget);

    await tester.tap(find.text('See more'));
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 2, reason: 'page 2 is all AI, so page 3 loads too');
    expect(find.byKey(const ValueKey<String>('human-3')), findsOneWidget);
  });

  testWidgets('See more skips duplicate visible walls until a new wall arrives', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _DuplicatePagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('duplicates');
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey<String>('human-1')), findsOneWidget);

    await tester.tap(find.text('See more'));
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 2, reason: 'page 2 repeats human-1, so page 3 must load');
    expect(find.byKey(const ValueKey<String>('human-3')), findsOneWidget);
  });

  testWidgets('stops paging when the collection changes while See more is in flight', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _DelayedCollectionSwitchFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('first');
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('See more'));
    for (int i = 0; i < 10 && !firestore.nextPageStarted.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(firestore.nextPageStarted.isCompleted, isTrue);

    await getCollectionWithName('second');
    firestore.releaseNextPage.complete();
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 1, reason: 'a stale See more must not page the newly opened collection');
    expect(anyCollectionWalls.first['id'], 'human-second');
  });

  testWidgets('when AI walls are shown, See more fetches only one page even if every new creator is blocked', (
    tester,
  ) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _BlockedPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    final userBlocks = FakeUserBlockRepository.pending()..completeInitial(<String>{'blocked'});
    getIt.registerSingleton<UserBlockRepository>(userBlocks);
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), true);
    await getCollectionWithName('duplicates');
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.ensureVisible(find.text('See more'));
    await tester.tap(find.text('See more'));
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, 1);
  });

  testWidgets('skips a scheduled hidden-page request after collection contents change', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _AiPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('ai');
    tester.binding.addPostFrameCallback((_) {
      anyCollectionWalls = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'human',
          'wallpaper_thumb': 'https://example.test/human-thumb.jpg',
          'wallpaper_url': 'https://example.test/human.jpg',
        },
      ];
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump();

    expect(firestore.nextPageCalls, 0);
    expect(find.byType(PrismWallTile), findsOneWidget);
  });

  testWidgets('an invalidated automatic scan can schedule against replacement hidden walls', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _AiPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await AiContentFilter.setShowsAi(getIt<SettingsLocalDataSource>(), false);
    await getCollectionWithName('ai');
    tester.binding.addPostFrameCallback((_) {
      anyCollectionWalls = List<Map<String, dynamic>>.generate(
        24,
        (index) => <String, dynamic>{
          'id': 'replacement-ai-$index',
          'isAiGenerated': true,
          'wallpaper_thumb': 'https://example.test/replacement-ai-$index-thumb.jpg',
          'wallpaper_url': 'https://example.test/replacement-ai-$index.jpg',
        },
      );
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    for (int i = 0; i < 10 && firestore.nextPageCalls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(firestore.nextPageCalls, greaterThan(0));
  });

  testWidgets('rebuilds after a scheduled hidden-page request is invalidated by the AI setting', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _AiPagesFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await getIt.unregister<SettingsLocalDataSource>();
    final settings = _MutableSettingsLocalDataSource()..values[AiContentFilter.settingKey] = false;
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    await getCollectionWithName('ai');
    tester.binding.addPostFrameCallback((_) {
      unawaited(setShowAiWallpapers(settings, true));
      personalizedFeedSettingsRevision.value++;
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump();

    expect(firestore.nextPageCalls, 0);
    expect(find.byType(PrismWallTile), findsWidgets);
  });

  testWidgets('a refresh failing after disposal does not read localization from the old context', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final firestore = _DelayedRefreshFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    await getCollectionWithName('empty').catchError((Object _) {});
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );

    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pump();
    expect(firestore.refreshStarted.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    firestore.release.complete();

    await expectLater(refresh, completes);
    expect(tester.takeException(), isNull);
  });

  testWidgets('protected collection preview keeps the original empty', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    const thumb =
        'https://images.example.com/previews/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.img';
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'wall-1',
        'originalProtected': true,
        'originalObjectId': 'g1',
        'wallpaper_thumb': thumb,
        'wallpaper_url': '',
      },
    ];
    collectionHasMore = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });
    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    final tile = tester.widget<PrismWallTile>(find.byType(PrismWallTile));
    expect(tile.url, thumb);
    expect(tile.fallbackUrl, anyOf(isNull, isEmpty));
  });

  for (final thumbnail in <String, String>{
    'https://th.wallhaven.cc/small/21/collection.jpg': 'https://th.wallhaven.cc/orig/21/collection.jpg',
    'https://images.pexels.com/photos/1/tiny.jpg?fit=crop&w=200&h=280':
        'https://images.pexels.com/photos/1/tiny.jpg?fit=max&w=200&fm=webp',
  }.entries) {
    testWidgets('normalizes the collection thumbnail ${thumbnail.key}', (tester) async {
      final originalWalls = anyCollectionWalls;
      final originalHasMore = collectionHasMore;
      anyCollectionWalls = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'wall-1',
          'wallpaper_thumb': thumbnail.key,
          'wallpaper_url': 'https://example.test/wall.jpg',
        },
      ];
      collectionHasMore = false;
      AnalyticsRuntime.instance = FakeAppAnalytics();
      addTearDown(() {
        anyCollectionWalls = originalWalls;
        collectionHasMore = originalHasMore;
        AnalyticsRuntime.reset();
      });

      await tester.pumpWidget(
        const MaterialApp(
          builder: favouriteTestBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CollectionViewGrid()),
        ),
      );

      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl, thumbnail.value);
    });
  }

  testWidgets('a finished empty collection shows the empty state, no tile and no See more button', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = <Map<String, dynamic>>[];
    collectionHasMore = false;
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(GridView), findsNothing);
    expect(find.widgetWithText(GlintState, 'No collections yet'), findsOneWidget);
    expect(find.text('See more'), findsNothing);
  });

  testWidgets('See more depends on hasMore only, even with fewer than 24 walls', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{'id': '', 'wallpaper_thumb': '', 'wallpaper_url': ''},
    ];
    collectionHasMore = true;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );

    expect(find.text('See more'), findsOneWidget);
  });

  testWidgets('malformed collection placeholders use the shared tile radius', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{'id': '', 'wallpaper_thumb': '', 'wallpaper_url': ''},
    ];
    collectionHasMore = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));

    final tile = tester.widget<DecoratedBox>(
      find.ancestor(of: find.byIcon(PrismIcons.brokenImage), matching: find.byType(DecoratedBox)).first,
    );
    expect(tile.decoration, isA<BoxDecoration>());
    expect((tile.decoration as BoxDecoration).borderRadius, PrismWallGrid.tileRadius);
  });

  testWidgets('does not replace the 24th collection item with See more', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = List<Map<String, dynamic>>.generate(
      24,
      (index) => <String, dynamic>{'id': 'wall-$index', 'wallpaper_thumb': '', 'wallpaper_url': ''},
    );
    collectionHasMore = true;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));

    expect(tester.widget<GridView>(find.byType(GridView)).childrenDelegate.estimatedChildCount, 25);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rounded collection tile keeps quick actions open for the held pointer only', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    final originalHttpOverrides = HttpOverrides.current;
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'wall-1',
        'wallpaper_thumb': 'https://example.test/thumb.jpg',
        'wallpaper_url': 'https://example.test/wall.jpg',
        'wallpaper_provider': 'prism',
        'by': 'Artist',
      },
    ];
    collectionHasMore = false;
    HttpOverrides.global = _FailingHttpOverrides();
    AnalyticsRuntime.instance = FakeAppAnalytics();
    getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    messenger.setMockMethodCallHandler(toastChannel, (_) async => null);
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      HttpOverrides.global = originalHttpOverrides;
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
      AnalyticsRuntime.reset();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));

    final tileFinder = find.byType(PrismWallTile);
    expect(tester.widget<PrismWallTile>(tileFinder).borderRadius, PrismWallGrid.tileRadius);
    expect(tester.widget<PrismWallTile>(tileFinder).fallbackUrl, 'https://example.test/wall.jpg');

    final gesture = await tester.startGesture(tester.getCenter(tileFinder));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.bySemanticsLabel('Share link'), findsOneWidget);
    expect(find.byIcon(PrismIcons.iosShare), findsOneWidget);
    expect(find.text('Set as wallpaper'), findsNothing);
    await gesture.up();
    await tester.pump();
    expect(find.bySemanticsLabel('Share link'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(find.bySemanticsLabel('Share link'), findsNothing);
  });

  testWidgets('a tap opens the wall from the loaded data, with no second fetch', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'wall-1',
        'wallpaper_thumb': 'https://example.test/thumb.jpg',
        'wallpaper_url': 'https://example.test/wall.jpg',
        'wallpaper_provider': 'prism',
        'by': 'Artist',
        'email': 'artist@example.test',
        'collections': <String>['space'],
      },
    ];
    collectionHasMore = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(() {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
    });
    registerFallbackValue(WallpaperDetailRoute());
    final router = _MockStackRouter();
    when(() => router.push(any())).thenAnswer((_) async => null);

    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: StackRouterScope(
          controller: router,
          stateHash: 0,
          child: const Scaffold(body: CollectionViewGrid()),
        ),
      ),
    );
    await tester.tap(find.byType(PrismWallTile));
    await tester.pump();

    final WallpaperDetailRoute route = verify(() => router.push(captureAny())).captured.single as WallpaperDetailRoute;
    expect(route.args!.wallId, isNull, reason: 'a wall id would make the detail screen fetch the wall again');
    final PrismFeedItem entity = route.args!.entity! as PrismFeedItem;
    expect(entity.id, 'wall-1');
    expect(entity.wallpaper.core.authorName, 'Artist');
    expect(entity.wallpaper.collections, <String>['space']);
    expect(route.args!.heroTag, contains('wall-1'));
  });

  testWidgets('pull to refresh reloads the open collection', (tester) async {
    final originalWalls = anyCollectionWalls;
    final originalHasMore = collectionHasMore;
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{'id': 'old-wall', 'wallpaper_thumb': '', 'wallpaper_url': ''},
    ];
    collectionHasMore = false;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    final _FailingFirestore firestore = _FailingFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    getIt.registerSingleton<FeedCacheLocalDataSource>(FakeFeedCacheLocalDataSource());
    addTearDown(() async {
      anyCollectionWalls = originalWalls;
      collectionHasMore = originalHasMore;
      AnalyticsRuntime.reset();
      await getIt.reset();
    });
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    messenger.setMockMethodCallHandler(toastChannel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));

    await tester.pumpWidget(
      const MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CollectionViewGrid()),
      ),
    );
    expect(find.byType(RefreshIndicator), findsOneWidget);

    await getCollectionWithName('space').catchError((Object _) {});
    anyCollectionWalls = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'old-wall',
        'wallpaper_thumb': 'https://example.com/thumb.jpg',
        'wallpaper_url': 'https://example.com/full.jpg',
      },
    ];
    tester.element(find.byType(CollectionViewGrid)).markNeedsBuild();
    await tester.pump();
    Object? session() => tester.widget<WallpaperImpression>(find.byType(WallpaperImpression).first).session;
    final Object? sessionBefore = session();
    expect(sessionBefore, isNotNull);
    final Offset dragStart = tester.getTopLeft(find.byType(GridView)) + const Offset(30, 10);
    await tester.dragFrom(dragStart, const Offset(0, 400));
    await tester.pump();
    for (int i = 0; i < 10 && !firestore.refreshStarted.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(firestore.refreshStarted.isCompleted, isTrue, reason: 'the refresh query starts after the pull gesture');
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsOneWidget, reason: 'a failed refresh keeps the walls on screen');
    expect(session(), same(sessionBefore), reason: 'kept walls must not count as seen again');
    expect(anyCollectionWalls.map((wall) => wall['id']), <String>['old-wall']);
  });
}

class _MockStackRouter extends Mock implements StackRouter {}

class _PagingFailureFirestore extends FakeFirestoreClient {
  int nextPageCalls = 0;
  final Completer<void> releaseNextPage = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.sourceTag == 'collections.getCollectionWithName') {
      return List<T>.generate(
        24,
        (index) => map(<String, dynamic>{
          'id': 'ai-$index',
          'isAiGenerated': true,
          'wallpaper_thumb': 'https://example.test/ai-$index-thumb.jpg',
          'wallpaper_url': 'https://example.test/ai-$index.jpg',
        }, 'ai-$index'),
      );
    }
    nextPageCalls += 1;
    await releaseNextPage.future;
    throw StateError('offline');
  }
}

class _AiPagesFirestore extends FakeFirestoreClient {
  int nextPageCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final bool isNextPage = spec.sourceTag == 'collections.seeMoreCollectionWithName';
    final int page = isNextPage ? ++nextPageCalls + 1 : 1;
    final int count = page == 7 ? 1 : 24;
    return List<T>.generate(
      count,
      (index) => map(<String, dynamic>{
        'id': 'ai-$page-$index',
        'isAiGenerated': true,
        'wallpaper_thumb': 'https://example.test/ai-$page-$index-thumb.jpg',
        'wallpaper_url': 'https://example.test/ai-$page-$index.jpg',
      }, 'ai-$page-$index'),
    );
  }
}

/// Page 1 and page 3 each hold one human wall among AI walls. Page 2 holds only AI walls.
class _MixedPagesFirestore extends FakeFirestoreClient {
  int nextPageCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final bool isNextPage = spec.sourceTag == 'collections.seeMoreCollectionWithName';
    final int page = isNextPage ? ++nextPageCalls + 1 : 1;
    return List<T>.generate(24, (index) {
      final bool human = page != 2 && index == 0;
      final String id = human ? 'human-$page' : 'ai-$page-$index';
      return map(<String, dynamic>{
        'id': id,
        if (!human) 'isAiGenerated': true,
        'wallpaper_thumb': 'https://example.test/$id-thumb.jpg',
        'wallpaper_url': 'https://example.test/$id.jpg',
      }, id);
    });
  }
}

/// Page 2 repeats page 1's visible wall. Page 3 has a new visible wall.
class _DuplicatePagesFirestore extends FakeFirestoreClient {
  int nextPageCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final bool isNextPage = spec.sourceTag == 'collections.seeMoreCollectionWithName';
    final int page = isNextPage ? ++nextPageCalls + 1 : 1;
    return List<T>.generate(24, (index) {
      final bool human = index == 0;
      final String id = page == 2 && human ? 'human-1' : (human ? 'human-$page' : 'ai-$page-$index');
      return map(<String, dynamic>{
        'id': id,
        if (!human) 'isAiGenerated': true,
        'wallpaper_thumb': 'https://example.test/$id-thumb.jpg',
        'wallpaper_url': 'https://example.test/$id.jpg',
      }, id);
    });
  }
}

class _DelayedCollectionSwitchFirestore extends FakeFirestoreClient {
  final Completer<void> nextPageStarted = Completer<void>();
  final Completer<void> releaseNextPage = Completer<void>();
  int nextPageCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.sourceTag == 'collections.seeMoreCollectionWithName') {
      nextPageCalls++;
      if (nextPageCalls == 1) {
        nextPageStarted.complete();
        await releaseNextPage.future;
      }
      return List<T>.generate(
        24,
        (index) => map(<String, dynamic>{
          'id': 'ai-next-$index',
          'isAiGenerated': true,
          'wallpaper_thumb': 'https://example.test/ai-next-$index-thumb.jpg',
          'wallpaper_url': 'https://example.test/ai-next-$index.jpg',
        }, 'ai-next-$index'),
      );
    }
    final String id = spec.filters.any((filter) => filter.value == 'second') ? 'human-second' : 'human-first';
    return List<T>.generate(24, (index) {
      final bool human = index == 0;
      final String wallId = human ? id : 'ai-$id-$index';
      return map(<String, dynamic>{
        'id': wallId,
        if (!human) 'isAiGenerated': true,
        'wallpaper_thumb': 'https://example.test/$wallId-thumb.jpg',
        'wallpaper_url': 'https://example.test/$wallId.jpg',
      }, wallId);
    });
  }
}

class _BlockedPagesFirestore extends FakeFirestoreClient {
  int nextPageCalls = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final bool isNextPage = spec.sourceTag == 'collections.seeMoreCollectionWithName';
    if (isNextPage) nextPageCalls++;
    return List<T>.generate(24, (index) {
      final bool initialHuman = !isNextPage && index == 0;
      final String id = initialHuman ? 'human' : '${isNextPage ? 'blocked' : 'ai'}-$index';
      return map(<String, dynamic>{
        'id': id,
        'creatorUid': initialHuman ? 'owner' : 'blocked',
        if (!initialHuman) 'isAiGenerated': true,
        'wallpaper_thumb': 'https://example.test/$id-thumb.jpg',
        'wallpaper_url': 'https://example.test/$id.jpg',
      }, id);
    });
  }
}

class _MutableSettingsLocalDataSource extends SettingsLocalDataSource {
  _MutableSettingsLocalDataSource() : super(InMemoryLocalStore());

  final Map<String, Object?> values = <String, Object?>{};

  @override
  T get<T>(String key, {T? defaultValue, bool hasDefault = false}) {
    final Object? value = values[key];
    if (value is T) return value;
    if (hasDefault || defaultValue != null || null is T) return defaultValue as T;
    throw StateError('Missing settings value for "$key".');
  }

  @override
  Future<void> set(String key, Object? value) async {
    values[key] = value;
  }
}

class _DelayedRefreshFirestore extends _FailingFirestore {
  final Completer<void> release = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.sourceTag == 'collections.refreshCollectionWithName') {
      refreshStarted.complete();
      await release.future;
      throw StateError('offline after disposal');
    }
    return super.query(spec, map);
  }
}

/// Fails every query, like a device that lost its connection.
class _FailingFirestore extends Fake implements FirestoreClient {
  final Completer<void> refreshStarted = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    if (spec.sourceTag == 'collections.refreshCollectionWithName' && !refreshStarted.isCompleted) {
      refreshStarted.complete();
    }
    return Future<List<T>>.error(StateError('offline'));
  }
}
