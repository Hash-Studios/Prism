import 'dart:async';
import 'dart:io';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/streak/bloc/streak_shop_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPrismWallpaperRepository extends Mock implements PrismWallpaperRepository {}

PrismWallpaper _streakWall(String id) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    fullUrl: 'https://example.com/$id.jpg',
    thumbnailUrl: 'https://example.com/$id-thumb.jpg',
  ),
  isStreakExclusive: true,
  requiredStreakDays: 7,
  streakShopCoinCost: 100,
);

void main() {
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
    await Future<void>.delayed(const Duration(milliseconds: 50));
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
}
