import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_member.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/views/widgets/folders_grid.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockStackRouter extends Mock implements StackRouter {}

class _FakeFoldersRepository implements FoldersRepository {
  _FakeFoldersRepository({this.folders = const <FolderEntity>[]});

  final List<FolderEntity> folders;
  bool failLoad = false;

  /// One entry per repository call.
  final List<String> calls = <String>[];

  @override
  Stream<FolderWriteFailure> get writeFailures => const Stream.empty();

  @override
  int get writeRevision => 0;

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) async {
    calls.add('fetchFolders:$userId');
    if (failLoad) return Result.error(const NetworkFailure('offline'));
    return Result.success(folders);
  }

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) async {
    calls.add('fetchItems:$folderId');
    return Result.success(const <FolderItem>[]);
  }

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) async {
    calls.add('organize:${folder.id}');
    return Result.success<void>(null);
  }

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) async {
    calls.add('foldersContaining:$itemKey');
    return Result.success(<String>{});
  }

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) async {
    calls.add('createFolder:${folder.name}');
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) async {
    calls.add('renameFolder:${folder.id}');
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) async {
    calls.add('deleteFolder:$folderId');
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    calls.add('addItem:${folder.id}');
    return Result.success<void>(null);
  }

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async {
    calls.add('removeItem:${folder.id}');
    return Result.success<void>(null);
  }
}

final DateTime _at = DateTime.utc(2026, 10);

FolderEntity _folder(
  String id,
  String name, {
  int itemCount = 0,
  List<String> covers = const <String>[],
  String ownerId = 'u1',
  List<FolderMember> editors = const <FolderMember>[],
}) => FolderEntity(
  id: id,
  ownerId: ownerId,
  name: name,
  createdAt: _at,
  updatedAt: _at,
  itemCount: itemCount,
  covers: covers,
  editors: editors,
);

/// A folder another user owns, with the signed-in user 'me' as an editor.
FolderEntity _sharedFolder(String id, String name) => FolderEntity(
  id: id,
  ownerId: 'owner',
  name: name,
  createdAt: _at,
  updatedAt: _at,
  itemCount: 0,
  covers: const <String>[],
  editors: <FolderMember>[
    FolderMember(uid: 'me', role: FolderRole.editor, addedBy: 'owner', addedAt: DateTime.utc(2026)),
  ],
);

List<String> _urls(int count) => List<String>.generate(count, (i) => 'https://example.com/$i.jpg');

class _NoPublicFolders implements PublicFoldersRepository {
  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(<String>{});

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => Result.success(FolderDiscoverLists.empty);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {}

  final Map<String, List<PublicFolderEntity>> followedByUser = <String, List<PublicFolderEntity>>{};

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async => Result.success<PublicFolderEntity?>(null);

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async => Result.success(<PublicFolderWall>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) async =>
      Result.success(<PublicFolderEntity>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) async =>
      Result.success(followedByUser[userId] ?? <PublicFolderEntity>[]);

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) async => Result.success(false);

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async => Result.success<void>(null);

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) async => Result.success(isPublic);
}

class _RacingPublicFolders extends _NoPublicFolders {
  final Completer<Result<List<PublicFolderEntity>>> secondRead = Completer<Result<List<PublicFolderEntity>>>();
  int fetchCalls = 0;

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) {
    fetchCalls++;
    if (fetchCalls == 1) {
      return Future<Result<List<PublicFolderEntity>>>.value(
        Result.success(<PublicFolderEntity>[
          const PublicFolderEntity(
            id: 'pub-1',
            ownerId: 'owner',
            name: 'Followed folder',
            itemCount: 1,
            covers: <String>[],
            followerCount: 1,
          ),
        ]),
      );
    }
    if (fetchCalls == 2) return secondRead.future;
    return Future<Result<List<PublicFolderEntity>>>.value(Result.success(<PublicFolderEntity>[]));
  }
}

void main() {
  setUpAll(() => registerFallbackValue(FolderRoute(folderId: 'x')));

  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  // The folder list loads from the fake repository; pump a fixed time rather than settle.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<FoldersBloc> pumpGrid(
    WidgetTester tester,
    _FakeFoldersRepository repo, {
    bool signedIn = true,
    String userId = 'u1',
    _MockStackRouter? router,
  }) async {
    app_state.prismUser = signedIn
        ? (app_constants.createGuestPrismUser()..id = userId)
        : app_constants.createGuestPrismUser();
    final FoldersBloc bloc = FoldersBloc(repo, _NoPublicFolders());
    addTearDown(bloc.close);
    final _MockStackRouter stackRouter = router ?? _MockStackRouter();
    when(() => stackRouter.push(any())).thenAnswer((_) async => null);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: StackRouterScope(
          controller: stackRouter,
          stateHash: 0,
          child: BlocProvider<FoldersBloc>.value(
            value: bloc,
            child: const Scaffold(body: FoldersGrid()),
          ),
        ),
      ),
    );
    await settle(tester);
    return bloc;
  }

  testWidgets('a guest sees the sign-in prompt for folders', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]);
    await pumpGrid(tester, repo, signedIn: false);

    expect(
      find.text(AppLocalizationsEn().coreSignInFeatureTitle(AppLocalizationsEn().foldersSignInFeature)),
      findsOneWidget,
    );
    expect(find.byType(SliverGrid), findsNothing);
    expect(repo.calls.where((call) => call.startsWith('fetchFolders:')), isEmpty);
  });

  testWidgets('a guest who signs in on this tab gets their folders', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]);
    final FoldersBloc bloc = await pumpGrid(tester, repo, signedIn: false);

    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u1';
    tester.element(find.byType(FoldersGrid)).markNeedsBuild();
    await settle(tester);
    expect(find.text('Work'), findsOneWidget);

    // The app clears the bloc a moment after the session changes.
    bloc.add(const FoldersEvent.cleared());
    await settle(tester);
    expect(find.text('Work'), findsOneWidget);
  });

  testWidgets('followed folders are cleared and reloaded when the signed-in account changes', (tester) async {
    final _FakeFoldersRepository folders = _FakeFoldersRepository();
    final _NoPublicFolders publicFolders = _NoPublicFolders()
      ..followedByUser['u1'] = <PublicFolderEntity>[
        const PublicFolderEntity(
          id: 'old',
          ownerId: 'owner',
          name: 'Old account folder',
          itemCount: 1,
          covers: <String>[],
          followerCount: 1,
        ),
      ]
      ..followedByUser['u2'] = <PublicFolderEntity>[
        const PublicFolderEntity(
          id: 'new',
          ownerId: 'owner',
          name: 'New account folder',
          itemCount: 1,
          covers: <String>[],
          followerCount: 1,
        ),
      ];
    getIt.registerSingleton<PublicFoldersRepository>(publicFolders);
    addTearDown(getIt.reset);
    final FoldersBloc bloc = FoldersBloc(folders, publicFolders);
    addTearDown(bloc.close);
    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u1';
    final _MockStackRouter router = _MockStackRouter();
    when(() => router.push(any())).thenAnswer((_) async => null);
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
            child: const Scaffold(body: FoldersGrid()),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Old account folder'), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u2';
    await bloc.run((id) => FoldersEvent.started(userId: 'u2', operationId: id));
    await settle(tester);

    expect(find.text('Old account folder'), findsNothing);
    expect(find.text('New account folder'), findsOneWidget);
  });

  testWidgets('a stale followed-folder read cannot restore an unfollowed folder', (tester) async {
    final _FakeFoldersRepository folders = _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]);
    final _RacingPublicFolders publicFolders = _RacingPublicFolders();
    getIt.registerSingleton<PublicFoldersRepository>(publicFolders);
    addTearDown(getIt.reset);
    final FoldersBloc bloc = FoldersBloc(folders, publicFolders);
    addTearDown(bloc.close);
    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u1';
    final _MockStackRouter router = _MockStackRouter();
    when(() => router.push(any())).thenAnswer((_) async => null);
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
            child: const Scaffold(body: FoldersGrid()),
          ),
        ),
      ),
    );
    await settle(tester);

    // Tapping a followed folder twice triggers a newer followed read before the earlier one finishes.
    await tester.tap(find.text('Followed folder'));
    await settle(tester);
    await tester.tap(find.text('Followed folder'));
    await settle(tester);
    publicFolders.secondRead.complete(
      Result.success(<PublicFolderEntity>[
        const PublicFolderEntity(
          id: 'stale',
          ownerId: 'owner',
          name: 'Stale followed folder',
          itemCount: 1,
          covers: <String>[],
          followerCount: 1,
        ),
      ]),
    );
    await settle(tester);

    expect(publicFolders.fetchCalls, 3);
    expect(find.text('Stale followed folder'), findsNothing);
  });

  testWidgets('renders nothing when no FoldersBloc is provided', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u1';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: const Scaffold(body: FoldersGrid()),
      ),
    );
    await settle(tester);

    expect(find.byType(SliverGrid), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guest sees the sign-in prompt even when no FoldersBloc is provided', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: kLightTheme,
        home: const Scaffold(body: FoldersGrid()),
      ),
    );

    expect(
      find.text(AppLocalizationsEn().coreSignInFeatureTitle(AppLocalizationsEn().foldersSignInFeature)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed in with no folders shows the empty state and opens the name sheet on New folder', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository();
    await pumpGrid(tester, repo);

    expect(find.text('No folders yet'), findsOneWidget);
    expect(find.text('Hold the heart on a wallpaper to save it to a folder.'), findsOneWidget);
    expect(find.text('New folder'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('folders-empty-new-smart-folder')), findsOneWidget);

    await tester.tap(find.text('New folder'));
    await settle(tester);

    expect(find.text('New folder'), findsNWidgets(2));
    expect(find.text('Folder name'), findsOneWidget);
    expect(repo.calls.where((call) => call.startsWith('createFolder:')), isEmpty);
  });

  testWidgets('a failed load shows the error and Try again calls fetchFolders again', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository()..failLoad = true;
    await pumpGrid(tester, repo);

    expect(find.text('Could not load your folders'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(repo.calls.where((call) => call == 'fetchFolders:u1'), hasLength(1));

    await tester.tap(find.text('Try again'));
    await settle(tester);

    expect(repo.calls.where((call) => call == 'fetchFolders:u1'), hasLength(2));
  });

  testWidgets('a failed refresh shows the error instead of presenting stale folders as current', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]);
    final FoldersBloc bloc = await pumpGrid(tester, repo);

    repo.failLoad = true;
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await settle(tester);

    expect(find.text('Could not load your folders'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Work'), findsNothing);

    repo.failLoad = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);

    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Could not load your folders'), findsNothing);
  });

  testWidgets('signed in with folders shows a New folder tile and a card per folder with its count', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository(
      folders: <FolderEntity>[
        _folder('work', 'Work'),
        _folder('trips', 'Trips', itemCount: 1, covers: _urls(1)),
        _folder('gym', 'Gym', itemCount: 7, covers: _urls(4)),
      ],
    );
    await pumpGrid(tester, repo);

    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Trips'), findsOneWidget);
    expect(find.text('Gym'), findsOneWidget);
    expect(find.text('No wallpapers'), findsOneWidget);
    expect(find.text('1 wallpaper'), findsOneWidget);
    expect(find.text('7 wallpapers'), findsOneWidget);
    expect(find.text('New folder'), findsOneWidget);
  });

  testWidgets('each folder card is a button labelled with its name and count', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpGrid(tester, _FakeFoldersRepository(folders: <FolderEntity>[_folder('trips', 'Trips', itemCount: 7)]));

    expect(
      tester.getSemantics(find.bySemanticsLabel('Trips')),
      isSemantics(label: 'Trips', value: '7 wallpapers', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('the New smart folder tile carries the smartFolders feature hint, on with two owned folders only', (
    tester,
  ) async {
    Finder hintOf() => find.ancestor(
      of: find.text('New smart folder'),
      matching: find.byWidgetPredicate((Widget w) => w is FeatureHint && w.id == HintId.smartFolders),
    );

    await pumpGrid(tester, _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]));
    expect(hintOf(), findsOneWidget);
    expect(tester.widget<FeatureHint>(hintOf()).enabled, isFalse);

    await tester.pumpWidget(const SizedBox());
    await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work'), _folder('trips', 'Trips')]),
    );
    expect(hintOf(), findsOneWidget);
    expect(tester.widget<FeatureHint>(hintOf()).enabled, isTrue);
  });

  testWidgets('a 390 px phone shows two folder columns', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpGrid(
      tester,
      _FakeFoldersRepository(
        folders: <FolderEntity>[
          _folder('work', 'Work'),
          _folder('trips', 'Trips'),
          _folder('gym', 'Gym'),
          _folder('music', 'Music'),
        ],
      ),
    );

    // The New folder and New smart folder tiles fill the first row, so Work and Trips share the second.
    final double firstRowTop = tester.getTopLeft(find.text('New folder')).dy;
    expect(tester.getTopLeft(find.text('New smart folder')).dy, firstRowTop);
    final double secondRowTop = tester.getTopLeft(find.text('Work')).dy;
    expect(secondRowTop, greaterThan(firstRowTop));
    expect(tester.getTopLeft(find.text('Trips')).dy, secondRowTop);
    expect(tester.getTopLeft(find.text('Gym')).dy, greaterThan(secondRowTop));
  });

  testWidgets('an 834 px tablet shows four folder columns', (tester) async {
    tester.view.physicalSize = const Size(1668, 2388);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpGrid(
      tester,
      _FakeFoldersRepository(
        folders: <FolderEntity>[
          _folder('work', 'Work'),
          _folder('trips', 'Trips'),
          _folder('gym', 'Gym'),
          _folder('music', 'Music'),
          _folder('books', 'Books'),
        ],
      ),
    );

    final double firstRowTop = tester.getTopLeft(find.text('New folder')).dy;
    for (final String name in <String>['New smart folder', 'Work', 'Trips']) {
      expect(tester.getTopLeft(find.text(name)).dy, firstRowTop);
    }
    expect(tester.getTopLeft(find.text('Gym')).dy, greaterThan(firstRowTop));
  });

  testWidgets('tapping a folder card pushes its folder route', (tester) async {
    final _MockStackRouter router = _MockStackRouter();
    await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_folder('f1', 'Trips', itemCount: 7)]),
      router: router,
    );

    await tester.tap(find.text('Trips'));
    await tester.pump();

    verify(() => router.push(any(that: isA<FolderRoute>().having((r) => r.args?.folderId, 'id', 'f1')))).called(1);
  });

  testWidgets('a name prompt opened by one account cannot create a folder for the next account', (tester) async {
    final _FakeFoldersRepository repo = _FakeFoldersRepository();
    final FoldersBloc bloc = await pumpGrid(tester, repo);
    await tester.tap(find.text('New folder'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Private draft');
    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u2';
    bloc.add(const FoldersEvent.started(userId: 'u2'));
    await settle(tester);
    await tester.tap(find.text('Create'));
    await settle(tester);

    expect(repo.calls.where((call) => call.startsWith('createFolder:')), isEmpty);
  });

  testWidgets('a mounted grid hides on sign-out and returns after signing in again', (tester) async {
    final FoldersBloc bloc = await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]),
    );
    expect(find.text('Work'), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser();
    bloc.add(const FoldersEvent.cleared());
    await settle(tester);
    expect(
      find.text(AppLocalizationsEn().coreSignInFeatureTitle(AppLocalizationsEn().foldersSignInFeature)),
      findsOneWidget,
    );
    expect(find.text('Work'), findsNothing);

    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u2';
    bloc.add(const FoldersEvent.started(userId: 'u2'));
    await settle(tester);
    expect(bloc.state.userId, 'u2');
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.folders.map((folder) => folder.name), contains('Work'));
    expect(find.text('Work'), findsOneWidget);
  });

  testWidgets('after an account switch the grid hides the last account folders until it reloads', (tester) async {
    await pumpGrid(tester, _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work')]));
    expect(find.text('Work'), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser()..id = 'u2';
    tester.element(find.byType(FoldersGrid)).markNeedsBuild();
    await tester.pump();

    expect(find.text('Work'), findsNothing);
    expect(find.byType(PrismBone), findsWidgets);
  });

  testWidgets('owned folders come first, then shared with you, and the shared card is keyed by its id', (tester) async {
    await pumpGrid(
      tester,
      _FakeFoldersRepository(
        folders: <FolderEntity>[
          _folder('mine', 'Mine', ownerId: 'me'),
          _sharedFolder('trip', 'Trip'),
        ],
      ),
      userId: 'me',
    );

    final double headerTop = tester.getTopLeft(find.text('Shared with you')).dy;
    expect(find.text('Shared with you'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('shared:trip')), findsOneWidget);
    expect(tester.getTopLeft(find.text('Trip')).dy, greaterThan(headerTop));
    expect(tester.getTopLeft(find.text('Mine')).dy, lessThan(headerTop));
    expect(find.text('No folders yet'), findsNothing);
  });

  testWidgets('a shared folder alone shows Shared with you and no empty state', (tester) async {
    await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_sharedFolder('trip', 'Trip')]),
      userId: 'me',
    );

    expect(find.text('Shared with you'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('No folders yet'), findsNothing);
  });

  testWidgets('an owned folder with editors shows the shared icon and one without does not', (tester) async {
    await pumpGrid(
      tester,
      _FakeFoldersRepository(
        folders: <FolderEntity>[
          _folder(
            'mine',
            'Mine',
            ownerId: 'me',
            editors: <FolderMember>[FolderMember(uid: 'friend', role: FolderRole.editor, addedBy: 'me', addedAt: _at)],
          ),
          _folder('solo', 'Solo', ownerId: 'me'),
        ],
      ),
      userId: 'me',
    );

    expect(
      find.descendant(of: find.byKey(const ValueKey<String>('mine')), matching: find.byIcon(Icons.group_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey<String>('solo')), matching: find.byIcon(Icons.group_rounded)),
      findsNothing,
    );
    final SemanticsHandle semantics = tester.ensureSemantics();
    expect(tester.getSemantics(find.byKey(const ValueKey<String>('mine'))).value, contains('Shared'));
    expect(tester.getSemantics(find.byKey(const ValueKey<String>('solo'))).value, isNot(contains('Shared')));
    semantics.dispose();
  });

  testWidgets('owned and shared sections fit at large text on a 375 point phone', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpGrid(
      tester,
      _FakeFoldersRepository(
        folders: <FolderEntity>[
          _folder('mine', 'Mine', ownerId: 'me', itemCount: 3, covers: _urls(3)),
          _sharedFolder('trip', 'Trip'),
        ],
      ),
      userId: 'me',
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Shared with you'), findsOneWidget);
  });

  testWidgets('folder cards fit their name and count at a large nonlinear text size', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work', itemCount: 3, covers: _urls(3))]),
    );

    expect(tester.takeException(), isNull);
    final Rect card = tester.getRect(find.bySemanticsLabel('Work'));
    expect(tester.getBottomLeft(find.text('3 wallpapers')).dy, lessThanOrEqualTo(card.bottom));
  });

  testWidgets('folder cards fit their name and count with a large accessibility line height', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.lineHeightScaleFactorOverrideTestValue = 3;
    addTearDown(tester.platformDispatcher.clearLineHeightScaleFactorOverrideTestValue);
    await pumpGrid(
      tester,
      _FakeFoldersRepository(folders: <FolderEntity>[_folder('work', 'Work', itemCount: 3, covers: _urls(3))]),
    );

    expect(tester.takeException(), isNull);
    final Rect card = tester.getRect(find.bySemanticsLabel('Work'));
    expect(tester.getBottomLeft(find.text('3 wallpapers')).dy, lessThanOrEqualTo(card.bottom));
  });
}
