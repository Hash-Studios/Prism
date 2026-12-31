import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/readability/domain/readability.dart' show ReadabilityFrame;
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// The widest a screenshot is kept. The server stores this width too (SETUP_FULL_WIDTH in homeSetups.ts).
const int setupShotWidth = 1080;

/// A hidden part is drawn from a copy this wide, so nothing in it can be read or brought back.
const int _hiddenWidth = 14;

/// The server's limits, height over width (SETUP_ASPECT and SETUP_MIN_WIDTH in homeSetups.ts).
const double setupMinAspect = 1.6;
const double setupMaxAspect = 2.6;
const int setupMinWidth = 700;

/// A screenshot on this phone, with the parts the user hides. Until the user sends the setup it stays in memory here.
class SetupShot {
  SetupShot._(this.image, this._tiny, this.mask);

  final ui.Image image;
  final ui.Image _tiny;

  /// Where the icons and widgets are, or null for a lock screen.
  final HomeScreenMask? mask;

  /// The squares that are hidden now. See [squareRect].
  final Set<int> hidden = <int>{};

  double get aspect => image.height / image.width;

  HomeLayout get _layout => mask?.layout ?? HomeLayout.iosPhone;

  /// The edges between the rows of squares, from the top of the screen to its bottom. The first row is the status bar.
  /// The rows of the icon grid follow, then the page dots and the dock.
  late final List<double> _rowEdges = () {
    final double first = _layout.cellRect(0).top;
    final double last = _layout.cellRect(_layout.cellCount - 1).bottom;
    return <double>[
      0,
      for (int row = 0; row < _layout.rows; row++) first + row * _layout.pitch,
      last,
      // Android leaves almost nothing between the grid and the dock.
      if (_layout.dock.top - last > 0.04) _layout.dock.top,
      1,
    ];
  }();

  /// Every square, from the top. Together they cover the whole screen, so nothing private is out of reach.
  /// A square of the icon grid has the number of its cell. The row above the grid counts from minus the columns.
  Iterable<int> get squares =>
      Iterable<int>.generate((_rowEdges.length - 1) * _layout.cols, (int i) => i - _layout.cols);

  /// The squares outside every widget Prism found, with their place, for people who cannot tap the picture.
  List<({int row, int column, ui.Rect area, bool hidden})> get looseSquares {
    final Set<int> inWidgets = _widgetBlocks().expand((Set<int> block) => block).toSet();
    return <({int row, int column, ui.Rect area, bool hidden})>[
      for (final int square in squares)
        if (!inWidgets.contains(square))
          (
            row: (square + _layout.cols) ~/ _layout.cols + 1,
            column: square % _layout.cols + 1,
            area: squareRect(square),
            hidden: hidden.contains(square),
          ),
    ];
  }

  /// The edges between the columns of squares, from the left of the screen to its right.
  late final List<double> _colEdges = <double>[
    0,
    for (int col = 1; col < _layout.cols; col++) _layout.cellRect(col).left,
    1,
  ];

  /// The part of the screen a square covers. The outer columns reach the edge of the screen.
  ui.Rect squareRect(int square) {
    final int row = (square + _layout.cols) ~/ _layout.cols;
    final int col = square % _layout.cols;
    return ui.Rect.fromLTRB(_colEdges[col], _rowEdges[row], _colEdges[col + 1], _rowEdges[row + 1]);
  }

  /// Throws a [SetupShotProblem] when [bytes] is not a phone screenshot in portrait.
  static Future<SetupShot> decode(Uint8List bytes, {required SetupPlatform platform, required bool isHome}) async {
    final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final double aspect = descriptor.height / math.max(1, descriptor.width);
      if (aspect < setupMinAspect || aspect > setupMaxAspect) throw const SetupShotProblem(tooSmall: false);
      if (descriptor.width < setupMinWidth) throw const SetupShotProblem(tooSmall: true);
      codec = await descriptor.instantiateCodec(targetWidth: math.min(descriptor.width, setupShotWidth));
      image = (await codec.getNextFrame()).image;
      final HomeScreenMask? mask = isHome ? await _detect(image, platform) : null;
      final ui.Image tiny = await _shrink(image);
      final SetupShot shot = SetupShot._(image, tiny, mask);
      image = null;
      return shot;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<HomeScreenMask> _detect(ui.Image image, SetupPlatform platform) async {
    final ByteData? data = await image.toByteData();
    if (data == null) throw StateError('The screenshot has no pixels');
    return compute(_detectMask, (
      ReadabilityFrame(rgba: data.buffer.asUint8List(), width: image.width, height: image.height),
      platform == SetupPlatform.ios ? TargetPlatform.iOS : TargetPlatform.android,
    ));
  }

  static Future<ui.Image> _shrink(ui.Image image) async {
    final int height = math.max(1, (_hiddenWidth * image.height / image.width).round());
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder);
    // A picture can have see-through parts. The copy has none, so it covers what is under it.
    canvas.drawColor(const ui.Color(0xFF000000), ui.BlendMode.src);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, _hiddenWidth.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final ui.Picture picture = recorder.endRecording();
    try {
      return await picture.toImage(_hiddenWidth, height);
    } finally {
      picture.dispose();
    }
  }

  int get widgetCount => _widgetBlocks().length;

  /// The cells of each widget. Two widgets that touch read as one.
  List<Set<int>> _widgetBlocks() {
    final HomeScreenMask? mask = this.mask;
    if (mask == null) return const <Set<int>>[];
    final Set<int> left = <int>{
      for (final (int i, HomeCell cell) in mask.cells.indexed)
        if (cell == HomeCell.widget) i,
    };
    final List<Set<int>> blocks = <Set<int>>[];
    while (left.isNotEmpty) {
      final Set<int> block = <int>{};
      final List<int> next = <int>[left.first];
      while (next.isNotEmpty) {
        final int cell = next.removeLast();
        if (!left.remove(cell)) continue;
        block.add(cell);
        final int col = cell % _layout.cols;
        next.addAll(<int>[
          if (col > 0) cell - 1,
          if (col < _layout.cols - 1) cell + 1,
          cell - _layout.cols,
          cell + _layout.cols,
        ]);
      }
      blocks.add(block);
    }
    return blocks;
  }

  /// The part of the screen around each widget, as fractions of the screen.
  List<ui.Rect> get widgetAreas => <ui.Rect>[for (final Set<int> block in _widgetBlocks()) _areaOf(block)];

  /// Each detected widget: its cells, the top-right cell for its eye badge, a point inside its cells, and whether
  /// every cell is hidden.
  List<({List<ui.Rect> cells, ui.Rect badge, ui.Offset target, bool hidden})> get widgetMarks =>
      <({List<ui.Rect> cells, ui.Rect badge, ui.Offset target, bool hidden})>[
        for (final Set<int> block in _widgetBlocks()) _markOf(block),
      ];

  ({List<ui.Rect> cells, ui.Rect badge, ui.Offset target, bool hidden}) _markOf(Set<int> block) {
    // Topmost row, rightmost column inside the block, so the eye never floats over an empty L-shape corner.
    final int anchor = block.reduce((int a, int b) {
      final int ra = a ~/ _layout.cols;
      final int rb = b ~/ _layout.cols;
      if (ra != rb) return ra < rb ? a : b;
      return (a % _layout.cols) > (b % _layout.cols) ? a : b;
    });
    final ui.Rect badge = _layout.cellRect(anchor).intersect(_screen);
    return (
      cells: <ui.Rect>[for (final int cell in block) _layout.cellRect(cell).intersect(_screen)],
      badge: badge,
      target: badge.center,
      hidden: hidden.containsAll(block),
    );
  }

  ui.Rect _areaOf(Set<int> cells) =>
      cells.map(_layout.cellRect).reduce((ui.Rect a, ui.Rect b) => a.expandToInclude(b)).intersect(_screen);

  static const ui.Rect _screen = ui.Rect.fromLTWH(0, 0, 1, 1);

  /// Hides or shows what is at [point], a fraction of the screen: the whole widget, or one square.
  /// Returns false when the point is off the screen.
  bool toggleAt(ui.Offset point) {
    final int? square = squares.where((int i) => squareRect(i).contains(point)).firstOrNull;
    if (square == null) return false;
    final Set<int> cells =
        _widgetBlocks().where((Set<int> block) => block.contains(square)).firstOrNull ?? <int>{square};
    if (hidden.containsAll(cells)) {
      hidden.removeAll(cells);
    } else {
      hidden.addAll(cells);
    }
    return true;
  }

  bool isHidden(ui.Rect area) {
    final Set<int>? block = _widgetBlocks().where((Set<int> b) => _areaOf(b) == area).firstOrNull;
    if (block != null) return hidden.containsAll(block);
    return hidden.any((int square) => area.contains(squareRect(square).center));
  }

  /// Draws the screenshot into [size] with the hidden parts covered. The preview and the sent file both use this, so
  /// what the user sees is what leaves the phone.
  void paint(ui.Canvas canvas, ui.Size size) {
    ui.Rect scaled(ui.Rect r, double w, double h) => ui.Rect.fromLTRB(r.left * w, r.top * h, r.right * w, r.bottom * h);
    final ui.Paint paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    canvas.drawImageRect(
      image,
      scaled(_screen, image.width.toDouble(), image.height.toDouble()),
      ui.Offset.zero & size,
      paint,
    );
    for (final int square in hidden) {
      final ui.Rect area = squareRect(square);
      canvas.drawImageRect(
        _tiny,
        scaled(area, _tiny.width.toDouble(), _tiny.height.toDouble()),
        scaled(area, size.width, size.height).inflate(0.5),
        paint,
      );
    }
  }

  /// The JPEG that goes to the server.
  Future<Uint8List> encode() async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder), ui.Size(image.width.toDouble(), image.height.toDouble()));
    final ui.Picture picture = recorder.endRecording();
    final ui.Image flat;
    try {
      flat = await picture.toImage(image.width, image.height);
    } finally {
      picture.dispose();
    }
    try {
      final ByteData? png = await flat.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('The screenshot could not be drawn');
      return await FlutterImageCompress.compressWithList(
        png.buffer.asUint8List(),
        minWidth: image.width,
        minHeight: image.height,
        quality: 90,
      );
    } finally {
      flat.dispose();
    }
  }

  void dispose() {
    image.dispose();
    _tiny.dispose();
  }
}

HomeScreenMask _detectMask((ReadabilityFrame, TargetPlatform) input) =>
    detectHomeScreenMask(input.$1, platform: input.$2);

/// The picked image is not a phone screenshot in portrait, or it is too small.
class SetupShotProblem implements Exception {
  const SetupShotProblem({required this.tooSmall});

  final bool tooSmall;
}
