import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/setups/data/setup_shot.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/widgets/setup_shot_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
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

/// Keeps the picture that would be compressed and sent.
class _RecordingCompressor extends Fake implements FlutterImageCompressPlatform {
  Uint8List? drawn;

  @override
  Future<Uint8List> compressWithList(
    Uint8List image, {
    int minWidth = 1920,
    int minHeight = 1080,
    int quality = 95,
    int rotate = 0,
    int inSampleSize = 1,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
  }) async => drawn = image;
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
      expect(shot.toggleAt(const ui.Offset(0.5, 1.2)), isFalse);
      shot.dispose();
    });
  });

  testWidgets('the squares cover the whole screen once, with the status bar and the dock', (tester) async {
    await tester.runAsync(() async {
      for (final (SetupPlatform platform, bool isHome) in <(SetupPlatform, bool)>[
        (SetupPlatform.ios, true),
        (SetupPlatform.android, true),
        (SetupPlatform.ios, false),
      ]) {
        final ui.Image image = await _imageOf(homeFixtures().first);
        final Uint8List bytes = await _png(image, 780, stripes: const ui.Rect.fromLTWH(0, 0, 1, 1));
        final SetupShot shot = await SetupShot.decode(bytes, platform: platform, isHome: isHome);
        for (double y = 0.005; y < 1; y += 0.01) {
          for (final double x in <double>[0.001, 0.02, 0.3, 0.5, 0.7, 0.98, 0.999]) {
            final ui.Offset point = ui.Offset(x, y);
            expect(shot.squares.where((int i) => shot.squareRect(i).contains(point)), hasLength(1), reason: '$point');
          }
        }
        for (final ui.Offset point in const <ui.Offset>[
          ui.Offset(0.1, 0.02),
          ui.Offset(0.5, 0.92),
          ui.Offset(0.9, 0.99),
        ]) {
          final ui.Rect square = shot.squareRect(
            shot.squares.firstWhere((int i) => shot.squareRect(i).contains(point)),
          );
          final double before = await _detail(shot, square);
          expect(before, greaterThan(20));
          expect(shot.toggleAt(point), isTrue);
          expect(await _detail(shot, square), lessThan(before / 10), reason: '$platform $isHome $point');
        }
        shot.dispose();
      }
    });
  });

  testWidgets('a screen reader can hide one square', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    late SetupShot shot;
    await tester.runAsync(() async {
      final Uint8List bytes = await _png(await _imageOf(homeFixtures().first), 780);
      shot = await SetupShot.decode(bytes, platform: SetupPlatform.ios, isHome: false);
    });
    addTearDown(shot.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SetupShotView(shot: shot, onToggle: shot.toggleAt),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('^Blur row')), findsNWidgets(shot.squares.length));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Blur row 9, column 2')),
      matchesSemantics(
        label: 'Blur row 9, column 2',
        isButton: true,
        hasToggledState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Blur row 9, column 2'));
    expect(shot.hidden, hasLength(1));
    expect(shot.squareRect(shot.hidden.single).bottom, 1);
    semantics.dispose();
  });

  testWidgets('the sent file hides a see-through picture too', (tester) async {
    final FlutterImageCompressPlatform compressor = FlutterImageCompressPlatform.instance;
    final _RecordingCompressor recorder = _RecordingCompressor();
    FlutterImageCompressPlatform.instance = recorder;
    addTearDown(() => FlutterImageCompressPlatform.instance = compressor);
    await tester.runAsync(() async {
      const int w = 780;
      const int h = 1690;
      final ui.PictureRecorder picture = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(picture);
      for (double x = 0; x < w; x += 6) {
        canvas.drawRect(ui.Rect.fromLTWH(x, 0, 2, h.toDouble()), ui.Paint()..color = const ui.Color(0xFFFF0000));
      }
      final ui.Image image = await picture.endRecording().toImage(w, h);
      final Uint8List png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      final SetupShot shot = await SetupShot.decode(png, platform: SetupPlatform.ios, isHome: false);
      const ui.Offset point = ui.Offset(0.5, 0.5);
      final ui.Rect cell = List<ui.Rect>.generate(
        HomeLayout.iosPhone.cellCount,
        HomeLayout.iosPhone.cellRect,
      ).firstWhere((ui.Rect r) => r.contains(point));
      expect(shot.toggleAt(point), isTrue);
      await shot.encode();

      final SetupShot sent = await SetupShot.decode(recorder.drawn!, platform: SetupPlatform.ios, isHome: false);
      expect(await _detail(sent, cell), lessThan(1), reason: 'the hidden square');
      expect(await _detail(sent, cell.translate(0, 0.25)), greaterThan(5), reason: 'the rest stays as it was');
      sent.dispose();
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

  testWidgets('hiding an L-shaped widget via its mark blurs all of its cells, not the empty corner', (tester) async {
    late SetupShot shot;
    late ui.Rect cell0;
    await tester.runAsync(() async {
      const int w = 780;
      const int h = 1690;
      const HomeLayout layout = HomeLayout.iosPhone;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      // Dark wallpaper.
      canvas.drawColor(const ui.Color(0xFF101820), ui.BlendMode.src);
      // Draw a bright L-shaped widget spanning cells 0, 1, and 4 (leaving cell 5 empty).
      ui.Rect px(ui.Rect r) => ui.Rect.fromLTRB(r.left * w, r.top * h, r.right * w, r.bottom * h);
      final ui.Rect b0 = layout.iconRect(0, h / w);
      final ui.Rect b1 = layout.iconRect(1, h / w);
      final ui.Rect b4 = layout.iconRect(4, h / w);
      final ui.Paint fill = ui.Paint()..color = const ui.Color(0xFFE8EEF5);
      canvas.drawRect(px(b0.expandToInclude(b1)), fill);
      canvas.drawRect(px(b0.expandToInclude(b4)), fill);
      // Thin high-contrast stripes in cell 0 (standing in for private widget text) that keep cell 0's mean close to
      // cells 1 and 4 so union-find joins {0, 1, 4} into one L-shaped widget block.
      cell0 = ui.Rect.fromLTRB(b0.left + 0.01, b0.top + 0.008, b0.right - 0.01, b0.top + 0.026);
      for (double x = b0.left * w + 8; x < b0.right * w - 8; x += 12) {
        canvas.drawRect(
          ui.Rect.fromLTRB(x, b0.top * h + 12, x + 1.5, b0.top * h + 44),
          ui.Paint()..color = const ui.Color(0xFF405060),
        );
      }
      final ui.Image img = await recorder.endRecording().toImage(w, h);
      final Uint8List png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      img.dispose();
      shot = await SetupShot.decode(png, platform: SetupPlatform.ios, isHome: true);
    });
    addTearDown(shot.dispose);
    expect(shot.widgetAreas, hasLength(1));
    final double before = (await tester.runAsync(() => _detail(shot, cell0)))!;
    expect(before, greaterThan(5));

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) =>
                  SetupShotView(shot: shot, onToggle: (Offset point) => setState(() => shot.toggleAt(point))),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('Blur widget 1'));
    await tester.pump();

    expect(shot.hidden, containsAll(<int>[0, 1, 4]));
    expect(shot.hidden, isNot(contains(5)));
    final double after = (await tester.runAsync(() => _detail(shot, cell0)))!;
    expect(after, lessThan(2), reason: 'every cell of the L-shaped widget must be blurred');
    expect(after, lessThan(before / 4));

    // Tapping cell 5 (the empty corner of the L-shaped bounding box) must hide cell 5, not unhide {0, 1, 4}.
    final Rect viewRect = tester.getRect(find.byType(SetupShotView));
    final ui.Offset cell5 = HomeLayout.iosPhone.cellRect(5).center;
    await tester.tapAt(Offset(viewRect.left + cell5.dx * viewRect.width, viewRect.top + cell5.dy * viewRect.height));
    await tester.pump();
    expect(shot.hidden, containsAll(<int>[0, 1, 4, 5]));
  });

  testWidgets('adjacent squares share exact column edges with no gap or overlap on every layout', (tester) async {
    await tester.runAsync(() async {
      // Build an Android 4-column screen with a widget spanning columns 2 and 3, plus iPhone, Android 5 and narrow aspect.
      Future<Uint8List> android4WidgetPng() async {
        const int w = 780;
        const int h = 1690;
        const HomeLayout layout = HomeLayout.android4;
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        final ui.Canvas canvas = ui.Canvas(recorder);
        canvas.drawColor(const ui.Color(0xFF101820), ui.BlendMode.src);
        ui.Rect px(ui.Rect r) => ui.Rect.fromLTRB(r.left * w, r.top * h, r.right * w, r.bottom * h);
        final ui.Paint fill = ui.Paint()..color = const ui.Color(0xFFE8EEF5);
        canvas.drawRect(px(layout.iconRect(2, h / w).expandToInclude(layout.iconRect(3, h / w))), fill);
        for (final int cell in const <int>[8, 9, 10, 11]) {
          canvas.drawRect(px(layout.iconRect(cell, h / w)), fill);
        }
        final ui.Image img = await recorder.endRecording().toImage(w, h);
        final Uint8List png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        img.dispose();
        return png;
      }

      final ui.Image iphoneImg = await _imageOf(homeFixtures().first);
      final ui.Image pixelImg = await _imageOf(
        homeFixtures().firstWhere((HomeFixture f) => f.name == 'pixel_launcher'),
      );
      final List<(String, SetupShot)> shots = <(String, SetupShot)>[
        ('iosPhone', await SetupShot.decode(await _png(iphoneImg, 780), platform: SetupPlatform.ios, isHome: true)),
        ('android4', await SetupShot.decode(await android4WidgetPng(), platform: SetupPlatform.android, isHome: true)),
        ('android5', await SetupShot.decode(await _png(pixelImg, 780), platform: SetupPlatform.android, isHome: true)),
        (
          'tabletAspect',
          await SetupShot.decode(await _png(iphoneImg, 780, height: 1264), platform: SetupPlatform.ios, isHome: true),
        ),
      ];
      try {
        for (final (String label, SetupShot shot) in shots) {
          final List<int> all = shot.squares.toList();
          final int cols = shot.mask!.layout.cols;
          for (int i = 0; i < all.length; i++) {
            final ui.Rect rect = shot.squareRect(all[i]);
            if (i % cols + 1 < cols) {
              final ui.Rect next = shot.squareRect(all[i + 1]);
              expect(rect.right, next.left, reason: '$label square ${all[i]} -> ${all[i + 1]}');
              for (final double x in <double>[rect.right, next.left]) {
                final ui.Offset point = ui.Offset(x, rect.center.dy);
                expect(
                  shot.squares.where((int s) => shot.squareRect(s).contains(point)),
                  hasLength(1),
                  reason: '$label boundary $point',
                );
              }
            }
          }
        }
        final SetupShot android4 = shots[1].$2;
        expect(android4.mask!.layout, HomeLayout.android4);
        expect(android4.widgetAreas, hasLength(1));
        expect(android4.toggleAt(android4.widgetAreas.single.center), isTrue);
        expect(android4.isHidden(android4.widgetAreas.single), isTrue);
      } finally {
        for (final (_, SetupShot shot) in shots) {
          shot.dispose();
        }
      }
    });
  });
}
