import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/image_encoder.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/photo_job.dart';
import 'package:Prism/features/user_search/data/photo_search_service.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Maximum Extend/Restyle upload long side when a target canvas or placement is larger than typical phones.
/// Narrow panoramas keep a longer side so the short side stays at least 256 px.
const int photoExtendUploadSide = 2560;

/// The long side the app sends for Upscale. An Upscale photo is smaller than the screen, so it is sent at full size.
const int photoUpscaleUploadSide = 4096;

/// The callable can take up to 180 seconds. The app waits a little longer so a slow job is not dropped.
const Duration photoJobTimeout = Duration(seconds: 190);

const int _photoUploadJpegQuality = 86;
const Duration _photoUploadUrlTimeout = Duration(seconds: 30);
const Duration _photoPutTimeout = Duration(seconds: 120);

typedef PhotoJobCall = Future<Object?> Function(Map<String, Object?> payload);

/// Picks a photo, makes a right-sized metadata-free upload copy, uploads raw JPEG bytes directly to R2 staging
/// (falling back to inline base64 when `requestPhotoUploadUrl` is not deployed), and runs `createPhotoWallpaper`.
class PhotoWallpaperRepository {
  PhotoWallpaperRepository([
    Future<Uint8List?> Function()? pick,
    Future<PhotoSize> Function(Uint8List bytes)? measure,
    Future<Uint8List> Function(Uint8List bytes, int longSide)? toUploadJpeg,
    PhotoJobCall? call,
    PhotoJobCall? lookup,
    Future<String?> Function()? readPending,
    Future<void> Function(String? json)? writePending,
    void Function(int balance)? onBalance,
    String Function()? nextRequestId,
    PhotoJobCall? requestUploadUrl,
    Future<void> Function(Uri url, Uint8List bytes, Map<String, String> headers)? putUploadBytes,
    Future<Uint8List> Function(Uint8List bytes, PhotoSize sourceSize, PhotoSize targetSize)? toRestyleJpeg,
  ]) : _pick = pick ?? _pickFromGallery,
       _measure = measure ?? _uprightSize,
       _toUploadJpeg = toUploadJpeg ?? _uploadJpegOf,
       _hasCustomUploadJpeg = toUploadJpeg != null,
       _toRestyleJpeg = toRestyleJpeg,
       _call = call ?? _callCallable,
       _lookup = lookup ?? _lookupCallable,
       _requestUploadUrl = requestUploadUrl ?? (call == null ? _requestUploadUrlCallable : null),
       _putUploadBytes = putUploadBytes ?? _putBinaryBytes,
       _readPending = readPending ?? _readPendingSetting,
       _writePending = writePending ?? _writePendingSetting,
       _onBalance = onBalance ?? _applyServerBalance,
       _nextRequestId = nextRequestId ?? AnalyticsCorrelation.newId;

  final Future<Uint8List?> Function() _pick;
  final Future<PhotoSize> Function(Uint8List bytes) _measure;
  final Future<Uint8List> Function(Uint8List bytes, int longSide) _toUploadJpeg;
  final bool _hasCustomUploadJpeg;
  final Future<Uint8List> Function(Uint8List bytes, PhotoSize sourceSize, PhotoSize targetSize)? _toRestyleJpeg;
  final PhotoJobCall _call;
  final PhotoJobCall _lookup;
  final PhotoJobCall? _requestUploadUrl;
  final Future<void> Function(Uri url, Uint8List bytes, Map<String, String> headers) _putUploadBytes;
  final void Function(int balance) _onBalance;
  final String Function() _nextRequestId;
  final Map<({String userId, String requestId}), String> _replacedRequestIds =
      <({String userId, String requestId}), String>{};

  /// Applies the coin balance a job result carries, then returns [data] unchanged.
  Object? _withBalance(Object? data, ({String userId, int session})? owner) {
    if (data is Map && data['balance'] is int && _owns(owner)) {
      try {
        _onBalance(data['balance'] as int);
      } catch (error) {
        logger.w('[PhotoWallpaper] balance update failed (${error.runtimeType})');
      }
    }
    return data;
  }

  ({String userId, int session})? _currentOwner() =>
      app_state.prismUser.loggedIn && app_state.prismUser.id.trim().isNotEmpty
      ? (userId: app_state.prismUser.id, session: CoinsService.instance.economySession)
      : null;

  bool _owns(({String userId, int session})? owner) =>
      owner != null &&
      app_state.prismUser.loggedIn &&
      app_state.prismUser.id == owner.userId &&
      CoinsService.instance.economySession == owner.session;

  bool _ownerChanged(({String userId, int session})? owner) => owner != null && !_owns(owner);

  static void _applyServerBalance(int balance) => CoinsService.instance.applyServerBalance(balance);
  final Future<String?> Function() _readPending;
  final Future<void> Function(String? json) _writePending;

  // Pages share one setting, so their read-modify-write operations must not replace one another.
  static Future<void>? _pendingOperation;

  static Future<T> _serializePending<T>(Future<T> Function() operation) {
    final Future<void>? previous = _pendingOperation;
    final Future<T> result = previous == null ? Future<T>.sync(operation) : previous.then((_) => operation());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object error, StackTrace stack) {}).whenComplete(() {
      if (identical(_pendingOperation, tail)) _pendingOperation = null;
    });
    _pendingOperation = tail;
    return result;
  }

  /// The owner's job from the previous app run, or null. Storage errors are not an empty slot.
  Future<PendingPhotoJob?> readPending({required String userId}) =>
      _serializePending(() async => (await _readPendingJobs())[userId]);

  /// Saves [job] before it can charge coins. An unresolved request cannot be replaced by another one.
  Future<void> savePending(PendingPhotoJob job) => _serializePending(() async {
    final Map<String, PendingPhotoJob> jobs = await _readPendingJobs();
    final PendingPhotoJob? previous = jobs[job.userId];
    if (previous != null && previous.requestId != job.requestId) {
      throw StateError('A photo job is still pending for this account.');
    }
    jobs[job.userId] = job;
    await _writePending(jsonEncode(jobs.values.map((PendingPhotoJob pending) => pending.toJson()).toList()));
  });

  /// Updates a saved pending job from [oldRequestId] to [newRequestId] after `getPhotoWallpaper` closed [oldRequestId].
  /// Returns false when no pending job for [oldRequestId] is saved, so the caller never retries with a fresh ID that
  /// has no recovery record.
  Future<bool> _replacePendingRequestId({
    required String userId,
    required String oldRequestId,
    required String newRequestId,
  }) => _serializePending(() async {
    final Map<String, PendingPhotoJob> jobs = await _readPendingJobs();
    final PendingPhotoJob? existing = jobs[userId];
    if (existing == null || existing.requestId != oldRequestId) return false;
    jobs[userId] = PendingPhotoJob(
      userId: existing.userId,
      requestId: newRequestId,
      mode: existing.mode,
      target: existing.target,
    );
    await _writePending(jsonEncode(jobs.values.map((PendingPhotoJob pending) => pending.toJson()).toList()));
    _replacedRequestIds[(userId: userId, requestId: oldRequestId)] = newRequestId;
    return true;
  });

  /// Removes only the completed request, leaving other accounts and newer requests untouched.
  Future<void> clearPending({required String userId, required String requestId}) => _serializePending(() async {
    final Map<String, PendingPhotoJob> jobs = await _readPendingJobs();
    final String? storedId = jobs[userId]?.requestId;
    final String? replacedId = _replacedRequestIds[(userId: userId, requestId: requestId)];
    if (storedId != requestId && (replacedId == null || storedId != replacedId)) return;
    jobs.remove(userId);
    await _writePending(
      jobs.isEmpty ? null : jsonEncode(jobs.values.map((PendingPhotoJob pending) => pending.toJson()).toList()),
    );
    _replacedRequestIds.remove((userId: userId, requestId: requestId));
    _replacedRequestIds.removeWhere(
      (({String userId, String requestId}) key, String value) => key.userId == userId && value == storedId,
    );
  });

  Future<Map<String, PendingPhotoJob>> _readPendingJobs() async {
    final String? raw = await _readPending();
    if (raw == null) return <String, PendingPhotoJob>{};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <String, PendingPhotoJob>{};
    }
    // Read the original single-job format as well as the account-isolated list.
    final Iterable<Object?> records = decoded is List ? decoded : <Object?>[decoded];
    final Map<String, PendingPhotoJob> jobs = <String, PendingPhotoJob>{};
    for (final Object? record in records) {
      final PendingPhotoJob? job = PendingPhotoJob.fromJson(record);
      if (job != null) jobs[job.userId] = job;
    }
    return jobs;
  }

  /// The server state of a job started before the app restarted. Null when the server has no such job.
  Future<PhotoJobState?> recover(String requestId) async {
    final ({String userId, int session})? owner = _currentOwner();
    try {
      final Object? data = _withBalance(await _lookup(<String, Object?>{'requestId': requestId}), owner);
      if (data is Map && data['state'] == 'unknown') return null;
      if (data is Map && data['state'] == 'running') return PhotoJobRunning(requestId);
      return parsePhotoJobResult(data);
    } on FirebaseFunctionsException catch (error) {
      logger.w('[PhotoWallpaper] job lookup failed: ${error.code}');
      return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
    } catch (error) {
      logger.w('[PhotoWallpaper] job lookup failed (${error.runtimeType})');
      return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
    }
  }

  /// The picked photo with its upright size, or null when the user picks none. Throws when it cannot be decoded.
  Future<PhotoSource?> pick() async {
    final Uint8List? bytes = await _pick();
    if (bytes == null) return null;
    return source(bytes);
  }

  /// [bytes] with its upright size. Throws when they cannot be decoded.
  Future<PhotoSource> source(Uint8List bytes) async => PhotoSource(bytes: bytes, size: await _measure(bytes));

  /// Checks `getPhotoWallpaper` before re-uploading a multi-MB base64 payload on retry.
  /// Returns a resolved [PhotoJobState] when the server already has the job (`succeeded`, `failed`, or `running`),
  /// or `null` when a retry upload is needed (with `closedOriginal: true` when the server closed [requestId]).
  Future<({PhotoJobState? resolved, bool closedOriginal})> _checkServerBeforeRetry(
    String requestId,
    ({String userId, int session})? owner,
  ) async {
    try {
      final Object? data = _withBalance(await _lookup(<String, Object?>{'requestId': requestId}), owner);
      if (data is Map) {
        final Object? state = data['state'];
        if (state == 'unknown') return (resolved: null, closedOriginal: true);
        if (state == 'running') {
          return (
            resolved: const PhotoJobFailed(reason: PhotoJobFailure.inProgress, charged: false, refunded: false),
            closedOriginal: false,
          );
        }
        if (state == 'succeeded' || state == 'failed') {
          return (resolved: parsePhotoJobResult(data), closedOriginal: false);
        }
      }
    } catch (error) {
      logger.w('[PhotoWallpaper] pre-retry job lookup failed (${error.runtimeType})');
    }
    return (resolved: null, closedOriginal: false);
  }

  static int _extendUploadSide(PhotoSize size, PhotoSize targetSize, PhotoPlacement? placement) {
    final int minimumLongSide = (256 * math.max(size.width, size.height) / size.shortSide).ceil();
    final PhotoPlacement effective = placement ?? PhotoPlacement.fit(canvas: targetSize, photo: size);
    final int placementLongSide = math.max(effective.width, effective.height).clamp(256, photoExtendUploadSide);
    return math.max(placementLongSide, minimumLongSide).clamp(256, photoUpscaleUploadSide);
  }

  /// Target upload size for a Restyle center-crop to [targetSize], or `null` when cropping would drop below the
  /// server's 256 px minimum short side (extreme panoramas keep an uncropped resize for the server to crop).
  static PhotoSize? _restyleCropOutputSize(PhotoSize source, PhotoSize targetSize) {
    final double cropScale = math.min(source.width / targetSize.width, source.height / targetSize.height);
    final int cropWidth = (targetSize.width * cropScale).round().clamp(1, source.width);
    final int cropHeight = (targetSize.height * cropScale).round().clamp(1, source.height);
    if (math.min(cropWidth, cropHeight) < 256) return null;
    if (cropWidth > targetSize.width || cropHeight > targetSize.height) return targetSize;
    return PhotoSize(cropWidth, cropHeight);
  }

  /// Requests a presigned R2 PUT URL and uploads raw binary JPEG bytes directly, avoiding +33% base64 JSON bloat.
  /// Falls back to legacy inline base64 when `requestPhotoUploadUrl` is not deployed (`unimplemented` / `not-found`)
  /// or staging storage is unconfigured.
  Future<({String? uploadId, PhotoJobFailed? failure})> _uploadStagedJpeg(
    Uint8List jpeg,
    ({String userId, int session})? owner,
  ) async {
    final PhotoJobCall? requestUploadUrl = _requestUploadUrl;
    if (requestUploadUrl == null) return (uploadId: null, failure: null);

    final String digest = sha256.convert(jpeg).toString();
    final Map<String, Object?> grantRequest = <String, Object?>{
      'contentType': 'image/jpeg',
      'contentLength': jpeg.length,
      'sha256': digest,
    };

    Object? rawGrant;
    for (int attempt = 0; ; attempt++) {
      if (_ownerChanged(owner)) {
        return (
          uploadId: null,
          failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
        );
      }
      try {
        rawGrant = await requestUploadUrl(grantRequest);
        break;
      } on FirebaseFunctionsException catch (error) {
        if (error.code == 'unimplemented' ||
            error.code == 'not-found' ||
            (error.code == 'failed-precondition' && error.message == 'storage_unconfigured')) {
          logger.w('[PhotoWallpaper] requestPhotoUploadUrl ${error.code}; falling back to inline upload');
          return (uploadId: null, failure: null);
        }
        logger.w('[PhotoWallpaper] requestPhotoUploadUrl failed: ${error.code}');
        final bool dropped = const <String>{'deadline-exceeded', 'unavailable', 'internal'}.contains(error.code);
        if (!dropped || attempt > 0) {
          return (uploadId: null, failure: photoJobFailureFor(error.code, error.message));
        }
      } catch (error) {
        logger.w('[PhotoWallpaper] requestPhotoUploadUrl failed (${error.runtimeType})');
        if (attempt > 0) {
          return (
            uploadId: null,
            failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
          );
        }
      }
    }

    if (rawGrant is! Map) {
      return (
        uploadId: null,
        failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
      );
    }
    final Object? uploadId = rawGrant['uploadId'];
    final Object? uploadUrlRaw = rawGrant['uploadUrl'];
    final Object? headersRaw = rawGrant['requiredHeaders'];
    final Uri? uploadUri = uploadUrlRaw is String ? Uri.tryParse(uploadUrlRaw) : null;
    if (uploadId is! String ||
        uploadId.isEmpty ||
        uploadUri == null ||
        (uploadUri.scheme != 'https' && uploadUri.scheme != 'http')) {
      return (
        uploadId: null,
        failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
      );
    }
    final Map<String, String> headers = <String, String>{};
    if (headersRaw is Map) {
      headersRaw.forEach((Object? key, Object? value) {
        if (key is String && value is String) headers[key] = value;
      });
    }
    headers.putIfAbsent('content-type', () => 'image/jpeg');
    headers.putIfAbsent('x-amz-content-sha256', () => digest);

    for (int attempt = 0; ; attempt++) {
      if (_ownerChanged(owner)) {
        return (
          uploadId: null,
          failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
        );
      }
      try {
        await _putUploadBytes(uploadUri, jpeg, headers);
        return (uploadId: uploadId, failure: null);
      } catch (error) {
        logger.w('[PhotoWallpaper] staged binary PUT failed (${error.runtimeType})');
        if (attempt > 0) {
          return (
            uploadId: null,
            failure: const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false),
          );
        }
      }
    }
  }

  /// Runs [job], and if the connection drops checks `getPhotoWallpaper` first before retrying the callable.
  /// When the server already received the job (`running`, `succeeded`, or `failed`), returns its state without
  /// re-sending the request. When `getPhotoWallpaper` returns `unknown` (closing the original [requestId]), retries
  /// once with a fresh request ID.
  Future<PhotoJobState> run(
    PhotoJob job, {
    required String requestId,
    required PhotoSize targetSize,
    PhotoPlacement? placement,
  }) async {
    final ({String userId, int session})? owner = _currentOwner();
    final Uint8List jpeg;
    try {
      final PhotoSize size = job.source.size;
      if (job.mode == PhotoJobMode.upscale) {
        jpeg = await _toUploadJpeg(job.source.bytes, photoUpscaleUploadSide);
      } else if (job.mode == PhotoJobMode.restyle) {
        if (_toRestyleJpeg != null) {
          jpeg = await _toRestyleJpeg(job.source.bytes, size, targetSize);
        } else if (_hasCustomUploadJpeg) {
          final PhotoSize? cropOut = _restyleCropOutputSize(size, targetSize);
          final int minimumLongSide = (256 * math.max(size.width, size.height) / size.shortSide).ceil();
          final int restyleSide = cropOut != null
              ? math.max(cropOut.width, cropOut.height).clamp(256, photoExtendUploadSide)
              : math.max(photoExtendUploadSide, minimumLongSide).clamp(photoExtendUploadSide, photoUpscaleUploadSide);
          jpeg = await _toUploadJpeg(job.source.bytes, restyleSide);
        } else {
          jpeg = await _restyleUploadJpegOf(job.source.bytes, size, targetSize);
        }
      } else {
        jpeg = await _toUploadJpeg(job.source.bytes, _extendUploadSide(size, targetSize, placement));
      }
    } catch (_) {
      return const PhotoJobFailed(reason: PhotoJobFailure.unreadable, charged: false, refunded: false);
    }
    if (_ownerChanged(owner)) {
      return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
    }
    final ({String? uploadId, PhotoJobFailed? failure}) staged = await _uploadStagedJpeg(jpeg, owner);
    if (staged.failure case final PhotoJobFailed failure?) {
      return failure;
    }
    final Map<String, Object?> payload = <String, Object?>{
      'requestId': requestId,
      'mode': job.mode.name,
      'target': job.target.name,
      if (job.target == PhotoJobTarget.phone) ...<String, Object?>{
        'targetWidth': targetSize.width,
        'targetHeight': targetSize.height,
      },
      if (job.mode == PhotoJobMode.extend && placement != null) 'placement': placement.toJson(),
      if (job.style case final AiStylePreset style) 'styleId': style.apiValue,
      if (staged.uploadId case final String uploadId?) 'uploadId': uploadId else 'image': base64Encode(jpeg),
    };
    Map<String, Object?> activePayload = payload;
    for (int attempt = 0; ; attempt++) {
      if (_ownerChanged(owner)) {
        return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
      }
      try {
        return parsePhotoJobResult(_withBalance(await _call(activePayload), owner));
      } on FirebaseFunctionsException catch (error) {
        logger.w('[PhotoWallpaper] job call failed: ${error.code}');
        final bool dropped = const <String>{'deadline-exceeded', 'unavailable', 'internal'}.contains(error.code);
        if (!dropped || attempt > 0) return photoJobFailureFor(error.code, error.message);
      } catch (error) {
        logger.w('[PhotoWallpaper] job call failed (${error.runtimeType})');
        if (attempt > 0) {
          return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
        }
      }
      if (_ownerChanged(owner)) {
        return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
      }
      final ({PhotoJobState? resolved, bool closedOriginal}) check = await _checkServerBeforeRetry(requestId, owner);
      if (_ownerChanged(owner)) {
        return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
      }
      if (check.resolved case final PhotoJobState state?) {
        return state;
      }
      if (check.closedOriginal) {
        final String retryRequestId = _nextRequestId();
        if (owner != null) {
          final bool persisted;
          try {
            persisted = await _replacePendingRequestId(
              userId: owner.userId,
              oldRequestId: requestId,
              newRequestId: retryRequestId,
            );
          } catch (error) {
            logger.w('[PhotoWallpaper] pending job update before retry failed (${error.runtimeType})');
            return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
          }
          if (!persisted) {
            logger.w('[PhotoWallpaper] no pending job to move to the retry request ID');
            return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
          }
        }
        activePayload = <String, Object?>{...payload, 'requestId': retryRequestId};
      }
    }
  }

  static Future<Object?> _lookupCallable(Map<String, Object?> payload) async =>
      (await appFunctions.httpsCallable('getPhotoWallpaper').call<Object?>(payload)).data;

  static Future<String?> _readPendingSetting() async =>
      getIt<SettingsLocalDataSource>().get<String?>(PersistenceKeys.photoWallPendingJob);

  static Future<void> _writePendingSetting(String? json) => json == null
      ? getIt<SettingsLocalDataSource>().delete(PersistenceKeys.photoWallPendingJob)
      : getIt<SettingsLocalDataSource>().set(PersistenceKeys.photoWallPendingJob, json);

  static Future<Object?> _callCallable(Map<String, Object?> payload) async =>
      (await appFunctions
              .httpsCallable('createPhotoWallpaper', options: HttpsCallableOptions(timeout: photoJobTimeout))
              .call<Object?>(payload))
          .data;

  static Future<Object?> _requestUploadUrlCallable(Map<String, Object?> payload) async =>
      (await appFunctions
              .httpsCallable('requestPhotoUploadUrl', options: HttpsCallableOptions(timeout: _photoUploadUrlTimeout))
              .call<Object?>(payload))
          .data;

  static Future<void> _putBinaryBytes(Uri url, Uint8List bytes, Map<String, String> headers) async {
    final HttpClientRequest request = await PrismHttpClient.ioClient.putUrl(url).timeout(_photoPutTimeout);
    final HttpClientResponse response;
    try {
      request.followRedirects = false;
      request.contentLength = bytes.length;
      headers.forEach((String key, String value) {
        if (key.toLowerCase() == 'content-length') return;
        request.headers.set(key, value);
      });
      request.add(bytes);
      response = await request.close().timeout(_photoPutTimeout);
    } catch (_) {
      request.abort();
      rethrow;
    }
    try {
      await response.drain<void>().timeout(_photoPutTimeout);
    } catch (_) {
      // Best-effort drain so the keep-alive socket can be reused.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Photo upload PUT failed with status ${response.statusCode}', uri: url);
    }
  }

  static Future<Uint8List?> _pickFromGallery() async {
    final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (file == null) return null;
    final Directory temporaryDirectory = Platform.isIOS ? Directory.systemTemp : await getTemporaryDirectory();
    return readAndCleanupPickedPhoto(file, temporaryDirectory: temporaryDirectory);
  }

  /// The upright size: the decoder reports the stored size, and a small upright decode gives the turn.
  static Future<PhotoSize> _uprightSize(Uint8List bytes) async {
    int storedWidth = 0;
    int storedHeight = 0;
    final ui.Codec codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (int width, int height) {
        storedWidth = width;
        storedHeight = height;
        return width >= height ? const ui.TargetImageSize(width: 256) : const ui.TargetImageSize(height: 256);
      },
    );
    try {
      final ui.Image small = (await codec.getNextFrame()).image;
      try {
        final bool turned = small.width != small.height && (storedWidth > storedHeight) != (small.width > small.height);
        return turned ? PhotoSize(storedHeight, storedWidth) : PhotoSize(storedWidth, storedHeight);
      } finally {
        small.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  /// Decodes to raw pixels, then encodes a JPEG at Q86. A JPEG made from raw pixels has no EXIF, GPS or other metadata.
  static Future<Uint8List> _uploadJpegOf(Uint8List bytes, int longSide) async {
    final ui.Image image = await decodePhotoAtMost(bytes, longSide);
    try {
      return await encodeJpeg(image, quality: _photoUploadJpegQuality);
    } finally {
      image.dispose();
    }
  }

  /// Center-crops to [targetSize] aspect and caps dimensions to [targetSize] before encoding at JPEG Q86 so Restyle
  /// never uploads pixels that the server's `cropToShape` would immediately discard.
  static Future<Uint8List> _restyleUploadJpegOf(Uint8List bytes, PhotoSize sourceSize, PhotoSize targetSize) async {
    final PhotoSize? cropOut = _restyleCropOutputSize(sourceSize, targetSize);
    if (cropOut == null) {
      final int minimumLongSide = (256 * math.max(sourceSize.width, sourceSize.height) / sourceSize.shortSide).ceil();
      final int fallbackSide = math
          .max(photoExtendUploadSide, minimumLongSide)
          .clamp(photoExtendUploadSide, photoUpscaleUploadSide);
      return _uploadJpegOf(bytes, fallbackSide);
    }
    final double cropScale = math.min(sourceSize.width / targetSize.width, sourceSize.height / targetSize.height);
    final double cropWidth = math.min(sourceSize.width.toDouble(), targetSize.width * cropScale);
    final double decodeScale = (cropOut.width / cropWidth).clamp(0.0, 1.0);
    final int sourceLongSide = math.max(sourceSize.width, sourceSize.height);
    final int outLongSide = math.max(cropOut.width, cropOut.height);
    final int decodeLongSide = (sourceLongSide * decodeScale).ceil().clamp(outLongSide, photoUpscaleUploadSide);
    final ui.Image decoded = await decodePhotoAtMost(bytes, decodeLongSide);
    try {
      if (decoded.width == cropOut.width && decoded.height == cropOut.height) {
        return await encodeJpeg(decoded, quality: _photoUploadJpegQuality);
      }
      final double actualScale = math.min(decoded.width / targetSize.width, decoded.height / targetSize.height);
      final double srcW = math.min(decoded.width.toDouble(), targetSize.width * actualScale);
      final double srcH = math.min(decoded.height.toDouble(), targetSize.height * actualScale);
      final ui.Rect srcRect = ui.Rect.fromLTWH((decoded.width - srcW) / 2, (decoded.height - srcH) / 2, srcW, srcH);
      final ui.Rect dstRect = ui.Rect.fromLTWH(0, 0, cropOut.width.toDouble(), cropOut.height.toDouble());
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(decoded, srcRect, dstRect, ui.Paint()..filterQuality = ui.FilterQuality.high);
      final ui.Picture picture = recorder.endRecording();
      try {
        final ui.Image cropped = await picture.toImage(cropOut.width, cropOut.height);
        try {
          return await encodeJpeg(cropped, quality: _photoUploadJpegQuality);
        } finally {
          cropped.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      decoded.dispose();
    }
  }
}

/// Reads a picker-owned cache copy and removes it. Never deletes a path outside the app's temporary directory.
Future<Uint8List> readAndCleanupPickedPhoto(XFile file, {required Directory temporaryDirectory}) async {
  try {
    return await file.readAsBytes();
  } finally {
    // Best effort: a cleanup error must not replace the photo that was read.
    try {
      final String tempPath = p.normalize(p.absolute(temporaryDirectory.path));
      final String pickedPath = p.normalize(p.absolute(file.path));
      final FileSystemEntityType type = await FileSystemEntity.type(pickedPath, followLinks: false);
      if (type == FileSystemEntityType.file) {
        final String realTempPath = await Directory(tempPath).resolveSymbolicLinks();
        final String realPickedPath = await File(pickedPath).resolveSymbolicLinks();
        if (p.isWithin(realTempPath, realPickedPath)) await File(pickedPath).delete();
      }
    } catch (error) {
      logger.w('[PhotoWallpaper] picker copy cleanup failed (${error.runtimeType})');
    }
  }
}

/// The job state from the callable's result.
PhotoJobState parsePhotoJobResult(Object? data) {
  if (data is! Map) return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
  if (data['state'] == 'succeeded' && data['imageUrl'] is String && data['width'] is int && data['height'] is int) {
    return PhotoJobSucceeded(
      jobId: data['jobId'] as String? ?? '',
      imageUrl: data['imageUrl'] as String,
      size: PhotoSize(data['width'] as int, data['height'] as int),
      watermarked: data['watermarked'] == true,
    );
  }
  if (data['state'] != 'failed') {
    return const PhotoJobFailed(reason: PhotoJobFailure.network, charged: false, refunded: false);
  }
  final Object? cost = data['cost'];
  return PhotoJobFailed(
    reason: PhotoJobFailure.fromWire(data['reason']),
    charged: true,
    refunded: data['refunded'] == true,
    cost: cost is int && cost >= 0 ? cost : null,
  );
}

/// A refusal from the callable. Every refusal except `aborted` happens before the charge.
PhotoJobFailed photoJobFailureFor(String code, String? message) {
  final PhotoJobFailure reason = switch (code) {
    'unauthenticated' => PhotoJobFailure.signIn,
    'resource-exhausted' => message == 'busy' ? PhotoJobFailure.busy : PhotoJobFailure.dailyLimit,
    'failed-precondition' =>
      message == 'insufficient_coins' ? PhotoJobFailure.insufficientCoins : PhotoJobFailure.unreadable,
    'invalid-argument' => PhotoJobFailure.unreadable,
    'aborted' => PhotoJobFailure.inProgress,
    _ => PhotoJobFailure.network,
  };
  return PhotoJobFailed(reason: reason, charged: false, refunded: false);
}
