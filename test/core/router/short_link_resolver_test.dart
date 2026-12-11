import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ShortLinkResolver _resolverFor(Future<http.Response> Function(http.Request request) handler) =>
    ShortLinkResolver(client: MockClient(handler));

void main() {
  for (final canonical in <Object>[
    'https://prismwalls.com/l/abc',
    'https://prismwalls.com/l/other',
    'https://prismwalls.com/user/%FF',
    'prism://user/%FF',
    7,
  ]) {
    test('rejects nested or malformed canonical URL $canonical after one request', () async {
      var calls = 0;
      final resolver = _resolverFor((_) async {
        calls++;
        return http.Response(jsonEncode(<String, Object>{'canonical_url': canonical}), 200);
      });
      final result = await resolver.resolve('abc');
      expect(result, isA<ShortLinkFailed>().having((e) => e.reason, 'reason', AnalyticsReasonValue.missingData));
      expect(calls, 1);
    });
  }
  test('a 2xx response with a known canonical url resolves to its action', () async {
    final resolver = _resolverFor((request) async {
      expect(request.url.toString(), 'https://prismwalls.com/api/links/abc');
      return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}), 200);
    });

    final result = await resolver.resolve('abc');

    expect(result, isA<ShortLinkResolved>());
    expect(
      (result as ShortLinkResolved).action,
      isA<PageLinkIntent>().having((action) => action.path, 'canonical target', '/user/akshay'),
    );
  });

  test('a stored share link without a thumbnail still opens the wallpaper', () async {
    final resolver = _resolverFor(
      (_) async => http.Response(
        jsonEncode(<String, String>{
          'canonical_url': 'https://prismwalls.com/share?id=WBN0&source=prism&provider=Prism&thumb=',
        }),
        200,
      ),
    );

    final result = await resolver.resolve('weslE10B');

    expect(result, isA<ShortLinkResolved>());
    expect(
      (result as ShortLinkResolved).action,
      isA<ShareLinkIntent>()
          .having((action) => action.wallId, 'wallId', 'WBN0')
          .having((action) => action.thumbnailUrl, 'thumbnailUrl', ''),
    );
  });

  test('a stored share link without a wallpaper id fails with missing data', () async {
    final resolver = _resolverFor(
      (_) async => http.Response(
        jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/share?source=prism&thumb='}),
        200,
      ),
    );

    final result = await resolver.resolve('abc');

    expect((result as ShortLinkFailed).reason, AnalyticsReasonValue.missingData);
  });

  test('a 2xx response without a canonical url fails with missing data', () async {
    final resolver = _resolverFor((_) async => http.Response('{}', 200));

    final result = await resolver.resolve('abc');

    expect((result as ShortLinkFailed).reason, AnalyticsReasonValue.missingData);
  });

  test('a canonical url the parser does not know fails with missing data', () async {
    final resolver = _resolverFor(
      (_) async => http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/nothing'}), 200),
    );

    final result = await resolver.resolve('abc');

    expect((result as ShortLinkFailed).reason, AnalyticsReasonValue.missingData);
  });

  test('a non-2xx response fails with error', () async {
    final resolver = _resolverFor((_) async => http.Response('nope', 404));

    final result = await resolver.resolve('abc');

    expect((result as ShortLinkFailed).reason, AnalyticsReasonValue.error);
    expect(result.isNetwork, isFalse);
  });

  test('a timeout fails with error and counts as a network failure', () async {
    final resolver = _resolverFor((_) => Future<http.Response>.error(TimeoutException('slow')));

    final result = await resolver.resolve('abc');

    expect((result as ShortLinkFailed).reason, AnalyticsReasonValue.error);
    expect(result.isNetwork, isTrue);
  });

  test('a socket error counts as a network failure', () async {
    final resolver = _resolverFor((_) => Future<http.Response>.error(const SocketException('offline')));

    expect(((await resolver.resolve('abc')) as ShortLinkFailed).isNetwork, isTrue);
  });

  test('a server that is down counts as a network failure, a missing code does not', () async {
    expect(
      ((await _resolverFor((_) async => http.Response('', 503)).resolve('a')) as ShortLinkFailed).isNetwork,
      isTrue,
    );
    expect(
      ((await _resolverFor((_) async => http.Response('', 404)).resolve('a')) as ShortLinkFailed).isNetwork,
      isFalse,
    );
    expect(
      ((await _resolverFor((_) async => http.Response('', 400)).resolve('a')) as ShortLinkFailed).isNetwork,
      isFalse,
    );
  });

  test('a bad body is not a network failure', () async {
    final resolver = _resolverFor((_) async => http.Response('not json', 200));

    expect(((await resolver.resolve('abc')) as ShortLinkFailed).isNetwork, isFalse);
  });

  test('caches resolved short codes within TTL, deduplicates concurrent lookups, and expires after TTL', () async {
    DateTime currentTime = DateTime(2026, 11, 1, 12);
    int calls = 0;
    final Completer<http.Response> gate = Completer<http.Response>();
    final ShortLinkResolver resolver = ShortLinkResolver(
      client: MockClient((_) {
        calls++;
        if (calls == 1) return gate.future;
        return Future<http.Response>.value(
          http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/updated'}), 200),
        );
      }),
      cacheTtl: const Duration(minutes: 5),
      now: () => currentTime,
    );

    // Concurrent calls for the same code share a single HTTP request.
    final Future<ShortLinkResult> first = resolver.resolve('sameCode');
    final Future<ShortLinkResult> second = resolver.resolve('sameCode');
    gate.complete(
      http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}), 200),
    );
    final List<ShortLinkResult> results = await Future.wait(<Future<ShortLinkResult>>[first, second]);
    expect(calls, 1);
    expect((results[0] as ShortLinkResolved).action, isA<PageLinkIntent>());
    expect((results[1] as ShortLinkResolved).action, isA<PageLinkIntent>());

    // Subsequent call within TTL hits memory cache with zero HTTP calls.
    currentTime = currentTime.add(const Duration(minutes: 4));
    final ShortLinkResult cached = await resolver.resolve('sameCode');
    expect(calls, 1);
    expect((cached as ShortLinkResolved).action, isA<PageLinkIntent>().having((a) => a.path, 'path', '/user/akshay'));

    // After TTL expires, refreshes from network.
    currentTime = currentTime.add(const Duration(minutes: 2));
    final ShortLinkResult refreshed = await resolver.resolve('sameCode');
    expect(calls, 2);
    expect(
      (refreshed as ShortLinkResolved).action,
      isA<PageLinkIntent>().having((a) => a.path, 'path', '/user/updated'),
    );
  });

  test('failed short-link resolutions are never cached so retries hit the server', () async {
    int calls = 0;
    final ShortLinkResolver resolver = _resolverFor((_) async {
      calls++;
      if (calls == 1) return http.Response('', 503);
      return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/ok'}), 200);
    });

    expect(await resolver.resolve('retryCode'), isA<ShortLinkFailed>());
    expect(await resolver.resolve('retryCode'), isA<ShortLinkResolved>());
    expect(calls, 2);
  });
}
