import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

/// The parts of the system that no app test covers: fonts, spring and the shapes that components share.
void main() {
  Future<void> load(String family, String file) async =>
      (FontLoaderFromFile(family)..add(File('packages/prism_design/fonts/$file').readAsBytesSync())).load();

  testWidgets('every icon has an outlined and a filled glyph', (tester) async {
    await tester.runAsync(() => load('packages/prism_design/PrismIcons', 'PrismIcons.ttf'));
    final List<String> names = File(
      'design/icons.txt',
    ).readAsLinesSync().where((String line) => line.isNotEmpty && !line.startsWith('#')).toList();
    final String source = File('packages/prism_design/lib/src/tokens/prism_icons.g.dart').readAsStringSync();
    final List<int> codes = RegExp(r'IconData\((0x[0-9a-f]+)').allMatches(source).map((m) => int.parse(m[1]!)).toList();
    expect(codes, hasLength(names.length * 2));
    for (final int code in codes) {
      final TextPainter glyph = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(code),
          style: const TextStyle(fontFamily: 'packages/prism_design/PrismIcons', fontSize: 24),
        ),
      )..layout();
      expect(glyph.width, closeTo(24, 0.01), reason: code.toRadixString(16));
      glyph.dispose();
    }
  });

  testWidgets('the text font has weights: a bold line is wider than a regular one', (tester) async {
    await tester.runAsync(() => load(PrismFonts.sans, 'GoogleSansFlex.ttf'));
    double width(FontWeight weight) {
      final TextPainter line = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: 'Set wallpaper',
          style: TextStyle(fontFamily: PrismFonts.sans, fontSize: 40, fontWeight: weight),
        ),
      )..layout();
      addTearDown(line.dispose);
      return line.width;
    }

    expect(width(FontWeight.w700), greaterThan(width(FontWeight.w400) + 4));
  });

  test('the spring passes the end once and settles on it', () {
    final List<double> values = <double>[for (int i = 0; i <= 100; i++) PrismCurves.spring.transform(i / 100)];
    expect(values.first, 0);
    expect(values.last, 1);
    expect(values.reduce((double a, double b) => a > b ? a : b), inInclusiveRange(1.05, 1.15));
    expect(values[96], closeTo(1, 0.01));
  });

  test('the generated tokens match design/tokens.json', () {
    final Map<String, dynamic> tokens =
        jsonDecode(File('design/tokens.json').readAsStringSync()) as Map<String, dynamic>;
    String radius(String name) =>
        ((tokens['radius'] as Map<String, dynamic>)[name] as Map<String, dynamic>)[r'$value'] as String;
    expect('${PrismRadius.card.toInt()}px', radius('card'));
    expect('${PrismRadius.tile.toInt()}px', radius('tile'));
  });

  testWidgets('a split list has card corners outside and tight ones inside', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PrismGroup(children: <Widget>[Text('a'), Text('b'), Text('c')])));
    final List<BorderRadius> corners = tester
        .widgetList<ClipRRect>(find.byType(ClipRRect))
        .map((ClipRRect clip) => clip.borderRadius as BorderRadius)
        .toList();
    const Radius outer = Radius.circular(PrismRadius.card);
    const Radius inner = Radius.circular(PrismRadius.rowInner);
    expect(corners, const <BorderRadius>[
      BorderRadius.vertical(top: outer, bottom: inner),
      BorderRadius.vertical(top: inner, bottom: inner),
      BorderRadius.vertical(top: inner, bottom: outer),
    ]);
  });

  test('PrismIcons opts into release icon tree-shaking and mirrors directional icons', () {
    final String source = File('packages/prism_design/lib/src/tokens/prism_icons.g.dart').readAsStringSync();
    expect(source, contains('@staticIconProvider'));
    for (final IconData icon in const <IconData>[
      PrismIcons.arrowBack,
      PrismIcons.chevronLeft,
      PrismIcons.chevronRight,
      PrismIcons.logout,
      PrismIcons.openInNew,
      PrismIcons.send,
      PrismIcons.sort,
      PrismIcons.trendingUp,
      PrismIcons.undo,
      PrismIcons.viewList,
    ]) {
      expect(icon.matchTextDirection, isTrue, reason: '0x${icon.codePoint.toRadixString(16)}');
    }
    expect(PrismIcons.releaseAlert.codePoint, isNot(PrismIcons.verified.codePoint));
  });

  testWidgets('a loading PrismButton keeps its stadium shape when pressed', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PrismButton(label: 'Save', loading: true, onPressed: () {}),
          ),
        ),
      ),
    );
    final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.style!.shape!.resolve(<WidgetState>{WidgetState.pressed}), isA<StadiumBorder>());
  });

  testWidgets('a multiline PrismTextField overrides a theme that only sets border', (tester) async {
    const OutlineInputBorder pill = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(PrismRadius.field)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(inputDecorationTheme: const InputDecorationThemeData(border: pill)),
        home: const Scaffold(body: PrismTextField(maxLines: 3, minLines: 2)),
      ),
    );
    final TextField field = tester.widget<TextField>(find.byType(TextField));
    final OutlineInputBorder border = field.decoration!.border! as OutlineInputBorder;
    expect(border.borderRadius, const BorderRadius.all(Radius.circular(PrismRadius.card)));
  });
}

class FontLoaderFromFile extends FontLoader {
  FontLoaderFromFile(super.family);

  void add(List<int> bytes) => addFont(Future<ByteData>.value(ByteData.sublistView(Uint8List.fromList(bytes))));
}
