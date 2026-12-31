import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/wall_remix/data/wall_remix_repository.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/data/weekly_challenges_repository_impl.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';

Map<String, Object?> row(String id, {String creator = 'creator'}) => {
  'id': id,
  'wallId': id,
  'wallLogicalId': 'logical-$id',
  'creatorUid': creator,
  'creatorName': 'Maya',
  'thumbUrl': '',
  'title': 'Ocean',
  'voteCount': 2,
  'approvedAtMs': 1,
  'voted': false,
  'mine': false,
};
Map<String, Object?> challengeMap({Object? winner}) => {
  'id': '2026-10-26',
  'theme': 'Quiet oceans',
  'state': 'open',
  'opensAtMs': 1,
  'closesAtMs': 4102444800000,
  'winner': winner,
  'reservedDate': null,
  'noWinner': false,
};
void main() {
  test('uses batched server-only wall reads, drops missing and blocked entries and winners', () async {
    final blocks = FakeUserBlockRepository.pending()..completeInitial({'blocked'});
    final firestore = FakeFirestoreClient(
      onQuery: (spec) {
        final List<String> ids = (spec.filters.first.value! as List).cast<String>();
        return <FakeDocRow>[
          for (final String id in ids)
            if (id != 'missing')
              (
                id: id,
                data: <String, dynamic>{
                  'id': id == 'recreated' ? 'replacement' : 'logical-$id',
                  'review': true,
                  'creatorUid': 'creator',
                  'wallpaper_url': 'https://image.test/$id',
                  'wallpaper_thumb': '',
                  'by': 'Maya',
                },
              ),
        ];
      },
    );
    final calls = <String>[];
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(firestore, blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) async {
        calls.add(name);
        expect(args, {'challengeId': '2026-10-26', 'sort': 'new'});
        return {
          'challenge': challengeMap(winner: row('missing')),
          'entries': [row('wall'), row('missing'), row('recreated'), row('blocked-wall', creator: 'blocked')],
          'myEntryCount': 2,
          'myAdmittedWallIds': <String>[],
        };
      },
      firestoreClient: firestore,
    );
    final detail = await repo.get('2026-10-26', ChallengeSort.newest);
    expect(detail.entries.map((entry) => entry.id), ['wall']);
    expect(detail.entries.single.wall!.firestoreDocumentId, 'wall');
    expect(detail.challenge.winner, isNull);
    expect(detail.myEntryCount, 2);
    expect(calls, ['getWeeklyChallenge']);
    expect(firestore.querySpecs, hasLength(1));
    expect(firestore.querySpecs.single.filters.first.op, FirestoreFilterOp.whereIn);
    expect(firestore.querySpecs.every((spec) => spec.cachePolicy == FirestoreCachePolicy.serverOnly), isTrue);
    expect(firestore.querySpecs.every((spec) => spec.sourceTag.isNotEmpty), isTrue);
  });
  test('unknown block state hides entries and winners until the block list loads', () async {
    final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    final firestore = FakeFirestoreClient(
      onQuery: (spec) => [
        (
          id: 'wall',
          data: <String, dynamic>{
            'id': 'logical-wall',
            'review': true,
            'creatorUid': 'creator',
            'wallpaper_url': 'https://image.test/wall',
            'wallpaper_thumb': '',
            'by': 'Maya',
          },
        ),
      ],
    );
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(firestore, blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) async => name == 'listWeeklyChallenges'
          ? {
              'challenges': [challengeMap(winner: row('wall'))],
            }
          : {
              'challenge': challengeMap(winner: row('wall')),
              'entries': [row('wall')],
              'myEntryCount': 0,
            },
    );
    final hidden = await repo.get('2026-10-26', ChallengeSort.top);
    expect(hidden.entries, isEmpty);
    expect(hidden.challenge.winner, isNull);
    expect((await repo.list(past: true)).single.winner, isNull);
    expect(firestore.querySpecs, isEmpty);
    blocks.completeInitial({});
    final visible = await repo.get('2026-10-26', ChallengeSort.top);
    expect(visible.entries.single.id, 'wall');
    expect(visible.challenge.winner!.id, 'wall');
    expect((await repo.list(past: true)).single.winner!.id, 'wall');
  });
  for (final history in [false, true]) {
    for (final unknown in [false, true]) {
      test(
        'rejects stale ${history ? 'history winners' : 'detail'} when blocks become ${unknown ? 'unknown' : 'restricted'} during hydration',
        () async {
          final blocks = FakeUserBlockRepository.pending()..completeInitial({});
          final firestore = FakeFirestoreClient(
            onQuery: (spec) {
              if (unknown) {
                blocks.emitUnknown();
              } else {
                blocks.completeInitial({'creator'});
              }
              return [
                (
                  id: 'wall',
                  data: <String, dynamic>{
                    'id': 'logical-wall',
                    'review': true,
                    'creatorUid': 'creator',
                    'wallpaper_url': 'https://image.test/wall',
                    'wallpaper_thumb': '',
                    'by': 'Maya',
                  },
                ),
              ];
            },
          );
          final repo = WeeklyChallengesRepositoryImpl.withCaller(
            WallRemixRepository(firestore, blocks),
            ChallengeAdmissionTracker(InMemoryLocalStore()),
            (name, args) async => name == 'listWeeklyChallenges'
                ? {
                    'challenges': [challengeMap(winner: row('wall'))],
                  }
                : {
                    'challenge': challengeMap(winner: row('wall')),
                    'entries': [row('wall')],
                    'myEntryCount': 0,
                  },
          );
          await expectLater(
            history ? repo.list(past: true) : repo.get('2026-10-26', ChallengeSort.top),
            throwsA(isA<ChallengeException>()),
          );
        },
      );
    }
  }
  test('loads all cursor pages including an empty visibility-filtered page', () async {
    final blocks = FakeUserBlockRepository.pending()..completeInitial({});
    final calls = <Map<String, Object?>>[];
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(FakeFirestoreClient(), blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) async {
        calls.add(args);
        return name == 'listWeeklyChallenges'
            ? {
                'challenges': [challengeMap()],
                'nextCursor': args.containsKey('cursor') ? null : 'older',
              }
            : {
                'challenge': challengeMap(),
                'entries': <Object?>[],
                'myEntryCount': 0,
                'nextCursor': args.containsKey('cursor') ? null : 'entry-page',
              };
      },
    );
    expect((await repo.get('2026-10-26', ChallengeSort.top)).entries, isEmpty);
    expect(calls.last['cursor'], 'entry-page');
    expect(await repo.list(past: true), hasLength(2));
    expect(calls.last['cursor'], 'older');
  });
  for (final (code, message, error) in [
    ('unauthenticated', '', ChallengeError.signedOut),
    ('resource-exhausted', 'daily-limit', ChallengeError.dailyLimit),
    ('failed-precondition', 'own-entry', ChallengeError.ownEntry),
    ('failed-precondition', 'entry-limit', ChallengeError.entryLimit),
    ('failed-precondition', 'challenge-closed', ChallengeError.closed),
    ('not-found', 'entry-missing', ChallengeError.missing),
  ]) {
    test('maps callable $message to typed error', () async {
      final blocks = FakeUserBlockRepository.pending()..completeInitial({});
      final repo = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(FakeFirestoreClient(), blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (_, args) async => throw FirebaseFunctionsException(code: code, message: message),
      );
      await expectLater(
        repo.setVote('2026-10-26', 'entry', vote: true),
        throwsA(isA<ChallengeException>().having((e) => e.error, 'error', error)),
      );
    });
  }

  test('caches challenge detail and approved walls within TTL, coalesces, and invalidates on setVote', () async {
    DateTime now = DateTime.utc(2026, 11, 1, 12);
    final blocks = FakeUserBlockRepository.pending()..completeInitial({});
    final firestore = FakeFirestoreClient(
      onQuery: (spec) {
        final List<String> ids = (spec.filters.first.value! as List).cast<String>();
        return <FakeDocRow>[
          for (final String id in ids)
            (
              id: id,
              data: <String, dynamic>{
                'id': 'logical-$id',
                'review': true,
                'creatorUid': 'creator',
                'wallpaper_url': 'https://image.test/$id',
                'wallpaper_thumb': '',
                'by': 'Maya',
              },
            ),
        ];
      },
    );
    final List<String> callableCalls = <String>[];
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(firestore, blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) async {
        callableCalls.add('$name:${args['sort'] ?? args['kind'] ?? ''}');
        if (name == 'setChallengeVote') return <String, Object?>{'voted': true, 'voteCount': 3};
        return <String, Object?>{
          'challenge': challengeMap(winner: row('w1')),
          'entries': <Object?>[row('w1'), row('w2')],
          'myEntryCount': 0,
          'myAdmittedWallIds': <String>[],
        };
      },
      clock: () => now,
      firestoreClient: firestore,
    );

    // First get(top): batched whereIn fetches both 'w1' and 'w2' in a single Firestore query.
    await repo.get('2026-10-26', ChallengeSort.top);
    expect(callableCalls, <String>['getWeeklyChallenge:top']);
    expect(firestore.querySpecs, hasLength(1));

    // Repeat get(top) within 2-min TTL: 0 extra callable or Firestore calls.
    now = now.add(const Duration(seconds: 90));
    await repo.get('2026-10-26', ChallengeSort.top);
    expect(callableCalls, <String>['getWeeklyChallenge:top']);
    expect(firestore.querySpecs, hasLength(1));

    // Toggling to 'new' calls getWeeklyChallenge:new but reuses cached walls (0 extra Firestore wall reads!).
    await repo.get('2026-10-26', ChallengeSort.newest);
    expect(callableCalls, <String>['getWeeklyChallenge:top', 'getWeeklyChallenge:new']);
    expect(firestore.querySpecs, hasLength(1));

    // Switching back to 'top' within TTL hits cache (0 calls).
    await repo.get('2026-10-26', ChallengeSort.top);
    expect(callableCalls, hasLength(2));

    // Voting invalidates cached challenge details.
    await repo.setVote('2026-10-26', 'w1', vote: true);
    await repo.get('2026-10-26', ChallengeSort.top);
    expect(callableCalls, <String>[
      'getWeeklyChallenge:top',
      'getWeeklyChallenge:new',
      'setChallengeVote:',
      'getWeeklyChallenge:top',
    ]);

    // After TTL expires, both callable and wall cache refresh (1 batched query for both walls).
    now = now.add(const Duration(minutes: 3));
    await repo.get('2026-10-26', ChallengeSort.top);
    expect(callableCalls, hasLength(5));
    expect(firestore.querySpecs, hasLength(2));
  });

  test('sends ifRevision, handles notModified without wall reads, and falls back to disk snapshot offline', () async {
    DateTime now = DateTime.utc(2026, 11, 1, 12);
    final Directory dir = Directory.systemTemp.createTempSync('prism-challenges-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('challenges', directory: dir);
    final blocks = FakeUserBlockRepository.pending()..completeInitial({});
    final firestore = FakeFirestoreClient(
      onQuery: (spec) => <FakeDocRow>[
        for (final String id in (spec.filters.first.value! as List).cast<String>())
          (
            id: id,
            data: <String, dynamic>{
              'id': 'logical-$id',
              'review': true,
              'creatorUid': 'creator',
              'wallpaper_url': 'https://image.test/$id',
              'wallpaper_thumb': '',
              'by': 'Maya',
            },
          ),
      ],
    );
    final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
    bool failNetwork = false;
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(firestore, blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) async {
        calls.add(args);
        if (failNetwork) throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
        if (args['ifRevision'] == 'rev-7') {
          return <String, Object?>{'notModified': true, 'revision': 'rev-7'};
        }
        return <String, Object?>{
          'challenge': challengeMap(winner: row('w1')),
          'entries': <Object?>[row('w1')],
          'myEntryCount': 1,
          'myAdmittedWallIds': <String>[],
          'revision': 'rev-7',
        };
      },
      clock: () => now,
      store: store,
      firestoreClient: firestore,
    );

    final ChallengeDetail first = await repo.get('2026-10-26', ChallengeSort.top);
    expect(first.entries.single.id, 'w1');
    expect(firestore.querySpecs, hasLength(1));

    // Expire TTL -> revalidates with ifRevision and gets notModified (0 extra Firestore reads).
    now = now.add(const Duration(minutes: 5));
    final ChallengeDetail revalidated = await repo.get('2026-10-26', ChallengeSort.top);
    expect(revalidated.entries.single.id, 'w1');
    expect(calls.last['ifRevision'], 'rev-7');
    expect(firestore.querySpecs, hasLength(1));

    // Fresh instance offline reads disk snapshot directly.
    failNetwork = true;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final restarted = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(firestore, blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline'),
      clock: () => now,
      store: store,
      firestoreClient: firestore,
    );
    final ChallengeDetail? cached = await restarted.readCachedDetail('2026-10-26', ChallengeSort.top);
    expect(cached?.entries.single.id, 'w1');
    final ChallengeDetail offline = await restarted.get('2026-10-26', ChallengeSort.top);
    expect(offline.entries.single.id, 'w1');
  });
  for (final history in [false, true]) {
    test('a disk read cannot paint entries after the block list changes (history=$history)', () async {
      final dir = Directory.systemTemp.createTempSync('prism-challenges-block-race');
      addTearDown(() => dir.deleteSync(recursive: true));
      final reading = Completer<void>();
      final unblockRead = Completer<void>();
      final store = DurableJsonStore(
        'challenges',
        directory: dir,
        beforeReadContents: (_) {
          reading.complete();
          return unblockRead.future;
        },
      );
      final key = history ? 'list:|past' : 'detail:|2026-10-26|top';
      await store.write(key, {
        'challenges': [challengeMap(winner: row('wall'))],
        'challenge': challengeMap(winner: row('wall')),
        'entries': [row('wall')],
      });
      final blocks = FakeUserBlockRepository.pending()..completeInitial({});
      final repo = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(FakeFirestoreClient(), blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (_, _) async => throw StateError('cache only'),
        store: store,
      );
      final read = history ? repo.readCachedList(past: true) : repo.readCachedDetail('2026-10-26', ChallengeSort.top);
      await reading.future;
      blocks.completeInitial({'creator'});
      unblockRead.complete();
      expect(await read, isNull);
    });

    test('offline wall hydration cannot save a partial snapshot (history=$history)', () async {
      final dir = Directory.systemTemp.createTempSync('prism-challenges-hydration');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('challenges', directory: dir);
      final blocks = FakeUserBlockRepository.pending()..completeInitial({});
      bool offline = true;
      final fs = FakeFirestoreClient(
        onQuery: (spec) {
          if (offline) {
            if (spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
              throw FirestoreError(code: 'unavailable', message: 'lost connection after callable');
            }
            return [];
          }
          return [
            (id: 'wall', data: {'id': 'logical-wall', 'creatorUid': 'creator', 'review': true}),
          ];
        },
      );
      final repo = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(fs, blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (_, args) async => args['ifRevision'] == 'rev-1'
            ? {'notModified': true, 'revision': 'rev-1'}
            : {
                'challenges': [challengeMap(winner: row('wall'))],
                'challenge': challengeMap(winner: row('wall')),
                'entries': [row('wall')],
                'myEntryCount': 0,
                'revision': 'rev-1',
              },
        store: store,
        firestoreClient: fs,
      );
      if (history) {
        await expectLater(repo.list(past: true), throwsA(isA<FirestoreError>()));
        expect(await repo.readCachedList(past: true), isNull);
        offline = false;
        expect((await repo.list(past: true)).single.winner?.wallId, 'wall');
      } else {
        await expectLater(repo.get('2026-10-26', ChallengeSort.top), throwsA(isA<FirestoreError>()));
        expect(await repo.readCachedDetail('2026-10-26', ChallengeSort.top), isNull);
        offline = false;
        expect((await repo.get('2026-10-26', ChallengeSort.top)).entries.single.wallId, 'wall');
      }
    });
  }

  test('late vote invalidates only the originating viewer and fences stale detail writes', () async {
    final dir = Directory.systemTemp.createTempSync('prism-challenges-vote');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = DurableJsonStore('challenges', directory: dir);
    final previous = app_state.prismUser;
    addTearDown(() => app_state.prismUser = previous);
    final viewer = app_constants.createGuestPrismUser()
      ..id = 'viewer'
      ..loggedIn = true;
    final guest = app_constants.createGuestPrismUser();
    app_state.prismUser = viewer;
    final cached = {'challenge': challengeMap(), 'entries': <Object?>[], 'myEntryCount': 0};
    await store.write('detail:viewer|2026-10-26|top', cached);
    await store.write('detail:|2026-10-26|top', cached);
    final blocks = FakeUserBlockRepository.pending()..completeInitial({});
    final stale = Completer<Object?>();
    final querying = Completer<void>();
    final voteResponse = Completer<Object?>();
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(FakeFirestoreClient(), blocks),
      ChallengeAdmissionTracker(InMemoryLocalStore()),
      (name, args) {
        if (name == 'setChallengeVote') return voteResponse.future;
        querying.complete();
        return stale.future;
      },
      store: store,
    );
    final oldRead = repo.get('2026-10-26', ChallengeSort.top);
    await querying.future;
    final voting = repo.setVote('2026-10-26', 'entry', vote: true);
    app_state.prismUser = guest;
    voteResponse.complete({'voted': true, 'voteCount': 3});
    await voting;
    expect(await repo.readCachedDetail('2026-10-26', ChallengeSort.top), isNotNull);
    app_state.prismUser = viewer;
    expect(await repo.readCachedDetail('2026-10-26', ChallengeSort.top), isNull);
    stale.complete(cached);
    await oldRead;
    expect(await repo.readCachedDetail('2026-10-26', ChallengeSort.top), isNull);
  });

  test('an entry submission drops the cached detail of that challenge', () async {
    final blocks = FakeUserBlockRepository.pending()..completeInitial({});
    final tracker = ChallengeAdmissionTracker(InMemoryLocalStore());
    int gets = 0;
    final repo = WeeklyChallengesRepositoryImpl.withCaller(
      WallRemixRepository(FakeFirestoreClient(), blocks),
      tracker,
      (name, args) async {
        gets++;
        return <String, Object?>{'challenge': challengeMap(), 'entries': <Object?>[], 'myEntryCount': gets - 1};
      },
    );

    expect((await repo.get('2026-10-26', ChallengeSort.top)).myEntryCount, 0);
    expect((await repo.get('2026-10-26', ChallengeSort.top)).myEntryCount, 0);
    expect(gets, 1);

    await tracker.submitted(uid: 'u1', challengeId: '2026-10-26', wallId: 'w9', source: ChallengeEntrySource.upload);

    expect((await repo.get('2026-10-26', ChallengeSort.top)).myEntryCount, 1);
    expect(gets, 2);
  });
}
