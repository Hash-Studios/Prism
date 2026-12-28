import 'dart:convert';

import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_row.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_activity_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_collection_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_cover_art.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_earn_section.dart';
import 'package:Prism/features/rewards/views/widgets/rewards_spend_section.dart';
import 'package:Prism/features/streak/bloc/streak_shop_bloc.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/favourite_test_scope.dart';

class _MockShopBloc extends MockBloc<StreakShopEvent, StreakShopState> implements StreakShopBloc {}

class _FailNextCoinsTestFirestore extends CoinsTestFirestore {
  bool failNextQuery = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic>, String) map) {
    if (failNextQuery) {
      failNextQuery = false;
      return Future<List<T>>.error(StateError('Transaction refresh failed'));
    }
    return super.query<T>(spec, map);
  }
}

PrismWallpaper _wall(String id, {int? days, int? cost}) => PrismWallpaper(
  core: WallpaperCore(id: id, source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
  requiredStreakDays: days,
  streakShopCoinCost: cost,
);

Widget _host(Widget child, Brightness brightness) => MaterialApp(
  builder: favouriteTestBuilder,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  theme: ThemeData(brightness: brightness, useMaterial3: true),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  setUpFavouriteCounts();
  setUp(() => DailyMomentConfig.enabledOverride = false);
  tearDown(() async {
    DailyMomentConfig.enabledOverride = null;
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.streakNotifier.value = StreakStatus.empty;
    CoinsService.instance.balanceNotifier.value = 0;
    CoinsService.instance.earnFlagsNotifier.value = CoinEarnFlags.empty;
    await getIt.reset();
  });

  testWidgets('daily moment earn section hides the three repeated daily rewards', (tester) async {
    DailyMomentConfig.enabledOverride = true;
    app_state.prismUser = app_constants.createGuestPrismUser()..premium = true;
    await tester.pumpWidget(_host(const RewardsEarnSection(), Brightness.light));
    expect(find.text('Daily streak'), findsNothing);
    expect(find.text('Day 7 chest'), findsNothing);
    expect(find.text('Free daily spin'), findsNothing);
    expect(find.text(AppLocalizationsEn().economyAd), findsOneWidget);
    expect(find.text(AppLocalizationsEn().economyInviteFriend), findsOneWidget);
  });

  testWidgets('activity refreshes fresh transactions after a balance mutation', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    final firestore = CoinsTestFirestore();
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.pumpWidget(_host(const RewardsActivitySection(), Brightness.light));
    await tester.pump();
    expect(find.text('No coin activity yet.'), findsOneWidget);
    firestore.transactions = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'freeze-1',
        'userId': 'user-1',
        'action': 'streakFreeze',
        'delta': -50,
        'createdAt': DateTime.now(),
      },
    ];
    CoinsService.instance.balanceNotifier.value = 50;
    await tester.pump();
    await tester.pump();
    expect(find.text('Streak freeze'), findsOneWidget);
    expect(firestore.dedupeWindowMs, 0);
  });

  testWidgets('activity shows 8 rows, and Show more and See all open the coin history', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    final firestore = CoinsTestFirestore();
    firestore.transactions = <Map<String, dynamic>>[
      for (int i = 0; i < 12; i++)
        <String, dynamic>{
          'id': 'tx-$i',
          'userId': 'user-1',
          'action': 'streakFreeze',
          'delta': -50,
          'createdAt': DateTime.now(),
        },
    ];
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int opened = 0;
    await tester.pumpWidget(_host(RewardsActivitySection(onSeeAll: () => opened++), Brightness.dark));
    await tester.pump();
    await tester.pump();
    expect(find.text('-50'), findsNWidgets(8));
    await tester.tap(find.text('Show more'));
    await tester.tap(find.text('See all'));
    expect(opened, 2);
    expect(find.text('-50'), findsNWidgets(8));
    expect(find.text('Show less'), findsNothing);
  });

  testWidgets('activity hides zero-delta receipts', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    final firestore = CoinsTestFirestore();
    firestore.transactions = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'tx-free',
        'userId': 'user-1',
        'action': 'wallpaperDownload',
        'delta': 0,
        'createdAt': DateTime.now(),
      },
      <String, dynamic>{
        'id': 'tx-paid',
        'userId': 'user-1',
        'action': 'streakFreeze',
        'delta': -50,
        'createdAt': DateTime.now(),
      },
    ];
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(const RewardsActivitySection(), Brightness.dark));
    await tester.pump();
    await tester.pump();

    expect(find.text('-50'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.text('Wallpaper download'), findsNothing);
  });

  testWidgets('earn section lists the free daily spin and the Pro streak multiplier only for Pro users', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(const RewardsEarnSection(), Brightness.light));
    expect(find.text('Free daily spin'), findsNothing);
    expect(find.textContaining('Pro earns'), findsNothing);
    expect(find.text('Day 7 chest'), findsOneWidget);
    expect(find.text('+${CoinPolicy.streakChestMin} to +${CoinPolicy.streakChestMax}'), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser()..premium = true;
    await tester.pumpWidget(_host(const RewardsEarnSection(), Brightness.dark));
    expect(find.text('Free daily spin'), findsOneWidget);
    expect(find.text('Once a day'), findsOneWidget);
    expect(find.text('Up to +100'), findsOneWidget);
    expect(find.text('Open Prism every day. Pro earns x1.5.'), findsOneWidget);
  });

  testWidgets('earn section shows the current ad reward', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(const RewardsEarnSection(), Brightness.light));
    expect(find.text(AppLocalizationsEn().economyWatchAdForCoins(CoinsService.instance.adsRewardNow)), findsOneWidget);
    expect(find.text(AppLocalizationsEn().economyCoinReward(CoinsService.instance.adsRewardNow)), findsOneWidget);
    // The coin follows the amount, as in "+20 (coin)".
    final Finder amount = find.text(AppLocalizationsEn().economyCoinReward(CoinsService.instance.adsRewardNow));
    final Finder coin = find.descendant(
      of: find.ancestor(of: amount, matching: find.byType(Row)).first,
      matching: find.byType(PrismCoinIcon),
    );
    expect(tester.getTopLeft(coin).dx, greaterThan(tester.getTopRight(amount).dx));
  });

  testWidgets('earn ad row refreshes after background settlement and disables at the daily limit', (tester) async {
    final backend = CoinsTestBackend();
    await backend.install();
    final service = CoinsService.instance;
    service.resetSession();
    DailyMomentConfig.enabledOverride = true;
    await tester.pumpWidget(_host(const RewardsEarnSection(), Brightness.light));
    expect(find.text(AppLocalizationsEn().economyWatchAdForCoins(20)), findsOneWidget);
    final owner = app_state.prismUser.id;
    for (final remaining in [19, 0]) {
      final sessionId = 'settled-$remaining';
      await getIt<SettingsLocalDataSource>().set(
        'verifiedRewardSession_v1.$owner',
        jsonEncode([
          {'userId': owner, 'requestId': sessionId, 'sessionId': sessionId, 'placement': 'rewards'},
        ]),
      );
      backend.onCall = (_, _) async => {
        'version': 1,
        'sessionId': sessionId,
        'status': 'settled',
        'rewardCoins': 20,
        'currentBalance': 120,
        'adsRemaining': remaining,
      };
      await service.reconcileRewardedSession();
      await tester.pump();
      expect(
        find.text(
          remaining == 0 ? AppLocalizationsEn().economyAdDailyLimit : AppLocalizationsEn().economyWatchAdForCoins(10),
        ),
        findsOneWidget,
      );
    }
    final row = tester.widget<PrismRow>(find.ancestor(of: find.text('Ad'), matching: find.byType(PrismRow)));
    expect(row.onTap, isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('PrismTextStyles titles are not the legacy dark grey on a dark theme', (tester) async {
    late TextStyle style;
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: Builder(
          builder: (context) {
            style = PrismTextStyles.cardTitle(context);
            return Text('Streak freeze', style: style);
          },
        ),
      ),
    );
    expect(style.color, isNot(const Color(0xFF2F2F2F)));
    expect(style.color!.computeLuminance(), greaterThan(0.5));
  });

  testWidgets('coin activity credit follows the active tertiary color', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    const Color tertiary = Color(0xFF7744AA);
    final ThemeData theme = ThemeData.light().copyWith(
      colorScheme: ThemeData.light().colorScheme.copyWith(tertiary: tertiary),
    );
    final firestore = CoinsTestFirestore()
      ..transactions = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'credit-1',
          'userId': 'user-1',
          'action': 'dailyStreak',
          'delta': 10,
          'createdAt': DateTime.now(),
        },
      ];
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.pumpWidget(
      MaterialApp(
        builder: favouriteTestBuilder,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        theme: theme,
        home: const Scaffold(body: RewardsActivitySection()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.widget<Text>(find.text('+10')).style?.color, tertiary);
  });

  testWidgets('activity keeps its rows while a balance change refreshes them', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    final firestore = CoinsTestFirestore()
      ..transactions = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'tx-1',
          'userId': 'user-1',
          'action': 'streakFreeze',
          'delta': -50,
          'createdAt': DateTime.now(),
        },
      ];
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.pumpWidget(_host(const RewardsActivitySection(), Brightness.light));
    await tester.pump();
    await tester.pump();
    expect(find.text('-50'), findsOneWidget);

    CoinsService.instance.balanceNotifier.value = 10;
    await tester.pump();
    expect(find.text('-50'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsNothing);
    await tester.pump();
  });

  testWidgets('activity shows retry after a failed balance refresh and reloads on retry', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user-1'
      ..loggedIn = true;
    final firestore = _FailNextCoinsTestFirestore()
      ..transactions = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'tx-1',
          'userId': 'user-1',
          'action': 'streakFreeze',
          'delta': -50,
          'createdAt': DateTime.now(),
        },
      ];
    getIt.registerSingleton<FirestoreClient>(firestore);
    await tester.pumpWidget(_host(const RewardsActivitySection(), Brightness.light));
    await tester.pump();
    await tester.pump();
    expect(find.text('Streak freeze'), findsOneWidget);

    firestore.failNextQuery = true;
    CoinsService.instance.balanceNotifier.value = 10;
    await tester.pump();
    await tester.pump();
    expect(find.text("Couldn't load activity."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    firestore.transactions = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'tx-2',
        'userId': 'user-1',
        'action': 'retrySuccess',
        'delta': 5,
        'createdAt': DateTime.now(),
      },
    ];
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text(AppLocalizationsEn().coreCoinCoins), findsOneWidget);
  });

  testWidgets('collection section shows a retry when it fails to load', (tester) async {
    final _MockShopBloc bloc = _MockShopBloc();
    whenListen(
      bloc,
      const Stream<StreakShopState>.empty(),
      initialState: const StreakShopState(status: StreakShopStatus.failure),
    );
    getIt.registerFactory<StreakShopBloc>(() => bloc);
    await tester.pumpWidget(_host(const RewardsCollectionSection(), Brightness.dark));
    await tester.pump();
    expect(find.text(AppLocalizationsEn().economyCollectionLoadFailed), findsOneWidget);
    await tester.tap(find.text('Try again'));
    verify(() => bloc.add(const StreakShopLoaded())).called(greaterThanOrEqualTo(1));
  });

  testWidgets('spend grid: Pro users see the half prices and the Shop shows its lowest live price', (tester) async {
    addTearDown(EconomyConfig.resetForTest);
    EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
      'shopPrices': <String, int>{'glow_ember': 80, 'glow_founders': 10},
      'flags': <String, Object>{'foundersUntil': '2020-01-01T00:00:00Z'},
    });
    app_state.prismUser = app_constants.createGuestPrismUser()..premium = true;
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(const RewardsSpendSection(), Brightness.light));

    expect(find.text('from ${proPrice(CoinPolicy.aiGenerationFast, true)}'), findsOneWidget);
    expect(find.text('${proPrice(CoinPolicy.dropWall, true)} a wall'), findsOneWidget);
    expect(find.text('from 80'), findsOneWidget);
  });

  testWidgets('spend grid: Downloads tile rebuilds when free saves or the daily save switch change', (tester) async {
    final AppLocalizationsEn l10n = AppLocalizationsEn();
    addTearDown(EconomyConfig.resetForTest);
    addTearDown(CoinsService.instance.resetSession);
    final DateTime now = DateTime.utc(2026, 12, 28, 12);
    CoinsService.instance.clock = () => now;
    addTearDown(() => CoinsService.instance.clock = DateTime.now);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'spend-daily-user'
      ..loggedIn = true;
    CoinsService.instance.setPassesForTest(Passes.empty);
    CoinsService.instance.graceDownloadsUsedNotifier.value = 1;
    CoinsService.instance.dailyFreeSaveDayNotifier.value = '';
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(const RewardsSpendSection(), Brightness.light));

    // 2 welcome saves + 1 daily save = 3 free saves left.
    expect(find.text(l10n.economyFreeDownloadsLeft(CoinPolicy.graceDownloads)), findsOneWidget);

    CoinsService.instance.graceDownloadsUsedNotifier.value = CoinPolicy.graceDownloads;
    await tester.pump();
    expect(find.text(l10n.economyDailySaveLeft), findsOneWidget);

    CoinsService.instance.dailyFreeSaveDayNotifier.value = economyDayKey(now);
    await tester.pump();
    expect(find.text(l10n.economyDailySaveLeft), findsNothing);

    CoinsService.instance.dailyFreeSaveDayNotifier.value = '';
    await tester.pump();
    expect(find.text(l10n.economyDailySaveLeft), findsOneWidget);

    EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
      'flags': <String, dynamic>{'dailyFreeSave': false},
    });
    await tester.pump();
    expect(find.text(l10n.economyDailySaveLeft), findsNothing);
  });

  for (final Brightness brightness in Brightness.values) {
    group('${brightness.name} theme', () {
      testWidgets('protected streak originals never advertise a local acquisition offer', (tester) async {
        final bloc = _MockShopBloc();
        whenListen(
          bloc,
          const Stream<StreakShopState>.empty(),
          initialState: const StreakShopState(
            status: StreakShopStatus.success,
            items: <PrismWallpaper>[
              PrismWallpaper(
                core: WallpaperCore(id: 'protected', source: WallpaperSource.prism, fullUrl: '', thumbnailUrl: ''),
                review: true,
                isStreakExclusive: true,
                requiredStreakDays: 1,
                streakShopCoinCost: 1,
              ),
            ],
          ),
        );
        getIt.registerFactory<StreakShopBloc>(() => bloc);
        CoinsService.instance.balanceNotifier.value = 1000;
        await tester.pumpWidget(_host(const RewardsCollectionSection(), brightness));
        await tester.pump();
        expect(find.text('Streak collection'), findsNothing);
        expect(find.byType(PrismWallTile), findsNothing);
      });
      testWidgets('spend section shows prices from CoinPolicy and runs the freeze callback', (tester) async {
        int freezeTaps = 0;
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_host(RewardsSpendSection(onStreakFreeze: () => freezeTaps++), brightness));

        expect(find.text('Use your coins'), findsOneWidget);
        // Every tile has wallpaper art behind its text.
        expect(find.byType(RewardsCoverArt), findsNWidgets(8));
        expect(find.descendant(of: find.byType(RewardsCoverArt).first, matching: find.byType(Image)), findsOneWidget);
        expect(find.text('Streak freeze'), findsOneWidget);
        expect(find.text('from ${CoinPolicy.aiGenerationFast}'), findsOneWidget);
        expect(find.text('${CoinPolicy.dropWall} a wall'), findsOneWidget);
        expect(find.text('from 100'), findsOneWidget);
        expect(find.bySemanticsLabel('Boost, ${CoinPolicy.boostWall} coins'), findsOneWidget);
        expect(find.bySemanticsLabel('Gift a pass, ${CoinPolicy.giftPremiumPass} coins'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('^${RegExp.escape(AppLocalizationsEn().economyDownloads)}')),
          findsOneWidget,
        );
        expect(find.text(AppLocalizationsEn().economyFirstDownloadsFree(CoinPolicy.graceDownloads)), findsOneWidget);

        await tester.tap(find.text('Streak freeze'));
        expect(freezeTaps, 1);

        await tester.tap(find.text('Downloads'));
        await tester.pumpAndSettle();
        expect(find.text('See Pro'), findsOneWidget);
      });

      testWidgets('earn section lists every way to earn', (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_host(const RewardsEarnSection(), brightness));

        expect(find.text('Earn coins'), findsOneWidget);
        expect(find.text('Daily streak'), findsOneWidget);
        expect(find.text('Ad'), findsOneWidget);
        expect(find.text('Invite a friend'), findsOneWidget);
        expect(find.text('First upload'), findsOneWidget);
        expect(find.text('Complete your profile'), findsOneWidget);
        expect(find.text('+${CoinPolicy.streakDay1To2Daily} to +${CoinPolicy.streakDay7Daily}'), findsOneWidget);
      });

      testWidgets('earn section shows Done for rewarded one-time earns', (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_host(const RewardsEarnSection(), brightness));
        expect(find.text('Done'), findsNothing);
        expect(find.byIcon(Icons.check_rounded), findsNothing);

        CoinsService.instance.earnFlagsNotifier.value = const CoinEarnFlags(
          firstUploadRewarded: true,
          profileCompletionRewarded: false,
        );
        await tester.pumpAndSettle();
        expect(find.text('Done'), findsOneWidget);
        expect(find.text('Add a photo and a bio'), findsOneWidget);

        CoinsService.instance.earnFlagsNotifier.value = const CoinEarnFlags(
          firstUploadRewarded: true,
          profileCompletionRewarded: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('Done'), findsNWidgets(2));
        expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
        expect(find.text('Add a photo and a bio'), findsNothing);
      });

      testWidgets('activity section shows the empty line when there are no transactions', (tester) async {
        await tester.pumpWidget(_host(const RewardsActivitySection(), brightness));
        await tester.pump();
        await tester.pump();
        expect(find.text('Activity'), findsOneWidget);
        expect(find.text('No coin activity yet.'), findsOneWidget);
      });

      testWidgets('collection section shows locked and unlocked captions', (tester) async {
        final _MockShopBloc bloc = _MockShopBloc();
        final StreakShopState loaded = StreakShopState(
          status: StreakShopStatus.success,
          items: <PrismWallpaper>[_wall('a', days: 7, cost: 500), _wall('b', days: 30, cost: 500)],
        );
        whenListen(bloc, const Stream<StreakShopState>.empty(), initialState: loaded);
        getIt.registerFactory<StreakShopBloc>(() => bloc);
        CoinsService.instance.streakNotifier.value = const StreakStatus(
          streakDay: 1,
          count: 8,
          active: true,
          claimedToday: true,
          reminderEnabled: true,
          timezoneOffsetMinutes: 0,
          lastClaimDate: '',
        );
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_host(const RewardsCollectionSection(), brightness));
        await tester.pump();

        expect(find.text('Streak collection'), findsOneWidget);
        expect(find.text(AppLocalizationsEn().economyCollectionUnlockedAtDays(7)), findsOneWidget);
        expect(find.text(AppLocalizationsEn().economyCollectionUnlocksAtDays(30)), findsOneWidget);
        final heart = find.ancestor(of: find.byIcon(Icons.favorite_border_rounded), matching: find.byType(InkWell));
        expect(find.bySemanticsLabel('Favourite'), findsOneWidget);
        final image = find.byType(PrismWallTile).first;
        expect(tester.getBottomLeft(heart), tester.getBottomLeft(image));
        expect(
          tester.getBottomLeft(heart).dy,
          lessThan(tester.getTopLeft(find.text(AppLocalizationsEn().economyCollectionUnlockedAtDays(7))).dy),
        );

        await tester.tap(find.text(AppLocalizationsEn().economyCollectionUnlocksAtDays(30)));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppLocalizationsEn().economyCollectionKeepStreakMessage(30, 500, 'true')), findsOneWidget);
      });

      testWidgets('collection section hides itself when empty', (tester) async {
        final _MockShopBloc bloc = _MockShopBloc();
        whenListen(
          bloc,
          const Stream<StreakShopState>.empty(),
          initialState: const StreakShopState(status: StreakShopStatus.success),
        );
        getIt.registerFactory<StreakShopBloc>(() => bloc);
        await tester.pumpWidget(_host(const RewardsCollectionSection(), brightness));
        await tester.pump();
        expect(find.text('Streak collection'), findsNothing);
      });
    });
  }
}
