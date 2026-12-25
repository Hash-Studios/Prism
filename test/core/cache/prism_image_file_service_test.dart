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
import 'package:http/testing.dart';

class _InMemoryCacheInfoRepository implements CacheInfoRepository {
  final Map<String, CacheObject> _byKey = <String, CacheObject>{};
  int _nextId = 1;

  @override
  Future<bool> close() async => true;

  @override
  Future<int> delete(int id) async {
    _byKey.removeWhere((_, CacheObject obj) => obj.id == id);
    return 1;
  }

  @override
  Future<int> deleteAll(Iterable<int> ids) async {
    final Set<int> idSet = ids.toSet();
    _byKey.removeWhere((_, CacheObject obj) => idSet.contains(obj.id));
    return idSet.length;
  }

  @override
  Future<void> deleteDataFile() async => _byKey.clear();

  @override
  Future<bool> exists() async => true;

  @override
  Future<CacheObject?> get(String url) async => _byKey[url];

  @override
  Future<List<CacheObject>> getAllObjects() async => _byKey.values.toList();

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async => <CacheObject>[];

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) async => <CacheObject>[];

  @override
  Future<CacheObject> insert(CacheObject cacheObject, {bool setTouchedToNow = true}) async {
    final CacheObject stored = cacheObject.copyWith(id: cacheObject.id ?? _nextId++);
    _byKey[stored.key] = stored;
    return stored;
  }

  @override
  Future<bool> open() async => true;

  @override
  Future<int> update(CacheObject cacheObject, {bool setTouchedToNow = true}) async {
    _byKey[cacheObject.key] = cacheObject;
    return 1;
  }

  @override
  Future<void> updateOrInsert(CacheObject cacheObject) async {
    await insert(cacheObject);
  }
}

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

  test('sharedHttpClient enforces non-zero connect and silence timeouts', () {
    expect(PrismImageFileService.connectTimeout, const Duration(seconds: 10));
    expect(PrismImageFileService.idleTimeout, const Duration(seconds: 15));
    expect(PrismImageFileService.sharedHttpClient.runtimeType.toString(), isNot('IOClient'));
  });

  group('timeout and dropped-connection handling against a real local HttpServer', () {
    late HttpServer server;
    late String baseUrl;
    final List<Socket> heldSockets = <Socket>[];
    late List<Completer<void>> headerClosed;
    late List<Completer<void>> halfStallClosed;

    setUp(() async {
      headerClosed = <Completer<void>>[];
      halfStallClosed = <Completer<void>>[];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.address}:${server.port}';
      server.listen((HttpRequest req) async {
        final String path = req.uri.path;
        final HttpResponse res = req.response;
        if (path == '/hang-headers') {
          final Socket socket = await res.detachSocket(writeHeaders: false);
          final Completer<void> closed = Completer<void>();
          heldSockets.add(socket);
          headerClosed.add(closed);
          unawaited(
            socket.listen((_) {}, onError: (Object _) {}).asFuture<void>().whenComplete(() {
              if (!closed.isCompleted) closed.complete();
              heldSockets.remove(socket);
              socket.destroy();
            }),
          );
          return;
        }
        if (path == '/half-then-stall') {
          final Socket socket = await res.detachSocket(writeHeaders: false);
          final Completer<void> closed = Completer<void>();
          heldSockets.add(socket);
          halfStallClosed.add(closed);
          socket.write(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: image/jpeg\r\n'
            'Content-Length: 10000\r\n'
            'Connection: close\r\n'
            '\r\n',
          );
          socket.add(List<int>.filled(5000, 0xAB));
          await socket.flush();
          unawaited(
            socket.listen((_) {}, onError: (Object _) {}).asFuture<void>().whenComplete(() {
              if (!closed.isCompleted) closed.complete();
              heldSockets.remove(socket);
              socket.destroy();
            }),
          );
          return;
        }
        if (path == '/slow-steady') {
          res.bufferOutput = false;
          res.statusCode = HttpStatus.ok;
          res.headers.contentType = ContentType('image', 'jpeg');
          const int chunkSize = 512;
          const int chunks = 6;
          res.headers.contentLength = chunkSize * chunks;
          for (int i = 0; i < chunks; i++) {
            res.add(List<int>.filled(chunkSize, i));
            await res.flush();
            if (i < chunks - 1) {
              await Future<void>.delayed(const Duration(milliseconds: 140));
            }
          }
          await res.close();
          return;
        }
        if (path == '/close-midway') {
          final Socket socket = await res.detachSocket(writeHeaders: false);
          socket.write(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: image/jpeg\r\n'
            'Content-Length: 10000\r\n'
            '\r\n',
          );
          socket.add(List<int>.filled(5000, 0xCD));
          await socket.flush();
          socket.destroy();
          return;
        }
        if (path.startsWith('/ok/')) {
          res.statusCode = HttpStatus.ok;
          res.headers.contentType = ContentType('image', 'jpeg');
          final List<int> body = List<int>.filled(256, 0x42);
          res.headers.contentLength = body.length;
          res.add(body);
          await res.close();
          return;
        }
        res.statusCode = HttpStatus.notFound;
        await res.close();
      });
    });

    tearDown(() async {
      for (final Socket s in List<Socket>.from(heldSockets)) {
        s.destroy();
      }
      heldSockets.clear();
      await server.close(force: true);
    });

    test('(a) times out when TCP connect never accepts', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 250),
        idleTimeout: const Duration(milliseconds: 500),
      );
      addTearDown(client.close);

      final Stopwatch sw = Stopwatch()..start();
      Object? error;
      try {
        await client.send(http.Request('GET', Uri.parse('http://192.0.2.1:81/never.jpg')));
      } on Object catch (e) {
        error = e;
      }
      sw.stop();

      expect(error, anyOf(isA<SocketException>(), isA<TimeoutException>()));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('(b) times out and closes the socket when server accepts and never answers', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 500),
        idleTimeout: const Duration(milliseconds: 250),
      );
      addTearDown(client.close);

      Object? error;
      try {
        await client.send(http.Request('GET', Uri.parse('$baseUrl/hang-headers')));
      } on Object catch (e) {
        error = e;
      }

      expect(error, isA<TimeoutException>());
      expect(headerClosed, hasLength(1));
      await headerClosed.single.future.timeout(const Duration(seconds: 2));
    });

    test('(c) times out and closes the socket when server sends half then stops', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 500),
        idleTimeout: const Duration(milliseconds: 250),
      );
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
      expect(halfStallClosed, hasLength(1));
      await halfStallClosed.single.future.timeout(const Duration(seconds: 2));
    });

    test('(d) finishes a slow steady download whose total time exceeds idleTimeout', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 500),
        idleTimeout: const Duration(milliseconds: 350),
      );
      addTearDown(client.close);

      final Stopwatch sw = Stopwatch()..start();
      final http.StreamedResponse resp = await client.send(http.Request('GET', Uri.parse('$baseUrl/slow-steady')));
      final List<int> bytes = await resp.stream.toBytes();
      sw.stop();

      expect(bytes, hasLength(512 * 6));
      expect(sw.elapsedMilliseconds, greaterThan(500));
    });

    test('(e) fails immediately when server closes the connection in the middle', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 500),
        idleTimeout: const Duration(milliseconds: 2000),
      );
      addTearDown(client.close);

      final Stopwatch sw = Stopwatch()..start();
      int receivedBytes = 0;
      Object? error;
      try {
        final http.StreamedResponse resp = await client.send(http.Request('GET', Uri.parse('$baseUrl/close-midway')));
        await for (final List<int> chunk in resp.stream) {
          receivedBytes += chunk.length;
        }
      } on Object catch (e) {
        error = e;
      }
      sw.stop();

      expect(error, isA<http.ClientException>());
      expect(receivedBytes, 5000);
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });

    test('frees CacheManager queue slots for 20 queued images and never caches partial files', () async {
      final http.Client client = PrismImageFileService.createHttpClient(
        connectTimeout: const Duration(milliseconds: 500),
        idleTimeout: const Duration(milliseconds: 300),
      );
      addTearDown(client.close);

      final Directory tempDir = await Directory.systemTemp.createTemp('prism_img_timeout_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final _InMemoryCacheInfoRepository repo = _InMemoryCacheInfoRepository();
      final CacheManager manager = CacheManager(
        Config(
          'timeout_test_cache',
          repo: repo,
          fileSystem: _TempFileSystem(tempDir),
          fileService: PrismImageFileService(httpClient: client),
        ),
      );

      final List<Object?> stalledErrors = <Object?>[];
      final List<Future<void>> stalled = <Future<void>>[
        for (int i = 0; i < 10; i++)
          manager
              .getSingleFile('$baseUrl/half-then-stall?q=$i')
              .then((_) {}, onError: (Object e) => stalledErrors.add(e)),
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
      for (final Object? error in stalledErrors) {
        expect(error, isA<TimeoutException>());
      }
      final List<CacheObject> stored = await repo.getAllObjects();
      expect(stored.where((CacheObject o) => o.url.contains('half-then-stall')), isEmpty);
      expect(stored.where((CacheObject o) => o.url.contains('/ok/')), hasLength(20));
      for (final Completer<void> c in halfStallClosed) {
        await c.future.timeout(const Duration(seconds: 2));
      }
    });
  });
}
