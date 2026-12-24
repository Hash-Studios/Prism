import 'package:Prism/features/place/views/widgets/place_palette_bar.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/a11y_guidelines.dart';

bool _isSwatch(Widget widget) => widget is Semantics && widget.properties.button == true;

Finder _swatchLabelled(String label) =>
    find.byWidgetPredicate((Widget widget) => widget is Semantics && widget.properties.label == label);

void main() {
  Widget bar({int selected = 0, ValueChanged<int>? onSelected, bool enabled = true}) => a11yApp(
    Scaffold(
      body: Center(
        child: PlacePaletteBar(selected: selected, onSelected: onSelected ?? (int _) {}, enabled: enabled),
      ),
    ),
  );

  testWidgets('renders one button per palette colour', (WidgetTester tester) async {
    await tester.pumpWidget(bar());

    expect(find.byWidgetPredicate(_isSwatch), findsNWidgets(24));
  });

  testWidgets('tapping a swatch reports its index', (WidgetTester tester) async {
    final List<int> picked = <int>[];
    await tester.pumpWidget(bar(onSelected: picked.add));

    await tester.tap(_swatchLabelled(tester.element(find.byType(PlacePaletteBar)).l10n.placeColourSemantics(6)));
    await tester.pump();

    expect(picked, <int>[5]);
  });

  testWidgets('a disabled bar ignores taps', (WidgetTester tester) async {
    final List<int> picked = <int>[];
    await tester.pumpWidget(bar(onSelected: picked.add, enabled: false));

    await tester.tap(_swatchLabelled(tester.element(find.byType(PlacePaletteBar)).l10n.placeColourSemantics(6)));
    await tester.pump();

    expect(picked, isEmpty);
  });

  testWidgets('the selected swatch is marked selected for assistive tech', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(bar(selected: 3));

    final String selectedLabel = tester.element(find.byType(PlacePaletteBar)).l10n.placeColourSemantics(4);
    final String otherLabel = tester.element(find.byType(PlacePaletteBar)).l10n.placeColourSemantics(1);
    expect(
      tester.getSemantics(_swatchLabelled(selectedLabel)),
      matchesSemantics(
        label: selectedLabel,
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_swatchLabelled(otherLabel)),
      matchesSemantics(
        label: otherLabel,
        isButton: true,
        hasSelectedState: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
