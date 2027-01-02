import 'dart:io';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_session.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingRecordStore extends Fake implements DurableJsonStore {
  @override
  Future<Map<String, Object?>?> read(String key) async => null;

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async => <String, Map<String, Object?>>{};

  @override
  Future<void> write(String key, Map<String, Object?> value) async => throw StateError('disk full');
}

/// Deleting the record with the key [undeletable] fails.
class _StuckRecordStore extends DurableJsonStore {
  _StuckRecordStore(super.name, {super.directory});

  String? undeletable;

  @override
  Future<void> delete(String key) async {
    if (key == undeletable) throw const FileSystemException('disk error');
    await super.delete(key);
  }
}

/// Whether [directory] can be listed. Root can list it whatever its permissions are.
bool _canList(Directory directory) {
  try {
    directory.listSync();
    return true;
  } on FileSystemException {
    return false;
  }
}

void main() {
  late Directory root;
  late Directory recordsDirectory;
  late Directory filesDirectory;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prism-upload-draft-test');
    recordsDirectory = Directory('${root.path}/records');
    filesDirectory = Directory('${root.path}/draft-files');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  for (final removed in [false, true]) {
    test('challenge removal survives restart and legacy drafts default to not removed: $removed', () async {
      final records = DurableJsonStore('upload_test', directory: recordsDirectory);
      final drafts = UploadDraftStore(store: records, directory: filesDirectory);
      final image = File('${root.path}/selected.png')..writeAsBytesSync([1, 2, 3]);
      await drafts.save(
        owner: 'account',
        draftId: 'image',
        selectedFile: image,
        metadata: const SubmissionMetadata(title: 'Kept title'),
      );
      final record = (await records.read('draft/account/image'))!;
      final metadata = Map<String, Object?>.from(record['metadata']! as Map);
      if (removed) {
        metadata['challengeRemoved'] = true;
      } else {
        metadata.remove('challengeRemoved');
      }
      await records.write('draft/account/image', {...record, 'metadata': metadata});
      final restarted = UploadDraftStore(
        store: DurableJsonStore('upload_test', directory: recordsDirectory),
        directory: filesDirectory,
      );
      final restored = (await restarted.read(owner: 'account', draftId: 'image'))!;
      expect(restored.metadata.challengeRemoved, removed);
      await restarted.save(
        owner: 'account',
        draftId: 'image',
        selectedFile: restored.file,
        metadata: restored.metadata.copyWith(title: 'Edited'),
      );
      final resaved = (await restarted.read(owner: 'account', draftId: 'image'))!;
      expect(resaved.metadata.challengeRemoved, removed);
      expect(resaved.metadata.title, 'Edited');
    });
  }

  test('the same selected image bytes have the same draft id across file paths', () async {
    final first = File('${root.path}/camera.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final second = await first.copy('${root.path}/gallery.png');

    expect(
      UploadDraftStore.idForBytes(await first.readAsBytes()),
      UploadDraftStore.idForBytes(await second.readAsBytes()),
    );
    expect(
      UploadDraftStore.idForBytes(<int>[4, 3, 2, 1]),
      isNot(UploadDraftStore.idForBytes(await first.readAsBytes())),
    );
  });

  test('owns a file and restores metadata after the store is reopened', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final UploadDraftStore firstRun = UploadDraftStore(
      store: DurableJsonStore('upload_test', directory: recordsDirectory),
      directory: filesDirectory,
    );
    final String draftId = UploadDraftStore.idForBytes(await original.readAsBytes());
    final UploadDraft saved = await firstRun.save(
      owner: 'account-a',
      draftId: draftId,
      selectedFile: original,
      metadata: const SubmissionMetadata(
        title: 'Aurora',
        description: 'Lights above the forest',
        category: 'Nature',
        tags: <String>['night'],
        requestId: 'r1',
        requestText: 'Northern lights',
        challengeId: '2026-10-26',
        challengeTheme: 'Quiet oceans',
      ),
      session: const UploadSession(
        operationId: 'retry-original',
        logicalId: 'NEWLOGICAL',
        rejectedDocId: 'wall_old.png',
        previousReason: 'Remove the border',
        fileName: 'uid_123_image.png',
        submissionAttempted: true,
        original: GitHubContent(
          downloadUrl: '',
          path: 'uid_123_image.png',
          sha: 'original',
          sourceKind: UploadSourceKind.owned,
        ),
        thumbnail: GitHubContent(
          downloadUrl: 'https://example.test/thumb',
          path: 'thumb_uid_123_image.png',
          sha: 'thumb',
          sourceKind: UploadSourceKind.owned,
        ),
      ),
    );
    await original.delete();

    final UploadDraftStore afterRestart = UploadDraftStore(
      store: DurableJsonStore('upload_test', directory: recordsDirectory),
      directory: filesDirectory,
    );
    final UploadDraft? restored = await afterRestart.read(owner: 'account-a', draftId: draftId);

    expect(restored, isNotNull);
    expect(restored!.file.path, saved.file.path);
    expect(await restored.file.readAsBytes(), <int>[1, 2, 3, 4]);
    expect(restored.metadata.title, 'Aurora');
    expect(restored.metadata.description, 'Lights above the forest');
    expect(restored.session!.operationId, 'retry-original');
    expect(restored.session!.rejectedDocId, 'wall_old.png');
    expect(restored.session!.previousReason, 'Remove the border');
    expect(restored.session!.submissionAttempted, isTrue);
    expect(restored.session!.original!.downloadUrl, '');
    expect(restored.session!.original!.sourceKind, UploadSourceKind.owned);
    expect(restored.session!.thumbnail!.sha, 'thumb');
    expect(restored.metadata.category, 'Nature');
    expect(restored.metadata.tags, <String>['night']);
    expect(restored.metadata.requestId, 'r1');
    expect(restored.metadata.requestText, 'Northern lights');
    expect(restored.metadata.challengeId, '2026-10-26');
    expect(restored.metadata.challengeTheme, 'Quiet oceans');
    expect(await afterRestart.read(owner: 'account-b', draftId: draftId), isNull);
  });

  test('creates a missing nested draft directory on first save', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final Directory nestedFiles = Directory('${root.path}/app-support/prism/offline/upload_drafts');
    final UploadDraftStore drafts = UploadDraftStore(
      store: DurableJsonStore('upload_test_nested', directory: recordsDirectory),
      directory: nestedFiles,
    );

    final UploadDraft saved = await drafts.save(
      owner: 'guest',
      draftId: 'draft-1',
      selectedFile: original,
      metadata: const SubmissionMetadata(title: 'First install'),
    );

    expect(await saved.file.exists(), isTrue);
    expect(await nestedFiles.exists(), isTrue);
  });

  test('rejects files above the per-draft byte limit before copying', () async {
    final File original = File('${root.path}/too-large.png');
    final RandomAccessFile handle = await original.open(mode: FileMode.writeOnly);
    await handle.setPosition(UploadDraftStore.maxDraftFileBytes);
    await handle.writeByte(1);
    await handle.close();
    final UploadDraftStore drafts = UploadDraftStore(
      store: DurableJsonStore('upload_test_limit', directory: recordsDirectory),
      directory: filesDirectory,
    );

    await expectLater(
      drafts.save(owner: 'guest', draftId: 'too-large', selectedFile: original, metadata: const SubmissionMetadata()),
      throwsA(isA<UploadDraftLimitException>()),
    );
    expect(await filesDirectory.exists(), isFalse);
  });

  test('removes abandoned temporary and unreferenced draft files during repair', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    await filesDirectory.create(recursive: true);
    final Directory files = Directory('${filesDirectory.path}/files')..createSync();
    final File partial = File('${files.path}/interrupted.part')..writeAsBytesSync(<int>[1]);
    final File orphan = File('${files.path}/orphan.image')..writeAsBytesSync(<int>[2]);
    final UploadDraftStore drafts = UploadDraftStore(
      store: DurableJsonStore('upload_test_repair', directory: recordsDirectory),
      directory: filesDirectory,
    );

    await drafts.save(owner: 'guest', draftId: 'draft-1', selectedFile: original, metadata: const SubmissionMetadata());

    expect(await partial.exists(), isFalse);
    expect(await orphan.exists(), isFalse);
  });

  test('keeps every draft photo when the record folder cannot be listed', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    UploadDraftStore open() => UploadDraftStore(
      store: DurableJsonStore('upload_test_unlistable', directory: recordsDirectory),
      directory: filesDirectory,
    );
    Future<void> save(String id) =>
        open().save(owner: 'guest', draftId: id, selectedFile: original, metadata: const SubmissionMetadata());
    await save('draft-1');
    final List<FileSystemEntity> photos = Directory('${filesDirectory.path}/files').listSync();
    expect(photos, hasLength(1));

    // Write and enter, but no list.
    Process.runSync('chmod', <String>['300', recordsDirectory.path]);
    addTearDown(() => Process.runSync('chmod', <String>['700', recordsDirectory.path]));
    if (_canList(recordsDirectory)) {
      markTestSkipped('this user, such as root, can list every directory');
      return;
    }
    await expectLater(save('draft-2'), throwsA(isA<FileSystemException>()));

    expect(File(photos.single.path).existsSync(), isTrue);
  }, skip: Platform.isWindows ? 'needs POSIX permissions' : null);

  test('clears only records and owned files for the requested user', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final DurableJsonStore records = DurableJsonStore('upload_test', directory: recordsDirectory);
    final UploadDraftStore drafts = UploadDraftStore(store: records, directory: filesDirectory);
    final String draftId = UploadDraftStore.idForBytes(await original.readAsBytes());
    final UploadDraft a = await drafts.save(
      owner: 'account-a',
      draftId: draftId,
      selectedFile: original,
      metadata: const SubmissionMetadata(title: 'A'),
    );
    final UploadDraft b = await drafts.save(
      owner: 'account-b',
      draftId: draftId,
      selectedFile: original,
      metadata: const SubmissionMetadata(title: 'B'),
    );

    await drafts.clearForUser('account-a');

    expect(await drafts.read(owner: 'account-a', draftId: draftId), isNull);
    expect(await drafts.read(owner: 'account-b', draftId: draftId), isNotNull);
    expect(await a.file.exists(), isFalse);
    expect(await b.file.exists(), isTrue);
  });

  test('finds the latest resumable draft only for the requested owner', () async {
    final File first = File('${root.path}/first.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final File second = File('${root.path}/second.png')..writeAsBytesSync(<int>[5, 6, 7, 8]);
    final UploadDraftStore drafts = UploadDraftStore(
      store: DurableJsonStore('upload_test_latest', directory: recordsDirectory),
      directory: filesDirectory,
    );
    await drafts.save(
      owner: 'account-a',
      draftId: 'first',
      selectedFile: first,
      metadata: const SubmissionMetadata(title: 'Old private draft'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await drafts.save(
      owner: 'account-a',
      draftId: 'second',
      selectedFile: second,
      metadata: const SubmissionMetadata(title: 'Latest draft'),
    );
    await drafts.save(
      owner: 'account-b',
      draftId: 'other-user',
      selectedFile: first,
      metadata: const SubmissionMetadata(title: 'Other account'),
    );

    final UploadDraft? latestA = await drafts.latestForOwner('account-a');
    final UploadDraft? latestB = await drafts.latestForOwner('account-b');

    expect(latestA?.draftId, 'second');
    expect(latestA?.metadata.title, 'Latest draft');
    expect(latestB?.draftId, 'other-user');
    expect(await drafts.latestForOwner(UploadDraftStore.guestOwner), isNull);
  });

  group('a draft that replaces a waiting photo, whose first delete fails,', () {
    final String waiting = UploadDraftStore.idForBatch(1, 0);
    late _StuckRecordStore records;
    late UploadDraftStore store;

    setUp(() async {
      final File selected = File('${root.path}/selected.jpg')..writeAsBytesSync(<int>[1, 2, 3]);
      records = _StuckRecordStore('replace_test', directory: recordsDirectory);
      store = UploadDraftStore(store: records, directory: filesDirectory);
      await store.save(owner: 'maker', draftId: waiting, selectedFile: selected, metadata: const SubmissionMetadata());
      records.undeletable = 'draft/maker/$waiting';
      await store.save(
        owner: 'maker',
        draftId: 'edited',
        selectedFile: selected,
        metadata: const SubmissionMetadata(),
        replacedDraftId: waiting,
      );
      expect(await records.readAll(), hasLength(2), reason: 'the delete must fail for these tests to mean anything');
    });

    test('keeps every lookup and save working while the delete still fails', () async {
      expect((await store.latestForOwner('maker'))?.draftId, 'edited');
      expect(await store.read(owner: 'maker', draftId: 'edited'), isNotNull);
      expect(await store.latestBatchForOwner('maker'), isEmpty);
      final File next = File('${root.path}/next.jpg')..writeAsBytesSync(<int>[4, 5]);
      await store.save(owner: 'maker', draftId: 'next', selectedFile: next, metadata: const SubmissionMetadata());
      expect(await store.latestBatchForOwner('maker'), isEmpty);
    });

    test('does not hide an older batch while the delete still fails', () async {
      final String older = UploadDraftStore.idForBatch(0, 0);
      final File photo = File('${root.path}/older.jpg')..writeAsBytesSync(<int>[6, 7]);
      await store.save(owner: 'maker', draftId: older, selectedFile: photo, metadata: const SubmissionMetadata());

      expect((await store.latestBatchForOwner('maker')).map((UploadDraft draft) => draft.draftId), <String>[older]);
    });

    test('takes it along at the next read', () async {
      records.undeletable = null;

      expect(await store.latestBatchForOwner('maker'), isEmpty);
      expect((await store.latestForOwner('maker'))?.draftId, 'edited');
      expect(Directory('${filesDirectory.path}/files').listSync(), hasLength(1));
    });

    test('takes it along when it is discarded first', () async {
      await expectLater(
        store.discard(owner: 'maker', draftId: 'edited'),
        throwsA(isA<FileSystemException>()),
        reason: 'the caller can try again',
      );
      records.undeletable = null;
      await store.discard(owner: 'maker', draftId: 'edited');

      expect(await store.latestForOwner('maker'), isNull);
      expect(await store.latestBatchForOwner('maker'), isEmpty);
    });

    test('leaves it alone when its own photo is gone', () async {
      records.undeletable = null;
      final Map<String, Object?> edited = (await records.read('draft/maker/edited'))!;
      File('${filesDirectory.path}/${edited['file']}').deleteSync();

      expect((await store.latestBatchForOwner('maker')).single.draftId, waiting);
      expect(await store.latestForOwner('maker'), isNull);
    });
  });

  test('a replaced photo leaves no file behind, so clearing the account removes all of them', () async {
    final File selected = File('${root.path}/selected.jpg')..writeAsBytesSync(<int>[1, 2, 3]);
    final UploadDraftStore store = UploadDraftStore(
      store: DurableJsonStore('replace_file_test', directory: recordsDirectory),
      directory: filesDirectory,
    );
    final String waiting = UploadDraftStore.idForBatch(1, 0);
    await store.save(owner: 'maker', draftId: waiting, selectedFile: selected, metadata: const SubmissionMetadata());
    await store.save(
      owner: 'maker',
      draftId: 'edited',
      selectedFile: selected,
      metadata: const SubmissionMetadata(),
      replacedDraftId: waiting,
    );

    await store.clearForUser('maker');
    expect(Directory('${filesDirectory.path}/files').listSync(), isEmpty);
  });

  test('a discard is done when only the photo file cannot be deleted', () async {
    final Directory root = await Directory.systemTemp.createTemp('prism-draft-discard-');
    final Directory files = Directory('${root.path}/drafts/files');
    addTearDown(() {
      Process.runSync('chmod', <String>['u+w', files.path]);
      return root.delete(recursive: true);
    });
    final File selected = File('${root.path}/selected.jpg')..writeAsBytesSync(<int>[1, 2, 3]);
    final UploadDraftStore store = UploadDraftStore(
      store: DurableJsonStore('discard_test', directory: Directory('${root.path}/records')),
      directory: Directory('${root.path}/drafts'),
    );
    await store.save(owner: 'maker', draftId: 'd1', selectedFile: selected, metadata: const SubmissionMetadata());

    Process.runSync('chmod', <String>['u-w', files.path]);
    await store.discard(owner: 'maker', draftId: 'd1');
    expect(files.listSync(), hasLength(1), reason: 'the file delete must fail for this test to mean anything');

    Process.runSync('chmod', <String>['u+w', files.path]);
    expect(await store.read(owner: 'maker', draftId: 'd1'), isNull);
    expect(files.listSync(), isEmpty);
  });

  test('does not report a draft saved when its metadata write fails', () async {
    final File original = File('${root.path}/selected.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final UploadDraftStore drafts = UploadDraftStore(store: _FailingRecordStore(), directory: filesDirectory);

    await expectLater(
      drafts.save(
        owner: 'guest',
        draftId: 'draft-1',
        selectedFile: original,
        metadata: const SubmissionMetadata(title: 'Local draft'),
      ),
      throwsA(isA<StateError>()),
    );
    expect(await filesDirectory.list(recursive: true).any((entity) => entity is File), isFalse);
  });

  test('a draft keeps its scheduled release instant as the same UTC time after restart', () async {
    final File original = File('${root.path}/scheduled.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final DurableJsonStore records = DurableJsonStore('upload_test_release', directory: recordsDirectory);
    final UploadDraftStore drafts = UploadDraftStore(store: records, directory: filesDirectory);
    await drafts.save(
      owner: 'account',
      draftId: 'scheduled',
      selectedFile: original,
      metadata: SubmissionMetadata(title: 'Later', releaseAt: DateTime.utc(2026, 11, 20, 12, 30)),
    );

    final UploadDraftStore restarted = UploadDraftStore(
      store: DurableJsonStore('upload_test_release', directory: recordsDirectory),
      directory: filesDirectory,
    );
    final UploadDraft restored = (await restarted.read(owner: 'account', draftId: 'scheduled'))!;

    expect(restored.metadata.releaseAt, DateTime.utc(2026, 11, 20, 12, 30));
    expect(restored.metadata.releaseAt!.isUtc, isTrue);
  });

  test('a draft without a release time restores a null releaseAt', () async {
    final File original = File('${root.path}/immediate.png')..writeAsBytesSync(<int>[1, 2, 3, 4]);
    final UploadDraftStore drafts = UploadDraftStore(
      store: DurableJsonStore('upload_test_no_release', directory: recordsDirectory),
      directory: filesDirectory,
    );
    await drafts.save(
      owner: 'account',
      draftId: 'immediate',
      selectedFile: original,
      metadata: const SubmissionMetadata(title: 'Now'),
    );

    final UploadDraft restored = (await drafts.read(owner: 'account', draftId: 'immediate'))!;

    expect(restored.metadata.releaseAt, isNull);
  });
}
