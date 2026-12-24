import 'dart:async';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/bloc/review_batch_bloc.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/data/review_batch_repository.dart';
import 'package:Prism/features/admin_review/views/pages/swipe_review_screen.dart';
import 'package:Prism/features/admin_review/views/widgets/swipe_wallpaper_card.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_metadata.dart';
import 'package:Prism/features/wallpaper_upload/domain/usecases/wall_metadata_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_firestore_client.dart';
import 'fake_review_callables.dart';

class _MockReviewBatchBloc extends MockBloc<ReviewBatchEvent, ReviewBatchState> implements ReviewBatchBloc {}

class _FakeEvent extends Fake implements ReviewBatchEvent {}

class _MetadataActions extends Mock implements WallMetadataActions {}

FirestoreDocument _wall(
  String id,
  String title, {
  String? origin,
  Map<String, dynamic>? depth,
  Map<String, dynamic>? moderation,
  Map<String, dynamic>? live,
}) => FirestoreDocument(id, <String, dynamic>{
  if (live != null) 'kind': 'live',
  if (live != null) 'live': live,
  'origin': ?origin,
  'depth': ?depth,
  'moderation': ?moderation,
  'title': title,
  'category': 'Nature',
  'by': 'Ann',
  'wallpaper_thumb': 'https://example.com/$id.jpg',
});

void main() {
  late _MockReviewBatchBloc bloc;

  setUpAll(() => registerFallbackValue(_FakeEvent()));

  setUp(() {
    bloc = _MockReviewBatchBloc();
    final actions = _MetadataActions();
    when(() => actions.contexts(any())).thenAnswer((_) async => <String, WallResubmissionContext>{});
    when(() => bloc.metadataActions).thenReturn(actions);
    when(() => bloc.close()).thenAnswer((_) async {});
    GetIt.I.registerSingleton<ReviewBatchBloc>(bloc);
  });

  tearDown(() => GetIt.I.unregister<ReviewBatchBloc>());

  List<String> mockToasts(WidgetTester tester) {
    const channel = MethodChannel('PonnamKarthik/fluttertoast');
    final messenger = tester.binding.defaultBinaryMessenger;
    final messages = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.arguments case {'msg': final String message} when call.method == 'showToast') messages.add(message);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return messages;
  }

  Future<void> pump(WidgetTester tester, ReviewBatchState state, [Stream<ReviewBatchState>? updates]) async {
    whenListen(bloc, updates ?? const Stream<ReviewBatchState>.empty(), initialState: state);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        home: const SwipeReviewScreen(),
      ),
    );
    await tester.pump();
  }

  testWidgets('loads the batch on open and shows a card skeleton while loading', (tester) async {
    await pump(tester, const ReviewBatchState(status: ReviewBatchStatus.loading));

    verify(() => bloc.add(any(that: isA<ReviewBatchLoadRequested>()))).called(1);
    expect(find.text('Swipe review'), findsOneWidget);
    expect(find.byType(PrismSkeleton), findsOneWidget);
    expect(find.byType(PrismSpinner), findsNothing);
  });

  testWidgets('an empty queue shows Glint with a refresh that reloads', (tester) async {
    await pump(tester, const ReviewBatchState(status: ReviewBatchStatus.loaded));

    expect(find.byType(GlintState), findsOneWidget);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('0/0'), findsOneWidget);
    await tester.tap(find.text('Refresh'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchLoadRequested>()))).called(2);
  });

  testWidgets('shows the current wallpaper, the counter and four neutral actions', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[_wall('a', 'Sunset'), _wall('b', 'Forest')],
        totalPending: 2,
      ),
    );

    expect(find.byType(SwipeWallpaperCard), findsNWidgets(2));
    expect(find.text('Sunset'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    for (final String label in <String>['Undo', 'View', 'Skip', 'List']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Swipe right to approve, left to reject'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeSkipped>()))).called(1);
  });

  testWidgets('Undo is disabled until there is something to undo', (tester) async {
    await pump(
      tester,
      ReviewBatchState(status: ReviewBatchStatus.loaded, walls: <FirestoreDocument>[_wall('a', 'Sunset')]),
    );

    await tester.tap(find.text('Undo'), warnIfMissed: false);
    await tester.pump();
    verifyNever(() => bloc.add(any(that: isA<ReviewBatchUndoRequested>())));
  });

  testWidgets('busy moderation disables skip undo reserve and swipe input', (tester) async {
    final semantics = tester.ensureSemantics();
    final wall = _wall('a', 'Sunset', origin: 'studio');
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[wall],
        isBusy: true,
        undoStack: <UndoableAction>[UndoableAction(wall: wall, action: ReviewAction.approve)],
      ),
    );
    for (final label in <String>['Skip', 'Undo', 'Reserve for Drop']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );
    }
    await tester.drag(find.text('Sunset'), const Offset(300, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>())));
    semantics.dispose();
  });

  testWidgets('bottom bar actions expose tap semantics only while enabled', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pump(
      tester,
      ReviewBatchState(status: ReviewBatchStatus.loaded, walls: <FirestoreDocument>[_wall('a', 'Sunset')]),
    );

    final SemanticsNode skip = tester.getSemantics(find.bySemanticsLabel('Skip'));
    expect(skip.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(type: SemanticsAction.tap, viewId: tester.view.viewId, nodeId: skip.id),
    );
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeSkipped>()))).called(1);

    final SemanticsNode undo = tester.getSemantics(find.bySemanticsLabel('Undo'));
    expect(undo.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    semantics.dispose();
  });

  testWidgets('a swipe to the right approves and a swipe to the left rejects', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[_wall('a', 'Sunset'), _wall('b', 'Forest')],
      ),
    );

    await tester.drag(find.text('Sunset'), const Offset(300, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>()))).called(1);

    await tester.drag(find.text('Sunset'), const Offset(-300, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeRejected>())));
    await tester.tap(find.text('Watermark'));
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();
    verify(
      () => bloc.add(
        any(
          that: isA<ReviewBatchSwipeRejected>().having(
            (e) => e.reason,
            'reason',
            'The image has a watermark. Upload a version without it.',
          ),
        ),
      ),
    ).called(1);
  });

  testWidgets('checking or failed live walls cannot be approved by swipe or semantics', (tester) async {
    for (final live in <Map<String, dynamic>>[
      <String, dynamic>{},
      <String, dynamic>{'verified': false},
      <String, dynamic>{'verified': true},
    ]) {
      await pump(
        tester,
        ReviewBatchState(
          status: ReviewBatchStatus.loaded,
          walls: <FirestoreDocument>[_wall('live', 'Live wall', live: live)],
        ),
      );

      await tester.drag(find.text('Live wall'), const Offset(300, 0), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>())));

      final Finder wallSemantics = find.byWidgetPredicate(
        (Widget widget) => widget is Semantics && widget.properties.label == 'Wallpaper to review',
      );
      final SemanticsProperties properties = tester.widget<Semantics>(wallSemantics).properties;
      const CustomSemanticsAction approve = CustomSemanticsAction(label: 'Approve');
      final Map<CustomSemanticsAction, VoidCallback> actions = properties.customSemanticsActions!;
      expect(actions.containsKey(approve), isTrue);
      actions[approve]!();
      await tester.pump();
      verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>())));

      await tester.tap(find.text('Skip'));
      await tester.pump();
      verify(() => bloc.add(any(that: isA<ReviewBatchSwipeSkipped>()))).called(1);
      clearInteractions(bloc);
    }
  });

  testWidgets('cancelling the reason sheet snaps the card back without rejecting', (tester) async {
    await pump(
      tester,
      ReviewBatchState(status: ReviewBatchStatus.loaded, walls: <FirestoreDocument>[_wall('a', 'Sunset')]),
    );

    await tester.drag(find.text('Sunset'), const Offset(-300, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PrismButton, 'Cancel'));
    await tester.pumpAndSettle();

    verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeRejected>())));
    expect(find.text('Sunset'), findsOneWidget);
  });

  testWidgets('the approve stamp appears while dragging right', (tester) async {
    await pump(
      tester,
      ReviewBatchState(status: ReviewBatchStatus.loaded, walls: <FirestoreDocument>[_wall('a', 'Sunset')]),
    );

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Sunset')));
    for (int i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    expect(find.text('Approve'), findsOneWidget);
    for (int i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
    }
    expect(find.text('Reject'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  group('moderation signals', () {
    testWidgets('pills sit under the depth pill, most serious first, and open the sheet', (tester) async {
      await pump(
        tester,
        ReviewBatchState(
          status: ReviewBatchStatus.loaded,
          walls: <FirestoreDocument>[
            _wall(
              'a',
              'Sunset',
              moderation: <String, dynamic>{
                'v': 1,
                'flags': <String>['duplicate', 'web_match', 'text'],
                'duplicate': <String, dynamic>{'wallId': 'w9', 'similarity': 0.96, 'thumb': ''},
                'web': <Map<String, String>>[
                  <String, String>{'url': 'https://backdrops.app/x', 'host': 'backdrops.app'},
                ],
                'words': <String>['@someone', 'backdrops'],
              },
            ),
          ],
        ),
      );

      final double depthY = tester.getTopLeft(find.text('Depth: Not checked')).dy;
      final double duplicateY = tester.getTopLeft(find.text('Looks like a Prism wall · 96%')).dy;
      final double webY = tester.getTopLeft(find.text('Found on backdrops.app')).dy;
      final double textY = tester.getTopLeft(find.text('Text: @someone backdrops')).dy;
      expect(<double>[
        depthY,
        duplicateY,
        webY,
        textY,
      ], orderedEquals(<double>[depthY, duplicateY, webY, textY]..sort()));

      await tester.tap(find.text('Found on backdrops.app'));
      await tester.pumpAndSettle();
      expect(find.text('Review signals'), findsOneWidget);
    });

    testWidgets('no pills for a wall that was not checked or came back clear', (tester) async {
      await pump(
        tester,
        ReviewBatchState(
          status: ReviewBatchStatus.loaded,
          walls: <FirestoreDocument>[
            _wall('a', 'Sunset', moderation: <String, dynamic>{'v': 1, 'flags': <String>[]}),
          ],
        ),
      );

      expect(find.text('Depth: Not checked'), findsOneWidget);
      expect(find.textContaining('Text:'), findsNothing);
      expect(find.textContaining('Found on'), findsNothing);
      expect(find.textContaining('Prism wall'), findsNothing);
    });
  });

  group('depth', () {
    for (final (Map<String, dynamic>? depth, String label) in <(Map<String, dynamic>?, String)>[
      (<String, dynamic>{'tier': 'auto'}, 'Depth: Auto'),
      (<String, dynamic>{'tier': 'menu'}, 'Depth: Menu'),
      (<String, dynamic>{'tier': 'none'}, 'Depth: None'),
      (null, 'Depth: Not checked'),
    ]) {
      testWidgets('the card shows "$label" for what the detector decided', (tester) async {
        await pump(
          tester,
          ReviewBatchState(
            status: ReviewBatchStatus.loaded,
            walls: <FirestoreDocument>[_wall('a', 'Sunset', depth: depth)],
          ),
        );

        expect(find.text(label), findsOneWidget);
      });
    }

    testWidgets('a tap opens Auto, Menu and None, and the pick goes to the bloc', (tester) async {
      await pump(
        tester,
        ReviewBatchState(
          status: ReviewBatchStatus.loaded,
          walls: <FirestoreDocument>[
            _wall('a', 'Sunset', depth: <String, dynamic>{'tier': 'none'}),
          ],
        ),
      );

      await tester.tap(find.byTooltip('Change Depth Effect'));
      await tester.pumpAndSettle();
      for (final String option in <String>['Auto', 'Menu', 'None']) {
        expect(find.widgetWithText(PopupMenuItem<WallDepthTier>, option), findsOneWidget, reason: option);
      }
      await tester.tap(find.widgetWithText(PopupMenuItem<WallDepthTier>, 'Menu'));
      await tester.pumpAndSettle();

      verify(
        () => bloc.add(
          any(
            that: isA<ReviewBatchDepthChanged>()
                .having((e) => e.wallId, 'wallId', 'a')
                .having((e) => e.tier, 'tier', WallDepthTier.menu),
          ),
        ),
      ).called(1);
    });

    testWidgets('the pill hides while the card is dragged', (tester) async {
      await pump(
        tester,
        ReviewBatchState(status: ReviewBatchStatus.loaded, walls: <FirestoreDocument>[_wall('a', 'Sunset')]),
      );
      double opacity() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: find.text('Depth: Not checked'), matching: find.byType(AnimatedOpacity)),
          )
          .opacity;
      expect(opacity(), 1);

      final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Sunset')));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(opacity(), 0);

      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('a finished batch offers the next one', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[_wall('a', 'Sunset')],
        currentIndex: 1,
        totalPending: 14,
      ),
    );

    expect(find.text('Batch complete'), findsOneWidget);
    expect(find.text('14 wallpapers remaining'), findsOneWidget);
    await tester.tap(find.text('Load next batch'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchNextBatchRequested>()))).called(1);
  });

  testWidgets('a Studio wall offers Reserve for Drop and the button sends the event', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[_wall('a', 'Sunset', origin: 'studio')],
        totalPending: 1,
      ),
    );

    expect(find.text('Reserve'), findsOneWidget);
    expect(find.bySemanticsLabel('Reserve for Drop'), findsOneWidget);

    await tester.tap(find.text('Reserve'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeReserved>()))).called(1);
  });

  testWidgets('a wall that is not from Studio has no Reserve action', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[_wall('a', 'Sunset')],
        totalPending: 1,
      ),
    );

    expect(find.text('Reserve'), findsNothing);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('Undo restores the card immediately but shows success only after the inverse settles', (tester) async {
    final messages = mockToasts(tester);
    final inverse = Completer<void>();
    final wall = {'title': 'Sunset', 'category': 'Nature', 'review': false};
    final client = FakeFirestoreClient(
      docs: {
        FirebaseCollections.walls: {'a': wall},
      },
      onQuery: (_) => [(id: 'a', data: wall)],
    );
    final callables = FakeReviewCallables(client.docs);
    final reviewing = ReviewBatchBloc(
      ReviewBatchRepository.withCaller(client, (_, _) async => {}),
      AdminModerationRepository.withCaller(client, (name, data) async {
        if (name == 'undoWallRejection') await inverse.future;
        return callables.call(name, data);
      }),
    );
    GetIt.I.unregister<ReviewBatchBloc>();
    GetIt.I.registerSingleton<ReviewBatchBloc>(reviewing);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SwipeReviewScreen(),
      ),
    );
    await tester.pump();
    await tester.pump();

    reviewing.add(const ReviewBatchSwipeRejected());
    await tester.pump();
    await reviewing.drainPendingOperations();
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(find.text('Sunset'), findsOneWidget);
    expect(messages, isNot(contains('Undo successful')));

    inverse.complete();
    await reviewing.drainPendingOperations();
    await tester.pump();
    expect(messages.where((message) => message == 'Undo successful'), hasLength(1));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'swipe dismiss promotes the next card immediately with zero ghost-card snap-back and allows rapid swipes',
    (tester) async {
      final Completer<void> writeGate = Completer<void>();
      final _SlowTxFirestoreClient client = _SlowTxFirestoreClient(
        beforeTx: () => writeGate.future,
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            'a': <String, dynamic>{
              'review': false,
              'title': 'Sunset',
              'category': 'Nature',
              'by': 'Ann',
              'email': 'ann@example.com',
              'wallpaper_thumb': 'https://example.com/a.jpg',
            },
            'b': <String, dynamic>{
              'review': false,
              'title': 'Forest',
              'category': 'Nature',
              'by': 'Ann',
              'email': 'ann@example.com',
              'wallpaper_thumb': 'https://example.com/b.jpg',
            },
            'c': <String, dynamic>{
              'review': false,
              'title': 'Ocean',
              'category': 'Nature',
              'by': 'Ann',
              'email': 'ann@example.com',
              'wallpaper_thumb': 'https://example.com/c.jpg',
            },
          },
        },
      );
      client.onQuery = (spec) => <FakeDocRow>[
        for (final MapEntry<String, Map<String, dynamic>> entry in client.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];

      final ReviewBatchBloc realBloc = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(client, (name, data) async => <String, Object?>{}),
        AdminModerationRepository.withCaller(client, FakeReviewCallables(client.docs).call),
      );

      GetIt.I.unregister<ReviewBatchBloc>();
      GetIt.I.registerSingleton<ReviewBatchBloc>(realBloc);
      addTearDown(() {
        if (GetIt.I.isRegistered<ReviewBatchBloc>()) {
          GetIt.I.unregister<ReviewBatchBloc>();
        }
        GetIt.I.registerSingleton<ReviewBatchBloc>(bloc);
      });

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SwipeReviewScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('Sunset'), findsOneWidget);

      // Swipe right on Sunset while network approve stays held on writeGate.
      await tester.drag(find.text('Sunset'), const Offset(300, 0), warnIfMissed: false);
      await tester.pump();

      // Counter immediately advances to 2/3 on the very first frame after release (no snap-back wait).
      expect(find.text('2/3'), findsOneWidget);

      // Immediately swipe right on Forest BEFORE writeGate resolves and BEFORE fly-off finishes.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.drag(find.text('Forest'), const Offset(300, 0), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Ocean is immediately ready (3/3) while both approves are still pending on the network.
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('Ocean'), findsOneWidget);
      expect(find.text('Sunset'), findsNothing);
      expect(find.text('Forest'), findsNothing);

      writeGate.complete();
      await realBloc.drainPendingOperations();
      await tester.pump();
      expect(client.docs[FirebaseCollections.walls]!['a']!['review'], isTrue);
      expect(client.docs[FirebaseCollections.walls]!['b']!['review'], isTrue);
      expect(client.docs[FirebaseCollections.walls]!['c']!['review'], isFalse);
    },
  );

  testWidgets(
    'confirming reject sheet after a prior approve fails and restores the previous wall does not reject the wrong wall',
    (tester) async {
      final messages = mockToasts(tester);
      final Completer<void> approveGate = Completer<void>();
      final _SlowTxFirestoreClient client = _SlowTxFirestoreClient(
        beforeTx: () => approveGate.future,
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.walls: <String, Map<String, dynamic>>{
            'a': <String, dynamic>{
              'review': false,
              'title': 'Sunset',
              'category': 'Nature',
              'by': 'Ann',
              'email': 'ann@example.com',
              'wallpaper_thumb': 'https://example.com/a.jpg',
            },
            'b': <String, dynamic>{
              'review': false,
              'title': 'Forest',
              'category': 'Nature',
              'by': 'Ann',
              'email': 'ann@example.com',
              'wallpaper_thumb': 'https://example.com/b.jpg',
            },
          },
        },
      );
      client.onQuery = (spec) => <FakeDocRow>[
        for (final MapEntry<String, Map<String, dynamic>> entry in client.docs[FirebaseCollections.walls]!.entries)
          if (entry.value['review'] == false) (id: entry.key, data: Map<String, dynamic>.of(entry.value)),
      ];

      final ReviewBatchBloc realBloc = ReviewBatchBloc(
        ReviewBatchRepository.withCaller(client, (name, data) async => <String, Object?>{}),
        AdminModerationRepository.withCaller(client, FakeReviewCallables(client.docs).call),
      );

      GetIt.I.unregister<ReviewBatchBloc>();
      GetIt.I.registerSingleton<ReviewBatchBloc>(realBloc);
      addTearDown(() {
        if (GetIt.I.isRegistered<ReviewBatchBloc>()) {
          GetIt.I.unregister<ReviewBatchBloc>();
        }
        GetIt.I.registerSingleton<ReviewBatchBloc>(bloc);
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: const SwipeReviewScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();

      final double centeredX = tester.getCenter(find.byKey(const ValueKey<String>('a'))).dx;
      // Swipe right on Sunset (approve stays held on approveGate) -> advances to Forest.
      await tester.drag(find.text('Sunset'), const Offset(300, 0), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(realBloc.state.currentWall?.id, 'b');

      // Swipe left on Forest to open the reject reason sheet for wall 'b'.
      await tester.drag(find.text('Forest'), const Offset(-300, 0), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PrismButton, 'Reject wallpaper'), findsOneWidget);

      // While the reject sheet is open, Sunset's approve fails -> restores 'a' as currentWall!
      approveGate.completeError(StateError('offline'));
      await realBloc.drainPendingOperations();
      await tester.pump();
      await tester.pump();
      expect(realBloc.state.currentWall?.id, 'a');
      expect(
        tester.getCenter(find.byKey(const ValueKey<String>('a'), skipOffstage: false)).dx,
        closeTo(centeredX, 0.1),
      );

      // Admin confirms rejection in the open sheet (intended for 'b').
      await tester.tap(find.text('Watermark'));
      await tester.pump();
      await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
      await tester.pumpAndSettle();
      await realBloc.drainPendingOperations();

      // Wall 'a' (Sunset) MUST NOT be rejected!
      expect(realBloc.state.currentWall?.id, 'a');
      expect(client.docs[FirebaseCollections.walls], contains('a'));
      expect(client.docs[FirebaseCollections.rejectedWalls] ?? const <String, Object?>{}, isEmpty);
      expect(messages, contains('Could not complete this review action. Try again.'));
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('a drag on Forest does not approve Sunset when rollback changes the current card', (tester) async {
    mockToasts(tester);
    final updates = StreamController<ReviewBatchState>();
    addTearDown(updates.close);
    final forest = ReviewBatchState(
      status: ReviewBatchStatus.loaded,
      walls: [_wall('a', 'Sunset'), _wall('b', 'Forest')],
      currentIndex: 1,
    );
    await pump(tester, forest, updates.stream);
    final drag = await tester.startGesture(tester.getCenter(find.text('Forest')));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(200, 0));
    await tester.pump();
    updates.add(forest.copyWith(currentIndex: 0, status: ReviewBatchStatus.error, errorMessage: 'offline'));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    verifyNever(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>())));
    updates.add(forest);
    await tester.pump();
    await tester.drag(find.text('Forest'), const Offset(300, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    verify(
      () => bloc.add(any(that: isA<ReviewBatchSwipeApproved>().having((event) => event.wallId, 'wallId', 'b'))),
    ).called(1);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('double reject trigger opens only one sheet and same-frame actions bind wallId', (tester) async {
    await pump(
      tester,
      ReviewBatchState(
        status: ReviewBatchStatus.loaded,
        walls: <FirestoreDocument>[
          _wall('a', 'Sunset', origin: 'studio'),
          _wall('b', 'Forest', origin: 'studio'),
        ],
      ),
    );

    final Finder wallSemantics = find.byWidgetPredicate(
      (Widget widget) => widget is Semantics && widget.properties.label == 'Wallpaper to review',
    );
    final Map<CustomSemanticsAction, VoidCallback> actions = tester
        .widget<Semantics>(wallSemantics)
        .properties
        .customSemanticsActions!;
    const CustomSemanticsAction rejectAction = CustomSemanticsAction(label: 'Reject');
    const CustomSemanticsAction approveAction = CustomSemanticsAction(label: 'Approve');

    // Trigger reject twice before the sheet opens -> re-entry guard keeps only one sheet.
    actions[rejectAction]!();
    actions[rejectAction]!();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PrismButton, 'Reject wallpaper'), findsOneWidget);

    // Dismiss the single sheet and confirm wallId is attached to the reject event.
    await tester.tap(find.text('Watermark'));
    await tester.pump();
    await tester.tap(find.widgetWithText(PrismButton, 'Reject wallpaper'));
    await tester.pumpAndSettle();

    // No second sheet remains open.
    expect(find.widgetWithText(PrismButton, 'Reject wallpaper'), findsNothing);
    verify(
      () => bloc.add(
        any(
          that: isA<ReviewBatchSwipeRejected>()
              .having((e) => e.wallId, 'wallId', 'a')
              .having((e) => e.reason, 'reason', 'The image has a watermark. Upload a version without it.'),
        ),
      ),
    ).called(1);

    // Triggering approve twice in the same frame only dispatches once for wall 'a'.
    clearInteractions(bloc);
    actions[approveAction]!();
    actions[approveAction]!();
    await tester.pumpAndSettle();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeApproved>().having((e) => e.wallId, 'wallId', 'a')))).called(1);

    // Reserve and Skip also attach wallId.
    clearInteractions(bloc);
    await tester.tap(find.text('Reserve'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeReserved>().having((e) => e.wallId, 'wallId', 'a')))).called(1);

    await tester.tap(find.text('Skip'));
    await tester.pump();
    verify(() => bloc.add(any(that: isA<ReviewBatchSwipeSkipped>().having((e) => e.wallId, 'wallId', 'a')))).called(1);
  });
}

class _SlowTxFirestoreClient extends FakeFirestoreClient {
  _SlowTxFirestoreClient({super.docs, required this.beforeTx});

  final Future<void> Function() beforeTx;

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(FirestoreTransaction transaction) action, {
    required String sourceTag,
    required String collection,
    String? docId,
  }) async {
    await beforeTx();
    return action(_InlineTransaction(this));
  }
}

class _InlineTransaction implements FirestoreTransaction {
  _InlineTransaction(this._client);

  final FakeFirestoreClient _client;

  Map<String, Map<String, dynamic>> _col(String collection) =>
      _client.docs.putIfAbsent(collection, () => <String, Map<String, dynamic>>{});

  @override
  Future<Map<String, dynamic>?> getDoc(String collection, String id) async => _col(collection)[id];

  @override
  void deleteDoc(String collection, String id) => _col(collection).remove(id);

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data, {bool merge = false}) {
    _col(collection)[id] = Map<String, dynamic>.of(data);
  }

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) {
    _col(collection)[id]?.addAll(data);
  }
}
