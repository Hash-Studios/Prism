import 'dart:async';

import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/views/widgets/folder_picker_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeFoldersRepository implements FoldersRepository {
  _FakeFoldersRepository(this.foldersByUser);

  final Map<String, List<FolderEntity>> foldersByUser;
  final List<String> fetchedUsers = <String>[];

  @override
  Stream<FolderWriteFailure> get writeFailures => const Stream<FolderWriteFailure>.empty();

  @override
  int get writeRevision => 0;

  @override
  Future<Result<List<FolderEntity>>> fetchFolders(String userId) async {
    fetchedUsers.add(userId);
    return Result.success(foldersByUser[userId] ?? const <FolderEntity>[]);
  }

  @override
  Future<Result<List<FolderItem>?>> fetchItems(String folderId, {required String userId, int? limit}) async =>
      Result.success(const <FolderItem>[]);

  @override
  Future<Result<void>> organize(
    FolderEntity folder, {
    required String userId,
    List<FolderSection>? sections,
    Map<String, String?> moves = const <String, String?>{},
  }) async => Result.success<void>(null);

  @override
  Future<Result<Set<String>>> foldersContaining(List<String> folderIds, String itemKey) async =>
      Result.success(<String>{});

  @override
  Future<Result<void>> createFolder(FolderEntity folder, {FavouriteWallEntity? firstWall}) async =>
      Result.success<void>(null);

  @override
  Future<Result<void>> renameFolder(FolderEntity folder) async => Result.success<void>(null);

  @override
  Future<Result<void>> deleteFolder(String folderId, {required String userId, bool Function()? isCancelled}) async =>
      Result.success<void>(null);

  @override
  Future<Result<void>> addItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async =>
      Result.success<void>(null);

  @override
  Future<Result<void>> removeItem(FolderEntity folder, FavouriteWallEntity wall, {required String userId}) async =>
      Result.success<void>(null);
}

class _NoPublicFolders extends Fake implements PublicFoldersRepository {}

FolderEntity _folder(String id, String name, {String ownerId = 'u1'}) => FolderEntity(
  id: id,
  ownerId: ownerId,
  name: name,
  createdAt: DateTime.utc(2026, 10),
  updatedAt: DateTime.utc(2026, 10),
  itemCount: 2,
  covers: const <String>[],
);

void main() {
  late Future<bool> Function(BuildContext) previousSignIn;

  setUp(() {
    previousSignIn = signedInActionSignIn;
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  tearDown(() {
    signedInActionSignIn = previousSignIn;
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a guest who signs in from pickFolder loads their folders and returns the picked folder', (tester) async {
    signedInActionSignIn = (_) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'u1'
        ..loggedIn = true;
      return true;
    };
    final FolderEntity target = _folder('calm', 'Calm');
    final _FakeFoldersRepository repo = _FakeFoldersRepository(<String, List<FolderEntity>>{
      'u1': <FolderEntity>[target],
    });
    final FoldersBloc bloc = FoldersBloc(repo, _NoPublicFolders());
    addTearDown(bloc.close);

    late Future<FolderEntity?> pickedFuture;
    await tester.pumpWidget(
      BlocProvider<FoldersBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => pickedFuture = pickFolder(context, null), child: const Text('open')),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('Sign in to use folders'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Sign in'));
    await settle(tester);

    expect(repo.fetchedUsers, <String>['u1']);
    expect(find.text('Calm'), findsOneWidget);

    await tester.tap(find.text('Calm'));
    await settle(tester);

    expect(await pickedFuture, target);
  });

  testWidgets('pickFolder returns null if the signed-in account switches while the sheet is open', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u1'
      ..loggedIn = true;
    final FolderEntity target = _folder('calm', 'Calm');
    final _FakeFoldersRepository repo = _FakeFoldersRepository(<String, List<FolderEntity>>{
      'u1': <FolderEntity>[target],
    });
    final FoldersBloc bloc = FoldersBloc(repo, _NoPublicFolders());
    addTearDown(bloc.close);

    late Future<FolderEntity?> pickedFuture;
    await tester.pumpWidget(
      BlocProvider<FoldersBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => pickedFuture = pickFolder(context, null), child: const Text('open')),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('Calm'), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u2'
      ..loggedIn = true;
    await tester.tap(find.text('Calm'));
    await settle(tester);

    expect(await pickedFuture, isNull);
  });
}
