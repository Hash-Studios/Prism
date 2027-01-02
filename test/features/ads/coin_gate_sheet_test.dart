import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/ads/views/widgets/coin_gate_sheet.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/app_fonts.dart';

void main() {
  setUpAll(loadAppFontsForTest);

  testWidgets('coin gate preserves its shape and returns the chosen option', (tester) async {
    String? answer;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                answer = await showCoinGateSheet<String>(
                  context,
                  title: 'Download',
                  cost: 0,
                  message: (_) => 'Choose an option',
                  options: const [CoinGateOption(label: 'Continue', value: 'download')],
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(PrismSheetBody), findsOneWidget);
    expect(find.text('You have 0 coins'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(answer, 'download');
  });

  testWidgets('coin gate scrolls at 320px width and 1.3 text scale in light and dark themes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for (final ThemeData theme in <ThemeData>[kLightTheme3, kDarkTheme8]) {
      String? answer;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          theme: theme,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => answer = await showCoinGateSheet<String>(
                  context,
                  title: 'Download wallpaper',
                  cost: 20,
                  message: (_) => 'Choose one of these options to keep going with your download.',
                  options: const [
                    CoinGateOption(label: 'Watch an ad to continue', value: 'watch'),
                    CoinGateOption(label: 'Cancel and return', value: 'cancel', outlined: true),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.text('Download wallpaper'), findsOneWidget);
      expect(find.text('Watch an ad to continue'), findsOneWidget);
      final Color messageColor = tester
          .renderObject<RenderParagraph>(find.text('Choose one of these options to keep going with your download.'))
          .text
          .style!
          .color!;
      expect(_contrastRatio(messageColor, theme.colorScheme.surfaceContainerLow), greaterThanOrEqualTo(3));
      await tester.ensureVisible(find.text('Cancel and return'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel and return'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(answer, 'cancel');
    }
  });

  testWidgets('option labels stay visible against their theme backgrounds', (tester) async {
    for (final ThemeData theme in <ThemeData>[kLightTheme3, kDarkTheme8]) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          theme: theme,
          themeAnimationDuration: Duration.zero,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCoinGateSheet<void>(
                  context,
                  title: 'Download',
                  cost: 0,
                  message: (_) => 'Choose an option',
                  options: const [
                    CoinGateOption(label: 'Continue', value: null),
                    CoinGateOption(label: 'Cancel', value: null, outlined: true),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final Color filledForeground = tester.renderObject<RenderParagraph>(find.text('Continue')).text.style!.color!;
      final Color outlinedForeground = tester.renderObject<RenderParagraph>(find.text('Cancel')).text.style!.color!;
      expect(_contrastRatio(filledForeground, theme.colorScheme.primary), greaterThanOrEqualTo(3));
      expect(_contrastRatio(outlinedForeground, theme.colorScheme.surfaceContainerLow), greaterThanOrEqualTo(3));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }
  });
  testWidgets('the first option is the accent button and the others are tonal', (tester) async {
    CoinsService.instance.balanceNotifier.value = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        theme: kLightTheme3,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCoinGateSheet<String>(
                context,
                title: 'Download',
                cost: 20,
                message: (missing) => 'You need $missing more coins.',
                options: const [
                  CoinGateOption(label: 'Watch an ad', value: 'watch'),
                  CoinGateOption(label: 'Upgrade to Pro', value: 'pro', outlined: true),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    PrismButtonVariant variantOf(String label) =>
        tester.widget<PrismButton>(find.widgetWithText(PrismButton, label)).variant;
    expect(variantOf('Watch an ad'), PrismButtonVariant.primary);
    expect(variantOf('Upgrade to Pro'), PrismButtonVariant.tonal);
    expect(variantOf(AppLocalizationsEn().economyGetCoins), PrismButtonVariant.ghost);
    expect(find.text('20'), findsOneWidget, reason: 'the cost is shown as a number');
    expect(find.byType(Glint), findsOneWidget);
  });

  for (final (int? days, String label) in <(int?, String)>[(7, 'Try Pro free for 7 days'), (null, 'Upgrade to Pro')]) {
    testWidgets('the Pro option reads "$label" with ${days ?? 'no'} free days', (tester) async {
      PaywallOrchestrator.instance.trialDaysOverride = () async => days;
      addTearDown(() => PaywallOrchestrator.instance.trialDaysOverride = null);
      CoinGateChoice? answer;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => answer = await showCoinGateSheet<CoinGateChoice>(
                  context,
                  title: 'Download',
                  cost: 20,
                  message: (missing) => 'You need $missing more coins.',
                  options: const [
                    CoinGateOption(label: 'Watch an ad', value: CoinGateChoice.watchAd),
                    CoinGateOption(label: 'Upgrade to Pro', value: CoinGateChoice.upgrade, outlined: true),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      // The mascot moves without an end, so the sheet never settles.
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Watch an ad'), findsOneWidget);
      expect(find.text('Upgrade to Pro'), days == null ? findsOneWidget : findsNothing);
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(answer, CoinGateChoice.upgrade);
    });
  }

  testWidgets('the trial Pro label fits without truncation at 320px and large text in every locale', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    PaywallOrchestrator.instance.trialDaysOverride = () async => 7;
    addTearDown(() => PaywallOrchestrator.instance.trialDaysOverride = null);

    for (final Locale locale in AppLocalizations.supportedLocales) {
      CoinGateChoice? answer;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => answer = await showCoinGateSheet<CoinGateChoice>(
                  context,
                  title: context.l10n.economyNotEnoughCoins,
                  cost: 20,
                  message: (missing) => 'Need $missing coins.',
                  options: [
                    CoinGateOption(label: context.l10n.economyWatchVideo, value: CoinGateChoice.watchAd),
                    CoinGateOption(
                      label: context.l10n.economyUpgradeToPro,
                      value: CoinGateChoice.upgrade,
                      outlined: true,
                    ),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull, reason: 'locale $locale should not overflow');
      final AppLocalizations l10n = lookupAppLocalizations(locale);
      final String label = l10n.economyTryProFree(7);
      final Finder buttonText = find.text(label);
      expect(buttonText, findsOneWidget, reason: 'locale $locale should show trial label');
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(buttonText);
      expect(paragraph.didExceedMaxLines, isFalse, reason: 'locale $locale truncated "$label"');
      await tester.ensureVisible(buttonText);
      await tester.pump();
      await tester.tap(buttonText);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(answer, CoinGateChoice.upgrade);
    }
  });

  testWidgets('a late trial lookup updates the button semantics and keeps returning upgrade', (tester) async {
    final Completer<int?> lookup = Completer<int?>();
    PaywallOrchestrator.instance.trialDaysOverride = () => lookup.future;
    addTearDown(() => PaywallOrchestrator.instance.trialDaysOverride = null);
    final SemanticsHandle semantics = tester.ensureSemantics();
    try {
      CoinGateChoice? answer;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => answer = await showCoinGateSheet<CoinGateChoice>(
                  context,
                  title: 'Download',
                  cost: 20,
                  message: (missing) => 'You need $missing more coins.',
                  options: const [
                    CoinGateOption(label: 'Watch an ad', value: CoinGateChoice.watchAd),
                    CoinGateOption(label: 'Upgrade to Pro', value: CoinGateChoice.upgrade, outlined: true),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.bySemanticsLabel('Upgrade to Pro'), findsOneWidget);
      lookup.complete(7);
      await tester.pump();
      expect(find.bySemanticsLabel('Try Pro free for 7 days'), findsOneWidget);
      await tester.tap(find.text('Try Pro free for 7 days'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(answer, CoinGateChoice.upgrade);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a balance below zero says that a refund caused it', (tester) async {
    CoinsService.instance.balanceNotifier.value = -20;
    addTearDown(() => CoinsService.instance.balanceNotifier.value = 0);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCoinGateSheet<void>(
                context,
                title: 'Download',
                cost: 10,
                message: (missing) => 'You need $missing more coins.',
                options: const [],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('You need 30 more coins.'), findsOneWidget);
    expect(find.textContaining(AppLocalizationsEn().economyRefundDebt(20)), findsOneWidget);
  });
}

double _contrastRatio(Color foreground, Color background) {
  final Color composited = Color.alphaBlend(foreground, background);
  final double foregroundLuminance = composited.computeLuminance();
  final double backgroundLuminance = background.computeLuminance();
  final double lighter = foregroundLuminance > backgroundLuminance ? foregroundLuminance : backgroundLuminance;
  final double darker = foregroundLuminance > backgroundLuminance ? backgroundLuminance : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
