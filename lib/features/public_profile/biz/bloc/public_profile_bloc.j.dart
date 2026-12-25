import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:Prism/features/public_profile/domain/usecases/public_profile_usecases.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:bloc/bloc.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

// ignore_for_file: invalid_use_of_visible_for_testing_member

part 'public_profile_event.j.dart';
part 'public_profile_state.j.dart';
part 'public_profile_bloc.j.freezed.dart';

EventTransformer<T> _restartable<T>() {
  return (Stream<T> events, EventMapper<T> mapper) {
    final StreamController<T> controller = StreamController<T>.broadcast(sync: true);
    StreamSubscription<T>? outerSub;
    StreamSubscription<T>? innerSub;
    bool outerDone = false;

    void closeIfDone() {
      if (outerDone && innerSub == null && !controller.isClosed) {
        controller.close();
      }
    }

    controller.onListen = () {
      outerSub = events.listen(
        (T event) {
          final StreamSubscription<T>? previous = innerSub;
          innerSub = null;
          if (previous != null) {
            unawaited(previous.cancel());
          }
          bool finishedSync = false;
          late StreamSubscription<T> current;
          current = mapper(event).listen(
            controller.add,
            onError: controller.addError,
            onDone: () {
              finishedSync = true;
              if (identical(innerSub, current)) {
                innerSub = null;
              }
              closeIfDone();
            },
          );
          if (!finishedSync) {
            innerSub = current;
          }
        },
        onError: controller.addError,
        onDone: () {
          outerDone = true;
          closeIfDone();
        },
      );
    };

    controller.onCancel = () async {
      await outerSub?.cancel();
      outerSub = null;
      await innerSub?.cancel();
      innerSub = null;
    };

    return controller.stream;
  };
}

@injectable
class PublicProfileBloc extends Bloc<PublicProfileEvent, PublicProfileState> {
  PublicProfileBloc(
    this._fetchPublicProfileWallsUseCase,
    this._followUserUseCase,
    this._unfollowUserUseCase,
    this._fetchRelationPageUseCase,
    this._fetchRelationIdsUseCase,
    this._searchUsersByUsernameUseCase,
  ) : super(PublicProfileState.initial()) {
    on<_Started>(_onStarted);
    on<_RefreshRequested>(_onRefreshRequested);
    on<_FetchMoreWallsRequested>(_onFetchMoreWallsRequested);
    on<_RelationPageRequested>(_onRelationPageRequested);
    on<_RelationRefreshRequested>(_onRelationRefreshRequested);
    on<_RelationSearchRequested>(_onRelationSearchRequested, transformer: _restartable());
    on<_RelationSearchCleared>(_onRelationSearchCleared);
    on<_FollowChangeRequested>(_onFollowChangeRequested);
  }

  int _wallGeneration = 0;
  bool _isClosing = false;
  final Map<UserRelationKind, Object> _searchIntents = <UserRelationKind, Object>{};
  final Set<UserRelationKind> _failedRelationRefreshes = <UserRelationKind>{};
  // A refresh bumps the generation, so a page that started before it is dropped.
  final Map<UserRelationKind, int> _relationGeneration = <UserRelationKind, int>{};
  final Map<UserRelationKind, Future<List<String>>> _searchScope = <UserRelationKind, Future<List<String>>>{};
  final Map<String, Future<void>> _followTails = <String, Future<void>>{};
  final Map<String, Object> _followIntents = <String, Object>{};
  final Map<String, bool> _confirmedFollowing = <String, bool>{};
  final Map<String, bool> _baselineFollowing = <String, bool>{};

  final FetchPublicProfileWallsUseCase _fetchPublicProfileWallsUseCase;
  final FollowUserUseCase _followUserUseCase;
  final UnfollowUserUseCase _unfollowUserUseCase;
  final FetchRelationPageUseCase _fetchRelationPageUseCase;
  final FetchRelationIdsUseCase _fetchRelationIdsUseCase;
  final SearchUsersByUsernameUseCase _searchUsersByUsernameUseCase;

  @override
  Future<void> close() {
    _isClosing = true;
    return super.close();
  }

  Future<void> _onStarted(_Started event, Emitter<PublicProfileState> emit) async {
    // Clear previous user's walls immediately so UI never flashes stale grids.
    emit(
      state.copyWith(
        profileId: event.identifier,
        status: LoadStatus.loading,
        walls: const <PublicProfileWallEntity>[],
        hasMoreWalls: true,
        isFetchingMoreWalls: false,
      ),
    );
    await _loadAll(emit: emit, refresh: true, emitCached: true);
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<PublicProfileState> emit) {
    return _loadAll(emit: emit, refresh: true);
  }

  Future<void> _loadAll({
    required Emitter<PublicProfileState> emit,
    required bool refresh,
    bool emitCached = false,
  }) async {
    final int generation = ++_wallGeneration;
    final String userId = state.profileId;
    if (state.profileId.isEmpty) {
      emit(state.copyWith(status: LoadStatus.failure));
      return;
    }

    emit(state.copyWith(status: LoadStatus.loading, isFetchingMoreWalls: false));

    final wallsResult = await _fetchPublicProfileWallsUseCase(
      FetchPublicProfileWallsParams(
        userId: userId,
        refresh: refresh,
        onCached: emitCached
            ? (cached) {
                if (_isClosing ||
                    isClosed ||
                    emit.isDone ||
                    generation != _wallGeneration ||
                    state.profileId != userId) {
                  return;
                }
                emit(
                  state.copyWith(
                    status: LoadStatus.loading,
                    walls: cached.items,
                    hasMoreWalls: cached.hasMore,
                    isFetchingMoreWalls: false,
                  ),
                );
              }
            : null,
      ),
    );
    if (_isClosing || isClosed || emit.isDone || generation != _wallGeneration) return;

    wallsResult.fold(
      onSuccess: (walls) => emit(
        state.copyWith(
          status: LoadStatus.success,
          walls: walls.items,
          hasMoreWalls: walls.hasMore,
          isFetchingMoreWalls: false,
        ),
      ),
      onFailure: (_) => emit(state.copyWith(status: LoadStatus.failure, isFetchingMoreWalls: false)),
    );
  }

  Future<void> _onFetchMoreWallsRequested(_FetchMoreWallsRequested event, Emitter<PublicProfileState> emit) async {
    if (state.profileId.isEmpty ||
        state.status == LoadStatus.loading ||
        state.isFetchingMoreWalls ||
        !state.hasMoreWalls) {
      return;
    }
    final int generation = _wallGeneration;
    final String userId = state.profileId;
    emit(state.copyWith(isFetchingMoreWalls: true));

    final result = await _fetchPublicProfileWallsUseCase(FetchPublicProfileWallsParams(userId: userId, refresh: false));
    if (_isClosing || isClosed || emit.isDone || generation != _wallGeneration) return;

    result.fold(
      onSuccess: (page) {
        final merged = <PublicProfileWallEntity>[...state.walls, ...page.items];
        final deduped = <String, PublicProfileWallEntity>{
          for (final item in merged) item.id: item,
        }.values.toList(growable: false);

        emit(
          state.copyWith(
            status: LoadStatus.success,
            walls: deduped,
            hasMoreWalls: page.hasMore,
            isFetchingMoreWalls: false,
          ),
        );
      },
      onFailure: (_) => emit(state.copyWith(status: LoadStatus.failure, isFetchingMoreWalls: false)),
    );
  }

  void _emitRelation(
    UserRelationKind kind,
    Emitter<PublicProfileState> emit,
    RelationList Function(RelationList list) update,
  ) {
    final RelationList next = update(state.relation(kind));
    emit(kind == UserRelationKind.followers ? state.copyWith(followers: next) : state.copyWith(following: next));
  }

  Future<void> _onRelationPageRequested(_RelationPageRequested event, Emitter<PublicProfileState> emit) async {
    final RelationList current = state.relation(event.kind);
    final bool retryRefresh = _failedRelationRefreshes.contains(event.kind);
    if (current.isFetching || (!current.hasMore && !retryRefresh)) return;
    await _loadRelationPage(
      event.kind,
      event.profileUid,
      retryRefresh ? null : current.next,
      emit,
      refresh: retryRefresh,
    );
  }

  Future<void> _onRelationRefreshRequested(_RelationRefreshRequested event, Emitter<PublicProfileState> emit) {
    _relationGeneration[event.kind] = (_relationGeneration[event.kind] ?? 0) + 1;
    _searchScope.remove(event.kind);
    _searchIntents.remove(event.kind);
    return _loadRelationPage(event.kind, event.profileUid, null, emit, refresh: true);
  }

  Future<void> _loadRelationPage(
    UserRelationKind kind,
    String profileUid,
    RelationCursor? cursor,
    Emitter<PublicProfileState> emit, {
    required bool refresh,
  }) async {
    final int generation = _relationGeneration[kind] ?? 0;
    _failedRelationRefreshes.remove(kind);
    _emitRelation(
      kind,
      emit,
      (list) => list.copyWith(
        isFetching: true,
        failed: false,
        isSearching: !refresh && list.isSearching,
        searchResults: refresh ? null : list.searchResults,
      ),
    );
    final result = await _fetchRelationPageUseCase(
      FetchRelationPageParams(profileUid: profileUid, kind: kind, cursor: cursor),
    );
    if (_isClosing || isClosed || emit.isDone || generation != (_relationGeneration[kind] ?? 0)) return;
    final RelationPage? page = result.data;
    if (page == null) {
      if (refresh) _failedRelationRefreshes.add(kind);
      _emitRelation(kind, emit, (list) => list.copyWith(isFetching: false, failed: true));
      return;
    }
    final RelationList current = state.relation(kind);
    final int pageIndex = refresh ? 0 : current.pages;
    final List<UserSummaryEntity> merged = <UserSummaryEntity>[if (!refresh) ...current.summaries, ...page.users];
    _emitRelation(
      kind,
      emit,
      (list) => list.copyWith(
        summaries: <String, UserSummaryEntity>{for (final s in merged) s.id: s}.values.toList(growable: false),
        next: page.next,
        pages: pageIndex + 1,
        isFetching: false,
        failed: false,
      ),
    );
    unawaited(analytics.track(RelationListPageLoadedEvent(kind: kind, pageIndex: pageIndex)));
  }

  Future<void> _onRelationSearchRequested(_RelationSearchRequested event, Emitter<PublicProfileState> emit) async {
    final UserRelationKind kind = event.kind;
    final Object intent = Object();
    _searchIntents[kind] = intent;
    bool isCurrent() => !_isClosing && !isClosed && !emit.isDone && identical(_searchIntents[kind], intent);
    _emitRelation(kind, emit, (list) => list.copyWith(isSearching: true, searchResults: const <UserSummaryEntity>[]));
    final Future<List<String>> scope = _searchScope[kind] ??= _loadSearchScope(kind, event.profileUid);
    final List<String> newest = await scope;
    if (!isCurrent()) return;
    final List<String> ids = <String>{...newest, ...state.relation(kind).summaries.map((s) => s.id)}.toList();
    final result = await _searchUsersByUsernameUseCase(
      SearchUsersByUsernameParams(query: event.query, scopeUserIds: ids),
    );
    if (!isCurrent()) return;
    final List<UserSummaryEntity> summaries = result.data ?? const <UserSummaryEntity>[];
    _emitRelation(kind, emit, (list) => list.copyWith(isSearching: false, searchResults: summaries));
  }

  /// The newest edge ids, loaded once per list. A failure is not kept, so the next search tries again.
  Future<List<String>> _loadSearchScope(UserRelationKind kind, String profileUid) async {
    final int generation = _relationGeneration[kind] ?? 0;
    final result = await _fetchRelationIdsUseCase(FetchRelationIdsParams(profileUid: profileUid, kind: kind));
    final List<String>? ids = result.data;
    if (ids == null) {
      if (generation == (_relationGeneration[kind] ?? 0)) _searchScope.remove(kind);
      return const <String>[];
    }
    return ids;
  }

  void _onRelationSearchCleared(_RelationSearchCleared event, Emitter<PublicProfileState> emit) {
    _searchIntents.remove(event.kind);
    _emitRelation(event.kind, emit, (list) => list.copyWith(searchResults: null, isSearching: false));
  }

  Future<void> _onFollowChangeRequested(_FollowChangeRequested event, Emitter<PublicProfileState> emit) async {
    final int session = CoinsService.instance.economySession;
    bool ownsSession() =>
        !_isClosing &&
        !isClosed &&
        !emit.isDone &&
        session == CoinsService.instance.economySession &&
        app_state.prismUser.loggedIn &&
        app_state.prismUser.id == event.currentUserId &&
        app_state.prismUser.email.trim().toLowerCase() == event.currentUserEmail.trim().toLowerCase();
    if (!ownsSession()) return;
    final String targetKey = event.targetUserId.trim();
    if (targetKey.isEmpty) return;
    final String queueKey = '${event.currentUserId}::$targetKey';
    final String operationKey = '$session::$queueKey';
    if (!_confirmedFollowing.containsKey(operationKey) && !_baselineFollowing.containsKey(operationKey)) {
      final bool? listed = _relationFollowState(state, targetKey);
      if (listed != null) _baselineFollowing[operationKey] = listed;
    }
    final Object intent = Object();
    _followIntents[targetKey] = intent;
    // A returning owner's new intent must still follow any already-dispatched transaction.
    final Future<void>? previous = _followTails[queueKey];
    final completion = Completer<void>();
    _followTails[queueKey] = completion.future;
    emit(_withFollowApplied(state, targetKey, follow: event.follow));

    try {
      if (previous != null) await previous;
      if (!ownsSession()) return;
      final result = event.follow
          ? await _followUserUseCase(
              FollowUserParams(
                currentUserId: event.currentUserId,
                currentUserEmail: event.currentUserEmail,
                targetUserId: event.targetUserId,
                targetUserEmail: event.targetUserEmail,
              ),
            )
          : await _unfollowUserUseCase(
              UnfollowUserParams(
                currentUserId: event.currentUserId,
                currentUserEmail: event.currentUserEmail,
                targetUserId: event.targetUserId,
                targetUserEmail: event.targetUserEmail,
              ),
            );
      if (!ownsSession()) return;
      final bool ownsIntent = identical(_followIntents[targetKey], intent);
      final FollowOutcome outcome = FollowOutcome(
        id: (state.followOutcome?.id ?? 0) + 1,
        follow: event.follow,
        success: result.isSuccess,
        targetName: event.targetName,
        targetUserId: targetKey,
      );
      unawaited(
        analytics.track(
          FollowResultEvent(
            action: event.follow ? 'follow' : 'unfollow',
            result: result.isSuccess ? 'success' : 'failure',
            creatorId: event.targetUserId,
            source: event.source,
          ),
        ),
      );
      if (result.isFailure) {
        if (!ownsIntent) return;
        final bool? confirmed = _confirmedFollowing[operationKey];
        final bool? actual = confirmed ?? _baselineFollowing[operationKey];
        final PublicProfileState rolledBack = actual == null
            ? state
            : _withFollowApplied(state, targetKey, follow: actual);
        final overrides = <String, bool>{...rolledBack.followOverrides};
        if (confirmed != null) {
          overrides[targetKey] = confirmed;
        } else {
          overrides.remove(targetKey);
        }
        emit(rolledBack.copyWith(followOverrides: overrides, followOutcome: outcome));
        return;
      }

      _confirmedFollowing[operationKey] = event.follow;
      await _syncPostsTopic(event.targetUserId, follow: event.follow, isCurrent: ownsSession);
      if (!ownsSession() || !identical(_followIntents[targetKey], intent)) return;
      emit(state.copyWith(followOutcome: outcome.copyWith(id: (state.followOutcome?.id ?? 0) + 1)));
    } finally {
      completion.complete();
      if (identical(_followTails[queueKey], completion.future)) _followTails.remove(queueKey);
      if (identical(_followIntents[targetKey], intent)) _followIntents.remove(targetKey);
    }
  }

  /// New posts arrive in the daily follow digest, so a follow joins no topic. An unfollow still leaves the topic an
  /// older build joined.
  Future<void> _syncPostsTopic(String targetUserId, {required bool follow, required bool Function() isCurrent}) async {
    try {
      if (follow) return;
      await setCreatorPostsTopicForUid(
        FirebaseMessaging.instance,
        targetUserId,
        subscribed: false,
        sourceTag: 'unfollow.unsubscribe_posts_topic',
        isCurrent: isCurrent,
      );
    } catch (error, stackTrace) {
      logger.w('Could not sync the posts topic.', error: error, stackTrace: stackTrace);
    }
  }

  PublicProfileState _withFollowApplied(PublicProfileState from, String userId, {required bool follow}) {
    return from.copyWith(
      followOverrides: <String, bool>{...from.followOverrides, userId: follow},
      followers: from.followers.withFollowState(userId, isFollowed: follow),
      following: from.following.withFollowState(userId, isFollowed: follow),
    );
  }

  bool? _relationFollowState(PublicProfileState from, String userId) {
    for (final UserSummaryEntity user in <UserSummaryEntity>[
      ...from.followers.summaries,
      ...from.following.summaries,
      ...?from.followers.searchResults,
      ...?from.following.searchResults,
    ]) {
      if (user.id == userId) return user.isFollowedByCurrentUser;
    }
    return null;
  }
}
