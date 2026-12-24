import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/domain/usecases/search_users_usecase.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'user_search_event.j.dart';
part 'user_search_state.j.dart';
part 'user_search_bloc.j.freezed.dart';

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
class UserSearchBloc extends Bloc<UserSearchEvent, UserSearchState> {
  UserSearchBloc(this._searchUsersUseCase) : super(UserSearchState.initial()) {
    on<_SearchRequested>(_onSearchRequested, transformer: _restartable());
    on<_Cleared>(_onCleared);
  }

  final SearchUsersUseCase _searchUsersUseCase;

  /// Each request takes the next number. Only the newest request may write its answer.
  int _latestRequest = 0;

  /// Correlation ID for the active search query, set by the host page before dispatching [UserSearchEvent.searchRequested].
  String? activeSearchId;

  Future<void> _onSearchRequested(_SearchRequested event, Emitter<UserSearchState> emit) async {
    final int request = ++_latestRequest;
    final String? searchId = activeSearchId;
    emit(
      state.copyWith(
        status: LoadStatus.loading,
        actionStatus: ActionStatus.inProgress,
        query: event.query,
        failure: null,
      ),
    );

    final Stopwatch stopwatch = Stopwatch()..start();
    final result = await _searchUsersUseCase(SearchUsersParams(query: event.query));
    final int durationMs = (stopwatch..stop()).elapsedMilliseconds;
    if (request != _latestRequest || emit.isDone) return;

    final int queryLen = event.query.trim().length;
    result.fold(
      onSuccess: (users) {
        emit(
          state.copyWith(status: LoadStatus.success, actionStatus: ActionStatus.success, users: users, failure: null),
        );
        unawaited(
          analytics.track(
            UserSearchResultsLoadedEvent(
              queryLen: queryLen,
              resultCount: users.length,
              result: users.isEmpty ? EventResultValue.empty : EventResultValue.success,
              durationMs: durationMs,
              searchId: searchId,
            ),
          ),
        );
      },
      onFailure: (failure) {
        emit(state.copyWith(status: LoadStatus.failure, actionStatus: ActionStatus.failure, failure: failure));
        unawaited(
          analytics.track(
            UserSearchResultsLoadedEvent(
              queryLen: queryLen,
              resultCount: 0,
              result: EventResultValue.failure,
              durationMs: durationMs,
              searchId: searchId,
            ),
          ),
        );
      },
    );
  }

  void _onCleared(_Cleared event, Emitter<UserSearchState> emit) {
    _latestRequest++;
    activeSearchId = null;
    emit(UserSearchState.initial());
  }
}
