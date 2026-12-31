import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

const int _violet = 0xFF7C4DFF;

PrismThemeOption _option(List<PrismThemeOption> options, String label) =>
    options.firstWhere((PrismThemeOption option) => prismThemeDisplayName(option, AppLocalizationsEn()) == label);

Future<void> _pump(WidgetTester tester, ThemeData theme, {required bool selected, Widget? chip}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,

      theme: theme,
      home: Scaffold(
        backgroundColor: theme.primaryColor,
        body: Center(
          child: chip ?? ChoiceChip(label: const Text('Latest'), selected: selected, onSelected: (_) {}),
        ),
      ),
    ),
  );
}

ShapeDecoration _surface(WidgetTester tester) {
  final Ink ink = tester.widget<Ink>(find.descendant(of: find.byType(RawChip), matching: find.byType(Ink)));
  return ink.decoration! as ShapeDecoration;
}

Color _labelColor(WidgetTester tester) {
  final RichText label = tester.widget<RichText>(
    find.descendant(of: find.byType(RawChip), matching: find.byType(RichText)),
  );
  return label.text.style!.color!;
}

void main() {
  final Map<String, ThemeData> themes = <String, ThemeData>{
    'Frost White': withPrismAccent(_option(prismLightThemes, 'Frost White').theme, prismDefaultAccentValue),
    'Frost White with a violet accent': withPrismAccent(_option(prismLightThemes, 'Frost White').theme, _violet),
    'AMOLED': withPrismAccent(_option(prismDarkThemes, 'AMOLED').theme, 0xFFFFFFFF),
    'AMOLED with a violet accent': withPrismAccent(_option(prismDarkThemes, 'AMOLED').theme, _violet),
  };

  for (final MapEntry<String, ThemeData> entry in themes.entries) {
    final ThemeData theme = entry.value;
    final ColorScheme scheme = theme.colorScheme;

    group(entry.key, () {
      testWidgets('a selected chip is filled with primaryContainer and labelled onPrimaryContainer', (tester) async {
        await _pump(tester, theme, selected: true);

        final ShapeDecoration surface = _surface(tester);
        expect(surface.shape, isA<RoundedRectangleBorder>());
        expect((surface.shape as RoundedRectangleBorder).borderRadius, BorderRadius.circular(PrismRadius.chip));
        expect(surface.color, scheme.primaryContainer);
        expect(_labelColor(tester), scheme.onPrimaryContainer);
      });

      testWidgets('an unselected chip is outlined with a transparent fill and its label is the theme foreground', (
        tester,
      ) async {
        await _pump(tester, theme, selected: false);

        final ShapeDecoration surface = _surface(tester);
        expect(surface.shape, isA<RoundedRectangleBorder>());
        final RoundedRectangleBorder border = surface.shape as RoundedRectangleBorder;
        expect(border.borderRadius, BorderRadius.circular(PrismRadius.chip));
        expect(border.side.color, scheme.outline);
        expect(surface.color, Colors.transparent);
        expect(_labelColor(tester), scheme.secondary);
      });

      testWidgets('selecting a chip does not change its width, because there is no checkmark', (tester) async {
        await _pump(tester, theme, selected: false);
        final Size unselected = tester.getSize(find.byType(ChoiceChip));
        await _pump(tester, theme, selected: true);
        await tester.pumpAndSettle();
        final Size selected = tester.getSize(find.byType(ChoiceChip));

        expect(selected, unselected);
      });

      testWidgets('a filter chip looks the same as a choice chip', (tester) async {
        await _pump(
          tester,
          theme,
          selected: true,
          chip: FilterChip(label: const Text('Latest'), selected: true, onSelected: (_) {}),
        );

        expect(_surface(tester).color, scheme.primaryContainer);
        expect(_labelColor(tester), scheme.onPrimaryContainer);
      });

      testWidgets('a chip is 36 px tall inside a 48 px tap target', (tester) async {
        await _pump(tester, theme, selected: false);

        expect(tester.getSize(find.byType(ChoiceChip)).height, 48);
        expect(
          tester.getSize(find.descendant(of: find.byType(RawChip), matching: find.byType(Ink))).height,
          PrismSize.chip,
        );
      });
    });
  }

  testWidgets('a new accent changes the selected chip fill', (tester) async {
    final ThemeData pink = themes['Frost White']!;
    final ThemeData violet = themes['Frost White with a violet accent']!;

    await _pump(tester, pink, selected: true);
    final Color pinkFill = _surface(tester).color!;
    await _pump(tester, violet, selected: true);
    await tester.pumpAndSettle();

    expect(pinkFill, pink.colorScheme.primaryContainer);
    expect(_surface(tester).color, violet.colorScheme.primaryContainer);
  });

  testWidgets('a disabled chip has the rest fill and a label at half strength', (tester) async {
    final ThemeData theme = themes['Frost White']!;
    await _pump(tester, theme, selected: false, chip: const ChoiceChip(label: Text('Latest'), selected: false));

    expect(_surface(tester).color, theme.colorScheme.secondary.withValues(alpha: 0.08));
    expect(_labelColor(tester), theme.colorScheme.secondary.withValues(alpha: 0.5));
  });

  testWidgets('an avatar gets a 24 px wide box, so the icon keeps clear of the rounded end', (tester) async {
    final ThemeData theme = themes['Frost White']!;
    await _pump(tester, theme, selected: false, chip: const ActionChip(label: Text('Latest')));
    final double plain = tester.getSize(find.byType(ActionChip)).width;
    await _pump(
      tester,
      theme,
      selected: false,
      chip: const ActionChip(avatar: Icon(PrismIcons.history), label: Text('Latest')),
    );
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(ActionChip)).width - plain, 24);
    expect(tester.getSize(find.byIcon(PrismIcons.history)), const Size(16, 16));
  });

  group('readable ink', () {
    // The redesign colour scheme already gives every theme a foreground that clears 4.5:1, so the ink is the
    // foreground itself.
    for (final String label in <String>['Rose', 'Cotton Blue', 'Coffee', 'Frost White', 'AMOLED']) {
      test('$label: the ink is the theme foreground and reads on the page', () {
        final PrismThemeOption option = <PrismThemeOption>[
          ...prismLightThemes,
          ...prismDarkThemes,
        ].firstWhere((PrismThemeOption o) => prismThemeDisplayName(o, AppLocalizationsEn()) == label);
        final ThemeData theme = withPrismAccent(option.theme, option.defaultAccentValue);

        expect(prismReadableInk(theme).toARGB32(), theme.colorScheme.secondary.toARGB32());
        expect(contrastRatio(prismReadableInk(theme), theme.primaryColor), greaterThanOrEqualTo(4.5));
      });
    }
  });

  testWidgets('a selected InputChip delete icon uses onPrimaryContainer on a Material You primaryContainer fill', (
    tester,
  ) async {
    final ColorScheme materialYou = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1A56DB),
    ).copyWith(primaryContainer: const Color(0xFF004A77), onPrimaryContainer: const Color(0xFFC2E7FF));
    final ThemeData theme = prismMaterialYouTheme(materialYou);

    await _pump(
      tester,
      theme,
      selected: true,
      chip: InputChip(label: const Text('Latest'), selected: true, onSelected: (_) {}, onDeleted: () {}),
    );

    final IconThemeData deleteIconTheme = IconTheme.of(tester.element(find.byIcon(Icons.clear)));
    expect(deleteIconTheme.color, materialYou.onPrimaryContainer);
    expect(contrastRatio(deleteIconTheme.color!, _surface(tester).color!), greaterThanOrEqualTo(4.5));
  });

  for (final PrismThemeOption option in <PrismThemeOption>[...prismLightThemes, ...prismDarkThemes]) {
    testWidgets(
      '${prismThemeDisplayName(option, AppLocalizationsEn())}: chip labels read on their fills at the default accent',
      (tester) async {
        final ThemeData theme = withPrismAccent(option.theme, option.defaultAccentValue);

        await _pump(tester, theme, selected: false);
        final Color restFill = Color.alphaBlend(_surface(tester).color!, theme.primaryColor);
        expect(contrastRatio(_labelColor(tester), restFill), greaterThanOrEqualTo(4.5), reason: 'unselected');

        await _pump(tester, theme, selected: true);
        await tester.pumpAndSettle();
        expect(
          contrastRatio(_labelColor(tester), _surface(tester).color!),
          greaterThanOrEqualTo(4.5),
          reason: 'selected',
        );
      },
    );
  }
}
