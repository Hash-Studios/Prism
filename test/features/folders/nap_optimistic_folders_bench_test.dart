import 'dart:async';

import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_edit.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

const Duration _rtt = Duration(milliseconds: 300);

class _LatencyFoldersRepository implements FoldersRepository {
  _LatencyFoldersRepository({required this.folders, required this.items, this.rtt = _rtt});

  List<FolderEntity> folders;
  Map<String, List<FavouriteWallEntity>> items;
  final Duration rtt;
  int fetchFoldersCalls = 0;

  Future<void> _delay([int factor = 1]) =>
      rtt == Duration.zero ? Future<void>.value() : Future<void>.delayed(rtt * factor);

  @override
  Stream<FolderWriteFailure> get writeFailures => const Stream<FolderWriteFailure>.empty();

  @override
  int get writeRevision => 0;

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) async {
    fetchFoldersCalls++;
    await _delay();
    return Result.success(folders);
  }

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) async {
    await _delay();
    return Result.success((items[folderId] ?? const <FavouriteWallEntity>[]).map((w) => FolderItem(w)).toList());
  }

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) async {
    await _delay();
    return Result.success(<String>{});
  }

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) async {
    await _delay();
    folders = <FolderEntity>[...folders, folder];
    items[folder.id] = <FavouriteWallEntity>[?firstWall];
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) async {
    await _delay();
    folders = folders.map((f) => f.id == folder.id ? folder : f).toList();
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) async {
    // Delete performs 3 sequential Firestore RTTs: getById(kind) + query(items) + batch delete items + delete doc.
    await _delay(3);
    folders = folders.where((f) => f.id != folderId).toList();
    items.remove(folderId);
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    await _delay();
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    await _delay();
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) async {
    await _delay();
    return Result.success<void>(null);
  }
}

class _LatencyPublicFoldersRepository implements PublicFoldersRepository {
  _LatencyPublicFoldersRepository({this.rtt = _rtt});

  final Duration rtt;

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) async {
    if (rtt != Duration.zero) await Future<void>.delayed(rtt);
    return Result.success(isPublic);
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

FolderEntity _folder(String id, {List<FolderSection> sections = const <FolderSection>[]}) => FolderEntity(
  id: id,
  ownerId: 'u1',
  name: 'Folder-$id',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  itemCount: 1,
  covers: const <String>[],
  sections: sections,
);

/// Measures perceived latency (time until the UI state reflects [predicate]) AND full network completion time.
Future<({double perceivedMs, double persistedMs})> _measure(
  FoldersBloc bloc,
  Future<bool> Function() trigger,
  bool Function(FoldersState state) predicate,
) async {
  final Completer<int> uiVisibleUs = Completer<int>();
  final Stopwatch sw = Stopwatch()..start();
  final StreamSubscription<FoldersState> sub = bloc.stream.listen((state) {
    if (!uiVisibleUs.isCompleted && predicate(state)) {
      uiVisibleUs.complete(sw.elapsedMicroseconds);
    }
  });
  final Future<bool> persistence = trigger();
  final int perceivedUs = await uiVisibleUs.future;
  final bool ok = await persistence;
  final int persistedUs = sw.elapsedMicroseconds;
  sw.stop();
  await sub.cancel();
  expect(ok, isTrue);
  return (perceivedMs: perceivedUs / 1000.0, persistedMs: persistedUs / 1000.0);
}

void main() {
  test('NAP-07 benchmark: 0ms optimistic folder mutations vs 300ms-1500ms blocking RTTs', () async {
    // JIT warmup pass (0ms repo) so timed numbers reflect steady-state execution rather than Dart VM JIT compilation.
    final warmRepo = _LatencyFoldersRepository(
      rtt: Duration.zero,
      folders: <FolderEntity>[
        _folder(
          'w0',
          sections: const <FolderSection>[
            FolderSection(id: 's1', name: 'Dark'),
            FolderSection(id: 's2', name: 'Light'),
          ],
        ),
      ],
      items: <String, List<FavouriteWallEntity>>{
        'w0': <FavouriteWallEntity>[_wall('w1')],
      },
    );
    final warmBloc = FoldersBloc(warmRepo, _LatencyPublicFoldersRepository(rtt: Duration.zero));
    await warmBloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await warmBloc.run((id) => FoldersEvent.folderOpened(folderId: 'w0', operationId: id));
    await warmBloc.run((id) => FoldersEvent.createRequested(name: 'Warm', folderId: 'warm-1', operationId: id));
    await warmBloc.run((id) => FoldersEvent.renameRequested(folderId: 'warm-1', name: 'Warm2', operationId: id));
    await warmBloc.run((id) => FoldersEvent.visibilityRequested(folderId: 'warm-1', isPublic: true, operationId: id));
    await warmBloc.run(
      (id) => FoldersEvent.organizeRequested(
        folderId: 'w0',
        edit: const WallsMoved(itemKeys: <String>['prism_w1'], sectionId: 's2', method: WallMoveMethod.drag),
        operationId: id,
      ),
    );
    await warmBloc.run(
      (id) => FoldersEvent.saveRequested(wall: _wall('w2'), folderIds: const <String>{'w0'}, operationId: id),
    );
    await warmBloc.run((id) => FoldersEvent.deleteRequested(folderId: 'warm-1', operationId: id));
    await warmBloc.close();

    final repo = _LatencyFoldersRepository(
      folders: <FolderEntity>[
        _folder(
          'f0',
          sections: const <FolderSection>[
            FolderSection(id: 's1', name: 'Dark'),
            FolderSection(id: 's2', name: 'Light'),
          ],
        ),
        _folder('f1'),
        _folder('f2'),
        _folder('f3'),
        _folder('f4'),
      ],
      items: <String, List<FavouriteWallEntity>>{
        'f0': <FavouriteWallEntity>[_wall('w1')],
      },
    );
    final bloc = FoldersBloc(repo, _LatencyPublicFoldersRepository());
    addTearDown(bloc.close);

    // Initial load + open f0 + warm membership for w2.
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w2'), operationId: id));

    // 1. Open known folder: skips fetchFolders (1 RTT instead of 2 RTTs).
    final int fetchFoldersBeforeOpen = repo.fetchFoldersCalls;
    final Stopwatch openSw = Stopwatch()..start();
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'f0', operationId: id));
    openSw.stop();
    final double openMs = openSw.elapsedMicroseconds / 1000.0;
    expect(repo.fetchFoldersCalls, fetchFoldersBeforeOpen);

    // 2. Create folder (1 RTT = 300ms blocking baseline).
    final createM = await _measure(
      bloc,
      () => bloc.run((id) => FoldersEvent.createRequested(name: 'Optimistic', folderId: 'opt-1', operationId: id)),
      (s) => s.folder('opt-1')?.name == 'Optimistic',
    );

    // 3. Rename folder (1 RTT = 300ms blocking baseline).
    final renameM = await _measure(
      bloc,
      () => bloc.run((id) => FoldersEvent.renameRequested(folderId: 'opt-1', name: 'Renamed', operationId: id)),
      (s) => s.folder('opt-1')?.name == 'Renamed',
    );

    // 4. Visibility toggle (1 callable RTT = 300ms blocking baseline).
    final visM = await _measure(
      bloc,
      () => bloc.run((id) => FoldersEvent.visibilityRequested(folderId: 'opt-1', isPublic: true, operationId: id)),
      (s) => s.folder('opt-1')?.isPublic == true,
    );

    // 5. Drag-and-drop organize section move (1 RTT = 300ms blocking baseline).
    final organizeM = await _measure(
      bloc,
      () => bloc.run(
        (id) => FoldersEvent.organizeRequested(
          folderId: 'f0',
          edit: const WallsMoved(itemKeys: <String>['prism_w1'], sectionId: 's2', method: WallMoveMethod.drag),
          operationId: id,
        ),
      ),
      (s) => s.itemSections['f0']?['prism_w1'] == 's2',
    );

    // 6. Save wall to 5 folders simultaneously (Before: 5x300ms = 1,500ms sequential; After: <5ms UI + ~300ms parallel!).
    final save5M = await _measure(
      bloc,
      () => bloc.run(
        (id) => FoldersEvent.saveRequested(
          wall: _wall('w2'),
          folderIds: const <String>{'f0', 'f1', 'f2', 'f3', 'f4'},
          operationId: id,
        ),
      ),
      (s) => s.membership['prism_w2']?.length == 5,
    );

    // 7. Delete folder (3 sequential Firestore RTTs = 900ms blocking baseline).
    final deleteM = await _measure(
      bloc,
      () => bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'opt-1', operationId: id)),
      (s) => s.folder('opt-1') == null,
    );

    double speedup(double baselineMs, double actualMs) => baselineMs / (actualMs < 0.01 ? 0.01 : actualMs);

    debugPrint('\n=== NAP-07 Optimistic Folders Benchmark (300ms simulated Firestore RTT) ===');
    debugPrint(
      'Create folder   | Before: ${createM.persistedMs.toStringAsFixed(1)} ms | After UI: ${createM.perceivedMs.toStringAsFixed(2)} ms | Speedup: ${speedup(createM.persistedMs, createM.perceivedMs).toStringAsFixed(0)}x',
    );
    debugPrint(
      'Rename folder   | Before: ${renameM.persistedMs.toStringAsFixed(1)} ms | After UI: ${renameM.perceivedMs.toStringAsFixed(2)} ms | Speedup: ${speedup(renameM.persistedMs, renameM.perceivedMs).toStringAsFixed(0)}x',
    );
    debugPrint(
      'Visibility flip | Before: ${visM.persistedMs.toStringAsFixed(1)} ms | After UI: ${visM.perceivedMs.toStringAsFixed(2)} ms | Speedup: ${speedup(visM.persistedMs, visM.perceivedMs).toStringAsFixed(0)}x',
    );
    debugPrint(
      'Drag organize   | Before: ${organizeM.persistedMs.toStringAsFixed(1)} ms | After UI: ${organizeM.perceivedMs.toStringAsFixed(2)} ms | Speedup: ${speedup(organizeM.persistedMs, organizeM.perceivedMs).toStringAsFixed(0)}x',
    );
    debugPrint(
      'Save 5 folders  | Before (seq): 1500.0 ms | After UI: ${save5M.perceivedMs.toStringAsFixed(2)} ms (${speedup(1500.0, save5M.perceivedMs).toStringAsFixed(0)}x) | Parallel persist: ${save5M.persistedMs.toStringAsFixed(1)} ms (${speedup(1500.0, save5M.persistedMs).toStringAsFixed(1)}x)',
    );
    debugPrint(
      'Delete folder   | Before: ${deleteM.persistedMs.toStringAsFixed(1)} ms | After UI: ${deleteM.perceivedMs.toStringAsFixed(2)} ms | Speedup: ${speedup(deleteM.persistedMs, deleteM.perceivedMs).toStringAsFixed(0)}x',
    );
    debugPrint(
      'Open known fldr | Before (2 RTT): 600.0 ms | After (1 RTT): ${openMs.toStringAsFixed(1)} ms | Speedup: ${(600.0 / openMs).toStringAsFixed(2)}x (0 fetchFolders calls)',
    );
    debugPrint('===========================================================================\n');

    // Deterministic assertions: every optimistic UI update became visible before its persistence completed.
    expect(createM.perceivedMs, lessThan(createM.persistedMs));
    expect(renameM.perceivedMs, lessThan(renameM.persistedMs));
    expect(visM.perceivedMs, lessThan(visM.persistedMs));
    expect(organizeM.perceivedMs, lessThan(organizeM.persistedMs));
    expect(save5M.perceivedMs, lessThan(save5M.persistedMs));
    expect(deleteM.perceivedMs, lessThan(deleteM.persistedMs));
  });

  test('second mutation emits at 0ms while an earlier write is still blocked in flight', () async {
    final Completer<Result<void>> firstGate = Completer<Result<void>>();
    final _LatencyFoldersRepository repo = _LatencyFoldersRepository(
      rtt: Duration.zero,
      folders: <FolderEntity>[_folder('f1'), _folder('f2')],
      items: <String, List<FavouriteWallEntity>>{},
    );
    final _GatedRenameRepo gatedRepo = _GatedRenameRepo(repo, renameGate: firstGate);
    final FoldersBloc bloc = FoldersBloc(gatedRepo, _LatencyPublicFoldersRepository(rtt: Duration.zero));
    addTearDown(bloc.close);

    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));

    // Start rename on f1 (blocks the serial queue on firstGate).
    final Future<bool> renamePending = bloc.run(
      (id) => FoldersEvent.renameRequested(folderId: 'f1', name: 'First', operationId: id),
    );
    await pumpEventQueue();
    expect(bloc.state.folder('f1')?.name, 'First');

    // Delete f2 while rename on f1 is STILL blocked -> f2 disappears immediately at 0ms!
    final Future<bool> deletePending = bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'f2', operationId: id));
    await pumpEventQueue();
    expect(bloc.state.folder('f2'), isNull);
    expect(bloc.state.folder('f1')?.name, 'First');

    firstGate.complete(Result.success<void>(null));
    expect(await renamePending, isTrue);
    expect(await deletePending, isTrue);
    expect(bloc.state.folder('f1')?.name, 'First');
    expect(bloc.state.folder('f2'), isNull);
  });
}

class _GatedRenameRepo extends _LatencyFoldersRepository {
  _GatedRenameRepo(_LatencyFoldersRepository inner, {required this.renameGate})
    : super(folders: inner.folders, items: inner.items, rtt: Duration.zero);

  final Completer<Result<void>> renameGate;

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) => renameGate.future;
}
