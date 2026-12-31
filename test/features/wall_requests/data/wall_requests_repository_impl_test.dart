import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_requests/data/wall_requests_repository_impl.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_user_block_repository.dart';

Map<Object?, Object?> _requestMap({String id = 'r1', String text = 'Neon tokyo street'}) => <Object?, Object?>{
  'id': id,
  'text': text,
  'tags': <Object?>['Neon', 'Cyberpunk'],
  'voteCount': 7,
  'status': 'filled',
  'createdAtMs': 1000,
  'requesterName': 'Ana',
  'requesterPhoto': 'https://example.com/p.png',
  'mine': true,
  'voted': true,
  'hidden': false,
  'filledWallId': 'w1',
  'filledWallThumb': 'https://example.com/t.jpg',
  'filledBy': 'studio',
  'filledAtMs': 2000,
};

void main() {
  late List<String> names;
  late List<Map<String, Object?>> payloads;
  late Future<Object?> Function(String name, Map<String, Object?> data) respond;
  late WallRequestsRepositoryImpl repo;

  setUp(() {
    names = <String>[];
    payloads = <Map<String, Object?>>[];
    respond = (String name, Map<String, Object?> data) async => null;
    repo = WallRequestsRepositoryImpl.withCaller((String name, Map<String, Object?> data) {
      names.add(name);
      payloads.add(data);
      return respond(name, data);
    });
  });

  group('list', () {
    test('calls listWallRequests with the tab wire value and parses the rows', () async {
      respond = (_, _) async => <Object?, Object?>{
        'requests': <Object?>[_requestMap()],
      };

      final List<WallRequest> requests = await repo.list(WallRequestTab.newest);

      expect(names, <String>['listWallRequests']);
      expect(payloads.single, <String, Object?>{'tab': 'new'});
      expect(requests, hasLength(1));
      final WallRequest request = requests.single;
      expect(request.id, 'r1');
      expect(request.text, 'Neon tokyo street');
      expect(request.tags, <String>['Neon', 'Cyberpunk']);
      expect(request.voteCount, 7);
      expect(request.status, WallRequestStatus.filled);
      expect(request.mine, isTrue);
      expect(request.voted, isTrue);
      expect(request.filledBy, WallRequestFiller.studio);
      expect(request.filledAt, DateTime.fromMillisecondsSinceEpoch(2000));
      expect(request.createdAt, DateTime.fromMillisecondsSinceEpoch(1000));
    });

    test('a response without a requests list is unknown', () async {
      respond = (_, _) async => <Object?, Object?>{'requests': 'nope'};

      await expectLater(
        repo.list(WallRequestTab.top),
        throwsA(isA<WallRequestException>().having((e) => e.error, 'error', WallRequestError.unknown)),
      );
    });

    test('a response that is not a map is unknown', () async {
      respond = (_, _) async => 'nope';

      await expectLater(
        repo.list(WallRequestTab.top),
        throwsA(isA<WallRequestException>().having((e) => e.error, 'error', WallRequestError.unknown)),
      );
    });
  });

  group('create', () {
    test('created returns WallRequestCreated and sends the payload', () async {
      respond = (_, _) async => <Object?, Object?>{'status': 'created', 'request': _requestMap()};

      final CreateWallRequestResult result = await repo.create(text: 'Neon tokyo', tags: <String>['Neon']);

      expect(names, <String>['createWallRequest']);
      expect(payloads.single, <String, Object?>{
        'text': 'Neon tokyo',
        'tags': <String>['Neon'],
        'force': false,
      });
      expect(result, isA<WallRequestCreated>());
      expect(result.request.id, 'r1');
    });

    test('force is sent as true when asked', () async {
      respond = (_, _) async => <Object?, Object?>{'status': 'created', 'request': _requestMap()};

      await repo.create(text: 'Neon tokyo', tags: <String>[], force: true);

      expect(payloads.single['force'], isTrue);
    });

    test('duplicate returns WallRequestDuplicate with exact from the response', () async {
      respond = (_, _) async => <Object?, Object?>{'status': 'duplicate', 'exact': true, 'request': _requestMap()};

      final CreateWallRequestResult result = await repo.create(text: 'Neon tokyo', tags: <String>[]);

      expect(result, isA<WallRequestDuplicate>());
      expect((result as WallRequestDuplicate).exact, isTrue);
      expect(result.request.id, 'r1');
    });

    test('duplicate without exact is not exact', () async {
      respond = (_, _) async => <Object?, Object?>{'status': 'duplicate', 'request': _requestMap()};

      final CreateWallRequestResult result = await repo.create(text: 'Neon tokyo', tags: <String>[]);

      expect((result as WallRequestDuplicate).exact, isFalse);
    });

    test('an unknown status is unknown', () async {
      respond = (_, _) async => <Object?, Object?>{'status': 'weird', 'request': _requestMap()};

      await expectLater(
        repo.create(text: 'Neon tokyo', tags: <String>[]),
        throwsA(isA<WallRequestException>().having((e) => e.error, 'error', WallRequestError.unknown)),
      );
    });
  });

  group('setVote', () {
    test('sends the vote and returns the server count', () async {
      respond = (_, _) async => <Object?, Object?>{'voted': true, 'voteCount': 8};

      final int count = await repo.setVote('r1', vote: true);

      expect(names, <String>['setWallRequestVote']);
      expect(payloads.single, <String, Object?>{'requestId': 'r1', 'vote': true});
      expect(count, 8);
    });

    test('a response without a count is unknown', () async {
      respond = (_, _) async => <Object?, Object?>{'voted': true};

      await expectLater(
        repo.setVote('r1', vote: true),
        throwsA(isA<WallRequestException>().having((e) => e.error, 'error', WallRequestError.unknown)),
      );
    });
  });

  group('setHidden', () {
    test('sends requestId and hidden', () async {
      respond = (_, _) async => null;

      await repo.setHidden('r1', hidden: true);

      expect(names, <String>['setWallRequestHidden']);
      expect(payloads.single, <String, Object?>{'requestId': 'r1', 'hidden': true});
    });
  });

  group('error mapping', () {
    final List<(String, String, WallRequestError)> rows = <(String, String, WallRequestError)>[
      ('unauthenticated', '', WallRequestError.signedOut),
      ('invalid-argument', 'text-rejected', WallRequestError.textRejected),
      ('resource-exhausted', 'daily-limit', WallRequestError.dailyLimit),
      ('failed-precondition', 'own-request', WallRequestError.ownRequest),
      ('failed-precondition', 'request-closed', WallRequestError.closed),
      ('failed-precondition', 'account-too-new', WallRequestError.accountTooNew),
      ('failed-precondition', 'account-closed', WallRequestError.unknown),
      ('not-found', 'request-missing', WallRequestError.missing),
      ('internal', '', WallRequestError.unknown),
    ];

    for (final (String code, String message, WallRequestError expected) in rows) {
      test('$code / "$message" maps to $expected', () async {
        respond = (_, _) async => throw FirebaseFunctionsException(code: code, message: message);

        await expectLater(
          repo.setVote('r1', vote: true),
          throwsA(isA<WallRequestException>().having((e) => e.error, 'error', expected)),
        );
      });
    }

    test('any other exception is unknown', () async {
      respond = (_, _) async => throw StateError('boom');

      await expectLater(
        repo.list(WallRequestTab.top),
        throwsA(isA<WallRequestException>().having((e) => e.error, 'error', WallRequestError.unknown)),
      );
    });
  });

  group('caching and invalidation', () {
    test('caches list per tab within TTL, coalesces concurrent reads, and invalidates on writes', () async {
      DateTime now = DateTime.utc(2026, 11, 1, 12);
      final List<String> calls = <String>[];
      final WallRequestsRepositoryImpl cachedRepo = WallRequestsRepositoryImpl.withCaller((
        String name,
        Map<String, Object?> data,
      ) async {
        calls.add(name);
        if (name == 'listWallRequests') {
          return <Object?, Object?>{
            'requests': <Object?>[_requestMap()],
          };
        }
        if (name == 'setWallRequestVote') return <Object?, Object?>{'voted': true, 'voteCount': 8};
        if (name == 'createWallRequest') return <Object?, Object?>{'status': 'created', 'request': _requestMap()};
        return null;
      }, clock: () => now);

      await Future.wait(<Future<List<WallRequest>>>[
        cachedRepo.list(WallRequestTab.top),
        cachedRepo.list(WallRequestTab.top),
      ]);
      expect(calls, <String>['listWallRequests']);

      // Within 2-min TTL: cache hit.
      now = now.add(const Duration(minutes: 1));
      await cachedRepo.list(WallRequestTab.top);
      expect(calls, <String>['listWallRequests']);

      // Voting patches cached tabs optimistically instead of wiping all 3 tab caches.
      await cachedRepo.setVote('r1', vote: true);
      final List<WallRequest> patched = await cachedRepo.list(WallRequestTab.top);
      expect(patched.single.voteCount, 8);
      expect(patched.single.voted, isTrue);
      expect(calls, <String>['listWallRequests', 'setWallRequestVote']);

      // Creating invalidates cache.
      await cachedRepo.create(text: 'New prompt', tags: const <String>[]);
      await cachedRepo.list(WallRequestTab.top);
      expect(calls.where((String c) => c == 'listWallRequests'), hasLength(2));

      // Hiding invalidates cache.
      await cachedRepo.setHidden('r1', hidden: true);
      await cachedRepo.list(WallRequestTab.top);
      expect(calls.where((String c) => c == 'listWallRequests'), hasLength(3));

      // After TTL expiry, list refreshes.
      now = now.add(const Duration(minutes: 3));
      await cachedRepo.list(WallRequestTab.top);
      expect(calls.where((String c) => c == 'listWallRequests'), hasLength(4));
    });

    test('sends ifHash on revalidation, handles notModified, and serves disk snapshot offline', () async {
      DateTime now = DateTime.utc(2026, 11, 1, 12);
      final Directory dir = Directory.systemTemp.createTempSync('prism-requests-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final DurableJsonStore store = DurableJsonStore('requests', directory: dir);
      final List<Map<String, Object?>> sent = <Map<String, Object?>>[];
      final WallRequestsRepositoryImpl diskRepo = WallRequestsRepositoryImpl.withCaller(
        (String name, Map<String, Object?> data) async {
          sent.add(data);
          if (data['ifHash'] == 'hash-abc') {
            return <Object?, Object?>{'notModified': true, 'hash': 'hash-abc'};
          }
          return <Object?, Object?>{
            'requests': <Object?>[_requestMap()],
            'hash': 'hash-abc',
          };
        },
        clock: () => now,
        store: store,
      );

      final List<WallRequest> initial = await diskRepo.list(WallRequestTab.top);
      expect(initial.single.id, 'r1');

      now = now.add(const Duration(minutes: 5));
      final List<WallRequest> revalidated = await diskRepo.list(WallRequestTab.top);
      expect(revalidated.single.id, 'r1');
      expect(sent.last['ifHash'], 'hash-abc');

      expect(await store.read('tab:|top'), isNotNull);
      final WallRequestsRepositoryImpl offlineRepo = WallRequestsRepositoryImpl.withCaller(
        (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline'),
        clock: () => now,
        store: store,
      );
      expect((await offlineRepo.readCached(WallRequestTab.top))?.single.id, 'r1');
      expect((await offlineRepo.list(WallRequestTab.top)).single.id, 'r1');
    });

    test('anonymous cached rows are unsafe after the viewer blocks someone or blocks are unknown', () async {
      final dir = Directory.systemTemp.createTempSync('prism-requests-blocks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('requests', directory: dir);
      final previous = app_state.prismUser;
      addTearDown(() => app_state.prismUser = previous);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'viewer'
        ..loggedIn = true;
      final blocks = FakeUserBlockRepository.pending()..completeInitial({});
      getIt.registerSingleton<UserBlockRepository>(blocks);
      addTearDown(() => getIt.unregister<UserBlockRepository>());
      await store.write('tab:viewer|top', {
        'requests': [_requestMap()],
        'hash': 'old',
      });
      final repo = WallRequestsRepositoryImpl.withCaller(
        (_, _) async => throw FirebaseFunctionsException(code: 'unavailable', message: 'offline'),
        store: store,
      );
      expect(await repo.readCached(WallRequestTab.top), isNotNull);
      blocks.completeInitial({'creator'});
      expect(await repo.readCached(WallRequestTab.top), isNull);
      await expectLater(repo.list(WallRequestTab.top), throwsA(isA<WallRequestException>()));
      blocks.emitUnknown();
      expect(await repo.readCached(WallRequestTab.top), isNull);
      await expectLater(repo.list(WallRequestTab.top), throwsA(isA<WallRequestException>()));
    });

    test('a confirmed vote patches disk-only tabs and clears their validators', () async {
      final dir = Directory.systemTemp.createTempSync('prism-requests-tabs');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('requests', directory: dir);
      getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial({}));
      addTearDown(() => getIt.unregister<UserBlockRepository>());
      final previous = app_state.prismUser;
      addTearDown(() => app_state.prismUser = previous);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'viewer'
        ..loggedIn = true;
      final rows = <Object?>[
        {..._requestMap(), 'voted': false},
      ];
      for (final tab in [WallRequestTab.top, WallRequestTab.newest]) {
        await store.write('tab:viewer|${tab.wire}', {'requests': rows, 'hash': 'old'});
      }
      final repo = WallRequestsRepositoryImpl.withCaller((name, args) async {
        if (name == 'setWallRequestVote') return {'voteCount': 8};
        if (args['tab'] == 'top') return {'notModified': true, 'hash': 'old'};
        expect(args.containsKey('ifHash'), isFalse);
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      }, store: store);

      await repo.list(WallRequestTab.top);
      await repo.setVote('r1', vote: true);
      expect((await repo.readCached(WallRequestTab.newest))?.single.voted, isTrue);
      final offline = (await repo.list(WallRequestTab.newest)).single;
      expect(offline.voted, isTrue);
      expect(offline.voteCount, 8);
    });

    test('a confirmed vote keeps a disk-only tab patched when its disk write fails', () async {
      final dir = Directory.systemTemp.createTempSync('prism-requests-vote-write-failure');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('requests', directory: dir);
      await store.write('tab:|new', {
        'requests': [
          {..._requestMap(), 'voted': false},
        ],
        'hash': 'old',
      });
      final repo = WallRequestsRepositoryImpl.withCaller((name, args) async {
        if (name == 'setWallRequestVote') return {'voteCount': 8};
        expect(args.containsKey('ifHash'), isFalse);
        throw FirebaseFunctionsException(code: 'unavailable', message: 'offline');
      }, store: DurableJsonStore('requests', directory: dir, maxStoreBytesLimit: 1));

      expect(await repo.setVote('r1', vote: true), 8);
      final cached = (await repo.readCached(WallRequestTab.newest))!.single;
      expect(cached.voted, isTrue);
      expect(cached.voteCount, 8);
      expect((await store.read('tab:|new'))?['hash'], 'old');
      expect((await repo.list(WallRequestTab.newest, forceRefresh: true)).single.voteCount, 8);
    });

    test('a hide clears other viewers on disk and fences an in-flight guest list', () async {
      final dir = Directory.systemTemp.createTempSync('prism-requests-hide');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('requests', directory: dir);
      final previous = app_state.prismUser;
      addTearDown(() => app_state.prismUser = previous);
      final guest = app_constants.createGuestPrismUser();
      app_state.prismUser = guest;
      await store.write('tab:previous-viewer|top', {
        'requests': [_requestMap()],
      });
      final stale = Completer<Object?>();
      final started = Completer<void>();
      final repo = WallRequestsRepositoryImpl.withCaller((name, _) async {
        if (name == 'setWallRequestHidden') return null;
        if (!started.isCompleted) {
          started.complete();
          return stale.future;
        }
        return {'requests': <Object?>[]};
      }, store: store);

      final before = repo.list(WallRequestTab.top);
      await started.future;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'admin'
        ..loggedIn = true;
      await repo.setHidden('r1', hidden: true);
      app_state.prismUser = guest;
      stale.complete({
        'requests': [_requestMap()],
      });
      await before;

      expect(await repo.readCached(WallRequestTab.top), isNull);
      expect(await store.read('tab:previous-viewer|top'), isNull);
      expect(await repo.list(WallRequestTab.top), isEmpty);
    });

    for (final mutation in ['vote', 'create', 'hide']) {
      test('a late $mutation invalidates its proper viewer scope', () async {
        final dir = Directory.systemTemp.createTempSync('prism-requests-viewers');
        addTearDown(() => dir.deleteSync(recursive: true));
        final store = DurableJsonStore('requests', directory: dir);
        getIt.registerSingleton<UserBlockRepository>(FakeUserBlockRepository.pending()..completeInitial({}));
        addTearDown(() => getIt.unregister<UserBlockRepository>());
        final previous = app_state.prismUser;
        addTearDown(() => app_state.prismUser = previous);
        final viewer = app_constants.createGuestPrismUser()
          ..id = 'viewer'
          ..loggedIn = true;
        final guest = app_constants.createGuestPrismUser();
        app_state.prismUser = viewer;
        final rows = <Object?>[
          {..._requestMap(), 'voted': false},
        ];
        final result = Completer<Object?>();
        final repo = WallRequestsRepositoryImpl.withCaller((name, _) async {
          if (name == 'listWallRequests') return {'requests': rows};
          return result.future;
        }, store: store);

        await repo.list(WallRequestTab.top);
        final write = switch (mutation) {
          'vote' => repo.setVote('r1', vote: true),
          'create' => repo.create(text: 'Hello', tags: []),
          _ => repo.setHidden('r1', hidden: true),
        };
        app_state.prismUser = guest;
        await repo.list(WallRequestTab.top);
        result.complete(switch (mutation) {
          'vote' => {'voteCount': 8},
          'create' => {'status': 'created', 'request': _requestMap()},
          _ => null,
        });
        await write;

        if (mutation == 'hide') {
          expect(await repo.readCached(WallRequestTab.top), isNull);
          expect(await store.read('tab:|top'), isNull);
        } else {
          expect((await repo.readCached(WallRequestTab.top))?.single.voted, isFalse);
          expect(await store.read('tab:|top'), isNotNull);
        }
        app_state.prismUser = viewer;
        if (mutation == 'vote') {
          expect((await repo.readCached(WallRequestTab.top))?.single.voteCount, 8);
        } else {
          expect(await repo.readCached(WallRequestTab.top), isNull);
        }
      });
    }

    test('a list read from before create can neither fill the cache nor be joined after it', () async {
      final Completer<Object?> staleList = Completer<Object?>();
      int lists = 0;
      final WallRequestsRepositoryImpl repo = WallRequestsRepositoryImpl.withCaller((
        String name,
        Map<String, Object?> data,
      ) async {
        if (name == 'createWallRequest') {
          return <Object?, Object?>{'status': 'created', 'request': _requestMap(id: 'new')};
        }
        lists++;
        if (lists == 1) return staleList.future;
        return <Object?, Object?>{
          'requests': <Object?>[_requestMap(id: 'new'), _requestMap()],
        };
      });

      final Future<List<WallRequest>> before = repo.list(WallRequestTab.top);
      await repo.create(text: 'New prompt', tags: const <String>[]);

      // The read after create makes its own call instead of joining the stale one.
      final List<WallRequest> after = await repo.list(WallRequestTab.top);
      expect(lists, 2);
      expect(after.map((WallRequest r) => r.id), <String>['new', 'r1']);

      staleList.complete(<Object?, Object?>{
        'requests': <Object?>[_requestMap()],
      });
      await before;

      // The stale response did not overwrite the post-create cache.
      final List<WallRequest> cached = await repo.list(WallRequestTab.top);
      expect(lists, 2);
      expect(cached.map((WallRequest r) => r.id), <String>['new', 'r1']);
    });
  });
}
