// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:crypto/crypto.dart';
import 'package:file/local.dart' as local;
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_design/prism_design.dart';

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _PendingOfflineAssetStore extends OfflineAssetStore {
  _PendingOfflineAssetStore(this.retainedSource, this.lookupResult) : super(directory: Directory.systemTemp);

  final String retainedSource;
  final Future<File?> lookupResult;

  @override
  bool mayHaveLocalFile(String source) => source.isNotEmpty && source == retainedSource;

  @override
  Future<File?> lookup(String source) => source == retainedSource ? lookupResult : Future<File?>.value();
}

bool _isRetainedFileImage(Widget widget) {
  if (widget is! Image) return false;
  final ImageProvider<Object> provider = widget.image;
  return provider is FileImage || (provider is ResizeImage && provider.imageProvider is FileImage);
}

Future<void> _pumpUntilRetainedImage(WidgetTester tester) async {
  final Stopwatch timeout = Stopwatch()..start();
  final Finder retainedImage = find.byWidgetPredicate(_isRetainedFileImage);
  while (retainedImage.evaluate().isEmpty && timeout.elapsed < const Duration(seconds: 2)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)).timeout(const Duration(seconds: 2)),
    );
    await tester.pump();
  }
  await tester.pump();
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  final Stopwatch timeout = Stopwatch()..start();
  while (finder.evaluate().isEmpty && timeout.elapsed < const Duration(seconds: 2)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)).timeout(const Duration(seconds: 2)),
    );
    await tester.pump();
  }
  await tester.pump();
}

void main() {
  late Directory directory;
  late _MockCacheManager cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('prism-image-tile-test-');
    cache = _MockCacheManager();
    PrismImageCache.testOverride = cache;
    OfflineAssetStore.testOverride = OfflineAssetStore(directory: directory, cacheManager: cache);
  });

  tearDown(() async {
    PrismImageCache.testOverride = null;
    PrismFullImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
    await directory.delete(recursive: true);
  });

  testWidgets('waits for local-file lookup with placeholder instead of firing a premature network GET', (tester) async {
    const String thumbnail = 'https://example.com/thumb.jpg';
    const String original = 'https://example.com/original.jpg';
    final File retainedImage = File('${directory.path}/retained.gif')
      ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
    final Completer<File?> lookup = Completer<File?>();
    final StreamController<FileResponse> networkResponse = StreamController<FileResponse>.broadcast();
    addTearDown(networkResponse.close);
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(original, lookup.future);
    when(() => cache.getFileStream(thumbnail, withProgress: true)).thenAnswer((_) => networkResponse.stream);

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SizedBox(
            width: 160,
            height: 240,
            child: PrismImageTile(url: thumbnail, fallbackUrl: original, memCacheHeight: 180),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CachedNetworkImage), findsNothing);
    verifyNever(() => cache.getFileStream(thumbnail, withProgress: true));

    lookup.complete(retainedImage);
    await _pumpUntilRetainedImage(tester);

    final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
    final ResizeImage resizedImage = image.image as ResizeImage;
    expect((resizedImage.imageProvider as FileImage).file.path, retainedImage.path);
    expect(resizedImage.height, 180);
    expect(find.byType(CachedNetworkImage), findsNothing);
    verifyNever(() => cache.getFileStream(thumbnail, withProgress: true));
  });

  testWidgets('mounts CachedNetworkImage once local-file lookup resolves to null', (tester) async {
    const String thumbnail = 'https://example.com/thumb-miss.jpg';
    const String original = 'https://example.com/original-miss.jpg';
    final Completer<File?> lookup = Completer<File?>();
    final StreamController<FileResponse> networkResponse = StreamController<FileResponse>.broadcast();
    addTearDown(networkResponse.close);
    OfflineAssetStore.testOverride = _PendingOfflineAssetStore(original, lookup.future);
    when(() => cache.getFileStream(thumbnail, withProgress: true)).thenAnswer((_) => networkResponse.stream);

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SizedBox(
            width: 160,
            height: 240,
            child: PrismImageTile(url: thumbnail, fallbackUrl: original, memCacheHeight: 180),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CachedNetworkImage), findsNothing);
    verifyNever(() => cache.getFileStream(thumbnail, withProgress: true));

    lookup.complete(null);
    await _pumpUntil(tester, find.byType(CachedNetworkImage));

    expect(find.byType(CachedNetworkImage), findsOneWidget);
    verify(() => cache.getFileStream(thumbnail, withProgress: true)).called(1);
  });

  group('cachedFullUrl', () {
    const String thumbnail = 'https://example.com/small.jpg';
    const String full = 'https://example.com/full.jpg';
    late _MockCacheManager fullCache;

    setUp(() {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      fullCache = _MockCacheManager();
      PrismFullImageCache.testOverride = fullCache;
      OfflineAssetStore.testOverride = _PendingOfflineAssetStore('', Future<File?>.value());
      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => const Stream<FileResponse>.empty());
    });

    Future<void> pumpTile(WidgetTester tester, {String imageUrl = thumbnail, String fullImageUrl = full}) =>
        tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: MediaQueryData(devicePixelRatio: 3, disableAnimations: true),
              child: Center(
                child: SizedBox(
                  width: 120,
                  height: 240,
                  child: PrismImageTile(url: imageUrl, cachedFullUrl: fullImageUrl, placeholderColor: Colors.teal),
                ),
              ),
            ),
          ),
        );

    testWidgets('shows the full picture from the disk cache, decoded at tile height times pixel ratio', (tester) async {
      final File fullFile = File('${directory.path}/full.gif')
        ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
      when(() => fullCache.getFileFromCache(full)).thenAnswer(
        (_) async => FileInfo(
          const local.LocalFileSystem().file(fullFile.path),
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 7)),
          full,
        ),
      );

      await pumpTile(tester);
      await _pumpUntilRetainedImage(tester);

      final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
      final ResizeImage resized = image.image as ResizeImage;
      expect((resized.imageProvider as FileImage).file.path, fullFile.path);
      expect(resized.height, 720);
      expect(find.byType(CachedNetworkImage), findsNothing);
      verifyNever(() => fullCache.getFileStream(any(), withProgress: any(named: 'withProgress')));
      verifyNever(() => fullCache.getSingleFile(any()));
    });

    testWidgets('does not keep the previous cached full image while the next lookup is pending', (tester) async {
      const String nextThumbnail = 'https://example.com/next-small.jpg';
      const String nextFull = 'https://example.com/next-full.jpg';
      final File previous = File('${directory.path}/previous.gif')
        ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
      final Completer<FileInfo?> nextLookup = Completer<FileInfo?>();
      when(() => fullCache.getFileFromCache(full)).thenAnswer(
        (_) async => FileInfo(
          const local.LocalFileSystem().file(previous.path),
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 7)),
          full,
        ),
      );
      when(() => fullCache.getFileFromCache(nextFull)).thenAnswer((_) => nextLookup.future);

      await pumpTile(tester);
      await _pumpUntilRetainedImage(tester);
      expect(
        (tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage)).image as ResizeImage).imageProvider,
        isA<FileImage>().having((FileImage image) => image.file.path, 'file path', previous.path),
      );

      await pumpTile(tester, imageUrl: nextThumbnail, fullImageUrl: nextFull);
      expect(find.byWidgetPredicate(_isRetainedFileImage), findsNothing);

      nextLookup.complete(null);
    });

    testWidgets('falls back to the thumbnail when a cached full image is corrupt', (tester) async {
      final File corrupt = File('${directory.path}/corrupt.jpg')..writeAsStringSync('not an image');
      when(() => fullCache.getFileFromCache(full)).thenAnswer(
        (_) async => FileInfo(
          const local.LocalFileSystem().file(corrupt.path),
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 7)),
          full,
        ),
      );

      await pumpTile(tester);
      await _pumpUntilRetainedImage(tester);
      expect(find.byType(CachedNetworkImage), findsNothing);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      await _pumpUntil(tester, find.byType(CachedNetworkImage));

      expect(find.byType(CachedNetworkImage), findsOneWidget);
      verify(() => cache.getFileStream(thumbnail, withProgress: true)).called(1);
    });

    testWidgets('offers retry if the corrupt cached full and thumbnail both fail', (tester) async {
      final File corrupt = File('${directory.path}/corrupt.jpg')..writeAsStringSync('not an image');
      when(() => fullCache.getFileFromCache(full)).thenAnswer(
        (_) async => FileInfo(
          const local.LocalFileSystem().file(corrupt.path),
          FileSource.Cache,
          DateTime.now().add(const Duration(days: 7)),
          full,
        ),
      );
      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => Stream<FileResponse>.error(const SocketException('offline')));

      await pumpTile(tester);
      await _pumpUntilRetainedImage(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      await _pumpUntil(tester, find.byIcon(PrismIcons.refresh));

      expect(find.byIcon(PrismIcons.refresh), findsOneWidget);
    });

    testWidgets('keeps the small picture and never downloads the full one when it is not cached', (tester) async {
      when(() => fullCache.getFileFromCache(full)).thenAnswer((_) async => null);

      await pumpTile(tester);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();

      verify(() => fullCache.getFileFromCache(full)).called(1);
      expect(find.byType(CachedNetworkImage), findsOneWidget);
      expect(find.byWidgetPredicate(_isRetainedFileImage), findsNothing);
      verifyNever(() => fullCache.getFileStream(any(), withProgress: any(named: 'withProgress')));
      verifyNever(() => fullCache.getSingleFile(any()));
    });
  });

  testWidgets('renders a local file URL directly', (tester) async {
    final String localPath = File('assets/images/wallpaper.jpg').absolute.path;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SizedBox(width: 160, height: 240, child: PrismImageTile(url: localPath)),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    final ImageProvider<Object> provider = tester.widget<Image>(find.byType(Image)).image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).imageProvider, isA<FileImage>());
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('a loaded small image fills a loosely constrained grid stack', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    const String url = 'https://example.com/small-wall.png';
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 10, 10), ui.Paint()..color = Colors.red);
    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = (await tester.runAsync(() => picture.toImage(10, 10)))!;
    picture.dispose();
    addTearDown(image.dispose);
    const CachedNetworkImageProvider provider = CachedNetworkImageProvider(url);
    const int decodeHeight = 400;
    const ResizeImage resizedProvider = ResizeImage(provider, height: decodeHeight);
    final Object resizedKey = await resizedProvider.obtainKey(ImageConfiguration.empty);
    final Completer<ImageInfo> imageInfo = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(resizedKey, () => OneFrameImageStreamCompleter(imageInfo.future));
    addTearDown(() => PaintingBinding.instance.imageCache.evict(resizedKey));

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: SizedBox(
            width: 200,
            height: 400,
            child: Stack(children: [PrismImageTile(url: url)]),
          ),
        ),
      ),
    );
    imageInfo.complete(ImageInfo(image: image.clone()));
    await _pumpUntil(tester, find.byType(RawImage));
    await tester.pumpAndSettle();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(tester.getSize(find.byType(RawImage)), const Size(200, 400));
  });

  testWidgets('keeps the image still instead of flying a Hero under reduce motion', (tester) async {
    Widget host(bool reduce) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,

      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: const PrismImageTile(url: '', heroTag: 'wall'),
      ),
    );
    await tester.pumpWidget(host(false));
    expect(find.byType(Hero), findsOneWidget);
    await tester.pumpWidget(host(true));
    expect(find.byType(Hero), findsNothing);
    expect(find.byType(PrismImageTile), findsOneWidget);
  });

  group('synchronous fast-path', () {
    testWidgets('uncached network URL skips FutureBuilder and LayoutBuilder on frame 1', (tester) async {
      const String thumbnail = 'https://example.com/fast-thumb.jpg';
      const String full = 'https://example.com/fast-full.jpg';
      final _MockCacheManager fullDelegate = _MockCacheManager();
      PrismFullImageCache.testOverride = IndexedFullImageCacheManager(() => fullDelegate);
      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => const Stream<FileResponse>.empty());

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SizedBox(
            width: 160,
            height: 240,
            child: PrismImageTile(url: thumbnail, fallbackUrl: full, cachedFullUrl: full, memCacheHeight: 360),
          ),
        ),
      );

      expect(find.byType(FutureBuilder<File?>), findsNothing);
      expect(find.byType(LayoutBuilder), findsNothing);
      final CachedNetworkImage image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(image.memCacheHeight, 360);
      expect(image.fadeOutDuration, Duration.zero);
      verifyNever(() => fullDelegate.getFileFromCache(any()));
    });

    testWidgets('retained offline asset renders Image.file directly on frame 1 with zero FutureBuilder', (
      tester,
    ) async {
      const String thumbnail = 'https://example.com/retained-thumb.jpg';
      const String original = 'https://example.com/retained-orig.jpg';
      final List<int> gifBytes = base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=');
      final Directory assetsDir = Directory('${directory.path}${Platform.pathSeparator}assets')
        ..createSync(recursive: true);
      final File saved = File('${assetsDir.path}${Platform.pathSeparator}retained.asset')..writeAsBytesSync(gifBytes);
      final String manifestId = sha256.convert(utf8.encode(original)).toString();
      File('${directory.path}${Platform.pathSeparator}$manifestId.json').writeAsStringSync(
        jsonEncode(<String, Object?>{
          'key': original,
          'value': <String, Object?>{'file': 'assets${Platform.pathSeparator}retained.asset', 'bytes': gifBytes.length},
        }),
      );
      final OfflineAssetStore store = OfflineAssetStore(directory: directory, cacheManager: cache);
      await tester.runAsync(() => store.localPaths());
      expect(store.lookupSync(original)?.path, saved.path);
      OfflineAssetStore.testOverride = store;

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 160,
              height: 240,
              child: PrismImageTile(url: thumbnail, fallbackUrl: original, memCacheHeight: 300),
            ),
          ),
        ),
      );

      expect(find.byType(FutureBuilder<File?>), findsNothing);
      expect(find.byType(LayoutBuilder), findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
      final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
      final ResizeImage resized = image.image as ResizeImage;
      expect((resized.imageProvider as FileImage).file.path, saved.path);
      expect(resized.height, 300);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });

    testWidgets('sync cached full image renders Image.file directly on frame 1 without CachedNetworkImage flash', (
      tester,
    ) async {
      const String thumbnail = 'https://example.com/sync-full-thumb.jpg';
      const String full = 'https://example.com/sync-full.jpg';
      final File fullFile = File('${directory.path}/sync-full.gif')
        ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
      final _MockCacheManager fullDelegate = _MockCacheManager();
      final IndexedFullImageCacheManager indexedFull = IndexedFullImageCacheManager(() => fullDelegate);
      when(
        () => fullDelegate.getSingleFile(full),
      ).thenAnswer((_) async => const local.LocalFileSystem().file(fullFile.path));
      await indexedFull.getSingleFile(full);
      PrismFullImageCache.testOverride = indexedFull;

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 160,
              height: 240,
              child: PrismImageTile(url: thumbnail, cachedFullUrl: full, memCacheHeight: 320),
            ),
          ),
        ),
      );

      expect(find.byType(FutureBuilder<File?>), findsNothing);
      expect(find.byType(LayoutBuilder), findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
      final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
      final ResizeImage resized = image.image as ResizeImage;
      expect((resized.imageProvider as FileImage).file.path, fullFile.path);
      expect(resized.height, 320);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });

    testWidgets('cold tile adopts retained original from disk once OfflineAssetStore index warms', (tester) async {
      const String thumbnail = 'https://example.com/cold-retained-thumb.jpg';
      const String original = 'https://example.com/cold-retained-original.jpg';
      final List<int> gifBytes = base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=');
      final Directory assetsDir = Directory('${directory.path}${Platform.pathSeparator}assets')
        ..createSync(recursive: true);
      final File saved = File('${assetsDir.path}${Platform.pathSeparator}cold.asset')..writeAsBytesSync(gifBytes);
      final String manifestId = sha256.convert(utf8.encode(original)).toString();
      File('${directory.path}${Platform.pathSeparator}$manifestId.json').writeAsStringSync(
        jsonEncode(<String, Object?>{
          'key': original,
          'value': <String, Object?>{'file': 'assets${Platform.pathSeparator}cold.asset', 'bytes': gifBytes.length},
        }),
      );
      // Fresh cold store: index is NOT pre-warmed yet.
      final OfflineAssetStore coldStore = OfflineAssetStore(directory: directory, cacheManager: cache);
      OfflineAssetStore.testOverride = coldStore;
      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => const Stream<FileResponse>.empty());

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 160,
              height: 240,
              child: PrismImageTile(url: thumbnail, fallbackUrl: original, memCacheHeight: 300),
            ),
          ),
        ),
      );

      expect(find.byType(FutureBuilder<File?>), findsNothing);
      await _pumpUntilRetainedImage(tester);

      final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
      final ResizeImage resized = image.image as ResizeImage;
      expect((resized.imageProvider as FileImage).file.path, saved.path);
      expect(find.byType(CachedNetworkImage), findsNothing);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });

    testWidgets('cold tile adopts persisted full image once IndexedFullImageCacheManager index warms', (tester) async {
      const String thumbnail = 'https://example.com/cold-full-thumb.jpg';
      const String full = 'https://example.com/cold-full.jpg';
      final File fullFile = File('${directory.path}${Platform.pathSeparator}cold-full.gif')
        ..writeAsBytesSync(base64Decode('R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='));
      final Directory indexDir = Directory('${directory.path}${Platform.pathSeparator}full_index')
        ..createSync(recursive: true);
      final DurableJsonStore indexStore = DurableJsonStore('prism_full_index_test', directory: indexDir);
      final String entriesRecordId = sha256.convert(utf8.encode('entries')).toString();
      File('${indexDir.path}${Platform.pathSeparator}$entriesRecordId.json').writeAsStringSync(
        jsonEncode(<String, Object?>{
          'key': 'entries',
          'value': <String, Object?>{full: fullFile.path},
        }),
      );

      var delegateCreations = 0;
      final IndexedFullImageCacheManager coldFullCache = IndexedFullImageCacheManager(() {
        delegateCreations++;
        return _MockCacheManager();
      }, indexStore: indexStore);
      PrismFullImageCache.testOverride = coldFullCache;
      final OfflineAssetStore warmedEmptyStore = OfflineAssetStore(directory: directory, cacheManager: cache);
      await tester.runAsync(() => warmedEmptyStore.localPaths());
      OfflineAssetStore.testOverride = warmedEmptyStore;
      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => const Stream<FileResponse>.empty());

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 160,
              height: 240,
              child: PrismImageTile(url: thumbnail, cachedFullUrl: full, memCacheHeight: 300),
            ),
          ),
        ),
      );

      expect(find.byType(FutureBuilder<File?>), findsNothing);
      await _pumpUntilRetainedImage(tester);

      final Image image = tester.widget<Image>(find.byWidgetPredicate(_isRetainedFileImage));
      final ResizeImage resized = image.image as ResizeImage;
      expect((resized.imageProvider as FileImage).file.path, fullFile.path);
      expect(delegateCreations, 0);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });

    testWidgets('stale local hit preserves fallbackUrl when thumbnail also fails', (tester) async {
      const String thumbnail = 'https://example.com/broken-thumb.jpg';
      const String fallbackFull = 'https://example.com/working-fallback.jpg';
      final File corruptLocal = File('${directory.path}${Platform.pathSeparator}corrupt-local.jpg')
        ..writeAsStringSync('not-an-image');
      final _MockCacheManager fullDelegate = _MockCacheManager();
      final IndexedFullImageCacheManager indexedFull = IndexedFullImageCacheManager(() => fullDelegate);
      when(
        () => fullDelegate.getSingleFile(fallbackFull),
      ).thenAnswer((_) async => const local.LocalFileSystem().file(corruptLocal.path));
      await indexedFull.getSingleFile(fallbackFull);
      PrismFullImageCache.testOverride = indexedFull;
      final OfflineAssetStore warmedEmptyStore = OfflineAssetStore(directory: directory, cacheManager: cache);
      await tester.runAsync(() => warmedEmptyStore.localPaths());
      OfflineAssetStore.testOverride = warmedEmptyStore;

      when(
        () => cache.getFileStream(thumbnail, withProgress: true),
      ).thenAnswer((_) => Stream<FileResponse>.error(Exception('thumb 404')));
      when(
        () => cache.getFileStream(fallbackFull, withProgress: true),
      ).thenAnswer((_) => const Stream<FileResponse>.empty());

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 160,
              height: 240,
              child: PrismImageTile(
                url: thumbnail,
                fallbackUrl: fallbackFull,
                cachedFullUrl: fallbackFull,
                memCacheHeight: 240,
              ),
            ),
          ),
        ),
      );

      await _pumpUntil(
        tester,
        find.byWidgetPredicate((Widget w) => w is CachedNetworkImage && w.imageUrl == fallbackFull),
      );

      expect(find.byIcon(PrismIcons.refresh), findsNothing);
      verify(() => cache.getFileStream(fallbackFull, withProgress: true)).called(1);
      await tester.pumpWidget(const SizedBox());
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    });
  });
}
