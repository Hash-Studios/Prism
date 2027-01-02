import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

@immutable
class SetupsListState {
  const SetupsListState({
    this.platform,
    this.facet,
    this.sort = SetupSort.newest,
    this.setups,
    this.cursor,
    this.loadingMore = false,
    this.failed = false,
  });

  final SetupPlatform? platform;
  final SetupFacet? facet;
  final SetupSort sort;

  /// Null while the first page loads, and after it failed.
  final List<HomeSetup>? setups;
  final String? cursor;
  final bool loadingMore;
  final bool failed;

  bool get hasMore => cursor != null;
}

/// A paged list of public setups. A change of filter starts it again, and a late answer for an old filter is dropped.
class SetupsListCubit extends Cubit<SetupsListState> {
  SetupsListCubit(this._repository, {SetupPlatform? platform, SetupFacet? facet, String? creatorUid})
    : _creatorUid = creatorUid,
      super(SetupsListState(platform: platform, facet: facet));

  /// Pages that hold only hidden setups are skipped. While setups are on screen, up to this many for each scroll. With
  /// nothing on screen there is nothing to scroll, so the first load reads on to a visible setup or the end.
  static const int _maxEmptyPages = 3;

  final SetupsRepository _repository;
  final String? _creatorUid;
  int _run = 0;

  Future<void> load() => _restart(state.platform, state.facet, state.sort);

  /// Pull to refresh: the old list stays on screen until the new one is there.
  Future<void> refresh() =>
      _restart(state.platform, state.facet, state.sort, keep: state.setups, keepCursor: state.cursor);

  Future<void> setPlatform(SetupPlatform? platform) => _restart(platform, state.facet, state.sort);

  Future<void> setFacet(SetupFacet? facet) => _restart(state.platform, facet, state.sort);

  Future<void> setSort(SetupSort sort) => _restart(state.platform, state.facet, sort);

  Future<void> _restart(
    SetupPlatform? platform,
    SetupFacet? facet,
    SetupSort sort, {
    List<HomeSetup>? keep,
    String? keepCursor,
  }) async {
    final int run = ++_run;
    emit(SetupsListState(platform: platform, facet: facet, sort: sort, setups: keep));
    try {
      final SetupsPage page = await _page(null, run: run, platform: platform, facet: facet, sort: sort);
      if (isClosed || run != _run) return;
      emit(SetupsListState(platform: platform, facet: facet, sort: sort, setups: page.setups, cursor: page.cursor));
    } catch (error, stackTrace) {
      logger.w('[Setups] list failed', error: error, stackTrace: stackTrace);
      if (isClosed || run != _run) return;
      emit(
        SetupsListState(platform: platform, facet: facet, sort: sort, setups: keep, cursor: keepCursor, failed: true),
      );
    }
  }

  Future<void> loadMore() async {
    final SetupsListState at = state;
    final List<HomeSetup>? shown = at.setups;
    if (shown == null || !at.hasMore || at.loadingMore) return;
    final int run = _run;
    SetupsListState next(List<HomeSetup> setups, String? cursor, {bool loadingMore = false}) => SetupsListState(
      platform: at.platform,
      facet: at.facet,
      sort: at.sort,
      setups: setups,
      cursor: cursor,
      loadingMore: loadingMore,
    );
    emit(next(shown, at.cursor, loadingMore: true));
    try {
      final SetupsPage page = await _page(at.cursor, run: run, platform: at.platform, facet: at.facet, sort: at.sort);
      if (isClosed || run != _run) return;
      final Set<String> ids = <String>{for (final HomeSetup setup in shown) setup.id};
      emit(next(<HomeSetup>[...shown, ...page.setups.where((HomeSetup s) => ids.add(s.id))], page.cursor));
    } catch (error, stackTrace) {
      logger.w('[Setups] next page failed', error: error, stackTrace: stackTrace);
      if (isClosed || run != _run) return;
      emit(next(shown, at.cursor));
    }
  }

  Future<SetupsPage> _page(
    String? cursor, {
    required int run,
    required SetupPlatform? platform,
    required SetupFacet? facet,
    required SetupSort sort,
  }) async {
    SetupsPage page = (setups: const <HomeSetup>[], cursor: cursor);
    for (int i = 0; cursor == null || i < _maxEmptyPages; i++) {
      if (isClosed || run != _run) return page;
      page = await _repository.list(
        facet: facet,
        platform: platform,
        creatorUid: _creatorUid,
        sort: sort,
        cursor: page.cursor,
      );
      if (page.setups.isNotEmpty || page.cursor == null) break;
    }
    return page;
  }
}
