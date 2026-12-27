import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/share/create_dynamic_link.dart' as share;
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/fake_app_analytics.dart';

final AppLocalizationsEn _l10n = AppLocalizationsEn();

Future<String?> createDynamicLink(
  String id,
  WallpaperSource source,
  String? url,
  String thumbUrl, {
  String? title,
  WallpaperCore? core,
}) => share.createDynamicLink(id, source, url, thumbUrl, title: title, core: core, l10n: _l10n);

Future<bool> copyWallpaperLink(
  String id,
  WallpaperSource source,
  String? url,
  String thumbUrl, {
  String? title,
  WallpaperCore? core,
}) => share.copyWallpaperLink(id, source, url, thumbUrl, title: title, core: core, l10n: _l10n);

class _ThrowingAnalytics extends FakeAppAnalytics {
  @override
  Future<void> track(AnalyticsEvent event) => throw StateError('analytics down');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> platformCalls;

  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user'
      ..loggedIn = true;
    platformCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        platformCalls.add(call);
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    AnalyticsRuntime.instance = FakeAppAnalytics();
  });

  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
    AnalyticsRuntime.reset();
  });

  Future<T> withApi<T>(Future<T> Function() body, http.Client client) => http.runWithClient(body, () => client);

  bool copiedToClipboard() => platformCalls.any((call) => call.method == 'Clipboard.setData');

  test('folder links prefer the strip and use the cover when the strip is missing', () async {
    for (final strip in <String>['', 'https://img.prismwalls.com/push-gallery/v1/strip.jpg']) {
      const cover = 'https://img.prismwalls.com/previews/cover.img';
      final previews = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        previews.add(body['preview'] as Map<String, dynamic>);
        return http.Response('{"short_url":"https://prismwalls.com/l/folder"}', 200);
      });
      final link = await withApi(
        () => share.createFolderLink(
          folderId: 'folder',
          name: 'Purple Landscapes',
          description: '8 wallpapers',
          shareImage: strip,
          coverImage: cover,
        ),
        client,
      );
      expect(link, 'https://prismwalls.com/l/folder');
      expect(previews, hasLength(1));
      expect(previews.single['image_source_url'], strip.isEmpty ? cover : strip);
    }
  });

  for (final source in WallpaperSource.values) {
    test('never sends the original in ${source.name} links or short-link payloads', () async {
      const original = 'https://private.example/premium-original.jpg?token=secret&url=hostile';
      const thumb = 'https://public.example/preview.jpg';
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(request.body, isNot(contains('private.example')));
        expect(body['payload'], isNot(contains('url')));
        expect(Uri.parse(body['canonical_url'] as String).queryParameters, isNot(contains('url')));
        expect(
          (body['preview'] as Map)['image_source_url'],
          source == WallpaperSource.prism
              ? ''
              : source == WallpaperSource.wallhaven || source == WallpaperSource.pexels
              ? thumb
              : '',
        );
        return http.Response('{}', 200);
      });

      final link = await withApi(() => createDynamicLink('premium-wall', source, original, thumb), client);

      expect(Uri.parse(link!).queryParameters, isNot(contains('url')));
      expect(link, isNot(contains('private.example')));
    });
  }

  test('Prism shares do not synthesize an endpoint or include an original URL', () async {
    const original = 'https://raw.githubusercontent.com/Hash-Studios/private/original.jpg';
    final client = MockClient((request) async {
      expect(request.body, isNot(contains(original)));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect((body['payload'] as Map)['thumb'], '');
      return http.Response('{}', 200);
    });
    final link = await withApi(() => createDynamicLink('wall-1', WallpaperSource.prism, original, original), client);
    expect(link, isNot(contains('original.jpg')));
    expect(share.safeWallpaperShareThumbnail('../bad', WallpaperSource.prism, original), isEmpty);
  });

  test('returns the short link without touching the clipboard', () async {
    final client = MockClient((_) async => http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200));

    final link = await withApi(
      () => createDynamicLink('wall1', WallpaperSource.prism, 'https://img/full.jpg', 'https://img/thumb.jpg'),
      client,
    );

    expect(link, 'https://prismwalls.com/s/abc');
    expect(copiedToClipboard(), isFalse);
  });

  test('starter wallpapers use the public app landing link without requesting a short link', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200);
    });
    final fake = FakeAppAnalytics();
    AnalyticsRuntime.instance = fake;

    expect(
      share.canonicalWallpaperLink(
        id: 'starter-sunset',
        source: WallpaperSource.prism,
        url: '/tmp/prism-bundled-wallpapers/starter-sunset.jpg',
        thumbUrl: '/tmp/prism-bundled-wallpapers/starter-sunset.jpg',
      ),
      'https://prismwalls.com/',
    );
    final link = await withApi(
      () => createDynamicLink(
        'starter-sunset',
        WallpaperSource.prism,
        '/tmp/prism-bundled-wallpapers/starter-sunset.jpg',
        '/tmp/prism-bundled-wallpapers/starter-sunset.jpg',
      ),
      client,
    );

    expect(link, 'https://prismwalls.com/');
    expect(requests, 0);
    expect(link, isNot(contains('/tmp/')));
    expect(fake.events.whereType<DynamicLinkCreateResultEvent>().single.result, EventResultValue.success);
  });

  test('starter identity is source-qualified', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });

    final link = await withApi(
      () => createDynamicLink(
        'starter-sunset',
        WallpaperSource.pexels,
        'https://example.com/full.jpg',
        'https://example.com/thumb.jpg',
      ),
      client,
    );

    expect(requests, 1);
    expect(link, contains('id=starter-sunset'));
    expect(link, contains('source=pexels'));
  });

  test('copying a starter shares only the safe landing link without a request', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200);
    });

    final copied = await withApi(
      () => copyWallpaperLink(
        'starter-prism',
        WallpaperSource.prism,
        '/tmp/prism-bundled-wallpapers/starter-prism.jpg',
        '/tmp/prism-bundled-wallpapers/starter-prism.jpg',
      ),
      client,
    );

    expect(copied, isTrue);
    expect(requests, 0);
    final call = platformCalls.singleWhere((c) => c.method == 'Clipboard.setData');
    expect((call.arguments as Map)['text'], 'Hey check this out ➜ https://prismwalls.com/');
    expect((call.arguments as Map)['text'], isNot(contains('/tmp/')));
  });

  test('falls back to the canonical link when the link service is down', () async {
    final client = MockClient((_) async => throw http.ClientException('offline'));

    final link = await withApi(
      () => createDynamicLink('wall1', WallpaperSource.prism, null, 'https://img/thumb.jpg'),
      client,
    );

    expect(link, startsWith('https://prismwalls.com/share?'));
    expect(link, contains('id=wall1'));
  });

  test('sends the title, or a default, in the link preview', () async {
    final bodies = <String>[];
    final client = MockClient((request) async {
      bodies.add(request.body);
      return http.Response('{}', 200);
    });

    await withApi(() => createDynamicLink('w', WallpaperSource.prism, null, 't', title: 'Wallpaper by Akshay'), client);
    await withApi(() => createDynamicLink('w', WallpaperSource.prism, null, 't'), client);

    expect(bodies[0], contains('"title":"Wallpaper by Akshay"'));
    expect(bodies[1], contains('"title":"Wallpaper on Prism"'));
  });

  test('does not throw when analytics fails', () async {
    AnalyticsRuntime.instance = _ThrowingAnalytics();
    final client = MockClient((_) async => http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200));

    final link = await withApi(() => createDynamicLink('wall1', WallpaperSource.prism, null, 't'), client);

    expect(link, isNotNull);
  });

  test('copyWallpaperLink copies the link with the invite text', () async {
    final client = MockClient((_) async => http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200));

    final copied = await withApi(() => copyWallpaperLink('wall1', WallpaperSource.prism, null, 't'), client);

    expect(copied, isTrue);
    final call = platformCalls.singleWhere((c) => c.method == 'Clipboard.setData');
    expect((call.arguments as Map)['text'], 'Hey check this out ➜ https://prismwalls.com/s/abc');
  });

  test('signing out while the link loads prevents copying', () async {
    final started = Completer<void>();
    final response = Completer<http.Response>();
    final client = MockClient((_) {
      started.complete();
      return response.future;
    });
    final pending = withApi(() => copyWallpaperLink('wall1', WallpaperSource.prism, null, 't'), client);
    await started.future;
    app_state.prismUser = app_constants.createGuestPrismUser();
    response.complete(http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200));

    expect(await pending, isFalse);
    expect(copiedToClipboard(), isFalse);
  });

  test('records the success event once', () async {
    final fake = FakeAppAnalytics();
    AnalyticsRuntime.instance = fake;
    final client = MockClient((_) async => http.Response('{"short_url":"https://prismwalls.com/s/abc"}', 200));

    await withApi(() => createDynamicLink('wall1', WallpaperSource.prism, null, 't'), client);

    expect(fake.events.whereType<DynamicLinkCreateResultEvent>().single.result, EventResultValue.success);
  });

  test('memoizes successful short links and coalesces concurrent requests for identical payloads', () async {
    int requests = 0;
    final Completer<http.Response> pending = Completer<http.Response>();
    final client = MockClient((_) {
      requests++;
      return pending.future;
    });

    await withApi(() async {
      final Future<String?> a = createDynamicLink('wall-memo', WallpaperSource.prism, null, 't', title: 'Sunset');
      final Future<String?> b = createDynamicLink('wall-memo', WallpaperSource.prism, null, 't', title: 'Sunset');
      pending.complete(http.Response('{"short_url":"https://prismwalls.com/s/memo"}', 200));
      final List<String?> concurrent = await Future.wait(<Future<String?>>[a, b]);
      expect(concurrent, <String?>['https://prismwalls.com/s/memo', 'https://prismwalls.com/s/memo']);

      final String? repeat = await createDynamicLink('wall-memo', WallpaperSource.prism, null, 't', title: 'Sunset');
      expect(repeat, 'https://prismwalls.com/s/memo');
    }, client);

    expect(requests, 1);
  });

  test('does not memoize fallback canonical links after API failures', () async {
    int requests = 0;
    final client = MockClient((_) async {
      requests++;
      if (requests <= 2) return http.Response('error', 503);
      return http.Response('{"short_url":"https://prismwalls.com/s/ok"}', 200);
    });

    await withApi(() async {
      final String? fallback = await createDynamicLink('wall-retry', WallpaperSource.prism, null, 't');
      final String? recovered = await createDynamicLink('wall-retry', WallpaperSource.prism, null, 't');
      expect(fallback, startsWith('https://prismwalls.com/share?'));
      expect(recovered, 'https://prismwalls.com/s/ok');
    }, client);

    expect(requests, 3);
  });

  test('a busy link service gets one more try, a rate limit does not', () async {
    int requests = 0;
    int firstStatus = 503;
    final client = MockClient((_) async {
      requests++;
      if (requests == 1) return http.Response('error', firstStatus);
      return http.Response('{"short_url":"https://prismwalls.com/s/ok"}', 200);
    });

    await withApi(() async {
      expect(await createDynamicLink('wall-busy', WallpaperSource.prism, null, 't'), 'https://prismwalls.com/s/ok');
      requests = 0;
      firstStatus = 429;
      expect(
        await createDynamicLink('wall-limited', WallpaperSource.prism, null, 't'),
        startsWith('https://prismwalls.com/share?'),
      );
    }, client);

    expect(requests, 1);
  });
}
