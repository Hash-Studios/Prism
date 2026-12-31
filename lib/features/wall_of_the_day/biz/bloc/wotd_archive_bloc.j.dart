import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:Prism/features/wall_of_the_day/domain/usecases/fetch_wotd_archive_usecase.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'wotd_archive_event.j.dart';
part 'wotd_archive_state.j.dart';
part 'wotd_archive_bloc.j.freezed.dart';

@injectable
class WotdArchiveBloc extends Bloc<WotdArchiveEvent, WotdArchiveState> {
  WotdArchiveBloc(this._fetchWotdArchiveUseCase) : super(WotdArchiveState.initial()) {
    on<_Started>((event, emit) => _load(emit, allowCache: true));
    on<_RefreshRequested>((event, emit) => _load(emit, allowCache: false));
  }

  final FetchWotdArchiveUseCase _fetchWotdArchiveUseCase;
  int _latestRequestId = 0;

  /// Paints cached picks immediately on initial load, then reconciles with the network. Keeps picks on screen while a
  /// refresh runs and when it fails.
  Future<void> _load(Emitter<WotdArchiveState> emit, {required bool allowCache}) async {
    final int requestId = ++_latestRequestId;
    List<WotdPastPick>? cached;
    if (allowCache && state.picks.isEmpty) {
      try {
        cached = await _fetchWotdArchiveUseCase.readCached();
      } catch (_) {}
      if (emit.isDone || requestId != _latestRequestId) return;
    }
    if (cached != null && cached.isNotEmpty && state.picks.isEmpty) {
      emit(state.copyWith(status: LoadStatus.success, picks: cached, failure: null));
    } else {
      emit(state.copyWith(status: LoadStatus.loading, failure: null));
    }
    final Stopwatch stopwatch = Stopwatch()..start();
    final result = await _fetchWotdArchiveUseCase(const NoParams(), forceRefresh: !allowCache);
    final int loadMs = (stopwatch..stop()).elapsedMilliseconds;
    if (requestId != _latestRequestId) return;
    final String sourceContext = allowCache ? 'wotd_archive_initial' : 'wotd_archive_refresh';
    result.fold(
      onSuccess: (picks) {
        emit(state.copyWith(status: LoadStatus.success, picks: picks));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.wotdArchivePage,
              result: picks.isEmpty ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: loadMs,
              sourceContext: sourceContext,
              itemCount: picks.length,
            ),
          ),
        );
      },
      onFailure: (failure) {
        emit(state.copyWith(status: LoadStatus.failure, failure: failure));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: AnalyticsSurfaceValue.wotdArchivePage,
              result: EventResultValue.failure,
              loadTimeMs: loadMs,
              sourceContext: sourceContext,
              reason: AnalyticsReasonValue.error,
              errorCode: failure.code,
            ),
          ),
        );
      },
    );
  }
}
