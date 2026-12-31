import 'package:Prism/features/navigation/views/widgets/nav_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

void main() {
  final ThemeData theme = ThemeData(colorScheme: const ColorScheme.light());

  Future<ShapeDecoration> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Center(child: child),
      ),
    );
    return tester
            .widget<DecoratedBox>(find.descendant(of: find.byType(NavSurface), matching: find.byType(DecoratedBox)))
            .decoration
        as ShapeDecoration;
  }

  testWidgets('is solid, with a fine edge and a soft shadow, and blurs nothing', (tester) async {
    final ShapeDecoration surface = await pump(tester, const NavSurface(child: SizedBox(width: 120, height: 56)));

    expect(surface.color, theme.colorScheme.surface);
    expect(surface.color!.a, 1);
    expect((surface.shape as StadiumBorder).side.width, 0.5);
    expect(surface.shadows!.single.color.a, closeTo(PrismLook.shadow, 0.001));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('a circle clips to a disc', (tester) async {
    final ShapeDecoration surface = await pump(
      tester,
      const NavSurface(circle: true, child: SizedBox.square(dimension: 44)),
    );

    expect(surface.shape, isA<CircleBorder>());
    final Path path = tester.widget<ClipPath>(find.byType(ClipPath)).clipper!.getClip(const Size(44, 44));
    expect(path.contains(const Offset(22, 22)), isTrue);
    expect(path.contains(const Offset(1, 1)), isFalse);
  });
}
