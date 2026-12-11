import 'dart:convert';

import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:Prism/core/startup/notification_channels.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/navigation/views/widgets/nav_glass.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/applied_wallpaper.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/features/wallpaper_history/domain/recently_viewed_rules.dart';
import 'package:Prism/features/wallpaper_history/views/widgets/pick_up_row.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';

class _CountingBatch implements FirestoreBatch {
  final Map<String, Map<String, Object?>> sets = <String, Map<String, Object?>>{};
  final List<String> deletes = <String>[];

  @override
  void addDoc(String collection, Map<String, Object?> data) {}

  @override
  void deleteDoc(String collection, String id) => deletes.add(id);

  @override
  void setDoc(String collection, String id, Map<String, Object?> data) => sets[id] = data;

  @override
  void updateDoc(String collection, String id, Map<String, Object?> data) {}
}

class _BenchFirestore extends Fake implements FirestoreClient {
  _BenchFirestore(this.serverDocs);

  final List<Map<String, Object?>> serverDocs;
  final List<_CountingBatch> batches = <_CountingBatch>[];

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    return <T>[for (int i = 0; i < serverDocs.length; i++) map(Map<String, dynamic>.from(serverDocs[i]), 'doc_$i')];
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) async {
    final _CountingBatch batch = _CountingBatch();
    await action(batch);
    batches.add(batch);
  }
}

class _CountingStore extends InMemoryLocalStore {
  int setCount = 0;

  @override
  Future<void> set(String key, Object? value) {
    setCount++;
    return super.set(key, value);
  }
}

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _MockAndroidPlugin extends Mock implements AndroidFlutterLocalNotificationsPlugin {}

class _FakeChannelGroup extends Fake implements AndroidNotificationChannelGroup {}

class _FakeChannel extends Fake implements AndroidNotificationChannel {}

/// Reproduces the previous uncached NavGlass.tintOf contrast loop for paired benchmarking.
double _uncachedTintOf(ThemeData theme) {
  final Color ink = theme.colorScheme.secondary;
  bool readable(double alpha) => const <Color>[Colors.black, Colors.white].every((Color wall) {
    final Color glass = Color.alphaBlend(theme.primaryColor.withValues(alpha: alpha), wall);
    return contrastRatio(ink, glass) >= 4.5 &&
        contrastRatio(Color.alphaBlend(ink.withValues(alpha: 0.6), glass), glass) >= 3;
  });
  double alpha = NavGlass.tintAlpha;
  while (alpha < 1 && !readable(alpha)) {
    alpha += 0.02;
  }
  return alpha.clamp(0, 1);
}

/// Reproduces the previous O(N^2) batch lookup loop in SyncedHistoryStore._write for paired benchmarking.
Map<String, Map<String, Object?>> _quadraticWriteBatchLookup(
  List<HistoryWall> items,
  List<HistoryWall> upserts,
  List<String> deletes,
) {
  final Map<String, Map<String, Object?>> written = <String, Map<String, Object?>>{};
  for (final HistoryWall entry in upserts) {
    final HistoryWall? latest = items.where((HistoryWall item) => item.key == entry.key).firstOrNull;
    if (latest != null) written[latest.key] = latest.toDoc();
  }
  for (final String key in deletes) {
    if (!items.any((HistoryWall item) => item.key == key)) {
      written.remove(key);
    }
  }
  return written;
}

/// Reproduces the previous unmemoized pickUpWallsForSession join for paired benchmarking.
List<HistoryWall> _unmemoizedPickUpJoin({
  required RecentlyViewedStore viewed,
  required SyncedHistoryStore synced,
  required WallpaperHistoryStore applied,
  required DateTime sessionStart,
}) {
  final Set<String> used = <String>{
    ...synced.items().map((HistoryWall wall) => wall.key),
    ...appliedHistoryForSync(applied).map((HistoryWall wall) => wall.key),
  };
  return pickUpWalls(
    viewedNewestFirst: viewed.items(),
    sessionStart: sessionStart,
    returningSession: true,
    kept: (HistoryWall wall) => used.contains(wall.key),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(_FakeChannelGroup());
    registerFallbackValue(_FakeChannel());
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await getIt.reset();
  });

  test('benchmark: SyncedHistoryStore._write O(N) vs O(N^2) on 500 items', () async {
    final DateTime base = DateTime.utc(2026, 11, 1, 12);
    final List<HistoryWall> seedWalls = List<HistoryWall>.generate(
      500,
      (int i) => HistoryWall.tryCreate(
        id: 'wall_$i',
        source: WallpaperSource.prism,
        thumbnailUrl: 'https://example.com/$i.jpg',
        action: HistoryAction.set,
        at: base.subtract(Duration(minutes: i)),
      )!,
      growable: false,
    );
    final List<String> deletes = List<String>.generate(50, (int i) => 'prism_deleted_$i', growable: false);

    // Warm up JIT.
    _quadraticWriteBatchLookup(seedWalls.take(50).toList(), seedWalls.take(50).toList(), deletes.take(5).toList());

    const int iterations = 20;
    final Stopwatch beforeSw = Stopwatch()..start();
    Map<String, Map<String, Object?>> beforeWritten = const <String, Map<String, Object?>>{};
    for (int i = 0; i < iterations; i++) {
      beforeWritten = _quadraticWriteBatchLookup(seedWalls, seedWalls, deletes);
    }
    beforeSw.stop();

    // Measure actual O(N) SyncedHistoryStore.restore -> _write across 500 items.
    final List<Map<String, Object?>> serverDeletes = List<Map<String, Object?>>.generate(
      50,
      (int i) => HistoryWall.tryCreate(
        id: 'deleted_$i',
        source: WallpaperSource.prism,
        thumbnailUrl: 'https://example.com/old_$i.jpg',
        action: HistoryAction.set,
        at: base.subtract(Duration(days: 100 + i)),
      )!.toJson(),
      growable: false,
    );

    final Stopwatch afterSw = Stopwatch()..start();
    late _BenchFirestore lastFirestore;
    for (int i = 0; i < iterations; i++) {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final _BenchFirestore firestore = _BenchFirestore(serverDeletes);
      final SyncedHistoryStore store = SyncedHistoryStore(settings, firestore, ownerId: () => 'u1');
      await store.restore('u1', seed: seedWalls);
      lastFirestore = firestore;
    }
    afterSw.stop();

    final Map<String, Map<String, Object?>> afterWritten = <String, Map<String, Object?>>{
      for (final _CountingBatch batch in lastFirestore.batches) ...batch.sets,
    };
    final List<String> afterDeleted = <String>[
      for (final _CountingBatch batch in lastFirestore.batches) ...batch.deletes,
    ];
    expect(afterWritten.length, 500);
    expect(afterWritten.keys.toSet(), beforeWritten.keys.toSet());
    expect(afterDeleted.length, 50);

    // Also measure pure batch-lookup phase (O(N^2) vs O(N) map lookup) directly on the same 500 items.
    final Stopwatch pureLinearSw = Stopwatch()..start();
    Map<String, Map<String, Object?>> linearWritten = const <String, Map<String, Object?>>{};
    for (int i = 0; i < iterations; i++) {
      final Map<String, HistoryWall> byKey = <String, HistoryWall>{
        for (final HistoryWall item in seedWalls) item.key: item,
      };
      final Map<String, Map<String, Object?>> out = <String, Map<String, Object?>>{};
      for (final HistoryWall entry in seedWalls) {
        final HistoryWall? latest = byKey[entry.key];
        if (latest != null) out[latest.key] = latest.toDoc();
      }
      for (final String key in deletes) {
        if (!byKey.containsKey(key)) out.remove(key);
      }
      linearWritten = out;
    }
    pureLinearSw.stop();
    expect(linearWritten.length, beforeWritten.length);

    final double lookupSpeedup = beforeSw.elapsedMicroseconds / pureLinearSw.elapsedMicroseconds.clamp(1, 1 << 30);
    final double e2eSpeedup = beforeSw.elapsedMicroseconds / afterSw.elapsedMicroseconds.clamp(1, 1 << 30);
    debugPrint(
      'BENCH SyncedHistoryStore._write (500 items x $iterations): '
      'before(O(N^2))=${beforeSw.elapsedMicroseconds}us, '
      'after_lookup(O(N))=${pureLinearSw.elapsedMicroseconds}us (${lookupSpeedup.toStringAsFixed(1)}x), '
      'after_full_restore=${afterSw.elapsedMicroseconds}us (${e2eSpeedup.toStringAsFixed(1)}x)',
    );
    expect(lookupSpeedup, greaterThan(5.0));
  });

  test('benchmark: NavGlass.tintOf cached vs uncached contrast math', () {
    // Low-contrast ink forces ~10 iterations of contrastRatio() pow() math per call when uncached.
    final ThemeData lowContrast = ThemeData(
      primaryColor: Colors.white,
      colorScheme: const ColorScheme.light(secondary: Color(0xFF666666)),
    );
    // Warm up & seed cache.
    final double expected = _uncachedTintOf(lowContrast);
    expect(NavGlass.tintOf(lowContrast), expected);

    const int iterations = 5000;
    final Stopwatch beforeSw = Stopwatch()..start();
    double sinkBefore = 0;
    for (int i = 0; i < iterations; i++) {
      sinkBefore += _uncachedTintOf(lowContrast);
    }
    beforeSw.stop();

    final Stopwatch afterSw = Stopwatch()..start();
    double sinkAfter = 0;
    for (int i = 0; i < iterations; i++) {
      sinkAfter += NavGlass.tintOf(lowContrast);
    }
    afterSw.stop();

    expect(sinkAfter, closeTo(sinkBefore, 1e-6));
    final double speedup = beforeSw.elapsedMicroseconds / afterSw.elapsedMicroseconds.clamp(1, 1 << 30);
    debugPrint(
      'BENCH NavGlass.tintOf ($iterations calls): '
      'before(uncached)=${beforeSw.elapsedMicroseconds}us, '
      'after(cached)=${afterSw.elapsedMicroseconds}us (${speedup.toStringAsFixed(1)}x)',
    );
    expect(speedup, greaterThan(10.0));
  });

  test('benchmark: SessionLocalDataSource.readCurrentUser write elimination (4 writes -> 0 writes)', () async {
    final _CountingStore store = _CountingStore();
    final Map<String, dynamic> normalized =
        (createGuestPrismUser()
              ..id = 'user-bench'
              ..username = 'akshay'
              ..email = 'akshay@prismwalls.com'
              ..loggedIn = true)
            .toJson();
    store.data[PersistenceKeys.sessionCurrentUser] = normalized;
    final SessionLocalDataSource source = SessionLocalDataSource(store);

    final Stopwatch sw = Stopwatch()..start();
    for (int i = 0; i < 4; i++) {
      expect(source.readCurrentUser().id, 'user-bench');
    }
    await Future<void>.delayed(Duration.zero);
    sw.stop();

    debugPrint(
      'BENCH SessionLocalDataSource.readCurrentUser (4 cold-start reads): '
      'before=4 writes, after=${store.setCount} writes in ${sw.elapsedMicroseconds}us',
    );
    expect(store.setCount, 0);
  });

  test('benchmark: ShortLinkResolver TTL cache hit vs 300ms simulated network RTT', () async {
    int networkCalls = 0;
    final ShortLinkResolver resolver = ShortLinkResolver(
      client: MockClient((_) async {
        networkCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}), 200);
      }),
    );

    final Stopwatch missSw = Stopwatch()..start();
    final ShortLinkResult first = await resolver.resolve('benchCode');
    missSw.stop();
    expect(first, isA<ShortLinkResolved>());
    expect(networkCalls, 1);

    final Stopwatch hitSw = Stopwatch()..start();
    final ShortLinkResult second = await resolver.resolve('benchCode');
    hitSw.stop();
    expect(second, isA<ShortLinkResolved>());
    expect(networkCalls, 1);

    final double speedup = missSw.elapsedMicroseconds / hitSw.elapsedMicroseconds.clamp(1, 1 << 30);
    debugPrint(
      'BENCH ShortLinkResolver cache hit: '
      'miss=${missSw.elapsedMicroseconds}us (${missSw.elapsedMilliseconds}ms), '
      'hit=${hitSw.elapsedMicroseconds}us (${speedup.toStringAsFixed(1)}x)',
    );
    expect(hitSw.elapsedMilliseconds, lessThan(5));
    expect(speedup, greaterThan(100.0));
  });

  test('benchmark: pickUpWallsForSession memoization across 200 Home builds with 700 history items', () async {
    final DateTime base = DateTime.utc(2026, 11, 1, 12);
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final WallpaperHistoryStore applied = WallpaperHistoryStore(settings);
    final RecentlyViewedStore viewed = RecentlyViewedStore(settings);
    final SyncedHistoryStore synced = SyncedHistoryStore(
      settings,
      _BenchFirestore(const <Map<String, Object?>>[]),
      ownerId: () => '',
    );

    // Seed 500 synced + 100 applied + 100 viewed items directly in store JSON.
    final List<Map<String, Object?>> syncedJson = List<Map<String, Object?>>.generate(
      500,
      (int i) => HistoryWall.tryCreate(
        id: 'synced_$i',
        source: WallpaperSource.prism,
        thumbnailUrl: 'https://example.com/s$i.jpg',
        action: HistoryAction.download,
        at: base.subtract(Duration(hours: i + 1)),
      )!.toJson(),
      growable: false,
    );
    final List<Map<String, Object?>> appliedJson = List<Map<String, Object?>>.generate(
      100,
      (int i) => AppliedWallpaper(
        id: 'app_$i',
        source: 'prism',
        wallpaperId: 'applied_$i',
        thumbnailUrl: 'https://example.com/a$i.jpg',
        fullUrl: 'https://example.com/a$i-full.jpg',
        target: 'home',
        appliedAt: base.subtract(Duration(hours: i + 1)),
      ).toJson(),
      growable: false,
    );
    final List<Map<String, Object?>> viewedJson = List<Map<String, Object?>>.generate(
      100,
      (int i) => HistoryWall.tryCreate(
        id: 'viewed_$i',
        source: WallpaperSource.prism,
        thumbnailUrl: 'https://example.com/v$i.jpg',
        action: HistoryAction.view,
        at: base.subtract(Duration(hours: i + 1)),
      )!.toJson(),
      growable: false,
    );
    await settings.set(PersistenceKeys.syncedHistoryItems, jsonEncode(syncedJson));
    await settings.set(PersistenceKeys.wallpaperHistoryItems, jsonEncode(appliedJson));
    await settings.set(PersistenceKeys.viewedHistoryItems, jsonEncode(viewedJson));
    await settings.set(AppSessionTracker.sessionCountKey, 2);

    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<WallpaperHistoryStore>(applied)
      ..registerSingleton<RecentlyViewedStore>(viewed)
      ..registerSingleton<SyncedHistoryStore>(synced);

    expect(AppSessionTracker.instance.sessionNumber, greaterThan(1));

    // Warm up JSON decode on all 3 stores.
    final List<HistoryWall> expected = _unmemoizedPickUpJoin(
      viewed: viewed,
      synced: synced,
      applied: applied,
      sessionStart: base,
    );
    expect(expected.length, pickUpMax);
    expect(
      pickUpWallsForSession(now: base).map((HistoryWall w) => w.key).toList(),
      expected.map((HistoryWall w) => w.key).toList(),
    );

    const int rebuilds = 200;
    final Stopwatch beforeSw = Stopwatch()..start();
    int beforeCount = 0;
    for (int i = 0; i < rebuilds; i++) {
      beforeCount += _unmemoizedPickUpJoin(viewed: viewed, synced: synced, applied: applied, sessionStart: base).length;
    }
    beforeSw.stop();

    final Stopwatch afterSw = Stopwatch()..start();
    int afterCount = 0;
    for (int i = 0; i < rebuilds; i++) {
      afterCount += pickUpWallsForSession(now: base).length;
    }
    afterSw.stop();

    expect(afterCount, beforeCount);
    final double speedup = beforeSw.elapsedMicroseconds / afterSw.elapsedMicroseconds.clamp(1, 1 << 30);
    debugPrint(
      'BENCH pickUpWallsForSession (700 items x $rebuilds rebuilds): '
      'before(unmemoized)=${beforeSw.elapsedMicroseconds}us, '
      'after(memoized)=${afterSw.elapsedMicroseconds}us (${speedup.toStringAsFixed(1)}x)',
    );
    expect(speedup, greaterThan(10.0));
  });

  test('benchmark: createNotificationChannels skips all 12 Binder IPCs on repeat launch', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final AppLocalizations l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final _MockPlugin plugin = _MockPlugin();
    final _MockAndroidPlugin android = _MockAndroidPlugin();
    int ipcCalls = 0;
    when(
      () => plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>(),
    ).thenReturn(android);
    when(() => android.createNotificationChannelGroup(any())).thenAnswer((_) async {
      ipcCalls++;
    });
    when(() => android.createNotificationChannel(any())).thenAnswer((_) async {
      ipcCalls++;
    });

    await createNotificationChannels(plugin, l10n, settings: settings, appVersion: '3.14.0');
    final int coldIpcs = ipcCalls;
    ipcCalls = 0;

    await createNotificationChannels(plugin, l10n, settings: settings, appVersion: '3.14.0');
    final int repeatIpcs = ipcCalls;

    debugPrint('BENCH createNotificationChannels: cold=$coldIpcs Binder IPCs, repeat=$repeatIpcs Binder IPCs');
    expect(coldIpcs, 12);
    expect(repeatIpcs, 0);
  });
}
