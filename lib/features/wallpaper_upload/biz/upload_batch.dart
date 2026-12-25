import 'dart:async';
import 'dart:io';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';

/// Most images one Prism Pro batch can hold.
const int maxProBatchSize = 10;

/// How many images the picker may return. Free users get what is left of this week's quota.
int uploadPickLimit({required bool isPremium, required int remainingFree}) =>
    isPremium ? maxProBatchSize : remainingFree.clamp(0, UploadQuota.freeUploadsPerWeek);

enum UploadItemOutcome { pending, submitted, skipped, failed }

/// A queue of picked images that go through the single-upload screens one after the other.
class UploadBatch {
  UploadBatch(List<File> files, {this.challengeSeed})
    : assert(files.isNotEmpty),
      files = List<File>.unmodifiable(files),
      outcomes = List<UploadItemOutcome>.filled(files.length, UploadItemOutcome.pending);

  /// Reopens saved photos. They are copied first, because the editor writes into the file it opens.
  static Future<UploadBatch> resume(List<UploadDraft> drafts, UploadDraftStore store) async {
    final Directory folder = await Directory.systemTemp.createTemp('upload_batch');
    final List<File> copies;
    try {
      copies = <File>[
        for (final UploadDraft draft in drafts)
          await draft.file.copy('${folder.path}/${draft.file.uri.pathSegments.last}'),
      ];
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
    final SubmissionMetadata metadata = drafts.first.metadata;
    final UploadBatch batch = UploadBatch(
      copies,
      challengeSeed: metadata.challengeId.isEmpty
          ? null
          : ChallengeSeed(id: metadata.challengeId, theme: metadata.challengeTheme),
    );
    batch
      .._store = store
      .._owner = drafts.first.owner
      .._copies = folder;
    for (final (int i, UploadDraft draft) in drafts.indexed) {
      batch._savedIds[i] = draft.draftId;
    }
    return batch;
  }

  final List<File> files;
  ChallengeSeed? challengeSeed;
  final List<UploadItemOutcome> outcomes;
  ({int coins, String ownerId})? confirmedUploadAward;

  /// The release time of the last submitted wall, so a set picked together can go live together.
  DateTime? releaseAt;
  int index = 0;

  late final List<String?> _savedIds = List<String?>.filled(total, null);
  late UploadDraftStore _store;
  String _owner = '';

  /// Holds the working copies of a resumed batch. Null for a batch that was just picked.
  Directory? _copies;
  Future<void> _storeWork = Future<void>.value();
  bool _savedWithChallenge = false;

  /// Saves the photos on this device, so an app close does not lose the ones that wait. The draft store has a size cap,
  /// so a photo can stay unsaved: [waiting] tells how many.
  void keepUnsent(UploadDraftStore store, String owner) {
    if (!isMulti) return;
    _store = store;
    _owner = owner;
    final int batchKey = DateTime.now().microsecondsSinceEpoch;
    final SubmissionMetadata metadata = SubmissionMetadata(
      challengeId: challengeSeed?.id ?? '',
      challengeTheme: challengeSeed?.theme ?? '',
    );
    final int generation = UploadDraftStore.ownerGeneration(owner);
    for (final (int i, File file) in files.indexed) {
      _queue(() async {
        if (UploadDraftStore.ownerGeneration(owner) != generation) {
          throw const UploadDraftSupersededException('The account was cleared before this photo was saved.');
        }
        final String id = UploadDraftStore.idForBatch(batchKey, i);
        await store.save(owner: owner, draftId: id, selectedFile: file, metadata: metadata);
        _savedIds[i] = id;
      }).ignore();
    }
  }

  /// Takes the rest of the batch out of the challenge, also for the photos that wait on this device.
  void removeChallenge() {
    if (challengeSeed == null) return;
    challengeSeed = null;
    _savedWithChallenge = true;
    _queue(_dropSavedChallenge).ignore();
  }

  /// A photo that fails keeps [_savedWithChallenge] set, so [waiting] tries again before the person can leave.
  Future<void> _dropSavedChallenge() async {
    bool failed = false;
    for (final String id in _savedIds.skip(index).whereType<String>()) {
      try {
        final UploadDraft? draft = await _store.read(owner: _owner, draftId: id);
        if (draft == null || draft.metadata.challengeId.isEmpty) continue;
        await _store.save(
          owner: _owner,
          draftId: id,
          selectedFile: draft.file,
          metadata: draft.metadata.copyWith(challengeId: '', challengeTheme: ''),
        );
      } catch (error, stackTrace) {
        failed = true;
        logger.w('A waiting photo keeps its challenge', tag: 'Upload', error: error, stackTrace: stackTrace);
      }
    }
    _savedWithChallenge = failed;
  }

  /// Runs [save], which stores the edited current photo in place of its waiting copy. [save] gets the id of that copy. If
  /// [save] fails, the waiting copy stays.
  Future<T> replaceCurrent<T>(Future<T> Function(String? waitingId) save) {
    final int i = index;
    return _queue(() async {
      final T saved = await save(_savedIds[i]);
      _savedIds[i] = null;
      return saved;
    });
  }

  /// Deletes the working copies of a resumed batch. Call it when the batch flow ends. The saved photos stay.
  void close() => _queue(() async {
    final Directory? copies = _copies;
    _copies = null;
    await copies?.delete(recursive: true);
  }).ignore();

  /// The current photo is finished or thrown away, so its waiting copy goes. Fails when the copy cannot be deleted.
  Future<void> releaseCurrent() {
    final int done = index;
    return _queue(() => _discardSaved(done));
  }

  /// Throws away every photo that still waits. Fails when one cannot be deleted. A second call takes up the rest.
  Future<void> discardUnsent() {
    final int first = index;
    return _queue(() async {
      for (int i = first; i < total; i++) {
        await _discardSaved(i);
      }
    });
  }

  /// How many photos from [from] on are saved on this device, and how many would be lost.
  Future<({int saved, int lost})> waiting({required int from}) async {
    await _storeWork;
    if (_savedWithChallenge) await _queue(_dropSavedChallenge);
    final int saved = _savedIds.skip(from).whereType<String>().length;
    return (saved: saved, lost: total - from - saved);
  }

  Future<void> _discardSaved(int i) async {
    final String? id = _savedIds[i];
    if (id == null) return;
    await _store.discard(owner: _owner, draftId: id);
    _savedIds[i] = null;
  }

  /// The caller gets the failure. The next work runs anyway.
  Future<T> _queue<T>(Future<T> Function() work) {
    final Future<T> result = _storeWork.then((_) => work());
    _storeWork = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        logger.w('Could not update the saved batch', tag: 'Upload', error: error, stackTrace: stackTrace);
      },
    );
    return result;
  }

  int get total => files.length;
  int get position => index + 1;
  File get current => files[index];
  bool get isMulti => total > 1;
  bool get hasNext => index + 1 < total;
  int get submittedCount => outcomes.where((o) => o == UploadItemOutcome.submitted).length;

  void finishCurrent(UploadItemOutcome outcome) => outcomes[index] = outcome;

  void advance() {
    if (hasNext) index++;
  }

  /// What happens to the waiting photos when the person leaves. Empty when none wait.
  static String leaveNote(AppLocalizations l10n, ({int saved, int lost}) waiting) => <String>[
    if (waiting.saved > 0) l10n.wallpaperUploadBatchKept(waiting.saved),
    if (waiting.lost > 0) l10n.wallpaperUploadBatchLost(waiting.lost),
  ].join(' ');

  String summary(AppLocalizations l10n) {
    final int notSent = total - submittedCount;
    final String sent = l10n.wallpaperUploadBatchSummarySubmitted(submittedCount, total);
    return notSent == 0 ? sent : l10n.wallpaperUploadBatchSummaryNotSent(sent, notSent);
  }
}
