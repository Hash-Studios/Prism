import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'paged_feed_event.j.dart';
part 'paged_feed_state.j.dart';
part 'paged_feed_bloc.j.freezed.dart';

class _VisiblePageLoad {
  const _VisiblePageLoad({required this.result, required this.page, this.partialPage, int? requestedPage})
    : requestedPage = requestedPage ?? page;

  final Result<PersonalizedFeedPage> result;

  /// The last page that loaded, so a retry asks for the one after it.
  final int page;

  /// The last page asked for. After a failure this is the page that failed.
  final int requestedPage;
  final PersonalizedFeedPage? partialPage;
}

/// A plain paged list of wallpapers for one chip of the home feed. A subclass says where a page comes from.
abstract class PagedFeedBloc extends Bloc<PagedFeedEvent, PagedFeedState> {
  PagedFeedBloc({required this.surface, required this.sourceContext}) : super(PagedFeedState.initial()) {
    on<_Started>(_onStarted);
    on<_RefreshRequested>(_onRefreshRequested);
    on<_FetchMoreRequested>(_onFetchMoreRequested);
  }

  final AnalyticsSurfaceValue surface;
  final String sourceContext;
  int _loadVersion = 0;
  bool _isClosing = false;

  /// The list with the pages that a running load got but does not show yet. The source is past those pages, so a
  /// refresh that interrupts the load and then fails must show them.
  ({PersonalizedFeedPage list, int page})? _unshown;

  static const int _maxHiddenPages = 5;
  static const int _minVisibleItems = 12;

  /// Page [page] of the list. Page 1 is a fresh load.
  Future<Result<PersonalizedFeedPage>> loadPage(int page);

  /// Optional disk-cached page 1 shown immediately on start (SWR).
  Future<PersonalizedFeedPage?> readCachedPage() async => null;

  /// Loads page one. A saved fallback is useful only if no items are on screen.
  Future<Result<PersonalizedFeedPage>> loadFirstPage({required bool forceRefresh, required bool allowSavedFallback}) =>
      loadPage(1);

  @override
  Future<void> close() {
    _isClosing = true;
    return super.close();
  }

  bool get _hidesAi =>
      getIt.isRegistered<SettingsLocalDataSource>() && !AiContentFilter.showsAi(getIt<SettingsLocalDataSource>());

  bool _hides(FeedItemEntity item) =>
      _hidesAi &&
      AiContentFilter.hidesFeedItem(item, showAi: AiContentFilter.showsAi(getIt<SettingsLocalDataSource>()));

  List<FeedItemEntity> _uniqueItems(Iterable<FeedItemEntity> items) =>
      <String, FeedItemEntity>{for (final FeedItemEntity item in items) item.id: item}.values.toList(growable: false);

  /// The distinct walls of [items] that the user can see and that [except] does not already hold.
  int _visibleCount(List<FeedItemEntity> items, {List<FeedItemEntity> except = const <FeedItemEntity>[]}) {
    final Set<String> known = except.map((FeedItemEntity item) => item.id).toSet();
    return items.where((FeedItemEntity item) => !_hides(item) && known.add(item.id)).length;
  }

  /// Hidden AI walls can thin out or empty whole pages. While they leave fewer than [_minVisibleItems] visible walls,
  /// the request fetches the next page too, up to [_maxHiddenPages] pages. A later page that fails keeps what loaded.
  Future<_VisiblePageLoad> _loadVisiblePage(
    int first,
    int loadVersion, {
    bool forceRefresh = false,
    bool allowSavedFallback = true,
    PersonalizedFeedPage? saved,
  }) async {
    final bool hideAiAtStart = _hidesAi;
    final Result<PersonalizedFeedPage> firstResult = saved != null
        ? Result.success(saved)
        : first == 1
        ? await loadFirstPage(forceRefresh: forceRefresh, allowSavedFallback: allowSavedFallback)
        : await loadPage(first);
    final PersonalizedFeedPage? firstPage = firstResult.data;
    if (firstPage == null) return _VisiblePageLoad(result: firstResult, page: first);
    PersonalizedFeedPage merged = PersonalizedFeedPage(
      items: _uniqueItems(firstPage.items),
      hasMore: firstPage.hasMore,
      isStale: firstPage.isStale,
      fromCache: firstPage.fromCache,
    );
    int page = first;
    for (int fetched = 1; fetched < _maxHiddenPages; fetched++) {
      if (!merged.hasMore || loadVersion != _loadVersion || _isClosing) break;
      if (!hideAiAtStart || !_hidesAi || merged.items.where((item) => !_hides(item)).length >= _minVisibleItems) break;
      _unshown = (
        list: PersonalizedFeedPage(
          items: first == 1 ? merged.items : _uniqueItems(<FeedItemEntity>[...state.items, ...merged.items]),
          hasMore: merged.hasMore,
        ),
        page: page,
      );
      final Result<PersonalizedFeedPage> nextResult = await loadPage(page + 1);
      final PersonalizedFeedPage? next = nextResult.data;
      if (next == null) {
        return _VisiblePageLoad(result: nextResult, page: page, partialPage: merged, requestedPage: page + 1);
      }
      page += 1;
      merged = PersonalizedFeedPage(
        items: _uniqueItems(<FeedItemEntity>[...merged.items, ...next.items]),
        hasMore: next.hasMore,
        isStale: merged.isStale || next.isStale,
        fromCache: merged.fromCache || next.fromCache,
      );
    }
    return _VisiblePageLoad(result: Result.success<PersonalizedFeedPage>(merged), page: page, partialPage: merged);
  }

  Future<void> _onStarted(_Started event, Emitter<PagedFeedState> emit) async {
    if (state.status == LoadStatus.initial) {
      final int loadVersion = _loadVersion;
      PersonalizedFeedPage? cached;
      try {
        cached = await readCachedPage();
      } catch (_) {
        cached = null;
      }
      if (loadVersion != _loadVersion || _isClosing || emit.isDone) return;
      if (cached != null && cached.items.isNotEmpty) {
        final List<FeedItemEntity> unique = _uniqueItems(cached.items);
        final int shown = _visibleCount(unique);
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            page: 1,
            items: unique,
            hasMore: cached.hasMore,
            failure: null,
          ),
        );
        _trackLoad(
          shown == 0 ? EventResultValue.empty : EventResultValue.success,
          0,
          shown,
          page: 1,
          fromCache: true,
          isStale: cached.isStale,
        );
        if (!cached.isStale) {
          if (cached.hasMore && _hidesAi && shown < _minVisibleItems) {
            await _load(emit, saved: cached);
          }
          return;
        }
      }
      await _load(emit);
    }
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<PagedFeedState> emit) =>
      _load(emit, forceRefresh: true);

  Future<void> _load(Emitter<PagedFeedState> emit, {bool forceRefresh = false, PersonalizedFeedPage? saved}) async {
    final int loadVersion = ++_loadVersion;
    final bool hadItems = state.items.isNotEmpty;
    emit(
      state.copyWith(
        status: saved == null ? LoadStatus.loading : LoadStatus.success,
        actionStatus: ActionStatus.inProgress,
        isFetchingMore: saved != null,
        failure: null,
      ),
    );
    final Stopwatch stopwatch = Stopwatch()..start();
    final _VisiblePageLoad visiblePage = await _loadVisiblePage(
      1,
      loadVersion,
      forceRefresh: forceRefresh,
      allowSavedFallback: !hadItems,
      saved: saved,
    );
    if (loadVersion != _loadVersion || _isClosing || emit.isDone) return;
    final ({PersonalizedFeedPage list, int page})? unshown = _unshown;
    _unshown = null;
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    visiblePage.result.fold(
      onSuccess: (page) {
        final int shown = _visibleCount(page.items);
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            isFetchingMore: false,
            page: visiblePage.page,
            items: page.items,
            hasMore: page.hasMore,
            failure: null,
          ),
        );
        _trackLoad(
          shown == 0 ? EventResultValue.empty : EventResultValue.success,
          loadMs,
          shown,
          page: visiblePage.page,
          fromCache: page.fromCache,
          isStale: page.isStale,
        );
      },
      onFailure: (failure) {
        final PersonalizedFeedPage? partialPage = visiblePage.partialPage ?? unshown?.list;
        emit(
          state.copyWith(
            status: hadItems || partialPage != null ? LoadStatus.success : LoadStatus.failure,
            actionStatus: ActionStatus.failure,
            isFetchingMore: false,
            page: visiblePage.partialPage != null ? visiblePage.page : unshown?.page ?? state.page,
            items: partialPage?.items ?? state.items,
            hasMore: partialPage?.hasMore ?? state.hasMore,
            failure: failure,
          ),
        );
        _trackLoad(EventResultValue.failure, loadMs, null, page: visiblePage.requestedPage);
      },
    );
  }

  Future<void> _onFetchMoreRequested(_FetchMoreRequested event, Emitter<PagedFeedState> emit) async {
    if (state.isFetchingMore || !state.hasMore || state.status == LoadStatus.loading) {
      return;
    }
    emit(state.copyWith(isFetchingMore: true, actionStatus: ActionStatus.inProgress, failure: null));
    final int loadVersion = _loadVersion;
    final Stopwatch stopwatch = Stopwatch()..start();
    final _VisiblePageLoad visiblePage = await _loadVisiblePage(state.page + 1, loadVersion);
    if (loadVersion != _loadVersion || _isClosing || emit.isDone) return;
    _unshown = null;
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    visiblePage.result.fold(
      onSuccess: (page) {
        final int shown = _visibleCount(page.items, except: state.items);
        final List<FeedItemEntity> merged = <String, FeedItemEntity>{
          for (final FeedItemEntity item in <FeedItemEntity>[...state.items, ...page.items]) item.id: item,
        }.values.toList(growable: false);
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            isFetchingMore: false,
            page: visiblePage.page,
            items: merged,
            hasMore: page.hasMore,
            failure: null,
          ),
        );
        _trackLoad(
          shown == 0 ? EventResultValue.empty : EventResultValue.success,
          loadMs,
          shown,
          sourceContextOverride: '${sourceContext}_more',
          page: visiblePage.page,
          fromCache: page.fromCache,
          isStale: page.isStale,
        );
      },
      onFailure: (failure) {
        final PersonalizedFeedPage? partialPage = visiblePage.partialPage;
        final List<FeedItemEntity> merged = partialPage == null
            ? state.items
            : _uniqueItems(<FeedItemEntity>[...state.items, ...partialPage.items]);
        emit(
          state.copyWith(
            status: merged.isEmpty ? state.status : LoadStatus.success,
            actionStatus: ActionStatus.failure,
            isFetchingMore: false,
            page: partialPage == null ? state.page : visiblePage.page,
            items: merged,
            hasMore: partialPage?.hasMore ?? state.hasMore,
            failure: failure,
          ),
        );
        _trackLoad(
          EventResultValue.failure,
          loadMs,
          null,
          sourceContextOverride: '${sourceContext}_more',
          page: visiblePage.requestedPage,
        );
      },
    );
  }

  void _trackLoad(
    EventResultValue result,
    int loadMs,
    int? itemCount, {
    String? sourceContextOverride,
    int? page,
    bool? fromCache,
    bool? isStale,
  }) {
    unawaited(
      analytics.track(
        SurfaceContentLoadedEvent(
          surface: surface,
          result: result,
          loadTimeMs: loadMs,
          sourceContext: sourceContextOverride ?? sourceContext,
          itemCount: itemCount,
          reason: result == EventResultValue.failure ? AnalyticsReasonValue.error : null,
          fromCache: fromCache,
          isStale: isStale,
          page: page,
        ),
      ),
    );
  }
}
