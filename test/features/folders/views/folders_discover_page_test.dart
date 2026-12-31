import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_walls_repository.dart';
import 'package:Prism/features/folders/biz/folder_discover_cubit.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/domain/section_suggester.dart';
import 'package:Prism/features/folders/views/pages/folders_discover_page.dart';
import 'package:Prism/features/folders/views/widgets/discover_folders.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_user_block_repository.dart';
import 'package:prism_design/prism_design.dart';

class _FakePublicFolders extends Fake implements PublicFoldersRepository {
  FolderDiscoverLists discover = FolderDiscoverLists.empty;
  Completer<Result<FolderDiscoverLists>>? pendingDiscover;
  Completer<void>? followGate;
  Set<String> followedIds = <String>{};
  final List<({String id, bool following})> followCalls = <({String id, bool following})>[];

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => pendingDiscover?.future ?? Result.success(discover);

  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(followedIds);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {}

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async {
    followCalls.add((id: folderId, following: following));
    await followGate?.future;
    return Result.success<void>(null);
  }
}

class _FakeFavourites extends Fake implements FavouriteWallsRepository {
  @override
  Future<Result<List<FavouriteWallEntity>>> fetchFavourites({required String userId}) async =>
      Result.success(<FavouriteWallEntity>[]);
}

class _FakeFirestore extends Fake implements FirestoreClient {}

class _SignedInFirebase extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final List<CoreInitializeResponse> apps = await super.initializeCore();
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = <String, Object?>{
      'APP_CURRENT_USER': <Object?>[
        <Object?>['me', null, null, null, null, false, true, null, null, null, null, null],
        <Object?>[],
      ],
    };
    return apps;
  }
}

const DiscoverFolder _trendingFolder = DiscoverFolder(
  id: 'trend-1',
  ownerId: 'owner-a',
  name: 'Ocean Walls',
  itemCount: 12,
  ownerName: 'Ana',
);

const DiscoverFolder _newFolder = DiscoverFolder(
  id: 'new-1',
  ownerId: 'owner-b',
  name: 'Fresh Finds',
  itemCount: 9,
  ownerName: 'Ben',
);

Future<void> _pumpPage(WidgetTester tester, {double textScale = 1}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: kLightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const FoldersDiscoverPage(),
    ),
  );
  // The page loads from the fake repository. Pump fixed frames rather than settle.
  for (int i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late _FakePublicFolders folders;
  late FakeAppAnalytics analytics;

  void registerCubit({FolderDiscoverLists? discover, bool signedIn = true}) {
    folders.discover = discover ?? FolderDiscoverLists.empty;
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'me'
      ..loggedIn = signedIn;
    final FolderDiscoverCubit cubit = FolderDiscoverCubit(
      folders,
      _FakeFavourites(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
      _FakeFirestore(),
      saveTraits: (_) async => <WallTraits>[],
    );
    getIt.registerFactory<FolderDiscoverCubit>(() => cubit);
  }

  setUp(() {
    folders = _FakePublicFolders();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(() async {
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
  });

  testWidgets('shows the three tabs and the trending folder with its owner and wall count', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));

    await _pumpPage(tester);

    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Like your saves'), findsOneWidget);
    expect(find.text('Ocean Walls'), findsOneWidget);
    expect(find.text('By Ana'), findsOneWidget);
    expect(find.text('12 wallpapers'), findsOneWidget);
  });

  testWidgets('tapping New shows the new folders', (tester) async {
    registerCubit(
      discover: const FolderDiscoverLists(
        trending: <DiscoverFolder>[_trendingFolder],
        fresh: <DiscoverFolder>[_newFolder],
      ),
    );
    await _pumpPage(tester);

    await tester.tap(find.text('New'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Fresh Finds'), findsOneWidget);
    expect(find.text('Ocean Walls'), findsNothing);
  });

  testWidgets('an empty New tab shows the empty state', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    await _pumpPage(tester);

    await tester.tap(find.text('New'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('No new folders this week'), findsOneWidget);
  });

  testWidgets('an empty Trending tab shows the empty state', (tester) async {
    registerCubit();
    await _pumpPage(tester);

    expect(find.text('No trending folders yet'), findsOneWidget);
  });

  testWidgets('Like your saves with no matching saves shows the empty state', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    await _pumpPage(tester);

    await tester.tap(find.text('Like your saves'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Nothing like your saves yet'), findsOneWidget);
  });

  testWidgets('tapping Follow calls setFollowing and the button then reads Following', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    await _pumpPage(tester);

    await tester.tap(find.text('Follow'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(folders.followCalls, <({String id, bool following})>[(id: 'trend-1', following: true)]);
    expect(find.text('Following'), findsOneWidget);
  });

  testWidgets('a second tap while the follow is saving is not tracked', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    folders.followGate = Completer<void>();
    await _pumpPage(tester);
    await tester.tap(find.text('Follow'));
    // Before the button redraws, then after.
    await tester.tap(find.text('Follow'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Following'));
    await tester.pump(const Duration(milliseconds: 100));
    folders.followGate!.complete();
    await tester.pump(const Duration(milliseconds: 100));

    expect(folders.followCalls, hasLength(1));
    expect(analytics.events.map((e) => e.eventName).where((n) => n == 'folder_discover_followed'), hasLength(1));
    expect(analytics.events.map((e) => e.toWireParameters()['action']), isNot(contains('unfollowed')));
  });

  testWidgets('a guest sees the trending folders', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);

    await _pumpPage(tester);

    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Like your saves'), findsOneWidget);
    expect(find.text('Ocean Walls'), findsOneWidget);
    expect(find.text('By Ana'), findsOneWidget);
    expect(find.text('12 wallpapers'), findsOneWidget);
  });

  testWidgets('a guest who cancels sign-in on Follow does not follow', (tester) async {
    final original = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = original);
    var prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      return false;
    };
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);
    await _pumpPage(tester);

    await tester.tap(find.text('Follow'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(prompts, 1);
    expect(folders.followCalls, isEmpty);
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('a guest who signs in on Follow follows the folder', (tester) async {
    final original = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = original);
    var prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'me'
        ..loggedIn = true;
      return true;
    };
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);
    await _pumpPage(tester);

    await tester.tap(find.text('Follow'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(prompts, 1);
    expect(folders.followCalls, <({String id, bool following})>[(id: 'trend-1', following: true)]);
    expect(find.text('Following'), findsOneWidget);
  });

  testWidgets('a guest who signs in to an account that already follows is not tracked as a new follow', (tester) async {
    final original = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = original);
    signedInActionSignIn = (_) async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'me'
        ..loggedIn = true;
      return true;
    };
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);
    folders.followedIds = <String>{'trend-1'};
    await _pumpPage(tester);

    await tester.tap(find.text('Follow'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(analytics.events.map((e) => e.eventName), isNot(contains('folder_discover_followed')));
  });

  testWidgets('the card menu shows Report folder without submitting a report', (tester) async {
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    await _pumpPage(tester);

    await tester.tap(find.byTooltip('More options'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Report folder'), findsOneWidget);
  });

  testWidgets('guest report continues when signing in replaces its discover card with a skeleton', (tester) async {
    final previousSignIn = signedInActionSignIn;
    final Completer<bool> signIn = Completer<bool>();
    int prompts = 0;
    signedInActionSignIn = (_) {
      prompts++;
      return signIn.future;
    };
    addTearDown(() => signedInActionSignIn = previousSignIn);
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);
    final FolderDiscoverCubit cubit = getIt<FolderDiscoverCubit>();
    await _pumpPage(tester);
    await tester.tap(find.byTooltip('More options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Report folder'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(prompts, 1);

    final Completer<Result<FolderDiscoverLists>> baseline = Completer<Result<FolderDiscoverLists>>();
    folders.pendingDiscover = baseline;
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'me'
      ..loggedIn = true;
    await tester.runAsync(() async {
      TestFirebaseCoreHostApi.setUp(_SignedInFirebase());
      await Firebase.initializeApp();
    });
    expect(FirebaseAuth.instance.currentUser?.uid, 'me');
    final Future<void> reload = cubit.load();
    await tester.pump();
    expect(find.byType(DiscoverFolderCard), findsNothing);
    signIn.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ContentReportSheetBody), findsOneWidget);
    baseline.complete(Result.success(folders.discover));
    await reload;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a guest canceling Report sign-in stays on Discover without opening the report sheet', (tester) async {
    final previousSignIn = signedInActionSignIn;
    int prompts = 0;
    signedInActionSignIn = (_) async {
      prompts++;
      return false;
    };
    addTearDown(() => signedInActionSignIn = previousSignIn);
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]), signedIn: false);
    await _pumpPage(tester);
    await tester.tap(find.byTooltip('More options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Report folder'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(prompts, 1);
    expect(find.byType(ContentReportSheetBody), findsNothing);
    expect(find.text('Ocean Walls'), findsOneWidget);
    expect(folders.followCalls, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('large text keeps the card without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));

    await _pumpPage(tester, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text('Ocean Walls'), findsOneWidget);
    // The menu moves under Follow, so "Following" keeps the whole card width.
    final Rect follow = tester.getRect(find.text('Follow'));
    final Rect menu = tester.getRect(find.byIcon(PrismIcons.moreHoriz));
    expect(menu.top, greaterThan(follow.bottom));
  });

  testWidgets('the Follow button has a semantics label with the folder name', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    registerCubit(discover: const FolderDiscoverLists(trending: <DiscoverFolder>[_trendingFolder]));
    await _pumpPage(tester);

    expect(find.bySemanticsLabel('Follow Ocean Walls'), findsOneWidget);

    handle.dispose();
  });
}
