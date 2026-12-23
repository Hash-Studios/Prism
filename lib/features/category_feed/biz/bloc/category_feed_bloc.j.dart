import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/category_feed/domain/entities/category_entity.dart';
import 'package:Prism/features/category_feed/domain/entities/category_feed_page.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/domain/usecases/category_feed_usecases.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'category_feed_event.j.dart';
part 'category_feed_state.j.dart';
part 'category_feed_bloc.j.freezed.dart';

@injectable
class CategoryFeedBloc extends Bloc<CategoryFeedEvent, CategoryFeedState> {
  CategoryFeedBloc(this._loadCategoriesUseCase, this._fetchCategoryFeedUseCase, this._userBlockRepository)
    : super(CategoryFeedState.initial()) {
    on<_Started>(_onStarted);
    on<_CategorySelected>(_onCategorySelected);
    on<_FetchMoreRequested>(_onFetchMoreRequested);
    on<_RefreshRequested>(_onRefreshRequested);
    on<_BlockedCreatorsChanged>(_onBlockedCreatorsChanged);
    // Blocking a creator removes their walls from the home feed at once (App Review 1.2).
    _blockListUnknown = _userBlockRepository.blockedCreators is UnknownBlockedCreators;
    _blockedCreatorsSub = _userBlockRepository.watchBlockedCreators().skip(1).listen((blocked) {
      if (blocked is UnknownBlockedCreators) _blockListUnknown = true;
      add(const CategoryFeedEvent.blockedCreatorsChanged());
    });
  }

  final LoadCategoriesUseCase _loadCategoriesUseCase;
  final FetchCategoryFeedUseCase _fetchCategoryFeedUseCase;
  final UserBlockRepository _userBlockRepository;
  StreamSubscription<BlockedCreators>? _blockedCreatorsSub;
  bool _blockListUnknown = true;
  bool _blockRecoveryDuringLoad = false;
  int _generation = 0;

  static const int _maxEmptyPages = 5;

  Future<void> _onBlockedCreatorsChanged(_BlockedCreatorsChanged event, Emitter<CategoryFeedState> emit) async {
    final BlockedCreators current = _userBlockRepository.blockedCreators;
    if (current is UnknownBlockedCreators) {
      _blockListUnknown = true;
      final filtered = BlockedCreatorsFilter.filterFeedItems(state.items, const UnknownBlockedCreators());
      if (filtered.length != state.items.length) emit(state.copyWith(items: filtered));
      return;
    }
    final bool recovered = _blockListUnknown;
    _blockListUnknown = false;
    final KnownBlockedCreators known = current as KnownBlockedCreators;
    if (known.uids.isNotEmpty) {
      final filtered = BlockedCreatorsFilter.filterFeedItems(state.items, known);
      if (filtered.length != state.items.length) emit(state.copyWith(items: filtered));
    }
    final CategoryEntity? selected = state.selectedCategory;
    if (recovered && selected != null) {
      if (state.status == LoadStatus.loading || state.isFetchingMore) {
        _blockRecoveryDuringLoad = true;
        return;
      }
      _blockRecoveryDuringLoad = false;
      await _selectCategory(selected, emit, preferCache: false);
    }
  }

  @override
  Future<void> close() {
    unawaited(_blockedCreatorsSub?.cancel());
    return super.close();
  }

  Future<void> _onStarted(_Started event, Emitter<CategoryFeedState> emit) async {
    final categoriesResult = await _loadCategoriesUseCase(const NoParams());
    categoriesResult.fold(
      onSuccess: (categories) => emit(state.copyWith(categories: categories)),
      onFailure: (failure) => emit(state.copyWith(status: LoadStatus.failure, failure: failure)),
    );
  }

  Future<void> _onCategorySelected(_CategorySelected event, Emitter<CategoryFeedState> emit) =>
      _selectCategory(event.category, emit, preferCache: true);

  Future<void> _selectCategory(
    CategoryEntity category,
    Emitter<CategoryFeedState> emit, {
    required bool preferCache,
  }) async {
    final int generation = ++_generation;
    final CategoryEntity? previous = state.selectedCategory;
    final bool sameCategory = previous != null && previous.name == category.name && previous.source == category.source;
    emit(
      state.copyWith(
        status: LoadStatus.loading,
        actionStatus: ActionStatus.inProgress,
        isFetchingMore: false,
        selectedCategory: category,
        items: sameCategory ? state.items : const <FeedItemEntity>[],
        hasMore: sameCategory && state.hasMore,
        failure: null,
      ),
    );

    final Stopwatch stopwatch = Stopwatch()..start();
    final result = await _fetchPage(category, refresh: true, preferCache: preferCache, generation: generation);
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    if (generation != _generation || emit.isDone) return;

    result.fold(
      onSuccess: (page) {
        final List<FeedItemEntity> visible = distinctWalls(
          BlockedCreatorsFilter.filterFeedItems(page.items, _userBlockRepository.blockedCreators),
        );
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            items: visible,
            hasMore: page.hasMore,
            isFetchingMore: false,
            failure: null,
          ),
        );
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: _surfaceForSource(category.source),
              result: visible.isEmpty ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: loadMs,
              sourceContext: preferCache ? 'category_feed_selected' : 'category_feed_refresh',
              itemCount: visible.length,
              fromCache: page.fromCache,
              isStale: page.isStale,
              provider: category.source.name,
            ),
          ),
        );
      },
      onFailure: (failure) {
        emit(
          state.copyWith(
            status: LoadStatus.failure,
            actionStatus: ActionStatus.failure,
            isFetchingMore: false,
            failure: failure,
          ),
        );
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: _surfaceForSource(category.source),
              result: EventResultValue.failure,
              loadTimeMs: loadMs,
              sourceContext: preferCache ? 'category_feed_selected' : 'category_feed_refresh',
              reason: AnalyticsReasonValue.error,
              errorCode: failure.code,
              provider: category.source.name,
            ),
          ),
        );
      },
    );
    await _reloadAfterBlockRecoveryDuringLoad(emit);
  }

  Future<void> _onFetchMoreRequested(_FetchMoreRequested event, Emitter<CategoryFeedState> emit) async {
    if (state.isFetchingMore ||
        state.status == LoadStatus.loading ||
        !state.hasMore ||
        state.selectedCategory == null) {
      return;
    }

    final CategoryEntity selected = state.selectedCategory!;
    final int generation = _generation;
    emit(state.copyWith(isFetchingMore: true, actionStatus: ActionStatus.inProgress));

    final Stopwatch stopwatch = Stopwatch()..start();
    final result = await _fetchPage(selected, refresh: false, generation: generation);
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    if (generation != _generation || emit.isDone) return;

    result.fold(
      onSuccess: (page) {
        final uniqueById = distinctWalls([
          ...state.items,
          ...BlockedCreatorsFilter.filterFeedItems(page.items, _userBlockRepository.blockedCreators),
        ]);
        final int added = math.max(0, uniqueById.length - state.items.length);

        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            items: uniqueById,
            hasMore: page.hasMore,
            isFetchingMore: false,
            failure: null,
          ),
        );
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: _surfaceForSource(selected.source),
              result: added == 0 ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: loadMs,
              sourceContext: 'category_feed_more',
              itemCount: added,
              fromCache: page.fromCache,
              isStale: page.isStale,
              provider: selected.source.name,
            ),
          ),
        );
      },
      onFailure: (failure) {
        emit(state.copyWith(actionStatus: ActionStatus.failure, isFetchingMore: false, failure: failure));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: _surfaceForSource(selected.source),
              result: EventResultValue.failure,
              loadTimeMs: loadMs,
              sourceContext: 'category_feed_more',
              reason: AnalyticsReasonValue.error,
              errorCode: failure.code,
              provider: selected.source.name,
            ),
          ),
        );
      },
    );
    await _reloadAfterBlockRecoveryDuringLoad(emit);
  }

  Future<void> _reloadAfterBlockRecoveryDuringLoad(Emitter<CategoryFeedState> emit) async {
    if (!_blockRecoveryDuringLoad || _blockListUnknown) return;
    _blockRecoveryDuringLoad = false;
    final CategoryEntity? selected = state.selectedCategory;
    if (selected != null) {
      await _selectCategory(selected, emit, preferCache: false);
    }
  }

  /// Hidden AI or anime walls can empty a whole page, so an empty page with more behind it fetches the next one.
  /// It stops after [_maxEmptyPages] empty pages in a row.
  Future<Result<CategoryFeedPage>> _fetchPage(
    CategoryEntity category, {
    required bool refresh,
    required int generation,
    bool preferCache = false,
  }) async {
    Result<CategoryFeedPage> result = await _fetchCategoryFeedUseCase(
      FetchCategoryFeedParams(category: category, refresh: refresh, preferCache: preferCache),
    );
    for (int empty = 1; empty < _maxEmptyPages; empty++) {
      final CategoryFeedPage? page = result.data;
      if (page == null || page.items.isNotEmpty || !page.hasMore || generation != _generation || isClosed) break;
      result = await _fetchCategoryFeedUseCase(FetchCategoryFeedParams(category: category, refresh: false));
    }
    return result;
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<CategoryFeedState> emit) async {
    final selected = state.selectedCategory;
    if (selected == null) {
      return;
    }
    await _selectCategory(selected, emit, preferCache: false);
  }

  AnalyticsSurfaceValue _surfaceForSource(WallpaperSource source) => switch (source) {
    WallpaperSource.wallhaven => AnalyticsSurfaceValue.homeWallhavenGrid,
    WallpaperSource.pexels => AnalyticsSurfaceValue.homePexelsGrid,
    _ => AnalyticsSurfaceValue.homeWallpaperGrid,
  };
}
