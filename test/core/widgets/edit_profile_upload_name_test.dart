import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/core/widgets/popup/edit_profile_panel.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingGitHubContentApi extends GitHubContentApi {
  String? repo;
  String? path;
  String? contentBase64;
  String? message;
  String? purpose;

  @override
  Future<GitHubContent> putFile({
    required String repo,
    required String path,
    required String contentBase64,
    required String message,
    String? sha,
    String? purpose,
    Duration? timeout,
  }) async {
    this.repo = repo;
    this.path = path;
    this.contentBase64 = contentBase64;
    this.message = message;
    this.purpose = purpose;
    return GitHubContent(
      downloadUrl: 'https://raw.githubusercontent.com/org/walls/main/$path',
      path: path,
      sha: 'abc123',
    );
  }
}

void main() {
  test('upload names carry the user id and a timestamp so two uploads never share a path', () {
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1700000000000), 'uid1_1700000000000_photo.jpg');
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1), isNot(uploadFileName('uid2', 'photo.jpg', epochMs: 1)));
    expect(uploadFileName('uid1', 'photo.jpg', epochMs: 1), isNot(uploadFileName('uid1', 'photo.jpg', epochMs: 2)));
  });

  test('uploadProfileImage uploads WebP with .webp extension and purpose profile', () async {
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
    expect(api.path, 'uid1_1700000000000_avatar.webp');
    expect(api.message, 'uid1_1700000000000_avatar.webp');
    expect(api.purpose, 'profile');
    expect(api.contentBase64, base64Encode(webpBytes));
    expect(url, 'https://raw.githubusercontent.com/org/walls/main/uid1_1700000000000_avatar.webp');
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

    expect(api.path, 'uid2_1700000000001_cover.jpg');
    expect(api.purpose, 'profile');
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
}
