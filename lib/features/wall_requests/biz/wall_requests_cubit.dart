import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/generated/analytics_events.g.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/wall_requests/data/wall_requests_repository_impl.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/domain/repositories/wall_requests_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

sealed class WallRequestsTabState {
  const WallRequestsTabState();
}

final class WallRequestsTabLoading extends WallRequestsTabState {
  const WallRequestsTabLoading();
}

final class WallRequestsTabLoaded extends WallRequestsTabState {
  const WallRequestsTabLoaded(this.requests);

  final List<WallRequest> requests;
}

final class WallRequestsTabFailed extends WallRequestsTabState {
  const WallRequestsTabFailed();
}

class WallRequestsState {
  const WallRequestsState({required this.tabs, this.error});

  WallRequestsState.initial()
    : this(
        tabs: <WallRequestTab, WallRequestsTabState>{
          for (final WallRequestTab tab in WallRequestTab.values) tab: const WallRequestsTabLoading(),
        },
      );

  final Map<WallRequestTab, WallRequestsTabState> tabs;

  /// The last vote or hide that failed. The page shows it once as a toast.
  final WallRequestError? error;

  WallRequestsTabState tab(WallRequestTab tab) => tabs[tab] ?? const WallRequestsTabLoading();
}

/// The three tabs of the requests page. Votes change the row at once and go back when the server refuses them.
@injectable
class WallRequestsCubit extends Cubit<WallRequestsState> {
  WallRequestsCubit(this._repository) : super(WallRequestsState.initial()) {
    if (_repository case final WallRequestsRepositoryImpl repository) {
      var scope = repository.cacheScope;
      _blocks = repository.watchBlockedCreators()?.listen((_) {
        final previous = scope;
        final next = repository.cacheScope;
        if (isClosed || previous == next) return;
        scope = next;
        for (final WallRequestTab tab in _loads.keys.toList()) {
          final bool loaded = state.tab(tab) is WallRequestsTabLoaded;
          if (_addsBlock(previous, next)) {
            if (loaded) _setTab(tab, const WallRequestsTabFailed());
            continue;
          }
          if (loaded && previous.viewer == next.viewer && next.blocked is KnownBlockedCreators) {
            // The server already left out blocked people. Only an unblock can add rows.
            if (previous.blocked is KnownBlockedCreators) unawaited(load(tab));
            continue;
          }
          _setTab(tab, const WallRequestsTabLoading());
          unawaited(load(tab));
        }
      });
    }
  }

  /// A row does not say who asked, so only a new answer from the server can leave out someone just blocked.
  static bool _addsBlock(WallRequestsScope before, WallRequestsScope after) =>
      switch ((before.blocked, after.blocked)) {
        (KnownBlockedCreators(uids: final old), KnownBlockedCreators(:final uids)) =>
          before.viewer == after.viewer && !old.containsAll(uids),
        _ => false,
      };

  StreamSubscription<BlockedCreators>? _blocks;

  @override
  Future<void> close() async {
    await _blocks?.cancel();
    return super.close();
  }

  final WallRequestsRepository _repository;
  final Map<WallRequestTab, int> _loads = <WallRequestTab, int>{};
  final Map<String, int> _requestVoteVersions = <String, int>{};
  final Map<String, int> _requestHiddenVersions = <String, int>{};
  final Set<String> _pendingVotes = <String>{};
  final Set<String> _pendingHidden = <String>{};
  final Map<String, ({bool vote, WallRequestTab from})> _desiredVotes = <String, ({bool vote, WallRequestTab from})>{};
  final Map<String, ({bool voted, int voteCount})> _confirmedVotes = <String, ({bool voted, int voteCount})>{};
  final Map<String, bool> _desiredHidden = <String, bool>{};
  final Map<String, bool> _confirmedHidden = <String, bool>{};
  int _voteVersion = 0;
  int _hiddenVersion = 0;

  Future<void> load(WallRequestTab tab, {bool forceRefresh = false}) async {
    final int version = (_loads[tab] ?? 0) + 1;
    final int voteVersionAtStart = _voteVersion;
    final int hiddenVersionAtStart = _hiddenVersion;
    _loads[tab] = version;
    bool paintedCached = state.tab(tab) is WallRequestsTabLoaded;
    if (!paintedCached && _repository is WallRequestsRepositoryImpl) {
      final scope = _repository.cacheScope;
      final List<WallRequest>? cached = await _repository.readCached(tab);
      if (isClosed || _loads[tab] != version) return;
      if (cached != null && _repository.cacheScope == scope) {
        paintedCached = true;
        _setTab(
          tab,
          WallRequestsTabLoaded(
            _preserveRecentHidden(_preserveRecentVotes(cached, voteVersionAtStart), hiddenVersionAtStart),
          ),
        );
      }
    }
    if (!paintedCached) _setTab(tab, const WallRequestsTabLoading());
    final repository = _repository;
    final scope = repository is WallRequestsRepositoryImpl ? repository.cacheScope : null;
    try {
      final List<WallRequest> requests = forceRefresh
          ? await _repository.list(tab, forceRefresh: true)
          : await _repository.list(tab);
      if (_loads[tab] == version) {
        if (repository is WallRequestsRepositoryImpl && repository.cacheScope != scope) {
          return await _afterScopeChange(tab, scope!, repository.cacheScope, forceRefresh: forceRefresh);
        }
        _setTab(
          tab,
          WallRequestsTabLoaded(
            _preserveRecentHidden(_preserveRecentVotes(requests, voteVersionAtStart), hiddenVersionAtStart),
          ),
        );
      }
    } catch (error, stackTrace) {
      if (_loads[tab] == version && repository is WallRequestsRepositoryImpl && repository.cacheScope != scope) {
        return _afterScopeChange(tab, scope!, repository.cacheScope, forceRefresh: forceRefresh);
      }
      logger.w('[WallRequestsCubit] load failed', error: error, stackTrace: stackTrace);
      if (_loads[tab] == version && !paintedCached) _setTab(tab, const WallRequestsTabFailed());
    }
  }

  /// The block list or the account changed during a load, so its answer is not used.
  Future<void> _afterScopeChange(
    WallRequestTab tab,
    WallRequestsScope before,
    WallRequestsScope after, {
    required bool forceRefresh,
  }) async {
    if (isClosed) return;
    if (_addsBlock(before, after)) return _setTab(tab, const WallRequestsTabFailed());
    if (before.viewer != after.viewer) _setTab(tab, const WallRequestsTabLoading());
    await load(tab, forceRefresh: forceRefresh);
  }

  /// Inserts a newly created request or patches an upvoted duplicate into every loaded tab without refetching.
  void insertOrUpdate(WallRequest request) {
    if (isClosed) return;
    Map<WallRequestTab, WallRequestsTabState>? nextTabs;
    for (final MapEntry<WallRequestTab, WallRequestsTabState> entry in state.tabs.entries) {
      final WallRequestsTabState value = entry.value;
      if (value is! WallRequestsTabLoaded) continue;
      final List<WallRequest> existing = value.requests;
      final int index = existing.indexWhere((WallRequest r) => r.id == request.id);
      List<WallRequest>? updated;
      if (index != -1) {
        updated = List<WallRequest>.of(existing)..[index] = request;
      } else if (entry.key == WallRequestTab.newest && request.status == WallRequestStatus.open && !request.hidden) {
        updated = <WallRequest>[request, ...existing];
      } else if (entry.key == WallRequestTab.top && request.status == WallRequestStatus.open && !request.hidden) {
        updated = List<WallRequest>.of(existing);
        final int insertAt = updated.indexWhere((WallRequest r) => r.voteCount <= request.voteCount);
        if (insertAt == -1) {
          updated.add(request);
        } else {
          updated.insert(insertAt, request);
        }
      } else if (entry.key == WallRequestTab.filled && request.isFilled) {
        updated = <WallRequest>[request, ...existing];
      }
      if (updated != null) {
        nextTabs ??= Map<WallRequestTab, WallRequestsTabState>.of(state.tabs);
        nextTabs[entry.key] = WallRequestsTabLoaded(updated);
      }
    }
    if (nextTabs == null) return;
    emit(WallRequestsState(tabs: nextTabs, error: state.error));
  }

  Future<void> toggleVote(WallRequest request, WallRequestTab from) async {
    final WallRequest current = _currentRequest(request.id) ?? request;
    if (!current.canVote) return;
    final bool vote = !current.voted;
    final int optimisticCount = (current.voteCount + (vote ? 1 : -1)).clamp(0, 1 << 30);
    if (!_pendingVotes.contains(current.id)) {
      _confirmedVotes[current.id] = (voted: current.voted, voteCount: current.voteCount);
    }
    _replaceVote(current.id, voted: vote, voteCount: optimisticCount);
    _desiredVotes[current.id] = (vote: vote, from: from);
    if (!_pendingVotes.add(current.id)) return;
    try {
      while (_desiredVotes.containsKey(current.id)) {
        final ({bool vote, WallRequestTab from}) intent = _desiredVotes.remove(current.id)!;
        final ({bool voted, int voteCount}) confirmed = _confirmedVotes[current.id]!;
        if (intent.vote == confirmed.voted) break;
        final int sentOptimisticCount = _currentRequest(current.id)?.voteCount ?? optimisticCount;
        try {
          final int count = await _repository.setVote(current.id, vote: intent.vote);
          _confirmedVotes[current.id] = (voted: intent.vote, voteCount: count);
          analytics.track(WallRequestVoteToggledEvent(voted: intent.vote, tab: intent.from.wire));
          if (!_desiredVotes.containsKey(current.id) && count != sentOptimisticCount) {
            _replaceVote(current.id, voted: intent.vote, voteCount: count);
          }
        } on WallRequestException catch (e) {
          if (!_desiredVotes.containsKey(current.id)) {
            _replaceVote(current.id, voted: confirmed.voted, voteCount: confirmed.voteCount);
            _emitError(e.error);
          }
        } catch (error, stackTrace) {
          logger.w('[WallRequestsCubit] vote failed', error: error, stackTrace: stackTrace);
          if (!_desiredVotes.containsKey(current.id)) {
            _replaceVote(current.id, voted: confirmed.voted, voteCount: confirmed.voteCount);
            _emitError(WallRequestError.unknown);
          }
        }
      }
    } finally {
      _pendingVotes.remove(current.id);
      _confirmedVotes.remove(current.id);
    }
  }

  Future<void> setHidden(WallRequest request, {required bool hidden}) async {
    final WallRequest current = _currentRequest(request.id) ?? request;
    if (current.hidden == hidden && !_pendingHidden.contains(current.id)) return;
    if (!_pendingHidden.contains(current.id)) {
      _confirmedHidden[current.id] = current.hidden;
    }
    _replaceHidden(current.id, hidden: hidden);
    _desiredHidden[current.id] = hidden;
    if (!_pendingHidden.add(current.id)) return;
    try {
      while (_desiredHidden.containsKey(current.id)) {
        final bool target = _desiredHidden.remove(current.id)!;
        final bool confirmed = _confirmedHidden[current.id]!;
        if (target == confirmed) break;
        try {
          await _repository.setHidden(current.id, hidden: target);
          _confirmedHidden[current.id] = target;
        } on WallRequestException catch (e) {
          if (!_desiredHidden.containsKey(current.id)) {
            _replaceHidden(current.id, hidden: confirmed);
            _emitError(e.error);
          }
        } catch (error, stackTrace) {
          logger.w('[WallRequestsCubit] hide failed', error: error, stackTrace: stackTrace);
          if (!_desiredHidden.containsKey(current.id)) {
            _replaceHidden(current.id, hidden: confirmed);
            _emitError(WallRequestError.unknown);
          }
        }
      }
    } finally {
      _pendingHidden.remove(current.id);
      _confirmedHidden.remove(current.id);
    }
  }

  void clearError() {
    if (!isClosed && state.error != null) emit(WallRequestsState(tabs: state.tabs));
  }

  void _setTab(WallRequestTab tab, WallRequestsTabState value) {
    if (isClosed) return;
    emit(
      WallRequestsState(tabs: <WallRequestTab, WallRequestsTabState>{...state.tabs, tab: value}, error: state.error),
    );
  }

  WallRequest? _currentRequest(String id) {
    for (final WallRequestsTabState tab in state.tabs.values) {
      if (tab is! WallRequestsTabLoaded) continue;
      for (final WallRequest request in tab.requests) {
        if (request.id == id) return request;
      }
    }
    return null;
  }

  /// The same request can show in Top and New, so every tab gets the change.
  void _replaceVote(String id, {required bool voted, required int voteCount}) {
    _requestVoteVersions[id] = ++_voteVersion;
    _updateRequest(
      id,
      (WallRequest request) => request.voted == voted && request.voteCount == voteCount
          ? request
          : request.copyWith(voted: voted, voteCount: voteCount),
    );
  }

  List<WallRequest> _preserveRecentVotes(List<WallRequest> requests, int versionAtStart) => requests
      .map((WallRequest request) {
        if (!_pendingVotes.contains(request.id) && (_requestVoteVersions[request.id] ?? 0) <= versionAtStart) {
          return request;
        }
        final WallRequest? current = _currentRequest(request.id);
        return current == null ? request : request.copyWith(voted: current.voted, voteCount: current.voteCount);
      })
      .toList(growable: false);

  List<WallRequest> _preserveRecentHidden(List<WallRequest> requests, int versionAtStart) => requests
      .map((WallRequest request) {
        if (!_pendingHidden.contains(request.id) && (_requestHiddenVersions[request.id] ?? 0) <= versionAtStart) {
          return request;
        }
        final WallRequest? current = _currentRequest(request.id);
        return current == null ? request : request.copyWith(hidden: current.hidden);
      })
      .toList(growable: false);

  void _replaceHidden(String id, {required bool hidden}) {
    _requestHiddenVersions[id] = ++_hiddenVersion;
    _updateRequest(id, (WallRequest request) => request.hidden == hidden ? request : request.copyWith(hidden: hidden));
  }

  void _updateRequest(String id, WallRequest Function(WallRequest) update) {
    if (isClosed) return;
    Map<WallRequestTab, WallRequestsTabState>? nextTabs;
    for (final MapEntry<WallRequestTab, WallRequestsTabState> entry in state.tabs.entries) {
      final WallRequestsTabState value = entry.value;
      if (value is! WallRequestsTabLoaded) continue;
      final int index = value.requests.indexWhere((WallRequest r) => r.id == id);
      if (index == -1) continue;
      final WallRequest existing = value.requests[index];
      final WallRequest updated = update(existing);
      if (identical(updated, existing)) continue;
      nextTabs ??= Map<WallRequestTab, WallRequestsTabState>.of(state.tabs);
      final List<WallRequest> nextList = List<WallRequest>.of(value.requests);
      nextList[index] = updated;
      nextTabs[entry.key] = WallRequestsTabLoaded(nextList);
    }
    if (nextTabs == null) return;
    emit(WallRequestsState(tabs: nextTabs, error: state.error));
  }

  void _emitError(WallRequestError error) {
    if (!isClosed) emit(WallRequestsState(tabs: state.tabs, error: error));
  }
}
