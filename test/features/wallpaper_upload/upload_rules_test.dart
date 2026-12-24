import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:Prism/data/upload/upload_failure.dart';
import 'package:Prism/data/upload/wallpaper/wall_files.dart';
import 'package:Prism/features/creator_walls/creator_walls.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/wallpaper_upload/biz/resubmission_cubit.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_session.dart';
import 'package:Prism/features/wallpaper_upload/data/resubmission_repository.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_submission_result.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/resubmit_wall_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/upload_wall_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/wall_tile.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/views/pages/weekly_challenge_page.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/wait_for_real_io.dart';

const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
const String _sellerRule =
    'You can sell walls when your email is verified, your account is 7 days old, and you have an approved wall.';

class _ResubmissionCubit extends MockCubit<ResubmissionState> implements ResubmissionCubit {}

class _ChallengesCubit extends MockCubit<WeeklyChallengesState> implements WeeklyChallengesCubit {}

/// A picked photo over the limit whose bytes never finish loading, so only a size check can refuse it.
class _OversizeFile extends Fake implements File {
  @override
  String get path => '/tmp/oversize.jpg';

  @override
  Future<int> length() async => maxUploadBytes + 1;

  @override
  Future<Uint8List> readAsBytes() => Completer<Uint8List>().future;
}

class _CorruptFile extends Fake implements File {
  @override
  String get path => '/tmp/corrupt.jpg';

  @override
  Future<int> length() async => 4;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList(<int>[1, 2, 3, 4]);
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  // A hung widget test must not hold the machine for the default ten minutes.
  (TestWidgetsFlutterBinding.ensureInitialized() as AutomatedTestWidgetsFlutterBinding).defaultTestTimeout =
      const Timeout(Duration(minutes: 1));
  late FakeAppAnalytics analytics;
  late List<Map<String, Object?>> asked;

  void serverSays({int weeklyUsed = 0, int? resubmissionsUsed, bool? canSell}) {
    UploadLimits.callForTesting = (input) async {
      asked.add(input);
      return {'weeklyUsed': weeklyUsed, 'resubmissionsUsed': resubmissionsUsed, 'canSell': canSell};
    };
  }

  void quietScreen(WidgetTester tester, {Size size = const Size(500, 1600)}) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  setUp(() async {
    await getIt.reset();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    AnalyticsRuntime.instance = analytics = FakeAppAnalytics();
    asked = <Map<String, Object?>>[];
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'maker'
      ..email = 'maker@example.com'
      ..loggedIn = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
  });

  tearDown(() async {
    UploadLimits.callForTesting = null;
    CreatorWallsFlag.debugEnabled = null;
    EconomyConfig.current = EconomyConfig.defaults;
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
    await getIt.reset();
  });

  group('weekly uploads', () {
    final DateTime wednesday = DateTime(2026, 12, 23, 12);

    test('a withdrawn wall gives back one upload of the same week only', () async {
      await UploadQuota.incrementWeeklyUploads(now: wednesday);
      await UploadQuota.incrementWeeklyUploads(now: wednesday);

      await UploadQuota.releaseWeeklyUpload(DateTime(2026, 12, 20, 12), now: wednesday);
      expect(UploadQuota.currentUploadsThisWeek(now: wednesday), 2);

      await UploadQuota.releaseWeeklyUpload(DateTime(2026, 12, 21, 1), now: wednesday);
      await UploadQuota.releaseWeeklyUpload(DateTime(2026, 12, 21, 1), now: wednesday);
      await UploadQuota.releaseWeeklyUpload(DateTime(2026, 12, 21, 1), now: wednesday);
      expect(UploadQuota.currentUploadsThisWeek(now: wednesday), 0);
    });

    test('releaseWeeklyUpload uses the settings captured when queued', () async {
      await UploadQuota.incrementWeeklyUploads(now: wednesday);
      final SettingsLocalDataSource original = getIt<SettingsLocalDataSource>();
      final Future<void> release = UploadQuota.releaseWeeklyUpload(wednesday, now: wednesday);
      getIt.allowReassignment = true;
      addTearDown(() => getIt.allowReassignment = false);
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));

      await release;
      expect(original.get<int>('uploadsThisWeek', defaultValue: -1), 0);
    });

    test('a higher server count wins and a lower one never adds uploads', () async {
      await UploadQuota.incrementWeeklyUploads(now: wednesday);

      expect(UploadQuota.remainingFreeUploadsThisWeek(now: wednesday, serverUsed: 3), 0);
      expect(UploadQuota.remainingFreeUploadsThisWeek(now: wednesday), 2);
    });

    test('a server count ends with the server week and never moves to another account', () {
      final limits = UploadLimits(uid: 'maker', readAt: DateTime.utc(2026, 12, 27, 23, 59), weeklyUsed: 3);

      expect(limits.weeklyUsedBy('maker', now: DateTime.utc(2026, 12, 21)), 3);
      expect(limits.weeklyUsedBy('maker', now: DateTime.utc(2026, 12, 28)), isNull);
      expect(limits.weeklyUsedBy('other', now: DateTime.utc(2026, 12, 27, 23, 59)), isNull);
    });

    test('hasWallFiles requires thumb_sha unless the wall is protected', () {
      expect(hasWallFiles(<String, dynamic>{'thumb_path': 'thumb_w.jpg'}), isFalse);
      expect(hasWallFiles(<String, dynamic>{'thumb_path': 'thumb_w.jpg', 'thumb_sha': 's'}), isTrue);
      expect(hasWallFiles(<String, dynamic>{'originalProtected': true}), isTrue);
    });

    // One test for all kinds: the counter keeps a static queue, which cannot move between widget tests.
    testWidgets('withdrawing gives a photo and an AI wall back, but not a wall without files', (tester) async {
      quietScreen(tester);
      final backend = CoinsTestBackend();
      await backend.install();
      backend.onCall = (name, _) async => <String, dynamic>{'ok': true};
      final firestore = _DeletingFirestore();
      getIt.registerSingleton<FirestoreClient>(firestore);
      await tester.runAsync(() async {
        for (int i = 0; i < 3; i++) {
          await UploadQuota.incrementWeeklyUploads();
        }
      });

      Future<void> withdraw(Map<String, dynamic> wall, {required bool promised, required int left}) async {
        final int attempts = firestore.attempts;
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: WallTile(
                key: UniqueKey(),
                FirestoreDocument('w1', <String, dynamic>{
                  'id': 'w1',
                  'createdAt': DateTime.now(),
                  'wallpaper_url': 'https://example.com/w.jpg',
                  ...wall,
                }),
                rejected: false,
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Withdraw upload'));
        await tester.pumpAndSettle();
        expect(find.textContaining('You get this weekly upload back.'), promised ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Withdraw upload').last);
        await waitForRealIo(
          tester,
          () => firestore.attempts > attempts && UploadQuota.currentUploadsThisWeek() == left,
          reason: 'the withdraw to leave $left uploads used',
          timeout: const Duration(seconds: 10),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(UploadQuota.currentUploadsThisWeek(), left);
      }

      const photo = <String, dynamic>{
        'wallpaper_path': 'w.jpg',
        'wallpaper_sha': 'a',
        'thumb_path': 'thumb_w.jpg',
        'thumb_sha': 'b',
      };
      await withdraw(const <String, dynamic>{}, promised: false, left: 3);

      firestore.fail = true;
      await withdraw(photo, promised: true, left: 3);

      firestore.fail = false;
      await withdraw(photo, promised: true, left: 2);

      await withdraw(const <String, dynamic>{'isAiGenerated': true}, promised: true, left: 1);
    });

    testWidgets('the Create sheet shows the size limit, the server count and when uploads return', (tester) async {
      quietScreen(tester);
      final reply = Completer<Object?>();
      UploadLimits.callForTesting = (_) => reply.future;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPrismSheet<void>(
                  context,
                  builder: (_) => UploadBottomPanel(draftStoreForTesting: _MemoryDraftStore()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Free users can upload 3 wallpapers per week.'), findsOneWidget);
      expect(find.textContaining('free uploads left'), findsNothing);
      expect(find.text('Each photo can be up to 15 MB.'), findsOneWidget);

      reply.complete({'weeklyUsed': 3});
      await tester.pumpAndSettle();

      expect(find.text('0 of 3 free uploads left this week'), findsOneWidget);
      expect(find.textContaining('come back on Monday'), findsOneWidget);
    });

    testWidgets('signing in inside the Create sheet checks the server count before opening the picker', (tester) async {
      quietScreen(tester);
      app_state.prismUser = app_constants.createGuestPrismUser();
      serverSays(weeklyUsed: 3);
      final previousSignIn = signedInActionSignIn;
      signedInActionSignIn = (_) async {
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = 'maker'
          ..email = 'maker@example.com'
          ..loggedIn = true;
        return true;
      };
      addTearDown(() => signedInActionSignIn = previousSignIn);

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPrismSheet<void>(
                  context,
                  builder: (_) => UploadBottomPanel(draftStoreForTesting: _MemoryDraftStore()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(asked, isEmpty);

      await tester.tap(find.text('Photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(asked.length, 1);
      expect(
        analytics.events.whereType<SubscriptionTriggerUploadLimitBlockEvent>().map((event) => event.placement),
        <String>[PaywallPlacement.uploadLimitReached],
      );
      await tester.pump(const Duration(seconds: 12));
    });
  });

  group('weekly challenge', () {
    Future<void> pumpChallenge(WidgetTester tester, {required int entries}) async {
      quietScreen(tester);
      final cubit = _ChallengesCubit();
      when(() => cubit.state).thenReturn(
        WeeklyChallengesState(
          loading: false,
          detail: ChallengeDetail(
            challenge: WeeklyChallenge(
              id: 'c1',
              theme: 'Quiet horizons',
              state: ChallengeState.open,
              opensAt: DateTime.utc(2020),
              closesAt: DateTime.utc(2100),
            ),
            entries: const <ChallengeEntry>[],
            myEntryCount: entries,
          ),
        ),
      );
      when(() => cubit.load(any(), sort: any(named: 'sort'))).thenAnswer((_) async {});
      await tester.pumpWidget(_app(WeeklyChallengePage(challengeId: 'c1', cubit: cubit)));
      await tester.pumpAndSettle();
    }

    testWidgets('at the weekly limit the page says so and Upload opens the paywall', (tester) async {
      serverSays(weeklyUsed: 3);
      await pumpChallenge(tester, entries: 0);
      expect(find.text('0 of 3 free uploads left this week'), findsOneWidget);

      await tester.tap(find.widgetWithText(PrismButton, 'Upload an entry'));
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Upload an entry'));
      await tester.pump();

      expect(
        analytics.events.whereType<SubscriptionTriggerUploadLimitBlockEvent>().map((event) => event.placement),
        <String>[PaywallPlacement.uploadLimitReached],
      );
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('Upload asks the server again before it says that no uploads are left', (tester) async {
      serverSays(weeklyUsed: 3);
      await pumpChallenge(tester, entries: 0);
      serverSays(weeklyUsed: 2);

      await tester.tap(find.widgetWithText(PrismButton, 'Upload an entry'));
      await tester.pumpAndSettle();

      expect(find.text('1 of 3 free uploads left this week'), findsOneWidget);
      expect(analytics.events.whereType<SubscriptionTriggerUploadLimitBlockEvent>(), isEmpty);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('a late server answer does not open the paywall over another page', (tester) async {
      serverSays(weeklyUsed: 3);
      await pumpChallenge(tester, entries: 0);
      final Completer<Object?> reply = Completer<Object?>();
      UploadLimits.callForTesting = (_) => reply.future;

      await tester.tap(find.widgetWithText(PrismButton, 'Upload an entry'));
      await tester.pump();
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('an entry')))),
      );
      await tester.pumpAndSettle();
      reply.complete({'weeklyUsed': 3});
      await tester.pumpAndSettle();

      expect(find.text('an entry'), findsOneWidget);
      expect(analytics.events.whereType<SubscriptionTriggerUploadLimitBlockEvent>(), isEmpty);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('the count of one account does not block the next one when its own count is unknown', (tester) async {
      serverSays(weeklyUsed: 3);
      await pumpChallenge(tester, entries: 0);
      expect(find.text('0 of 3 free uploads left this week'), findsOneWidget);

      UploadLimits.callForTesting = (_) async => throw StateError('offline');
      app_state.prismUser.id = 'other';
      await pumpChallenge(tester, entries: 0);
      expect(find.text('Free users can upload 3 wallpapers per week.'), findsOneWidget);
      expect(find.textContaining('free uploads left'), findsNothing);
    });

    testWidgets('retrying after an offline error also re-checks weekly upload limits', (tester) async {
      quietScreen(tester);
      int calls = 0;
      UploadLimits.callForTesting = (_) async {
        calls++;
        if (calls == 1) throw StateError('offline');
        return {'weeklyUsed': 3};
      };
      final cubit = _ChallengesCubit();
      when(() => cubit.state).thenReturn(const WeeklyChallengesState(loading: false, failed: true));
      when(() => cubit.load(any(), sort: any(named: 'sort'))).thenAnswer((_) async {});

      await tester.pumpWidget(_app(WeeklyChallengePage(challengeId: 'c1', cubit: cubit)));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets('the rules say a rejected entry still counts and show the entries used', (tester) async {
      serverSays();
      await pumpChallenge(tester, entries: 1);

      expect(find.textContaining('Rejected or withdrawn entries still count.'), findsOneWidget);
      expect(find.text('You have used 1 of 3 entries.'), findsOneWidget);
    });
  });

  group('resubmission', () {
    Future<void> pumpResubmit(WidgetTester tester) async {
      quietScreen(tester);
      final cubit = _ResubmissionCubit();
      when(() => cubit.uid).thenReturn('maker');
      when(() => cubit.state).thenReturn(
        ResubmissionState(
          loading: false,
          preparation: ResubmissionPreparation(
            seed: const ResubmissionSeed(
              rejectedDocId: 'r1',
              metadata: SubmissionMetadata(title: 'Red dunes'),
              previousReason: 'Low resolution',
            ),
            original: File('/tmp/original.jpg'),
          ),
        ),
      );
      await tester.pumpWidget(_app(ResubmitWallScreen(rejectedDocId: 'r1', cubit: cubit)));
      await tester.pumpAndSettle();
    }

    testWidgets('shows which attempt this is before the work starts', (tester) async {
      serverSays(resubmissionsUsed: 1);
      await pumpResubmit(tester);

      expect(asked.single, {'rejectedDocId': 'r1'});
      expect(find.text('Attempt 2 of 3'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('after three attempts it offers a new upload instead of the form', (tester) async {
      serverSays(resubmissionsUsed: 3);
      await pumpResubmit(tester);

      expect(find.text('Save'), findsNothing);
      await tester.tap(find.text('Upload a new wallpaper'));
      await tester.pumpAndSettle();
      expect(find.byType(UploadBottomPanel), findsOneWidget);
    });

    testWidgets('an unknown count keeps the form usable', (tester) async {
      UploadLimits.callForTesting = (_) async => throw StateError('not deployed yet');
      await pumpResubmit(tester);

      expect(find.textContaining('Attempt'), findsNothing);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('retrying after an offline error also re-checks resubmission attempts', (tester) async {
      quietScreen(tester);
      int calls = 0;
      UploadLimits.callForTesting = (_) async {
        calls++;
        if (calls == 1) throw StateError('offline');
        return {'weeklyUsed': 0, 'resubmissionsUsed': 3};
      };
      final cubit = _ResubmissionCubit();
      when(() => cubit.uid).thenReturn('maker');
      when(() => cubit.state).thenReturn(const ResubmissionState(loading: false, failed: true));
      when(() => cubit.load(any())).thenAnswer((_) async {});

      await tester.pumpWidget(_app(ResubmitWallScreen(rejectedDocId: 'r1', cubit: cubit)));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('No attempts left'), findsOneWidget);
    });

    testWidgets('a refusal by the server removes the files and offers a new upload', (tester) async {
      quietScreen(tester);
      final image = File('${Directory.systemTemp.path}/prism_refused_${DateTime.now().microsecondsSinceEpoch}.jpg')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      addTearDown(image.deleteSync);
      final drafts = _MemoryDraftStore();
      final deleted = <String>[];
      await tester.pumpWidget(
        _app(
          UploadWallScreen(
            image: image,
            resubmission: const ResubmissionSeed(
              rejectedDocId: 'r1',
              metadata: SubmissionMetadata(title: 'Red dunes'),
              previousReason: 'Low resolution',
            ),
            prepareImageForTesting: () async {},
            draftStoreForTesting: drafts,
            uploadFileForTesting: ({required isThumbnail}) async => GitHubContent(
              downloadUrl: 'https://example.com/$isThumbnail',
              path: isThumbnail ? 'thumb_w.jpg' : 'w.jpg',
              sha: 's',
            ),
            deleteFileForTesting: ({required path, required sha}) async => deleted.add(path),
            createRecordForTesting: () async => throw const ResubmissionLimitException(),
          ),
        ),
      );
      await waitForRealIo(tester, () => drafts.saved.isNotEmpty, reason: 'the first draft save');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Upload'));
      await tester.pumpAndSettle();

      expect(find.text('No attempts left'), findsOneWidget);
      expect(deleted, <String>['w.jpg', 'thumb_w.jpg']);
      expect(drafts.saved, isEmpty);
      expect(find.text('Upload a new wallpaper'), findsOneWidget);
    });

    testWidgets('a refused resubmission reports cleanup failure when uploaded files cannot be deleted', (tester) async {
      quietScreen(tester);
      final image = File('${Directory.systemTemp.path}/prism_refused_fail_${DateTime.now().microsecondsSinceEpoch}.jpg')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      addTearDown(image.deleteSync);
      final drafts = _MemoryDraftStore();
      await tester.pumpWidget(
        _app(
          UploadWallScreen(
            image: image,
            resubmission: const ResubmissionSeed(
              rejectedDocId: 'r1',
              metadata: SubmissionMetadata(title: 'Red dunes'),
              previousReason: 'Low resolution',
            ),
            prepareImageForTesting: () async {},
            draftStoreForTesting: drafts,
            uploadFileForTesting: ({required isThumbnail}) async => GitHubContent(
              downloadUrl: 'https://example.com/$isThumbnail',
              path: isThumbnail ? 'thumb_w.jpg' : 'w.jpg',
              sha: 's',
            ),
            deleteFileForTesting: ({required path, required sha}) async {
              if (path.startsWith('thumb_')) throw StateError('offline');
            },
            createRecordForTesting: () async => throw const ResubmissionLimitException(),
          ),
        ),
      );
      await waitForRealIo(tester, () => drafts.saved.isNotEmpty, reason: 'the first draft save');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Upload'));
      await tester.pumpAndSettle();

      expect(find.text('No attempts left'), findsOneWidget);
      expect(find.textContaining('could not remove the uploaded files'), findsOneWidget);
      final UploadSession? receipt = drafts.saved.values.single.session;
      expect(receipt?.original, isNull, reason: 'the first file is gone');
      expect((receipt?.thumbnail?.path, receipt?.thumbnail?.sha), ('thumb_w.jpg', 's'));
    });
  });

  group('price', () {
    Future<void> pumpUpload(WidgetTester tester) async {
      quietScreen(tester, size: const Size(500, 2600));
      CreatorWallsFlag.debugEnabled = true;
      EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
        'flags': <String, dynamic>{'creatorWallsEnabled': true},
      });
      await tester.pumpWidget(
        _app(UploadWallScreen(image: File('/tmp/missing.jpg'), prepareImageForTesting: () async {})),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an account that cannot sell sees the rule and no prices', (tester) async {
      serverSays(canSell: false);
      await pumpUpload(tester);

      expect(asked.single, {'seller': true});
      expect(find.text(_sellerRule), findsOneWidget);
      expect(find.byType(CreatorPricePicker), findsNothing);
    });

    testWidgets('an account that can sell sees only the prices', (tester) async {
      serverSays(canSell: true);
      await pumpUpload(tester);

      expect(find.byType(CreatorPricePicker), findsOneWidget);
      expect(find.text(_sellerRule), findsNothing);
    });

    testWidgets('an unknown answer shows the prices with the rule', (tester) async {
      UploadLimits.callForTesting = (_) async => throw StateError('offline');
      await pumpUpload(tester);

      expect(tester.widget<CreatorPricePicker>(find.byType(CreatorPricePicker)).onChanged, isNotNull);
      expect(find.text(_sellerRule), findsOneWidget);
    });

    testWidgets('a resumed draft with a price waits for seller eligibility and skips setWallPrice when ineligible', (
      tester,
    ) async {
      quietScreen(tester, size: const Size(500, 2600));
      CreatorWallsFlag.debugEnabled = true;
      EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
        'flags': <String, dynamic>{'creatorWallsEnabled': true},
      });
      final sellerReply = Completer<Object?>();
      UploadLimits.callForTesting = (_) => sellerReply.future;
      final backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser.id = 'maker';
      final priceCalls = <String>[];
      backend.onCall = (name, _) async {
        priceCalls.add(name);
        return <String, dynamic>{'success': true, 'reason': 'creator_wall_price_set', 'price': 40};
      };
      final image = File('${Directory.systemTemp.path}/prism_price_${DateTime.now().microsecondsSinceEpoch}.jpg')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      addTearDown(image.deleteSync);
      await tester.pumpWidget(
        _app(
          UploadWallScreen(
            image: image,
            resumedDraft: UploadDraft(
              owner: 'maker',
              draftId: 'd1',
              file: image,
              metadata: const SubmissionMetadata(title: 'Dunes'),
              creatorPrice: 40,
            ),
            prepareImageForTesting: () async {},
            draftStoreForTesting: _MemoryDraftStore(),
            uploadFileForTesting: ({required isThumbnail}) async => GitHubContent(
              downloadUrl: 'https://example.com/$isThumbnail',
              path: isThumbnail ? 'thumb_w.jpg' : 'w.jpg',
              sha: 's',
            ),
            createRecordForTesting: () async => WallSubmissionResult.submitted,
          ),
        ),
      );
      await waitForRealIo(tester, () => find.text('Ready to submit').evaluate().isNotEmpty, reason: 'the draft');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Upload'));
      await tester.pump();
      sellerReply.complete({'weeklyUsed': 0, 'canSell': false});
      await tester.pumpAndSettle();
      tester.takeException();

      expect(priceCalls, isEmpty);
    });

    testWidgets('a resumed draft with a price skips setWallPrice when selling is off', (tester) async {
      quietScreen(tester, size: const Size(500, 2600));
      CreatorWallsFlag.debugEnabled = false;
      final backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser.id = 'maker';
      final priceCalls = <String>[];
      backend.onCall = (name, _) async {
        priceCalls.add(name);
        return <String, dynamic>{'success': true, 'reason': 'creator_wall_price_set', 'price': 40};
      };
      final image = File('${Directory.systemTemp.path}/prism_price_off_${DateTime.now().microsecondsSinceEpoch}.jpg')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      addTearDown(image.deleteSync);
      await tester.pumpWidget(
        _app(
          UploadWallScreen(
            image: image,
            resumedDraft: UploadDraft(
              owner: 'maker',
              draftId: 'd1',
              file: image,
              metadata: const SubmissionMetadata(title: 'Dunes'),
              creatorPrice: 40,
            ),
            prepareImageForTesting: () async {},
            draftStoreForTesting: _MemoryDraftStore(),
            uploadFileForTesting: ({required isThumbnail}) async => GitHubContent(
              downloadUrl: 'https://example.com/$isThumbnail',
              path: isThumbnail ? 'thumb_w.jpg' : 'w.jpg',
              sha: 's',
            ),
            createRecordForTesting: () async => WallSubmissionResult.submitted,
          ),
        ),
      );
      await waitForRealIo(tester, () => find.text('Ready to submit').evaluate().isNotEmpty, reason: 'the draft');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Upload'));
      await tester.pumpAndSettle();
      tester.takeException();

      expect(priceCalls, isEmpty);
    });
  });

  testWidgets('leaving an oversize photo in a batch shows the batch note without claiming files were uploaded', (
    tester,
  ) async {
    quietScreen(tester);
    final second = File('${Directory.systemTemp.path}/prism_ok_${DateTime.now().microsecondsSinceEpoch}.jpg')
      ..writeAsBytesSync(<int>[1, 2, 3]);
    addTearDown(second.deleteSync);
    final drafts = _MemoryDraftStore();
    final batch = UploadBatch(<File>[_OversizeFile(), second])..keepUnsent(drafts, 'maker');
    await tester.runAsync(() => batch.waiting(from: 0));

    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => UploadWallScreen(image: _OversizeFile(), batch: batch, draftStoreForTesting: drafts),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    tester.takeException();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Leave this upload?'), findsOneWidget);
    expect(find.textContaining('Uploaded files will be removed'), findsNothing);
    expect(find.textContaining('The next photo stays saved.'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(drafts.saved.keys.where((k) => k.endsWith('_000')), isEmpty);
    expect(drafts.saved.keys.where((k) => k.endsWith('_001')), hasLength(1));
  });

  testWidgets('leaving an unreadable photo in a batch discards its batch copy without offering Keep draft', (
    tester,
  ) async {
    quietScreen(tester);
    final second = File('${Directory.systemTemp.path}/prism_ok2_${DateTime.now().microsecondsSinceEpoch}.jpg')
      ..writeAsBytesSync(<int>[1, 2, 3]);
    addTearDown(second.deleteSync);
    final drafts = _MemoryDraftStore();
    final batch = UploadBatch(<File>[_CorruptFile(), second])..keepUnsent(drafts, 'maker');
    await tester.runAsync(() => batch.waiting(from: 0));

    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => UploadWallScreen(image: _CorruptFile(), batch: batch, draftStoreForTesting: drafts),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await waitForRealIo(
      tester,
      () => find.text('Image could not be prepared').evaluate().isNotEmpty,
      reason: 'the unreadable image error',
      pumpDuration: const Duration(milliseconds: 50),
    );
    await tester.pumpAndSettle();
    tester.takeException();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Leave this upload?'), findsOneWidget);
    expect(find.text('Keep draft'), findsNothing);
    expect(find.textContaining('The next photo stays saved.'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(drafts.saved.keys.where((k) => k.endsWith('_000')), isEmpty);
    expect(drafts.saved.keys.where((k) => k.endsWith('_001')), hasLength(1));
  });

  testWidgets('a photo over the limit is refused before its bytes are read', (tester) async {
    quietScreen(tester);
    await tester.pumpWidget(_app(UploadWallScreen(image: _OversizeFile())));
    await tester.pumpAndSettle();
    tester.takeException();

    expect(find.text('This image is over 15 MB. Choose a smaller one.'), findsOneWidget);
  });
}

class _DeletingFirestore extends FakeFirestoreClient {
  bool fail = false;
  int attempts = 0;

  @override
  Future<void> deleteDoc(String collection, String id, {required String sourceTag}) async {
    attempts++;
    if (fail) throw StateError('offline');
  }
}

class _MemoryDraftStore extends UploadDraftStore {
  final Map<String, UploadDraft> saved = <String, UploadDraft>{};

  @override
  Future<UploadDraft?> latestForOwner(String owner) async => null;

  @override
  Future<List<UploadDraft>> latestBatchForOwner(String owner) async => const <UploadDraft>[];

  @override
  Future<UploadDraft?> read({required String owner, required String draftId}) async => saved[draftId];

  @override
  Future<UploadDraft> save({
    required String owner,
    required String draftId,
    required File selectedFile,
    required SubmissionMetadata metadata,
    UploadSession? session,
    int creatorPrice = 0,
    String? replacedDraftId,
  }) async {
    saved.remove(replacedDraftId);
    return saved[draftId] = UploadDraft(
      owner: owner,
      draftId: draftId,
      file: selectedFile,
      metadata: metadata,
      session: session,
      creatorPrice: creatorPrice,
    );
  }

  @override
  Future<void> discard({required String owner, required String draftId}) async => saved.remove(draftId);
}
