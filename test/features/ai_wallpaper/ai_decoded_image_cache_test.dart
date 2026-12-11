import 'dart:io';

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_decoded_image.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheManager extends Mock implements ImageCacheManager {}

class _NullOfflineAssetStore extends OfflineAssetStore {
  _NullOfflineAssetStore() : super(directory: Directory.systemTemp);

  @override
  Future<File?> lookup(String source) async => null;
}

void main() {
  late _MockCacheManager cacheManager;

  setUp(() {
    cacheManager = _MockCacheManager();
    when(
      () => cacheManager.getImageFile(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
        maxHeight: any(named: 'maxHeight'),
        maxWidth: any(named: 'maxWidth'),
      ),
    ).thenAnswer((_) => const Stream<FileResponse>.empty());
    PrismImageCache.testOverride = cacheManager;
    OfflineAssetStore.testOverride = _NullOfflineAssetStore();
  });

  tearDown(() {
    PrismImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
  });

  testWidgets('AiDecodedImage uses PrismImageCache and DPR-matched memCache bounds for 44x78 tiles', (tester) async {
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

    final CachedNetworkImage image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.cacheManager, same(cacheManager));
    expect(image.memCacheWidth, 132);
    expect(image.memCacheHeight, 234);
  });

  testWidgets('AiDecodedImage uses PrismImageCache and DPR-matched memCache bounds for 64x112 sheet previews', (
    tester,
  ) async {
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

    final CachedNetworkImage image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.cacheManager, same(cacheManager));
    expect(image.memCacheWidth, 192);
    expect(image.memCacheHeight, 336);
  });
}
