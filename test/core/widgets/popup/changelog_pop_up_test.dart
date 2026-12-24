import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/popup/changelog_pop_up.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../../support/in_memory_local_store.dart';

const String _v1Markdown = '''
### 3.1.0
- Added new shader effect
- Fixed rare crash on startup
''';

const String _v2Markdown = '''
### 3.2.0
- Improved feed caching performance
''';

void main() {
  test('caches changelog for 6 hours and revalidates with If-None-Match / 304 after TTL', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    DateTime now = DateTime.utc(2026, 11, 1, 10);
    final List<Map<String, String>> requestHeaders = <Map<String, String>>[];
    int statusCode = 200;
    String body = _v1Markdown;
    String etag = '"etag-v1"';

    final MockClient client = MockClient((http.Request request) async {
      requestHeaders.add(Map<String, String>.from(request.headers));
      if (statusCode == 304) {
        return http.Response('', 304, headers: <String, String>{'etag': etag});
      }
      return http.Response(body, statusCode, headers: <String, String>{'etag': etag});
    });

    final RemoteChangelogLoader loader = RemoteChangelogLoader(settings, client: client, clock: () => now);

    // 1. Cold fetch downloads full markdown and stores ETag + timestamp.
    expect(await loader.load(), _v1Markdown);
    expect(requestHeaders, hasLength(1));
    expect(requestHeaders.single.containsKey('If-None-Match'), isFalse);
    expect(settings.get<String?>(RemoteChangelogLoader.etagKey), '"etag-v1"');

    // 2. Reopening within 6h TTL returns cached markdown with 0 HTTP calls.
    now = now.add(const Duration(hours: 5, minutes: 59));
    expect(await loader.load(), _v1Markdown);
    expect(requestHeaders, hasLength(1));

    // 3. After 6h TTL, sends If-None-Match and honors 304 Not Modified without downloading body.
    now = now.add(const Duration(minutes: 2));
    statusCode = 304;
    expect(await loader.load(), _v1Markdown);
    expect(requestHeaders, hasLength(2));
    expect(requestHeaders[1]['If-None-Match'], '"etag-v1"');

    // 4. Immediately after 304, TTL is refreshed for another 6h (0 HTTP calls).
    now = now.add(const Duration(hours: 3));
    expect(await loader.load(), _v1Markdown);
    expect(requestHeaders, hasLength(2));

    // 5. After TTL expires again and server returns 200 with updated markdown + ETag, cache updates.
    now = now.add(const Duration(hours: 4));
    statusCode = 200;
    body = _v2Markdown;
    etag = '"etag-v2"';
    expect(await loader.load(), _v2Markdown);
    expect(requestHeaders, hasLength(3));
    expect(requestHeaders[2]['If-None-Match'], '"etag-v1"');
    expect(settings.get<String?>(RemoteChangelogLoader.etagKey), '"etag-v2"');

    // 6. forceRefresh bypasses fresh TTL and sends latest If-None-Match.
    statusCode = 304;
    expect(await loader.load(forceRefresh: true), _v2Markdown);
    expect(requestHeaders, hasLength(4));
    expect(requestHeaders[3]['If-None-Match'], '"etag-v2"');
  });
}
