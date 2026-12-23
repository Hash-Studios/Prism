import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/content_reports/content_report_repository.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../support/fake_app_analytics.dart';

class _NoMultiFactor extends MultiFactorPlatform {
  _NoMultiFactor(super.auth);
}

class _SignedInUser extends UserPlatform {
  _SignedInUser(FirebaseAuthPlatform auth)
    : super(
        auth,
        _NoMultiFactor(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(uid: 'viewer-1', isAnonymous: false, isEmailVerified: true),
          providerData: const <Map<Object?, Object?>?>[],
        ),
      );
}

class _FakeAuth extends FirebaseAuthPlatform {
  bool signedIn = true;

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({InternalUserDetails? currentUser, String? languageCode}) => this;

  @override
  UserPlatform? get currentUser => signedIn ? _SignedInUser(this) : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reports implements ContentReportRepository {
  final List<({String type, String id, String reason, String details})> sent = [];
  bool throws = false;
  Completer<Result<void>>? pending;

  @override
  Future<Result<void>> submitReport({
    required String contentType,
    required String targetFirestoreDocId,
    required String reason,
    String details = '',
    String appVersion = '',
  }) async {
    if (throws) throw StateError('network down');
    sent.add((type: contentType, id: targetFirestoreDocId, reason: reason, details: details));
    return pending?.future ?? Result.success(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

  final _FakeAuth auth = _FakeAuth();
  late FirebaseAuthPlatform previousAuth;
  late _Reports reports;
  late List<MethodCall> toasts;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    PackageInfo.setMockInitialValues(
      appName: 'Prism',
      packageName: 'com.hash.prism',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    previousAuth = FirebaseAuthPlatform.instance;
    FirebaseAuthPlatform.instance = auth;
  });

  tearDownAll(() => FirebaseAuthPlatform.instance = previousAuth);

  setUp(() {
    reports = _Reports();
    getIt.registerSingleton<ContentReportRepository>(reports);
    AnalyticsRuntime.instance = FakeAppAnalytics();
    toasts = <MethodCall>[];
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      toasts.add(call);
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(toastChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    await getIt.reset();
    AnalyticsRuntime.reset();
  });

  Future<void> open(
    WidgetTester tester, {
    VoidCallback? onBlockCreator,
    VoidCallback? onSubmitted,
    bool signedIn = true,
  }) async {
    auth.signedIn = signedIn;
    // The redesigned sheet is taller than the default 800x600 test surface.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showContentReportSheet(
                context,
                contentType: 'wall',
                targetFirestoreDocId: 'wall-doc',
                subtitle: 'ABC123',
                onBlockCreator: onBlockCreator,
                onSubmitted: onSubmitted,
              ),
              child: const Text('report'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('report'));
    // The sign-in sheet loops an animation, so a guest cannot settle.
    if (signedIn) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.text('Spam or misleading'));
    await tester.pump();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
  }

  testWidgets('the sheet names the content type and the wall id', (tester) async {
    await open(tester);

    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Why are you reporting this wallpaper (ABC123)?'), findsOneWidget);
  });

  testWidgets('after Report sent the snackbar offers Also block this creator', (tester) async {
    int blocked = 0;
    await open(tester, onBlockCreator: () => blocked++);

    await submit(tester);

    expect(reports.sent.single.reason, 'spam');
    expect(reports.sent.single.id, 'wall-doc');
    expect(find.text('Report sent. Thank you.'), findsOneWidget);
    await tester.tap(find.text('Also block this creator'));
    await tester.pump();
    expect(blocked, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the Report sent snackbar plays one success haptic', (tester) async {
    final bool previousHapticsEnabled = PrismHaptics.enabled;
    PrismHaptics.enabled = true;
    addTearDown(() => PrismHaptics.enabled = previousHapticsEnabled);
    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    messenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(haptics, null));

    await open(tester, onBlockCreator: () {});
    await tester.tap(find.text('Spam or misleading'));
    await tester.pump();
    played.clear();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(find.text('Also block this creator'), findsOneWidget);
    expect(played, <Object?>['success']);
    await tester.pump(const Duration(seconds: 10));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('without a block action the report ends with the plain toast', (tester) async {
    await open(tester);

    await submit(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(
      toasts.any((call) => call.method == 'showToast' && (call.arguments as Map)['msg'] == 'Report sent. Thank you.'),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('sending a report submits the exact payload with one outcome haptic', (tester) async {
    final bool previousHapticsEnabled = PrismHaptics.enabled;
    PrismHaptics.enabled = true;
    addTearDown(() => PrismHaptics.enabled = previousHapticsEnabled);
    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    messenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(haptics, null));

    await open(tester);
    await tester.tap(find.text('Spam or misleading'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'More information');
    played.clear();

    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(reports.sent, <({String type, String id, String reason, String details})>[
      (type: 'wall', id: 'wall-doc', reason: 'spam', details: 'More information'),
    ]);
    expect(played, <Object?>['success']);
    await tester.pump(const Duration(seconds: 2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a guest gets the sign-in sheet, not only a toast', (tester) async {
    await open(tester, signedIn: false);

    expect(find.text('Sign in to Prism'), findsOneWidget);
    expect(
      toasts.any((call) => call.method == 'showToast' && (call.arguments as Map)['msg'] == 'Sign in to report content'),
      isTrue,
    );
    expect(find.text('Send report'), findsNothing);
    expect(reports.sent, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  Future<void> pumpBody(
    WidgetTester tester, {
    String contentType = 'wall',
    String? initialReason,
    String? initialDetails,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPrismSheet<void>(
                context,
                builder: (_) => ContentReportSheetBody(
                  contentType: contentType,
                  targetFirestoreDocId: 'wall-doc',
                  initialReason: initialReason,
                  initialDetails: initialDetails,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('an initial reason and details start selected and filled', (tester) async {
    await pumpBody(tester, initialReason: 'other', initialDetails: 'Wrong AI label');

    expect(find.text('Wrong AI label'), findsOneWidget);
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(reports.sent, <({String type, String id, String reason, String details})>[
      (type: 'wall', id: 'wall-doc', reason: 'other', details: 'Wrong AI label'),
    ]);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a folder report uses the singular folder label', (tester) async {
    await pumpBody(tester, contentType: 'folder');

    expect(find.text('Why are you reporting this folder?'), findsOneWidget);
  });

  test('the folder report prompt agrees with the folder word in every language', () async {
    final Map<String, String> expected = <String, String>{
      'de': 'Warum meldest du diesen Ordner?',
      'es': '¿Por qué denuncias esta carpeta?',
      'pt': 'Por que você está denunciando esta pasta?',
    };
    for (final MapEntry<String, String> entry in expected.entries) {
      final AppLocalizations l10n = await AppLocalizations.delegate.load(Locale(entry.key));
      expect(l10n.coreContentReportWhyFolder, entry.value);
    }
  });

  testWidgets('an unknown initial reason selects nothing', (tester) async {
    await pumpBody(tester, initialReason: 'bogus');

    await tester.tap(find.text('Send report'));
    await tester.pump();

    expect(reports.sent, isEmpty);
    expect(
      toasts.any((call) => call.method == 'showToast' && (call.arguments as Map)['msg'] == 'Choose a reason'),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a repository that throws keeps the sheet open and surfaces an error toast', (tester) async {
    reports.throws = true;
    await open(tester);

    await submit(tester);

    expect(find.widgetWithText(PrismButton, 'Send report'), findsOneWidget);
    expect(
      toasts.any(
        (call) =>
            call.method == 'showToast' &&
            (call.arguments as Map)['msg'] == 'Could not submit your report. Please try again.',
      ),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  for (final bool succeeds in <bool>[true, false]) {
    testWidgets('a report that ${succeeds ? 'lands' : 'fails'} after its sheet closed is still tracked', (
      tester,
    ) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      reports.pending = Completer<Result<void>>();
      int submitted = 0;
      await open(tester, onSubmitted: () => submitted++);
      await tester.tap(find.text('Spam or misleading'));
      await tester.pump();
      await tester.tap(find.text('Send report'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(reports.sent, hasLength(1));
      Navigator.of(tester.element(find.byType(ContentReportSheetBody))).pop();
      // The sheet leaves in fixed frames; its button spinner never settles.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(ContentReportSheetBody), findsNothing);

      reports.pending!.complete(succeeds ? Result.success(null) : Result.error(const NetworkFailure('offline')));
      await tester.pump();

      expect(
        analytics.events
            .where((e) => e.eventName == 'content_report_submit')
            .map((e) => e.toWireParameters()['result']),
        <String>[if (succeeds) 'success' else 'failure'],
      );
      expect(submitted, succeeds ? 1 : 0);
      expect(tester.takeException(), isNull);
    });
  }
}
