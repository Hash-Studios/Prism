import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/folders/biz/public_folder_cubit.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/moods/domain/repositories/mood_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePublicFolders extends Fake implements PublicFoldersRepository {
  final List<(String, FolderSignal)> signals = <(String, FolderSignal)>[];
  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(<String>{});

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => Result.success(FolderDiscoverLists.empty);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async => signals.add((folderId, signal));

  Result<PublicFolderEntity?> folder = Result.success(_folder(0));
  Result<List<String>> wallIds = Result.success(<String>[]);
  List<PublicFolderWall>? wallRecords;
  Result<bool> following = Result.success(false);
  Future<Result<PublicFolderEntity?>>? nextFolderRead;
  Future<Result<void>> Function()? onSetFollowing;
  final List<({String id, bool following})> followCalls = <({String id, bool following})>[];

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async {
    final Future<Result<PublicFolderEntity?>>? pending = nextFolderRead;
    nextFolderRead = null;
    return pending ?? folder;
  }

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async {
    final List<PublicFolderWall>? records = wallRecords;
    if (records != null) return Result.success(records);
    final Result<List<String>> ids = wallIds;
    if (ids.isFailure) return Result.error(ids.failure!);
    return Result.success(ids.data!.map<PublicFolderWall>((id) => (id: id, sectionId: null)).toList());
  }

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) async => following;

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async {
    followCalls.add((id: folderId, following: following));
    return await onSetFollowing?.call() ?? Result.success<void>(null);
  }
}

class _FakeMoodRepository extends Fake implements MoodRepository {
  final List<String> requestedIds = <String>[];
  final StreamController<void> visibility = StreamController<void>.broadcast(sync: true);
  Future<List<PrismWallpaper>>? nextWallRead;
  Completer<void>? wallReadStarted;
  bool? requestedKeepOrder;

  @override
  Stream<void> watchVisibilityChanges() => visibility.stream;

  @override
  Future<List<PrismWallpaper>> fetchMoodWalls(List<String> ids, {bool keepOrder = false}) async {
    requestedIds.addAll(ids);
    requestedKeepOrder = keepOrder;
    final Future<List<PrismWallpaper>>? pending = nextWallRead;
    nextWallRead = null;
    if (pending != null) wallReadStarted?.complete();
    return pending ?? ids.map(_wall).toList();
  }
}

PublicFolderEntity _folder(int followerCount) => PublicFolderEntity(
  id: 'f1',
  ownerId: 'o1',
  name: 'Name',
  itemCount: 2,
  covers: const <String>[],
  followerCount: followerCount,
);

PrismWallpaper _wall(String id) => PrismWallpaper(
  core: WallpaperCore(
    id: id,
    source: WallpaperSource.prism,
    fullUrl: 'https://x/$id.jpg',
    thumbnailUrl: 'https://x/$id-t.jpg',
  ),
);

void main() {
  late _FakePublicFolders repo;
  late _FakeMoodRepository walls;

  PublicFolderCubit cubitFor({int followerCount = 3, bool following = false}) {
    repo
      ..folder = Result.success(_folder(followerCount))
      ..following = Result.success(following)
      ..wallIds = Result.success(<String>['w2', 'w1']);
    return PublicFolderCubit(repo, walls);
  }

  setUp(() {
    repo = _FakePublicFolders();
    walls = _FakeMoodRepository();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u1'
      ..loggedIn = true;
  });

  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
    return walls.visibility.close();
  });

  test('guest folder state cannot issue follow or save signal callables', () async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: '');
    await cubit.toggleFollow();
    cubit.recordSave();

    expect(repo.followCalls, isEmpty);
    expect(repo.signals, isEmpty);
  });

  test('a signed-out stale folder request cannot send open or save signals', () async {
    final Completer<Result<PublicFolderEntity?>> oldRead = Completer<Result<PublicFolderEntity?>>();
    repo.nextFolderRead = oldRead.future;
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    final Future<void> oldLoad = cubit.load('f1', viewerId: 'u1');

    app_state.prismUser = app_constants.createGuestPrismUser();
    cubit.recordSave();
    await cubit.load('f1', viewerId: '');
    cubit.recordSave();
    oldRead.complete(Result.success(_folder(3)));
    await oldLoad;

    expect(cubit.state.status, PublicFolderStatus.ready);
    expect(repo.signals, isEmpty);
  });

  test('a nameless session sends no open or save signal, because the server refuses it', () async {
    app_state.prismUser.nameless = true;
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');
    cubit.recordSave();

    expect(cubit.state.status, PublicFolderStatus.ready);
    expect(repo.signals, isEmpty);
  });

  test('a signed-in public folder records its open signal', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');

    expect(repo.signals, <(String, FolderSignal)>[('f1', FolderSignal.open)]);
  });

  test('an open completing after sign-out cannot send a signal before the page reloads', () async {
    final Completer<Result<PublicFolderEntity?>> read = Completer<Result<PublicFolderEntity?>>();
    repo.nextFolderRead = read.future;
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    final Future<void> pending = cubit.load('f1', viewerId: 'u1');

    app_state.prismUser = app_constants.createGuestPrismUser();
    read.complete(Result.success(_folder(3)));
    await pending;
    cubit.recordSave();
    await cubit.toggleFollow();

    expect(repo.signals, isEmpty);
    expect(repo.followCalls, isEmpty);
  });

  test('a failed follow-state read cannot guess and issue a follow write', () async {
    final PublicFolderCubit cubit = cubitFor();
    repo.following = Result.error(const PublicFolderFailure('follow read failed'));
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');

    expect((await cubit.toggleFollow())?.message, 'Could not load follow state.');

    expect(cubit.state.followStateReady, isFalse);
    expect(repo.followCalls, isEmpty);

    repo.following = Result.success(true);
    await cubit.loadForViewer('f1', viewerId: 'u1');
    expect(cubit.state.followStateReady, isTrue);
    expect(cubit.state.following, isTrue);
  });

  test('load shows the walls in folder order and the viewer follow state', () async {
    final PublicFolderCubit cubit = cubitFor(following: true);
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');

    expect(cubit.state.status, PublicFolderStatus.ready);
    expect(cubit.state.walls.map((wall) => wall.core.id).toList(), <String>['w2', 'w1']);
    expect(cubit.state.following, isTrue);
    expect(walls.requestedIds, <String>['w2', 'w1']);
    expect(walls.requestedKeepOrder, isTrue);
  });

  test('load maps the wall sections into sectionOf', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    repo.wallRecords = <PublicFolderWall>[(id: 'W1', sectionId: 'lock'), (id: 'W2', sectionId: null)];

    await cubit.load('f1', viewerId: 'u1');

    expect(cubit.state.sectionOf, <String, String>{'W1': 'lock'});
  });

  test('load is unavailable when the folder read returns null', () async {
    repo.folder = Result.success(null);
    final PublicFolderCubit cubit = PublicFolderCubit(repo, walls);
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');

    expect(cubit.state.status, PublicFolderStatus.unavailable);
    expect(cubit.state.folder, isNull);
  });

  test('load treats permission-denied item reads as private or unavailable', () async {
    final PublicFolderCubit cubit = cubitFor();
    repo.wallIds = Result.error(
      const PublicFolderFailure('private', refusal: PublicFolderRefusal.unavailable, code: 'permission-denied'),
    );
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');

    expect(cubit.state.status, PublicFolderStatus.unavailable);
    expect(cubit.state.folder, isNull);
  });

  test('load fails when the folder read errors', () async {
    repo.folder = Result.error(const ServerFailure('boom'));
    final PublicFolderCubit cubit = PublicFolderCubit(repo, walls);
    addTearDown(cubit.close);

    await cubit.load('f1', viewerId: 'u1');

    expect(cubit.state.status, PublicFolderStatus.failure);
  });

  test('toggleFollow on a folder not followed follows it at once and saves the change', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final List<PublicFolderState> emitted = <PublicFolderState>[];
    final StreamSubscription<PublicFolderState> sub = cubit.stream.listen(emitted.add);
    addTearDown(sub.cancel);

    final Future<PublicFolderFailure?> pending = cubit.toggleFollow();

    expect(cubit.state.following, isTrue);
    expect(cubit.state.followBusy, isTrue);
    expect(cubit.state.folder!.followerCount, 4);
    expect(await pending, isNull);
    await pumpEventQueue();
    expect(emitted.first.following, isTrue);
    expect(emitted.first.folder!.followerCount, 4);
    expect(emitted.first.followBusy, isTrue);
    expect(emitted.last.followBusy, isFalse);
    expect(repo.followCalls, <({String id, bool following})>[(id: 'f1', following: true)]);
    expect(cubit.state.followBusy, isFalse);
  });

  test('toggleFollow on a followed folder unfollows it and lowers the count', () async {
    final PublicFolderCubit cubit = cubitFor(following: true);
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');

    expect(await cubit.toggleFollow(), isNull);
    expect(cubit.state.following, isFalse);
    expect(cubit.state.folder!.followerCount, 2);
    expect(cubit.state.followBusy, isFalse);
    expect(repo.followCalls.last, (id: 'f1', following: false));
  });

  test('toggleFollow never takes the follower count below zero', () async {
    final PublicFolderCubit cubit = cubitFor(followerCount: 0, following: true);
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');

    expect(await cubit.toggleFollow(), isNull);
    expect(cubit.state.following, isFalse);
    expect(cubit.state.folder!.followerCount, 0);
  });

  test('a temporary refused toggleFollow restores the old follow state and count and returns the refusal', () async {
    final PublicFolderCubit cubit = cubitFor(followerCount: 5, following: true);
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    repo.onSetFollowing = () async =>
        Result.error<void>(const PublicFolderFailure('x', refusal: PublicFolderRefusal.limit));

    final PublicFolderFailure? refusal = await cubit.toggleFollow();

    expect(refusal, isA<PublicFolderFailure>());
    expect(refusal!.refusal, PublicFolderRefusal.limit);
    expect(cubit.state.following, isTrue);
    expect(cubit.state.folder!.followerCount, 5);
    expect(cubit.state.followBusy, isFalse);
  });

  test('an unavailable follow refusal clears the folder and its walls', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    repo.onSetFollowing = () async =>
        Result.error<void>(const PublicFolderFailure('private', refusal: PublicFolderRefusal.unavailable));

    final PublicFolderFailure? refusal = await cubit.toggleFollow();

    expect(refusal?.refusal, PublicFolderRefusal.unavailable);
    expect(cubit.state.status, PublicFolderStatus.unavailable);
    expect(cubit.state.folder, isNull);
    expect(cubit.state.walls, isEmpty);
    expect(cubit.state.followBusy, isFalse);
  });

  test('blocking the folder owner clears the loaded folder and ignores a pending follow result', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final Completer<Result<void>> gate = Completer<Result<void>>();
    repo.onSetFollowing = () => gate.future;
    final Future<PublicFolderFailure?> pending = cubit.toggleFollow();

    repo.folder = Result.success(null);
    walls.visibility.add(null);
    expect(cubit.state.folder, isNull);
    expect(cubit.state.walls, isEmpty);
    await pumpEventQueue();
    expect(cubit.state.status, PublicFolderStatus.unavailable);

    gate.complete(Result.success<void>(null));
    await pending;
    expect(cubit.state.status, PublicFolderStatus.unavailable);
    expect(cubit.state.folder, isNull);
    expect(cubit.state.walls, isEmpty);
  });

  test('closing cancels the visibility listener', () async {
    final PublicFolderCubit cubit = cubitFor();
    await cubit.load('f1', viewerId: 'u1');
    expect(walls.visibility.hasListener, isTrue);

    await cubit.close();

    expect(walls.visibility.hasListener, isFalse);
    walls.visibility.add(null);
  });

  test('a second toggleFollow while the first is in flight does nothing', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final Completer<Result<void>> gate = Completer<Result<void>>();
    repo.onSetFollowing = () => gate.future;

    final Future<PublicFolderFailure?> first = cubit.toggleFollow();
    expect(await cubit.toggleFollow(), isNull);
    expect(repo.followCalls, hasLength(1));
    expect(cubit.state.folder!.followerCount, 4);

    gate.complete(Result.success<void>(null));
    expect(await first, isNull);
    expect(cubit.state.followBusy, isFalse);
    expect(cubit.state.following, isTrue);
  });

  test('a stale follow response cannot overwrite a newer folder load', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final Completer<Result<void>> gate = Completer<Result<void>>();
    repo.onSetFollowing = () => gate.future;
    final Future<PublicFolderFailure?> pending = cubit.toggleFollow();

    repo
      ..folder = Result.success(
        const PublicFolderEntity(
          id: 'f1',
          ownerId: 'o1',
          name: 'Updated',
          itemCount: 4,
          covers: <String>[],
          followerCount: 10,
        ),
      )
      ..following = Result.success(false)
      ..wallIds = Result.success(<String>[]);
    await cubit.load('f1', viewerId: 'u2');
    gate.complete(Result.error<void>(const ServerFailure('refused')));
    await pending;

    expect(cubit.state.folder?.name, 'Updated');
    expect(cubit.state.folder?.followerCount, 10);
    expect(cubit.state.following, isFalse);
    expect(cubit.state.followBusy, isFalse);
  });

  test('a quiet reload shows new walls without a loading state', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final List<PublicFolderStatus> seen = <PublicFolderStatus>[];
    final StreamSubscription<PublicFolderState> sub = cubit.stream.listen((state) => seen.add(state.status));
    addTearDown(sub.cancel);

    repo.wallIds = Result.success(<String>['w3', 'w2', 'w1']);
    await cubit.load('f1', viewerId: 'u1', quiet: true);
    await Future<void>.delayed(Duration.zero);

    expect(seen, <PublicFolderStatus>[PublicFolderStatus.ready]);
    expect(cubit.state.walls.map((wall) => wall.core.id).toList(), <String>['w3', 'w2', 'w1']);
  });

  test('a quiet reload keeps the shown folder when the read fails', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');

    repo.folder = Result.error(const NetworkFailure('offline'));
    await cubit.load('f1', viewerId: 'u1', quiet: true);

    expect(cubit.state.status, PublicFolderStatus.ready);
    expect(cubit.state.walls.map((wall) => wall.core.id).toList(), <String>['w2', 'w1']);
  });

  test('a quiet reload of a folder that went private shows the private state', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');

    repo.folder = Result.success(null);
    await cubit.load('f1', viewerId: 'u1', quiet: true);

    expect(cubit.state.status, PublicFolderStatus.unavailable);
  });

  test('a quiet reload for another account clears the previous account state', () async {
    final PublicFolderCubit cubit = cubitFor(following: true);
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final Completer<Result<void>> followGate = Completer<Result<void>>();
    repo.onSetFollowing = () => followGate.future;
    final Future<PublicFolderFailure?> follow = cubit.toggleFollow();
    final Completer<Result<PublicFolderEntity?>> gate = Completer<Result<PublicFolderEntity?>>();
    repo.following = Result.success(false);
    repo.nextFolderRead = gate.future;
    final Future<void> reload = cubit.load('f1', viewerId: 'u2', quiet: true);

    expect(cubit.state.status, PublicFolderStatus.loading);
    expect(cubit.state.folder, isNull);
    expect(cubit.state.following, isFalse);

    gate.complete(Result.success(_folder(3)));
    await reload;
    expect(cubit.state.status, PublicFolderStatus.ready);
    expect(cubit.state.following, isFalse);
    expect(cubit.state.followBusy, isFalse);
    followGate.complete(Result.success<void>(null));
    await follow;
    expect(cubit.state.following, isFalse);
  });

  test('a quiet reload started before following cannot overwrite the follow result', () async {
    final PublicFolderCubit cubit = cubitFor();
    addTearDown(cubit.close);
    await cubit.load('f1', viewerId: 'u1');
    final Completer<Result<PublicFolderEntity?>> gate = Completer<Result<PublicFolderEntity?>>();
    repo.nextFolderRead = gate.future;
    final Future<void> reload = cubit.load('f1', viewerId: 'u1', quiet: true);

    expect(await cubit.toggleFollow(), isNull);
    expect(cubit.state.following, isTrue);
    expect(cubit.state.followBusy, isFalse);

    gate.complete(Result.success(_folder(3)));
    await reload;
    expect(cubit.state.following, isTrue);
  });

  for (final bool refused in <bool>[false, true]) {
    test('a pending quiet wall read cannot overwrite a ${refused ? 'refused' : 'successful'} follow', () async {
      final PublicFolderCubit cubit = cubitFor();
      addTearDown(cubit.close);
      await cubit.load('f1', viewerId: 'u1');
      final Completer<List<PrismWallpaper>> wallGate = Completer<List<PrismWallpaper>>();
      walls
        ..wallReadStarted = Completer<void>()
        ..nextWallRead = wallGate.future;
      final Future<void> reload = cubit.load('f1', viewerId: 'u1', quiet: true);
      await walls.wallReadStarted!.future;
      repo.onSetFollowing = () async => refused
          ? Result.error<void>(const PublicFolderFailure('refused', refusal: PublicFolderRefusal.limit))
          : Result.success<void>(null);

      final PublicFolderFailure? result = await cubit.toggleFollow();
      wallGate.complete(<PrismWallpaper>[]);
      await reload;

      expect(result?.refusal, refused ? PublicFolderRefusal.limit : isNull);
      expect(cubit.state.following, !refused);
      expect(cubit.state.followBusy, isFalse);
    });

    test('a quiet wall read completing during a ${refused ? 'refused' : 'pending'} follow keeps follow busy', () async {
      final PublicFolderCubit cubit = cubitFor();
      addTearDown(cubit.close);
      await cubit.load('f1', viewerId: 'u1');
      final Completer<List<PrismWallpaper>> wallGate = Completer<List<PrismWallpaper>>();
      final Completer<Result<void>> followGate = Completer<Result<void>>();
      walls
        ..wallReadStarted = Completer<void>()
        ..nextWallRead = wallGate.future;
      repo.onSetFollowing = () => followGate.future;
      final Future<void> reload = cubit.load('f1', viewerId: 'u1', quiet: true);
      await walls.wallReadStarted!.future;
      final Future<PublicFolderFailure?> follow = cubit.toggleFollow();

      wallGate.complete(<PrismWallpaper>[]);
      await reload;
      expect(cubit.state.followBusy, isTrue);
      expect(await cubit.toggleFollow(), isNull);
      expect(repo.followCalls, hasLength(1));

      followGate.complete(
        refused
            ? Result.error<void>(const PublicFolderFailure('refused', refusal: PublicFolderRefusal.limit))
            : Result.success<void>(null),
      );
      await follow;
      expect(cubit.state.followBusy, isFalse);
      expect(cubit.state.following, !refused);
    });
  }
}
