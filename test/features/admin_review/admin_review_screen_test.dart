import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/views/pages/admin_review_screen.dart';
import 'package:Prism/features/admin_review/views/widgets/report_cards.dart';
import 'package:Prism/features/admin_review/views/widgets/desktop_submission_card.dart';
import 'package:Prism/features/admin_review/views/widgets/moderation_bits.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/wall_comments/data/wall_comments_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../setups/setup_fixtures.dart';
import 'fake_desktop_submissions.dart';

class _FakeAdminReviewRepository extends AdminModerationRepository {
  _FakeAdminReviewRepository()
    : super.withCaller(FakeFirestoreClient(), (_, _) async => <String, Object?>{'contexts': <String, Object?>{}});

  final FirestoreDocument wall = const FirestoreDocument('wall-1', <String, dynamic>{
    'by': 'Creator',
    'email': 'creator@example.com',
    'review': false,
  });
  int wallStreamCalls = 0;
  int reportStreamCalls = 0;
  int requestTextCalls = 0;
  int approvals = 0;
  int rejections = 0;
  final List<String> reserved = <String>[];
  final List<String> unreserved = <String>[];
  final List<String> reviewedReports = <String>[];
  String? lastRejectReason;
  bool failFirstWallStream = false;
  Stream<List<FirestoreDocument>>? reportsStream;
  Stream<List<FirestoreDocument>>? wallsStream;
  List<Stream<List<FirestoreDocument>>>? wallsStreamSequence;
  List<FirestoreDocument>? wallsList;
  List<FirestoreDocument>? reportsList;
  Future<void> Function()? approveAction;
  Future<void> Function()? rejectAction;
  Future<void> Function()? reserveAction;
  Future<void> Function()? markReviewedAction;
  Future<void> Function()? hideFolderAction;
  bool wallWasRemoved = true;
  bool approveReturnsScheduled = false;
  int rejectWithKnownDataCalls = 0;
  final List<String> rejectedReportTargets = [];
  bool failFirstRequestText = false;
  final Map<String, String> requestTexts = <String, String>{};
  final Map<String, Completer<String?>> requestTextCompleters = <String, Completer<String?>>{};

  @override
  Future<String?> requestText(String requestId) async {
    requestTextCalls++;
    if (failFirstRequestText && requestTextCalls == 1) throw StateError('offline');
    final Completer<String?>? completer = requestTextCompleters[requestId];
    if (completer != null) return completer.future;
    return requestTexts[requestId];
  }

  @override
  Stream<List<FirestoreDocument>> watchPendingWalls() {
    wallStreamCalls++;
    if (wallsStreamSequence != null) return wallsStreamSequence![wallStreamCalls - 1];
    if (wallsStream != null) return wallsStream!;
    if (wallsList != null) return Stream<List<FirestoreDocument>>.value(wallsList!);
    if (failFirstWallStream && wallStreamCalls == 1) {
      return Stream<List<FirestoreDocument>>.error(StateError('offline'));
    }
    return Stream<List<FirestoreDocument>>.value(<FirestoreDocument>[wall]);
  }

  @override
  Stream<List<FirestoreDocument>> watchOpenContentReports() {
    reportStreamCalls++;
    return reportsStream ?? Stream<List<FirestoreDocument>>.value(reportsList ?? const <FirestoreDocument>[]);
  }

  @override
  Future<bool> approveWall(
    FirestoreDocument wall, {
    List<String>? collections,
    bool? streakExclusive,
    int? streakShopCoinCost,
  }) async {
    approvals++;
    await approveAction?.call();
    return approveReturnsScheduled;
  }

  @override
  Future<void> rejectWall(FirestoreDocument wall, {required String reason}) async {
    rejections++;
    lastRejectReason = reason;
    await rejectAction?.call();
  }

  @override
  Future<void> reserveWallForDrop(FirestoreDocument wall) async {
    reserved.add(wall.id);
    await reserveAction?.call();
  }

  @override
  Future<void> undoReserveWallForDrop(FirestoreDocument wall) async {
    unreserved.add(wall.id);
    await reserveAction?.call();
  }

  @override
  Future<bool> rejectWallByFirestoreDocumentId(String wallDocId, {required String reason}) async {
    rejectedReportTargets.add(wallDocId);
    await rejectAction?.call();
    return wallWasRemoved;
  }

  @override
  Future<bool> rejectWallByDocIdWithKnownData(
    String wallDocId, {
    required String reason,
    Map<String, dynamic>? knownWallData,
  }) async {
    rejectWithKnownDataCalls++;
    await rejectAction?.call();
    return wallWasRemoved;
  }

  @override
  Future<void> setFolderDiscoveryHidden(String folderId, {required bool hidden}) async {
    await hideFolderAction?.call();
  }

  @override
  Future<void> markContentReportReviewed(String reportDocId, {String? resolution}) async {
    await markReviewedAction?.call();
    reviewedReports.add(reportDocId);
  }
}

class _FakeEditorsChoiceRepository implements EditorsChoiceRepository {
  Future<void> Function(String wallDocId, bool picked)? onSetPick;

  @override
  Stream<void> watchPickChanges() => const Stream<void>.empty();

  @override
  Future<List<PrismWallpaper>> fetchPicks({required int limit}) async => const <PrismWallpaper>[];

  @override
  Future<void> setPick({required String wallDocId, required bool picked}) async {
    await onSetPick?.call(wallDocId, picked);
  }
}

class _GatedDesktopRepository extends FakeDesktopSubmissionRepository {
  _GatedDesktopRepository({super.submissions, required this.gate});

  final Completer<void> gate;

  @override
  Future<void> review({required String submissionId, required bool approve, String? reason, String? reasonCode}) async {
    reviews.add((submissionId: submissionId, approve: approve, reason: reason, reasonCode: reasonCode));
    await gate.future;
    if (reviewError != null) throw reviewError!;
  }
}

class _RecordingFirestoreClient extends FakeFirestoreClient {
  final List<String> requestedWallIds = <String>[];

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async {
    requestedWallIds.add(id);
    return map(<String, dynamic>{'wallpaper_thumb': 'https://example.com/$id.png'}, id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late PrismUsersV2 originalUser;
  late _RecordingFirestoreClient firestore;

  Widget app(Widget home, {MediaQueryData? media}) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (BuildContext context, Widget? child) =>
        MediaQuery(data: (media ?? MediaQuery.of(context)).copyWith(disableAnimations: true), child: child!),
    home: home,
  );

  Future<void> pumpReviewScreen(WidgetTester tester, _FakeAdminReviewRepository repository) async {
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.pumpAndSettle();
  }

  List<String> mockToasts(WidgetTester tester) {
    final List<String> messages = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
      if (call.method == 'showToast' && call.arguments is Map) {
        final Object? msg = (call.arguments as Map<Object?, Object?>)['msg'];
        if (msg is String) messages.add(msg);
      }
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    return messages;
  }

  setUpAll(() {
    firestore = _RecordingFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
  });

  tearDownAll(() => getIt.unregister<FirestoreClient>());

  setUp(() {
    originalUser = app_state.prismUser;
    final PrismUsersV2 adminUser = app_constants.createGuestPrismUser()
      ..email = app_constants.adminEmails.first
      ..loggedIn = true;
    app_state.prismUser = adminUser;
    // Setups are on for every admin. Only the tests of that tab need its repository.
    SetupsConfig.debugOverride = false;
  });
  tearDown(() => SetupsConfig.debugOverride = null);

  tearDown(() {
    app_state.prismUser = originalUser;
  });

  testWidgets('the Setups tab shows a waiting setup, approves it and sends a reason with a rejection', (tester) async {
    SetupsConfig.debugOverride = true;
    mockToasts(tester);
    final _FakeSetupsRepository setups = _FakeSetupsRepository();
    await tester.pumpWidget(
      app(
        AdminReviewScreen(
          repository: _FakeAdminReviewRepository(),
          desktopRepository: FakeDesktopSubmissionRepository(),
          setupsRepository: setups,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Setups'));
    await tester.tap(find.text('Setups'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Night Harvest'), findsOneWidget);
    expect(find.text('KWGT, Clock'), findsOneWidget);

    await tester.ensureVisible(find.text('Approve'));
    await tester.pump();
    await tester.tap(find.text('Approve'));
    await tester.pump();
    expect(setups.reviews, <(String, String?)>[('s1', null)]);

    await tester.tap(find.text('Reject'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), 'Blur your calendar.');
    await tester.pump();
    await tester.tap(find.text('Reject').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(setups.reviews.last, ('s1', 'Blur your calendar.'));
  });

  testWidgets('the Desktop tab counts queued desktop versions and opens their card', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await tester.pumpWidget(
      app(
        AdminReviewScreen(
          repository: repository,
          desktopRepository: FakeDesktopSubmissionRepository(submissions: <DesktopSubmission>[desktopSubmission()]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Desktop (1)'), findsOneWidget);
    await tester.tap(find.text('Desktop (1)'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopSubmissionCard), findsOneWidget);
  });

  testWidgets('shows a skeleton while the pending list loads', (WidgetTester tester) async {
    final StreamController<List<FirestoreDocument>> walls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(walls.close);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()..wallsStream = walls.stream;
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.pump();

    expect(find.byType(PrismSkeleton), findsOneWidget);
    expect(find.byType(PrismSpinner), findsNothing);
    expect(find.text('Walls'), findsOneWidget);
    expect(find.text('Admin moderation'), findsOneWidget);
  });

  testWidgets('shows Glint and a message when nothing is waiting', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()..wallsList = const <FirestoreDocument>[];
    await pumpReviewScreen(tester, repository);

    expect(find.byType(GlintState), findsOneWidget);
    expect(find.text('Nothing to review'), findsOneWidget);
    expect(find.text('Walls (0)'), findsOneWidget);
  });

  testWidgets('shows stream failure with a retry that reloads the pending list', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()..failFirstWallStream = true;
    await pumpReviewScreen(tester, repository);

    expect(find.text('Could not load pending wallpapers.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(repository.wallStreamCalls, 2);
    expect(find.text('wall-1'), findsOneWidget);
  });

  testWidgets('shares each of the 3 review streams once across counts and tabs', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    final FakeDesktopSubmissionRepository desktop = FakeDesktopSubmissionRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
    );
    await tester.pumpWidget(app(AdminReviewScreen(repository: repository, desktopRepository: desktop)));
    await tester.pumpAndSettle();

    expect(find.text('Walls (1)'), findsOneWidget);
    expect(find.text('Reports (0)'), findsOneWidget);
    expect(find.text('Desktop (1)'), findsOneWidget);

    await tester.tap(find.text('Reports (0)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desktop (1)'));
    await tester.pumpAndSettle();

    expect(repository.wallStreamCalls, 1);
    expect(repository.reportStreamCalls, 1);
    expect(desktop.queueStreamCalls, 1);
  });

  testWidgets('retrying the pending list retries a failed request-text read', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final StreamController<List<FirestoreDocument>> firstWalls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(firstWalls.close);
    final StreamController<List<FirestoreDocument>> retryWalls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(retryWalls.close);
    const FirestoreDocument requestWall = FirestoreDocument('wall-a', <String, dynamic>{
      'review': false,
      'requestId': 'r1',
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..failFirstRequestText = true
      ..requestTexts['r1'] = 'lofi capybara astronaut'
      ..wallsStreamSequence = <Stream<List<FirestoreDocument>>>[firstWalls.stream, retryWalls.stream];

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    firstWalls.add(const <FirestoreDocument>[requestWall]);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Fills request: Unknown'), findsOneWidget);
    expect(repository.requestTextCalls, 1);

    firstWalls.addError(StateError('offline'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Could not load pending wallpapers.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    retryWalls.add(const <FirestoreDocument>[requestWall]);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Fills request: lofi capybara astronaut'), findsOneWidget);
    expect(repository.requestTextCalls, 2);
    semantics.dispose();
  });

  testWidgets('a later pending-list emission retries a failed request-text read', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final StreamController<List<FirestoreDocument>> walls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(walls.close);
    const FirestoreDocument requestWall = FirestoreDocument('wall-a', <String, dynamic>{
      'review': false,
      'requestId': 'r1',
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..failFirstRequestText = true
      ..requestTexts['r1'] = 'lofi capybara astronaut'
      ..wallsStream = walls.stream;

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    walls.add(const <FirestoreDocument>[requestWall]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Fills request: Unknown'), findsOneWidget);
    expect(repository.requestTextCalls, 1);

    walls.add(const <FirestoreDocument>[
      requestWall,
      FirestoreDocument('wall-b', <String, dynamic>{'review': false}),
    ]);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Fills request: lofi capybara astronaut'), findsOneWidget);
    expect(repository.requestTextCalls, 2);
    semantics.dispose();
  });

  testWidgets('reuses a successful request-text read when the pending list rebuilds', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final StreamController<List<FirestoreDocument>> walls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(walls.close);
    const FirestoreDocument requestWall = FirestoreDocument('wall-a', <String, dynamic>{
      'review': false,
      'requestId': 'r1',
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..requestTexts['r1'] = 'lofi capybara astronaut'
      ..wallsStream = walls.stream;

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    walls.add(const <FirestoreDocument>[requestWall]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Fills request: lofi capybara astronaut'), findsOneWidget);

    walls.add(const <FirestoreDocument>[requestWall]);
    await tester.pumpAndSettle();

    expect(repository.requestTextCalls, 1);
    expect(find.bySemanticsLabel('Fills request: lofi capybara astronaut'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a changed request ID hides old text and ignores its delayed completion', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final StreamController<List<FirestoreDocument>> walls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(walls.close);
    final Completer<String?> oldRequest = Completer<String?>();
    final Completer<String?> newRequest = Completer<String?>();
    const FirestoreDocument oldWall = FirestoreDocument('wall-a', <String, dynamic>{
      'review': false,
      'requestId': 'r1',
    });
    const FirestoreDocument newWall = FirestoreDocument('wall-a', <String, dynamic>{
      'review': false,
      'requestId': 'r2',
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..requestTextCompleters['r1'] = oldRequest
      ..requestTextCompleters['r2'] = newRequest
      ..wallsStream = walls.stream;

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    walls.add(const <FirestoreDocument>[oldWall]);
    await tester.pump();
    walls.add(const <FirestoreDocument>[newWall]);
    await tester.pump();

    oldRequest.complete('stale request text');
    await tester.pump();
    expect(find.bySemanticsLabel('Fills request: stale request text'), findsNothing);
    expect(repository.requestTextCalls, 2);

    newRequest.complete('current request text');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Fills request: current request text'), findsOneWidget);
    expect(find.bySemanticsLabel('Fills request: stale request text'), findsNothing);
    semantics.dispose();
  });

  testWidgets('pending wallpaper card shows its creator details and both actions', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await pumpReviewScreen(tester, repository);

    expect(find.text('wall-1'), findsOneWidget);
    expect(find.text('Creator'), findsOneWidget);
    expect(find.text('creator@example.com'), findsOneWidget);
    expect(find.bySemanticsLabel('By: Creator'), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Approve'), findsOneWidget);
    expect(find.widgetWithText(ModerationDangerButton, 'Reject'), findsOneWidget);
    expect(find.byTooltip('View full wallpaper'), findsOneWidget);
    expect(find.byTooltip('Swipe review'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('pending wallpaper card shows the Depth Effect tier, or that it was not checked', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('wall-a', <String, dynamic>{
          'review': false,
          'depth': <String, dynamic>{'tier': 'menu'},
        }),
        FirestoreDocument('wall-b', <String, dynamic>{'review': false}),
      ];
    await pumpReviewScreen(tester, repository);

    expect(find.bySemanticsLabel('Depth: Menu'), findsOneWidget);
    expect(find.bySemanticsLabel('Depth: Not checked'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a wall that fills a request shows the request text from the request itself', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..requestTexts['r1'] = 'lofi capybara astronaut'
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('wall-a', <String, dynamic>{'review': false, 'requestId': 'r1'}),
        FirestoreDocument('wall-b', <String, dynamic>{'review': false, 'requestId': 'gone'}),
        FirestoreDocument('wall-c', <String, dynamic>{'review': false}),
      ];
    await pumpReviewScreen(tester, repository);

    expect(find.bySemanticsLabel('Fills request: lofi capybara astronaut'), findsOneWidget);
    expect(find.bySemanticsLabel('Fills request: Unknown'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Fills request')), findsNWidgets(2));
    semantics.dispose();
  });

  testWidgets('a pending wall offers Approve and pick', (WidgetTester tester) async {
    await pumpReviewScreen(tester, _FakeAdminReviewRepository());

    expect(find.widgetWithText(PrismButton, 'Approve and pick'), findsOneWidget);
  });

  testWidgets('a wall reserved for a Drop cannot be picked', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('studio-1', <String, dynamic>{'origin': 'studio', 'review': false, 'dropReserved': true}),
      ];
    await pumpReviewScreen(tester, repository);

    expect(find.widgetWithText(PrismButton, 'Approve and pick'), findsNothing);
    expect(find.widgetWithText(PrismButton, 'Approve'), findsOneWidget);
  });

  testWidgets('a community wall has no Reserve button', (WidgetTester tester) async {
    await pumpReviewScreen(tester, _FakeAdminReviewRepository());

    expect(find.widgetWithText(PrismButton, 'Reserve'), findsNothing);
  });

  testWidgets('Reserve sets a Studio wall aside for the next Drop', (WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('studio-1', <String, dynamic>{'origin': 'studio', 'review': false}),
      ];
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(PrismButton, 'Reserve'));
    await tester.pumpAndSettle();

    expect(repository.reserved, <String>['studio-1']);
    expect(repository.approvals, 0);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a reserved Studio wall says so and Unreserve undoes it', (WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('studio-1', <String, dynamic>{'origin': 'studio', 'review': false, 'dropReserved': true}),
      ];
    await pumpReviewScreen(tester, repository);

    expect(find.text('Reserved for the next Drop'), findsOneWidget);
    await tester.tap(find.widgetWithText(PrismButton, 'Unreserve'));
    await tester.pumpAndSettle();

    expect(repository.unreserved, <String>['studio-1']);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Studio wall actions fit a 320 logical-pixel screen at 2x text', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('studio-1', <String, dynamic>{'origin': 'studio', 'review': false}),
      ];
    await tester.pumpWidget(
      app(
        AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository()),
        media: const MediaQueryData(size: Size(320, 800), textScaler: TextScaler.linear(2)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reserve'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending wallpaper actions fit a 320 logical-pixel screen at 2x text', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await tester.pumpWidget(
      app(
        AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository()),
        media: const MediaQueryData(size: Size(320, 800), textScaler: TextScaler.linear(2)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wall report actions fit a 320 logical-pixel screen at 2x text', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..reportsList = const <FirestoreDocument>[
        FirestoreDocument('report-a', <String, dynamic>{
          'contentType': 'wall',
          'reason': 'Spam',
          'targetFirestoreDocId': 'wall-a',
          'reporterUid': 'reporter-a',
        }),
      ];
    await tester.pumpWidget(
      app(
        AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository()),
        media: const MediaQueryData(size: Size(320, 800), textScaler: TextScaler.linear(2)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Keep wallpaper'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wall report previews stay with their report after the stream reorders rows', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final StreamController<List<FirestoreDocument>> reports = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(reports.close);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()..reportsStream = reports.stream;
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.drag(find.byType(TabBarView), const Offset(-800, 0));
    await tester.pump(const Duration(milliseconds: 600));
    reports.add(const <FirestoreDocument>[
      FirestoreDocument('report-a', <String, dynamic>{
        'contentType': 'wall',
        'reason': 'copyright',
        'targetFirestoreDocId': 'wall-a',
      }),
      FirestoreDocument('report-b', <String, dynamic>{
        'contentType': 'wall',
        'reason': 'sexual',
        'targetFirestoreDocId': 'wall-b',
      }),
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Walls (1)'), findsOneWidget);
    expect(find.text('Reports (2)'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(firestore.requestedWallIds, containsAll(<String>['wall-a', 'wall-b']));

    void expectReportPreview(String reason, String wallId) {
      final Finder report = find.ancestor(of: find.text(wallId), matching: find.byType(PrismCard));
      expect(report, findsOneWidget, reason: 'report with reason $reason should target $wallId');
      expect(find.descendant(of: report, matching: find.text(reason)), findsOneWidget);
      final Finder preview = find.descendant(of: report, matching: find.byType(CachedNetworkImage));
      expect(preview, findsOneWidget);
      expect(tester.widget<CachedNetworkImage>(preview).imageUrl, 'https://example.com/$wallId.png');
    }

    expectReportPreview('Copyright / ownership', 'wall-a');
    expectReportPreview('Sexual or adult content', 'wall-b');

    reports.add(const <FirestoreDocument>[
      FirestoreDocument('report-b', <String, dynamic>{
        'contentType': 'wall',
        'reason': 'sexual',
        'targetFirestoreDocId': 'wall-b',
      }),
      FirestoreDocument('report-a', <String, dynamic>{
        'contentType': 'wall',
        'reason': 'copyright',
        'targetFirestoreDocId': 'wall-a',
      }),
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expectReportPreview('Copyright / ownership', 'wall-a');
    expectReportPreview('Sexual or adult content', 'wall-b');
    expect(firestore.requestedWallIds, containsAll(<String>['wall-a', 'wall-b']));
    expect(find.text('Keep wallpaper'), findsNWidgets(2));
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Send notification'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a report on something other than a wall offers Mark reviewed', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..reportsList = const <FirestoreDocument>[
        FirestoreDocument('report-u', <String, dynamic>{
          'contentType': 'user',
          'reason': 'Spam',
          'targetFirestoreDocId': 'user-1',
          'reporterUid': 'reporter-1',
        }),
      ];
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.drag(find.byType(TabBarView), const Offset(-800, 0));
    await tester.pumpAndSettle();

    expect(find.text('Spam or misleading'), findsOneWidget);
    expect(find.text('user report'), findsOneWidget);
    await tester.tap(find.text('Mark reviewed'));
    await tester.pumpAndSettle();
    expect(repository.reviewedReports, <String>['report-u']);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final bool fails in <bool>[false, true])
    testWidgets(
      'taking a setup down ${fails ? 'says that its report did not close' : 'closes its report'} after the card left the list',
      (tester) async {
        final List<String> messages = mockToasts(tester);
        final Completer<void> gate = Completer<void>();
        final _FakeSetupsRepository setups = _FakeSetupsRepository()..gate = gate.future;
        getIt.registerSingleton<SetupsRepository>(setups);
        addTearDown(() => getIt.unregister<SetupsRepository>());
        final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
        if (fails) repository.markReviewedAction = () async => throw StateError('offline');
        final ValueNotifier<bool> listed = ValueNotifier<bool>(true);
        addTearDown(listed.dispose);
        await tester.pumpWidget(
          app(
            Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: listed,
                builder: (_, bool show, _) => show
                    ? GenericReportCard(
                        report: const FirestoreDocument('report-s', <String, dynamic>{}),
                        contentType: 'homeSetup',
                        targetDocId: 's1',
                        reason: 'Spam',
                        reporterUid: 'reporter-1',
                        timeStr: '',
                        repository: repository,
                      )
                    : const SizedBox(),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Take down'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Blur your calendar.');
        await tester.pump();
        await tester.tap(find.text('Take down').last);
        await tester.pump();
        expect(setups.reviews, <(String, String?)>[('s1', 'Blur your calendar.')]);

        listed.value = false;
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();
        expect(repository.reviewedReports, fails ? isEmpty : <String>['report-s']);
        expect(messages, fails ? hasLength(1) : isEmpty);
        expect(find.byType(TextField), findsNothing, reason: 'the sheet closed, so it did not show a failure');
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      },
    );

  testWidgets('optimistic approval keeps the right wall hidden when an earlier row is removed', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final StreamController<List<FirestoreDocument>> walls = StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(walls.close);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()..wallsStream = walls.stream;
    final Completer<void> pendingApproval = Completer<void>();
    repository.approveAction = () => pendingApproval.future;
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.pump();
    walls.add(const <FirestoreDocument>[
      FirestoreDocument('wall-a', <String, dynamic>{'review': false}),
      FirestoreDocument('wall-b', <String, dynamic>{'review': false}),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Walls (2)'), findsOneWidget);
    expect(find.text('wall-b'), findsOneWidget);

    final Finder wallBCard = find.ancestor(of: find.text('wall-b'), matching: find.byType(PrismCard));
    await tester.tap(find.descendant(of: wallBCard, matching: find.text('Approve')));
    await tester.pump();

    // wall-b disappears immediately and badge decrements before the commit settles.
    expect(repository.approvals, 1);
    expect(find.text('wall-b'), findsNothing);
    expect(find.text('wall-a'), findsOneWidget);
    expect(find.text('Walls (1)'), findsOneWidget);

    // Removing wall-a from the live stream still keeps in-flight wall-b hidden.
    walls.add(const <FirestoreDocument>[
      FirestoreDocument('wall-b', <String, dynamic>{'review': false}),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('wall-b'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);

    pendingApproval.complete();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('approval hides the wall immediately and restores with an error toast on failure', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    final Completer<void> pendingApproval = Completer<void>();
    repository.approveAction = () => pendingApproval.future;
    await pumpReviewScreen(tester, repository);
    expect(find.text('Walls (1)'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pump();

    expect(repository.approvals, 1);
    expect(find.text('wall-1'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);
    expect(toastMessages, contains('Wallpaper approved'));

    pendingApproval.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    expect(find.text('wall-1'), findsOneWidget);
    expect(find.text('Walls (1)'), findsOneWidget);
    expect(toastMessages, contains('Approval failed. Check your connection, then try again.'));

    repository.approveAction = null;
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(repository.approvals, 2);
    expect(find.text('wall-1'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('scheduled wall approval patches release status and badge immediately and rolls back on failure', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final DateTime futureRelease = DateTime.now().toUtc().add(const Duration(days: 2));
    final Completer<void> pendingApproval = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = <FirestoreDocument>[
        FirestoreDocument('sched-1', <String, dynamic>{
          'review': false,
          'releaseAt': futureRelease,
          'origin': 'studio',
          'dropReserved': true,
        }),
      ]
      ..approveAction = () => pendingApproval.future;
    await pumpReviewScreen(tester, repository);

    expect(find.text('Walls (1)'), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Approve'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();

    // Stays visible (awaits release), badge decrements immediately, button flips to disabled Approved.
    expect(find.text('sched-1'), findsOneWidget);
    expect(find.text('Walls (0)'), findsOneWidget);
    expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Approved')).onPressed, isNull);
    expect(find.text('Reserved for the next Drop'), findsNothing);

    pendingApproval.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    // Rolled back cleanly: badge restores and Approve is enabled again.
    expect(find.text('Walls (1)'), findsOneWidget);
    expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Approve')).onPressed, isNotNull);
    expect(find.text('Reserved for the next Drop'), findsOneWidget);
    expect(toastMessages, contains('Approval failed. Check your connection, then try again.'));
    await tester.pump(const Duration(seconds: 2));
  });

  for (final bool scheduled in <bool>[true, false]) {
    testWidgets('approving a timed wall tracks ${scheduled ? 'scheduled' : 'live'} from the reply', (tester) async {
      mockToasts(tester);
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      // Drops what earlier tests tracked before a recorder was attached.
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
        ..wallsList = <FirestoreDocument>[
          FirestoreDocument('sched-1', <String, dynamic>{
            'review': false,
            'releaseAt': DateTime.now().toUtc().add(const Duration(days: 2)),
          }),
        ]
        ..approveReturnsScheduled = scheduled;
      await pumpReviewScreen(tester, repository);
      await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
      await tester.pumpAndSettle();

      expect(
        analytics.events.map((e) => e.toWireParameters()).where((p) => p['action'] == 'wall_approved').single['detail'],
        scheduled ? 'scheduled' : 'live',
      );
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('Approve and pick hides immediately and keeps wall hidden if pick is not eligible', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final _FakeEditorsChoiceRepository pickRepo = _FakeEditorsChoiceRepository()
      ..onSetPick = (_, _) async => throw const EditorsChoiceNotEligible();
    getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(pickRepo));
    addTearDown(() => getIt.unregister<EditorsChoiceCubit>());

    final Completer<void> pendingApproval = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..approveAction = () => pendingApproval.future;
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve and pick'));
    await tester.pump();

    expect(find.text('wall-1'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);
    expect(repository.approvals, 1);

    pendingApproval.complete();
    await tester.pumpAndSettle();

    // Wall stays hidden because approval succeeded; follow-up toast explains pick can happen later.
    expect(find.text('wall-1'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);
    expect(toastMessages, contains("Approved. Add it to Editors' Choice from its page once its original is ready."));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('rejection validates empty reason, closes immediately, and restores wall on failure', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    final Completer<void> pendingRejection = Completer<void>();
    repository.rejectAction = () => pendingRejection.future;
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(find.byType(PrismSheetBody), findsOneWidget);
    expect(find.text('Low resolution'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason before rejecting this item.'), findsOneWidget);
    expect(repository.rejections, 0);

    await tester.enterText(find.byType(TextField), 'Contains copied artwork');
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();

    // Sheet closed and wall hidden immediately while rejection commit is still in flight.
    expect(find.byType(PrismSheetBody), findsNothing);
    expect(find.text('wall-1'), findsNothing);
    expect(find.text('Walls (0)'), findsOneWidget);
    expect(repository.rejections, 1);
    expect(toastMessages, contains('Wallpaper rejected'));

    pendingRejection.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    // Wall restored and error toast displayed on commit failure.
    expect(find.text('wall-1'), findsOneWidget);
    expect(find.text('Walls (1)'), findsOneWidget);
    expect(toastMessages, contains('Could not save this decision. Your reason is still here. Try again.'));
    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Contains copied artwork');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Reserve flips immediately and rolls back with an error toast on failure', (WidgetTester tester) async {
    final List<String> toastMessages = mockToasts(tester);
    final Completer<void> pendingReserve = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('studio-1', <String, dynamic>{'origin': 'studio', 'review': false}),
      ]
      ..reserveAction = () => pendingReserve.future;
    await pumpReviewScreen(tester, repository);

    expect(find.widgetWithText(PrismButton, 'Reserve'), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Approve and pick'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Reserve'));
    await tester.pump();

    expect(find.widgetWithText(PrismButton, 'Unreserve'), findsOneWidget);
    expect(find.text('Reserved for the next Drop'), findsOneWidget);
    expect(find.widgetWithText(PrismButton, 'Approve and pick'), findsNothing);
    expect(toastMessages, contains('Reserved for the next Drop'));

    pendingReserve.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(PrismButton, 'Reserve'), findsOneWidget);
    expect(find.text('Reserved for the next Drop'), findsNothing);
    expect(find.widgetWithText(PrismButton, 'Approve and pick'), findsOneWidget);
    expect(toastMessages, contains('Could not update the Drop reserve. Try again.'));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('wall report Keep and Remove hide immediately, update Reports badge, and roll back on failure', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    final Completer<void> pendingKeep = Completer<void>();
    final Completer<void> pendingRemove = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..reportsList = const <FirestoreDocument>[
        FirestoreDocument('report-keep', <String, dynamic>{
          'contentType': 'wall',
          'reason': 'spam',
          'targetFirestoreDocId': 'wall-keep',
        }),
        FirestoreDocument('report-remove', <String, dynamic>{
          'contentType': 'wall',
          'reason': 'copyright',
          'targetFirestoreDocId': 'wall-remove',
        }),
      ];
    repository.markReviewedAction = () => pendingKeep.future;
    repository.rejectAction = () => pendingRemove.future;
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.text('Reports (2)'));
    await tester.pumpAndSettle();
    expect(find.text('wall-keep'), findsOneWidget);
    expect(find.text('wall-remove'), findsOneWidget);

    // Keep first report: hides immediately and badge decrements to Reports (1).
    final Finder keepCard = find.ancestor(of: find.text('wall-keep'), matching: find.byType(PrismCard));
    await tester.tap(find.descendant(of: keepCard, matching: find.text('Keep wallpaper')));
    await tester.pump();

    expect(find.text('wall-keep'), findsNothing);
    expect(find.text('Reports (1)'), findsOneWidget);

    // Remove second report: sheet closes immediately, report hides, badge drops to Reports (0).
    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Remove'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Copyright violation');
    await tester.tap(find.widgetWithText(PrismButton, 'Remove wallpaper'));
    await tester.pumpAndSettle();

    expect(find.byType(PrismSheetBody), findsNothing);
    expect(find.text('wall-remove'), findsNothing);
    expect(find.text('Reports (0)'), findsOneWidget);
    expect(repository.rejectedReportTargets, ['wall-remove']);
    expect(repository.rejectWithKnownDataCalls, 0);

    // Fail both commits: both cards restore and badge returns to Reports (2).
    pendingKeep.completeError(StateError('offline'));
    pendingRemove.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    expect(find.text('wall-keep'), findsOneWidget);
    expect(find.text('wall-remove'), findsOneWidget);
    expect(find.text('Reports (2)'), findsOneWidget);
    expect(toastMessages, contains('Could not dismiss the report. Try again.'));
    expect(toastMessages, contains('Could not save this decision. Your reason is still here. Try again.'));

    final Finder restoredCard = find.ancestor(of: find.text('wall-remove'), matching: find.byType(PrismCard));
    final Finder removeAgain = find.descendant(
      of: restoredCard,
      matching: find.widgetWithText(ModerationDangerButton, 'Remove'),
    );
    Future<void> reopenRemoval() async {
      await tester.ensureVisible(removeAgain);
      await tester.pumpAndSettle();
      await tester.tap(removeAgain);
      await tester.pumpAndSettle();
    }

    final Finder reasonField = find.byType(TextField);
    final Finder copyrightChip = find.widgetWithText(PrismChip, 'Copyright');
    await reopenRemoval();
    expect(tester.widget<TextField>(reasonField).controller!.text, 'Copyright violation');

    final retry = Completer<void>();
    repository.rejectAction = () => retry.future;
    await tester.tap(copyrightChip);
    await tester.pump();
    final String preset = tester.widget<TextField>(reasonField).controller!.text;
    await tester.tap(find.widgetWithText(PrismButton, 'Remove wallpaper'));
    await tester.pumpAndSettle();
    retry.completeError(StateError('still offline'));
    await tester.pumpAndSettle();

    await reopenRemoval();
    expect(tester.widget<TextField>(reasonField).controller!.text, preset);
    expect(tester.widget<PrismChip>(copyrightChip).selected, isTrue);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('reports an already-gone wallpaper when a visible preview disappears before removal', (tester) async {
    final toasts = mockToasts(tester);
    final removing = Completer<void>();
    final marking = Completer<void>();
    final repository = _FakeAdminReviewRepository()
      ..reportsList = const [
        FirestoreDocument('report-remove', {
          'contentType': 'wall',
          'reason': 'copyright',
          'targetFirestoreDocId': 'wall-remove',
        }),
      ]
      ..rejectAction = (() => removing.future)
      ..markReviewedAction = (() => marking.future)
      ..wallWasRemoved = false;
    await pumpReviewScreen(tester, repository);
    await tester.tap(find.text('Reports (1)'));
    await tester.pumpAndSettle();
    expect(find.text('wall-remove'), findsOneWidget);
    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Remove'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Copyright');
    await tester.tap(find.widgetWithText(PrismButton, 'Remove wallpaper'));
    await tester.pumpAndSettle();
    expect(find.text('Reports (0)'), findsOneWidget);
    expect(toasts, isEmpty);
    removing.complete();
    await tester.pump();
    expect(toasts, isEmpty);
    marking.complete();
    await tester.pumpAndSettle();
    expect(toasts, ['Wallpaper was already gone. Report closed.']);
    expect(repository.reviewedReports, ['report-remove']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('comment, folder, and generic report cards hide immediately and roll back on failure', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Completer<Object?> commentGate = Completer<Object?>();
    getIt.registerSingleton<WallCommentsRepository>(
      WallCommentsRepository.withCaller(firestore, (_, _) => commentGate.future),
    );
    addTearDown(() => getIt.unregister<WallCommentsRepository>());

    final Completer<void> folderGate = Completer<void>();
    final Completer<void> genericGate = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..reportsList = const <FirestoreDocument>[
        FirestoreDocument('report-c', <String, dynamic>{
          'contentType': 'comment',
          'reason': 'spam',
          'targetFirestoreDocId': 'w1:c1',
        }),
        FirestoreDocument('report-f', <String, dynamic>{
          'contentType': 'folder',
          'reason': 'spam',
          'targetFirestoreDocId': 'folder-1',
        }),
        FirestoreDocument('report-g', <String, dynamic>{
          'contentType': 'user',
          'reason': 'spam',
          'targetFirestoreDocId': 'user-1',
        }),
      ];
    repository.hideFolderAction = () => folderGate.future;
    repository.markReviewedAction = () => genericGate.future;

    await pumpReviewScreen(tester, repository);
    await tester.tap(find.text('Reports (3)'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep comment'));
    await tester.pump();
    expect(find.text('Reports (2)'), findsOneWidget);

    await tester.tap(find.text('Hide from discovery'));
    await tester.pump();
    expect(find.text('Reports (1)'), findsOneWidget);

    await tester.tap(find.text('Mark reviewed'));
    await tester.pump();
    expect(find.text('Reports (0)'), findsOneWidget);

    commentGate.completeError(StateError('offline'));
    folderGate.completeError(StateError('offline'));
    genericGate.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    expect(find.text('Reports (3)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Desktop tab badge decrements immediately on approve and restores on failure', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository desktopRepo = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
      gate: gate,
    )..reviewError = Exception('network');
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: _FakeAdminReviewRepository(), desktopRepository: desktopRepo)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Desktop (1)'), findsOneWidget);
    await tester.tap(find.text('Desktop (1)'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();

    expect(find.text('Desktop (0)'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Desktop (1)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a reason chip fills the rejection text that the creator will read', (WidgetTester tester) async {
    messenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watermark'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'The image has a watermark. Upload a version without it.',
    );

    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();

    expect(repository.lastRejectReason, 'The image has a watermark. Upload a version without it.');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the Other chip clears the reason text', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blurry'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'The image is blurry or heavily compressed. Upload a sharper version.',
    );

    await tester.tap(find.text('Other'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('a successful wallpaper rejection uses success outcome feedback', (WidgetTester tester) async {
    final List<Object?> hapticTypes = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') hapticTypes.add(call.arguments);
      return null;
    });
    messenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Copied artwork');
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();

    expect(repository.rejections, 1);
    expect(hapticTypes, contains('HapticFeedbackType.successNotification'));
    expect(hapticTypes, isNot(contains('HapticFeedbackType.errorNotification')));
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('closing a report for an already-missing wall uses success outcome feedback', (
    WidgetTester tester,
  ) async {
    final List<Object?> hapticTypes = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') hapticTypes.add(call.arguments);
      return null;
    });
    messenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
    });
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..reportsList = const <FirestoreDocument>[
        FirestoreDocument('report-a', <String, dynamic>{
          'contentType': 'wall',
          'reason': 'Copied work',
          'targetFirestoreDocId': 'wall-a',
        }),
      ]
      ..wallWasRemoved = false;
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Remove'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Already removed');
    await tester.tap(find.widgetWithText(PrismButton, 'Remove wallpaper'));
    await tester.pumpAndSettle();

    expect(repository.reviewedReports, <String>['report-a']);
    expect(hapticTypes, contains('HapticFeedbackType.successNotification'));
    expect(hapticTypes, isNot(contains('HapticFeedbackType.errorNotification')));
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a quick reason fills the reason field', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'This wallpaper is a duplicate of one that is already on Prism.',
    );
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();
    expect(repository.rejections, 1);
  });

  testWidgets('rejection sheet remains usable with a short viewport and keyboard insets', (WidgetTester tester) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository();
    tester.view.physicalSize = const Size(700, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      app(
        AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository()),
        media: const MediaQueryData(size: Size(700, 640), viewInsets: EdgeInsets.only(bottom: 300)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ModerationDangerButton, 'Reject'));
    await tester.pumpAndSettle();

    expect(find.text('Explain what needs to change'), findsOneWidget);
    expect(find.text('The creator will see this feedback.'), findsOneWidget);
    expect(find.byType(Scrollable), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  group('notifications tab', () {
    Future<void> openNotifications(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpReviewScreen(tester, _FakeAdminReviewRepository());
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
    }

    testWidgets('requires a title and a body before sending', (WidgetTester tester) async {
      await openNotifications(tester);

      await tester.tap(find.text('Send notification'));
      await tester.pumpAndSettle();

      expect(find.text('Title is required'), findsOneWidget);
      expect(find.text('Body is required'), findsOneWidget);
      expect(firestore.writes, isEmpty);
    });

    testWidgets('asks for a valid email when the audience is one user', (WidgetTester tester) async {
      await openNotifications(tester);

      await tester.enterText(find.widgetWithText(TextField, '').first, 'Hello');
      await tester.tap(find.text('Specific user (email)'));
      await tester.pumpAndSettle();
      expect(find.text('User email'), findsOneWidget);
      await tester.tap(find.text('Send notification'));
      await tester.pumpAndSettle();

      expect(find.text('Email is required'), findsOneWidget);
    });

    testWidgets('asks before sending to a whole group and sends nothing when cancelled', (WidgetTester tester) async {
      await openNotifications(tester);

      final List<Finder> fields = <Finder>[find.byType(TextField).at(0), find.byType(TextField).at(1)];
      await tester.enterText(fields[0], 'New wallpapers');
      await tester.enterText(fields[1], 'Fresh drops this week');
      await tester.pump();
      expect(find.text('Preview'), findsOneWidget);

      await tester.tap(find.text('Send notification'));
      await tester.pumpAndSettle();
      expect(find.text('Send to all users?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(firestore.writes, isEmpty);
    });
  });

  testWidgets('popping AdminReviewScreen while desktop review is in-flight does not throw after dispose', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository desktopRepo = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
      gate: gate,
    )..reviewError = Exception('network');

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: _FakeAdminReviewRepository(), desktopRepository: desktopRepo)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Desktop (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();
    expect(find.text('Desktop (0)'), findsOneWidget);

    // Pop/unmount AdminReviewScreen before the desktop review RPC settles.
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('switching tabs preserves in-flight desktop hide and keeps badge synced', (WidgetTester tester) async {
    mockToasts(tester);
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository desktopRepo = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[
        desktopSubmission(wallTitle: 'First Desktop'),
        desktopSubmission(id: 'sub-2', wallTitle: 'Second Desktop'),
      ],
      gate: gate,
    )..reviewError = Exception('network');

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: _FakeAdminReviewRepository(), desktopRepository: desktopRepo)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Desktop (2)'));
    await tester.pumpAndSettle();
    expect(find.text('First Desktop'), findsOneWidget);
    expect(find.text('Second Desktop'), findsOneWidget);

    final Finder firstCard = find.ancestor(
      of: find.text('First Desktop'),
      matching: find.byType(DesktopSubmissionCard),
    );
    await tester.tap(find.descendant(of: firstCard, matching: find.widgetWithText(PrismButton, 'Approve')));
    await tester.pump();

    expect(find.text('First Desktop'), findsNothing);
    expect(find.text('Desktop (1)'), findsOneWidget);

    // Switch away to Walls and back to Desktop while review is still in-flight.
    await tester.tap(find.text('Walls (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desktop (1)'));
    await tester.pumpAndSettle();

    // First Desktop must remain hidden and badge stays synced at Desktop (1).
    expect(find.text('First Desktop'), findsNothing);
    expect(find.text('Second Desktop'), findsOneWidget);
    expect(find.text('Desktop (1)'), findsOneWidget);

    // When RPC fails, item restores and badge increments back to Desktop (2).
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('First Desktop'), findsOneWidget);
    expect(find.text('Desktop (2)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('same-frame approval failure does not lock ModerationCard Approve button', (WidgetTester tester) async {
    mockToasts(tester);
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..approveAction = () => Future<void>.error(StateError('instant-fail'));
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pumpAndSettle();

    expect(repository.approvals, 1);
    expect(find.text('wall-1'), findsOneWidget);
    expect(tester.widget<PrismButton>(find.widgetWithText(PrismButton, 'Approve')).onPressed, isNotNull);

    // Retrying Approve must work immediately.
    repository.approveAction = null;
    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pumpAndSettle();
    expect(repository.approvals, 2);
    expect(find.text('wall-1'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('switching tabs before thumbnail precache post-frame callback runs does not crash', (
    WidgetTester tester,
  ) async {
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('wall-thumb', <String, dynamic>{
          'review': false,
          'wallpaper_thumb': 'https://example.com/thumb.png',
        }),
      ];
    await tester.pumpWidget(
      app(AdminReviewScreen(repository: repository, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    await tester.pump();
    await tester.tap(find.text('Reports (0)'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('thumbnail precache callback does not run after its screen is disposed', (WidgetTester tester) async {
    final callbacks = <void Function(Duration)>[];
    final repository = _FakeAdminReviewRepository()
      ..wallsList = const [
        FirestoreDocument('wall', {'review': false, 'wallpaper_thumb': 'https://example.com/t.png'}),
      ];
    await tester.pumpWidget(
      app(
        AdminReviewScreen(
          repository: repository,
          desktopRepository: FakeDesktopSubmissionRepository(),
          scheduleThumbnailPrecache: callbacks.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(callbacks, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(() => callbacks.single(Duration.zero), returnsNormally);
    expect(tester.takeException(), isNull);
  });

  testWidgets('concurrently scheduled wall approved via Approve is promoted instead of permanently hidden', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    final Completer<void> pendingApproval = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('wall-race', <String, dynamic>{'review': false, 'origin': 'studio', 'dropReserved': true}),
      ]
      ..approveReturnsScheduled = true
      ..approveAction = () => pendingApproval.future;
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();
    // Optimistically hidden until server tells us it was scheduled.
    expect(find.text('wall-race'), findsNothing);

    pendingApproval.complete();
    await tester.pumpAndSettle();

    // Unhidden and dropReserved cleared via promoteHiddenToPatch.
    expect(find.text('wall-race'), findsOneWidget);
    expect(find.text('Reserved for the next Drop'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('concurrently scheduled wall approved via Approve and pick is promoted instead of permanently hidden', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    final _FakeEditorsChoiceRepository pickRepo = _FakeEditorsChoiceRepository()
      ..onSetPick = (_, _) async => throw const EditorsChoiceNotEligible();
    getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(pickRepo));
    addTearDown(() => getIt.unregister<EditorsChoiceCubit>());

    final Completer<void> pendingApproval = Completer<void>();
    final _FakeAdminReviewRepository repository = _FakeAdminReviewRepository()
      ..wallsList = const <FirestoreDocument>[
        FirestoreDocument('wall-race-pick', <String, dynamic>{'review': false}),
      ]
      ..approveReturnsScheduled = true
      ..approveAction = () => pendingApproval.future;
    await pumpReviewScreen(tester, repository);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve and pick'));
    await tester.pump();
    expect(find.text('wall-race-pick'), findsNothing);

    pendingApproval.complete();
    await tester.pumpAndSettle();

    expect(find.text('wall-race-pick'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('in-flight wall approval immediately removes wall from repository.cachedPendingWalls', (
    WidgetTester tester,
  ) async {
    mockToasts(tester);
    final Completer<void> pendingApproval = Completer<void>();
    final StreamController<List<FirestoreDocument>> wallsController =
        StreamController<List<FirestoreDocument>>.broadcast();
    addTearDown(wallsController.close);

    final _StreamAdminModerationRepository realRepo = _StreamAdminModerationRepository(
      wallsController.stream,
      approveGate: pendingApproval,
    );

    await tester.pumpWidget(
      app(AdminReviewScreen(repository: realRepo, desktopRepository: FakeDesktopSubmissionRepository())),
    );
    wallsController.add(const <FirestoreDocument>[
      FirestoreDocument('wall-a', <String, dynamic>{'review': false}),
      FirestoreDocument('wall-b', <String, dynamic>{'review': false}),
    ]);
    await tester.pumpAndSettle();
    expect(realRepo.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['wall-a', 'wall-b']);

    final Finder wallACard = find.ancestor(of: find.text('wall-a'), matching: find.byType(PrismCard));
    await tester.tap(find.descendant(of: wallACard, matching: find.widgetWithText(PrismButton, 'Approve')));
    await tester.pump();

    // Before approveWall commits, cachedPendingWalls already excludes wall-a.
    expect(realRepo.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['wall-b']);

    pendingApproval.completeError(StateError('offline'));
    await tester.pumpAndSettle();

    // On rollback, wall-a returns to cachedPendingWalls automatically.
    expect(realRepo.cachedPendingWalls.map((FirestoreDocument w) => w.id), <String>['wall-a', 'wall-b']);
    await tester.pump(const Duration(seconds: 2));
  });
}

class _StreamAdminModerationRepository extends AdminModerationRepository {
  _StreamAdminModerationRepository(Stream<List<FirestoreDocument>> walls, {required this.approveGate})
    : super.withCaller(
        _StreamingFirestoreClient(walls),
        (_, _) async => <String, Object?>{'contexts': <String, Object?>{}},
      );

  final Completer<void> approveGate;

  @override
  Future<bool> approveWall(
    FirestoreDocument wall, {
    List<String>? collections,
    bool? streakExclusive,
    int? streakShopCoinCost,
  }) async {
    await approveGate.future;
    return false;
  }
}

class _StreamingFirestoreClient extends FakeFirestoreClient {
  _StreamingFirestoreClient(this._walls);

  final Stream<List<FirestoreDocument>> _walls;

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    if (spec.sourceTag == 'admin_review.pending_walls') {
      return _walls.map(
        (List<FirestoreDocument> docs) =>
            docs.map((FirestoreDocument doc) => map(doc.payload, doc.id)).toList(growable: false),
      );
    }
    return Stream<List<T>>.value(<T>[]);
  }
}

class _FakeSetupsRepository extends Fake implements SetupsRepository {
  final List<(String, String?)> reviews = <(String, String?)>[];
  Future<void>? gate;

  @override
  Stream<List<HomeSetup>> watchReviewQueue() =>
      Stream<List<HomeSetup>>.value(<HomeSetup>[setupOf('s1', setupDoc(state: 'pending'))]);

  @override
  Future<void> review(String setupId, {String? reason}) async {
    reviews.add((setupId, reason));
    await gate;
  }
}
