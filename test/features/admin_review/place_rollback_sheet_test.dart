import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/features/admin_review/views/widgets/place_rollback_sheet.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

class _NoFirestore extends Fake implements FirestoreClient {}

class _RollbackRepo extends PlaceRepository {
  _RollbackRepo() : super.withCaller(_NoFirestore(), (String name, Map<String, Object?> data) async => null);

  // Lazy, so it is made inside the test's fake async zone on the first rollback call. A completer made in setUp
  // delivers its answer only after the test body ends.
  late final Completer<int> answer = Completer<int>();

  @override
  Future<int> rollback({
    required String weekKey,
    required int x0,
    required int y0,
    required int x1,
    required int y1,
    required int hoursAgo,
  }) => answer.future;
}

void main() {
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late _RollbackRepo repo;

  setUp(() async {
    await getIt.reset();
    repo = _RollbackRepo();
    getIt.registerSingleton<PlaceRepository>(repo);
    AnalyticsRuntime.instance = FakeAppAnalytics();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      toastChannel,
      (MethodCall call) async => true,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  testWidgets('a rollback answer that lands while another route is on top does not pop that route', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: Builder(
                    builder: (BuildContext inner) => TextButton(
                      onPressed: () =>
                          showPlaceRollbackSheet(inner, weekKey: '2027-W01', area: (x0: 0, y0: 0, x1: 3, y1: 3)),
                      child: const Text('page'),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('home'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();
    final AppLocalizations l10n = tester.element(find.text('page')).l10n;
    await tester.tap(find.text(l10n.placeRollbackAction));
    await tester.pump();

    // Another route lands on top while the request is out. The late answer must leave it alone.
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('page')),
        builder: (_) => const AlertDialog(title: Text('on top')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    repo.answer.complete(4);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('on top'), findsOneWidget);
    // Let the success toast's timer run out.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a rollback answer that lands under another route closes the sheet and returns the count', (
    tester,
  ) async {
    int? result;
    bool done = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showPlaceRollbackSheet(context, weekKey: '2027-W01', area: (x0: 0, y0: 0, x1: 3, y1: 3))
                  .then((int? changed) {
                    result = changed;
                    done = true;
                  }),
              child: const Text('page'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();
    final AppLocalizations l10n = tester.element(find.text('page')).l10n;
    await tester.tap(find.text(l10n.placeRollbackAction));
    await tester.pump();

    unawaited(
      showDialog<void>(
        context: tester.element(find.text('page')),
        builder: (_) => const AlertDialog(title: Text('on top')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    repo.answer.complete(4);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('on top'), findsOneWidget);

    Navigator.of(tester.element(find.text('on top'))).pop();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    // The sheet is gone instead of spinning forever, and the page got the answer.
    expect(find.text(l10n.placeRollbackAction), findsNothing);
    expect(done, isTrue);
    expect(result, 4);
  });
}
