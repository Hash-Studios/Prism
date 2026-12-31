import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/draw/data/repositories/draw_repository_impl.dart';
import 'package:Prism/features/draw/domain/entities/draw_entity.dart';
import 'package:Prism/features/draw/domain/repositories/draw_repository.dart';
import 'package:Prism/features/leaderboard/domain/week_key.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'draw_event.j.dart';
part 'draw_state.j.dart';
part 'draw_bloc.j.freezed.dart';

@injectable
class DrawBloc extends Bloc<DrawEvent, DrawState> {
  DrawBloc(this._repository) : super(DrawState.initial()) {
    on<_Started>((_, emit) => _load(emit, paintCacheFirst: true));
    on<_Refreshed>(_onRefreshed);
    on<_TicketRequested>(_onTicketRequested);
    on<_BlocksChanged>(_onBlocksChanged);
    if (_repository case final DrawRepositoryImpl repository) {
      _blocks = repository.watchBlockChanges()?.listen((_) {
        if (!isClosed) add(const _BlocksChanged());
      });
    }
  }

  StreamSubscription<bool>? _blocks;
  int _blocksVersion = 0;

  @override
  Future<void> close() async {
    await _blocks?.cancel();
    return super.close();
  }

  Future<void> _onBlocksChanged(_BlocksChanged _, Emitter<DrawState> emit) async {
    _blocksVersion++;
    await _repaintWinners(emit);
  }

  /// Only the winner names depend on the block list, and the saved copies hold them.
  Future<void> _repaintWinners(Emitter<DrawState> emit) async {
    final DrawEntity? draw = state.draw;
    final DrawRepository repository = _repository;
    if (draw == null || repository is! DrawRepositoryImpl) return;
    emit(state.copyWith(draw: draw.copyWith(winnerName: null, winnerUid: null), lastWinner: null));
    final int blocksVersion = _blocksVersion;
    final (DrawEntity? current, DrawEntity? settled) = await (
      repository.readCachedCurrent(draw.weekKey),
      repository.readCachedLastSettled(),
    ).wait;
    if (emit.isDone || blocksVersion != _blocksVersion) return;
    emit(
      state.copyWith(
        draw: state.draw?.copyWith(winnerName: current?.winnerName, winnerUid: current?.winnerUid),
        lastWinner: settled ?? state.lastWinner,
      ),
    );
  }

  Future<void> _onRefreshed(_Refreshed event, Emitter<DrawState> emit) async {
    try {
      await _load(emit);
    } finally {
      event.completion?.complete();
    }
  }

  final DrawRepository _repository;
  bool _viewTracked = false;
  ({String uid, String weekKey, int count})? _boughtTickets;

  int? _purchaseCount(String uid, String weekKey) => switch (_boughtTickets) {
    (uid: final owner, weekKey: final week, count: final count) when owner == uid && week == weekKey => count,
    _ => null,
  };

  Future<void> _load(Emitter<DrawState> emit, {bool paintCacheFirst = false}) async {
    final String weekKey = isoWeekKey(DateTime.now().toUtc());
    final String uid = app_state.prismUser.id;
    bool paintedCached = state.draw != null;
    final int blocksVersion = _blocksVersion;
    if (paintCacheFirst && !paintedCached && _repository is DrawRepositoryImpl) {
      final cached = await (
        _repository.readCachedCurrent(weekKey),
        _repository.readCachedLastSettled(),
        _repository.readCachedMyTickets(weekKey, uid),
      ).wait;
      if (emit.isDone || app_state.prismUser.id != uid) return;
      final DrawEntity? cachedDraw = cached.$1;
      if (cachedDraw != null) {
        paintedCached = true;
        final int cachedTickets = math.max(cached.$3 ?? state.myTickets, _purchaseCount(uid, weekKey) ?? 0);
        if (!_viewTracked) {
          _viewTracked = true;
          unawaited(
            analytics.track(
              DrawActionEvent(action: 'page_viewed', weekKey: cachedDraw.weekKey, myTickets: cachedTickets),
            ),
          );
        }
        emit(
          state.copyWith(
            status: LoadStatus.success,
            draw: cachedDraw,
            lastWinner: cached.$2 ?? state.lastWinner,
            myTickets: cachedTickets,
          ),
        );
      }
    }
    if (!paintedCached) {
      emit(state.copyWith(status: LoadStatus.loading));
    }
    final int? boughtBeforeRead = _purchaseCount(uid, weekKey);
    final results = await (
      _repository.fetchCurrent(weekKey),
      _repository.fetchLastSettled(),
      _repository.fetchMyTickets(weekKey, uid),
    ).wait;
    if (emit.isDone || app_state.prismUser.id != uid) return;
    DrawEntity? draw = results.$1.data;
    if (draw == null) {
      unawaited(analytics.track(DrawActionEvent(action: 'load_failed', weekKey: weekKey)));
      if (!paintedCached) emit(state.copyWith(status: LoadStatus.failure));
      return;
    }
    final int? bought = _purchaseCount(uid, weekKey);
    // The server only increments a user's count within a week. An older read cannot undo a confirmed purchase.
    final int myTickets = math.max(results.$3.data ?? state.myTickets, bought ?? 0);
    final DrawEntity? visible = state.draw;
    if (bought != null && bought != boughtBeforeRead && visible != null && visible.weekKey == draw.weekKey) {
      draw = draw.copyWith(
        tickets: math.max(draw.tickets, visible.tickets),
        participants: math.max(draw.participants, visible.participants),
      );
    }
    if (!_viewTracked) {
      _viewTracked = true;
      unawaited(analytics.track(DrawActionEvent(action: 'page_viewed', weekKey: draw.weekKey, myTickets: myTickets)));
    }
    if (blocksVersion == _blocksVersion) {
      emit(state.copyWith(status: LoadStatus.success, draw: draw, lastWinner: results.$2.data, myTickets: myTickets));
      return;
    }
    // A winner that was read before a block can still be in these results.
    draw = draw.copyWith(winnerName: null, winnerUid: null);
    emit(state.copyWith(status: LoadStatus.success, draw: draw, lastWinner: null, myTickets: myTickets));
    await _repaintWinners(emit);
  }

  Future<void> _onTicketRequested(_TicketRequested event, Emitter<DrawState> emit) async {
    if (state.busy) return;
    final Stopwatch timer = Stopwatch()..start();
    unawaited(
      analytics.track(
        DrawActionEvent(action: 'ticket_attempt', weekKey: state.draw?.weekKey, myTickets: state.myTickets),
      ),
    );
    emit(state.copyWith(busy: true, purchase: null));
    final String uid = app_state.prismUser.id;
    final DrawTicketResult result = await CoinsService.instance.buyDrawTicket();
    if (emit.isDone) return;
    if (uid != app_state.prismUser.id) {
      emit(state.copyWith(busy: false));
      return;
    }
    if (result.outcome == DrawTicketOutcome.bought) {
      unawaited(
        analytics.track(
          DrawTicketBoughtEvent(
            weekKey: result.weekKey,
            tickets: result.tickets,
            cost: result.cost,
            durationMs: timer.elapsedMilliseconds,
          ),
        ),
      );
      final DrawEntity? draw = state.draw;
      final String weekKey = result.weekKey;
      final int count = math.max(result.tickets, _purchaseCount(uid, weekKey) ?? 0);
      _boughtTickets = (uid: uid, weekKey: weekKey, count: count);
      emit(
        state.copyWith(
          busy: false,
          purchase: result,
          myTickets: count,
          draw: draw?.copyWith(
            tickets: draw.tickets + 1,
            participants: state.myTickets == 0 ? draw.participants + 1 : draw.participants,
          ),
        ),
      );
    } else {
      unawaited(
        analytics.track(
          DrawActionEvent(
            action: 'ticket_refused',
            weekKey: state.draw?.weekKey,
            reason: result.outcome.name,
            myTickets: state.myTickets,
          ),
        ),
      );
      emit(state.copyWith(busy: false, purchase: result));
    }
  }
}

class _BlocksChanged with _$DrawEvent implements DrawEvent {
  const _BlocksChanged();
}
