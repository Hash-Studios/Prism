import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_edit.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_invite.dart';
import 'package:Prism/features/folders/domain/entities/folder_member.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/smart_rule.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/shared_folders_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _GatedFoldersRepository implements FoldersRepository {
  List<FolderEntity> folders = <FolderEntity>[];
  Map<String, List<FavouriteWallEntity>> items = <String, List<FavouriteWallEntity>>{};
  Map<String, String> sectionOf = <String, String>{};
  int fetchFoldersCalls = 0;
  int fetchItemsCalls = 0;

  Completer<Result<void>>? createGate;
  Completer<void>? reloadGate;
  final Map<String, Completer<Result<void>>> renameGates = {};
  Completer<Result<void>>? renameGate;
  Completer<Result<void>>? deleteGate;
  Completer<Result<void>>? removeGate;
  final Map<String, Completer<Result<void>>> addGates = <String, Completer<Result<void>>>{};
  final Map<String, Completer<Result<void>>> removeGates = <String, Completer<Result<void>>>{};
  final List<Completer<Result<void>>> organizeGates = <Completer<Result<void>>>[];
  int _organizeIndex = 0;

  final List<String> startedAdds = <String>[];
  final List<String> startedRemoves = <String>[];

  @override
  Stream<FolderWriteFailure> get writeFailures => const Stream<FolderWriteFailure>.empty();

  @override
  int get writeRevision => 0;

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) async {
    fetchFoldersCalls++;
    await reloadGate?.future;
    return Result.success(folders.where((f) => f.roleOf(userId) != null).toList());
  }

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) async {
    fetchItemsCalls++;
    if (folders.every((f) => f.id != folderId)) return Result.success(null);
    final List<FavouriteWallEntity> list = items[folderId] ?? const <FavouriteWallEntity>[];
    final List<FavouriteWallEntity> sliced = limit == null ? list : list.take(limit).toList();
    return Result.success(sliced.map((w) => FolderItem(w, sectionId: sectionOf[folderItemKey(w)])).toList());
  }

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) async => Result.success(
    folderIds
        .where((id) => (items[id] ?? const <FavouriteWallEntity>[]).any((w) => folderItemKey(w) == itemKey))
        .toSet(),
  );

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) async {
    if (createGate case final Completer<Result<void>> gate) return gate.future;
    folders = <FolderEntity>[...folders, folder];
    items[folder.id] = <FavouriteWallEntity>[?firstWall];
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) async {
    if (renameGate case final Completer<Result<void>> gate) return gate.future;
    final Result<void>? result = await renameGates[folder.name]?.future;
    if (result != null && result.isFailure) return result;
    folders = folders.map((f) => f.id == folder.id ? folder : f).toList();
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) async {
    if (deleteGate case final Completer<Result<void>> gate) return gate.future;
    folders = folders.where((f) => f.id != folderId).toList();
    items.remove(folderId);
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    startedAdds.add(folder.id);
    if (addGates[folder.id] case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    startedRemoves.add(folder.id);
    if (removeGates[folder.id] case final Completer<Result<void>> gate) return gate.future;
    if (removeGate case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) async {
    if (_organizeIndex < organizeGates.length) {
      return organizeGates[_organizeIndex++].future;
    }
    return Result.success<void>(null);
  }
}

class _GatedPublicFoldersRepository implements PublicFoldersRepository {
  Completer<Result<bool>>? setPublicGate;
  Future<Result<bool>> Function(bool)? onSetPublic;

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) async {
    if (setPublicGate case final Completer<Result<bool>> gate) return gate.future;
    return await onSetPublic?.call(isPublic) ?? Result.success(isPublic);
  }

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async => Result.success<PublicFolderEntity?>(null);

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async =>
      Result.success(const <PublicFolderWall>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) async =>
      Result.success(const <PublicFolderEntity>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) async =>
      Result.success(const <PublicFolderEntity>[]);

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) async => Result.success(false);

  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(<String>{});

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => Result.success(FolderDiscoverLists.empty);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {}

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async => Result.success<void>(null);
}

class _GatedSharedFoldersRepository implements SharedFoldersRepository {
  Completer<Result<void>>? removeMemberGate;
  Completer<Result<void>>? leaveGate;
  final List<String> calls = <String>[];

  @override
  Future<Result<void>> removeMember(String folderId, String uid) async {
    calls.add('removeMember:$folderId:$uid');
    if (removeMemberGate case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> leave(String folderId) async {
    calls.add('leave:$folderId');
    if (leaveGate case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }

  @override
  Future<Result<FolderInvite>> createInvite(String folderId) async => Result.error(const SharedFolderFailure('unused'));

  @override
  Future<Result<FolderInvitePreview>> previewInvite(String code) async =>
      Result.error(const SharedFolderFailure('unused'));

  @override
  Future<Result<String>> join(String code) async => Result.error(const SharedFolderFailure('unused'));

  @override
  Future<Result<String?>> addedBy(String folderId, String itemKey) async => Result.success<String?>(null);
}

PrismFavouriteWall _wall(String id) => PrismFavouriteWall(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.prism,
      fullUrl: 'https://x/$id.jpg',
      thumbnailUrl: 'https://x/$id-t.jpg',
    ),
  ),
);

FolderEntity _folder(
  String id, {
  String ownerId = 'u1',
  String? name,
  int count = 0,
  List<String> covers = const <String>[],
  bool isPublic = false,
  List<FolderMember> editors = const <FolderMember>[],
  List<FolderSection> sections = const <FolderSection>[],
  DateTime? updatedAt,
}) => FolderEntity(
  id: id,
  ownerId: ownerId,
  name: name ?? 'F-$id',
  createdAt: DateTime.utc(2026),
  updatedAt: updatedAt ?? DateTime.utc(2026),
  itemCount: count,
  covers: covers,
  isPublic: isPublic,
  editors: editors,
  sections: sections,
);

void main() {
  test('createRequested emits optimistically at 0ms and rolls back on failure', () async {
    final repo = _GatedFoldersRepository();
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));

    final gate = Completer<Result<void>>();
    repo.createGate = gate;
    final Future<bool> op = bloc.run(
      (id) => FoldersEvent.createRequested(name: 'Night', folderId: 'new-1', wall: _wall('w1'), operationId: id),
    );
    await pumpEventQueue();

    // Optimistic state is already visible while Firestore write is still pending!
    expect(bloc.state.folder('new-1')?.name, 'Night');
    expect(bloc.state.folder('new-1')?.itemCount, 1);
    expect(bloc.state.items['new-1']?.map((w) => w.id), <String>['w1']);

    gate.complete(Result.error<void>(const ServerFailure('write rejected')));
    expect(await op, isFalse);

    // Rolled back cleanly.
    expect(bloc.state.folder('new-1'), isNull);
    expect(bloc.state.items.containsKey('new-1'), isFalse);
    expect(bloc.state.itemsStatus.containsKey('new-1'), isFalse);
    expect(bloc.state.failure?.message, 'write rejected');
  });

  test('a folder deleted while a create fails stays deleted', () async {
    final repo = _GatedFoldersRepository()..folders = <FolderEntity>[_folder('a')];
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));

    final gate = Completer<Result<void>>();
    repo.createGate = gate;
    final Future<bool> created = bloc.run((id) => FoldersEvent.createRequested(name: 'Night', operationId: id));
    await pumpEventQueue();
    final Future<bool> deleted = bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'a', operationId: id));
    gate.complete(Result.error<void>(const ServerFailure('write rejected')));

    expect(await created, isFalse);
    expect(await deleted, isTrue);
    expect(bloc.state.folder('a'), isNull);
  });

  for (final bool lastSucceeds in <bool>[true, false]) {
    test('replayed renames end at the last saved name (last write succeeds: $lastSucceeds)', () async {
      final repo = _GatedFoldersRepository()..folders = [_folder('a', name: 'A')];
      final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
      addTearDown(bloc.close);
      Future<bool> load() => bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      Future<bool> rename(String name) =>
          bloc.run((id) => FoldersEvent.renameRequested(folderId: 'a', name: name, operationId: id));
      await load();
      final reloadGate = repo.reloadGate = Completer<void>();
      final bGate = repo.renameGates['B'] = Completer<Result<void>>();
      final dGate = repo.renameGates['D'] = Completer<Result<void>>();
      final loading = load();
      await pumpEventQueue();
      final b = rename('B');
      final c = rename('C');
      await pumpEventQueue();
      expect(bloc.state.folder('a')?.name, 'C');

      reloadGate.complete();
      expect(await loading, isTrue);
      await pumpEventQueue();
      expect(bloc.state.folder('a')?.name, 'B');
      final d = rename('D');
      await pumpEventQueue();
      expect(bloc.state.folder('a')?.name, 'D');
      bGate.complete(Result.success(null));
      expect(await b, isTrue);
      expect(await c, isTrue);
      dGate.complete(lastSucceeds ? Result.success(null) : Result.error(const ServerFailure('rejected')));
      expect(await d, lastSucceeds);

      expect(repo.folders.single.name, lastSucceeds ? 'D' : 'C');
      expect(bloc.state.folder('a')?.name, repo.folders.single.name);
    });
  }

  test('replayed visibility writes leave the last saved visibility on screen', () async {
    final repo = _GatedFoldersRepository()..folders = [_folder('a', isPublic: true)];
    final firstWrite = Completer<Result<bool>>();
    bool saved = true;
    int writes = 0;
    final publicRepo = _GatedPublicFoldersRepository()
      ..onSetPublic = (value) async {
        if (writes++ == 0) await firstWrite.future;
        saved = value;
        return Result.success(value);
      };
    final bloc = FoldersBloc(repo, publicRepo);
    addTearDown(bloc.close);
    Future<bool> load() => bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    Future<bool> toggle(bool value) =>
        bloc.run((id) => FoldersEvent.visibilityRequested(folderId: 'a', isPublic: value, operationId: id));
    await load();
    final reloadGate = repo.reloadGate = Completer<void>();
    final loading = load();
    await pumpEventQueue();
    final first = toggle(false);
    final second = toggle(true);
    await pumpEventQueue();

    reloadGate.complete();
    expect(await loading, isTrue);
    await pumpEventQueue();
    final last = toggle(false);
    await pumpEventQueue();
    firstWrite.complete(Result.success(false));
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(await last, isTrue);

    expect(saved, isFalse);
    expect(bloc.state.folder('a')?.isPublic, saved);
  });

  test('renameRequested emits optimistically at 0ms and rolls back prior name on failure', () async {
    final repo = _GatedFoldersRepository()..folders = <FolderEntity>[_folder('a', name: 'Original')];
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));

    final gate = Completer<Result<void>>();
    repo.renameGate = gate;
    final Future<bool> op = bloc.run(
      (id) => FoldersEvent.renameRequested(folderId: 'a', name: 'Renamed', operationId: id),
    );
    await pumpEventQueue();

    expect(bloc.state.folder('a')?.name, 'Renamed');

    gate.complete(Result.error<void>(const ServerFailure('rename failed')));
    expect(await op, isFalse);

    expect(bloc.state.folder('a')?.name, 'Original');
    expect(bloc.state.failure?.message, 'rename failed');
  });

  test(
    'deleteRequested removes folder & caches optimistically at 0ms and restores exact snapshot on failure',
    () async {
      final repo = _GatedFoldersRepository()
        ..folders = <FolderEntity>[
          _folder(
            'a',
            count: 1,
            sections: const <FolderSection>[FolderSection(id: 's1', name: 'Dark')],
          ),
          _folder('b', count: 1),
        ]
        ..items = <String, List<FavouriteWallEntity>>{
          'a': <FavouriteWallEntity>[_wall('w1')],
          'b': <FavouriteWallEntity>[_wall('w1')],
        }
        ..sectionOf = <String, String>{'prism_w1': 's1'};
      final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
      addTearDown(bloc.close);
      await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
      await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));

      final gate = Completer<Result<void>>();
      repo.deleteGate = gate;
      final Future<bool> op = bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'a', operationId: id));
      await pumpEventQueue();

      // Immediately removed while Firestore delete is still in-flight!
      expect(bloc.state.folder('a'), isNull);
      expect(bloc.state.items.containsKey('a'), isFalse);
      expect(bloc.state.itemSections.containsKey('a'), isFalse);
      expect(bloc.state.membership['prism_w1'], <String>{'b'});

      gate.complete(Result.error<void>(const ServerFailure('delete failed')));
      expect(await op, isFalse);

      // Exact snapshot restored!
      expect(bloc.state.folder('a')?.name, 'F-a');
      expect(bloc.state.items['a']?.map((w) => w.id), <String>['w1']);
      expect(bloc.state.itemSections['a'], <String, String>{'prism_w1': 's1'});
      expect(bloc.state.membership['prism_w1'], <String>{'a', 'b'});
    },
  );

  test('itemRemoved updates folder items/count/covers optimistically at 0ms and rolls back on failure', () async {
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[
        _folder('a', count: 2, covers: const <String>['https://x/w1-t.jpg', 'https://x/w2-t.jpg']),
      ]
      ..items = <String, List<FavouriteWallEntity>>{
        'a': <FavouriteWallEntity>[_wall('w1'), _wall('w2')],
      };
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));

    final gate = Completer<Result<void>>();
    repo.removeGate = gate;
    final Future<bool> op = bloc.run(
      (id) => FoldersEvent.itemRemoved(folderId: 'a', wall: _wall('w1'), operationId: id),
    );
    await pumpEventQueue();

    expect(bloc.state.items['a']?.map((w) => w.id), <String>['w2']);
    expect(bloc.state.folder('a')?.itemCount, 1);
    expect(bloc.state.folder('a')?.covers, <String>['https://x/w2-t.jpg']);
    expect(bloc.state.membership['prism_w1'], isEmpty);

    gate.complete(Result.error<void>(const ServerFailure('remove failed')));
    expect(await op, isFalse);

    expect(bloc.state.items['a']?.map((w) => w.id), <String>['w1', 'w2']);
    expect(bloc.state.folder('a')?.itemCount, 2);
    expect(bloc.state.folder('a')?.covers, <String>['https://x/w1-t.jpg', 'https://x/w2-t.jpg']);
    expect(bloc.state.membership['prism_w1'], <String>{'a'});
  });

  test('saveRequested applies all diffs at 0ms, writes in parallel, and rolls back only failed folders', () async {
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[
        _folder('a', count: 1, covers: const <String>['https://x/w1-t.jpg']),
        _folder('b'),
        _folder('c'),
      ]
      ..items = <String, List<FavouriteWallEntity>>{
        'a': <FavouriteWallEntity>[_wall('w1')],
        'b': <FavouriteWallEntity>[],
        'c': <FavouriteWallEntity>[],
      };
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'b', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'c', operationId: id));
    await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));

    final gateRemoveA = Completer<Result<void>>();
    final gateAddB = Completer<Result<void>>();
    final gateAddC = Completer<Result<void>>();
    repo.removeGates['a'] = gateRemoveA;
    repo.addGates['b'] = gateAddB;
    repo.addGates['c'] = gateAddC;

    // Remove from 'a', add to 'b' and 'c' simultaneously.
    final Future<bool> op = bloc.run(
      (id) => FoldersEvent.saveRequested(wall: _wall('w1'), folderIds: <String>{'b', 'c'}, operationId: id),
    );
    await pumpEventQueue();

    // 1. All 3 diffs applied immediately at 0ms!
    expect(bloc.state.folder('a')?.itemCount, 0);
    expect(bloc.state.folder('b')?.itemCount, 1);
    expect(bloc.state.folder('c')?.itemCount, 1);
    expect(bloc.state.membership['prism_w1'], <String>{'b', 'c'});

    // 2. All 3 writes launched IN PARALLEL before any completed!
    expect(repo.startedRemoves, <String>['a']);
    expect(repo.startedAdds, unorderedEquals(<String>['b', 'c']));

    // 3. Partial failure: 'a' and 'b' succeed, 'c' fails.
    gateRemoveA.complete(Result.success<void>(null));
    gateAddB.complete(Result.success<void>(null));
    gateAddC.complete(Result.error<void>(const ServerFailure('c failed')));
    expect(await op, isFalse);

    // Only 'c' rolls back; 'a' and 'b' keep their persisted server state!
    expect(bloc.state.folder('a')?.itemCount, 0);
    expect(bloc.state.folder('b')?.itemCount, 1);
    expect(bloc.state.folder('c')?.itemCount, 0);
    expect(bloc.state.items['c'], isEmpty);
    expect(bloc.state.membership['prism_w1'], <String>{'b'});
    expect(bloc.state.failure?.message, 'c failed');
  });

  test('organizeRequested applies drag-and-drop moves at 0ms and rolls back on failure', () async {
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[
        _folder(
          'a',
          count: 2,
          sections: const <FolderSection>[
            FolderSection(id: 's1', name: 'Dark'),
            FolderSection(id: 's2', name: 'Light'),
          ],
        ),
      ]
      ..items = <String, List<FavouriteWallEntity>>{
        'a': <FavouriteWallEntity>[_wall('w1'), _wall('w2')],
      }
      ..sectionOf = <String, String>{'prism_w1': 's1'};
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));

    final gate = Completer<Result<void>>();
    repo.organizeGates.add(gate);
    final Future<bool> op = bloc.run(
      (id) => FoldersEvent.organizeRequested(
        folderId: 'a',
        edit: const WallsMoved(itemKeys: <String>['prism_w1'], sectionId: 's2', method: WallMoveMethod.drag),
        operationId: id,
      ),
    );
    await pumpEventQueue();

    // Drag-and-drop move is already in s2 at 0ms (never snaps back!).
    expect(bloc.state.itemSections['a'], <String, String>{'prism_w1': 's2'});

    gate.complete(Result.error<void>(const ServerFailure('organize failed')));
    expect(await op, isFalse);

    // Rolled back cleanly to s1.
    expect(bloc.state.itemSections['a'], <String, String>{'prism_w1': 's1'});
  });

  test('visibilityRequested flips isPublic at 0ms and rolls back with refusal on error', () async {
    final repo = _GatedFoldersRepository()..folders = <FolderEntity>[_folder('a')];
    final publicRepo = _GatedPublicFoldersRepository();
    final bloc = FoldersBloc(repo, publicRepo);
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));

    for (final PublicFolderRefusal refusal in PublicFolderRefusal.values) {
      final gate = Completer<Result<bool>>();
      publicRepo.setPublicGate = gate;
      final Future<bool> op = bloc.run(
        (id) => FoldersEvent.visibilityRequested(folderId: 'a', isPublic: true, operationId: id),
      );
      await pumpEventQueue();

      expect(bloc.state.folder('a')?.isPublic, isTrue);

      gate.complete(Result.error<bool>(PublicFolderFailure(refusal.name, refusal: refusal)));
      expect(await op, isFalse);
      expect(bloc.state.folder('a')?.isPublic, isFalse);
      expect((bloc.state.failure! as PublicFolderFailure).refusal, refusal);
    }
  });

  test('editorRemoved updates editors at 0ms, preserves all caches, and rolls back on failure', () async {
    final editor = FolderMember(uid: 'friend', role: FolderRole.editor, addedBy: 'u1', addedAt: DateTime.utc(2026));
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[
        _folder('a', count: 1, editors: <FolderMember>[editor]),
        _folder('other', count: 1),
      ]
      ..items = <String, List<FavouriteWallEntity>>{
        'a': <FavouriteWallEntity>[_wall('w1')],
        'other': <FavouriteWallEntity>[_wall('w2')],
      };
    final shared = _GatedSharedFoldersRepository();
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository(), sharedRepository: shared);
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'other', operationId: id));
    await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));

    final gate = Completer<Result<void>>();
    shared.removeMemberGate = gate;
    final Future<bool> op = bloc.run((id) => FoldersEvent.editorRemoved(folderId: 'a', uid: 'friend', operationId: id));
    await pumpEventQueue();

    // 0ms optimistic removal, and ALL caches remain intact!
    expect(bloc.state.folder('a')?.editors, isEmpty);
    expect(bloc.state.items['a']?.map((w) => w.id), <String>['w1']);
    expect(bloc.state.items['other']?.map((w) => w.id), <String>['w2']);
    expect(bloc.state.membership['prism_w1'], <String>{'a'});

    gate.complete(Result.error<void>(const ServerFailure('remove member failed')));
    expect(await op, isFalse);

    expect(bloc.state.folder('a')?.editors.map((m) => m.uid), <String>['friend']);
    expect(bloc.state.items['other']?.map((w) => w.id), <String>['w2']);
  });

  test('folderLeft removes only the left folder at 0ms, preserves other caches, and rolls back on failure', () async {
    final meEditor = FolderMember(uid: 'u1', role: FolderRole.editor, addedBy: 'owner', addedAt: DateTime.utc(2026));
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[
        _folder('shared', ownerId: 'owner', count: 1, editors: <FolderMember>[meEditor]),
        _folder('mine', count: 1),
      ]
      ..items = <String, List<FavouriteWallEntity>>{
        'shared': <FavouriteWallEntity>[_wall('w1')],
        'mine': <FavouriteWallEntity>[_wall('w1')],
      };
    final shared = _GatedSharedFoldersRepository();
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository(), sharedRepository: shared);
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'shared', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'mine', operationId: id));
    await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));

    final gate = Completer<Result<void>>();
    shared.leaveGate = gate;
    final Future<bool> op = bloc.run((id) => FoldersEvent.folderLeft(folderId: 'shared', operationId: id));
    await pumpEventQueue();

    // Shared folder removed immediately, while 'mine' cache stays 100% warm!
    expect(bloc.state.folder('shared'), isNull);
    expect(bloc.state.items.containsKey('shared'), isFalse);
    expect(bloc.state.items['mine']?.map((w) => w.id), <String>['w1']);
    expect(bloc.state.membership['prism_w1'], <String>{'mine'});

    gate.complete(Result.error<void>(const ServerFailure('leave failed')));
    expect(await op, isFalse);

    // Rolled back cleanly!
    expect(bloc.state.folder('shared'), isNotNull);
    expect(bloc.state.items['shared']?.map((w) => w.id), <String>['w1']);
    expect(bloc.state.membership['prism_w1'], <String>{'shared', 'mine'});
  });

  test('smartFolderUpserted patches single folder and refreshes only its items without wiping other caches', () async {
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[_folder('other', count: 1)]
      ..items = <String, List<FavouriteWallEntity>>{
        'other': <FavouriteWallEntity>[_wall('w-other')],
      };
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'other', operationId: id));
    final int fetchFoldersBefore = repo.fetchFoldersCalls;

    final smartFolder = FolderEntity(
      id: 'smart-1',
      ownerId: 'u1',
      name: 'Blue walls',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026, 2),
      itemCount: 2,
      covers: const <String>['https://x/s1-t.jpg'],
      smartRules: const <SmartRule>[SmartRule(SmartRuleKind.colour, 'blue')],
    );
    repo.folders = <FolderEntity>[...repo.folders, smartFolder];
    repo.items['smart-1'] = <FavouriteWallEntity>[_wall('s1'), _wall('s2')];

    expect(await bloc.run((id) => FoldersEvent.smartFolderUpserted(folder: smartFolder, operationId: id)), isTrue);

    // Reconciles server-normalised folder metadata while preserving other folder caches!
    expect(repo.fetchFoldersCalls, fetchFoldersBefore + 1);
    expect(bloc.state.folder('smart-1')?.itemCount, 2);
    expect(bloc.state.items['smart-1']?.map((w) => w.id), <String>['s1', 's2']);
    expect(bloc.state.items['other']?.map((w) => w.id), <String>['w-other']);
  });

  test('folderOpened skips fetchFolders when state.folders is already loaded and contains the folder', () async {
    final repo = _GatedFoldersRepository()
      ..folders = <FolderEntity>[_folder('a', count: 1)]
      ..items = <String, List<FavouriteWallEntity>>{
        'a': <FavouriteWallEntity>[_wall('w1')],
      };
    final bloc = FoldersBloc(repo, _GatedPublicFoldersRepository());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    expect(repo.fetchFoldersCalls, 1);

    expect(await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id)), isTrue);
    expect(repo.fetchFoldersCalls, 1);
    expect(repo.fetchItemsCalls, 1);

    // Opening an unknown folder still fetches folders once.
    expect(await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'unknown', operationId: id)), isTrue);
    expect(repo.fetchFoldersCalls, 2);
  });
}
