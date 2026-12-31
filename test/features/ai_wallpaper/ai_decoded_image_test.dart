import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_decoded_image.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_result_view.dart';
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

class _FileOrMissStore extends OfflineAssetStore {
  _FileOrMissStore(this.file) : super(directory: Directory.systemTemp);

  static const String url = 'https://example.com/take-1.png';
  final File file;

  @override
  Future<File?> lookup(String source) async => source == url && file.existsSync() ? file : null;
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
    PrismImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
    await directory.delete(recursive: true);
  });

  void failImages(_MockCacheManager cache) => when(
    () => cache.getFileStream(
      any(),
      key: any(named: 'key'),
      headers: any(named: 'headers'),
      withProgress: any(named: 'withProgress'),
    ),
  ).thenAnswer((_) => Stream<FileResponse>.error(const SocketException('offline')));

  testWidgets('shows the saved full image when the thumbnail cannot load', (tester) async {
    final File saved = File('${directory.path}/full.gif')
      ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
    OfflineAssetStore.testOverride = _FileOrMissStore(saved);
    final _MockCacheManager thumbCache = _MockCacheManager();
    PrismImageCache.testOverride = thumbCache;
    failImages(thumbCache);

    await tester.pumpWidget(
      const MaterialApp(
        home: AiDecodedImage(
          url: 'https://example.com/thumb.webp',
          fallbackUrl: _FileOrMissStore.url,
          logicalWidth: 64,
          logicalHeight: 112,
          useThumbnailCache: true,
        ),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    final Iterable<ImageProvider> shown = tester.widgetList<Image>(find.byType(Image)).map((Image i) => i.image);
    expect(shown.whereType<ResizeImage>().map((ResizeImage r) => r.imageProvider), contains(isA<FileImage>()));
    expect(find.byIcon(Icons.broken_image_rounded), findsNothing);
  });

  testWidgets('the hero keeps its thumbnail when the full image cannot load', (tester) async {
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(Future<File?>.value());
    final _MockCacheManager thumbCache = _MockCacheManager();
    PrismImageCache.testOverride = thumbCache;
    final StreamController<FileResponse> thumb = StreamController<FileResponse>.broadcast();
    addTearDown(thumb.close);
    when(
      () => thumbCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => thumb.stream);
    failImages(fullCache);

    await tester.pumpWidget(
      const MaterialApp(
        home: AiResultHero(url: 'https://example.com/full.jpg', thumbnailUrl: 'https://example.com/thumb.webp'),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final Image shown = tester.widget<Image>(find.byType(Image));
    final ImageProvider provider = (shown.image as ResizeImage).imageProvider;
    expect((provider as CachedNetworkImageProvider).url, 'https://example.com/thumb.webp');
    verify(
      () => fullCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).called(greaterThan(0));
  });

  testWidgets('switching takes keeps the old one on screen until the new thumbnail loads', (tester) async {
    final File saved = File('${directory.path}/take.gif')
      ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
    OfflineAssetStore.testOverride = _FileOrMissStore(saved);
    final _MockCacheManager thumbCache = _MockCacheManager();
    PrismImageCache.testOverride = thumbCache;
    failImages(thumbCache);
    final StreamController<FileResponse> full = StreamController<FileResponse>.broadcast();
    addTearDown(full.close);
    when(
      () => fullCache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => full.stream);
    Future<void> show(Widget hero) async {
      await tester.pumpWidget(MaterialApp(home: hero));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await show(const AiResultHero(url: _FileOrMissStore.url));
    await show(
      const AiResultHero(url: 'https://example.com/take-2.png', thumbnailUrl: 'https://example.com/take-2.webp'),
    );

    final Image shown = tester.widget<Image>(find.byType(Image));
    expect((shown.image as ResizeImage).imageProvider, isA<FileImage>());
    expect(find.byIcon(Icons.broken_image_rounded), findsNothing);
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

  testWidgets('loads from the network when the cached file is deleted after the lookup', (tester) async {
    const String url = 'https://example.com/ai-deleted.png';
    final StreamController<FileResponse> response = StreamController<FileResponse>.broadcast();
    addTearDown(response.close);
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(
      Future<File?>.value(File('${directory.path}/deleted.png')),
    );
    when(() => fullCache.getFileStream(url, withProgress: true)).thenAnswer((_) => response.stream);

    await tester.pumpWidget(const MaterialApp(home: AiDecodedImage(url: url, logicalWidth: 120, logicalHeight: 200)));
    for (int i = 0; i < 20 && find.byType(CachedNetworkImage).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    expect(find.byType(CachedNetworkImage), findsOneWidget);
  });

  testWidgets('the result hero loads a take from the network after its cached file is deleted', (tester) async {
    final StreamController<FileResponse> response = StreamController<FileResponse>.broadcast();
    addTearDown(response.close);
    when(() => fullCache.getFileStream(any(), withProgress: true)).thenAnswer((_) => response.stream);
    final File cached = File('${directory.path}/hero.gif')
      ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
    OfflineAssetStore.testOverride = _FileOrMissStore(cached);
    ImageProvider shown() => (tester.widget<Image>(find.byType(Image).last).image as ResizeImage).imageProvider;
    Future<void> show(String url) async {
      await tester.pumpWidget(MaterialApp(home: AiResultHero(url: url)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    await show(_FileOrMissStore.url);
    expect(shown(), isA<FileImage>());

    // The second take never finishes loading here, so the first one is still on screen.
    await show('https://example.com/take-2.png');
    cached.deleteSync();
    await show(_FileOrMissStore.url);

    verify(() => fullCache.getFileStream(_FileOrMissStore.url, withProgress: true)).called(1);
  });
}
