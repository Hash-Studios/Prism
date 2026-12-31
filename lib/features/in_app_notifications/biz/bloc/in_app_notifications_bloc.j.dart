import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/features/in_app_notifications/domain/repositories/notifications_repository.dart';
import 'package:Prism/features/in_app_notifications/domain/usecases/notifications_usecases.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'in_app_notifications_event.j.dart';
part 'in_app_notifications_state.j.dart';
part 'in_app_notifications_bloc.j.freezed.dart';

@lazySingleton
class InAppNotificationsBloc extends Bloc<InAppNotificationsEvent, InAppNotificationsState> {
  InAppNotificationsBloc(
    this._fetchNotificationsUseCase,
    this._markNotificationAsReadUseCase,
    this._deleteNotificationUseCase,
    this._deleteNotificationsByIdsUseCase,
    this._clearNotificationsUseCase,
    this._markAllNotificationsAsReadUseCase,
    this._restoreNotificationsUseCase,
  ) : super(InAppNotificationsState.initial()) {
    on<_Started>(_onStarted);
    on<_LocalReloadRequested>(_onLocalReloadRequested);
    on<_RefreshRequested>(_onRefreshRequested);
    on<_MarkReadRequested>(_onMarkReadRequested);
    on<_DeleteRequested>(_onDeleteRequested);
    on<_DeleteManyRequested>(_onDeleteManyRequested);
    on<_ClearRequested>(_onClearRequested);
    on<_MarkAllReadRequested>(_onMarkAllReadRequested);
    on<_RestoreRequested>(_onRestoreRequested);
  }

  final FetchNotificationsUseCase _fetchNotificationsUseCase;
  final MarkNotificationAsReadUseCase _markNotificationAsReadUseCase;
  final DeleteNotificationUseCase _deleteNotificationUseCase;
  final DeleteNotificationsByIdsUseCase _deleteNotificationsByIdsUseCase;
  final ClearNotificationsUseCase _clearNotificationsUseCase;
  final MarkAllNotificationsAsReadUseCase _markAllNotificationsAsReadUseCase;
  final RestoreNotificationsUseCase _restoreNotificationsUseCase;

  Future<void> _mutationTail = Future<void>.value();
  int _loadGeneration = 0;
  int _mutationGeneration = 0;

  static int _countUnread(List<InAppNotificationEntity> items) => items.where((item) => !item.read).length;

  static List<InAppNotificationEntity> _mergeNewestFirst(
    List<InAppNotificationEntity> preferred,
    List<InAppNotificationEntity> existing,
  ) {
    final Map<String, InAppNotificationEntity> byId = <String, InAppNotificationEntity>{
      for (final InAppNotificationEntity item in preferred) item.id: item,
    };
    for (final InAppNotificationEntity item in existing) {
      byId.putIfAbsent(item.id, () => item);
    }
    return byId.values.toList(growable: false)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<T> _serializeMutation<T>(Future<T> Function() operation) {
    final Future<T> result = _mutationTail.then((_) => operation());
    _mutationTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _onStarted(_Started event, Emitter<InAppNotificationsState> emit) async {
    if (!event.syncRemote) {
      return _fetch(syncRemote: false, force: false, emit: emit);
    }
    // Paint the local inbox immediately before remote sync so offline/slow opens show cached items at 0ms.
    final Result<List<InAppNotificationEntity>> local = await _serializeMutation(
      () => _fetchNotificationsUseCase(const FetchNotificationsParams(syncRemote: false)),
    );
    if (local.failure is NotificationsBlockListUnavailable || (local.data?.isNotEmpty ?? false)) {
      _apply(local, emit);
    } else {
      emit(state.copyWith(status: LoadStatus.loading, actionStatus: ActionStatus.inProgress, failure: null));
    }
    final Result<List<InAppNotificationEntity>> remote = await _serializeMutation(
      () => _fetchNotificationsUseCase(const FetchNotificationsParams(syncRemote: true)),
    );
    _apply(remote, emit, failLoad: true);
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<InAppNotificationsState> emit) {
    return _fetch(syncRemote: true, force: true, emit: emit);
  }

  Future<void> _onLocalReloadRequested(_LocalReloadRequested event, Emitter<InAppNotificationsState> emit) async {
    final Result<List<InAppNotificationEntity>> result = await _serializeMutation(
      () => _fetchNotificationsUseCase(const FetchNotificationsParams(syncRemote: false)),
    );
    _apply(result, emit);
  }

  Future<void> _fetch({
    required bool syncRemote,
    required bool force,
    required Emitter<InAppNotificationsState> emit,
  }) async {
    emit(state.copyWith(status: LoadStatus.loading, actionStatus: ActionStatus.inProgress, failure: null));
    final Result<List<InAppNotificationEntity>> result = await _serializeMutation(
      () => _fetchNotificationsUseCase(FetchNotificationsParams(syncRemote: syncRemote, force: force)),
    );
    _apply(result, emit, failLoad: true);
  }

  Future<void> _applyOptimistic({
    required Emitter<InAppNotificationsState> emit,
    required List<InAppNotificationEntity> nextItems,
    required List<InAppNotificationEntity> Function(List<InAppNotificationEntity> current) rollbackConcurrent,
    required Future<Result<List<InAppNotificationEntity>>> Function() persist,
  }) async {
    final List<InAppNotificationEntity> previousItems = state.items;
    final int loadGeneration = _loadGeneration;
    final int mutationGeneration = ++_mutationGeneration;
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.success,
        items: nextItems,
        unreadCount: _countUnread(nextItems),
        failure: null,
      ),
    );
    final Result<List<InAppNotificationEntity>> result = await _serializeMutation(persist);
    result.fold(
      onSuccess: (_) {},
      onFailure: (failure) {
        if (_loadGeneration != loadGeneration || failure.message.toLowerCase().contains('session changed')) {
          emit(state.copyWith(actionStatus: ActionStatus.failure, failure: failure));
          return;
        }
        final List<InAppNotificationEntity> restored = _mutationGeneration == mutationGeneration
            ? previousItems
            : rollbackConcurrent(state.items);
        emit(
          state.copyWith(
            items: restored,
            unreadCount: _countUnread(restored),
            actionStatus: ActionStatus.failure,
            failure: failure,
          ),
        );
      },
    );
  }

  Future<void> _onMarkReadRequested(_MarkReadRequested event, Emitter<InAppNotificationsState> emit) async {
    final InAppNotificationEntity? previous = state.items.where((item) => item.id == event.id).firstOrNull;
    final List<InAppNotificationEntity> nextItems = state.items
        .map((item) => item.id == event.id ? item.copyWith(read: true) : item)
        .toList(growable: false);
    await _applyOptimistic(
      emit: emit,
      nextItems: nextItems,
      rollbackConcurrent: (current) => previous == null
          ? current
          : current
                .map((item) => item.id == event.id ? item.copyWith(read: previous.read) : item)
                .toList(growable: false),
      persist: () => _markNotificationAsReadUseCase(MarkNotificationAsReadParams(id: event.id, reload: false)),
    );
  }

  Future<void> _onDeleteRequested(_DeleteRequested event, Emitter<InAppNotificationsState> emit) async {
    final List<InAppNotificationEntity> removed = state.items
        .where((item) => item.id == event.id)
        .toList(growable: false);
    final List<InAppNotificationEntity> nextItems = state.items
        .where((item) => item.id != event.id)
        .toList(growable: false);
    await _applyOptimistic(
      emit: emit,
      nextItems: nextItems,
      rollbackConcurrent: (current) => removed.isEmpty ? current : _mergeNewestFirst(removed, current),
      persist: () => _deleteNotificationUseCase(DeleteNotificationParams(id: event.id, reload: false)),
    );
  }

  Future<void> _onDeleteManyRequested(_DeleteManyRequested event, Emitter<InAppNotificationsState> emit) async {
    final Set<String> idSet = event.ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    final List<InAppNotificationEntity> removed = state.items
        .where((item) => idSet.contains(item.id))
        .toList(growable: false);
    final List<InAppNotificationEntity> nextItems = state.items
        .where((item) => !idSet.contains(item.id))
        .toList(growable: false);
    await _applyOptimistic(
      emit: emit,
      nextItems: nextItems,
      rollbackConcurrent: (current) => removed.isEmpty ? current : _mergeNewestFirst(removed, current),
      persist: () => _deleteNotificationsByIdsUseCase(DeleteNotificationsByIdsParams(ids: event.ids, reload: false)),
    );
  }

  Future<void> _onClearRequested(_ClearRequested event, Emitter<InAppNotificationsState> emit) async {
    final List<InAppNotificationEntity> cleared = state.items;
    await _applyOptimistic(
      emit: emit,
      nextItems: const <InAppNotificationEntity>[],
      rollbackConcurrent: (current) => cleared.isEmpty ? current : _mergeNewestFirst(cleared, current),
      persist: () => _clearNotificationsUseCase(const NoParams()),
    );
  }

  Future<void> _onMarkAllReadRequested(_MarkAllReadRequested event, Emitter<InAppNotificationsState> emit) async {
    final Set<String> previouslyUnread = state.items.where((item) => !item.read).map((item) => item.id).toSet();
    final List<InAppNotificationEntity> nextItems = state.items
        .map((item) => item.read ? item : item.copyWith(read: true))
        .toList(growable: false);
    await _applyOptimistic(
      emit: emit,
      nextItems: nextItems,
      rollbackConcurrent: (current) => current
          .map((item) => previouslyUnread.contains(item.id) ? item.copyWith(read: false) : item)
          .toList(growable: false),
      persist: () => _markAllNotificationsAsReadUseCase(const NoParams()),
    );
  }

  Future<void> _onRestoreRequested(_RestoreRequested event, Emitter<InAppNotificationsState> emit) async {
    final Set<String> existingIds = state.items.map((item) => item.id).toSet();
    final Set<String> addedIds = event.items.map((item) => item.id).where((id) => !existingIds.contains(id)).toSet();
    final List<InAppNotificationEntity> nextItems = _mergeNewestFirst(event.items, state.items);
    await _applyOptimistic(
      emit: emit,
      nextItems: nextItems,
      rollbackConcurrent: (current) => current.where((item) => !addedIds.contains(item.id)).toList(growable: false),
      persist: () => _restoreNotificationsUseCase(RestoreNotificationsParams(items: event.items, reload: false)),
    );
  }

  /// Publishes the new item list, or the failure. [failLoad] also marks the whole load as failed.
  void _apply(
    Result<List<InAppNotificationEntity>> result,
    Emitter<InAppNotificationsState> emit, {
    bool failLoad = false,
  }) {
    result.fold(
      onSuccess: (items) {
        _loadGeneration++;
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            items: items,
            unreadCount: _countUnread(items),
            failure: null,
          ),
        );
      },
      onFailure: (failure) {
        final bool hideItems = failure is NotificationsBlockListUnavailable;
        if (hideItems) _loadGeneration++;
        emit(
          state.copyWith(
            status: failLoad || hideItems ? LoadStatus.failure : state.status,
            actionStatus: ActionStatus.failure,
            items: hideItems ? const <InAppNotificationEntity>[] : state.items,
            unreadCount: hideItems ? 0 : state.unreadCount,
            failure: failure,
          ),
        );
      },
    );
  }
}
