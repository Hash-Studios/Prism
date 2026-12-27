import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/original_access_prompt.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/ads.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/repositories/ads_repository_impl.dart';
import 'package:Prism/features/ads/domain/entities/ads_entity.dart';
import 'package:Prism/features/ads/domain/entities/rewarded_session.dart';
import 'package:Prism/features/ads/domain/repositories/ads_repository.dart';
import 'package:Prism/features/badges/domain/repositories/badge_repository.dart';
import 'package:Prism/features/badges/views/widgets/badge_celebrate_sheet.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/coins_test_backend.dart';
import '../../../support/fake_app_analytics.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/profile_user_fixture.dart';

/// An ad the server confirms late. The session and the credit run through [CoinsTestBackend].
class _LateAds extends AdsRepositoryImpl {
  _LateAds({required this.fills});

  final bool Function() fills;

  @override
  Future<Result<AdsEntity>> prepareSession(RewardedSession session, {String placement = 'rewarded_ad'}) async =>
      Result.success(
        fills()
            ? AdsEntity.empty.copyWith(adLoaded: true)
            : AdsEntity.empty.copyWith(adFailed: true, failureReason: AdFailureReason.noFill),
      );

  @override
  Future<Result<AdsEntity>> showRewardedAd() async => Result.success(AdsEntity.empty.copyWith(rewardPending: true));
}

void main() {
  final ValueNotifier<int> tab = ValueNotifier<int>(0);

  setUp(() {
    tab.value = 0;
    app_state.prismUser = profileUser();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
  });
  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.balanceNotifier.value = 0;
    await getIt.reset();
  });

  Future<void> mount(WidgetTester tester, VoidCallback Function(BuildContext) action) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        // The home tabs keep a hidden tab mounted in a stack like this one.
        body: ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (_, index, child) => IndexedStack(index: index, children: <Widget>[child!, const Text('next tab')]),
          child: Builder(
            builder: (context) => TextButton(onPressed: action(context), child: const Text('open')),
          ),
        ),
      ),
    ),
  );

  group('watching an ad for a protected wall', () {
    late CoinsTestBackend backend;
    late bool adSettled;
    late bool adFills;
    late int balance;

    const MethodChannel toasts = MethodChannel('PonnamKarthik/fluttertoast');

    setUp(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        toasts,
        (_) async => true,
      );
      backend = CoinsTestBackend();
      await backend.install();
      adSettled = false;
      adFills = true;
      balance = 3;
      app_state.prismUser.coins = balance;
      CoinGate.lastNoFillAt = null;
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
      );
      getIt.registerSingleton<AdsRepository>(_LateAds(fills: () => adFills));
      backend.onCall = (name, _) async => name == 'beginRewardedSession'
          ? <String, dynamic>{
              'version': 1,
              'status': 'reserved',
              'sessionId': 'late-session',
              'userId': app_state.prismUser.id,
              'customData': 'token',
              'adUnitId': 'unit',
              'rewardCoins': CoinsService.instance.adsRewardNow,
              'adsRemaining': 3,
              'showBeforeMs': DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch,
            }
          : <String, dynamic>{
              'version': 1,
              'sessionId': 'late-session',
              'status': adSettled ? 'settled' : 'reserved',
              'rewardCoins': 20,
              'currentBalance': adSettled ? balance = 23 : balance,
              'adsRemaining': 3,
            };
    });
    tearDown(() {
      AdConsent.instance = AdConsent();
      CoinGate.lastNoFillAt = null;
      CoinsService.instance.resetSession();
    });

    // Glint never stops moving, so the sheet cannot settle.
    Future<void> openSheet(WidgetTester tester) async {
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// A reservation keeps the retry timer alive until it is gone.
    Future<void> stopRetryWatch(WidgetTester tester) => tester.runAsync(() async {
      await getIt<SettingsLocalDataSource>().delete('verifiedRewardSession_v1.${app_state.prismUser.id}');
      CoinsService.instance.startPendingRetryWatch();
    });

    Future<List<OriginalAccessQuote?>> start(
      WidgetTester tester, {
      int priceAfterAd = 10,
      bool Function()? isActive,
      Future<void> Function()? beforeQuote,
    }) async {
      final List<OriginalAccessQuote?> results = <OriginalAccessQuote?>[];
      await mount(
        tester,
        (context) => () async {
          results.add(
            await quoteOriginalWithConsent(
              context,
              url: '',
              wallpaperId: 'w1',
              wallpaperSource: WallpaperSource.prism,
              action: OriginalAccessAction.set,
              label: 'Set as wallpaper',
              isActive: isActive,
              quoteProvider: () async {
                await beforeQuote?.call();
                return OriginalAccessQuote(adSettled ? priceAfterAd : 10, balance);
              },
            ),
          );
        },
      );
      await tester.tap(find.text('open'));
      await openSheet(tester);
      return results;
    }

    Future<void> steps(WidgetTester tester, int seconds) async {
      for (int i = 0; i < seconds; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('a confirmation after 10 seconds goes on by itself with no second question', (tester) async {
      final List<OriginalAccessQuote?> results = await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 14);
      expect(results, isEmpty);

      adSettled = true;
      await steps(tester, 6);
      expect(results.single?.requiredCoins, 10);
      expect(find.byType(PrismSheetBody), findsNothing);
      await steps(tester, 3);
    });

    testWidgets('opening another page while the ad is confirmed stops the paid action', (tester) async {
      final List<OriginalAccessQuote?> results = await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 14);
      expect(results, isEmpty);

      // A see-through page, as the wallpaper page is. The first page stays mounted.
      unawaited(
        Navigator.of(
          tester.element(find.text('open')),
        ).push<void>(PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => const Text('next page'))),
      );
      await tester.pump();
      adSettled = true;
      await steps(tester, 6);
      expect(find.text('open'), findsOneWidget);
      expect(results, <OriginalAccessQuote?>[null]);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });

    testWidgets('opening another tab while the ad is confirmed stops the paid action', (tester) async {
      final List<OriginalAccessQuote?> results = await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 14);
      expect(results, isEmpty);

      tab.value = 1;
      await tester.pump();
      adSettled = true;
      await steps(tester, 6);
      expect(find.text('open', skipOffstage: false), findsOneWidget);
      expect(results, <OriginalAccessQuote?>[null]);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });

    testWidgets('a badge sheet that opens by itself after the ad does not stop the paid action', (tester) async {
      final List<OriginalAccessQuote?> results = await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 14);
      expect(results, isEmpty);

      unawaited(showBadgeCelebrateSheet(tester.element(find.text('open')), const EarnedBadge(id: 'creator', coins: 0)));
      await tester.pump();
      adSettled = true;
      await steps(tester, 6);
      expect(find.byType(BadgeCelebrateSheet), findsOneWidget);
      expect(results.single?.requiredCoins, 10);
      await steps(tester, 3);
    });

    testWidgets('a caller that cancels while the ad is confirmed stops the paid action', (tester) async {
      bool active = true;
      final List<OriginalAccessQuote?> results = await start(tester, isActive: () => active);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 14);
      active = false;
      adSettled = true;
      await steps(tester, 6);
      expect(results, <OriginalAccessQuote?>[null]);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });

    testWidgets('opening another page during the price check after the ad stops the paid action', (tester) async {
      final Completer<void> priceCheck = Completer<void>();
      int quotes = 0;
      final List<OriginalAccessQuote?> results = await start(
        tester,
        beforeQuote: () async {
          if (++quotes == 2) await priceCheck.future;
        },
      );
      await tester.tap(find.textContaining('Watch a video'));
      adSettled = true;
      await steps(tester, 6);
      expect(quotes, 2);
      expect(results, isEmpty);

      unawaited(
        Navigator.of(
          tester.element(find.text('open')),
        ).push<void>(PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => const Text('next page'))),
      );
      await tester.pump();
      priceCheck.complete();
      await steps(tester, 1);
      expect(results, <OriginalAccessQuote?>[null]);
      await steps(tester, 3);
    });

    testWidgets('a price that rose while the ad was confirmed asks again', (tester) async {
      final List<OriginalAccessQuote?> results = await start(tester, priceAfterAd: 15);
      await tester.tap(find.textContaining('Watch a video'));
      adSettled = true;
      await steps(tester, 6);
      expect(results, isEmpty);
      expect(find.text('Set as wallpaper'), findsWidgets);
      await steps(tester, 3);
    });

    testWidgets('the short server gap between two ads does not hide the ad option', (tester) async {
      backend.onCall = (_, _) async => <String, dynamic>{
        'version': 1,
        'status': 'unavailable',
        'reason': 'cooldown',
        'adsRemaining': 3,
      };
      await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 3);
      await tester.tap(find.text('open'));
      await openSheet(tester);
      expect(find.textContaining('Watch a video'), findsOneWidget);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });

    testWidgets('after no ad filled, the next sheet says so and offers no ad', (tester) async {
      adFills = false;
      await start(tester);
      await tester.tap(find.textContaining('Watch a video'));
      await steps(tester, 3);
      await tester.tap(find.text('open'));
      await openSheet(tester);
      expect(find.textContaining('No ads right now'), findsOneWidget);
      expect(find.textContaining('Watch a video'), findsNothing);
      expect(find.text('Get coins'), findsOneWidget);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });

    testWidgets('ads off in privacy takes priority over a recent no-fill message', (tester) async {
      CoinGate.lastNoFillAt = DateTime.now();
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => false,
      );
      await start(tester);
      expect(find.textContaining('Ads are off'), findsOneWidget);
      expect(find.textContaining('No ads right now'), findsNothing);
      await steps(tester, 3);
      await stopRetryWatch(tester);
    });
  });

  test('originalTapPriceChanges notifies on sign-out, Drop unlock and saved original', () async {
    final DownloadedWallIndex index = DownloadedWallIndex(getIt<SettingsLocalDataSource>());
    getIt.registerSingleton<DownloadedWallIndex>(index);
    addTearDown(() async {
      CoinsService.instance.resetSession();
      if (getIt.isRegistered<DownloadedWallIndex>()) await getIt.unregister<DownloadedWallIndex>();
    });
    CoinsService.instance.resetSession();
    int notifications = 0;
    void onChange() => notifications++;
    originalTapPriceChanges.addListener(onChange);
    addTearDown(() => originalTapPriceChanges.removeListener(onChange));

    // Even when graceDownloadsUsed, balance and passes are all at their zero/empty defaults, sign-out notifies.
    app_state.prismUser = app_constants.createGuestPrismUser();
    CoinsService.instance.resetSession();
    expect(notifications, greaterThanOrEqualTo(1));

    final int beforeDrop = notifications;
    app_state.prismUser = profileUser();
    CoinsService.instance.setDropUnlocksForTest(const <String, DropUnlock>{
      'drop-1': DropUnlock(wallId: 'drop-1', weekKey: '2026-W50', url: 'https://drop.example/1.jpg'),
    });
    expect(notifications, greaterThan(beforeDrop));

    final int beforeConfig = notifications;
    final EconomyConfig config = EconomyConfig.current;
    addTearDown(() => EconomyConfig.current = config);
    EconomyConfig.current = EconomyConfig.fromMap(const <String, dynamic>{
      'spend': <String, dynamic>{'wallpaperDownload': 11},
    });
    expect(notifications, greaterThan(beforeConfig));

    final int beforeRemember = notifications;
    await index.remember(link: 'https://prism.example/w1.jpg', id: 'w1', source: WallpaperSource.prism);
    expect(notifications, greaterThan(beforeRemember));
  });

  testWidgets('a priced original requires consent and returns the exact quote after confirmation', (tester) async {
    OriginalAccessQuote? result;
    await mount(
      tester,
      (context) => () async {
        result = await quoteOriginalWithConsent(
          context,
          url: 'https://original.test/w1',
          wallpaperId: 'w1',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.download,
          label: 'Save original',
          quoteProvider: () async => const OriginalAccessQuote(5, 20),
        );
      },
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(result, isNull);
    expect(CoinsService.instance.balanceNotifier.value, 20);
    expect(app_state.prismUser.coins, 20);
    expect(find.text('Save original'), findsNWidgets(2));
    await tester.tap(find.text('Save original').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(result?.requiredCoins, 5);
    expect(result?.currentBalance, 20);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an account change during the quote cannot update balance or show the old owners consent', (
    tester,
  ) async {
    final reply = Completer<OriginalAccessQuote>();
    var completed = false;
    OriginalAccessQuote? result;
    CoinsService.instance.balanceNotifier.value = 99;
    await mount(
      tester,
      (context) => () async {
        result = await quoteOriginalWithConsent(
          context,
          url: 'https://original.test/w1',
          wallpaperId: 'w1',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.download,
          label: 'Save original',
          quoteProvider: () => reply.future,
        );
        completed = true;
      },
    );
    await tester.tap(find.text('open'));
    app_state.prismUser = profileUser(id: 'other-user');
    reply.complete(const OriginalAccessQuote(5, 20));
    await tester.pump();

    expect(completed, isTrue);
    expect(result, isNull);
    expect(CoinsService.instance.balanceNotifier.value, 99);
    expect(find.text('Save original'), findsNothing);
  });

  testWidgets('dismissing consent returns no quote and leaves the balance unspent', (tester) async {
    var completed = false;
    OriginalAccessQuote? result;
    await mount(
      tester,
      (context) => () async {
        result = await quoteOriginalWithConsent(
          context,
          url: 'https://original.test/w1',
          wallpaperId: 'w1',
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.download,
          label: 'Save original',
          quoteProvider: () async => const OriginalAccessQuote(5, 20),
        );
        completed = true;
      },
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(completed, isTrue);
    expect(result, isNull);
    expect(CoinsService.instance.balanceNotifier.value, 20);
    await tester.pump(const Duration(seconds: 1));
  });

  group('one-call free wall access', () {
    late CoinsTestBackend backend;
    late FakeAppAnalytics fakeAnalytics;
    late int serverCost;
    late int serverBalance;
    late int serverGrace;
    late int serverDebits;
    late bool timeoutNextAcquire;
    late Map<String, Map<String, dynamic>> receipts;
    late Completer<void>? holdAcquire;

    setUp(() async {
      backend = CoinsTestBackend();
      await backend.install();
      fakeAnalytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = fakeAnalytics;
      serverCost = 0;
      serverBalance = 40;
      serverGrace = 0;
      serverDebits = 0;
      timeoutNextAcquire = false;
      receipts = <String, Map<String, dynamic>>{};
      holdAcquire = null;
      CoinsService.instance.passesNotifier.value = Passes.empty;
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        canRequestAds: () async => true,
      );
      backend.onCall = (name, input) async {
        if (name != 'resolveOriginalAccess') {
          return <String, Object>{
            'success': true,
            'changed': false,
            'bypassed': true,
            'currentBalance': serverBalance,
            'graceDownloadsLeft': serverGrace,
            'dailyFreeSaveDay': economyDayKey(DateTime.now()),
            'reason': 'grace_download',
          };
        }
        backend.originalCalls.add(input);
        final String key = '${backend.userId}:${input['assetId']}:${input['requestId']}';
        final Map<String, dynamic>? previous = receipts[key];
        final String action = input['action'] as String;
        final bool canGrace = action == 'download' || action == 'set';
        final int cost = previous != null ? 0 : (serverCost > 0 ? serverCost : (canGrace && serverGrace > 0 ? 0 : 0));
        if (input['mode'] == 'quote') {
          return <String, dynamic>{
            'status': 'quoted',
            'assetId': input['assetId'],
            'action': action,
            'requiredCoins': cost,
            'currentBalance': serverBalance,
            'basis': cost == 0 ? 'entitlement' : 'coins',
          };
        }
        if (holdAcquire != null) await holdAcquire!.future;
        if (previous != null) return previous;
        if (input['maxCoins'] is num && cost > (input['maxCoins'] as num)) {
          return <String, dynamic>{'status': 'price_changed', 'requiredCoins': cost, 'currentBalance': serverBalance};
        }
        if (serverBalance < cost) {
          return <String, dynamic>{
            'status': 'insufficient_balance',
            'requiredCoins': cost,
            'currentBalance': serverBalance,
          };
        }
        serverBalance -= cost;
        if (cost > 0) serverDebits++;
        if (cost == 0 && serverCost == 0 && canGrace && serverGrace > 0) serverGrace--;
        final grant = <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/${input['assetId']}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'transactionId': 'tx:$key',
          'currentBalance': serverBalance,
          'chargedCoins': cost,
          'basis': cost == 0 ? 'entitlement' : 'coins',
        };
        receipts[key] = grant;
        if (timeoutNextAcquire) {
          timeoutNextAcquire = false;
          throw FirebaseFunctionsException(code: 'deadline-exceeded', message: 'timeout');
        }
        return grant;
      };
    });

    tearDown(() {
      AnalyticsRuntime.reset();
      AdConsent.instance = AdConsent();
      CoinsService.instance.passesNotifier.value = Passes.empty;
      CoinsService.instance.resetSession();
    });

    Future<void> setLocalGrace(WidgetTester tester, int left) async {
      final int previousServerGrace = serverGrace;
      serverGrace = left;
      await tester.runAsync(() => CoinsService.instance.spend(CoinSpendAction.wallpaperDownload));
      serverGrace = previousServerGrace;
    }

    Future<void> pumpResolve(
      WidgetTester tester, {
      required OriginalAccessAction action,
      bool premiumContent = false,
      bool owned = false,
      bool desktop = false,
      void Function(String?)? onResult,
      void Function(Object)? onError,
    }) async {
      await mount(
        tester,
        (context) => () async {
          try {
            final res = await resolveOriginalWithConsent(
              context,
              url: '',
              wallpaperId: 'w1',
              wallpaperSource: WallpaperSource.prism,
              action: action,
              label: 'Save original',
              premiumContent: premiumContent,
              owned: owned,
              desktop: desktop,
            );
            onResult?.call(res);
          } catch (error) {
            onError?.call(error);
          }
        },
      );
      await tester.tap(find.text('open'));
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    for (final ({
          String name,
          OriginalAccessAction action,
          bool pro,
          bool pass,
          bool premiumWall,
          bool owned,
          int grace,
        })
        scenario
        in const [
          (
            name: 'Pro download',
            action: OriginalAccessAction.download,
            pro: true,
            pass: false,
            premiumWall: false,
            owned: false,
            grace: 0,
          ),
          (
            name: 'active pass on a premium wall',
            action: OriginalAccessAction.download,
            pro: false,
            pass: true,
            premiumWall: true,
            owned: false,
            grace: 0,
          ),
          (
            name: 'owned creator wall',
            action: OriginalAccessAction.download,
            pro: false,
            pass: false,
            premiumWall: false,
            owned: true,
            grace: 0,
          ),
          (
            name: 'free save left on download',
            action: OriginalAccessAction.download,
            pro: false,
            pass: false,
            premiumWall: false,
            owned: false,
            grace: 2,
          ),
          (
            name: 'free save left on set',
            action: OriginalAccessAction.set,
            pro: false,
            pass: false,
            premiumWall: false,
            owned: false,
            grace: 2,
          ),
        ]) {
      testWidgets('${scenario.name} makes one call with maxCoins 0 and no quote', (tester) async {
        app_state.prismUser.premium = scenario.pro;
        if (scenario.pass) {
          CoinsService.instance.setPassesForTest(
            Passes(premiumPassUntil: DateTime.now().add(const Duration(hours: 2))),
          );
        }
        serverGrace = scenario.grace;
        await setLocalGrace(tester, scenario.grace);
        String? resolved;
        await pumpResolve(
          tester,
          action: scenario.action,
          premiumContent: scenario.premiumWall,
          owned: scenario.owned,
          onResult: (value) => resolved = value,
        );
        expect(resolved, 'https://signed.test/w1');
        expect(backend.originalCalls, hasLength(1));
        expect(backend.originalCalls.single['mode'], isNull);
        expect(backend.originalCalls.single['maxCoins'], 0);
        expect(serverDebits, 0);
      });
    }

    for (final ({String name, OriginalAccessAction action, bool desktop, bool pro, int grace}) scenario in const [
      (name: 'paid download', action: OriginalAccessAction.download, desktop: false, pro: false, grace: 0),
      (name: 'edit with free saves left', action: OriginalAccessAction.edit, desktop: false, pro: false, grace: 2),
      (
        name: 'Make it live with free saves left',
        action: OriginalAccessAction.live,
        desktop: false,
        pro: false,
        grace: 2,
      ),
      (name: 'desktop with Pro', action: OriginalAccessAction.download, desktop: true, pro: true, grace: 2),
    ]) {
      testWidgets('${scenario.name} still quotes first', (tester) async {
        app_state.prismUser.premium = scenario.pro;
        serverCost = scenario.pro ? 0 : 15;
        await setLocalGrace(tester, scenario.grace);
        await pumpResolve(tester, action: scenario.action, desktop: scenario.desktop);
        expect(backend.originalCalls, isNotEmpty);
        expect(backend.originalCalls.first['mode'], 'quote');
        if (!scenario.pro) {
          expect(backend.originalCalls, hasLength(1));
          expect(serverDebits, 0);
        }
      });
    }

    testWidgets('wrong free guess opens consent once with no quote and charges only after consent', (tester) async {
      serverGrace = 0;
      serverCost = 15;
      serverBalance = 40;
      await setLocalGrace(tester, 2);
      String? resolved;
      await pumpResolve(tester, action: OriginalAccessAction.download, onResult: (value) => resolved = value);

      expect(resolved, isNull);
      expect(serverDebits, 0);
      expect(backend.originalCalls, hasLength(1));
      expect(backend.originalCalls.single['mode'], isNull);
      expect(backend.originalCalls.single['maxCoins'], 0);
      expect(CoinsService.instance.balanceNotifier.value, 40);
      expect(find.text('Save original'), findsNWidgets(2));
      expect(find.textContaining('15'), findsWidgets);

      final shown = fakeAnalytics.events.whereType<CoinGateShownEvent>().single;
      expect(shown.phase, 'confirm');
      expect(shown.cost, 15);
      expect(shown.balance, 40);

      await tester.tap(find.text('Save original').last);
      for (int i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(resolved, 'https://signed.test/w1');
      expect(serverDebits, 1);
      expect(serverBalance, 25);
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
      expect(backend.originalCalls.map((c) => c['maxCoins']), <Object?>[0, 15]);
      final choice = fakeAnalytics.events.whereType<CoinGateChoiceEvent>().single;
      expect(choice.phase, 'confirm');
      expect(choice.choice, CoinGateChoiceValue.spend);
      expect(choice.cost, 15);
      expect(choice.balance, 40);
      expect(choice.sourceTag, 'original_access.download');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('dismissing after a wrong free guess charges nothing', (tester) async {
      serverGrace = 0;
      serverCost = 15;
      serverBalance = 40;
      await setLocalGrace(tester, 2);
      String? resolved = 'sentinel';
      await pumpResolve(tester, action: OriginalAccessAction.download, onResult: (value) => resolved = value);
      await tester.tapAt(const Offset(10, 10));
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(resolved, isNull);
      expect(serverDebits, 0);
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
    });

    testWidgets('switching accounts during a fast-path refusal opens no sheet and leaves balance unchanged', (
      tester,
    ) async {
      serverGrace = 0;
      serverCost = 15;
      serverBalance = 40;
      await setLocalGrace(tester, 2);
      CoinsService.instance.balanceNotifier.value = 99;
      holdAcquire = Completer<void>();
      String? resolved;
      Object? caught;
      await pumpResolve(
        tester,
        action: OriginalAccessAction.download,
        onResult: (value) => resolved = value,
        onError: (error) => caught = error,
      );

      app_state.prismUser = profileUser(id: 'other-user');
      holdAcquire!.complete();
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(resolved, isNull);
      expect(caught, isA<StateError>());
      expect(serverDebits, 0);
      expect(CoinsService.instance.balanceNotifier.value, 99);
      expect(find.text('Save original'), findsNothing);
    });

    testWidgets('a timeout then retry on a free save reuses requestId and spends one free save', (tester) async {
      serverGrace = 2;
      await setLocalGrace(tester, 2);
      timeoutNextAcquire = true;
      Object? firstError;
      await pumpResolve(tester, action: OriginalAccessAction.download, onError: (error) => firstError = error);
      expect(firstError, isA<FirebaseFunctionsException>());
      expect(serverGrace, 1);

      String? resolved;
      await pumpResolve(tester, action: OriginalAccessAction.download, onResult: (value) => resolved = value);
      expect(resolved, 'https://signed.test/w1');
      expect(serverGrace, 1);
      expect(backend.originalCalls, hasLength(2));
      expect(backend.originalCalls.where((c) => c['mode'] == 'quote'), isEmpty);
      expect(backend.originalCalls[0]['requestId'], backend.originalCalls[1]['requestId']);
    });

    testWidgets('an attempt left over from more than five minutes ago does not fail an expected-free tap', (
      tester,
    ) async {
      app_state.prismUser.premium = true;
      final String key = 'originalAccess.${app_state.prismUser.id}.w1.edit';
      await tester.runAsync(() async {
        await getIt<SettingsLocalDataSource>().set(key, 'stale-request-1');
        await getIt<SettingsLocalDataSource>().set('$key.until', 1);
      });
      String? resolved;
      Object? caught;
      await pumpResolve(
        tester,
        action: OriginalAccessAction.edit,
        onResult: (value) => resolved = value,
        onError: (error) => caught = error,
      );

      expect(caught, isNull);
      expect(resolved, 'https://signed.test/w1');
      expect(serverDebits, 0);
      expect(backend.originalCalls.map((c) => c['requestId']), isNot(contains('stale-request-1')));
      expect(backend.originalCalls.last['maxCoins'], 0);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('initialQuote skips calling quoteProvider', (tester) async {
      int quoteCalls = 0;
      OriginalAccessQuote? result;
      await mount(
        tester,
        (context) => () async {
          result = await quoteOriginalWithConsent(
            context,
            url: '',
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.prism,
            action: OriginalAccessAction.download,
            label: 'Save original',
            initialQuote: const OriginalAccessQuote(12, 30),
            quoteProvider: () async {
              quoteCalls++;
              return const OriginalAccessQuote(99, 30);
            },
          );
        },
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(quoteCalls, 0);
      expect(find.textContaining('12'), findsWidgets);
      await tester.tap(find.text('Save original').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(result?.requiredCoins, 12);
      expect(result?.currentBalance, 30);
      expect(quoteCalls, 0);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a pair never says next free save is tomorrow, even with no free save left today', (tester) async {
      CoinsService.instance.setPassesForTest(Passes.empty);
      CoinsService.instance.graceDownloadsUsedNotifier.value = CoinPolicy.graceDownloads;
      CoinsService.instance.dailyFreeSaveDayNotifier.value = economyDayKey(DateTime.now());
      addTearDown(CoinsService.instance.resetSession);
      await mount(
        tester,
        (context) => () async {
          await quoteOriginalWithConsent(
            context,
            url: '',
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.prism,
            action: OriginalAccessAction.set,
            label: 'Set wallpaper',
            isPair: true,
            quoteProvider: () async => OriginalAccessQuote(CoinPolicy.wallpaperDownload, 2),
          );
        },
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(find.textContaining('Your next free save is tomorrow.'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a premium wall never says next free save is tomorrow even when priced like a standard wall', (
      tester,
    ) async {
      addTearDown(EconomyConfig.resetForTest);
      EconomyConfig.current = EconomyConfig.fromMap(<String, dynamic>{
        'spend': <String, dynamic>{'wallpaperDownload': 10, 'premiumWallpaperDownload': 10},
      });
      await mount(
        tester,
        (context) => () async {
          await quoteOriginalWithConsent(
            context,
            url: '',
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.prism,
            action: OriginalAccessAction.set,
            label: 'Set wallpaper',
            premiumContent: true,
            initialQuote: const OriginalAccessQuote(10, 2),
          );
        },
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Not enough coins'), findsOneWidget);
      expect(find.textContaining('Your next free save is tomorrow.'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
