import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/desktop_submission_queue.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import 'fake_desktop_submissions.dart';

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

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (BuildContext context, Widget? child) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
  home: Scaffold(body: home),
);

void main() {
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

  late FakeAppAnalytics analytics;

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(AnalyticsRuntime.reset);

  void useTallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetPhysicalSize);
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

  testWidgets('shows the empty state when no desktop version is waiting', (WidgetTester tester) async {
    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: FakeDesktopSubmissionRepository())));
    await tester.pumpAndSettle();

    expect(find.text('No desktop versions to review'), findsOneWidget);
  });

  testWidgets('Approve sends approve to the repository and tracks it', (WidgetTester tester) async {
    mockToasts(tester);
    useTallView(tester);
    final FakeDesktopSubmissionRepository repository = FakeDesktopSubmissionRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
    );
    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: repository)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pumpAndSettle();

    expect(repository.reviews.single.submissionId, 'sub-1');
    expect(repository.reviews.single.approve, isTrue);
    expect(analytics.events.whereType<DesktopUploadApprovedEvent>(), hasLength(1));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Reject with the Blurry reason sends the reason and its code', (WidgetTester tester) async {
    mockToasts(tester);
    useTallView(tester);
    final FakeDesktopSubmissionRepository repository = FakeDesktopSubmissionRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
    );
    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: repository)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blurry'));
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Reject desktop version'));
    await tester.pumpAndSettle();

    final review = repository.reviews.single;
    expect(review.approve, isFalse);
    expect(review.reason, isNotEmpty);
    expect(review.reasonCode, 'blurry');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Approve removes the card immediately and restores with error toast on wallUnavailable', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    useTallView(tester);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository repository = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
      gate: gate,
    )..reviewError = const DesktopReviewWallUnavailable();
    final List<Set<String>> hiddenChanges = <Set<String>>[];

    await tester.pumpWidget(
      _app(DesktopSubmissionQueue(repository: repository, onHiddenIdsChanged: hiddenChanges.add)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Harbour'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();

    // Card is gone and hidden ID reported before the RPC completes.
    expect(find.text('Harbour'), findsNothing);
    expect(hiddenChanges.last, <String>{'sub-1'});
    expect(toastMessages, contains('Desktop version approved'));

    gate.complete();
    await tester.pumpAndSettle();

    // Card restored and error toast shown on failure.
    expect(find.text('Harbour'), findsOneWidget);
    expect(hiddenChanges.last, isEmpty);
    expect(toastMessages, contains('This wallpaper is no longer approved. Reject this desktop version.'));
    expect(analytics.events.whereType<DesktopUploadApprovedEvent>(), isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Reject closes the sheet and removes card immediately, restoring on failure', (
    WidgetTester tester,
  ) async {
    final List<String> toastMessages = mockToasts(tester);
    useTallView(tester);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository repository = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
      gate: gate,
    )..reviewError = Exception('network');

    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: repository)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blurry'));
    await tester.pump();
    final reason = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(reason, isNotEmpty);
    await tester.tap(find.widgetWithText(PrismButton, 'Reject desktop version'));
    await tester.pumpAndSettle();

    // Sheet already closed and card already hidden while RPC is still in-flight.
    expect(find.text('Reject desktop version'), findsNothing);
    expect(find.text('Harbour'), findsNothing);
    expect(toastMessages, contains('Desktop version rejected'));

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Harbour'), findsOneWidget);
    expect(toastMessages, contains('Could not save this decision. Your reason is still here. Try again.'));
    expect(analytics.events.whereType<DesktopUploadRejectedEvent>(), isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, reason);
    expect(tester.widget<PrismChip>(find.widgetWithText(PrismChip, 'Blurry')).selected, isTrue);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('uses externally provided cubit without closing it on dispose', (WidgetTester tester) async {
    mockToasts(tester);
    useTallView(tester);
    final Completer<void> gate = Completer<void>();
    final _GatedDesktopRepository repository = _GatedDesktopRepository(
      submissions: <DesktopSubmission>[desktopSubmission()],
      gate: gate,
    )..reviewError = Exception('network');
    final DesktopReviewQueueCubit externalCubit = DesktopReviewQueueCubit(repository)..start();
    addTearDown(externalCubit.close);

    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: repository, cubit: externalCubit)));
    await tester.pumpAndSettle();
    expect(find.text('Harbour'), findsOneWidget);

    await tester.tap(find.widgetWithText(PrismButton, 'Approve'));
    await tester.pump();
    expect(find.text('Harbour'), findsNothing);

    // Unmount widget (simulating tab switch): external cubit must remain open and keep hidden state.
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    expect(externalCubit.isClosed, isFalse);

    // Remount widget with the same cubit: item stays hidden until RPC settles.
    await tester.pumpWidget(_app(DesktopSubmissionQueue(repository: repository, cubit: externalCubit)));
    await tester.pump();
    expect(find.text('Harbour'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Harbour'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });
}
