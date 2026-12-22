import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/ads/views/widgets/coin_gate_sheet.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_coin_gate_port.dart';
import '../../../support/profile_user_fixture.dart';

const CoinGateTags _tags = CoinGateTags(spend: 'x.spend', ad: 'x.ad', insufficient: 'x.low');

class _FakeCoinPackGateway implements CoinPackGateway {
  @override
  Future<List<CoinPack>> loadPacks() async => const <CoinPack>[];

  @override
  Future<CoinPackPurchaseResult> buy(CoinPack pack, {VoidCallback? onVerifying}) async => const CoinPackCancelled();
}

void main() {
  late FakeAppAnalytics analytics;
  late FakeCoinGatePort port;

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    port = FakeCoinGatePort(balance: 10);
  });

  tearDown(AnalyticsRuntime.reset);

  test('tracks CoinGateChoiceEvent and AdDailyCapHitEvent when adsRemaining is zero', () async {
    port.balance = 1;
    port.adsRemaining = 0;

    final CoinGateResult result = await CoinGate(port).run(
      CoinGateSpec(
        action: CoinSpendAction.premiumFilter,
        tags: _tags,
        upsellSource: 'upsell',
        upgradeSource: 'upgrade',
        isMounted: () => true,
        perform: () async => true,
        choose: (_) async => CoinGateChoice.cancel,
        precheckBalance: true,
      ),
    );

    expect(result, CoinGateResult.cancelled);
    expect(analytics.events.whereType<AdDailyCapHitEvent>(), hasLength(1));
    final CoinGateChoiceEvent choiceEvent = analytics.events.whereType<CoinGateChoiceEvent>().single;
    expect(choiceEvent.action, CoinSpendAction.premiumFilter);
    expect(choiceEvent.phase, 'insufficient');
    expect(choiceEvent.choice, CoinGateChoiceValue.cancel);
    expect(choiceEvent.canWatchAd, isFalse);
    expect(choiceEvent.adsRemaining, 0);
  });

  test('tracks CoinGateRefundResultEvent on failedRefunded and failedNotRefunded', () async {
    final CoinGateResult refunded = await CoinGate(port).run(
      CoinGateSpec(
        action: CoinSpendAction.premiumFilter,
        tags: _tags,
        upsellSource: 'upsell',
        upgradeSource: 'upgrade',
        isMounted: () => true,
        perform: () async => false,
        choose: (_) async => CoinGateChoice.cancel,
      ),
    );

    expect(refunded, CoinGateResult.failedRefunded);
    final CoinGateRefundResultEvent refundedEvent = analytics.events.whereType<CoinGateRefundResultEvent>().single;
    expect(refundedEvent.result, 'failed_refunded');
    expect(refundedEvent.action, CoinSpendAction.premiumFilter);

    analytics.events.clear();
    port.refundApplies = false;

    final CoinGateResult notRefunded = await CoinGate(port).run(
      CoinGateSpec(
        action: CoinSpendAction.premiumFilter,
        tags: _tags,
        upsellSource: 'upsell',
        upgradeSource: 'upgrade',
        isMounted: () => true,
        perform: () async => false,
        choose: (_) async => CoinGateChoice.cancel,
      ),
    );

    expect(notRefunded, CoinGateResult.failedNotRefunded);
    final CoinGateRefundResultEvent notRefundedEvent = analytics.events.whereType<CoinGateRefundResultEvent>().single;
    expect(notRefundedEvent.result, 'failed_not_refunded');
    expect(notRefundedEvent.reason, 'refused');
  });

  test('resolvePrompt overrides logged cost and balance on CoinGateShownEvent and CoinGateChoiceEvent', () async {
    port.balance = 5;

    final CoinGateResult result = await CoinGate(port).run(
      CoinGateSpec(
        action: CoinSpendAction.wallpaperDownload,
        tags: _tags,
        upsellSource: 'upsell',
        upgradeSource: 'upgrade',
        isMounted: () => true,
        perform: () async => true,
        precheckBalance: true,
        resolvePrompt: (CoinGatePrompt prompt) => CoinGatePrompt(
          phase: prompt.phase,
          cost: 25,
          balance: 12,
          adsAllowed: prompt.adsAllowed,
          adsRemaining: prompt.adsRemaining,
        ),
        choose: (_) async => CoinGateChoice.cancel,
      ),
    );

    expect(result, CoinGateResult.cancelled);
    final CoinGateShownEvent shown = analytics.events.whereType<CoinGateShownEvent>().single;
    final CoinGateChoiceEvent choice = analytics.events.whereType<CoinGateChoiceEvent>().single;
    expect(shown.cost, 25);
    expect(shown.balance, 12);
    expect(choice.cost, 25);
    expect(choice.balance, 12);
    expect(choice.missing, 13);
  });

  testWidgets('tapping Get coins in CoinGate emits exactly one get_coins choice and zero cancel', (tester) async {
    final bool? previousFlag = CoinPacksFlag.debugOverride;
    final CoinPackGateway Function() previousFactory = coinPackGatewayFactory;
    final int previousBalance = CoinsService.instance.balanceNotifier.value;
    CoinPacksFlag.debugOverride = true;
    coinPackGatewayFactory = _FakeCoinPackGateway.new;
    CoinsService.instance.balanceNotifier.value = 1;
    port.balance = 1;
    addTearDown(() {
      CoinPacksFlag.debugOverride = previousFlag;
      coinPackGatewayFactory = previousFactory;
      CoinsService.instance.balanceNotifier.value = previousBalance;
    });

    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) {
            hostContext = context;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    final Future<CoinGateResult> runFuture = CoinGate(port).run(
      CoinGateSpec(
        action: CoinSpendAction.premiumFilter,
        tags: _tags,
        upsellSource: 'upsell',
        upgradeSource: 'upgrade',
        isMounted: () => hostContext.mounted,
        perform: () async => true,
        precheckBalance: true,
        choose: (CoinGatePrompt prompt) async {
          bool tappedGetCoins = false;
          final CoinGateChoice? choice = await showCoinGateSheet<CoinGateChoice>(
            hostContext,
            title: 'Need coins',
            cost: prompt.cost,
            action: CoinSpendAction.premiumFilter,
            sourceTag: _tags.insufficient,
            onGetCoins: () => tappedGetCoins = true,
            message: (int missing) => 'Missing $missing',
            options: const <CoinGateOption<CoinGateChoice>>[
              CoinGateOption<CoinGateChoice>(label: 'Upgrade', value: CoinGateChoice.upgrade),
            ],
          );
          return tappedGetCoins ? CoinGateChoice.getCoins : (choice ?? CoinGateChoice.cancel);
        },
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final Finder getCoinsButton = find.text(AppLocalizationsEn().economyGetCoins);
    expect(getCoinsButton, findsOneWidget);
    await tester.tap(getCoinsButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await runFuture, CoinGateResult.cancelled);
    final List<CoinGateChoiceEvent> choices = analytics.events.whereType<CoinGateChoiceEvent>().toList();
    expect(choices, hasLength(1));
    expect(choices.single.choice, CoinGateChoiceValue.getCoins);
    expect(choices.single.action, CoinSpendAction.premiumFilter);
    expect(choices.where((CoinGateChoiceEvent e) => e.choice == CoinGateChoiceValue.cancel), isEmpty);
  });

  testWidgets('standalone showCoinGateSheet without action skips logging instead of blaming wallpaperDownload', (
    tester,
  ) async {
    final bool? previousFlag = CoinPacksFlag.debugOverride;
    final CoinPackGateway Function() previousFactory = coinPackGatewayFactory;
    final int previousBalance = CoinsService.instance.balanceNotifier.value;
    CoinPacksFlag.debugOverride = true;
    coinPackGatewayFactory = _FakeCoinPackGateway.new;
    CoinsService.instance.balanceNotifier.value = 0;
    app_state.prismUser = profileUser(id: 'u1');
    addTearDown(() {
      CoinPacksFlag.debugOverride = previousFlag;
      coinPackGatewayFactory = previousFactory;
      CoinsService.instance.balanceNotifier.value = previousBalance;
      app_state.prismUser = app_constants.createGuestPrismUser();
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: TextButton(
              onPressed: () => showCoinGateSheet<void>(
                context,
                title: 'Need coins',
                cost: 10,
                message: (int missing) => 'Missing $missing',
                options: const <CoinGateOption<void>>[],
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

    await tester.tap(find.text(AppLocalizationsEn().economyGetCoins));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(analytics.events.whereType<CoinGateChoiceEvent>(), isEmpty);
  });
}
