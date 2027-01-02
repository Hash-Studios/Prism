import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/lock_screen_try_on.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

class _MapCacheManager extends Fake implements BaseCacheManager {
  _MapCacheManager(this.files);

  final Map<String, cache_file.File> files;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final cache_file.File? file = files[url];
    if (file == null) throw StateError('missing $url');
    yield FileInfo(file, FileSource.Cache, DateTime.now().add(const Duration(days: 1)), url);
  }
}

Future<cache_file.File> _solidPng(String key, String name, Color color) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 32, 64), Paint()..color = color);
  final ui.Image image = await recorder.endRecording().toImage(32, 64);
  final ByteData bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  final cache_file.File file = await IOFileSystem(key).createFile('$name.png');
  await file.writeAsBytes(bytes.buffer.asUint8List());
  return file;
}

Future<void> _drain(WidgetTester tester) async {
  for (int i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

void main() {
  late Directory tempDir;
  late String cacheKey;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('lock-screen-try-on-test-');
    cacheKey = 'lock-screen-try-on-${tempDir.path.hashCode}';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    PrismImageCache.testOverride = null;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('detaches its image stream listener after sampling so no live image stays pinned', (tester) async {
    final cache_file.File white = (await tester.runAsync(() => _solidPng(cacheKey, 'white', Colors.white)))!;
    addTearDown(() => tester.runAsync(() => white.parent.delete(recursive: true)));
    PrismImageCache.testOverride = _MapCacheManager(<String, cache_file.File>{'https://example.test/white.png': white});

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: 'https://example.test/white.png')));
    await _drain(tester);

    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, Colors.black);
    expect(find.byType(LockShade), findsNothing);
    // Once sampled, the stream listener must be detached so the completer is no longer live-pinned.
    PaintingBinding.instance.imageCache.clear();
    expect(PaintingBinding.instance.imageCache.liveImageCount, 0);
  });

  testWidgets('detaches its image stream listener on thumbnail error too', (tester) async {
    PrismImageCache.testOverride = _MapCacheManager(const <String, cache_file.File>{});

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: 'https://example.test/missing.png')));
    await _drain(tester);

    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, PrismColors.onPrimary);
    expect(find.byType(LockShade), findsOneWidget);
    PaintingBinding.instance.imageCache.clear();
    expect(PaintingBinding.instance.imageCache.liveImageCount, 0);
  });

  testWidgets('resets text colour and shade when updated from a bright wall to an empty or failing thumbnail', (
    tester,
  ) async {
    final cache_file.File white = (await tester.runAsync(() => _solidPng(cacheKey, 'white2', Colors.white)))!;
    addTearDown(() => tester.runAsync(() => white.parent.delete(recursive: true)));
    PrismImageCache.testOverride = _MapCacheManager(<String, cache_file.File>{'https://example.test/white.png': white});

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: 'https://example.test/white.png')));
    await _drain(tester);
    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, Colors.black);
    expect(find.byType(LockShade), findsNothing);

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: '')));
    await tester.pump();
    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, PrismColors.onPrimary);
    expect(find.byType(LockShade), findsOneWidget);

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: 'https://example.test/white.png')));
    await _drain(tester);
    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, Colors.black);

    await tester.pumpWidget(host(const LockScreenTryOn(thumbnailUrl: 'https://example.test/missing.png')));
    await _drain(tester);
    expect(tester.widget<LockPreviewLayer>(find.byType(LockPreviewLayer)).textColor, PrismColors.onPrimary);
    expect(find.byType(LockShade), findsOneWidget);
  });
}
