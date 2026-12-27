import 'package:Prism/core/router/not_found_page.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('not found page explains the problem and offers wallpapers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: NotFoundPage(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.descendant(of: find.byType(GlintState), matching: find.text('This link does not work')),
      findsOneWidget,
    );
    expect(find.text('It may have expired or been removed.'), findsOneWidget);
    expect(find.text('Browse wallpapers'), findsOneWidget);
  });
}
