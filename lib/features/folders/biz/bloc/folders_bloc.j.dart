import 'dart:async';
import 'dart:collection';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/data/repositories/folders_repository_impl.dart';
import 'package:Prism/features/folders/domain/entities/folder_edit.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/shared_folders_repository.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'folders_event.j.dart';
part 'folders_state.j.dart';
part 'folders_bloc.j.freezed.dart';

@injectable
class FoldersBloc extends Bloc<FoldersEvent, FoldersState> {
  FoldersBloc(this._repository, this._publicRepository, {@ignoreParam SharedFoldersRepository? sharedRepository})
    : _sharedRepository = sharedRepository,
      super(FoldersState.initial()) {
    on<FoldersEvent>(_serial);
    _writeFailures = _repository.writeFailures.listen((failure) {
      if (!isClosed && failure.ownerId == _session.userId && failure.revision > _session.writeBoundary) {
        add(FoldersEvent.writeFailed(userId: failure.ownerId, failure: failure.failure));
      }
    });
  }

  final FoldersRepository _repository;
  final PublicFoldersRepository _publicRepository;
  final SharedFoldersRepository? _sharedRepository;

  SharedFoldersRepository? get _shared =>
      _sharedRepository ?? (getIt.isRegistered<SharedFoldersRepository>() ? getIt<SharedFoldersRepository>() : null);

  static int _lastOperationId = 0;
  _FolderSession _session = _FolderSession('', 0);
  late final StreamSubscription<FolderWriteFailure> _writeFailures;
  final Queue<_FolderSession> _eventSessions = Queue<_FolderSession>();
  final Map<int, Completer<bool>> _operations = <int, Completer<bool>>{};

  /// Goes up each time server folders replace the ones in the state.
  int _foldersRevision = 0;

  @override
  void add(FoldersEvent event) {
    if (isClosed) return super.add(event);
    final String? userId = switch (event) {
      _Started(:final userId) when userId != _session.userId => userId,
      _Cleared() => '',
      _WriteFailed(:final userId) => userId,
      _ => null,
    };
    if (userId != null) {
      _session.cancelled.complete();
      _session = _FolderSession(userId, event is _WriteFailed ? _session.writeBoundary : _repository.writeRevision);
      _cancelOperations();
    }
    _eventSessions.add(_session);
    super.add(event);
  }

  void _cancelOperations() {
    for (final completion in _operations.values) {
      completion.complete(false);
    }
    _operations.clear();
  }

  @override
  Future<void> close() async {
    if (!_session.cancelled.isCompleted) _session.cancelled.complete();
    _cancelOperations();
    await _writeFailures.cancel();
    await super.close();
  }

  /// Every event runs in order, so two writes never compute counts and covers from the same old folder.
  Future<void> _serial(FoldersEvent event, Emitter<FoldersState> emit) async {
    final _FolderSession session = _eventSessions.removeFirst();
    _PreQueueOptimistic? preQueue = _applyOptimisticBeforeQueue(event, emit, session);
    final (String, Type)? editKey = switch (event) {
      _RenameRequested(:final folderId) when preQueue != null => (folderId, _RenameRequested),
      _VisibilityRequested(:final folderId) when preQueue != null => (folderId, _VisibilityRequested),
      _ => null,
    };
    if (editKey != null) session.latestFolderEdits[editKey] = event;
    final int foldersRevision = _foldersRevision;
    final Future<void> previous = session.queueTail;
    final Completer<void> done = Completer<void>();
    session.queueTail = done.future;
    try {
      await session.wait(previous);
      // A reload or a rollback that ended while this event waited can put the old folder back, so apply the edit again.
      if (_foldersRevision != foldersRevision || event is _DeleteRequested || event is _FolderLeft) {
        preQueue = _applyOptimisticBeforeQueue(event, emit, session) ?? preQueue;
      }
      switch (event) {
        case _Started():
          await _onStarted(event, emit, session);
        case _Cleared():
          emit(FoldersState.initial());
        case _WriteFailed():
          emit(
            FoldersState.initial().copyWith(
              userId: event.userId,
              status: LoadStatus.failure,
              actionStatus: ActionStatus.failure,
              failure: event.failure,
              queuedWriteFailure: event.failure,
            ),
          );
        case _FolderOpened():
          await _onFolderOpened(event, emit, session);
        case _MembershipRequested():
          await _onMembershipRequested(event, emit, session);
        case _CreateRequested():
          await _onCreateRequested(event, emit, session);
        case _RenameRequested():
          await _onRenameRequested(event, emit, session, preQueue: preQueue);
        case _VisibilityRequested():
          await _onVisibilityRequested(event, emit, session, preQueue: preQueue);
        case _DeleteRequested():
          await _onDeleteRequested(event, emit, session, preQueue: preQueue);
        case _SaveRequested():
          await _onSaveRequested(event, emit, session);
        case _ItemRemoved():
          await _onItemRemoved(event, emit, session);
        case _OrganizeRequested():
          await _onOrganizeRequested(event, emit, session);
        case _EditorRemoved():
          await _onEditorRemoved(event, emit, session, preQueue: preQueue);
        case _FolderLeft():
          await _onFolderLeft(event, emit, session, preQueue: preQueue);
        case _SmartFolderUpserted():
          await _onSmartFolderUpserted(event, emit, session);
      }
    } on _FolderSessionCancelled {
      // A request already sent to Firestore may finish, but cannot update another session or start more writes.
    } finally {
      if (editKey != null && identical(session.latestFolderEdits[editKey], event)) {
        session.latestFolderEdits.remove(editKey);
      }
      done.complete();
    }
  }

  /// Applies pure single-folder optimistic updates at 0ms even when earlier writes are still queued,
  /// capturing only that folder's prior state for safe interleaved rollback.
  _PreQueueOptimistic? _applyOptimisticBeforeQueue(
    FoldersEvent event,
    Emitter<FoldersState> emit,
    _FolderSession session,
  ) {
    if (session.cancelled.isCompleted) return null;
    switch (event) {
      case _DeleteRequested(:final String folderId):
        final FolderEntity? folder = state.folder(folderId);
        if (folder == null || !folder.isOwnedBy(state.userId)) return null;
        final _PreQueueOptimistic patch = _captureRemovedFolder(folder);
        emit(_removeFolderFromState(folderId));
        return patch;
      case _FolderLeft(:final String folderId):
        final FolderEntity? folder = state.folder(folderId);
        if (folder == null || folder.isOwnedBy(state.userId) || _shared == null) return null;
        final _PreQueueOptimistic patch = _captureRemovedFolder(folder);
        emit(_removeFolderFromState(folderId));
        return patch;
      case _RenameRequested(:final String folderId, :final String name):
        final String? normalized = normalizeFolderName(name);
        final FolderEntity? folder = state.folder(folderId);
        if (normalized == null || folder == null || !folder.isOwnedBy(state.userId)) return null;
        final FolderEntity renamed = folder.copyWith(name: normalized, updatedAt: DateTime.now().toUtc());
        emit(state.copyWith(folders: _replace(renamed)));
        return _PreQueueOptimistic(priorFolder: folder, optimisticFolder: renamed);
      case _VisibilityRequested(:final String folderId, :final bool isPublic):
        final FolderEntity? folder = state.folder(folderId);
        if (folder == null || !folder.isOwnedBy(state.userId)) return null;
        final FolderEntity updated = folder.copyWith(isPublic: isPublic);
        emit(state.copyWith(folders: _replace(updated)));
        return _PreQueueOptimistic(priorFolder: folder, optimisticFolder: updated);
      case _EditorRemoved(:final String folderId, :final String uid):
        final FolderEntity? folder = state.folder(folderId);
        if (folder == null || !folder.isOwnedBy(state.userId) || _shared == null) return null;
        final FolderEntity updated = folder.copyWith(
          editors: folder.editors.where((member) => member.uid != uid).toList(),
        );
        emit(state.copyWith(folders: _replace(updated)));
        return _PreQueueOptimistic(priorFolder: folder, optimisticFolder: updated);
      default:
        return null;
    }
  }

  _PreQueueOptimistic _captureRemovedFolder(FolderEntity folder) {
    final String id = folder.id;
    final Set<String> memberKeys = <String>{
      for (final MapEntry<String, Set<String>> entry in state.membership.entries)
        if (entry.value.contains(id)) entry.key,
    };
    return _PreQueueOptimistic(
      priorFolder: folder,
      priorItems: state.items[id],
      priorSections: state.itemSections[id],
      priorItemsStatus: state.itemsStatus[id],
      priorMemberKeys: memberKeys,
    );
  }

  FoldersState _removeFolderFromState(String id) => state.copyWith(
    folders: state.folders.where((folder) => folder.id != id).toList(),
    items: <String, List<FavouriteWallEntity>>{...state.items}..remove(id),
    itemSections: <String, Map<String, String>>{...state.itemSections}..remove(id),
    itemsStatus: <String, LoadStatus>{...state.itemsStatus}..remove(id),
    membership: state.membership.map((key, ids) => MapEntry(key, ids.toSet()..remove(id))),
  );

  FoldersState _restoreRemovedFolder(_PreQueueOptimistic patch) {
    final FolderEntity folder = patch.priorFolder;
    final String id = folder.id;
    final Map<String, List<FavouriteWallEntity>> nextItems = <String, List<FavouriteWallEntity>>{...state.items};
    if (patch.priorItems != null) nextItems[id] = patch.priorItems!;
    final Map<String, Map<String, String>> nextSections = <String, Map<String, String>>{...state.itemSections};
    if (patch.priorSections != null) nextSections[id] = patch.priorSections!;
    final Map<String, LoadStatus> nextStatuses = <String, LoadStatus>{...state.itemsStatus};
    if (patch.priorItemsStatus != null) nextStatuses[id] = patch.priorItemsStatus!;
    final Map<String, Set<String>> nextMembership = <String, Set<String>>{
      for (final MapEntry<String, Set<String>> entry in state.membership.entries)
        entry.key: patch.priorMemberKeys.contains(entry.key) ? <String>{...entry.value, id} : entry.value,
    };
    return state.copyWith(
      folders: _replace(folder),
      items: nextItems,
      itemSections: nextSections,
      itemsStatus: nextStatuses,
      membership: nextMembership,
    );
  }

  /// Adds the event built by [eventFor] and completes when it is handled. True when it succeeded.
  Future<bool> run(FoldersEvent Function(int operationId) eventFor) async {
    if (isClosed) return false;
    final int operationId = ++_lastOperationId;
    final Completer<bool> completion = Completer<bool>();
    add(eventFor(operationId));
    _operations[operationId] = completion;
    return completion.future;
  }

  void _finish(Emitter<FoldersState> emit, int operationId, {Failure? failure}) {
    emit(
      state.copyWith(
        actionStatus: failure == null ? ActionStatus.success : ActionStatus.failure,
        completedOperationId: operationId,
        failure: failure,
      ),
    );
    _operations.remove(operationId)?.complete(failure == null);
  }

  List<FolderEntity> _sorted(Iterable<FolderEntity> folders) =>
      folders.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<FolderEntity> _replace(FolderEntity folder, [List<FolderEntity>? base]) =>
      _sorted(<FolderEntity>[folder, ...(base ?? state.folders).where((other) => other.id != folder.id)]);

  FoldersState _forgetFolder(String id, [FoldersState? base]) {
    final FoldersState target = base ?? state;
    return target.copyWith(
      folders: target.folders.where((folder) => folder.id != id).toList(),
      items: <String, List<FavouriteWallEntity>>{...target.items}..remove(id),
      itemSections: <String, Map<String, String>>{...target.itemSections}..remove(id),
      itemsStatus: <String, LoadStatus>{...target.itemsStatus, id: LoadStatus.success},
      membership: target.membership.map((key, ids) => MapEntry(key, ids.toSet()..remove(id))),
    );
  }

  Map<String, Set<String>> _withMembership(
    String itemKey,
    String folderId, {
    required bool member,
    Map<String, Set<String>>? base,
  }) {
    final Map<String, Set<String>> map = base ?? state.membership;
    final Set<String>? known = map[itemKey];
    if (known == null) return map;
    return <String, Set<String>>{
      ...map,
      itemKey: member ? <String>{...known, folderId} : (known.toSet()..remove(folderId)),
    };
  }

  Future<void> _onStarted(_Started event, Emitter<FoldersState> emit, _FolderSession session) async {
    final bool sameUser = event.userId == state.userId;
    emit(
      (sameUser ? state : FoldersState.initial().copyWith(userId: event.userId)).copyWith(
        status: LoadStatus.loading,
        failure: null,
        queuedWriteFailure: null,
      ),
    );
    if (state.folders.isEmpty && _repository is FoldersRepositoryImpl) {
      final List<FolderEntity>? cached = await session.wait(_repository.readCachedFolders(event.userId));
      if (cached != null) emit(state.copyWith(status: LoadStatus.success, folders: _sorted(cached)));
    }
    final Result<List<FolderEntity>> result = await session.wait(_repository.fetchFolders(event.userId));
    if (result.isSuccess) _foldersRevision++;
    result.fold(
      onSuccess: (folders) => emit(
        state.copyWith(
          status: LoadStatus.success,
          folders: _sorted(folders),
          items: const {},
          itemSections: const {},
          itemsStatus: const {},
          membership: const {},
          membershipStatus: const {},
        ),
      ),
      // Offline, the repository answers from its snapshot, so a failure here is a real one.
      onFailure: (failure) => emit(state.copyWith(status: LoadStatus.failure, failure: failure)),
    );
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<void> _onFolderOpened(_FolderOpened event, Emitter<FoldersState> emit, _FolderSession session) async {
    final String id = event.folderId;
    emit(state.copyWith(itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.loading}));
    if (!state.items.containsKey(id) && state.userId.isNotEmpty && _repository is FoldersRepositoryImpl) {
      final List<FolderItem>? cachedItems = await session.wait(_repository.readCachedItems(id, userId: state.userId));
      if (cachedItems != null) {
        // The page shows these walls at once. The status stays loading, so no edit starts from an old snapshot.
        final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[for (final FolderItem i in cachedItems) i.wall];
        emit(
          state.copyWith(
            items: <String, List<FavouriteWallEntity>>{...state.items, id: walls},
            itemSections: <String, Map<String, String>>{
              ...state.itemSections,
              id: <String, String>{
                for (final FolderItem item in cachedItems)
                  if (item.sectionId case final String sectionId) folderItemKey(item.wall): sectionId,
              },
            },
          ),
        );
      }
    }
    // Only fetch all folders when the list isn't loaded yet, the folder isn't known, or an explicit refresh was requested.
    final bool known = state.folder(id) != null;
    final bool shouldFetchFolders =
        state.userId.isNotEmpty && (state.status != LoadStatus.success || !known || event.refreshFolders);
    if (shouldFetchFolders) {
      final Result<List<FolderEntity>> folders = await session.wait(_repository.fetchFolders(state.userId));
      if (folders.failure case final failure? when !known) {
        emit(state.copyWith(itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.failure}));
        _finish(emit, event.operationId, failure: failure);
        return;
      }
      if (folders.data case final List<FolderEntity> list) {
        _foldersRevision++;
        emit(state.copyWith(status: LoadStatus.success, folders: _sorted(list)));
      }
      // Still not in the list: the folder is someone else's or gone. The page shows its public projection, if any.
      if (state.folder(id) == null) {
        emit(_forgetFolder(id));
        _finish(emit, event.operationId);
        return;
      }
    }
    final Result<List<FolderItem>?> result = await session.wait(_repository.fetchItems(id, userId: state.userId));
    if (result.failure case final Failure failure) {
      emit(state.copyWith(itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.failure}));
      _finish(emit, event.operationId, failure: failure);
      return;
    }
    final List<FolderItem>? items = result.data;
    if (items == null) {
      emit(_forgetFolder(id));
      _finish(emit, event.operationId);
      return;
    }
    final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[for (final FolderItem i in items) i.wall];
    final Set<String> present = <String>{for (final FavouriteWallEntity wall in walls) folderItemKey(wall)};
    final FolderEntity? existing = state.folder(id);
    final List<FolderEntity> nextFolders = existing != null && existing.itemCount != walls.length
        ? _replace(existing.copyWith(itemCount: walls.length))
        : state.folders;
    emit(
      state.copyWith(
        folders: nextFolders,
        items: <String, List<FavouriteWallEntity>>{...state.items, id: walls},
        itemSections: <String, Map<String, String>>{
          ...state.itemSections,
          id: <String, String>{
            for (final FolderItem item in items)
              if (item.sectionId case final String sectionId) folderItemKey(item.wall): sectionId,
          },
        },
        itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.success},
        membership: state.membership.map(
          (key, ids) => MapEntry(key, present.contains(key) ? <String>{...ids, id} : (ids.toSet()..remove(id))),
        ),
      ),
    );
    _finish(emit, event.operationId);
  }

  Future<Failure?> _loadMembership(FavouriteWallEntity wall, Emitter<FoldersState> emit, _FolderSession session) async {
    session.ensureActive();
    final String key = folderItemKey(wall);
    final Result<Set<String>> result = state.folders.isEmpty
        ? Result.success(<String>{})
        : await session.wait(_repository.foldersContaining(state.folders.map((folder) => folder.id).toList(), key));
    return result.fold(
      onSuccess: (ids) {
        emit(
          state.copyWith(
            membership: <String, Set<String>>{...state.membership, key: ids},
            membershipStatus: <String, LoadStatus>{...state.membershipStatus, key: LoadStatus.success},
          ),
        );
        return null;
      },
      onFailure: (failure) {
        emit(
          state.copyWith(membershipStatus: <String, LoadStatus>{...state.membershipStatus, key: LoadStatus.failure}),
        );
        return failure;
      },
    );
  }

  Future<void> _onMembershipRequested(
    _MembershipRequested event,
    Emitter<FoldersState> emit,
    _FolderSession session,
  ) async {
    final String key = folderItemKey(event.wall);
    emit(state.copyWith(membershipStatus: <String, LoadStatus>{...state.membershipStatus, key: LoadStatus.loading}));
    _finish(emit, event.operationId, failure: await session.wait(_loadMembership(event.wall, emit, session)));
  }

  Future<Failure?> _create(_CreateRequested event, Emitter<FoldersState> emit, _FolderSession session) async {
    session.ensureActive();
    final String? name = normalizeFolderName(event.name);
    if (name == null) return const ValidationFailure('A folder name needs 1 to $folderNameMaxLength characters.');
    if (state.userId.isEmpty) return const ValidationFailure('Sign in to make folders.');
    final FavouriteWallEntity? wall = event.wall;
    final DateTime now = DateTime.now().toUtc();
    final FolderEntity empty = FolderEntity(
      id: event.folderId ?? newFolderId(),
      ownerId: state.userId,
      name: name,
      createdAt: now,
      updatedAt: now,
      itemCount: 0,
      covers: const <String>[],
    );
    final FolderEntity folder = wall == null ? empty : empty.withItemAdded(wall.thumbnailUrl, now);

    // Minimal rollback snapshot.
    final List<FolderEntity> previousFolders = state.folders;
    final Map<String, List<FavouriteWallEntity>> previousItems = state.items;
    final Map<String, LoadStatus> previousItemsStatus = state.itemsStatus;
    final Map<String, Set<String>> previousMembership = state.membership;

    // 0ms optimistic emit using the client-generated Firestore-shaped folder id.
    emit(
      state.copyWith(
        folders: _replace(folder),
        items: <String, List<FavouriteWallEntity>>{
          ...state.items,
          folder.id: <FavouriteWallEntity>[?wall],
        },
        itemsStatus: <String, LoadStatus>{...state.itemsStatus, folder.id: LoadStatus.success},
        membership: wall == null ? state.membership : _withMembership(folderItemKey(wall), folder.id, member: true),
      ),
    );

    final Result<void> result = await session.wait(_repository.createFolder(folder, firstWall: wall));
    if (result.failure case final Failure failure) {
      emit(
        state.copyWith(
          folders: previousFolders,
          items: previousItems,
          itemsStatus: previousItemsStatus,
          membership: previousMembership,
        ),
      );
      return failure;
    }
    return null;
  }

  Future<void> _onCreateRequested(_CreateRequested event, Emitter<FoldersState> emit, _FolderSession session) async {
    _finish(emit, event.operationId, failure: await session.wait(_create(event, emit, session)));
  }

  Future<void> _onRenameRequested(
    _RenameRequested event,
    Emitter<FoldersState> emit,
    _FolderSession session, {
    _PreQueueOptimistic? preQueue,
  }) async {
    final String? name = normalizeFolderName(event.name);
    final FolderEntity? current = state.folder(event.folderId);
    final FolderEntity? prior = preQueue?.priorFolder ?? current;
    if (name == null || prior == null || !prior.isOwnedBy(state.userId)) {
      _finish(emit, event.operationId, failure: const ValidationFailure('Cannot rename this folder.'));
      return;
    }
    final FolderEntity renamed =
        preQueue?.optimisticFolder ?? prior.copyWith(name: name, updatedAt: DateTime.now().toUtc());
    if (preQueue == null) {
      // 0ms optimistic rename when folder appeared via an earlier queued create.
      emit(state.copyWith(folders: _replace(renamed)));
    }
    final Result<void> result = await session.wait(_repository.renameFolder(renamed));
    final FolderEntity? latest = state.folder(event.folderId);
    if (latest != null) {
      if (result.isFailure && latest.name == renamed.name) {
        emit(
          state.copyWith(
            folders: _replace(latest.copyWith(name: prior.name, updatedAt: prior.updatedAt)),
          ),
        );
      } else if (result.isSuccess &&
          latest.name != renamed.name &&
          session.isLatestFolderEdit(event.folderId, _RenameRequested, event)) {
        // A replay while this rename waited may have replaced its optimistic name.
        emit(
          state.copyWith(
            folders: _replace(latest.copyWith(name: renamed.name, updatedAt: renamed.updatedAt)),
          ),
        );
      }
    }
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<void> _onVisibilityRequested(
    _VisibilityRequested event,
    Emitter<FoldersState> emit,
    _FolderSession session, {
    _PreQueueOptimistic? preQueue,
  }) async {
    final FolderEntity? current = state.folder(event.folderId);
    final FolderEntity? prior = preQueue?.priorFolder ?? current;
    if (prior == null || !prior.isOwnedBy(state.userId)) {
      _finish(emit, event.operationId, failure: const ValidationFailure('Cannot change this folder.'));
      return;
    }
    if (preQueue == null) {
      emit(state.copyWith(folders: _replace(prior.copyWith(isPublic: event.isPublic))));
    }
    final Result<bool> result = await session.wait(_publicRepository.setPublic(prior.id, isPublic: event.isPublic));
    if (result.isFailure) {
      final FolderEntity? latest = state.folder(event.folderId);
      if (latest != null && latest.isPublic == event.isPublic) {
        emit(state.copyWith(folders: _replace(latest.copyWith(isPublic: prior.isPublic))));
      }
    } else if (result.data case final bool serverIsPublic) {
      final FolderEntity? latest = state.folder(event.folderId);
      if (latest != null &&
          latest.isPublic != serverIsPublic &&
          session.isLatestFolderEdit(event.folderId, _VisibilityRequested, event)) {
        emit(state.copyWith(folders: _replace(latest.copyWith(isPublic: serverIsPublic))));
      }
      if (_repository is FoldersRepositoryImpl) {
        await session.wait(
          _repository.saveCachedVisibility(prior.id, userId: session.userId, isPublic: serverIsPublic),
        );
      }
    }
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<void> _onDeleteRequested(
    _DeleteRequested event,
    Emitter<FoldersState> emit,
    _FolderSession session, {
    _PreQueueOptimistic? preQueue,
  }) async {
    final String id = event.folderId;
    if (preQueue == null) {
      if (state.folder(id) case final FolderEntity folder when !folder.isOwnedBy(state.userId)) {
        _finish(emit, event.operationId, failure: const ValidationFailure('Only the owner can delete this folder.'));
        return;
      }
    }
    final _PreQueueOptimistic? rollbackPatch =
        preQueue ?? (state.folder(id) != null ? _captureRemovedFolder(state.folder(id)!) : null);
    if (preQueue == null) {
      emit(_removeFolderFromState(id));
    }

    final Result<void> result = await session.wait(
      _repository.deleteFolder(id, userId: state.userId, isCancelled: () => session.cancelled.isCompleted),
    );
    if (result.isFailure && rollbackPatch != null) {
      emit(_restoreRemovedFolder(rollbackPatch));
    }
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<_FolderWriteOutcome> _persistAdd(
    String folderId,
    FolderEntity optimisticFolder,
    FavouriteWallEntity wall,
    String userId,
    _FolderSession session,
  ) async {
    session.ensureActive();
    final Result<void> result = await session.wait(_repository.addItem(optimisticFolder, wall, userId: userId));
    return _FolderWriteOutcome(folderId: folderId, isAdd: true, failure: result.failure);
  }

  Future<_FolderWriteOutcome> _persistRemove(
    String folderId,
    FolderEntity priorFolder,
    FolderEntity? optimisticFolder,
    // Only walls the server sent. Saved walls from before a failed open can be old.
    List<FavouriteWallEntity>? priorLoaded,
    FavouriteWallEntity wall,
    DateTime now,
    String userId,
    _FolderSession session,
  ) async {
    session.ensureActive();
    final String key = folderItemKey(wall);
    final bool loadedContainsItem = priorLoaded?.any((item) => folderItemKey(item) == key) ?? false;
    if (loadedContainsItem && optimisticFolder != null) {
      final Result<void> result = await session.wait(_repository.removeItem(optimisticFolder, wall, userId: userId));
      return _FolderWriteOutcome(folderId: folderId, isAdd: false, failure: result.failure);
    }

    final Result<Set<String>> membership = await session.wait(_repository.foldersContaining(<String>[folderId], key));
    if (membership.failure case final Failure failure) {
      return _FolderWriteOutcome(folderId: folderId, isAdd: false, failure: failure);
    }
    if (!membership.data!.contains(folderId)) {
      return _FolderWriteOutcome(folderId: folderId, isAdd: false, alreadyAbsent: true);
    }

    final Result<List<FolderItem>?> newestResult = await session.wait(
      _repository.fetchItems(folderId, userId: userId, limit: folderMaxCovers + 1),
    );
    if (newestResult.failure case final Failure failure) {
      return _FolderWriteOutcome(folderId: folderId, isAdd: false, failure: failure);
    }
    final List<FavouriteWallEntity>? newest = newestResult.data?.map((item) => item.wall).toList();
    if (newest == null) {
      return _FolderWriteOutcome(
        folderId: folderId,
        isAdd: false,
        vanished: true,
        failure: const ValidationFailure('This folder is gone.'),
      );
    }
    final List<String> covers = newest
        .where((item) => folderItemKey(item) != key)
        .map((item) => item.thumbnailUrl)
        .toList();
    final FolderEntity exactNext = priorFolder.withItemRemoved(covers, now);
    final Result<void> result = await session.wait(_repository.removeItem(exactNext, wall, userId: userId));
    return _FolderWriteOutcome(
      folderId: folderId,
      isAdd: false,
      failure: result.failure,
      reconciledFolder: result.isSuccess ? exactNext : null,
    );
  }

  Future<Failure?> _remove(
    String folderId,
    FavouriteWallEntity wall,
    Emitter<FoldersState> emit,
    _FolderSession session,
  ) async {
    session.ensureActive();
    final FolderEntity? folder = state.folder(folderId);
    if (folder == null) return const ValidationFailure('This folder is gone.');
    final String key = folderItemKey(wall);
    final List<FavouriteWallEntity>? loaded = state.items[folderId];
    final bool loadedContainsItem = loaded?.any((item) => folderItemKey(item) == key) ?? false;
    final bool knownMember = loadedContainsItem || (state.membership[key]?.contains(folderId) ?? false);
    final DateTime now = DateTime.now().toUtc();

    final List<FolderEntity> previousFolders = state.folders;
    final Map<String, List<FavouriteWallEntity>> previousItems = state.items;
    final Map<String, Map<String, String>> previousItemSections = state.itemSections;
    final Map<String, Set<String>> previousMembership = state.membership;

    FolderEntity? optimisticNext;
    if (knownMember) {
      final List<String> optimisticCovers = loadedContainsItem
          ? loaded!.where((item) => folderItemKey(item) != key).map((item) => item.thumbnailUrl).toList()
          : folder.covers.where((url) => url != wall.thumbnailUrl).toList();
      optimisticNext = folder.withItemRemoved(optimisticCovers, now);
      // 0ms optimistic item removal.
      emit(
        state.copyWith(
          folders: _replace(optimisticNext),
          items: loaded == null || !loadedContainsItem
              ? state.items
              : <String, List<FavouriteWallEntity>>{
                  ...state.items,
                  folderId: loaded.where((item) => folderItemKey(item) != key).toList(),
                },
          itemSections: state.itemSections[folderId]?.containsKey(key) ?? false
              ? <String, Map<String, String>>{
                  ...state.itemSections,
                  folderId: <String, String>{...state.itemSections[folderId]!}..remove(key),
                }
              : state.itemSections,
          membership: _withMembership(key, folderId, member: false),
        ),
      );
    }

    final _FolderWriteOutcome outcome = await _persistRemove(
      folderId,
      folder,
      optimisticNext,
      state.itemsStatus[folderId] == LoadStatus.success ? loaded : null,
      wall,
      now,
      state.userId,
      session,
    );

    if (outcome.vanished) {
      emit(_forgetFolder(folderId));
      return outcome.failure;
    }
    if (outcome.alreadyAbsent) {
      emit(
        state.copyWith(
          folders: previousFolders,
          items: previousItems,
          itemSections: previousItemSections,
          membership: _withMembership(key, folderId, member: false, base: previousMembership),
        ),
      );
      return null;
    }
    if (outcome.failure case final Failure failure) {
      if (knownMember) {
        emit(
          state.copyWith(
            folders: previousFolders,
            items: previousItems,
            itemSections: previousItemSections,
            membership: previousMembership,
          ),
        );
      }
      return failure;
    }
    if (outcome.reconciledFolder case final FolderEntity reconciled) {
      emit(
        state.copyWith(
          folders: _replace(reconciled),
          itemSections: state.itemSections[folderId]?.containsKey(key) ?? false
              ? <String, Map<String, String>>{
                  ...state.itemSections,
                  folderId: <String, String>{...state.itemSections[folderId]!}..remove(key),
                }
              : state.itemSections,
          membership: _withMembership(key, folderId, member: false),
        ),
      );
    }
    return null;
  }

  Future<void> _onSaveRequested(_SaveRequested event, Emitter<FoldersState> emit, _FolderSession session) async {
    final String key = folderItemKey(event.wall);
    final Failure? failure = state.membership.containsKey(key)
        ? null
        : await session.wait(_loadMembership(event.wall, emit, session));
    final Set<String>? current = state.membership[key];
    if (failure != null || current == null) {
      _finish(emit, event.operationId, failure: failure ?? const ServerFailure('Could not read folders.'));
      return;
    }

    final List<String> toAdd = event.folderIds.difference(current).toList();
    final List<String> toRemove = current.difference(event.folderIds).toList();
    if (toAdd.isEmpty && toRemove.isEmpty) {
      _finish(emit, event.operationId);
      return;
    }

    final Map<String, FolderEntity> priorFoldersById = <String, FolderEntity>{};
    Failure? missingFolderFailure;
    final List<String> validToAdd = <String>[];
    final List<String> validToRemove = <String>[];
    for (final String id in toAdd) {
      final FolderEntity? folder = state.folder(id);
      if (folder == null) {
        missingFolderFailure ??= const ValidationFailure('This folder is gone.');
      } else {
        priorFoldersById[id] = folder;
        validToAdd.add(id);
      }
    }
    for (final String id in toRemove) {
      final FolderEntity? folder = state.folder(id);
      if (folder == null) {
        missingFolderFailure ??= const ValidationFailure('This folder is gone.');
      } else {
        priorFoldersById[id] = folder;
        validToRemove.add(id);
      }
    }
    if (validToAdd.isEmpty && validToRemove.isEmpty) {
      _finish(emit, event.operationId, failure: missingFolderFailure);
      return;
    }

    final DateTime now = DateTime.now().toUtc();
    final String userId = state.userId;
    final Map<String, List<FavouriteWallEntity>?> priorItemsById = <String, List<FavouriteWallEntity>?>{
      for (final String id in priorFoldersById.keys) id: state.items[id],
    };
    final Map<String, Map<String, String>?> priorSectionsById = <String, Map<String, String>?>{
      for (final String id in priorFoldersById.keys) id: state.itemSections[id],
    };

    // Build all optimistic diffs in one pass and emit at 0ms.
    final Map<String, FolderEntity> optimisticAdded = <String, FolderEntity>{};
    final Map<String, FolderEntity> optimisticRemoved = <String, FolderEntity>{};
    List<FolderEntity> nextFolders = state.folders;
    final Map<String, List<FavouriteWallEntity>> nextItems = <String, List<FavouriteWallEntity>>{...state.items};
    final Map<String, Map<String, String>> nextItemSections = <String, Map<String, String>>{...state.itemSections};
    final Set<String> nextMemberIds = Set<String>.of(current);
    bool itemsChanged = false;
    bool sectionsChanged = false;

    for (final String id in validToAdd) {
      final FolderEntity next = priorFoldersById[id]!.withItemAdded(event.wall.thumbnailUrl, now);
      optimisticAdded[id] = next;
      nextFolders = _replace(next, nextFolders);
      final List<FavouriteWallEntity>? loaded = priorItemsById[id];
      if (loaded != null) {
        nextItems[id] = <FavouriteWallEntity>[event.wall, ...loaded.where((item) => folderItemKey(item) != key)];
        itemsChanged = true;
      }
      final Map<String, String>? sectionMap = priorSectionsById[id];
      if (sectionMap != null && sectionMap.containsKey(key)) {
        nextItemSections[id] = <String, String>{...sectionMap}..remove(key);
        sectionsChanged = true;
      }
      nextMemberIds.add(id);
    }

    for (final String id in validToRemove) {
      final FolderEntity folder = priorFoldersById[id]!;
      final List<FavouriteWallEntity>? loaded = priorItemsById[id];
      final bool loadedContainsItem = loaded?.any((item) => folderItemKey(item) == key) ?? false;
      final List<String> optimisticCovers = loadedContainsItem
          ? loaded!.where((item) => folderItemKey(item) != key).map((item) => item.thumbnailUrl).toList()
          : folder.covers.where((url) => url != event.wall.thumbnailUrl).toList();
      final FolderEntity next = folder.withItemRemoved(optimisticCovers, now);
      optimisticRemoved[id] = next;
      nextFolders = _replace(next, nextFolders);
      if (loaded != null && loadedContainsItem) {
        nextItems[id] = loaded.where((item) => folderItemKey(item) != key).toList();
        itemsChanged = true;
      }
      final Map<String, String>? sectionMap = priorSectionsById[id];
      if (sectionMap != null && sectionMap.containsKey(key)) {
        nextItemSections[id] = <String, String>{...sectionMap}..remove(key);
        sectionsChanged = true;
      }
      nextMemberIds.remove(id);
    }

    emit(
      state.copyWith(
        folders: nextFolders,
        items: itemsChanged ? nextItems : state.items,
        itemSections: sectionsChanged ? nextItemSections : state.itemSections,
        membership: <String, Set<String>>{...state.membership, key: nextMemberIds},
      ),
    );

    // Persist all independent folder adds and removes in parallel.
    final List<Future<_FolderWriteOutcome>> tasks = <Future<_FolderWriteOutcome>>[
      for (final String id in validToAdd) _persistAdd(id, optimisticAdded[id]!, event.wall, userId, session),
      for (final String id in validToRemove)
        _persistRemove(
          id,
          priorFoldersById[id]!,
          optimisticRemoved[id],
          state.itemsStatus[id] == LoadStatus.success ? priorItemsById[id] : null,
          event.wall,
          now,
          userId,
          session,
        ),
    ];
    final List<_FolderWriteOutcome> outcomes = await session.wait(Future.wait(tasks));

    // Reconcile per-folder outcomes: rollback only failed folders, forget vanished folders, patch refilled covers.
    FoldersState reconciled = state;
    bool stateChanged = false;
    Failure? firstFailure = missingFolderFailure;

    for (final _FolderWriteOutcome outcome in outcomes) {
      final String id = outcome.folderId;
      if (outcome.failure != null && firstFailure == null) {
        firstFailure = outcome.failure;
      }
      if (outcome.vanished) {
        reconciled = _forgetFolder(id, reconciled);
        stateChanged = true;
        continue;
      }
      if (outcome.alreadyAbsent) {
        reconciled = _rollbackSingleFolder(
          reconciled,
          folderId: id,
          priorFolder: priorFoldersById[id]!,
          priorItems: priorItemsById[id],
          priorSections: priorSectionsById[id],
          itemKey: key,
          wasMember: false,
        );
        stateChanged = true;
        continue;
      }
      if (outcome.failure != null) {
        reconciled = _rollbackSingleFolder(
          reconciled,
          folderId: id,
          priorFolder: priorFoldersById[id]!,
          priorItems: priorItemsById[id],
          priorSections: priorSectionsById[id],
          itemKey: key,
          wasMember: !outcome.isAdd,
        );
        stateChanged = true;
        continue;
      }
      if (outcome.reconciledFolder case final FolderEntity exactFolder) {
        reconciled = reconciled.copyWith(folders: _replace(exactFolder, reconciled.folders));
        stateChanged = true;
      }
    }

    if (stateChanged) {
      emit(reconciled);
    }
    _finish(emit, event.operationId, failure: firstFailure);
  }

  FoldersState _rollbackSingleFolder(
    FoldersState target, {
    required String folderId,
    required FolderEntity priorFolder,
    required List<FavouriteWallEntity>? priorItems,
    required Map<String, String>? priorSections,
    required String itemKey,
    required bool wasMember,
  }) {
    final Map<String, List<FavouriteWallEntity>> items = <String, List<FavouriteWallEntity>>{...target.items};
    if (priorItems == null) {
      items.remove(folderId);
    } else {
      items[folderId] = priorItems;
    }
    final Map<String, Map<String, String>> sections = <String, Map<String, String>>{...target.itemSections};
    if (priorSections == null) {
      sections.remove(folderId);
    } else {
      sections[folderId] = priorSections;
    }
    return target.copyWith(
      folders: _replace(priorFolder, target.folders),
      items: items,
      itemSections: sections,
      membership: _withMembership(itemKey, folderId, member: wasMember, base: target.membership),
    );
  }

  Future<void> _onItemRemoved(_ItemRemoved event, Emitter<FoldersState> emit, _FolderSession session) async {
    _finish(emit, event.operationId, failure: await session.wait(_remove(event.folderId, event.wall, emit, session)));
  }

  /// The owner and the editors organize. The edit is applied optimistically at 0ms so drag-and-drop never snaps back,
  /// and rolled back cleanly if persistence fails.
  Future<void> _onOrganizeRequested(
    _OrganizeRequested event,
    Emitter<FoldersState> emit,
    _FolderSession session,
  ) async {
    final FolderEntity? folder = state.folder(event.folderId);
    final List<FavouriteWallEntity>? walls = state.items[event.folderId];
    final Map<String, String> known = state.itemSections[event.folderId] ?? const <String, String>{};
    final FolderEditResult? change =
        folder == null ||
            walls == null ||
            state.itemsStatus[event.folderId] != LoadStatus.success ||
            folder.roleOf(state.userId) == null
        ? null
        : applyFolderEdit(folder.sections, <String, String?>{
            for (final FavouriteWallEntity wall in walls) folderItemKey(wall): known[folderItemKey(wall)],
          }, event.edit);
    if (folder == null || change == null) {
      _finish(emit, event.operationId, failure: const ValidationFailure('Cannot organize this folder.'));
      return;
    }
    if (change.sections == null && change.moves.isEmpty) {
      _finish(emit, event.operationId);
      return;
    }

    final List<FolderEntity> previousFolders = state.folders;
    final Map<String, Map<String, String>> previousItemSections = state.itemSections;

    // 0ms optimistic application of section list and all wall moves.
    final Map<String, String> optimisticItemSections = <String, String>{...?state.itemSections[folder.id]};
    change.moves.forEach(
      (key, sectionId) =>
          sectionId == null ? optimisticItemSections.remove(key) : optimisticItemSections[key] = sectionId,
    );
    emit(
      state.copyWith(
        folders: change.sections == null ? state.folders : _replace(folder.copyWith(sections: change.sections)),
        itemSections: change.moves.isEmpty
            ? state.itemSections
            : <String, Map<String, String>>{...state.itemSections, folder.id: optimisticItemSections},
      ),
    );

    final List<MapEntry<String, String?>> entries = change.moves.entries.toList();
    bool sectionsCommitted = false;
    final Map<String, String?> committedMoves = <String, String?>{};
    int start = 0;
    do {
      session.ensureActive();
      final List<FolderSection>? sections = start == 0 ? change.sections : null;
      final int end = (start + folderOrganizeMaxWrites - (sections == null ? 0 : 1)).clamp(0, entries.length);
      final Map<String, String?> moves = Map<String, String?>.fromEntries(entries.sublist(start, end));
      final Result<void> result = await session.wait(
        _repository.organize(folder, userId: state.userId, sections: sections, moves: moves),
      );
      if (result.isFailure) {
        if (!sectionsCommitted && committedMoves.isEmpty) {
          emit(state.copyWith(folders: previousFolders, itemSections: previousItemSections));
        } else {
          final Map<String, String> rolledItemSections = <String, String>{...?previousItemSections[folder.id]};
          committedMoves.forEach(
            (key, sectionId) =>
                sectionId == null ? rolledItemSections.remove(key) : rolledItemSections[key] = sectionId,
          );
          emit(
            state.copyWith(
              folders: sectionsCommitted && change.sections != null
                  ? _replace(folder.copyWith(sections: change.sections), previousFolders)
                  : previousFolders,
              itemSections: <String, Map<String, String>>{...previousItemSections, folder.id: rolledItemSections},
            ),
          );
        }
        _finish(emit, event.operationId, failure: result.failure);
        return;
      }
      if (sections != null) sectionsCommitted = true;
      committedMoves.addAll(moves);
      start = end;
    } while (start < entries.length);
    _finish(emit, event.operationId);
  }

  Future<void> _onEditorRemoved(
    _EditorRemoved event,
    Emitter<FoldersState> emit,
    _FolderSession session, {
    _PreQueueOptimistic? preQueue,
  }) async {
    final FolderEntity? current = state.folder(event.folderId);
    final FolderEntity? prior = preQueue?.priorFolder ?? current;
    if (prior == null || !prior.isOwnedBy(state.userId)) {
      _finish(emit, event.operationId, failure: const ValidationFailure('Cannot edit folder members.'));
      return;
    }
    final SharedFoldersRepository? shared = _shared;
    if (shared == null) {
      _finish(emit, event.operationId, failure: const ServerFailure('Shared folders unavailable.'));
      return;
    }
    if (preQueue == null) {
      final FolderEntity updated = prior.copyWith(
        editors: prior.editors.where((member) => member.uid != event.uid).toList(),
      );
      emit(state.copyWith(folders: _replace(updated)));
    }
    final Result<void> result = await session.wait(shared.removeMember(prior.id, event.uid));
    if (result.isFailure) {
      final FolderEntity? latest = state.folder(event.folderId);
      if (latest != null && !latest.editors.any((m) => m.uid == event.uid)) {
        final removed = prior.editors.where((m) => m.uid == event.uid);
        if (removed.isNotEmpty) {
          emit(state.copyWith(folders: _replace(latest.copyWith(editors: [...latest.editors, ...removed]))));
        }
      }
    }
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<void> _onFolderLeft(
    _FolderLeft event,
    Emitter<FoldersState> emit,
    _FolderSession session, {
    _PreQueueOptimistic? preQueue,
  }) async {
    final String id = event.folderId;
    final FolderEntity? prior = preQueue?.priorFolder ?? state.folder(id);
    if (prior == null || prior.isOwnedBy(state.userId)) {
      _finish(emit, event.operationId, failure: const ValidationFailure('Cannot leave this folder.'));
      return;
    }
    final SharedFoldersRepository? shared = _shared;
    if (shared == null) {
      _finish(emit, event.operationId, failure: const ServerFailure('Shared folders unavailable.'));
      return;
    }
    final _PreQueueOptimistic rollbackPatch = preQueue ?? _captureRemovedFolder(prior);
    if (preQueue == null) {
      emit(_removeFolderFromState(id));
    }
    final Result<void> result = await session.wait(shared.leave(id));
    if (result.isFailure) {
      emit(_restoreRemovedFolder(rollbackPatch));
    } else if (_repository is FoldersRepositoryImpl) {
      await session.wait(_repository.removeCachedFolder(id, userId: session.userId));
    }
    _finish(emit, event.operationId, failure: result.failure);
  }

  Future<void> _onSmartFolderUpserted(
    _SmartFolderUpserted event,
    Emitter<FoldersState> emit,
    _FolderSession session,
  ) async {
    final FolderEntity folder = event.folder;
    final String id = folder.id;
    // Patch this smart folder immediately at 0ms, then sync its items and authoritative folder doc without wiping other caches.
    emit(
      state.copyWith(
        status: LoadStatus.success,
        folders: _replace(folder),
        itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.loading},
      ),
    );
    final Future<Result<List<FolderItem>?>> itemsFuture = _repository.fetchItems(id, userId: state.userId);
    final Future<Result<List<FolderEntity>>?> foldersFuture = state.userId.isEmpty
        ? Future<Result<List<FolderEntity>>?>.value(null)
        : _repository.fetchFolders(state.userId).then<Result<List<FolderEntity>>?>((r) => r);
    final (Result<List<FolderItem>?> result, Result<List<FolderEntity>>? foldersResult) = await session.wait(
      (itemsFuture, foldersFuture).wait,
    );
    if (result.failure case final Failure failure) {
      emit(state.copyWith(itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.failure}));
      _finish(emit, event.operationId, failure: failure);
      return;
    }
    final List<FolderItem>? items = result.data;
    if (items == null) {
      emit(_forgetFolder(id));
      _finish(emit, event.operationId);
      return;
    }
    final FolderEntity? serverFolder = foldersResult?.data?.where((f) => f.id == id).firstOrNull;
    final List<FavouriteWallEntity> walls = <FavouriteWallEntity>[for (final FolderItem item in items) item.wall];
    final List<String> covers = walls.map((w) => w.thumbnailUrl).toSet().take(folderMaxCovers).toList();
    final FolderEntity baseFolder = serverFolder ?? state.folder(id) ?? folder;
    final FolderEntity refreshed = baseFolder.copyWith(itemCount: walls.length, covers: covers);
    final Set<String> present = <String>{for (final FavouriteWallEntity w in walls) folderItemKey(w)};
    emit(
      state.copyWith(
        folders: _replace(refreshed),
        items: <String, List<FavouriteWallEntity>>{...state.items, id: walls},
        itemSections: <String, Map<String, String>>{
          ...state.itemSections,
          id: <String, String>{
            for (final FolderItem item in items)
              if (item.sectionId case final String sectionId) folderItemKey(item.wall): sectionId,
          },
        },
        itemsStatus: <String, LoadStatus>{...state.itemsStatus, id: LoadStatus.success},
        membership: state.membership.map(
          (key, ids) => MapEntry(key, present.contains(key) ? <String>{...ids, id} : (ids.toSet()..remove(id))),
        ),
      ),
    );
    _finish(emit, event.operationId);
  }
}

class _PreQueueOptimistic {
  const _PreQueueOptimistic({
    required this.priorFolder,
    this.optimisticFolder,
    this.priorItems,
    this.priorSections,
    this.priorItemsStatus,
    this.priorMemberKeys = const <String>{},
  });

  final FolderEntity priorFolder;
  final FolderEntity? optimisticFolder;
  final List<FavouriteWallEntity>? priorItems;
  final Map<String, String>? priorSections;
  final LoadStatus? priorItemsStatus;
  final Set<String> priorMemberKeys;
}

class _FolderWriteOutcome {
  const _FolderWriteOutcome({
    required this.folderId,
    required this.isAdd,
    this.failure,
    this.reconciledFolder,
    this.vanished = false,
    this.alreadyAbsent = false,
  });

  final String folderId;
  final bool isAdd;
  final Failure? failure;
  final FolderEntity? reconciledFolder;
  final bool vanished;
  final bool alreadyAbsent;
}

class _FolderSession {
  _FolderSession(this.userId, this.writeBoundary);

  final String userId;
  final int writeBoundary;
  final Completer<void> cancelled = Completer<void>();
  Future<void> queueTail = Future<void>.value();
  final Map<(String, Type), FoldersEvent> latestFolderEdits = <(String, Type), FoldersEvent>{};

  bool isLatestFolderEdit(String folderId, Type type, FoldersEvent event) {
    final FoldersEvent? latest = latestFolderEdits[(folderId, type)];
    return latest == null || identical(latest, event);
  }

  void ensureActive() {
    if (cancelled.isCompleted) throw const _FolderSessionCancelled();
  }

  Future<T> wait<T>(Future<T> future) {
    return Future.any(<Future<T>>[future, cancelled.future.then<T>((_) => throw const _FolderSessionCancelled())]).then(
      (value) {
        ensureActive();
        return value;
      },
    );
  }
}

class _FolderSessionCancelled implements Exception {
  const _FolderSessionCancelled();
}
