// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types, avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/legacy_thumbnail_file_service.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

class _MockSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _MockInternetConnectionChecker extends Mock implements InternetConnectionChecker {}

String? _legacyInlineProxyUrl(String url, String owner, String repo) {
  if (owner.isEmpty || repo.isEmpty) return null;
  final RegExpMatch? match = RegExp(r'^https://raw\.githubusercontent\.com/([^?#]+)$').firstMatch(url);
  if (match == null) return null;
  final List<String> encoded = match.group(1)!.split('/');
  try {
    final List<String> parts = encoded.map(Uri.decodeComponent).toList();
    if (parts.length < 4 ||
        parts[0].toLowerCase() != owner.toLowerCase() ||
        parts[1] != repo ||
        !RegExp(r'^[A-Za-z0-9._-]{1,255}$').hasMatch(parts[2]) ||
        parts.any(
          (part) => part.isEmpty || part == '.' || part == '..' || RegExp(r'[/\\%?#\x00-\x1f\x7f]').hasMatch(part),
        ) ||
        !parts.last.startsWith('thumb_') ||
        parts.last == 'thumb_') {
      return null;
    }
    final String path = encoded.skip(2).join('/');
    if (path.length > 1024) return null;
    return 'https://prismwalls.com/api/legacy-thumbs/$path';
  } on FormatException {
    return null;
  }
}

void main() {
  group('NAP-02 Firestore & Network Performance Benchmarks', () {
    test('benchmark 1: getById cache/single-flight and cross-sourceTag query deduplication', () async {
      final firestore = _MockFirestore();
      final collection = _MockCollection();
      final doc = _MockDoc();
      final snap = _MockSnapshot();
      final querySnap = _MockQuerySnapshot();
      final queryDoc = _MockQueryDoc();

      when(() => firestore.collection('walls')).thenReturn(collection);
      when(() => collection.doc('w1')).thenReturn(doc);
      when(() => snap.exists).thenReturn(true);
      when(() => snap.id).thenReturn('w1');
      when(() => snap.data()).thenReturn(<String, dynamic>{'title': 'Prism Wall', 'views': 42});
      when(() => queryDoc.id).thenReturn('w1');
      when(() => queryDoc.exists).thenReturn(true);
      when(() => queryDoc.data()).thenReturn(<String, dynamic>{'title': 'Prism Wall', 'views': 42});
      when(() => querySnap.docs).thenReturn(<QueryDocumentSnapshot<Map<String, dynamic>>>[queryDoc]);

      const simulatedRpcDelay = Duration(milliseconds: 5);
      var docReads = 0;
      var queryReads = 0;
      when(() => doc.get()).thenAnswer((_) async {
        docReads++;
        await Future<void>.delayed(simulatedRpcDelay);
        return snap;
      });
      when(() => collection.get()).thenAnswer((_) async {
        queryReads++;
        await Future<void>.delayed(simulatedRpcDelay);
        return querySnap;
      });

      final client = FirestoreTrackedClient(firestore, const NoopFirestoreTelemetrySink());

      // Baseline: 40 uncached getById calls (preferCacheFirst: false, dedupeWindowMs: 0).
      const int iterations = 40;
      docReads = 0;
      final swGetBefore = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        await client.getById<String>('walls', 'w1', (d, _) => d['title'] as String, sourceTag: 'bench.uncached.$i');
      }
      swGetBefore.stop();
      final int uncachedDocReads = docReads;

      // Optimized: 40 cached getById calls (warmed once, 39 memory hits) + 20 concurrent single-flight.
      client.clearQueryCache();
      docReads = 0;
      final swGetAfter = Stopwatch()..start();
      await Future.wait(
        List<Future<String?>>.generate(
          20,
          (int i) =>
              client.getById<String>('walls', 'w1', (d, _) => d['title'] as String, sourceTag: 'bench.concurrent.$i'),
        ),
      );
      for (int i = 0; i < iterations; i++) {
        await client.getById<String>(
          'walls',
          'w1',
          (d, _) => d['title'] as String,
          sourceTag: 'bench.cached.$i',
          dedupeWindowMs: 30000,
        );
      }
      swGetAfter.stop();
      final int cachedDocReads = docReads;

      // Measure pure hit latency on cached getById (40 hits).
      final swGetHits = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        await client.getById<String>(
          'walls',
          'w1',
          (d, _) => d['title'] as String,
          sourceTag: 'bench.hit.$i',
          dedupeWindowMs: 30000,
        );
      }
      swGetHits.stop();

      // Cross-sourceTag query benchmark:
      // Baseline: networkOnly (simulating cache miss per distinct sourceTag).
      queryReads = 0;
      final swQueryBefore = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        await client.query<String>(
          FirestoreQuerySpec(collection: 'walls', sourceTag: 'screen.$i'),
          (d, _) => d['title'] as String,
        );
      }
      swQueryBefore.stop();
      final int uncachedQueryReads = queryReads;

      // Optimized: memoryFirst across 40 distinct sourceTags sharing cacheKey.
      client.clearQueryCache();
      queryReads = 0;
      final swQueryAfter = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        await client.query<String>(
          FirestoreQuerySpec(
            collection: 'walls',
            sourceTag: 'screen.$i',
            cachePolicy: FirestoreCachePolicy.memoryFirst,
          ),
          (d, _) => d['title'] as String,
        );
      }
      swQueryAfter.stop();
      final int cachedQueryReads = queryReads;

      final swQueryHits = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        await client.query<String>(
          FirestoreQuerySpec(
            collection: 'walls',
            sourceTag: 'screen.hit.$i',
            cachePolicy: FirestoreCachePolicy.memoryFirst,
          ),
          (d, _) => d['title'] as String,
        );
      }
      swQueryHits.stop();

      final double getHitSpeedup = swGetBefore.elapsedMicroseconds / swGetHits.elapsedMicroseconds.clamp(1, 1 << 30);
      final double queryHitSpeedup =
          swQueryBefore.elapsedMicroseconds / swQueryHits.elapsedMicroseconds.clamp(1, 1 << 30);

      print(
        '[BENCH getById] before=${swGetBefore.elapsedMicroseconds}us ($uncachedDocReads reads) | '
        'after_with_20_concurrent=${swGetAfter.elapsedMicroseconds}us ($cachedDocReads reads) | '
        'hits_only=${swGetHits.elapsedMicroseconds}us | hit_speedup=${getHitSpeedup.toStringAsFixed(1)}x',
      );
      print(
        '[BENCH cross-sourceTag query] before=${swQueryBefore.elapsedMicroseconds}us ($uncachedQueryReads reads) | '
        'after=${swQueryAfter.elapsedMicroseconds}us ($cachedQueryReads reads) | '
        'hits_only=${swQueryHits.elapsedMicroseconds}us | hit_speedup=${queryHitSpeedup.toStringAsFixed(1)}x',
      );

      expect(uncachedDocReads, iterations);
      expect(cachedDocReads, 1);
      expect(uncachedQueryReads, iterations);
      expect(cachedQueryReads, 1);
      expect(getHitSpeedup, greaterThan(5));
      expect(queryHitSpeedup, greaterThan(5));
    });

    test('benchmark 2: ConnectivityService single-flight coalescing & TTL cache', () async {
      final checker = _MockInternetConnectionChecker();
      const probeLatency = Duration(milliseconds: 5);
      var probeCalls = 0;
      when(() => checker.hasConnection).thenAnswer((_) async {
        probeCalls++;
        await Future<void>.delayed(probeLatency);
        return true;
      });

      const int totalCalls = 60;
      // Baseline: direct uncached checker calls (40 sequential + 20 concurrent).
      probeCalls = 0;
      final swBefore = Stopwatch()..start();
      await Future.wait(List<Future<bool>>.generate(20, (_) => checker.hasConnection));
      for (int i = 0; i < 40; i++) {
        await checker.hasConnection;
      }
      swBefore.stop();
      final int beforeProbes = probeCalls;

      // Optimized: InternetConnectivityService with single-flight + 5s TTL cache.
      final service = InternetConnectivityService(checker);
      probeCalls = 0;
      final swAfter = Stopwatch()..start();
      await Future.wait(List<Future<bool>>.generate(20, (_) => service.hasConnection()));
      for (int i = 0; i < 40; i++) {
        await service.hasConnection();
      }
      swAfter.stop();
      final int afterProbes = probeCalls;

      // Pure cached-hit latency (40 calls).
      final swHits = Stopwatch()..start();
      for (int i = 0; i < 40; i++) {
        await service.hasConnection();
      }
      swHits.stop();

      final double totalSpeedup = swBefore.elapsedMicroseconds / swAfter.elapsedMicroseconds.clamp(1, 1 << 30);
      final double hitSpeedup =
          (swBefore.elapsedMicroseconds * 40 / totalCalls) / swHits.elapsedMicroseconds.clamp(1, 1 << 30);

      print(
        '[BENCH connectivity] before=${swBefore.elapsedMicroseconds}us ($beforeProbes probes) | '
        'after=${swAfter.elapsedMicroseconds}us ($afterProbes probe) | '
        'cached_40_hits=${swHits.elapsedMicroseconds}us | '
        'total_speedup=${totalSpeedup.toStringAsFixed(1)}x | hit_speedup=${hitSpeedup.toStringAsFixed(1)}x',
      );

      expect(beforeProbes, totalCalls);
      expect(afterProbes, 1);
      expect(totalSpeedup, greaterThan(2));
      expect(hitSpeedup, greaterThan(20));
    });

    test('benchmark 3: LegacyThumbnailFileService hoisted RegExp + prefix fast-path', () {
      final service = LegacyThumbnailFileService(owner: 'owner', repo: 'walls');
      const List<String> nonGithubUrls = <String>[
        'https://img.prismwalls.com/previews/wall_123456.webp',
        'https://images.pexels.com/photos/12345/pexels-photo-12345.jpeg',
        'https://th.wallhaven.cc/lg/12/123456.jpg',
        'https://cdn.prismwalls.com/thumbs/abc_def.avif',
      ];
      const int iterations = 25000;

      // Warm up JIT.
      for (int i = 0; i < 1000; i++) {
        final String u = nonGithubUrls[i & 3];
        _legacyInlineProxyUrl(u, 'owner', 'walls');
        service.resolveProxyUrl(u);
      }

      var beforeHits = 0;
      final swBefore = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        if (_legacyInlineProxyUrl(nonGithubUrls[i & 3], 'owner', 'walls') != null) {
          beforeHits++;
        }
      }
      swBefore.stop();

      var afterHits = 0;
      final swAfter = Stopwatch()..start();
      for (int i = 0; i < iterations; i++) {
        if (service.resolveProxyUrl(nonGithubUrls[i & 3]) != null) {
          afterHits++;
        }
      }
      swAfter.stop();

      final double speedup = swBefore.elapsedMicroseconds / swAfter.elapsedMicroseconds.clamp(1, 1 << 30);
      print(
        '[BENCH thumbnail_proxy non-GitHub x$iterations] before=${swBefore.elapsedMicroseconds}us | '
        'after=${swAfter.elapsedMicroseconds}us | speedup=${speedup.toStringAsFixed(1)}x',
      );

      expect(beforeHits, 0);
      expect(afterHits, 0);
      expect(speedup, greaterThan(1.5));
    });

    test('benchmark 4: telemetry sink (legacy fsync vs batched async vs noop) and filtersHash memoization', () async {
      final root = await Directory.systemTemp.createTemp('prism-nap02-bench-');
      addTearDown(() => root.delete(recursive: true));

      final List<FirestoreTelemetryEvent> events = List<FirestoreTelemetryEvent>.generate(
        64,
        (int i) => FirestoreTelemetryEvent(
          timestamp: DateTime.utc(2026, 1, 2),
          sourceTag: 'bench.tag.$i',
          operation: FirestoreOperation.queryGet,
          collection: 'walls',
          filtersHash: 'abc123',
          durationMs: 12,
          resultCount: 20,
          success: true,
        ),
      );

      // Baseline: legacy per-event writeAsString(..., flush: true).
      final File legacyFile = File('${root.path}/legacy.ndjson');
      await legacyFile.create(recursive: true);
      final swLegacy = Stopwatch()..start();
      for (final FirestoreTelemetryEvent event in events) {
        final String line = '${jsonEncode(event.toJson())}\n';
        await legacyFile.writeAsString(line, mode: FileMode.append, flush: true);
      }
      swLegacy.stop();

      // Optimized debug/profile: batched async FirestoreFileTelemetrySink (no per-event fsync).
      final batchedSink = FirestoreFileTelemetrySink(fileName: 'batched.ndjson', directoryProvider: () async => root);
      final swBatched = Stopwatch()..start();
      await Future.wait(events.map(batchedSink.emit));
      await batchedSink.flush();
      swBatched.stop();

      // Optimized release: NoopFirestoreTelemetrySink.
      const noopSink = NoopFirestoreTelemetrySink();
      final swNoop = Stopwatch()..start();
      await Future.wait(events.map(noopSink.emit));
      swNoop.stop();

      final double batchedSpeedup = swLegacy.elapsedMicroseconds / swBatched.elapsedMicroseconds.clamp(1, 1 << 30);
      final double noopSpeedup = swLegacy.elapsedMicroseconds / swNoop.elapsedMicroseconds.clamp(1, 1 << 30);

      // filtersHash & cacheKey memoization benchmark.
      const spec = FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'home.feed',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
          FirestoreFilter(field: 'category', op: FirestoreFilterOp.isEqualTo, value: 'amoled'),
        ],
        orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
        limit: 24,
        cachePolicy: FirestoreCachePolicy.memoryFirst,
      );
      const int hashIterations = 20000;
      // Warm up JIT + Expando.
      for (int i = 0; i < 500; i++) {
        base64Url.encode(utf8.encode(jsonEncode(spec.toJson())));
        spec.filtersHash;
        spec.cacheKey;
      }

      var lenBefore = 0;
      final swHashBefore = Stopwatch()..start();
      for (int i = 0; i < hashIterations; i++) {
        lenBefore += base64Url.encode(utf8.encode(jsonEncode(spec.toJson()))).length;
      }
      swHashBefore.stop();

      var lenAfter = 0;
      final swHashAfter = Stopwatch()..start();
      for (int i = 0; i < hashIterations; i++) {
        lenAfter += spec.filtersHash.length;
      }
      swHashAfter.stop();

      final double hashSpeedup = swHashBefore.elapsedMicroseconds / swHashAfter.elapsedMicroseconds.clamp(1, 1 << 30);

      print(
        '[BENCH telemetry x64] legacy_fsync=${swLegacy.elapsedMicroseconds}us | '
        'batched_async=${swBatched.elapsedMicroseconds}us (${batchedSpeedup.toStringAsFixed(1)}x) | '
        'noop_release=${swNoop.elapsedMicroseconds}us (${noopSpeedup.toStringAsFixed(1)}x)',
      );
      print(
        '[BENCH filtersHash x$hashIterations] before=${swHashBefore.elapsedMicroseconds}us | '
        'after=${swHashAfter.elapsedMicroseconds}us | speedup=${hashSpeedup.toStringAsFixed(1)}x',
      );

      expect(lenAfter, lenBefore);
      expect(batchedSpeedup, greaterThan(1.5));
      expect(noopSpeedup, greaterThan(10));
      expect(hashSpeedup, greaterThan(5));
    });
  });
}
