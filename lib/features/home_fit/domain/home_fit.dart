import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:Prism/features/readability/domain/readability.dart'
    show ReadabilityFrame, edgeStep, maxEdgeShare, minContrast;
import 'package:flutter/foundation.dart' show TargetPlatform;

/// What covers one cell of the Home Screen grid.
enum HomeCell {
  empty('e'),
  icon('i'),
  widget('w');

  const HomeCell(this.code);

  /// One letter in a stored mask.
  final String code;

  /// The next kind when the user taps the cell to fix it.
  HomeCell get next => values[(index + 1) % values.length];
}

/// The grid geometry of a launcher, as fractions of the screen from 0 to 1.
///
/// The iOS values come from an iPhone 18 Pro Simulator Home Screen on iOS 27. The Android values follow the Pixel
/// Launcher. Other launchers, and iOS with large icons, differ. The user fixes those cells by hand.
enum HomeLayout {
  iosPhone(
    cols: 4,
    rows: 6,
    side: 0.0388,
    top: 0.1035,
    pitch: 0.115,
    icon: 0.158,
    dock: Rect.fromLTRB(0.04, 0.862, 0.96, 0.98),
  ),
  android4(
    cols: 4,
    rows: 6,
    side: 0.04,
    top: 0.06,
    pitch: 0.125,
    icon: 0.15,
    dock: Rect.fromLTRB(0.03, 0.82, 0.97, 0.965),
  ),
  android5(
    cols: 5,
    rows: 6,
    side: 0.03,
    top: 0.06,
    pitch: 0.125,
    icon: 0.13,
    dock: Rect.fromLTRB(0.03, 0.82, 0.97, 0.965),
  ),
  tablet(cols: 6, rows: 5, side: 0.08, top: 0.08, pitch: 0.15, icon: 0.09, dock: Rect.fromLTRB(0.15, 0.87, 0.85, 0.97));

  const HomeLayout({
    required this.cols,
    required this.rows,
    required this.side,
    required this.top,
    required this.pitch,
    required this.icon,
    required this.dock,
  });

  final int cols;
  final int rows;

  /// The margin from the screen edge to the first column.
  final double side;

  /// The top of the first row, and the height of one row.
  final double top;
  final double pitch;

  /// The icon width, as a fraction of the screen width. The icon is square on the screen.
  final double icon;

  /// The dock (and on Android the search bar). It is always there, so it is not a cell.
  final Rect dock;

  int get cellCount => cols * rows;

  double get _colPitch => (1 - 2 * side) / cols;

  /// The layouts to try for a screenshot. [aspect] is height over width.
  static List<HomeLayout> candidates(TargetPlatform platform, double aspect) {
    if (aspect < 1.65) return const <HomeLayout>[HomeLayout.tablet];
    if (platform == TargetPlatform.iOS) return const <HomeLayout>[HomeLayout.iosPhone];
    return const <HomeLayout>[HomeLayout.android4, HomeLayout.android5];
  }

  /// The whole cell [index]: the icon, its label and the gap around them.
  Rect cellRect(int index) {
    final int row = index ~/ cols;
    final int col = index % cols;
    final double left = side + col * _colPitch;
    final double topY = top + row * pitch - 0.01;
    return Rect.fromLTWH(left, topY, _colPitch, pitch);
  }

  /// The square icon in cell [index] on a screen with [aspect] height over width.
  Rect iconRect(int index, double aspect) {
    final int row = index ~/ cols;
    final int col = index % cols;
    final double centerX = side + (col + 0.5) * _colPitch;
    final double topY = top + row * pitch;
    return Rect.fromLTWH(centerX - icon / 2, topY, icon, icon / aspect);
  }

  /// The label under the icon in cell [index].
  Rect labelRect(int index, double aspect) {
    final Rect box = iconRect(index, aspect);
    final double half = _colPitch * 0.45;
    return Rect.fromLTRB(box.center.dx - half, box.bottom + 0.004, box.center.dx + half, box.bottom + 0.028);
  }
}

/// The user's Home Screen as a small grid. Only this is stored, and only on the phone.
class HomeScreenMask {
  HomeScreenMask(this.layout, List<HomeCell> cells) : cells = List<HomeCell>.unmodifiable(cells) {
    if (cells.length != layout.cellCount) {
      throw ArgumentError('A ${layout.name} mask needs ${layout.cellCount} cells, not ${cells.length}');
    }
  }

  final HomeLayout layout;
  final List<HomeCell> cells;

  HomeScreenMask withCell(int index, HomeCell cell) => HomeScreenMask(layout, <HomeCell>[...cells]..[index] = cell);

  int count(HomeCell cell) => cells.where((c) => c == cell).length;

  /// For example `iosPhone:iiiieeee...`. [parse] reads it back.
  String encode() => '${layout.name}:${cells.map((c) => c.code).join()}';

  /// The mask in [value], or null when it is not a valid stored mask.
  static HomeScreenMask? parse(Object? value) {
    if (value is! String) return null;
    final int colon = value.indexOf(':');
    if (colon < 0) return null;
    final HomeLayout? layout = HomeLayout.values.where((l) => l.name == value.substring(0, colon)).firstOrNull;
    if (layout == null) return null;
    final String codes = value.substring(colon + 1);
    if (codes.length != layout.cellCount) return null;
    final List<HomeCell> cells = <HomeCell>[];
    for (final String code in codes.split('')) {
      final HomeCell? cell = HomeCell.values.where((c) => c.code == code).firstOrNull;
      if (cell == null) return null;
      cells.add(cell);
    }
    return HomeScreenMask(layout, cells);
  }

  @override
  bool operator ==(Object other) => other is HomeScreenMask && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;

  @override
  String toString() => encode();
}

// ponytail: fixed thresholds, tuned on the six fixtures and one iOS 27 Simulator screenshot. The user fixes misses.
/// A cell's icon fill must differ this much from the wallpaper beside it to count as covered.
const double _fillStep = 0.12;

/// A cell has a label when this share of its label band is bright text.
const double _inkShare = 0.03;

/// Two neighbour cells are one widget when the gap between them is within this distance of both fills.
const double _joinStep = 0.08;

/// Finds the icons and widgets on a Home Screen [shot]. Pure, so it runs in an isolate.
///
/// An icon cell has a colour step on both its left and right sides, or a bright label under it. Only the sides count,
/// so a horizon or a gradient that crosses a row is not an icon. Covered
/// neighbours whose gap has their fill form a block, and a block is a widget when both its sides have a sharp step to
/// the wallpaper outside. When Android offers two grids, the one with the clearer split between covered and empty cells
/// wins.
HomeScreenMask detectHomeScreenMask(ReadabilityFrame shot, {required TargetPlatform platform}) {
  final _Pixels px = _Pixels(shot);
  HomeScreenMask? best;
  double bestSeparation = double.negativeInfinity;
  for (final HomeLayout layout in HomeLayout.candidates(platform, px.aspect)) {
    final (HomeScreenMask mask, double separation) = _detect(px, layout);
    if (separation > bestSeparation) {
      best = mask;
      bestSeparation = separation;
    }
  }
  return best!;
}

(HomeScreenMask, double) _detect(_Pixels px, HomeLayout layout) {
  final double aspect = px.aspect;
  final int n = layout.cellCount;
  final List<Rect> boxes = <Rect>[for (int i = 0; i < n; i++) layout.iconRect(i, aspect)];
  final List<_Rgb> fills = <_Rgb>[for (final Rect box in boxes) px.mean(_inset(box, 0.15))];
  final List<double> evidence = <double>[];
  final List<HomeCell> cells = <HomeCell>[];
  for (int i = 0; i < n; i++) {
    final double fillDiff = _sideStep(px, boxes[i]);
    final double ink = px.ink(layout.labelRect(i, aspect));
    evidence.add(math.max(fillDiff / _fillStep, ink / _inkShare));
    cells.add(fillDiff > _fillStep || ink > _inkShare ? HomeCell.icon : HomeCell.empty);
  }

  // Union-find over cells whose shared gap has the fill of both.
  final List<int> parent = List<int>.generate(n, (i) => i);
  int root(int i) => parent[i] == i ? i : parent[i] = root(parent[i]);
  void join(int a, int b, Rect gap) {
    final _Rgb gapFill = px.mean(gap);
    if (gapFill.distance(fills[a]) < _joinStep && gapFill.distance(fills[b]) < _joinStep) parent[root(a)] = root(b);
  }

  for (int i = 0; i < n; i++) {
    final Rect box = boxes[i];
    if (i % layout.cols + 1 < layout.cols) {
      join(
        i,
        i + 1,
        Rect.fromLTRB(
          box.right + 0.008,
          box.top + box.height * 0.2,
          boxes[i + 1].left - 0.008,
          box.bottom - box.height * 0.2,
        ),
      );
    }
    if (i + layout.cols < n) {
      final Rect label = layout.labelRect(i, aspect);
      join(
        i,
        i + layout.cols,
        Rect.fromLTRB(
          box.left + box.width * 0.2,
          label.top,
          box.right - box.width * 0.2,
          boxes[i + layout.cols].top - 0.004,
        ),
      );
    }
  }
  final Map<int, List<int>> blocks = <int, List<int>>{};
  for (int i = 0; i < n; i++) {
    blocks.putIfAbsent(root(i), () => <int>[]).add(i);
  }
  for (final List<int> block in blocks.values) {
    if (block.length < 2) continue;
    Rect bounds = boxes[block.first];
    for (final int i in block) {
      bounds = bounds.expandToInclude(boxes[i]);
    }
    if (_sideStep(px, bounds) > _fillStep) {
      for (final int i in block) {
        cells[i] = HomeCell.widget;
      }
    }
  }

  double sumOn = 0;
  double sumOff = 0;
  int on = 0;
  int off = 0;
  for (int i = 0; i < n; i++) {
    if (cells[i] == HomeCell.empty) {
      sumOff += evidence[i];
      off++;
    } else {
      sumOn += evidence[i];
      on++;
    }
  }
  final double separation = (on == 0 ? 1 : sumOn / on) - (off == 0 ? 1 : sumOff / off);
  return (HomeScreenMask(layout, cells), separation);
}

/// The smaller colour step across the left and right sides of [r], over the middle rows: a thin band inside against
/// one outside. A shape has both. A horizon or gradient has neither, because both bands cover the same rows.
double _sideStep(_Pixels px, Rect r) {
  const double band = 0.012;
  const double gap = 0.012;
  final double top = r.top + r.height * 0.2;
  final double bottom = r.bottom - r.height * 0.2;
  final double left = px
      .mean(Rect.fromLTRB(r.left + gap, top, r.left + gap + band, bottom))
      .distance(px.mean(Rect.fromLTRB(r.left - gap - band, top, r.left - gap, bottom)));
  final double right = px
      .mean(Rect.fromLTRB(r.right - gap - band, top, r.right - gap, bottom))
      .distance(px.mean(Rect.fromLTRB(r.right + gap, top, r.right + gap + band, bottom)));
  return math.min(left, right);
}

Rect _inset(Rect r, double share) => r.deflate(math.min(r.width, r.height) * share);

class _Rgb {
  const _Rgb(this.r, this.g, this.b);

  final double r;
  final double g;
  final double b;

  /// 0 for the same colour, 1 for black against white.
  double distance(_Rgb o) {
    final double dr = r - o.r;
    final double dg = g - o.g;
    final double db = b - o.b;
    return math.sqrt((dr * dr + dg * dg + db * db) / 3);
  }
}

class _Pixels {
  _Pixels(ReadabilityFrame frame) : rgba = frame.rgba, width = frame.width, height = frame.height {
    if (width < 8 || height < 8 || rgba.length < width * height * 4) {
      throw ArgumentError('A screenshot needs at least 8 x 8 RGBA pixels');
    }
  }

  final Uint8List rgba;
  final int width;
  final int height;

  double get aspect => height / width;

  (int, int, int, int) _bounds(Rect r) {
    final int left = (r.left * width).floor().clamp(0, width - 1);
    final int right = (r.right * width).ceil().clamp(left + 1, width);
    final int top = (r.top * height).floor().clamp(0, height - 1);
    final int bottom = (r.bottom * height).ceil().clamp(top + 1, height);
    return (left, top, right, bottom);
  }

  _Rgb mean(Rect r) {
    final (int left, int top, int right, int bottom) = _bounds(r);
    double sr = 0;
    double sg = 0;
    double sb = 0;
    for (int y = top; y < bottom; y++) {
      for (int x = left, o = (y * width + left) * 4; x < right; x++, o += 4) {
        sr += rgba[o];
        sg += rgba[o + 1];
        sb += rgba[o + 2];
      }
    }
    final double count = ((right - left) * (bottom - top) * 255).toDouble();
    return _Rgb(sr / count, sg / count, sb / count);
  }

  /// The share of [r] that is label text: bright pixels with a dark pixel two to the left or right. Text is made of
  /// vertical strokes, so a bright sky over dark ground does not count.
  double ink(Rect r) {
    final (int left, int top, int right, int bottom) = _bounds(r);
    double luma(int x, int y) {
      final int o = (y * width + x.clamp(0, width - 1)) * 4;
      return (0.2126 * rgba[o] + 0.7152 * rgba[o + 1] + 0.0722 * rgba[o + 2]) / 255;
    }

    int strokes = 0;
    for (int y = top; y < bottom; y++) {
      for (int x = left; x < right; x++) {
        final double l = luma(x, y);
        if (l > 0.6 && (l - luma(x - 2, y) > 0.3 || l - luma(x + 2, y) > 0.3)) strokes++;
      }
    }
    return strokes / ((right - left) * (bottom - top));
  }
}

/// How busy and bright a wall is, in a coarse grid. It is cheap, so it is made on the phone from the thumbnail and
/// kept in memory.
class WallMap {
  WallMap({required this.busy, required this.bright, required this.lowContrast}) {
    if (busy.length != cellCount || bright.length != cellCount || lowContrast.length != cellCount) {
      throw ArgumentError('A wall map needs $cellCount cells');
    }
  }

  static const int cols = 12;
  static const int rows = 24;
  static const int cellCount = cols * rows;

  /// The share of sharp edges, over [maxEdgeShare] and capped at 1.
  final Float32List busy;

  /// The mean luma, 0 to 1.
  final Float32List bright;

  /// The share of pixels where white label text is below [minContrast].
  final Float32List lowContrast;

  /// The area-weighted mean of [values] over [r].
  double meanOver(Float32List values, Rect r) {
    final Rect clipped = r.intersect(const Rect.fromLTRB(0, 0, 1, 1));
    if (clipped.width <= 0 || clipped.height <= 0) return 0;
    double sum = 0;
    double area = 0;
    final int c0 = (clipped.left * cols).floor();
    final int c1 = math.min(cols - 1, (clipped.right * cols).ceil() - 1);
    final int r0 = (clipped.top * rows).floor();
    final int r1 = math.min(rows - 1, (clipped.bottom * rows).ceil() - 1);
    for (int row = r0; row <= r1; row++) {
      for (int col = c0; col <= c1; col++) {
        final Rect cell = Rect.fromLTWH(col / cols, row / rows, 1 / cols, 1 / rows).intersect(clipped);
        final double a = math.max(0, cell.width) * math.max(0, cell.height);
        sum += values[row * cols + col] * a;
        area += a;
      }
    }
    return area == 0 ? 0 : sum / area;
  }
}

/// The [WallMap] of [frame]: the wall as the screen shows it (scaled to cover, centred). Pure, so it runs in an isolate.
WallMap wallMapOf(ReadabilityFrame frame) {
  final int w = frame.width;
  final int h = frame.height;
  if (w < WallMap.cols || h < WallMap.rows || frame.rgba.length < w * h * 4) {
    throw ArgumentError('A wall frame needs at least ${WallMap.cols} x ${WallMap.rows} RGBA pixels');
  }
  final Float32List luma = Float32List(w * h);
  final Float32List linear = Float32List(w * h);
  for (int i = 0, o = 0; i < w * h; i++, o += 4) {
    final int r = frame.rgba[o];
    final int g = frame.rgba[o + 1];
    final int b = frame.rgba[o + 2];
    luma[i] = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
    linear[i] = 0.2126 * _linear(r) + 0.7152 * _linear(g) + 0.0722 * _linear(b);
  }
  final Float32List busy = Float32List(WallMap.cellCount);
  final Float32List bright = Float32List(WallMap.cellCount);
  final Float32List lowContrast = Float32List(WallMap.cellCount);
  for (int row = 0; row < WallMap.rows; row++) {
    for (int col = 0; col < WallMap.cols; col++) {
      final int x0 = col * w ~/ WallMap.cols;
      final int x1 = (col + 1) * w ~/ WallMap.cols;
      final int y0 = row * h ~/ WallMap.rows;
      final int y1 = (row + 1) * h ~/ WallMap.rows;
      double sumLuma = 0;
      int edges = 0;
      int low = 0;
      int count = 0;
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          final int i = y * w + x;
          sumLuma += luma[i];
          // White text: contrast = 1.05 / (L + 0.05).
          if (1.05 / (linear[i] + 0.05) < minContrast) low++;
          final double right = x + 1 < w ? luma[i + 1] : luma[i];
          final double down = y + 1 < h ? luma[i + w] : luma[i];
          if ((right - luma[i]).abs() + (down - luma[i]).abs() > edgeStep) edges++;
          count++;
        }
      }
      final int cell = row * WallMap.cols + col;
      busy[cell] = math.min(1, edges / count / maxEdgeShare);
      bright[cell] = sumLuma / count;
      lowContrast[cell] = low / count;
    }
  }
  return WallMap(busy: busy, bright: bright, lowContrast: lowContrast);
}

double _linear(int channel) {
  final double c = channel / 255;
  return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

/// Weights of [fitScore]. They add up to 1.
const double fitCalmWeight = 0.45;
const double fitLabelWeight = 0.25;
const double fitPlacementWeight = 0.30;

/// How well [wall] suits [mask], from 0 to 100. [aspect] is the screen height over width.
///
/// score = 100 x (0.45 calm + 0.25 labels + 0.30 placement)
/// - calm: 1 minus the mean busyness under icons, widgets and the dock.
/// - labels: 1 minus the share of each label band where white text is below 3:1 (the readability bar).
/// - placement: 0.5 plus the share of the wall's interest (0.6 busy + 0.4 bright) that falls in empty cells, minus the
///   share of the screen those cells take. A flat wall, or a page with no empty cell, gets 0.5.
int fitScore(WallMap wall, HomeScreenMask mask, {required double aspect}) {
  final HomeLayout layout = mask.layout;
  final List<Rect> covered = <Rect>[layout.dock];
  final List<Rect> empty = <Rect>[];
  final List<Rect> labels = <Rect>[];
  for (int i = 0; i < mask.cells.length; i++) {
    switch (mask.cells[i]) {
      case HomeCell.empty:
        empty.add(layout.cellRect(i));
      case HomeCell.widget:
        covered.add(layout.cellRect(i));
      case HomeCell.icon:
        covered
          ..add(layout.iconRect(i, aspect))
          ..add(layout.labelRect(i, aspect));
        labels.add(layout.labelRect(i, aspect));
    }
  }
  double weighted(List<Rect> rects, double Function(Rect) value) {
    double sum = 0;
    double area = 0;
    for (final Rect r in rects) {
      final double a = r.width * r.height;
      sum += value(r) * a;
      area += a;
    }
    return area == 0 ? 0 : sum / area;
  }

  double areaOf(List<Rect> rects) => rects.fold(0, (sum, r) => sum + r.width * r.height);
  double interest(Rect r) => 0.6 * wall.meanOver(wall.busy, r) + 0.4 * wall.meanOver(wall.bright, r);

  final double calm = 1 - weighted(covered, (r) => wall.meanOver(wall.busy, r));
  final double labelOk = labels.isEmpty ? 1 : 1 - weighted(labels, (r) => wall.meanOver(wall.lowContrast, r));
  double placement = 0.5;
  final double emptyArea = areaOf(empty);
  final double coveredArea = areaOf(covered);
  final double emptyInterest = emptyArea * weighted(empty, interest);
  final double coveredInterest = coveredArea * weighted(covered, interest);
  if (emptyArea > 0 && emptyInterest + coveredInterest > 1e-6) {
    final double share = emptyInterest / (emptyInterest + coveredInterest);
    placement = (0.5 + share - emptyArea / (emptyArea + coveredArea)).clamp(0.0, 1.0);
  }
  final double score = fitCalmWeight * calm + fitLabelWeight * labelOk + fitPlacementWeight * placement;
  return (score * 100).round().clamp(0, 100);
}

/// [items] from the best fit to the worst. Items without a score keep their order after the scored ones. Equal scores
/// keep their order.
List<T> rankByFit<T>(List<T> items, int? Function(T item) scoreOf) {
  final List<(int, int?, T)> indexed = <(int, int?, T)>[
    for (int i = 0; i < items.length; i++) (i, scoreOf(items[i]), items[i]),
  ];
  indexed.sort((a, b) {
    final int sa = a.$2 ?? -1;
    final int sb = b.$2 ?? -1;
    return sa != sb ? sb.compareTo(sa) : a.$1.compareTo(b.$1);
  });
  return <T>[for (final (int, int?, T) entry in indexed) entry.$3];
}
