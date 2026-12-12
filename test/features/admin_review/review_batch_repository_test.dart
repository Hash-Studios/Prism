import 'dart:async';

import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/features/admin_review/data/review_batch_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firestore_client.dart';

FakeDocRow _wall(int i, {bool inDrop = false}) =>
    (id: 'W$i', data: <String, dynamic>{'review': false, if (inDrop) 'dropWeek': '2026-W42'});

void main() {
  test('pages through Drop walls until the batch is full', () async {
    final FakeFirestoreClient client = FakeFirestoreClient();
    client.onQuery = (spec) {
      final int start = spec.startAfterDocId == null ? 0 : int.parse(spec.startAfterDocId!.substring(1)) + 1;
      return <FakeDocRow>[for (int i = start; i < start + 20; i++) _wall(i, inDrop: i < 30)];
    };

    final walls = await ReviewBatchRepository(client).fetchPendingWallsBatch();

    expect(walls.map((w) => w.id), <String>[for (int i = 30; i < 50; i++) 'W$i']);
    expect(client.querySpecs.map((s) => s.startAfterDocId), <String?>[null, 'W19', 'W39']);
    expect(client.querySpecs.every((s) => s.limit == 20), isTrue);
  });

  test('stops when the query runs out', () async {
    final FakeFirestoreClient client = FakeFirestoreClient();
    client.onQuery = (spec) => spec.startAfterDocId == null
        ? <FakeDocRow>[for (int i = 0; i < 20; i++) _wall(i, inDrop: i.isEven)]
        : <FakeDocRow>[_wall(20), _wall(21, inDrop: true)];

    final walls = await ReviewBatchRepository(client).fetchPendingWallsBatch();

    expect(walls, hasLength(11));
    expect(client.querySpecs, hasLength(2));
  });

  group('categorizeWalls', () {
    test('runs with bounded concurrency, skips categorized walls, and streams onCategorized immediately', () async {
      final FakeFirestoreClient client = FakeFirestoreClient();
      final Map<String, Completer<Object?>> completers = <String, Completer<Object?>>{};
      int active = 0;
      int maxActive = 0;
      final List<String> calledIds = <String>[];

      final ReviewBatchRepository repo = ReviewBatchRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) async {
        expect(name, 'categorizeWallpaper');
        final String wallId = data['wallId']! as String;
        calledIds.add(wallId);
        active++;
        if (active > maxActive) maxActive = active;
        final Completer<Object?> completer = completers.putIfAbsent(wallId, Completer<Object?>.new);
        try {
          return await completer.future;
        } finally {
          active--;
        }
      });

      final List<FirestoreDocument> walls = <FirestoreDocument>[
        const FirestoreDocument('w1', <String, dynamic>{'category': ''}),
        const FirestoreDocument('w2', <String, dynamic>{'category': 'Nature'}),
        const FirestoreDocument('w3', <String, dynamic>{'category': 'General'}),
        const FirestoreDocument('w4', <String, dynamic>{}),
        const FirestoreDocument('w5', <String, dynamic>{'category': ''}),
        const FirestoreDocument('w6', <String, dynamic>{'category': 'General'}),
        const FirestoreDocument('w7', <String, dynamic>{'category': 'Minimal'}),
      ];

      final List<(String, String)> streamed = <(String, String)>[];
      final Future<void> run = repo.categorizeWalls(
        walls,
        maxConcurrency: 2,
        onCategorized: (String id, String category) => streamed.add((id, category)),
      );

      await Future<void>.delayed(Duration.zero);
      // Bounded to 2 concurrent calls even though 5 walls need categorization.
      expect(maxActive, 2);
      expect(calledIds, <String>['w1', 'w3']);

      // Completing w3 streams its category immediately before w1 finishes.
      completers['w3']!.complete(<String, Object?>{'success': true, 'category': 'Abstract'});
      await Future<void>.delayed(Duration.zero);
      expect(streamed, <(String, String)>[('w3', 'Abstract')]);
      expect(calledIds, <String>['w1', 'w3', 'w4']);

      // Fail w4 to confirm errors do not abort remaining walls.
      completers['w4']!.completeError(StateError('vision-timeout'));
      completers['w1']!.complete(<String, Object?>{'success': true, 'category': 'Amoled'});
      await Future<void>.delayed(Duration.zero);

      completers['w5']!.complete(<String, Object?>{'success': true, 'category': ''});
      completers['w6']!.complete(<String, Object?>{'success': true, 'category': 'Space'});

      await run;

      expect(maxActive, 2);
      expect(calledIds, <String>['w1', 'w3', 'w4', 'w5', 'w6']);
      expect(streamed, <(String, String)>[('w3', 'Abstract'), ('w1', 'Amoled'), ('w6', 'Space')]);
    });

    test('stops dispatching new RPCs and skips callbacks once isCancelled returns true', () async {
      final FakeFirestoreClient client = FakeFirestoreClient();
      final Map<String, Completer<Object?>> completers = <String, Completer<Object?>>{};
      final List<String> calledIds = <String>[];
      bool cancelled = false;

      final ReviewBatchRepository repo = ReviewBatchRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) {
        final String wallId = data['wallId']! as String;
        calledIds.add(wallId);
        return completers.putIfAbsent(wallId, Completer<Object?>.new).future;
      });

      final List<FirestoreDocument> walls = <FirestoreDocument>[
        for (int i = 1; i <= 6; i++) FirestoreDocument('w$i', const <String, dynamic>{'category': 'General'}),
      ];

      final List<(String, String)> streamed = <(String, String)>[];
      final Future<void> run = repo.categorizeWalls(
        walls,
        maxConcurrency: 2,
        isCancelled: () => cancelled,
        onCategorized: (String id, String category) => streamed.add((id, category)),
      );

      await Future<void>.delayed(Duration.zero);
      expect(calledIds, <String>['w1', 'w2']);

      cancelled = true;
      completers['w1']!.complete(<String, Object?>{'category': 'Abstract'});
      completers['w2']!.complete(<String, Object?>{'category': 'Amoled'});
      await run;

      expect(calledIds, <String>['w1', 'w2']);
      expect(streamed, isEmpty);
    });
  });
}
