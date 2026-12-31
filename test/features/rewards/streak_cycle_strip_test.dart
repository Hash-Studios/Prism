import 'package:Prism/features/rewards/views/widgets/streak_cycle_strip.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_design/prism_design.dart';

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  theme: theme,
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(20), child: child),
  ),
);

void main() {
  for (final ThemeData theme in <ThemeData>[kLightTheme, kDarkTheme]) {
    testWidgets('strip fills done days with onPrimary ticks and marks today (${theme.brightness.name})', (
      tester,
    ) async {
      await tester.pumpWidget(_app(theme, const StreakCycleStrip(cycleDay: 2, todayDay: 3)));
      await tester.pump(const Duration(seconds: 1));
      final ColorScheme cs = theme.colorScheme;
      final Iterable<Icon> ticks = tester.widgetList<Icon>(find.byIcon(PrismIcons.check));
      expect(ticks.length, 2);
      for (final Icon tick in ticks) {
        expect(tick.color, cs.onPrimary);
      }
      final Container firstDay = tester.widget<Container>(
        find.ancestor(of: find.byIcon(PrismIcons.check).first, matching: find.byType(Container)).first,
      );
      expect((firstDay.decoration! as BoxDecoration).color, cs.primary);
      expect(find.text('Day 3'), findsOneWidget);
      expect(find.text(AppLocalizationsEn().economyCoinsEarned(8)), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('strip can hide rewards and plays again when the day changes', (tester) async {
    await tester.pumpWidget(_app(kDarkTheme, const StreakCycleStrip(cycleDay: 1, showRewards: false)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('+5'), findsNothing);
    expect(find.byIcon(PrismIcons.check), findsOneWidget);

    await tester.pumpWidget(_app(kDarkTheme, const StreakCycleStrip(cycleDay: 2, showRewards: false)));
    await tester.pump(const Duration(milliseconds: 20));
    final Opacity fading = tester.widget<Opacity>(
      find.ancestor(of: find.byIcon(PrismIcons.check).first, matching: find.byType(Opacity)).first,
    );
    expect(fading.opacity, lessThan(1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(PrismIcons.check), findsNWidgets(2));
  });

  testWidgets('strip labels the real streak week after day 7', (tester) async {
    await tester.pumpWidget(_app(kDarkTheme, const StreakCycleStrip(cycleDay: 6, streakCount: 13, showRewards: false)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Day 1'), findsNothing);
    for (int day = 8; day <= 14; day++) {
      expect(find.text('Day $day'), findsOneWidget);
    }
    expect(find.byIcon(PrismIcons.check), findsNWidgets(6));
    expect(find.byIcon(PrismIcons.cardGiftcard), findsOneWidget);
  });

  testWidgets('strip is full on the first frame unless animateIn is set', (tester) async {
    await tester.pumpWidget(_app(kDarkTheme, const StreakCycleStrip(cycleDay: 2, showRewards: false)));
    expect(find.byIcon(PrismIcons.check), findsNWidgets(2));
    final Opacity cell = tester.widget<Opacity>(
      find.ancestor(of: find.byIcon(PrismIcons.check).first, matching: find.byType(Opacity)).first,
    );
    expect(cell.opacity, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(kDarkTheme, const StreakCycleStrip(cycleDay: 2, showRewards: false, animateIn: true)));
    await tester.pump(const Duration(milliseconds: 20));
    final Opacity filling = tester.widget<Opacity>(
      find.ancestor(of: find.byIcon(PrismIcons.check).first, matching: find.byType(Opacity)).first,
    );
    expect(filling.opacity, lessThan(1));
  });
}
