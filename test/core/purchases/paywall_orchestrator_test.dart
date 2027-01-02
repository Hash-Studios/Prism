import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/purchases/annual_trial.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/purchases/trial_reminder.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/daily_flow/daily_moment_presentation_gate.dart';
import 'package:Prism/features/premium/views/pages/trial_timeline_page.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

const StoreProduct _annualProduct = StoreProduct('prism_v3_pro_annual', '', '', 39.99, r'$39.99', 'USD');
const StoreProduct _monthlyProduct = StoreProduct('prism_v3_pro_monthly', '', '', 4.99, r'$4.99', 'USD');

class _StubBuildContext extends Fake implements BuildContext {
  _StubBuildContext({required this.mounted});

  @override
  final bool mounted;
}

class _FailingStore extends InMemoryLocalStore {
  bool fail = false;

  /// Runs after each write. The value can be read before the write is done, as on the phone.
  Future<void> Function(String key, Object? value)? afterSet;

  @override
  Future<void> set(String key, Object? value) async {
    if (fail) throw StateError('disk full');
    await super.set(key, value);
    await afterSet?.call(key, value);
  }
}

class _FakeStopwatch implements Stopwatch {
  _FakeStopwatch(this._clock);

  final DateTime Function() _clock;
  DateTime? _startedAt;
  int _accumulatedUs = 0;

  @override
  int get frequency => 1000000;

  @override
  bool get isRunning => _startedAt != null;

  @override
  void start() {
    _startedAt ??= _clock();
  }

  @override
  void stop() {
    if (_startedAt != null) {
      _accumulatedUs += _clock().difference(_startedAt!).inMicroseconds;
      _startedAt = null;
    }
  }

  @override
  void reset() {
    _accumulatedUs = 0;
    if (_startedAt != null) {
      _startedAt = _clock();
    }
  }

  @override
  int get elapsedMicroseconds =>
      _accumulatedUs + (_startedAt == null ? 0 : _clock().difference(_startedAt!).inMicroseconds);

  @override
  int get elapsedMilliseconds => elapsedMicroseconds ~/ 1000;

  @override
  int get elapsedTicks => elapsedMicroseconds;

  @override
  Duration get elapsed => Duration(microseconds: elapsedMicroseconds);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  const purchasesChannel = MethodChannel('purchases_flutter');
  const paywallChannel = MethodChannel('purchases_ui_flutter');
  const messagingChannel = MethodChannel('plugins.flutter.io/firebase_messaging');
  final orchestrator = PaywallOrchestrator.instance;
  late FakeAppAnalytics fakeAnalytics;
  late SettingsLocalDataSource settings;
  late List<String> toasts;
  late Future<bool> Function(BuildContext) originalSignIn;

  setUp(() {
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    fakeAnalytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = fakeAnalytics;
    app_state.prismUser = profileUser();
    originalSignIn = signedInActionSignIn;
    toasts = <String>[];
    orchestrator.guestOfferingOverride = () async => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (
      call,
    ) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map)['msg'] as String);
      return true;
    });
  });

  tearDown(() async {
    final gate = DailyMomentPresentationGate.instance;
    gate.bootstrapReady = false;
    gate.launchIntentsReady = false;
    gate.deepLinkActive = false;
    gate.purchaseActive = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(paywallChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(messagingChannel, null);
    await getIt.reset();
    AnalyticsRuntime.reset();
    signedInActionSignIn = originalSignIn;
    orchestrator.navigatorContext = null;
    orchestrator.rcStopwatchFactory = Stopwatch.new;
    orchestrator.dwellClock = null;
    orchestrator.trialOfferLookupOverride = null;
    orchestrator.guestOfferingOverride = null;
    orchestrator.trialDaysOverride = null;
    app_state.prismUser = profileUser(id: '', loggedIn: false);
  });

  group('present', () {
    Future<CoinsTestBackend> installPaywall({
      required Future<String> Function() present,
      bool paid = true,
      bool confirmed = true,
      bool emitPurchase = false,
      bool loginFails = false,
      bool includeV3 = true,
      bool offeringsFail = false,
      Future<void> Function()? beforePlacementReply,
      Future<Object?> Function(Map<String, Object?> offers)? offeringsReply,
      void Function(MethodCall)? onPaywallCall,
      void Function(MethodCall)? onPurchaseCall,
      void Function()? onCustomerInfoCall,
      Future<Object?> Function(Map<String, Object?> customer)? purchaseReply,
      bool purchaseSucceeds = false,
      bool purchaseThrows = false,
      PlatformException? purchaseException,
      int? paywallPurchaseErrorCode,
      List<MethodCall> laterPaywallEvents = const <MethodCall>[],
      String legacyOffering = 'v3_default',
      Map<String, Object?>? annualProduct,
      String? placementOffering,
      bool placementThrows = false,
      Object? Function()? placementReply,
      Map<String, Object?>? emittedPackage,
    }) async {
      final backend = CoinsTestBackend();
      await backend.install();
      backend.onCall = (_, _) async => confirmed
          ? <String, Object?>{'premium': paid, 'subscriptionTier': paid ? 'pro' : 'free'}
          : <String, Object?>{};
      final entitlement = <String, Object?>{
        'identifier': 'prism_v3_pro_access',
        'isActive': true,
        'willRenew': true,
        'latestPurchaseDate': '2026-10-01T00:00:00Z',
        'originalPurchaseDate': '2026-10-01T00:00:00Z',
        'productIdentifier': 'prism_pro_yearly',
        'isSandbox': false,
        'expirationDate': '2027-10-01T00:00:00Z',
      };
      final customer = <String, Object?>{
        'entitlements': <String, Object?>{
          'all': <String, Object?>{if (paid) 'prism_v3_pro_access': entitlement},
          'active': <String, Object?>{if (paid) 'prism_v3_pro_access': entitlement},
        },
        'allPurchaseDates': <String, Object?>{},
        'activeSubscriptions': <String>[],
        'allPurchasedProductIdentifiers': <String>[],
        'nonSubscriptionTransactions': <Object?>[],
        'firstSeen': '',
        'originalAppUserId': backend.userId,
        'allExpirationDates': <String, Object?>{},
        'requestDate': '',
      };
      final offering = <String, Object?>{
        'identifier': legacyOffering,
        'serverDescription': '',
        'metadata': <String, Object?>{},
        'availablePackages': <Object?>[],
      };
      final Map<String, Object?>? annualPackage = annualProduct == null
          ? null
          : <String, Object?>{
              'identifier': 'annual',
              'packageType': 'ANNUAL',
              'product': annualProduct,
              'presentedOfferingContext': <String, Object?>{'offeringIdentifier': 'v3_default'},
            };
      final Map<String, Object?> v3Offering = <String, Object?>{
        ...offering,
        'identifier': 'v3_default',
        'availablePackages': annualPackage == null ? <Object?>[] : <Object?>[annualPackage],
        'annual': annualPackage,
      };
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
          StandardMessageCodec(),
        ),
        (message) async {
          final arguments = (message! as List<Object?>).first! as Map<Object?, Object?>;
          return <Object?>[await backend.onCall(arguments['functionName']! as String, <String, dynamic>{})];
        },
      );
      messenger.setMockMethodCallHandler(purchasesChannel, (call) async {
        switch (call.method) {
          case 'logIn':
            if (loginFails) throw PlatformException(code: 'login_failed');
            return <String, Object?>{'customerInfo': customer, 'created': false};
          case 'getCurrentOfferingForPlacement':
            await beforePlacementReply?.call();
            if (placementThrows) throw PlatformException(code: 'placement_failed');
            if (placementReply != null) return placementReply();
            final String placed = placementOffering ?? legacyOffering;
            return placed == 'v3_default' ? v3Offering : <String, Object?>{...offering, 'identifier': placed};
          case 'getOfferings':
            if (offeringsFail) throw PlatformException(code: 'offerings_failed');
            final Map<String, Object?> offers = <String, Object?>{
              'all': <String, Object?>{legacyOffering: offering, if (includeV3) 'v3_default': v3Offering},
              'current': offering,
            };
            return offeringsReply == null ? offers : offeringsReply(offers);
          case 'getCustomerInfo':
            onCustomerInfoCall?.call();
            return customer;
          case 'purchasePackage':
            onPurchaseCall?.call(call);
            if (purchaseThrows) throw StateError('native purchase bridge failed');
            if (purchaseException != null) throw purchaseException;
            if (purchaseReply != null) return purchaseReply(customer);
            if (!purchaseSucceeds) return null;
            return <String, Object?>{
              'customerInfo': customer,
              'transaction': <String, Object?>{
                'transactionIdentifier': 'trial-tx',
                'productIdentifier': 'prism_pro_yearly',
                'purchaseDate': '2026-10-19T00:00:00Z',
              },
            };
          default:
            return null;
        }
      });
      messenger.setMockMethodCallHandler(paywallChannel, (call) async {
        onPaywallCall?.call(call);
        final id = (call.arguments as Map<Object?, Object?>?)?['presentationId'];
        final channel = 'com.revenuecat.purchasesui/PresentedPaywall/$id';
        const codec = StandardMethodCodec();
        Future<void> emit(String method, Object? arguments) {
          final completed = Completer<void>();
          ServicesBinding.instance.channelBuffers.push(
            channel,
            codec.encodeMethodCall(MethodCall(method, arguments)),
            (_) => completed.complete(),
          );
          return completed.future;
        }

        if (paywallPurchaseErrorCode != null) {
          await emit('onPurchaseError', <String, Object?>{
            'code': paywallPurchaseErrorCode,
            'message': 'The payment is pending.',
            'underlyingErrorMessage': '',
            'readableErrorCode': 'PAYMENT_PENDING_ERROR',
          });
        }
        if (emitPurchase) {
          final String emittedProductId =
              (emittedPackage?['product'] as Map<String, Object?>?)?['identifier'] as String? ?? 'prism_pro_yearly';
          await emit(
            'onPurchaseStarted',
            emittedPackage ??
                <String, Object?>{
                  'identifier': 'annual',
                  'packageType': 'ANNUAL',
                  'presentedOfferingContext': <String, Object?>{'offeringIdentifier': 'v3_default'},
                  'product': <String, Object?>{
                    'identifier': 'prism_pro_yearly',
                    'description': '',
                    'title': '',
                    'price': 499,
                    'priceString': '499',
                    'currencyCode': 'INR',
                  },
                },
          );
          for (var duplicate = 0; duplicate < 2; duplicate++) {
            await emit('onPurchaseCompleted', <String, Object?>{
              'customerInfo': customer,
              'storeTransaction': <String, Object?>{
                'transactionIdentifier': 'tx-one',
                'productIdentifier': emittedProductId,
                'purchaseDate': '2026-10-19T00:00:00Z',
              },
            });
          }
        }
        for (final event in laterPaywallEvents) {
          await emit(event.method, event.arguments);
        }
        return present();
      });
      return backend;
    }

    /// A realistic v3 offering. [weekly] adds the weekly and lifetime packages and leaves out monthly.
    Map<String, Object?> v3OfferingJson(String id, {Map<String, Object?>? annualProduct, bool weekly = false}) {
      final Map<String, Object?> context = <String, Object?>{
        'offeringIdentifier': id,
        'placementIdentifier': 'pro_paywall',
      };
      Map<String, Object?> product(String productId, num price) => <String, Object?>{
        'identifier': productId,
        'description': '',
        'title': '',
        'price': price,
        'priceString': '\$$price',
        'currencyCode': 'USD',
      };
      Map<String, Object?> package(String identifier, String type, Map<String, Object?> product) => <String, Object?>{
        'identifier': identifier,
        'packageType': type,
        'product': product,
        'presentedOfferingContext': context,
      };
      final Map<String, Object?>? weeklyPackage = weekly
          ? package(r'$rc_weekly', 'WEEKLY', product('prism_v3_pro_weekly', 4.99))
          : null;
      final Map<String, Object?>? annualPackage = annualProduct == null
          ? null
          : package(r'$rc_annual', 'ANNUAL', annualProduct);
      final Map<String, Object?>? lifetimePackage = weekly
          ? package(r'$rc_lifetime', 'LIFETIME', product('prism_v3_pro_lifetime', 79.99))
          : null;
      return <String, Object?>{
        'identifier': id,
        'serverDescription': '',
        'metadata': <String, Object?>{},
        'availablePackages': <Object?>[
          if (weeklyPackage != null) weeklyPackage,
          if (annualPackage != null) annualPackage,
          if (lifetimePackage != null) lifetimePackage,
        ],
        'weekly': weeklyPackage,
        'annual': annualPackage,
        'lifetime': lifetimePackage,
      };
    }

    void expectWeeklyContext(Object? arguments) {
      final Map<Object?, Object?> args = arguments! as Map<Object?, Object?>;
      expect(args['offeringIdentifier'], 'v3_weekly');
      final Map<Object?, Object?> context = args['presentedOfferingContext']! as Map<Object?, Object?>;
      expect(context['offeringIdentifier'], 'v3_weekly');
      expect(context['placementIdentifier'], 'pro_paywall');
    }

    Future<String?> presentedOffering({String? placementOffering, bool placementThrows = false}) async {
      String? selected;
      await installPaywall(
        legacyOffering: 'default',
        placementOffering: placementOffering,
        placementThrows: placementThrows,
        onPaywallCall: (call) => selected = (call.arguments as Map)['offeringIdentifier'] as String?,
        present: () async => 'CANCELLED',
      );
      await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
      return selected;
    }

    test('placement v3_weekly is the offering the paywall shows', () async {
      expect(await presentedOffering(placementOffering: 'v3_weekly'), 'v3_weekly');
    });

    test('placement returning the legacy default falls back to v3_default', () async {
      expect(await presentedOffering(placementOffering: 'default'), 'v3_default');
    });

    test('a placement error falls back to v3_default', () async {
      expect(await presentedOffering(placementThrows: true), 'v3_default');
    });

    test('a malformed placement payload falls back to v3_default', () async {
      String? selected;
      await installPaywall(
        placementReply: () => <String, Object?>{'identifier': 123},
        onPaywallCall: (call) => selected = (call.arguments as Map)['offeringIdentifier'] as String?,
        present: () async => 'CANCELLED',
      );

      await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');

      expect(selected, 'v3_default');
    });

    test('v3_weekly shows with its presented context and a weekly purchase is recorded', () async {
      final Map<String, Object?> weekly = v3OfferingJson('v3_weekly', weekly: true);
      Object? paywallArguments;
      await installPaywall(
        placementReply: () => weekly,
        emitPurchase: true,
        emittedPackage: weekly['weekly']! as Map<String, Object?>,
        onPaywallCall: (call) => paywallArguments = call.arguments,
        present: () async => 'PURCHASED',
      );

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.purchased,
      );
      await AnalyticsRuntime.instance.flush();

      expectWeeklyContext(paywallArguments);
      expect(fakeAnalytics.events.whereType<PurchaseVerifiedEvent>().single.productId, 'prism_v3_pro_weekly');
      final SubscriptionConversionEvent conversion = fakeAnalytics.events
          .whereType<SubscriptionConversionEvent>()
          .single;
      expect(conversion.productId, 'prism_v3_pro_weekly');
      expect(conversion.packageType, 'weekly');
      expect(conversion.subscriptionTier, 'pro');
      expect(conversion.freeTrial, isFalse);
    });

    test('asks the pro_paywall placement once and skips the catalog when it returns a v3 offering', () async {
      var placementCalls = 0;
      var offeringsCalls = 0;
      await installPaywall(
        present: () async => 'CANCELLED',
        beforePlacementReply: () async => placementCalls++,
        offeringsReply: (offers) async {
          offeringsCalls++;
          return offers;
        },
      );
      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.cancelled,
      );
      expect(placementCalls, 1);
      expect(offeringsCalls, 0);
    });

    test('daily moment waits until a presented purchase is dismissed', () async {
      final gate = DailyMomentPresentationGate.instance;
      gate.bootstrapReady = true;
      gate.launchIntentsReady = true;
      gate.deepLinkActive = false;
      final entered = Completer<void>();
      final dismissed = Completer<String>();
      await installPaywall(
        present: () {
          entered.complete();
          return dismissed.future;
        },
      );
      final result = orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
      await entered.future;
      expect(gate.canShow, isFalse);
      dismissed.complete('CANCELLED');
      await result;
      expect(gate.canShow, isTrue);
      gate.bootstrapReady = false;
    });

    test('context-free present cannot bypass sign-in or change existing guest access', () async {
      var presented = 0;
      final backend = await installPaywall(
        present: () async {
          presented++;
          return 'PURCHASED';
        },
      );
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      app_state.prismUser.premium = true;
      var syncs = 0;
      backend.onCall = (_, _) {
        syncs++;
        throw StateError('Guests cannot sync paid server access.');
      };
      final storeCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (
        call,
      ) async {
        storeCalls.add(call.method);
        return null;
      });

      final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
      await AnalyticsRuntime.instance.flush();

      expect(result, PaywallResultValue.guestSignInRequired);
      expect(result.indicatesPurchase, isFalse);
      expect(app_state.prismUser.premium, isTrue);
      expect(syncs, 0);
      expect(presented, 0);
      expect(storeCalls, isEmpty);
      expect(toasts, isEmpty);
      expect(fakeAnalytics.events.whereType<PaywallImpressionEvent>(), isEmpty);
    });

    for (final direct in [false, true]) {
      testWidgets(
        '${direct ? 'present with context' : 'presentOrRequireSignIn'} cancellation never touches the store',
        (tester) async {
          app_state.prismUser = profileUser(id: '', loggedIn: false);
          final storeCalls = <String>[];
          final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(purchasesChannel, (call) async {
            storeCalls.add(call.method);
            return null;
          });
          messenger.setMockMethodCallHandler(paywallChannel, (call) async {
            storeCalls.add(call.method);
            return null;
          });
          late BuildContext context;
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (value) {
                  context = value;
                  return const SizedBox();
                },
              ),
            ),
          );
          final result = direct
              ? orchestrator.present(context: context, placement: PaywallPlacement.mainUpsell, source: 'test')
              : orchestrator.presentOrRequireSignIn(context, placement: PaywallPlacement.mainUpsell, source: 'test');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Continue with Google'), findsOneWidget);
          expect(orchestrator.presenting.value, isTrue);
          expect(DailyMomentPresentationGate.instance.purchaseActive, isTrue);
          expect(storeCalls, isEmpty);
          await tester.tap(find.text('Not now'));
          await tester.pumpAndSettle();
          expect(await result, direct ? PaywallResultValue.guestSignInRequired : null);
          expect(orchestrator.presenting.value, isFalse);
          expect(DailyMomentPresentationGate.instance.purchaseActive, isFalse);
          expect(storeCalls, isEmpty);
          expect(fakeAnalytics.events.whereType<PaywallImpressionEvent>(), isEmpty);
        },
      );
    }

    group('guest plans', () {
      const Offering plans = Offering(
        'v3_default',
        '',
        <String, Object>{},
        <Package>[],
        annual: Package(
          r'$rc_annual',
          PackageType.annual,
          _annualProduct,
          PresentedOfferingContext('v3_default', null, null),
        ),
        monthly: Package(
          r'$rc_monthly',
          PackageType.monthly,
          _monthlyProduct,
          PresentedOfferingContext('v3_default', null, null),
        ),
      );
      late BuildContext context;
      late int signIns;

      Future<void> pumpGuest(WidgetTester tester) async {
        app_state.prismUser = profileUser(id: '', loggedIn: false);
        signIns = 0;
        signedInActionSignIn = (_) async {
          signIns++;
          return false;
        };
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (value) {
                context = value;
                return const SizedBox();
              },
            ),
          ),
        );
      }

      Future<PaywallResultValue?> open() =>
          orchestrator.presentOrRequireSignIn(context, placement: PaywallPlacement.mainUpsell, source: 'test');

      testWidgets('a guest sees the store prices first and signs in only to go on', (tester) async {
        orchestrator.guestOfferingOverride = () async => plans;
        await pumpGuest(tester);
        final result = open();
        await tester.pumpAndSettle();

        expect(find.text('Yearly plan'), findsOneWidget);
        expect(find.text(r'$39.99'), findsOneWidget);
        expect(find.text('Monthly plan'), findsOneWidget);
        expect(find.text(r'$4.99'), findsOneWidget);
        expect(signIns, 0);

        await tester.tap(find.text('Sign in to continue'));
        await tester.pumpAndSettle();
        expect(signIns, 1);
        expect(await result, isNull);
      });

      testWidgets('closing the prices does not ask for sign-in', (tester) async {
        orchestrator.guestOfferingOverride = () async => plans;
        await pumpGuest(tester);
        final result = open();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('Yearly plan'))).pop();
        await tester.pumpAndSettle();

        expect(await result, isNull);
        expect(signIns, 0);
        expect(orchestrator.presenting.value, isFalse);
      });

      testWidgets('without prices the guest goes straight to sign-in', (tester) async {
        orchestrator.guestOfferingOverride = () async => throw StateError('store offline');
        await pumpGuest(tester);
        expect(await open(), isNull);
        expect(signIns, 1);
      });

      testWidgets('a second tap while prices load opens one sheet', (tester) async {
        final prices = Completer<Offering?>();
        orchestrator.guestOfferingOverride = () => prices.future;
        await pumpGuest(tester);
        final first = open();
        expect(await open(), isNull);
        prices.complete(plans);
        await tester.pumpAndSettle();
        expect(find.text('Yearly plan'), findsOneWidget);
        Navigator.of(tester.element(find.text('Yearly plan'))).pop();
        await tester.pumpAndSettle();
        expect(await first, isNull);
      });

      for (final Offering? loaded in <Offering?>[plans, null]) {
        testWidgets('${loaded == null ? 'no prices' : 'prices'} after another sheet opened add no second sheet', (
          tester,
        ) async {
          final prices = Completer<Offering?>();
          orchestrator.guestOfferingOverride = () => prices.future;
          await pumpGuest(tester);
          final result = open();
          // Restore purchases stays active while the prices load, and it opens the sign-in sheet.
          unawaited(showModalBottomSheet<void>(context: context, builder: (_) => const Text('Restore sign-in')));
          await tester.pumpAndSettle();
          prices.complete(loaded);
          await tester.pumpAndSettle();

          expect(find.text('Restore sign-in'), findsOneWidget);
          expect(find.text('Yearly plan'), findsNothing);
          expect(signIns, 0);
          expect(await result, isNull);
          expect(orchestrator.presenting.value, isFalse);
        });
      }

      testWidgets('long prices fit at the largest text size on a small phone', (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        orchestrator.guestOfferingOverride = () async => const Offering(
          'v3_default',
          '',
          <String, Object>{},
          <Package>[],
          annual: Package(
            r'$rc_annual',
            PackageType.annual,
            StoreProduct('prism_v3_pro_annual', '', '', 699000, 'Rp 699.000', 'IDR'),
            PresentedOfferingContext('v3_default', null, null),
          ),
        );
        await pumpGuest(tester);
        final result = open();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.text('Yearly plan')).width, greaterThan(120));
        Navigator.of(tester.element(find.text('Yearly plan'))).pop();
        await tester.pumpAndSettle();
        expect(await result, isNull);
      });
    });

    testWidgets('overlapping sign-in refusals and errors release both presentation gates', (tester) async {
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      );
      final firstSignIn = Completer<bool>();
      final secondSignIn = Completer<bool>();
      var attempts = 0;
      signedInActionSignIn = (_) => ++attempts == 1 ? firstSignIn.future : secondSignIn.future;
      final first = orchestrator.present(context: context, placement: PaywallPlacement.mainUpsell, source: 'test');
      await tester.pump();
      final second = orchestrator.presentOrRequireSignIn(
        context,
        placement: PaywallPlacement.mainUpsell,
        source: 'test',
      );
      await tester.pump();
      expect(orchestrator.presenting.value, isTrue);
      expect(DailyMomentPresentationGate.instance.purchaseActive, isTrue);
      firstSignIn.complete(false);
      expect(await first, PaywallResultValue.guestSignInRequired);
      expect(orchestrator.presenting.value, isTrue);
      expect(DailyMomentPresentationGate.instance.purchaseActive, isTrue);
      secondSignIn.complete(false);
      expect(await second, isNull);
      expect(orchestrator.presenting.value, isFalse);
      expect(DailyMomentPresentationGate.instance.purchaseActive, isFalse);

      signedInActionSignIn = (_) async => throw StateError('sign-in failed');
      await expectLater(
        orchestrator.presentOrRequireSignIn(context, placement: PaywallPlacement.mainUpsell, source: 'test'),
        throwsStateError,
      );
      expect(orchestrator.presenting.value, isFalse);
      expect(DailyMomentPresentationGate.instance.purchaseActive, isFalse);
    });

    testWidgets('completed sign-in presents against the signed-in account', (tester) async {
      var presented = 0;
      await installPaywall(
        present: () async {
          presented++;
          return 'CANCELLED';
        },
      );
      final account = app_state.prismUser;
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      signedInActionSignIn = (_) async {
        app_state.prismUser = account;
        return true;
      };
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (value) {
              context = value;
              return const SizedBox();
            },
          ),
        ),
      );

      final result = await tester.runAsync(
        () => orchestrator.presentOrRequireSignIn(context, placement: PaywallPlacement.mainUpsell, source: 'test'),
      );

      expect(result, PaywallResultValue.cancelled);
      expect(presented, 1);
      expect(app_state.prismUser.id, account.id);
    });

    for (final sdkResult in <String>['PURCHASED', 'RESTORED']) {
      test('an unconfirmed $sdkResult does not report completion and keeps the receipt result once', () async {
        await installPaywall(present: () async => sdkResult, confirmed: false);

        final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
        await AnalyticsRuntime.instance.flush();

        expect(result, PaywallResultValue.error);
        expect(toasts, <String>['Your purchase is saved. Pro can take a minute to unlock.']);
        final events = fakeAnalytics.events.whereType<PaywallResultEvent>().toList();
        expect(events, hasLength(1));
        expect(
          events.single.result,
          sdkResult == 'PURCHASED' ? PaywallResultValue.purchased : PaywallResultValue.restored,
        );
        expect(events.single.entitlementSynced, 0);
      });
    }

    test('uses the preferred Spanish locale for an unconfirmed purchase toast', () async {
      final TestPlatformDispatcher dispatcher = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
      dispatcher.localesTestValue = const <Locale>[Locale('fr'), Locale('es', 'MX')];
      addTearDown(dispatcher.clearLocalesTestValue);
      await installPaywall(present: () async => 'PURCHASED', confirmed: false);

      final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');

      expect(result, PaywallResultValue.error);
      expect(toasts, <String>['Tu compra está guardada. Pro puede tardar un minuto en activarse.']);
    });

    test('a confirmed purchase reports completion and clears the upsell counter', () async {
      await installPaywall(present: () async => 'PURCHASED');
      await settings.set('paywall_ad_watch_count', 3);

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.purchased,
      );
      await AnalyticsRuntime.instance.flush();
      expect(settings.get<int>('paywall_ad_watch_count', defaultValue: -1), 0);
      expect(fakeAnalytics.events.whereType<PaywallResultEvent>().single.entitlementSynced, 1);
      expect(toasts, isEmpty);
    });

    test('receipt and conversion are recorded once while server confirmation retries', () async {
      final backend = await installPaywall(present: () async => 'PURCHASED', emitPurchase: true);
      var syncs = 0;
      backend.onCall = (_, _) async => <String, Object?>{
        'premium': ++syncs > 1,
        'subscriptionTier': syncs > 1 ? 'pro' : 'free',
      };

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.purchased,
      );
      await AnalyticsRuntime.instance.flush();

      expect(syncs, 2);
      expect(fakeAnalytics.events.whereType<PurchaseVerifiedEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<SubscriptionConversionEvent>(), hasLength(1));
      expect(fakeAnalytics.events.whereType<RevenueRecordedEvent>(), isEmpty);
      expect(fakeAnalytics.events.whereType<PaywallResultEvent>(), hasLength(1));
    });

    test('a cancelled paywall does not wait for paid entitlement confirmation', () async {
      final backend = await installPaywall(present: () async => 'CANCELLED');
      var syncs = 0;
      backend.onCall = (_, _) async {
        syncs++;
        return <String, Object?>{'premium': false, 'subscriptionTier': 'free'};
      };

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.cancelled,
      );
      expect(syncs, 0);
      expect(toasts, isEmpty);
    });

    test('a failed account login never presents the paywall', () async {
      var presented = false;
      await installPaywall(
        loginFails: true,
        present: () async {
          presented = true;
          return 'PURCHASED';
        },
      );

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.rcError,
      );
      expect(presented, isFalse);
    });

    test('a purchase of the previous account cannot sync or complete as the new account', () async {
      final presented = Completer<void>();
      final dismissed = Completer<String>();
      final backend = await installPaywall(
        present: () {
          presented.complete();
          return dismissed.future;
        },
      );
      var syncs = 0;
      backend.onCall = (_, _) async {
        syncs++;
        return <String, Object?>{'premium': true, 'subscriptionTier': 'pro'};
      };
      final result = orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
      await presented.future;
      app_state.prismUser = profileUser(premium: true)..id = 'different-user';
      dismissed.complete('PURCHASED');

      expect(await result, PaywallResultValue.error);
      await AnalyticsRuntime.instance.flush();
      expect(syncs, 0);
      expect(toasts, isEmpty);
      expect(fakeAnalytics.events.whereType<PaywallResultEvent>().single.entitlementSynced, 0);
    });

    test('a failed paywall of the previous account is silent after changing accounts', () async {
      final presented = Completer<void>();
      final dismissed = Completer<String>();
      await installPaywall(
        present: () {
          presented.complete();
          return dismissed.future;
        },
      );
      final result = orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
      await presented.future;
      app_state.prismUser = profileUser()..id = 'different-user';
      dismissed.completeError(PlatformException(code: 'paywall_failed'));

      expect(await result, PaywallResultValue.error);
      expect(toasts, isEmpty);
    });

    for (final sdkResult in <String>['NOT_PRESENTED', 'ERROR']) {
      test('a stale $sdkResult result does not show an unavailable toast', () async {
        final presented = Completer<void>();
        final dismissed = Completer<String>();
        await installPaywall(
          present: () {
            presented.complete();
            return dismissed.future;
          },
        );
        final result = orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
        await presented.future;
        app_state.prismUser = profileUser()..id = 'different-user';
        dismissed.complete(sdkResult);

        expect(await result, PaywallResultValue.error);
        await AnalyticsRuntime.instance.flush();
        expect(fakeAnalytics.events.whereType<PaywallResultEvent>(), hasLength(1));
        expect(toasts, isEmpty);
      });
    }

    test('v3 overrides the legacy placement and current offering', () async {
      String? selectedOffering;
      await installPaywall(
        legacyOffering: 'default',
        onPaywallCall: (call) {
          selectedOffering = (call.arguments as Map)['offeringIdentifier'] as String?;
        },
        present: () async => 'CANCELLED',
      );

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.cancelled,
      );
      expect(selectedOffering, 'v3_default');
    });

    test('an offerings fetch failure never uses the legacy placement offering', () async {
      var presented = false;
      await installPaywall(
        offeringsFail: true,
        legacyOffering: 'default',
        present: () async {
          presented = true;
          return 'PURCHASED';
        },
      );

      expect(
        await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test'),
        PaywallResultValue.noOffering,
      );
      expect(presented, isFalse);
    });

    for (final legacyOffering in <String>['default', 'ultra', 'other-offering']) {
      test('missing v3 never presents $legacyOffering from placement or current offering', () async {
        var presented = false;
        await installPaywall(
          includeV3: false,
          legacyOffering: legacyOffering,
          present: () async {
            presented = true;
            return 'PURCHASED';
          },
        );

        final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
        await AnalyticsRuntime.instance.flush();

        expect(result, PaywallResultValue.noOffering);
        expect(presented, isFalse);
        expect(toasts, hasLength(1));
        expect(fakeAnalytics.events.whereType<PaywallResultEvent>().single.result, PaywallResultValue.noOffering);
      });
    }

    group('a pending payment (#527)', () {
      test('says the payment is pending, not that plans are unavailable', () async {
        var syncCalls = 0;
        final backend = await installPaywall(
          present: () async => 'ERROR',
          paywallPurchaseErrorCode: PurchasesErrorCode.paymentPendingError.index,
        );
        backend.onCall = (_, _) async {
          syncCalls++;
          return <String, Object?>{'premium': true, 'subscriptionTier': 'pro'};
        };

        final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
        await AnalyticsRuntime.instance.flush();

        expect(result, PaywallResultValue.paymentPending);
        expect(toasts, <String>['Your payment is pending. Pro unlocks when the payment goes through.']);
        expect(syncCalls, 0);
        expect(fakeAnalytics.events.whereType<PaywallResultEvent>().map((e) => e.result), <PaywallResultValue>[
          PaywallResultValue.paymentPending,
        ]);
      });

      for (final method in <String>['onPurchaseError', 'onRestoreError']) {
        test('a later $method replaces a pending error in the same paywall', () async {
          await installPaywall(
            present: () async => 'ERROR',
            paywallPurchaseErrorCode: PurchasesErrorCode.paymentPendingError.index,
            laterPaywallEvents: <MethodCall>[
              MethodCall(method, <String, Object?>{
                'code': PurchasesErrorCode.storeProblemError.index,
                'message': 'The store is unavailable.',
                'underlyingErrorMessage': '',
                'readableErrorCode': 'STORE_PROBLEM_ERROR',
              }),
            ],
          );

          final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');
          await AnalyticsRuntime.instance.flush();

          expect(result, PaywallResultValue.error);
          expect(toasts, isEmpty);
          expect(fakeAnalytics.events.whereType<PaywallResultEvent>().single.result, PaywallResultValue.error);
        });
      }

      test('another purchase error stays an error with no pending message', () async {
        await installPaywall(
          present: () async => 'ERROR',
          paywallPurchaseErrorCode: PurchasesErrorCode.storeProblemError.index,
        );

        final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');

        expect(result, PaywallResultValue.error);
        expect(toasts, isEmpty);
      });
    });

    group('paywall_result.duration_ms (B2)', () {
      test(
        'RevenueCat paywall duration uses Stopwatch across Android lifecycle pause and excludes trialOffer and entitlement checks',
        () async {
          DateTime now = DateTime.utc(2026, 6, 1, 12);
          orchestrator.rcStopwatchFactory = () => _FakeStopwatch(() => now);
          orchestrator.trialOfferLookupOverride = (_) async {
            now = now.add(const Duration(milliseconds: 500));
            return (offer: null, reason: TrialUnavailableReason.noTrialOffer);
          };
          final CoinsTestBackend backend = await installPaywall(
            paid: true,
            confirmed: true,
            present: () async {
              WidgetsBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.paused);
              now = now.add(const Duration(milliseconds: 2400));
              WidgetsBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
              return 'PURCHASED';
            },
          );
          backend.onCall = (_, _) async {
            now = now.add(const Duration(milliseconds: 900));
            return <String, Object?>{'premium': true, 'subscriptionTier': 'pro'};
          };

          final PaywallResultValue result = await orchestrator.present(
            placement: PaywallPlacement.mainUpsell,
            source: 'test',
          );
          await AnalyticsRuntime.instance.flush();

          expect(result, PaywallResultValue.purchased);
          final PaywallResultEvent event = fakeAnalytics.events.whereType<PaywallResultEvent>().single;
          expect(event.durationMs, 2400);
        },
      );

      test('real Stopwatch keeps counting when app lifecycle pauses during native PaywallActivity', () async {
        await installPaywall(
          present: () async {
            WidgetsBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.paused);
            await Future<void>.delayed(const Duration(milliseconds: 35));
            WidgetsBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            return 'CANCELLED';
          },
        );

        final PaywallResultValue result = await orchestrator.present(
          placement: PaywallPlacement.mainUpsell,
          source: 'test',
        );
        await AnalyticsRuntime.instance.flush();

        expect(result, PaywallResultValue.cancelled);
        final PaywallResultEvent event = fakeAnalytics.events.whereType<PaywallResultEvent>().single;
        expect(event.durationMs, greaterThanOrEqualTo(20));
      });
    });

    test('tells the user when no paywall can be shown', () async {
      final result = await orchestrator.present(placement: PaywallPlacement.lowBalance, source: 'test');
      final AppLocalizations messages = await loadAppLocalizations(WidgetsBinding.instance.platformDispatcher.locale);

      expect(const <PaywallResultValue>{
        PaywallResultValue.notPresented,
        PaywallResultValue.noOffering,
        PaywallResultValue.rcError,
      }, contains(result));
      expect(toasts, <String>[messages.premiumPagePlansUnavailable]);
    });

    test('a paywall that Prism opened by itself says nothing when no plans load', () async {
      final result = await orchestrator.present(
        placement: PaywallPlacement.mainUpsell,
        source: 'test',
        quietWhenUnavailable: true,
      );
      expect(result.indicatesPurchase, isFalse);
      expect(toasts, isEmpty);

      // A person-opened paywall right after still reports the error.
      final manual = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'manual');
      final AppLocalizations messages = await loadAppLocalizations(WidgetsBinding.instance.platformDispatcher.locale);
      expect(manual.indicatesPurchase, isFalse);
      expect(toasts, <String>[messages.premiumPagePlansUnavailable]);
    });

    for (final (String sdkResult, int calls) in <(String, int)>[('CANCELLED', 1), ('ERROR', 1), ('NOT_PRESENTED', 0)]) {
      test('reports that the paywall was on screen for $sdkResult: $calls', () async {
        await installPaywall(present: () async => sdkResult);
        int presented = 0;
        await orchestrator.present(
          placement: PaywallPlacement.mainUpsell,
          source: 'test',
          quietWhenUnavailable: true,
          onPresented: () => presented++,
        );
        expect(presented, calls);
      });
    }

    for (final (String name, Future<String> Function() reply, bool shown)
        in <(String, Future<String> Function(), bool)>[
          ('closed', () async => 'CANCELLED', true),
          ('not presented', () async => 'NOT_PRESENTED', false),
          ('failed to open', () async => throw PlatformException(code: 'no_activity'), false),
        ]) {
      testWidgets('the first-wallpaper paywall is stored as shown while the native page is open: $name', (
        tester,
      ) async {
        FirstWallpaperPaywall.resetSession();
        StartupModalSlot.reset();
        bool isDue() => settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false);
        bool? dueWhileOpen;
        await installPaywall(
          present: () {
            dueWhileOpen = isDue();
            return reply();
          },
        );
        await FirstWallpaperPaywall.arm(settings);
        await tester.pumpWidget(const SizedBox());
        final BuildContext context = tester.element(find.byType(SizedBox));

        final bool? result = await tester.runAsync(() => FirstWallpaperPaywall.maybeShow(context, source: 'test'));

        expect(dueWhileOpen, isFalse, reason: 'the phone can end the app while the page is open');
        expect(result, shown);
        expect(isDue(), !shown);
      });
    }

    testWidgets('the first-wallpaper paywall stays due when the page did not open and storing that fails', (
      tester,
    ) async {
      FirstWallpaperPaywall.resetSession();
      StartupModalSlot.reset();
      final _FailingStore store = _FailingStore();
      await getIt.unregister<SettingsLocalDataSource>();
      settings = SettingsLocalDataSource(store);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      String reply = 'NOT_PRESENTED';
      int opened = 0;
      await installPaywall(
        present: () async {
          opened++;
          store.fail = reply == 'NOT_PRESENTED';
          return reply;
        },
      );
      await FirstWallpaperPaywall.arm(settings);
      await tester.pumpWidget(const SizedBox());
      final BuildContext context = tester.element(find.byType(SizedBox));
      Future<bool?> show() => tester.runAsync(() => FirstWallpaperPaywall.maybeShow(context, source: 'test'));

      expect(await show(), isFalse);
      store.fail = false;
      reply = 'CANCELLED';
      expect(await show(), isTrue);
      expect(await show(), isFalse);
      expect(opened, 2);
    });

    testWidgets('who saw the first-wallpaper paywall is stored while the page is open, also behind a slow write', (
      tester,
    ) async {
      FirstWallpaperPaywall.resetSession();
      StartupModalSlot.reset();
      final _FailingStore store = _FailingStore();
      await getIt.unregister<SettingsLocalDataSource>();
      settings = SettingsLocalDataSource(store);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      late Completer<void> slowWrite;
      String? seenWhileOpen;
      await installPaywall(
        present: () async {
          seenWhileOpen = settings.get<String>(FirstWallpaperPaywall.seenKey, defaultValue: '');
          slowWrite.complete();
          return 'CANCELLED';
        },
      );
      await FirstWallpaperPaywall.arm(settings);
      store.afterSet = (key, value) async {
        if (key == PersistenceKeys.settings(FirstWallpaperPaywall.dueKey)) await slowWrite.future;
      };
      await tester.pumpWidget(const SizedBox());
      final BuildContext context = tester.element(find.byType(SizedBox));

      final bool? result = await tester.runAsync(() {
        slowWrite = Completer<void>();
        return FirstWallpaperPaywall.maybeShow(context, source: 'test');
      });
      expect(result, isTrue);
      expect(seenWhileOpen, app_state.prismUser.id);
    });

    testWidgets('a sign-out while the paywall is made due again still takes it back', (tester) async {
      FirstWallpaperPaywall.resetSession();
      StartupModalSlot.reset();
      final _FailingStore store = _FailingStore();
      await getIt.unregister<SettingsLocalDataSource>();
      settings = SettingsLocalDataSource(store);
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      await installPaywall(present: () async => 'NOT_PRESENTED');
      await FirstWallpaperPaywall.arm(settings);
      bool signedOut = false;
      store.afterSet = (key, value) async {
        if (key != PersistenceKeys.settings(FirstWallpaperPaywall.seenKey) || value != '') return;
        signedOut = true;
        app_state.prismUser = profileUser(id: '', loggedIn: false);
        await FirstWallpaperPaywall.disarm(settings);
      };
      await tester.pumpWidget(const SizedBox());
      final BuildContext context = tester.element(find.byType(SizedBox));

      expect(await tester.runAsync(() => FirstWallpaperPaywall.maybeShow(context, source: 'test')), isFalse);
      expect(signedOut, isTrue);
      expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: true), isFalse);
    });

    testWidgets('an account that signed out before the page failed to open is not remembered as having seen it', (
      tester,
    ) async {
      FirstWallpaperPaywall.resetSession();
      StartupModalSlot.reset();
      late final String ownerId;
      await installPaywall(
        present: () async {
          ownerId = app_state.prismUser.id;
          app_state.prismUser = profileUser(id: '', loggedIn: false);
          await FirstWallpaperPaywall.disarm(settings);
          return 'NOT_PRESENTED';
        },
      );
      await FirstWallpaperPaywall.arm(settings);
      await tester.pumpWidget(const SizedBox());
      final BuildContext context = tester.element(find.byType(SizedBox));

      expect(await tester.runAsync(() => FirstWallpaperPaywall.maybeShow(context, source: 'test')), isFalse);
      expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: true), isFalse);
      expect(settings.get<String>(FirstWallpaperPaywall.seenKey, defaultValue: ''), isNot(contains(ownerId)));
    });

    test('aborts quietly when canPresent turns false while offerings are loading', () async {
      final Completer<void> loadStarted = Completer<void>();
      final Completer<void> finishLoad = Completer<void>();
      var paywallCalls = 0;
      await installPaywall(
        beforePlacementReply: () async {
          loadStarted.complete();
          await finishLoad.future;
        },
        onPaywallCall: (_) => paywallCalls++,
        present: () async => 'CANCELLED',
      );
      bool stillHere = true;

      final Future<PaywallResultValue> pending = orchestrator.present(
        placement: PaywallPlacement.mainUpsell,
        source: 'first_wallpaper_set',
        quietWhenUnavailable: true,
        canPresent: () => stillHere,
      );
      await loadStarted.future;
      stillHere = false;
      finishLoad.complete();

      expect(await pending, PaywallResultValue.notPresented);
      expect(paywallCalls, 0);
      expect(fakeAnalytics.events.whereType<PaywallImpressionEvent>(), isEmpty);
      expect(toasts, isEmpty);
    });

    test('aborts quietly when canPresent turns false while the trial lookup is running', () async {
      final Completer<void> trialStarted = Completer<void>();
      final Completer<void> finishTrial = Completer<void>();
      var paywallCalls = 0;
      await installPaywall(onPaywallCall: (_) => paywallCalls++, present: () async => 'CANCELLED');
      orchestrator.trialOfferLookupOverride = (_) async {
        trialStarted.complete();
        await finishTrial.future;
        return (offer: null, reason: TrialUnavailableReason.ineligible);
      };
      bool stillHere = true;

      final Future<PaywallResultValue> pending = orchestrator.present(
        placement: PaywallPlacement.mainUpsell,
        source: 'first_wallpaper_set',
        quietWhenUnavailable: true,
        canPresent: () => stillHere,
      );
      await trialStarted.future;
      stillHere = false;
      finishTrial.complete();

      expect(await pending, PaywallResultValue.notPresented);
      expect(paywallCalls, 0);
      expect(toasts, isEmpty);
    });

    group('annual trial', () {
      final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

      Map<String, Object?> annualProductJson({int? trialDays}) => <String, Object?>{
        'identifier': 'prism_pro_yearly',
        'description': '',
        'title': '',
        'price': 499,
        'priceString': 'INR 499.00',
        'currencyCode': 'INR',
        if (trialDays != null)
          'defaultOption': <String, Object?>{
            'id': 'annual-base',
            'storeProductId': 'prism_pro_yearly',
            'productId': 'prism_pro_yearly',
            'pricingPhases': <Object?>[],
            'tags': <Object?>[],
            'isBasePlan': true,
            'billingPeriod': <String, Object?>{'unit': 'YEAR', 'value': 1, 'iso8601': 'P1Y'},
            'isPrepaid': false,
            'freePhase': <String, Object?>{
              'billingPeriod': <String, Object?>{'unit': 'DAY', 'value': trialDays, 'iso8601': 'P${trialDays}D'},
              'recurrenceMode': 3,
              'billingCycleCount': 1,
              'price': <String, Object?>{'formatted': 'INR 0.00', 'amountMicros': 0, 'currencyCode': 'INR'},
              'offerPaymentMode': 'FREE_TRIAL',
            },
          },
      };

      Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Text('home'),
        ),
      );

      /// Pumps real time and fake frames until [condition] holds or 10 seconds pass.
      Future<void> pumpUntil(WidgetTester tester, bool Function() condition) async {
        final DateTime deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!condition() && DateTime.now().isBefore(deadline)) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      test('a button may name the free trial only when the Pro page opens on it', () async {
        orchestrator.navigatorContext = () => _StubBuildContext(mounted: true);

        Future<int?> days({Map<String, Object?>? product, Object? Function()? placementReply}) async {
          await installPaywall(
            annualProduct: product,
            placementReply: placementReply,
            present: () async => 'CANCELLED',
          );
          return orchestrator.trialDays();
        }

        expect(await days(product: annualProductJson(trialDays: 7)), 7);
        expect(await days(product: annualProductJson()), isNull, reason: 'the store gives this user no trial');
        expect(
          await days(
            placementReply: () =>
                v3OfferingJson('v3_weekly', annualProduct: annualProductJson(trialDays: 7), weekly: true),
          ),
          isNull,
          reason: 'the weekly test opens on its plan list',
        );

        final Completer<TrialOfferLookup> lateErrorOffer = Completer<TrialOfferLookup>();
        orchestrator.trialOfferLookupOverride = (_) => lateErrorOffer.future;
        expect(await days(product: annualProductJson(trialDays: 7)), isNull, reason: 'the store is too slow');
        lateErrorOffer.completeError(StateError('store failed after timeout'));
        await Future<void>.delayed(Duration.zero);
        orchestrator.trialOfferLookupOverride = null;

        // The offer is there again, so only the account decides the next answers.
        expect(await days(product: annualProductJson(trialDays: 7)), 7);
        orchestrator.trialOfferLookupOverride = (Offering offering) async {
          app_state.prismUser = profileUser()..id = 'different-user';
          return trialOfferFor(offering, isIos: false);
        };
        expect(await orchestrator.trialDays(), isNull, reason: 'the answer is for the previous account');

        app_state.prismUser = profileUser();
        orchestrator.trialOfferLookupOverride = (Offering offering) async {
          app_state.prismUser.loggedIn = false;
          return trialOfferFor(offering, isIos: false);
        };
        expect(await orchestrator.trialDays(), isNull, reason: 'signed out during lookup');

        app_state.prismUser = profileUser();
        orchestrator.trialOfferLookupOverride = (Offering offering) async {
          app_state.prismUser.premium = true;
          return trialOfferFor(offering, isIos: false);
        };
        expect(await orchestrator.trialDays(), isNull, reason: 'became Pro during lookup');
        orchestrator.trialOfferLookupOverride = null;

        // Account switch while proOffering runs stops before trialOffer.
        app_state.prismUser = profileUser();
        var offerLookups = 0;
        orchestrator.trialOfferLookupOverride = (Offering offering) async {
          offerLookups++;
          return trialOfferFor(offering, isIos: false);
        };
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          beforePlacementReply: () async => app_state.prismUser = profileUser()..id = 'switched-user',
          present: () async => 'CANCELLED',
        );
        expect(await orchestrator.trialDays(), isNull, reason: 'account switched during offering lookup');
        expect(offerLookups, 0);
        orchestrator.trialOfferLookupOverride = null;

        // A placement lookup that ends after the button gave up must not go on to ask the store about the trial.
        app_state.prismUser = profileUser();
        final Completer<void> finishPlacement = Completer<void>();
        offerLookups = 0;
        orchestrator.trialOfferLookupOverride = (Offering offering) async {
          offerLookups++;
          return trialOfferFor(offering, isIos: false);
        };
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          beforePlacementReply: () => finishPlacement.future,
          present: () async => 'CANCELLED',
        );
        expect(await orchestrator.trialDays(), isNull, reason: 'placement timed out');
        finishPlacement.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(offerLookups, 0, reason: 'timed-out lookup must not start late trialOffer');
        orchestrator.trialOfferLookupOverride = null;

        // Pre-conditions that must return null without touching RevenueCat.
        final List<String> storeCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (
          call,
        ) async {
          storeCalls.add(call.method);
          return null;
        });

        app_state.prismUser = profileUser();
        orchestrator.navigatorContext = null;
        expect(await orchestrator.trialDays(), isNull, reason: 'no navigatorContext means no timeline');

        orchestrator.navigatorContext = () => _StubBuildContext(mounted: false);
        expect(await orchestrator.trialDays(), isNull, reason: 'unmounted navigatorContext means no timeline');

        orchestrator.navigatorContext = () => _StubBuildContext(mounted: true);
        app_state.prismUser = profileUser(id: '');
        expect(await orchestrator.trialDays(), isNull, reason: 'empty userId cannot safely configure RC');

        app_state.prismUser = profileUser(premium: true);
        expect(await orchestrator.trialDays(), isNull, reason: 'a Pro member gets no trial prompt');

        app_state.prismUser = profileUser(id: '', loggedIn: false);
        expect(await orchestrator.trialDays(), isNull, reason: 'a guest signs in first');

        expect(storeCalls, isEmpty, reason: 'ineligible pre-conditions must not call ensureConfigured');
      });

      test('eligible with no navigator context: the RevenueCat paywall shows and no timeline', () async {
        var paywallCalls = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          onPaywallCall: (_) => paywallCalls++,
          present: () async => 'CANCELLED',
        );
        orchestrator.navigatorContext = null;

        final result = await orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test');

        expect(result, PaywallResultValue.cancelled);
        expect(paywallCalls, 1);
        await AnalyticsRuntime.instance.flush();
        expect(fakeAnalytics.events.whereType<TrialTimelineShownEvent>(), isEmpty);
      });

      // One widget test: PurchasesService is a singleton, and its setup queue does not survive between fake-async tests.
      testWidgets('the timeline shows only to eligible users, and close or See all plans decides the paywall', (
        tester,
      ) async {
        var paywallCalls = 0;
        await pumpApp(tester);
        orchestrator.navigatorContext = () => navigatorKey.currentContext;

        // A timed-out trialDays() lookup must not leave _timelineOffer's 10-second timer pending.
        await installPaywall(annualProduct: annualProductJson(trialDays: 7), present: () async => 'CANCELLED');
        orchestrator.trialOfferLookupOverride = (_) => Completer<TrialOfferLookup>().future;
        int? timedOutDays = -1;
        unawaited(orchestrator.trialDays().then((value) => timedOutDays = value));
        await tester.pump(const Duration(milliseconds: 600));
        expect(timedOutDays, isNull);
        orchestrator.trialOfferLookupOverride = null;

        await installPaywall(
          annualProduct: annualProductJson(),
          onPaywallCall: (_) => paywallCalls++,
          present: () async => 'CANCELLED',
        );
        PaywallResultValue? result;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);
        expect(paywallCalls, 1);
        expect(find.byType(TrialTimelinePage), findsNothing);
        expect(
          find.byWidgetPredicate((w) => w is Text && (w.data ?? '').toLowerCase().contains('free trial')),
          findsNothing,
        );
        await AnalyticsRuntime.instance.flush();
        expect(fakeAnalytics.events.whereType<TrialNotEligibleShownEvent>().single.reason, 'noTrialOffer');
        expect(fakeAnalytics.events.whereType<TrialTimelineShownEvent>(), isEmpty);

        paywallCalls = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          onPaywallCall: (_) => paywallCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        expect(find.text('Start 7-day free trial'), findsOneWidget);
        expect(fakeAnalytics.events.whereType<TrialTimelineShownEvent>().single.trialDays, 7);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);
        expect(paywallCalls, 0);

        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.scrollUntilVisible(find.text('See all plans'), 200, scrollable: find.byType(Scrollable).last);
        await tester.tap(find.text('See all plans'));
        await pumpUntil(tester, () => result != null);
        await tester.pumpAndSettle();
        expect(result, PaywallResultValue.cancelled);
        expect(paywallCalls, 1);
        expect(find.byType(TrialTimelinePage), findsNothing);

        orchestrator.navigatorContext = null;
        await installPaywall(annualProduct: annualProductJson(trialDays: 7), present: () async => 'CANCELLED');
        result = null;
        unawaited(
          orchestrator
              .present(context: navigatorKey.currentContext, placement: PaywallPlacement.mainUpsell, source: 'test')
              .then((v) => result = v),
        );
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        expect(find.text('Start 7-day free trial'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);

        paywallCalls = 0;
        orchestrator.navigatorContext = () => navigatorKey.currentContext;
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        app_state.prismUser = profileUser()..id = 'different-user';
        await tester.scrollUntilVisible(find.text('See all plans'), 200, scrollable: find.byType(Scrollable).last);
        await tester.tap(find.text('See all plans'));
        await pumpUntil(tester, () => result != null);
        await tester.pumpAndSettle();
        expect(result, PaywallResultValue.error);
        expect(paywallCalls, 0);
        app_state.prismUser = profileUser();

        final Map<String, Object?> cachedEligibleProduct = annualProductJson(trialDays: 7);
        var purchaseCalls = 0;
        paywallCalls = 0;
        await installPaywall(
          annualProduct: cachedEligibleProduct,
          onPaywallCall: (_) => paywallCalls++,
          onPurchaseCall: (_) => purchaseCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        cachedEligibleProduct.remove('defaultOption');
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => paywallCalls == 1);
        expect(purchaseCalls, 0);
        await pumpUntil(tester, () => result != null);
        await tester.pumpAndSettle();
        expect(result, PaywallResultValue.cancelled);
        expect(find.byType(TrialTimelinePage), findsNothing);

        paywallCalls = 0;
        purchaseCalls = 0;
        var timeoutFetches = 0;
        var offeringsCalls = 0;
        final Completer<void> hungPlacement = Completer<void>();
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          placementOffering: 'default',
          beforePlacementReply: () => ++timeoutFetches == 2 ? hungPlacement.future : Future<void>.value(),
          offeringsReply: (offers) async {
            offeringsCalls++;
            return offers;
          },
          onPaywallCall: (_) => paywallCalls++,
          onPurchaseCall: (_) => purchaseCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => paywallCalls == 1);
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);
        expect(purchaseCalls, 0);
        expect(find.byType(TrialTimelinePage), findsNothing);
        // The timed-out lookup must not fall back to getOfferings once its placement call finally returns.
        final int offeringsAfterTimeout = offeringsCalls;
        hungPlacement.complete();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
        expect(offeringsCalls, offeringsAfterTimeout);

        // A getOfferings call that never settles on the refresh also times out into the paywall.
        paywallCalls = 0;
        purchaseCalls = 0;
        var offeringFetchCount = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          placementOffering: 'default',
          offeringsReply: (offers) =>
              ++offeringFetchCount == 2 ? Completer<Object?>().future : Future<Object?>.value(offers),
          onPaywallCall: (_) => paywallCalls++,
          onPurchaseCall: (_) => purchaseCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => paywallCalls == 1);
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);
        expect(purchaseCalls, 0);
        expect(find.byType(TrialTimelinePage), findsNothing);

        // v3_weekly skips the trial timeline, even for a trial-eligible user, and opens its own plan list.
        Object? weeklyPaywallArguments;
        var weeklyPurchaseCalls = 0;
        final Map<String, Object?> weeklyWithTrial = v3OfferingJson(
          'v3_weekly',
          weekly: true,
          annualProduct: annualProductJson(trialDays: 7),
        );
        await installPaywall(
          placementReply: () => weeklyWithTrial,
          onPaywallCall: (call) => weeklyPaywallArguments = call.arguments,
          onPurchaseCall: (_) => weeklyPurchaseCalls++,
          present: () async => 'CANCELLED',
        );
        final int timelinesBefore = fakeAnalytics.events.whereType<TrialTimelineShownEvent>().length;
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => result != null);
        await tester.pumpAndSettle();
        expect(result, PaywallResultValue.cancelled);
        expect(find.byType(TrialTimelinePage), findsNothing);
        expect(fakeAnalytics.events.whereType<TrialTimelineShownEvent>().length, timelinesBefore);
        expect(weeklyPurchaseCalls, 0);
        expectWeeklyContext(weeklyPaywallArguments);

        // The refresh finds a newer offering without a trial: "See all plans" must show that one, not the stale one.
        Map<String, Object?> placed = v3OfferingJson('v3_default', annualProduct: annualProductJson(trialDays: 7));
        Object? refreshedPaywallArguments;
        await installPaywall(
          placementReply: () => placed,
          onPaywallCall: (call) => refreshedPaywallArguments = call.arguments,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        placed = v3OfferingJson('v3_weekly', weekly: true, annualProduct: annualProductJson());
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => result != null);
        await tester.pumpAndSettle();
        expect(result, PaywallResultValue.cancelled);
        expectWeeklyContext(refreshedPaywallArguments);

        toasts.clear();
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          purchaseThrows: true,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => toasts.isNotEmpty);
        expect(toasts, <String>['Could not start the free trial. Try again.']);
        await tester.pump(const Duration(seconds: 5));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.cancelled);

        toasts.clear();
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          purchaseException: PlatformException(code: '${PurchasesErrorCode.paymentPendingError.index}'),
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => result != null);
        expect(toasts, <String>['Your payment is pending. Pro unlocks when the payment goes through.']);
        expect(result, PaywallResultValue.paymentPending);
        await AnalyticsRuntime.instance.flush();
        expect(
          fakeAnalytics.events.whereType<TrialTimelineActionEvent>().last.action,
          TrialTimelineActionValue.paymentPending,
        );
        await tester.pumpAndSettle();
        expect(find.byType(TrialTimelinePage), findsNothing);

        // Trial purchase cancellation logs purchase_cancelled and timeline dwell excludes background pauses.
        DateTime timelineNow = DateTime.utc(2026, 6, 1, 12);
        orchestrator.dwellClock = () => timelineNow;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          purchaseException: PlatformException(code: '${PurchasesErrorCode.purchaseCancelledError.index}'),
          present: () async => 'CANCELLED',
        );
        final int actionsBeforeCancel = fakeAnalytics.events.whereType<TrialTimelineActionEvent>().length;
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        timelineNow = timelineNow.add(const Duration(milliseconds: 1000));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        timelineNow = timelineNow.add(const Duration(milliseconds: 4000));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        timelineNow = timelineNow.add(const Duration(milliseconds: 500));
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(
          tester,
          () => fakeAnalytics.events.whereType<TrialTimelineActionEvent>().length > actionsBeforeCancel,
        );
        final TrialTimelineActionEvent cancelAction = fakeAnalytics.events.whereType<TrialTimelineActionEvent>().last;
        expect(cancelAction.action, TrialTimelineActionValue.purchaseCancelled);
        expect(cancelAction.durationMs, 1500);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        await AnalyticsRuntime.instance.flush();
        expect(result, PaywallResultValue.cancelled);
        expect(fakeAnalytics.events.whereType<PaywallResultEvent>().last.durationMs, 1500);
        orchestrator.dwellClock = null;

        purchaseCalls = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          onPurchaseCall: (_) => purchaseCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        app_state.prismUser = profileUser()..id = 'different-user';
        await tester.tap(find.text('Start 7-day free trial'));
        await tester.pump();
        expect(purchaseCalls, 0);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.error);
        app_state.prismUser = profileUser();

        for (final bool confirmed in <bool>[true, false]) {
          final Completer<Object?>? delayedPermission = confirmed ? Completer<Object?>() : null;
          if (confirmed) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
              messagingChannel,
              (_) => delayedPermission!.future,
            );
          }
          var customerInfoCalls = 0;
          await installPaywall(
            annualProduct: annualProductJson(trialDays: 7),
            purchaseSucceeds: true,
            confirmed: confirmed,
            onCustomerInfoCall: () => customerInfoCalls++,
            present: () async => 'CANCELLED',
          );
          result = null;
          unawaited(
            orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v),
          );
          await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
          final Finder reminderToggle = find.byType(SwitchListTile);
          if (reminderToggle.evaluate().isNotEmpty) {
            await tester.tap(reminderToggle);
            await tester.pump();
          }
          await tester.tap(find.text('Start 7-day free trial'));
          await pumpUntil(tester, () => result != null);
          await tester.pumpAndSettle();

          expect(result, confirmed ? PaywallResultValue.purchased : PaywallResultValue.error);
          await AnalyticsRuntime.instance.flush();
          final PaywallResultEvent event = fakeAnalytics.events.whereType<PaywallResultEvent>().last;
          expect(event.entitlementSynced, confirmed ? 1 : 0);
          if (confirmed) {
            final int beforePermissionResult = customerInfoCalls;
            delayedPermission!.complete(<String, int>{
              'authorizationStatus': 1,
              'timeSensitive': 1,
              'criticalAlert': 1,
              'alert': 1,
              'announcement': 1,
              'badge': 1,
              'carPlay': 1,
              'lockScreen': 1,
              'notificationCenter': 1,
              'showPreviews': 1,
              'sound': 1,
              'providesAppNotificationSettings': 1,
            });
            await pumpUntil(tester, () => customerInfoCalls > beforePermissionResult);
            expect(customerInfoCalls, greaterThan(beforePermissionResult));
          }
          await tester.pump(const Duration(seconds: 5));
          if (confirmed) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
              messagingChannel,
              null,
            );
          }
        }

        await settings.set(TrialReminder.optInKey, true);
        bool? reminderOptInAtPurchase;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 2),
          purchaseSucceeds: true,
          onPurchaseCall: (_) {
            reminderOptInAtPurchase = settings.get<bool>(TrialReminder.optInKey, defaultValue: true);
          },
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        expect(find.text('Start 2-day free trial'), findsOneWidget);
        await tester.tap(find.text('Start 2-day free trial'));
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.purchased);
        expect(reminderOptInAtPurchase, isFalse);
        expect(settings.get<bool>(TrialReminder.optInKey, defaultValue: true), isFalse);
        await tester.pumpAndSettle();

        final Completer<void> purchaseEntered = Completer<void>();
        final Completer<void> finishPurchase = Completer<void>();
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          purchaseReply: (Map<String, Object?> customer) async {
            purchaseEntered.complete();
            await finishPurchase.future;
            return <String, Object?>{
              'customerInfo': customer,
              'transaction': <String, Object?>{
                'transactionIdentifier': 'late-trial-tx',
                'productIdentifier': 'prism_pro_yearly',
                'purchaseDate': '2026-10-19T00:00:00Z',
              },
            };
          },
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => purchaseEntered.isCompleted);
        await tester.pump();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(result, isNull);
        finishPurchase.complete();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.purchased);
        await AnalyticsRuntime.instance.flush();
        expect(fakeAnalytics.events.whereType<PaywallResultEvent>().last.entitlementSynced, 1);

        // The person goes back while the trial page is still being prepared: nothing opens, and the reminder stays off.
        paywallCalls = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          onPaywallCall: (_) => paywallCalls++,
          present: () async => 'CANCELLED',
        );
        await settings.set(TrialReminder.optInKey, false);
        int presentedCalls = 0;
        int eligibleReads = 0;
        result = null;
        unawaited(
          orchestrator
              .present(
                placement: PaywallPlacement.mainUpsell,
                source: 'test',
                quietWhenUnavailable: true,
                // The fifth read is the last one, right before the page opens.
                canPresent: () => ++eligibleReads < 5,
                onPresented: () => presentedCalls++,
              )
              .then((v) => result = v),
        );
        await pumpUntil(tester, () => result != null || find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        expect(find.byType(TrialTimelinePage), findsNothing);
        expect(result, PaywallResultValue.notPresented);
        expect(paywallCalls, 0);
        expect(presentedCalls, 0);
        expect(eligibleReads, 5);
        expect(settings.get<bool>(TrialReminder.optInKey, defaultValue: false), isFalse);

        // "See all plans" after the person may no longer see the paywall: the native sheet stays closed, but the trial
        // page did show.
        bool stillHere = true;
        result = null;
        unawaited(
          orchestrator
              .present(
                placement: PaywallPlacement.mainUpsell,
                source: 'test',
                quietWhenUnavailable: true,
                canPresent: () => stillHere,
                onPresented: () => presentedCalls++,
              )
              .then((v) => result = v),
        );
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        expect(presentedCalls, 1);
        stillHere = false;
        await tester.scrollUntilVisible(find.text('See all plans'), 200, scrollable: find.byType(Scrollable).last);
        await tester.tap(find.text('See all plans'));
        await tester.pumpAndSettle();
        await pumpUntil(tester, () => result != null);
        expect(result, PaywallResultValue.notPresented);
        expect(paywallCalls, 0);

        DateTime dwellNow = DateTime.utc(2026);
        orchestrator.dwellClock = () => dwellNow;
        addTearDown(() => orchestrator.dwellClock = null);
        final Completer<void> refreshStarted = Completer<void>();
        final Completer<void> finishRefresh = Completer<void>();
        var offeringFetches = 0;
        var purchaseAfterCloseCalls = 0;
        await installPaywall(
          annualProduct: annualProductJson(trialDays: 7),
          beforePlacementReply: () async {
            if (++offeringFetches == 2) {
              refreshStarted.complete();
              await finishRefresh.future;
            }
          },
          onPurchaseCall: (_) => purchaseAfterCloseCalls++,
          present: () async => 'CANCELLED',
        );
        result = null;
        unawaited(orchestrator.present(placement: PaywallPlacement.mainUpsell, source: 'test').then((v) => result = v));
        await pumpUntil(tester, () => find.byType(TrialTimelinePage).evaluate().isNotEmpty);
        await tester.tap(find.text('Start 7-day free trial'));
        await pumpUntil(tester, () => refreshStarted.isCompleted);
        dwellNow = dwellNow.add(const Duration(seconds: 5));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        // The lookup outlives the page. Its time does not count as time on the page.
        dwellNow = dwellNow.add(const Duration(minutes: 1));
        finishRefresh.complete();
        await pumpUntil(tester, () => result != null);
        await AnalyticsRuntime.instance.flush();
        expect(fakeAnalytics.events.whereType<TrialTimelineActionEvent>().last.durationMs, 5000);
        expect(result, PaywallResultValue.cancelled);
        expect(purchaseAfterCloseCalls, 0);
        expect(find.text('home'), findsOneWidget);
      });
    });
  });

  group('rewarded ad upsell', () {
    const promptedAtKey = 'paywall_ad_watch_prompted_at';

    Future<void> watch(int times) async {
      for (int i = 0; i < times; i++) {
        await orchestrator.recordRewardedAdWatchAndMaybeUpsell(source: 'test');
      }
    }

    int impressions() => fakeAnalytics.events.whereType<PaywallImpressionEvent>().length;

    test('the third watched ad opens the paywall once', () async {
      await watch(2);
      expect(impressions(), 0);

      await watch(1);
      expect(impressions(), 1);
      expect(settings.get<int>(promptedAtKey, defaultValue: 0), greaterThan(0));

      await watch(2);
      expect(impressions(), 1);
    });

    test('the paywall opens again after 24 hours', () async {
      await watch(3);
      final yesterday = DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch;
      await settings.set(promptedAtKey, yesterday);

      await watch(1);

      expect(impressions(), 2);
      expect(settings.get<int>(promptedAtKey, defaultValue: 0), greaterThan(yesterday));
    });

    test('a Pro user resets the counter and is never asked', () async {
      await watch(3);
      app_state.prismUser = profileUser(premium: true);

      await watch(1);

      expect(impressions(), 1);
      expect(settings.get<int>(promptedAtKey, defaultValue: 0), 0);
    });
  });
}
