import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/personalization/ranking_rules.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'personalized_feed_event.j.dart';
part 'personalized_feed_state.j.dart';
part 'personalized_feed_bloc.j.freezed.dart';

/// The tab the Home feed opens on: the remembered one, except Following for a guest, who would only see a sign-in
/// prompt there.
HomeFeedChip _restoredChip(HomeFeedChip? remembered) =>
    remembered == null || (remembered == HomeFeedChip.following && !app_state.prismUser.loggedIn)
    ? HomeFeedChip.forYou
    : remembered;

@injectable
class PersonalizedFeedBloc extends Bloc<PersonalizedFeedEvent, PersonalizedFeedState> {
  PersonalizedFeedBloc(
    this._fetchPersonalizedFeedUseCase,
    this._repository,
    this._userBlockRepository,
    this._dropsRepository, [
    this._layout,
  ]) : _seenFeedTab = _layout?.value.feedTab,
       super(PersonalizedFeedState.initial().copyWith(chip: _restoredChip(_layout?.value.feedTab))) {
    on<_Started>(_onStarted);
    on<_RefreshRequested>(_onRefreshRequested);
    on<_FetchMoreRequested>(_onFetchMoreRequested);
    on<_LessLikeThisRequested>(_onLessLikeThisRequested);
    on<_LessLikeThisUndone>(_onLessLikeThisUndone);
    on<_SettingsChanged>(_onSettingsChanged);
    on<_ChipSelected>(_onChipSelected);
    on<_TilesSeen>(_onTilesSeen);
    on<_BlockedCreatorsChanged>(_onBlockedCreatorsChanged);
    on<_LiveDropRequested>(_onLiveDropRequested);
    // Blocking a creator removes their items from the on-screen feed instantly,
    // without waiting for the next fetch. skip(1) ignores the initial snapshot.
    _blockListUnknown = _userBlockRepository.blockedCreators is UnknownBlockedCreators;
    _blockedCreatorsSub = _userBlockRepository.watchBlockedCreators().skip(1).listen((blocked) {
      if (blocked is UnknownBlockedCreators) _blockListUnknown = true;
      add(const PersonalizedFeedEvent.blockedCreatorsChanged());
    });
    _dropsWereEnabled = EconomyConfig.notifier.value.flags.dropsEnabled;
    EconomyConfig.notifier.addListener(_onEconomyConfigChanged);
    _layout?.addListener(_onLayoutChanged);
  }

  final FetchPersonalizedFeedUseCase _fetchPersonalizedFeedUseCase;
  final PersonalizedFeedRepository _repository;
  final UserBlockRepository _userBlockRepository;
  final DropsRepository _dropsRepository;

  /// Remembers the chosen tab across restarts. A push or link that sets the tab there switches the feed to it.
  final LayoutPrefsStore? _layout;
  HomeFeedChip? _seenFeedTab;
  late bool _dropsWereEnabled;
  int _liveDropRequest = 0;
  StreamSubscription<BlockedCreators>? _blockedCreatorsSub;
  bool _blockListUnknown = true;
  bool _blockRecoveryDuringLoad = false;
  int _loadVersion = 0;
  Future<void> _lessLikeThisInFlight = Future<void>.value();

  /// Walls hidden since the last page-one load started, or whose hide is still queued or being saved. The repository
  /// cannot leave these out of a page yet. Each hide has its own token, so an older hide never ends a newer one.
  final Map<String, Object> _recentHides = <String, Object>{};
  final Set<Object> _unsavedHides = <Object>{};
  final Set<String> _pendingSeen = <String>{};
  final Set<String> _recordedSeen = <String>{};

  /// Set by the screen: canonical keys of For you items on screen, or above the fold, that must stay in place.
  Set<String> Function() onScreenKeys = () => const <String>{};
  Timer? _seenTimer;

  Future<void> _onBlockedCreatorsChanged(_BlockedCreatorsChanged event, Emitter<PersonalizedFeedState> emit) async {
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
      if (filtered.length != state.items.length) {
        emit(state.copyWith(items: filtered));
      }
    }
    if (recovered && state.status != LoadStatus.initial) {
      if (state.status == LoadStatus.loading || state.isFetchingMore) {
        _blockRecoveryDuringLoad = true;
        return;
      }
      _blockRecoveryDuringLoad = false;
      await _load(emit, sourceContext: 'personalized_feed_block_list_ready', keepItems: true);
    }
  }

  void _onEconomyConfigChanged() {
    final bool enabled = EconomyConfig.notifier.value.flags.dropsEnabled;
    final bool changed = enabled != _dropsWereEnabled;
    _dropsWereEnabled = enabled;
    if (changed && !isClosed) add(const PersonalizedFeedEvent.liveDropRequested());
  }

  /// Runs beside the feed load, so the carousel paints first and gains the Drop page when it arrives. A failed
  /// fetch keeps the Drop already on screen.
  Future<void> _onLiveDropRequested(_LiveDropRequested event, Emitter<PersonalizedFeedState> emit) async {
    final int request = ++_liveDropRequest;
    if (!EconomyConfig.notifier.value.flags.dropsEnabled) {
      if (state.liveDrop != null) emit(state.copyWith(liveDrop: null));
      return;
    }
    try {
      final result = await _dropsRepository.fetchLive(DateTime.now());
      if (emit.isDone || request != _liveDropRequest || result.isFailure) return;
      if (result.data != state.liveDrop) emit(state.copyWith(liveDrop: result.data));
    } catch (e) {
      logger.w('[PersonalizedFeed] live drop unavailable: $e');
    }
  }

  @override
  Future<void> close() {
    _layout?.removeListener(_onLayoutChanged);
    EconomyConfig.notifier.removeListener(_onEconomyConfigChanged);
    unawaited(_blockedCreatorsSub?.cancel());
    _seenTimer?.cancel();
    _flushSeen();
    return super.close();
  }

  /// Paints the cached first page at once. Skips the background network load when the cached feed is fresh or offline;
  /// refreshes behind the saved page when stale or showing bundled starters.
  Future<void> _onStarted(_Started event, Emitter<PersonalizedFeedState> emit) async {
    final HomeFeedChip? savedTab = _layout?.savedFeedTab;
    unawaited(
      analytics.track(
        FeedChipExposedEvent(
          chip: state.chip,
          isRestored: savedTab != null && savedTab == state.chip,
          isGuest: !app_state.prismUser.loggedIn,
        ),
      ),
    );
    add(const PersonalizedFeedEvent.liveDropRequested());
    final int loadVersion = _loadVersion;
    PersonalizedFeedPage? cached;
    try {
      cached = await _repository.readCached();
    } catch (e) {
      logger.w('[PersonalizedFeed] cached page unavailable: $e');
    }
    if (loadVersion != _loadVersion || emit.isDone) return;
    if (cached == null || cached.items.isEmpty) {
      return _load(emit, sourceContext: 'personalized_feed_initial', keepItems: false);
    }
    final bool cachedStartersOnly = cached.items.every(BundledWallpapers.isStarter);
    final bool knownOffline = !cachedStartersOnly && cached.isStale ? await _isKnownOffline() : false;
    if (loadVersion != _loadVersion || emit.isDone) return;
    final List<FeedItemEntity> visibleCached = _withoutHidden(cached.items);
    final bool startersOnly = visibleCached.isNotEmpty && visibleCached.every(BundledWallpapers.isStarter);
    final bool skipImmediateRefresh = !startersOnly && (!cached.isStale || knownOffline);
    if (skipImmediateRefresh) {
      cached.acceptForStartup();
      emit(
        state.copyWith(
          status: LoadStatus.success,
          actionStatus: ActionStatus.success,
          items: visibleCached,
          seenKeys: trimSeenKeys(cached.usedKeys),
          page: 1,
          hasMore: cached.hasMore,
          isRefreshing: false,
          refreshFailed: false,
          failure: null,
        ),
      );
      analytics.track(
        SurfaceContentLoadedEvent(
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          result: visibleCached.isEmpty ? EventResultValue.empty : EventResultValue.success,
          loadTimeMs: 0,
          sourceContext: cached.isStale
              ? 'personalized_feed_initial_cache_offline'
              : 'personalized_feed_initial_cache_hit',
          itemCount: visibleCached.length,
          fromCache: cached.fromCache,
          isStale: cached.isStale,
          page: 1,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.idle,
        items: visibleCached,
        seenKeys: trimSeenKeys(cached.usedKeys),
        page: 1,
        hasMore: true,
        isRefreshing: true,
        refreshFailed: false,
        failure: null,
      ),
    );
    return _load(
      emit,
      sourceContext: cached.isStale ? 'personalized_feed_initial_cache_stale' : 'personalized_feed_initial_cache_hit',
      keepItems: true,
      behindSavedPage: true,
    );
  }

  Future<bool> _isKnownOffline() async {
    if (isKnownOfflineSync()) return true;
    if (!getIt.isRegistered<ConnectivityService>()) return false;
    try {
      return !(await getIt<ConnectivityService>().hasConnection().timeout(
        const Duration(milliseconds: 100),
        onTimeout: () => true,
      ));
    } catch (_) {
      return false;
    }
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<PersonalizedFeedState> emit) {
    add(const PersonalizedFeedEvent.liveDropRequested());
    return _load(emit, sourceContext: 'personalized_feed_refresh', keepItems: true);
  }

  /// A content filter changed. Items loaded under the old filter must not stay.
  Future<void> _onSettingsChanged(_SettingsChanged event, Emitter<PersonalizedFeedState> emit) =>
      _load(emit, sourceContext: 'personalized_feed_settings', keepItems: false);

  /// Follows a new tab in the store. Other layout changes leave the feed alone.
  void _onLayoutChanged() {
    final HomeFeedChip requested = _layout!.value.feedTab;
    if (requested == _seenFeedTab) return;
    _seenFeedTab = requested;
    if (!isClosed && requested != state.chip) add(PersonalizedFeedEvent.chipSelected(requested));
  }

  void _onChipSelected(_ChipSelected event, Emitter<PersonalizedFeedState> emit) {
    if (state.chip == event.chip) {
      return;
    }
    emit(state.copyWith(chip: event.chip));
    unawaited(_layout?.setFeedTab(event.chip));
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          action: AnalyticsActionValue.homeChipSelected,
          sourceContext: 'home_chip_${event.chip.name}',
        ),
      ),
    );
    unawaited(
      analytics.track(
        FeedChipExposedEvent(chip: event.chip, isRestored: false, isGuest: !app_state.prismUser.loggedIn),
      ),
    );
  }

  /// Counts a wallpaper as shown when its tile is first built, not when its page is fetched. Reports go out in one
  /// batch a second after the first tile of the batch.
  void _onTilesSeen(_TilesSeen event, Emitter<PersonalizedFeedState> emit) {
    _pendingSeen.addAll(event.keys.where((key) => !_recordedSeen.contains(key)));
    if (_pendingSeen.isNotEmpty) {
      _seenTimer ??= Timer(const Duration(seconds: 1), _flushSeen);
    }
  }

  /// The last step before walls reach the screen: no blocked creators and no wall that the user just hid.
  List<FeedItemEntity> _withoutHidden(Iterable<FeedItemEntity> items) => BlockedCreatorsFilter.filterFeedItems(
    items.where((item) => !_recentHides.containsKey(item.canonicalKey)).toList(growable: false),
    _userBlockRepository.blockedCreators,
  );

  /// The items that the screen currently shows, or sits above them.
  List<FeedItemEntity> _onScreenItems() {
    final Set<String> keys = onScreenKeys();
    if (keys.isEmpty) return const <FeedItemEntity>[];
    return state.items.where((item) => keys.contains(item.canonicalKey)).toList(growable: false);
  }

  void _flushSeen() {
    _seenTimer = null;
    if (_pendingSeen.isEmpty) {
      return;
    }
    final List<String> keys = _pendingSeen.toList(growable: false);
    _recordedSeen.addAll(keys);
    _pendingSeen.clear();
    unawaited(
      _repository.recordShown(keys).catchError((Object e) => logger.w('[PersonalizedFeed] record shown failed: $e')),
    );
  }

  Future<void> _onLessLikeThisRequested(_LessLikeThisRequested event, Emitter<PersonalizedFeedState> emit) async {
    final String key = event.item.canonicalKey;
    final int index = state.items.indexWhere((item) => item.canonicalKey == key);
    emit(state.copyWith(items: state.items.where((item) => item.canonicalKey != key).toList(growable: false)));
    unawaited(
      analytics.track(
        FeedLessLikeThisEvent(
          itemId: event.item.id,
          provider: event.item.source.name,
          undone: false,
          index: index >= 0 ? index : null,
        ),
      ),
    );
    final Object hide = Object();
    _recentHides[key] = hide;
    _unsavedHides.add(hide);
    await _afterPendingHide(() => _repository.lessLikeThis(event.item), 'less-like-this');
    _unsavedHides.remove(hide);
  }

  /// Hide and undo run one after the other, so an undo never lands before the hide it reverses.
  Future<void> _afterPendingHide(Future<void> Function() action, String name) {
    return _lessLikeThisInFlight = _lessLikeThisInFlight.then((_) => action()).catchError((Object e) {
      logger.w('[PersonalizedFeed] $name failed: $e');
    });
  }

  Future<void> _onLessLikeThisUndone(_LessLikeThisUndone event, Emitter<PersonalizedFeedState> emit) async {
    final String key = event.item.canonicalKey;
    _recentHides.remove(key);
    if (!BlockedCreatorsFilter.hidesFeedItem(event.item, _userBlockRepository.blockedCreators) &&
        !state.items.any((item) => item.canonicalKey == key)) {
      final List<FeedItemEntity> restored = <FeedItemEntity>[...state.items]
        ..insert(event.index.clamp(0, state.items.length), event.item);
      emit(state.copyWith(items: restored));
    }
    unawaited(
      analytics.track(
        FeedLessLikeThisEvent(
          itemId: event.item.id,
          provider: event.item.source.name,
          undone: true,
          index: event.index,
        ),
      ),
    );
    await _afterPendingHide(() => _repository.undoLessLikeThis(event.item), 'undo less-like-this');
  }

  Future<void> _onFetchMoreRequested(_FetchMoreRequested event, Emitter<PersonalizedFeedState> emit) async {
    if (state.isFetchingMore || !state.hasMore || state.status == LoadStatus.loading) {
      return;
    }

    emit(
      state.copyWith(isFetchingMore: true, actionStatus: ActionStatus.inProgress, refreshFailed: false, failure: null),
    );

    final int loadVersion = _loadVersion;
    final nextPage = state.page + 1;
    final loadMoreStopwatch = Stopwatch()..start();
    final result = await _fetchPersonalizedFeedUseCase(
      FetchPersonalizedFeedRequest(
        page: nextPage,
        refresh: false,
        seenKeys: state.seenKeys,
        existingItems: state.items,
      ),
    );
    final loadMoreMs = (loadMoreStopwatch..stop()).elapsedMilliseconds;
    if (loadVersion != _loadVersion || emit.isDone) return;

    result.fold(
      onSuccess: (page) {
        final merged = <String, FeedItemEntity>{
          for (final item in [...state.items, ..._withoutHidden(page.items)]) item.canonicalKey: item,
        }.values.toList(growable: false);

        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            isFetchingMore: false,
            page: nextPage,
            items: merged,
            seenKeys: trimSeenKeys([...state.seenKeys, ...page.usedKeys]),
            hasMore: page.hasMore,
            failure: null,
          ),
        );

        analytics.track(
          SurfaceContentLoadedEvent(
            surface: AnalyticsSurfaceValue.homeWallpaperGrid,
            result: page.items.isEmpty ? EventResultValue.empty : EventResultValue.success,
            loadTimeMs: loadMoreMs,
            sourceContext: 'personalized_feed_more',
            itemCount: merged.length,
            fromCache: page.fromCache,
            isStale: page.isStale,
            page: nextPage,
          ),
        );
      },
      onFailure: (failure) {
        emit(state.copyWith(actionStatus: ActionStatus.failure, isFetchingMore: false, failure: failure));
        analytics.track(
          SurfaceContentLoadedEvent(
            surface: AnalyticsSurfaceValue.homeWallpaperGrid,
            result: EventResultValue.failure,
            loadTimeMs: loadMoreMs,
            sourceContext: 'personalized_feed_more',
            reason: AnalyticsReasonValue.error,
            page: nextPage,
          ),
        );
      },
    );
    await _reloadAfterBlockRecoveryDuringLoad(emit);
  }

  /// Loads page one. With [keepItems] the current items stay on screen until the new ones arrive, and stay if the
  /// load fails.
  Future<void> _load(
    Emitter<PersonalizedFeedState> emit, {
    required String sourceContext,
    required bool keepItems,
    bool behindSavedPage = false,
  }) async {
    final int loadVersion = ++_loadVersion;
    _recentHides.removeWhere((_, hide) => !_unsavedHides.contains(hide));
    final bool hadItems = keepItems && state.items.isNotEmpty;
    emit(
      hadItems
          ? state.copyWith(
              status: LoadStatus.loading,
              actionStatus: ActionStatus.inProgress,
              isFetchingMore: false,
              refreshFailed: false,
              failure: null,
            )
          : state.copyWith(
              status: LoadStatus.loading,
              actionStatus: ActionStatus.inProgress,
              page: 1,
              items: const <FeedItemEntity>[],
              seenKeys: const <String>[],
              hasMore: true,
              isFetchingMore: false,
              isRefreshing: false,
              refreshFailed: false,
              failure: null,
            ),
    );

    final initialStopwatch = Stopwatch()..start();
    final result = await _fetchPersonalizedFeedUseCase(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
    final initialLoadMs = (initialStopwatch..stop()).elapsedMilliseconds;
    if (loadVersion != _loadVersion || emit.isDone) return;

    result.fold(
      onSuccess: (page) {
        // The walls on screen stay, and the fresh ones follow below, so nothing changes under the finger.
        final List<FeedItemEntity> rawKept = behindSavedPage ? _onScreenItems() : const <FeedItemEntity>[];
        final List<FeedItemEntity> kept = _withoutHidden(
          rawKept.where((item) => page.fromCache || !BundledWallpapers.isStarter(item)),
        );
        if (kept.isEmpty && !(behindSavedPage && page.fromCache)) _recordedSeen.clear();
        final Set<String> keptKeys = <String>{for (final item in kept) item.canonicalKey};
        final Set<String> keptGroups = RankingRules.current.dedupeVariants
            ? <String>{
                for (final item in kept)
                  if (item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null)
                      case final String group)
                    group,
              }
            : const <String>{};
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            page: 1,
            items: <FeedItemEntity>[
              ...kept,
              ..._withoutHidden(
                page.items.where(
                  (item) =>
                      !keptKeys.contains(item.canonicalKey) &&
                      !keptGroups.contains(item.maybeWhen(prism: (_, wall) => wall.variantGroupId, orElse: () => null)),
                ),
              ),
            ],
            seenKeys: trimSeenKeys(<String>{...keptKeys, ...page.usedKeys}.toList(growable: false)),
            hasMore: page.hasMore,
            isFetchingMore: false,
            isRefreshing: false,
            failure: null,
          ),
        );

        analytics.track(
          SurfaceContentLoadedEvent(
            surface: AnalyticsSurfaceValue.homeWallpaperGrid,
            result: page.items.isEmpty ? EventResultValue.empty : EventResultValue.success,
            loadTimeMs: initialLoadMs,
            sourceContext: sourceContext,
            itemCount: page.items.length,
            fromCache: page.fromCache,
            isStale: page.isStale,
            page: 1,
          ),
        );
      },
      onFailure: (failure) {
        emit(
          state.copyWith(
            status: hadItems ? LoadStatus.success : LoadStatus.failure,
            // A failed refresh is not a failed page load: the footer and the auto-load follow actionStatus.
            actionStatus: hadItems ? ActionStatus.idle : ActionStatus.failure,
            isRefreshing: false,
            refreshFailed: hadItems,
            failure: failure,
          ),
        );
        analytics.track(
          SurfaceContentLoadedEvent(
            surface: AnalyticsSurfaceValue.homeWallpaperGrid,
            result: EventResultValue.failure,
            loadTimeMs: initialLoadMs,
            sourceContext: sourceContext,
            reason: AnalyticsReasonValue.error,
            page: 1,
          ),
        );
      },
    );
    await _reloadAfterBlockRecoveryDuringLoad(emit);
  }

  Future<void> _reloadAfterBlockRecoveryDuringLoad(Emitter<PersonalizedFeedState> emit) async {
    if (!_blockRecoveryDuringLoad || _blockListUnknown) return;
    _blockRecoveryDuringLoad = false;
    await _load(emit, sourceContext: 'personalized_feed_block_list_ready', keepItems: true);
  }
}
