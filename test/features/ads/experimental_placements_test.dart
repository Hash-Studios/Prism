import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/ads/views/widgets/experimental_inline_ad.dart';
import 'package:Prism/features/ads/views/widgets/experimental_interstitial_return.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../support/fake_app_analytics.dart';

class _EligibleService extends AdExperimentService {
  Future<void> readiness = Future<void>.value();
  _EligibleService({this.checkConsent = false}) {
    applyConfig(
      '{"version":"v1","native":true,"banner":true,"interstitial":true,'
      '"android_native_id":"ca-app-pub-1234567890123456/1234567892",'
      '"android_banner_id":"ca-app-pub-1234567890123456/1234567890",'
      '"android_interstitial_id":"ca-app-pub-1234567890123456/1234567891"}',
    );
  }

  final bool checkConsent;
  int initializeCalls = 0;
  int permitsCalls = 0;
  int claimCalls = 0;
  bool allowClaim = true;

  @override
  bool claimInline(AdExperimentFormat format) {
    claimCalls++;
    return allowClaim && super.claimInline(format);
  }

  @override
  Future<void> initializeAds() {
    initializeCalls++;
    return readiness;
  }

  bool allowed = true;
  Completer<bool>? eligibility;

  @override
  Future<bool> permits(AdExperimentFormat format, {required bool active, bool action = false}) async {
    permitsCalls++;
    return (await (eligibility?.future ?? Future<bool>.value(allowed))) &&
        (!checkConsent || await AdConsent.instance.canShow());
  }

  @override
  Future<int?> bucket({String? accountId}) async => 42;
}

class _FakeInterstitial extends Fake implements InterstitialAd {
  int shows = 0;
  int disposals = 0;
  @override
  OnPaidEventCallback? onPaidEvent;
  @override
  FullScreenContentCallback<InterstitialAd>? fullScreenContentCallback;
  @override
  Future<void> show() async => shows++;
  @override
  Future<void> dispose() async => disposals++;
}

void main() {
  for (final format in [AdExperimentFormat.banner, AdExperimentFormat.native]) {
    testWidgets('$format waits for tracking before SDK initialization or load', (tester) async {
      final original = AdConsent.instance;
      addTearDown(() => AdConsent.instance = original);
      final tracking = Completer<bool>();
      AdConsent.instance = AdConsent(
        requestInfoUpdate: () async {},
        showFormIfRequired: () async {},
        requestTracking: () => tracking.future,
        canRequestAds: () async => true,
      );
      final service = _EligibleService(checkConsent: true);
      final requested = <AdWithView>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExperimentalInlineAd(
              format: format,
              active: true,
              android: true,
              service: service,
              loadAd: (ad) async => requested.add(ad),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(service.initializeCalls, 0);
      expect(requested, isEmpty);

      tracking.complete(true);
      await tester.pump();
      expect(service.initializeCalls, 1);
      expect(requested, hasLength(1));
      expect(requested.single, format == AdExperimentFormat.banner ? isA<BannerAd>() : isA<NativeAd>());
      expect(requested.single.adUnitId, service.config.unitId(format, android: true));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('interstitial waits for tracking before SDK initialization or load', (tester) async {
    final original = AdConsent.instance;
    addTearDown(() => AdConsent.instance = original);
    final tracking = Completer<bool>();
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      requestTracking: () => tracking.future,
      canRequestAds: () async => true,
    );
    final service = _EligibleService(checkConsent: true);
    final requests = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ExperimentalInterstitialReturn(
            grid: context,
            service: service,
            android: true,
            loadAd: (id, _) async => requests.add(id),
            child: const Scaffold(body: Text('Detail')),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(service.initializeCalls, 0);
    expect(requests, isEmpty);

    service.recordSuccessfulWallpaperAction();
    await tester.pump();
    expect(service.initializeCalls, 0);
    expect(requests, isEmpty);

    tracking.complete(true);
    await tester.pump();
    expect(service.initializeCalls, 1);
    expect(requests, [service.config.unitId(AdExperimentFormat.interstitial, android: true)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('detail open and back without a wallpaper action never checks eligibility or loads an interstitial', (
    tester,
  ) async {
    final service = _EligibleService();
    int requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (grid) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(grid).push<void>(
                MaterialPageRoute<void>(
                  builder: (detailContext) => ExperimentalInterstitialReturn(
                    grid: grid,
                    service: service,
                    android: true,
                    loadAd: (_, _) async => requests++,
                    child: Scaffold(
                      body: TextButton(onPressed: () => Navigator.of(detailContext).pop(), child: const Text('Back')),
                    ),
                  ),
                ),
              ),
              child: const Text('Browse'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    expect(service.permitsCalls, 0);
    expect(service.initializeCalls, 0);
    expect(requests, 0);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(service.permitsCalls, 0);
    expect(service.initializeCalls, 0);
    expect(requests, 0);
  });

  testWidgets('a load that found no ad before Back still reports no_fill', (tester) async {
    final analytics = FakeAppAnalytics();
    // Drops what earlier tests buffered, or it would replay into this recorder.
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    final service = _EligibleService();
    InterstitialAdLoadCallback? callback;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (grid) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(grid).push<void>(
                MaterialPageRoute<void>(
                  builder: (detailContext) => ExperimentalInterstitialReturn(
                    grid: grid,
                    service: service,
                    android: true,
                    loadAd: (_, loadCallback) async => callback = loadCallback,
                    child: Scaffold(
                      body: TextButton(onPressed: () => Navigator.of(detailContext).pop(), child: const Text('Back')),
                    ),
                  ),
                ),
              ),
              child: const Text('Browse'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    service.recordSuccessfulWallpaperAction();
    await tester.pump();
    callback!.onAdFailedToLoad(LoadAdError(3, 'test', 'no fill', null));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    expect(analytics.events.whereType<AdInterstitialOutcomeEvent>().map((e) => e.outcome), ['no_fill']);
  });

  for (final allowed in [true, false]) {
    testWidgets('inline rechecks privacy result $allowed after the form closes', (tester) async {
      final original = AdConsent.instance;
      final form = Completer<void>();
      final service = _EligibleService();
      AdConsent.instance = AdConsent(showPrivacyOptions: () => form.future);
      addTearDown(() => AdConsent.instance = original);
      int requests = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExperimentalInlineAd(
              format: AdExperimentFormat.banner,
              active: true,
              android: true,
              service: service,
              loadAd: (_) async {
                requests++;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(requests, 1);
      final privacy = AdConsent.instance.showPrivacyOptions();
      await tester.pump();
      expect(requests, 1);
      service.allowed = allowed;
      form.complete();
      await privacy;
      await tester.pump();
      expect(requests, allowed ? 2 : 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('covered detail cannot request an interstitial after eligibility resolves', (tester) async {
    final service = _EligibleService()..eligibility = Completer<bool>();
    final navigation = GlobalKey<NavigatorState>();
    int requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigation,
        home: Builder(
          builder: (context) => ExperimentalInterstitialReturn(
            grid: context,
            service: service,
            android: true,
            loadAd: (_, _) async {
              requests++;
            },
            child: const Scaffold(body: Text('Detail')),
          ),
        ),
      ),
    );
    await tester.pump();
    service.recordSuccessfulWallpaperAction();
    await tester.pump();
    unawaited(
      navigation.currentState!.push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Cover')))),
    );
    await tester.pumpAndSettle();
    service.eligibility!.complete(true);
    await tester.pump();
    expect(requests, 0);
  });

  testWidgets('inline ad calls permits only once per ad slot across load and onAdLoaded', (tester) async {
    final service = _EligibleService()..allowClaim = false;
    NativeAd? requested;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExperimentalInlineAd(
            format: AdExperimentFormat.native,
            active: true,
            android: true,
            service: service,
            loadAd: (ad) async => requested = ad as NativeAd,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requested, isNotNull);
    expect(service.permitsCalls, 1);
    requested!.listener.onAdLoaded!(requested!);
    await tester.pump();
    expect(service.claimCalls, 1);
    expect(service.permitsCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('deep ad slot does not request until scrolling approaches it', (tester) async {
    final service = _EligibleService();
    int requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 3000)),
              DeferredAdSliver(
                child: ExperimentalInlineAd(
                  format: AdExperimentFormat.banner,
                  active: true,
                  android: true,
                  service: service,
                  loadAd: (_) async {
                    requests++;
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 1000)),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requests, 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2800));
    await tester.pump();
    expect(requests, 1);
  });

  testWidgets('placement waits for SDK initialization before requesting', (tester) async {
    final ready = Completer<void>();
    final service = _EligibleService()..readiness = ready.future;
    int requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExperimentalInlineAd(
            format: AdExperimentFormat.banner,
            active: true,
            android: true,
            service: service,
            loadAd: (_) async {
              requests++;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requests, 0);
    ready.complete();
    await tester.pump();
    expect(requests, 1);
  });

  testWidgets('SDK no-fill collapses an active banner', (tester) async {
    final service = _EligibleService();
    BannerAd? requested;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ExperimentalInlineAd(
                format: AdExperimentFormat.banner,
                active: true,
                android: true,
                service: service,
                loadAd: (ad) async => requested = ad as BannerAd,
              ),
              const Text('Earn'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requested, isNotNull);
    requested!.listener.onAdFailedToLoad!(requested!, LoadAdError(3, 'test', 'no fill', null));
    await tester.pump();
    expect(tester.getSize(find.byType(ExperimentalInlineAd)).height, 0);
    expect(find.byType(AdWidget), findsNothing);
  });

  testWidgets('hidden Rewards tab neither requests nor displays an ad', (tester) async {
    final service = _EligibleService();
    var requests = 0;
    BannerAd? requested;
    Widget screen(bool visible) => MaterialApp(
      home: Scaffold(
        body: TickerMode(
          enabled: visible,
          child: ExperimentalInlineAd(
            format: AdExperimentFormat.banner,
            active: true,
            android: true,
            service: service,
            loadAd: (ad) async {
              requests++;
              requested = ad as BannerAd;
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(screen(false));
    await tester.pump();
    expect(requests, 0);
    expect(find.byType(AdWidget), findsNothing);
    await tester.pumpWidget(screen(true));
    await tester.pump();
    expect(requests, 1);
    await tester.pumpWidget(screen(false));
    await tester.pump();
    requested!.listener.onAdLoaded!(requested!);
    await tester.pump();
    expect(find.byType(AdWidget), findsNothing);
  });

  testWidgets('privacy invalidation discards a late SDK load callback', (tester) async {
    final service = _EligibleService();
    BannerAd? requested;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExperimentalInlineAd(
            format: AdExperimentFormat.banner,
            active: true,
            android: true,
            service: service,
            loadAd: (ad) async => requested = ad as BannerAd,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(requested, isNotNull);
    for (final listener in List<VoidCallback>.of(AdConsent.instance.invalidationListeners)) {
      listener();
    }
    requested!.listener.onAdLoaded!(requested!);
    await tester.pump();
    expect(find.byType(AdWidget), findsNothing);
    expect(service.bannerImpressions, 0);
  });
  testWidgets('inactive inline placement has no height', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              ExperimentalInlineAd(format: AdExperimentFormat.banner, active: false),
              Text('Earn'),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(ExperimentalInlineAd)).height, 0);
    expect(find.text('Earn'), findsOneWidget);
  });

  testWidgets('return without a loaded interstitial never blocks navigation', (tester) async {
    final service = AdExperimentService.instance;
    service.applyConfig('{}');
    service.consumeSuccessfulWallpaperAction();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (grid) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(grid).push<void>(
                MaterialPageRoute<void>(
                  builder: (detailContext) => ExperimentalInterstitialReturn(
                    grid: grid,
                    child: Scaffold(
                      body: TextButton(
                        onPressed: () {
                          service.recordSuccessfulWallpaperAction();
                          Navigator.of(detailContext).pop();
                        },
                        child: const Text('Return'),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Browse'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    expect(find.text('Browse'), findsOneWidget);
    expect(service.consumeSuccessfulWallpaperAction(), isFalse);
  });

  testWidgets('route changes during the return delay do not discard the loaded interstitial', (tester) async {
    final service = _EligibleService();
    final ad = _FakeInterstitial();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (grid) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(grid).push<void>(
                MaterialPageRoute<void>(
                  builder: (detailContext) => ExperimentalInterstitialReturn(
                    grid: grid,
                    service: service,
                    android: true,
                    loadAd: (_, callback) async => callback.onAdLoaded(ad),
                    child: Scaffold(
                      body: TextButton(
                        onPressed: () {
                          service.recordSuccessfulWallpaperAction();
                          Navigator.of(detailContext).pop();
                        },
                        child: const Text('Return'),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Browse'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return'));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect((ad.shows, ad.disposals), (1, 0));
    expect(service.permitsCalls, 1);
  });
  testWidgets('pop does not start a fresh interstitial load the return window would discard', (tester) async {
    final service = _EligibleService();
    int requests = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (grid) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(grid).push<void>(
                MaterialPageRoute<void>(
                  builder: (detailContext) => ExperimentalInterstitialReturn(
                    grid: grid,
                    service: service,
                    android: true,
                    loadAd: (_, _) async => requests++,
                    child: Scaffold(
                      body: TextButton(onPressed: () => Navigator.of(detailContext).pop(), child: const Text('Return')),
                    ),
                  ),
                ),
              ),
              child: const Text('Browse'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();

    // The action lands while the app is in the background, so no preload starts.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    service.recordSuccessfulWallpaperAction();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(service.permitsCalls, 0);
    expect(requests, 0);
    expect(find.text('Browse'), findsOneWidget);
  });
}
