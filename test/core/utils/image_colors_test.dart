import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/core/utils/image_colors.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _render(void Function(Canvas canvas) draw, {int width = 8, int height = 8}) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = picture.toImage(width, height);
  picture.dispose();
  return image;
}

void main() {
  testWidgets('decodeImageProvider times out after 15 seconds and removes its stream listener', (tester) async {
    final provider = _NeverImageProvider();
    final future = decodeImageProvider(provider);
    Object? observedError;
    bool completed = false;
    future.then<void>(
      (_) => completed = true,
      onError: (Object error) {
        observedError = error;
        completed = true;
      },
    );
    await tester.pump(const Duration(seconds: 14));
    expect(provider.completer.listenerCount, 1);
    expect(completed, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(provider.completer.listenerCount, 0);
    expect(completed, isTrue);
    expect(observedError, isA<TimeoutException>());
  });

  testWidgets('decodeImageProvider removes its listener on errors and cancels the timeout', (tester) async {
    final provider = _NeverImageProvider();
    final error = StateError('decode failed');
    final future = decodeImageProvider(provider);
    await tester.pump();
    expect(provider.completer.hasListeners, isTrue);
    final failure = expectLater(future, throwsA(same(error)));
    provider.completer.fail(error);
    await failure;
    expect(provider.completer.hasListeners, isFalse);
    await tester.pump(const Duration(seconds: 16));
  });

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

  testWidgets('decodeImageProvider preserves native size and clones exact resized images', (tester) async {
    await tester.runAsync(() async {
      final source = await _render(
        (canvas) {
          canvas.drawRect(const Rect.fromLTWH(0, 0, 160, 80), Paint()..color = const Color(0xFF3478C8));
        },
        width: 160,
        height: 80,
      );
      final bytes = (await source.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      source.dispose();

      final native = await decodeImageProvider(MemoryImage(bytes));
      expect(native.width, 160);
      expect(native.height, 80);
      native.dispose();

      final resized = await decodeImageProvider(MemoryImage(bytes), side: 2);
      expect(resized.width, 2);
      expect(resized.height, 2);
      expect(await imageColors(resized), contains(const Color(0xFF3478C8)));
      resized.dispose();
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

  testWidgets('imageColors keeps visible semitransparent pixels', (tester) async {
    await tester.runAsync(() async {
      final image = await _render(
        (canvas) {
          canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0x80FF0000));
        },
        width: 1,
        height: 1,
      );
      final colors = await imageColors(image);
      image.dispose();
      expect(colors, const <Color>[Color(0xFF800000)]);
    });
  });

  testWidgets('imageColors ignores default black and white palette colors', (tester) async {
    await tester.runAsync(() async {
      final image = await _render((canvas) {
        canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(const Rect.fromLTWH(0, 0, 2, 8), Paint()..color = const Color(0xFF3478C8));
      });

      final colors = await imageColors(image, maxColors: 1);
      image.dispose();

      expect(colors, const <Color>[Color(0xFF3478C8)]);
      expect(colors, isNot(contains(const Color(0xFFFFFFFF))));
    });
  });

  testWidgets('imageColors filters colors near black after five-bit masking', (tester) async {
    await tester.runAsync(() async {
      final image = await _render(
        (canvas) {
          canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0xFF0D0D0D));
        },
        width: 1,
        height: 1,
      );
      final colors = await imageColors(image);
      image.dispose();
      expect(colors, isEmpty);
    });
  });

  testWidgets('imageColors filters muted orange palette colors', (tester) async {
    await tester.runAsync(() async {
      final image = await _render(
        (canvas) {
          canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0xFFAA8866));
        },
        width: 1,
        height: 1,
      );
      final colors = await imageColors(image);
      image.dispose();
      expect(colors, isEmpty);
    });
  });

  testWidgets('imageColors respects maxColors and still returns tiny images', (tester) async {
    await tester.runAsync(() async {
      final image = await _render((canvas) {
        canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFFF0000));
        canvas.drawRect(const Rect.fromLTWH(0, 0, 4, 8), Paint()..color = const Color(0xFF0000FF));
      });
      final oneColor = await imageColors(image, maxColors: 1);
      final noColors = await imageColors(image, maxColors: 0);
      image.dispose();
      expect(oneColor, hasLength(1));
      expect(noColors, isEmpty);

      final tiny = await _render(
        (canvas) {
          canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..color = const Color(0xFF34AA56));
        },
        width: 1,
        height: 1,
      );
      final tinyColors = await imageColors(tiny);
      tiny.dispose();
      expect(tinyColors, contains(const Color(0xFF34AA56)));
    });
  });
}

class _NeverImageProvider extends ImageProvider<Object> {
  final _NeverCompleter completer = _NeverCompleter();

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) async => this;

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    Object key,
    ImageErrorListener handleError,
  ) {
    stream.setCompleter(completer);
  }
}

class _NeverCompleter extends ImageStreamCompleter {
  int get listenerCount => hasListeners ? 1 : 0;

  void fail(Object error) {
    reportError(exception: error, stack: StackTrace.current, silent: true);
  }
}
