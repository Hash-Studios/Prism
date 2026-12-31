import 'dart:async';
import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/weekly_challenges/data/weekly_challenges_repository_impl.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

class WeeklyChallengesState {
  const WeeklyChallengesState({
    this.detail,
    this.current,
    this.past = const [],
    this.loading = true,
    this.failed = false,
    this.error,
    this.sort = ChallengeSort.top,
  });
  final ChallengeDetail? detail;
  final WeeklyChallenge? current;
  final List<WeeklyChallenge> past;
  final bool loading;
  final bool failed;
  final ChallengeError? error;
  final ChallengeSort sort;
}

@injectable
class WeeklyChallengesCubit extends Cubit<WeeklyChallengesState> {
  WeeklyChallengesCubit(this._repository) : super(const WeeklyChallengesState()) {
    if (_repository case final WeeklyChallengesRepositoryImpl repository) {
      _visibleScope = repository.cacheScope;
      bool wasUnknown = repository.cacheScope.blocked is UnknownBlockedCreators;
      _blocks = repository.watchBlockedCreators().listen((blocked) {
        _refreshVisibility();
        // Nothing saved could paint, and a finished load hid every entry. The repository joins a call in flight.
        if (wasUnknown && blocked is KnownBlockedCreators && !isClosed) unawaited(_reload?.call());
        wasUnknown = blocked is UnknownBlockedCreators;
      });
    }
  }
  final WeeklyChallengesRepository _repository;
  int _load = 0;
  int _voteVersion = 0;
  String? _challengeId;
  int _challengeVersion = 0;
  final Map<String, int> _versions = {};
  final Set<String> _pending = {};
  final Map<String, ({bool voted, int count})> _votes = {};
  String? _viewed;
  Timer? _closeTimer;
  StreamSubscription<BlockedCreators>? _blocks;
  Future<void> Function()? _reload;
  ({String viewer, BlockedCreators blocked})? _visibleScope;

  ({String viewer, BlockedCreators blocked})? get _scope => switch (_repository) {
    final WeeklyChallengesRepositoryImpl repository => repository.cacheScope,
    _ => null,
  };

  void _refreshVisibility() {
    final scope = _scope;
    if (isClosed || scope == _visibleScope) return;
    if (scope?.viewer != _visibleScope?.viewer) {
      _emitVisible(WeeklyChallengesState(loading: false, sort: state.sort));
    } else {
      _emitVisible(state);
    }
  }

  void _emitVisible(WeeklyChallengesState next) {
    final scope = _scope;
    _visibleScope = scope;
    if (scope == null) {
      emit(next);
      return;
    }
    emit(
      WeeklyChallengesState(
        detail: next.detail == null ? null : WeeklyChallengesRepositoryImpl.filterDetail(next.detail!, scope.blocked),
        current: next.current == null
            ? null
            : WeeklyChallengesRepositoryImpl.filterChallenge(next.current!, scope.blocked),
        past: WeeklyChallengesRepositoryImpl.filterChallenges(next.past, scope.blocked),
        loading: next.loading,
        failed: next.failed,
        error: next.error,
        sort: next.sort,
      ),
    );
  }

  bool _isCurrentLoad(int version, String? viewer) {
    if (isClosed || version != _load) return false;
    _refreshVisibility();
    return viewer == _scope?.viewer;
  }

  Future<void> loadOpen({DateTime Function()? clock}) async {
    _reload = () => loadOpen(clock: clock);
    _refreshVisibility();
    final String? viewer = _scope?.viewer;
    final version = ++_load;
    WeeklyChallenge? currentHint = state.current;
    bool paintedFromDisk = false;
    if (currentHint == null && _repository is WeeklyChallengesRepositoryImpl) {
      final List<WeeklyChallenge>? cached = await _repository.readCachedList(past: false);
      if (!_isCurrentLoad(version, viewer)) return;
      if (cached != null) {
        final now = (clock?.call() ?? DateTime.now()).toUtc();
        currentHint = cached.where((row) => row.isOpenAt(now)).firstOrNull;
        if (currentHint != null) {
          paintedFromDisk = true;
          _emitVisible(WeeklyChallengesState(current: currentHint, loading: false));
        }
      }
    }
    if (!paintedFromDisk) {
      // Keep the open challenge while it reloads. Clearing it unmounts the Home chip, and the chip reloads on mount,
      // so a clear here loops the list call.
      _emitVisible(WeeklyChallengesState(current: currentHint));
    }
    try {
      final rows = await _repository.list(past: false);
      if (!_isCurrentLoad(version, viewer)) return;
      _closeTimer?.cancel();
      final now = (clock?.call() ?? DateTime.now()).toUtc();
      final current = rows.where((row) => row.isOpenAt(now)).firstOrNull;
      _emitVisible(WeeklyChallengesState(current: current, loading: false));
      if (current != null) {
        _closeTimer = Timer(current.closesAt.difference(now), () {
          if (!isClosed && state.current?.id == current.id && state.current?.closesAt == current.closesAt) {
            _emitVisible(WeeklyChallengesState(loading: state.loading));
          }
        });
      }
    } catch (_) {
      if (_isCurrentLoad(version, viewer)) {
        _closeTimer?.cancel();
        if (paintedFromDisk && currentHint != null) {
          _emitVisible(WeeklyChallengesState(current: currentHint, loading: false));
        } else {
          _emitVisible(const WeeklyChallengesState(loading: false, failed: true));
        }
      }
    }
  }

  @override
  Future<void> close() async {
    _closeTimer?.cancel();
    await _blocks?.cancel();
    return super.close();
  }

  Future<void> load(String id, {ChallengeSort? sort, bool forceRefresh = false}) async {
    _reload = () => load(id);
    _refreshVisibility();
    final String? viewer = _scope?.viewer;
    final bool changed = _challengeId != id;
    if (changed) {
      _challengeId = id;
      _challengeVersion++;
      _pending.clear();
      _votes.clear();
      _versions.clear();
    }
    _closeTimer?.cancel();
    final int version = ++_load;
    final int votes = _voteVersion;
    final ChallengeSort selected = sort ?? (changed ? ChallengeSort.top : state.sort);
    final bool isSortSwitch = sort != null && !changed && state.detail != null && state.sort != sort;
    final List<WeeklyChallenge> preservedPast = state.past;
    final bool reusePast = !forceRefresh && isSortSwitch && preservedPast.isNotEmpty;
    bool paintedCached = isSortSwitch;
    if (isSortSwitch) {
      // Preserve existing detail and past rows while resorting so the page does not flash back to a skeleton.
      _emitVisible(
        WeeklyChallengesState(
          detail: state.detail,
          current: state.current,
          past: preservedPast,
          loading: false,
          sort: selected,
        ),
      );
    } else if (_repository is WeeklyChallengesRepositoryImpl) {
      final cached = await (_repository.readCachedDetail(id, selected), _repository.readCachedList(past: true)).wait;
      if (!_isCurrentLoad(version, viewer)) return;
      if (cached.$1 != null) {
        paintedCached = true;
        _emitVisible(
          WeeklyChallengesState(
            detail: cached.$1,
            current: state.current,
            past: cached.$2 ?? preservedPast,
            loading: false,
            sort: selected,
          ),
        );
      } else {
        _emitVisible(WeeklyChallengesState(sort: selected));
      }
    } else {
      _emitVisible(WeeklyChallengesState(sort: selected));
    }
    try {
      final Future<ChallengeDetail> detailFuture = forceRefresh && _repository is WeeklyChallengesRepositoryImpl
          ? _repository.get(id, selected, forceRefresh: true)
          : _repository.get(id, selected);
      final Future<({List<WeeklyChallenge>? rows, Object? error})> pastFuture = reusePast
          ? Future<({List<WeeklyChallenge>? rows, Object? error})>.value((rows: preservedPast, error: null))
          : (forceRefresh && _repository is WeeklyChallengesRepositoryImpl
                    ? _repository.list(past: true, forceRefresh: true)
                    : _repository.list(past: true))
                .then<({List<WeeklyChallenge>? rows, Object? error})>(
                  (List<WeeklyChallenge> rows) => (rows: rows, error: null),
                  onError: (Object error) => (rows: null, error: error),
                );
      final ChallengeDetail detail = await detailFuture;
      final ({List<WeeklyChallenge>? rows, Object? error}) pastOutcome = await pastFuture;
      if (pastOutcome.error != null) throw pastOutcome.error!;
      final List<WeeklyChallenge> past = pastOutcome.rows!;
      final WeeklyChallenge? next = detail.challenge.isOpenAt(DateTime.now().toUtc()) ? null : await _openOther(id);
      if (!_isCurrentLoad(version, viewer)) return;
      final entries = detail.entries
          .map((entry) {
            final recent = _votes[entry.id];
            return recent != null && (_pending.contains(entry.id) || (_versions[entry.id] ?? 0) > votes)
                ? entry.copyWith(voted: recent.voted, voteCount: recent.count)
                : entry;
          })
          .toList(growable: false);
      _emitVisible(
        WeeklyChallengesState(
          detail: ChallengeDetail(challenge: detail.challenge, entries: entries, myEntryCount: detail.myEntryCount),
          current: next,
          past: past,
          loading: false,
          sort: selected,
        ),
      );
      if (_viewed != id) {
        _viewed = id;
        analytics.track(
          ChallengeViewedEvent(
            challengeId: id,
            state: detail.challenge.state.name,
            entryCount: entries.length,
            myEntryCount: detail.myEntryCount,
          ),
        );
      }
    } on ChallengeException catch (e) {
      if (_isCurrentLoad(version, viewer)) {
        unawaited(analytics.track(ChallengeActionEvent(action: 'load_failed', challengeId: id, detail: e.error.name)));
        if (!paintedCached || e.error != ChallengeError.unknown) {
          _emitVisible(WeeklyChallengesState(loading: false, failed: true, error: e.error, sort: selected));
        }
      }
    } catch (_) {
      if (_isCurrentLoad(version, viewer)) {
        unawaited(
          analytics.track(
            ChallengeActionEvent(action: 'load_failed', challengeId: id, detail: ChallengeError.unknown.name),
          ),
        );
        if (!paintedCached) {
          _emitVisible(
            WeeklyChallengesState(loading: false, failed: true, error: ChallengeError.unknown, sort: selected),
          );
        }
      }
    }
  }

  /// The open challenge other than [id], so a page for an ended one can point to it. A failure gives null.
  Future<WeeklyChallenge?> _openOther(String id) async {
    try {
      final rows = await _repository.list(past: false);
      final now = DateTime.now().toUtc();
      return rows.where((row) => row.id != id && row.isOpenAt(now)).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  /// The top entries of a finished challenge, for the empty state of a new one. A failure gives an empty list.
  Future<List<ChallengeEntry>> topEntries(String id, {int count = 4}) async {
    try {
      final detail = await _repository.get(id, ChallengeSort.top);
      return detail.entries.where((entry) => entry.wall != null).take(count).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> toggleVote(ChallengeEntry entry) async {
    final detail = state.detail;
    final current = detail?.entries.where((row) => row.id == entry.id).firstOrNull;
    if (detail == null ||
        current == null ||
        current.mine ||
        !detail.challenge.isOpenAt(DateTime.now().toUtc()) ||
        !_pending.add(entry.id)) {
      return;
    }
    final challengeVersion = _challengeVersion;
    final bool vote = !current.voted;
    final String sortMode = state.sort.name;
    _replace(current.id, vote, current.voteCount + (vote ? 1 : -1));
    try {
      final result = await _repository.setVote(detail.challenge.id, current.id, vote: vote);
      if (!isClosed && challengeVersion == _challengeVersion) {
        _replace(current.id, result.voted, result.voteCount);
      }
      analytics.track(
        result.voted
            ? ChallengeVotedEvent(challengeId: detail.challenge.id, entryId: current.id, sortMode: sortMode)
            : ChallengeUnvotedEvent(challengeId: detail.challenge.id, entryId: current.id, sortMode: sortMode),
      );
    } catch (e) {
      if (isClosed || challengeVersion != _challengeVersion) return;
      final ChallengeError voteError = e is ChallengeException ? e.error : ChallengeError.unknown;
      unawaited(
        analytics.track(
          ChallengeActionEvent(action: 'vote_failed', challengeId: detail.challenge.id, detail: voteError.name),
        ),
      );
      _replace(current.id, current.voted, current.voteCount, error: voteError);
      if (e is ChallengeException &&
          [ChallengeError.missing, ChallengeError.closed, ChallengeError.signedOut].contains(e.error)) {
        await load(detail.challenge.id);
      }
    } finally {
      if (challengeVersion == _challengeVersion) _pending.remove(current.id);
    }
  }

  void _replace(String id, bool voted, int count, {ChallengeError? error}) {
    if (isClosed) return;
    _versions[id] = ++_voteVersion;
    _votes[id] = (voted: voted, count: count);
    final detail = state.detail;
    if (detail == null) return;
    emit(
      WeeklyChallengesState(
        detail: ChallengeDetail(
          challenge: detail.challenge,
          entries: detail.entries
              .map((entry) => entry.id == id ? entry.copyWith(voted: voted, voteCount: count) : entry)
              .toList(growable: false),
          myEntryCount: detail.myEntryCount,
        ),
        current: state.current,
        past: state.past,
        loading: state.loading,
        sort: state.sort,
        error: error,
      ),
    );
  }
}
