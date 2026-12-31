import 'dart:async';
import 'dart:io';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/wall_comments/data/wall_comments_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import 'fake_wall_comments_repository.dart';
import '../../support/offline_sdk_firestore_client.dart';

class _Client extends FakeFirestoreClient {
  FirestoreQuerySpec? spec;
  Future<List<FakeDocRow>>? pendingRows;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    this.spec = spec;
    if (queryError case final Object error) throw error;
    return (await pendingRows ?? onQuery?.call(spec) ?? const <FakeDocRow>[])
        .map((FakeDocRow row) => map(row.data, row.id))
        .toList(growable: false);
  }
}

void main() {
  test('comment reads use memoryFirst caching and persist first-page snapshot for offline reads', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-comments-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('comments', directory: dir);
    final _Client client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (
          id: 'c1',
          data: <String, dynamic>{
            'authorUid': 'u1',
            'authorName': 'Ana',
            'authorPhoto': '',
            'text': 'Nice wall',
            'createdAt': DateTime.utc(2026, 10, 14).toIso8601String(),
          },
        ),
      ];
    final WallCommentsRepository repo = WallCommentsRepository(client, store: store);

    final page = await repo.fetchPage('wall');
    expect(client.spec!.cachePolicy, FirestoreCachePolicy.memoryFirst);
    expect(page.items.single.id, 'c1');

    await Future<void>.delayed(const Duration(milliseconds: 50));
    client.queryError = FirestoreError(code: 'unavailable', message: 'offline');
    final offlinePage = await repo.fetchPage('wall');
    expect(offlinePage.items.single.id, 'c1');
  });

  for (final mutation in ['delete', 'hide', 'add', 'permission-denied']) {
    test('an in-flight first page cannot repopulate disk after $mutation', () async {
      final dir = Directory.systemTemp.createTempSync('prism-comments-race');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = DurableJsonStore('comments', directory: dir);
      final rows = [
        (id: 'c1', data: <String, Object?>{'authorUid': 'u1', 'text': 'Old'}),
      ];
      final client = _Client()..onQuery = (_) => rows;
      final repo = WallCommentsRepository.withCaller(
        client,
        (_, _) async => {
          'ok': true,
          'comment': {'id': 'posted'},
        },
        store: store,
      );
      await repo.fetchPage('wall');
      expect((await repo.readCachedFirstPage('wall'))?.items.single.id, 'c1');

      final pending = Completer<List<FakeDocRow>>();
      client.pendingRows = pending.future;
      final oldRead = repo.fetchPage('wall');
      switch (mutation) {
        case 'delete':
          await repo.delete(wallId: 'wall', commentId: 'c1');
        case 'hide':
          await repo.setHidden(wallId: 'wall', commentId: 'c1', hidden: true);
        case 'add':
          await repo.add(wallId: 'wall', text: 'New', requestId: 'post');
        case 'permission-denied':
          client.queryError = FirestoreError(code: 'permission-denied', message: 'denied');
          await expectLater(repo.fetchPage('wall'), throwsA(isA<FirestoreError>()));
          expect(await repo.readCachedFirstPage('wall'), isNull);
      }
      pending.complete(rows);
      expect((await oldRead).items.single.id, 'c1');
      expect(await repo.readCachedFirstPage('wall'), isNull);
    });
  }

  test('paging does not read a potentially hidden or deleted cursor document', () async {
    final _Client client = _Client();
    await WallCommentsRepository(client).fetchPage('wall', after: commentFor('hidden'));
    expect(client.spec!.startAfterDocId, isNull);
    expect(client.spec!.startAfterFieldValues!.last, 'hidden');
  });

  test('an incomplete SDK cache offline cannot replace the saved comments', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-comments-sdk-cache');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('comments', directory: dir);
    final sdk = OfflineSdkFirestoreClient(
      onQuery: (_) => <FakeDocRow>[
        (
          id: 'c1',
          data: <String, dynamic>{
            'authorUid': 'u1',
            'authorName': 'Ana',
            'authorPhoto': '',
            'text': 'Nice wall',
            'createdAt': DateTime.utc(2026, 10, 14).toIso8601String(),
          },
        ),
      ],
    )..online = true;
    final repo = WallCommentsRepository(sdk, store: store);
    await repo.fetchPage('wall');

    sdk
      ..online = false
      ..onQuery = (_) => const <FakeDocRow>[];
    expect((await repo.fetchPage('wall')).items.single.id, 'c1');
    expect((await repo.readCachedFirstPage('wall'))!.items.single.id, 'c1');
  });
}
