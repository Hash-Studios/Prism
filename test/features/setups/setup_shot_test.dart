import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/features/setups/data/setup_shot.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:flutter_test/flutter_test.dart';

import '../home_fit/home_fit_fixtures.dart';

Future<ui.Image> _imageOf(HomeFixture fixture) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(fixture.frame.rgba);
  final ui.ImageDescriptor descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: fixture.frame.width,
    height: fixture.frame.height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  return (await (await descriptor.instantiateCodec()).getNextFrame()).image;
}

/// A PNG of [image], [width] wide.
Future<Uint8List> _png(ui.Image image, int width, {int? height, ui.Rect? stripes}) async {
  final int h = height ?? (width * image.height / image.width).round();
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, width.toDouble(), h.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  // Thin lines that stand in for text on a widget.
  if (stripes != null) {
    for (double x = stripes.left * width; x < stripes.right * width; x += 6) {
      canvas.drawRect(
        ui.Rect.fromLTRB(x, stripes.top * h, x + 2, stripes.bottom * h),
        ui.Paint()..color = const ui.Color(0xFFFF0000),
      );
    }
  }
  final ui.Image scaled = await recorder.endRecording().toImage(width, h);
  return (await scaled.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// How much the pixels of [area] differ from their neighbour: text and edges give a high number.
Future<double> _detail(SetupShot shot, ui.Rect area) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final int w = shot.image.width;
  final int h = shot.image.height;
  shot.paint(ui.Canvas(recorder), ui.Size(w.toDouble(), h.toDouble()));
  final ui.Image flat = await recorder.endRecording().toImage(w, h);
  final Uint8List px = (await flat.toByteData())!.buffer.asUint8List();
  double sum = 0;
  int count = 0;
  for (int y = (area.top * h).ceil() + 2; y < (area.bottom * h).floor() - 2; y++) {
    for (int x = (area.left * w).ceil() + 2; x < (area.right * w).floor() - 3; x++) {
      final int o = (y * w + x) * 4;
      sum += (px[o] - px[o + 4]).abs() + (px[o + 1] - px[o + 5]).abs() + (px[o + 2] - px[o + 6]).abs();
      count++;
    }
  }
  return sum / count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a tap on a widget covers all of it, and a second tap shows it again', (tester) async {
    await tester.runAsync(() async {
      final HomeFixture fixture = homeFixtures().firstWhere((HomeFixture f) => f.expected.encode().contains('w'));
      final ui.Image image = await _imageOf(fixture);
      final SetupPlatform platform = fixture.expected.encode().startsWith('ios')
          ? SetupPlatform.ios
          : SetupPlatform.android;
      final SetupShot plain = await SetupShot.decode(await _png(image, 780), platform: platform, isHome: true);
      final ui.Rect all = plain.widgetAreas.first;
      final ui.Rect text = ui.Rect.fromCenter(center: all.center, width: all.width / 2, height: all.height / 3);
      final SetupShot shot = await SetupShot.decode(
        await _png(image, 780, stripes: text),
        platform: platform,
        isHome: true,
      );
      final ui.Rect widget = shot.widgetAreas.firstWhere((ui.Rect r) => r.contains(all.center));
      final double before = await _detail(shot, widget);

      expect(shot.toggleAt(widget.center), isTrue);
      expect(shot.isHidden(widget), isTrue);
      final double after = await _detail(shot, widget);
      expect(before, greaterThan(5), reason: 'the fixture widget needs something to hide');
      expect(after, lessThan(1), reason: 'nothing in a hidden part can be read');

      shot.toggleAt(widget.center);
      expect(shot.hidden, isEmpty);
      expect(await _detail(shot, widget), before);
      shot.dispose();
    });
  });

  testWidgets('any square can be hidden, also on a lock screen', (tester) async {
    await tester.runAsync(() async {
      final Uint8List bytes = await _png(await _imageOf(homeFixtures().first), 780);
      final SetupShot shot = await SetupShot.decode(bytes, platform: SetupPlatform.ios, isHome: false);
      expect(shot.widgetAreas, isEmpty);
      expect(shot.toggleAt(const ui.Offset(0.5, 0.5)), isTrue);
      expect(shot.hidden, hasLength(1));
      expect(shot.toggleAt(const ui.Offset(0.5, 0.999)), isFalse);
      shot.dispose();
    });
  });

  testWidgets('a small, a wide and a broken picture are refused', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _imageOf(homeFixtures().first);
      Future<SetupShot> decode(Uint8List bytes) => SetupShot.decode(bytes, platform: SetupPlatform.ios, isHome: true);
      await expectLater(
        decode(await _png(image, 390)),
        throwsA(isA<SetupShotProblem>().having((SetupShotProblem p) => p.tooSmall, 'tooSmall', true)),
      );
      await expectLater(
        decode(await _png(image, 1200, height: 900)),
        throwsA(isA<SetupShotProblem>().having((SetupShotProblem p) => p.tooSmall, 'tooSmall', false)),
      );
      await expectLater(decode(Uint8List.fromList(<int>[1, 2, 3])), throwsA(isNot(isA<SetupShotProblem>())));
    });
  });
}
