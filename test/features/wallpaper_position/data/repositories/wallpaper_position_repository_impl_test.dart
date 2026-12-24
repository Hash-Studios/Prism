import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/features/wallpaper_position/data/repositories/wallpaper_position_repository_impl.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_jpeg_compressor.dart';
import '../../../../support/offline_asset_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  final WallpaperPositionRepositoryImpl repository = WallpaperPositionRepositoryImpl();
  const MethodChannel pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    temp = Directory.systemTemp.createTempSync('position_repo_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => temp.path,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathChannel, null);
    temp.deleteSync(recursive: true);
  });

  Future<File> writePng(int width, int height, Color color) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = color);
    final ui.Image image = await recorder.endRecording().toImage(width, height);
    final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    return File('${temp.path}/source.png')..writeAsBytesSync(data.buffer.asUint8List());
  }

  testWidgets('loads a local wall and reads its dominant colour lazily', (tester) async {
    await tester.runAsync(() async {
      final File file = await writePng(300, 300, const Color(0xFF0000FF));

      final PlacementSource source = await repository.load(file.path);

      expect((source.image.width, source.image.height), (300, 300));
      expect(source.hasDominantColor, isFalse);
      final Color resolved = await source.resolveDominantColor();
      expect(resolved.b, greaterThan(0.9));
      expect(source.hasDominantColor, isTrue);
      expect(source.dominantColor.b, greaterThan(0.9));
      source.image.dispose();
    });
  });

  testWidgets('a missing local file fails to load', (tester) async {
    await tester.runAsync(() async {
      final fixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
      fixture.install();
      final missingFile = await IOFileSystem('missing-source').createFile('missing.png');
      final String missingPath = missingFile.path;
      expect(await missingFile.exists(), isFalse);
      when(() => fixture.cacheManager.getSingleFile(missingPath)).thenAnswer((_) async => missingFile);
      try {
        await expectLater(
          repository.load(missingPath),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'The downloaded asset is empty, unreadable, or not a supported image.',
            ),
          ),
        );
        verify(() => fixture.cacheManager.getFileFromCache(missingPath)).called(1);
        verify(() => fixture.cacheManager.getSingleFile(missingPath)).called(1);
      } finally {
        await fixture.dispose();
      }
    });
  });

  for (final (bool lossless, String name) in <(bool, String)>[(false, 'placement.jpg'), (true, 'placement.png')]) {
    testWidgets('render writes $name of the output size under prism_edit', (tester) async {
      await tester.runAsync(() async {
        final FakeJpegCompressor compressor = FakeJpegCompressor.install();
        final File file = await writePng(60, 120, const Color(0xFFFF0000));
        final PlacementSource source = await repository.load(file.path);
        addTearDown(source.image.dispose);

        final File out = await repository.render(
          source,
          const WallpaperPlacement(dim: 0.3),
          const ui.Size(45, 90),
          lossless: lossless,
        );

        expect(out.path, contains('${Platform.pathSeparator}prism_edit${Platform.pathSeparator}'));
        expect(out.path, endsWith(name));
        final ui.Codec codec = await ui.instantiateImageCodec(
          lossless ? out.readAsBytesSync() : compressor.calls.single.bitmap,
        );
        final ui.Image rendered = (await codec.getNextFrame()).image;
        expect((rendered.width, rendered.height), (45, 90));
        if (!lossless) expect(out.readAsBytesSync(), FakeJpegCompressor.jpeg);
      });
    });
  }
}
