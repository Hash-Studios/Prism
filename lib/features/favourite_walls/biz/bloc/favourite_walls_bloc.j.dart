import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/usecases/favourite_walls_usecases.dart';
import 'package:Prism/logger/logger.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'favourite_walls_event.j.dart';
part 'favourite_walls_state.j.dart';
part 'favourite_walls_bloc.j.freezed.dart';

@injectable
class FavouriteWallsBloc extends Bloc<FavouriteWallsEvent, FavouriteWallsState> {
  FavouriteWallsBloc(
    this._fetchFavouriteWallsUseCase,
    this._toggleFavouriteWallUseCase,
    this._clearFavouriteWallsUseCase,
    this._setFavouritePinUseCase, {
    RestoreFavouriteWallsUseCase? restoreFavouriteWallsUseCase,
  }) : _restoreFavouriteWallsUseCase = restoreFavouriteWallsUseCase,
       super(FavouriteWallsState.initial()) {
    on<_Started>((event, emit) => _persistSerial(() => _onStarted(event, emit), emit, event.operationId, isLoad: true));
    on<_Synced>(_onSynced);
    on<_RefreshRequested>(
      (event, emit) => _persistSerial(() => _onRefreshRequested(event, emit), emit, event.operationId, isLoad: true),
    );
    on<_ToggleRequested>(_onToggleRequested);
    on<_ClearRequested>(_onClearRequested);
    on<_SortChanged>((event, emit) => emit(state.copyWith(sort: event.sort)));
    on<_SourceFilterChanged>((event, emit) => emit(state.copyWith(sourceFilter: event.source)));
    on<_QueryChanged>((event, emit) => emit(state.copyWith(query: event.query)));
    on<_RemoveRequested>(_onRemoveRequested);
    on<_RestoreRequested>(_onRestoreRequested);
    on<_PinRequested>(_onPinRequested);
  }

  final FetchFavouriteWallsUseCase _fetchFavouriteWallsUseCase;
  final ToggleFavouriteWallUseCase _toggleFavouriteWallUseCase;
  final ClearFavouriteWallsUseCase _clearFavouriteWallsUseCase;
  final SetFavouritePinUseCase _setFavouritePinUseCase;
  final RestoreFavouriteWallsUseCase? _restoreFavouriteWallsUseCase;

  Future<void>? _queueTail;
  int _accountGeneration = 0;
  final Map<String, int> _keyGeneration = <String, int>{};
  final Map<String, int> _inFlightKeyCount = <String, int>{};
  final Map<String, FavouriteWallEntity?> _confirmedKeyBaseline = <String, FavouriteWallEntity?>{};
  final Map<String, int> _pinGeneration = <String, int>{};
  final Map<String, int> _inFlightPinCount = <String, int>{};
  final Map<String, DateTime?> _confirmedPinBaseline = <String, DateTime?>{};

  void _resetIntentTracking() {
    _keyGeneration.clear();
    _inFlightKeyCount.clear();
    _confirmedKeyBaseline.clear();
    _pinGeneration.clear();
    _inFlightPinCount.clear();
    _confirmedPinBaseline.clear();
  }

  /// Serializes persistence writes and loads so a refresh cannot interleave with a removal or undo,
  /// while optimistic state updates already emitted at 0ms before awaiting this queue.
  Future<void> _persistSerial(
    Future<void> Function() action,
    Emitter<FavouriteWallsState> emit,
    int operationId, {
    bool isLoad = false,
    List<FavouriteWallEntity> Function()? onExceptionRollback,
    void Function()? onFinally,
  }) async {
    final Future<void>? previous = _queueTail;
    final Completer<void> done = Completer<void>();
    _queueTail = done.future;
    if (previous != null) await previous;
    try {
      await action();
    } catch (error, stackTrace) {
      addError(error, stackTrace);
      logger.e('FavouriteWallsBloc handler failed', error: error, stackTrace: stackTrace);
      if (!emit.isDone) {
        emit(
          state.copyWith(
            status: isLoad ? LoadStatus.failure : state.status,
            actionStatus: ActionStatus.failure,
            items: onExceptionRollback != null ? onExceptionRollback() : state.items,
            completedOperationId: operationId,
            failure: UnknownFailure('Favourite update failed: $error'),
          ),
        );
      }
    } finally {
      onFinally?.call();
      if (identical(_queueTail, done.future)) _queueTail = null;
      done.complete();
    }
  }

  FavouriteWallEntity? _findWall(String key) {
    if (!state.containsKey(key)) return null;
    for (final FavouriteWallEntity item in state.items) {
      if (item.key == key) return item;
    }
    return null;
  }

  List<FavouriteWallEntity> _upsertWall(FavouriteWallEntity wall, [List<FavouriteWallEntity>? base]) {
    final List<FavouriteWallEntity> source = base ?? state.items;
    final List<FavouriteWallEntity> next = <FavouriteWallEntity>[
      for (final FavouriteWallEntity item in source)
        if (item.key != wall.key) item,
      wall,
    ];
    next.sort(compareByCreatedAtDesc);
    return next;
  }

  List<FavouriteWallEntity> _removeWall(String key, [List<FavouriteWallEntity>? base]) {
    final List<FavouriteWallEntity> source = base ?? state.items;
    return source.where((item) => item.key != key).toList(growable: false);
  }

  List<FavouriteWallEntity> _restoreBaselineForKey(String key, FavouriteWallEntity? baseline) {
    return baseline == null ? _removeWall(key) : _upsertWall(baseline);
  }

  List<FavouriteWallEntity> _withWallPinnedAt(String key, DateTime? pinnedAt) {
    return <FavouriteWallEntity>[
      for (final FavouriteWallEntity item in state.items)
        if (item.key == key) item.withPinnedAt(pinnedAt) else item,
    ];
  }

  int _beginKeyIntent(String key) {
    final int nextGen = (_keyGeneration[key] ?? 0) + 1;
    _keyGeneration[key] = nextGen;
    if ((_inFlightKeyCount[key] ?? 0) == 0) {
      _confirmedKeyBaseline[key] = _findWall(key);
    }
    _inFlightKeyCount[key] = (_inFlightKeyCount[key] ?? 0) + 1;
    return nextGen;
  }

  void _endKeyIntent(String key, int accountGeneration) {
    if (accountGeneration != _accountGeneration) return;
    final int remaining = (_inFlightKeyCount[key] ?? 1) - 1;
    if (remaining <= 0) {
      _inFlightKeyCount.remove(key);
      _confirmedKeyBaseline.remove(key);
    } else {
      _inFlightKeyCount[key] = remaining;
    }
  }

  /// Preserves local optimistic state for any keys or pins that still have queued mutations in flight
  /// so a Firestore sync snapshot or fetch cannot temporarily overwrite pending taps.
  List<FavouriteWallEntity> _overlayInFlight(List<FavouriteWallEntity> incoming) {
    if (_inFlightKeyCount.isEmpty && _inFlightPinCount.isEmpty) return incoming;
    final Map<String, FavouriteWallEntity> byKey = <String, FavouriteWallEntity>{
      for (final FavouriteWallEntity wall in incoming) wall.key: wall,
    };
    for (final String key in _inFlightKeyCount.keys) {
      final FavouriteWallEntity? local = _findWall(key);
      if (local == null) {
        byKey.remove(key);
      } else {
        byKey[key] = local;
      }
    }
    for (final String key in _inFlightPinCount.keys) {
      final FavouriteWallEntity? local = _findWall(key);
      final FavouriteWallEntity? wall = byKey[key];
      if (local != null && wall != null) {
        byKey[key] = wall.withPinnedAt(local.pinnedAt);
      }
    }
    return byKey.values.toList()..sort(compareByCreatedAtDesc);
  }

  Future<void> _onStarted(_Started event, Emitter<FavouriteWallsState> emit) async {
    final bool accountChanged = state.userId != event.userId;
    if (accountChanged) {
      _accountGeneration++;
      _resetIntentTracking();
    }
    emit(
      state.copyWith(
        items: accountChanged ? const <FavouriteWallEntity>[] : state.items,
        status: LoadStatus.loading,
        actionStatus: ActionStatus.inProgress,
        userId: event.userId,
        failure: null,
      ),
    );
    await _fetch(emit, event.operationId);
  }

  void _onSynced(_Synced event, Emitter<FavouriteWallsState> emit) {
    if (state.userId != event.userId) {
      _accountGeneration++;
      _resetIntentTracking();
    }
    final List<FavouriteWallEntity> incoming = <FavouriteWallEntity>[...event.items]..sort(compareByCreatedAtDesc);
    emit(
      state.copyWith(
        status: LoadStatus.success,
        userId: event.userId,
        items: _overlayInFlight(incoming),
        failure: null,
      ),
    );
  }

  Future<void> _onRefreshRequested(_RefreshRequested event, Emitter<FavouriteWallsState> emit) {
    emit(state.copyWith(status: LoadStatus.loading, actionStatus: ActionStatus.inProgress));
    return _fetch(emit, event.operationId);
  }

  Future<void> _fetch(Emitter<FavouriteWallsState> emit, [int? operationId]) async {
    final int accountGeneration = _accountGeneration;
    final result = await _fetchFavouriteWallsUseCase(FetchFavouriteWallsParams(userId: state.userId));
    if (accountGeneration != _accountGeneration) return;

    result.fold(
      onSuccess: (items) => emit(
        state.copyWith(
          status: LoadStatus.success,
          actionStatus: ActionStatus.success,
          items: _overlayInFlight(items),
          completedOperationId: operationId ?? state.completedOperationId,
          failure: null,
        ),
      ),
      onFailure: (failure) => emit(
        state.copyWith(
          status: LoadStatus.failure,
          actionStatus: ActionStatus.failure,
          completedOperationId: operationId ?? state.completedOperationId,
          failure: failure,
        ),
      ),
    );
  }

  Future<void> _onToggleRequested(_ToggleRequested event, Emitter<FavouriteWallsState> emit) async {
    final String key = event.wall.key;
    final String userId = state.userId;
    final int accountGeneration = _accountGeneration;
    final bool currentlyFavourited = event.desired == null ? state.containsKey(key) : !event.desired!;
    final bool nextFavourited = !currentlyFavourited;
    final FavouriteWallEntity wall = currentlyFavourited
        ? event.wall
        : event.wall.withFavouritedAt(DateTime.now().toUtc()).withPinnedAt(null);
    final int keyGen = _beginKeyIntent(key);

    // 0ms optimistic UI emission — no ActionStatus.inProgress pre-emission.
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.idle,
        items: nextFavourited ? _upsertWall(wall.withSyncStatus(FavouriteSyncStatus.pending)) : _removeWall(key),
        failure: null,
      ),
    );

    await _persistSerial(
      () async {
        // If a newer toggle for this same key already superseded this intent before sending, coalesce it.
        if (_keyGeneration[key] != keyGen || accountGeneration != _accountGeneration) {
          if (!emit.isDone) {
            emit(
              state.copyWith(
                actionStatus: ActionStatus.success,
                completedOperationId: event.operationId,
                failure: null,
              ),
            );
          }
          return;
        }
        final result = await _toggleFavouriteWallUseCase(
          ToggleFavouriteWallParams(userId: userId, wall: wall, currentlyFavourited: currentlyFavourited),
        );
        if (emit.isDone) return;
        if (accountGeneration != _accountGeneration || userId != state.userId) {
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: const ValidationFailure('The account changed during this favourite update.'),
            ),
          );
          return;
        }
        result.fold(
          onSuccess: (isNowFavourite) {
            final FavouriteWallEntity? confirmedItem = isNowFavourite
                ? wall.withSyncStatus(FavouriteSyncStatus.pending)
                : null;
            _confirmedKeyBaseline[key] = confirmedItem;
            final bool isCurrentIntent = _keyGeneration[key] == keyGen;
            emit(
              state.copyWith(
                status: LoadStatus.success,
                actionStatus: ActionStatus.success,
                items: isCurrentIntent
                    ? (isNowFavourite ? _upsertWall(confirmedItem!) : _removeWall(key))
                    : state.items,
                completedOperationId: event.operationId,
                failure: null,
              ),
            );
            if (isNowFavourite && isCurrentIntent) {
              unawaited(RatePromptService.instance.maybePrompt(RatePromptTrigger.favourite));
            }
          },
          onFailure: (failure) {
            final bool isCurrentIntent = _keyGeneration[key] == keyGen;
            emit(
              state.copyWith(
                actionStatus: ActionStatus.failure,
                items: isCurrentIntent ? _restoreBaselineForKey(key, _confirmedKeyBaseline[key]) : state.items,
                completedOperationId: event.operationId,
                failure: failure,
              ),
            );
          },
        );
      },
      emit,
      event.operationId,
      onExceptionRollback: () => _keyGeneration[key] == keyGen && accountGeneration == _accountGeneration
          ? _restoreBaselineForKey(key, _confirmedKeyBaseline[key])
          : state.items,
      onFinally: () => _endKeyIntent(key, accountGeneration),
    );
  }

  Future<void> _onClearRequested(_ClearRequested event, Emitter<FavouriteWallsState> emit) {
    if (state.status != LoadStatus.success) {
      return _persistSerial(
        () async {
          if (emit.isDone) return;
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: state.failure ?? const ServerFailure('Favourites have not loaded yet.'),
            ),
          );
        },
        emit,
        event.operationId,
      );
    }
    final List<String> wallIds = state.items.map((item) => item.key).toList(growable: false);
    return _optimisticRemove(wallIds, emit, operationId: event.operationId);
  }

  Future<void> _onRemoveRequested(_RemoveRequested event, Emitter<FavouriteWallsState> emit) {
    return _optimisticRemove(event.wallIds, emit, operationId: event.operationId);
  }

  Future<void> _optimisticRemove(List<String> wallIds, Emitter<FavouriteWallsState> emit, {int operationId = 0}) async {
    final String userId = state.userId;
    final int accountGeneration = _accountGeneration;
    final Set<String> removeSet = wallIds.toSet();
    final List<FavouriteWallEntity> removedItems = state.items
        .where((item) => removeSet.contains(item.key))
        .toList(growable: false);
    final Map<String, int> keyGens = <String, int>{for (final String key in removeSet) key: _beginKeyIntent(key)};

    // 0ms optimistic removal from state.items.
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.idle,
        items: state.items.where((item) => !removeSet.contains(item.key)).toList(growable: false),
        failure: null,
      ),
    );

    List<FavouriteWallEntity> rollbackRemoved() {
      if (accountGeneration != _accountGeneration || userId != state.userId) return state.items;
      final List<FavouriteWallEntity> next = List<FavouriteWallEntity>.of(state.items);
      final Set<String> presentKeys = <String>{for (final FavouriteWallEntity item in next) item.key};
      for (final FavouriteWallEntity original in removedItems) {
        if (_keyGeneration[original.key] != keyGens[original.key]) continue;
        final FavouriteWallEntity baseline = _confirmedKeyBaseline[original.key] ?? original;
        if (presentKeys.add(baseline.key)) {
          next.add(baseline);
        }
      }
      next.sort(compareByCreatedAtDesc);
      return next;
    }

    await _persistSerial(
      () async {
        final result = await _clearFavouriteWallsUseCase(ClearFavouriteWallsParams(userId: userId, wallIds: wallIds));
        if (emit.isDone) return;
        if (accountGeneration != _accountGeneration || userId != state.userId) {
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: operationId,
              failure: const ValidationFailure('The account changed during this favourite removal.'),
            ),
          );
          return;
        }
        if (result.isSuccess) {
          for (final String key in removeSet) {
            _confirmedKeyBaseline[key] = null;
          }
          emit(
            state.copyWith(
              status: LoadStatus.success,
              actionStatus: ActionStatus.success,
              items: state.items
                  .where((item) => !removeSet.contains(item.key) || _keyGeneration[item.key] != keyGens[item.key])
                  .toList(growable: false),
              completedOperationId: operationId,
              failure: null,
            ),
          );
        } else {
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              items: rollbackRemoved(),
              completedOperationId: operationId,
              failure: result.failure,
            ),
          );
          // Multi-chunk removals (>400 walls) may have partially committed; reconcile with repository.
          if (removeSet.length > 400 && !emit.isDone && accountGeneration == _accountGeneration) {
            await _fetch(emit);
          }
        }
      },
      emit,
      operationId,
      onExceptionRollback: rollbackRemoved,
      onFinally: () {
        for (final String key in removeSet) {
          _endKeyIntent(key, accountGeneration);
        }
      },
    );
  }

  Future<void> _onRestoreRequested(_RestoreRequested event, Emitter<FavouriteWallsState> emit) async {
    final String userId = state.userId;
    final int accountGeneration = _accountGeneration;
    final List<FavouriteWallEntity> toRestore = <FavouriteWallEntity>[];
    final Set<String> seenKeys = <String>{};
    for (final FavouriteWallEntity original in event.walls) {
      if (state.containsKey(original.key) || !seenKeys.add(original.key)) continue;
      // A removed favourite lost its pin, so the undo brings it back unpinned.
      final FavouriteWallEntity wall = original
          .withFavouritedAt(original.favouritedAt ?? original.createdAt ?? DateTime.now().toUtc())
          .withPinnedAt(null)
          .withSyncStatus(FavouriteSyncStatus.pending);
      toRestore.add(wall);
    }
    final Map<String, int> keyGens = <String, int>{
      for (final FavouriteWallEntity wall in toRestore) wall.key: _beginKeyIntent(wall.key),
    };

    // 0ms optimistic restore.
    final List<FavouriteWallEntity> optimisticItems = <FavouriteWallEntity>[...state.items, ...toRestore]
      ..sort(compareByCreatedAtDesc);
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.idle,
        items: optimisticItems,
        failure: null,
      ),
    );

    List<FavouriteWallEntity> rollbackKeys(Set<String> failedKeys) {
      if (accountGeneration != _accountGeneration || userId != state.userId) return state.items;
      return state.items
          .where((item) => !failedKeys.contains(item.key) || _keyGeneration[item.key] != keyGens[item.key])
          .toList(growable: false);
    }

    await _persistSerial(
      () async {
        final RestoreFavouriteWallsUseCase? restoreUseCase = _restoreFavouriteWallsUseCase;
        if (restoreUseCase != null) {
          final Result<bool> result = await restoreUseCase(
            RestoreFavouriteWallsParams(userId: userId, walls: toRestore),
          );
          if (emit.isDone) return;
          if (accountGeneration != _accountGeneration || userId != state.userId) {
            emit(
              state.copyWith(
                actionStatus: ActionStatus.failure,
                completedOperationId: event.operationId,
                failure: const ValidationFailure('The account changed during this favourite restore.'),
              ),
            );
            return;
          }
          if (result.isSuccess) {
            for (final FavouriteWallEntity wall in toRestore) {
              _confirmedKeyBaseline[wall.key] = wall;
            }
            emit(
              state.copyWith(
                actionStatus: ActionStatus.success,
                completedOperationId: event.operationId,
                failure: null,
              ),
            );
          } else {
            emit(
              state.copyWith(
                items: rollbackKeys(seenKeys),
                actionStatus: ActionStatus.failure,
                completedOperationId: event.operationId,
                failure: result.failure,
              ),
            );
            // Multi-chunk restores (>400 walls) may have partially committed; reconcile with repository.
            if (toRestore.length > 400 && !emit.isDone && accountGeneration == _accountGeneration) {
              await _fetch(emit);
            }
          }
          return;
        }

        final Set<String> failedKeys = <String>{};
        int restoredCount = 0;
        for (final FavouriteWallEntity wall in toRestore) {
          final result = await _toggleFavouriteWallUseCase(
            ToggleFavouriteWallParams(userId: userId, wall: wall, currentlyFavourited: false),
          );
          if (result.isSuccess) {
            restoredCount++;
            _confirmedKeyBaseline[wall.key] = wall;
          } else {
            failedKeys.add(wall.key);
          }
        }
        if (emit.isDone) return;
        if (accountGeneration != _accountGeneration || userId != state.userId) {
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: const ValidationFailure('The account changed during this favourite restore.'),
            ),
          );
          return;
        }
        final bool allRestored = restoredCount == toRestore.length && failedKeys.isEmpty;
        emit(
          state.copyWith(
            items: failedKeys.isEmpty ? state.items : rollbackKeys(failedKeys),
            actionStatus: allRestored ? ActionStatus.success : ActionStatus.failure,
            completedOperationId: event.operationId,
            failure: allRestored ? null : const ServerFailure('Could not restore some favourites'),
          ),
        );
      },
      emit,
      event.operationId,
      onExceptionRollback: () => rollbackKeys(seenKeys),
      onFinally: () {
        for (final String key in keyGens.keys) {
          _endKeyIntent(key, accountGeneration);
        }
      },
    );
  }

  Future<void> _onPinRequested(_PinRequested event, Emitter<FavouriteWallsState> emit) async {
    final String userId = state.userId;
    final int accountGeneration = _accountGeneration;
    final FavouriteWallEntity? wall = _findWall(event.wallId);
    if (wall == null) {
      await _persistSerial(
        () async {
          if (emit.isDone) return;
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: const ValidationFailure('This wall is not a favourite.'),
            ),
          );
        },
        emit,
        event.operationId,
      );
      return;
    }
    if (wall.pinned == event.pinned) {
      await _persistSerial(
        () async {
          if (emit.isDone) return;
          emit(
            state.copyWith(actionStatus: ActionStatus.success, completedOperationId: event.operationId, failure: null),
          );
        },
        emit,
        event.operationId,
      );
      return;
    }
    if (event.pinned && state.pinnedCount >= maxPinnedFavourites) {
      await _persistSerial(
        () async {
          if (emit.isDone) return;
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: const FavouritePinLimitFailure(),
            ),
          );
        },
        emit,
        event.operationId,
      );
      return;
    }

    final String key = wall.key;
    final DateTime? pinnedAt = event.pinned ? DateTime.now().toUtc() : null;
    final int pinGen = (_pinGeneration[key] ?? 0) + 1;
    _pinGeneration[key] = pinGen;
    if ((_inFlightPinCount[key] ?? 0) == 0) {
      _confirmedPinBaseline[key] = wall.pinnedAt;
    }
    _inFlightPinCount[key] = (_inFlightPinCount[key] ?? 0) + 1;

    // 0ms optimistic pin emission.
    emit(state.copyWith(actionStatus: ActionStatus.idle, items: _withWallPinnedAt(key, pinnedAt), failure: null));

    await _persistSerial(
      () async {
        if (_pinGeneration[key] != pinGen || userId != state.userId || accountGeneration != _accountGeneration) {
          if (!emit.isDone) {
            emit(
              state.copyWith(
                actionStatus: userId != state.userId || accountGeneration != _accountGeneration
                    ? ActionStatus.failure
                    : ActionStatus.success,
                completedOperationId: event.operationId,
                failure: userId != state.userId || accountGeneration != _accountGeneration
                    ? const ValidationFailure('The account changed during this pin update.')
                    : null,
              ),
            );
          }
          return;
        }
        final result = await _setFavouritePinUseCase(
          SetFavouritePinParams(userId: userId, wall: wall, pinnedAt: pinnedAt),
        );
        if (emit.isDone) return;
        if (userId != state.userId || accountGeneration != _accountGeneration) {
          emit(
            state.copyWith(
              actionStatus: ActionStatus.failure,
              completedOperationId: event.operationId,
              failure: const ValidationFailure('The account changed during this pin update.'),
            ),
          );
          return;
        }
        result.fold(
          onSuccess: (_) {
            _confirmedPinBaseline[key] = pinnedAt;
            final bool isCurrentIntent = _pinGeneration[key] == pinGen;
            emit(
              state.copyWith(
                actionStatus: ActionStatus.success,
                items: isCurrentIntent ? _withWallPinnedAt(key, pinnedAt) : state.items,
                completedOperationId: event.operationId,
                failure: null,
              ),
            );
          },
          onFailure: (failure) {
            final bool isCurrentIntent = _pinGeneration[key] == pinGen;
            emit(
              state.copyWith(
                actionStatus: ActionStatus.failure,
                items: isCurrentIntent ? _withWallPinnedAt(key, _confirmedPinBaseline[key]) : state.items,
                completedOperationId: event.operationId,
                failure: failure,
              ),
            );
          },
        );
      },
      emit,
      event.operationId,
      onExceptionRollback: () => _pinGeneration[key] == pinGen && accountGeneration == _accountGeneration
          ? _withWallPinnedAt(key, _confirmedPinBaseline[key])
          : state.items,
      onFinally: () {
        if (accountGeneration != _accountGeneration) return;
        final int remaining = (_inFlightPinCount[key] ?? 1) - 1;
        if (remaining <= 0) {
          _inFlightPinCount.remove(key);
          _confirmedPinBaseline.remove(key);
        } else {
          _inFlightPinCount[key] = remaining;
        }
      },
    );
  }
}

/// The user already pinned [maxPinnedFavourites] walls.
class FavouritePinLimitFailure extends ValidationFailure {
  const FavouritePinLimitFailure() : super('Pinned favourites are at the limit.');
}
