import 'dart:ui' as ui;

import 'package:Prism/core/utils/image_colors.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _render(void Function(Canvas canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = picture.toImage(8, 8);
  picture.dispose();
  return image;
}

void main() {
  testWidgets('imageColors lists the most common colour first', (tester) async {
    await tester.runAsync(() async {
      final image = await _render((canvas) {
        canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFFF0000));
        canvas.drawRect(const Rect.fromLTWH(0, 6, 8, 2), Paint()..color = const Color(0xFF0000FF));
      });

      final colors = await imageColors(image);
      image.dispose();

      expect(colors, hasLength(2));
      expect(colors[0], const Color(0xFFFF0000));
      expect(colors[1], const Color(0xFF0000FF));
    });
  });

  testWidgets('imageColors returns an empty list for a fully transparent image', (tester) async {
    await tester.runAsync(() async {
      final image = await _render((canvas) {});

      final colors = await imageColors(image);
      image.dispose();

      expect(colors, isEmpty);
    });
  });
}
