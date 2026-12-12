import 'dart:async';

import 'package:Prism/features/desktop_submission/data/desktop_submission_repository.dart';
import 'package:Prism/features/desktop_submission/domain/entities/desktop_submission.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'desktop_review_queue_cubit.freezed.dart';

enum DesktopReviewOutcome { done, wallUnavailable, failed }

/// Loading while [submissions] is null and [error] is false.
@freezed
abstract class DesktopReviewQueueState with _$DesktopReviewQueueState {
  const factory DesktopReviewQueueState({List<DesktopSubmission>? submissions, @Default(false) bool error}) =
      _DesktopReviewQueueState;
}

class DesktopReviewQueueCubit extends Cubit<DesktopReviewQueueState> {
  DesktopReviewQueueCubit(
    this._repository, {
    Stream<List<DesktopSubmission>>? queueStream,
    void Function(Set<String> hiddenIds)? onHiddenIdsChanged,
  }) : _queueStream = queueStream,
       _onHiddenIdsChanged = onHiddenIdsChanged,
       super(const DesktopReviewQueueState());

  final DesktopSubmissionRepository _repository;
  Stream<List<DesktopSubmission>>? _queueStream;
  final void Function(Set<String> hiddenIds)? _onHiddenIdsChanged;
  StreamSubscription<List<DesktopSubmission>>? _subscription;
  List<DesktopSubmission>? _rawSubmissions;
  final Set<String> _hiddenIds = <String>{};
  final Set<String> _inFlightIds = <String>{};

  void start() => _subscribe();

  void updateStream(Stream<List<DesktopSubmission>>? stream) {
    _queueStream = stream;
    _rawSubmissions = null;
    if (!isClosed) emit(const DesktopReviewQueueState());
    _subscribe();
  }

  void retry() {
    _rawSubmissions = null;
    if (!isClosed) emit(const DesktopReviewQueueState());
    _subscribe();
  }

  void _subscribe() {
    unawaited(_subscription?.cancel());
    _subscription = (_queueStream ?? _repository.watchReviewQueue()).listen(
      (List<DesktopSubmission> submissions) {
        _rawSubmissions = submissions;
        final Set<String> liveIds = submissions.map((DesktopSubmission s) => s.id).toSet();
        final int before = _hiddenIds.length;
        _hiddenIds.removeWhere((String id) => !_inFlightIds.contains(id) && !liveIds.contains(id));
        if (_hiddenIds.length != before) _notifyHiddenIds();
        if (!isClosed) emit(DesktopReviewQueueState(submissions: _visibleSubmissions(submissions)));
      },
      onError: (Object _) {
        _rawSubmissions = null;
        if (!isClosed) emit(const DesktopReviewQueueState(error: true));
      },
    );
  }

  List<DesktopSubmission> _visibleSubmissions(List<DesktopSubmission> raw) {
    if (_hiddenIds.isEmpty) return raw;
    return raw.where((DesktopSubmission s) => !_hiddenIds.contains(s.id)).toList(growable: false);
  }

  void _notifyHiddenIds() {
    if (isClosed) return;
    _onHiddenIdsChanged?.call(Set<String>.unmodifiable(_hiddenIds));
  }

  void _hideOptimistically(String submissionId) {
    _inFlightIds.add(submissionId);
    final bool added = _hiddenIds.add(submissionId);
    if (added) _notifyHiddenIds();
    final List<DesktopSubmission>? raw = _rawSubmissions;
    if (raw != null && !isClosed) {
      emit(DesktopReviewQueueState(submissions: _visibleSubmissions(raw)));
    }
  }

  void _settleSuccess(String submissionId) {
    _inFlightIds.remove(submissionId);
    final List<DesktopSubmission>? raw = _rawSubmissions;
    if (raw == null) return;
    final bool stillInLiveStream = raw.any((DesktopSubmission s) => s.id == submissionId);
    if (!stillInLiveStream && _hiddenIds.remove(submissionId)) {
      _notifyHiddenIds();
    }
  }

  void _restoreOnFailure(String submissionId) {
    _inFlightIds.remove(submissionId);
    final bool removed = _hiddenIds.remove(submissionId);
    if (removed) _notifyHiddenIds();
    final List<DesktopSubmission>? raw = _rawSubmissions;
    if (raw != null && !isClosed) {
      emit(DesktopReviewQueueState(submissions: _visibleSubmissions(raw)));
    }
  }

  Future<DesktopReviewOutcome> approve(DesktopSubmission submission) async {
    _hideOptimistically(submission.id);
    try {
      await _repository.review(submissionId: submission.id, approve: true);
      _settleSuccess(submission.id);
      return DesktopReviewOutcome.done;
    } on DesktopReviewWallUnavailable {
      _restoreOnFailure(submission.id);
      return DesktopReviewOutcome.wallUnavailable;
    } catch (error, stackTrace) {
      logger.e('Desktop version approve failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
      _restoreOnFailure(submission.id);
      return DesktopReviewOutcome.failed;
    }
  }

  Future<void> reject(DesktopSubmission submission, {required String reason, required String reasonCode}) async {
    _hideOptimistically(submission.id);
    try {
      await _repository.review(submissionId: submission.id, approve: false, reason: reason, reasonCode: reasonCode);
      _settleSuccess(submission.id);
    } catch (error, stackTrace) {
      logger.e('Desktop version reject failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
      _restoreOnFailure(submission.id);
      rethrow;
    }
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
