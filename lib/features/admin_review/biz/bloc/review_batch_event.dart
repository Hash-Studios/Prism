part of 'review_batch_bloc.dart';

abstract class ReviewBatchEvent {
  const ReviewBatchEvent();
}

class ReviewBatchLoadRequested extends ReviewBatchEvent {
  const ReviewBatchLoadRequested();
}

class ReviewBatchSwipeApproved extends ReviewBatchEvent {
  final String? wallId;
  const ReviewBatchSwipeApproved({this.wallId});
}

class ReviewBatchSwipeRejected extends ReviewBatchEvent {
  final String reason;
  final String? wallId;
  const ReviewBatchSwipeRejected({this.reason = 'Does not meet community guidelines', this.wallId});
}

class ReviewBatchSwipeReserved extends ReviewBatchEvent {
  final String? wallId;
  const ReviewBatchSwipeReserved({this.wallId});
}

class ReviewBatchDepthChanged extends ReviewBatchEvent {
  final String wallId;
  final WallDepthTier tier;
  const ReviewBatchDepthChanged(this.wallId, this.tier);
}

class ReviewBatchSwipeSkipped extends ReviewBatchEvent {
  final String? wallId;
  const ReviewBatchSwipeSkipped({this.wallId});
}

class ReviewBatchUndoRequested extends ReviewBatchEvent {
  const ReviewBatchUndoRequested();
}

class ReviewBatchNextBatchRequested extends ReviewBatchEvent {
  const ReviewBatchNextBatchRequested();
}

class ReviewBatchLiveWallsUpdated extends ReviewBatchEvent {
  const ReviewBatchLiveWallsUpdated(this.walls);

  final List<FirestoreDocument> walls;
}

class _ReviewBatchWallCategorized extends ReviewBatchEvent {
  const _ReviewBatchWallCategorized(this.loadGeneration, this.wallId, this.category);

  final int loadGeneration;
  final String wallId;
  final String category;
}

class _ReviewBatchCountSynced extends ReviewBatchEvent {
  const _ReviewBatchCountSynced(this.loadGeneration, this.count);

  final int loadGeneration;
  final int count;
}

class _ReviewBatchPrefetchAppended extends ReviewBatchEvent {
  const _ReviewBatchPrefetchAppended(this.loadGeneration, this.newWalls, this.lastCursor);

  final int loadGeneration;
  final List<FirestoreDocument> newWalls;
  final String lastCursor;
}

class _ReviewBatchActionFailed extends ReviewBatchEvent {
  const _ReviewBatchActionFailed({
    required this.loadGeneration,
    required this.actionEntry,
    required this.opToken,
    required this.errorMessage,
  });

  final int loadGeneration;
  final UndoableAction actionEntry;
  final int opToken;
  final String errorMessage;
}

class _ReviewBatchActionSucceeded extends ReviewBatchEvent {
  const _ReviewBatchActionSucceeded(this.loadGeneration, this.wallId);

  final int loadGeneration;
  final String wallId;
}

class _ReviewBatchUndoFailed extends ReviewBatchEvent {
  const _ReviewBatchUndoFailed({
    required this.loadGeneration,
    required this.action,
    required this.undoToken,
    required this.preUndoIndex,
    required this.errorMessage,
  });

  final int loadGeneration;
  final UndoableAction action;
  final int undoToken;
  final int preUndoIndex;
  final String errorMessage;
}

class _ReviewBatchUndoSucceeded extends ReviewBatchEvent {
  const _ReviewBatchUndoSucceeded(this.loadGeneration, this.action);

  final int loadGeneration;
  final UndoableAction action;
}

class _ReviewBatchDepthSettled extends ReviewBatchEvent {
  const _ReviewBatchDepthSettled({
    required this.loadGeneration,
    required this.wallId,
    required this.depthToken,
    this.errorMessage,
    this.supersedesError,
  });

  final int loadGeneration;
  final String wallId;
  final int depthToken;
  final String? errorMessage;
  final _ReviewBatchDepthSettled? supersedesError;
}
