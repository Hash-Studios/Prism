import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/personalization/taste_profile.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/moods/biz/gallery_walls_cubit.dart';
import 'package:Prism/features/moods/biz/mood_walls_cubit.dart';
import 'package:Prism/features/moods/data/mood_repository_impl.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/offline_sdk_firestore_client.dart';
import '../../../support/wait_until.dart';

Map<String, dynamic> _wall(
  String id, {
  String creatorUid = 'creator-id',
  String? category,
  List<String> collections = const <String>[],
  bool streakExclusive = false,
  bool dropReserved = false,
  Object? dropWeek,
  bool review = true,
}) => <String, dynamic>{
  'id': id,
  'wallpaper_url': 'https://example.com/$id.jpg',
  'wallpaper_thumb': 'https://example.com/$id-thumb.jpg',
  'wallpaper_provider': 'Prism',
  'by': 'Ana',
  'creatorUid': creatorUid,
  'review': review,
  'originalProtected': true,
  'collections': collections,
  'is_streak_exclusive': streakExclusive,
  'dropReserved': dropReserved,
  'dropWeek': dropWeek,
  'category': ?category,
};

List<String> _idsOf(FirestoreQuerySpec spec) =>
    (spec.filters.singleWhere((filter) => filter.op == FirestoreFilterOp.whereIn).value! as List).cast<String>();

class _FakeFeedRepository extends Fake implements PersonalizedFeedRepository {
  _FakeFeedRepository(this.profile);

  final TasteProfile profile;

  @override
  TasteProfile currentTasteProfile() => profile;
}

class _GatedWallsClient extends FakeFirestoreClient {
  final gate = Completer<void>();
  int queries = 0;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    queries++;
    await gate.future;
    return <T>[map(_wall('A', creatorUid: 'blocked'), 'doc-A')];
  }
}

class _CountingMoodClient extends FakeFirestoreClient {
  _CountingMoodClient({required this.onGetById, super.docs});

  final void Function() onGetById;

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    onGetById();
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

class _WallSnapshotStore extends DurableJsonStore {
  _WallSnapshotStore(Directory dir, {super.beforeReadContents}) : super('moods', directory: dir);

  final List<Future<void>> wallWrites = <Future<void>>[];
  final Completer<void> firstWallWrite = Completer<void>();
  final Completer<void> thirdWallWrite = Completer<void>();

  @override
  Future<void> write(String key, Map<String, Object?> value) {
    final Future<void> pending = super.write(key, value);
    if (key == 'walls_by_id') {
      wallWrites.add(pending);
      if (!firstWallWrite.isCompleted) firstWallWrite.complete(pending);
      if (wallWrites.length == 3) thirdWallWrite.complete(pending);
    }
    return pending;
  }
}

class _TrackingBlocks extends FakeUserBlockRepository {
  _TrackingBlocks() : super.pending();

  bool started = false;

  @override
  Future<BlockedCreators> loadBlockedCreators() {
    started = true;
    return super.loadBlockedCreators();
  }
}

void main() {
  late FakeFirestoreClient client;
  late Map<String, Map<String, dynamic>> walls;
  late FakeUserBlockRepository blocks;
  late _FakeFeedRepository feed;
  late SettingsLocalDataSource settings;
  late MoodRepositoryImpl repository;

  setUp(() {
    walls = <String, Map<String, dynamic>>{};
    client = FakeFirestoreClient(
      onQuery: (spec) => <FakeDocRow>[
        for (final String id in _idsOf(spec))
          if (walls.containsKey(id)) (id: 'doc-$id', data: walls[id]!),
      ],
    );
    blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    feed = _FakeFeedRepository(TasteProfile.empty);
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    repository = MoodRepositoryImpl(
      client,
      blocks,
      settings,
      feed,
      random: Random(1),
      now: () => DateTime.utc(2026, 10, 28),
    );
  });

  group('fetchMoods', () {
    test('keeps the stored order and skips unknown moods and entries without ids', () async {
      walls = <String, Map<String, dynamic>>{
        for (final String id in <String>['A', 'B', '0CFI', 'ab12']) id: _wall(id),
      };
      client.docs['moods'] = <String, Map<String, dynamic>>{
        'current': <String, dynamic>{
          'moods': <Object?>[
            <String, Object?>{
              'id': 'minimal',
              'wallIds': <Object?>['A', 'B'],
            },
            <String, Object?>{
              'id': 'future_mood',
              'wallIds': <Object?>['C'],
            },
            <String, Object?>{'id': 'dreamy', 'wallIds': <Object?>[]},
            <String, Object?>{
              'id': 'dreamy',
              'wallIds': <Object?>[' 0CFI ', '0CFI', 'ab12', 3, ''],
            },
            <String, Object?>{
              'id': 'dreamy',
              'wallIds': <Object?>['SHOULD_NOT_DUPLICATE'],
            },
          ],
        },
      };

      final moods = await repository.fetchMoods();

      expect(moods.map((list) => list.mood), <WallMood>[WallMood.minimal, WallMood.dreamy]);
      expect(moods.first.wallIds, <String>['A', 'B']);
      expect(moods.last.wallIds, <String>['0CFI', 'ab12']);
      expect(client.querySpecs, isEmpty);
    });

    test('caps hand-edited mood ids at the server limit of 60', () async {
      walls = <String, Map<String, dynamic>>{for (int i = 0; i < 75; i++) 'ID$i': _wall('ID$i')};
      client.docs['moods'] = <String, Map<String, dynamic>>{
        'current': <String, dynamic>{
          'moods': <Object?>[
            <String, Object?>{
              'id': 'dreamy',
              'wallIds': <String>[for (int i = 0; i < 75; i++) 'ID$i'],
            },
          ],
        },
      };

      final List<MoodList> moods = await repository.fetchMoods();

      expect(moods.single.wallIds, hasLength(60));
      expect(moods.single.wallIds.last, 'ID59');
    });

    test('returns an empty list when the doc is missing', () async {
      expect(await repository.fetchMoods(), isEmpty);
    });

    test('returns Duo mood ids without eagerly fetching full wall docs, and caches briefly', () async {
      DateTime now = DateTime.utc(2026, 10, 28, 12);
      int docReads = 0;
      final _CountingMoodClient countingClient = _CountingMoodClient(
        onGetById: () => docReads++,
        docs: <String, Map<String, Map<String, dynamic>>>{
          'moods': <String, Map<String, dynamic>>{
            'current': <String, dynamic>{
              'moods': <Object?>[
                <String, Object?>{
                  'id': 'duo_reveal',
                  'wallIds': <String>['W1', 'W2'],
                },
              ],
            },
          },
        },
      );
      final MoodRepositoryImpl cachedRepo = MoodRepositoryImpl(
        countingClient,
        blocks,
        settings,
        feed,
        random: Random(1),
        now: () => now,
      );

      final List<MoodList> first = await cachedRepo.fetchMoods();
      expect(first.single.mood, WallMood.duoReveal);
      expect(first.single.wallIds, <String>['W1', 'W2']);
      expect(countingClient.querySpecs, isEmpty, reason: 'Duo wall docs must not be fetched eagerly on Home mount');
      expect(docReads, 1);

      // Second read within 5m TTL hits the in-memory cache.
      now = now.add(const Duration(minutes: 2));
      final List<MoodList> second = await cachedRepo.fetchMoods();
      expect(second, same(first));
      expect(docReads, 1);

      // Read after 5m TTL refreshes moods/current.
      now = now.add(const Duration(minutes: 4));
      await cachedRepo.fetchMoods();
      expect(docReads, 2);
    });
  });

  group('fetchMoodWalls', () {
    test('loads blocks alongside walls and waits for filtering before returning', () async {
      final gated = _GatedWallsClient();
      final tracking = _TrackingBlocks();
      final subject = MoodRepositoryImpl(gated, tracking, settings, feed);
      var completed = false;
      final pending = subject.fetchMoodWalls(<String>['A'], keepOrder: true).then((walls) {
        completed = true;
        return walls;
      });
      await pumpEventQueue();
      final overlapped = tracking.started;
      gated.gate.complete();
      await pumpEventQueue();
      final returnedBeforeBlocks = completed;
      tracking.completeInitial(<String>{'blocked'});
      expect(await pending, isEmpty);
      expect(overlapped, isTrue);
      expect(returnedBeforeBlocks, isFalse);
    });

    test('makes no query for an empty id list', () async {
      expect(await repository.fetchMoodWalls(const <String>[]), isEmpty);

      expect(client.querySpecs, isEmpty);
    });

    test('drops ids whose walls are missing', () async {
      walls = <String, Map<String, dynamic>>{'A': _wall('A'), 'B': _wall('B')};

      final List<String> ids = (await repository.fetchMoodWalls(<String>[
        'A',
        'MISSING',
        'B',
      ])).map((wall) => wall.id).toList();

      expect(ids, unorderedEquals(<String>['A', 'B']));
    });

    test('drops walls from blocked creators', () async {
      walls = <String, Map<String, dynamic>>{
        'A': _wall('A', creatorUid: 'blocked-uid'),
        'B': _wall('B', creatorUid: 'ok-uid'),
      };
      blocks.completeInitial(<String>{'blocked-uid'});

      final List<String> ids = (await repository.fetchMoodWalls(<String>['A', 'B'])).map((wall) => wall.id).toList();

      expect(ids, <String>['B']);
    });

    test('with an unknown block list, drops walls that have a creator and keeps one without', () async {
      walls = <String, Map<String, dynamic>>{'A': _wall('A'), 'B': _wall('B', creatorUid: '')};
      final MoodRepositoryImpl unloaded = MoodRepositoryImpl(
        client,
        FakeUserBlockRepository.pending()..timeOutInitialLoad(),
        SettingsLocalDataSource(InMemoryLocalStore()),
        feed,
        random: Random(1),
        now: () => DateTime.utc(2026, 10, 28),
      );

      final List<String> ids = (await unloaded.fetchMoodWalls(<String>['A', 'B'])).map((wall) => wall.id).toList();

      expect(ids, <String>['B']);
    });

    test('drops stale walls that are no longer eligible for free daily picks', () async {
      walls = <String, Map<String, dynamic>>{
        'A': _wall('A'),
        'STREAK': _wall('STREAK', streakExclusive: true),
        'RESERVED': _wall('RESERVED', dropReserved: true),
        'DROP': _wall('DROP', dropWeek: '2026-W44'),
        'PREMIUM': _wall('PREMIUM', collections: <String>['mesh gradients']),
        'UNPROTECTED': <String, dynamic>{..._wall('UNPROTECTED'), 'originalProtected': false},
        'UNREVIEWED': _wall('UNREVIEWED', review: false),
      };

      final List<String> ids = (await repository.fetchMoodWalls(<String>[
        'A',
        'STREAK',
        'RESERVED',
        'DROP',
        'PREMIUM',
        'UNPROTECTED',
        'UNREVIEWED',
      ])).map((wall) => wall.id).toList();

      expect(ids, <String>['A']);
      expect(
        client.querySpecs.single.filters.any(
          (filter) => filter.field == 'review' && filter.op == FirestoreFilterOp.isEqualTo && filter.value == true,
        ),
        isTrue,
      );
    });

    test('preserves gallery order while hiding blocked and restricted walls', () async {
      walls = <String, Map<String, dynamic>>{
        'Z': _wall('Z'),
        'BLOCKED': _wall('BLOCKED', creatorUid: 'blocked-uid'),
        'PREMIUM': _wall('PREMIUM', collections: <String>['mesh gradients']),
        'A': _wall('A'),
      };
      blocks.completeInitial(<String>{'blocked-uid'});

      final List<String> ids = (await repository.fetchMoodWalls(<String>[
        'Z',
        'BLOCKED',
        'PREMIUM',
        'A',
      ], keepOrder: true)).map((wall) => wall.id).toList();

      expect(ids, <String>['Z', 'A']);
    });

    test('ranks the walls that match the taste profile first', () async {
      feed = _FakeFeedRepository(TasteProfile(terms: <String, double>{'nature': 10}, creators: <String, double>{}));
      repository = MoodRepositoryImpl(
        client,
        blocks,
        SettingsLocalDataSource(InMemoryLocalStore()),
        feed,
        random: Random(1),
        now: () => DateTime.utc(2026, 10, 28),
      );
      walls = <String, Map<String, dynamic>>{
        'A': _wall('A', creatorUid: 'creator-a', category: 'abstract'),
        'B': _wall('B', creatorUid: 'creator-b', category: 'nature'),
      };

      final List<String> ids = (await repository.fetchMoodWalls(<String>['A', 'B'])).map((wall) => wall.id).toList();

      expect(ids.first, 'B');
    });
  });

  test('watchVisibilityChanges fires only when the blocked creators change', () async {
    int changes = 0;
    final StreamSubscription<void> sub = repository.watchVisibilityChanges().listen((_) => changes++);
    addTearDown(sub.cancel);

    blocks.completeInitial(<String>{});
    await pumpEventQueue();
    expect(changes, 0);

    blocks.completeInitial(<String>{'creator-a'});
    await pumpEventQueue();
    expect(changes, 1);

    blocks.completeInitial(<String>{'creator-a'});
    await pumpEventQueue();
    expect(changes, 1);

    blocks.completeInitial(<String>{});
    await pumpEventQueue();
    expect(changes, 2);
  });

  test('watchVisibilityChanges fires once when an unknown block list becomes known, not for a repeat', () async {
    final FakeUserBlockRepository pending = FakeUserBlockRepository.pending();
    final MoodRepositoryImpl unloaded = MoodRepositoryImpl(
      client,
      pending,
      SettingsLocalDataSource(InMemoryLocalStore()),
      feed,
      random: Random(1),
      now: () => DateTime.utc(2026, 10, 28),
    );
    int changes = 0;
    final StreamSubscription<void> sub = unloaded.watchVisibilityChanges().listen((_) => changes++);
    addTearDown(sub.cancel);

    pending.completeInitial(<String>{});
    await pumpEventQueue();
    expect(changes, 1);

    pending.completeInitial(<String>{});
    await pumpEventQueue();
    expect(changes, 1);
  });

  test('watchVisibilityChanges gives each listener an independent deduplication state', () async {
    final Stream<void> changes = repository.watchVisibilityChanges();
    int firstListenerChanges = 0;
    int secondListenerChanges = 0;
    final StreamSubscription<void> first = changes.listen((_) => firstListenerChanges++);
    final StreamSubscription<void> second = changes.listen((_) => secondListenerChanges++);
    addTearDown(first.cancel);
    addTearDown(second.cancel);

    blocks.completeInitial(<String>{});
    await pumpEventQueue();
    expect(firstListenerChanges, 0);
    expect(secondListenerChanges, 0);

    blocks.completeInitial(<String>{'creator-a'});
    await pumpEventQueue();
    expect(firstListenerChanges, 1);
    expect(secondListenerChanges, 1);

    blocks.completeInitial(<String>{'creator-a'});
    await pumpEventQueue();
    expect(firstListenerChanges, 1);
    expect(secondListenerChanges, 1);

    await first.cancel();
    blocks.completeInitial(<String>{});
    await pumpEventQueue();
    expect(firstListenerChanges, 1);
    expect(secondListenerChanges, 2);
  });

  test('separate visibility streams each emit blocked-creator changes', () async {
    int firstListenerChanges = 0;
    int secondListenerChanges = 0;
    final StreamSubscription<void> first = repository.watchVisibilityChanges().listen((_) => firstListenerChanges++);
    final StreamSubscription<void> second = repository.watchVisibilityChanges().listen((_) => secondListenerChanges++);
    addTearDown(first.cancel);
    addTearDown(second.cancel);

    blocks.completeInitial(<String>{});
    await pumpEventQueue();
    blocks.completeInitial(<String>{'creator-a'});
    await pumpEventQueue();

    expect(firstListenerChanges, 1);
    expect(secondListenerChanges, 1);
  });

  test('mood and gallery cubits refresh to human walls when the shared AI setting changes', () async {
    personalizedFeedSettingsRevision.value = 0;
    addTearDown(() => personalizedFeedSettingsRevision.value = 0);
    await settings.set('showAiWallpapers', true);
    client.docs['moods'] = <String, Map<String, dynamic>>{
      'current': <String, dynamic>{
        'moods': <Object?>[
          <String, Object?>{
            'id': 'dreamy',
            'wallIds': <String>['HUMAN', 'AI'],
          },
        ],
      },
    };
    walls = <String, Map<String, dynamic>>{
      'HUMAN': _wall('HUMAN'),
      'AI': <String, dynamic>{
        ..._wall('AI'),
        'aiMetadata': <String, Object?>{'prompt': 'a fox'},
      },
    };
    final MoodWallsCubit mood = MoodWallsCubit(repository);
    final GalleryWallsCubit gallery = GalleryWallsCubit(repository);
    addTearDown(mood.close);
    addTearDown(gallery.close);

    await mood.load(WallMood.dreamy);
    await gallery.load(<String>['HUMAN', 'AI']);
    expect((mood.state as MoodWallsLoaded).walls.map((wall) => wall.id), <String>['HUMAN', 'AI']);
    expect((gallery.state as GalleryWallsLoaded).walls.map((wall) => wall.id), <String>['HUMAN', 'AI']);

    expect(await setShowAiWallpapers(settings, false), isTrue);
    await pumpEventQueue();

    expect((mood.state as MoodWallsLoaded).walls.map((wall) => wall.id), <String>['HUMAN']);
    expect((gallery.state as GalleryWallsLoaded).walls.map((wall) => wall.id), <String>['HUMAN']);
  });

  test('watchVisibilityChanges ignores unrelated setting revisions and no-op AI writes', () async {
    personalizedFeedSettingsRevision.value = 0;
    addTearDown(() => personalizedFeedSettingsRevision.value = 0);
    await settings.set('showAiWallpapers', true);
    int changes = 0;
    final StreamSubscription<void> subscription = repository.watchVisibilityChanges().listen((_) => changes++);
    addTearDown(subscription.cancel);

    personalizedFeedSettingsRevision.value += 1;
    await pumpEventQueue();
    expect(changes, 0);
    expect(await setShowAiWallpapers(settings, true), isFalse);
    expect(changes, 0);

    expect(await setShowAiWallpapers(settings, false), isTrue);
    await pumpEventQueue();
    expect(changes, 1);
    personalizedFeedSettingsRevision.value += 1;
    await pumpEventQueue();
    expect(changes, 1);
  });

  test('watchVisibilityChanges removes the setting listener after cancellation', () async {
    personalizedFeedSettingsRevision.value = 0;
    addTearDown(() => personalizedFeedSettingsRevision.value = 0);
    await settings.set('showAiWallpapers', true);
    int changes = 0;
    final StreamSubscription<void> subscription = repository.watchVisibilityChanges().listen((_) => changes++);
    await subscription.cancel();

    await setShowAiWallpapers(settings, false);
    await pumpEventQueue();

    expect(changes, 0);
  });

  test(
    'successful refresh drops missing or ineligible walls from both copies without dropping unrelated walls',
    () async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-mood-removed');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('moods', directory: dir);
      DateTime now = DateTime.utc(2026);
      MoodRepositoryImpl repo() => MoodRepositoryImpl(client, blocks, settings, feed, now: () => now, store: store);
      final original = repo();
      walls.addAll(<String, Map<String, Object?>>{
        'gone': _wall('gone'),
        'restricted': _wall('restricted'),
        'other': _wall('other'),
      });
      const requested = <String>['gone', 'restricted', 'other'];
      await original.fetchMoodWalls(requested);
      expect((await original.readCachedMoodWalls(requested))?.length, 3);
      await store.read('walls_by_id');
      now = now.add(const Duration(minutes: 6));
      walls.remove('gone');
      walls['restricted'] = _wall('restricted', streakExclusive: true);

      expect(await original.fetchMoodWalls(<String>['gone', 'restricted']), isEmpty);
      final List<String>? sameProcess = (await original.readCachedMoodWalls(
        requested,
      ))?.map((wall) => wall.id).toList();
      client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
      final List<String> offline = (await repo().fetchMoodWalls(requested)).map((wall) => wall.id).toList();
      expect(sameProcess, <String>['other']);
      expect(offline, <String>['other']);
    },
  );

  test('overlapping mood rows both remain available offline', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-mood-overlap');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = _WallSnapshotStore(dir);
    MoodRepositoryImpl repo() => MoodRepositoryImpl(client, blocks, settings, feed, store: store);
    final original = repo();
    for (final String id in <String>['base', 'a', 'b']) {
      walls[id] = _wall(id);
    }
    await original.fetchMoodWalls(<String>['base']);
    await store.firstWallWrite.future;

    await Future.wait([
      original.fetchMoodWalls(<String>['a']),
      original.fetchMoodWalls(<String>['b']),
    ]);
    await store.thirdWallWrite.future;
    client.queryError = FirestoreError(code: 'unavailable', message: 'offline');

    expect((await repo().fetchMoodWalls(<String>['base', 'a', 'b'], keepOrder: true)).map((wall) => wall.id), <String>[
      'base',
      'a',
      'b',
    ]);
  });

  for (final bool unknown in <bool>[false, true]) {
    test('cached mood walls use blocks after the disk read (unknown: $unknown)', () async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-mood-blocks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final started = Completer<void>();
      final resume = Completer<void>();
      final store = _WallSnapshotStore(
        dir,
        beforeReadContents: (_) async {
          started.complete();
          await resume.future;
        },
      );
      MoodRepositoryImpl repo() => MoodRepositoryImpl(client, blocks, settings, feed, store: store);
      walls['a'] = _wall('a');
      await repo().fetchMoodWalls(<String>['a']);
      await store.firstWallWrite.future;
      final pending = repo().readCachedMoodWalls(<String>['a']);
      await started.future;
      if (unknown) {
        blocks.emitUnknown();
      } else {
        blocks.completeInitial(<String>{'creator-id'});
      }
      resume.complete();

      expect(await pending, unknown ? isNull : isEmpty);
    });
  }

  test('caches moods and mood walls in memory and serves persisted disk snapshots offline', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-moods-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('moods', directory: dir);
    DateTime now = DateTime.utc(2026, 11, 1, 12);
    walls = <String, Map<String, dynamic>>{'W1': _wall('W1')};
    client.docs['moods'] = <String, Map<String, dynamic>>{
      'current': <String, dynamic>{
        'moods': <Object?>[
          <String, Object?>{
            'id': 'dreamy',
            'wallIds': <String>['W1'],
          },
        ],
      },
    };
    final MoodRepositoryImpl repo = MoodRepositoryImpl(
      client,
      blocks,
      settings,
      feed,
      random: Random(1),
      now: () => now,
      store: store,
    );

    expect((await repo.fetchMoods()).single.mood, WallMood.dreamy);
    expect((await repo.fetchMoodWalls(<String>['W1'], keepOrder: true)).single.id, 'W1');
    expect(client.querySpecs, hasLength(1));

    // Re-fetching within 5m TTL hits memory wall cache (0 extra Firestore queries).
    now = now.add(const Duration(minutes: 2));
    expect((await repo.fetchMoodWalls(<String>['W1'], keepOrder: true)).single.id, 'W1');
    expect(client.querySpecs, hasLength(1));

    // Fresh offline instance serves both moods list and walls from disk snapshot.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final FakeFirestoreClient offline = FakeFirestoreClient()
      ..queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final MoodRepositoryImpl restarted = MoodRepositoryImpl(
      offline,
      blocks,
      settings,
      feed,
      random: Random(1),
      now: () => now,
      store: store,
    );
    expect((await restarted.readCachedMoods())?.single.mood, WallMood.dreamy);
    expect((await restarted.readCachedMoodWalls(<String>['W1'], keepOrder: true))?.single.id, 'W1');
    expect((await restarted.fetchMoodWalls(<String>['W1'], keepOrder: true)).single.id, 'W1');
  });

  test('an incomplete SDK cache offline cannot remove saved mood walls', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-moods-sdk-cache');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('moods', directory: dir);
    final sdk = OfflineSdkFirestoreClient(
      onQuery: (_) => <FakeDocRow>[(id: 'doc-A', data: _wall('A')), (id: 'doc-B', data: _wall('B'))],
    )..online = true;
    MoodRepositoryImpl open() => MoodRepositoryImpl(sdk, blocks, settings, feed, store: store);
    final online = open();
    await online.fetchMoodWalls(<String>['A', 'B'], keepOrder: true);
    // Waits for the save.
    await online.readCachedMoodWalls(<String>['A', 'B']);

    sdk
      ..online = false
      ..onQuery = (_) => <FakeDocRow>[(id: 'doc-A', data: _wall('A'))];
    final offline = open();
    expect((await offline.fetchMoodWalls(<String>['A', 'B'], keepOrder: true)).map((w) => w.id), <String>['A', 'B']);
    expect((await open().readCachedMoodWalls(<String>['A', 'B'], keepOrder: true))!.map((w) => w.id), <String>[
      'A',
      'B',
    ]);
  });

  test('a row that loads before the block list asks the server once', () async {
    final gated = _GatedWallsClient();
    final starting = FakeUserBlockRepository.pending();
    final Directory dir = Directory.systemTemp.createTempSync('prism-moods-start');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cubit = MoodWallsCubit(
      MoodRepositoryImpl(gated, starting, settings, feed, store: DurableJsonStore('moods', directory: dir)),
      iosMajor: () async => null,
    );
    addTearDown(cubit.close);
    unawaited(cubit.load(WallMood.dreamy, wallIds: <String>['A']));
    await pumpEventQueue();
    starting.completeInitial(<String>{});
    await waitUntil(() => gated.queries > 0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(gated.queries, 1);
    gated.gate.complete();
    await cubit.stream.firstWhere((s) => s is MoodWallsLoaded);
  });
}
