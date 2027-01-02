import 'dart:ui' as ui;

import 'package:Prism/features/wallpaper_detail/biz/top_third_text_color.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 30 px tall image: [top] fills the top third, [rest] the other two thirds.
Future<ui.Image> _split(Color top, Color rest) {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 32, 10), Paint()..color = top);
  canvas.drawRect(const Rect.fromLTWH(0, 10, 32, 20), Paint()..color = rest);
  return recorder.endRecording().toImage(32, 30);
}

void main() {
  testWidgets('a bright top third gets black text', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _split(const Color(0xFFF5F5F5), const Color(0xFF000000));
      expect(await textColorForTopThird(image), const Color(0xFF000000));
      image.dispose();
    });
  });

  testWidgets('a dark top third gets white text even when the rest is bright', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _split(const Color(0xFF101820), const Color(0xFFFFFFFF));
      expect(await textColorForTopThird(image), const Color(0xFFFFFFFF));
      image.dispose();
    });
  });

  testWidgets('a mid tone picks the side with more contrast', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _split(const Color(0xFFE57697), const Color(0xFF000000));
      expect(await textColorForTopThird(image), const Color(0xFF000000));
      image.dispose();
    });
  });

  testWidgets('a red top third shown in blue gets white text, and black text without the tint', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _split(const Color(0xFFFF0000), const Color(0xFF000000));
      expect(await textColorForTopThird(image), const Color(0xFF000000));
      expect(await textColorForTopThird(image, tint: const Color(0xFF0000FF)), const Color(0xFFFFFFFF));
      image.dispose();
    });
  });

  testWidgets('the tint does not dispose the image it was given', (tester) async {
    await tester.runAsync(() async {
      final ui.Image image = await _split(const Color(0xFFFF0000), const Color(0xFF000000));
      await textColorForTopThird(image, tint: const Color(0xFF0000FF));

      expect(image.debugDisposed, isFalse);
      expect(await textColorForTopThird(image), const Color(0xFF000000));
      image.dispose();
    });
  });

  testWidgets('with a viewport only the wall behind the clock counts', (tester) async {
    await tester.runAsync(() async {
      // A dark hill of shape [hill] on a bright wall.
      Future<Color> read(Rect hill, {Size? viewport}) async {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..drawRect(const Rect.fromLTWH(0, 0, 32, 70), Paint()..color = const Color(0xFFF5F5F5))
          ..drawRect(hill, Paint()..color = const Color(0xFF303030));
        final ui.Image image = await recorder.endRecording().toImage(32, 70);
        try {
          return await textColorForTopThird(image, viewport: viewport);
        } finally {
          image.dispose();
        }
      }

      const Color black = Color(0xFF000000);
      const Color white = Color(0xFFFFFFFF);
      const Size phone = Size(390, 844);
      expect(await read(Rect.zero, viewport: phone), black);
      // The hill is behind the clock, but the bright sky around it wins the average of the top third.
      const Rect behindClock = Rect.fromLTRB(6, 10, 26, 24);
      expect(await read(behindClock), black);
      expect(await read(behindClock, viewport: phone), white);
      // A wide screen crops the bright top away and shows the hill.
      const Rect middle = Rect.fromLTRB(0, 25, 32, 45);
      expect(await read(middle, viewport: phone), black);
      expect(await read(middle, viewport: const Size(800, 390)), white);
    });
  });

  testWidgets('a wall just past the middle gets white text, because white has the shade behind it', (tester) async {
    await tester.runAsync(() async {
      // The purple sunset of the Android check: luminance 0.19, where black alone would win.
      final ui.Image image = await _split(const Color(0xFF986C7D), const Color(0xFF986C7D));
      expect(await textColorForTopThird(image), const Color(0xFF000000));
      expect(await textColorForTopThird(image, viewport: const Size(390, 844)), const Color(0xFFFFFFFF));
      image.dispose();
    });
  });
}
