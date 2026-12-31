import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

enum UploadSourceKind {
  owned,
  github;

  static UploadSourceKind? fromData(Object? value) => switch (value) {
    'owned' => owned,
    'github' => github,
    _ => null,
  };
}

class GitHubContent {
  const GitHubContent({required this.downloadUrl, required this.path, required this.sha, this.sourceKind});

  factory GitHubContent.fromData(Map<String, dynamic> data) {
    final Map<String, dynamic> content = (data['content'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    return GitHubContent(
      downloadUrl: content['download_url'] as String?,
      path: content['path'] as String?,
      sha: content['sha'] as String?,
      sourceKind: UploadSourceKind.fromData(data['sourceKind']),
    );
  }

  final String? downloadUrl;
  final String? path;
  final String? sha;
  final UploadSourceKind? sourceKind;
}

const int _isolateHashThresholdBytes = 256 * 1024;
const Duration _defaultDirectUploadTimeout = Duration(minutes: 2);
const Set<String> _mp4SniffBrands = <String>{
  'isom',
  'iso2',
  'iso3',
  'iso4',
  'iso5',
  'iso6',
  'mp41',
  'mp42',
  'avc1',
  'M4V ',
  'M4VP',
  'dash',
  'msnv',
  '3gp4',
  '3gp5',
  '3gp6',
};

String _computeSha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

/// Sniffs media content type from file magic bytes, mirroring `sniffMediaContentType` in
/// `functions/src/ownedAssetDelivery.ts`. Returns null when the header is not an allowed media format.
String? _sniffMediaContentType(Uint8List bytes) {
  if (bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a) {
    return 'image/png';
  }
  if (bytes.length >= 6) {
    final String gifHeader = latin1.decode(bytes.sublist(0, 6));
    if (gifHeader == 'GIF87a' || gifHeader == 'GIF89a') return 'image/gif';
  }
  if (bytes.length >= 12 &&
      latin1.decode(bytes.sublist(0, 4)) == 'RIFF' &&
      latin1.decode(bytes.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  if (bytes.length >= 12 && latin1.decode(bytes.sublist(4, 8)) == 'ftyp') {
    final String brand = latin1.decode(bytes.sublist(8, 12));
    if (brand == 'avif') return 'image/avif';
    if (brand == 'heic' || brand == 'heix' || brand == 'hevc' || brand == 'heim' || brand == 'heis') {
      return 'image/heic';
    }
    if (brand == 'mif1' || brand == 'msf1') return 'image/heif';
    if (brand != 'qt  ') {
      if (_mp4SniffBrands.contains(brand)) return 'video/mp4';
      final int boxSize = (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
      final int limit = boxSize >= 16 && boxSize < bytes.length ? boxSize : bytes.length;
      final int cappedLimit = limit > 64 ? 64 : limit;
      for (int at = 16; at + 4 <= cappedLimit; at += 4) {
        if (_mp4SniffBrands.contains(latin1.decode(bytes.sublist(at, at + 4)))) {
          return 'video/mp4';
        }
      }
    }
  }
  return null;
}

String? _resolveDirectUploadPurpose({required String? purpose, required String path, required String contentType}) {
  final String normalized = path.trim();
  if (normalized.isEmpty) return null;
  final String name = normalized.split('/').last;
  final bool isLiveVideo = name.startsWith('live_') && name.endsWith('.mp4');
  final bool isLiveFrame = name.startsWith('frame_');
  final bool isProfile = name.startsWith('profile_') || normalized.startsWith('profile/');
  final bool isVideoType = contentType == 'video/mp4';

  if (purpose == 'profile') {
    return isProfile && !isVideoType ? 'profile' : null;
  }
  if (purpose == 'live') {
    if (isLiveVideo) return isVideoType ? 'live' : null;
    if (isLiveFrame) return !isVideoType ? 'live' : null;
    return null;
  }
  if (purpose == 'wall') {
    return !isLiveVideo && !isLiveFrame && !isProfile && !isVideoType ? 'wall' : null;
  }
  if (purpose == 'wallpaper') {
    if (isLiveVideo) return isVideoType ? 'live' : null;
    if (isLiveFrame) return !isVideoType ? 'live' : null;
    if (!isProfile && !isVideoType) return 'wall';
  }
  return null;
}

bool _isDirectUploadUnavailable(FirebaseFunctionsException error) {
  if (error.code == 'unimplemented' || error.code == 'not-found') return true;
  if (error.code == 'failed-precondition') {
    final String message = (error.message ?? '').toLowerCase();
    return message.contains('not enabled');
  }
  return false;
}

bool _isAllowedUploadUri(Uri uri) {
  if (uri.scheme == 'https') return uri.host.isNotEmpty;
  if (uri.scheme == 'http') {
    return uri.host == '127.0.0.1' || uri.host == 'localhost' || uri.host == '::1';
  }
  return false;
}

/// True for the server answers that mean an upload can no longer be finished, so a retry must start a new one.
bool _isUploadDead(FirebaseFunctionsException error) => switch (error.code) {
  'not-found' || 'failed-precondition' || 'permission-denied' => true,
  // A call that timed out has this code too, but its upload can still be finished.
  'deadline-exceeded' => (error.message ?? '').toLowerCase().contains('session has expired'),
  _ => false,
};

class GitHubContentApi {
  /// Uploads whose file was sent but whose `finalizeOwnedUpload` answer never came, by account and file. The server
  /// refuses a second upload to a path that it finished, so a retry must finish the first one.
  static final Map<(String, String, String, String), String> _unfinishedUploads =
      <(String, String, String, String), String>{};

  Future<void> deleteWallAsset({
    required String wallId,
    required String originalObjectId,
    required String assetRole,
  }) async {
    await appFunctions.httpsCallable('githubDeleteFile').call(<String, dynamic>{
      'wallId': wallId,
      'originalObjectId': originalObjectId,
      'assetRole': assetRole,
    });
  }

  /// Uploads raw binary [bytes] directly to R2 via `requestOwnedUploadUrl` -> binary `PUT` -> `finalizeOwnedUpload`,
  /// eliminating +33% base64 JSON inflation and the Cloud Functions body double-hop.
  ///
  /// Falls back gracefully to legacy [putFile] (`githubPutFile`) when the deployed backend does not yet expose the
  /// presigned upload callables or when direct upload is not applicable for this asset. Only a refused
  /// `requestOwnedUploadUrl` falls back: a later failure means that direct upload is available, so it is thrown.
  /// Throws a [StateError] instead of requesting an upload or falling back when the account changed, or the new account
  /// would own the upload.
  Future<GitHubContent> putBinaryFile({
    required String repo,
    required String path,
    required List<int> bytes,
    required String message,
    String? sha,
    String? purpose,
    Duration? timeout,
  }) async {
    final Uint8List data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final String? contentType = sha == null && data.isNotEmpty ? _sniffMediaContentType(data) : null;
    final String? directPurpose = contentType == null
        ? null
        : _resolveDirectUploadPurpose(purpose: purpose, path: path, contentType: contentType);

    if (directPurpose == null || contentType == null) {
      return putFile(
        repo: repo,
        path: path,
        contentBase64: base64Encode(data),
        message: message,
        sha: sha,
        purpose: purpose,
        timeout: timeout,
      );
    }

    final (String, bool) session = _currentSession();
    final GitHubContent? direct = await _putViaPresignedR2(
      session: session,
      repo: repo,
      path: path.trim(),
      bytes: data,
      directPurpose: directPurpose,
      contentType: contentType,
      timeout: timeout,
    );
    if (direct != null) return direct;
    _requireSession(session);
    return putFile(
      repo: repo,
      path: path,
      contentBase64: base64Encode(data),
      message: message,
      sha: sha,
      purpose: purpose,
      timeout: timeout,
    );
  }

  static (String, bool) _currentSession() => (app_state.prismUser.id, app_state.prismUser.loggedIn);

  static void _requireSession((String, bool) session) {
    if (_currentSession() != session) throw StateError('The session changed during the upload.');
  }

  /// Null when the backend does not offer direct uploads.
  Future<GitHubContent?> _putViaPresignedR2({
    required (String, bool) session,
    required String repo,
    required String path,
    required Uint8List bytes,
    required String directPurpose,
    required String contentType,
    Duration? timeout,
  }) async {
    final String digest = bytes.length >= _isolateHashThresholdBytes
        ? await compute(_computeSha256Hex, bytes, debugLabel: 'upload.sha256')
        : _computeSha256Hex(bytes);
    // A large file is hashed in an isolate, and the account can change meanwhile.
    _requireSession(session);

    final String trimmedRepo = repo.trim();
    final Duration uploadTimeout = timeout ?? _defaultDirectUploadTimeout;
    final (String, String, String, String) uploadKey = (session.$1, trimmedRepo, path, digest);
    if (_unfinishedUploads[uploadKey] case final String unfinished?) {
      try {
        return await _finalizeUpload(uploadKey, unfinished, uploadTimeout);
      } on FirebaseFunctionsException catch (error) {
        if (!_isUploadDead(error)) rethrow;
        // First, because the server also refuses the upload to an account that signed in meanwhile.
        _requireSession(session);
        _unfinishedUploads.remove(uploadKey);
      }
    }

    final HttpsCallableResult<Object?> requestResult;
    try {
      requestResult = await appFunctions
          .httpsCallable('requestOwnedUploadUrl', options: HttpsCallableOptions(timeout: const Duration(seconds: 30)))
          .call<Object?>(<String, Object?>{
            'purpose': directPurpose,
            'path': path,
            'contentType': contentType,
            'contentLength': bytes.length,
            'sha256': digest,
            if (trimmedRepo.isNotEmpty) 'repo': trimmedRepo,
          });
    } on FirebaseFunctionsException catch (error) {
      if (!_isDirectUploadUnavailable(error)) rethrow;
      logger.i('Presigned upload unavailable (${error.code}); falling back to githubPutFile.', tag: 'Upload');
      return null;
    }

    final Object? rawGrant = requestResult.data;
    if (rawGrant is! Map) {
      throw const FormatException('Malformed presigned upload response.');
    }
    final Object? uploadId = rawGrant['uploadId'];
    final Object? uploadUrlRaw = rawGrant['uploadUrl'];
    final Object? method = rawGrant['method'];
    final Object? rawHeaders = rawGrant['requiredHeaders'];
    if (uploadId is! String ||
        uploadId.isEmpty ||
        uploadUrlRaw is! String ||
        uploadUrlRaw.isEmpty ||
        method != 'PUT' ||
        rawHeaders is! Map) {
      throw const FormatException('Incomplete presigned upload grant.');
    }

    final Uri? uploadUri = Uri.tryParse(uploadUrlRaw);
    if (uploadUri == null || !_isAllowedUploadUri(uploadUri)) {
      throw const FormatException('Invalid presigned upload URL.');
    }

    final Map<String, String> requiredHeaders = <String, String>{};
    for (final MapEntry<Object?, Object?> entry in rawHeaders.entries) {
      if (entry.key is! String || entry.value is! String) {
        throw const FormatException('Malformed presigned upload headers.');
      }
      requiredHeaders[entry.key! as String] = entry.value! as String;
    }

    final String? declaredLength = requiredHeaders[HttpHeaders.contentLengthHeader];
    if (declaredLength != null && int.tryParse(declaredLength) != bytes.length) {
      throw const FormatException('Presigned upload content-length mismatch.');
    }

    await _putBinaryBytes(uri: uploadUri, bytes: bytes, requiredHeaders: requiredHeaders, timeout: uploadTimeout);
    _unfinishedUploads[uploadKey] = uploadId;
    return _finalizeUpload(uploadKey, uploadId, uploadTimeout);
  }

  Future<GitHubContent> _finalizeUpload(
    (String, String, String, String) uploadKey,
    String uploadId,
    Duration timeout,
  ) async {
    final HttpsCallableResult<Object?> finalizeResult = await appFunctions
        .httpsCallable('finalizeOwnedUpload', options: HttpsCallableOptions(timeout: timeout))
        .call<Object?>(<String, Object?>{'uploadId': uploadId});

    final Object? rawReceipt = finalizeResult.data;
    if (rawReceipt is! Map) {
      throw const FormatException('Malformed finalizeOwnedUpload response.');
    }
    _unfinishedUploads.remove(uploadKey);
    return GitHubContent.fromData(Map<String, dynamic>.from(rawReceipt));
  }

  Future<void> _putBinaryBytes({
    required Uri uri,
    required Uint8List bytes,
    required Map<String, String> requiredHeaders,
    required Duration timeout,
  }) async {
    final HttpClientRequest request = await PrismHttpClient.ioClient
        .openUrl('PUT', uri)
        .timeout(const Duration(seconds: 30));
    request.contentLength = bytes.length;
    for (final MapEntry<String, String> entry in requiredHeaders.entries) {
      if (entry.key.toLowerCase() == HttpHeaders.contentLengthHeader) continue;
      request.headers.set(entry.key, entry.value);
    }
    request.add(bytes);
    StreamSubscription<List<int>>? body;
    Future<int> send() async {
      final HttpClientResponse response = await request.close();
      final StreamSubscription<List<int>> reading = body = response.listen(null);
      await reading.asFuture<void>();
      return response.statusCode;
    }

    final int statusCode;
    try {
      statusCode = await send().timeout(timeout);
    } on TimeoutException {
      // Closes the connection: `abort` before the answer starts, `cancel` while its body is read.
      request.abort();
      unawaited(body?.cancel());
      rethrow;
    }
    if (statusCode < 200 || statusCode >= 300) {
      throw HttpException('Direct upload PUT failed ($statusCode).', uri: uri);
    }
  }

  Future<GitHubContent> putFile({
    required String repo,
    required String path,
    required String contentBase64,
    required String message,
    String? sha,
    String? purpose,
    Duration? timeout,
  }) async {
    final HttpsCallable callable = timeout == null
        ? appFunctions.httpsCallable('githubPutFile')
        : appFunctions.httpsCallable('githubPutFile', options: HttpsCallableOptions(timeout: timeout));
    final result = await callable.call(<String, dynamic>{
      'repo': repo,
      'path': path,
      'contentBase64': contentBase64,
      'message': message,
      if (sha != null) 'sha': sha,
      if (purpose != null) 'purpose': purpose,
    });
    return GitHubContent.fromData(Map<String, dynamic>.from(result.data as Map));
  }

  Future<void> deleteFile({
    required String repo,
    required String path,
    required String sha,
    required String message,
    UploadSourceKind? sourceKind,
  }) async {
    await appFunctions.httpsCallable('githubDeleteFile').call(<String, dynamic>{
      'repo': repo,
      'path': path,
      'sha': sha,
      'message': message,
      if (sourceKind != null) 'sourceKind': sourceKind.name,
    });
  }
}
