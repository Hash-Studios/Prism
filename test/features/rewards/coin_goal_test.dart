import 'package:Prism/features/rewards/domain/coin_goal.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CoinGoal? goal({int balance = 0, int price = 10, int free = 0, bool pro = false}) =>
      CoinGoal.of(balance: balance, price: price, freeSavesLeft: free, isPro: pro);

  test('counts the coins missing for the next wallpaper', () {
    final CoinGoal? next = goal(balance: 3);
    expect(next, isA<NextWallpaper>().having((g) => g.missing, 'missing', 7).having((g) => g.progress, 'progress', .3));
    expect(goal(), isA<NextWallpaper>().having((g) => g.missing, 'missing', 10));
  });

  test('says how many wallpapers the balance pays for', () {
    expect(goal(balance: 10), isA<CanAfford>().having((g) => g.wallpapers, 'wallpapers', 1));
    expect(goal(balance: 39), isA<CanAfford>().having((g) => g.wallpapers, 'wallpapers', 3));
  });

  test('never asks for coins while free saves are left', () {
    expect(goal(free: 2), isA<FreeSaves>().having((g) => g.left, 'left', 2).having((g) => g.price, 'price', 10));
    expect(goal(balance: 50, free: 1), isA<FreeSaves>());
  });

  test('has no goal when a wallpaper costs nothing', () {
    expect(goal(pro: true), isNull);
    expect(goal(price: 0), isNull);
  });

  test('a debt comes first, also for Pro and with free saves left', () {
    for (final CoinGoal? debt in <CoinGoal?>[goal(balance: -20), goal(balance: -20, pro: true, free: 3)]) {
      expect(debt, isA<CoinDebt>().having((g) => g.coins, 'coins', 20));
    }
  });

  test('German and Hindi Rewards strings match their catalog coin wording', () async {
    final AppLocalizations de = await loadAppLocalizations(const Locale('de'));
    expect(de.economyGoalNextWallpaper(1), contains('1 Coin'));
    expect(de.economyGoalNextWallpaper(7), contains('7 Coins'));
    expect(de.economyGoalFreeSaves(2, 10), contains('10 Coins'));
    expect(de.economyRefundDebt(20), contains('20 Coins'));
    expect(de.economyMoreRewards, contains(de.economyCoinHistoryTitle));

    final AppLocalizations hi = await loadAppLocalizations(const Locale('hi'));
    expect(hi.economyMoreRewards, contains(hi.economyCoinHistoryTitle));
  });

  test('daily free save strings across all locales have no em dashes and valid grammar', () async {
    const List<Locale> locales = <Locale>[
      Locale('en'),
      Locale('de'),
      Locale('es'),
      Locale('hi'),
      Locale('id'),
      Locale('pt'),
      Locale('pt', 'BR'),
    ];
    for (final Locale locale in locales) {
      final AppLocalizations l10n = await loadAppLocalizations(locale);
      for (final String text in <String>[
        l10n.economyDailySaveLeft,
        l10n.economyGoalDailySave(10),
        l10n.economyDailySaveTomorrow,
        l10n.economyDownloadsDailyInfo,
      ]) {
        expect(text, isNotEmpty, reason: 'empty string for $locale');
        expect(text, isNot(contains('—')), reason: 'em dash in $locale: $text');
      }
    }
    final AppLocalizations de = await loadAppLocalizations(const Locale('de'));
    expect(de.economyGoalDailySave(10), isNot(contains(', und')));
    final AppLocalizations es = await loadAppLocalizations(const Locale('es'));
    expect(es.economyGoalDailySave(10), isNot(contains(', y')));
    final AppLocalizations pt = await loadAppLocalizations(const Locale('pt'));
    expect(pt.economyGoalDailySave(10), isNot(contains(', e')));
    final AppLocalizations hi = await loadAppLocalizations(const Locale('hi'));
    expect(hi.economyDownloadsDailyInfo, isNot(contains('सेव करें')));
    expect(hi.economyDailySaveTomorrow, startsWith('आप '));
  });
}
