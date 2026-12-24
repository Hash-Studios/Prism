part of 'folders_bloc.j.dart';

@freezed
abstract class FoldersEvent with _$FoldersEvent {
  const factory FoldersEvent.started({required String userId, @Default(0) int operationId}) = _Started;
  const factory FoldersEvent.cleared() = _Cleared;
  const factory FoldersEvent.writeFailed({required String userId, required Failure failure}) = _WriteFailed;
  const factory FoldersEvent.folderOpened({
    required String folderId,
    @Default(false) bool refreshFolders,
    @Default(0) int operationId,
  }) = _FolderOpened;
  const factory FoldersEvent.membershipRequested({required FavouriteWallEntity wall, @Default(0) int operationId}) =
      _MembershipRequested;
  const factory FoldersEvent.createRequested({
    required String name,

    /// The id for the new folder. A caller that sets it knows which folder it made.
    String? folderId,
    FavouriteWallEntity? wall,
    @Default(0) int operationId,
  }) = _CreateRequested;
  const factory FoldersEvent.renameRequested({
    required String folderId,
    required String name,
    @Default(0) int operationId,
  }) = _RenameRequested;
  const factory FoldersEvent.visibilityRequested({
    required String folderId,
    required bool isPublic,
    @Default(0) int operationId,
  }) = _VisibilityRequested;
  const factory FoldersEvent.deleteRequested({required String folderId, @Default(0) int operationId}) =
      _DeleteRequested;

  /// Puts [wall] in exactly [folderIds] and takes it out of the rest.
  const factory FoldersEvent.saveRequested({
    required FavouriteWallEntity wall,
    required Set<String> folderIds,
    @Default(0) int operationId,
  }) = _SaveRequested;
  const factory FoldersEvent.itemRemoved({
    required String folderId,
    required FavouriteWallEntity wall,
    @Default(0) int operationId,
  }) = _ItemRemoved;

  /// Adds, renames, deletes or reorders sections, or moves walls between them.
  const factory FoldersEvent.organizeRequested({
    required String folderId,
    required FolderEdit edit,
    @Default(0) int operationId,
  }) = _OrganizeRequested;

  /// Optimistically removes an editor from a folder without wiping any cached items or memberships.
  const factory FoldersEvent.editorRemoved({
    required String folderId,
    required String uid,
    @Default(0) int operationId,
  }) = _EditorRemoved;

  /// Optimistically leaves a shared folder without wiping other folders' caches.
  const factory FoldersEvent.folderLeft({required String folderId, @Default(0) int operationId}) = _FolderLeft;

  /// Patches a single created or updated smart folder and refreshes only its items.
  const factory FoldersEvent.smartFolderUpserted({required FolderEntity folder, @Default(0) int operationId}) =
      _SmartFolderUpserted;
}
