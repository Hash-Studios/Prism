import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/fake_feed_cache_local_data_source.dart';
import '../../../../support/fake_firestore_client.dart';
import '../../../../support/offline_sdk_firestore_client.dart';
import '../../../../support/fake_user_block_repository.dart';

void main() {
  group('PrismWallpaperRepositoryImpl', () {
    final lookups = <String, Future<Result<Object?>> Function(PrismWallpaperRepositoryImpl)>{
      'category': (repo) => repo.fetchByCategory('Nature'),
      'streak shop': (repo) => repo.fetchStreakShopWallpapers(),
      'canonical id': (repo) => repo.fetchCanonicalById('wall-1'),
      'canonical ids': (repo) => repo.fetchCanonicalByIds(const <String>['wall-1']),
      'canonical document': (repo) => repo.fetchCanonicalByDocumentId('doc-1'),
      'id': (repo) => repo.fetchById('wall-1'),
      'document': (repo) => repo.fetchByDocumentId('doc-1'),
    };
    for (final lookup in lookups.entries) {
      test('${lookup.key} handles a late block failure after its wall read fails', () async {
        final firestore = _GatedLookupFirestore(_buildWallDocs(count: 1));
        final blockLoad = Completer<BlockedCreators>();
        final blocks = _TrackingBlocks(load: blockLoad.future);
        final repo = PrismWallpaperRepositoryImpl(firestore, FakeFeedCacheLocalDataSource(), blocks);
        final pending = lookup.value(repo);
        firestore.gate.completeError(StateError('wall read failed'));
        expect((await pending).isFailure, isTrue);
        blockLoad.completeError(StateError('block read failed'));
        await pumpEventQueue();
        expect(blocks.started, isTrue);
      });

      test('${lookup.key} overlaps wall and block reads but waits for filtering', () async {
        final docs = _buildWallDocs(count: 1);
        docs.single.data.addAll(<String, dynamic>{'originalProtected': true, 'wallpaper_url': ''});
        final firestore = _GatedLookupFirestore(docs);
        final blocks = _TrackingBlocks();
        final repo = PrismWallpaperRepositoryImpl(firestore, FakeFeedCacheLocalDataSource(), blocks);
        var completed = false;
        final pending = lookup.value(repo).then((result) {
          completed = true;
          return result;
        });
        await Future<void>.delayed(Duration.zero);
        final blockReadStarted = blocks.started;
        firestore.gate.complete();
        await Future<void>.delayed(Duration.zero);
        final publishedBeforeBlocks = completed;
        blocks.completeInitial(<String>{'creator1'});
        final result = await pending;
        expect(blockReadStarted, isTrue);
        expect(publishedBeforeBlocks, isFalse);
        expect(result.isSuccess, isTrue);
        expect(
          result.data,
          lookup.key == 'category' || lookup.key == 'streak shop' || lookup.key == 'canonical ids' ? isEmpty : isNull,
        );
      });
    }

    test('the streak shop is a failure while blocks are unknown, and offline with an incomplete SDK cache', () async {
      final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
      final unknown = PrismWallpaperRepositoryImpl(
        _walls(_buildWallDocs(count: 1)),
        FakeFeedCacheLocalDataSource(),
        blocks,
      );
      expect((await unknown.fetchStreakShopWallpapers()).isFailure, isTrue);

      final offline = PrismWallpaperRepositoryImpl(
        OfflineSdkFirestoreClient(),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      expect((await offline.fetchStreakShopWallpapers()).isFailure, isTrue);
    });

    test('a page paused in its cache append read cannot overwrite a refreshed snapshot', () async {
      final firestore = _walls(_buildWallDocs(count: 60));
      final cache = _DelayedReadCache();
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        cache,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      await repo.fetchFeed(refresh: true);
      cache.hold = true;
      final stale = repo.fetchFeed(refresh: false);
      await cache.started.future;
      await repo.fetchFeed(refresh: true);
      cache.release.complete();
      await stale;
      expect((cache.snapshots['prism/main']!.payload! as Map)['rows'] as List, hasLength(24));
      expect((await repo.fetchFeed(refresh: false)).data!.first.id, 'wall-25');
    });

    test('a failed refresh paused in cache fallback cannot restore a stale cursor', () async {
      final firestore = _walls(_buildWallDocs(count: 60));
      final cache = _DelayedReadCache();
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        cache,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      await repo.fetchFeed(refresh: true);
      await repo.fetchFeed(refresh: false);
      firestore.queryError = StateError('offline');
      cache.hold = true;
      final stale = repo.fetchFeed(refresh: true);
      await cache.started.future;
      firestore.queryError = null;
      await repo.fetchFeed(refresh: true);
      cache.release.complete();
      await stale;
      expect((await repo.fetchFeed(refresh: false)).data!.first.id, 'wall-25');
      expect(firestore.querySpecs.last.startAfterDocId, 'doc-24');
    });
    test('an old page cannot advance the refreshed cursor or append its cache', () async {
      final firestore = _DelayedPageFirestore(_buildWallDocs(count: 60));
      final cache = FakeFeedCacheLocalDataSource();
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        cache,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      await repo.fetchFeed(refresh: true);
      final stale = repo.fetchFeed(refresh: false);
      await firestore.started.future;
      await repo.fetchFeed(refresh: true);
      firestore.release.complete();
      await stale;
      expect((cache.snapshots['prism/main']!.payload! as Map)['rows'] as List, hasLength(24));
      final next = await repo.fetchFeed(refresh: false);
      expect(next.data!.first.id, 'wall-25');
      expect(next.data!.last.id, 'wall-48');
      expect(firestore.querySpecs.last.startAfterDocId, 'doc-24');
    });
    test('canonical document lookup is server-only and retains canonical wall identity', () async {
      final docs = _buildWallDocs(count: 1);
      docs.single.data.addAll(<String, dynamic>{'originalProtected': true, 'wallpaper_url': ''});
      final firestore = _walls(docs, matchIdField: true);
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      final result = await repo.fetchCanonicalByDocumentId('doc-1');

      expect(result.data?.id, 'wall-1');
      expect(result.data?.firestoreDocumentId, 'doc-1');
      expect(firestore.querySpecs.single.cachePolicy, FirestoreCachePolicy.serverOnly);
      expect(firestore.querySpecs.single.filters.first.field, firestoreDocumentIdField);
      expect((await repo.fetchCanonicalByDocumentId('missing')).data, isNull);
      firestore.queryError = FirestoreError(message: 'offline', code: 'unavailable');
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).failure, isA<NetworkFailure>());
      firestore.queryError = FirestoreError(message: 'denied', code: 'permission-denied');
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).isFailure, isTrue);
    });

    test('canonical document lookup rejects unsafe markers and blocked creators', () async {
      final docs = _buildWallDocs(count: 1);
      final repo = PrismWallpaperRepositoryImpl(
        _walls(docs, matchIdField: true),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      final data = docs.single.data;
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).data, isNull);
      data.addAll(<String, dynamic>{'originalProtected': true, 'wallpaper_url': '', 'review': false});
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).data, isNull);
      data['review'] = true;
      final blockedRepo = PrismWallpaperRepositoryImpl(
        _walls(docs, matchIdField: true),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{'creator1'}),
      );
      expect((await blockedRepo.fetchCanonicalByDocumentId('doc-1')).data, isNull);
      data['originalProtected'] = false;
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).data, isNull);
      data['originalProtected'] = true;
      data['wallpaper_url'] = 'https://example.com/unsafe.jpg';
      expect((await repo.fetchCanonicalByDocumentId('doc-1')).data, isNull);
    });

    test('canonical lookup requires server-only identity and current membership', () async {
      final docs = _buildWallDocs(count: 1);
      docs.single.data['collections'] = <String>['space'];
      final firestore = _walls(docs, matchIdField: true);
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      final result = await repo.fetchCanonicalById('wall-1');
      expect(result.data?.collections, <String>['space']);
      expect(firestore.querySpecs.single.cachePolicy, FirestoreCachePolicy.serverOnly);
      expect(firestore.querySpecs.single.limit, 2);
      expect((await repo.fetchCanonicalById('doc-1')).data, isNull);
      firestore.queryError = FirestoreError(message: 'offline', code: 'unavailable');
      expect((await repo.fetchCanonicalById('wall-1')).failure, isA<NetworkFailure>());
    });

    test('canonical lookup refuses duplicate identity', () async {
      final docs = _buildWallDocs(count: 2);
      docs[1].data['id'] = 'wall-1';
      final repo = PrismWallpaperRepositoryImpl(
        _walls(docs, matchIdField: true),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );
      expect((await repo.fetchCanonicalById('wall-1')).isFailure, isTrue);
    });

    group('fetchCanonicalByIds', () {
      test('chunks 65 wall ids into 3 whereIn(30) serverOnly queries', () async {
        final docs = _buildWallDocs(count: 65);
        final firestore = _walls(docs, matchIdField: true);
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final ids = List<String>.generate(65, (int i) => 'wall-${i + 1}');
        final result = await repo.fetchCanonicalByIds(ids);

        expect(result.isSuccess, isTrue, reason: '${result.failure}');
        expect(result.data, hasLength(65));
        expect(result.data!['wall-1']?.firestoreDocumentId, 'doc-1');
        expect(result.data!['wall-65']?.firestoreDocumentId, 'doc-65');
        expect(firestore.querySpecs, hasLength(3));
        final List<int> chunkSizes = firestore.querySpecs.map((spec) {
          expect(spec.collection, FirebaseCollections.walls);
          expect(spec.cachePolicy, FirestoreCachePolicy.serverOnly);
          final idFilter = spec.filters.singleWhere((f) => f.field == 'id');
          expect(idFilter.op, FirestoreFilterOp.whereIn);
          return (idFilter.value! as List<Object?>).length;
        }).toList();
        expect(chunkSizes, <int>[30, 30, 5]);
      });

      test('skips empty and duplicate ids', () async {
        final docs = _buildWallDocs(count: 2);
        final firestore = _walls(docs, matchIdField: true);
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        expect((await repo.fetchCanonicalByIds(const <String>['', '  '])).data, isEmpty);
        expect(firestore.querySpecs, isEmpty);

        final result = await repo.fetchCanonicalByIds(const <String>['wall-1', 'wall-1', ' wall-2 ', '']);
        expect(result.isSuccess, isTrue);
        expect(result.data!.keys, unorderedEquals(<String>['wall-1', 'wall-2']));
        expect(firestore.querySpecs.single.cachePolicy, FirestoreCachePolicy.serverOnly);
        final idFilter = firestore.querySpecs.single.filters.singleWhere((f) => f.field == 'id');
        expect(idFilter.value, <String>['wall-1', 'wall-2']);
      });

      test('omits ambiguous duplicate identities and blocked creators while returning valid walls', () async {
        final docs = _buildWallDocs(count: 4);
        docs[1].data['id'] = 'wall-1'; // duplicate identity for wall-1
        final firestore = _walls(docs, matchIdField: true);
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{'creator3'}),
        );

        final result = await repo.fetchCanonicalByIds(const <String>['wall-1', 'wall-3', 'wall-4', 'missing']);

        expect(result.isSuccess, isTrue);
        expect(result.data!.keys, <String>['wall-4']);
      });

      test('maps transient Firestore errors to NetworkFailure', () async {
        final firestore = _walls(_buildWallDocs(count: 1), matchIdField: true)
          ..queryError = FirestoreError(message: 'offline', code: 'unavailable');
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final result = await repo.fetchCanonicalByIds(const <String>['wall-1']);

        expect(result.failure, isA<NetworkFailure>());
      });
    });

    test('waits for blocked creators and refills filtered pages without skipping visible rows', () async {
      final firestore = _walls(_buildWallDocs(count: 30));
      final cache = FakeFeedCacheLocalDataSource();
      final blocks = FakeUserBlockRepository.pending();
      final repo = PrismWallpaperRepositoryImpl(firestore, cache, blocks);

      final Future<Result<List<PrismWallpaper>>> pending = repo.fetchFeed(refresh: true);
      await Future<void>.delayed(Duration.zero);

      expect(firestore.querySpecs, isEmpty);

      blocks.completeInitial(<String>{'creator1', 'creator2', 'creator3'});

      final firstPage = await pending;
      expect(firstPage.isSuccess, isTrue);
      expect(firstPage.data, hasLength(24));
      expect(firstPage.data!.first.core.id, 'wall-4');
      expect(firstPage.data!.last.core.id, 'wall-27');
      expect(repo.hasMore, isTrue);
      expect(firestore.querySpecs, hasLength(2));

      final secondPage = await repo.fetchFeed(refresh: false);
      expect(secondPage.isSuccess, isTrue);
      expect(secondPage.data!.map((wall) => wall.core.id).toList(growable: false), <String>[
        'wall-28',
        'wall-29',
        'wall-30',
      ]);
      expect(repo.hasMore, isFalse);
    });

    test('every page extends the durable snapshot, and a failed fetch-more stays an error', () async {
      final firestore = _walls(_buildWallDocs(count: 60));
      final cache = FakeFeedCacheLocalDataSource();
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        cache,
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      expect((await repo.fetchFeed(refresh: true)).isSuccess, isTrue);
      final firstSnapshot = cache.snapshots['prism/main'];
      expect(firstSnapshot, isNotNull);

      expect((await repo.fetchFeed(refresh: false)).isSuccess, isTrue);
      expect(cache.snapshots['prism/main'], isNot(same(firstSnapshot)));
      expect(((cache.snapshots['prism/main']!.payload! as Map)['rows'] as List), hasLength(48));

      firestore.queryError = StateError('offline');
      expect((await repo.fetchFeed(refresh: false)).isFailure, isTrue);
      expect(
        (await repo.fetchFeed(refresh: true)).data,
        hasLength(48),
        reason: 'a failed refresh still has all saved pages',
      );
    });

    test('streak shop queries the same field the wall docs are read from', () async {
      final firestore = _walls(<({String docId, Map<String, dynamic> data})>[
        (
          docId: 'doc-1',
          data: <String, dynamic>{
            ..._buildWallDocs(count: 1).single.data,
            'is_streak_exclusive': true,
            'required_streak_days': 3,
          },
        ),
      ]);
      final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      final repo = PrismWallpaperRepositoryImpl(firestore, FakeFeedCacheLocalDataSource(), blocks);

      final result = await repo.fetchStreakShopWallpapers();

      expect(firestore.querySpecs.last.filters.map((f) => f.field), contains('is_streak_exclusive'));
      expect(result.data!.single.isStreakExclusive, isTrue);
      expect(result.data!.single.requiredStreakDays, 3);
    });

    test('fetchById falls back to the doc id that Wall of the Day links carry', () async {
      final docs = _buildWallDocs(count: 2);
      docs[1].data['review'] = false;
      final repo = PrismWallpaperRepositoryImpl(
        _walls(docs, matchIdField: true),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      expect((await repo.fetchById('doc-1')).data?.core.id, 'wall-1');
      expect((await repo.fetchById('doc-2')).data, isNull, reason: 'unreviewed walls stay hidden');
      expect((await repo.fetchById('doc-404')).data, isNull);
    });

    test('fetchFeed with an unknown block list is a failure and reads no walls', () async {
      final firestore = _walls(_buildWallDocs(count: 3));
      final repo = PrismWallpaperRepositoryImpl(
        firestore,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..timeOutInitialLoad(),
      );

      final result = await repo.fetchFeed(refresh: true);

      expect(result.isFailure, isTrue);
      expect(firestore.querySpecs, isEmpty);
    });

    test('fetchById with an unknown block list hides a wall that has a creator', () async {
      final repo = PrismWallpaperRepositoryImpl(
        _walls(_buildWallDocs(count: 1), matchIdField: true),
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..timeOutInitialLoad(),
      );

      final result = await repo.fetchById('wall-1');

      expect(result.isFailure, isFalse);
      expect(result.data, isNull);
    });

    group('failures', () {
      const String offline = '[cloud_firestore/unavailable] The service is currently unavailable.';

      PrismWallpaperRepositoryImpl repoWith(FakeFirestoreClient firestore) => PrismWallpaperRepositoryImpl(
        firestore,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      );

      test('fetchById tells the user to check the connection and never shows the raw error', () async {
        final firestore = _walls(_buildWallDocs(count: 1))
          ..queryError = FirestoreError(message: offline, code: 'unavailable');

        final result = await repoWith(firestore).fetchById('wall-1');

        expect(result.failure, isA<NetworkFailure>());
        expect(result.failure!.message, wallpaperLoadFailureMessage);
        expect(result.failure!.message, isNot(contains('cloud_firestore')));
      });

      test('fetchByDocumentId reports the same user-facing message', () async {
        final firestore = _FailingGetFirestore();

        final result = await repoWith(firestore).fetchByDocumentId('doc-1');

        expect(result.failure, isA<NetworkFailure>());
        expect(result.failure!.message, wallpaperLoadFailureMessage);
      });

      test('a wall that does not exist is a success with no wall, not a failure', () async {
        final result = await repoWith(
          _walls(<({String docId, Map<String, dynamic> data})>[], matchIdField: true),
        ).fetchById('missing');

        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('fetchById keeps a failed doc id lookup a failure instead of calling the wall missing', () async {
        final firestore = _FailingGetFirestore(
          docs: _walls(<({String docId, Map<String, dynamic> data})>[], matchIdField: true),
        );

        final result = await repoWith(firestore).fetchById('doc-1');

        expect(result.isFailure, isTrue);
        expect(result.failure!.message, wallpaperLoadFailureMessage);
      });
    });

    group('fetchDesktopCompanions', () {
      test('refills pages after blocked creators without skipping or duplicating desktop walls', () async {
        final List<({String docId, Map<String, dynamic> data})> docs = _buildWallDocs(count: 30);
        for (final ({String docId, Map<String, dynamic> data}) row in docs) {
          row.data['desktopVariant'] = <String, Object?>{'v': 'desktop/${row.docId}.jpg'};
        }
        final firestore = _walls(docs);
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{'creator1', 'creator2', 'creator3'}),
        );

        final firstPage = await repo.fetchDesktopCompanions();

        expect(firstPage.data, hasLength(24));
        expect(firstPage.data!.first.id, 'wall-4');
        expect(firstPage.data!.last.id, 'wall-27');
        expect(firestore.querySpecs.map((spec) => spec.startAfterDocId), <String?>[null, 'doc-24']);

        final secondPage = await repo.fetchDesktopCompanions(startAfterDocId: 'doc-27');

        expect(secondPage.data!.map((wall) => wall.id).toList(growable: false), <String>[
          'wall-28',
          'wall-29',
          'wall-30',
        ]);
        expect(firestore.querySpecs.skip(2).map((spec) => spec.startAfterDocId), <String?>['doc-27']);
      });

      test('an unknown block list fails before querying desktop walls', () async {
        final firestore = _walls(_buildWallDocs(count: 30));
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..timeOutInitialLoad(),
        );

        final result = await repo.fetchDesktopCompanions();

        expect(result.isFailure, isTrue);
        expect(firestore.querySpecs, isEmpty);
      });

      test('asks for reviewed walls with a desktop version, in desktopVariant.v order, with its source tag', () async {
        final firestore = _walls(_buildWallDocs(count: 3));
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final result = await repo.fetchDesktopCompanions(startAfterDocId: 'doc-1');

        final FirestoreQuerySpec spec = firestore.querySpecs.single;
        expect(spec.sourceTag, 'category_feed.desktop');
        expect(spec.collection, FirebaseCollections.walls);
        expect(spec.filters.map((f) => (f.field, f.op, f.value)), <(String, FirestoreFilterOp, Object?)>[
          ('review', FirestoreFilterOp.isEqualTo, true),
          ('desktopVariant.v', FirestoreFilterOp.isGreaterThan, ''),
        ]);
        expect(spec.orderBy.single.field, 'desktopVariant.v');
        expect(spec.orderBy.single.descending, isFalse);
        expect(spec.startAfterDocId, 'doc-1');
        expect(spec.limit, 24);
        expect(result.data!.map((wall) => wall.id), <String>['wall-2', 'wall-3']);
      });

      test('hides walls from blocked creators', () async {
        final repo = PrismWallpaperRepositoryImpl(
          _walls(_buildWallDocs(count: 3)),
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{'creator2'}),
        );

        final result = await repo.fetchDesktopCompanions();

        expect(result.data!.map((wall) => wall.id), <String>['wall-1', 'wall-3']);
      });

      test('a failed query is a user-facing failure', () async {
        final firestore = _walls(_buildWallDocs(count: 1))..queryError = StateError('boom');
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final result = await repo.fetchDesktopCompanions();

        expect(result.failure!.message, wallpaperLoadFailureMessage);
      });
    });

    group('fetchByCategory', () {
      test('asks for reviewed walls of that category, newest first, with the Prism-first source tag', () async {
        final docs = _buildWallDocs(count: 3);
        final firestore = _walls(docs);
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final result = await repo.fetchByCategory('Nature', startAfterDocId: 'doc-1', limit: 10);

        final FirestoreQuerySpec spec = firestore.querySpecs.single;
        expect(spec.sourceTag, 'category_feed.prism_first');
        expect(spec.collection, FirebaseCollections.walls);
        expect(spec.filters.map((f) => (f.field, f.op, f.value)), <(String, FirestoreFilterOp, Object?)>[
          ('category', FirestoreFilterOp.isEqualTo, 'Nature'),
          ('review', FirestoreFilterOp.isEqualTo, true),
        ]);
        expect(spec.orderBy.single.field, 'createdAt');
        expect(spec.orderBy.single.descending, isTrue);
        expect(spec.startAfterDocId, 'doc-1');
        expect(spec.limit, 10);
        expect(result.data!.map((wall) => wall.id), <String>['wall-2', 'wall-3']);
      });

      test('hides walls from blocked creators', () async {
        final repo = PrismWallpaperRepositoryImpl(
          _walls(_buildWallDocs(count: 3)),
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{'creator2'}),
        );

        final result = await repo.fetchByCategory('Nature');

        expect(result.data!.map((wall) => wall.id), <String>['wall-1', 'wall-3']);
      });

      test('a failed query is a user-facing failure', () async {
        final firestore = _walls(_buildWallDocs(count: 1))..queryError = StateError('boom');
        final repo = PrismWallpaperRepositoryImpl(
          firestore,
          FakeFeedCacheLocalDataSource(),
          FakeUserBlockRepository.pending()..completeInitial(<String>{}),
        );

        final result = await repo.fetchByCategory('Nature');

        expect(result.failure!.message, wallpaperLoadFailureMessage);
      });
    });
  });
}

/// Answers wall queries from [docs]: pages by `startAfterDocId` and `limit`, or matches the `id` field.
FakeFirestoreClient _walls(List<({String docId, Map<String, dynamic> data})> docs, {bool matchIdField = false}) {
  return FakeFirestoreClient(
    docs: <String, Map<String, Map<String, dynamic>>>{
      FirebaseCollections.walls: <String, Map<String, dynamic>>{for (final doc in docs) doc.docId: doc.data},
    },
    onQuery: (spec) {
      final Iterable<({String docId, Map<String, dynamic> data})> rows;
      if (matchIdField) {
        final Object? documentId = spec.filters.where((f) => f.field == firestoreDocumentIdField).firstOrNull?.value;
        final FirestoreFilter? idFilter = spec.filters.where((f) => f.field == 'id').firstOrNull;
        rows = docs.where((doc) {
          if (documentId != null) return doc.docId == documentId;
          if (idFilter?.op == FirestoreFilterOp.whereIn) {
            final List<Object?> values = idFilter!.value as List<Object?>? ?? const <Object?>[];
            return values.contains(doc.data['id']);
          }
          return doc.data['id'] == idFilter?.value;
        });
      } else {
        final int lastIndex = docs.indexWhere((doc) => doc.docId == spec.startAfterDocId);
        rows = docs.skip(lastIndex + 1).take(spec.limit ?? docs.length);
      }
      return rows.map((doc) => (id: doc.docId, data: doc.data)).toList(growable: false);
    },
  );
}

List<({String docId, Map<String, dynamic> data})> _buildWallDocs({required int count}) {
  return List<({String docId, Map<String, dynamic> data})>.generate(count, (index) {
    final int n = index + 1;
    return (
      docId: 'doc-$n',
      data: <String, dynamic>{
        'id': 'wall-$n',
        'wallpaper_url': 'https://example.com/full/$n.jpg',
        'wallpaper_thumb': 'https://example.com/thumb/$n.jpg',
        'wallpaper_provider': 'prism',
        'resolution': '1440x3200',
        'createdAt': DateTime.utc(2026).subtract(Duration(minutes: index)).toIso8601String(),
        'by': 'Creator $n',
        'email': 'creator$n@example.com',
        'creatorUid': 'creator$n',
        'review': true,
      },
    );
  });
}

/// A client whose `getById` always fails, as when the device is offline and the document is not cached.
class _FailingGetFirestore extends FakeFirestoreClient {
  _FailingGetFirestore({FakeFirestoreClient? docs}) : super(onQuery: docs?.onQuery);

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) => Future<T?>.error(
    FirestoreError(message: '[cloud_firestore/unavailable] The service is currently unavailable.', code: 'unavailable'),
  );
}

class _TrackingBlocks extends FakeUserBlockRepository {
  _TrackingBlocks({this.load}) : super.pending();
  final Future<BlockedCreators>? load;
  bool started = false;

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    started = true;
    return load ?? super.loadBlockedCreators();
  }
}

class _GatedLookupFirestore extends FakeFirestoreClient {
  _GatedLookupFirestore(List<({String docId, Map<String, dynamic> data})> rows)
    : super(
        onQuery: _walls(rows).onQuery,
        docs: <String, Map<String, Map<String, dynamic>>>{
          'walls': <String, Map<String, dynamic>>{for (final row in rows) row.docId: row.data},
        },
      );

  final gate = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    await gate.future;
    return super.query(spec, map);
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    await gate.future;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _DelayedPageFirestore extends FakeFirestoreClient {
  _DelayedPageFirestore(List<({String docId, Map<String, dynamic> data})> docs) : super(onQuery: _walls(docs).onQuery);
  final started = Completer<void>();
  final release = Completer<void>();
  bool delayed = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    final rows = await super.query(spec, map);
    if (spec.startAfterDocId != null && !delayed) {
      delayed = true;
      started.complete();
      await release.future;
    }
    return rows;
  }
}

class _DelayedReadCache extends FakeFeedCacheLocalDataSource {
  bool hold = false;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<FeedSnapshot?> read({required String source, required String scope}) async {
    final snapshot = await super.read(source: source, scope: scope);
    if (hold) {
      hold = false;
      started.complete();
      await release.future;
    }
    return snapshot;
  }
}
