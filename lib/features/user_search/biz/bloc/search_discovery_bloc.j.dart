import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/data/prism_wall_search.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'search_discovery_event.j.dart';
part 'search_discovery_state.j.dart';
part 'search_discovery_bloc.j.freezed.dart';

@injectable
class SearchDiscoveryBloc extends Bloc<SearchDiscoveryEvent, SearchDiscoveryState> {
  SearchDiscoveryBloc(this._wallhavenRepo, this._prismSearch) : super(SearchDiscoveryState.initial()) {
    on<_FetchRequested>(_onFetchRequested);
    on<_RefreshRequested>(_onRefreshRequested);
  }

  final WallhavenWallpaperRepository _wallhavenRepo;
  final PrismWallSearch _prismSearch;
  int _latestFetch = 0;

  Future<void> _onFetchRequested(_FetchRequested event, Emitter<SearchDiscoveryState> emit) async {
    if (state.status == LoadStatus.success) return;
    await _fetch(emit, forceRefresh: false);
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<SearchDiscoveryState> emit) async {
    await _fetch(emit, forceRefresh: true);
  }

  Future<void> _fetch(Emitter<SearchDiscoveryState> emit, {required bool forceRefresh}) async {
    final int fetch = ++_latestFetch;
    emit(state.copyWith(status: LoadStatus.loading, failure: null));
    final Stopwatch stopwatch = Stopwatch()..start();
    final Future<bool> hasLiveWalls = _prismSearch
        .search('', limit: 1, kinds: const <PrismWallKind>{PrismWallKind.live})
        .then((walls) => walls.isNotEmpty);
    final result = await _wallhavenRepo.fetchToplist(forceRefresh: forceRefresh);
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    final String sourceContext = forceRefresh ? 'search_discovery_refresh' : 'search_discovery_initial';
    result.fold(
      onSuccess: (walls) {
        emit(state.copyWith(status: LoadStatus.success, trendingWalls: walls));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.searchWallpaperScreen,
              result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: loadMs,
              sourceContext: sourceContext,
              itemCount: walls.length,
              provider: 'wallhaven',
            ),
          ),
        );
      },
      onFailure: (failure) {
        emit(state.copyWith(status: LoadStatus.failure, failure: failure));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.searchWallpaperScreen,
              result: EventResultValue.failure,
              loadTimeMs: loadMs,
              sourceContext: sourceContext,
              reason: AnalyticsReasonValue.error,
              errorCode: failure.code,
              provider: 'wallhaven',
            ),
          ),
        );
      },
    );
    // The live wallpapers row is below the trending grid, so the grid does not wait for it.
    // Read [state] only after the wait, and drop the answer when a newer load started meanwhile.
    final bool live = await hasLiveWalls;
    if (fetch == _latestFetch) emit(state.copyWith(hasLiveWalls: live));
  }
}
