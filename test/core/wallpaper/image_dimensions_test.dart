import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/core/wallpaper/image_dimensions.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// Small images made with Pillow: a 48x32 and a 24x24 JPEG with an EXIF orientation tag, a WebP, and a 2-frame GIF.
const String _jpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAEAAAAAAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOjM9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBkeFxlZ2P/2wBDARESEhgVGC8aGi9jQjhCY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2P/wAARCAAgADADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwClRRRX0B4gUUUUAFFFFABRRRQAUUUUAFFFFAH/2Q==';
const String _squareJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAEAAAAAAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAYABgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDjaKKK+9PkwooooAKKKKACiiigD//Z';
const String _webp =
    'UklGRkQAAABXRUJQVlA4IDgAAAAwAwCdASowACAAPtFmrFEoJaQipWgBABoJZwB2AABjV8LwAP7guX//O1sMQVL//xbSOhSeAAAAAA==';
const String _animatedGif =
    'R0lGODlhBgAEAIEAAP8AAAAAAAAAAAAAACH5BAAKAAAALAAAAAAGAAQAAAgLAAEIHEiwoMGBAQEAIfkEAQoAAQAsAAAAAAYABACBAAD/AAAAAAAAAAAACAsAAQgcSLCgwYEBAQA7';

/// [jpeg] with its EXIF orientation set to [orientation].
Uint8List _turned(String jpeg, int orientation) {
  final Uint8List bytes = base64Decode(jpeg);
  for (int i = 0; i < 64; i++) {
    if (bytes[i] == 0x01 && bytes[i + 1] == 0x12 && bytes[i + 2] == 0 && bytes[i + 3] == 3) {
      bytes[i + 9] = orientation;
      return bytes;
    }
  }
  throw StateError('No orientation tag');
}

Future<Uint8List> _png(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  picture.dispose();
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// The size a full decode gives, which the upload screen sent to the server before.
Future<ImageDimensions> _fullDecode(Uint8List bytes) async {
  final ui.Image image = await decodeImageFromList(bytes);
  final ImageDimensions size = (width: image.width, height: image.height);
  image.dispose();
  return size;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('matches a full decode for every EXIF orientation', () async {
    for (int orientation = 1; orientation <= 8; orientation++) {
      final Uint8List photo = _turned(_jpeg, orientation);
      final ImageDimensions expected = orientation < 5 ? (width: 48, height: 32) : (width: 32, height: 48);
      expect(await measureUprightImageSize(photo), expected, reason: 'orientation $orientation');
      expect(await _fullDecode(photo), expected, reason: 'orientation $orientation');
      expect(await measureUprightImageSize(_turned(_squareJpeg, orientation)), (width: 24, height: 24));
    }
  });

  test('matches a full decode for WebP and an animated GIF', () async {
    for (final String image in <String>[_webp, _animatedGif]) {
      final Uint8List bytes = base64Decode(image);
      expect(await measureUprightImageSize(bytes), await _fullDecode(bytes));
    }
  });

  test('measures images that are one pixel wide or longer than 256:1', () async {
    for (final (int width, int height) in <(int, int)>[(1, 1), (1, 300), (600, 1), (3000, 10), (10, 3000)]) {
      expect(await measureUprightImageSize(await _png(width, height)), (width: width, height: height));
    }
  });

  test('returns null for damaged and non-image bytes', () async {
    final Uint8List jpeg = base64Decode(_jpeg);
    final Uint8List png = await _png(48, 32);
    expect(await measureUprightImageSize(jpeg.sublist(0, jpeg.length ~/ 2)), isNull);
    expect(await measureUprightImageSize(jpeg.sublist(0, jpeg.length - 2)), isNull);
    expect(await measureUprightImageSize(png.sublist(0, png.length ~/ 2)), isNull);
    expect(await measureUprightImageSize(utf8.encode('not an image')), isNull);
    expect(await measureUprightImageSize(Uint8List(0)), isNull);
  });
}
