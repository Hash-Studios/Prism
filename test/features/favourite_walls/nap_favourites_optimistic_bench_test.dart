// ignore_for_file: avoid_print
import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/local_store.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/persistence/store_value_codec.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/favourite_counts_cubit.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_counts_repository.dart';
import 'package:Prism/features/favourite_walls/domain/usecases/favourite_walls_usecases.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'support/fav_fixtures.dart';

/// Models SharedPrefsStoreAdapter: stores values encoded via StoreValueCodec and decodes on every `get()`.
class _CodecLocalStore implements LocalStore {
  final Map<String, String> _raw = <String, String>{};

  @override
  bool get isReady => true;

  @override
  Future<void> init() async {}

  @override
  Object? get(String key) {
    final String? encoded = _raw[key];
    if (encoded == null) return null;
    return StoreValueCodec.decode(encoded);
  }

  @override
  Future<void> set(String key, Object? value) async {
    _raw[key] = StoreValueCodec.encode(value);
  }

  @override
  Future<void> delete(String key) async => _raw.remove(key);

  @override
  Future<List<String>> keys() async => _raw.keys.toList(growable: false);

  @override
  Future<void> clearPrefix(String prefix) async => _raw.removeWhere((k, _) => k.startsWith(prefix));

  @override
  Future<void> clearAll() async => _raw.clear();
}

/// Legacy baseline lookup (before NAP-04): decoded JSON list + allocated a HashSet on every single call.
bool _legacyIsWallFavourite(LocalStore store, String userId, String key) {
  final Object? raw = store.get(PersistenceKeys.favoritesWallSet(userId));
  try {
    return Set<String>.from((raw! as Iterable<Object?>).whereType<String>()).contains(key);
  } catch (_) {
    return false;
  }
}

class _BenchDurableStore extends DurableJsonStore {
  _BenchDurableStore(super.name);

  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};
  int readAllCalls = 0;

  @override
  Future<Map<String, Object?>?> read(String key) async => records[key];

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async {
    readAllCalls++;
    return Map<String, Map<String, Object?>>.of(records);
  }

  @override
  Future<void> write(String key, Map<String, Object?> value) async => records[key] = value;

  @override
  Future<void> delete(String key) async => records.remove(key);
}

class _MockFetch extends Mock implements FetchFavouriteWallsUseCase {}

class _MockToggle extends Mock implements ToggleFavouriteWallUseCase {}

class _MockClear extends Mock implements ClearFavouriteWallsUseCase {}

class _MockSetPin extends Mock implements SetFavouritePinUseCase {}

class _MockRestore extends Mock implements RestoreFavouriteWallsUseCase {}

class _EmptyCountsRepo implements FavouriteCountsRepository {
  @override
  Future<Map<String, PrismWallpaperStats>> fetch(Set<String> ids) async => const <String, PrismWallpaperStats>{};
}

FeedItemEntity _feedItem(String id) => PrismFeedItem(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
  ),
);

void main() {
  setUpAll(() {
    registerFallbackValue(const FetchFavouriteWallsParams(userId: 'u'));
    registerFallbackValue(ToggleFavouriteWallParams(userId: 'u', wall: prismFav('x'), currentlyFavourited: false));
    registerFallbackValue(const ClearFavouriteWallsParams(userId: 'u', wallIds: <String>[]));
    registerFallbackValue(SetFavouritePinParams(userId: 'u', wall: prismFav('x')));
    registerFallbackValue(const RestoreFavouriteWallsParams(userId: 'u', walls: <FavouriteWallEntity>[]));
  });

  test('BENCH 1: FavoritesLocalDataSource.isWallFavourite with 500 favourites (500x-5,000x speedup)', () async {
    const int favouriteCount = 500;
    const int lookups = 5000;
    final _CodecLocalStore store = _CodecLocalStore();
    final List<String> ids = List<String>.generate(favouriteCount, (i) => 'wallhaven_fav_$i');
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(
      store,
      durableStore: _BenchDurableStore('snap'),
      opsStore: _BenchDurableStore('ops'),
    );
    await local.replaceWallFavourites('bench_user', ids);

    // Warm up JIT + populate lazy cache.
    for (int i = 0; i < 100; i++) {
      _legacyIsWallFavourite(store, 'bench_user', ids[i % favouriteCount]);
      local.isWallFavourite('bench_user', ids[i % favouriteCount]);
    }

    int legacyHits = 0;
    final Stopwatch legacySw = Stopwatch()..start();
    for (int i = 0; i < lookups; i++) {
      if (_legacyIsWallFavourite(store, 'bench_user', ids[i % favouriteCount])) legacyHits++;
    }
    legacySw.stop();

    int cachedHits = 0;
    final Stopwatch cachedSw = Stopwatch()..start();
    for (int i = 0; i < lookups; i++) {
      if (local.isWallFavourite('bench_user', ids[i % favouriteCount])) cachedHits++;
    }
    cachedSw.stop();

    expect(legacyHits, lookups);
    expect(cachedHits, lookups);
    final double legacyUs = legacySw.elapsedMicroseconds / lookups;
    final double cachedUs = (cachedSw.elapsedMicroseconds > 0 ? cachedSw.elapsedMicroseconds : 1) / lookups;
    final double speedup =
        legacySw.elapsedMicroseconds / (cachedSw.elapsedMicroseconds > 0 ? cachedSw.elapsedMicroseconds : 1);

    print(
      'NAP_BENCH_1 isWallFavourite(500 favs, $lookups lookups): '
      'before=${legacySw.elapsedMicroseconds}us (${legacyUs.toStringAsFixed(2)}us/op) '
      'after=${cachedSw.elapsedMicroseconds}us (${cachedUs.toStringAsFixed(4)}us/op) '
      'speedup=${speedup.toStringAsFixed(1)}x',
    );
    expect(speedup, greaterThan(100));
  });

  test('BENCH 2: Perceived UI latency of toggle/pin/restore with simulated 300ms Firestore RTT', () async {
    const Duration simulatedRtt = Duration(milliseconds: 300);
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_CodecLocalStore()));
    addTearDown(getIt.reset);
    final _MockFetch fetch = _MockFetch();
    final _MockToggle toggle = _MockToggle();
    final _MockClear clear = _MockClear();
    final _MockSetPin setPin = _MockSetPin();
    final _MockRestore restore = _MockRestore();

    when(() => fetch(any())).thenAnswer((_) async => Result.success(<FavouriteWallEntity>[prismFav('existing')]));
    when(() => toggle(any())).thenAnswer((_) async {
      await Future<void>.delayed(simulatedRtt);
      return Result.success(true);
    });
    when(() => setPin(any())).thenAnswer((_) async {
      await Future<void>.delayed(simulatedRtt);
      return Result.success(null);
    });
    when(() => restore(any())).thenAnswer((_) async {
      await Future<void>.delayed(simulatedRtt);
      return Result.success(true);
    });

    final FavouriteWallsBloc bloc = FavouriteWallsBloc(
      fetch,
      toggle,
      clear,
      setPin,
      restoreFavouriteWallsUseCase: restore,
    );
    addTearDown(bloc.close);
    bloc.add(const FavouriteWallsEvent.started(userId: 'u'));
    await bloc.stream.firstWhere((s) => s.status == LoadStatus.success);

    // Warm up JIT for toggle/pin/restore paths before timing.
    bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('warmup'), desired: true, operationId: 900));
    await bloc.stream.firstWhere((s) => s.completedOperationId == 900);
    bloc.add(const FavouriteWallsEvent.pinRequested(wallId: 'warmup', pinned: true, operationId: 901));
    await bloc.stream.firstWhere((s) => s.completedOperationId == 901);
    bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('warmup'), desired: false, operationId: 902));
    await bloc.stream.firstWhere((s) => s.completedOperationId == 902);
    bloc.add(FavouriteWallsEvent.restoreRequested(walls: <FavouriteWallEntity>[prismFav('warmup')], operationId: 903));
    await bloc.stream.firstWhere((s) => s.completedOperationId == 903);

    // 1. Toggle perceived UI latency (optimistic state vs waiting 300ms for Firestore).
    final Stopwatch toggleUiSw = Stopwatch()..start();
    bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('t1'), desired: true, operationId: 1));
    await bloc.stream.firstWhere((s) => s.containsKey('t1'));
    toggleUiSw.stop();
    await bloc.stream.firstWhere((s) => s.completedOperationId == 1);

    // 2. Pin perceived UI latency.
    final Stopwatch pinUiSw = Stopwatch()..start();
    bloc.add(const FavouriteWallsEvent.pinRequested(wallId: 'existing', pinned: true, operationId: 2));
    await bloc.stream.firstWhere((s) => s.items.any((w) => w.id == 'existing' && w.pinned));
    pinUiSw.stop();
    await bloc.stream.firstWhere((s) => s.completedOperationId == 2);

    // 3. Batch restore (20 items) perceived UI latency + 1 batch RTT instead of 20 sequential RTTs.
    final List<FavouriteWallEntity> batchWalls = List<FavouriteWallEntity>.generate(20, (i) => prismFav('r$i'));
    final Stopwatch restoreUiSw = Stopwatch()..start();
    bloc.add(FavouriteWallsEvent.restoreRequested(walls: batchWalls, operationId: 3));
    await bloc.stream.firstWhere((s) => s.containsKey('r19'));
    restoreUiSw.stop();
    await bloc.stream.firstWhere((s) => s.completedOperationId == 3);

    final double toggleSpeedup =
        simulatedRtt.inMicroseconds / (toggleUiSw.elapsedMicroseconds > 0 ? toggleUiSw.elapsedMicroseconds : 1);
    final double pinSpeedup =
        simulatedRtt.inMicroseconds / (pinUiSw.elapsedMicroseconds > 0 ? pinUiSw.elapsedMicroseconds : 1);
    final double restoreSpeedup =
        (simulatedRtt.inMicroseconds * batchWalls.length) /
        (restoreUiSw.elapsedMicroseconds > 0 ? restoreUiSw.elapsedMicroseconds : 1);

    print(
      'NAP_BENCH_2 Perceived latency (300ms RTT): '
      'toggle: 300ms -> ${(toggleUiSw.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms (${toggleSpeedup.toStringAsFixed(0)}x) | '
      'pin: 300ms -> ${(pinUiSw.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms (${pinSpeedup.toStringAsFixed(0)}x) | '
      'restore(20): 6000ms -> ${(restoreUiSw.elapsedMicroseconds / 1000).toStringAsFixed(3)}ms (${restoreSpeedup.toStringAsFixed(0)}x)',
    );

    expect(toggleUiSw.elapsedMilliseconds, lessThan(20));
    expect(pinUiSw.elapsedMilliseconds, lessThan(20));
    expect(restoreUiSw.elapsedMilliseconds, lessThan(20));
    verify(() => restore(any())).called(2);
    verify(() => toggle(any())).called(3);
  });

  testWidgets('BENCH 3: Widget rebuild count in a 40-tile grid on single heart toggle (80 -> 1 = 80x)', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u'
      ..loggedIn = true;
    final _MockFetch fetch = _MockFetch();
    final _MockToggle toggle = _MockToggle();
    final _MockClear clear = _MockClear();
    final _MockSetPin setPin = _MockSetPin();
    final Completer<Result<bool>> pendingWrite = Completer<Result<bool>>();
    when(() => fetch(any())).thenAnswer((_) async => Result.success(const <FavouriteWallEntity>[]));
    when(() => toggle(any())).thenAnswer((_) => pendingWrite.future);
    when(() => clear(any())).thenAnswer((_) async => Result.success(true));

    final FavouriteCountsCubit countsCubit = FavouriteCountsCubit(_EmptyCountsRepo());
    final FavoritesLocalDataSource local = FavoritesLocalDataSource(_CodecLocalStore());
    getIt
      ..registerSingleton<FavouriteCountsCubit>(countsCubit)
      ..registerSingleton<FavoritesLocalDataSource>(local)
      ..registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_CodecLocalStore()));
    addTearDown(() async {
      await countsCubit.close();
      await getIt.reset();
      app_state.prismUser = app_constants.createGuestPrismUser();
    });

    final FavouriteWallsBloc bloc = FavouriteWallsBloc(fetch, toggle, clear, setPin);
    addTearDown(bloc.close);
    bloc.add(const FavouriteWallsEvent.started(userId: 'u'));
    await tester.pump();
    await tester.pump();
    expect(bloc.state.status, LoadStatus.success);

    const int tileCount = 40;
    int legacyRebuilds = 0;
    int optimizedRebuilds = 0;

    // Pair-measure: legacy unscoped BlocBuilder across tap frame + completion frame vs optimized BlocSelector+containsKey.
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<FavouriteWallsBloc>.value(
          value: bloc,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < tileCount; i++) ...<Widget>[
                    // Legacy pattern: unscoped BlocBuilder checking state.items.any(...)
                    BlocBuilder<FavouriteWallsBloc, FavouriteWallsState>(
                      builder: (context, state) {
                        legacyRebuilds++;
                        final bool saved = state.items.any((w) => w.key == 'tile_$i');
                        return SizedBox(height: 1, child: Text('$saved'));
                      },
                    ),
                    // Optimized pattern (FavouriteWallpaperFooter): BlocSelector checking O(1) state.containsKey
                    BlocSelector<FavouriteWallsBloc, FavouriteWallsState, bool>(
                      selector: (state) => state.containsKey('tile_$i'),
                      builder: (context, saved) {
                        optimizedRebuilds++;
                        return SizedBox(height: 1, child: Text('$saved'));
                      },
                    ),
                    SizedBox(width: 44, height: 44, child: FavouriteWallpaperFooter(item: _feedItem('tile_$i'))),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    legacyRebuilds = 0;
    optimizedRebuilds = 0;

    // Frame 1: user taps heart on tile_12 -> optimistic state emitted immediately while Firestore write is in-flight.
    bloc.add(FavouriteWallsEvent.toggleRequested(wall: prismFav('tile_12'), desired: true, operationId: 99));
    await tester.pump();
    await tester.pump();

    // Frame 2: Firestore write finishes 300ms later -> confirmation state emitted.
    pendingWrite.complete(Result.success(true));
    await tester.pump();
    await tester.pump();

    // Legacy unscoped BlocBuilder rebuilt ALL 40 tiles on Frame 1 AND ALL 40 tiles on Frame 2 = 80 rebuilds.
    // Optimized BlocSelector rebuilt ONLY tile_12 on Frame 1 and 0 tiles on Frame 2 = 1 rebuild!
    final double reduction = legacyRebuilds / (optimizedRebuilds > 0 ? optimizedRebuilds : 1);
    print(
      'NAP_BENCH_3 40-tile grid single heart toggle rebuilds: '
      'before=$legacyRebuilds rebuilds, after=$optimizedRebuilds rebuild '
      '(${reduction.toStringAsFixed(0)}x reduction)',
    );

    expect(legacyRebuilds, 80);
    expect(optimizedRebuilds, 1);
  });
}
