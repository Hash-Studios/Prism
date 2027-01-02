import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/features/wallpaper_detail/biz/top_third_text_color.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../qa_render/qa_harness.dart' show loadFonts;

/// The iOS mock asks for the system font, which no test host has. Roboto is about as wide, and the test font is twice as
/// wide, which shrinks the whole clock.
Future<void> _loadLockScreenFonts() async {
  await loadFonts();
  final String root = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/fvm/versions/3.47.8';
  final ByteData roboto = ByteData.sublistView(
    File('$root/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf').readAsBytesSync(),
  );
  for (final String family in <String>['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    await (FontLoader(family)..addFont(Future<ByteData>.value(roboto))).load();
  }
}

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

  const Color black = Color(0xFF000000);
  const Color white = Color(0xFFFFFFFF);

  // A dark hill of shape [hill] on a bright 32 x 70 wall.
  Future<Color> read(Rect hill, {LockClockArea? screen}) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 32, 70), Paint()..color = const Color(0xFFF5F5F5))
      ..drawRect(hill, Paint()..color = const Color(0xFF303030));
    final ui.Image image = await recorder.endRecording().toImage(32, 70);
    try {
      return await textColorForTopThird(image, screen: screen);
    } finally {
      image.dispose();
    }
  }

  testWidgets('with a screen only the wall behind the clock counts', (tester) async {
    await tester.runAsync(() async {
      const LockClockArea phone = (size: Size(390, 844), text: Rect.fromLTRB(85, 120, 305, 250));
      expect(await read(Rect.zero, screen: phone), black);
      // The hill is behind the clock, but the bright sky around it wins the average of the top third.
      const Rect behindClock = Rect.fromLTRB(6, 9, 26, 22);
      expect(await read(behindClock), black);
      expect(await read(behindClock, screen: phone), white);
      // A wide screen crops the bright top away and shows the hill.
      const LockClockArea wide = (size: Size(800, 390), text: Rect.fromLTRB(290, 30, 510, 150));
      const Rect middle = Rect.fromLTRB(0, 25, 32, 45);
      expect(await read(middle, screen: phone), black);
      expect(await read(middle, screen: wide), white);
    });
  });

  testWidgets('a wall just past the middle gets white text, because white has the shade behind it', (tester) async {
    await tester.runAsync(() async {
      // The purple sunset of the Android check: luminance 0.19, where black alone would win.
      final ui.Image image = await _split(const Color(0xFF986C7D), const Color(0xFF986C7D));
      expect(await textColorForTopThird(image), black);
      const LockClockArea phone = (size: Size(390, 844), text: Rect.fromLTRB(85, 90, 305, 210));
      expect(await textColorForTopThird(image, screen: phone), white);
      image.dispose();
    });
  });

  testWidgets('a wall one pixel high or wide is safe to read', (tester) async {
    await tester.runAsync(() async {
      const LockClockArea phone = (size: Size(390, 844), text: Rect.fromLTRB(85, 90, 305, 210));
      for (final (int w, int h) in <(int, int)>[(1, 1), (1, 32), (32, 1), (2, 2)]) {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = white);
        final ui.Image image = await recorder.endRecording().toImage(w, h);
        expect(await textColorForTopThird(image, screen: phone), black, reason: '$w x $h');
        image.dispose();
      }
    });
  });

  for (final (String name, Size size, double statusBar) in <(String, Size, double)>[
    ('a phone', const Size(390, 844), 47),
    ('a short phone', const Size(360, 640), 24),
    ('a tablet', const Size(1024, 1366), 24),
    ('a tablet on its side', const Size(1366, 1024), 24),
  ]) {
    testWidgets('the clock area is where the lock screen draws its date and clock on $name', (tester) async {
      await _loadLockScreenFonts();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = FakeViewPadding(top: statusBar);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LockPreviewLayer(textColor: white, now: DateTime(2027, 1, 2, 20, 48)),
        ),
      );
      final Rect text = find
          .byType(Text)
          .evaluate()
          .map((element) => tester.getRect(find.byWidget(element.widget)))
          .reduce((a, b) => a.expandToInclude(b));
      final Rect area = lockClockArea(size, statusBar).text;
      expect(area.top, closeTo(text.top, 6));
      expect(area.bottom, closeTo(text.bottom, 6));
      expect(area.center.dx, closeTo(text.center.dx, 1));
    }, variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.iOS, TargetPlatform.android}));
  }
}
