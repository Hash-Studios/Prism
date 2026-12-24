import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_session.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/edit_wall_screen.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
  setUp(() => AnalyticsRuntime.instance = FakeAppAnalytics());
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
    await waitForRealIo(tester, () => !copies.existsSync(), reason: 'the working copies to go');
  }, timeout: const Timeout(Duration(minutes: 1)));
}

class _FakeDraftStore extends UploadDraftStore {
  final Map<String, UploadDraft> saved = <String, UploadDraft>{};
  bool failDiscard = false;
  int discards = 0;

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
  }) async => saved[draftId] = UploadDraft(
    owner: owner,
    draftId: draftId,
    file: selectedFile,
    metadata: metadata,
    session: session,
    creatorPrice: creatorPrice,
  );

  @override
  Future<void> discard({required String owner, required String draftId}) async {
    discards++;
    if (failDiscard) throw const FileSystemException('disk error');
    saved.remove(draftId);
  }

  @override
  Future<void> clearForUser(String userId) async => saved.removeWhere((_, UploadDraft d) => d.owner == userId);
}
