import 'dart:io';

import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/features/library/views/widgets/offline_chip.dart';
import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prism_design/prism_design.dart';

import '../support/fake_connectivity_service.dart';

void main() {
  Future<void> pumpChip(WidgetTester tester, FakeConnectivityService service) async {
    addTearDown(service.controller.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(body: OfflineChip(connectivity: service)),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows nothing while online', (tester) async {
    await pumpChip(tester, FakeConnectivityService());

    expect(find.text('Offline'), findsNothing);
  });

  testWidgets('shows Offline when the connection drops and hides it when it returns', (tester) async {
    final FakeConnectivityService service = FakeConnectivityService();
    await pumpChip(tester, service);

    service.controller.add(false);
    await tester.pump();
    await tester.pump();
    expect(find.text('Offline'), findsOneWidget);

    service.controller.add(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('Offline'), findsNothing);
  });

  testWidgets('is a 36 px outlined chip with the app chip theme colours', (tester) async {
    final PrismThemeOption frost = prismLightThemes.first;
    final ThemeData theme = withPrismAccent(frost.theme, frost.defaultAccentValue);
    final FakeConnectivityService service = FakeConnectivityService(online: false);
    addTearDown(service.controller.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        theme: theme,
        home: Scaffold(
          body: Center(child: OfflineChip(connectivity: service)),
        ),
      ),
    );
    await tester.pump();

    final Ink ink = tester.widget<Ink>(find.descendant(of: find.byType(Chip), matching: find.byType(Ink)));
    final ShapeDecoration decoration = ink.decoration! as ShapeDecoration;
    final Color label = tester
        .widget<RichText>(find.descendant(of: find.text('Offline'), matching: find.byType(RichText)))
        .text
        .style!
        .color!;

    final RoundedRectangleBorder shape = decoration.shape as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(PrismRadius.chip));
    expect(shape.side.color, theme.colorScheme.outline);
    expect(decoration.color, Colors.transparent);
    expect(label, prismReadableInk(theme));
    expect(tester.getSize(find.descendant(of: find.byType(Chip), matching: find.byType(Ink))).height, PrismSize.chip);
  });

  testWidgets('shows Offline at once when the first check finds no connection', (tester) async {
    await pumpChip(tester, FakeConnectivityService(online: false));

    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('deduplicates initial listen and hasConnection into a single probe with InternetConnectivityService', (
    tester,
  ) async {
    int probeCount = 0;
    bool online = true;
    final InternetConnectivityService service = InternetConnectivityService.forTesting(
      observeLifecycle: false,
      httpClient: MockClient((http.Request _) async {
        probeCount++;
        if (online) return http.Response('', 200);
        throw const SocketException('offline');
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: OfflineChip(connectivity: service)),
      ),
    );
    await tester.pump();

    expect(probeCount, 1);
    expect(find.text('Offline'), findsNothing);

    online = false;
    service.reportOffline();
    await tester.pump();
    await tester.pump();
    expect(find.text('Offline'), findsOneWidget);
  });
}
