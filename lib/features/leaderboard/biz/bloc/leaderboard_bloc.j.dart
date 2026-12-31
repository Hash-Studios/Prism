import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/leaderboard/data/repositories/leaderboard_repository_impl.dart';
import 'package:Prism/features/leaderboard/domain/entities/leaderboard_entry.dart';
import 'package:Prism/features/leaderboard/domain/repositories/leaderboard_repository.dart';
import 'package:Prism/features/leaderboard/domain/week_key.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'leaderboard_event.j.dart';
part 'leaderboard_state.j.dart';
part 'leaderboard_bloc.j.freezed.dart';

@injectable
class LeaderboardBloc extends Bloc<LeaderboardEvent, LeaderboardState> {
  LeaderboardBloc(this._repository) : super(LeaderboardState.initial()) {
    on<_Started>((_, emit) => _load(LeaderboardTab.friends, emit));
    on<_TabChanged>(_onTabChanged);
    on<_Refreshed>(_onRefreshed);
  }

  Future<void> _onRefreshed(_Refreshed event, Emitter<LeaderboardState> emit) async {
    try {
      await _load(state.tab, emit);
    } finally {
      event.completion?.complete();
    }
  }

  final LeaderboardRepository _repository;

  Future<void> _onTabChanged(_TabChanged event, Emitter<LeaderboardState> emit) async {
    emit(state.copyWith(tab: event.tab));
    final LoadStatus status = state.status;
    if (status == LoadStatus.initial || status == LoadStatus.failure) {
      await _load(event.tab, emit);
    }
  }

  Future<void> _load(LeaderboardTab tab, Emitter<LeaderboardState> emit) async {
    // Set the tab before the disk read, so a tab picked during the read stays.
    if (state.tab != tab) emit(state.copyWith(tab: tab));
    if (tab == LeaderboardTab.global) return _loadGlobal(emit);
    final String weekKey = isoWeekKey(DateTime.now().toUtc());
    bool paintedCached = state.friendsStatus == LoadStatus.success && state.friends.isNotEmpty;
    if (!paintedCached && _repository is LeaderboardRepositoryImpl) {
      final List<LeaderboardEntry>? cached = await _repository.readCachedFriends(weekKey);
      if (emit.isDone) return;
      if (cached != null && cached.isNotEmpty) {
        paintedCached = true;
        emit(state.copyWith(friendsStatus: LoadStatus.success, friends: cached));
      }
    }
    if (!paintedCached) {
      emit(state.copyWith(friendsStatus: LoadStatus.loading));
    }
    final Result<List<LeaderboardEntry>> result = await _repository.fetchFriends(
      app_state.prismUser.following,
      weekKey,
    );
    result.fold(
      onSuccess: (entries) => emit(state.copyWith(friendsStatus: LoadStatus.success, friends: entries)),
      onFailure: (_) {
        unawaited(analytics.track(const LeaderboardActionEvent(action: 'load_failed', tab: 'friends')));
        if (!paintedCached) emit(state.copyWith(friendsStatus: LoadStatus.failure));
      },
    );
    // A short Following list shows the global top 5 under it. Load it once, in place: the tab does not change.
    final LoadStatus global = state.globalStatus;
    if (state.friendsStatus == LoadStatus.success &&
        state.friends.length < shortFriendsList &&
        global != LoadStatus.success &&
        global != LoadStatus.loading) {
      await _loadGlobal(emit);
    }
  }

  /// Loads the global board. It changes only [LeaderboardState.global] and [LeaderboardState.globalStatus].
  Future<void> _loadGlobal(Emitter<LeaderboardState> emit) async {
    if (state.globalStatus == LoadStatus.loading) return;
    bool paintedCached = state.globalStatus == LoadStatus.success && state.global.isNotEmpty;
    if (!paintedCached && _repository is LeaderboardRepositoryImpl) {
      final List<LeaderboardEntry>? cached = await _repository.readCachedGlobal();
      if (emit.isDone) return;
      if (cached != null && cached.isNotEmpty) {
        paintedCached = true;
        emit(state.copyWith(globalStatus: LoadStatus.success, global: cached));
      }
    }
    if (!paintedCached) {
      emit(state.copyWith(globalStatus: LoadStatus.loading));
    }
    final Result<List<LeaderboardEntry>> result = await _repository.fetchGlobal();
    result.fold(
      onSuccess: (entries) => emit(state.copyWith(globalStatus: LoadStatus.success, global: entries)),
      onFailure: (_) {
        unawaited(analytics.track(const LeaderboardActionEvent(action: 'load_failed', tab: 'global')));
        if (!paintedCached) emit(state.copyWith(globalStatus: LoadStatus.failure));
      },
    );
  }
}

/// Fewer Following rows than this show the follow tip and the global top list under them.
const int shortFriendsList = 5;
