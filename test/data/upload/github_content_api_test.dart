import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';

final Uint8List _jpegBytes = Uint8List.fromList(<int>[0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);
final Uint8List _pngBytes = Uint8List.fromList(<int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4]);
final Uint8List _webpBytes = Uint8List.fromList(<int>[
  0x52,
  0x49,
  0x46,
  0x46,
  0x10,
  0x00,
  0x00,
  0x00,
  0x57,
  0x45,
  0x42,
  0x50,
  0x56,
  0x50,
  0x38,
  0x20,
]);
final Uint8List _mp4Bytes = Uint8List.fromList(<int>[
  0x00,
  0x00,
  0x00,
  0x14,
  0x66,
  0x74,
  0x79,
  0x70,
  0x69,
  0x73,
  0x6f,
  0x6d,
  0x00,
  0x00,
  0x00,
  0x00,
  0x69,
  0x73,
  0x6f,
  0x6d,
]);

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <Map<String, dynamic>>[];
  late CoinsTestBackend backend;
  setUp(() async {
    calls.clear();
    backend = CoinsTestBackend();
    await backend.install();
    backend.onCall = (name, parameters) async {
      expect(name, 'githubDeleteFile');
      calls.add(parameters);
      return <String, dynamic>{'ok': true};
    };
  });
  tearDown(() async {
    PrismHttpClient.resetForTesting();
    await getIt.reset();
  });

  test('delete sends the selector only when authoritative upload details supplied one', () async {
    final api = GitHubContentApi();
    for (final kind in <UploadSourceKind?>[UploadSourceKind.owned, UploadSourceKind.github, null]) {
      await api.deleteFile(repo: 'walls', path: 'private.jpg', sha: 'sha', message: 'delete', sourceKind: kind);
    }
    expect(calls.map((call) => call['sourceKind']), <String?>['owned', 'github', null]);
    expect(calls.last.containsKey('sourceKind'), isFalse);
  });

  test('manifest cleanup sends only opaque wall identity, R2 object ID and role', () async {
    final objectId = List<String>.filled(64, 'a').join();
    await GitHubContentApi().deleteWallAsset(wallId: 'wall', originalObjectId: objectId, assetRole: 'wallpaper');
    expect(calls.single, <String, dynamic>{'wallId': 'wall', 'originalObjectId': objectId, 'assetRole': 'wallpaper'});
  });

  test('wallpaper upload purpose is sent only when supplied', () async {
    backend.onCall = (name, parameters) async {
      expect(name, 'githubPutFile');
      calls.add(parameters);
      return <String, dynamic>{
        'content': <String, dynamic>{'path': 'file.jpg', 'sha': 'sha', 'download_url': 'https://example.test/file.jpg'},
      };
    };

    final api = GitHubContentApi();
    await api.putFile(repo: 'walls', path: 'wall.jpg', contentBase64: 'eA==', message: 'wall', purpose: 'wallpaper');
    await api.putFile(
      repo: 'walls',
      path: 'wall_thumb.jpg',
      contentBase64: 'eA==',
      message: 'wall_thumb',
      purpose: 'wallpaper',
    );
    await api.putFile(repo: 'walls', path: 'profile.jpg', contentBase64: 'eA==', message: 'profile');

    expect(calls[0]['purpose'], 'wallpaper');
    expect(calls[1]['purpose'], 'wallpaper');
    expect(calls[2].containsKey('purpose'), isFalse);
  });

  test('upload response retains authoritative source kind without URL inference', () {
    final content = GitHubContent.fromData(<String, dynamic>{
      'content': <String, dynamic>{'path': 'private.jpg', 'sha': 'sha', 'download_url': ''},
      'sourceKind': 'owned',
    });
    expect(content.sourceKind, UploadSourceKind.owned);
  });

  test('legacy and unknown source kinds stay unspecified, including empty originals', () {
    for (final kind in <Object?>[null, 'unexpected', 1]) {
      final content = GitHubContent.fromData(<String, dynamic>{
        'content': <String, dynamic>{'path': 'private.jpg', 'sha': 'sha', 'download_url': ''},
        if (kind != null) 'sourceKind': kind,
      });
      expect(content.sourceKind, isNull);
    }
  });

  group('putBinaryFile presigned R2 uploads', () {
    test('uploads wall, live video, live frame, and profile bytes directly via presigned PUT', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        final List<({String method, String path, Map<String, String> headers, Uint8List body})> putRequests =
            <({String method, String path, Map<String, String> headers, Uint8List body})>[];
        server.listen((HttpRequest request) async {
          final BytesBuilder builder = BytesBuilder(copy: false);
          await for (final List<int> chunk in request) {
            builder.add(chunk);
          }
          putRequests.add((
            method: request.method,
            path: request.uri.path,
            headers: <String, String>{
              'content-length': request.headers.value(HttpHeaders.contentLengthHeader) ?? '',
              'content-type': request.headers.value(HttpHeaders.contentTypeHeader) ?? '',
              'x-amz-content-sha256': request.headers.value('x-amz-content-sha256') ?? '',
            },
            body: builder.takeBytes(),
          ));
          request.response.statusCode = HttpStatus.ok;
          await request.response.close();
        });

        final List<(String, Map<String, dynamic>)> callableLog = <(String, Map<String, dynamic>)>[];
        int counter = 0;
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          callableLog.add((name, Map<String, dynamic>.from(parameters)));
          if (name == 'requestOwnedUploadUrl') {
            final String uploadId = 'upload_${++counter}';
            return <String, Object?>{
              'uploadId': uploadId,
              'uploadUrl': 'http://127.0.0.1:${server.port}/staging/$uploadId',
              'method': 'PUT',
              'requiredHeaders': <String, String>{
                'content-length': '${parameters['contentLength']}',
                'content-type': '${parameters['contentType']}',
                'x-amz-content-sha256': '${parameters['sha256']}',
              },
              'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
              'maxBytes': 15 * 1024 * 1024,
            };
          }
          if (name == 'finalizeOwnedUpload') {
            final String id = parameters['uploadId'] as String;
            return <String, Object?>{
              'content': <String, Object?>{
                'path': 'final_$id',
                'sha': 'sha_$id',
                'download_url': id == 'upload_1' ? '' : 'https://previews.test/$id.img',
              },
              'sourceKind': 'owned',
              'uploadId': id,
            };
          }
          fail('Unexpected callable $name');
        };

        final GitHubContentApi api = GitHubContentApi();

        // 1. Wall original (PNG bytes with misleading .jpg extension -> sniffs image/png).
        final GitHubContent wall = await api.putBinaryFile(
          repo: 'walls',
          path: 'uid1_100_photo.jpg',
          bytes: _pngBytes,
          message: 'uid1_100_photo.jpg',
          purpose: 'wallpaper',
        );
        expect(wall.sourceKind, UploadSourceKind.owned);
        expect(wall.downloadUrl, '');

        // 2. Live video MP4 -> purpose: 'live', video/mp4.
        final GitHubContent liveVideo = await api.putBinaryFile(
          repo: 'walls',
          path: 'live_uid1_100_clip.mp4',
          bytes: _mp4Bytes,
          message: 'live_uid1_100_clip.mp4',
          purpose: 'wallpaper',
          timeout: const Duration(minutes: 3),
        );
        expect(liveVideo.downloadUrl, 'https://previews.test/upload_2.img');

        // 3. Live frame JPEG -> purpose: 'live', image/jpeg.
        final GitHubContent liveFrame = await api.putBinaryFile(
          repo: 'walls',
          path: 'frame_1_uid1_100_clip.jpg',
          bytes: _jpegBytes,
          message: 'frame_1_uid1_100_clip.jpg',
          purpose: 'wallpaper',
        );
        expect(liveFrame.downloadUrl, 'https://previews.test/upload_3.img');

        // 4. Profile avatar WebP -> purpose: 'profile', image/webp.
        final GitHubContent avatar = await api.putBinaryFile(
          repo: 'walls',
          path: 'profile_uid1_100_avatar.webp',
          bytes: _webpBytes,
          message: 'profile_uid1_100_avatar.webp',
          purpose: 'profile',
        );
        expect(avatar.downloadUrl, 'https://previews.test/upload_4.img');

        // Verify requestOwnedUploadUrl specs.
        final List<Map<String, dynamic>> reqs = callableLog
            .where(((String, Map<String, dynamic>) e) => e.$1 == 'requestOwnedUploadUrl')
            .map(((String, Map<String, dynamic>) e) => e.$2)
            .toList();
        expect(reqs.map((Map<String, dynamic> r) => r['purpose']), <String>['wall', 'live', 'live', 'profile']);
        expect(reqs.map((Map<String, dynamic> r) => r['contentType']), <String>[
          'image/png',
          'video/mp4',
          'image/jpeg',
          'image/webp',
        ]);
        expect(reqs[0]['sha256'], sha256.convert(_pngBytes).toString());
        expect(reqs[1]['sha256'], sha256.convert(_mp4Bytes).toString());

        // Verify raw binary PUTs received exact bytes & signed headers (no base64).
        expect(putRequests, hasLength(4));
        expect(putRequests[0].method, 'PUT');
        expect(putRequests[0].body, _pngBytes);
        expect(putRequests[0].headers['content-type'], 'image/png');
        expect(putRequests[0].headers['content-length'], '${_pngBytes.length}');
        expect(putRequests[0].headers['x-amz-content-sha256'], sha256.convert(_pngBytes).toString());
        expect(putRequests[1].body, _mp4Bytes);
        expect(putRequests[2].body, _jpegBytes);
        expect(putRequests[3].body, _webpBytes);

        // Verify finalizeOwnedUpload was called for each upload and githubPutFile was never called.
        expect(callableLog.where(((String, Map<String, dynamic>) e) => e.$1 == 'finalizeOwnedUpload'), hasLength(4));
        expect(callableLog.where(((String, Map<String, dynamic>) e) => e.$1 == 'githubPutFile'), isEmpty);
      }, _RealHttpOverrides());
    });

    test('falls back to legacy githubPutFile when requestOwnedUploadUrl is unimplemented or not-found', () async {
      for (final String code in <String>['unimplemented', 'not-found']) {
        final List<String> names = <String>[];
        Map<String, dynamic>? legacyParams;
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          names.add(name);
          if (name == 'requestOwnedUploadUrl') {
            throw FirebaseFunctionsException(code: code, message: 'Not deployed');
          }
          expect(name, 'githubPutFile');
          legacyParams = parameters;
          return <String, Object?>{
            'content': <String, Object?>{
              'path': parameters['path'],
              'sha': 'legacy_sha',
              'download_url': 'https://legacy.test/wall.jpg',
            },
            'sourceKind': 'github',
          };
        };

        final GitHubContent result = await GitHubContentApi().putBinaryFile(
          repo: 'walls',
          path: 'uid1_1_wall.jpg',
          bytes: _jpegBytes,
          message: 'uid1_1_wall.jpg',
          purpose: 'wallpaper',
        );

        expect(names, <String>['requestOwnedUploadUrl', 'githubPutFile']);
        expect(legacyParams?['contentBase64'], base64Encode(_jpegBytes));
        expect(legacyParams?['purpose'], 'wallpaper');
        expect(result.sha, 'legacy_sha');
        expect(result.sourceKind, UploadSourceKind.github);
      }
    });

    test('does not fall back to githubPutFile on quota or permission errors', () async {
      final List<String> names = <String>[];
      backend.onCall = (String name, Map<String, dynamic> _) async {
        names.add(name);
        throw FirebaseFunctionsException(code: 'resource-exhausted', message: 'Free weekly wallpaper upload limit.');
      };

      await expectLater(
        GitHubContentApi().putBinaryFile(
          repo: 'walls',
          path: 'thumb_uid1_1_wall.jpg',
          bytes: _jpegBytes,
          message: 'thumb_uid1_1_wall.jpg',
          purpose: 'wallpaper',
        ),
        throwsA(
          isA<FirebaseFunctionsException>().having(
            (FirebaseFunctionsException e) => e.code,
            'code',
            'resource-exhausted',
          ),
        ),
      );
      expect(names, <String>['requestOwnedUploadUrl']);
    });

    for (final bool signOut in <bool>[true, false]) {
      test('does not fall back to githubPutFile after ${signOut ? 'sign-out' : 'an account switch'}', () async {
        final PrismUsersV2 user = app_state.prismUser;
        addTearDown(() => app_state.prismUser = user);
        final List<String> names = <String>[];
        backend.onCall = (String name, Map<String, dynamic> _) async {
          names.add(name);
          // A signed-out user can keep the old id for a moment.
          app_state.prismUser = createGuestPrismUser()
            ..id = signOut ? user.id : 'other'
            ..loggedIn = !signOut;
          throw FirebaseFunctionsException(code: 'not-found', message: 'Not deployed');
        };

        await expectLater(
          GitHubContentApi().putBinaryFile(
            repo: 'walls',
            path: 'profile_uid1_1_avatar.jpg',
            bytes: _jpegBytes,
            message: 'profile_uid1_1_avatar.jpg',
            purpose: 'profile',
          ),
          throwsStateError,
        );
        expect(names, <String>['requestOwnedUploadUrl']);
      });
    }

    test('does not request an upload when the account changes while a large file is hashed', () async {
      final PrismUsersV2 user = app_state.prismUser;
      addTearDown(() => app_state.prismUser = user);
      final List<String> names = <String>[];
      backend.onCall = (String name, Map<String, dynamic> _) async {
        names.add(name);
        throw FirebaseFunctionsException(code: 'resource-exhausted', message: 'Daily upload limit reached.');
      };

      final Future<GitHubContent> upload = GitHubContentApi().putBinaryFile(
        repo: 'walls',
        path: 'uid1_1_wall.jpg',
        bytes: Uint8List(256 * 1024)..setAll(0, _jpegBytes),
        message: 'uid1_1_wall.jpg',
        purpose: 'wallpaper',
      );
      app_state.prismUser = createGuestPrismUser()
        ..id = 'other'
        ..loggedIn = true;

      await expectLater(upload, throwsStateError);
      expect(names, isEmpty);
    });

    test('does not fall back to githubPutFile when finalizeOwnedUpload fails', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((HttpRequest request) async {
          await request.drain<void>();
          await request.response.close();
        });

        final List<String> names = <String>[];
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          names.add(name);
          if (name == 'requestOwnedUploadUrl') {
            return <String, Object?>{
              'uploadId': 'upload_gone',
              'uploadUrl': 'http://127.0.0.1:${server.port}/staging/upload_gone',
              'method': 'PUT',
              'requiredHeaders': <String, String>{'content-type': '${parameters['contentType']}'},
            };
          }
          throw FirebaseFunctionsException(code: 'not-found', message: 'Upload session was not found.');
        };

        await expectLater(
          GitHubContentApi().putBinaryFile(
            repo: 'walls',
            path: 'uid1_1_wall.jpg',
            bytes: _jpegBytes,
            message: 'uid1_1_wall.jpg',
            purpose: 'wallpaper',
          ),
          throwsA(isA<FirebaseFunctionsException>().having((e) => e.code, 'code', 'not-found')),
        );
        expect(names, <String>['requestOwnedUploadUrl', 'finalizeOwnedUpload']);
      }, _RealHttpOverrides());
    });

    test('a retry finishes the first upload, and starts a new one only when the server dropped it', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((HttpRequest request) async {
          await request.drain<void>();
          await request.response.close();
        });

        final List<String> calls = <String>[];
        final List<(String, String)?> finalizeErrors = <(String, String)?>[
          ('unavailable', 'lost'),
          null,
          ('unavailable', 'lost'),
          ('not-found', 'Upload session was not found.'),
          null,
          ('deadline-exceeded', 'DEADLINE_EXCEEDED'),
          ('deadline-exceeded', 'DEADLINE_EXCEEDED'),
          ('deadline-exceeded', 'Upload session has expired.'),
          null,
        ];
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          if (name == 'requestOwnedUploadUrl') {
            calls.add('request');
            final String id = 'upload_${calls.where((String call) => call == 'request').length}';
            return <String, Object?>{
              'uploadId': id,
              'uploadUrl': 'http://127.0.0.1:${server.port}/staging/$id',
              'method': 'PUT',
              'requiredHeaders': <String, String>{'content-type': '${parameters['contentType']}'},
            };
          }
          calls.add('finalize ${parameters['uploadId']}');
          if (finalizeErrors.removeAt(0) case (final String code, final String message)) {
            throw FirebaseFunctionsException(code: code, message: message);
          }
          return <String, Object?>{
            'content': <String, Object?>{'path': 'p', 'sha': 's', 'download_url': 'https://previews.test/p.img'},
            'sourceKind': 'owned',
          };
        };
        Future<GitHubContent> upload() => GitHubContentApi().putBinaryFile(
          repo: 'walls',
          path: 'uid1_1_wall.jpg',
          bytes: _jpegBytes,
          message: 'uid1_1_wall.jpg',
          purpose: 'wallpaper',
        );

        await expectLater(upload(), throwsA(isA<FirebaseFunctionsException>()));
        expect((await upload()).sha, 's');
        expect(calls, <String>['request', 'finalize upload_1', 'finalize upload_1']);

        calls.clear();
        await expectLater(upload(), throwsA(isA<FirebaseFunctionsException>()));
        expect((await upload()).sha, 's');
        expect(calls, <String>['request', 'finalize upload_1', 'finalize upload_1', 'request', 'finalize upload_2']);

        // A call that timed out keeps the upload. An expired session has the same code, and ends it.
        calls.clear();
        await expectLater(upload(), throwsA(isA<FirebaseFunctionsException>()));
        await expectLater(upload(), throwsA(isA<FirebaseFunctionsException>()));
        expect(calls, <String>['request', 'finalize upload_1', 'finalize upload_1']);
        expect((await upload()).sha, 's');
        expect(calls.skip(3), <String>['finalize upload_1', 'request', 'finalize upload_2']);
      }, _RealHttpOverrides());
    });

    test('a retry that another account interrupts keeps the upload for its owner', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((HttpRequest request) async {
          await request.drain<void>();
          await request.response.close();
        });
        final PrismUsersV2 user = app_state.prismUser;
        addTearDown(() => app_state.prismUser = user);

        final List<String> names = <String>[];
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          names.add(name);
          if (name == 'requestOwnedUploadUrl') {
            return <String, Object?>{
              'uploadId': 'upload_1',
              'uploadUrl': 'http://127.0.0.1:${server.port}/staging/upload_1',
              'method': 'PUT',
              'requiredHeaders': <String, String>{'content-type': '${parameters['contentType']}'},
            };
          }
          if (names.length == 2) throw FirebaseFunctionsException(code: 'unavailable', message: 'lost');
          if (names.length == 3) {
            app_state.prismUser = createGuestPrismUser()
              ..id = 'other'
              ..loggedIn = true;
            throw FirebaseFunctionsException(code: 'permission-denied', message: 'You do not own this upload session.');
          }
          return <String, Object?>{
            'content': <String, Object?>{'path': 'p', 'sha': 's', 'download_url': 'https://previews.test/p.img'},
            'sourceKind': 'owned',
          };
        };
        Future<GitHubContent> upload() => GitHubContentApi().putBinaryFile(
          repo: 'walls',
          path: 'uid1_2_wall.jpg',
          bytes: _jpegBytes,
          message: 'uid1_2_wall.jpg',
          purpose: 'wallpaper',
        );

        await expectLater(upload(), throwsA(isA<FirebaseFunctionsException>()));
        await expectLater(upload(), throwsStateError);
        app_state.prismUser = user;
        expect((await upload()).sha, 's');
        expect(names, <String>['requestOwnedUploadUrl', for (int i = 0; i < 3; i++) 'finalizeOwnedUpload']);
      }, _RealHttpOverrides());
    });

    for (final (String stall, String answer) in <(String, String)>[
      ('before it starts', ''),
      ('in its body', 'HTTP/1.1 200 OK\r\ncontent-length: 10\r\n\r\nabc'),
    ]) {
      test('stops and closes the connection when the answer to the PUT stalls ($stall)', () async {
        await HttpOverrides.runWithHttpOverrides(() async {
          final ServerSocket server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
          addTearDown(server.close);
          final Completer<void> closed = Completer<void>();
          server.listen((Socket socket) {
            bool answered = false;
            socket.listen(
              (_) {
                if (answered) return;
                answered = true;
                socket.write(answer);
              },
              onError: (Object _) {
                if (!closed.isCompleted) closed.complete();
              },
              onDone: () {
                if (!closed.isCompleted) closed.complete();
                socket.destroy();
              },
            );
          });
          final List<String> names = <String>[];
          backend.onCall = (String name, Map<String, dynamic> parameters) async {
            names.add(name);
            return <String, Object?>{
              'uploadId': 'upload_stall',
              'uploadUrl': 'http://127.0.0.1:${server.port}/staging/upload_stall',
              'method': 'PUT',
              'requiredHeaders': <String, String>{'content-type': '${parameters['contentType']}'},
            };
          };

          await expectLater(
            GitHubContentApi().putBinaryFile(
              repo: 'walls',
              path: 'uid1_1_wall.jpg',
              bytes: _jpegBytes,
              message: 'uid1_1_wall.jpg',
              purpose: 'wallpaper',
              timeout: const Duration(milliseconds: 500),
            ),
            throwsA(isA<TimeoutException>()),
          );
          await closed.future.timeout(const Duration(seconds: 5));
          expect(names, <String>['requestOwnedUploadUrl']);
        }, _RealHttpOverrides());
      });
    }

    test('aborts without calling finalizeOwnedUpload when presigned PUT returns non-2xx', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((HttpRequest request) async {
          await request.drain<void>();
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close();
        });

        final List<String> names = <String>[];
        backend.onCall = (String name, Map<String, dynamic> parameters) async {
          names.add(name);
          return <String, Object?>{
            'uploadId': 'upload_fail',
            'uploadUrl': 'http://127.0.0.1:${server.port}/staging/upload_fail',
            'method': 'PUT',
            'requiredHeaders': <String, String>{
              'content-length': '${parameters['contentLength']}',
              'content-type': '${parameters['contentType']}',
              'x-amz-content-sha256': '${parameters['sha256']}',
            },
            'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
            'maxBytes': 15 * 1024 * 1024,
          };
        };

        await expectLater(
          GitHubContentApi().putBinaryFile(
            repo: 'walls',
            path: 'uid1_1_wall.jpg',
            bytes: _jpegBytes,
            message: 'uid1_1_wall.jpg',
            purpose: 'wallpaper',
          ),
          throwsA(isA<HttpException>().having((HttpException e) => e.message, 'message', contains('403'))),
        );
        expect(names, <String>['requestOwnedUploadUrl']);
      }, _RealHttpOverrides());
    });
  });
}
