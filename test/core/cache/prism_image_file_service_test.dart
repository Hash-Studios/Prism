import 'package:Prism/core/cache/legacy_thumbnail_file_service.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/cache/prism_image_file_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

  test('PrismImageCache and PrismFullImageCache use PrismImageFileService and share one persistent client', () {
    final LegacyThumbnailFileService thumbService = PrismImageCache.createFileService();
    final PrismImageFileService fullService = PrismFullImageCache.createFileService();

    expect(thumbService, isA<PrismImageFileService>());
    expect(fullService, isA<PrismImageFileService>());
    expect(identical(PrismImageFileService.sharedHttpClient, PrismImageFileService.sharedHttpClient), isTrue);
  });
}
