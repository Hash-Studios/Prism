import 'dart:async';
import 'dart:math';

import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/wall_comments/data/wall_comments_repository.dart';
import 'package:Prism/features/wall_comments/domain/wall_comment.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum CommentsStatus { loading, ready, failed }

/// The signed-in viewer, or none for a guest. Used for the optimistic row and to keep own comments visible.
typedef CommentViewer = ({String uid, String name, String photo});

final class WallCommentsState {
  const WallCommentsState({
    this.status = CommentsStatus.loading,
    this.comments = const <WallComment>[],
    this.hasMore = false,
    this.loadingMore = false,
    this.sending = false,
    this.blocked = const UnknownBlockedCreators(),
    this.viewerUid = '',
  });

  final CommentsStatus status;
  final List<WallComment> comments;
  final bool hasMore;
  final bool loadingMore;
  final bool sending;
  final BlockedCreators blocked;
  final String viewerUid;

  /// What the sheet lists: no comment by a user the viewer blocked. A guest has no block list.
  List<WallComment> get shown => viewerUid.isEmpty
      ? comments
      : comments.where((c) => c.authorUid == viewerUid || !blocked.blocks(c.authorUid)).toList(growable: false);

  WallCommentsState copyWith({
    CommentsStatus? status,
    List<WallComment>? comments,
    bool? hasMore,
    bool? loadingMore,
    bool? sending,
    BlockedCreators? blocked,
    String? viewerUid,
  }) => WallCommentsState(
    status: status ?? this.status,
    comments: comments ?? this.comments,
    hasMore: hasMore ?? this.hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    sending: sending ?? this.sending,
    blocked: blocked ?? this.blocked,
    viewerUid: viewerUid ?? this.viewerUid,
  );
}

/// One wall's comments: pages newest first, an optimistic add with rollback, and delete.
class WallCommentsCubit extends Cubit<WallCommentsState> {
  WallCommentsCubit({
    required this.wallId,
    required WallCommentsRepository repository,
    required CommentViewer? viewer,
    Stream<BlockedCreators>? blockedCreators,
    BlockedCreators initialBlocked = const UnknownBlockedCreators(),
    String Function()? newRequestId,
  }) : _repository = repository,
       _viewer = viewer,
       _newRequestId = newRequestId ?? _randomRequestId,
       super(WallCommentsState(viewerUid: viewer?.uid ?? '', blocked: initialBlocked)) {
    _blockSub = blockedCreators?.listen((BlockedCreators b) {
      if (!isClosed) emit(state.copyWith(blocked: b));
    });
  }

  final String wallId;
  final WallCommentsRepository _repository;
  CommentViewer? _viewer;
  final String Function() _newRequestId;
  StreamSubscription<BlockedCreators>? _blockSub;
  int _mutationVersion = 0;
  int _loadVersion = 0;
  Future<void>? _firstPage;

  /// The last post that failed. Sending the same text again reuses its request id, so a post that did land
  /// before a timeout is not written twice.
  ({String text, String requestId})? _retry;

  void updateViewer(CommentViewer? viewer) {
    _viewer = viewer;
    emit(state.copyWith(viewerUid: viewer?.uid ?? ''));
  }

  static String _randomRequestId() {
    final Random random = Random.secure();
    return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
        '${List<String>.generate(16, (_) => random.nextInt(36).toRadixString(36)).join()}';
  }

  Future<void> load() {
    final Future<void> request = _loadFirstPage();
    _firstPage = request;
    return request.whenComplete(() {
      if (identical(_firstPage, request)) _firstPage = null;
    });
  }

  Future<void> _loadFirstPage() async {
    final int loadVersion = ++_loadVersion;
    final int mutationVersion = _mutationVersion;
    bool paintedCached = false;
    if (state.comments.where((c) => !c.pending).isEmpty) {
      final ({List<WallComment> items, bool hasMore})? cached = await _repository.readCachedFirstPage(wallId);
      if (isClosed || loadVersion != _loadVersion) return;
      if (cached != null && mutationVersion == _mutationVersion) {
        paintedCached = true;
        emit(
          state.copyWith(
            status: CommentsStatus.ready,
            comments: <WallComment>[...state.comments.where((c) => c.pending), ...cached.items],
            hasMore: cached.hasMore,
            loadingMore: false,
          ),
        );
      }
    }
    if (!paintedCached) {
      final bool hasVisibleRows = state.comments.any((c) => !c.pending);
      emit(state.copyWith(status: hasVisibleRows ? CommentsStatus.ready : CommentsStatus.loading, loadingMore: false));
    }
    try {
      final page = await _repository.fetchPage(wallId);
      if (isClosed || loadVersion != _loadVersion) return;
      if (mutationVersion != _mutationVersion) {
        await load();
        return;
      }
      emit(
        state.copyWith(
          status: CommentsStatus.ready,
          comments: <WallComment>[...state.comments.where((c) => c.pending), ...page.items],
          hasMore: page.hasMore,
        ),
      );
    } catch (error) {
      if (isClosed || loadVersion != _loadVersion) return;
      if (mapFirestoreError(error).code == 'permission-denied') {
        _discardServerComments();
      } else if (state.status != CommentsStatus.ready || !WallCommentsRepository.isTransientReadError(error)) {
        emit(state.copyWith(status: CommentsStatus.failed));
      }
    }
  }

  void _discardServerComments() => emit(
    state.copyWith(
      status: CommentsStatus.failed,
      comments: state.comments.where((comment) => comment.pending).toList(growable: false),
      hasMore: false,
      loadingMore: false,
    ),
  );

  Future<void> loadMore() async {
    if (state.status != CommentsStatus.ready || !state.hasMore || state.loadingMore) return;
    final int loadVersion = _loadVersion;
    final Future<void>? firstPage = _firstPage;
    if (firstPage != null) {
      await firstPage;
      if (isClosed || loadVersion != _loadVersion) return;
    }
    final WallComment? after = state.comments.where((c) => !c.pending).lastOrNull;
    if (state.status != CommentsStatus.ready || !state.hasMore || state.loadingMore || after == null) return;
    final int mutationVersion = _mutationVersion;
    emit(state.copyWith(loadingMore: true));
    try {
      final page = await _repository.fetchPage(wallId, after: after);
      if (isClosed || loadVersion != _loadVersion) return;
      if (mutationVersion != _mutationVersion) {
        emit(state.copyWith(loadingMore: false));
        return;
      }
      final Set<String> have = state.comments.map((c) => c.id).toSet();
      emit(
        state.copyWith(
          comments: <WallComment>[...state.comments, ...page.items.where((c) => !have.contains(c.id))],
          hasMore: page.hasMore,
          loadingMore: false,
        ),
      );
    } catch (error) {
      if (isClosed || loadVersion != _loadVersion) return;
      if (mapFirestoreError(error).code == 'permission-denied') {
        _discardServerComments();
      } else {
        emit(state.copyWith(loadingMore: false));
      }
    }
  }

  /// Shows the comment at once and posts it. Returns null when it posted, or why the server refused it; the
  /// optimistic row is gone again in that case.
  Future<CommentRefusal?> send(String text) async {
    final CommentViewer? viewer = _viewer;
    if (viewer == null) return CommentRefusal.guest;
    if (state.sending) return null;
    _mutationVersion++;
    final ({String text, String requestId})? retry = _retry;
    final String requestId = retry != null && retry.text == text ? retry.requestId : _newRequestId();
    _retry = null;
    final WallComment pending = WallComment(
      id: 'pending_$requestId',
      authorUid: viewer.uid,
      authorName: viewer.name,
      authorPhoto: viewer.photo,
      text: text.trim(),
      createdAt: DateTime.now(),
      pending: true,
    );
    emit(state.copyWith(sending: true, comments: <WallComment>[pending, ...state.comments]));
    try {
      final WallComment posted = await _repository.add(wallId: wallId, text: text, requestId: requestId);
      if (isClosed) return null;
      _mutationVersion++;
      emit(
        state.copyWith(
          sending: false,
          comments: <WallComment>[
            for (final WallComment c in state.comments)
              if (c.id == pending.id) posted else if (c.id != posted.id) c,
          ],
        ),
      );
      return null;
    } on CommentRefusedException catch (e) {
      _retry = (text: text, requestId: requestId);
      _rollback(pending.id);
      return e.refusal;
    } catch (_) {
      _retry = (text: text, requestId: requestId);
      _rollback(pending.id);
      return CommentRefusal.failed;
    }
  }

  void _rollback(String pendingId) {
    if (isClosed) return;
    emit(state.copyWith(sending: false, comments: state.comments.where((c) => c.id != pendingId).toList()));
  }

  /// Removes the row at once and puts it back if the delete fails. Returns whether it was deleted.
  Future<bool> delete(WallComment comment) async {
    _mutationVersion++;
    final List<WallComment> before = state.comments;
    emit(state.copyWith(comments: before.where((c) => c.id != comment.id).toList()));
    try {
      await _repository.delete(wallId: wallId, commentId: comment.id);
      _mutationVersion++;
      return true;
    } catch (_) {
      if (!isClosed && !state.comments.any((c) => c.id == comment.id)) {
        final List<WallComment> restored = <WallComment>[...state.comments];
        final Set<String> following = before.skipWhile((c) => c.id != comment.id).skip(1).map((c) => c.id).toSet();
        final int next = restored.indexWhere((c) => following.contains(c.id));
        restored.insert(next < 0 ? restored.length : next, comment);
        emit(state.copyWith(comments: restored));
      }
      return false;
    }
  }

  @override
  Future<void> close() {
    unawaited(_blockSub?.cancel());
    return super.close();
  }
}
