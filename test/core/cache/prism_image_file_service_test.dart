// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';

import 'package:Prism/core/cache/legacy_thumbnail_file_service.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:file/local.dart';
import 'package:flutter_cache_manager/file.dart' as pf;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';

class _TempFileSystem implements FileSystem {
  _TempFileSystem(this.dir);
  final Directory dir;
  static const LocalFileSystem _fs = LocalFileSystem();

  @override
  Future<pf.File> createFile(String name) async {
    final pf.File f = _fs.file('${dir.path}/$name');
    await f.parent.create(recursive: true);
    return f;
  }
}

class _DelayedResponseClient extends http.BaseClient {
  _DelayedResponseClient(this._inner, this._release);

  final http.Client _inner;
  final Future<void> _release;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final http.StreamedResponse response = await _inner.send(request);
    await _release;
    return response;
  }

  @override
  void close() => _inner.close();
}

void main() {
  test('sends Accept: image/webp by default when no headers are passed', () async {
    final List<http.Request> requests = <http.Request>[];
    final PrismImageFileService service = PrismImageFileService(
      httpClient: MockClient((http.Request request) async {
        requests.add(request);
        return http.Response.bytes(<int>[1, 2, 3], 200);
      }),
    );

    await service.get('https://img.prismwalls.com/previews/abc.img');

    expect(requests, hasLength(1));
    expect(requests.single.headers['Accept'], PrismImageFileService.defaultAcceptHeader);
  });

  test('preserves caller headers while adding default Accept: image/webp', () async {
    final List<http.Request> requests = <http.Request>[];
    final PrismImageFileService service = PrismImageFileService(
      httpClient: MockClient((http.Request request) async {
        requests.add(request);
        return http.Response.bytes(<int>[1, 2, 3], 200);
      }),
    );

    await service.get(
      'https://img.prismwalls.com/previews/abc.img',
      headers: const <String, String>{'if-none-match': '"etag-1"'},
    );

    expect(requests.single.headers['Accept'], PrismImageFileService.defaultAcceptHeader);
    expect(requests.single.headers['if-none-match'], '"etag-1"');
  });

  test('respects an explicit caller Accept header regardless of header casing', () async {
    final List<http.Request> requests = <http.Request>[];
    final PrismImageFileService service = PrismImageFileService(
      httpClient: MockClient((http.Request request) async {
        requests.add(request);
        return http.Response.bytes(<int>[1, 2, 3], 200);
      }),
    );

    await service.get(
      'https://img.prismwalls.com/previews/abc.img',
      headers: const <String, String>{'accept': 'image/png'},
    );
    await service.get(
      'https://img.prismwalls.com/previews/def.img',
      headers: const <String, String>{'Accept': 'image/jpeg'},
    );

    expect(requests[0].headers['accept'], 'image/png');
    expect(requests[0].headers.length, 1);
    expect(requests[1].headers['Accept'], 'image/jpeg');
    expect(requests[1].headers.length, 1);
  });

  test('PrismImageCache negotiates WebP while PrismFullImageCache keeps original bytes on the shared client', () {
    final LegacyThumbnailFileService thumbService = PrismImageCache.createFileService();
    final HttpFileService fullService = PrismFullImageCache.createFileService();

    expect(thumbService, isA<PrismImageFileService>());
    // Download, Set Wallpaper, AI Save and Edit read PrismFullImageCache, so it must never send Accept: image/webp.
    expect(fullService, isNot(isA<PrismImageFileService>()));
    expect(identical(PrismImageFileService.sharedHttpClient, PrismImageFileService.sharedHttpClient), isTrue);
  });

  test('preserves redirect, persistence, and header settings on forwarded requests', () async {
    late http.BaseRequest forwarded;
    final http.Client client = PrismImageFileService.createHttpClient(
      inner: MockClient.streaming((http.BaseRequest req, http.ByteStream _) async {
        forwarded = req;
        return http.StreamedResponse(const Stream<List<int>>.empty(), 304);
      }),
    );
    addTearDown(client.close);

    final http.Request req = http.Request('GET', Uri.parse('https://img.prismwalls.com/a.jpg'))
      ..headers['If-None-Match'] = '"v1"'
      ..headers['Authorization'] = 'Bearer tok'
      ..followRedirects = false
      ..maxRedirects = 2
      ..persistentConnection = false;
    final http.StreamedResponse res = await client.send(req);

    expect(res.statusCode, 304);
    expect(forwarded.followRedirects, isFalse);
    expect(forwarded.maxRedirects, 2);
    expect(forwarded.persistentConnection, isFalse);
    expect(forwarded.headers['If-None-Match'], '"v1"');
    expect(forwarded.headers['Authorization'], 'Bearer tok');
  });

  group('silence timeouts against a real local HttpServer', () {
    late HttpServer server;
    late String baseUrl;
    final List<Socket> heldSockets = <Socket>[];
    late List<Completer<void>> closedSockets;

    void holdSocket(Socket socket) {
      final Completer<void> closed = Completer<void>();
      heldSockets.add(socket);
      closedSockets.add(closed);
      unawaited(
        socket.listen((_) {}, onError: (Object _) {}).asFuture<void>().whenComplete(() {
          if (!closed.isCompleted) closed.complete();
          heldSockets.remove(socket);
          socket.destroy();
        }),
      );
    }

    setUp(() async {
      closedSockets = <Completer<void>>[];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.address}:${server.port}';
      server.listen((HttpRequest req) async {
        final String path = req.uri.path;
        final HttpResponse res = req.response;
        if (path == '/hang-headers') {
          holdSocket(await res.detachSocket(writeHeaders: false));
        } else if (path == '/half-then-stall') {
          final Socket socket = await res.detachSocket(writeHeaders: false);
          socket
            ..write('HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nContent-Length: 10000\r\nConnection: close\r\n\r\n')
            ..add(List<int>.filled(5000, 0xAB));
          await socket.flush();
          holdSocket(socket);
        } else if (path == '/slow-steady') {
          res
            ..bufferOutput = false
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType('image', 'jpeg')
            ..headers.contentLength = 512 * 6;
          for (int i = 0; i < 6; i++) {
            res.add(List<int>.filled(512, i));
            await res.flush();
            if (i < 5) await Future<void>.delayed(const Duration(milliseconds: 140));
          }
          await res.close();
        } else if (path.startsWith('/ok/')) {
          final List<int> body = List<int>.filled(256, 0x42);
          res
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType('image', 'jpeg')
            ..headers.contentLength = body.length
            ..add(body);
          await res.close();
        } else {
          res.statusCode = HttpStatus.notFound;
          await res.close();
        }
      });
    });

    tearDown(() async {
      for (final Socket s in List<Socket>.from(heldSockets)) {
        s.destroy();
      }
      heldSockets.clear();
      await server.close(force: true);
    });

    test('times out and closes the socket when server is silent before headers', () async {
      final http.Client client = PrismImageFileService.createHttpClient(idleTimeout: const Duration(milliseconds: 250));
      addTearDown(client.close);

      await expectLater(
        client.send(http.Request('GET', Uri.parse('$baseUrl/hang-headers'))),
        throwsA(isA<TimeoutException>()),
      );
      await closedSockets.single.future.timeout(const Duration(seconds: 2));
    });

    test('times out and closes the socket when server stalls in the middle', () async {
      final http.Client client = PrismImageFileService.createHttpClient(idleTimeout: const Duration(milliseconds: 250));
      addTearDown(client.close);

      int receivedBytes = 0;
      Object? error;
      try {
        final http.StreamedResponse resp = await client.send(
          http.Request('GET', Uri.parse('$baseUrl/half-then-stall')),
        );
        await for (final List<int> chunk in resp.stream) {
          receivedBytes += chunk.length;
        }
      } on Object catch (e) {
        error = e;
      }

      expect(error, isA<TimeoutException>());
      expect(receivedBytes, 5000);
      await closedSockets.single.future.timeout(const Duration(seconds: 2));
    });

    test('closes the socket when headers arrive right after the header timeout fires', () async {
      final Completer<void> release = Completer<void>();
      final http.Client client = PrismImageFileService.createHttpClient(
        idleTimeout: const Duration(milliseconds: 120),
        inner: _DelayedResponseClient(IOClient(HttpClient()), release.future),
      );
      addTearDown(client.close);

      await expectLater(
        client.send(http.Request('GET', Uri.parse('$baseUrl/half-then-stall'))),
        throwsA(isA<TimeoutException>()),
      );
      release.complete();
      await closedSockets.single.future.timeout(const Duration(seconds: 2));
    });

    test('finishes a slow steady download whose total time exceeds idleTimeout', () async {
      final http.Client client = PrismImageFileService.createHttpClient(idleTimeout: const Duration(milliseconds: 350));
      addTearDown(client.close);

      final Stopwatch sw = Stopwatch()..start();
      final http.StreamedResponse resp = await client.send(http.Request('GET', Uri.parse('$baseUrl/slow-steady')));
      final List<int> bytes = await resp.stream.toBytes();
      sw.stop();

      expect(bytes, hasLength(512 * 6));
      expect(sw.elapsedMilliseconds, greaterThan(500));
    });

    test('frees CacheManager queue slots for 20 queued images and never caches partial files', () async {
      final http.Client client = PrismImageFileService.createHttpClient(idleTimeout: const Duration(milliseconds: 300));
      addTearDown(client.close);

      final Directory tempDir = await Directory.systemTemp.createTemp('prism_img_timeout_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final JsonCacheInfoRepository repo = JsonCacheInfoRepository.withFile(File('${tempDir.path}/cache.json'));
      final CacheManager manager = CacheManager(
        Config(
          'timeout_test_cache',
          repo: repo,
          fileSystem: _TempFileSystem(tempDir),
          fileService: PrismImageFileService(httpClient: client),
        ),
      );
      addTearDown(manager.dispose);

      final List<Object?> stalledErrors = <Object?>[];
      final List<Future<void>> stalled = <Future<void>>[
        for (int i = 0; i < 10; i++)
          manager.getSingleFile('$baseUrl/half-then-stall?q=$i').then((_) {}, onError: stalledErrors.add),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final List<pf.File> okFiles = await Future.wait<pf.File>(<Future<pf.File>>[
        for (int i = 0; i < 20; i++) manager.getSingleFile('$baseUrl/ok/$i'),
      ]).timeout(const Duration(seconds: 5));
      await Future.wait(stalled).timeout(const Duration(seconds: 5));

      expect(okFiles, hasLength(20));
      for (final pf.File file in okFiles) {
        expect(await file.length(), 256);
      }
      expect(stalledErrors, hasLength(10));
      expect(stalledErrors, everyElement(isA<TimeoutException>()));
      final List<CacheObject> stored = await repo.getAllObjects();
      expect(stored.where((CacheObject o) => o.url.contains('half-then-stall')), isEmpty);
      expect(stored.where((CacheObject o) => o.url.contains('/ok/')), hasLength(20));
      for (final Completer<void> c in closedSockets) {
        await c.future.timeout(const Duration(seconds: 2));
      }
    });
  });
}
