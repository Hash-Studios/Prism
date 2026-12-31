// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/prism_live_video_cache.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/live_wall_actions.dart';
import 'package:crypto/crypto.dart';
import 'package:file/local.dart' as local_fs;
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _MockCacheManager liveCache;

  setUpAll(() => registerFallbackValue(const Stream<List<int>>.empty()));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('prism_live_download_test_');
    liveCache = _MockCacheManager();
    when(() => liveCache.getFileFromCache(any())).thenAnswer((_) async => null);
    when(
      () => liveCache.putFileStream(any(), any(), fileExtension: any(named: 'fileExtension')),
    ).thenAnswer((_) async => const local_fs.LocalFileSystem().file('${directory.path}/saved.mp4'));
    PrismLiveVideoCache.testOverride = liveCache;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => directory.path,
    );
  });

  tearDown(() async {
    PrismLiveVideoCache.testOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    await directory.delete(recursive: true);
  });

  test('distinct URLs with the same Dart hash do not reuse another video', () async {
    const String firstUrl = 'https://cdn.example.com/videos/41224.mp4';
    const String secondUrl = 'https://cdn.example.com/videos/45700.mp4';
    expect(firstUrl.hashCode, secondUrl.hashCode);
    final MockClient client = MockClient((request) async => http.Response(request.url.toString(), 200));

    await http.runWithClient(() async {
      final File first = await downloadLiveVideo(firstUrl);
      final File second = await downloadLiveVideo(secondUrl);
      expect(second.path, isNot(first.path));
      expect(await second.readAsString(), secondUrl);
    }, () => client);
  });

  test('empty responses are refused and a later tap retries the request', () async {
    int requests = 0;
    final MockClient client = MockClient((_) async {
      requests++;
      return http.Response(requests == 1 ? '' : 'complete-video', 200);
    });

    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo('https://cdn.example.com/empty.mp4'), throwsA(isA<HttpException>()));
      expect(await directory.list().toList(), isEmpty);
      final File retry = await downloadLiveVideo('https://cdn.example.com/empty.mp4');
      expect(await retry.readAsString(), 'complete-video');
      expect(requests, 2);
    }, () => client);
  });

  test('a response shorter than Content-Length never becomes a reusable cache entry', () async {
    final MockClient client = MockClient.streaming(
      (_, _) async => http.StreamedResponse(Stream<List<int>>.value(<int>[1, 2, 3]), 200, contentLength: 6),
    );

    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo('https://cdn.example.com/partial.mp4'), throwsA(isA<HttpException>()));
      expect(await directory.list().toList(), isEmpty);
    }, () => client);
  });

  test('a failed stream leaves no reusable bytes and can be retried', () async {
    int requests = 0;
    Stream<List<int>> broken() async* {
      yield <int>[1, 2];
      throw const SocketException('connection reset');
    }

    final MockClient client = MockClient.streaming((_, _) async {
      requests++;
      return http.StreamedResponse(requests == 1 ? broken() : Stream<List<int>>.value(<int>[3, 4]), 200);
    });

    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo('https://cdn.example.com/retry.mp4'), throwsA(isA<SocketException>()));
      expect(await directory.list().toList(), isEmpty);
      final File retry = await downloadLiveVideo('https://cdn.example.com/retry.mp4');
      expect(await retry.readAsBytes(), <int>[3, 4]);
      expect(requests, 2);
    }, () => client);
  });

  test('an oversized stream is cancelled before the remaining body is read', () async {
    bool readRemainder = false;
    Stream<List<int>> oversized() async* {
      yield Uint8List(20 * 1024 * 1024);
      yield <int>[1];
      readRemainder = true;
      yield <int>[2];
    }

    final MockClient client = MockClient.streaming((_, _) async => http.StreamedResponse(oversized(), 200));
    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo('https://cdn.example.com/huge.mp4'), throwsA(isA<HttpException>()));
      expect(readRemainder, isFalse);
      expect(await directory.list().toList(), isEmpty);
    }, () => client);
  });

  test('concurrent taps share one download and only reuse its complete bytes', () async {
    final Completer<void> release = Completer<void>();
    final Completer<void> started = Completer<void>();
    int requests = 0;
    Stream<List<int>> body() async* {
      yield <int>[1, 2];
      await release.future;
      yield <int>[3, 4];
    }

    final MockClient client = MockClient.streaming((_, _) async {
      requests++;
      if (!started.isCompleted) started.complete();
      return http.StreamedResponse(body(), 200);
    });

    await http.runWithClient(() async {
      final Future<File> first = downloadLiveVideo('https://cdn.example.com/shared.mp4');
      final Future<File> second = downloadLiveVideo('https://cdn.example.com/shared.mp4');
      // The download stats its cache file first, which is real I/O, so wait for the request itself.
      await started.future.timeout(const Duration(seconds: 10));
      await pumpEventQueue();
      final int requestsBeforeCompletion = requests;
      expect((await directory.list().toList()).whereType<File>().where((file) => file.path.endsWith('.mp4')), isEmpty);
      release.complete();
      final List<File> files = await Future.wait(<Future<File>>[first, second]);
      expect(requestsBeforeCompletion, 1);
      expect(files.first.path, files.last.path);
      expect(await files.first.readAsBytes(), <int>[1, 2, 3, 4]);
      await downloadLiveVideo('https://cdn.example.com/shared.mp4');
      expect(requests, 1);
    }, () => client);
  });

  test('a finished download is saved to the shared live video cache for playback', () async {
    const String url = 'https://cdn.example.com/videos/saved.mp4';
    final MockClient client = MockClient((_) async => http.Response('video-bytes', 200));

    await http.runWithClient(() => downloadLiveVideo(url), () => client);
    await pumpEventQueue();

    verify(() => liveCache.putFileStream(url, any(), fileExtension: 'mp4')).called(1);
  });

  test('reuses a verified video already cached by PrismLiveVideoCache without any HTTP request', () async {
    const String url = 'https://cdn.example.com/cached-preview.mp4';
    final File cachedFile = File('${directory.path}/cached-preview.mp4')..writeAsBytesSync(<int>[0, 1, 2, 3, 4]);
    final _MockCacheManager cache = _MockCacheManager();
    when(() => cache.getFileFromCache(url)).thenAnswer(
      (_) async => FileInfo(
        const local_fs.LocalFileSystem().file(cachedFile.path),
        FileSource.Cache,
        DateTime.now().add(const Duration(days: 3)),
        url,
      ),
    );
    PrismLiveVideoCache.testOverride = cache;

    int requests = 0;
    final MockClient client = MockClient((_) async {
      requests++;
      return http.Response('should-not-download', 200);
    });

    await http.runWithClient(() async {
      final File resolved = await downloadLiveVideo(url);
      expect(resolved.path, cachedFile.path);
      expect(await resolved.readAsBytes(), <int>[0, 1, 2, 3, 4]);
      expect(requests, 0);
    }, () => client);
  });

  test('resumes an interrupted live video download using Range and If-Range on 206 Partial Content', () async {
    const String url = 'https://cdn.example.com/resumable.mp4';
    final List<int> fullBody = List<int>.generate(100, (int i) => i);
    final List<Map<String, String>> requestHeaders = <Map<String, String>>[];
    int attempt = 0;

    Stream<List<int>> interruptedFirst() async* {
      yield fullBody.sublist(0, 40);
      throw const SocketException('3G connection dropped');
    }

    final MockClient client = MockClient.streaming((http.BaseRequest req, _) async {
      attempt++;
      requestHeaders.add(Map<String, String>.from(req.headers));
      if (attempt == 1) {
        return http.StreamedResponse(
          interruptedFirst(),
          200,
          contentLength: fullBody.length,
          headers: const <String, String>{'etag': '"video-v1"', 'accept-ranges': 'bytes'},
        );
      }
      expect(req.headers['Range'], 'bytes=40-');
      expect(req.headers['If-Range'], '"video-v1"');
      return http.StreamedResponse(
        Stream<List<int>>.value(fullBody.sublist(40)),
        206,
        contentLength: 60,
        headers: const <String, String>{
          'etag': '"video-v1"',
          'content-range': 'bytes 40-99/100',
          'accept-ranges': 'bytes',
        },
      );
    });

    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
      final File resumed = await downloadLiveVideo(url);
      expect(await resumed.readAsBytes(), fullBody);
      expect(attempt, 2);
      expect(requestHeaders[0].containsKey('Range'), isFalse);
      expect(requestHeaders[1]['Range'], 'bytes=40-');
      expect(requestHeaders[1]['If-Range'], '"video-v1"');
    }, () => client);
  });

  test('overwrites partial file when server responds 200 OK on Range retry and restarts on 416', () async {
    const String url = 'https://cdn.example.com/changed.mp4';
    final List<int> newBody = <int>[10, 20, 30, 40, 50];
    int attempt = 0;

    Stream<List<int>> interruptedFirst() async* {
      yield <int>[1, 2, 3];
      throw const SocketException('drop');
    }

    final MockClient client = MockClient.streaming((http.BaseRequest req, _) async {
      attempt++;
      if (attempt == 1) {
        return http.StreamedResponse(
          interruptedFirst(),
          200,
          contentLength: 10,
          headers: const <String, String>{'etag': '"old"'},
        );
      }
      if (attempt == 2) {
        expect(req.headers['Range'], 'bytes=3-');
        return http.StreamedResponse(const Stream<List<int>>.empty(), 416);
      }
      expect(req.headers.containsKey('Range'), isFalse);
      return http.StreamedResponse(Stream<List<int>>.value(newBody), 200, contentLength: newBody.length);
    });

    await http.runWithClient(() async {
      await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
      final File file = await downloadLiveVideo(url);
      expect(await file.readAsBytes(), newBody);
      expect(attempt, 3);
    }, () => client);
  });

  test('slow steady live video succeeds past per-chunk silenceTimeout while stalled stream aborts', () async {
    const String steadyUrl = 'https://cdn.example.com/steady.mp4';
    Stream<List<int>> steadyBody() async* {
      for (int i = 0; i < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        yield <int>[i];
      }
    }

    final MockClient steadyClient = MockClient.streaming(
      (_, _) async => http.StreamedResponse(steadyBody(), 200, contentLength: 4),
    );
    await http.runWithClient(() async {
      final File file = await downloadLiveVideo(steadyUrl, silenceTimeout: const Duration(milliseconds: 120));
      expect(await file.readAsBytes(), <int>[0, 1, 2, 3]);
    }, () => steadyClient);

    const String stalledUrl = 'https://cdn.example.com/stalled.mp4';
    final Completer<void> never = Completer<void>();
    Stream<List<int>> stalledBody() async* {
      yield <int>[1, 2];
      await never.future;
    }

    final MockClient stalledClient = MockClient.streaming(
      (_, _) async => http.StreamedResponse(stalledBody(), 200, contentLength: 10),
    );
    await http.runWithClient(() async {
      await expectLater(
        downloadLiveVideo(stalledUrl, silenceTimeout: const Duration(milliseconds: 80)),
        throwsA(isA<TimeoutException>()),
      );
    }, () => stalledClient);
  });

  group('resume and cleanup', () {
    const String url = 'https://cdn.example.com/resume-cases.mp4';
    final List<int> body = List<int>.generate(100, (int i) => i);

    Stream<List<int>> dropped() async* {
      yield body.sublist(0, 40);
      throw const SocketException('drop');
    }

    http.StreamedResponse firstPart() => http.StreamedResponse(
      dropped(),
      200,
      contentLength: body.length,
      headers: const <String, String>{'etag': '"v1"'},
    );

    http.StreamedResponse complete() =>
        http.StreamedResponse(Stream<List<int>>.value(body), 200, contentLength: body.length);

    /// Answers attempt 1 with a dropped download, then each later attempt with the next of [later].
    MockClient clientFor(
      List<http.BaseRequest> requests,
      List<Future<http.StreamedResponse> Function(http.BaseRequest)> later,
    ) => MockClient.streaming((http.BaseRequest request, _) async {
      requests.add(request);
      return requests.length == 1 ? firstPart() : later[requests.length - 2](request);
    });

    test('a short 206 with an unknown total restarts instead of saving a cut video', () async {
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = clientFor(requests, <Future<http.StreamedResponse> Function(http.BaseRequest)>[
        (_) async => http.StreamedResponse(
          Stream<List<int>>.value(body.sublist(40, 60)),
          206,
          contentLength: 20,
          headers: const <String, String>{'content-range': 'bytes 40-59/*'},
        ),
        (_) async => complete(),
      ]);

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
      expect(requests, hasLength(3));
      expect(requests.last.headers.containsKey('Range'), isFalse);
    });

    test('a 416 whose body never ends does not block the restart', () async {
      final StreamController<List<int>> stalled = StreamController<List<int>>();
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = clientFor(requests, <Future<http.StreamedResponse> Function(http.BaseRequest)>[
        (_) async => http.StreamedResponse(stalled.stream, 416),
        (_) async => complete(),
      ]);

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        final File file = await downloadLiveVideo(url).timeout(const Duration(seconds: 5));
        expect(await file.readAsBytes(), body);
      }, () => client);
    });

    test('a refused response frees its connection', () async {
      bool cancelled = false;
      final StreamController<List<int>> unread = StreamController<List<int>>(onCancel: () => cancelled = true);
      final MockClient client = MockClient.streaming((_, _) async => http.StreamedResponse(unread.stream, 403));

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<HttpException>()));
      }, () => client);
      await pumpEventQueue();
      expect(cancelled, isTrue);
    });

    test('a server that never answers has its request aborted', () async {
      bool aborted = false;
      final MockClient client = MockClient.streaming((http.BaseRequest request, _) {
        unawaited((request as http.Abortable).abortTrigger!.then((_) => aborted = true));
        return Completer<http.StreamedResponse>().future;
      });

      await http.runWithClient(() async {
        await expectLater(
          downloadLiveVideo(url, silenceTimeout: const Duration(milliseconds: 50)),
          throwsA(isA<TimeoutException>()),
        );
      }, () => client);
      await pumpEventQueue();
      expect(aborted, isTrue);
    });

    test('a retry that fails before any answer keeps the bytes for the next tap', () async {
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = clientFor(requests, <Future<http.StreamedResponse> Function(http.BaseRequest)>[
        (_) async => throw const SocketException('no route'),
        (_) async => http.StreamedResponse(
          Stream<List<int>>.value(body.sublist(40)),
          206,
          contentLength: 60,
          headers: const <String, String>{'content-range': 'bytes 40-99/100'},
        ),
      ]);

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
      expect(requests.last.headers['Range'], 'bytes=40-');
      expect(requests.last.headers['If-Range'], '"v1"');
    });

    test('a part left by an earlier app run is never joined to the video that the server has now', () async {
      const String leftUrl = 'https://cdn.example.com/left-by-earlier-run.mp4';
      final File part = File('${directory.path}/prism_live_${sha256.convert(utf8.encode(leftUrl))}.mp4.part')
        ..writeAsBytesSync(List<int>.filled(40, 0xEE));
      final MockClient client = MockClient.streaming(
        (http.BaseRequest request, _) async => request.headers.containsKey('Range')
            ? http.StreamedResponse(
                Stream<List<int>>.value(body.sublist(40)),
                206,
                contentLength: 60,
                headers: const <String, String>{'content-range': 'bytes 40-99/100', 'etag': '"v2"'},
              )
            : complete(),
      );

      await http.runWithClient(() async {
        expect(await (await downloadLiveVideo(leftUrl)).readAsBytes(), body);
      }, () => client);
      expect(await part.exists(), isFalse);
    });

    test('a 206 of another version restarts instead of joining two videos', () async {
      final List<int> newer = List<int>.filled(100, 7);
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = clientFor(requests, <Future<http.StreamedResponse> Function(http.BaseRequest)>[
        (_) async => http.StreamedResponse(
          Stream<List<int>>.value(newer.sublist(40)),
          206,
          contentLength: 60,
          headers: const <String, String>{'content-range': 'bytes 40-99/100', 'etag': '"v2"'},
        ),
        (_) async => http.StreamedResponse(Stream<List<int>>.value(newer), 200, contentLength: 100),
      ]);

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), newer);
      }, () => client);
      expect(requests, hasLength(3));
    });

    test('every request asks for unencoded bytes, because a range counts encoded ones', () async {
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = clientFor(requests, <Future<http.StreamedResponse> Function(http.BaseRequest)>[
        (_) async => complete(),
      ]);

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        await downloadLiveVideo(url);
      }, () => client);
      expect(requests.map((http.BaseRequest r) => r.headers['Accept-Encoding']), <String>['identity', 'identity']);
    });

    test('running out of time before the first read frees the connection', () async {
      bool cancelled = false;
      final StreamController<List<int>> unread = StreamController<List<int>>(onCancel: () => cancelled = true);
      final MockClient client = MockClient.streaming(
        (_, _) async => http.StreamedResponse(unread.stream, 200, contentLength: 100),
      );

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url, maxTotalTimeout: Duration.zero), throwsA(isA<TimeoutException>()));
      }, () => client);
      await pumpEventQueue();
      expect(cancelled, isTrue);
    });

    test('a changed date is noticed when the retry also adds an ETag', () async {
      int attempt = 0;
      final MockClient client = MockClient.streaming((_, _) async {
        attempt++;
        return switch (attempt) {
          1 => http.StreamedResponse(
            dropped(),
            200,
            contentLength: body.length,
            headers: const <String, String>{'last-modified': 'Tue, 29 Dec 2026 10:00:00 GMT'},
          ),
          2 => http.StreamedResponse(
            Stream<List<int>>.value(List<int>.filled(60, 7)),
            206,
            contentLength: 60,
            headers: const <String, String>{
              'content-range': 'bytes 40-99/100',
              'etag': '"v2"',
              'last-modified': 'Wed, 30 Dec 2026 10:00:00 GMT',
            },
          ),
          _ => complete(),
        };
      });

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
      expect(attempt, 3);
    });

    test('a changed ETag that is not in quotes is never joined', () async {
      int attempt = 0;
      final MockClient client = MockClient.streaming((http.BaseRequest request, _) async {
        attempt++;
        if (request.headers.containsKey('Range')) {
          return http.StreamedResponse(
            Stream<List<int>>.value(List<int>.filled(60, 7)),
            206,
            contentLength: 60,
            headers: const <String, String>{'content-range': 'bytes 40-99/100', 'etag': 'v2'},
          );
        }
        if (attempt > 1) return complete();
        return http.StreamedResponse(
          dropped(),
          200,
          contentLength: body.length,
          headers: const <String, String>{'etag': 'v1'},
        );
      });

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
    });

    test('a weak ETag never resumes, even with a date', () async {
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      final MockClient client = MockClient.streaming((http.BaseRequest request, _) async {
        requests.add(request);
        if (requests.length > 1) return complete();
        return http.StreamedResponse(
          dropped(),
          200,
          contentLength: body.length,
          headers: const <String, String>{'etag': 'W/"v1"', 'last-modified': 'Tue, 29 Dec 2026 10:00:00 GMT'},
        );
      });

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
      expect(requests.last.headers.containsKey('Range'), isFalse);
    });

    test('a date is not used again once a resumed answer has a weak ETag', () async {
      const String date = 'Tue, 29 Dec 2026 10:00:00 GMT';
      final List<http.BaseRequest> requests = <http.BaseRequest>[];
      Stream<List<int>> droppedAfter(List<int> bytes) async* {
        yield bytes;
        throw const SocketException('dropped');
      }

      final MockClient client = MockClient.streaming((http.BaseRequest request, _) async {
        requests.add(request);
        if (requests.length == 1) {
          return http.StreamedResponse(
            dropped(),
            200,
            contentLength: body.length,
            headers: const <String, String>{'last-modified': date},
          );
        }
        if (!request.headers.containsKey('Range')) return complete();
        // The second range is of a newer video from the same second, which only the ETag shows.
        final bool newer = requests.length > 2;
        final int start = newer ? 60 : 40;
        return http.StreamedResponse(
          newer
              ? Stream<List<int>>.value(List<int>.filled(100 - start, 7))
              : droppedAfter(body.sublist(start, start + 20)),
          206,
          contentLength: 100 - start,
          headers: <String, String>{
            'content-range': 'bytes $start-99/100',
            'etag': newer ? 'W/"v2"' : 'W/"v1"',
            'last-modified': date,
          },
        );
      });

      await http.runWithClient(() async {
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        await expectLater(downloadLiveVideo(url), throwsA(isA<SocketException>()));
        expect(await (await downloadLiveVideo(url)).readAsBytes(), body);
      }, () => client);
      expect(requests, hasLength(3));
      expect(requests.last.headers.containsKey('Range'), isFalse);
    });
  });
}
