import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

void main() {
  testWidgets('icon-only action buttons are labelled tappable buttons', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: CircularMenuButton(
            label: 'Share',
            isLoading: false,
            onTap: () => taps++,
            child: const Icon(Icons.share),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder share = find.bySemanticsLabel('Share');
    expect(share, findsOneWidget);
    expect(tester.getSemantics(share), matchesSemantics(label: 'Share', isButton: true, hasTapAction: true));

    await tester.tap(share);
    expect(taps, 1);
  });

  testWidgets('toggle buttons such as Favourite announce whether they are on', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: CircularMenuButton(
            label: 'Favourite',
            isLoading: false,
            selected: true,
            child: Icon(PrismIcons.favoriteFilled),
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Favourite')),
      isSemantics(label: 'Favourite', isButton: true, isSelected: true),
    );
  });

  testWidgets('a caption shows under a 48 point circle without changing the semantics label', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: CircularMenuButton(
            label: 'Report',
            caption: 'Report',
            isLoading: false,
            onTap: () {},
            child: const Icon(PrismIcons.flag),
          ),
        ),
      ),
    );

    expect(find.text('Report'), findsOneWidget);
    expect(find.bySemanticsLabel('Report'), findsOneWidget);
    final Size circle = tester.getSize(
      find.descendant(of: find.byType(CircularMenuButton), matching: find.byType(SizedBox)).first,
    );
    expect(circle, const Size.square(48));
  });

  testWidgets('a loading button shows a spinner and keeps its icon', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: CircularMenuButton(label: 'Edit', isLoading: true, child: Icon(PrismIcons.edit)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(PrismSpinner), findsOneWidget);
    expect(find.byIcon(PrismIcons.edit), findsOneWidget);
  });

  testWidgets('a flat button takes a tap on its padding, not only on the glyph', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Center(
          child: FlatMenuButtons(
            child: CircularMenuButton(
              label: 'Share',
              isLoading: false,
              onTap: () => taps++,
              child: const Icon(Icons.share, size: 20),
            ),
          ),
        ),
      ),
    );
    final Offset centre = tester.getCenter(find.byType(CircularMenuButton));
    // The bare look of the glass bar is the current app's: a 20 point icon with 17 points around it.
    expect(tester.getSize(find.byType(CircularMenuButton)), const Size.square(54));

    await tester.tapAt(centre + const Offset(14, 0));
    await tester.tapAt(centre + const Offset(0, -14));
    expect(taps, 2);

    await tester.tapAt(centre + const Offset(40, 0));
    expect(taps, 2);
  });

  testWidgets('a flat button draws a 20 point icon in the theme ink, with no circle', (tester) async {
    final ThemeData theme = ThemeData(
      colorScheme: const ColorScheme.dark().copyWith(secondary: const Color(0xFFABCDEF)),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        theme: theme,
        home: const Center(
          child: FlatMenuButtons(
            child: CircularMenuButton(label: 'Edit', isLoading: false, child: Icon(PrismIcons.edit)),
          ),
        ),
      ),
    );

    final IconThemeData icon = IconTheme.of(tester.element(find.byIcon(PrismIcons.edit)));
    expect(icon.size, 20);
    expect(icon.color, const Color(0xFFABCDEF));
    expect(
      find.descendant(
        of: find.byType(CircularMenuButton),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle,
        ),
      ),
      findsNothing,
    );
  });

  testWidgets('a flat priced button keeps its cost badge inside bounds in both LTR and RTL', (tester) async {
    for (final TextDirection direction in TextDirection.values) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Directionality(
            textDirection: direction,
            child: const Center(
              child: FlatMenuButtons(
                iconSize: 24,
                padding: EdgeInsets.all(13),
                costBeside: true,
                child: CircularMenuButton(label: 'Edit', cost: 25, isLoading: false, child: Icon(PrismIcons.edit)),
              ),
            ),
          ),
        ),
      );

      final Rect buttonRect = tester.getRect(find.byType(CircularMenuButton));
      final Rect iconRect = tester.getRect(find.byIcon(PrismIcons.edit));
      final Rect costRect = tester.getRect(find.text('25'));
      expect(costRect.left, greaterThanOrEqualTo(buttonRect.left), reason: '$direction left');
      expect(costRect.right, lessThanOrEqualTo(buttonRect.right), reason: '$direction right');
      if (direction == TextDirection.ltr) {
        expect(costRect.left, greaterThan(iconRect.right), reason: 'LTR trailing');
      } else {
        expect(costRect.right, lessThan(iconRect.left), reason: 'RTL trailing');
      }
    }
  });
}
