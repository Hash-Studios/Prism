import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/biz/drop_reserve.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/data/review_batch_repository.dart';
import 'package:Prism/features/wallpaper_upload/domain/usecases/wall_metadata_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

part 'review_batch_event.dart';
part 'review_batch_state.dart';

enum ReviewAction { approve, reject, reserve }

class UndoableAction {
  final FirestoreDocument wall;
  final ReviewAction action;

  const UndoableAction({required this.wall, required this.action});
}

class _ForwardOpState {
  bool succeeded = false;
  bool supersededByUndo = false;
}

class _DepthEdits {
  _DepthEdits(FirestoreDocument wall)
    : confirmedDepth = wall.payload.containsKey('depth') ? {'depth': wall.payload['depth']} : {};

  Map<String, dynamic> confirmedDepth;
  int pending = 0;

  FirestoreDocument withConfirmedDepth(FirestoreDocument wall) => FirestoreDocument(
    wall.id,
    Map<String, dynamic>.of(wall.payload)
      ..remove('depth')
      ..addAll(confirmedDepth),
  );
}

@injectable
class ReviewBatchBloc extends Bloc<ReviewBatchEvent, ReviewBatchState> {
  final ReviewBatchRepository _repository;
  final AdminModerationRepository _moderation;

  WallMetadataActions get metadataActions => _moderation.metadataActions;

  static const int _maxUndoStack = 5;
  static const int _prefetchThreshold = 5;

  String? _lastWallId;
  int _loadGeneration = 0;
  int _actionsDeltaSinceSeed = 0;
  bool _isLoadingBatch = false;
  bool _isPrefetching = false;
  bool _waitingToPage = false;
  int _moderationFailureVersion = 0;
  bool _exhaustedServer = false;
  StreamSubscription<List<FirestoreDocument>>? _liveWallsSubscription;

  final Map<String, Future<void>> _wallOps = <String, Future<void>>{};
  final Set<Future<void>> _pendingModeration = <Future<void>>{};
  final Set<String> _confirmedDismissals = <String>{};
  final Map<String, int> _wallOpToken = <String, int>{};
  final Map<String, int> _wallDepthToken = <String, int>{};
  final Map<String, _DepthEdits> _depthEditsByWallId = {};
  _ReviewBatchDepthSettled? _depthError;
  final Set<String> _prewarmedIds = <String>{};
  final Map<UndoableAction, _ForwardOpState> _forwardOps = Map<UndoableAction, _ForwardOpState>.identity();
  // These failed Undos stay in pendingUndos until the newer swipe settles.
  final Map<String, UndoableAction> _deferredUndoRetries = {};

  ReviewBatchBloc(this._repository, this._moderation) : super(const ReviewBatchState()) {
    on<ReviewBatchLoadRequested>(_onLoadRequested);
    on<ReviewBatchSwipeApproved>(_onSwipeApproved);
    on<ReviewBatchSwipeRejected>(_onSwipeRejected);
    on<ReviewBatchSwipeReserved>(_onSwipeReserved);
    on<ReviewBatchDepthChanged>(_onDepthChanged);
    on<ReviewBatchSwipeSkipped>(_onSwipeSkipped);
    on<ReviewBatchUndoRequested>(_onUndoRequested);
    on<ReviewBatchNextBatchRequested>(_onNextBatchRequested);
    on<ReviewBatchLiveWallsUpdated>(_onLiveWallsUpdated);
    on<_ReviewBatchWallCategorized>(_onWallCategorized);
    on<_ReviewBatchCountSynced>(_onCountSynced);
    on<_ReviewBatchPrefetchAppended>(_onPrefetchAppended);
    on<_ReviewBatchActionFailed>(_onActionFailed);
    on<_ReviewBatchActionSucceeded>(_onActionSucceeded);
    on<_ReviewBatchUndoFailed>(_onUndoFailed);
    on<_ReviewBatchUndoSucceeded>(_onUndoSucceeded);
    on<_ReviewBatchDepthSettled>(_onDepthSettled);
  }

  /// Waits until all queued per-wall background operations have settled.
  @visibleForTesting
  Future<void> drainPendingOperations() async {
    while (_wallOps.isNotEmpty) {
      await Future.wait<void>(
        _wallOps.values.map((Future<void> future) => future.catchError((Object _) {})).toList(growable: false),
      );
    }
  }

  Future<void> _onLoadRequested(ReviewBatchLoadRequested event, Emitter<ReviewBatchState> emit) async {
    if (_isLoadingBatch) return;

    final int gen = ++_loadGeneration;
    _actionsDeltaSinceSeed = 0;
    _isPrefetching = false;
    _exhaustedServer = false;
    _lastWallId = null;
    _depthEditsByWallId.clear();

    final List<FirestoreDocument> seeded = _moderation.cachedPendingWalls
        .where((FirestoreDocument wall) => !isInDrop(wall) && !AdminModerationRepository.awaitsRelease(wall))
        .toList(growable: false);

    if (seeded.isNotEmpty) {
      _lastWallId = seeded.last.id;
      _resetUndoHistory();
      emit(
        state.copyWith(
          status: ReviewBatchStatus.loaded,
          walls: seeded,
          currentIndex: 0,
          undoStack: const <UndoableAction>[],
          pendingUndos: const <UndoableAction>{},
          totalPending: seeded.length,
          clearErrorMessage: true,
          isBusy: false,
        ),
      );
      unawaited(_refreshPendingCountInBackground(gen));
      _startBackgroundEnrichment(seeded, gen);
      return;
    }

    _isLoadingBatch = true;
    emit(state.copyWith(status: ReviewBatchStatus.loading, clearErrorMessage: true, isBusy: true));

    bool emittedLoaded = false;
    int? resolvedCount;
    unawaited(
      _repository.getPendingWallsCount().then(
        (int count) {
          resolvedCount = count;
          if (emittedLoaded && !isClosed && gen == _loadGeneration) {
            add(_ReviewBatchCountSynced(gen, count));
          }
        },
        onError: (Object _) {
          // Best-effort count refresh; keep batch-derived count.
        },
      ),
    );

    try {
      final List<FirestoreDocument> walls = await _repository.fetchPendingWallsBatch();
      if (gen != _loadGeneration) return;

      _lastWallId = walls.isEmpty ? null : walls.last.id;
      _exhaustedServer = walls.length < ReviewBatchRepository.defaultBatchSize;
      emittedLoaded = walls.isNotEmpty;
      _resetUndoHistory();

      emit(
        state.copyWith(
          status: ReviewBatchStatus.loaded,
          walls: walls,
          currentIndex: 0,
          undoStack: const <UndoableAction>[],
          pendingUndos: const <UndoableAction>{},
          totalPending: walls.isEmpty ? 0 : (resolvedCount ?? walls.length),
          clearErrorMessage: true,
          isBusy: false,
        ),
      );
      if (walls.isNotEmpty) {
        _startBackgroundEnrichment(walls, gen);
      }
    } catch (e) {
      if (gen != _loadGeneration) return;
      emit(state.copyWith(status: ReviewBatchStatus.error, errorMessage: e.toString(), isBusy: false));
    } finally {
      if (gen == _loadGeneration) {
        _isLoadingBatch = false;
      }
    }
  }

  Future<void> _refreshPendingCountInBackground(int gen) async {
    try {
      final int count = await _repository.getPendingWallsCount();
      if (!isClosed && gen == _loadGeneration) {
        add(_ReviewBatchCountSynced(gen, count));
      }
    } catch (_) {
      // Best-effort count refresh; keep seed-derived count.
    }
  }

  void _startBackgroundEnrichment(List<FirestoreDocument> walls, int gen) {
    if (walls.isEmpty) return;
    unawaited(
      _repository
          .categorizeWalls(
            walls,
            isCancelled: () => isClosed || gen != _loadGeneration,
            onCategorized: (String wallId, String category) {
              _moderation.invalidateReviewContext(wallId);
              if (!isClosed && gen == _loadGeneration) {
                add(_ReviewBatchWallCategorized(gen, wallId, category));
              }
            },
          )
          .catchError((Object _) {}),
    );
    final List<String> toPrewarm = <String>[
      for (final FirestoreDocument wall in walls)
        if (_prewarmedIds.add(wall.id)) wall.id,
    ];
    if (toPrewarm.isNotEmpty) {
      unawaited(_moderation.prewarmReviewContexts(toPrewarm).catchError((Object _) {}));
    }
    _watchLiveWallsIfNeeded(walls);
  }

  void _watchLiveWallsIfNeeded(List<FirestoreDocument> walls) {
    if (_liveWallsSubscription != null || !walls.any(_needsLiveVerification)) return;
    _liveWallsSubscription = _moderation.watchPendingWalls().listen((List<FirestoreDocument> updatedWalls) {
      if (!isClosed) add(ReviewBatchLiveWallsUpdated(updatedWalls));
    }, onError: (Object _) {});
  }

  bool _needsLiveVerification(FirestoreDocument wall) {
    final Map<String, dynamic> data = wall.data();
    final Object? live = data['live'];
    return data['kind'] == 'live' && (live is! Map || live['verified'] == null);
  }

  void _onLiveWallsUpdated(ReviewBatchLiveWallsUpdated event, Emitter<ReviewBatchState> emit) {
    final Map<String, FirestoreDocument> updates = <String, FirestoreDocument>{
      for (final FirestoreDocument wall in event.walls) wall.id: wall,
    };
    final List<FirestoreDocument> walls = <FirestoreDocument>[
      for (final FirestoreDocument wall in state.walls) _mergeLiveUpdate(wall, updates[wall.id]),
    ];
    emit(state.copyWith(walls: walls));
  }

  FirestoreDocument _mergeLiveUpdate(FirestoreDocument existing, FirestoreDocument? update) {
    if (update == null) return existing;
    final Map<String, dynamic> merged = Map<String, dynamic>.of(update.payload);
    final String existingCategory = existing.payload['category']?.toString() ?? '';
    final String updatedCategory = merged['category']?.toString() ?? '';
    if (existingCategory.isNotEmpty &&
        existingCategory != 'General' &&
        (updatedCategory.isEmpty || updatedCategory == 'General')) {
      merged['category'] = existingCategory;
    }
    if (_wallOps.containsKey(existing.id) && existing.payload.containsKey('depth')) {
      merged['depth'] = existing.payload['depth'];
    }
    return FirestoreDocument(existing.id, merged);
  }

  void _onWallCategorized(_ReviewBatchWallCategorized event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final int index = state.walls.indexWhere((FirestoreDocument wall) => wall.id == event.wallId);
    if (index < 0) return;
    final FirestoreDocument existing = state.walls[index];
    if (existing.payload['category'] == event.category) return;
    final FirestoreDocument patched = FirestoreDocument(existing.id, <String, dynamic>{
      ...existing.payload,
      'category': event.category,
    });
    final List<FirestoreDocument> updatedWalls = List<FirestoreDocument>.of(state.walls);
    updatedWalls[index] = patched;
    emit(state.copyWith(walls: updatedWalls));
  }

  void _onCountSynced(_ReviewBatchCountSynced event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final int adjusted = event.count + _actionsDeltaSinceSeed;
    final int clamped = adjusted < 0 ? 0 : adjusted;
    if (clamped == state.totalPending) return;
    emit(state.copyWith(totalPending: clamped));
  }

  void _onSwipeApproved(ReviewBatchSwipeApproved event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy || state.currentIndex >= state.walls.length) return;
    final FirestoreDocument currentWall = state.walls[state.currentIndex];
    if (event.wallId != null && currentWall.id != event.wallId) return;
    if (!_canApprove(currentWall)) return;
    _commitOptimisticSwipe(
      wall: currentWall,
      action: ReviewAction.approve,
      commit: () => _moderation.approveWall(currentWall),
      errorPrefix: 'Failed to approve',
      emit: emit,
    );
  }

  bool _canApprove(FirestoreDocument wall) {
    final Map<String, dynamic> data = wall.data();
    if (WallKind.parse(data['kind']) != WallKind.live) return true;
    final Object? live = data['live'];
    return live is Map && live['verified'] == true && WallLive.parse(kind: data['kind'], value: live) != null;
  }

  void _onSwipeRejected(ReviewBatchSwipeRejected event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy || state.currentIndex >= state.walls.length) return;
    final FirestoreDocument currentWall = state.walls[state.currentIndex];
    if (event.wallId != null && currentWall.id != event.wallId) return;
    _commitOptimisticSwipe(
      wall: currentWall,
      action: ReviewAction.reject,
      commit: () => _moderation.rejectWall(currentWall, reason: event.reason),
      errorPrefix: 'Failed to reject',
      emit: emit,
    );
  }

  void _onSwipeReserved(ReviewBatchSwipeReserved event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy || state.currentIndex >= state.walls.length) return;
    final FirestoreDocument currentWall = state.walls[state.currentIndex];
    if (event.wallId != null && currentWall.id != event.wallId) return;
    if (!canReserveForDrop(currentWall)) return;
    _commitOptimisticSwipe(
      wall: currentWall,
      action: ReviewAction.reserve,
      commit: () => _moderation.reserveWallForDrop(currentWall),
      errorPrefix: 'Failed to reserve',
      emit: emit,
    );
  }

  void _commitOptimisticSwipe({
    required FirestoreDocument wall,
    required ReviewAction action,
    required Future<void> Function() commit,
    required String errorPrefix,
    required Emitter<ReviewBatchState> emit,
  }) {
    final List<UndoableAction> undoStack = List<UndoableAction>.from(state.undoStack);
    final UndoableAction entry = UndoableAction(wall: wall, action: action);
    undoStack.add(entry);
    _trimUndoStack(undoStack, state.pendingUndos);

    final int opToken = _nextWallOpToken(wall.id);
    final _ForwardOpState opState = _ForwardOpState();
    _forwardOps[entry] = opState;
    final bool followsUndo = state.pendingUndos.any((UndoableAction undo) => undo.wall.id == wall.id);
    final int gen = _loadGeneration;
    _actionsDeltaSinceSeed--;

    emit(
      state.copyWith(
        status: ReviewBatchStatus.loaded,
        currentIndex: state.currentIndex + 1,
        undoStack: undoStack,
        totalPending: state.totalPending > 0 ? state.totalPending - 1 : 0,
        clearErrorMessage: true,
        isBusy: false,
      ),
    );
    _maybePrefetchNextBatch();

    _enqueueModeration(wall.id, () async {
      try {
        await commit();
        opState.succeeded = true;
        _trackCommitted(action);
        _confirmedDismissals.add(wall.id);
        if (followsUndo && !isClosed) {
          add(_ReviewBatchActionSucceeded(gen, wall.id));
        }
      } catch (error, stackTrace) {
        final message = '$errorPrefix: $error';
        logger.e(message, tag: 'ReviewBatch', error: error, stackTrace: stackTrace);
        if (isClosed) {
          await _showClosedActionError();
        } else if (!opState.supersededByUndo && gen == _loadGeneration) {
          _moderationFailureVersion++;
          add(
            _ReviewBatchActionFailed(loadGeneration: gen, actionEntry: entry, opToken: opToken, errorMessage: message),
          );
        }
      }
    });
  }

  void _trackCommitted(ReviewAction action) {
    final String? name = switch (action) {
      ReviewAction.approve => 'wall_approved',
      ReviewAction.reject => 'wall_rejected',
      _ => null,
    };
    if (name != null) unawaited(analytics.track(AdminReviewActionEvent(action: name, mode: 'swipe')));
  }

  void _trimUndoStack(List<UndoableAction> stack, Set<UndoableAction> pending, {UndoableAction? retry}) {
    // Pending undos do not use a slot. If one fails, keep its retry instead of the oldest other entry.
    if (stack.length - pending.length <= _maxUndoStack) return;
    final int index = stack.indexWhere((entry) => !pending.contains(entry) && !identical(entry, retry));
    _forwardOps.remove(stack.removeAt(index));
  }

  void _onActionFailed(_ReviewBatchActionFailed event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final _ForwardOpState? opState = _forwardOps[event.actionEntry];
    if (opState != null && opState.supersededByUndo) return;
    _forwardOps.remove(event.actionEntry);
    if (_wallOpToken[event.actionEntry.wall.id] != event.opToken) return;

    final List<UndoableAction> updatedUndoStack = List<UndoableAction>.from(state.undoStack);
    updatedUndoStack.removeWhere((UndoableAction candidate) => identical(candidate, event.actionEntry));
    _depthError = null;
    final String wallId = event.actionEntry.wall.id;
    final UndoableAction? retry = _deferredUndoRetries.remove(wallId);
    if (retry != null || _confirmedDismissals.contains(wallId)) {
      final pendingUndos = Set<UndoableAction>.of(state.pendingUndos)..remove(retry);
      _trimUndoStack(updatedUndoStack, pendingUndos, retry: retry);
      emit(
        state.copyWith(
          status: ReviewBatchStatus.error,
          undoStack: updatedUndoStack,
          pendingUndos: pendingUndos,
          errorMessage: event.errorMessage,
        ),
      );
      return;
    }

    final List<FirestoreDocument> updatedWalls = List<FirestoreDocument>.from(state.walls);
    final int existingIndex = updatedWalls.indexWhere((FirestoreDocument wall) => wall.id == event.actionEntry.wall.id);
    final int restoredIndex;
    if (existingIndex >= 0 && existingIndex < state.currentIndex) {
      final FirestoreDocument wallToRestore = updatedWalls.removeAt(existingIndex);
      restoredIndex = (state.currentIndex - 1).clamp(0, updatedWalls.length);
      updatedWalls.insert(restoredIndex, wallToRestore);
    } else if (existingIndex >= 0) {
      restoredIndex = existingIndex;
    } else {
      restoredIndex = state.currentIndex.clamp(0, updatedWalls.length);
      updatedWalls.insert(restoredIndex, event.actionEntry.wall);
    }

    _actionsDeltaSinceSeed++;
    emit(
      state.copyWith(
        status: ReviewBatchStatus.error,
        walls: updatedWalls,
        currentIndex: restoredIndex,
        undoStack: updatedUndoStack,
        totalPending: state.totalPending + 1,
        errorMessage: event.errorMessage,
        isBusy: false,
      ),
    );
  }

  void _onActionSucceeded(_ReviewBatchActionSucceeded event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final UndoableAction? retry = _deferredUndoRetries.remove(event.wallId);
    if (retry == null) return;
    _forwardOps.remove(retry);
    emit(
      state.copyWith(
        undoStack: List<UndoableAction>.of(state.undoStack)..remove(retry),
        pendingUndos: Set<UndoableAction>.of(state.pendingUndos)..remove(retry),
      ),
    );
  }

  void _onDepthChanged(ReviewBatchDepthChanged event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy) return;
    final int index = state.walls.indexWhere((FirestoreDocument candidate) => candidate.id == event.wallId);
    if (index < 0) return;

    final FirestoreDocument previousWall = state.walls[index];
    final _DepthEdits edits = _depthEditsByWallId.putIfAbsent(previousWall.id, () => _DepthEdits(previousWall));
    edits.pending++;

    final FirestoreDocument updatedWall = withDepthOverride(previousWall, event.tier);
    final int depthToken = (_wallDepthToken[previousWall.id] ?? 0) + 1;
    _wallDepthToken[previousWall.id] = depthToken;
    final int gen = _loadGeneration;
    final _ReviewBatchDepthSettled? priorDepthError = state.errorMessage == _depthError?.errorMessage
        ? _depthError
        : null;

    final List<FirestoreDocument> updatedWalls = List<FirestoreDocument>.of(state.walls);
    updatedWalls[index] = updatedWall;
    emit(state.copyWith(walls: updatedWalls, isBusy: false));

    unawaited(
      _enqueueWallOp(previousWall.id, () async {
        try {
          final FirestoreDocument saved = await _moderation.setDepthTier(previousWall, event.tier);
          edits.confirmedDepth = {'depth': saved.payload['depth']};
          if (!isClosed && gen == _loadGeneration) {
            add(
              _ReviewBatchDepthSettled(
                loadGeneration: gen,
                wallId: previousWall.id,
                depthToken: depthToken,
                supersedesError: priorDepthError,
              ),
            );
          }
        } catch (e) {
          if (!isClosed && gen == _loadGeneration) {
            add(
              _ReviewBatchDepthSettled(
                loadGeneration: gen,
                wallId: previousWall.id,
                depthToken: depthToken,
                errorMessage: 'Failed to set Depth Effect: $e',
              ),
            );
          }
        }
      }),
    );
  }

  void _onDepthSettled(_ReviewBatchDepthSettled event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final _DepthEdits? edits = _depthEditsByWallId[event.wallId];
    if (edits != null && --edits.pending == 0) _depthEditsByWallId.remove(event.wallId);

    if (event.errorMessage == null) {
      if (event.supersedesError != null &&
          identical(_depthError, event.supersedesError) &&
          state.status == ReviewBatchStatus.error &&
          state.errorMessage == _depthError?.errorMessage) {
        _depthError = null;
        emit(state.copyWith(status: ReviewBatchStatus.loaded, clearErrorMessage: true));
      }
      return;
    }

    if (_wallDepthToken[event.wallId] != event.depthToken) return;

    List<FirestoreDocument> updatedWalls = state.walls;
    if (edits != null) {
      final int index = state.walls.indexWhere((FirestoreDocument candidate) => candidate.id == event.wallId);
      if (index >= 0) {
        final FirestoreDocument current = state.walls[index];
        updatedWalls = List<FirestoreDocument>.of(state.walls);
        updatedWalls[index] = edits.withConfirmedDepth(current);
      }
    }

    _depthError = event;
    emit(
      state.copyWith(
        status: ReviewBatchStatus.error,
        walls: updatedWalls,
        errorMessage: event.errorMessage,
        isBusy: false,
      ),
    );
  }

  void _onSwipeSkipped(ReviewBatchSwipeSkipped event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy || state.currentIndex >= state.walls.length) return;
    final FirestoreDocument currentWall = state.walls[state.currentIndex];
    if (event.wallId != null && currentWall.id != event.wallId) return;
    emit(state.copyWith(currentIndex: state.currentIndex + 1));
    _maybePrefetchNextBatch();
  }

  void _onUndoRequested(ReviewBatchUndoRequested event, Emitter<ReviewBatchState> emit) {
    if (state.isBusy || !state.canUndo) return;

    final UndoableAction lastAction = state.undoStack.lastWhere((action) => !state.pendingUndos.contains(action));
    final _ForwardOpState? opState = _forwardOps[lastAction];
    if (opState != null) {
      opState.supersededByUndo = true;
    }
    final int preUndoIndex = state.currentIndex;
    final int undoToken = _nextWallOpToken(lastAction.wall.id);
    final int gen = _loadGeneration;
    _actionsDeltaSinceSeed++;

    final List<FirestoreDocument> updatedWalls = List<FirestoreDocument>.from(state.walls);
    int restoredIndex = updatedWalls.indexWhere((FirestoreDocument wall) => wall.id == lastAction.wall.id);
    if (restoredIndex < 0) {
      restoredIndex = state.currentIndex.clamp(0, updatedWalls.length);
      updatedWalls.insert(restoredIndex, lastAction.wall);
    }

    emit(
      state.copyWith(
        status: ReviewBatchStatus.loaded,
        walls: updatedWalls,
        currentIndex: restoredIndex,
        pendingUndos: {...state.pendingUndos, lastAction},
        totalPending: state.totalPending + 1,
        clearErrorMessage: true,
        isBusy: false,
      ),
    );

    _enqueueModeration(lastAction.wall.id, () async {
      try {
        if (opState != null && !opState.succeeded) {
          final bool rejected =
              lastAction.action == ReviewAction.reject && await _moderation.reconcileFailedRejection(lastAction.wall);
          if (rejected) {
            // Retry the same inverse even if it commits and its response is lost.
            opState.succeeded = true;
            _confirmedDismissals.add(lastAction.wall.id);
          } else if (_confirmedDismissals.contains(lastAction.wall.id) ||
              _deferredUndoRetries.containsKey(lastAction.wall.id)) {
            // An earlier dismissal of this wall may still stand. Hand its Undo retry back instead.
            throw StateError('wall-undo-conflict');
          }
        }
        if (opState == null || opState.succeeded) {
          switch (lastAction.action) {
            case ReviewAction.approve:
              await _moderation.undoApproveWall(lastAction.wall);
            case ReviewAction.reject:
              await _moderation.undoRejectWall(lastAction.wall);
            case ReviewAction.reserve:
              await _moderation.undoReserveWallForDrop(lastAction.wall);
          }
          _confirmedDismissals.remove(lastAction.wall.id);
        }
        if (!isClosed && gen == _loadGeneration) {
          add(_ReviewBatchUndoSucceeded(gen, lastAction));
        }
      } catch (error, stackTrace) {
        final message = 'Failed to undo: $error';
        logger.e(message, tag: 'ReviewBatch', error: error, stackTrace: stackTrace);
        if (isClosed) {
          await _showClosedActionError();
        } else if (gen == _loadGeneration) {
          _moderationFailureVersion++;
          add(
            _ReviewBatchUndoFailed(
              loadGeneration: gen,
              action: lastAction,
              undoToken: undoToken,
              preUndoIndex: preUndoIndex,
              errorMessage: message,
            ),
          );
        }
      }
    });
  }

  void _onUndoSucceeded(_ReviewBatchUndoSucceeded event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final UndoableAction? retry = _deferredUndoRetries.remove(event.action.wall.id);
    _forwardOps.remove(event.action);
    _forwardOps.remove(retry);
    emit(
      state.copyWith(
        undoStack: List<UndoableAction>.of(state.undoStack)
          ..remove(event.action)
          ..remove(retry),
        pendingUndos: Set<UndoableAction>.of(state.pendingUndos)
          ..remove(event.action)
          ..remove(retry),
        undoCount: state.undoCount + 1,
      ),
    );
  }

  Future<void> _showClosedActionError() async {
    final l10n = await loadDeviceAppLocalizations();
    toasts.error(l10n.adminBatchActionFailed);
  }

  void _onUndoFailed(_ReviewBatchUndoFailed event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    _depthError = null;
    final String wallId = event.action.wall.id;
    final pendingUndos = Set<UndoableAction>.of(state.pendingUndos);
    final undoStack = List<UndoableAction>.of(state.undoStack);
    if (_wallOpToken[wallId] != event.undoToken) {
      final UndoableAction retry = _deferredUndoRetries.putIfAbsent(wallId, () => event.action);
      if (!identical(retry, event.action)) {
        _forwardOps.remove(event.action);
        undoStack.remove(event.action);
        pendingUndos.remove(event.action);
      }
      emit(
        state.copyWith(
          status: ReviewBatchStatus.error,
          undoStack: undoStack,
          pendingUndos: pendingUndos,
          errorMessage: event.errorMessage,
          isBusy: false,
        ),
      );
      return;
    }
    pendingUndos.remove(event.action);
    final UndoableAction? retry = _deferredUndoRetries.remove(wallId);
    if (retry != null) {
      // The newer swipe never succeeded. Keep the retry for the earlier dismissal.
      _forwardOps.remove(event.action);
      undoStack.remove(event.action);
      pendingUndos.remove(retry);
    }
    _trimUndoStack(undoStack, pendingUndos, retry: retry ?? event.action);

    _actionsDeltaSinceSeed--;
    final int nextTotalPending = state.totalPending > 0 ? state.totalPending - 1 : 0;
    int nextIndex = state.currentIndex;
    List<FirestoreDocument> updatedWalls = state.walls;

    if (state.currentWall?.id == wallId) {
      final int targetIndex = event.preUndoIndex > state.currentIndex ? event.preUndoIndex : state.currentIndex + 1;
      nextIndex = targetIndex.clamp(0, state.walls.length);
    } else {
      final int upcomingIndex = state.walls.indexWhere(
        (FirestoreDocument wall) => wall.id == wallId,
        state.currentIndex.clamp(0, state.walls.length),
      );
      if (upcomingIndex >= 0) {
        updatedWalls = List<FirestoreDocument>.of(state.walls)..removeAt(upcomingIndex);
      }
    }

    emit(
      state.copyWith(
        status: ReviewBatchStatus.error,
        walls: updatedWalls,
        currentIndex: nextIndex,
        undoStack: undoStack,
        pendingUndos: pendingUndos,
        totalPending: nextTotalPending,
        errorMessage: event.errorMessage,
        isBusy: false,
      ),
    );
  }

  void _maybePrefetchNextBatch() {
    if (_isPrefetching || _exhaustedServer || _lastWallId == null) return;
    final int remaining = state.walls.length - state.currentIndex;
    if (remaining > _prefetchThreshold) return;

    _isPrefetching = true;
    final int gen = _loadGeneration;
    final String cursor = _lastWallId!;
    unawaited(_runPrefetch(gen, cursor));
  }

  Future<void> _runPrefetch(int gen, String cursor) async {
    try {
      final List<FirestoreDocument> fetched = await _repository.fetchPendingWallsBatch(startAfterDocId: cursor);
      if (isClosed || gen != _loadGeneration) return;
      if (fetched.length < ReviewBatchRepository.defaultBatchSize) {
        _exhaustedServer = true;
      }
      if (fetched.isNotEmpty) {
        add(_ReviewBatchPrefetchAppended(gen, fetched, fetched.last.id));
      }
    } catch (_) {
      // Best-effort prefetch; user can still tap "Load next batch" if the queue runs out.
    } finally {
      if (gen == _loadGeneration) {
        _isPrefetching = false;
      }
    }
  }

  void _onPrefetchAppended(_ReviewBatchPrefetchAppended event, Emitter<ReviewBatchState> emit) {
    if (event.loadGeneration != _loadGeneration) return;
    final Set<String> existingIds = <String>{for (final FirestoreDocument wall in state.walls) wall.id};
    final List<FirestoreDocument> unseen = <FirestoreDocument>[
      for (final FirestoreDocument wall in event.newWalls)
        if (existingIds.add(wall.id)) wall,
    ];
    _lastWallId = event.lastCursor;
    if (unseen.isEmpty) return;

    final List<FirestoreDocument> combined = <FirestoreDocument>[...state.walls, ...unseen];
    emit(state.copyWith(walls: combined));
    _startBackgroundEnrichment(unseen, event.loadGeneration);
  }

  Future<void> _onNextBatchRequested(ReviewBatchNextBatchRequested event, Emitter<ReviewBatchState> emit) async {
    if (state.hasMoreWalls || _isLoadingBatch || _waitingToPage) return;

    if (_pendingModeration.isNotEmpty) {
      final int failureVersion = _moderationFailureVersion;
      _waitingToPage = true;
      try {
        while (_pendingModeration.isNotEmpty && !isClosed) {
          await Future.wait(_pendingModeration.toList(growable: false));
        }
      } finally {
        _waitingToPage = false;
      }
      // The rollback event can still be in the bloc's event queue when the writes finish.
      if (emit.isDone || state.hasMoreWalls || _isLoadingBatch || failureVersion != _moderationFailureVersion) return;
    }

    _isLoadingBatch = true;
    final String? lastWallId = _lastWallId;
    final int gen = ++_loadGeneration;
    _isPrefetching = false;
    _actionsDeltaSinceSeed = 0;
    _depthEditsByWallId.clear();

    emit(state.copyWith(status: ReviewBatchStatus.loading, clearErrorMessage: true, isBusy: true));

    bool emittedLoaded = false;
    int? resolvedCount;
    unawaited(
      _repository.getPendingWallsCount().then(
        (int count) {
          resolvedCount = count;
          if (emittedLoaded && !isClosed && gen == _loadGeneration) {
            add(_ReviewBatchCountSynced(gen, count));
          }
        },
        onError: (Object _) {
          // Best-effort count refresh; keep batch-derived count.
        },
      ),
    );

    try {
      final List<FirestoreDocument> walls = await _repository.fetchPendingWallsBatch(startAfterDocId: lastWallId);
      if (gen != _loadGeneration) return;
      if (walls.isNotEmpty) _lastWallId = walls.last.id;
      _exhaustedServer = walls.length < ReviewBatchRepository.defaultBatchSize;
      emittedLoaded = walls.isNotEmpty;
      _resetUndoHistory();

      emit(
        state.copyWith(
          status: ReviewBatchStatus.loaded,
          walls: walls,
          currentIndex: 0,
          undoStack: const <UndoableAction>[],
          pendingUndos: const <UndoableAction>{},
          totalPending: walls.isEmpty ? (resolvedCount ?? 0) : (resolvedCount ?? walls.length),
          clearErrorMessage: true,
          isBusy: false,
        ),
      );
      if (walls.isNotEmpty) {
        _startBackgroundEnrichment(walls, gen);
      }
    } catch (e) {
      if (gen != _loadGeneration) return;
      emit(state.copyWith(status: ReviewBatchStatus.error, errorMessage: e.toString(), isBusy: false));
    } finally {
      if (gen == _loadGeneration) {
        _isLoadingBatch = false;
      }
    }
  }

  void _resetUndoHistory() {
    _forwardOps.clear();
    _confirmedDismissals.clear();
    _deferredUndoRetries.clear();
  }

  int _nextWallOpToken(String wallId) {
    final int next = (_wallOpToken[wallId] ?? 0) + 1;
    _wallOpToken[wallId] = next;
    return next;
  }

  void _enqueueModeration(String wallId, Future<void> Function() task) {
    late final Future<void> operation;
    operation = _enqueueWallOp(wallId, task).whenComplete(() => _pendingModeration.remove(operation));
    _pendingModeration.add(operation);
  }

  Future<void> _enqueueWallOp(String wallId, Future<void> Function() task) {
    final Future<void> previous = _wallOps[wallId] ?? Future<void>.value();
    late final Future<void> current;
    current = previous.catchError((Object _) {}).then((_) => task()).whenComplete(() {
      if (identical(_wallOps[wallId], current)) {
        _wallOps.remove(wallId);
      }
    });
    _wallOps[wallId] = current;
    return current;
  }

  @override
  Future<void> close() async {
    await _liveWallsSubscription?.cancel();
    await super.close();
  }
}
