import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/readability/domain/readability.dart';

/// Generated Home Screen screenshots at 1x points. No personal screenshot is in the repo.
///
/// Each fixture paints a wallpaper, then icons (a rounded square with a glyph and a white label), widgets and the dock,
/// with a small offset per icon so the detector does not see the exact grid it assumes.
class HomeFixture {
  HomeFixture(this.name, this.frame, this.expected);

  final String name;
  final ReadabilityFrame frame;
  final HomeScreenMask expected;
}

typedef _Color = (int, int, int);

class _Canvas {
  _Canvas(this.width, this.height, _Color Function(double x, double y) wallpaper)
    : rgba = Uint8List(width * height * 4) {
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        _put(x, y, wallpaper(x / width, y / height));
      }
    }
  }

  final int width;
  final int height;
  final Uint8List rgba;

  double get aspect => height / width;

  void _put(int x, int y, _Color c) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    final int o = (y * width + x) * 4;
    rgba
      ..[o] = c.$1
      ..[o + 1] = c.$2
      ..[o + 2] = c.$3
      ..[o + 3] = 255;
  }

  void roundRect(Rect r, double radius, _Color c) {
    final int l = (r.left * width).round();
    final int t = (r.top * height).round();
    final int rr = (r.right * width).round();
    final int b = (r.bottom * height).round();
    final double rad = radius * (rr - l);
    for (int y = t; y < b; y++) {
      for (int x = l; x < rr; x++) {
        final double dx = math.max(0, math.max(l + rad - x, x - (rr - 1 - rad)));
        final double dy = math.max(0, math.max(t + rad - y, y - (b - 1 - rad)));
        if (dx * dx + dy * dy <= rad * rad) _put(x, y, c);
      }
    }
  }

  /// A white label: a row of letter-like strokes centred on [centerX].
  void label(double centerX, double top, int letters) {
    const int h = 9;
    final int w = letters * 6;
    final int x0 = (centerX * width).round() - w ~/ 2;
    final int y0 = (top * height).round() + 3;
    for (int i = 0; i < letters; i++) {
      final int lx = x0 + i * 6;
      for (int y = 0; y < h; y++) {
        _put(lx, y0 + y, (255, 255, 255));
        if (i.isEven) _put(lx + 3, y0 + y, (255, 255, 255));
      }
      for (int x = 0; x < 4; x++) {
        _put(lx + x, y0 + (i % 3 == 0 ? 0 : h ~/ 2), (255, 255, 255));
        _put(lx + x, y0 + h - 1, (255, 255, 255));
      }
    }
  }

  ReadabilityFrame get frame => ReadabilityFrame(rgba: rgba, width: width, height: height);
}

const List<_Color> _iconColors = <_Color>[
  (52, 199, 89),
  (255, 149, 0),
  (0, 122, 255),
  (255, 59, 48),
  (250, 250, 250),
  (88, 86, 214),
  (255, 204, 0),
  (142, 142, 147),
];

_Color _mix(_Color a, _Color b, double t) =>
    ((a.$1 + (b.$1 - a.$1) * t).round(), (a.$2 + (b.$2 - a.$2) * t).round(), (a.$3 + (b.$3 - a.$3) * t).round());

/// Smooth value noise from 0 to 1, the same for the same seed.
double _noise(double x, double y, int seed) {
  double sum = 0;
  double amp = 0.5;
  for (int octave = 0; octave < 4; octave++) {
    final double f = 4.0 * (1 << octave);
    sum += amp * (0.5 + 0.5 * math.sin(x * f * 1.7 + seed) * math.cos(y * f * 2.3 + seed * 0.7));
    amp /= 2;
  }
  return sum / 0.9375;
}

void _icon(_Canvas c, HomeLayout layout, int index, {required int seed, _Color? fill, _Color? glyph}) {
  final Rect box = layout.iconRect(index, c.aspect);
  final double jx = ((seed * 7) % 5 - 2) / c.width;
  final double jy = ((seed * 11) % 5 - 2) / c.height;
  final Rect shifted = box.shift(Offset(jx, jy));
  final _Color bg = fill ?? _iconColors[seed % _iconColors.length];
  c
    ..roundRect(shifted, 0.225, bg)
    ..roundRect(
      shifted.deflate(shifted.width * 0.28),
      0.5,
      glyph ?? (bg.$1 > 200 && bg.$2 > 200 ? (255, 45, 85) : (255, 255, 255)),
    )
    ..label(shifted.center.dx, shifted.bottom, 4 + seed % 5);
}

void _widget(_Canvas c, HomeLayout layout, List<int> cells, _Color fill, {bool withLabel = true}) {
  Rect r = layout.iconRect(cells.first, c.aspect);
  for (final int i in cells) {
    r = r.expandToInclude(layout.iconRect(i, c.aspect));
  }
  r = Rect.fromLTRB(r.left - 0.01, r.top, r.right + 0.01, r.bottom);
  c.roundRect(r, 0.12, fill);
  // A couple of content bars inside.
  c.roundRect(
    Rect.fromLTWH(r.left + r.width * 0.1, r.top + r.height * 0.15, r.width * 0.5, 0.012),
    0.3,
    _mix(fill, (0, 0, 0), 0.25),
  );
  if (withLabel) c.label(r.center.dx, r.bottom, 7);
}

void _dock(_Canvas c, HomeLayout layout, int icons, _Color platter) {
  c.roundRect(layout.dock, 0.08, platter);
  final double size = layout.icon;
  for (int i = 0; i < icons; i++) {
    final double cx = 0.5 + (i - (icons - 1) / 2) * 0.23;
    c.roundRect(
      Rect.fromLTWH(cx - size / 2, layout.dock.center.dy - size / c.aspect / 2, size, size / c.aspect),
      0.225,
      _iconColors[(i + 3) % _iconColors.length],
    );
  }
}

HomeScreenMask _mask(HomeLayout layout, {Iterable<int> icons = const <int>[], Iterable<int> widgets = const <int>[]}) =>
    HomeScreenMask(layout, <HomeCell>[
      for (int i = 0; i < layout.cellCount; i++)
        if (widgets.contains(i)) HomeCell.widget else if (icons.contains(i)) HomeCell.icon else HomeCell.empty,
    ]);

/// The six fixtures: iPhone, iPhone with widgets, Pixel Launcher, a dense page, an empty page and a dark mode page.
List<HomeFixture> homeFixtures() {
  const HomeLayout ios = HomeLayout.iosPhone;

  final _Canvas basic = _Canvas(393, 852, (x, y) => _mix((40, 90, 200), (150, 60, 190), (x + y) / 2));
  for (int i = 0; i < 12; i++) {
    _icon(basic, ios, i, seed: i);
  }
  _dock(basic, ios, 4, (120, 110, 200));

  final _Canvas widgets = _Canvas(393, 852, (x, y) => _mix((250, 180, 140), (200, 90, 120), y));
  _widget(widgets, ios, <int>[0, 1, 2, 3, 4, 5, 6, 7], (245, 245, 247));
  for (final int i in <int>[8, 9, 10, 11, 14, 15, 18, 19]) {
    _icon(widgets, ios, i, seed: i);
  }
  _widget(widgets, ios, <int>[12, 13, 16, 17], (44, 44, 46));
  _dock(widgets, ios, 3, (225, 150, 140));

  const HomeLayout pixel = HomeLayout.android5;
  final _Canvas android = _Canvas(412, 915, (x, y) {
    final double blob = math.exp(-(math.pow(x - 0.3, 2) + math.pow(y - 0.3, 2)) * 6);
    return _mix((10, 70, 80), (90, 190, 170), blob);
  });
  for (int i = 20; i < 30; i++) {
    _icon(android, pixel, i, seed: i);
  }
  _dock(android, pixel, 5, (40, 100, 105));

  final _Canvas dense = _Canvas(393, 852, (x, y) {
    final double n = _noise(x, y, 3);
    return _mix((30, 60, 40), (190, 170, 90), n);
  });
  for (int i = 0; i < 24; i++) {
    _icon(dense, ios, i, seed: i + 5);
  }
  _dock(dense, ios, 4, (90, 100, 70));

  final _Canvas emptyPage = _Canvas(393, 852, (x, y) {
    final double ridge = 0.55 + 0.05 * math.sin(x * 9);
    final _Color sky = _mix((120, 170, 230), (250, 200, 160), y / ridge);
    final _Color rock = _mix((70, 60, 70), (30, 25, 35), (y - ridge) / (1 - ridge));
    final _Color base = y < ridge ? sky : rock;
    return _mix(base, (128, 128, 128), 0.08 * _noise(x * 3, y * 3, 9));
  });
  _dock(emptyPage, ios, 4, (60, 55, 65));

  final _Canvas dark = _Canvas(393, 852, (x, y) => _mix((12, 12, 20), (30, 22, 45), y));
  const List<_Color> glyphs = <_Color>[(10, 132, 255), (48, 209, 88), (255, 159, 10), (255, 69, 58)];
  for (final int i in <int>[0, 1, 2, 3, 4, 5, 6, 7, 12, 13]) {
    _icon(dark, ios, i, seed: i, fill: (28, 28, 30), glyph: glyphs[i % glyphs.length]);
  }
  _dock(dark, ios, 4, (38, 36, 48));

  return <HomeFixture>[
    HomeFixture('iphone', basic.frame, _mask(ios, icons: List<int>.generate(12, (i) => i))),
    HomeFixture(
      'iphone_widgets',
      widgets.frame,
      _mask(ios, icons: <int>[8, 9, 10, 11, 14, 15, 18, 19], widgets: <int>[0, 1, 2, 3, 4, 5, 6, 7, 12, 13, 16, 17]),
    ),
    HomeFixture('pixel_launcher', android.frame, _mask(pixel, icons: List<int>.generate(10, (i) => 20 + i))),
    HomeFixture('dense_page', dense.frame, _mask(ios, icons: List<int>.generate(24, (i) => i))),
    HomeFixture('empty_page', emptyPage.frame, _mask(ios)),
    HomeFixture('dark_mode', dark.frame, _mask(ios, icons: <int>[0, 1, 2, 3, 4, 5, 6, 7, 12, 13])),
  ];
}

/// A wall frame at the iPhone aspect: calm and dark where [calm] is true for the row share y, busy and bright elsewhere.
ReadabilityFrame wallFrame(bool Function(double y) calm) {
  final _Canvas c = _Canvas(108, 234, (x, y) {
    if (calm(y)) return (24, 30, 48);
    final bool check = ((x * 108).floor() + (y * 234).floor()).isEven;
    return check ? (250, 240, 220) : (120, 90, 60);
  });
  return c.frame;
}

extension CropTop on ReadabilityFrame {
  /// The top [rows] rows of the frame.
  ReadabilityFrame cropTop(int rows) =>
      ReadabilityFrame(rgba: Uint8List.sublistView(rgba, 0, width * rows * 4), width: width, height: rows);
}
