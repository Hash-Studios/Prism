import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/core/widgets/popup/edit_profile_panel.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingGitHubContentApi extends GitHubContentApi {
  String? repo;
  String? path;
  List<int>? bytes;
  String? message;
  String? purpose;
  String? returnDownloadUrl;

  @override
  Future<GitHubContent> putBinaryFile({
    required String repo,
    required String path,
    required List<int> bytes,
    required String message,
    String? sha,
    String? purpose,
    Duration? timeout,
  }) async {
    this.repo = repo;
    this.path = path;
    this.bytes = List<int>.from(bytes);
    this.message = message;
    this.purpose = purpose;
    return GitHubContent(
      downloadUrl: returnDownloadUrl ?? 'https://images.prismwalls.com/previews/$path',
      path: path,
      sha: 'abc123',
      sourceKind: UploadSourceKind.owned,
    );
  }
}

void main() {
  test('upload names carry profile_ prefix, user id and a timestamp so two uploads never share a path', () {
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1700000000000), 'profile_uid1_1700000000000_photo.jpg');
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1), isNot(uploadFileName('uid2', 'photo.jpg', epochMs: 1)));
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1), isNot(uploadFileName('uid1', 'photo.jpg', epochMs: 2)));
  });

  test('uploadProfileImage uploads binary WebP with profile_ prefix and purpose profile', () async {
    final _RecordingGitHubContentApi api = _RecordingGitHubContentApi();
    final Uint8List webpBytes = Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46, 1, 2, 3, 4, 0x57, 0x45, 0x42, 0x50]);
    int? capturedWidth;

    final String url = await uploadProfileImage(
      file: File('/tmp/avatar.png'),
      minWidth: 400,
      ownerId: 'uid1',
      ownsSession: () => true,
      epochMs: 1700000000000,
      encode: (File file, {required int minWidth}) async {
        capturedWidth = minWidth;
        return (bytes: webpBytes, format: CompressFormat.webp);
      },
      githubApi: api,
    );

    expect(capturedWidth, 400);
    expect(api.path, 'profile_uid1_1700000000000_avatar.webp');
    expect(api.message, 'profile_uid1_1700000000000_avatar.webp');
    expect(api.purpose, 'profile');
    expect(api.bytes, webpBytes);
    expect(url, 'https://images.prismwalls.com/previews/profile_uid1_1700000000000_avatar.webp');
  });

  test('uploadProfileImage keeps original extension when JPEG fallback is used', () async {
    final _RecordingGitHubContentApi api = _RecordingGitHubContentApi();
    final Uint8List jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);

    await uploadProfileImage(
      file: File('/tmp/cover.jpg'),
      minWidth: 1080,
      ownerId: 'uid2',
      ownsSession: () => true,
      epochMs: 1700000000001,
      encode: (File file, {required int minWidth}) async => (bytes: jpegBytes, format: CompressFormat.jpeg),
      githubApi: api,
    );

    expect(api.path, 'profile_uid2_1700000000001_cover.jpg');
    expect(api.purpose, 'profile');
    expect(api.bytes, jpegBytes);
  });

  test('uploadProfileImage aborts without uploading if the session changed during compression', () async {
    final _RecordingGitHubContentApi api = _RecordingGitHubContentApi();

    await expectLater(
      uploadProfileImage(
        file: File('/tmp/avatar.jpg'),
        minWidth: 400,
        ownerId: 'uid1',
        ownsSession: () => false,
        encode: (File file, {required int minWidth}) async =>
            (bytes: Uint8List.fromList(<int>[1, 2, 3]), format: CompressFormat.webp),
        githubApi: api,
      ),
      throwsStateError,
    );
    expect(api.path, isNull);
  });

  test('uploadProfileImage throws when upload returns an empty download URL', () async {
    final _RecordingGitHubContentApi api = _RecordingGitHubContentApi()..returnDownloadUrl = '';

    await expectLater(
      uploadProfileImage(
        file: File('/tmp/avatar.jpg'),
        minWidth: 400,
        ownerId: 'uid1',
        ownsSession: () => true,
        encode: (File file, {required int minWidth}) async =>
            (bytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]), format: CompressFormat.jpeg),
        githubApi: api,
      ),
      throwsStateError,
    );
  });
}
