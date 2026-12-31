import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ShortLinkResolver _resolverFor(Future<http.Response> Function(http.Request request) handler) =>
    ShortLinkResolver(client: MockClient(handler));

class _UndeletableStore extends DurableJsonStore {
  _UndeletableStore(super.name, {super.directory});

  bool refusesWrites = false;

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    if (refusesWrites) throw const FileSystemException('read-only');
    await super.write(key, value);
  }

  @override
  Future<void> delete(String key) async => throw const FileSystemException('read-only');
}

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
    for (final int status in <int>[429, 500, 503]) {
      expect(
        ((await _resolverFor((_) async => http.Response('', status)).resolve('a')) as ShortLinkFailed).isNetwork,
        isTrue,
        reason: '$status',
      );
    }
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

  test('caches resolved short codes in an LRU cache and coalesces concurrent resolves', () async {
    int calls = 0;
    final Completer<http.Response> pending = Completer<http.Response>();
    final MockClient client = MockClient((http.Request request) {
      calls++;
      if (calls == 1) return pending.future;
      final String code = request.url.pathSegments.last;
      return Future<http.Response>.value(
        http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/$code'}), 200),
      );
    });
    final ShortLinkResolver resolver = ShortLinkResolver(client: client);

    final Future<ShortLinkResult> a = resolver.resolve('code0');
    final Future<ShortLinkResult> b = resolver.resolve('code0');
    pending.complete(
      http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/code0'}), 200),
    );
    final List<ShortLinkResult> results = await Future.wait(<Future<ShortLinkResult>>[a, b]);
    expect(results[0], isA<ShortLinkResolved>());
    expect(results[1], isA<ShortLinkResolved>());
    expect(calls, 1);

    // Repeat resolve hits the cache with 0 network calls, even on a new resolver sharing the same client.
    final ShortLinkResult cached = await ShortLinkResolver(client: client).resolve('code0');
    expect(cached, isA<ShortLinkResolved>());
    expect(calls, 1);

    // Fill cache past maxCacheEntries (64) to verify bounded LRU eviction of the oldest code.
    for (int i = 1; i <= ShortLinkResolver.maxCacheEntries; i++) {
      expect(await resolver.resolve('code$i'), isA<ShortLinkResolved>());
    }
    expect(calls, ShortLinkResolver.maxCacheEntries + 1);

    // 'code0' was evicted as LRU, so resolving it again hits the network.
    expect(await resolver.resolve('code0'), isA<ShortLinkResolved>());
    expect(calls, ShortLinkResolver.maxCacheEntries + 2);
  });

  test('failed short-link lookups are not cached', () async {
    int calls = 0;
    final ShortLinkResolver resolver = _resolverFor((_) async {
      calls++;
      if (calls == 1) return http.Response('err', 503);
      return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/ok'}), 200);
    });

    expect(await resolver.resolve('flaky'), isA<ShortLinkFailed>());
    expect(await resolver.resolve('flaky'), isA<ShortLinkResolved>());
    expect(calls, 2);
  });

  test('persists resolved short links to DurableJsonStore and revalidates with If-None-Match ETag', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('prism-short-links-');
    addTearDown(() async {
      ShortLinkResolver.clearCacheForTesting();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final DurableJsonStore disk = DurableJsonStore('short_links', directory: tempDir);
    DateTime now = DateTime(2026, 12, 30, 12);
    final List<String?> receivedIfNoneMatch = <String?>[];
    int calls = 0;

    final MockClient client = MockClient((http.Request request) async {
      calls++;
      receivedIfNoneMatch.add(request.headers['If-None-Match']);
      if (calls == 1) {
        return http.Response(
          jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}),
          200,
          headers: const <String, String>{'etag': '"v1-abc"'},
        );
      }
      if (calls == 2) {
        return http.Response('', 304, headers: const <String, String>{'etag': '"v1-abc"'});
      }
      throw const SocketException('offline');
    });

    final ShortLinkResolver first = ShortLinkResolver(client: client, diskStore: disk, clock: () => now);
    final ShortLinkResult r1 = await first.resolve('abc');
    expect(r1, isA<ShortLinkResolved>());
    expect(calls, 1);
    expect(receivedIfNoneMatch, <String?>[null]);

    // Simulate app restart: clear in-memory caches and resolve from disk within TTL (0 network calls).
    ShortLinkResolver.clearCacheForTesting();
    final ShortLinkResolver restarted = ShortLinkResolver(client: client, diskStore: disk, clock: () => now);
    final ShortLinkResult r2 = await restarted.resolve('abc');
    expect(r2, isA<ShortLinkResolved>());
    expect(calls, 1);

    // Advance past 30m TTL: sends If-None-Match ETag and accepts 304 Not Modified cleanly.
    now = now.add(const Duration(minutes: 31));
    final ShortLinkResult r3 = await restarted.resolve('abc');
    expect(r3, isA<ShortLinkResolved>());
    expect(calls, 2);
    expect(receivedIfNoneMatch.last, '"v1-abc"');

    // Advance past TTL again while offline: falls back to stale cached entry instead of failing.
    now = now.add(const Duration(minutes: 31));
    final ShortLinkResult r4 = await restarted.resolve('abc');
    expect(r4, isA<ShortLinkResolved>());
    expect(((r4 as ShortLinkResolved).action as PageLinkIntent).path, '/user/akshay');
    expect(calls, 3);
  });

  for (final int gone in <int>[404, 410]) {
    test('a $gone forgets the saved link, so a later network failure cannot reopen it', () async {
      final Directory tempDir = await Directory.systemTemp.createTemp('prism-short-links-gone-');
      addTearDown(() async {
        ShortLinkResolver.clearCacheForTesting();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final DurableJsonStore disk = DurableJsonStore('short_links', directory: tempDir);
      DateTime now = DateTime(2026, 12, 30, 12);
      int calls = 0;
      final MockClient client = MockClient((_) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}),
            200,
          );
        }
        if (calls == 2) return http.Response('', gone);
        throw const SocketException('offline');
      });
      ShortLinkResolver resolver() => ShortLinkResolver(client: client, diskStore: disk, clock: () => now);

      expect(await resolver().resolve('abc'), isA<ShortLinkResolved>());
      now = now.add(const Duration(minutes: 31));
      expect(await resolver().resolve('abc'), isA<ShortLinkFailed>());
      expect(await resolver().resolve('abc'), isA<ShortLinkFailed>());

      ShortLinkResolver.clearCacheForTesting();
      expect(await resolver().resolve('abc'), isA<ShortLinkFailed>());
    });
  }

  test('a link saved before the clock moved back is checked again, from memory and from disk', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('prism-short-links-clock-');
    addTearDown(() async {
      ShortLinkResolver.clearCacheForTesting();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final DurableJsonStore disk = DurableJsonStore('short_links', directory: tempDir);
    DateTime now = DateTime(2026, 12, 30, 12);
    int calls = 0;
    bool online = true;
    final MockClient client = MockClient((_) async {
      calls++;
      if (!online) throw const SocketException('offline');
      return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}), 200);
    });
    ShortLinkResolver resolver() => ShortLinkResolver(client: client, diskStore: disk, clock: () => now);
    await resolver().resolve('abc');

    now = now.subtract(const Duration(days: 1));
    online = false;
    expect(await resolver().resolve('abc'), isA<ShortLinkResolved>());
    expect(calls, 2);
    ShortLinkResolver.clearCacheForTesting();
    expect(await resolver().resolve('abc'), isA<ShortLinkResolved>());
    expect(calls, 3);
  });

  test('a gone link stays closed when its disk entry cannot be deleted', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('prism-short-links-undeletable-');
    addTearDown(() async {
      ShortLinkResolver.clearCacheForTesting();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final DurableJsonStore disk = _UndeletableStore('short_links', directory: tempDir);
    DateTime now = DateTime(2026, 12, 30, 12);
    int calls = 0;
    final MockClient client = MockClient((_) async {
      calls++;
      if (calls == 1) {
        return http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/akshay'}), 200);
      }
      if (calls == 2) return http.Response('', 404);
      throw const SocketException('offline');
    });
    final ShortLinkResolver resolver = ShortLinkResolver(client: client, diskStore: disk, clock: () => now);
    await resolver.resolve('abc');
    now = now.add(const Duration(minutes: 31));
    expect(await resolver.resolve('abc'), isA<ShortLinkFailed>());

    expect(await disk.read('abc'), isNotNull);
    expect(await resolver.resolve('abc'), isA<ShortLinkFailed>());
  });

  test('a link that comes back never opens the old disk entry that could not be replaced', () async {
    final Directory tempDir = await Directory.systemTemp.createTemp('prism-short-links-returned-');
    addTearDown(() async {
      ShortLinkResolver.clearCacheForTesting();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final _UndeletableStore disk = _UndeletableStore('short_links', directory: tempDir);
    DateTime now = DateTime(2026, 12, 30, 12);
    http.Response found(String user) =>
        http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/user/$user'}), 200);
    http.Response Function() answer = () => found('old');
    final ShortLinkResolver resolver = ShortLinkResolver(
      client: MockClient((_) async => answer()),
      diskStore: disk,
      clock: () => now,
    );
    await resolver.resolve('abc');
    disk.refusesWrites = true;
    now = now.add(const Duration(minutes: 31));
    answer = () => http.Response('', 404);
    expect(await resolver.resolve('abc'), isA<ShortLinkFailed>());
    answer = () => found('new');
    final ShortLinkResult returned = await resolver.resolve('abc');
    expect(((returned as ShortLinkResolved).action as PageLinkIntent).path, '/user/new');
    // Pushes the new destination out of memory.
    for (int i = 0; i < ShortLinkResolver.maxCacheEntries; i++) {
      await resolver.resolve('other-$i');
    }

    answer = () => throw const SocketException('offline');
    expect(await resolver.resolve('abc'), isA<ShortLinkFailed>());
  });
}
