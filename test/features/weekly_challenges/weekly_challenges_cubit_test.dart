import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/wall_remix/data/wall_remix_repository.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/data/weekly_challenges_repository_impl.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/wait_until.dart';
import 'weekly_challenges_repository_test.dart' show challengeMap, row;

WeeklyChallenge challenge({ChallengeState state = ChallengeState.open}) => WeeklyChallenge(
  id: '2026-10-26',
  theme: 'Quiet oceans',
  state: state,
  opensAt: DateTime.utc(2020),
  closesAt: DateTime.utc(2100),
);
ChallengeEntry entry({bool voted = false, int count = 4, bool mine = false}) => ChallengeEntry(
  id: 'entry',
  wallId: 'wall',
  wallLogicalId: 'logical',
  creatorUid: 'creator',
  creatorName: 'Maya',
  thumbUrl: '',
  title: 'Ocean',
  voteCount: count,
  approvedAt: DateTime.utc(2026),
  voted: voted,
  mine: mine,
);

class Repository implements WeeklyChallengesRepository {
  ChallengeDetail detail = ChallengeDetail(challenge: challenge(), entries: [entry()], myEntryCount: 0);
  Future<ChallengeDetail>? pendingLoad;
  Future<List<WeeklyChallenge>>? pendingList;
  Future<({bool voted, int voteCount})>? pendingVote;
  bool fail = false;
  Future<List<WeeklyChallenge>> Function()? openList;
  final List<bool> votes = [];
  final List<String> requestedIds = [];
  @override
  Future<List<WeeklyChallenge>> list({required bool past}) async => past
      ? (pendingList ?? [challenge(state: ChallengeState.archived)])
      : (openList?.call() ?? pendingList ?? [challenge()]);
  @override
  Future<ChallengeDetail> get(String id, ChallengeSort sort) async {
    requestedIds.add(id);
    if (fail) throw const ChallengeException(ChallengeError.missing);
    return pendingLoad ?? detail;
  }

  @override
  Future<({bool voted, int voteCount})> setVote(String challengeId, String entryId, {required bool vote}) async {
    votes.add(vote);
    return pendingVote ?? (voted: vote, voteCount: vote ? 5 : 4);
  }
}

void main() {
  late Repository repo;
  late WeeklyChallengesCubit cubit;
  setUp(() {
    repo = Repository();
    cubit = WeeklyChallengesCubit(repo);
    AnalyticsRuntime.instance = FakeAppAnalytics();
  });
  tearDown(() async {
    await cubit.close();
    AnalyticsRuntime.reset();
  });
  for (final openChip in [false, true]) {
    test('a block change after cached paint hides rows even when refresh fails (openChip=$openChip)', () async {
      final dir = Directory.systemTemp.createTempSync('prism-challenges-painted');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('challenges', directory: dir);
      final blocks = FakeUserBlockRepository.pending()..completeInitial({});
      final started = Completer<void>();
      final remote = Completer<Object?>();
      final repo = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(FakeFirestoreClient(), blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (_, _) {
          if (!started.isCompleted) started.complete();
          return remote.future;
        },
        store: store,
      );
      final saved = challengeMap(winner: row('wall'));
      await store.write('detail:|2026-10-26|top', {
        'challenge': saved,
        'entries': [row('wall')],
      });
      await store.write('list:|past', {
        'challenges': [saved],
      });
      await store.write('list:|open', {
        'challenges': [saved],
      });
      final cubit = WeeklyChallengesCubit(repo);
      addTearDown(cubit.close);
      final load = openChip ? cubit.loadOpen() : cubit.load('2026-10-26');
      await started.future;
      expect(openChip ? cubit.state.current?.winner : cubit.state.detail?.challenge.winner, isNotNull);

      blocks.completeInitial({'creator'});
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.current?.winner, isNull);
      expect(cubit.state.detail?.challenge.winner, isNull);
      expect(cubit.state.detail?.entries ?? [], isEmpty);
      expect(cubit.state.past.every((challenge) => challenge.winner == null), isTrue);
      remote.completeError(FirebaseFunctionsException(code: 'unavailable', message: 'offline'));
      await load;
      expect(cubit.state.current?.winner, isNull);
      expect(cubit.state.detail?.challenge.winner, isNull);
      expect(cubit.state.detail?.entries ?? [], isEmpty);
      expect(cubit.state.past.every((challenge) => challenge.winner == null), isTrue);
      expect(cubit.state.loading, isFalse);
    });
  }

  for (final fail in [false, true]) {
    test('a previous challenge vote cannot change the replacement (failure=$fail)', () async {
      await cubit.load('2026-10-26');
      final pending = Completer<({bool voted, int voteCount})>();
      repo.pendingVote = pending.future;
      final voting = cubit.toggleVote(entry());
      final replacement = WeeklyChallenge(
        id: '2026-10-19',
        theme: 'Replacement',
        state: ChallengeState.open,
        opensAt: DateTime.utc(2020),
        closesAt: DateTime.utc(2100),
      );
      repo.detail = ChallengeDetail(challenge: replacement, entries: [entry(count: 12)], myEntryCount: 0);
      await cubit.load(replacement.id);
      expect(cubit.state.detail!.entries.single.voteCount, 12);
      if (fail) {
        pending.completeError(const ChallengeException(ChallengeError.missing));
      } else {
        pending.complete((voted: true, voteCount: 99));
      }
      await voting;
      expect(cubit.state.detail!.challenge.id, replacement.id);
      expect(cubit.state.detail!.entries.single.voteCount, 12);
      expect(cubit.state.error, isNull);
      expect(repo.requestedIds, ['2026-10-26', replacement.id]);
    });
  }
  test('topEntries gives an empty list when the load fails or entries have no wall', () async {
    final repo = Repository();
    final cubit = WeeklyChallengesCubit(repo);
    expect(await cubit.topEntries('2026-10-19'), isEmpty);
    repo.fail = true;
    expect(await cubit.topEntries('2026-10-19'), isEmpty);
    await cubit.close();
  });

  test('replacement suppresses an older load and its viewed analytics', () async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final pending = Completer<ChallengeDetail>();
    repo.pendingLoad = pending.future;
    final old = cubit.load('2026-10-19');
    repo.pendingLoad = null;
    await cubit.load('2026-10-26');
    pending.complete(repo.detail);
    await old;
    expect(cubit.state.detail!.challenge.id, '2026-10-26');
    expect(
      analytics.events.where((e) => e.eventName == 'challenge_viewed').map((e) => e.toWireParameters()['challenge_id']),
      ['2026-10-26'],
    );
  });
  test('home refresh keeps the open card while loading and clears it after failure', () async {
    await cubit.loadOpen(clock: () => DateTime.utc(2026));
    expect(cubit.state.current?.id, '2026-10-26');
    final pending = Completer<List<WeeklyChallenge>>();
    repo.pendingList = pending.future;
    final refresh = cubit.loadOpen(clock: () => DateTime.utc(2026));
    // The Home chip reloads when it mounts. Clearing here unmounted it and looped the list call.
    expect(cubit.state.current?.id, '2026-10-26');
    expect(cubit.state.loading, isTrue);
    pending.completeError(Exception('offline'));
    await refresh;
    expect(cubit.state.current, isNull);
    expect(cubit.state.failed, isTrue);
  });
  testWidgets('an open challenge expires while its refresh is pending', (tester) async {
    final now = DateTime.utc(2026);
    final open = WeeklyChallenge(
      id: 'closing',
      theme: 'Ocean',
      state: ChallengeState.open,
      opensAt: now.subtract(const Duration(days: 1)),
      closesAt: now.add(const Duration(seconds: 1)),
    );
    repo.pendingList = Future.value([open]);
    await cubit.loadOpen(clock: () => now);
    final pending = Completer<List<WeeklyChallenge>>();
    repo.pendingList = pending.future;
    final refresh = cubit.loadOpen(clock: () => now);
    expect(cubit.state.current, open);
    await tester.pump(const Duration(seconds: 2));
    expect(cubit.state.current, isNull);
    expect(cubit.state.loading, isTrue);
    pending.complete([]);
    await refresh;
  });

  test('home loader ignores an older response after a newer refresh', () async {
    final pending = Completer<List<WeeklyChallenge>>();
    repo.pendingList = pending.future;
    final old = cubit.loadOpen(clock: () => DateTime.utc(2026));
    repo.pendingList = Future.value([]);
    await cubit.loadOpen(clock: () => DateTime.utc(2026));
    pending.complete([challenge()]);
    await old;
    expect(cubit.state.current, isNull);
  });
  test('a vote refused for a removed entry clears the stale wall even if refresh fails', () async {
    await cubit.load('2026-10-26');
    final pending = Completer<({bool voted, int voteCount})>();
    repo.pendingVote = pending.future;
    final vote = cubit.toggleVote(entry());
    repo.fail = true;
    pending.completeError(const ChallengeException(ChallengeError.missing));
    await vote;
    expect(cubit.state.detail, isNull);
    expect(cubit.state.failed, isTrue);
  });
  test('a vote is recorded under the sort it was made in', () async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    await cubit.load('2026-10-26', sort: ChallengeSort.top);
    final pending = Completer<({bool voted, int voteCount})>();
    repo.pendingVote = pending.future;
    final vote = cubit.toggleVote(entry());
    await cubit.load('2026-10-26', sort: ChallengeSort.newest);
    expect(cubit.state.sort, ChallengeSort.newest);
    pending.complete((voted: true, voteCount: 5));
    await vote;
    final event = analytics.events.singleWhere((e) => e.eventName == 'challenge_voted');
    expect(event.toWireParameters()['sort_mode'], ChallengeSort.top.name);
  });
  test('UTC bounds exclude a stale open flag and include the opening instant', () {
    final c = challenge();
    expect(c.isOpenAt(c.opensAt), isTrue);
    expect(c.isOpenAt(c.opensAt.subtract(const Duration(milliseconds: 1))), isFalse);
    expect(c.isOpenAt(c.closesAt), isFalse);
    expect(challenge(state: ChallengeState.votingClosed).isOpenAt(DateTime.utc(2026)), isFalse);
  });
  test('an ended challenge points to the open one; an open challenge does not', () async {
    final ended = WeeklyChallenge(
      id: '2026-10-19',
      theme: 'Morning light',
      state: ChallengeState.archived,
      opensAt: DateTime.utc(2026, 10, 19),
      closesAt: DateTime.utc(2026, 10, 26),
    );
    repo.detail = ChallengeDetail(challenge: ended, entries: const [], myEntryCount: 0);
    await cubit.load(ended.id);
    expect(cubit.state.current?.id, '2026-10-26');

    repo.detail = ChallengeDetail(challenge: challenge(), entries: const [], myEntryCount: 0);
    await cubit.load('2026-10-26');
    expect(cubit.state.current, isNull);
  });

  test('the optional list checks the open window when its response arrives', () async {
    repo.detail = ChallengeDetail(
      challenge: challenge(state: ChallengeState.archived),
      entries: [],
      myEntryCount: 0,
    );
    repo.openList = () async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return [
        WeeklyChallenge(
          id: 'just-opened',
          theme: 'Just opened',
          state: ChallengeState.open,
          opensAt: DateTime.now().toUtc(),
          closesAt: DateTime.utc(2100),
        ),
      ];
    };
    await cubit.load('2026-10-26');
    expect(cubit.state.current?.id, 'just-opened');
  });

  test('a failed optional open list keeps the ended detail and past list', () async {
    repo.detail = ChallengeDetail(
      challenge: challenge(state: ChallengeState.archived),
      entries: [],
      myEntryCount: 0,
    );
    repo.openList = () async => throw Exception('offline');
    await cubit.load('2026-10-26');
    expect(cubit.state.failed, isFalse);
    expect(cubit.state.detail, isNotNull);
    expect(cubit.state.past, hasLength(1));
    expect(cubit.state.current, isNull);
  });

  for (final fail in [false, true]) {
    test('replacement ignores a pending optional list (failure=$fail)', () async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      final pending = Completer<List<WeeklyChallenge>>();
      final started = Completer<void>();
      repo.detail = ChallengeDetail(
        challenge: challenge(state: ChallengeState.archived),
        entries: [],
        myEntryCount: 0,
      );
      repo.openList = () {
        started.complete();
        return pending.future;
      };
      final old = cubit.load('ended');
      await started.future;
      repo.detail = ChallengeDetail(challenge: challenge(), entries: [entry()], myEntryCount: 0);
      await cubit.load('2026-10-26');
      if (fail) {
        pending.completeError(Exception('offline'));
      } else {
        pending.complete([challenge()]);
      }
      await old;
      expect(cubit.state.detail!.challenge.state, ChallengeState.open);
      expect(cubit.state.current, isNull);
      expect(cubit.state.failed, isFalse);
      expect(analytics.events.where((e) => e.eventName == 'challenge_viewed'), hasLength(1));
    });
  }

  for (final fail in [false, true]) {
    test('a pending vote preserves the open link after an ended refresh (failure=$fail)', () async {
      await cubit.load('2026-10-26');
      final pending = Completer<({bool voted, int voteCount})>();
      repo.pendingVote = pending.future;
      final voting = cubit.toggleVote(entry());
      repo.detail = ChallengeDetail(
        challenge: challenge(state: ChallengeState.archived),
        entries: [entry()],
        myEntryCount: 0,
      );
      final other = WeeklyChallenge(
        id: 'other',
        theme: 'Other',
        state: ChallengeState.open,
        opensAt: DateTime.utc(2020),
        closesAt: DateTime.utc(2100),
      );
      repo.openList = () async => [challenge(), other];
      await cubit.load('2026-10-26');
      expect(cubit.state.current, same(other));
      if (fail) {
        pending.completeError(const ChallengeException(ChallengeError.dailyLimit));
      } else {
        pending.complete((voted: true, voteCount: 9));
      }
      await voting;
      expect(cubit.state.current, same(other));
      expect(cubit.state.detail!.entries.single.voteCount, fail ? 4 : 9);
    });
  }

  test('loads approved entries and past challenges', () async {
    await cubit.load('2026-10-26');
    expect(cubit.state.detail!.entries.single.creatorName, 'Maya');
    expect(cubit.state.past.single.state, ChallengeState.archived);
  });
  test('vote and unvote update immediately, then accept server counts', () async {
    await cubit.load('2026-10-26');
    final pending = Completer<({bool voted, int voteCount})>();
    repo.pendingVote = pending.future;
    final vote = cubit.toggleVote(entry());
    expect(cubit.state.detail!.entries.single.voted, isTrue);
    expect(cubit.state.detail!.entries.single.voteCount, 5);
    pending.complete((voted: true, voteCount: 9));
    await vote;
    expect(cubit.state.detail!.entries.single.voteCount, 9);
    repo.pendingVote = null;
    await cubit.toggleVote(cubit.state.detail!.entries.single);
    expect(cubit.state.detail!.entries.single.voted, isFalse);
    expect(repo.votes, [true, false]);
  });
  test('failed vote restores the previous count and exposes a typed error', () async {
    await cubit.load('2026-10-26');
    final pending = Completer<({bool voted, int voteCount})>();
    repo.pendingVote = pending.future;
    final vote = cubit.toggleVote(entry());
    pending.completeError(const ChallengeException(ChallengeError.dailyLimit));
    await vote;
    expect(cubit.state.detail!.entries.single.voteCount, 4);
    expect(cubit.state.detail!.entries.single.voted, isFalse);
    expect(cubit.state.error, ChallengeError.dailyLimit);
  });
  test('refresh never keeps withdrawn rows and ignores an older response', () async {
    await cubit.load('2026-10-26');
    final old = Completer<ChallengeDetail>();
    repo.pendingLoad = old.future;
    final first = cubit.load('2026-10-26');
    expect(cubit.state.detail, isNull);
    repo.pendingLoad = null;
    repo.detail = ChallengeDetail(challenge: challenge(), entries: [], myEntryCount: 1);
    await cubit.load('2026-10-26');
    old.complete(ChallengeDetail(challenge: challenge(), entries: [entry()], myEntryCount: 0));
    await first;
    expect(cubit.state.detail!.entries, isEmpty);
    repo.fail = true;
    await cubit.load('2026-10-26');
    expect(cubit.state.detail, isNull);
    expect(cubit.state.error, ChallengeError.missing);
  });
  test('refresh preserves a vote finishing after its request started without resurrecting absent rows', () async {
    await cubit.load('2026-10-26');
    final pendingVote = Completer<({bool voted, int voteCount})>();
    repo.pendingVote = pendingVote.future;
    final voting = cubit.toggleVote(entry());
    final pendingLoad = Completer<ChallengeDetail>();
    repo.pendingLoad = pendingLoad.future;
    final loading = cubit.load('2026-10-26');
    pendingVote.complete((voted: true, voteCount: 8));
    await voting;
    pendingLoad.complete(repo.detail);
    await loading;
    expect(cubit.state.detail!.entries.single.voteCount, 8);
    expect(cubit.state.detail!.entries.single.voted, isTrue);
  });
  test('own entries and closed challenges cannot vote', () async {
    repo.detail = ChallengeDetail(challenge: challenge(), entries: [entry(mine: true)], myEntryCount: 1);
    await cubit.load('2026-10-26');
    await cubit.toggleVote(entry());
    expect(repo.votes, isEmpty);
    repo.detail = ChallengeDetail(
      challenge: challenge(state: ChallengeState.votingClosed),
      entries: [entry()],
      myEntryCount: 0,
    );
    await cubit.load('2026-10-26');
    await cubit.toggleVote(entry());
    expect(repo.votes, isEmpty);
  });

  for (final openChip in [false, true]) {
    test('the saved challenge paints when the block list loads, with one server call (openChip=$openChip)', () async {
      final dir = Directory.systemTemp.createTempSync('prism-challenges-start');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('challenges', directory: dir);
      final saved = challengeMap(winner: row('wall'));
      await store.write('detail:|2026-10-26|top', {
        'challenge': saved,
        'entries': [row('wall')],
      });
      await store.write('list:|open', {
        'challenges': [saved],
      });
      final blocks = FakeUserBlockRepository.pending();
      final calls = <String>[];
      final remote = Completer<Object?>();
      final repository = WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(FakeFirestoreClient(), blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (name, _) {
          calls.add(name);
          return remote.future;
        },
        store: store,
      );
      final cubit = WeeklyChallengesCubit(repository);
      addTearDown(cubit.close);
      final initial = openChip ? cubit.loadOpen() : cubit.load('2026-10-26');
      await waitUntil(() => calls.isNotEmpty);
      expect(calls, isNotEmpty);
      expect(cubit.state.current ?? cubit.state.detail, isNull);

      blocks.completeInitial({});
      await waitUntil(() => openChip ? cubit.state.current?.winner != null : cubit.state.detail?.entries.length == 1);
      if (openChip) {
        expect(cubit.state.current?.winner, isNotNull);
        expect(calls, ['listWeeklyChallenges']);
      } else {
        expect(cubit.state.detail?.entries, hasLength(1));
        expect(calls.toSet(), hasLength(calls.length));
      }
      final settled = openChip
          ? repository.list(past: false)
          : Future.wait([
              repository.get('2026-10-26', ChallengeSort.top),
              expectLater(repository.list(past: true), throwsA(isA<ChallengeException>())),
            ]);
      remote.completeError(FirebaseFunctionsException(code: 'unavailable', message: 'offline'));
      await settled;
      await initial;
      expect(calls.toSet(), hasLength(calls.length));
      expect(openChip ? cubit.state.current?.winner : cubit.state.detail?.entries.single, isNotNull);
    });
  }

  for (final openChip in [false, true]) {
    for (final callableFirst in [false, true]) {
      test('recovers after a block timeout (openChip=$openChip, callableFirst=$callableFirst)', () async {
        final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
        final pending = Completer<Object?>();
        final started = Completer<void>();
        final target = openChip ? 'listWeeklyChallenges' : 'getWeeklyChallenge';
        int targetCalls = 0;
        final response = {
          'challenges': [challengeMap(winner: row('wall'))],
          'challenge': challengeMap(winner: row('wall')),
          'entries': [row('wall'), row('blocked-wall', creator: 'blocked')],
          'myEntryCount': 0,
        };
        final firestore = FakeFirestoreClient(
          onQuery: (_) => [
            (id: 'wall', data: {'id': 'logical-wall', 'creatorUid': 'creator', 'review': true}),
          ],
        );
        final cubit = WeeklyChallengesCubit(
          WeeklyChallengesRepositoryImpl.withCaller(
            WallRemixRepository(firestore, blocks),
            ChallengeAdmissionTracker(InMemoryLocalStore()),
            (name, _) async {
              if (name != target || ++targetCalls != 1) return response;
              started.complete();
              return pending.future;
            },
            firestoreClient: firestore,
          ),
        );
        addTearDown(cubit.close);
        final loaded = openChip ? cubit.loadOpen() : cubit.load('2026-10-26');
        await started.future;

        if (callableFirst) {
          pending.complete(response);
          await loaded;
          expect(openChip ? cubit.state.current?.winner : cubit.state.detail?.challenge.winner, isNull);
        }
        // Subscribe before publishing blocks. The second loading state is emitted before the recovery request.
        final recovering = cubit.stream.where((state) => state.loading).skip(callableFirst ? 0 : 1).first;
        blocks.completeInitial({'blocked'});
        await recovering;
        if (!callableFirst) pending.complete(response);
        await loaded;
        await waitUntil(() => !cubit.state.loading);

        expect(cubit.state.failed, isFalse);
        expect(targetCalls, 2);
        if (openChip) {
          expect(cubit.state.current?.winner?.id, 'wall');
        } else {
          expect(cubit.state.detail?.entries.map((entry) => entry.id), ['wall']);
          expect(cubit.state.detail?.challenge.winner?.id, 'wall');
        }
      });
    }
  }

  test('entries hidden by a block list that was not there in time come back when it loads', () async {
    final blocks = FakeUserBlockRepository.pending()..timeOutInitialLoad();
    final firestore = FakeFirestoreClient(
      onQuery: (_) => [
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
    final cubit = WeeklyChallengesCubit(
      WeeklyChallengesRepositoryImpl.withCaller(
        WallRemixRepository(firestore, blocks),
        ChallengeAdmissionTracker(InMemoryLocalStore()),
        (name, _) async => name == 'listWeeklyChallenges'
            ? {
                'challenges': [challengeMap()],
              }
            : {
                'challenge': challengeMap(),
                'entries': [row('wall')],
                'myEntryCount': 0,
              },
      ),
    );
    addTearDown(cubit.close);
    await cubit.load('2026-10-26');
    expect(cubit.state.detail!.entries, isEmpty);
    blocks.completeInitial({});
    await pumpEventQueue();
    expect(cubit.state.detail!.entries.single.id, 'wall');
  });
}
