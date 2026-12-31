// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types, must_be_immutable
import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/features/prism_feed/biz/bloc/latest_feed_bloc.j.dart';
import 'package:Prism/features/prism_feed/biz/bloc/paged_feed_bloc.j.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_app_analytics.dart';
import '../../../../support/fake_feed_cache_local_data_source.dart';
import '../../../../support/fake_firestore_client.dart';
import '../../../../support/fake_user_block_repository.dart';
import '../../../../support/in_memory_local_store.dart';

class _Db extends Mock implements FirebaseFirestore {}

class _Snap extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _Doc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _Sink implements FirestoreTelemetrySink {
  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {}
}

/// Every filter, order and limit returns this query. The disk holds 2 older walls, the server holds the newest 24.
/// While [offline], the default source answers from the disk without an error, as the SDK does.
class _Walls extends Mock implements CollectionReference<Map<String, dynamic>> {
  bool offline = false;

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #get) {
      final GetOptions? o = i.positionalArguments.isEmpty ? null : i.positionalArguments.first as GetOptions?;
      if (offline && o?.source == Source.server) {
        return Future<QuerySnapshot<Map<String, dynamic>>>.error(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        );
      }
      final List<String> ids = offline || o?.source == Source.cache
          ? <String>['old-1', 'old-2']
          : List<String>.generate(24, (n) => 'new-$n');
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(_snap(ids));
    }
    return this;
  }
}

QuerySnapshot<Map<String, dynamic>> _snap(List<String> ids) {
  final _Snap s = _Snap();
  final docs = ids.map((id) {
    final _Doc d = _Doc();
    when(() => d.id).thenReturn(id);
    when(() => d.exists).thenReturn(true);
    when(
      () => d.data(),
    ).thenReturn(<String, dynamic>{'id': id, 'review': true, 'wallpaper_thumb': 'https://e.test/$id'});
    return d;
  }).toList();
  when(() => s.docs).thenReturn(docs);
  return s;
}

/// Holds the cache write of a page while [gate] is set.
class _HeldCache extends FakeFeedCacheLocalDataSource {
  Completer<void>? gate;

  @override
  Future<void> write({
    required String source,
    required String scope,
    required Object? payload,
    required int ttlHours,
  }) async {
    await gate?.future;
    return super.write(source: source, scope: scope, payload: payload, ttlHours: ttlHours);
  }
}

class _PagedWalls extends FakeFirestoreClient {
  bool offline = false;
  bool Function(int index) isAi = (_) => false;

  /// Holds the page after the wall with this ID until [gate] completes.
  String? gatedCursor;
  final Completer<void> gate = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, Object?>, String) map) async {
    querySpecs.add(spec);
    if (offline) throw FirestoreError(code: 'unavailable', message: 'offline');
    if (gatedCursor != null && spec.startAfterDocId == gatedCursor) await gate.future;
    final int start = spec.startAfterDocId == null ? 0 : int.parse(spec.startAfterDocId!) + 1;
    return <T>[
      for (int i = start; i < 60 && i < start + spec.limit!; i++)
        map(<String, Object?>{
          'id': '$i',
          'review': true,
          'wallpaper_thumb': 'https://e.test/$i',
          'isAiGenerated': isAi(i),
        }, '$i'),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Latest shows the newest page when the disk holds only two older walls', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final result = await repo.fetchFeed(refresh: true);
    expect(result.data!.map((w) => w.id).first, 'new-0');
    expect(result.data, hasLength(24));
    expect(repo.hasMore, isTrue);
  });

  test('an offline refresh of Latest shows the saved page and does not replace it with the disk rows', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    await repo.fetchFeed(refresh: true);
    walls.offline = true;

    for (int refresh = 0; refresh < 2; refresh++) {
      final result = await repo.fetchFeed(refresh: true);
      expect(result.data, hasLength(24));
      expect(result.isStale, isTrue);
      expect(repo.hasMore, isTrue);
    }
  });

  test('a failed refresh that interrupts load-more does not skip the page that never showed', () async {
    final _PagedWalls walls = _PagedWalls();
    final _HeldCache cache = _HeldCache();
    final repo = PrismWallpaperRepositoryImpl(
      walls,
      cache,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    await repo.fetchFeed(refresh: true);
    cache.gate = Completer<void>();
    final interrupted = repo.fetchFeed(refresh: false);
    await pumpEventQueue();
    walls.offline = true;
    expect((await repo.fetchFeed(refresh: true, allowSavedFallback: false)).isFailure, isTrue);
    cache.gate!.complete();
    cache.gate = null;
    await interrupted;

    walls.offline = false;
    expect((await repo.fetchFeed(refresh: false)).data!.first.id, '24');
  });

  test('a failed refresh does not skip a page that load-more had when it fetched one more', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    await AiContentFilter.setShowsAi(settings, false);
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    addTearDown(() => getIt.unregister<SettingsLocalDataSource>());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(AnalyticsRuntime.reset);
    // Page two is AI walls but for wall 24, so load-more asks for page three too.
    final _PagedWalls walls = _PagedWalls()
      ..isAi = ((int i) => i > 24 && i < 48)
      ..gatedCursor = '47';
    final bloc = LatestFeedBloc(
      PrismWallpaperRepositoryImpl(
        walls,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      ),
    );
    addTearDown(bloc.close);
    bloc.add(const PagedFeedEvent.started());
    await pumpEventQueue();
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await pumpEventQueue();
    expect(walls.querySpecs.last.startAfterDocId, '47');

    walls.offline = true;
    bloc.add(const PagedFeedEvent.refreshRequested());
    await pumpEventQueue();
    walls.gate.complete();
    await pumpEventQueue();
    expect(bloc.state.actionStatus, ActionStatus.failure);
    walls.offline = false;
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await pumpEventQueue();

    expect(bloc.state.items.map((item) => item.id), containsAll(<String>['23', '24', '48', '59']));
  });

  test('a failed refresh does not skip a page that an interrupted refresh had', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    addTearDown(() => getIt.unregister<SettingsLocalDataSource>());
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(AnalyticsRuntime.reset);
    // Pages one and two are AI walls but for wall 24.
    final _PagedWalls walls = _PagedWalls()..isAi = ((int i) => i != 24 && i < 48);
    final bloc = LatestFeedBloc(
      PrismWallpaperRepositoryImpl(
        walls,
        FakeFeedCacheLocalDataSource(),
        FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      ),
    );
    addTearDown(bloc.close);
    bloc.add(const PagedFeedEvent.started());
    await pumpEventQueue();
    expect(bloc.state.items, hasLength(24));

    await AiContentFilter.setShowsAi(settings, false);
    walls.gatedCursor = '47';
    bloc.add(const PagedFeedEvent.refreshRequested());
    await pumpEventQueue();
    expect(walls.querySpecs.last.startAfterDocId, '47');
    walls.offline = true;
    bloc.add(const PagedFeedEvent.refreshRequested());
    await pumpEventQueue();
    walls.gate.complete();
    await pumpEventQueue();
    walls.offline = false;
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await pumpEventQueue();

    expect(bloc.state.items.map((item) => item.id), containsAll(<String>['23', '24', '48', '59']));
  });

  test('a failed Latest refresh keeps the active list and live cursor instead of restoring disk pagination', () async {
    final _PagedWalls walls = _PagedWalls();
    final cache = FakeFeedCacheLocalDataSource();
    final repo = PrismWallpaperRepositoryImpl(
      walls,
      cache,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    AnalyticsRuntime.instance = FakeAppAnalytics();
    addTearDown(AnalyticsRuntime.reset);
    final bloc = LatestFeedBloc(repo);
    addTearDown(bloc.close);
    bloc.add(const PagedFeedEvent.started());
    await pumpEventQueue();
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await pumpEventQueue();
    expect(bloc.state.items, hasLength(48));
    expect(bloc.state.page, 2);

    // Disk can lag behind the active list, for example if saving page two failed.
    final snapshot = cache.snapshots['prism/main']!;
    final payload = snapshot.payload! as Map<String, Object?>;
    final rows = payload['rows']! as List<Object?>;
    await cache.write(
      source: 'prism',
      scope: 'main',
      ttlHours: snapshot.ttlHours,
      payload: <String, Object?>{...payload, 'rows': rows.take(24).toList(), 'lastDocId': '23'},
    );
    walls.offline = true;
    bloc.add(const PagedFeedEvent.refreshRequested());
    await pumpEventQueue();
    expect(bloc.state.items, hasLength(48));
    expect(bloc.state.page, 2);
    expect(bloc.state.hasMore, isTrue);
    expect(bloc.state.actionStatus, ActionStatus.failure);
    expect(bloc.state.failure, isNotNull);

    walls.offline = false;
    bloc.add(const PagedFeedEvent.fetchMoreRequested());
    await pumpEventQueue();
    expect(walls.querySpecs.last.startAfterDocId, '47');
    expect(bloc.state.items, hasLength(60));
  });

  test('an offline next page of Latest fails and does not end the list', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final cache = FakeFeedCacheLocalDataSource();
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      cache,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    await repo.fetchFeed(refresh: true);
    final Object? saved = cache.snapshots['prism/main']!.payload;
    walls.offline = true;

    expect((await repo.fetchFeed(refresh: false)).isFailure, isTrue);
    expect(repo.hasMore, isTrue);
    expect(cache.snapshots['prism/main']!.payload, saved);
  });
}
