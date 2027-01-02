import 'dart:async';
import 'dart:io';

import 'package:Prism/core/network/prism_http_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _TestHttpOverrides extends HttpOverrides {
  int createdClients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    createdClients++;
    return super.createHttpClient(context);
  }
}

void main() {
  tearDown(PrismHttpClient.resetForTesting);

  test('reuses a single persistent http.Client across calls and child zones', () {
    final http.Client first = PrismHttpClient.client;
    final http.Client second = PrismHttpClient.client;
    final http.Client inChildZone = runZoned<http.Client>(() => PrismHttpClient.client);

    expect(identical(first, second), isTrue);
    expect(identical(first, inChildZone), isTrue);

    PrismHttpClient.instance.close();
    expect(identical(PrismHttpClient.client, first), isTrue);
  });

  test('honors http.runWithClient zone mocks and reuses them within the zone', () async {
    int factoryCalls = 0;
    int requests = 0;

    await http.runWithClient(
      () async {
        final http.Client first = PrismHttpClient.client;
        final http.Client second = PrismHttpClient.client;
        expect(identical(first, second), isTrue);

        final http.Response res1 = await PrismHttpClient.instance.get(Uri.https('example.test', '/one'));
        final http.Response res2 = await PrismHttpClient.instance.get(Uri.https('example.test', '/two'));
        expect(res1.statusCode, 200);
        expect(res2.statusCode, 200);
      },
      () {
        factoryCalls++;
        return MockClient((_) async {
          requests++;
          return http.Response('ok', 200);
        });
      },
    );

    expect(factoryCalls, 1);
    expect(requests, 2);
  });

  test('supports explicit clientForTesting override', () async {
    int calls = 0;
    final MockClient mock = MockClient((_) async {
      calls++;
      return http.Response('override', 200);
    });
    PrismHttpClient.clientForTesting = mock;

    final http.Response response = await PrismHttpClient.instance.get(Uri.https('example.test', '/x'));
    expect(response.body, 'override');
    expect(calls, 1);
  });

  test('reuses ioClient within the same HttpOverrides and refreshes when overrides change', () {
    final HttpOverrides? previous = HttpOverrides.current;
    addTearDown(() => HttpOverrides.global = previous);

    final _TestHttpOverrides firstOverrides = _TestHttpOverrides();
    HttpOverrides.global = firstOverrides;
    final HttpClient io1 = PrismHttpClient.ioClient;
    final HttpClient io2 = PrismHttpClient.ioClient;
    expect(identical(io1, io2), isTrue);
    expect(firstOverrides.createdClients, 1);

    final _TestHttpOverrides secondOverrides = _TestHttpOverrides();
    HttpOverrides.global = secondOverrides;
    final HttpClient io3 = PrismHttpClient.ioClient;
    expect(identical(io1, io3), isFalse);
    expect(secondOverrides.createdClients, 1);
  });

  test('unifies client pool with ioClient and sets a 15s connectionTimeout', () {
    final HttpClient io = PrismHttpClient.ioClient;
    expect(io.connectionTimeout, PrismHttpClient.connectTimeout);
    expect(PrismHttpClient.connectTimeout, const Duration(seconds: 15));

    final HttpOverrides? previous = HttpOverrides.current;
    addTearDown(() => HttpOverrides.global = previous);

    final _TestHttpOverrides overrides = _TestHttpOverrides();
    HttpOverrides.global = overrides;
    final http.Client first = PrismHttpClient.client;
    final http.Client second = PrismHttpClient.client;
    expect(identical(first, second), isTrue);
    expect(PrismHttpClient.ioClient.connectionTimeout, const Duration(seconds: 15));
  });

  test('requests the caller gave up on do not block later requests to the same host', () async {
    final HttpOverrides? previous = HttpOverrides.current;
    addTearDown(() => HttpOverrides.global = previous);
    HttpOverrides.global = null;
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((HttpRequest request) async {
      if (request.uri.path == '/silent') return;
      request.response.write('ok');
      await request.response.close();
    });
    Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

    await Future.wait(<Future<void>>[
      for (var i = 0; i < 12; i++)
        expectLater(
          PrismHttpClient.instance.get(at('/silent')).timeout(const Duration(milliseconds: 200)),
          throwsA(isA<TimeoutException>()),
        ),
    ]);

    final http.Response response = await PrismHttpClient.instance.get(at('/ok')).timeout(const Duration(seconds: 2));
    expect(response.body, 'ok');
  });
}
