import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_decoded_image.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _PendingOfflineAssetStore extends OfflineAssetStore {
  _PendingOfflineAssetStore(this.lookupResult) : super(directory: Directory.systemTemp);

  final Future<File?> lookupResult;

  @override
  Future<File?> lookup(String source) => lookupResult;
}

void main() {
  late Directory directory;
  late _MockCacheManager fullCache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ai-decoded-image-test-');
    fullCache = _MockCacheManager();
    PrismFullImageCache.testOverride = fullCache;
  });

  tearDown(() async {
    PrismFullImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
    await directory.delete(recursive: true);
  });

  testWidgets('waits for local-file lookup before mounting CachedNetworkImage and uses PrismFullImageCache', (
    tester,
  ) async {
    const String url = 'https://example.com/ai-wall.png';
    final Completer<File?> lookup = Completer<File?>();
    final StreamController<FileResponse> response = StreamController<FileResponse>.broadcast();
    addTearDown(response.close);
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(lookup.future);
    when(
      () => fullCache.getFileStream(
        url,
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => response.stream);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 200,
            child: AiDecodedImage(url: url, logicalWidth: 120, logicalHeight: 200),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CachedNetworkImage), findsNothing);
    verifyNever(
      () => fullCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    );

    lookup.complete(null);
    await tester.pump();
    await tester.pump();

    final CachedNetworkImage widget = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(widget.cacheManager, same(fullCache));
  });

  testWidgets('renders local file without touching the network when lookup resolves to a file', (tester) async {
    const String url = 'https://example.com/ai-cached.png';
    final File local = File('${directory.path}/ai.gif')
      ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
    final Completer<File?> lookup = Completer<File?>();
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(lookup.future);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 200,
            child: AiDecodedImage(url: url, logicalWidth: 120, logicalHeight: 200),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CachedNetworkImage), findsNothing);

    lookup.complete(local);
    await tester.pump();
    await tester.pump();

    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    verifyNever(
      () => fullCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    );
  });

  testWidgets('uses PrismFullImageCache with DPR-matched memCache bounds for tiles and sheet previews', (tester) async {
    final StreamController<FileResponse> response = StreamController<FileResponse>.broadcast();
    addTearDown(response.close);
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(Future<File?>.value());
    when(
      () => fullCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => response.stream);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(devicePixelRatio: 3),
        child: MaterialApp(
          home: Scaffold(
            body: AiDecodedImage(url: 'https://img.prismwalls.com/ai/tile.png', logicalWidth: 44, logicalHeight: 78),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final CachedNetworkImage tile = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(tile.cacheManager, same(fullCache));
    expect(tile.memCacheWidth, 132);
    expect(tile.memCacheHeight, 234);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(devicePixelRatio: 3),
        child: MaterialApp(
          home: Scaffold(
            body: AiDecodedImage(url: 'https://img.prismwalls.com/ai/sheet.png', logicalWidth: 64, logicalHeight: 112),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final CachedNetworkImage sheet = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(sheet.cacheManager, same(fullCache));
    expect(sheet.memCacheWidth, 192);
    expect(sheet.memCacheHeight, 336);
  });
}
