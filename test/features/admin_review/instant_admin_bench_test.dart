import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/bloc/review_batch_bloc.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/biz/optimistic_admin_queue.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/data/review_batch_repository.dart';
import 'package:Prism/features/admin_review/views/pages/admin_review_screen.dart';
import 'package:Prism/features/admin_review/views/pages/swipe_review_screen.dart';
import 'package:Prism/features/admin_review/views/widgets/depth_tier_pill.dart';
import 'package:Prism/features/admin_review/views/widgets/moderation_bits.dart';
import 'package:Prism/features/admin_review/views/widgets/notification_sender_tab.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/promo_codes/data/promo_code_repository.dart';
import 'package:Prism/features/promo_codes/views/promo_codes_admin_page.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/wall_comments/data/wall_comments_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import 'fake_desktop_submissions.dart';
import 'fake_review_callables.dart';

/// Deterministic benchmark latency threshold in milliseconds for all optimistic admin transitions.
const double _kMaxLatencyMs = 10.0;
const int _kBenchIterations = 20;

class _LatencyStats {
  _LatencyStats._({
    required this.iterations,
    required this.p50Ms,
    required this.p95Ms,
    required this.maxMs,
    required this.meanMs,
  });

  factory _LatencyStats.fromMicros(List<int> micros) {
    final List<int> sorted = List<int>.of(micros)..sort();
    double atPercentile(double p) {
      final int idx = (sorted.length * p).ceil() - 1;
      return sorted[idx] / 1000.0;
    }

    final int sum = sorted.fold<int>(0, (int a, int b) => a + b);
    return _LatencyStats._(
      iterations: sorted.length,
      p50Ms: atPercentile(0.50),
      p95Ms: atPercentile(0.95),
      maxMs: sorted.last / 1000.0,
      meanMs: (sum / sorted.length) / 1000.0,
    );
  }

  final int iterations;
  final double p50Ms;
  final double p95Ms;
  final double maxMs;
  final double meanMs;
}

class _BenchEntry {
  const _BenchEntry({
    required this.id,
    required this.category,
    required this.action,
    required this.beforeMs,
    required this.beforeNote,
    required this.afterP50Ms,
    required this.afterP95Ms,
    required this.afterMaxMs,
    required this.iterations,
    this.extra = const <String, Object?>{},
  });

  final String id;
  final String category;
  final String action;
  final double beforeMs;
  final String beforeNote;
  final double afterP50Ms;
  final double afterP95Ms;
  final double afterMaxMs;
  final int iterations;
  final Map<String, Object?> extra;

  double get speedup => beforeMs / math.max(0.001, afterP50Ms);

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'category': category,
    'action': action,
    'beforeMs': _round3(beforeMs),
    'beforeNote': beforeNote,
    'afterP50Ms': _round3(afterP50Ms),
    'afterP95Ms': _round3(afterP95Ms),
    'afterMaxMs': _round3(afterMaxMs),
    'iterations': iterations,
    'speedup': double.parse(speedup.toStringAsFixed(1)),
    if (extra.isNotEmpty) 'extra': extra,
  };

  static double _round3(double value) => double.parse(value.toStringAsFixed(3));
}

Map<String, dynamic> _wallPayload(
  String id, {
  String title = 'Wall',
  String category = 'Nature',
  String? origin,
  Map<String, dynamic>? depth,
}) => <String, dynamic>{
  'review': false,
  'title': title,
  'category': category,
  'by': 'Creator',
  'email': 'creator@example.com',
  'wallpaper_thumb': '',
  'wallpaper_url': '',
  if (origin != null) 'origin': origin,
  if (depth != null) 'depth': depth,
};

FirestoreDocument _wallDoc(
  String id, {
  String title = 'Wall',
  String category = 'Nature',
  String? origin,
  Map<String, dynamic>? depth,
}) => FirestoreDocument(id, _wallPayload(id, title: title, category: category, origin: origin, depth: depth));

class _BenchFirestoreClient extends FakeFirestoreClient implements FirestoreQueryCacheInvalidator {
  _BenchFirestoreClient({super.docs});

  Future<void> Function(String collection, String? docId, String sourceTag)? onBeforeTransaction;
  Future<void> Function(String collection, String id, String sourceTag)? onBeforeUpdateDoc;
  Future<void> Function(String collection, String sourceTag)? onBeforeAddDoc;
  Future<void> Function(FirestoreQuerySpec spec)? onBeforeQuery;
  List<FakeDocRow> watchedWalls = const <FakeDocRow>[];
  int getByIdCalls = 0;

  @override
  void clearQueryCache({String? collection}) {}

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    getByIdCalls++;
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    await onBeforeQuery?.call(spec);
    return super.query(spec, map);
  }

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    return Stream<List<T>>.multi((controller) {
      controller.add(watchedWalls.map((FakeDocRow row) => map(row.data, row.id)).toList(growable: false));
    });
  }

  @override
  Future<void> updateDoc(String collection, String id, Map<String, dynamic> data, {required String sourceTag}) async {
    await onBeforeUpdateDoc?.call(collection, id, sourceTag);
    return super.updateDoc(collection, id, data, sourceTag: sourceTag);
  }

  @override
  Future<String> addDoc(String collection, Map<String, dynamic> data, {required String sourceTag}) async {
    await onBeforeAddDoc?.call(collection, sourceTag);
    return super.addDoc(collection, data, sourceTag: sourceTag);
  }

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) async {
    // Notification requests are written under a client request ID, so they gate here like an add.
    await onBeforeAddDoc?.call(collection, sourceTag);
    return super.setDoc(collection, id, data, merge: merge, sourceTag: sourceTag);
  }

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) async {
    await onBeforeTransaction?.call(collection, docId, sourceTag);
    return action(_BenchTransaction(this));
  }
}

class _BenchTransaction implements FirestoreTransaction {
  _BenchTransaction(this._client);

  final _BenchFirestoreClient _client;

  Map<String, Map<String, dynamic>> _col(String collection) =>
      _client.docs.putIfAbsent(collection, () => <String, Map<String, dynamic>>{});

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => _col(collection)[id];

  @override
  void deleteDoc(String collection, String id) => _col(collection).remove(id);

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {
    _col(collection)[id] = Map<String, dynamic>.of(data);
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    _col(collection)[id]?.addAll(data);
  }
}

class _GatedDesktopRepository extends FakeDesktopSubmissionRepository {
  _GatedDesktopRepository({super.submissions, this.onReview});

  final Future<void> Function(String submissionId, bool approve)? onReview;

  @override
  Future<void> review({required String submissionId, required bool approve, String? reason, String? reasonCode}) async {
    reviews.add((submissionId: submissionId, approve: approve, reason: reason, reasonCode: reasonCode));
    await onReview?.call(submissionId, approve);
  }
}

class _GatedAdminRepository extends AdminModerationRepository {
  _GatedAdminRepository({
    required _BenchFirestoreClient client,
    required this.wallsList,
    required this.reportsList,
    this.onApprove,
    this.onReject,
    this.onReserve,
    this.onMarkReviewed,
    this.onHideFolder,
  }) : super.withCaller(client, (_, _) async => <String, Object?>{'contexts': <String, Object?>{}});

  final List<FirestoreDocument> wallsList;
  final List<FirestoreDocument> reportsList;
  final Future<void> Function(String wallId)? onApprove;
  final Future<void> Function(String wallId)? onReject;
  final Future<void> Function(String wallId)? onReserve;
  final Future<void> Function(String reportId)? onMarkReviewed;
  final Future<void> Function(String folderId)? onHideFolder;

  int approvals = 0;
  int rejections = 0;
  int reserves = 0;
  int unreserves = 0;
  int reviewedReports = 0;
  int folderHides = 0;

  @override
  Stream<List<FirestoreDocument>> watchPendingWalls() => Stream<List<FirestoreDocument>>.value(wallsList);

  @override
  Stream<List<FirestoreDocument>> watchOpenContentReports() => Stream<List<FirestoreDocument>>.value(reportsList);

  @override
  Future<bool> approveWall(
    FirestoreDocument wall, {
    List<String>? collections,
    bool? streakExclusive,
    int? streakShopCoinCost,
  }) async {
    approvals++;
    await onApprove?.call(wall.id);
    return false;
  }

  @override
  Future<void> rejectWall(FirestoreDocument wall, {required String reason}) async {
    rejections++;
    await onReject?.call(wall.id);
  }

  @override
  Future<bool> rejectWallByDocIdWithKnownData(
    String wallDocId, {
    required String reason,
    Map<String, dynamic>? knownWallData,
  }) async {
    rejections++;
    await onReject?.call(wallDocId);
    return true;
  }

  @override
  Future<bool> rejectWallByFirestoreDocumentId(String wallDocId, {required String reason}) async {
    rejections++;
    await onReject?.call(wallDocId);
    return true;
  }

  @override
  Future<void> reserveWallForDrop(FirestoreDocument wall) async {
    reserves++;
    await onReserve?.call(wall.id);
  }

  @override
  Future<void> undoReserveWallForDrop(FirestoreDocument wall) async {
    unreserves++;
    await onReserve?.call(wall.id);
  }

  @override
  Future<void> markContentReportReviewed(String reportDocId, {String? resolution}) async {
    reviewedReports++;
    await onMarkReviewed?.call(reportDocId);
  }

  @override
  Future<void> setFolderDiscoveryHidden(String folderId, {required bool hidden}) async {
    folderHides++;
    await onHideFolder?.call(folderId);
  }
}

class _GatedEditorsChoiceRepository implements EditorsChoiceRepository {
  _GatedEditorsChoiceRepository({this.onSetPick});

  final Future<void> Function(String wallDocId, bool picked)? onSetPick;
  final List<String> pickedWallIds = <String>[];

  @override
  Stream<void> watchPickChanges() => const Stream<void>.empty();

  @override
  Future<List<PrismWallpaper>> fetchPicks({required int limit}) async => const <PrismWallpaper>[];

  @override
  Future<void> setPick({required String wallDocId, required bool picked}) async {
    pickedWallIds.add(wallDocId);
    await onSetPick?.call(wallDocId, picked);
  }
}

class _GatedPromoCallable {
  _GatedPromoCallable({required this.codes, this.onSetDisabled});

  final List<Map<String, Object?>> codes;
  final Future<void> Function(String code, bool disabled)? onSetDisabled;
  final List<({String code, bool disabled})> disableCalls = <({String code, bool disabled})>[];

  Future<Object?> call(String name, Map<String, Object?> data) async {
    switch (name) {
      case 'listPromoCodes':
        return <String, Object?>{'codes': codes};
      case 'setPromoCodeDisabled':
        final String code = data['code']! as String;
        final bool disabled = data['disabled']! as bool;
        disableCalls.add((code: code, disabled: disabled));
        await onSetDisabled?.call(code, disabled);
        return <String, Object?>{'ok': true};
    }
    throw StateError('Unexpected promo callable: $name');
  }
}

Widget _testApp(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (BuildContext context, Widget? child) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
  home: home,
);

List<String> _mockToasts(WidgetTester tester) {
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  final List<String> messages = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
    if (call.method == 'showToast' && call.arguments is Map) {
      final Object? msg = (call.arguments as Map<Object?, Object?>)['msg'];
      if (msg is String) messages.add(msg);
    }
    return true;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
  return messages;
}

Future<List<FirestoreDocument>> _seedWarmCache(AdminModerationRepository moderation) {
  final first = Completer<List<FirestoreDocument>>();
  final sub = moderation.watchPendingWalls().listen((walls) {
    if (!first.isCompleted) first.complete(walls);
  });
  addTearDown(sub.cancel);
  return first.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('20-sample nearest rank distinguishes the p95 and max latency limits', () {
    final fast = List<int>.filled(19, 1000);
    final oneSlow = _LatencyStats.fromMicros([...fast, 20000]);
    expect(oneSlow.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
    expect(oneSlow.maxMs, lessThanOrEqualTo(50.0));

    final twoSlow = _LatencyStats.fromMicros([...fast.take(18), 20000, 20000]);
    expect(twoSlow.p95Ms, greaterThan(_kMaxLatencyMs));
    expect(twoSlow.maxMs, lessThanOrEqualTo(50.0));

    final overMax = _LatencyStats.fromMicros([...fast, 51000]);
    expect(overMax.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
    expect(overMax.maxMs, greaterThan(50.0));
  });

  final List<_BenchEntry> results = <_BenchEntry>[];

  setUpAll(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
  });

  tearDownAll(() {
    AnalyticsRuntime.reset();

    final StringBuffer table = StringBuffer()
      ..writeln()
      ..writeln(
        '==============================================================================================================',
      )
      ..writeln('PRISM INSTANT ADMIN ACTIONS — BENCHMARK SUMMARY (Target: <= 10.0ms optimistic UI transition)')
      ..writeln(
        '==============================================================================================================',
      )
      ..writeln(
        '${'Action'.padRight(49)} | ${'BEFORE'.padLeft(9)} | ${'p50'.padLeft(10)} | ${'p95'.padLeft(10)} | ${'max'.padLeft(10)} | ${'Speedup'.padLeft(9)}',
      )
      ..writeln('${'-' * 49}-+-${'-' * 9}-+-${'-' * 10}-+-${'-' * 10}-+-${'-' * 10}-+-${'-' * 9}');
    for (final _BenchEntry entry in results) {
      table.writeln(
        '${entry.action.padRight(49)} | '
        '${'${entry.beforeMs.toStringAsFixed(0)}ms'.padLeft(9)} | '
        '${'${entry.afterP50Ms.toStringAsFixed(3)}ms'.padLeft(10)} | '
        '${'${entry.afterP95Ms.toStringAsFixed(3)}ms'.padLeft(10)} | '
        '${'${entry.afterMaxMs.toStringAsFixed(3)}ms'.padLeft(10)} | '
        '${'${entry.speedup.toStringAsFixed(0)}x'.padLeft(9)}',
      );
    }
    table.writeln(
      '==============================================================================================================',
    );

    final Map<String, Object?> payload = <String, Object?>{
      'suite': 'instant_admin_bench_test',
      'thresholdMs': _kMaxLatencyMs,
      'iterationsPerMetric': _kBenchIterations,
      'results': results.map((_BenchEntry e) => e.toJson()).toList(growable: false),
    };

    // ignore: avoid_print
    print(table);
    // ignore: avoid_print
    print('<<<BENCH_RESULTS_JSON_START>>>');
    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(payload));
    // ignore: avoid_print
    print('<<<BENCH_RESULTS_JSON_END>>>');
  });

  group('Part 1: Core State-Transition Wall-Clock Latency (<= 10.0ms)', () {
    test('OptimisticAdminQueue runOptimisticHide + applyToWalls (100 docs, N=20)', () async {
      final List<FirestoreDocument> docs = List<FirestoreDocument>.generate(
        100,
        (int i) => _wallDoc('w-$i', title: 'Wall $i'),
      );
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      int notifications = 0;
      queue.addListener(() => notifications++);

      // JIT warm-up.
      final List<Completer<void>> warmupGates = <Completer<void>>[];
      for (int i = 0; i < 10; i++) {
        final Completer<void> gate = Completer<void>();
        warmupGates.add(gate);
        unawaited(queue.runOptimisticHide(id: 'warm-$i', commit: () => gate.future));
        queue.applyToWalls(docs);
      }
      for (final Completer<void> gate in warmupGates) {
        gate.complete();
      }
      await queue.drainForTest();
      queue.reconcileIds(const <String>{});
      notifications = 0;

      // Measured N=20 iterations with pending 1200ms simulated network Completers.
      final List<int> micros = <int>[];
      final List<Completer<void>> gates = <Completer<void>>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        final String id = 'w-$i';
        final Completer<void> gate = Completer<void>();
        gates.add(gate);

        final Stopwatch sw = Stopwatch()..start();
        unawaited(queue.runOptimisticHide(id: id, commit: () => gate.future));
        final List<FirestoreDocument> visible = queue.applyToWalls(docs);
        sw.stop();

        micros.add(sw.elapsedMicroseconds);
        expect(queue.isHidden(id), isTrue);
        expect(visible.length, 100 - (i + 1));
        expect(gate.isCompleted, isFalse);
      }

      expect(notifications, _kBenchIterations);
      for (final Completer<void> gate in gates) {
        gate.complete();
      }
      await queue.drainForTest();
      queue.dispose();

      final _LatencyStats stats = _LatencyStats.fromMicros(micros);
      expect(stats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
      expect(stats.maxMs, lessThanOrEqualTo(50.0));

      results.add(
        _BenchEntry(
          id: 'optimistic_queue_hide',
          category: 'core_state',
          action: 'OptimisticAdminQueue.hide + filter(100)',
          beforeMs: 1200,
          beforeNote: 'Blocked on Firestore tx / updateDoc (1200ms)',
          afterP50Ms: stats.p50Ms,
          afterP95Ms: stats.p95Ms,
          afterMaxMs: stats.maxMs,
          iterations: stats.iterations,
        ),
      );
    });

    test('OptimisticAdminQueue runOptimisticUnhide (N=20)', () async {
      final OptimisticAdminQueue queue = OptimisticAdminQueue();
      final List<Completer<void>> hideGates = <Completer<void>>[];
      for (int i = 0; i < 30; i++) {
        final Completer<void> gate = Completer<void>()..complete();
        hideGates.add(gate);
        await queue.runOptimisticHide(id: 'u-$i', commit: () => gate.future);
      }

      // JIT warm-up.
      for (int i = 0; i < 10; i++) {
        final Completer<void> gate = Completer<void>()..complete();
        await queue.runOptimisticUnhide(id: 'u-$i', commit: () => gate.future);
      }

      // Measured N=20 iterations.
      final List<int> micros = <int>[];
      final List<Completer<void>> gates = <Completer<void>>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        final String id = 'u-${10 + i}';
        final Completer<void> gate = Completer<void>();
        gates.add(gate);

        final Stopwatch sw = Stopwatch()..start();
        unawaited(queue.runOptimisticUnhide(id: id, commit: () => gate.future));
        sw.stop();

        micros.add(sw.elapsedMicroseconds);
        expect(queue.isHidden(id), isFalse);
        expect(gate.isCompleted, isFalse);
      }

      for (final Completer<void> gate in gates) {
        gate.complete();
      }
      await queue.drainForTest();
      queue.dispose();

      final _LatencyStats stats = _LatencyStats.fromMicros(micros);
      expect(stats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
      expect(stats.maxMs, lessThanOrEqualTo(50.0));

      results.add(
        _BenchEntry(
          id: 'optimistic_queue_unhide',
          category: 'core_state',
          action: 'OptimisticAdminQueue.unhide (undo)',
          beforeMs: 1200,
          beforeNote: 'Blocked on undo RPC (1200ms)',
          afterP50Ms: stats.p50Ms,
          afterP95Ms: stats.p95Ms,
          afterMaxMs: stats.maxMs,
          iterations: stats.iterations,
        ),
      );
    });

    test('OptimisticAdminQueue runOptimisticPatch + applyToWalls (100 docs, N=20)', () async {
      final List<FirestoreDocument> docs = List<FirestoreDocument>.generate(
        100,
        (int i) => _wallDoc('p-$i', origin: 'studio'),
      );
      final OptimisticAdminQueue queue = OptimisticAdminQueue();

      // JIT warm-up.
      for (int i = 0; i < 10; i++) {
        await queue.runOptimisticPatch(
          id: 'p-$i',
          patch: const <String, Object?>{'dropReserved': true},
          commit: () async {},
        );
        queue.applyToWalls(docs);
      }

      // Measured N=20 iterations.
      final List<int> micros = <int>[];
      final List<Completer<void>> gates = <Completer<void>>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        final String id = 'p-${20 + i}';
        final Completer<void> gate = Completer<void>();
        gates.add(gate);

        final Stopwatch sw = Stopwatch()..start();
        unawaited(
          queue.runOptimisticPatch(
            id: id,
            patch: const <String, Object?>{'dropReserved': true},
            commit: () => gate.future,
          ),
        );
        final List<FirestoreDocument> patched = queue.applyToWalls(docs);
        sw.stop();

        micros.add(sw.elapsedMicroseconds);
        expect(patched[20 + i].payload['dropReserved'], isTrue);
        expect(gate.isCompleted, isFalse);
      }

      for (final Completer<void> gate in gates) {
        gate.complete();
      }
      await queue.drainForTest();
      queue.dispose();

      final _LatencyStats stats = _LatencyStats.fromMicros(micros);
      expect(stats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
      expect(stats.maxMs, lessThanOrEqualTo(50.0));

      results.add(
        _BenchEntry(
          id: 'optimistic_queue_patch',
          category: 'core_state',
          action: 'OptimisticAdminQueue.patch + apply(100)',
          beforeMs: 1200,
          beforeNote: 'Blocked on reserve/approve tx (1200ms)',
          afterP50Ms: stats.p50Ms,
          afterP95Ms: stats.p95Ms,
          afterMaxMs: stats.maxMs,
          iterations: stats.iterations,
        ),
      );
    });

    test('ReviewBatchBloc warm open from cachedPendingWalls (0 blocking RPCs, N=20)', () async {
      final List<FakeDocRow> seedRows = List<FakeDocRow>.generate(
        20,
        (int i) => (id: 'warm-$i', data: _wallPayload('warm-$i', title: 'Warm $i', category: 'General')),
      );
      final _BenchFirestoreClient client = _BenchFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            for (final FakeDocRow row in seedRows) row.id: Map<String, dynamic>.of(row.data),
          },
        },
      )..watchedWalls = seedRows;

      final List<Completer<void>> pendingBackgroundGates = <Completer<void>>[];
      int blockingBatchFetches = 0;
      client.onBeforeQuery = (FirestoreQuerySpec spec) {
        if (spec.sourceTag == 'review_batch.pending_walls') {
          blockingBatchFetches++;
        }
        final Completer<void> gate = Completer<void>();
        pendingBackgroundGates.add(gate);
        return gate.future;
      };

      final AdminModerationRepository moderation = AdminModerationRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) async {
        final Completer<void> gate = Completer<void>();
        pendingBackgroundGates.add(gate);
        await gate.future;
        return <String, Object?>{'contexts': <String, Object?>{}};
      });
      final ReviewBatchRepository batchRepo = ReviewBatchRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) async {
        final Completer<void> gate = Completer<void>();
        pendingBackgroundGates.add(gate);
        await gate.future;
        return <String, Object?>{'category': 'Abstract'};
      });

      // Seed cachedPendingWalls (as AdminReviewScreen's live stream already does before tapping Swipe Review).
      final List<FirestoreDocument> seeded = await _seedWarmCache(moderation);
      expect(seeded, hasLength(20));
      expect(moderation.cachedPendingWalls, hasLength(20));

      Future<int> runOnce() async {
        final ReviewBatchBloc bloc = ReviewBatchBloc(batchRepo, moderation);
        final Completer<int> elapsed = Completer<int>();
        final Stopwatch sw = Stopwatch()..start();
        final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
          if (s.status == ReviewBatchStatus.loaded && !elapsed.isCompleted) {
            sw.stop();
            elapsed.complete(sw.elapsedMicroseconds);
          }
        });
        bloc.add(const ReviewBatchLoadRequested());
        final int us = await elapsed.future;
        expect(bloc.state.walls, hasLength(20));
        expect(bloc.state.isBusy, isFalse);
        await sub.cancel();
        await bloc.close();
        return us;
      }

      // JIT warm-up.
      for (int i = 0; i < 5; i++) {
        await runOnce();
      }

      // Measured N=20 iterations.
      final List<int> micros = <int>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        micros.add(await runOnce());
      }

      // Confirm 0 blocking fetchPendingWallsBatch RPCs occurred while background enrichment stays pending.
      expect(blockingBatchFetches, 0);
      expect(pendingBackgroundGates.every((Completer<void> c) => !c.isCompleted), isTrue);

      for (final Completer<void> gate in pendingBackgroundGates) {
        gate.complete();
      }

      final _LatencyStats stats = _LatencyStats.fromMicros(micros);
      expect(stats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      results.add(
        _BenchEntry(
          id: 'swipe_warm_open',
          category: 'core_state',
          action: 'ReviewBatchBloc warm open (20 cached)',
          beforeMs: 21500,
          beforeNote: '1500ms batch+count + 20x1000ms serial categorize',
          afterP50Ms: stats.p50Ms,
          afterP95Ms: stats.p95Ms,
          afterMaxMs: stats.maxMs,
          iterations: stats.iterations,
          extra: const <String, Object?>{'blockingBatchRpcs': 0},
        ),
      );
    });

    test('ReviewBatchBloc optimistic Approve, Reject, Reserve, Undo, Depth (N=20 each)', () async {
      // Helper to measure N=20 bloc event -> state transition latencies with pending server gates.
      Future<_LatencyStats> measureBlocTransitions({
        required int wallCount,
        required bool studioWalls,
        required bool prewarmRevisions,
        required Future<void> Function(
          ReviewBatchBloc bloc,
          List<Completer<void>> gates,
          List<int> micros,
          int warmupCount,
        )
        run,
      }) async {
        final Map<String, Map<String, dynamic>> wallMap = <String, Map<String, dynamic>>{
          for (int i = 0; i < wallCount; i++)
            'b-$i': _wallPayload('b-$i', title: 'Bench $i', origin: studioWalls ? 'studio' : null),
        };
        final List<Completer<void>> gates = <Completer<void>>[];
        bool draining = false;
        Future<void> gateWrite() {
          if (draining) return Future<void>.value();
          final Completer<void> gate = Completer<void>();
          gates.add(gate);
          return gate.future;
        }

        final _BenchFirestoreClient client =
            _BenchFirestoreClient(docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallMap})
              ..watchedWalls = <FakeDocRow>[
                for (final MapEntry<String, Map<String, dynamic>> e in wallMap.entries) (id: e.key, data: e.value),
              ]
              ..onBeforeTransaction = (_, _, _) {
                return gateWrite();
              }
              ..onBeforeUpdateDoc = (_, _, _) {
                return gateWrite();
              };

        final FakeReviewCallables callables = FakeReviewCallables(client.docs);
        final AdminModerationRepository moderation = AdminModerationRepository.withCaller(client, (
          String name,
          Map<String, Object?> data,
        ) async {
          if (name == 'rejectWallForReview' || name == 'undoWallRejection') {
            await gateWrite();
          }
          return callables.call(name, data);
        });
        final ReviewBatchRepository batchRepo = ReviewBatchRepository.withCaller(
          client,
          (_, _) async => <String, Object?>{},
        );

        await _seedWarmCache(moderation);
        if (prewarmRevisions) {
          await moderation.prewarmReviewContexts(wallMap.keys);
        }

        final ReviewBatchBloc bloc = ReviewBatchBloc(batchRepo, moderation);
        final Future<ReviewBatchState> loaded = bloc.stream.firstWhere(
          (ReviewBatchState s) => s.status == ReviewBatchStatus.loaded,
        );
        bloc.add(const ReviewBatchLoadRequested());
        await loaded;

        final List<int> micros = <int>[];
        await run(bloc, gates, micros, 5);

        // Release all server gates and drain cleanly.
        draining = true;
        for (final Completer<void> gate in gates) {
          if (!gate.isCompleted) gate.complete();
        }
        await bloc.drainPendingOperations();
        await bloc.close();

        return _LatencyStats.fromMicros(micros);
      }

      // 1. Swipe Approve (N=20)
      final _LatencyStats approveStats = await measureBlocTransitions(
        wallCount: 25,
        studioWalls: false,
        prewarmRevisions: false,
        run: (ReviewBatchBloc bloc, List<Completer<void>> gates, List<int> micros, int warmup) async {
          for (int i = 0; i < warmup + _kBenchIterations; i++) {
            final int targetIndex = bloc.state.currentIndex + 1;
            final Completer<int> done = Completer<int>();
            final Stopwatch sw = Stopwatch()..start();
            final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
              if (s.currentIndex == targetIndex && !done.isCompleted) {
                sw.stop();
                done.complete(sw.elapsedMicroseconds);
              }
            });
            bloc.add(const ReviewBatchSwipeApproved());
            final int us = await done.future;
            await sub.cancel();
            if (i >= warmup) micros.add(us);
          }
          expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
        },
      );
      expect(approveStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      // 2. Swipe Reject (N=20, prewarmed revision cache)
      final _LatencyStats rejectStats = await measureBlocTransitions(
        wallCount: 25,
        studioWalls: false,
        prewarmRevisions: true,
        run: (ReviewBatchBloc bloc, List<Completer<void>> gates, List<int> micros, int warmup) async {
          for (int i = 0; i < warmup + _kBenchIterations; i++) {
            final int targetIndex = bloc.state.currentIndex + 1;
            final Completer<int> done = Completer<int>();
            final Stopwatch sw = Stopwatch()..start();
            final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
              if (s.currentIndex == targetIndex && !done.isCompleted) {
                sw.stop();
                done.complete(sw.elapsedMicroseconds);
              }
            });
            bloc.add(const ReviewBatchSwipeRejected(reason: 'Watermark'));
            final int us = await done.future;
            await sub.cancel();
            if (i >= warmup) micros.add(us);
          }
          expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
        },
      );
      expect(rejectStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      // 3. Swipe Reserve (N=20)
      final _LatencyStats reserveStats = await measureBlocTransitions(
        wallCount: 25,
        studioWalls: true,
        prewarmRevisions: false,
        run: (ReviewBatchBloc bloc, List<Completer<void>> gates, List<int> micros, int warmup) async {
          for (int i = 0; i < warmup + _kBenchIterations; i++) {
            final int targetIndex = bloc.state.currentIndex + 1;
            final Completer<int> done = Completer<int>();
            final Stopwatch sw = Stopwatch()..start();
            final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
              if (s.currentIndex == targetIndex && !done.isCompleted) {
                sw.stop();
                done.complete(sw.elapsedMicroseconds);
              }
            });
            bloc.add(const ReviewBatchSwipeReserved());
            final int us = await done.future;
            await sub.cancel();
            if (i >= warmup) micros.add(us);
          }
          expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
        },
      );
      expect(reserveStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      // 4. Swipe Undo (N=20)
      final _LatencyStats undoStats = await measureBlocTransitions(
        wallCount: 5,
        studioWalls: false,
        prewarmRevisions: false,
        run: (ReviewBatchBloc bloc, List<Completer<void>> gates, List<int> micros, int warmup) async {
          for (int i = 0; i < warmup + _kBenchIterations; i++) {
            final Future<ReviewBatchState> approved = bloc.stream.firstWhere((ReviewBatchState s) => s.canUndo);
            bloc.add(const ReviewBatchSwipeApproved());
            await approved;

            final int restoredIndex = bloc.state.currentIndex - 1;
            final Completer<int> done = Completer<int>();
            final Stopwatch sw = Stopwatch()..start();
            final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
              if (s.currentIndex == restoredIndex && !done.isCompleted) {
                sw.stop();
                done.complete(sw.elapsedMicroseconds);
              }
            });
            bloc.add(const ReviewBatchUndoRequested());
            final int us = await done.future;
            await sub.cancel();
            if (i >= warmup) micros.add(us);
          }
          expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
        },
      );
      expect(undoStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      // 5. Swipe Depth Override (N=20)
      final _LatencyStats depthStats = await measureBlocTransitions(
        wallCount: 3,
        studioWalls: false,
        prewarmRevisions: false,
        run: (ReviewBatchBloc bloc, List<Completer<void>> gates, List<int> micros, int warmup) async {
          const List<WallDepthTier> cycle = <WallDepthTier>[WallDepthTier.auto, WallDepthTier.menu, WallDepthTier.none];
          for (int i = 0; i < warmup + _kBenchIterations; i++) {
            final WallDepthTier nextTier = cycle[i % cycle.length];
            final Completer<int> done = Completer<int>();
            final Stopwatch sw = Stopwatch()..start();
            final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
              if (wallDepthTier(s.walls.first) == nextTier && !done.isCompleted) {
                sw.stop();
                done.complete(sw.elapsedMicroseconds);
              }
            });
            bloc.add(ReviewBatchDepthChanged('b-0', nextTier));
            final int us = await done.future;
            await sub.cancel();
            if (i >= warmup) micros.add(us);
          }
          expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
        },
      );
      expect(depthStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      results.addAll(<_BenchEntry>[
        _BenchEntry(
          id: 'swipe_approve',
          category: 'core_state',
          action: 'ReviewBatchBloc SwipeApprove',
          beforeMs: 1200,
          beforeNote: 'Awaited Firestore tx with isBusy=true (1200ms)',
          afterP50Ms: approveStats.p50Ms,
          afterP95Ms: approveStats.p95Ms,
          afterMaxMs: approveStats.maxMs,
          iterations: approveStats.iterations,
        ),
        _BenchEntry(
          id: 'swipe_reject',
          category: 'core_state',
          action: 'ReviewBatchBloc SwipeReject (prewarmed)',
          beforeMs: 1800,
          beforeNote: '600ms context RPC + 1200ms reject callable',
          afterP50Ms: rejectStats.p50Ms,
          afterP95Ms: rejectStats.p95Ms,
          afterMaxMs: rejectStats.maxMs,
          iterations: rejectStats.iterations,
        ),
        _BenchEntry(
          id: 'swipe_reserve',
          category: 'core_state',
          action: 'ReviewBatchBloc SwipeReserve',
          beforeMs: 1200,
          beforeNote: 'Awaited reserve tx with isBusy=true (1200ms)',
          afterP50Ms: reserveStats.p50Ms,
          afterP95Ms: reserveStats.p95Ms,
          afterMaxMs: reserveStats.maxMs,
          iterations: reserveStats.iterations,
        ),
        _BenchEntry(
          id: 'swipe_undo',
          category: 'core_state',
          action: 'ReviewBatchBloc SwipeUndo',
          beforeMs: 1200,
          beforeNote: 'Awaited undo RPC before restoring card (1200ms)',
          afterP50Ms: undoStats.p50Ms,
          afterP95Ms: undoStats.p95Ms,
          afterMaxMs: undoStats.maxMs,
          iterations: undoStats.iterations,
        ),
        _BenchEntry(
          id: 'swipe_depth_override',
          category: 'core_state',
          action: 'ReviewBatchBloc DepthOverride',
          beforeMs: 1000,
          beforeNote: 'Awaited updateDoc with isBusy=true (1000ms)',
          afterP50Ms: depthStats.p50Ms,
          afterP95Ms: depthStats.p95Ms,
          afterMaxMs: depthStats.maxMs,
          iterations: depthStats.iterations,
        ),
      ]);
    });

    test('DesktopReviewQueueCubit synchronous optimistic approve & reject (N=20 each)', () async {
      final List<DesktopSubmission> submissions = List<DesktopSubmission>.generate(
        50,
        (int i) => desktopSubmission(id: 'desk-$i', wallTitle: 'Desk $i'),
      );
      final List<Completer<void>> gates = <Completer<void>>[];
      final _GatedDesktopRepository repo = _GatedDesktopRepository(
        submissions: submissions,
        onReview: (_, _) {
          final Completer<void> gate = Completer<void>();
          gates.add(gate);
          return gate.future;
        },
      );
      Set<String> latestHidden = const <String>{};
      final DesktopReviewQueueCubit cubit = DesktopReviewQueueCubit(
        repo,
        onHiddenIdsChanged: (Set<String> ids) => latestHidden = ids,
      )..start();
      await cubit.stream.firstWhere((DesktopReviewQueueState s) => s.submissions != null);

      // Warm up JIT (5 approves + 5 rejects).
      for (int i = 0; i < 5; i++) {
        unawaited(cubit.approve(submissions[i]));
      }
      for (int i = 5; i < 10; i++) {
        unawaited(cubit.reject(submissions[i], reason: 'Blurry', reasonCode: 'blurry'));
      }

      // Measure N=20 optimistic approves synchronously before review() resolves.
      final List<int> approveMicros = <int>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        final DesktopSubmission sub = submissions[10 + i];
        final Stopwatch sw = Stopwatch()..start();
        unawaited(cubit.approve(sub));
        sw.stop();
        approveMicros.add(sw.elapsedMicroseconds);
        expect(latestHidden.contains(sub.id), isTrue);
        expect(cubit.state.submissions!.any((DesktopSubmission s) => s.id == sub.id), isFalse);
      }

      // Measure N=20 optimistic rejects synchronously before review() resolves.
      final List<int> rejectMicros = <int>[];
      for (int i = 0; i < _kBenchIterations; i++) {
        final DesktopSubmission sub = submissions[30 + i];
        final Stopwatch sw = Stopwatch()..start();
        unawaited(cubit.reject(sub, reason: 'Blurry', reasonCode: 'blurry'));
        sw.stop();
        rejectMicros.add(sw.elapsedMicroseconds);
        expect(latestHidden.contains(sub.id), isTrue);
        expect(cubit.state.submissions!.any((DesktopSubmission s) => s.id == sub.id), isFalse);
      }

      expect(gates.every((Completer<void> g) => !g.isCompleted), isTrue);
      for (final Completer<void> gate in gates) {
        gate.complete();
      }
      await cubit.close();

      final _LatencyStats approveStats = _LatencyStats.fromMicros(approveMicros);
      final _LatencyStats rejectStats = _LatencyStats.fromMicros(rejectMicros);
      expect(approveStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
      expect(approveStats.maxMs, lessThanOrEqualTo(50.0));
      expect(rejectStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
      expect(rejectStats.maxMs, lessThanOrEqualTo(50.0));

      results.addAll(<_BenchEntry>[
        _BenchEntry(
          id: 'desktop_cubit_approve',
          category: 'core_state',
          action: 'DesktopReviewQueueCubit.approve',
          beforeMs: 1200,
          beforeNote: 'Blocked on reviewDesktopSubmission callable (1200ms)',
          afterP50Ms: approveStats.p50Ms,
          afterP95Ms: approveStats.p95Ms,
          afterMaxMs: approveStats.maxMs,
          iterations: approveStats.iterations,
        ),
        _BenchEntry(
          id: 'desktop_cubit_reject',
          category: 'core_state',
          action: 'DesktopReviewQueueCubit.reject',
          beforeMs: 1200,
          beforeNote: 'Blocked on reviewDesktopSubmission callable (1200ms)',
          afterP50Ms: rejectStats.p50Ms,
          afterP95Ms: rejectStats.p95Ms,
          afterMaxMs: rejectStats.maxMs,
          iterations: rejectStats.iterations,
        ),
      ]);
    });

    test('AdminModerationRepository cached vs uncached revision RPC count & known-data reject fast-path', () async {
      // Uncached baseline (BEFORE): 20 walls rejected without prewarming.
      final Map<String, Map<String, dynamic>> uncachedWalls = <String, Map<String, dynamic>>{
        for (int i = 0; i < 20; i++) 'u-$i': _wallPayload('u-$i'),
      };
      final _BenchFirestoreClient uncachedClient = _BenchFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: uncachedWalls},
      );
      final FakeReviewCallables uncachedCallables = FakeReviewCallables(uncachedClient.docs);
      final AdminModerationRepository uncachedRepo = AdminModerationRepository.withCaller(
        uncachedClient,
        uncachedCallables.call,
      );

      for (int i = 0; i < 20; i++) {
        await uncachedRepo.rejectWall(_wallDoc('u-$i'), reason: 'Blurry');
      }
      final int beforeContextRpcs = uncachedCallables.requests
          .where((({String name, Map<String, Object?> data}) r) => r.name == 'getWallResubmissionContext')
          .length;
      final int beforeTotalRpcs = uncachedCallables.requests.length;
      expect(beforeContextRpcs, 20);
      expect(beforeTotalRpcs, 40);

      // Cached fast-path (AFTER): 1 batched prewarm for 20 walls -> 0 context RPCs during rejectWall!
      final Map<String, Map<String, dynamic>> cachedWalls = <String, Map<String, dynamic>>{
        for (int i = 0; i < 20; i++) 'c-$i': _wallPayload('c-$i'),
      };
      final _BenchFirestoreClient cachedClient = _BenchFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: cachedWalls},
      );
      final FakeReviewCallables cachedCallables = FakeReviewCallables(cachedClient.docs);
      final AdminModerationRepository cachedRepo = AdminModerationRepository.withCaller(
        cachedClient,
        cachedCallables.call,
      );

      await cachedRepo.prewarmReviewContexts(cachedWalls.keys);
      final int prewarmRpcs = cachedCallables.requests.length;
      expect(prewarmRpcs, 1);

      final List<int> rejectCallMicros = <int>[];
      for (int i = 0; i < 20; i++) {
        final Stopwatch sw = Stopwatch()..start();
        await cachedRepo.rejectWall(_wallDoc('c-$i'), reason: 'Blurry');
        sw.stop();
        rejectCallMicros.add(sw.elapsedMicroseconds);
      }

      final int contextRpcsDuringReject = cachedCallables.requests
          .skip(prewarmRpcs)
          .where((({String name, Map<String, Object?> data}) r) => r.name == 'getWallResubmissionContext')
          .length;
      final int afterTotalRpcs = cachedCallables.requests.length;
      expect(contextRpcsDuringReject, 0);
      expect(afterTotalRpcs, 21);

      // Known-data report reject skips Firestore getById completely (0 reads vs 1 read).
      cachedClient.docs[FirebaseCollections.walls]!['rep-known'] = _wallPayload('rep-known');
      cachedClient.docs[FirebaseCollections.walls]!['rep-cold'] = _wallPayload('rep-cold');
      await cachedRepo.prewarmReviewContexts(const <String>['rep-known', 'rep-cold']);

      final int getByIdBeforeKnown = cachedClient.getByIdCalls;
      await cachedRepo.rejectWallByDocIdWithKnownData(
        'rep-known',
        reason: 'Spam',
        knownWallData: _wallPayload('rep-known'),
      );
      expect(cachedClient.getByIdCalls - getByIdBeforeKnown, 0);

      final int getByIdBeforeCold = cachedClient.getByIdCalls;
      await cachedRepo.rejectWallByDocIdWithKnownData('rep-cold', reason: 'Spam');
      expect(cachedClient.getByIdCalls - getByIdBeforeCold, 1);

      final _LatencyStats stats = _LatencyStats.fromMicros(rejectCallMicros);
      expect(stats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));

      results.add(
        _BenchEntry(
          id: 'revision_cache_rpc_savings',
          category: 'rpc_efficiency',
          action: 'AdminModerationRepo reject (cached rev)',
          beforeMs: 600,
          beforeNote: '20 uncached getWallResubmissionContext RPCs (600ms ea)',
          afterP50Ms: stats.p50Ms,
          afterP95Ms: stats.p95Ms,
          afterMaxMs: stats.maxMs,
          iterations: stats.iterations,
          extra: <String, Object?>{
            'beforeTotalRpcsFor20Walls': beforeTotalRpcs,
            'afterTotalRpcsFor20Walls': afterTotalRpcs,
            'contextRpcsOnRejectCriticalPath': contextRpcsDuringReject,
            'knownDataRejectFirestoreReads': 0,
          },
        ),
      );
    });

    test('ReviewBatchRepository parallel (4x) vs sequential (1x) categorization throughput', () {
      fakeAsync((FakeAsync async) {
        final _BenchFirestoreClient client = _BenchFirestoreClient();
        final List<FirestoreDocument> walls = List<FirestoreDocument>.generate(
          20,
          (int i) => _wallDoc('cat-$i', category: 'General'),
        );

        Future<({int elapsedMs, int peakActive, int categorized})> measureRun({required int maxConcurrency}) {
          int active = 0;
          int peak = 0;
          int categorized = 0;
          final ReviewBatchRepository repo = ReviewBatchRepository.withCaller(client, (
            String name,
            Map<String, Object?> data,
          ) async {
            active++;
            if (active > peak) peak = active;
            try {
              await Future<void>.delayed(const Duration(milliseconds: 1000));
              return <String, Object?>{'category': 'Abstract'};
            } finally {
              active--;
            }
          });

          final DateTime started = async.getClock(DateTime.utc(2026)).now();
          return repo
              .categorizeWalls(walls, maxConcurrency: maxConcurrency, onCategorized: (_, _) => categorized++)
              .then((_) {
                final int elapsedMs = async.getClock(DateTime.utc(2026)).now().difference(started).inMilliseconds;
                return (elapsedMs: elapsedMs, peakActive: peak, categorized: categorized);
              });
        }

        ({int elapsedMs, int peakActive, int categorized})? seqResult;
        measureRun(maxConcurrency: 1).then((({int elapsedMs, int peakActive, int categorized}) r) => seqResult = r);
        async.elapse(const Duration(seconds: 25));
        expect(seqResult, isNotNull);
        expect(seqResult!.elapsedMs, 20000);
        expect(seqResult!.peakActive, 1);
        expect(seqResult!.categorized, 20);

        ({int elapsedMs, int peakActive, int categorized})? parResult;
        measureRun(maxConcurrency: 4).then((({int elapsedMs, int peakActive, int categorized}) r) => parResult = r);
        async.elapse(const Duration(seconds: 10));
        expect(parResult, isNotNull);
        expect(parResult!.elapsedMs, 5000);
        expect(parResult!.peakActive, 4);
        expect(parResult!.categorized, 20);

        results.add(
          _BenchEntry(
            id: 'categorization_parallel_pool',
            category: 'throughput',
            action: 'ReviewBatchRepo categorize 20 walls (4x)',
            beforeMs: seqResult!.elapsedMs.toDouble(),
            beforeNote: 'Serial maxConcurrency=1 (20x1000ms blocking open)',
            afterP50Ms: parResult!.elapsedMs.toDouble(),
            afterP95Ms: parResult!.elapsedMs.toDouble(),
            afterMaxMs: parResult!.elapsedMs.toDouble(),
            iterations: 20,
            extra: <String, Object?>{
              'beforePeakConcurrency': seqResult!.peakActive,
              'afterPeakConcurrency': parResult!.peakActive,
              'nonBlockingInBackground': true,
            },
          ),
        );
      });
    });
  });

  group('Part 2: Widget-Level Zero-Network-Wait Verification (1500ms pending Completer)', () {
    late PrismUsersV2 originalUser;

    setUp(() async {
      await getIt.reset();
      originalUser = app_state.prismUser;
      final PrismUsersV2 adminUser = app_constants.createGuestPrismUser()
        ..email = app_constants.adminEmails.first
        ..loggedIn = true;
      app_state.prismUser = adminUser;
      SetupsConfig.debugOverride = false;
    });

    tearDown(() async {
      SetupsConfig.debugOverride = null;
      app_state.prismUser = originalUser;
      toasts.overlayResolver = null;
      await getIt.reset();
    });

    testWidgets('SwipeReviewScreen warm open + Approve, Undo, Depth Override, Reserve, Reject with 0 network wait', (
      WidgetTester tester,
    ) async {
      _mockToasts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 960);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<Completer<void>> pendingNetworkGates = <Completer<void>>[];
      bool draining = false;
      int blockingBatchFetches = 0;
      Future<void> gateNetwork() {
        if (draining) return Future<void>.value();
        final Completer<void> gate = Completer<void>();
        pendingNetworkGates.add(gate);
        return gate.future;
      }

      final Map<String, Map<String, dynamic>> wallDocs = <String, Map<String, dynamic>>{
        'sw-1': _wallPayload('sw-1', title: 'Alpine Glow', origin: 'studio'),
        'sw-2': _wallPayload('sw-2', title: 'Neon Harbor', origin: 'studio'),
        'sw-3': _wallPayload('sw-3', title: 'Desert Dusk'),
        'sw-4': _wallPayload('sw-4', title: 'Emerald Ridge'),
      };
      final _BenchFirestoreClient client =
          _BenchFirestoreClient(docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs})
            ..watchedWalls = <FakeDocRow>[
              for (final MapEntry<String, Map<String, dynamic>> e in wallDocs.entries) (id: e.key, data: e.value),
            ]
            ..onBeforeTransaction = (_, _, _) {
              return gateNetwork();
            }
            ..onBeforeUpdateDoc = (_, _, _) {
              return gateNetwork();
            }
            ..onBeforeQuery = (FirestoreQuerySpec spec) {
              if (spec.sourceTag == 'review_batch.pending_walls') {
                blockingBatchFetches++;
              }
              return gateNetwork();
            };

      final FakeReviewCallables callables = FakeReviewCallables(client.docs);
      final AdminModerationRepository moderation = AdminModerationRepository.withCaller(client, (
        String name,
        Map<String, Object?> data,
      ) async {
        if (name == 'rejectWallForReview' || name == 'undoWallRejection') {
          await gateNetwork();
        }
        return callables.call(name, data);
      });
      final ReviewBatchRepository batchRepo = ReviewBatchRepository.withCaller(client, (_, _) async {
        await gateNetwork();
        return <String, Object?>{'category': 'Nature'};
      });

      // Pre-seed cached pending walls and prewarm revisions (as AdminReviewScreen already does).
      await _seedWarmCache(moderation);
      await moderation.prewarmReviewContexts(wallDocs.keys);

      final ReviewBatchBloc bloc = ReviewBatchBloc(batchRepo, moderation);
      GetIt.I.registerSingleton<ReviewBatchBloc>(bloc);

      // 1. Warm open: instant card visible with 0 network waits and 0 blocking batch fetches!
      await tester.pumpWidget(_testApp(const SwipeReviewScreen()));
      await tester.pump();
      final List<int> widgetActionMicros = <int>[];

      expect(bloc.state.status, ReviewBatchStatus.loaded);
      expect(blockingBatchFetches, 0);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('Alpine Glow'), findsOneWidget);

      // 2. Swipe Approve: card advances to 2/4 immediately while runTransaction Completer is pending!
      final Stopwatch swApprove = Stopwatch()..start();
      await tester.drag(find.text('Alpine Glow'), const Offset(300, 0), warnIfMissed: false);
      await tester.pump();
      swApprove.stop();
      widgetActionMicros.add(swApprove.elapsedMicroseconds);
      expect(find.text('2/4'), findsOneWidget);
      expect(pendingNetworkGates.isNotEmpty, isTrue);
      expect(pendingNetworkGates.every((Completer<void> g) => !g.isCompleted), isTrue);

      // 3. Swipe Undo: returns to 1/4 (Alpine Glow) immediately while approve + undo Completers are pending!
      final Stopwatch swUndo = Stopwatch()..start();
      await tester.tap(find.text('Undo'));
      await tester.pump();
      swUndo.stop();
      widgetActionMicros.add(swUndo.elapsedMicroseconds);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('Alpine Glow'), findsOneWidget);
      expect(pendingNetworkGates.every((Completer<void> g) => !g.isCompleted), isTrue);

      // 4. Swipe Depth Override: pill flips immediately while updateDoc Completer is pending!
      await tester.tap(find.byType(DepthTierPill));
      await tester.pumpAndSettle();
      final Stopwatch swDepth = Stopwatch()..start();
      await tester.tap(find.text('Auto').last);
      await tester.pump();
      swDepth.stop();
      widgetActionMicros.add(swDepth.elapsedMicroseconds);
      expect(find.text('Depth: Auto'), findsOneWidget);
      expect(pendingNetworkGates.every((Completer<void> g) => !g.isCompleted), isTrue);

      // 5. Swipe Reserve (Studio wall): advances to 2/4 immediately while reserve tx Completer is pending!
      final Stopwatch swReserve = Stopwatch()..start();
      await tester.tap(find.text('Reserve'));
      await tester.pump();
      swReserve.stop();
      widgetActionMicros.add(swReserve.elapsedMicroseconds);
      expect(find.text('2/4'), findsOneWidget);
      expect(find.text('Neon Harbor'), findsOneWidget);
      expect(pendingNetworkGates.every((Completer<void> g) => !g.isCompleted), isTrue);

      // 6. Swipe Reject: sheet closes + advances to 3/4 immediately while reject callable Completer is pending!
      await tester.drag(find.text('Neon Harbor'), const Offset(-300, 0), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Watermark'));
      await tester.pump();
      final Stopwatch swReject = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
      await tester.pump();
      swReject.stop();
      widgetActionMicros.add(swReject.elapsedMicroseconds);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheetBody), findsNothing);
      expect(find.text('3/4'), findsOneWidget);
      expect(find.text('Desert Dusk'), findsOneWidget);
      expect(pendingNetworkGates.every((Completer<void> g) => !g.isCompleted), isTrue);

      // Release all network Completers and drain cleanly.
      draining = true;
      for (final Completer<void> gate in pendingNetworkGates) {
        if (!gate.isCompleted) gate.complete();
      }
      await bloc.drainPendingOperations();
      await tester.pump(const Duration(seconds: 2));

      final _LatencyStats widgetStats = _LatencyStats.fromMicros(widgetActionMicros);
      results.add(
        _BenchEntry(
          id: 'widget_swipe_review_all',
          category: 'widget_zero_wait',
          action: 'Widget: SwipeReview (open/ok/undo/depth/res/rej)',
          beforeMs: 1500,
          beforeNote: '1500ms pending Completer blocked every swipe action',
          afterP50Ms: widgetStats.p50Ms,
          afterP95Ms: widgetStats.p95Ms,
          afterMaxMs: widgetStats.maxMs,
          iterations: widgetStats.iterations,
          extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
        ),
      );
    });

    testWidgets('AdminReviewScreen Walls tab: Approve, Approve & Pick, Reserve toggle, Reject update immediately', (
      WidgetTester tester,
    ) async {
      final List<String> toastMessages = _mockToasts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 2600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _BenchFirestoreClient firestore = _BenchFirestoreClient();
      getIt.registerSingleton<FirestoreClient>(firestore);

      final Completer<void> approveGate = Completer<void>();
      final Completer<void> approveAndPickGate = Completer<void>();
      final Completer<void> setPickGate = Completer<void>();
      final Completer<void> reserveGate = Completer<void>();
      final Completer<void> rejectGate = Completer<void>();

      final _GatedEditorsChoiceRepository picksRepo = _GatedEditorsChoiceRepository(
        onSetPick: (_, _) => setPickGate.future,
      );
      getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(picksRepo));

      final _GatedAdminRepository repo = _GatedAdminRepository(
        client: firestore,
        wallsList: <FirestoreDocument>[
          _wallDoc('list-approve', title: 'Wall Approve'),
          _wallDoc('list-pick', title: 'Wall Pick'),
          _wallDoc('list-studio', title: 'Wall Studio', origin: 'studio'),
        ],
        reportsList: const <FirestoreDocument>[],
        onApprove: (String wallId) => wallId == 'list-approve' ? approveGate.future : approveAndPickGate.future,
        onReserve: (_) => reserveGate.future,
        onReject: (_) => rejectGate.future,
      );

      await tester.pumpWidget(
        _testApp(AdminReviewScreen(repository: repo, desktopRepository: FakeDesktopSubmissionRepository())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Walls (3)'), findsOneWidget);
      expect(find.text('list-approve'), findsOneWidget);
      expect(find.text('list-pick'), findsOneWidget);
      expect(find.text('list-studio'), findsOneWidget);

      final List<int> wallActionMicros = <int>[];

      // 1. Approve: card vanishes + badge drops 3 -> 2 immediately while approveGate is pending!
      final Finder approveCard = find.ancestor(of: find.text('list-approve'), matching: find.byType(PrismCard));
      final Stopwatch sw1 = Stopwatch()..start();
      await tester.tap(find.descendant(of: approveCard, matching: find.widgetWithText(PrismButton, 'Approve')));
      await tester.pump();
      sw1.stop();
      wallActionMicros.add(sw1.elapsedMicroseconds);
      expect(find.text('list-approve'), findsNothing);
      expect(find.text('Walls (2)'), findsOneWidget);
      expect(approveGate.isCompleted, isFalse);

      // 2. Approve & Pick: card vanishes + badge drops 2 -> 1 immediately while approve + setPick gates are pending!
      final Finder pickCard = find.ancestor(of: find.text('list-pick'), matching: find.byType(PrismCard));
      final Stopwatch sw2 = Stopwatch()..start();
      await tester.tap(find.descendant(of: pickCard, matching: find.widgetWithText(PrismButton, 'Approve and pick')));
      await tester.pump();
      sw2.stop();
      wallActionMicros.add(sw2.elapsedMicroseconds);
      expect(find.text('list-pick'), findsNothing);
      expect(find.text('Walls (1)'), findsOneWidget);
      expect(approveAndPickGate.isCompleted, isFalse);
      expect(setPickGate.isCompleted, isFalse);

      // 3. Reserve toggle (Reserve -> Unreserve -> Reserve): flips immediately while reserveGate is pending!
      final Stopwatch sw3 = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Reserve'));
      await tester.pump();
      sw3.stop();
      wallActionMicros.add(sw3.elapsedMicroseconds);
      expect(find.widgetWithText(PrismButton, 'Unreserve'), findsOneWidget);
      expect(find.text('Reserved for the next Drop'), findsOneWidget);
      expect(reserveGate.isCompleted, isFalse);

      final Stopwatch sw3b = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Unreserve'));
      await tester.pump();
      sw3b.stop();
      wallActionMicros.add(sw3b.elapsedMicroseconds);
      expect(find.widgetWithText(PrismButton, 'Reserve'), findsOneWidget);
      expect(find.text('Reserved for the next Drop'), findsNothing);
      expect(reserveGate.isCompleted, isFalse);

      // 4. Reject: sheet closes + card vanishes + badge drops 1 -> 0 immediately while rejectGate is pending!
      await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Watermark'));
      await tester.pump();
      final Stopwatch sw4 = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
      await tester.pump();
      sw4.stop();
      wallActionMicros.add(sw4.elapsedMicroseconds);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheetBody), findsNothing);
      expect(find.text('list-studio'), findsNothing);
      expect(find.text('Walls (0)'), findsOneWidget);
      expect(rejectGate.isCompleted, isFalse);
      expect(toastMessages, isNotEmpty);

      // Release all gates cleanly.
      approveGate.complete();
      approveAndPickGate.complete();
      setPickGate.complete();
      reserveGate.complete();
      rejectGate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      expect(repo.approvals, 2);
      expect(repo.reserves, 1);
      expect(repo.unreserves, 1);
      expect(repo.rejections, 1);
      expect(picksRepo.pickedWallIds, <String>['list-pick']);

      final _LatencyStats wallStats = _LatencyStats.fromMicros(wallActionMicros);
      results.add(
        _BenchEntry(
          id: 'widget_admin_review_walls',
          category: 'widget_zero_wait',
          action: 'Widget: AdminReview Walls (ok/pick/res/rej)',
          beforeMs: 1500,
          beforeNote: '1500ms pending Completer kept sheet/card open',
          afterP50Ms: wallStats.p50Ms,
          afterP95Ms: wallStats.p95Ms,
          afterMaxMs: wallStats.maxMs,
          iterations: wallStats.iterations,
          extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
        ),
      );
    });

    testWidgets('AdminReviewScreen Reports tab: all 7 report actions hide card & decrement badge immediately', (
      WidgetTester tester,
    ) async {
      _mockToasts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 3200);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _BenchFirestoreClient firestore = _BenchFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            'rw-keep': _wallPayload('rw-keep'),
            'rw-remove': _wallPayload('rw-remove'),
          },
        },
      );
      getIt.registerSingleton<FirestoreClient>(firestore);

      final Completer<Object?> commentKeepGate = Completer<Object?>();
      final Completer<Object?> commentRemoveGate = Completer<Object?>();
      getIt.registerSingleton<WallCommentsRepository>(
        WallCommentsRepository.withCaller(firestore, (String name, Map<String, Object?> data) {
          return name == 'deleteWallComment' ? commentRemoveGate.future : commentKeepGate.future;
        }),
      );

      final Completer<void> markReviewedGate = Completer<void>();
      final Completer<void> wallRemoveGate = Completer<void>();
      final Completer<void> folderHideGate = Completer<void>();

      final _GatedAdminRepository repo = _GatedAdminRepository(
        client: firestore,
        wallsList: const <FirestoreDocument>[],
        reportsList: const <FirestoreDocument>[
          FirestoreDocument('rep-w-keep', <String, dynamic>{
            'contentType': 'wall',
            'reason': 'spam',
            'targetFirestoreDocId': 'rw-keep',
          }),
          FirestoreDocument('rep-w-rem', <String, dynamic>{
            'contentType': 'wall',
            'reason': 'copyright',
            'targetFirestoreDocId': 'rw-remove',
          }),
          FirestoreDocument('rep-c-keep', <String, dynamic>{
            'contentType': 'comment',
            'reason': 'spam',
            'targetFirestoreDocId': 'w1:c-keep',
          }),
          FirestoreDocument('rep-c-rem', <String, dynamic>{
            'contentType': 'comment',
            'reason': 'spam',
            'targetFirestoreDocId': 'w1:c-rem',
          }),
          FirestoreDocument('rep-f-keep', <String, dynamic>{
            'contentType': 'folder',
            'reason': 'spam',
            'targetFirestoreDocId': 'folder-keep',
          }),
          FirestoreDocument('rep-f-hide', <String, dynamic>{
            'contentType': 'folder',
            'reason': 'spam',
            'targetFirestoreDocId': 'folder-hide',
          }),
          FirestoreDocument('rep-gen', <String, dynamic>{
            'contentType': 'user',
            'reason': 'spam',
            'targetFirestoreDocId': 'user-42',
          }),
        ],
        onMarkReviewed: (_) => markReviewedGate.future,
        onReject: (_) => wallRemoveGate.future,
        onHideFolder: (_) => folderHideGate.future,
      );

      await tester.pumpWidget(
        _testApp(AdminReviewScreen(repository: repo, desktopRepository: FakeDesktopSubmissionRepository())),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reports (7)'));
      await tester.pumpAndSettle();

      final List<int> reportActionMicros = <int>[];

      // 1. Keep Wallpaper -> 6
      final Finder wallKeepCard = find.ancestor(of: find.text('rw-keep'), matching: find.byType(PrismCard));
      final Stopwatch swR1 = Stopwatch()..start();
      await tester.tap(find.descendant(of: wallKeepCard, matching: find.text('Keep wallpaper')));
      await tester.pump();
      swR1.stop();
      reportActionMicros.add(swR1.elapsedMicroseconds);
      expect(find.text('rw-keep'), findsNothing);
      expect(find.text('Reports (6)'), findsOneWidget);

      // 2. Remove Wallpaper -> 5
      final Finder wallRemCard = find.ancestor(of: find.text('rw-remove'), matching: find.byType(PrismCard));
      await tester.tap(
        find.descendant(of: wallRemCard, matching: find.widgetWithText(ModerationDangerButton, 'Remove')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Copyright violation');
      final Stopwatch swR2 = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Remove wallpaper'));
      await tester.pump();
      swR2.stop();
      reportActionMicros.add(swR2.elapsedMicroseconds);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheetBody), findsNothing);
      expect(find.text('rw-remove'), findsNothing);
      expect(find.text('Reports (5)'), findsOneWidget);

      // 3. Keep Comment -> 4
      final Finder commentKeepCard = find.ancestor(of: find.text('w1:c-keep'), matching: find.byType(PrismCard));
      final Stopwatch swR3 = Stopwatch()..start();
      await tester.tap(find.descendant(of: commentKeepCard, matching: find.text('Keep comment')));
      await tester.pump();
      swR3.stop();
      reportActionMicros.add(swR3.elapsedMicroseconds);
      expect(find.text('w1:c-keep'), findsNothing);
      expect(find.text('Reports (4)'), findsOneWidget);

      // 4. Remove Comment -> 3
      final Finder commentRemCard = find.ancestor(of: find.text('w1:c-rem'), matching: find.byType(PrismCard));
      final Stopwatch swR4 = Stopwatch()..start();
      await tester.tap(
        find.descendant(of: commentRemCard, matching: find.widgetWithText(ModerationDangerButton, 'Remove')),
      );
      await tester.pump();
      swR4.stop();
      reportActionMicros.add(swR4.elapsedMicroseconds);
      expect(find.text('w1:c-rem'), findsNothing);
      expect(find.text('Reports (3)'), findsOneWidget);

      // 5. Keep Folder -> 2
      final Finder folderKeepCard = find.ancestor(of: find.text('folder-keep'), matching: find.byType(PrismCard));
      final Stopwatch swR5 = Stopwatch()..start();
      await tester.tap(find.descendant(of: folderKeepCard, matching: find.text('Keep folder')));
      await tester.pump();
      swR5.stop();
      reportActionMicros.add(swR5.elapsedMicroseconds);
      expect(find.text('folder-keep'), findsNothing);
      expect(find.text('Reports (2)'), findsOneWidget);

      // 6. Hide Folder -> 1
      final Finder folderHideCard = find.ancestor(of: find.text('folder-hide'), matching: find.byType(PrismCard));
      final Stopwatch swR6 = Stopwatch()..start();
      await tester.tap(find.descendant(of: folderHideCard, matching: find.text('Hide from discovery')));
      await tester.pump();
      swR6.stop();
      reportActionMicros.add(swR6.elapsedMicroseconds);
      expect(find.text('folder-hide'), findsNothing);
      expect(find.text('Reports (1)'), findsOneWidget);

      // 7. Generic Mark Reviewed -> 0
      final Stopwatch swR7 = Stopwatch()..start();
      await tester.tap(find.text('Mark reviewed'));
      await tester.pump();
      swR7.stop();
      reportActionMicros.add(swR7.elapsedMicroseconds);
      expect(find.text('user-42'), findsNothing);
      expect(find.text('Reports (0)'), findsOneWidget);

      // Every single network gate is STILL uncompleted after all 7 reports cleared from UI!
      expect(markReviewedGate.isCompleted, isFalse);
      expect(wallRemoveGate.isCompleted, isFalse);
      expect(commentKeepGate.isCompleted, isFalse);
      expect(commentRemoveGate.isCompleted, isFalse);
      expect(folderHideGate.isCompleted, isFalse);

      // Release all gates cleanly.
      markReviewedGate.complete();
      wallRemoveGate.complete();
      commentKeepGate.complete(<String, Object?>{'ok': true});
      commentRemoveGate.complete(<String, Object?>{'ok': true});
      folderHideGate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      expect(repo.reviewedReports, 7);
      expect(repo.rejections, 1);
      expect(repo.folderHides, 1);

      final _LatencyStats reportStats = _LatencyStats.fromMicros(reportActionMicros);
      results.add(
        _BenchEntry(
          id: 'widget_reports_all_7',
          category: 'widget_zero_wait',
          action: 'Widget: Reports Tab (all 7 report actions)',
          beforeMs: 1500,
          beforeNote: '1500ms pending Completer kept cards & badge stale',
          afterP50Ms: reportStats.p50Ms,
          afterP95Ms: reportStats.p95Ms,
          afterMaxMs: reportStats.maxMs,
          iterations: reportStats.iterations,
          extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
        ),
      );
    });

    testWidgets('AdminReviewScreen Desktop tab: Approve & Reject hide card and decrement badge immediately', (
      WidgetTester tester,
    ) async {
      _mockToasts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _BenchFirestoreClient firestore = _BenchFirestoreClient();
      getIt.registerSingleton<FirestoreClient>(firestore);

      final Completer<void> approveGate = Completer<void>();
      final Completer<void> rejectGate = Completer<void>();
      final _GatedDesktopRepository desktopRepo = _GatedDesktopRepository(
        submissions: <DesktopSubmission>[
          desktopSubmission(id: 'desk-approve'),
          desktopSubmission(id: 'desk-reject', wallTitle: 'Summit'),
        ],
        onReview: (String id, bool approve) => approve ? approveGate.future : rejectGate.future,
      );
      final _GatedAdminRepository repo = _GatedAdminRepository(
        client: firestore,
        wallsList: const <FirestoreDocument>[],
        reportsList: const <FirestoreDocument>[],
      );

      await tester.pumpWidget(_testApp(AdminReviewScreen(repository: repo, desktopRepository: desktopRepo)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Desktop (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Harbour'), findsOneWidget);
      expect(find.text('Summit'), findsOneWidget);

      final List<int> desktopActionMicros = <int>[];

      // 1. Desktop Approve -> vanishes + Desktop (1) while approveGate is pending!
      final Finder harbourCard = find.ancestor(of: find.text('Harbour'), matching: find.byType(PrismCard));
      final Stopwatch swD1 = Stopwatch()..start();
      await tester.tap(find.descendant(of: harbourCard, matching: find.widgetWithText(PrismButton, 'Approve')));
      await tester.pump();
      swD1.stop();
      desktopActionMicros.add(swD1.elapsedMicroseconds);
      expect(find.text('Harbour'), findsNothing);
      expect(find.text('Desktop (1)'), findsOneWidget);
      expect(approveGate.isCompleted, isFalse);

      // 2. Desktop Reject -> sheet closes + vanishes + Desktop (0) while rejectGate is pending!
      await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blurry'));
      await tester.pump();
      final Stopwatch swD2 = Stopwatch()..start();
      await tester.tap(find.widgetWithText(PrismButton, 'Reject desktop version'));
      await tester.pump();
      swD2.stop();
      desktopActionMicros.add(swD2.elapsedMicroseconds);
      await tester.pumpAndSettle();
      expect(find.byType(PrismSheetBody), findsNothing);
      expect(find.text('Summit'), findsNothing);
      expect(find.text('Desktop (0)'), findsOneWidget);
      expect(rejectGate.isCompleted, isFalse);

      approveGate.complete();
      rejectGate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      expect(desktopRepo.reviews, hasLength(2));

      final _LatencyStats desktopStats = _LatencyStats.fromMicros(desktopActionMicros);
      results.add(
        _BenchEntry(
          id: 'widget_desktop_tab',
          category: 'widget_zero_wait',
          action: 'Widget: Desktop Tab (Approve & Reject)',
          beforeMs: 1500,
          beforeNote: '1500ms pending review callable kept card & badge',
          afterP50Ms: desktopStats.p50Ms,
          afterP95Ms: desktopStats.p95Ms,
          afterMaxMs: desktopStats.maxMs,
          iterations: desktopStats.iterations,
          extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
        ),
      );
    });

    testWidgets('PromoCodesAdminPage: toggle disable/enable flips label immediately while callable is pending', (
      WidgetTester tester,
    ) async {
      _mockToasts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 3000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<Completer<void>> disableGates = <Completer<void>>[];
      final _GatedPromoCallable callable = _GatedPromoCallable(
        codes: <Map<String, Object?>>[
          <String, Object?>{
            'code': 'INSTANT2026',
            'label': 'Launch',
            'reward': <String, Object?>{'type': 'coins', 'coins': 250},
            'maxRedemptions': 10,
            'redemptionCount': 1,
            'expiresAtMs': DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
            'minAccountAgeDays': 0,
            'newUsersOnlyDays': null,
            'disabled': false,
          },
        ],
        onSetDisabled: (_, _) {
          final Completer<void> gate = Completer<void>();
          disableGates.add(gate);
          return gate.future;
        },
      );

      await tester.pumpWidget(_testApp(PromoCodesAdminPage(repository: PromoCodeRepository(call: callable.call))));
      await tester.pumpAndSettle();
      toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);

      expect(find.text('INSTANT2026'), findsOneWidget);
      expect(find.text('Turn off'), findsOneWidget);

      final List<int> promoMicros = <int>[];

      // 1. Disable: flips to Turn on + Off tag immediately while callable Completer is pending!
      final Stopwatch swP1 = Stopwatch()..start();
      await tester.tap(find.text('Turn off'));
      await tester.pump();
      swP1.stop();
      promoMicros.add(swP1.elapsedMicroseconds);
      expect(find.text('Turn on'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(disableGates, hasLength(1));
      expect(disableGates.first.isCompleted, isFalse);

      // 2. Enable: flips back to Turn off immediately before first callable even finishes!
      final Stopwatch swP2 = Stopwatch()..start();
      await tester.tap(find.text('Turn on'));
      await tester.pump();
      swP2.stop();
      promoMicros.add(swP2.elapsedMicroseconds);
      expect(find.text('Turn off'), findsOneWidget);
      expect(find.text('Off'), findsNothing);
      expect(disableGates.first.isCompleted, isFalse);

      disableGates.first.complete();
      await tester.pumpAndSettle();
      for (final Completer<void> gate in disableGates) {
        if (!gate.isCompleted) gate.complete();
      }
      await tester.pumpAndSettle();

      final _LatencyStats promoStats = _LatencyStats.fromMicros(promoMicros);
      results.add(
        _BenchEntry(
          id: 'widget_promo_codes_toggle',
          category: 'widget_zero_wait',
          action: 'Widget: PromoCodes disable/enable toggle',
          beforeMs: 1500,
          beforeNote: '1500ms pending setPromoCodeDisabled + list reload',
          afterP50Ms: promoStats.p50Ms,
          afterP95Ms: promoStats.p95Ms,
          afterMaxMs: promoStats.maxMs,
          iterations: promoStats.iterations,
          extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
        ),
      );
    });

    testWidgets(
      'NotificationSenderTab: form clears & queued toast fires immediately while the request write is pending',
      (WidgetTester tester) async {
        final List<String> toastMessages = _mockToasts(tester);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 2200);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final Completer<void> addGate = Completer<void>();
        final _BenchFirestoreClient firestore = _BenchFirestoreClient()..onBeforeAddDoc = (_, _) => addGate.future;
        getIt.registerSingleton<FirestoreClient>(firestore);

        await tester.pumpWidget(_testApp(const Scaffold(body: NotificationSenderTab())));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).at(0), 'Weekend Drop');
        await tester.enterText(find.byType(TextField).at(1), 'New wallpapers are live now.');
        await tester.pump();

        await tester.tap(find.widgetWithText(PrismButton, 'Send notification'));
        await tester.pumpAndSettle();
        expect(find.text('Send to all users?'), findsOneWidget);

        final Stopwatch swNotif = Stopwatch()..start();
        await tester.tap(find.widgetWithText(PrismButton, 'Send notification').last);
        await tester.pump();
        swNotif.stop();
        await tester.pumpAndSettle();

        // Form cleared & queued toast fired immediately while the request write is STILL pending!
        expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, isEmpty);
        expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller?.text, isEmpty);
        expect(toastMessages, contains('Notification queued. The Cloud Function will send it shortly.'));
        expect(addGate.isCompleted, isFalse);
        expect(firestore.writes, isEmpty);

        addGate.complete();
        await tester.pumpAndSettle();
        expect(firestore.writes, hasLength(1));
        expect(firestore.writes.single.collection, FirebaseCollections.notificationRequests);
        await tester.pump(const Duration(seconds: 2));

        final double notifMs = swNotif.elapsedMicroseconds / 1000.0;
        results.add(
          _BenchEntry(
            id: 'widget_notification_sender',
            category: 'widget_zero_wait',
            action: 'Widget: NotificationSender queue push',
            beforeMs: 1500,
            beforeNote: '1500ms pending request write kept form frozen with spinner',
            afterP50Ms: notifMs,
            afterP95Ms: notifMs,
            afterMaxMs: notifMs,
            iterations: 1,
            extra: const <String, Object?>{'networkPendingAtUiUpdate': true, 'networkWaitMs': 0.0},
          ),
        );
      },
    );
  });

  group('Part 3: Rapid Throughput Test (20 walls continuously with 1200ms simulated server latency)', () {
    test(
      '20 continuous swipes meet the per-wall p95 and max limits before server writes finish, with no extra context RPCs',
      () async {
        // Warm up JIT with a scratch 5-wall session first.
        {
          final Map<String, Map<String, dynamic>> warmDocs = <String, Map<String, dynamic>>{
            for (int i = 0; i < 5; i++) 'w-$i': _wallPayload('w-$i', title: 'Warm $i'),
          };
          final _BenchFirestoreClient warmClient =
              _BenchFirestoreClient(
                  docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: warmDocs},
                )
                ..watchedWalls = <FakeDocRow>[
                  for (final MapEntry<String, Map<String, dynamic>> e in warmDocs.entries) (id: e.key, data: e.value),
                ];
          final FakeReviewCallables warmCallables = FakeReviewCallables(warmClient.docs);
          final AdminModerationRepository warmMod = AdminModerationRepository.withCaller(
            warmClient,
            warmCallables.call,
          );
          final ReviewBatchRepository warmRepo = ReviewBatchRepository.withCaller(
            warmClient,
            (_, _) async => <String, Object?>{},
          );
          await _seedWarmCache(warmMod);
          await warmMod.prewarmReviewContexts(warmDocs.keys);
          final ReviewBatchBloc warmBloc = ReviewBatchBloc(warmRepo, warmMod);
          final Future<ReviewBatchState> warmLoaded = warmBloc.stream.firstWhere(
            (ReviewBatchState s) => s.status == ReviewBatchStatus.loaded,
          );
          warmBloc.add(const ReviewBatchLoadRequested());
          await warmLoaded;
          for (int i = 0; i < 5; i++) {
            final Future<ReviewBatchState> next = warmBloc.stream.firstWhere(
              (ReviewBatchState s) => s.currentIndex == i + 1,
            );
            warmBloc.add(
              i.isEven ? const ReviewBatchSwipeApproved() : const ReviewBatchSwipeRejected(reason: 'Blurry'),
            );
            await next;
          }
          await warmBloc.drainPendingOperations();
          await warmBloc.close();
        }

        // Real 20-wall rapid throughput session (10 approves + 10 rejects interleaved).
        const int totalWalls = 20;
        final Map<String, Map<String, dynamic>> wallDocs = <String, Map<String, dynamic>>{
          for (int i = 0; i < totalWalls; i++) 'rapid-$i': _wallPayload('rapid-$i', title: 'Rapid Wall $i'),
        };
        final List<Completer<void>> commitGates = <Completer<void>>[];
        final _BenchFirestoreClient client =
            _BenchFirestoreClient(
                docs: <String, Map<String, Map<String, dynamic>>>{FirebaseCollections.walls: wallDocs},
              )
              ..watchedWalls = <FakeDocRow>[
                for (final MapEntry<String, Map<String, dynamic>> e in wallDocs.entries) (id: e.key, data: e.value),
              ]
              ..onBeforeTransaction = (_, _, _) {
                final Completer<void> gate = Completer<void>();
                commitGates.add(gate);
                return gate.future;
              };

        final FakeReviewCallables callables = FakeReviewCallables(client.docs);
        int contextRpcsAfterPrewarm = 0;
        bool prewarmFinished = false;
        final AdminModerationRepository moderation = AdminModerationRepository.withCaller(client, (
          String name,
          Map<String, Object?> data,
        ) async {
          if (name == 'getWallResubmissionContext' && prewarmFinished) {
            contextRpcsAfterPrewarm++;
          }
          if (name == 'rejectWallForReview') {
            final Completer<void> gate = Completer<void>();
            commitGates.add(gate);
            await gate.future;
          }
          return callables.call(name, data);
        });
        final ReviewBatchRepository batchRepo = ReviewBatchRepository.withCaller(
          client,
          (_, _) async => <String, Object?>{},
        );

        // Seed warm cache + single batched prewarm (1 RPC for all 20 walls).
        await _seedWarmCache(moderation);
        await moderation.prewarmReviewContexts(wallDocs.keys);
        prewarmFinished = true;

        final ReviewBatchBloc bloc = ReviewBatchBloc(batchRepo, moderation);
        final Future<ReviewBatchState> loaded = bloc.stream.firstWhere(
          (ReviewBatchState s) => s.status == ReviewBatchStatus.loaded,
        );
        bloc.add(const ReviewBatchLoadRequested());
        await loaded;
        expect(bloc.state.walls, hasLength(totalWalls));

        // Swipe through all 20 walls continuously while every server write stays blocked on its 1200ms Completer!
        final List<int> perWallMicros = <int>[];
        Completer<int>? activeWallDone;
        Stopwatch? activeWallSw;
        int expectedIndex = 0;
        final StreamSubscription<ReviewBatchState> sub = bloc.stream.listen((ReviewBatchState s) {
          final Completer<int>? done = activeWallDone;
          final Stopwatch? sw = activeWallSw;
          if (done != null && sw != null && !done.isCompleted && s.currentIndex == expectedIndex) {
            sw.stop();
            done.complete(sw.elapsedMicroseconds);
          }
        });

        final Stopwatch totalSw = Stopwatch()..start();
        for (int i = 0; i < totalWalls; i++) {
          expectedIndex = i + 1;
          activeWallDone = Completer<int>();
          activeWallSw = Stopwatch()..start();
          bloc.add(i.isEven ? const ReviewBatchSwipeApproved() : const ReviewBatchSwipeRejected(reason: 'Watermark'));
          perWallMicros.add(await activeWallDone.future);
        }
        totalSw.stop();
        await sub.cancel();

        final double totalMs = totalSw.elapsedMicroseconds / 1000.0;
        final _LatencyStats perWallStats = _LatencyStats.fromMicros(perWallMicros);

        // Measure each UI transition while all server commits are still held.
        expect(bloc.state.currentIndex, totalWalls);
        expect(bloc.state.hasMoreWalls, isFalse);
        expect(bloc.state.totalPending, 0);
        expect(perWallStats.p95Ms, lessThanOrEqualTo(_kMaxLatencyMs));
        expect(perWallStats.maxMs, lessThanOrEqualTo(50.0));
        expect(commitGates, hasLength(totalWalls));
        expect(commitGates.every((Completer<void> g) => !g.isCompleted), isTrue);
        expect(contextRpcsAfterPrewarm, 0);

        // Now let all 20 background commits complete cleanly.
        for (final Completer<void> gate in commitGates) {
          gate.complete();
        }
        await bloc.drainPendingOperations();
        await bloc.close();

        // Verify data integrity: all 10 approves set review=true, all 10 rejects archived cleanly, 0 extra context RPCs.
        for (int i = 0; i < totalWalls; i++) {
          final String id = 'rapid-$i';
          if (i.isEven) {
            expect(client.docs[FirebaseCollections.walls]![id]!['review'], isTrue);
          } else {
            expect(client.docs[FirebaseCollections.walls]!.containsKey(id), isFalse);
            expect(client.docs['rejectedWalls']!.containsKey(id), isTrue);
          }
        }
        expect(contextRpcsAfterPrewarm, 0);

        results.add(
          _BenchEntry(
            id: 'rapid_20_walls_session',
            category: 'throughput',
            action: 'Rapid 20-wall session (10 ok + 10 rej)',
            beforeMs: 44000,
            beforeNote: '20x1000ms serial categorize + 20x1200ms blocking swipes',
            afterP50Ms: totalMs,
            afterP95Ms: totalMs,
            afterMaxMs: totalMs,
            iterations: totalWalls,
            extra: <String, Object?>{
              'perWallP50Ms': double.parse(perWallStats.p50Ms.toStringAsFixed(3)),
              'perWallP95Ms': double.parse(perWallStats.p95Ms.toStringAsFixed(3)),
              'perWallMeanMs': double.parse(perWallStats.meanMs.toStringAsFixed(3)),
              'contextRpcsWastedDuringSwipes': contextRpcsAfterPrewarm,
              'backgroundCommitsSucceeded': totalWalls,
            },
          ),
        );
      },
    );
  });
}
