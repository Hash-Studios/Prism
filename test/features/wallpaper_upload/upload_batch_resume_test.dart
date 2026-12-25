import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_session.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_submission_result.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/edit_wall_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/upload_wall_screen.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_editor/image_editor.dart' show ImageEditorOption, ImageEditorPlatform, ImageMergeOption;

import '../../support/fake_app_analytics.dart';
import '../../support/wait_for_real_io.dart';

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<Uint8List> _png() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 8, 8), ui.Paint()..color = const Color(0xFFFF0000));
  final ui.Image image = await recorder.endRecording().toImage(8, 8);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAppAnalytics analytics;
  setUp(() => AnalyticsRuntime.instance = analytics = FakeAppAnalytics());
  tearDown(AnalyticsRuntime.reset);

  late Directory root;
  late UploadDraftStore store;
  late List<File> photos;

  UploadDraftStore open() => UploadDraftStore(
    store: DurableJsonStore('batch_test', directory: Directory('${root.path}/records')),
    directory: Directory('${root.path}/drafts'),
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-batch-');
    store = open();
    photos = <File>[
      for (int i = 0; i < 3; i++) File('${root.path}/photo_$i.jpg')..writeAsBytesSync(List<int>.filled(8, i + 1)),
    ];
  });
  tearDown(() => root.delete(recursive: true));

  test('photos that wait survive an app close and come back in order', () async {
    final batch = UploadBatch(
      photos,
      challengeSeed: const ChallengeSeed(id: 'c1', theme: 'Quiet horizons'),
    )..keepUnsent(store, 'maker');
    expect(await batch.waiting(from: 0), (saved: 3, lost: 0));
    await batch.releaseCurrent();
    batch.advance();

    final reopened = open();
    expect(await reopened.latestForOwner('maker'), isNull, reason: 'a batch is not a single saved upload');
    expect(await reopened.latestBatchForOwner('someone-else'), isEmpty);
    final drafts = await reopened.latestBatchForOwner('maker');
    final resumed = await UploadBatch.resume(drafts, reopened);
    expect(<int>[for (final File file in resumed.files) file.readAsBytesSync().first], <int>[2, 3]);
    expect(resumed.challengeSeed?.id, 'c1');

    // The editor writes into the opened file. The saved copy must stay as picked.
    resumed.current.writeAsBytesSync(<int>[9]);
    expect((await reopened.latestBatchForOwner('maker')).first.file.readAsBytesSync().first, 2);

    await resumed.discardUnsent();
    expect(await reopened.latestBatchForOwner('maker'), isEmpty);
  });

  test('a photo the store cannot hold is counted as lost and the rest are kept', () async {
    photos[1].openSync(mode: FileMode.write)
      ..truncateSync(UploadDraftStore.maxDraftFileBytes + 1)
      ..closeSync();
    final batch = UploadBatch(photos)..keepUnsent(store, 'maker');

    expect(await batch.waiting(from: 0), (saved: 2, lost: 1));
  });

  test(
    'the waiting photo stays when its edited copy cannot be saved, and a full store has room for one that fits',
    () async {
      void resize(File file, int bytes) => file.openSync(mode: FileMode.write)
        ..truncateSync(bytes)
        ..closeSync();
      const int mib = 1024 * 1024;
      // Ten photos of 6 MiB fill both limits of the account: 10 drafts and 60 MiB.
      final List<File> ten = <File>[for (int i = 0; i < 10; i++) File('${root.path}/six_$i.jpg')];
      for (final File file in ten) {
        resize(file, 6 * mib);
      }
      final batch = UploadBatch(ten)..keepUnsent(store, 'maker');
      expect(await batch.waiting(from: 0), (saved: 10, lost: 0));
      final File edited = File('${root.path}/edited.jpg');
      Future<UploadDraft> replace() => batch.replaceCurrent(
        (String? waitingId) => store.save(
          owner: 'maker',
          draftId: 'edited',
          selectedFile: edited,
          metadata: const SubmissionMetadata(),
          replacedDraftId: waitingId,
        ),
      );

      resize(edited, 14 * mib);
      await expectLater(replace(), throwsA(isA<UploadDraftLimitException>()));
      expect(await batch.waiting(from: 0), (saved: 10, lost: 0));
      expect(await open().latestBatchForOwner('maker'), hasLength(10));

      resize(edited, 6 * mib);
      await replace();
      expect(await batch.waiting(from: 1), (saved: 9, lost: 0));
      expect(await open().latestBatchForOwner('maker'), hasLength(9));
      expect((await open().latestForOwner('maker'))?.draftId, 'edited');
    },
  );

  test('clearing the account also stops the photos that were not saved yet', () async {
    final batch = UploadBatch(photos)..keepUnsent(store, 'maker');
    await store.clearForUser('maker');

    expect(await batch.waiting(from: 0), (saved: 0, lost: 3));
    expect(await open().latestBatchForOwner('maker'), isEmpty);
  });

  test('a removed challenge stays removed for the photos that wait', () async {
    final batch = UploadBatch(
      photos,
      challengeSeed: const ChallengeSeed(id: 'c1', theme: 'Quiet horizons'),
    )..keepUnsent(store, 'maker');
    batch.removeChallenge();
    expect(await batch.waiting(from: 0), (saved: 3, lost: 0));

    final UploadBatch resumed = await UploadBatch.resume(await open().latestBatchForOwner('maker'), store);
    addTearDown(() => resumed.current.parent.delete(recursive: true));
    expect(resumed.challengeSeed, isNull);
    expect(resumed.total, 3);
  });

  test('a challenge that could not be removed from a waiting photo is removed before the leave question', () async {
    final _FakeDraftStore drafts = _FakeDraftStore();
    final batch = UploadBatch(
      photos,
      challengeSeed: const ChallengeSeed(id: 'c1', theme: 'Quiet horizons'),
    )..keepUnsent(drafts, 'maker');
    await batch.waiting(from: 0);
    Iterable<String> challenges() => drafts.saved.values.map((UploadDraft draft) => draft.metadata.challengeId);

    drafts.failSave = true;
    batch.removeChallenge();
    await pumpEventQueue();
    expect(challenges(), <String>['c1', 'c1', 'c1']);

    drafts.failSave = false;
    expect(await batch.waiting(from: 0), (saved: 3, lost: 0));
    expect(challenges(), <String>['', '', '']);
  });

  test('a new batch leaves an older saved batch alone', () async {
    final older = UploadBatch(photos.sublist(0, 2))..keepUnsent(store, 'maker');
    await older.waiting(from: 0);
    final newer = UploadBatch(photos.sublist(1))..keepUnsent(store, 'maker');
    await newer.waiting(from: 0);
    expect((await store.latestBatchForOwner('maker')).first.file.readAsBytesSync().first, 2);

    await newer.discardUnsent();
    expect((await store.latestBatchForOwner('maker')).first.file.readAsBytesSync().first, 1);
  });

  test('a broken newer batch does not hide a valid older batch', () async {
    final older = UploadBatch(photos.sublist(0, 2))..keepUnsent(store, 'maker');
    await older.waiting(from: 0);
    final newer = UploadBatch(photos.sublist(1))..keepUnsent(store, 'maker');
    await newer.waiting(from: 0);
    for (final UploadDraft draft in await store.latestBatchForOwner('maker')) {
      await draft.file.delete();
    }

    final List<UploadDraft> resumed = await store.latestBatchForOwner('maker');
    expect(<int>[for (final UploadDraft draft in resumed) draft.file.readAsBytesSync().first], <int>[1, 2]);
  });

  testWidgets('leaving the editor in a batch asks, and Discard clears the saved photos', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final batch = (await tester.runAsync(() async {
      final Uint8List png = await _png();
      for (final File photo in photos) {
        photo.writeAsBytesSync(png);
      }
      final batch = UploadBatch(photos)..keepUnsent(store, 'maker');
      await batch.waiting(from: 0);
      return batch;
    }))!;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EditWallScreen(image: photos.first, batch: batch),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    Future<void> back() async {
      await tester.tap(find.byTooltip('Back'));
      await waitForRealIo(
        tester,
        () => find.text('3 photos not sent yet').evaluate().isNotEmpty,
        reason: 'the leave question',
        pumpDuration: const Duration(milliseconds: 50),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    await back();
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditWallScreen), findsOneWidget);
    await back();
    await tester.tap(find.text('Discard'));
    await waitForRealIo(
      tester,
      () => find.byType(EditWallScreen).evaluate().isEmpty,
      reason: 'the editor to close',
      pumpDuration: const Duration(milliseconds: 50),
    );
    tester.takeException();

    int? saved;
    unawaited(batch.waiting(from: 0).then((waiting) => saved = waiting.saved));
    await waitForRealIo(tester, () => saved != null, reason: 'the saved photos to go');
    expect(saved, 0);
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('leaving the editor on a resumed single-photo batch asks and Discard clears it before closing', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _FakeDraftStore fakeStore = _FakeDraftStore();
    final UploadBatch batch = (await tester.runAsync(() async {
      photos.first.writeAsBytesSync(await _png());
      final UploadDraft draft = await fakeStore.save(
        owner: 'maker',
        draftId: UploadDraftStore.idForBatch(1, 0),
        selectedFile: photos.first,
        metadata: const SubmissionMetadata(),
      );
      return UploadBatch.resume(<UploadDraft>[draft], fakeStore);
    }))!;
    final Directory copies = batch.current.parent;
    expect(copies.existsSync(), isTrue);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EditWallScreen(image: batch.current, batch: batch),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byTooltip('Back'));
    await waitForRealIo(
      tester,
      () => find.text('1 photo not sent yet').evaluate().isNotEmpty,
      reason: 'the leave question',
      pumpDuration: const Duration(milliseconds: 50),
    );
    await tester.pump(const Duration(seconds: 1));

    final List<String> toasts = <String>[];
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));

    // A failed delete keeps the editor open, and Discard can be tried again.
    fakeStore.failDiscard = true;
    await tester.tap(find.text('Discard'));
    await waitForRealIo(
      tester,
      () => fakeStore.discards == 1 && find.text('Discard').evaluate().isEmpty,
      reason: 'the failed discard',
      pumpDuration: const Duration(milliseconds: 50),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditWallScreen), findsOneWidget);
    expect(copies.existsSync(), isTrue);
    expect(toasts, <String>[lookupAppLocalizations(const Locale('en')).wallpaperUploadDiscardError]);
    int confirmed() => analytics.events
        .whereType<EditWallActionEvent>()
        .where((EditWallActionEvent event) => event.action == 'discard_confirmed')
        .length;
    expect(confirmed(), 0, reason: 'the editor did not close');

    fakeStore.failDiscard = false;
    await tester.tap(find.byTooltip('Back'));
    await waitForRealIo(
      tester,
      () => find.text('Discard').evaluate().isNotEmpty,
      reason: 'the second leave question',
      pumpDuration: const Duration(milliseconds: 50),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Discard'));
    await waitForRealIo(
      tester,
      () => find.byType(EditWallScreen).evaluate().isEmpty,
      reason: 'the editor to close',
      pumpDuration: const Duration(milliseconds: 50),
    );
    tester.takeException();
    expect(fakeStore.saved, isEmpty);
    expect(confirmed(), 1);
    await waitForRealIo(tester, () => !copies.existsSync(), reason: 'the working copies to go');
  }, timeout: const Timeout(Duration(minutes: 1)));

  group('a resumed batch of two', () {
    late _FakeDraftStore drafts;
    late UploadBatch batch;
    late Directory copies;
    late _FlowRouter router;
    final String first = UploadDraftStore.idForBatch(1, 0);
    final String second = UploadDraftStore.idForBatch(1, 1);

    /// Lets file reads and the batch queue run while frames go on.
    Future<void> settle(WidgetTester tester) async {
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    /// Opens the editor, or the upload screen that [upload] builds, on a resumed batch. The stores are in memory.
    Future<void> open(WidgetTester tester, {Widget Function()? upload}) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      tester.view.physicalSize = const Size(500, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'maker'
        ..loggedIn = true;
      addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
      const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
      drafts = _FakeDraftStore();
      batch = (await tester.runAsync(() async {
        final Uint8List png = await _png();
        final List<UploadDraft> saved = <UploadDraft>[
          for (int i = 0; i < 2; i++)
            await drafts.save(
              owner: 'maker',
              draftId: UploadDraftStore.idForBatch(1, i),
              selectedFile: photos[i]..writeAsBytesSync(png),
              metadata: const SubmissionMetadata(),
            ),
        ];
        return UploadBatch.resume(saved, drafts);
      }))!;
      copies = batch.current.parent;
      addTearDown(() {
        try {
          copies.deleteSync(recursive: true);
        } on FileSystemException {
          // The closed screen deletes the same folder, sometimes at the same moment.
        }
      });
      router = _FlowRouter(
        edit: () => EditWallScreen(image: batch.current, batch: batch),
        upload: upload ?? () => const Scaffold(body: Text('upload-stub')),
      );
      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router.config(),
        ),
      );
      await router.navigatePath('/');
      await tester.pumpAndSettle();
      unawaited(
        router.push<Object?>(
          upload == null
              ? EditWallRoute(image: batch.current, batch: batch)
              : UploadWallRoute(image: batch.current, batch: batch),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }

    Future<void> ready(WidgetTester tester) async {
      await waitForRealIo(
        tester,
        () => find.text('Ready to submit').evaluate().isNotEmpty,
        reason: 'the upload screen',
        pumpDuration: const Duration(milliseconds: 16),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<Completer<Uint8List?>> startEdit(WidgetTester tester) async {
      final ImageEditorPlatform previous = ImageEditorPlatform.instance;
      final _HeldImageEditor editor = _HeldImageEditor();
      ImageEditorPlatform.instance = editor;
      addTearDown(() => ImageEditorPlatform.instance = previous);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(editor.calls, 1);
      return editor.result;
    }

    testWidgets('its copies go when the editor or the upload screen is removed without a question', (tester) async {
      await open(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await waitForRealIo(tester, () => !copies.existsSync(), reason: 'the copies of the editor to go');

      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
        ),
      );
      await ready(tester);
      expect(copies.existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await waitForRealIo(tester, () => !copies.existsSync(), reason: 'the copies of the upload screen to go');
      expect(drafts.saved.keys, contains(second));
    });

    testWidgets('its copies survive the step from the editor to the upload screen', (tester) async {
      await open(tester);
      final Completer<Uint8List?> edited = await startEdit(tester);
      edited.complete(Uint8List.fromList(<int>[9]));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.text('upload-stub'), findsOneWidget);
      expect(find.byType(EditWallScreen), findsNothing);
      expect(batch.current.readAsBytesSync(), <int>[9]);
    });

    testWidgets('Back while the edit runs does not open the upload screen', (tester) async {
      await open(tester);
      final Completer<Uint8List?> edited = await startEdit(tester);
      await tester.binding.handlePopRoute();
      edited.complete(Uint8List.fromList(<int>[9]));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('upload-stub'), findsNothing);
      expect(find.text('host'), findsOneWidget);
      await waitForRealIo(tester, () => !copies.existsSync(), reason: 'the working copies to go');
      expect(drafts.saved.keys, <String>[first, second]);
    });

    testWidgets('a double Skip and a late answer leave the next photo alone', (tester) async {
      final _HeldDefaults defaults = _HeldDefaults();
      final Completer<void> deleting = Completer<void>();
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
          defaultsStoreForTesting: defaults,
          uploadFileForTesting: ({required isThumbnail}) async {
            if (isThumbnail) throw StateError('offline');
            return const GitHubContent(downloadUrl: 'https://example.test/w', path: 'w.jpg', sha: 's');
          },
          deleteFileForTesting: ({required path, required sha}) => deleting.future,
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Upload did not finish'), findsOneWidget);
      await tester.tap(find.text('Use last details'));
      await tester.tap(find.text('Skip this wallpaper'));
      await tester.tap(find.text('Skip this wallpaper'));
      deleting.complete();
      await tester.idle();
      defaults.result.complete(const SubmissionMetadata(category: 'Nature', tags: <String>['forest']));
      await tester.idle();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.byType(EditWallScreen), findsOneWidget);
      expect(batch.index, 1);
      expect(batch.outcomes, <UploadItemOutcome>[UploadItemOutcome.failed, UploadItemOutcome.pending]);
      expect(drafts.saved.keys, contains(second));
      expect(copies.existsSync(), isTrue);
    });

    testWidgets('Try again while a skipped photo is deleted does not send it or drop the next photo', (tester) async {
      final Completer<void> deleting = Completer<void>();
      final Completer<WallSubmissionResult> sent = Completer<WallSubmissionResult>();
      bool offline = true;
      int records = 0;
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
          defaultsStoreForTesting: _HeldDefaults(),
          uploadFileForTesting: ({required isThumbnail}) async {
            if (isThumbnail && offline) throw StateError('offline');
            return GitHubContent(downloadUrl: 'https://example.test/$isThumbnail', path: '$isThumbnail', sha: 's');
          },
          deleteFileForTesting: ({required path, required sha}) => deleting.future,
          createRecordForTesting: () {
            records++;
            return sent.future;
          },
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      offline = false;
      await tester.tap(find.text('Skip this wallpaper'));
      await tester.pump();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      deleting.complete();
      await settle(tester);
      sent.complete(WallSubmissionResult.submitted);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(records, 0);
      expect(find.byType(EditWallScreen), findsOneWidget);
      expect(batch.index, 1);
      expect(drafts.saved.keys, contains(second));
    });

    testWidgets('nothing else runs while a Skip of an unconfirmed photo waits for the saved batch', (tester) async {
      final Completer<void> storeBusy = Completer<void>();
      final Completer<WallSubmissionResult> sent = Completer<WallSubmissionResult>();
      int records = 0;
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
          defaultsStoreForTesting: _HeldDefaults(),
          uploadFileForTesting: ({required isThumbnail}) async =>
              GitHubContent(downloadUrl: 'https://example.test/$isThumbnail', path: '$isThumbnail', sha: 's'),
          createRecordForTesting: () {
            if (records++ == 0) throw StateError('offline');
            return sent.future;
          },
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      unawaited(batch.replaceCurrent<void>((_) => storeBusy.future));
      await tester.tap(find.text('Skip this wallpaper'));
      await tester.pump();

      await tester.tap(find.text('Check review status'));
      await tester.pump();
      expect(
        analytics.events.whereType<UploadFlowInteractionEvent>().map((event) => event.action),
        isNot(contains('check_review_status')),
      );

      await tester.tap(find.text('Retry submit'));
      await tester.pump();
      storeBusy.complete();
      await settle(tester);
      sent.complete(WallSubmissionResult.submitted);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(drafts.saved.keys, contains(second), reason: 'a late answer must not drop the next photo');
      expect(records, 1);
      expect(find.byType(EditWallScreen), findsOneWidget);
      expect(batch.index, 1);
    });

    testWidgets('a double Skip before anything is uploaded skips one photo', (tester) async {
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Skip this wallpaper'));
      await tester.tap(find.text('Skip this wallpaper'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.byType(EditWallScreen), findsOneWidget);
      expect(batch.outcomes, <UploadItemOutcome>[UploadItemOutcome.skipped, UploadItemOutcome.pending]);
      expect(drafts.saved.keys, contains(second));
    });

    testWidgets('Skip works again after the uploaded files could not be deleted', (tester) async {
      bool failDelete = true;
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
          uploadFileForTesting: ({required isThumbnail}) async {
            if (isThumbnail) throw StateError('offline');
            return const GitHubContent(downloadUrl: 'https://example.test/w', path: 'w.jpg', sha: 's');
          },
          deleteFileForTesting: ({required path, required sha}) async {
            if (failDelete) throw StateError('offline');
          },
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Skip this wallpaper'));
      await settle(tester);
      expect(batch.index, 0);

      failDelete = false;
      await tester.tap(find.text('Skip this wallpaper'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(batch.index, 1);
    });

    testWidgets('Skip stays on the photo when its waiting copy cannot be deleted, and works again', (tester) async {
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts..failSave = true,
        ),
      );
      await ready(tester);
      drafts.failDiscard = true;
      await tester.tap(find.text('Skip this wallpaper'));
      await settle(tester);
      expect(batch.index, 0);
      expect(drafts.saved, hasLength(2));

      drafts.failDiscard = false;
      await tester.tap(find.text('Skip this wallpaper'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(batch.index, 1);
      expect(drafts.saved.keys, <String>[second]);
    });

    testWidgets('Try again does not prepare a photo that is being skipped', (tester) async {
      int prepared = 0;
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () {
            prepared++;
            return Future<void>.error(StateError('unreadable'));
          },
          draftStoreForTesting: drafts,
        ),
      );
      expect(prepared, 1);
      final Completer<void> skipping = drafts.holdDiscard = Completer<void>();
      await tester.tap(find.text('Skip this wallpaper'));
      await tester.pump();
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(prepared, 1);

      skipping.complete();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(batch.index, 1);
    });

    testWidgets('a photo sent from a closed screen does not wait any more', (tester) async {
      final Completer<WallSubmissionResult> sent = Completer<WallSubmissionResult>();
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts..failSave = true,
          defaultsStoreForTesting: _HeldDefaults(),
          uploadFileForTesting: ({required isThumbnail}) async =>
              GitHubContent(downloadUrl: 'https://example.test/$isThumbnail', path: '$isThumbnail', sha: 's'),
          createRecordForTesting: () => sent.future,
        ),
      );
      await ready(tester);
      await tester.tap(find.text('Upload'));
      await tester.pump();
      await tester.pump();
      expect(drafts.saved.keys, <String>[first, second], reason: 'the edited copy could not be saved');
      await tester.pumpWidget(const SizedBox.shrink());
      sent.complete(WallSubmissionResult.submitted);
      await waitForRealIo(tester, () => !drafts.saved.containsKey(first), reason: 'the sent photo to go');
      expect(drafts.saved.keys, <String>[second]);
    });

    testWidgets('a save that waited does not write the draft of an account that is gone', (tester) async {
      final Completer<void> storeBusy = Completer<void>();
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
        ),
      );
      await ready(tester);
      final int before = drafts.saves;
      unawaited(batch.replaceCurrent<void>((_) => storeBusy.future));
      await tester.enterText(find.byType(TextField).first, 'Dunes');
      await tester.pump();
      app_state.prismUser = app_constants.createGuestPrismUser();
      storeBusy.complete();
      await settle(tester);

      expect(drafts.saves, before);
    });

    testWidgets('an edit made during a discard does not bring the draft back', (tester) async {
      await open(
        tester,
        upload: () => UploadWallScreen(
          image: batch.current,
          batch: batch,
          prepareImageForTesting: () async {},
          draftStoreForTesting: drafts,
        ),
      );
      await ready(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      final Completer<void> discarding = drafts.holdDiscard = Completer<void>();
      final int discards = drafts.discards;
      await tester.tap(find.text('Discard'));
      await waitForRealIo(tester, () => drafts.discards > discards, reason: 'the discard to start');
      tester.widget<TextField>(find.byType(TextField, skipOffstage: false).first).onChanged!('Dunes');
      discarding.complete();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(UploadWallScreen), findsNothing);
      expect(drafts.saved.keys, <String>[second]);
    });
  });
}

class _FlowRouter extends AppRouter {
  _FlowRouter({required this.edit, required this.upload});

  final Widget Function() edit;
  final Widget Function() upload;

  @override
  List<AutoRoute> get routes => <AutoRoute>[
    AutoRoute(
      path: '/',
      page: PageInfo('Host', builder: (_) => const Scaffold(body: Text('host'))),
    ),
    AutoRoute(
      path: '/edit',
      page: PageInfo(EditWallRoute.name, builder: (_) => edit()),
    ),
    AutoRoute(
      path: '/upload',
      page: PageInfo(UploadWallRoute.name, builder: (_) => upload()),
    ),
  ];
}

class _HeldImageEditor extends ImageEditorPlatform {
  final Completer<Uint8List?> result = Completer<Uint8List?>();
  int calls = 0;

  @override
  Future<Uint8List?> editImage({required Uint8List image, required ImageEditorOption imageEditorOption}) {
    calls++;
    return result.future;
  }

  @override
  Future<Uint8List?> editFileImage({required File file, required ImageEditorOption imageEditorOption}) =>
      throw UnimplementedError();

  @override
  Future<File?> editFileImageAndGetFile({required File file, required ImageEditorOption imageEditorOption}) =>
      throw UnimplementedError();

  @override
  Future<File> editImageAndGetFile({required Uint8List image, required ImageEditorOption imageEditorOption}) =>
      throw UnimplementedError();

  @override
  Future<File?> mergeToFile({required ImageMergeOption option}) => throw UnimplementedError();

  @override
  Future<Uint8List?> mergeToMemory({required ImageMergeOption option}) => throw UnimplementedError();
}

class _HeldDefaults extends LastSubmissionDefaultsStore {
  final Completer<SubmissionMetadata?> result = Completer<SubmissionMetadata?>();

  @override
  Future<SubmissionMetadata?> read(String owner) => result.future;

  @override
  Future<void> save(String owner, SubmissionMetadata metadata) async {}
}

class _FakeDraftStore extends UploadDraftStore {
  final Map<String, UploadDraft> saved = <String, UploadDraft>{};
  bool failDiscard = false;
  bool failSave = false;
  Completer<void>? holdDiscard;
  int discards = 0;
  int saves = 0;

  @override
  Future<UploadDraft?> latestForOwner(String owner) async => null;

  @override
  Future<List<UploadDraft>> latestBatchForOwner(String owner) async => saved.values.toList();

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
    if (failSave) throw const UploadDraftLimitException('full');
    saves++;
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
  Future<void> discard({required String owner, required String draftId}) async {
    discards++;
    if (failDiscard) throw const FileSystemException('disk error');
    saved.remove(draftId);
    await holdDiscard?.future;
  }

  @override
  Future<void> clearForUser(String userId) async => saved.removeWhere((_, UploadDraft d) => d.owner == userId);
}
