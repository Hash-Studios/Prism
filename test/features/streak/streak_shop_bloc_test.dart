import 'dart:async';
import 'dart:io';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/streak/bloc/streak_shop_bloc.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_user_block_repository.dart';
import '../../support/wait_until.dart';

class _MockPrismWallpaperRepository extends Mock implements PrismWallpaperRepository {}

PrismWallpaper _streakWall(String id, {String? creator}) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    authorUid: creator,
    fullUrl: 'https://example.com/$id.jpg',
    thumbnailUrl: 'https://example.com/$id-thumb.jpg',
  ),
  isStreakExclusive: true,
  requiredStreakDays: 7,
  streakShopCoinCost: 100,
);

void main() {
  for (final bool unknown in <bool>[false, true]) {
    test('offline rewards do not paint hidden saved walls (unknown: $unknown)', () async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-shop-blocks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      getIt.registerSingleton<UserBlockRepository>(blocks);
      addTearDown(() => getIt.unregister<UserBlockRepository>());
      final store = DurableJsonStore('streak_shop', directory: dir);
      final repo = _MockPrismWallpaperRepository();
      when(() => repo.fetchStreakShopWallpapers()).thenAnswer(
        (_) async => Result.success(<PrismWallpaper>[
          _streakWall('blocked', creator: 'creator'),
          _streakWall('visible', creator: 'other'),
        ]),
      );
      final first = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
      await first.stream.firstWhere((s) => s.status == StreakShopStatus.success);
      await first.close();

      if (unknown) {
        blocks.emitUnknown();
      } else {
        blocks.completeInitial(<String>{'creator'});
      }
      final refreshing = Completer<void>();
      final pending = Completer<Result<List<PrismWallpaper>>>();
      when(() => repo.fetchStreakShopWallpapers()).thenAnswer((_) {
        refreshing.complete();
        return pending.future;
      });
      final second = StreakShopBloc(repo, store: store);
      addTearDown(second.close);
      second.add(const StreakShopLoaded());
      await refreshing.future;
      final before = second.state.items.map((w) => w.id).toList();
      pending.complete(Result.error(const ServerFailure('offline')));
      await pumpEventQueue();
      final after = second.state.items.map((w) => w.id).toList();
      final expected = unknown ? <String>[] : <String>['visible'];
      expect(before, expected);
      expect(after, expected);
    });
  }

  test('an already painted saved wall disappears when its creator is blocked', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-shop-active-block');
    addTearDown(() => dir.deleteSync(recursive: true));
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    getIt.registerSingleton<UserBlockRepository>(blocks);
    addTearDown(() => getIt.unregister<UserBlockRepository>());
    final store = DurableJsonStore('streak_shop', directory: dir);
    final repo = _MockPrismWallpaperRepository();
    when(
      () => repo.fetchStreakShopWallpapers(),
    ).thenAnswer((_) async => Result.success(<PrismWallpaper>[_streakWall('a', creator: 'creator')]));
    final first = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
    await first.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    await first.close();

    when(() => repo.fetchStreakShopWallpapers()).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
    final second = StreakShopBloc(repo, store: store);
    addTearDown(second.close);
    second.add(const StreakShopLoaded());
    expect((await second.stream.firstWhere((s) => s.status == StreakShopStatus.success)).items.single.id, 'a');
    blocks.completeInitial(<String>{'creator'});
    await pumpEventQueue();

    expect(second.state.items, isEmpty);
  });

  test('unblocking restores saved walls alongside walls that stayed visible, without reloading', () async {
    final dir = Directory.systemTemp.createTempSync('prism-shop-unblock');
    addTearDown(() => dir.deleteSync(recursive: true));
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{'always-hidden'});
    getIt.registerSingleton<UserBlockRepository>(blocks);
    addTearDown(() => getIt.unregister<UserBlockRepository>());
    final store = DurableJsonStore('streak_shop', directory: dir);
    final repo = _MockPrismWallpaperRepository();
    when(() => repo.fetchStreakShopWallpapers()).thenAnswer(
      (_) async => Result.success(<PrismWallpaper>[
        _streakWall('a', creator: 'creator'),
        _streakWall('b', creator: 'other'),
        _streakWall('c', creator: 'always-hidden'),
      ]),
    );
    final first = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
    await first.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    await first.close();

    when(() => repo.fetchStreakShopWallpapers()).thenAnswer((_) async => Result.error(const ServerFailure('offline')));
    final bloc = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
    addTearDown(bloc.close);
    final loaded = await bloc.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    expect(loaded.items.map((w) => w.id), ['a', 'b']);

    blocks.completeInitial(<String>{'creator', 'always-hidden'});
    await waitUntil(() => bloc.state.items.length == 1);
    expect(bloc.state.items.map((w) => w.id), ['b']);

    blocks.completeInitial(<String>{'always-hidden'});
    await waitUntil(() => bloc.state.items.length == 2);
    expect(bloc.state.items.map((w) => w.id), ['a', 'b']);
    verify(() => repo.fetchStreakShopWallpapers()).called(2);
  });

  test('paints cached streak shop walls immediately from disk and preserves them on offline failure', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-streak-shop-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('streak_shop', directory: dir);

    final _MockPrismWallpaperRepository onlineRepo = _MockPrismWallpaperRepository();
    when(
      () => onlineRepo.fetchStreakShopWallpapers(),
    ).thenAnswer((_) async => Result.success(<PrismWallpaper>[_streakWall('S1')]));
    final StreakShopBloc firstBloc = StreakShopBloc(onlineRepo, store: store);
    firstBloc.add(const StreakShopLoaded());
    await firstBloc.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    await firstBloc.close();

    final Completer<Result<List<PrismWallpaper>>> pending = Completer<Result<List<PrismWallpaper>>>();
    final _MockPrismWallpaperRepository offlineRepo = _MockPrismWallpaperRepository();
    when(() => offlineRepo.fetchStreakShopWallpapers()).thenAnswer((_) => pending.future);

    final StreakShopBloc secondBloc = StreakShopBloc(offlineRepo, store: store);
    addTearDown(secondBloc.close);
    secondBloc.add(const StreakShopLoaded());
    final StreakShopState cachedState = await secondBloc.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    expect(cachedState.items.single.id, 'S1');

    pending.complete(Result.error(const ServerFailure('offline')));
    await pumpEventQueue();
    expect(secondBloc.state.status, StreakShopStatus.success);
    expect(secondBloc.state.items.single.id, 'S1');
  });

  test('saved rewards paint offline when the block list loads after the page opens', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-shop-start');
    addTearDown(() => dir.deleteSync(recursive: true));
    final blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    getIt.registerSingleton<UserBlockRepository>(blocks);
    addTearDown(() => getIt.unregister<UserBlockRepository>());
    final store = DurableJsonStore('streak_shop', directory: dir);
    final repo = _MockPrismWallpaperRepository();
    when(
      () => repo.fetchStreakShopWallpapers(),
    ).thenAnswer((_) async => Result.success(<PrismWallpaper>[_streakWall('a', creator: 'creator')]));
    final first = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
    await first.stream.firstWhere((s) => s.status == StreakShopStatus.success);
    await first.close();

    blocks.emitUnknown();
    final pending = Completer<Result<List<PrismWallpaper>>>();
    when(() => repo.fetchStreakShopWallpapers()).thenAnswer((_) => pending.future);
    final second = StreakShopBloc(repo, store: store)..add(const StreakShopLoaded());
    addTearDown(second.close);
    await second.stream.firstWhere((s) => s.status == StreakShopStatus.loading);
    blocks.completeInitial(<String>{});
    await waitUntil(() => second.state.items.isNotEmpty);
    expect(second.state.items.map((w) => w.id), <String>['a']);

    pending.complete(Result.error(const ServerFailure('offline')));
    await pumpEventQueue();
    expect(second.state.status, StreakShopStatus.success);
    expect(second.state.items.map((w) => w.id), <String>['a']);
  });
}
