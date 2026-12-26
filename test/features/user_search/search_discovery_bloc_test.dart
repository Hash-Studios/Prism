import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/data/prism_wall_search.dart';
import 'package:Prism/features/user_search/biz/bloc/search_discovery_bloc.j.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockWallhaven extends Mock implements WallhavenWallpaperRepository {}

class _MockSearch extends Mock implements PrismWallSearch {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const PrismWallpaper live = PrismWallpaper(
    core: WallpaperCore(id: 'l1', source: WallpaperSource.prism, fullUrl: 'https://p/l1.jpg', thumbnailUrl: ''),
  );
  late _MockWallhaven wallhaven;
  late Completer<List<PrismWallpaper>> liveWalls;
  late _MockSearch search;
  late SearchDiscoveryBloc bloc;

  setUp(() {
    wallhaven = _MockWallhaven();
    liveWalls = Completer<List<PrismWallpaper>>();
    search = _MockSearch();
    when(
      () => search.search(
        any(),
        limit: any(named: 'limit'),
        kinds: any(named: 'kinds'),
      ),
    ).thenAnswer((_) => liveWalls.future);
    bloc = SearchDiscoveryBloc(wallhaven, search);
    addTearDown(() => bloc.close());
  });

  test('the trending walls show before the live wallpapers answer', () async {
    when(
      () => wallhaven.fetchToplist(forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => Result.success(const <WallhavenWallpaper>[]));
    bloc.add(const SearchDiscoveryEvent.fetchRequested());
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.hasLiveWalls, isFalse);

    liveWalls.complete(const <PrismWallpaper>[live]);
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.hasLiveWalls, isTrue);
  });

  test('a failed trending load still shows the live wallpapers row', () async {
    when(
      () => wallhaven.fetchToplist(forceRefresh: any(named: 'forceRefresh')),
    ).thenAnswer((_) async => Result.error<List<WallhavenWallpaper>>(const ServerFailure('x')));
    bloc.add(const SearchDiscoveryEvent.fetchRequested());
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.failure);
    liveWalls.complete(const <PrismWallpaper>[live]);
    await pumpEventQueue();
    expect(bloc.state.hasLiveWalls, isTrue);
  });

  test('a slow live wallpapers answer does not undo a retry that already worked', () async {
    when(
      () => wallhaven.fetchToplist(forceRefresh: false),
    ).thenAnswer((_) async => Result.error<List<WallhavenWallpaper>>(const ServerFailure('x')));
    when(
      () => wallhaven.fetchToplist(forceRefresh: true),
    ).thenAnswer((_) async => Result.success(const <WallhavenWallpaper>[]));
    bloc.add(const SearchDiscoveryEvent.fetchRequested());
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.failure);

    when(
      () => search.search(
        any(),
        limit: any(named: 'limit'),
        kinds: any(named: 'kinds'),
      ),
    ).thenAnswer((_) async => const <PrismWallpaper>[live]);
    bloc.add(const SearchDiscoveryEvent.refreshRequested());
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);

    liveWalls.complete(const <PrismWallpaper>[live]);
    await pumpEventQueue();
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.failure, isNull);
    expect(bloc.state.hasLiveWalls, isTrue);
  });
}
