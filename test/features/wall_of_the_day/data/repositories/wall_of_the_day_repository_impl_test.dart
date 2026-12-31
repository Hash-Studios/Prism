import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/wall_of_the_day/data/repositories/wall_of_the_day_repository_impl.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_firestore_client.dart';
import '../../../../support/fake_feed_cache_local_data_source.dart';
import '../../../../support/fake_user_block_repository.dart';

class _MockPrismWallpaperRepository extends Mock implements PrismWallpaperRepository {}

class _DelayedFeedCache extends FakeFeedCacheLocalDataSource {
  final Completer<void> release = Completer<void>();

  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async {
    await release.future;
    return super.read(source: source, scope: scope);
  }
}

/// Serves a stale pointer from the "cache" when a caller asks for cache-first.
class _StaleCacheFirestoreClient extends FakeFirestoreClient {
  _StaleCacheFirestoreClient({super.docs});

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    if (preferCacheFirst) {
      return map(<String, dynamic>{'wallId': 'wall-doc-1', 'date': DateTime.utc(2026)}, id);
    }
    return super.getById(collection, id, map, sourceTag: sourceTag);
  }
}

class _OfflinePointerFirestoreClient extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => Future<T?>.error(FirestoreError(code: 'unavailable', message: 'offline'));
}

class _NoAppPointerFirestoreClient extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => Future<T?>.error(FirestoreError(code: 'no-app', message: 'no app'));
}

class _DeniedPointerFirestoreClient extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => Future<T?>.error(FirestoreError(code: 'permission-denied', message: 'denied'));
}

class _WotdMetadataFirestoreClient extends FakeFirestoreClient {
  _WotdMetadataFirestoreClient({super.onQuery, super.docs, this.cacheOnly = false, this.onWallsQuery});

  final bool cacheOnly;
  final List<FirestoreQuerySpec> archiveUnaryQueries = <FirestoreQuerySpec>[];
  final List<FakeDocRow> Function(FirestoreQuerySpec spec)? onWallsQuery;
  Object? wallsQueryError;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.sourceTag == 'wotd.past_picks') archiveUnaryQueries.add(spec);
    if (cacheOnly && spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      querySpecs.add(spec);
      throw FirestoreError(code: 'unavailable', message: 'offline');
    }
    if (spec.collection == FirebaseCollections.walls) {
      querySpecs.add(spec);
      final Object? error = wallsQueryError;
      if (error != null) throw error;
      if (onWallsQuery != null) {
        return onWallsQuery!(spec).map((row) => map(row.data, row.id)).toList(growable: false);
      }
      final FirestoreFilter? inFilter = spec.filters
          .where((filter) => filter.field == firestoreDocumentIdField && filter.op == FirestoreFilterOp.whereIn)
          .firstOrNull;
      final List<Object?> ids = (inFilter?.value as List<Object?>?) ?? const <Object?>[];
      final Map<String, Map<String, dynamic>> wallDocs = docs[FirebaseCollections.walls] ?? const {};
      return <T>[
        for (final Object? rawId in ids)
          if (wallDocs[rawId] case final Map<String, dynamic> data when data['review'] == true)
            map(data, rawId! as String),
      ];
    }
    return super.query(spec, map);
  }

  @override
  Stream<({List<T> items, bool isFromCache})> watchQueryWithMetadata<T>(
    FirestoreQuerySpec spec,
    T Function(Map<String, dynamic> data, String docId) map,
  ) {
    querySpecs.add(spec);
    final Object? error = queryError;
    if (error != null) return Stream<({List<T> items, bool isFromCache})>.error(error);
    final List<T> rows = (onQuery?.call(spec) ?? const <FakeDocRow>[])
        .map((row) => map(row.data, row.id))
        .toList(growable: false);
    return Stream<({List<T> items, bool isFromCache})>.value((items: rows, isFromCache: cacheOnly));
  }
}

void _expireArchive(FakeFeedCacheLocalDataSource cache) {
  final FeedSnapshot saved = cache.snapshots['wotd/archive']!;
  cache.snapshots['wotd/archive'] = FeedSnapshot(
    payload: saved.payload,
    cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
    ttlHours: saved.ttlHours,
  );
}

class _ControlledWotdMetadataClient extends FakeFirestoreClient {
  void Function(List<FakeDocRow> rows)? emitServer;
  void Function(Object error)? emitError;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (spec.collection == FirebaseCollections.walls) {
      querySpecs.add(spec);
      final FirestoreFilter? inFilter = spec.filters
          .where((filter) => filter.field == firestoreDocumentIdField && filter.op == FirestoreFilterOp.whereIn)
          .firstOrNull;
      final List<Object?> ids = (inFilter?.value as List<Object?>?) ?? const <Object?>[];
      final Map<String, Map<String, dynamic>> wallDocs = docs[FirebaseCollections.walls] ?? const {};
      return <T>[
        for (final Object? rawId in ids)
          if (wallDocs[rawId] case final Map<String, dynamic> data when data['review'] == true)
            map(data, rawId! as String),
      ];
    }
    querySpecs.add(spec);
    if (queryError != null) throw queryError!;
    final Completer<List<T>> completer = Completer<List<T>>();
    emitServer = (rows) {
      if (!completer.isCompleted) {
        completer.complete(rows.map((row) => map(row.data, row.id)).toList(growable: false));
      }
    };
    emitError = (error) {
      if (!completer.isCompleted) completer.completeError(error);
    };
    return completer.future;
  }
}

Map<String, dynamic> _wallDoc(
  String id, {
  String? url,
  String? thumbnailUrl,
  String? authorUid,
  String title = '',
  bool review = true,
}) => <String, dynamic>{
  'id': id,
  'wallpaper_url': url ?? 'https://example.com/$id.jpg',
  'wallpaper_thumb': thumbnailUrl ?? 'https://example.com/$id-thumb.jpg',
  'wallpaper_provider': 'Prism',
  'creatorUid': authorUid ?? '',
  'title': title,
  'review': review,
};

class _DelayedBlockRepository extends FakeUserBlockRepository {
  _DelayedBlockRepository() : super.pending();

  final Completer<BlockedCreators> snapshot = Completer<BlockedCreators>();

  @override
  Future<BlockedCreators> loadBlockedCreators() => snapshot.future.then((blocked) {
    if (blocked case KnownBlockedCreators(:final uids)) completeInitial(uids);
    return blocked;
  });
}

PrismWallpaper _wall(
  String id, {
  String? url,
  String? thumbnailUrl,
  String? documentId,
  String? authorUid,
  bool? review = true,
}) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    fullUrl: url ?? 'https://example.com/$id.jpg',
    thumbnailUrl: thumbnailUrl ?? 'https://example.com/$id-thumb.jpg',
    authorUid: authorUid,
  ),
  review: review,
  firestoreDocumentId: documentId,
);

void main() {
  late FakeFirestoreClient firestoreClient;
  late _MockPrismWallpaperRepository prismRepository;

  setUp(() {
    firestoreClient = FakeFirestoreClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.wallOfTheDay: <String, Map<String, dynamic>>{
          'current': <String, dynamic>{'wallId': 'wall-doc-1', 'date': DateTime.utc(2026)},
        },
      },
    );
    prismRepository = _MockPrismWallpaperRepository();
  });

  test('protected current pick keeps the pointer document and UTC day online and from cache', () async {
    final day = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': day,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', url: '', documentId: 'wall-doc-1')));
    final cache = FakeFeedCacheLocalDataSource();
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks, feedCacheLocal: cache);
    final online = (await repo.fetchToday()).data!;
    expect(online.url, '');
    expect(online.wallDocumentId, 'wall-doc-1');
    expect(online.featuredDayUtc, DateTime.utc(day.year, day.month, day.day));
    final offline = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    );
    final retained = await offline.readCachedToday();
    expect(retained?.wallDocumentId, 'wall-doc-1');
    expect(retained?.featuredDayUtc, online.featuredDayUtc);
    final fetched = (await offline.fetchToday()).data;
    expect(fetched?.wallDocumentId, 'wall-doc-1');
    expect(fetched?.featuredDayUtc, online.featuredDayUtc);
  });

  test('current picks hide a blocked creator by UID', () async {
    final day = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': day,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', documentId: 'wall-doc-1', authorUid: 'blocked-uid')));
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{'blocked-uid'});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks);

    expect((await repo.fetchToday()).data, isNull);
  });

  test('an unknown block list hides a current pick whose creator is not known yet', () async {
    final day = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': day,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', documentId: 'wall-doc-1', authorUid: 'creator-uid')));
    final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks);

    final result = await repo.fetchToday();

    expect(result.isFailure, isFalse);
    expect(result.data, isNull);
  });

  test('an unknown block list hides today without invalidating its saved snapshot', () async {
    final DateTime day = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': day,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', documentId: 'wall-doc-1')));
    final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final WallOfTheDayRepositoryImpl writer = WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    );
    expect((await writer.fetchToday()).data, isNotNull);
    final Object? savedSnapshot = cache.snapshots['wotd/today']!.payload;

    final FakeUserBlockRepository unknown = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    final WallOfTheDayRepositoryImpl hidden = WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      unknown,
      feedCacheLocal: cache,
    );
    expect((await hidden.fetchToday()).data, isNull);
    expect(cache.snapshots['wotd/today']!.payload, same(savedSnapshot));

    unknown.completeInitial(<String>{});
    final WallOfTheDayRepositoryImpl offline = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      unknown,
      feedCacheLocal: cache,
    );
    expect((await offline.fetchToday()).data?.wallId, 'logical-id');
  });

  test('a block snapshot becoming unknown during wall lookup preserves the today snapshot', () async {
    final DateTime day = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': day,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', documentId: 'wall-doc-1')));
    final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    await WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks, feedCacheLocal: cache).fetchToday();
    final Object? savedSnapshot = cache.snapshots['wotd/today']!.payload;

    final Completer<void> wallLookupStarted = Completer<void>();
    final Completer<PrismWallpaper?> wallLookup = Completer<PrismWallpaper?>();
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer((_) {
      wallLookupStarted.complete();
      return wallLookup.future.then((wallpaper) => Result.success<PrismWallpaper?>(wallpaper));
    });
    final Future<Result<WallOfTheDayEntity?>> pending = WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    ).fetchToday(forceRefresh: true);
    await wallLookupStarted.future;
    blocks.emitUnknown();
    wallLookup.complete(null);

    expect((await pending).data, isNull);
    expect(cache.snapshots['wotd/today']!.payload, same(savedSnapshot));

    blocks.completeInitial(<String>{});
    expect(
      (await WallOfTheDayRepositoryImpl(
        _OfflinePointerFirestoreClient(),
        prismRepository,
        blocks,
        feedCacheLocal: cache,
      ).fetchToday()).data?.wallId,
      'logical-id',
    );
  });

  test('an unknown block list hides the archive without replacing its saved snapshot', () async {
    final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final FakeDocRow row = (
      id: '2026-01-04',
      data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
    );
    final FakeUserBlockRepository known = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    await WallOfTheDayRepositoryImpl(
      _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[row],
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')},
        },
      ),
      prismRepository,
      known,
      feedCacheLocal: cache,
    ).fetchRecent();
    final Object? savedSnapshot = cache.snapshots['wotd/archive']!.payload;

    final FakeUserBlockRepository unknown = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    final Result<List<WotdPastPick>> hidden = await WallOfTheDayRepositoryImpl(
      _WotdMetadataFirestoreClient(),
      prismRepository,
      unknown,
      feedCacheLocal: cache,
    ).fetchRecent();
    expect(hidden.data, isEmpty);
    expect(cache.snapshots['wotd/archive']!.payload, same(savedSnapshot));

    final Result<List<WotdPastPick>> offline = await WallOfTheDayRepositoryImpl(
      _WotdMetadataFirestoreClient()..queryError = FirestoreError(code: 'unavailable', message: 'offline'),
      prismRepository,
      known,
      feedCacheLocal: cache,
    ).fetchRecent();
    expect(offline.data?.single.wallpaper.id, 'wall-a');
  });

  test('a block snapshot becoming unknown during archive query preserves its saved snapshot', () async {
    final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final FakeDocRow row = (
      id: '2026-01-04',
      data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
    );
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    await WallOfTheDayRepositoryImpl(
      _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[row],
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')},
        },
      ),
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    ).fetchRecent();
    final Object? savedSnapshot = cache.snapshots['wotd/archive']!.payload;

    final _ControlledWotdMetadataClient controlled = _ControlledWotdMetadataClient();
    final Future<Result<List<WotdPastPick>>> pending = WallOfTheDayRepositoryImpl(
      controlled,
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    ).fetchRecent(forceRefresh: true);
    await Future<void>.delayed(Duration.zero);
    blocks.emitUnknown();
    controlled.emitServer!(<FakeDocRow>[row]);

    expect((await pending).data, isEmpty);
    expect(cache.snapshots['wotd/archive']!.payload, same(savedSnapshot));

    blocks.completeInitial(<String>{});
    controlled.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final Result<List<WotdPastPick>> offline = await WallOfTheDayRepositoryImpl(
      controlled,
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    ).fetchRecent(forceRefresh: true);
    expect(offline.data?.single.wallpaper.id, 'wall-a');
  });

  test('a cached yesterday pointer retains yesterday and a missing date never becomes today', () async {
    final yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': yesterday,
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('logical-id', url: '')));
    final cache = FakeFeedCacheLocalDataSource();
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks, feedCacheLocal: cache);
    expect(
      (await repo.fetchToday()).data?.featuredDayUtc,
      DateTime.utc(yesterday.year, yesterday.month, yesterday.day),
    );
    expect(await repo.readCachedToday(), isNull);
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{'wallId': 'wall-doc-1'};
    expect((await repo.fetchToday()).data, isNull);
  });

  test('hides a cached pick once its creator becomes blocked, without a refetch', () async {
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer(
      (_) async => Result.success(
        const PrismWallpaper(
          core: WallpaperCore(
            id: 'wall-1',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.com/wall-1.jpg',
            thumbnailUrl: 'https://example.com/wall-1-thumb.jpg',
            authorUid: 'creator-uid',
          ),
          review: true,
        ),
      ),
    );
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo);

    final firstFetch = await repo.fetchToday();
    expect(firstFetch.data?.wallId, 'wall-1', reason: 'not blocked yet, so the pick shows');

    // The caller blocks the creator; a later screen visit re-fetches WOTD, hitting the
    // repo's own day-scoped cache (no further prismRepository.fetchByDocumentId call).
    blockRepo.completeInitial(<String>{'creator-uid'});
    final secondFetch = await repo.fetchToday();

    expect(secondFetch.data, isNull, reason: 'the cached pick must disappear once its creator is blocked');
    verify(() => prismRepository.fetchByDocumentId('wall-doc-1')).called(1);
  });

  test('protected today and archive previews retain empty originals online and offline', () async {
    firestoreClient = _WotdMetadataFirestoreClient()..docs.addAll(firestoreClient.docs);
    final today = DateTime.now().toUtc();
    const thumb =
        'https://images.example.com/previews/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.img';
    const protected = PrismWallpaper(
      core: WallpaperCore(id: 'wall-1', source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: thumb),
      firestoreDocumentId: 'wall-doc-1',
      review: true,
    );
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    firestoreClient.docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{
      'wall-doc-1': _wallDoc('wall-1', url: '', thumbnailUrl: thumb),
    };
    firestoreClient.onQuery = (_) => <FakeDocRow>[
      (id: 'today', data: <String, dynamic>{'wallId': 'wall-doc-1', 'date': today.toIso8601String()}),
    ];
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer((_) async => Result.success(protected));
    final cache = FakeFeedCacheLocalDataSource();
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks, feedCacheLocal: cache);
    final pick = (await repo.fetchToday()).data!;
    expect(pick.wallId, 'wall-1');
    expect(pick.url, isEmpty);
    expect(pick.thumbnailUrl, thumb);
    final archive = (await repo.fetchRecent()).data!.single;
    expect(archive.wallpaper.fullUrl, isEmpty);
    expect(archive.wallpaper.thumbnailUrl, thumb);
    final offline = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    );
    final cached = (await offline.fetchToday()).data!;
    expect(cached.url, isEmpty);
    expect(cached.thumbnailUrl, thumb);
  });

  test('reads the pointer without cache-first so a new daily pick shows', () async {
    final client = _StaleCacheFirestoreClient(docs: firestoreClient.docs);
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-2'),
    ).thenAnswer((_) async => Result.success(_wall('wall-2')));
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(client, prismRepository, blockRepo);

    expect((await repo.fetchToday()).data?.wallId, 'wall-1');

    client.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-2',
      'date': DateTime.utc(2026),
    };
    expect((await repo.fetchToday()).data?.wallId, 'wall-2');
  });

  test('a current-day snapshot restores after a repository restart when the pointer is offline', () async {
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final FeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final first = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await first.fetchToday()).data?.wallId, 'wall-1');

    final restarted = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );

    expect((await restarted.fetchToday()).data?.wallId, 'wall-1');
  });

  test('an offline cached pick waits for the current owner block snapshot', () async {
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer(
      (_) async => Result.success(
        const PrismWallpaper(
          core: WallpaperCore(
            id: 'wall-1',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.com/wall-1.jpg',
            thumbnailUrl: 'https://example.com/wall-1-thumb.jpg',
            authorUid: 'blocked-uid',
          ),
          review: true,
        ),
      ),
    );
    final FeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final FakeUserBlockRepository unblocked = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final first = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, unblocked, feedCacheLocal: cache);
    expect((await first.fetchToday()).data?.wallId, 'wall-1');

    final _DelayedBlockRepository blocks = _DelayedBlockRepository();
    final restarted = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blocks,
      feedCacheLocal: cache,
    );
    final Future<Result<WallOfTheDayEntity?>> pending = restarted.fetchToday();
    await Future<void>.delayed(Duration.zero);
    blocks.snapshot.complete(KnownBlockedCreators(<String>{'blocked-uid'}));

    expect((await pending).data, isNull);
  });

  test('an older saved pick is never returned as today', () async {
    final DateTime yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': yesterday.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final FeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final previousDay = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await previousDay.fetchToday()).data?.wallId, 'wall-1');
    final restarted = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );

    expect((await restarted.fetchToday()).data, isNull);
  });

  test('same pointer reuses the day cache, then changed featured day refreshes the wall', () async {
    var fetchCount = 0;
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer((_) async {
      fetchCount++;
      return Result.success(_wall('wall-1', url: 'https://example.com/version-$fetchCount.jpg'));
    });
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo);

    expect((await repo.fetchToday()).data?.url, 'https://example.com/version-1.jpg');
    expect((await repo.fetchToday()).data?.url, 'https://example.com/version-1.jpg');
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': DateTime.utc(2026, 1, 2),
    };
    expect((await repo.fetchToday()).data?.url, 'https://example.com/version-2.jpg');

    verify(() => prismRepository.fetchByDocumentId('wall-doc-1')).called(2);
  });

  test('missing and empty pointers return an empty result', () async {
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-2'),
    ).thenAnswer((_) async => Result.success(_wall('wall-2')));
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo);

    expect((await repo.fetchToday()).data?.wallId, 'wall-1');
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!.remove('current');
    expect((await repo.fetchToday()).data, isNull);

    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': '',
      'date': DateTime.utc(2026),
    };
    expect((await repo.fetchToday()).data, isNull);

    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-2',
      'date': DateTime.utc(2026),
    };
    expect((await repo.fetchToday()).data?.wallId, 'wall-2');
    verify(() => prismRepository.fetchByDocumentId('wall-doc-1')).called(1);
    verify(() => prismRepository.fetchByDocumentId('wall-doc-2')).called(1);
  });

  test('an authoritative missing pointer tombstones the durable today snapshot', () async {
    final Directory directory = Directory.systemTemp.createTempSync('wotd_missing_pointer_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
      store: DurableJsonStore('wotd_missing_pointer_test', directory: directory),
    );
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final first = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await first.fetchToday()).data?.wallId, 'wall-1');

    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!.remove('current');
    expect((await first.fetchToday(forceRefresh: true)).data, isNull);

    final restarted = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );
    expect((await restarted.fetchToday()).isFailure, isTrue);
  });

  test('a transient today lookup uses only a saved snapshot for the same pointer and day', () async {
    final Directory directory = Directory.systemTemp.createTempSync('wotd_transient_wall_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
      store: DurableJsonStore('wotd_transient_wall_test', directory: directory),
    );
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final saved = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await saved.fetchToday()).data?.wallId, 'wall-1');

    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-2',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-2'),
    ).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
    final changedPointer = await WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    ).fetchToday(forceRefresh: true);
    expect(changedPointer.isFailure, isTrue, reason: 'a different pointer must not reuse the prior pick');

    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
    final matchingPointer = await WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    ).fetchToday(forceRefresh: true);
    expect(matchingPointer.data?.wallId, 'wall-1');
  });

  for (final ({String name, Result<PrismWallpaper?> invalidWall}) invalidCase
      in <({String name, Result<PrismWallpaper?> invalidWall})>[
        (name: 'missing wall', invalidWall: Result.success<PrismWallpaper?>(null)),
        (
          name: 'no image',
          invalidWall: Result.success<PrismWallpaper?>(_wall('wall-empty', url: '', thumbnailUrl: '')),
        ),
        (
          name: 'unreviewed wall',
          invalidWall: Result.success<PrismWallpaper?>(
            PrismWallpaper(
              core: WallpaperCore(
                id: 'wall-unreviewed',
                source: WallpaperSource.prism,
                fullUrl: 'https://example.com/wall-unreviewed.jpg',
                thumbnailUrl: 'https://example.com/wall-unreviewed-thumb.jpg',
              ),
              review: false,
            ),
          ),
        ),
      ]) {
    test('a successful ${invalidCase.name} lookup tombstones the durable today snapshot', () async {
      final Directory directory = Directory.systemTemp.createTempSync('wotd_invalid_wall_test');
      addTearDown(() => directory.deleteSync(recursive: true));
      final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
        store: DurableJsonStore('wotd_invalid_wall_test', directory: directory),
      );
      final DateTime today = DateTime.now().toUtc();
      firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
        'wallId': 'wall-doc-1',
        'date': today.toIso8601String(),
      };
      when(
        () => prismRepository.fetchByDocumentId('wall-doc-1'),
      ).thenAnswer((_) async => Result.success(_wall('wall-old')));
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final saved = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
      expect((await saved.fetchToday()).data?.wallId, 'wall-old');

      firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
        'wallId': 'wall-doc-2',
        'date': today.toIso8601String(),
      };
      when(() => prismRepository.fetchByDocumentId('wall-doc-2')).thenAnswer((_) async => invalidCase.invalidWall);
      expect(
        (await WallOfTheDayRepositoryImpl(
          firestoreClient,
          prismRepository,
          blockRepo,
          feedCacheLocal: cache,
        ).fetchToday(forceRefresh: true)).data,
        isNull,
      );

      when(
        () => prismRepository.fetchByDocumentId('wall-doc-2'),
      ).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
      final retry = await WallOfTheDayRepositoryImpl(
        firestoreClient,
        prismRepository,
        blockRepo,
        feedCacheLocal: cache,
      ).fetchToday(forceRefresh: true);
      expect(retry.isFailure, isTrue, reason: 'the old pick must not be revived after restart');
    });
  }

  test('a pointer transport failure without a saved pick remains a failure', () async {
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final repo = WallOfTheDayRepositoryImpl(_OfflinePointerFirestoreClient(), prismRepository, blockRepo);

    final result = await repo.fetchToday();

    expect(result.isFailure, isTrue);
    expect(result.failure, isA<ServerFailure>());
  });

  test('a no-app startup error keeps the saved pick and readCachedToday still returns it', () async {
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final FeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    await WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache).fetchToday();

    final early = WallOfTheDayRepositoryImpl(
      _NoAppPointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );
    expect((await early.fetchToday()).data?.wallId, 'wall-1');

    final restarted = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );
    expect((await restarted.readCachedToday())?.wallId, 'wall-1');
  });

  test('readCachedToday is null when nothing is saved, without waiting for the block load', () async {
    final blockRepo = FakeUserBlockRepository.pending();
    final repo = WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      blockRepo,
      feedCacheLocal: FakeFeedCacheLocalDataSource(),
    );

    expect(await repo.readCachedToday(), isNull);
  });

  test('readCachedToday excludes a creator blocked while the disk read was pending', () async {
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current']!['date'] = DateTime.now()
        .toUtc()
        .toIso8601String();
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer(
      (_) async => Result.success(
        const PrismWallpaper(
          core: WallpaperCore(
            id: 'wall-1',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.com/wall-1.jpg',
            thumbnailUrl: 'https://example.com/wall-1-thumb.jpg',
            authorUid: 'creator-uid',
          ),
          review: true,
        ),
      ),
    );
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final cache = _DelayedFeedCache();
    final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await repo.fetchToday(forceRefresh: true)).data, isNotNull);

    final pending = repo.readCachedToday();
    blockRepo.completeInitial(<String>{'creator-uid'});
    cache.release.complete();

    expect(await pending, isNull);
  });

  test('readCachedToday waits for initial blocks before exposing a cached creator', () async {
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current']!['date'] = DateTime.now()
        .toUtc()
        .toIso8601String();
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer(
      (_) async => Result.success(
        const PrismWallpaper(
          core: WallpaperCore(
            id: 'wall-1',
            source: WallpaperSource.prism,
            fullUrl: 'https://example.com/wall-1.jpg',
            thumbnailUrl: '',
            authorUid: 'creator-uid',
          ),
          review: true,
        ),
      ),
    );
    final cache = FakeFeedCacheLocalDataSource();
    await WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      feedCacheLocal: cache,
    ).fetchToday();
    final blocks = FakeUserBlockRepository.pending();
    bool returned = false;
    final pending = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blocks, feedCacheLocal: cache)
        .readCachedToday()
        .then((wall) {
          returned = true;
          return wall;
        });
    await Future<void>.delayed(Duration.zero);
    expect(returned, isFalse);
    blocks.completeInitial(<String>{'creator-uid'});

    expect(await pending, isNull);
  });

  test('a permission-denied pointer tombstones the saved today snapshot across restart', () async {
    final Directory directory = Directory.systemTemp.createTempSync('wotd_denied_pointer_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
      store: DurableJsonStore('wotd_denied_pointer_test', directory: directory),
    );
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1')));
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    final saved = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await saved.fetchToday()).data?.wallId, 'wall-1');

    final denied = await WallOfTheDayRepositoryImpl(
      _DeniedPointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    ).fetchToday(forceRefresh: true);
    expect(denied.isFailure, isTrue);
    expect(denied.failure?.code, 'permission-denied');

    final restarted = await WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    ).fetchToday();
    expect(restarted.isFailure, isTrue, reason: 'permission denial must not let a restart resurrect the pick');
  });

  for (final ({String name, Result<PrismWallpaper?> firstAttempt}) retryCase
      in <({String name, Result<PrismWallpaper?> firstAttempt})>[
        (name: 'missing wall', firstAttempt: Result.success<PrismWallpaper?>(null)),
        (name: 'wall fetch failure', firstAttempt: Result.error<PrismWallpaper?>(const NetworkFailure('offline'))),
      ]) {
    test('${retryCase.name} can be retried and return the new wall', () async {
      var fetchCount = 0;
      when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer((_) async {
        fetchCount++;
        return fetchCount == 1 ? retryCase.firstAttempt : Result.success(_wall('wall-new'));
      });
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final repo = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo);

      final firstAttempt = await repo.fetchToday();
      final retry = await repo.fetchToday();

      if (retryCase.name == 'wall fetch failure') {
        expect(firstAttempt.isFailure, isTrue);
      } else {
        expect(firstAttempt.data, isNull);
      }
      expect(retry.data?.wallId, 'wall-new');
      verify(() => prismRepository.fetchByDocumentId('wall-doc-1')).called(2);
    });
  }

  group('fetchRecent', () {
    WallOfTheDayRepositoryImpl repoWith(
      List<FakeDocRow> rows, {
      Map<String, Map<String, dynamic>> wallDocs = const <String, Map<String, dynamic>>{},
      Object? wallsError,
      List<FakeDocRow> Function(FirestoreQuerySpec spec)? onWallsQuery,
    }) {
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => rows,
        docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs},
        onWallsQuery: onWallsQuery,
      )..wallsQueryError = wallsError;
      return WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
    }

    test('short-circuits on a fresh 24h archive without starting a Firestore query', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final _WotdMetadataFirestoreClient firstClient = _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[row],
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')},
        },
      );
      await WallOfTheDayRepositoryImpl(firstClient, prismRepository, blockRepo, feedCacheLocal: cache).fetchRecent();

      final _WotdMetadataFirestoreClient secondClient = _WotdMetadataFirestoreClient();
      final Result<List<WotdPastPick>> cachedResult = await WallOfTheDayRepositoryImpl(
        secondClient,
        prismRepository,
        blockRepo,
        feedCacheLocal: cache,
      ).fetchRecent();

      expect(cachedResult.data?.single.wallpaper.id, 'wall-a');
      expect(secondClient.querySpecs, isEmpty, reason: 'fresh 24h archive must skip Firestore reads');
    });

    test('uses a unary server query bounded by timeout instead of an 8s Watch stream', () {
      fakeAsync((async) {
        final _ControlledWotdMetadataClient client = _ControlledWotdMetadataClient();
        final WallOfTheDayRepositoryImpl repo = WallOfTheDayRepositoryImpl(
          client,
          prismRepository,
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
          feedCacheLocal: FakeFeedCacheLocalDataSource(),
        );
        Result<List<WotdPastPick>>? result;

        unawaited(repo.fetchRecent().then((value) => result = value));
        async.flushMicrotasks();
        expect(client.querySpecs.single.cachePolicy, FirestoreCachePolicy.serverOnly);
        async.elapse(const Duration(seconds: 6));
        async.flushMicrotasks();

        expect(result?.isFailure, isTrue);
      });
    });

    test('unary error returns a failure promptly without dangling subscriptions', () {
      fakeAsync((async) {
        final _ControlledWotdMetadataClient client = _ControlledWotdMetadataClient();
        final WallOfTheDayRepositoryImpl repo = WallOfTheDayRepositoryImpl(
          client,
          prismRepository,
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
          feedCacheLocal: FakeFeedCacheLocalDataSource(),
        );
        Result<List<WotdPastPick>>? result;

        unawaited(repo.fetchRecent().then((value) => result = value));
        async.flushMicrotasks();
        client.emitError!(StateError('query failed'));
        async.flushMicrotasks();

        expect(result?.isFailure, isTrue);
      });
    });

    test('unary query resolves past_picks and writes the durable archive', () async {
      final _ControlledWotdMetadataClient client = _ControlledWotdMetadataClient()
        ..docs[FirebaseCollections.walls] = <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')};
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final WallOfTheDayRepositoryImpl repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      );

      final Future<Result<List<WotdPastPick>>> pending = repo.fetchRecent();
      await Future<void>.delayed(Duration.zero);
      client.emitServer!(<FakeDocRow>[row]);
      final Result<List<WotdPastPick>> result = await pending;

      expect(result.data?.map((pick) => pick.wallpaper.id), <String>['wall-a']);
      verifyNever(() => prismRepository.fetchByDocumentId(any()));
      expect(client.querySpecs.where((s) => s.collection == FirebaseCollections.walls), hasLength(1));
      expect(cache.scopes, contains('wotd/archive'));
    });

    test('reads past_picks newest first, 30 at a time, with the wotd source tag', () async {
      final client = _WotdMetadataFirestoreClient();
      final repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      final result = await repo.fetchRecent();

      expect(result.data, isEmpty);
      final spec = client.querySpecs.single;
      expect(spec.collection, 'past_picks');
      expect(spec.sourceTag, 'wotd.past_picks');
      expect(spec.limit, 30);
      expect(spec.orderBy.single.field, 'date');
      expect(spec.orderBy.single.descending, isTrue);
    });

    test('archive stays within the encoded feed snapshot limit and keeps newest picks', () async {
      final List<FakeDocRow> rows = List<FakeDocRow>.generate(
        10,
        (index) => (
          id: '2026-01-${(10 - index).toString().padLeft(2, '0')}',
          data: <String, dynamic>{'wallId': 'doc-$index', 'date': DateTime.utc(2026, 1, 10 - index)},
        ),
      );
      final Map<String, Map<String, dynamic>> wallDocs = <String, Map<String, dynamic>>{
        for (var index = 0; index < 10; index++)
          'doc-$index': _wallDoc('wall-$index', title: 'x' * (index == 0 ? 600000 : 70000)),
      };
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final WallOfTheDayRepositoryImpl repo = WallOfTheDayRepositoryImpl(
        _WotdMetadataFirestoreClient(
          onQuery: (_) => rows,
          docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs},
        ),
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      );

      expect((await repo.fetchRecent()).data, hasLength(10));
      final Object? payload = cache.snapshots['wotd/archive']!.payload;
      final List<Object?> saved = (payload as Map<String, Object?>)['picks']! as List<Object?>;
      final int encodedSnapshotBytes = utf8
          .encode(
            jsonEncode(<String, Object?>{
              'cachedAtUtc': cache.snapshots['wotd/archive']!.cachedAtUtc.toIso8601String(),
              'ttlHours': cache.snapshots['wotd/archive']!.ttlHours,
              'payload': payload,
            }),
          )
          .length;

      expect(saved.length, lessThan(10));
      expect(encodedSnapshotBytes, lessThanOrEqualTo(FeedCacheLocalDataSource.maxSnapshotBytes));
      expect((saved.first as Map<String, dynamic>)['item']['id'], 'wall-1');
    });

    for (final ({String name, List<FakeDocRow> rows}) cacheCase in <({String name, List<FakeDocRow> rows})>[
      (name: 'empty', rows: const <FakeDocRow>[]),
      (
        name: 'partial',
        rows: <FakeDocRow>[
          (id: '2026-01-04', data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)}),
        ],
      ),
    ]) {
      test('a cache-only ${cacheCase.name} query preserves the saved archive across restart', () async {
        final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
        final List<FakeDocRow> serverRows = <FakeDocRow>[
          for (final String id in <String>['doc-a', 'doc-b'])
            (id: id, data: <String, Object?>{'wallId': id, 'date': DateTime.utc(2026, 1, 4)}),
        ];
        final Map<String, Map<String, Object?>> wallDocs = <String, Map<String, Object?>>{
          for (final String id in <String>['doc-a', 'doc-b']) id: _wallDoc('wall-$id'),
        };
        final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
        final _WotdMetadataFirestoreClient authoritative = _WotdMetadataFirestoreClient(
          onQuery: (_) => serverRows,
          docs: <String, Map<String, Map<String, Object?>>>{FirebaseCollections.walls: wallDocs},
        );
        final WallOfTheDayRepositoryImpl writer = WallOfTheDayRepositoryImpl(
          authoritative,
          prismRepository,
          blockRepo,
          feedCacheLocal: cache,
        );
        expect((await writer.fetchRecent()).data, hasLength(2));
        final Object? savedPayload = cache.snapshots['wotd/archive']!.payload;
        _expireArchive(cache);

        final _WotdMetadataFirestoreClient cacheOnly = _WotdMetadataFirestoreClient(
          cacheOnly: true,
          onQuery: (_) => cacheCase.rows,
          docs: <String, Map<String, Map<String, Object?>>>{FirebaseCollections.walls: wallDocs},
        );
        final Result<List<WotdPastPick>> stale = await WallOfTheDayRepositoryImpl(
          cacheOnly,
          prismRepository,
          blockRepo,
          feedCacheLocal: cache,
        ).fetchRecent();
        expect(stale.data?.map((pick) => pick.wallpaper.id), <String>['wall-doc-a', 'wall-doc-b']);
        expect(cacheOnly.archiveUnaryQueries.single.cachePolicy, FirestoreCachePolicy.serverOnly);
        expect(cache.snapshots['wotd/archive']!.payload, savedPayload);

        final _WotdMetadataFirestoreClient offlineRestart = _WotdMetadataFirestoreClient(cacheOnly: true);
        final Result<List<WotdPastPick>> restarted = await WallOfTheDayRepositoryImpl(
          offlineRestart,
          prismRepository,
          blockRepo,
          feedCacheLocal: cache,
        ).fetchRecent();
        expect(offlineRestart.archiveUnaryQueries.single.cachePolicy, FirestoreCachePolicy.serverOnly);
        expect(restarted.data?.map((pick) => pick.wallpaper.id), <String>['wall-doc-a', 'wall-doc-b']);
        expect(cache.snapshots['wotd/archive']!.payload, savedPayload);
      });
    }

    for (final bool forceRefresh in <bool>[true, false]) {
      test(
        'an authoritative empty query clears the archive and stays empty offline (refresh: $forceRefresh)',
        () async {
          final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
          final FakeDocRow row = (
            id: '2026-01-04',
            data: <String, Object?>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
          );
          final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
          await WallOfTheDayRepositoryImpl(
            _WotdMetadataFirestoreClient(
              onQuery: (_) => <FakeDocRow>[row],
              docs: <String, Map<String, Map<String, Object?>>>{
                FirebaseCollections.walls: <String, Map<String, Object?>>{'doc-a': _wallDoc('wall-a')},
              },
            ),
            prismRepository,
            blockRepo,
            feedCacheLocal: cache,
          ).fetchRecent();

          _expireArchive(cache);
          final _WotdMetadataFirestoreClient authoritative = _WotdMetadataFirestoreClient();
          final Result<List<WotdPastPick>> empty = await WallOfTheDayRepositoryImpl(
            authoritative,
            prismRepository,
            blockRepo,
            feedCacheLocal: cache,
          ).fetchRecent(forceRefresh: forceRefresh);
          expect(authoritative.archiveUnaryQueries.single.cachePolicy, FirestoreCachePolicy.serverOnly);
          expect(empty.data, isEmpty);
          _expireArchive(cache);
          final _WotdMetadataFirestoreClient offlineRestart = _WotdMetadataFirestoreClient(cacheOnly: true);
          final Result<List<WotdPastPick>> restarted = await WallOfTheDayRepositoryImpl(
            offlineRestart,
            prismRepository,
            blockRepo,
            feedCacheLocal: cache,
          ).fetchRecent();
          expect(offlineRestart.archiveUnaryQueries.single.cachePolicy, FirestoreCachePolicy.serverOnly);
          expect(restarted.data, isEmpty);
        },
      );
    }

    test('a small cached archive does not cover a larger limit, but a larger one covers a smaller limit', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (spec) => <FakeDocRow>[
          for (int i = 0; i < 3 && i < spec.limit!; i++)
            (id: '2026-01-0${4 - i}', data: <String, Object?>{'wallId': 'doc-$i'}),
        ],
        docs: <String, Map<String, Map<String, Object?>>>{
          FirebaseCollections.walls: <String, Map<String, Object?>>{
            for (int i = 0; i < 3; i++) 'doc-$i': _wallDoc('wall-$i'),
          },
        },
      );
      WallOfTheDayRepositoryImpl open() =>
          WallOfTheDayRepositoryImpl(client, prismRepository, blockRepo, feedCacheLocal: cache);
      Iterable<int?> archiveQueryLimits() =>
          client.querySpecs.where((spec) => spec.sourceTag == 'wotd.past_picks').map((spec) => spec.limit);

      expect((await open().fetchRecent(limit: 1)).data?.map((pick) => pick.wallpaper.id), <String>['wall-0']);
      expect((await open().fetchRecent()).data?.map((pick) => pick.wallpaper.id), <String>[
        'wall-0',
        'wall-1',
        'wall-2',
      ]);
      expect(archiveQueryLimits(), <int>[1, 30]);
      expect((await open().fetchRecent(limit: 1)).data?.map((pick) => pick.wallpaper.id), <String>['wall-0']);
      expect(archiveQueryLimits(), <int>[1, 30], reason: 'a covered limit needs no additional read');
    });

    test('stale archive revalidates via unary diskFirst and falls back to archive on transient error', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});

      await WallOfTheDayRepositoryImpl(
        _WotdMetadataFirestoreClient(
          onQuery: (_) => <FakeDocRow>[row],
          docs: <String, Map<String, Map<String, dynamic>>>{
            FirebaseCollections.walls: <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')},
          },
        ),
        prismRepository,
        blockRepo,
        feedCacheLocal: cache,
      ).fetchRecent();
      // Expire the 24h archive snapshot so fetchRecent revalidates.
      final FeedSnapshot old = cache.snapshots['wotd/archive']!;
      cache.snapshots['wotd/archive'] = FeedSnapshot(
        payload: old.payload,
        cachedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
        ttlHours: old.ttlHours,
      );

      final Result<List<WotdPastPick>> offlineFallback = await WallOfTheDayRepositoryImpl(
        _WotdMetadataFirestoreClient()..queryError = FirestoreError(code: 'unavailable', message: 'offline'),
        prismRepository,
        blockRepo,
        feedCacheLocal: cache,
      ).fetchRecent();
      expect(offlineFallback.data?.single.wallpaper.id, 'wall-a');
    });

    test('resolves each pick to its wall, keeps the order, and skips walls that are gone or not reviewed', () async {
      final repo = repoWith(
        <FakeDocRow>[
          (id: '2026-01-04', data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)}),
          (id: '2026-01-03', data: <String, dynamic>{'wallId': 'doc-gone', 'date': DateTime.utc(2026, 1, 3)}),
          (id: '2026-01-02', data: <String, dynamic>{'wallId': 'doc-hidden', 'date': DateTime.utc(2026, 1, 2)}),
          (id: '2026-01-01', data: <String, dynamic>{'wallId': 'doc-b'}),
        ],
        wallDocs: <String, Map<String, dynamic>>{
          'doc-a': _wallDoc('a'),
          'doc-hidden': _wallDoc('hidden', review: false),
          'doc-b': _wallDoc('b'),
        },
      );

      final picks = (await repo.fetchRecent()).data!;

      expect(picks.map((pick) => pick.wallpaper.id), <String>['a', 'b']);
      expect(picks.first.date, DateTime.utc(2026, 1, 4));
      expect(picks.last.date, DateTime.parse('2026-01-01'), reason: 'a pick with no date field uses its doc id');
    });

    test('a pointer with no wall id or no usable date is skipped without a lookup', () async {
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[
          (id: '2026-01-04', data: <String, dynamic>{'wallId': '', 'date': DateTime.utc(2026, 1, 4)}),
          (id: 'not-a-date', data: <String, dynamic>{'wallId': 'doc-a'}),
        ],
      );
      final repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      expect((await repo.fetchRecent()).data, isEmpty);
      expect(client.querySpecs.where((s) => s.collection == FirebaseCollections.walls), isEmpty);
      verifyNever(() => prismRepository.fetchByDocumentId(any()));
    });

    test('a failed query is an error with a message the user can read', () async {
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient()
        ..queryError = StateError('[cloud_firestore/unavailable] offline');
      final repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      final result = await repo.fetchRecent();

      expect(result.failure!.message, "Couldn't load past picks. Check your connection and try again.");
    });

    test('when every wall lookup fails the archive reports the failure instead of an empty list', () async {
      final repo = repoWith(<FakeDocRow>[
        (id: '2026-01-04', data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)}),
      ], wallsError: FirestoreError(code: 'unavailable', message: 'offline'));

      expect((await repo.fetchRecent()).isFailure, isTrue);
    });

    test('one failed batch among good ones only drops picks from the failing batch', () async {
      final List<FakeDocRow> rows = <FakeDocRow>[
        for (int i = 0; i < 31; i++)
          (
            id: '2026-01-${(31 - i).toString().padLeft(2, '0')}',
            data: <String, dynamic>{'wallId': 'doc-$i', 'date': DateTime.utc(2026, 1, 31 - i)},
          ),
      ];
      final repo = repoWith(
        rows,
        onWallsQuery: (spec) {
          final List<Object?> ids =
              spec.filters.singleWhere((filter) => filter.op == FirestoreFilterOp.whereIn).value! as List<Object?>;
          if (ids.contains('doc-30')) throw FirestoreError(code: 'unavailable', message: 'offline');
          return <FakeDocRow>[for (final Object? id in ids) (id: id! as String, data: _wallDoc('w-$id'))];
        },
      );

      final List<WotdPastPick> picks = (await repo.fetchRecent(limit: 31)).data!;
      expect(picks, hasLength(30));
      expect(picks.first.wallpaper.id, 'w-doc-0');
    });

    test('transient lookup failures retain matching archive rows and remove confirmed missing rows', () async {
      final Directory directory = Directory.systemTemp.createTempSync('wotd_archive_test');
      addTearDown(() => directory.deleteSync(recursive: true));
      final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
        store: DurableJsonStore('wotd_archive_test', directory: directory),
      );
      final List<FakeDocRow> initialRows = <FakeDocRow>[
        for (int i = 0; i < 31; i++)
          (id: 'row-$i', data: <String, dynamic>{'wallId': 'doc-$i', 'date': DateTime.utc(2026, 1, 4)}),
      ];
      final Map<String, Map<String, dynamic>> wallDocs = <String, Map<String, dynamic>>{
        for (int i = 0; i < 31; i++) 'doc-$i': _wallDoc('wall-doc-$i'),
      };
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => initialRows,
        docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs},
      );
      WallOfTheDayRepositoryImpl createRepository(_WotdMetadataFirestoreClient c) => WallOfTheDayRepositoryImpl(
        c,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      );
      expect((await createRepository(client).fetchRecent(limit: 31)).data, hasLength(31));
      final FeedSnapshot archivedBefore = (await cache.read(source: 'wotd', scope: 'archive'))!;

      // Delete doc-1 in batch 1 and fail batch 2 (doc-30) transiently.
      final _WotdMetadataFirestoreClient partialClient = _WotdMetadataFirestoreClient(
        onQuery: (_) => initialRows,
        onWallsQuery: (spec) {
          final List<Object?> ids =
              spec.filters.singleWhere((filter) => filter.op == FirestoreFilterOp.whereIn).value! as List<Object?>;
          if (ids.contains('doc-30')) throw FirestoreError(code: 'unavailable', message: 'offline');
          return <FakeDocRow>[
            for (final Object? id in ids)
              if (id != 'doc-1') (id: id! as String, data: _wallDoc('wall-$id')),
          ];
        },
      );
      final List<WotdPastPick> picks = (await createRepository(
        partialClient,
      ).fetchRecent(limit: 31, forceRefresh: true)).data!;
      final FeedSnapshot archivedAfter = (await cache.read(source: 'wotd', scope: 'archive'))!;

      expect(picks, hasLength(30));
      expect(picks.any((pick) => pick.wallpaper.id == 'wall-doc-1'), isFalse);
      expect(picks.any((pick) => pick.wallpaper.id == 'wall-doc-30'), isTrue);
      expect(archivedAfter.payload, isNot(archivedBefore.payload));

      final _WotdMetadataFirestoreClient offlineClient = _WotdMetadataFirestoreClient(onQuery: (_) => initialRows)
        ..wallsQueryError = FirestoreError(code: 'unavailable', message: 'offline');
      final List<WotdPastPick> afterRestart = (await createRepository(offlineClient).fetchRecent(limit: 31)).data!;
      expect(afterRestart, hasLength(30));
      expect(afterRestart.any((pick) => pick.wallpaper.id == 'wall-doc-1'), isFalse);
      expect(afterRestart.any((pick) => pick.wallpaper.id == 'wall-doc-30'), isTrue);
    });

    for (final bool wallsFail in <bool>[true, false]) {
      test('an archive without every wall is not saved as new (${wallsFail ? 'failed read' : 'SDK disk'})', () async {
        final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
        final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
        FakeDocRow row(String id, int day) =>
            (id: id, data: <String, dynamic>{'wallId': 'doc-$id', 'date': DateTime.utc(2026, 1, day)});
        WallOfTheDayRepositoryImpl repo(_WotdMetadataFirestoreClient client) =>
            WallOfTheDayRepositoryImpl(client, prismRepository, blockRepo, feedCacheLocal: cache);
        final Map<String, Map<String, Map<String, dynamic>>> docs = <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            'doc-a': _wallDoc('wall-a'),
            'doc-b': _wallDoc('wall-b'),
          },
        };
        await repo(_WotdMetadataFirestoreClient(onQuery: (_) => <FakeDocRow>[row('a', 4)], docs: docs)).fetchRecent();

        // The list loads, then the connection drops. The SDK disk holds only the older wall.
        final List<FakeDocRow> rows = <FakeDocRow>[row('b', 5), row('a', 4)];
        final Result<List<WotdPastPick>> dropped = await repo(
          _WotdMetadataFirestoreClient(
            onQuery: (_) => rows,
            onWallsQuery: (spec) => wallsFail || spec.cachePolicy == FirestoreCachePolicy.serverOnly
                ? throw FirestoreError(code: 'unavailable', message: 'offline')
                : <FakeDocRow>[(id: 'doc-a', data: _wallDoc('wall-a'))],
          ),
        ).fetchRecent(forceRefresh: true);
        expect(dropped.data!.map((pick) => pick.wallpaper.id), <String>['wall-a']);

        final Result<List<WotdPastPick>> online = await repo(
          _WotdMetadataFirestoreClient(onQuery: (_) => rows, docs: docs),
        ).fetchRecent();
        expect(online.data!.map((pick) => pick.wallpaper.id), <String>['wall-b', 'wall-a']);
      });
    }

    test('all transient lookup failures reuse the matching durable archive rows', () async {
      final Directory directory = Directory.systemTemp.createTempSync('wotd_all_error_test');
      addTearDown(() => directory.deleteSync(recursive: true));
      final FeedCacheLocalDataSource cache = FeedCacheLocalDataSource(
        store: DurableJsonStore('wotd_all_error_test', directory: directory),
      );
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[row],
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{'doc-a': _wallDoc('wall-a')},
        },
      );
      final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      await WallOfTheDayRepositoryImpl(client, prismRepository, blockRepo, feedCacheLocal: cache).fetchRecent();
      client.wallsQueryError = FirestoreError(code: 'unavailable', message: 'offline');

      final Result<List<WotdPastPick>> result = await WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        blockRepo,
        feedCacheLocal: cache,
      ).fetchRecent();

      expect(result.data?.map((pick) => pick.wallpaper.id), <String>['wall-a']);
    });

    test('authoritative lookup failures never reuse the archive', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(onQuery: (_) => <FakeDocRow>[row])
        ..wallsQueryError = FirestoreError(code: 'permission-denied', message: 'permission denied');
      final repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      );

      expect((await repo.fetchRecent()).isFailure, isTrue);
      expect(cache.snapshots, isEmpty);
    });

    test('cached picks wait for block hydration and exclude a newly blocked creator', () async {
      final FakeFeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
      final FakeDocRow row = (
        id: '2026-01-04',
        data: <String, dynamic>{'wallId': 'doc-a', 'date': DateTime.utc(2026, 1, 4)},
      );
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => <FakeDocRow>[row],
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            'doc-a': _wallDoc('wall-a', authorUid: 'creator-uid'),
          },
        },
      );
      final _DelayedBlockRepository hydratedBlocks = _DelayedBlockRepository();
      final WallOfTheDayRepositoryImpl cachedWriter = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      );
      await cachedWriter.fetchRecent();
      client.wallsQueryError = FirestoreError(code: 'unavailable', message: 'offline');
      final Future<Result<List<WotdPastPick>>> pending = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        hydratedBlocks,
        feedCacheLocal: cache,
      ).fetchRecent();
      var completed = false;
      unawaited(
        pending.then((_) {
          completed = true;
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);
      hydratedBlocks.snapshot.complete(KnownBlockedCreators(<String>{'creator-uid'}));

      expect((await pending).data, isEmpty);
      expect(((cache.snapshots['wotd/archive']!.payload! as Map<String, dynamic>)['picks'] as List), hasLength(1));

      final Result<List<WotdPastPick>> unblockedRestart = await WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        feedCacheLocal: cache,
      ).fetchRecent();
      expect(unblockedRestart.data?.single.wallpaper.id, 'wall-a');
    });

    test('batches 30 past picks into 1 whereIn(30) query on documentId without calling fetchByDocumentId', () async {
      final List<FakeDocRow> rows = List<FakeDocRow>.generate(
        30,
        (i) => (
          id: '2026-01-${(30 - i).toString().padLeft(2, '0')}',
          data: <String, dynamic>{'wallId': 'doc-$i', 'date': DateTime.utc(2026, 1, 30 - i)},
        ),
      );
      final Map<String, Map<String, dynamic>> wallDocs = <String, Map<String, dynamic>>{
        for (int i = 0; i < 30; i++) 'doc-$i': _wallDoc('wall-$i'),
      };
      final _WotdMetadataFirestoreClient client = _WotdMetadataFirestoreClient(
        onQuery: (_) => rows,
        docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs},
      );
      final repo = WallOfTheDayRepositoryImpl(
        client,
        prismRepository,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      final Result<List<WotdPastPick>> result = await repo.fetchRecent();

      expect(result.data, hasLength(30));
      expect(result.data!.first.wallpaper.id, 'wall-0');
      expect(result.data!.last.wallpaper.id, 'wall-29');
      verifyNever(() => prismRepository.fetchByDocumentId(any()));
      final List<FirestoreQuerySpec> wallQueries = client.querySpecs
          .where((spec) => spec.collection == FirebaseCollections.walls)
          .toList();
      expect(wallQueries, hasLength(1));
      final FirestoreFilter inFilter = wallQueries.single.filters.singleWhere(
        (filter) => filter.op == FirestoreFilterOp.whereIn,
      );
      expect(inFilter.field, firestoreDocumentIdField);
      expect(inFilter.value, hasLength(30));
    });
  });

  test('fetchToday returns today UTC disk cache without hitting Firestore and bypasses on forceRefresh', () async {
    final DateTime today = DateTime.now().toUtc();
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-1',
      'date': today.toIso8601String(),
    };
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-1'),
    ).thenAnswer((_) async => Result.success(_wall('wall-1', documentId: 'wall-doc-1')));
    final FeedCacheLocalDataSource cache = FakeFeedCacheLocalDataSource();
    final blockRepo = FakeUserBlockRepository.pending()..completeInitial(<String>{});

    final first = WallOfTheDayRepositoryImpl(firestoreClient, prismRepository, blockRepo, feedCacheLocal: cache);
    expect((await first.fetchToday()).data?.wallId, 'wall-1');
    verify(() => prismRepository.fetchByDocumentId('wall-doc-1')).called(1);

    // Cold-start instance backed by the same disk cache returns today's pick without hitting Firestore at all.
    final coldStart = WallOfTheDayRepositoryImpl(
      _OfflinePointerFirestoreClient(),
      prismRepository,
      blockRepo,
      feedCacheLocal: cache,
    );
    expect((await coldStart.fetchToday()).data?.wallId, 'wall-1');
    verifyNever(() => prismRepository.fetchByDocumentId(any()));

    // Explicit forceRefresh bypasses the disk cache and hits the network pointer (which fails on offline client).
    expect(
      (await coldStart.fetchToday(forceRefresh: true)).isFailure,
      isFalse,
      reason: 'transient fallback still applies',
    );
    // Force refresh against an authoritative live client hits Firestore again.
    when(
      () => prismRepository.fetchByDocumentId('wall-doc-2'),
    ).thenAnswer((_) async => Result.success(_wall('wall-2', documentId: 'wall-doc-2')));
    firestoreClient.docs[FirebaseCollections.wallOfTheDay]!['current'] = <String, dynamic>{
      'wallId': 'wall-doc-2',
      'date': today.toIso8601String(),
    };
    expect((await first.fetchToday(forceRefresh: true)).data?.wallId, 'wall-2');
    verify(() => prismRepository.fetchByDocumentId('wall-doc-2')).called(1);
  });

  test("today's pick carries the loaded wall, so the detail screen needs no second fetch", () async {
    final wall = _wall('wall-1');
    when(() => prismRepository.fetchByDocumentId('wall-doc-1')).thenAnswer((_) async => Result.success(wall));
    final repo = WallOfTheDayRepositoryImpl(
      firestoreClient,
      prismRepository,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );

    expect((await repo.fetchToday()).data?.wallpaper, same(wall));
  });
}
