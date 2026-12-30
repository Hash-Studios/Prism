import 'dart:io';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/wall_comments/data/wall_comments_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';
import 'fake_wall_comments_repository.dart';

class _Client extends FakeFirestoreClient {
  FirestoreQuerySpec? spec;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) async {
    this.spec = spec;
    if (queryError case final Object error) throw error;
    return (onQuery?.call(spec) ?? const <FakeDocRow>[])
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

  test('paging does not read a potentially hidden or deleted cursor document', () async {
    final _Client client = _Client();
    await WallCommentsRepository(client).fetchPage('wall', after: commentFor('hidden'));
    expect(client.spec!.startAfterDocId, isNull);
    expect(client.spec!.startAfterFieldValues!.last, 'hidden');
  });
}
