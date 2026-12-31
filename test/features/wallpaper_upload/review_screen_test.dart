import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/setups/views/widgets/my_setups_list.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/review_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/rejection_feedback.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/app_fonts.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';

class _ReviewFirestoreClient extends FakeFirestoreClient {
  _ReviewFirestoreClient({
    this.failRejectedStream = false,
    this.failPendingStream = false,
    this.neverRejected = false,
    this.neverPending = false,
    this.neverEmit = false,
  });

  final bool failRejectedStream;
  final bool failPendingStream;
  final bool neverRejected;
  final bool neverPending;
  final bool neverEmit;
  final List<FirestoreDocument> rejectedRows = <FirestoreDocument>[];
  final List<FirestoreDocument> pendingRows = <FirestoreDocument>[];

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) {
    if (neverEmit) return StreamController<List<T>>().stream;
    if (spec.collection == FirebaseCollections.rejectedWalls && neverRejected) {
      return StreamController<List<T>>().stream;
    }
    if (spec.collection == FirebaseCollections.walls && neverPending) return StreamController<List<T>>().stream;
    if (spec.collection == FirebaseCollections.rejectedWalls && failRejectedStream) {
      return Stream<List<T>>.error(StateError('offline'));
    }
    if (spec.collection == FirebaseCollections.walls && failPendingStream) {
      return Stream<List<T>>.error(StateError('offline'));
    }
    final List<FirestoreDocument> documents = spec.collection == FirebaseCollections.rejectedWalls
        ? rejectedRows
        : pendingRows;
    return Stream<List<T>>.value(documents.map((document) => map(document.data(), document.id)).toList());
  }
}

class _ReviewRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => <AutoRoute>[AutoRoute(path: '/', page: ReviewRoute.page)];
}

class _NoSetups extends Fake implements SetupsRepository {
  @override
  Stream<List<HomeSetup>> watchMine(String uid) => Stream<List<HomeSetup>>.value(const <HomeSetup>[]);
}

/// Both lists fail until [online], then never answer.
class _OfflineFirestoreClient extends FakeFirestoreClient {
  bool online = false;

  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) =>
      online ? StreamController<List<T>>().stream : Stream<List<T>>.error(StateError('offline'));
}

/// The thumbnail skeleton pulses forever while an image loads, so screen tests run with motion off.
Widget _screen({bool showSetups = false}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  builder: (context, child) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
  home: ReviewScreen(showSetups: showSetups),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ReviewFirestoreClient firestore;

  setUp(() {
    firestore = _ReviewFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
  });
  tearDown(() => getIt.unregister<FirestoreClient>());

  setUpAll(loadAppFontsForTest);

  testWidgets('In review says that a person checks and a message comes, but not for a held or rejected wall', (
    tester,
  ) async {
    final String promise = AppLocalizationsEn().wallpaperUploadReviewPromise;
    firestore.rejectedRows.add(const FirestoreDocument('r1', <String, dynamic>{'rejectionReason': 'Blurry'}));
    firestore.pendingRows.add(
      const FirestoreDocument('held', <String, dynamic>{'review': false, 'heldForReview': true}),
    );
    await tester.pumpWidget(_screen());
    await tester.pump();
    expect(find.text(promise), findsNothing);

    await tester.pumpWidget(const SizedBox());
    firestore.pendingRows.add(const FirestoreDocument('p1', <String, dynamic>{'review': false}));
    await tester.pumpWidget(_screen());
    await tester.pump();
    expect(find.text(promise), findsOneWidget);
  });

  testWidgets('a link to the setups opens their tab while the page is already open', (tester) async {
    SetupsConfig.debugOverride = true;
    addTearDown(() => SetupsConfig.debugOverride = null);
    getIt.registerSingleton<SetupsRepository>(_NoSetups());
    addTearDown(() => getIt.unregister<SetupsRepository>());
    await tester.pumpWidget(_screen());
    await tester.pump();
    expect(find.byType(MySetupsList).hitTestable(), findsNothing);

    await tester.pumpWidget(_screen(showSetups: true));
    await tester.pump();
    expect(DefaultTabController.of(tester.element(find.byType(TabBarView))).index, 1);
    expect(find.byType(MySetupsList), findsOneWidget);
  });

  testWidgets('a second link to the setups opens their tab again', (tester) async {
    SetupsConfig.debugOverride = true;
    addTearDown(() => SetupsConfig.debugOverride = null);
    getIt.registerSingleton<SetupsRepository>(_NoSetups());
    addTearDown(() => getIt.unregister<SetupsRepository>());
    final _ReviewRouter router = _ReviewRouter();
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router.config(),
      ),
    );
    await tester.pump();
    int tab() => DefaultTabController.of(tester.element(find.byType(TabBarView))).index;
    for (int link = 0; link < 2; link++) {
      unawaited(router.navigate(ReviewRoute(showSetups: true)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(router.stack, hasLength(1));
      expect(tab(), 1, reason: 'link ${link + 1}');
      DefaultTabController.of(tester.element(find.byType(TabBarView))).index = 0;
      await tester.pump(const Duration(seconds: 1));
      expect(tab(), 0);
    }
  });

  for (final double width in <double>[360, 390, 440]) {
    for (final bool rejected in <bool>[false, true]) {
      for (final double textScale in <double>[1, 1.5]) {
        testWidgets(
          '${rejected ? 'rejected' : 'pending'} wall tile content stays within a ${width.toInt()}px card at ${textScale}x text',
          (WidgetTester tester) async {
            tester.view.physicalSize = Size(width, 956);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            await tester.pumpWidget(
              MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,

                theme: kLightTheme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: MediaQuery(
                      data: MediaQueryData(size: Size(width, 956), textScaler: TextScaler.linear(textScale)),
                      child: WallTile(
                        FirestoreDocument('pWTbDtblpDvZpVsYZbjt', <String, dynamic>{
                          'createdAt': DateTime.utc(2026, 9, 30),
                          'size': '12.34MB',
                          'resolution': '1440x3200',
                          if (rejected)
                            'rejectionReason':
                                'Please replace the screenshot with a clear full-screen image and include the wallpaper, icon pack, and widget details.',
                        }),
                        rejected: rejected,
                      ),
                    ),
                  ),
                ),
              ),
            );

            final Rect cardRect = tester.getRect(find.byType(PrismCard));
            final Finder cardText = find.descendant(of: find.byType(PrismCard), matching: find.byType(Text));
            for (final Element text in cardText.evaluate()) {
              final Rect textRect = tester.getRect(find.byWidget(text.widget));
              expect(textRect.left, greaterThanOrEqualTo(cardRect.left));
              expect(textRect.right, lessThanOrEqualTo(cardRect.right));
              expect(textRect.bottom, lessThanOrEqualTo(cardRect.bottom));
            }
            expect(tester.getRect(find.byType(PrismTag)).bottom, lessThanOrEqualTo(cardRect.bottom));
            final Finder iconButtons = find.byType(IconButton);
            expect(iconButtons, findsNWidgets(2));
            for (int index = 0; index < 2; index++) {
              final Rect button = tester.getRect(iconButtons.at(index));
              expect(button.left, greaterThanOrEqualTo(cardRect.left));
              expect(button.right, lessThanOrEqualTo(cardRect.right));
              expect(button.bottom, lessThanOrEqualTo(cardRect.bottom));
              expect(button.width, greaterThanOrEqualTo(44));
            }
            expect(tester.takeException(), isNull);
            expect(find.text('pWTbDtblpDvZpVsYZbjt'), findsNothing);
            expect(find.text('1440 x 3200 · 12.34 MB'), findsOneWidget);
            if (rejected) {
              expect(find.byType(RejectionFeedback), findsOneWidget);
            }
          },
        );
      }
    }
  }

  testWidgets('a legacy rejected wallpaper without a reason shows the fallback in its tile', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: SingleChildScrollView(
            child: WallTile(FirestoreDocument('wall-1', <String, dynamic>{'rejectionReason': '  '}), rejected: true),
          ),
        ),
      ),
    );

    expect(find.text(AppLocalizationsEn().wallpaperUploadRejectionFallback), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an error when rejected submissions cannot load', (tester) async {
    getIt.unregister<FirestoreClient>();
    firestore = _ReviewFirestoreClient(failRejectedStream: true);
    getIt.registerSingleton<FirestoreClient>(firestore);

    await tester.pumpWidget(_screen());
    await tester.pump();

    expect(find.text("Couldn't load your rejected submissions."), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final bool rejected in <bool>[false, true]) {
    testWidgets('deletes a ${rejected ? 'rejected' : 'pending'} wall from its source collection', (tester) async {
      final String collection = rejected ? FirebaseCollections.rejectedWalls : FirebaseCollections.walls;
      (rejected ? firestore.rejectedRows : firestore.pendingRows).add(
        const FirestoreDocument('wall-1', <String, dynamic>{
          'wallpaper_thumb': 'https://example.com/thumb.png',
          'wallpaper_url': 'https://example.com/wall.png',
          'size': '2 MB',
          'resolution': '1440x3200',
        }),
      );
      await tester.pumpWidget(_screen());
      await tester.pumpAndSettle();

      final String action = rejected ? 'Delete from history' : 'Withdraw upload';
      await tester.tap(find.byTooltip(action));
      await tester.pumpAndSettle();
      expect(find.text(rejected ? 'Delete this wallpaper?' : 'Withdraw this upload?'), findsOneWidget);
      expect(firestore.writes, isEmpty);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();

      expect(firestore.writes, hasLength(1));
      expect(firestore.writes.single, (op: 'delete', collection: collection, id: 'wall-1', data: null));
    });
  }

  testWidgets('canceling wall deletion leaves the source document unchanged', (tester) async {
    firestore.rejectedRows.add(
      const FirestoreDocument('wall-1', <String, dynamic>{
        'wallpaper_thumb': 'https://example.com/thumb.png',
        'wallpaper_url': 'https://example.com/wall.png',
        'size': '2 MB',
        'resolution': '1440x3200',
      }),
    );
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete from history'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this wallpaper?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(firestore.writes, isEmpty);
  });

  testWidgets('lists uploads in review first, then rejected, each under its own header', (tester) async {
    firestore.pendingRows.add(
      const FirestoreDocument('wall-1', <String, dynamic>{'size': '2 MB', 'resolution': '1440x3200'}),
    );
    firestore.rejectedRows.add(
      const FirestoreDocument('wall-2', <String, dynamic>{
        'size': '3 MB',
        'resolution': '1080x2400',
        'rejectionReason': 'Too blurry.',
      }),
    );
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();

    expect(find.text('Your uploads'), findsOneWidget);
    expect(find.text('In review'), findsNWidgets(2));
    expect(find.text('Rejected'), findsNWidgets(2));
    expect(find.text('Too blurry.'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('In review').first).dy,
      lessThan(tester.getTopLeft(find.text('Rejected').first).dy),
    );
  });

  testWidgets('shows an empty state with an upload action when there are no uploads', (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('Stats'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.text('Wallpapers you upload show their review status here.'), findsOneWidget);
    expect(find.text('Upload wallpaper'), findsOneWidget);
  });

  testWidgets('shows a skeleton while the uploads load', (tester) async {
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(_ReviewFirestoreClient(neverEmit: true));

    await tester.pumpWidget(_screen());
    await tester.pump();

    expect(find.byType(PrismSkeleton), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);
  });

  testWidgets('shows pending uploads while the rejected stream is unresolved', (tester) async {
    firestore = _ReviewFirestoreClient(neverRejected: true);
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    firestore.pendingRows.add(const FirestoreDocument('pending-1', <String, dynamic>{'size': '2 MB'}));

    await tester.pumpWidget(_screen());
    await tester.pump();

    final Finder pendingTile = find.byWidgetPredicate(
      (widget) => widget is WallTile && widget.wallpaper.id == 'pending-1',
    );
    await tester.ensureVisible(pendingTile);
    await tester.pump();
    expect(find.text('In review'), findsWidgets);
    expect(pendingTile, findsOneWidget);
    expect(find.byType(PrismSkeleton), findsNWidgets(2));
    expect(find.text('Nothing here yet'), findsNothing);
  });

  testWidgets('shows rejected uploads while the pending stream is unresolved', (tester) async {
    firestore = _ReviewFirestoreClient(neverPending: true);
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    firestore.rejectedRows.add(const FirestoreDocument('rejected-1', <String, dynamic>{'size': '2 MB'}));

    await tester.pumpWidget(_screen());
    await tester.pump();

    final Finder rejectedTile = find.byWidgetPredicate(
      (widget) => widget is WallTile && widget.wallpaper.id == 'rejected-1',
    );
    await tester.ensureVisible(rejectedTile);
    await tester.pump();
    expect(find.text('Rejected'), findsWidgets);
    expect(rejectedTile, findsOneWidget);
    expect(find.byType(PrismSkeleton), findsNWidgets(2));
    expect(find.text('Nothing here yet'), findsNothing);
  });

  testWidgets('shows loaded content and the sibling error when one stream fails', (tester) async {
    firestore = _ReviewFirestoreClient(failRejectedStream: true);
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(firestore);
    firestore.pendingRows.add(const FirestoreDocument('pending-1', <String, dynamic>{'size': '2 MB'}));

    await tester.pumpWidget(_screen());
    await tester.pump();

    final Finder pendingTile = find.byWidgetPredicate(
      (widget) => widget is WallTile && widget.wallpaper.id == 'pending-1',
    );
    await tester.ensureVisible(pendingTile);
    await tester.pump();
    expect(find.text("Couldn't load your rejected submissions."), findsOneWidget);
    expect(find.text('In review'), findsWidgets);
    expect(pendingTile, findsOneWidget);
  });

  testWidgets('shows one error with a retry when both lists fail to load', (tester) async {
    getIt.unregister<FirestoreClient>();
    getIt.registerSingleton<FirestoreClient>(_ReviewFirestoreClient(failRejectedStream: true, failPendingStream: true));

    await tester.pumpWidget(_screen());
    await tester.pump();

    expect(find.text("Couldn't load your uploads"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('Retry does not count the old error as a second failed load', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    // Drops what earlier tests tracked before a recorder was attached.
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    getIt.unregister<FirestoreClient>();
    final _OfflineFirestoreClient offline = _OfflineFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(offline);
    await tester.pumpWidget(_screen());
    await tester.pump();
    await tester.pump();
    offline.online = true;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();

    expect(
      analytics.events.where((e) => e.eventName == 'review_screen_action').map((e) => e.toWireParameters()['action']),
      <String>['load_failed', 'retry'],
    );
  });
}
