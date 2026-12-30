import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/image_dimensions.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:Prism/data/upload/upload_failure.dart';
import 'package:Prism/data/upload/upload_id.dart';
import 'package:Prism/data/upload/upload_image_encoder.dart';
import 'package:Prism/data/upload/wallpaper/wallfirestore.dart' as wall_store;
import 'package:Prism/env/env.dart';
import 'package:Prism/features/creator_walls/creator_walls.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wallpaper_upload/biz/live_upload_input.dart';
import 'package:Prism/features/wallpaper_upload/biz/live_upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/biz/resubmission_seed.dart';
import 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_quality.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_session.dart';
import 'package:Prism/features/wallpaper_upload/biz/variant_seed.dart';
import 'package:Prism/features/wallpaper_upload/biz/wall_release.dart';
import 'package:Prism/features/wallpaper_upload/data/last_submission_defaults_store.dart';
import 'package:Prism/features/wallpaper_upload/data/live_video_preparer.dart';
import 'package:Prism/features/wallpaper_upload/data/resubmission_repository.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_submission_result.dart';
import 'package:Prism/features/wallpaper_upload/domain/usecases/submit_resubmission.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/fills_request_row.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/rejection_feedback.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/submission_metadata_form.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/upload_batch_stepper.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/upload_checks_card.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/upload_preview_row.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/variant_context_chip.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/biz/confirm_challenge_submission.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/views/widgets/challenge_context_chip.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

// The generated routes name these types in their arguments.
export 'package:Prism/features/wallpaper_upload/biz/live_upload_input.dart' show LiveUploadInput;
export 'package:Prism/features/wallpaper_upload/biz/resubmission_seed.dart' show ResubmissionSeed;
export 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart' show SubmissionMetadata;
export 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart' show UploadBatch;
export 'package:Prism/features/wallpaper_upload/biz/variant_seed.dart' show VariantSeed;
export 'package:Prism/features/wallpaper_upload/data/last_submission_defaults_store.dart'
    show LastSubmissionDefaultsStore;
export 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart' show UploadDraft;
export 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart' show ChallengeSeed;

@RoutePage()
class UploadWallScreen extends StatefulWidget {
  const UploadWallScreen({
    super.key,
    required this.image,
    this.batch,
    this.resubmission,
    this.resumedDraft,
    this.challengeSeed,
    this.variantSeed,
    this.live,
    @visibleForTesting this.imageSizeForTesting,
    @visibleForTesting this.prepareImageForTesting,
    @visibleForTesting this.uploadFileForTesting,
    @visibleForTesting this.uploadLiveFileForTesting,
    @visibleForTesting this.deleteFileForTesting,
    @visibleForTesting this.createRecordForTesting,
    @visibleForTesting this.createRecordWithMetadataForTesting,
    @visibleForTesting this.presentPaywallForTesting,
    @visibleForTesting this.nowForTesting,
    @visibleForTesting this.draftStoreForTesting,
    @visibleForTesting this.defaultsStoreForTesting,
  });

  final File image;
  final ResubmissionSeed? resubmission;
  final UploadDraft? resumedDraft;

  /// Set when this image is one of several picked together. All screens of the batch share this object.
  final UploadBatch? batch;
  final ChallengeSeed? challengeSeed;
  final VariantSeed? variantSeed;

  /// Set for a live wall: the checked video and its moderation frames. [image] is then the poster frame.
  final LiveUploadInput? live;

  @visibleForTesting
  final Size? imageSizeForTesting;

  @visibleForTesting
  final Future<void> Function()? prepareImageForTesting;

  @visibleForTesting
  final Future<GitHubContent> Function({required bool isThumbnail})? uploadFileForTesting;

  @visibleForTesting
  final Future<GitHubContent> Function({required String path})? uploadLiveFileForTesting;

  @visibleForTesting
  final Future<void> Function({required String path, required String sha})? deleteFileForTesting;

  @visibleForTesting
  final Future<WallSubmissionResult> Function()? createRecordForTesting;

  @visibleForTesting
  final Future<WallSubmissionResult> Function({required String id, required SubmissionMetadata metadata})?
  createRecordWithMetadataForTesting;

  @visibleForTesting
  final Future<void> Function()? presentPaywallForTesting;

  @visibleForTesting
  final DateTime Function()? nowForTesting;

  @visibleForTesting
  final UploadDraftStore? draftStoreForTesting;
  @visibleForTesting
  final LastSubmissionDefaultsStore? defaultsStoreForTesting;

  @override
  State<UploadWallScreen> createState() => _UploadWallScreenState();
}

enum _UploadStage {
  processing,
  ready,
  uploading,
  saving,
  failedProcessing,
  failedUpload,
  failedSubmission,
  quotaExceeded,
}

enum _UploadExitChoice { keepDraft, discard, cancel }

class _UploadWallScreenState extends State<UploadWallScreen> {
  late String id = randomUploadId(uploadIdLength);
  late String _operationId = 'upload_${randomUploadId(24)}';
  String _rejectedDocId = '';
  String _previousReason = '';
  ResubmissionAdmission? _admission;
  final _formKey = GlobalKey<SubmissionMetadataFormState>();
  late final _defaultsStore = widget.defaultsStoreForTesting ?? LastSubmissionDefaultsStore();
  late final UploadDraftStore _draftStore = widget.draftStoreForTesting ?? UploadDraftStore();
  late final String _draftOwner;
  File? _draftImage;
  String? _draftId;
  int _draftSaveGeneration = 0;
  _UploadStage _stage = _UploadStage.processing;
  String? _errorMessage;
  String? wallpaperResolution;
  String? wallpaperProvider = 'Prism';
  String? wallpaperSize;
  String? wallpaperThumb;
  String? wallpaperUrl;
  String? wallpaperSha;
  String? thumbSha;
  String? wallpaperPath;
  String? thumbPath;
  UploadSourceKind? wallpaperSourceKind;
  UploadSourceKind? thumbSourceKind;
  String? _fileName;
  String? _wallDocId;
  int _creatorPrice = 0;
  bool _sellerChecked = false;
  bool? _canSell;
  Future<void>? _sellerCheck;
  bool _resubmissionLimit = false;
  bool _oversize = false;
  int? _imageWidth;
  int? _imageHeight;
  SubmissionMetadata _metadata = const SubmissionMetadata();
  late List<int> imageBytes;
  late List<int> imageBytesThumb;
  bool _submitted = false;
  bool _challengeRemoved = false;
  bool _variantRemoved = false;
  bool _submissionAttempted = false;
  bool _submissionUnresolved = false;
  bool _discarding = false;
  bool _confirmingExit = false;
  bool _leaving = false;
  bool _openedNext = false;
  bool _draftDropped = false;
  GitHubContent? _liveVideo;
  final List<GitHubContent> _liveFrames = <GitHubContent>[];
  final LifecycleDwellSession _dwell = LifecycleDwellSession();

  bool get _isBusy =>
      _stage == _UploadStage.processing ||
      _stage == _UploadStage.uploading ||
      _stage == _UploadStage.saving ||
      _discarding;
  bool get _confirmsExit => _hasStagedFiles || _draftId != null || widget.batch?.hasNext == true;
  bool get _hasStagedFiles => wallpaperSha != null || thumbSha != null;
  bool get _showsPrice => CreatorWallsFlag.sellingEnabled && widget.live == null && _rejectedDocId.isEmpty;
  File get _selectedImage => _draftImage ?? widget.image;
  // A live wall is never saved as a draft, so a draft of the same poster cannot drop its video.
  bool get _draftsEnabled => widget.live == null;
  String get _activeDraftOwner => app_state.prismUser.loggedIn && app_state.prismUser.id.trim().isNotEmpty
      ? app_state.prismUser.id
      : UploadDraftStore.guestOwner;

  @override
  void dispose() {
    // Submit, skip, keep and discard end the session themselves.
    if (_dwell.tracker.isActive) {
      unawaited(
        analytics.track(
          UploadFlowExitedEvent(
            outcome: 'left',
            stage: _stage.name,
            durationMs: _dwell.finish(),
            isBatch: widget.batch != null,
          ),
        ),
      );
    }
    _dwell.dispose();
    if (!_leaving && !_submitted && !_submissionAttempted && !_isBusy && _hasStagedFiles) {
      unawaited(_deleteFile());
    }
    // The next photo's editor takes over the batch. Every other way out ends it.
    if (!_openedNext) widget.batch?.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _draftOwner = _activeDraftOwner;
    if (widget.resubmission case final seed?) {
      _metadata = seed.metadata;
      _rejectedDocId = seed.rejectedDocId;
      _previousReason = seed.previousReason;
    }
    final seed = widget.batch?.challengeSeed ?? widget.challengeSeed;
    if (seed != null) {
      _metadata = _metadata.copyWith(
        challengeId: seed.id,
        challengeTheme: seed.theme,
        title: seed.theme.length > maxSubmissionTitleLength
            ? seed.theme.substring(0, maxSubmissionTitleLength)
            : seed.theme,
      );
    }
    if (widget.variantSeed case final variant?) {
      _metadata = _metadata.copyWith(
        variantOf: variant.wallDocId,
        variantThumb: variant.thumbnailUrl,
        variantTitle: variant.title ?? '',
      );
    }
    if (widget.batch?.releaseAt case final DateTime releaseAt?) {
      _metadata = _metadata.copyWith(releaseAt: () => releaseAt);
    }
    if (widget.resumedDraft case final draft? when draft.owner == _draftOwner) {
      _draftId = draft.draftId;
      _restoreDraft(draft);
    }
    _dwell
      ..attach()
      ..start();
    final String entryMode = widget.resumedDraft != null
        ? 'resumed_draft'
        : widget.resubmission != null
        ? 'resubmission'
        : widget.live != null
        ? 'live'
        : (widget.batch?.challengeSeed ?? widget.challengeSeed) != null
        ? 'challenge'
        : widget.variantSeed != null
        ? 'variant'
        : widget.batch != null
        ? 'batch'
        : 'fresh';
    unawaited(
      analytics.track(
        UploadFlowStartedEvent(
          entryMode: entryMode,
          isLive: widget.live != null,
          isBatch: widget.batch != null,
          batchSize: widget.batch?.total,
          batchIndex: widget.batch?.position,
        ),
      ),
    );
    unawaited(_prepareImage());
    if (_showsPrice) _sellerCheck = _checkSeller();
  }

  /// Asks before the upload, because the server refuses the price only after the wall is already submitted.
  Future<void> _checkSeller() async {
    final UploadLimits? limits = await UploadLimits.load(seller: true);
    _sellerChecked = true;
    _canSell = limits?.canSell;
    if (mounted) setState(() {});
  }

  void _restoreDraft(UploadDraft draft) {
    _draftImage = draft.file;
    _creatorPrice = draft.creatorPrice;
    _restoreMetadata(draft.metadata);
    final session = draft.session;
    if (session == null) return;
    id = session.logicalId;
    _operationId = session.operationId;
    _rejectedDocId = session.rejectedDocId;
    _previousReason = session.previousReason;
    _fileName = session.fileName;
    _submissionAttempted = session.submissionAttempted;
    _submissionUnresolved = session.submissionAttempted;
    wallpaperPath = session.original?.path;
    wallpaperSha = session.original?.sha;
    wallpaperUrl = session.original?.downloadUrl;
    wallpaperSourceKind = session.original?.sourceKind;
    thumbPath = session.thumbnail?.path;
    thumbSha = session.thumbnail?.sha;
    wallpaperThumb = session.thumbnail?.downloadUrl;
    thumbSourceKind = session.thumbnail?.sourceKind;
  }

  String _idForImage(List<int> bytes) => _rejectedDocId.isEmpty
      ? UploadDraftStore.idForBytes(bytes)
      : '${UploadDraftStore.idForBytes(bytes)}_${UploadDraftStore.idForBytes(utf8.encode(_rejectedDocId))}';

  Future<void> _useLastDetails() async {
    try {
      if (widget.resumedDraft != null && widget.resumedDraft!.owner != _draftOwner) {
        throw StateError('The draft belongs to another account.');
      }
      final defaults = await _defaultsStore.read(_draftOwner);
      if (!mounted || _activeDraftOwner != _draftOwner) return;
      if (defaults == null) {
        toasts.info(context.l10n.wallUploadLastDetailsUnavailable);
        return;
      }
      final form = _formKey.currentState;
      if (form == null || !_showMetadataForm) return;
      form.useDetails(category: defaults.category, tags: defaults.tags);
      unawaited(analytics.track(const UploadLastDetailsUsedEvent()));
    } catch (error) {
      logger.w('Last upload details could not be loaded: $error');
      if (mounted) toasts.error(context.l10n.wallUploadLastDetailsUnavailable);
    }
  }

  void _restoreMetadata(SubmissionMetadata restored) {
    final seed = widget.batch?.challengeSeed ?? widget.challengeSeed;
    _challengeRemoved = _challengeRemoved || restored.challengeRemoved;
    if (_challengeRemoved) widget.batch?.removeChallenge();
    _metadata = _challengeRemoved
        ? restored.copyWith(challengeId: '', challengeTheme: '', challengeRemoved: true)
        : seed == null
        ? restored
        : restored.copyWith(challengeId: seed.id, challengeTheme: seed.theme);
    final variant = widget.variantSeed;
    // A new "Add a colour variant" choice wins over a link removed in an older draft of the same image.
    _variantRemoved = _variantRemoved || (variant == null && restored.variantRemoved);
    _metadata = _variantRemoved
        ? _metadata.copyWith(variantOf: '', variantThumb: '', variantTitle: '', variantRemoved: true)
        : variant == null
        ? _metadata
        : _metadata.copyWith(
            variantOf: variant.wallDocId,
            variantThumb: variant.thumbnailUrl,
            variantTitle: variant.title ?? '',
            variantRemoved: false,
          );
  }

  Future<Uint8List> _compressFile(File file) => encodeWallThumbJpegFile(file, minWidth: 400);

  Future<void> _prepareImage() async {
    setState(() {
      _oversize = false;
      _stage = _UploadStage.processing;
      _errorMessage = null;
    });
    try {
      if (widget.prepareImageForTesting case final prepareImageForTesting?) {
        await prepareImageForTesting();
        if (!mounted) return;
        if (widget.draftStoreForTesting != null && await widget.image.exists()) {
          final Uint8List bytes = await widget.image.readAsBytes();
          _draftId ??= _idForImage(bytes);
          final UploadDraft? restoredDraft = await _draftStore.read(owner: _draftOwner, draftId: _draftId!);
          if (restoredDraft != null) {
            _restoreDraft(restoredDraft);
          }
        }
        imageBytes = <int>[];
        imageBytesThumb = <int>[];
        final Size testSize = widget.imageSizeForTesting ?? const Size(1, 1);
        setState(() {
          _imageWidth = testSize.width.round();
          _imageHeight = testSize.height.round();
          wallpaperResolution = '${_imageWidth}x$_imageHeight';
          wallpaperSize = '0.00MB';
          _stage = _submissionUnresolved ? _UploadStage.failedSubmission : _UploadStage.ready;
        });
        _trackStage('ready');
        if (widget.draftStoreForTesting != null && _draftId != null) {
          unawaited(_persistDraft().then<void>((_) {}));
        }
        return;
      }
      if (await widget.image.length() > maxUploadBytes) {
        if (!mounted) return;
        setState(() {
          _oversize = true;
          _stage = _UploadStage.failedProcessing;
          _errorMessage = UploadFailure.oversize.message(context.l10n);
        });
        _trackFailure('oversize');
        return;
      }
      final Uint8List imgList = await widget.image.readAsBytes();
      final ImageDimensions? dimensions = await measureUprightImageSize(imgList);
      if (dimensions == null) {
        throw const FormatException('Could not decode image dimensions');
      }
      final int width = dimensions.width;
      final int height = dimensions.height;
      if (_draftsEnabled) {
        _draftId ??= _idForImage(imgList);
        final UploadDraft? restoredDraft = await _draftStore.read(owner: _draftOwner, draftId: _draftId!);
        if (restoredDraft != null) {
          _restoreDraft(restoredDraft);
        }
      }
      final File selectedImage = _selectedImage;
      final resolution = '${width}x$height';
      _imageWidth = width;
      _imageHeight = height;
      imageBytes = imgList;
      imageBytesThumb = await _compressFile(selectedImage);
      final size = await selectedImage.length();
      if (!mounted) {
        return;
      }
      setState(() {
        wallpaperResolution = resolution;
        wallpaperSize = '${(size / 1024 / 1024).toStringAsFixed(2)}MB';
      });
      if (mounted) setState(() => _stage = _submissionUnresolved ? _UploadStage.failedSubmission : _UploadStage.ready);
      _trackStage('ready');
      unawaited(_persistDraft().then<void>((_) {}));
    } catch (error) {
      logger.w('Wallpaper preparation failed: $error');
      if (!mounted) return;
      setState(() {
        _stage = _UploadStage.failedProcessing;
        _errorMessage = context.l10n.wallpaperUploadPrepareError;
      });
      _trackFailure('processing');
    }
  }

  Future<bool> _deleteFile() async {
    final github = GitHubContentApi();
    try {
      if (wallpaperPath != null && wallpaperSha != null) {
        if (widget.deleteFileForTesting case final deleteFileForTesting?) {
          await deleteFileForTesting(path: wallpaperPath!, sha: wallpaperSha!);
        } else {
          await github.deleteFile(
            repo: Env.normalize(Env.ghRepoWalls),
            path: wallpaperPath!,
            sha: wallpaperSha!,
            message: wallpaperPath!,
            sourceKind: wallpaperSourceKind,
          );
        }
        wallpaperPath = null;
        wallpaperSha = null;
        wallpaperUrl = null;
        wallpaperSourceKind = null;
      }
      if (thumbPath != null && thumbSha != null) {
        if (widget.deleteFileForTesting case final deleteFileForTesting?) {
          await deleteFileForTesting(path: thumbPath!, sha: thumbSha!);
        } else {
          await github.deleteFile(
            repo: Env.normalize(Env.ghRepoWalls),
            path: thumbPath!,
            sha: thumbSha!,
            message: thumbPath!,
            sourceKind: thumbSourceKind,
          );
        }
        thumbPath = null;
        thumbSha = null;
        wallpaperThumb = null;
        thumbSourceKind = null;
      }
      if (_liveVideo case final GitHubContent video?) {
        await _removeLiveFile(github, video);
        _liveVideo = null;
      }
      while (_liveFrames.isNotEmpty) {
        await _removeLiveFile(github, _liveFrames.first);
        _liveFrames.removeAt(0);
      }
      logger.d('Unsubmitted wallpaper files deleted');
      return true;
    } catch (error) {
      logger.w('Could not delete unsubmitted upload: $error');
      return false;
    }
  }

  Future<bool> _uploadFiles() async {
    if (!mounted || _leaving || _activeDraftOwner != _draftOwner) return false;
    setState(() {
      _stage = _UploadStage.uploading;
      _errorMessage = null;
    });
    try {
      final hasIncompleteFile =
          (wallpaperPath != null && wallpaperSha != null && wallpaperUrl == null) ||
          (thumbPath != null && thumbSha != null && wallpaperThumb == null);
      if (hasIncompleteFile && !await _deleteFile()) {
        throw StateError('Could not remove an incomplete upload before retrying.');
      }
      if (!mounted || _leaving) return false;
      final github = GitHubContentApi();
      final baseName = _fileName ??= uploadFileName(
        uid: app_state.prismUser.id,
        epochMs: (widget.nowForTesting ?? DateTime.now)().millisecondsSinceEpoch,
        basename: path.basename(_selectedImage.path),
      );
      final thumbName = uploadThumbName(baseName);
      if (_rejectedDocId.isNotEmpty && !await _persistDraft()) {
        throw StateError('The resubmission identity could not be saved.');
      }
      if (_activeDraftOwner != _draftOwner) throw StateError('The upload owner changed.');
      if (wallpaperUrl == null || wallpaperPath == null || wallpaperSha == null) {
        final value = widget.uploadFileForTesting != null
            ? await widget.uploadFileForTesting!(isThumbnail: false)
            : await github.putBinaryFile(
                repo: Env.normalize(Env.ghRepoWalls),
                message: baseName,
                bytes: imageBytes,
                path: baseName,
                purpose: 'wallpaper',
              );
        wallpaperUrl = value.downloadUrl;
        wallpaperPath = value.path ?? baseName;
        wallpaperSha = value.sha;
        wallpaperSourceKind = value.sourceKind;
        if (_rejectedDocId.isNotEmpty && !await _persistDraft()) throw StateError('Could not save original receipt.');
        if (wallpaperUrl == null || wallpaperPath == null || wallpaperSha == null) {
          throw StateError('The wallpaper upload returned incomplete file details.');
        }
      }
      if (!mounted || _leaving) {
        await _deleteFile();
        return false;
      }
      if (_activeDraftOwner != _draftOwner) throw StateError('The upload owner changed.');
      if (wallpaperThumb == null || thumbPath == null || thumbSha == null) {
        final thumbValue = widget.uploadFileForTesting != null
            ? await widget.uploadFileForTesting!(isThumbnail: true)
            : await github.putBinaryFile(
                repo: Env.normalize(Env.ghRepoWalls),
                message: thumbName,
                bytes: imageBytesThumb,
                path: thumbName,
                purpose: 'wallpaper',
              );
        wallpaperThumb = thumbValue.downloadUrl;
        thumbPath = thumbValue.path ?? thumbName;
        thumbSha = thumbValue.sha;
        thumbSourceKind = thumbValue.sourceKind;
        if (_rejectedDocId.isNotEmpty && !await _persistDraft()) throw StateError('Could not save preview receipt.');
        if (wallpaperThumb == null || thumbPath == null || thumbSha == null) {
          throw StateError('The preview upload returned incomplete file details.');
        }
      }
      if (!mounted || _leaving) {
        await _deleteFile();
        return false;
      }
      if (widget.live case final LiveUploadInput live?) {
        if (!await _uploadLiveFiles(github, live, baseName)) {
          if (mounted && !_leaving) throw StateError('The upload owner changed.');
          await _deleteFile();
          return false;
        }
      }
      return true;
    } catch (error) {
      logger.w('Wallpaper upload failed: $error');
      if (!mounted || _leaving) {
        await _deleteFile();
        return false;
      }
      // An owner change still leaves this screen open, so it must end in a failed state the user can leave.
      if (_activeDraftOwner != _draftOwner) await _deleteFile();
      if (!mounted || _leaving) return false;
      final failure = UploadFailure.from(error);
      final String? liveErrorCode = _liveRefusalCode(error);
      setState(() {
        _stage = _UploadStage.failedUpload;
        _errorMessage = _liveRefusalMessage(error) ?? failure.message(context.l10n);
      });
      _trackFailure(failure.weeklyLimit ? 'weekly_limit' : 'upload', liveErrorCode: liveErrorCode);
      if (failure.weeklyLimit) unawaited(_presentUploadLimitPaywall());
      return false;
    }
  }

  /// Uploads the live video, then its frames. A file that already has its details is not uploaded again.
  Future<bool> _uploadLiveFiles(GitHubContentApi github, LiveUploadInput live, String baseName) async {
    final String stem = path.basenameWithoutExtension(baseName);
    final String repo = Env.normalize(Env.ghRepoWalls);
    Future<GitHubContent> put(String name, File source, {Duration? timeout}) async {
      final GitHubContent value = widget.uploadLiveFileForTesting != null
          ? await widget.uploadLiveFileForTesting!(path: name)
          : await github.putBinaryFile(
              repo: repo,
              message: name,
              bytes: await source.readAsBytes(),
              path: name,
              purpose: 'wallpaper',
              timeout: timeout,
            );
      return _requireCompleteFile(value);
    }

    if (!_canContinueUpload) return false;
    _liveVideo ??= await put('live_$stem.mp4', live.video, timeout: const Duration(minutes: 3));
    if (!_canContinueUpload) return false;
    while (_liveFrames.length < live.framePaths.length) {
      if (!_canContinueUpload) return false;
      final int index = _liveFrames.length;
      _liveFrames.add(await put('frame_${index + 1}_$stem.jpg', File(live.framePaths[index])));
      if (!_canContinueUpload) return false;
    }
    return true;
  }

  bool get _canContinueUpload => mounted && !_leaving && _activeDraftOwner == _draftOwner;

  Future<void> _removeLiveFile(GitHubContentApi github, GitHubContent file) async {
    final String filePath = file.path!;
    final String sha = file.sha!;
    if (widget.deleteFileForTesting case final deleteFileForTesting?) {
      await deleteFileForTesting(path: filePath, sha: sha);
      return;
    }
    await github.deleteFile(
      repo: Env.normalize(Env.ghRepoWalls),
      path: filePath,
      sha: sha,
      message: filePath,
      sourceKind: file.sourceKind,
    );
  }

  GitHubContent _requireCompleteFile(GitHubContent value) {
    if (value.downloadUrl == null || value.path == null || value.sha == null) {
      throw StateError('The live wall upload returned incomplete file details.');
    }
    return value;
  }

  /// The `live` map of the wall record. The server checks the video and replaces this map after proof.
  Map<String, Object?> _liveRecordFields() => <String, Object?>{
    'video': _liveVideo!.downloadUrl,
    'videoPath': _liveVideo!.path,
    'videoSha': _liveVideo!.sha,
    'frames': <Map<String, Object?>>[
      for (final GitHubContent frame in _liveFrames)
        <String, Object?>{'url': frame.downloadUrl, 'path': frame.path, 'sha': frame.sha},
    ],
  };

  /// The server refuses a video it cannot prove, and its details name the reason under `liveVideo`.
  String? _liveRefusalCode(Object error) {
    if (error is! FirebaseFunctionsException || error.code != 'invalid-argument') return null;
    final Object? details = error.details;
    if (details is! Map || !details.containsKey('liveVideo')) return null;
    return (liveVideoErrorFromCode(details['liveVideo']) ?? LiveVideoError.malformed).name;
  }

  String? _liveRefusalMessage(Object error) {
    if (error is! FirebaseFunctionsException || error.code != 'invalid-argument') return null;
    final Object? details = error.details;
    if (details is! Map || !details.containsKey('liveVideo')) return null;
    final LiveVideoError reason = liveVideoErrorFromCode(details['liveVideo']) ?? LiveVideoError.malformed;
    return liveVideoErrorMessage(context.l10n, reason);
  }

  void _trackStage(String stage) => unawaited(analytics.track(UploadStageEvent(stage: stage)));

  void _trackFailure(String reason, {String? liveErrorCode}) =>
      unawaited(analytics.track(UploadFailedEvent(reason: reason, liveErrorCode: liveErrorCode)));

  Future<void> _presentUploadLimitPaywall() async {
    if (widget.presentPaywallForTesting case final presentPaywallForTesting?) {
      await presentPaywallForTesting();
      return;
    }
    await PaywallOrchestrator.instance.present(
      placement: PaywallPlacement.uploadLimitReached,
      source: 'upload_wallpaper_limit_reached',
    );
  }

  Future<void> _retryUpload() async {
    if (_stage == _UploadStage.failedProcessing && !_discarding && !_openedNext && !_leaving) {
      unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'retry_upload', detail: 'processing')));
      await _prepareImage();
    }
  }

  Future<void> _submit() async {
    if ((_stage != _UploadStage.ready && _stage != _UploadStage.failedUpload) ||
        _submitted ||
        _discarding ||
        _leaving) {
      return;
    }
    if (_activeDraftOwner != _draftOwner) {
      toasts.error(context.l10n.wallUploadOwnerChanged);
      return;
    }
    if (_formKey.currentState?.flush() == false) return;
    if (_metadata.releaseAt case final DateTime releaseAt?) {
      final ReleaseTimeProblem? problem = releaseTimeProblem(releaseAt, DateTime.now());
      if (problem != null) {
        toasts.error(
          problem == ReleaseTimeProblem.tooSoon ? context.l10n.wallReleaseTooSoon : context.l10n.wallReleaseTooLate,
        );
        return;
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _stage = _UploadStage.uploading;
      _errorMessage = null;
    });
    _trackStage('uploading');
    if (!await _uploadFiles() || !mounted || _leaving) return;
    await _saveRecord();
  }

  Future<void> _retrySubmit() async {
    if (_stage != _UploadStage.failedSubmission || _submitted || _discarding || _leaving) return;
    unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'retry_submit')));
    await _saveRecord();
  }

  late int _uploadAwardCoins = widget.batch?.confirmedUploadAward?.coins ?? 0;
  late String? _uploadAwardOwner = widget.batch?.confirmedUploadAward?.ownerId;

  Future<void> _applyCreatorPrice(String wallDocId, int price) async {
    // Messages are read before the first await. A closed screen has no context to read them from.
    final AppLocalizations l10n = mounted ? context.l10n : await loadDeviceAppLocalizations();
    final WallPriceOutcome outcome = await CreatorWallPrices.instance.setPrice(wallDocId: wallDocId, price: price);
    switch (outcome) {
      case WallPriceOutcome.saved:
        unawaited(analytics.track(CreatorWallPriceSetEvent(price: price, source: 'upload')));
      case WallPriceOutcome.removed:
        break;
      case WallPriceOutcome.ineligible:
        unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'price_failed', detail: 'ineligible')));
        toasts.info(l10n.creatorWallPriceIneligible);
      case WallPriceOutcome.notOriginal:
        unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'price_failed', detail: 'not_original')));
        toasts.info(l10n.creatorWallPriceNotOriginal);
      case WallPriceOutcome.disabled || WallPriceOutcome.failed:
        unawaited(analytics.track(UploadFlowInteractionEvent(action: 'price_failed', detail: outcome.name)));
        toasts.error(l10n.creatorWallPriceFailed);
    }
  }

  Future<void> _saveRecord() async {
    setState(() {
      _stage = _UploadStage.saving;
      _errorMessage = null;
    });
    _trackStage('saving');
    _submissionAttempted = true;
    try {
      if (_activeDraftOwner != _draftOwner) throw StateError('The upload owner changed.');
      if (_rejectedDocId.isNotEmpty && !await _persistDraft()) throw StateError('Could not save submission operation.');
      final result = widget.createRecordWithMetadataForTesting != null
          ? await widget.createRecordWithMetadataForTesting!(id: id, metadata: _metadata)
          : widget.createRecordForTesting != null
          ? await widget.createRecordForTesting!()
          : _rejectedDocId.isNotEmpty
          ? await _submitResubmission()
          : await wall_store.createRecord(
              id,
              wallpaperProvider,
              wallpaperThumb,
              wallpaperUrl,
              wallpaperResolution,
              wallpaperSize,
              _metadata.title,
              _metadata.category,
              _metadata.description,
              false,
              wallpaperTags: _metadata.tags,
              wallpaperPath: wallpaperPath,
              wallpaperSha: wallpaperSha,
              wallpaperSourceKind: wallpaperSourceKind,
              thumbPath: thumbPath,
              thumbSha: thumbSha,
              thumbSourceKind: thumbSourceKind,
              docId: _wallDocId ??= 'wall_${_fileName ?? id}',
              requestId: _metadata.requestId,
              onUploadAward: (result) {
                _uploadAwardCoins = result.delta;
                _uploadAwardOwner = app_state.prismUser.id;
                widget.batch?.confirmedUploadAward = (coins: result.delta, ownerId: app_state.prismUser.id);
              },
              challengeId: _metadata.challengeId,
              variantOf: _metadata.variantRemoved ? '' : _metadata.variantOf,
              releaseAt: _metadata.releaseAt,
              kind: widget.live == null ? null : 'live',
              live: widget.live == null ? null : _liveRecordFields(),
            );
      if (result == WallSubmissionResult.quotaExceeded && _submissionUnresolved) {
        setState(() {
          _stage = _UploadStage.failedSubmission;
          _errorMessage = context.l10n.wallpaperUploadSubmissionUnconfirmed;
        });
        _trackFailure('submission_unconfirmed');
        return;
      }
      _submissionUnresolved = false;
      if (result == WallSubmissionResult.quotaExceeded) {
        UploadLimits.invalidate(uid: _draftOwner);
        _submissionAttempted = false;
        final deleted = await _deleteFile();
        if (!mounted) return;
        setState(() {
          _stage = _UploadStage.quotaExceeded;
          _errorMessage = deleted
              ? context.l10n.wallpaperUploadQuotaReached
              : context.l10n.wallpaperUploadQuotaCleanupFailed;
        });
        _trackFailure('quota_exceeded');
        return;
      }
    } on ResubmissionLimitException {
      _submissionUnresolved = false;
      _submissionAttempted = false;
      // No later try of this wall can pass. Deleting the files also gives the weekly upload back.
      final bool deleted = await _deleteFile();
      if (!deleted) {
        // The draft keeps the paths and SHAs, so a later try can still delete the files.
        await _persistDraft();
      } else if (_draftId case final draftId?) {
        await _draftStore
            .discard(owner: _draftOwner, draftId: draftId)
            .catchError((Object error) => logger.w('Refused resubmission draft could not be cleared: $error'));
        _draftId = null;
      }
      if (!mounted) return;
      setState(() {
        _resubmissionLimit = true;
        _stage = _UploadStage.quotaExceeded;
        _errorMessage = deleted ? context.l10n.wallResubmitLimit : context.l10n.wallpaperUploadQuotaCleanupFailed;
      });
      _trackFailure('resubmission_limit');
      return;
    } catch (error) {
      logger.w('Wallpaper submission failed: $error');
      _submissionUnresolved = true;
      if (!mounted) return;
      setState(() {
        _stage = _UploadStage.failedSubmission;
        _errorMessage = context.l10n.wallpaperUploadSubmissionUnconfirmed;
      });
      _trackFailure('submission');
      return;
    }
    if (_metadata.challengeId.isNotEmpty) {
      try {
        await getIt<ChallengeAdmissionTracker>().submitted(
          uid: app_state.prismUser.id,
          challengeId: _metadata.challengeId,
          wallId: _wallDocId ?? 'wall_${_fileName ?? id}',
          source: ChallengeEntrySource.upload,
        );
        unawaited(
          getIt<ConfirmChallengeSubmission>()(
            uid: app_state.prismUser.id,
            challengeId: _metadata.challengeId,
            wallId: _wallDocId ?? 'wall_${_fileName ?? id}',
          ),
        );
      } catch (error, stackTrace) {
        logger.w('Could not persist challenge admission analytics', error: error, stackTrace: stackTrace);
      }
    }
    _submitted = true;
    UploadLimits.invalidate(uid: _draftOwner);
    // Also when this screen is already closed, or the sent photo would come back as one that waits.
    widget.batch?.releaseCurrent().ignore();
    if (_showsPrice && _creatorPrice > 0) {
      await _sellerCheck;
      if (_canSell != false) {
        await _applyCreatorPrice(_wallDocId ?? 'wall_${_fileName ?? id}', _creatorPrice);
      }
    }
    try {
      if (_activeDraftOwner == _draftOwner) await _defaultsStore.save(_draftOwner, _metadata);
    } catch (error, stackTrace) {
      logger.w('Upload completed but last details could not be saved', error: error, stackTrace: stackTrace);
    }
    if (_draftId case final draftId?) {
      try {
        await _draftStore.discard(owner: _draftOwner, draftId: draftId);
      } catch (error, stackTrace) {
        logger.w('Submitted upload draft could not be cleared', error: error, stackTrace: stackTrace);
      }
    }
    analytics.track(UploadWallpaperEvent(assetId: id, link: wallpaperUrl!));
    if (widget.live case final LiveUploadInput live?) {
      unawaited(analytics.track(LiveWallSubmittedEvent(durationMs: live.info.durationMs)));
    }
    if (_admission case final admission?) {
      unawaited(analytics.track(WallResubmittedEvent(assetId: admission.wallDocId, attempt: admission.attempt)));
    }
    analytics.track(
      UploadMetadataSubmittedEvent(
        hasTitle: _metadata.hasTitle,
        tagCount: _metadata.tags.length,
        category: _metadata.category,
      ),
    );
    if (_metadata.releaseAt case final DateTime releaseAt?) {
      analytics.track(
        WallReleaseScheduledEvent(
          hoursAhead: releaseAt.difference(DateTime.now()).inHours,
          resubmission: _rejectedDocId.isNotEmpty,
        ),
      );
    }
    _trackStage('submitted');
    // A screen that closed while saving already reported its exit.
    if (_dwell.tracker.isActive) {
      unawaited(
        analytics.track(
          UploadFlowExitedEvent(
            outcome: 'submitted',
            stage: 'submitted',
            durationMs: _dwell.finish(),
            isBatch: widget.batch != null,
          ),
        ),
      );
    }
    if (!mounted || _leaving || _activeDraftOwner != _draftOwner) return;
    widget.batch?.releaseAt = _metadata.releaseAt;
    widget.batch?.finishCurrent(UploadItemOutcome.submitted);
    await _goToNextOrFinish();
  }

  Future<WallSubmissionResult> _submitResubmission() async {
    _admission = await SubmitResubmission.fromGetIt().call(
      ownerUid: _draftOwner,
      operationId: _operationId,
      rejectedDocId: _rejectedDocId,
      original: GitHubContent(
        downloadUrl: wallpaperUrl,
        path: wallpaperPath,
        sha: wallpaperSha,
        sourceKind: wallpaperSourceKind,
      ),
      thumbnail: GitHubContent(
        downloadUrl: wallpaperThumb,
        path: thumbPath,
        sha: thumbSha,
        sourceKind: thumbSourceKind,
      ),
      metadata: _metadata,
      resolution: wallpaperResolution ?? '',
      size: wallpaperSize ?? '',
      onUploadAward: (result, ownerUid) {
        _uploadAwardCoins = result.delta;
        _uploadAwardOwner = ownerUid;
        widget.batch?.confirmedUploadAward = (coins: result.delta, ownerId: ownerUid);
      },
    );
    return WallSubmissionResult.submitted;
  }

  /// Opens the next image of a batch, or ends the flow on Review status.
  Future<void> _goToNextOrFinish() async {
    final batch = widget.batch;
    final router = context.router;
    batch?.releaseCurrent().ignore();
    if (batch != null && batch.hasNext) {
      _openedNext = true;
      batch.advance();
      unawaited(router.replace(EditWallRoute(image: batch.current, batch: batch)));
      return;
    }
    if (batch != null && batch.isMulti) {
      unawaited(
        analytics.track(
          UploadBatchCompletedEvent(
            total: batch.total,
            submitted: batch.submittedCount,
            skipped: batch.outcomes.where((o) => o == UploadItemOutcome.skipped).length,
            failed: batch.outcomes.where((o) => o == UploadItemOutcome.failed).length,
          ),
        ),
      );
      toasts.info(batch.summary(context.l10n));
    }
    if (batch == null || batch.submittedCount > 0) {
      showGlintToast(context);
      if (router.stackData.any((route) => route.name == ReviewRoute.name)) {
        router.popUntilRouteWithName(ReviewRoute.name);
        if (_uploadAwardCoins > 0 && _uploadAwardOwner != null) {
          unawaited(router.replace(ReviewRoute(earnedCoins: _uploadAwardCoins, earnedCoinsOwnerId: _uploadAwardOwner)));
        }
      } else {
        Navigator.pop(context);
        unawaited(router.push(ReviewRoute(earnedCoins: _uploadAwardCoins, earnedCoinsOwnerId: _uploadAwardOwner)));
      }
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _skip() async {
    final batch = widget.batch;
    if (batch == null || _isBusy || _submitted || _leaving || _openedNext) return;
    final failed =
        _stage == _UploadStage.failedProcessing ||
        _stage == _UploadStage.failedUpload ||
        _stage == _UploadStage.failedSubmission;
    // Holds back a second Skip, and a Try again that would send this photo after the next one opened.
    setState(() => _discarding = true);
    String? error;
    if (_hasStagedFiles && !_submissionAttempted && !await _deleteFile()) {
      if (!mounted) return;
      error = context.l10n.wallpaperUploadFilesRemoveError;
    } else {
      try {
        await batch.releaseCurrent();
      } catch (_) {
        // The batch logged it. Without this stop, Create would offer the skipped photo again.
        if (!mounted) return;
        error = context.l10n.wallpaperUploadDiscardError;
      }
    }
    if (!mounted || _leaving) return;
    if (error != null) {
      setState(() => _discarding = false);
      toasts.error(error);
      return;
    }
    unawaited(
      analytics.track(
        UploadFlowExitedEvent(outcome: 'skipped', stage: _stage.name, durationMs: _dwell.finish(), isBatch: true),
      ),
    );
    batch.finishCurrent(failed ? UploadItemOutcome.failed : UploadItemOutcome.skipped);
    await _goToNextOrFinish();
  }

  void _onPop() {
    _leaving = true;
    if (!_submitted && !_submissionAttempted && !_isBusy) unawaited(_deleteFile());
  }

  Future<void> _confirmExit() async {
    final AppLocalizations l10n = context.l10n;
    final String? draftId = _draftId;
    final UploadBatch? batch = widget.batch;
    final String batchNote = batch == null
        ? ''
        : UploadBatch.leaveNote(l10n, await batch.waiting(from: batch.index + 1));
    if (!mounted || _isBusy || _submitted || _leaving) return;
    if (draftId != null) {
      final _UploadExitChoice? choice = await showPrismSheet<_UploadExitChoice>(
        context,
        routeName: 'upload_exit_sheet',
        builder: (sheetContext) => PrismSheetBody(
          title: context.l10n.wallpaperUploadLeaveTitle,
          message: '${context.l10n.wallpaperUploadLeaveBody} $batchNote'.trim(),
          actions: <Widget>[
            PrismButton(
              label: context.l10n.wallpaperUploadKeepDraft,
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(_UploadExitChoice.keepDraft),
            ),
            PrismButton(
              label: context.l10n.wallpaperDiscard,
              expand: true,
              variant: PrismButtonVariant.danger,
              onPressed: () => Navigator.of(sheetContext).pop(_UploadExitChoice.discard),
            ),
            PrismButton(
              label: context.l10n.actionCancel,
              expand: true,
              variant: PrismButtonVariant.ghost,
              onPressed: () => Navigator.of(sheetContext).pop(_UploadExitChoice.cancel),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (choice == null || choice == _UploadExitChoice.cancel) {
        unawaited(
          analytics.track(
            UploadFlowInteractionEvent(action: 'exit_cancelled', detail: _stage.name, durationMs: _dwell.elapsedMs),
          ),
        );
        return;
      }
      if (choice == _UploadExitChoice.keepDraft) {
        if (_discarding) return;
        setState(() => _discarding = true);
        final bool saved = await _persistDraft();
        if (!mounted) return;
        setState(() => _discarding = false);
        if (!saved) {
          toasts.error(context.l10n.wallpaperUploadDraftSaveError);
          return;
        }
        unawaited(
          analytics.track(
            UploadFlowExitedEvent(
              outcome: 'keep_draft',
              stage: _stage.name,
              durationMs: _dwell.finish(),
              isBatch: widget.batch != null,
            ),
          ),
        );
        Navigator.pop(context);
        return;
      }
    } else {
      final bool discard = await showPrismConfirm(
        context,
        title: _hasStagedFiles ? l10n.wallpaperUploadDiscardTitle : l10n.wallpaperUploadLeaveTitle,
        message: _hasStagedFiles ? '${l10n.wallpaperUploadDiscardBody} $batchNote'.trim() : batchNote,
        confirmLabel: context.l10n.wallpaperDiscard,
        destructive: true,
      );
      if (!discard) {
        unawaited(
          analytics.track(
            UploadFlowInteractionEvent(action: 'exit_cancelled', detail: _stage.name, durationMs: _dwell.elapsedMs),
          ),
        );
        return;
      }
      if (!mounted) return;
    }
    if (_discarding) return;
    setState(() => _discarding = true);
    final deleted = await _deleteFile();
    if (!mounted) return;
    if (!deleted) {
      setState(() => _discarding = false);
      toasts.error(context.l10n.wallpaperUploadFilesRemoveError);
      return;
    }
    _draftDropped = true;
    try {
      await batch?.releaseCurrent();
      if (_draftId case final draftId?) await _draftStore.discard(owner: _draftOwner, draftId: draftId);
    } catch (error, stackTrace) {
      logger.w('Upload draft could not be discarded', error: error, stackTrace: stackTrace);
      _draftDropped = false;
      if (!mounted) return;
      setState(() => _discarding = false);
      toasts.error(l10n.wallpaperUploadDiscardError);
      return;
    }
    if (!mounted) return;
    unawaited(
      analytics.track(
        UploadFlowExitedEvent(
          outcome: 'discard',
          stage: _stage.name,
          durationMs: _dwell.finish(),
          isBatch: widget.batch != null,
        ),
      ),
    );
    Navigator.pop(context);
  }

  /// The draft was sent or thrown away, or the account changed, so a late save must not bring it back.
  bool get _draftOver => _submitted || _draftDropped || _activeDraftOwner != _draftOwner;

  Future<bool> _persistDraft() async {
    if (!_draftsEnabled) return true;
    final String? draftId = _draftId;
    // After the next photo opens, the batch points at that one, and a save here would drop its waiting copy.
    if (draftId == null || _draftOver || _openedNext) return false;
    final int generation = ++_draftSaveGeneration;
    final String owner = _draftOwner;
    Future<UploadDraft> save(String? replacedDraftId) {
      // A batch can hold this back until its photos are saved. The upload can be over by then.
      if (_draftOver) throw StateError('The upload is over or its owner changed.');
      return _draftStore.save(
        replacedDraftId: replacedDraftId,
        owner: owner,
        draftId: draftId,
        selectedFile: _selectedImage,
        metadata: _metadata,
        creatorPrice: _creatorPrice,
        session: UploadSession(
          operationId: _operationId,
          logicalId: id,
          rejectedDocId: _rejectedDocId,
          previousReason: _previousReason,
          fileName: _fileName,
          submissionAttempted: _submissionAttempted,
          original: wallpaperPath == null
              ? null
              : GitHubContent(
                  downloadUrl: wallpaperUrl,
                  path: wallpaperPath,
                  sha: wallpaperSha,
                  sourceKind: wallpaperSourceKind,
                ),
          thumbnail: thumbPath == null
              ? null
              : GitHubContent(downloadUrl: wallpaperThumb, path: thumbPath, sha: thumbSha, sourceKind: thumbSourceKind),
        ),
      );
    }

    try {
      final UploadDraft draft = await (widget.batch?.replaceCurrent(save) ?? save(null));
      if (mounted && generation == _draftSaveGeneration && owner == _draftOwner && owner == _activeDraftOwner) {
        setState(() {
          _draftImage = draft.file;
        });
        return true;
      }
      return false;
    } catch (error, stackTrace) {
      logger.w('Upload draft could not be saved', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  List<UploadQualityWarning> get _qualityWarnings {
    final width = _imageWidth;
    final height = _imageHeight;
    if (width == null || height == null || _stage == _UploadStage.processing) return const <UploadQualityWarning>[];
    return uploadQualityWarnings(width: width, height: height);
  }

  bool get _showMetadataForm => _stage == _UploadStage.ready || _stage == _UploadStage.failedUpload;

  bool get _canSkip =>
      widget.batch != null &&
      !_discarding &&
      (_stage == _UploadStage.ready ||
          _stage == _UploadStage.failedProcessing ||
          _stage == _UploadStage.failedUpload ||
          _stage == _UploadStage.failedSubmission);

  String get _stageTitle => switch (_stage) {
    _UploadStage.processing => context.l10n.wallpaperUploadStagePreparing,
    _UploadStage.uploading => context.l10n.wallpaperUploadStageUploading,
    _UploadStage.ready => context.l10n.wallpaperUploadStageReady,
    _UploadStage.saving => context.l10n.wallpaperUploadStageSubmitting,
    _UploadStage.failedProcessing => context.l10n.wallpaperUploadStagePrepareFailed,
    _UploadStage.failedUpload => context.l10n.wallpaperUploadStageUploadFailed,
    _UploadStage.failedSubmission => context.l10n.wallpaperUploadStageSubmissionFailed,
    _UploadStage.quotaExceeded when _resubmissionLimit => context.l10n.wallResubmitNoneLeft,
    _UploadStage.quotaExceeded => context.l10n.wallpaperUploadStageQuotaReached,
  };

  bool get _failed =>
      _stage == _UploadStage.failedProcessing ||
      _stage == _UploadStage.failedUpload ||
      _stage == _UploadStage.failedSubmission ||
      _stage == _UploadStage.quotaExceeded;

  List<UploadCheck> get _checks {
    final (int current, bool working) = switch (_stage) {
      _UploadStage.processing => (0, true),
      _UploadStage.uploading => (1, true),
      _UploadStage.saving => (2, true),
      _ => (1, false),
    };
    UploadCheckState stateOf(int step) => step < current
        ? UploadCheckState.done
        : step == current && working
        ? UploadCheckState.active
        : UploadCheckState.pending;
    String text(int step, {required String pending, required String active, required String done}) =>
        switch (stateOf(step)) {
          UploadCheckState.done => done,
          UploadCheckState.active => active,
          UploadCheckState.pending => pending,
        };
    return <UploadCheck>[
      UploadCheck(
        stateOf(0),
        text(
          0,
          pending: context.l10n.wallpaperUploadPrepareCheckPending,
          active: context.l10n.wallpaperUploadPrepareCheckActive,
          done: context.l10n.wallpaperUploadPrepareCheckDone,
        ),
      ),
      UploadCheck(
        stateOf(1),
        text(
          1,
          pending: context.l10n.wallpaperUploadFilesCheckPending,
          active: context.l10n.wallpaperUploadFilesCheckActive,
          done: context.l10n.wallpaperUploadFilesCheckDone,
        ),
      ),
      UploadCheck(
        stateOf(2),
        text(
          2,
          pending: context.l10n.wallpaperUploadReviewCheckPending,
          active: context.l10n.wallpaperUploadReviewCheckActive,
          done: context.l10n.wallpaperUploadReviewCheckDone,
        ),
      ),
    ];
  }

  VoidCallback? get _failureAction => switch (_stage) {
    _UploadStage.failedProcessing => _oversize ? () => Navigator.maybePop(context) : _retryUpload,
    _UploadStage.failedUpload => () => unawaited(_submit()),
    _UploadStage.failedSubmission => () => unawaited(_retrySubmit()),
    _UploadStage.quotaExceeded when _resubmissionLimit => () => showPrismSheet<void>(
      context,
      routeName: 'upload_bottom_panel',
      builder: (_) => const UploadBottomPanel(),
    ),
    _UploadStage.quotaExceeded => () => Navigator.maybePop(context),
    _ => null,
  };

  String get _failureActionLabel => switch (_stage) {
    _UploadStage.failedProcessing when _oversize => context.l10n.wallpaperUploadChooseAnotherImage,
    _UploadStage.failedSubmission => context.l10n.wallpaperUploadRetrySubmit,
    _UploadStage.quotaExceeded when _resubmissionLimit => context.l10n.wallResubmitUploadNew,
    _UploadStage.quotaExceeded => context.l10n.wallpaperBack,
    _ => context.l10n.wallpaperTryAgain,
  };

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool busy =
        _stage == _UploadStage.processing || _stage == _UploadStage.uploading || _stage == _UploadStage.saving;
    final List<Widget> bottomActions = <Widget>[
      if (!_failed)
        PrismButton(
          label: context.l10n.wallpaperUploadAction,
          expand: true,
          loading: busy,
          onPressed: !_discarding && _stage == _UploadStage.ready ? _submit : null,
        ),
      if (_canSkip)
        PrismButton(
          label: context.l10n.wallpaperUploadSkip,
          variant: PrismButtonVariant.ghost,
          expand: true,
          onPressed: _skip,
        ),
    ];
    return PopScope(
      canPop: !_isBusy && (_submissionAttempted || !_confirmsExit),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) _onPop();
        if (!didPop && _confirmsExit && !_submissionAttempted && !_isBusy && !_confirmingExit) {
          _confirmingExit = true;
          unawaited(_confirmExit().whenComplete(() => _confirmingExit = false));
        }
      },
      child: PrismPage(
        title: context.l10n.wallpaperUploadTitle,
        onBack: () => Navigator.maybePop(context),
        bottomBar: bottomActions.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: bottomActions,
              ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.sm, PrismSpace.page, PrismSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (widget.batch case final batch? when batch.isMulti) ...<Widget>[
                UploadBatchStepper(batch: batch),
                const SizedBox(height: PrismSpace.md),
              ],
              UploadPreviewRow(
                image: _selectedImage,
                resolution: wallpaperResolution,
                size: wallpaperSize,
                loading: _stage == _UploadStage.processing,
              ),
              if (widget.live case final LiveUploadInput live) ...<Widget>[
                const SizedBox(height: PrismSpace.sm),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.motion_photos_on_rounded,
                      size: 18,
                      color: cs.onSurface.withValues(alpha: PrismInk.iconAlpha),
                    ),
                    const SizedBox(width: PrismSpace.xs),
                    Expanded(
                      child: Text(
                        context.l10n.liveUploadFacts(
                          (live.info.durationMs / 1000).toStringAsFixed(1),
                          live.info.width,
                          live.info.height,
                        ),
                        style: PrismTextStyles.caption(context),
                      ),
                    ),
                  ],
                ),
              ],
              for (final UploadQualityWarning warning in _qualityWarnings) ...<Widget>[
                const SizedBox(height: PrismSpace.sm),
                _QualityWarningRow(
                  text: uploadQualityWarningText(
                    context.l10n,
                    warning: warning,
                    width: _imageWidth!,
                    height: _imageHeight!,
                  ),
                ),
              ],
              const SizedBox(height: PrismSpace.xl),
              if (_failed) ...<Widget>[
                GlintState(
                  kind: GlintStateKind.error,
                  title: _stageTitle,
                  body: _errorMessage,
                  actionLabel: _failureActionLabel,
                  onAction: _failureAction,
                  padding: EdgeInsets.zero,
                ),
                if (_stage == _UploadStage.failedSubmission)
                  Center(
                    child: PrismButton(
                      label: context.l10n.wallpaperUploadCheckReviewStatus,
                      variant: PrismButtonVariant.ghost,
                      size: PrismButtonSize.compact,
                      onPressed: () {
                        // A Skip that still runs would replace the review page instead of this one.
                        if (_discarding) return;
                        unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'check_review_status')));
                        unawaited(
                          context.router.push(
                            ReviewRoute(earnedCoins: _uploadAwardCoins, earnedCoinsOwnerId: _uploadAwardOwner),
                          ),
                        );
                      },
                    ),
                  ),
              ] else ...<Widget>[
                Text(_stageTitle, style: PrismTextStyles.cardTitle(context).copyWith(color: cs.onSurface)),
                if (_stage == _UploadStage.ready) ...<Widget>[
                  const SizedBox(height: PrismSpace.xxs),
                  Text(context.l10n.wallpaperUploadApprovalInfo, style: PrismTextStyles.body(context)),
                ],
                const SizedBox(height: PrismSpace.md),
                UploadChecksCard(checks: _checks),
              ],
              if (_showMetadataForm) ...<Widget>[
                const SizedBox(height: PrismSpace.xl),
                if (_rejectedDocId.isNotEmpty) RejectionFeedback(reason: _previousReason),
                PrismButton(
                  label: context.l10n.wallUploadUseLastDetails,
                  variant: PrismButtonVariant.ghost,
                  onPressed: _useLastDetails,
                ),
                SubmissionMetadataForm(
                  key: _formKey,
                  initial: _metadata,
                  showRelease: true,
                  onChanged: (SubmissionMetadata value) {
                    _metadata = value.copyWith(
                      requestId: _metadata.requestId,
                      requestText: _metadata.requestText,
                      challengeId: _metadata.challengeId,
                      challengeTheme: _metadata.challengeTheme,
                      challengeRemoved: _metadata.challengeRemoved,
                      variantOf: _metadata.variantOf,
                      variantThumb: _metadata.variantThumb,
                      variantTitle: _metadata.variantTitle,
                      variantRemoved: _metadata.variantRemoved,
                    );
                    unawaited(_persistDraft().then<void>((_) {}));
                  },
                ),
                if (_showsPrice && _canSell == false) ...<Widget>[
                  const SizedBox(height: PrismSpace.md),
                  Text(context.l10n.creatorWallPriceTitle, style: PrismTextStyles.cardTitle(context)),
                  const SizedBox(height: PrismSpace.xxs),
                  Text(context.l10n.creatorWallPriceIneligible, style: PrismTextStyles.body(context)),
                ] else if (_showsPrice) ...<Widget>[
                  const SizedBox(height: PrismSpace.md),
                  CreatorPricePicker(
                    value: _creatorPrice,
                    onChanged: _isBusy || !_sellerChecked
                        ? null
                        : (int price) {
                            setState(() => _creatorPrice = price);
                            unawaited(_persistDraft().then<void>((_) {}));
                          },
                  ),
                  if (_sellerChecked && _canSell == null) ...<Widget>[
                    const SizedBox(height: PrismSpace.xs),
                    Text(context.l10n.creatorWallPriceIneligible, style: PrismTextStyles.caption(context)),
                  ],
                ],
                const SizedBox(height: PrismSpace.md),
                if (_metadata.challengeSeed case final seed?)
                  ChallengeContextChip(
                    seed: seed,
                    onRemove: () {
                      unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'challenge_removed')));
                      setState(() {
                        _challengeRemoved = true;
                        _metadata = _metadata.copyWith(challengeId: '', challengeTheme: '', challengeRemoved: true);
                        widget.batch?.removeChallenge();
                      });
                      unawaited(_persistDraft().then<void>((_) {}));
                    },
                  ),
                if (_metadata.variantSeed case final seed? when !_metadata.variantRemoved)
                  VariantContextChip(
                    seed: seed,
                    onRemove: () {
                      unawaited(analytics.track(const UploadFlowInteractionEvent(action: 'variant_removed')));
                      setState(() {
                        _variantRemoved = true;
                        _metadata = _metadata.copyWith(
                          variantOf: '',
                          variantThumb: '',
                          variantTitle: '',
                          variantRemoved: true,
                        );
                      });
                      unawaited(_persistDraft().then<void>((_) {}));
                    },
                  ),
                if (_rejectedDocId.isEmpty)
                  FillsRequestRow(
                    requestText: _metadata.requestText,
                    onChanged: (WallRequest? request) {
                      unawaited(
                        analytics.track(
                          UploadFlowInteractionEvent(
                            action: request != null ? 'request_linked' : 'request_cleared',
                            detail: request?.id,
                          ),
                        ),
                      );
                      setState(() {
                        _metadata = _metadata.copyWith(requestId: request?.id ?? '', requestText: request?.text ?? '');
                      });
                      unawaited(_persistDraft().then<void>((_) {}));
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QualityWarningRow extends StatelessWidget {
  const _QualityWarningRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.info_outline_rounded, size: 18, color: cs.tertiary),
        const SizedBox(width: PrismSpace.xs),
        Expanded(child: Text(text, style: PrismTextStyles.caption(context))),
      ],
    );
  }
}
