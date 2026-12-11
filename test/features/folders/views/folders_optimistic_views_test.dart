import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/favourite_walls/domain/usecases/favourite_walls_usecases.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/biz/folder_discover_cubit.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_invite.dart';
import 'package:Prism/features/folders/domain/entities/folder_member.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/shared_folders_repository.dart';
import 'package:Prism/features/folders/domain/section_suggester.dart';
import 'package:Prism/features/folders/views/folder_sections.dart';
import 'package:Prism/features/folders/views/pages/folder_invite_screen.dart';
import 'package:Prism/features/folders/views/pages/folder_screen.dart';
import 'package:Prism/features/folders/views/pages/folders_discover_page.dart';
import 'package:Prism/features/folders/views/widgets/discover_folders.dart';
import 'package:Prism/features/folders/views/widgets/folder_card.dart';
import 'package:Prism/features/folders/views/widgets/folder_sheet.dart';
import 'package:Prism/features/folders/views/widgets/folders_grid.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/fake_user_block_repository.dart';
import '../../../support/favourite_test_scope.dart';
import '../../../support/in_memory_local_store.dart';

class _MockStackRouter extends Mock implements StackRouter {}

class _MockAutoRotateBloc extends MockBloc<AutoRotateEvent, AutoRotateState> implements AutoRotateBloc {}

class _MockPublicProfileRepository extends Mock implements PublicProfileRepository {}

class _MockFetchFavouriteWallsUseCase extends Mock implements FetchFavouriteWallsUseCase {}

class _MockToggleFavouriteWallUseCase extends Mock implements ToggleFavouriteWallUseCase {}

class _MockClearFavouriteWallsUseCase extends Mock implements ClearFavouriteWallsUseCase {}

class _MockSetFavouritePinUseCase extends Mock implements SetFavouritePinUseCase {}

class _FakeFirestore extends Fake implements FirestoreClient {}

class _FakeFavourites extends Fake implements FavouriteWallsRepository {
  @override
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId}) async =>
      Result.success(const <FavouriteWallEntity>[]);
}

class _OnlineConnectivity implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => true;

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

class _GatedRepo implements FoldersRepository {
  _GatedRepo({List<FolderEntity>? folders}) : folders = List<FolderEntity>.of(folders ?? const <FolderEntity>[]);

  List<FolderEntity> folders;
  Map<String, List<FavouriteWallEntity>> items = <String, List<FavouriteWallEntity>>{};
  Completer<Result<void>>? deleteGate;
  Completer<Result<void>>? createGate;
  Completer<Result<void>>? organizeGate;
  int fetchFoldersCalls = 0;

  @override
  Stream<FolderWriteFailure> get writeFailures => const Stream<FolderWriteFailure>.empty();

  @override
  int get writeRevision => 0;

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) async {
    fetchFoldersCalls++;
    return Result.success(folders);
  }

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) async =>
      Result.success((items[folderId] ?? const <FavouriteWallEntity>[]).map((w) => FolderItem(w)).toList());

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) async =>
      Result.success(<String>{});

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) async {
    if (createGate case final Completer<Result<void>> gate) return gate.future;
    folders = <FolderEntity>[...folders, folder];
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) async => Result.success<void>(null);

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) async {
    if (deleteGate case final Completer<Result<void>> gate) return gate.future;
    folders = folders.where((f) => f.id != folderId).toList();
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async =>
      Result.success<void>(null);

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async =>
      Result.success<void>(null);

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) async {
    if (organizeGate case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }
}

class _TrackingPublicFolders implements PublicFoldersRepository {
  int followedFetchCalls = 0;
  FolderDiscoverLists discover = FolderDiscoverLists.empty;
  List<PublicFolderEntity> followed = const <PublicFolderEntity>[];

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) async {
    followedFetchCalls++;
    return Result.success(followed);
  }

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => Result.success(discover);

  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(<String>{});

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async => Result.success<void>(null);

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) async => Result.success(isPublic);

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async => Result.success<PublicFolderEntity?>(null);

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async =>
      Result.success(const <PublicFolderWall>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) async =>
      Result.success(const <PublicFolderEntity>[]);

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) async => Result.success(false);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {}
}

class _GatedSharedRepo implements SharedFoldersRepository {
  Completer<Result<void>>? leaveGate;
  Result<FolderInvitePreview> preview = Result.success<FolderInvitePreview>(
    const FolderInviteOpen(
      folderId: 'joined-1',
      name: 'Joined Trip',
      ownerId: 'owner',
      itemCount: 1,
      covers: <String>[],
      memberCount: 2,
      isMember: false,
    ),
  );
  Result<String> joinResult = Result.success<String>('joined-1');

  @override
  Future<Result<void>> leave(String folderId) async {
    if (leaveGate case final Completer<Result<void>> gate) return gate.future;
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> removeMember(String folderId, String uid) async => Result.success<void>(null);

  @override
  Future<Result<FolderInvitePreview>> previewInvite(String code) async => preview;

  @override
  Future<Result<String>> join(String code) async => joinResult;

  @override
  Future<Result<FolderInvite>> createInvite(String folderId) async => Result.error(const SharedFolderFailure('unused'));

  @override
  Future<Result<String?>> addedBy(String folderId, String itemKey) async => Result.success<String?>(null);
}

final DateTime _at = DateTime.utc(2026, 10);

FolderEntity _folder(
  String id,
  String name, {
  String ownerId = 'u1',
  List<FolderMember> editors = const <FolderMember>[],
  List<FolderSection> sections = const <FolderSection>[],
}) => FolderEntity(
  id: id,
  ownerId: ownerId,
  name: name,
  createdAt: _at,
  updatedAt: _at,
  itemCount: 0,
  covers: const <String>[],
  editors: editors,
  sections: sections,
);

PrismFavouriteWall _wall(String id) => PrismFavouriteWall(
  id: id,
  wallpaper: PrismWallpaper(
    core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
  ),
);

_MockAutoRotateBloc _rotationBloc() {
  final bloc = _MockAutoRotateBloc();
  when(() => bloc.state).thenReturn(AutoRotateState.initial());
  return bloc;
}

Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpFavouriteCounts();

  setUpAll(() {
    registerFallbackValue(FolderRoute(folderId: 'x'));
    registerFallbackValue(const FetchFavouriteWallsParams(userId: 'u1'));
    registerFallbackValue(
      const ToggleFavouriteWallParams(
        userId: 'u1',
        currentlyFavourited: false,
        wall: LegacyFavouriteWall(id: 'w1', source: WallpaperSource.prism, legacyPayload: <String, Object?>{}),
      ),
    );
    registerFallbackValue(const ClearFavouriteWallsParams(userId: 'u1', wallIds: <String>[]));
  });

  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u1'
      ..loggedIn = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (_) async => true,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  testWidgets('FolderScreen pops immediately on delete before Firestore finishes and rolls back on error', (
    tester,
  ) async {
    getIt.registerSingleton<ConnectivityService>(_OnlineConnectivity());
    final deleteGate = Completer<Result<void>>();
    final repo = _GatedRepo(folders: <FolderEntity>[_folder('work', 'Work')])..deleteGate = deleteGate;
    final bloc = FoldersBloc(repo, _TrackingPublicFolders());
    addTearDown(bloc.close);
    final router = _MockStackRouter();
    when(() => router.stack).thenReturn(const <AutoRoutePage<dynamic>>[]);
    when(() => router.maybePop()).thenAnswer((_) async => true);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: StackRouterScope(
          controller: router,
          stateHash: 0,
          child: BlocProvider<FoldersBloc>.value(
            value: bloc,
            child: BlocProvider<AutoRotateBloc>.value(
              value: _rotationBloc(),
              child: const FolderScreen(folderId: 'work'),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await _settle(tester);
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(PrismButton, 'Delete folder'));
    await _settle(tester);

    // Popped IMMEDIATELY while deleteFolder Firestore RTT is still pending!
    verify(() => router.maybePop()).called(1);
    expect(bloc.state.folder('work'), isNull);

    // If Firestore fails later, folder is cleanly rolled back into state!
    deleteGate.complete(Result.error<void>(const ServerFailure('delete rejected')));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(bloc.state.folder('work')?.name, 'Work');
  });

  testWidgets('FolderScreen pops immediately on leave before callable finishes and rolls back on error', (
    tester,
  ) async {
    getIt.registerSingleton<ConnectivityService>(_OnlineConnectivity());
    final leaveGate = Completer<Result<void>>();
    final shared = _GatedSharedRepo()..leaveGate = leaveGate;
    final profiles = _MockPublicProfileRepository();
    when(() => profiles.watchProfile(any())).thenAnswer((_) => Stream<PublicProfileEntity?>.value(null));
    when(() => profiles.fetchProfile(any())).thenAnswer((_) async => null);
    getIt.registerSingleton<SharedFoldersRepository>(shared);
    getIt.registerSingleton<PublicProfileRepository>(profiles);

    final team = _folder(
      'work',
      'Work',
      ownerId: 'owner',
      editors: <FolderMember>[FolderMember(uid: 'u1', role: FolderRole.editor, addedBy: 'owner', addedAt: _at)],
    );
    final repo = _GatedRepo(folders: <FolderEntity>[team]);
    final bloc = FoldersBloc(repo, _TrackingPublicFolders(), sharedRepository: shared);
    addTearDown(bloc.close);
    final router = _MockStackRouter();
    when(() => router.stack).thenReturn(const <AutoRoutePage<dynamic>>[]);
    when(() => router.maybePop()).thenAnswer((_) async => true);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: StackRouterScope(
          controller: router,
          stateHash: 0,
          child: BlocProvider<FoldersBloc>.value(
            value: bloc,
            child: BlocProvider<AutoRotateBloc>.value(
              value: _rotationBloc(),
              child: const FolderScreen(folderId: 'work'),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('2 people'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(PrismButton, 'Leave folder'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(PrismButton, 'Leave folder').last);
    await _settle(tester);

    // Popped IMMEDIATELY while leave() callable is still pending!
    verify(() => router.maybePop()).called(1);
    expect(bloc.state.folder('work'), isNull);

    // Server failure rolls the shared folder right back.
    leaveGate.complete(Result.error<void>(const ServerFailure('leave failed')));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(bloc.state.folder('work')?.name, 'Work');
  });

  testWidgets('FolderScreen buildWhen skips rebuilds when an unrelated folder changes', (tester) async {
    getIt.registerSingleton<ConnectivityService>(_OnlineConnectivity());
    final repo = _GatedRepo(folders: <FolderEntity>[_folder('work', 'Work'), _folder('other', 'Other')]);
    final bloc = FoldersBloc(repo, _TrackingPublicFolders());
    addTearDown(bloc.close);
    final router = _MockStackRouter();
    when(() => router.stack).thenReturn(const <AutoRoutePage<dynamic>>[]);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: StackRouterScope(
          controller: router,
          stateHash: 0,
          child: BlocProvider<FoldersBloc>.value(
            value: bloc,
            child: BlocProvider<AutoRotateBloc>.value(
              value: _rotationBloc(),
              child: const FolderScreen(folderId: 'work'),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    final PrismPage pageBefore = tester.widget<PrismPage>(find.byType(PrismPage));
    await bloc.run((id) => FoldersEvent.renameRequested(folderId: 'other', name: 'Other Renamed', operationId: id));
    await tester.pump();
    final PrismPage pageAfter = tester.widget<PrismPage>(find.byType(PrismPage));

    expect(identical(pageBefore, pageAfter), isTrue);
  });

  testWidgets(
    'FoldersGrid skips _loadFollowed when closing own private folder and skips rebuild on item cache updates',
    (tester) async {
      final publicFolders = _TrackingPublicFolders();
      getIt.registerSingleton<PublicFoldersRepository>(publicFolders);
      final repo = _GatedRepo(folders: <FolderEntity>[_folder('work', 'Work')]);
      final bloc = FoldersBloc(repo, publicFolders);
      addTearDown(bloc.close);
      final router = _MockStackRouter();
      when(() => router.push(any())).thenAnswer((_) async => null);

      int cardBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: kLightTheme,
          home: StackRouterScope(
            controller: router,
            stateHash: 0,
            child: BlocProvider<FoldersBloc>.value(
              value: bloc,
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    cardBuilds++;
                    return const FoldersGrid();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(publicFolders.followedFetchCalls, 1);

      // Tap own private folder and return: must NOT trigger a redundant _loadFollowed()!
      await tester.tap(find.text('Work'));
      await _settle(tester);
      expect(publicFolders.followedFetchCalls, 1);

      // Membership update must NOT rebuild FoldersGrid cards via buildWhen!
      final FolderCard cardBefore = tester.widget<FolderCard>(find.byKey(const ValueKey<String>('work')));
      await bloc.run((id) => FoldersEvent.membershipRequested(wall: _wall('w1'), operationId: id));
      await tester.pump();
      final FolderCard cardAfter = tester.widget<FolderCard>(find.byKey(const ValueKey<String>('work')));
      expect(identical(cardBefore, cardAfter), isTrue);
      expect(cardBuilds, 1);
    },
  );

  testWidgets('FolderSheet creates optimistically at 0ms while pending and rolls back to page 2 on failure', (
    tester,
  ) async {
    getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
    final fetchUseCase = _MockFetchFavouriteWallsUseCase();
    final toggleUseCase = _MockToggleFavouriteWallUseCase();
    final clearUseCase = _MockClearFavouriteWallsUseCase();
    when(() => fetchUseCase(any())).thenAnswer((_) async => Result.success(const <FavouriteWallEntity>[]));
    when(() => toggleUseCase(any())).thenAnswer((_) async => Result.success(true));
    when(() => clearUseCase(any())).thenAnswer((_) async => Result.success(true));
    final favourites = FavouriteWallsBloc(fetchUseCase, toggleUseCase, clearUseCase, _MockSetFavouritePinUseCase());
    addTearDown(favourites.close);

    final createGate = Completer<Result<void>>();
    final repo = _GatedRepo(folders: <FolderEntity>[_folder('blue', 'Blue')])..createGate = createGate;
    final bloc = FoldersBloc(repo, _TrackingPublicFolders());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        builder: (context, navigator) => MultiBlocProvider(
          providers: <BlocProvider<dynamic>>[
            BlocProvider<FoldersBloc>.value(value: bloc),
            BlocProvider<FavouriteWallsBloc>.value(value: favourites),
          ],
          child: navigator!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => unawaited(showFolderSheet(context, _wall('w1'))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.text('Create new folder'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Night');
    await _settle(tester);

    // Tap Create folder while Firestore write is gated.
    await tester.tap(find.text('Create folder'));
    await _settle(tester);

    // Immediately back on Page 1 with 'Night' first and ticked at 0ms (no blocking spinner!).
    expect(find.text('Add to folder'), findsOneWidget);
    final FolderCheckRow first = tester.widgetList<FolderCheckRow>(find.byType(FolderCheckRow)).first;
    expect(first.title, 'Night');
    expect(first.checked, isTrue);

    // If Firestore rejects create, sheet rolls back to Page 2 with the error and preserved name!
    createGate.complete(Result.error<void>(const ServerFailure('boom')));
    await _settle(tester);
    expect(find.text('New folder'), findsOneWidget);
    expect(find.text('Could not create the folder. Try again.'), findsOneWidget);
    expect(bloc.state.folders.where((f) => f.name == 'Night'), isEmpty);
  });

  testWidgets('_ReorderSheet rolls back section order in the UI when organize fails', (tester) async {
    final organizeGate = Completer<Result<void>>();
    final folder = _folder(
      'work',
      'Work',
      sections: const <FolderSection>[
        FolderSection(id: 's1', name: 'Alpha'),
        FolderSection(id: 's2', name: 'Beta'),
      ],
    );
    final repo = _GatedRepo(folders: <FolderEntity>[folder])
      ..items = <String, List<FavouriteWallEntity>>{
        'work': <FavouriteWallEntity>[_wall('w1')],
      }
      ..organizeGate = organizeGate;
    final bloc = FoldersBloc(repo, _TrackingPublicFolders());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'work', operationId: id));

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: BlocProvider<FoldersBloc>.value(
          value: bloc,
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(showReorderSectionsSheet(context, bloc.state.folder('work')!)),
                child: const Text('reorder'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('reorder'));
    await _settle(tester);

    expect(tester.getTopLeft(find.text('Alpha')).dy, lessThan(tester.getTopLeft(find.text('Beta')).dy));

    // Trigger reorder of index 0 -> index 1 via ReorderableListView callback.
    final ReorderableListView list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorderItem!(0, 1);
    await _settle(tester);

    // Immediately reordered at 0ms: Beta is now above Alpha!
    expect(tester.getTopLeft(find.text('Beta')).dy, lessThan(tester.getTopLeft(find.text('Alpha')).dy));

    // When persistence fails, both bloc and _ReorderSheet roll back to Alpha above Beta!
    organizeGate.complete(Result.error<void>(const ServerFailure('organize failed')));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(bloc.state.folder('work')!.sections.map((s) => s.id), <String>['s1', 's2']);
    expect(tester.getTopLeft(find.text('Alpha')).dy, lessThan(tester.getTopLeft(find.text('Beta')).dy));
  });

  testWidgets('FolderInviteScreen join preserves existing folders items cache instead of wiping via started', (
    tester,
  ) async {
    final shared = _GatedSharedRepo();
    final profiles = _MockPublicProfileRepository();
    when(() => profiles.watchProfile('owner')).thenAnswer((_) => Stream<PublicProfileEntity?>.value(null));
    when(() => profiles.fetchProfile('owner')).thenAnswer((_) async => null);
    getIt.registerSingleton<SharedFoldersRepository>(shared);
    getIt.registerSingleton<PublicProfileRepository>(profiles);

    final repo = _GatedRepo(folders: <FolderEntity>[_folder('existing', 'Existing')])
      ..items = <String, List<FavouriteWallEntity>>{
        'existing': <FavouriteWallEntity>[_wall('w1')],
      };
    final bloc = FoldersBloc(repo, _TrackingPublicFolders(), sharedRepository: shared);
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'existing', operationId: id));
    expect(bloc.state.items['existing'], hasLength(1));

    // Simulate server adding the joined folder to the user's folder list.
    repo.folders = <FolderEntity>[
      _folder('existing', 'Existing'),
      _folder(
        'joined-1',
        'Joined Trip',
        ownerId: 'owner',
        editors: <FolderMember>[FolderMember(uid: 'u1', role: FolderRole.editor, addedBy: 'owner', addedAt: _at)],
      ),
    ];

    final router = _MockStackRouter();
    when(() => router.stack).thenReturn(const <AutoRoutePage<dynamic>>[]);
    when(() => router.replace(any())).thenAnswer((_) async => null);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: StackRouterScope(
          controller: router,
          stateHash: 0,
          child: BlocProvider<FoldersBloc>.value(
            value: bloc,
            child: const FolderInviteScreen(code: 'ABCDEFGHJK'),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('Join folder'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));

    // Existing folder's items cache is STILL intact while the joined folder was added!
    expect(bloc.state.folder('joined-1'), isNotNull);
    expect(bloc.state.items['existing']?.map((w) => w.id), <String>['w1']);
  });

  testWidgets('FoldersDiscoverPage buildWhen prevents other discover cards from rebuilding when Follow is tapped', (
    tester,
  ) async {
    const DiscoverFolder card1 = DiscoverFolder(
      id: 'd1',
      ownerId: 'o1',
      name: 'Card One',
      itemCount: 5,
      ownerName: 'A',
    );
    const DiscoverFolder card2 = DiscoverFolder(
      id: 'd2',
      ownerId: 'o2',
      name: 'Card Two',
      itemCount: 7,
      ownerName: 'B',
    );
    final publicFolders = _TrackingPublicFolders()
      ..discover = const FolderDiscoverLists(trending: <DiscoverFolder>[card1, card2]);
    final cubit = FolderDiscoverCubit(
      publicFolders,
      _FakeFavourites(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _FakeFirestore(),
      saveTraits: (_) async => const <WallTraits>[],
    );
    getIt.registerFactory<FolderDiscoverCubit>(() => cubit);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: const FoldersDiscoverPage(),
      ),
    );
    await _settle(tester);

    final DiscoverFolderCard card2Before = tester.widget<DiscoverFolderCard>(
      find.byWidgetPredicate((w) => w is DiscoverFolderCard && w.folder.id == 'd2'),
    );
    await tester.tap(find.text('Follow').first);
    await _settle(tester);
    final DiscoverFolderCard card2After = tester.widget<DiscoverFolderCard>(
      find.byWidgetPredicate((w) => w is DiscoverFolderCard && w.folder.id == 'd2'),
    );

    // Card 1 updated to Following, while Card 2's widget instance was NEVER rebuilt!
    expect(find.text('Following'), findsOneWidget);
    expect(identical(card2Before, card2After), isTrue);
  });

  testWidgets('FoldersDiscoverSection buildWhen prevents other discover cards from rebuilding when Follow is tapped', (
    tester,
  ) async {
    const DiscoverFolder card1 = DiscoverFolder(
      id: 'd1',
      ownerId: 'o1',
      name: 'Card One',
      itemCount: 5,
      ownerName: 'A',
    );
    const DiscoverFolder card2 = DiscoverFolder(
      id: 'd2',
      ownerId: 'o2',
      name: 'Card Two',
      itemCount: 7,
      ownerName: 'B',
    );
    final publicFolders = _TrackingPublicFolders()
      ..discover = const FolderDiscoverLists(trending: <DiscoverFolder>[card1, card2]);
    final cubit = FolderDiscoverCubit(
      publicFolders,
      _FakeFavourites(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _FakeFirestore(),
      saveTraits: (_) async => const <WallTraits>[],
    );
    getIt.registerFactory<FolderDiscoverCubit>(() => cubit);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: const Scaffold(body: FoldersDiscoverSection()),
      ),
    );
    await _settle(tester);

    final DiscoverFolderCard card2Before = tester.widget<DiscoverFolderCard>(
      find.byWidgetPredicate((w) => w is DiscoverFolderCard && w.folder.id == 'd2'),
    );
    await tester.tap(find.text('Follow').first);
    await _settle(tester);
    final DiscoverFolderCard card2After = tester.widget<DiscoverFolderCard>(
      find.byWidgetPredicate((w) => w is DiscoverFolderCard && w.folder.id == 'd2'),
    );

    expect(find.text('Following'), findsOneWidget);
    expect(identical(card2Before, card2After), isTrue);
  });
}
