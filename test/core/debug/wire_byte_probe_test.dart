// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/debug/wire_byte_probe.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';

class _DelegateOverrides extends HttpOverrides {
  int createCalls = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    createCalls++;
    return super.createHttpClient(context);
  }
}

class _FakeFunctions extends FirebaseFunctionsPlatform {
  _FakeFunctions() : super(null, 'wire-probe-test');

  Object? nextResponse = <String, Object?>{'views': 42, 'status': 'ok'};
  Object? failure;

  @override
  FirebaseFunctionsPlatform delegateFor({FirebaseApp? app, required String region}) => this;

  @override
  HttpsCallablePlatform httpsCallable(String? origin, String name, HttpsCallableOptions options) =>
      _FakeCallable(this, origin, name, options);
}

class _FakeCallable extends HttpsCallablePlatform {
  _FakeCallable(_FakeFunctions functions, String? origin, String name, HttpsCallableOptions options)
    : super(functions, origin, name, options, null);

  @override
  Future<Object?> call([Object? parameters]) async {
    final _FakeFunctions host = functions as _FakeFunctions;
    if (host.failure != null) throw host.failure!;
    return host.nextResponse;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FirebaseFunctionsPlatform previousFunctions;
  late _FakeFunctions fakeFunctions;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    previousFunctions = FirebaseFunctionsPlatform.instance;
    fakeFunctions = _FakeFunctions();
    FirebaseFunctionsPlatform.instance = fakeFunctions;
  });

  tearDownAll(() {
    FirebaseFunctionsPlatform.instance = previousFunctions;
  });

  tearDown(() {
    WireByteProbe.uninstall();
    WireByteProbe.reset();
    WireByteProbe.setEnabled(false);
    HttpsCallable.wireByteSink = null;
    fakeFunctions.failure = null;
    fakeFunctions.nextResponse = <String, Object?>{'views': 42, 'status': 'ok'};
  });

  group('WireByteProbe.classifyUri', () {
    test('classifies Prism, image tier, API, and third-party URLs accurately', () {
      expect(
        WireByteProbe.classifyUri(
          Uri.parse('https://raw.githubusercontent.com/Hash-Studios/Prism-Walls/main/thumb_wall1.jpg'),
        ),
        WireByteCategory.thumb,
      );
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://th.wallhaven.cc/orig/ab/ab1234.jpg')),
        WireByteCategory.thumb,
      );
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://prismwalls.com/api/ai/assets/ai/studio/thumb_abc.jpg')),
        WireByteCategory.thumb,
      );
      expect(
        WireByteProbe.classifyUri(
          Uri.parse('https://us-central1-prism-wallpapers.cloudfunctions.net/wallpaperPreview?id=w1&thumb=t1'),
        ),
        WireByteCategory.preview,
      );
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://pub-1234.r2.dev/previews/abcdef012345.img')),
        WireByteCategory.preview,
      );
      expect(
        WireByteProbe.classifyUri(
          Uri.parse('https://raw.githubusercontent.com/Hash-Studios/Prism-Walls/main/wall1.png'),
        ),
        WireByteCategory.full,
      );
      expect(WireByteProbe.classifyUri(Uri.parse('https://prismwalls.com/api/ai/generate')), WireByteCategory.aiApi);
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://wallhaven.cc/api/v1/search?q=minimal')),
        WireByteCategory.wallhaven,
      );
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://api.pexels.com/v1/curated?per_page=24')),
        WireByteCategory.pexels,
      );
      expect(
        WireByteProbe.classifyUri(
          Uri.parse('https://images.pexels.com/photos/1234/pexels-photo-1234.jpeg?auto=compress&w=940'),
        ),
        WireByteCategory.pexels,
      );
      expect(
        WireByteProbe.classifyUri(Uri.parse('https://prismwalls.com/api/links/abc1234')),
        WireByteCategory.shortLink,
      );
      expect(
        WireByteProbe.classifyUri(
          Uri.parse('https://us-central1-prism-wallpapers.cloudfunctions.net/recordWallpaperView'),
        ),
        WireByteCategory.callable,
      );
      expect(WireByteProbe.classifyUri(Uri.parse('https://example.com/health')), WireByteCategory.other);
    });
  });

  group('WireByteHttpOverrides loopback accounting', () {
    test('counts real loopback HTTP TX/RX bytes accurately without altering headers or body', () async {
      final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final List<int> expectedResponseBytes = List<int>.generate(4096, (int i) => i % 251);
      final List<int> expectedRequestBytes = List<int>.generate(1024, (int i) => (i * 7) % 251);
      List<int> receivedByServer = <int>[];
      String? customHeaderSeen;

      server.listen((HttpRequest req) async {
        if (req.uri.path == '/api/ai/generate') {
          customHeaderSeen = req.headers.value('x-prism-test');
          receivedByServer = await req.fold<List<int>>(<int>[], (List<int> acc, List<int> chunk) => acc..addAll(chunk));
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.set('x-response-check', 'preserved')
            ..add(expectedResponseBytes);
          await req.response.close();
          return;
        }
        if (req.uri.path == '/thumbs/thumb_demo.jpg') {
          req.response.statusCode = HttpStatus.notModified;
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });

      final _DelegateOverrides delegate = _DelegateOverrides();
      WireByteProbe.setEnabled(true);
      WireByteProbe.reset();

      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpClient client = HttpClient();
        addTearDown(() => client.close(force: true));

        // 1. POST with 1024-byte body, receiving 4096-byte body.
        final Uri postUri = Uri.http('127.0.0.1:${server.port}', '/api/ai/generate');
        final HttpClientRequest postReq = await client.postUrl(postUri);
        postReq.headers.set('x-prism-test', 'alpha-123');
        postReq.add(expectedRequestBytes);
        final HttpClientResponse postResp = await postReq.close();
        expect(postResp.statusCode, HttpStatus.ok);
        expect(postResp.headers.value('x-response-check'), 'preserved');
        final List<int> clientReceived = await postResp.fold<List<int>>(
          <int>[],
          (List<int> acc, List<int> chunk) => acc..addAll(chunk),
        );
        expect(clientReceived, expectedResponseBytes);
        expect(receivedByServer, expectedRequestBytes);
        expect(customHeaderSeen, 'alpha-123');

        // 2. GET returning 304 Not Modified on a thumb path (counts as cache hit).
        final Uri thumbUri = Uri.http('127.0.0.1:${server.port}', '/thumbs/thumb_demo.jpg');
        final HttpClientRequest thumbReq = await client.getUrl(thumbUri);
        final HttpClientResponse thumbResp = await thumbReq.close();
        expect(thumbResp.statusCode, HttpStatus.notModified);
        await thumbResp.drain<void>();
      }, WireByteHttpOverrides(previous: delegate));

      expect(delegate.createCalls, 1);

      final WireByteSnapshot snap = WireByteProbe.snapshot();
      final WireByteCategoryStats otherStats = snap.statsFor(WireByteCategory.other);
      final WireByteCategoryStats thumbStats = snap.statsFor(WireByteCategory.thumb);

      // 127.0.0.1 /api/ai/generate classifies as `other` (non-prismwalls host).
      expect(otherStats.requestCount, 1);
      expect(otherStats.txBytes, greaterThanOrEqualTo(expectedRequestBytes.length));
      expect(otherStats.rxBytes, greaterThanOrEqualTo(expectedResponseBytes.length));

      // /thumbs/thumb_demo.jpg classifies as `thumb` with 304 -> cacheHits == 1.
      expect(thumbStats.requestCount, 1);
      expect(thumbStats.cacheHits, 1);
      expect(thumbStats.txBytes, greaterThan(0));
      expect(thumbStats.rxBytes, greaterThan(0));

      // Verify NDJSON export contains exact body byte counts and a valid summary line.
      final List<Map<String, Object?>> ndjson = WireByteProbe.exportNdjson()
          .trim()
          .split('\n')
          .map((String line) => jsonDecode(line) as Map<String, Object?>)
          .toList();
      final Map<String, Object?> postEvent = ndjson.firstWhere(
        (Map<String, Object?> e) => e['kind'] == 'wire_request' && e['path'] == '/api/ai/generate',
      );
      expect(postEvent['tx_body_bytes'], expectedRequestBytes.length);
      expect(postEvent['rx_body_bytes'], expectedResponseBytes.length);
      expect(ndjson.last['kind'], 'wire_summary');
      expect(ndjson.last['requests'], 2);
    });

    test('is a strict no-op when probe is disabled', () async {
      final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((HttpRequest req) async {
        req.response.write('hello world');
        await req.response.close();
      });

      WireByteProbe.setEnabled(false);
      WireByteProbe.reset();

      await HttpOverrides.runWithHttpOverrides(() async {
        final HttpClient client = HttpClient();
        addTearDown(() => client.close(force: true));
        final HttpClientRequest req = await client.getUrl(Uri.http('127.0.0.1:${server.port}', '/thumbs/thumb_a.jpg'));
        final HttpClientResponse resp = await req.close();
        final String body = await utf8.decoder.bind(resp).join();
        expect(body, 'hello world');
      }, WireByteHttpOverrides());

      WireByteProbe.recordCallable(name: 'ignored', reqBytes: 100, respBytes: 200);
      WireByteProbe.recordCacheEvent(category: WireByteCategory.thumb, hit: true);

      final WireByteSnapshot snap = WireByteProbe.snapshot();
      expect(snap.totalBytes, 0);
      expect(snap.totalRequests, 0);
      expect(snap.totalCacheHits, 0);
      expect(snap.totalCacheMisses, 0);
    });
  });

  group('HttpsCallable.wireByteSink integration and phase deltas', () {
    test('tracks callable UTF-8 JSON request and response bytes and phase deltas', () async {
      WireByteProbe.install(force: true);
      WireByteProbe.reset();

      final HttpsCallable callable = FirebaseFunctions.instanceFor(
        region: 'wire-probe-test',
      ).httpsCallable('recordWallpaperView');

      final Map<String, Object?> requestPayload = <String, Object?>{'wallId': 'prism_123', 'note': 'hello ✨'};
      final Map<String, Object?> responsePayload = <String, Object?>{'views': 42, 'status': 'ok'};
      fakeFunctions.nextResponse = responsePayload;

      final HttpsCallableResult<Object?> result = await callable.call<Object?>(requestPayload);
      expect(result.data, responsePayload);

      final int expectedReqBytes = utf8.encode(jsonEncode(requestPayload)).length;
      final int expectedRespBytes = utf8.encode(jsonEncode(responsePayload)).length;

      final WireByteSnapshot snap = WireByteProbe.snapshot();
      final WireByteCategoryStats callableStats = snap.statsFor(WireByteCategory.callable);
      expect(callableStats.requestCount, 1);
      expect(callableStats.txBytes, expectedReqBytes);
      expect(callableStats.rxBytes, expectedRespBytes);

      final WireByteSnapshot phase1 = WireByteProbe.completePhase('home_idle', nextPhase: 'detail_open');
      expect(phase1.statsFor(WireByteCategory.callable).txBytes, expectedReqBytes);
      expect(phase1.statsFor(WireByteCategory.callable).rxBytes, expectedRespBytes);

      // Next phase with no traffic should produce a zero delta.
      final WireByteSnapshot phase2 = WireByteProbe.completePhase('detail_open', nextPhase: 'done');
      expect(phase2.totalBytes, 0);
      expect(phase2.totalRequests, 0);
      expect(WireByteProbe.phaseDeltas.length, 2);
    });
  });
}
