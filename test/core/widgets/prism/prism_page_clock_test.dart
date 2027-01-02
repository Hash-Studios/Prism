import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final Brightness theme in Brightness.values) {
    testWidgets('a ${theme.name} page takes the clock back from an image page', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: theme),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AnnotatedRegion<SystemUiOverlayStyle>(
            // The opposite of what the page needs, as an image page would leave it.
            value: SystemUiOverlayStyle.light,
            child: PrismPage(title: 'Page', showBack: false, body: SizedBox.expand()),
          ),
        ),
      );
      final Brightness icons = theme == Brightness.light ? Brightness.dark : Brightness.light;
      expect(SystemChrome.latestStyle?.statusBarIconBrightness, icons);
      expect(SystemChrome.latestStyle?.systemNavigationBarIconBrightness, icons);
    });
  }
}
